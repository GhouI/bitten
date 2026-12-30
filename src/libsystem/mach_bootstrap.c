/* Bootstrap names, and the thread that answers lookups and notices ports
 * dying (bootstrap_*, mach_port_request_notification). */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdlib.h>
#include <sys/epoll.h>
#include <sys/socket.h>
#include <sys/un.h>

#include "mach_ipc.h"

struct watch {
    struct watch *next;
    enum { WATCH_DEATH, WATCH_SERVICE } what;
    int fd;           /* the send right's descriptor, or the listening socket */
    uint32_t name;    /* the watched right */
    int notify;       /* where the notification goes, or the service's send end */
    uint64_t id;      /* the service's port */
    char service[128];
};
static pthread_mutex_t watch_lock = PTHREAD_MUTEX_INITIALIZER;
static struct watch *watches;
static int watch_epoll = -1;

static void answer_lookup(struct watch *s) {
    int c = accept4(s->fd, NULL, NULL, SOCK_CLOEXEC);
    if (c < 0) return;
    struct ucred cred;
    socklen_t len = sizeof cred;
    if (getsockopt(c, SOL_SOCKET, SO_PEERCRED, &cred, &len) == 0 && (cred.uid == getuid() || cred.uid == 0)) {
        struct wire_right r = {.type = MOVE_SEND, .kind = PORT_QUEUE, .fds = 1, .id = s->id};
        struct iovec v = {&r, sizeof r};
        char control[CMSG_SPACE(sizeof(int))] __attribute__((aligned(8)));
        struct msghdr mh = {.msg_iov = &v, .msg_iovlen = 1, .msg_control = control, .msg_controllen = sizeof control};
        struct cmsghdr *m = CMSG_FIRSTHDR(&mh);
        m->cmsg_level = SOL_SOCKET;
        m->cmsg_type = SCM_RIGHTS;
        m->cmsg_len = CMSG_LEN(sizeof(int));
        memcpy(CMSG_DATA(m), &s->notify, sizeof(int));
        sendmsg(c, &mh, MSG_NOSIGNAL);
    }
    close(c);
}
static void unlink_watch(struct watch *w) { /* watch_lock held */
    for (struct watch **pp = &watches; *pp; pp = &(*pp)->next)
        if (*pp == w) {
            *pp = w->next;
            break;
        }
    epoll_ctl(watch_epoll, EPOLL_CTL_DEL, w->fd, NULL);
    close(w->fd);
    if (w->notify >= 0) close(w->notify);
    free(w);
}
static void *watcher(void *unused) {
    pthread_setname_np(pthread_self(), "mach-watch");
    for (;;) {
        struct epoll_event ev[16];
        int n = epoll_wait(watch_epoll, ev, 16, -1);
        for (int i = 0; i < n; i++) {
            pthread_mutex_lock(&watch_lock);
            struct watch *w = watches;
            while (w && w != ev[i].data.ptr) w = w->next;
            if (w && w->what == WATCH_SERVICE) {
                if (dx_mach_peer_gone(w->notify)) unlink_watch(w); /* the receive right is gone */
                else answer_lookup(w);
            } else if (w) {
                /* The notification carries a reference to the dead name. */
                pthread_mutex_lock(&dx_mach_table_lock);
                struct port *p = dx_mach_find(w->name);
                if (p) dx_mach_check_dead(p);
                if (p && p->dead) p->sends++;
                pthread_mutex_unlock(&dx_mach_table_lock);
                if (p) dx_mach_notify_through(w->notify, NOTIFY_DEAD_NAME, w->name);
                unlink_watch(w);
            }
            pthread_mutex_unlock(&watch_lock);
        }
    }
    return NULL;
}
static bool add_watch(struct watch *w, uint32_t events) { /* watch_lock held */
    if (watch_epoll < 0) {
        watch_epoll = dx_mach_high_fd(epoll_create1(EPOLL_CLOEXEC));
        pthread_t t;
        pthread_attr_t a;
        pthread_attr_init(&a);
        pthread_attr_setdetachstate(&a, PTHREAD_CREATE_DETACHED);
        sigset_t all, old;
        sigfillset(&all);
        pthread_sigmask(SIG_SETMASK, &all, &old);
        int e = pthread_create(&t, &a, watcher, NULL);
        pthread_sigmask(SIG_SETMASK, &old, NULL);
        pthread_attr_destroy(&a);
        if (e) return false;
    }
    w->next = watches;
    watches = w;
    struct epoll_event ev = {.events = events, .data.ptr = w};
    return epoll_ctl(watch_epoll, EPOLL_CTL_ADD, w->fd, &ev) == 0;
}

static int d_mach_port_request_notification(uint32_t task, uint32_t name, int id, uint32_t sync, uint32_t notify,
                                            uint32_t disposition, uint32_t *previous) {
    if (previous) *previous = 0;
    if (task != TASK_SELF) return KERN_NOT_SUPPORTED;
    if (id != NOTIFY_DEAD_NAME) return KERN_SUCCESS; /* see the top of the file */
    pthread_mutex_lock(&watch_lock);
    for (struct watch *w = watches, *next; w; w = next) { /* a new request replaces the old one */
        next = w->next;
        if (w->what == WATCH_DEATH && w->name == name) unlink_watch(w);
    }
    int result = KERN_SUCCESS;
    pthread_mutex_lock(&dx_mach_table_lock);
    struct port *p = dx_mach_find(name), *to = dx_mach_find(notify);
    struct watch *w = NULL;
    if (!dx_mach_in_table(name)) result = KERN_SUCCESS;
    else if (!p) result = KERN_INVALID_NAME;
    else if (p->kind != PORT_QUEUE || p->sfd < 0) result = KERN_SUCCESS;
    else if (notify && (!to || to->sfd < 0)) result = KERN_INVALID_CAPABILITY;
    else if (notify && (w = calloc(1, sizeof *w))) {
        w->what = WATCH_DEATH;
        w->name = name;
        w->fd = fcntl(p->sfd, F_DUPFD_CLOEXEC, FD_FLOOR);
        w->notify = fcntl(to->sfd, F_DUPFD_CLOEXEC, FD_FLOOR);
        if (disposition == MOVE_SEND_ONCE) dx_mach_consume(to, MOVE_SEND_ONCE);
    }
    pthread_mutex_unlock(&dx_mach_table_lock);
    if (w && !add_watch(w, 0)) {
        unlink_watch(w);
        result = KERN_RESOURCE_SHORTAGE;
    }
    pthread_mutex_unlock(&watch_lock);
    return result;
}
DX_FN(mach_port_request_notification);

/* ---- bootstrap ------------------------------------------------------------------------- */

#define BOOTSTRAP_NOT_PRIVILEGED 1100
#define BOOTSTRAP_NAME_IN_USE 1101
#define BOOTSTRAP_UNKNOWN_SERVICE 1102
#define BOOTSTRAP_NO_MEMORY 1105
static uint32_t d_bootstrap_port = BOOTSTRAP_NAME;
DX_EXPORT("_bootstrap_port", &d_bootstrap_port);

static socklen_t service_address(const char *service, struct sockaddr_un *a) {
    uint64_t h = 1469598103934665603ULL;
    for (const char *s = service; *s; s++) h = (h ^ (uint8_t)*s) * 1099511628211ULL;
    memset(a, 0, sizeof *a);
    a->sun_family = AF_UNIX;
    int n = snprintf(a->sun_path + 1, sizeof a->sun_path - 1, "bitten/bootstrap/%u/%016llx/%.40s", getuid(),
                     (unsigned long long)h, service);
    return (socklen_t)(offsetof(struct sockaddr_un, sun_path) + 1 + (size_t)n);
}
static int publish(const char *service, uint32_t name) {
    struct watch *w = calloc(1, sizeof *w);
    if (!w) return BOOTSTRAP_NO_MEMORY;
    struct sockaddr_un a;
    socklen_t len = service_address(service, &a);
    w->what = WATCH_SERVICE;
    w->notify = -1;
    w->fd = dx_mach_high_fd(socket(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC, 0));
    snprintf(w->service, sizeof w->service, "%s", service);
    if (w->fd < 0 || bind(w->fd, (struct sockaddr *)&a, len) < 0 || listen(w->fd, 64) < 0) {
        if (w->fd >= 0) close(w->fd);
        free(w);
        return BOOTSTRAP_NAME_IN_USE;
    }
    pthread_mutex_lock(&dx_mach_table_lock);
    struct port *p = dx_mach_find(name);
    if (p && p->sfd >= 0) {
        w->notify = fcntl(p->sfd, F_DUPFD_CLOEXEC, FD_FLOOR);
        w->id = p->id;
    }
    pthread_mutex_unlock(&dx_mach_table_lock);
    pthread_mutex_lock(&watch_lock);
    bool ok = w->notify >= 0 && add_watch(w, EPOLLIN);
    if (!ok) unlink_watch(w);
    pthread_mutex_unlock(&watch_lock);
    return ok ? KERN_SUCCESS : BOOTSTRAP_NO_MEMORY;
}
static int d_bootstrap_check_in(uint32_t bp, const char *service, uint32_t *name) {
    int r = d_mach_port_allocate(TASK_SELF, RIGHT_RECEIVE, name);
    if (r) return r;
    r = publish(service, *name);
    if (r) {
        dx_mach_mod_refs(*name, RIGHT_RECEIVE, -1);
        *name = 0;
    }
    return r;
}
DX_FN(bootstrap_check_in);
static int d_bootstrap_register(uint32_t bp, const char *service, uint32_t name) { return publish(service, name); }
DX_FN(bootstrap_register);
static int d_bootstrap_not_privileged(uint32_t bp) { return BOOTSTRAP_NOT_PRIVILEGED; }
DX_EXPORT("_bootstrap_create_server", d_bootstrap_not_privileged);
DX_EXPORT("_bootstrap_create_service", d_bootstrap_not_privileged);
DX_EXPORT("_bootstrap_subset", d_bootstrap_not_privileged);
static int d_bootstrap_look_up(uint32_t bp, const char *service, uint32_t *name) {
    *name = 0;
    struct sockaddr_un a;
    socklen_t len = service_address(service, &a);
    int fd = socket(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC, 0);
    if (fd < 0) return BOOTSTRAP_NO_MEMORY;
    int result = BOOTSTRAP_UNKNOWN_SERVICE;
    struct ucred cred; /* the name says whose service this is; make sure */
    socklen_t cred_len = sizeof cred;
    if (connect(fd, (struct sockaddr *)&a, len) == 0 &&
        getsockopt(fd, SOL_SOCKET, SO_PEERCRED, &cred, &cred_len) == 0 && (cred.uid == getuid() || !cred.uid)) {
        struct wire_right r;
        struct iovec v = {&r, sizeof r};
        char control[CMSG_SPACE(sizeof(int))] __attribute__((aligned(8)));
        struct msghdr mh = {.msg_iov = &v, .msg_iovlen = 1, .msg_control = control, .msg_controllen = sizeof control};
        ssize_t n;
        do n = recvmsg(fd, &mh, MSG_CMSG_CLOEXEC); while (n < 0 && errno == EINTR);
        struct cmsghdr *m = n == sizeof r ? CMSG_FIRSTHDR(&mh) : NULL;
        if (m && m->cmsg_type == SCM_RIGHTS && r.fds == 1) {
            int sfd;
            memcpy(&sfd, CMSG_DATA(m), sizeof sfd);
            pthread_mutex_lock(&dx_mach_table_lock);
            *name = dx_mach_enter_right(&r, &sfd);
            pthread_mutex_unlock(&dx_mach_table_lock);
            if (*name) result = KERN_SUCCESS;
        }
    }
    close(fd);
    DX_TRACE("bootstrap_look_up %s: %d", service, result);
    return result;
}
DX_FN(bootstrap_look_up);
static const char *d_bootstrap_strerror(int r) {
    switch (r) {
    case 0: return "success";
    case BOOTSTRAP_NOT_PRIVILEGED: return "Permission denied";
    case BOOTSTRAP_NAME_IN_USE: return "Service name already exists";
    case BOOTSTRAP_UNKNOWN_SERVICE: return "Unknown service name";
    case 1103: return "Service is already active";
    case BOOTSTRAP_NO_MEMORY: return "Out of memory";
    }
    return "unknown bootstrap error";
}
DX_FN(bootstrap_strerror);
