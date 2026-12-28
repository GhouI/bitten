/* kqueue/kevent on top of epoll.
 *
 * A kqueue is an epoll descriptor plus bookkeeping. Read/write filters map
 * to one epoll registration per descriptor; user events use an eventfd,
 * timers a timerfd each, process-exit filters a pidfd, vnode filters an
 * inotify instance. epoll's `data` word carries a tag naming the source. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <signal.h>
#include <stdlib.h>
#include <string.h>
#include <sys/epoll.h>
#include <sys/eventfd.h>
#include <sys/inotify.h>
#include <sys/ioctl.h>
#include <sys/signalfd.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/timerfd.h>
#include <sys/wait.h>
#include <unistd.h>

#include "darwin_abi.h"
#include "dx.h"
#include "mach.h"

struct d_kevent {
    uintptr_t ident;
    int16_t filter;
    uint16_t flags;
    uint32_t fflags;
    intptr_t data;
    void *udata;
};
/* The wider record of kevent64; everything below works on this one. */
struct d_kevent64 {
    uintptr_t ident;
    int16_t filter;
    uint16_t flags;
    uint32_t fflags;
    intptr_t data;
    void *udata;
    uint64_t ext[2];
};

#define EVFILT_READ (-1)
#define EVFILT_WRITE (-2)
#define EVFILT_VNODE (-4)
#define EVFILT_PROC (-5)
#define EVFILT_SIGNAL (-6)
#define EVFILT_TIMER (-7)
#define EVFILT_MACHPORT (-8)
#define EVFILT_USER (-10)

#define EV_ADD 0x0001
#define EV_DELETE 0x0002
#define EV_ENABLE 0x0004
#define EV_DISABLE 0x0008
#define EV_ONESHOT 0x0010
#define EV_CLEAR 0x0020
#define EV_RECEIPT 0x0040
#define EV_DISPATCH 0x0080
#define EV_ERROR 0x4000
#define EV_EOF 0x8000

#define NOTE_TRIGGER 0x01000000u
#define NOTE_FFAND 0x40000000u
#define NOTE_FFOR 0x80000000u
#define NOTE_FFCOPY 0xc0000000u
#define NOTE_FFCTRLMASK 0xc0000000u
#define NOTE_FFLAGSMASK 0x00ffffffu
#define NOTE_SECONDS 0x1
#define NOTE_USECONDS 0x2
#define NOTE_NSECONDS 0x4
#define NOTE_ABSOLUTE 0x8
#define NOTE_EXIT 0x80000000u
#define NOTE_EXITSTATUS 0x04000000u
#define NOTE_DELETE 0x1
#define NOTE_WRITE 0x2
#define NOTE_EXTEND 0x4
#define NOTE_ATTRIB 0x8
#define NOTE_LINK 0x10
#define NOTE_RENAME 0x20

enum { TAG_FD = 0, TAG_USER = 1, TAG_TIMER = 2, TAG_PROC = 3, TAG_VNODE = 4, TAG_SIGNAL = 5, TAG_MACH = 6, TAG_SIGNAL_PENDING = 7 };
#define TAG(t, id) (((uint64_t)(t) << 56) | (uint32_t)(id))

struct half { /* one of the read/write filters on a descriptor */
    unsigned registered : 1, disabled : 1;
    uint16_t flags;
    void *udata;
};
struct fdent {
    struct half r, w;
    uint32_t host_events;
    unsigned in_epoll : 1;
};
struct aux { /* user, timer, proc, vnode and Mach port knotes */
    struct aux *next;
    int kind;
    uintptr_t ident;
    uint16_t flags;
    uint32_t fflags;
    void *udata;
    int fd;        /* timerfd / pidfd / inotify watch descriptor / the port's queue */
    int triggered; /* user events */
    int id;
    uint64_t ext[2]; /* Mach ports: where to receive the message */
    unsigned disabled : 1;
};
struct kq {
    int epfd, userfd, inofd;
    int refs;
    pthread_mutex_t lock;
    struct fdent *fds;
    int nfds;
    struct aux *aux;
    int next_id;
    struct d_kevent64 *pending;
    int npending, cap_pending;
};

#define MAX_FDS 1048576
static struct kq **kqs; /* indexed by the kqueue's descriptor */
static int kqs_cap;
static int kqs_active;
static pthread_mutex_t kqs_lock = PTHREAD_MUTEX_INITIALIZER;

static void aux_free(struct kq *k, struct aux *a);

static void kq_release(struct kq *k) {
    if (!k) return;
    if (__atomic_sub_fetch(&k->refs, 1, __ATOMIC_ACQ_REL) != 0) return;
    while (k->aux) {
        struct aux *a = k->aux;
        k->aux = a->next;
        aux_free(k, a);
    }
    if (k->userfd >= 0) close(k->userfd);
    if (k->inofd >= 0) close(k->inofd);
    free(k->fds);
    free(k->pending);
    pthread_mutex_destroy(&k->lock);
    free(k);
}

static void kqueue_watch_forks(void);

static struct kq *kq_get(int fd) {
    struct kq *k = NULL;
    pthread_mutex_lock(&kqs_lock);
    if (fd >= 0 && fd < kqs_cap && kqs[fd]) {
        k = kqs[fd];
        __atomic_add_fetch(&k->refs, 1, __ATOMIC_RELAXED);
    }
    pthread_mutex_unlock(&kqs_lock);
    return k;
}

/* Caller holds kqs_lock. */
static void name_kqueue(int fd, struct kq *k) {
    if (fd >= kqs_cap) {
        int ncap = kqs_cap ? kqs_cap : 256;
        while (ncap <= fd) ncap *= 2;
        kqs = realloc(kqs, ncap * sizeof *kqs);
        memset(kqs + kqs_cap, 0, (ncap - kqs_cap) * sizeof *kqs);
        kqs_cap = ncap;
    }
    kqs[fd] = k;
    __atomic_add_fetch(&kqs_active, 1, __ATOMIC_RELAXED);
}

static int d_kqueue(void) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, kqueue_watch_forks);
    int ep = epoll_create1(EPOLL_CLOEXEC);
    if (ep < 0) return DX_RET(-1);
    struct kq *k = calloc(1, sizeof *k);
    k->epfd = ep;
    k->userfd = k->inofd = -1;
    k->refs = 1;
    pthread_mutex_init(&k->lock, NULL);
    pthread_mutex_lock(&kqs_lock);
    name_kqueue(ep, k);
    pthread_mutex_unlock(&kqs_lock);
    return ep;
}
DX_FN(kqueue);

/* A duplicated descriptor names the same kqueue. */
void dx_fd_duplicated(int from, int to) {
    if (from == to || to < 0 || __atomic_load_n(&kqs_active, __ATOMIC_RELAXED) == 0) return;
    pthread_mutex_lock(&kqs_lock);
    if (from < kqs_cap && kqs[from]) {
        __atomic_add_fetch(&kqs[from]->refs, 1, __ATOMIC_RELAXED);
        name_kqueue(to, kqs[from]);
    }
    pthread_mutex_unlock(&kqs_lock);
}

/* The port keeps the queue open under another descriptor, so closing ours
 * would leave the epoll registration behind. */
static void mach_unwatch(struct kq *k, struct aux *a) {
    if (a->fd < 0) return;
    epoll_ctl(k->epfd, EPOLL_CTL_DEL, a->fd, NULL);
    close(a->fd);
    a->fd = -1;
}

/* Each knote on a signal counts in an eventfd that the signal handler writes.
 * A signal the program has blocked reaches no handler, but Darwin reports it
 * when it is sent: a signalfd tells that it is pending, and the delivery that
 * may follow is then not counted again. The eventfds are reused but never
 * closed, since a handler may be about to write. */
#define SIGNAL_SLOTS 64
static struct { int signal, fd, pending; } signal_slots[SIGNAL_SLOTS];
static pthread_mutex_t signal_lock = PTHREAD_MUTEX_INITIALIZER;

static void signal_count(int slot) {
    uint64_t one = 1;
    (void)!write(signal_slots[slot].fd, &one, sizeof one);
}
/* From the signal handler, or when sigwait took the signal. */
void dx_kqueue_signal(int hsig) {
    for (int i = 0; i < SIGNAL_SLOTS; i++)
        if (__atomic_load_n(&signal_slots[i].signal, __ATOMIC_ACQUIRE) == hsig &&
            !__atomic_exchange_n(&signal_slots[i].pending, 0, __ATOMIC_ACQ_REL))
            signal_count(i);
}
/* Report the signal's count, or keep it for when the knote is enabled. */
static void signal_report(struct kq *k, struct aux *a, int on) {
    struct epoll_event ee = {.events = EPOLLIN, .data.u64 = TAG(TAG_SIGNAL, a->id)};
    if (a->fd >= 0) epoll_ctl(k->epfd, on ? EPOLL_CTL_ADD : EPOLL_CTL_DEL, a->fd, &ee);
}
static int signal_attach(struct kq *k, struct aux *a, int hsig) {
    sigset_t set;
    int slot = -1;
    pthread_mutex_lock(&signal_lock);
    for (int i = 0; i < SIGNAL_SLOTS && slot < 0; i++)
        if (!signal_slots[i].signal) slot = i;
    if (slot >= 0 && !signal_slots[slot].fd) {
        int fd = eventfd(0, EFD_CLOEXEC | EFD_NONBLOCK);
        if (fd < 0) slot = -1;
        else signal_slots[slot].fd = fd;
    }
    if (slot >= 0) {
        signal_slots[slot].pending = 0;
        __atomic_store_n(&signal_slots[slot].signal, hsig, __ATOMIC_RELEASE);
    }
    pthread_mutex_unlock(&signal_lock);
    if (slot < 0) return -1;
    a->fd = signal_slots[slot].fd;
    a->ext[0] = (uint64_t)slot;
    dx_signal_watch(hsig, 1);
    signal_report(k, a, 1);
    sigemptyset(&set);
    sigaddset(&set, hsig);
    int pending = signalfd(-1, &set, SFD_CLOEXEC | SFD_NONBLOCK);
    a->ext[1] = (uint64_t)pending;
    struct epoll_event ee = {.events = EPOLLIN | EPOLLET, .data.u64 = TAG(TAG_SIGNAL_PENDING, a->id)};
    if (pending >= 0) epoll_ctl(k->epfd, EPOLL_CTL_ADD, pending, &ee);
    return 0;
}
static void signal_detach(struct kq *k, struct aux *a) {
    uint64_t n;
    int slot = (int)a->ext[0];
    if ((int)a->ext[1] >= 0) close((int)a->ext[1]);
    epoll_ctl(k->epfd, EPOLL_CTL_DEL, a->fd, NULL);
    pthread_mutex_lock(&signal_lock);
    dx_signal_watch(signal_slots[slot].signal, -1);
    __atomic_store_n(&signal_slots[slot].signal, 0, __ATOMIC_RELEASE);
    (void)!read(a->fd, &n, sizeof n);
    pthread_mutex_unlock(&signal_lock);
}

/* A forked child has none of its parent's kqueues, as on Darwin. Another
 * thread may have held any of their locks, so nothing here takes one, and
 * their memory is left alone. */
static void fork_prepare(void) { pthread_mutex_lock(&kqs_lock); }
static void fork_parent(void) { pthread_mutex_unlock(&kqs_lock); }
static void fork_child(void) {
    for (int i = 0; i < kqs_cap; i++) {
        struct kq *k = kqs[i];
        if (!k) continue;
        kqs[i] = NULL;
        close(i);
        if (i != k->epfd) continue; /* a duplicate */
        if (k->userfd >= 0) close(k->userfd);
        if (k->inofd >= 0) close(k->inofd);
    }
    kqs_active = 0;
    /* The eventfds are the parent's too: it must not count our signals. */
    for (int i = 0; i < SIGNAL_SLOTS; i++) {
        int fd = signal_slots[i].fd;
        signal_slots[i].signal = signal_slots[i].fd = 0;
        if (fd) close(fd);
    }
    pthread_mutex_init(&kqs_lock, NULL);
    pthread_mutex_init(&signal_lock, NULL);
}
static void kqueue_watch_forks(void) { pthread_atfork(fork_prepare, fork_parent, fork_child); }

static void aux_free(struct kq *k, struct aux *a) {
    if (a->kind == EVFILT_MACHPORT) mach_unwatch(k, a);
    else if (a->kind == EVFILT_TIMER || a->kind == EVFILT_PROC) {
        if (a->fd >= 0) close(a->fd);
    } else if (a->kind == EVFILT_SIGNAL) {
        if (a->fd >= 0) signal_detach(k, a);
    } else if (a->kind == EVFILT_VNODE && k->inofd >= 0 && a->fd >= 0) {
        inotify_rm_watch(k->inofd, a->fd);
    }
    free(a);
}

extern void dx_net_fd_closed(int fd);

/* close() hook: drop a closed kqueue, and forget closed descriptors. */
void dx_fd_closed(int fd) {
    if (fd < 0) return;
    dx_net_fd_closed(fd);
    if (__atomic_load_n(&kqs_active, __ATOMIC_RELAXED) == 0) return;
    pthread_mutex_lock(&kqs_lock);
    struct kq *dead = NULL;
    if (fd < kqs_cap && kqs[fd]) {
        dead = kqs[fd];
        kqs[fd] = NULL;
        __atomic_sub_fetch(&kqs_active, 1, __ATOMIC_RELAXED);
        /* a duplicate keeps it going */
        for (int i = 0; i < kqs_cap && dead->epfd == fd; i++)
            if (kqs[i] == dead) dead->epfd = i;
    }
    for (int i = 0; i < kqs_cap; i++) {
        struct kq *k = kqs[i];
        if (!k) continue;
        pthread_mutex_lock(&k->lock);
        if (fd < k->nfds) {
            if (k->fds[fd].in_epoll) epoll_ctl(k->epfd, EPOLL_CTL_DEL, fd, NULL);
            memset(&k->fds[fd], 0, sizeof k->fds[fd]);
        }
        for (struct aux **pp = &k->aux; *pp;) {
            struct aux *a = *pp;
            if (a->kind == EVFILT_VNODE && a->ident == (uintptr_t)fd) {
                *pp = a->next;
                aux_free(k, a);
            } else pp = &a->next;
        }
        pthread_mutex_unlock(&k->lock);
    }
    pthread_mutex_unlock(&kqs_lock);
    if (dead) kq_release(dead);
}

static struct fdent *fd_entry(struct kq *k, int fd) {
    if (fd < 0 || fd >= MAX_FDS) return NULL;
    if (fd >= k->nfds) {
        int n = k->nfds ? k->nfds : 64;
        while (n <= fd) n *= 2;
        k->fds = realloc(k->fds, n * sizeof *k->fds);
        memset(k->fds + k->nfds, 0, (n - k->nfds) * sizeof *k->fds);
        k->nfds = n;
    }
    return &k->fds[fd];
}

/* Bring the epoll registration in line with the active filters. Returns a
 * host errno. */
static int fd_sync(struct kq *k, int fd, struct fdent *e) {
    uint32_t ev = 0;
    int edge = 1, active = 0;
    if (e->r.registered && !e->r.disabled) {
        ev |= EPOLLIN | EPOLLRDHUP;
        active++;
        if (!(e->r.flags & EV_CLEAR)) edge = 0;
    }
    if (e->w.registered && !e->w.disabled) {
        ev |= EPOLLOUT;
        active++;
        if (!(e->w.flags & EV_CLEAR)) edge = 0;
    }
    if (active && edge) ev |= EPOLLET;
    struct epoll_event ee = {.events = ev, .data.u64 = TAG(TAG_FD, fd)};
    if (!active) {
        if (e->in_epoll) epoll_ctl(k->epfd, EPOLL_CTL_DEL, fd, NULL);
        e->in_epoll = 0;
        e->host_events = 0;
        return 0;
    }
    int r = epoll_ctl(k->epfd, e->in_epoll ? EPOLL_CTL_MOD : EPOLL_CTL_ADD, fd, &ee);
    if (r < 0 && errno == EEXIST) r = epoll_ctl(k->epfd, EPOLL_CTL_MOD, fd, &ee);
    if (r < 0 && errno == ENOENT) r = epoll_ctl(k->epfd, EPOLL_CTL_ADD, fd, &ee);
    if (r < 0) return errno;
    e->in_epoll = 1;
    e->host_events = ev;
    return 0;
}

static struct aux *aux_find(struct kq *k, int kind, uintptr_t ident) {
    for (struct aux *a = k->aux; a; a = a->next)
        if (a->kind == kind && a->ident == ident) return a;
    return NULL;
}
static struct aux *aux_by_id(struct kq *k, int kind, int id) {
    for (struct aux *a = k->aux; a; a = a->next)
        if (a->kind == kind && a->id == id) return a;
    return NULL;
}
static void aux_remove(struct kq *k, struct aux *a) {
    for (struct aux **pp = &k->aux; *pp; pp = &(*pp)->next)
        if (*pp == a) {
            *pp = a->next;
            break;
        }
    aux_free(k, a);
}
static struct aux *aux_new(struct kq *k, const struct d_kevent64 *c) {
    struct aux *a = calloc(1, sizeof *a);
    a->kind = c->filter;
    a->ident = c->ident;
    a->flags = c->flags & (EV_ONESHOT | EV_CLEAR | EV_DISPATCH);
    a->udata = c->udata;
    a->fd = -1;
    a->id = ++k->next_id;
    a->next = k->aux;
    k->aux = a;
    return a;
}

static int mach_sync(struct kq *k, struct aux *a) {
    struct epoll_event ee = {.events = a->disabled ? 0 : EPOLLIN | (a->flags & EV_CLEAR ? EPOLLET : 0),
                             .data.u64 = TAG(TAG_MACH, a->id)};
    if (epoll_ctl(k->epfd, EPOLL_CTL_ADD, a->fd, &ee) == 0) return 0;
    return errno == EEXIST && epoll_ctl(k->epfd, EPOLL_CTL_MOD, a->fd, &ee) == 0 ? 0 : errno;
}

static int timer_arm(struct aux *a, const struct d_kevent64 *c) {
    int64_t v = c->data;
    struct timespec ts;
    if (v <= 0) {
        ts.tv_sec = 0;
        ts.tv_nsec = 1;
    } else if (c->fflags & NOTE_SECONDS) { ts.tv_sec = v; ts.tv_nsec = 0; }
    else if (c->fflags & NOTE_USECONDS) { ts.tv_sec = v / 1000000; ts.tv_nsec = (v % 1000000) * 1000; }
    else if (c->fflags & NOTE_NSECONDS) { ts.tv_sec = v / 1000000000; ts.tv_nsec = v % 1000000000; }
    else { ts.tv_sec = v / 1000; ts.tv_nsec = (v % 1000) * 1000000; }
    if (ts.tv_sec == 0 && ts.tv_nsec == 0) ts.tv_nsec = 1;
    struct itimerspec its = {.it_value = ts};
    int abs = (c->fflags & NOTE_ABSOLUTE) != 0;
    if (!(a->flags & EV_ONESHOT) && !abs) its.it_interval = ts;
    return timerfd_settime(a->fd, abs ? TFD_TIMER_ABSTIME : 0, &its, NULL) < 0 ? errno : 0;
}

/* Apply one change. Returns a host errno (0 on success). */
static int apply(struct kq *k, const struct d_kevent64 *c) {
    switch (c->filter) {
    case EVFILT_READ:
    case EVFILT_WRITE: {
        int fd = (int)c->ident;
        struct fdent *e = fd_entry(k, fd);
        if (!e) return EBADF;
        struct half *h = c->filter == EVFILT_READ ? &e->r : &e->w;
        struct half saved = *h;
        if (c->flags & EV_DELETE) {
            if (!h->registered) return ENOENT;
            memset(h, 0, sizeof *h);
        } else {
            if (c->flags & EV_ADD) {
                h->registered = 1;
                h->flags = c->flags & (EV_ONESHOT | EV_CLEAR | EV_DISPATCH);
                h->udata = c->udata;
                h->disabled = 0;
            } else if (!h->registered) return ENOENT;
            if (c->flags & EV_ENABLE) h->disabled = 0;
            if (c->flags & EV_DISABLE) h->disabled = 1;
        }
        int err = fd_sync(k, fd, e);
        if (err) {
            *h = saved;
            if (err == EPERM) {
                dx_log(1, "kevent: descriptor %d cannot be polled on Linux (regular file?)", fd);
                err = EOPNOTSUPP;
            }
        }
        return err;
    }
    case EVFILT_USER: {
        struct aux *a = aux_find(k, EVFILT_USER, c->ident);
        if (c->flags & EV_DELETE) {
            if (!a) return ENOENT;
            aux_remove(k, a);
            return 0;
        }
        if (k->userfd < 0) {
            k->userfd = eventfd(0, EFD_CLOEXEC | EFD_NONBLOCK);
            if (k->userfd < 0) return errno;
            struct epoll_event ee = {.events = EPOLLIN, .data.u64 = TAG(TAG_USER, 0)};
            epoll_ctl(k->epfd, EPOLL_CTL_ADD, k->userfd, &ee);
        }
        if (!a) {
            if (!(c->flags & EV_ADD)) return ENOENT;
            a = aux_new(k, c);
        } else if (c->flags & EV_ADD) {
            a->flags = c->flags & (EV_ONESHOT | EV_CLEAR | EV_DISPATCH);
            a->udata = c->udata;
        }
        if (c->flags & EV_ENABLE) a->disabled = 0;
        if (c->flags & EV_DISABLE) a->disabled = 1;
        uint32_t ff = c->fflags & NOTE_FFLAGSMASK;
        switch (c->fflags & NOTE_FFCTRLMASK) {
        case NOTE_FFAND: a->fflags &= ff; break;
        case NOTE_FFOR: a->fflags |= ff; break;
        case NOTE_FFCOPY: a->fflags = ff; break;
        }
        if (c->fflags & NOTE_TRIGGER) {
            a->triggered = 1;
            uint64_t one = 1;
            ssize_t w = write(k->userfd, &one, sizeof one);
            (void)w;
        }
        return 0;
    }
    case EVFILT_TIMER: {
        struct aux *a = aux_find(k, EVFILT_TIMER, c->ident);
        if (c->flags & EV_DELETE) {
            if (!a) return ENOENT;
            aux_remove(k, a);
            return 0;
        }
        if (!a) {
            if (!(c->flags & EV_ADD)) return ENOENT;
            a = aux_new(k, c);
            a->fd = timerfd_create((c->fflags & NOTE_ABSOLUTE) ? CLOCK_REALTIME : CLOCK_MONOTONIC,
                                   TFD_CLOEXEC | TFD_NONBLOCK);
            if (a->fd < 0) {
                int e = errno;
                aux_remove(k, a);
                return e;
            }
            struct epoll_event ee = {.events = EPOLLIN, .data.u64 = TAG(TAG_TIMER, a->id)};
            epoll_ctl(k->epfd, EPOLL_CTL_ADD, a->fd, &ee);
        } else if (c->flags & EV_ADD) {
            a->flags = c->flags & (EV_ONESHOT | EV_CLEAR | EV_DISPATCH);
            a->udata = c->udata;
            a->disabled = 0;
        }
        if (c->flags & EV_ENABLE) a->disabled = 0;
        if (c->flags & EV_DISABLE) a->disabled = 1;
        if (c->flags & EV_ADD) return timer_arm(a, c);
        return 0;
    }
    case EVFILT_SIGNAL: {
        struct aux *a = aux_find(k, EVFILT_SIGNAL, c->ident);
        if (c->flags & EV_DELETE) {
            if (!a) return ENOENT;
            aux_remove(k, a);
            return 0;
        }
        if (!a) {
            if (!(c->flags & EV_ADD)) return ENOENT;
            if (!c->ident || c->ident >= 32) return EINVAL;
            a = aux_new(k, c);
            int hsig = dx_sig_to_host((int)c->ident);
            /* (Linux sends no SIGINFO or SIGEMT) */
            if (hsig > 0 && hsig < 65 && signal_attach(k, a, hsig) < 0) {
                aux_remove(k, a);
                return ENOMEM;
            }
        } else if (c->flags & EV_ADD) {
            a->flags = c->flags & (EV_ONESHOT | EV_CLEAR | EV_DISPATCH);
            a->udata = c->udata;
        }
        int off = c->flags & EV_DISABLE ? 1 : c->flags & (EV_ENABLE | EV_ADD) ? 0 : a->disabled;
        if (off != a->disabled) signal_report(k, a, !off);
        a->disabled = off;
        return 0;
    }
    case EVFILT_PROC: {
        struct aux *a = aux_find(k, EVFILT_PROC, c->ident);
        if (c->flags & EV_DELETE) {
            if (!a) return ENOENT;
            aux_remove(k, a);
            return 0;
        }
        if (a) {
            a->udata = c->udata;
            a->fflags = c->fflags;
            return 0;
        }
        if (!(c->flags & EV_ADD)) return ENOENT;
        if (!(c->fflags & NOTE_EXIT)) return 0; /* fork/exec notes are not observable here */
        int pfd = (int)syscall(SYS_pidfd_open, (pid_t)c->ident, 0);
        if (pfd < 0) return errno;
        fcntl(pfd, F_SETFD, FD_CLOEXEC);
        a = aux_new(k, c);
        a->fd = pfd;
        a->fflags = c->fflags;
        struct epoll_event ee = {.events = EPOLLIN, .data.u64 = TAG(TAG_PROC, a->id)};
        epoll_ctl(k->epfd, EPOLL_CTL_ADD, pfd, &ee);
        return 0;
    }
    case EVFILT_VNODE: {
        struct aux *a = aux_find(k, EVFILT_VNODE, c->ident);
        if (c->flags & EV_DELETE) {
            if (!a) return ENOENT;
            aux_remove(k, a);
            return 0;
        }
        if (!(c->flags & EV_ADD) && !a) return ENOENT;
        if (k->inofd < 0) {
            k->inofd = inotify_init1(IN_CLOEXEC | IN_NONBLOCK);
            if (k->inofd < 0) return errno;
            struct epoll_event ee = {.events = EPOLLIN, .data.u64 = TAG(TAG_VNODE, 0)};
            epoll_ctl(k->epfd, EPOLL_CTL_ADD, k->inofd, &ee);
        }
        char path[64];
        snprintf(path, sizeof path, "/proc/self/fd/%d", (int)c->ident);
        uint32_t mask = IN_DELETE_SELF | IN_MOVE_SELF | IN_ATTRIB | IN_MODIFY | IN_CREATE | IN_DELETE |
                        IN_MOVED_FROM | IN_MOVED_TO;
        int wd = inotify_add_watch(k->inofd, path, mask);
        if (wd < 0) return errno;
        if (!a) a = aux_new(k, c);
        a->fd = wd;
        a->fflags = c->fflags;
        a->udata = c->udata;
        a->flags = c->flags & (EV_ONESHOT | EV_CLEAR | EV_DISPATCH);
        return 0;
    }
    case EVFILT_MACHPORT: {
        struct aux *a = aux_find(k, EVFILT_MACHPORT, c->ident);
        if (c->flags & EV_DELETE) {
            if (!a) return ENOENT;
            aux_remove(k, a);
            return 0;
        }
        if (!a && !(c->flags & EV_ADD)) return ENOENT;
        if (c->flags & EV_ADD) {
            int fd = dx_mach_poll_fd((uint32_t)c->ident);
            if (fd < 0) return ENOTSUP;
            if (!a) a = aux_new(k, c);
            else mach_unwatch(k, a); /* the name may be another port by now */
            a->fd = fd;
            a->flags = c->flags & (EV_ONESHOT | EV_CLEAR | EV_DISPATCH);
            a->udata = c->udata;
            a->fflags = c->fflags;
            a->ext[0] = c->ext[0];
            a->ext[1] = c->ext[1];
        }
        if (c->flags & (EV_ADD | EV_ENABLE)) a->disabled = 0;
        if (c->flags & EV_DISABLE) a->disabled = 1;
        return mach_sync(k, a);
    }
    }
    dx_log(1, "kevent: unsupported filter %d", c->filter);
    return EINVAL;
}

static void push(struct kq *k, const struct d_kevent64 *ev) {
    if (k->npending == k->cap_pending) {
        k->cap_pending = k->cap_pending ? k->cap_pending * 2 : 32;
        k->pending = realloc(k->pending, k->cap_pending * sizeof *k->pending);
    }
    k->pending[k->npending++] = *ev;
}

static void after_delivery(struct half *h) {
    if (h->flags & EV_ONESHOT) memset(h, 0, sizeof *h);
    else if (h->flags & EV_DISPATCH) h->disabled = 1;
}

/* Translate one epoll event into pending kevents. Caller holds the lock. */
static void translate(struct kq *k, const struct epoll_event *ee) {
    int tag = (int)(ee->data.u64 >> 56);
    int id = (int)(uint32_t)ee->data.u64;
    struct d_kevent64 out;
    memset(&out, 0, sizeof out);
    switch (tag) {
    case TAG_FD: {
        if (id >= k->nfds) return;
        struct fdent *e = &k->fds[id];
        int changed = 0;
        int eof = (ee->events & (EPOLLHUP | EPOLLRDHUP | EPOLLERR)) != 0;
        if ((ee->events & (EPOLLIN | EPOLLHUP | EPOLLRDHUP | EPOLLERR)) && e->r.registered && !e->r.disabled) {
            int avail = 0;
            if (ioctl(id, FIONREAD, &avail) < 0) avail = 0;
            out.ident = id;
            out.filter = EVFILT_READ;
            out.flags = EV_ADD | e->r.flags | (eof ? EV_EOF : 0);
            out.data = avail ? avail : ((ee->events & EPOLLIN) ? 1 : 0);
            out.udata = e->r.udata;
            if (ee->events & EPOLLERR) {
                int soerr = 0;
                socklen_t sl = sizeof soerr;
                if (getsockopt(id, SOL_SOCKET, SO_ERROR, &soerr, &sl) == 0)
                    out.fflags = dx_errno_to_darwin(soerr);
            }
            push(k, &out);
            if (e->r.flags & (EV_ONESHOT | EV_DISPATCH)) { after_delivery(&e->r); changed = 1; }
        }
        if ((ee->events & (EPOLLOUT | EPOLLHUP | EPOLLERR)) && e->w.registered && !e->w.disabled) {
            memset(&out, 0, sizeof out);
            int weof = (ee->events & (EPOLLHUP | EPOLLERR)) != 0;
            out.ident = id;
            out.filter = EVFILT_WRITE;
            out.flags = EV_ADD | e->w.flags | (weof ? EV_EOF : 0);
            out.data = 65536;
            out.udata = e->w.udata;
            push(k, &out);
            if (e->w.flags & (EV_ONESHOT | EV_DISPATCH)) { after_delivery(&e->w); changed = 1; }
        }
        if (changed) fd_sync(k, id, e);
        break;
    }
    case TAG_USER: {
        int still = 0;
        for (struct aux *a = k->aux, *next; a; a = next) {
            next = a->next;
            if (a->kind != EVFILT_USER || !a->triggered || a->disabled) continue;
            out.ident = a->ident;
            out.filter = EVFILT_USER;
            out.flags = EV_ADD | a->flags;
            out.fflags = a->fflags;
            out.udata = a->udata;
            push(k, &out);
            if (a->flags & EV_ONESHOT) aux_remove(k, a);
            else if (a->flags & (EV_CLEAR | EV_DISPATCH)) {
                a->triggered = 0;
                if (a->flags & EV_DISPATCH) a->disabled = 1;
            } else still = 1;
        }
        if (!still) {
            uint64_t v;
            ssize_t r = read(k->userfd, &v, sizeof v);
            (void)r;
        }
        break;
    }
    case TAG_SIGNAL_PENDING: {
        struct aux *a = aux_by_id(k, EVFILT_SIGNAL, id);
        if (a && !__atomic_exchange_n(&signal_slots[a->ext[0]].pending, 1, __ATOMIC_ACQ_REL)) signal_count((int)a->ext[0]);
        break;
    }
    case TAG_SIGNAL:
    case TAG_TIMER: {
        int filter = tag == TAG_SIGNAL ? EVFILT_SIGNAL : EVFILT_TIMER;
        struct aux *a = aux_by_id(k, filter, id);
        if (!a) return;
        uint64_t n = 0;
        if (read(a->fd, &n, sizeof n) != sizeof n || !n) return;
        if (a->disabled) return;
        out.ident = a->ident;
        out.filter = (int16_t)filter;
        out.flags = EV_ADD | a->flags;
        out.data = (intptr_t)n;
        out.udata = a->udata;
        push(k, &out);
        if (a->flags & EV_ONESHOT) aux_remove(k, a);
        else if (a->flags & EV_DISPATCH) {
            a->disabled = 1;
            if (filter == EVFILT_SIGNAL) signal_report(k, a, 0);
        }
        break;
    }
    case TAG_MACH: {
        struct aux *a = aux_by_id(k, EVFILT_MACHPORT, id);
        if (!a || a->disabled) return;
        out.ident = a->ident;
        out.filter = EVFILT_MACHPORT;
        out.flags = EV_ADD | a->flags;
        out.udata = a->udata;
        if (a->fflags & MACH_RCV_MSG) { /* receive here, as the kernel would */
            int r = dx_mach_msg((void *)a->ext[0], (int)a->fflags | MACH_RCV_TIMEOUT, 0, (uint32_t)a->ext[1],
                                (uint32_t)a->ident, 0, 0);
            if (r == MACH_RCV_TIMED_OUT) return; /* someone else took it */
            const uint32_t *header = (void *)a->ext[0];
            out.fflags = (uint32_t)r;
            out.data = a->ext[1] >= 24 ? header[3] : 0; /* msgh_local_port */
            out.ext[0] = a->ext[0];
            out.ext[1] = a->ext[1] >= 24 ? header[1] : 0; /* msgh_size */
        } else {
            out.data = dx_mach_ready_port((uint32_t)a->ident);
            if (!out.data) { /* taken already, or the port is gone */
                if (ee->events & (EPOLLHUP | EPOLLERR)) aux_remove(k, a);
                return;
            }
        }
        push(k, &out);
        if (a->flags & EV_ONESHOT) aux_remove(k, a);
        else if (a->flags & EV_DISPATCH) {
            a->disabled = 1;
            mach_sync(k, a);
        }
        break;
    }
    case TAG_PROC: {
        struct aux *a = aux_by_id(k, EVFILT_PROC, id);
        if (!a) return;
        out.ident = a->ident;
        out.filter = EVFILT_PROC;
        out.flags = EV_ADD | EV_EOF | a->flags;
        out.fflags = NOTE_EXIT;
        if (a->fflags & NOTE_EXITSTATUS) {
            siginfo_t si;
            memset(&si, 0, sizeof si);
            if (waitid(P_PID, (id_t)a->ident, &si, WEXITED | WNOHANG | WNOWAIT) == 0 && si.si_pid) {
                int st = si.si_code == CLD_EXITED ? (si.si_status & 0xff) << 8
                                                  : dx_sig_from_host(si.si_status);
                out.data = st;
                out.fflags |= NOTE_EXITSTATUS;
            }
        }
        out.udata = a->udata;
        push(k, &out);
        aux_remove(k, a);
        break;
    }
    case TAG_VNODE: {
        char buf[4096] __attribute__((aligned(8)));
        ssize_t n;
        while ((n = read(k->inofd, buf, sizeof buf)) > 0) {
            for (char *p = buf; p < buf + n;) {
                struct inotify_event *ie = (void *)p;
                p += sizeof *ie + ie->len;
                struct aux *a = NULL;
                for (struct aux *x = k->aux; x; x = x->next)
                    if (x->kind == EVFILT_VNODE && x->fd == ie->wd) a = x;
                if (!a || a->disabled) continue;
                uint32_t note = 0;
                if (ie->mask & IN_DELETE_SELF) note |= NOTE_DELETE;
                if (ie->mask & IN_MOVE_SELF) note |= NOTE_RENAME;
                if (ie->mask & IN_MODIFY) note |= NOTE_WRITE | NOTE_EXTEND;
                if (ie->mask & (IN_CREATE | IN_DELETE | IN_MOVED_FROM | IN_MOVED_TO)) {
                    note |= NOTE_WRITE;
                    if (ie->mask & IN_ISDIR) note |= NOTE_LINK;
                }
                if (ie->mask & IN_ATTRIB) {
                    struct stat st;
                    note |= NOTE_ATTRIB;
                    if (fstat((int)a->ident, &st) == 0 && st.st_nlink == 0) note |= NOTE_DELETE;
                }
                note &= a->fflags;
                if (!note) continue;
                memset(&out, 0, sizeof out);
                out.ident = a->ident;
                out.filter = EVFILT_VNODE;
                out.flags = EV_ADD | a->flags;
                out.fflags = note;
                out.udata = a->udata;
                push(k, &out);
                if (a->flags & EV_ONESHOT) aux_remove(k, a);
                else if (a->flags & EV_DISPATCH) a->disabled = 1;
            }
        }
        break;
    }
    }
}

static int take_pending(struct kq *k, struct d_kevent64 *out, int room) {
    int n = k->npending < room ? k->npending : room;
    if (n > 0) {
        memcpy(out, k->pending, n * sizeof *out);
        memmove(k->pending, k->pending + n, (k->npending - n) * sizeof *out);
        k->npending -= n;
    }
    return n;
}

static int wait_events(int kqfd, const struct d_kevent64 *changes, int nchanges, struct d_kevent64 *events,
                    int nevents, const struct timespec *timeout) {
    struct kq *k = kq_get(kqfd);
    if (!k) {
        dx_set_errno(9); /* EBADF */
        return -1;
    }
    int nout = 0;
    pthread_mutex_lock(&k->lock);
    for (int i = 0; i < nchanges; i++) {
        int err = apply(k, &changes[i]);
        if (err || (changes[i].flags & EV_RECEIPT)) {
            if (nout < nevents) {
                events[nout] = changes[i];
                events[nout].flags = EV_ERROR;
                events[nout].data = dx_errno_to_darwin(err);
                nout++;
            } else if (err) {
                pthread_mutex_unlock(&k->lock);
                kq_release(k);
                dx_set_errno(dx_errno_to_darwin(err));
                return -1;
            }
        }
    }
    if (nout || nevents <= 0) {
        pthread_mutex_unlock(&k->lock);
        kq_release(k);
        return nout;
    }
    nout = take_pending(k, events, nevents);
    pthread_mutex_unlock(&k->lock);
    if (nout) {
        kq_release(k);
        return nout;
    }

    struct timespec deadline;
    if (timeout) {
        clock_gettime(CLOCK_MONOTONIC, &deadline);
        deadline.tv_sec += timeout->tv_sec;
        deadline.tv_nsec += timeout->tv_nsec;
        if (deadline.tv_nsec >= 1000000000L) {
            deadline.tv_sec++;
            deadline.tv_nsec -= 1000000000L;
        }
    }
    for (;;) {
        struct epoll_event evs[64];
        int max = nevents < 64 ? nevents : 64;
        struct timespec left, *lp = NULL;
        if (timeout) {
            struct timespec now;
            clock_gettime(CLOCK_MONOTONIC, &now);
            left.tv_sec = deadline.tv_sec - now.tv_sec;
            left.tv_nsec = deadline.tv_nsec - now.tv_nsec;
            if (left.tv_nsec < 0) {
                left.tv_sec--;
                left.tv_nsec += 1000000000L;
            }
            if (left.tv_sec < 0) left.tv_sec = left.tv_nsec = 0;
            lp = &left;
        }
        int n = (int)syscall(SYS_epoll_pwait2, k->epfd, evs, max, lp, NULL, 0);
        if (n < 0 && errno == ENOSYS) {
            int ms = -1;
            if (lp) {
                int64_t m = (int64_t)lp->tv_sec * 1000 + (lp->tv_nsec + 999999) / 1000000;
                ms = m > INT32_MAX ? INT32_MAX : (m < 0 ? 0 : (int)m);
            }
            n = epoll_wait(k->epfd, evs, max, ms);
        }
        if (n < 0) {
            int e = errno;
            kq_release(k);
            dx_set_errno(dx_errno_to_darwin(e));
            return -1;
        }
        pthread_mutex_lock(&k->lock);
        for (int i = 0; i < n; i++) translate(k, &evs[i]);
        nout = take_pending(k, events, nevents);
        pthread_mutex_unlock(&k->lock);
        if (nout) {
            kq_release(k);
            return nout;
        }
        if (n == 0) {
            kq_release(k);
            return 0; /* timed out */
        }
        /* events were consumed without producing output (stale); wait again */
        if (timeout && left.tv_sec == 0 && left.tv_nsec == 0) {
            kq_release(k);
            return 0;
        }
    }
}

static int d_kevent(int kqfd, const struct d_kevent *changes, int nchanges, struct d_kevent *events, int nevents,
                    const struct timespec *timeout) {
    struct d_kevent64 ch_stack[64], ev_stack[64];
    struct d_kevent64 *ch = NULL, *ev = NULL;
    if (nchanges > 0) ch = nchanges <= 64 ? ch_stack : malloc((size_t)nchanges * sizeof *ch);
    if (nevents > 0) ev = nevents <= 64 ? ev_stack : malloc((size_t)nevents * sizeof *ev);
    int n = -1;
    if ((nchanges > 0 && !ch) || (nevents > 0 && !ev)) dx_set_errno(12); /* ENOMEM */
    else {
        for (int i = 0; i < nchanges; i++)
            ch[i] = (struct d_kevent64){changes[i].ident, changes[i].filter, changes[i].flags, changes[i].fflags,
                                        changes[i].data, changes[i].udata, {0, 0}};
        n = wait_events(kqfd, ch, nchanges, ev, nevents, timeout);
        for (int i = 0; i < n; i++)
            events[i] = (struct d_kevent){ev[i].ident, ev[i].filter, ev[i].flags, ev[i].fflags, ev[i].data, ev[i].udata};
    }
    if (ch != ch_stack) free(ch);
    if (ev != ev_stack) free(ev);
    return n;
}
DX_FN(kevent);
#define KEVENT_FLAG_IMMEDIATE 0x1
static int d_kevent64(int kqfd, const struct d_kevent64 *changes, int nchanges, struct d_kevent64 *events,
                      int nevents, unsigned flags, const struct timespec *timeout) {
    static const struct timespec now = {0, 0};
    return wait_events(kqfd, changes, nchanges, events, nevents, flags & KEVENT_FLAG_IMMEDIATE ? &now : timeout);
}
DX_FN(kevent64);
