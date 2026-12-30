/* Mach messages: rights and memory put on a socket and taken off it again
 * (mach_msg*). How ports work is described in mach_ipc.c. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdlib.h>
#include <sys/epoll.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/uio.h>
#include <sys/un.h>
#include <unistd.h>

#include "mach_ipc.h"

#define INLINE_LIMIT 32768
#define MAX_FDS 253

struct taken { /* what sending consumes once it has succeeded */
    uint32_t name;
    uint8_t disposition;
};

static bool out_reserve(struct outgoing *o, unsigned more) {
    if (o->nrights + more <= o->cap) return true;
    unsigned cap = o->cap ? o->cap : 16;
    while (cap < o->nrights + more) cap *= 2;
    struct wire_right *r = realloc(o->rights, cap * sizeof *r);
    if (!r) return false;
    o->rights = r;
    int *f = realloc(o->fds, RIGHT_FDS * cap * sizeof *f);
    if (!f) return false;
    o->fds = f;
    o->cap = cap;
    return true;
}
void dx_mach_out_free(struct outgoing *o) {
    for (unsigned i = 0; i < o->nfds; i++) close(o->fds[i]);
    free(o->fds);
    free(o->rights);
}
static void out_fd(struct outgoing *o, struct wire_right *w, int fd) {
    int d = fcntl(fd, F_DUPFD_CLOEXEC, FD_FLOOR);
    if (d < 0) d = fcntl(fd, F_DUPFD_CLOEXEC, 0);
    if (d < 0) return;
    o->fds[o->nfds++] = d;
    w->fds++;
}

/* Describe the right `disposition` takes from `name`. table_lock held. */
int dx_mach_out_right(struct outgoing *o, uint32_t name, uint32_t disposition) {
    if (!out_reserve(o, 1)) return MACH_SEND_NO_BUFFER;
    struct wire_right *w = &o->rights[o->nrights];
    memset(w, 0, sizeof *w);
    w->type = disposition == MOVE_RECEIVE ? MOVE_RECEIVE
              : disposition == MOVE_SEND_ONCE || disposition == MAKE_SEND_ONCE ? MOVE_SEND_ONCE : MOVE_SEND;
    if (disposition < MOVE_RECEIVE || disposition > MAKE_SEND_ONCE) return MACH_SEND_INVALID_TYPE;
    if (!name || name == ~0u) {
        w->type = 0;
        w->dead = name != 0;
        o->nrights++;
        return 0;
    }
    if (!dx_mach_in_table(name)) { /* names that stand for kernel objects */
        w->kind = name == TASK_SELF ? PORT_TASK : name == HOST_SELF ? PORT_HOST
                  : name == BOOTSTRAP_NAME ? PORT_NULL_OBJECT : PORT_THREAD;
        w->a = getpid();
        w->b = name;
        int service = name == TASK_SELF ? dx_mach_task_service() : -1;
        if (service >= 0) out_fd(o, w, service);
        o->nrights++;
        return 0;
    }
    struct port *p = dx_mach_find(name);
    if (!p || p->kind == PORT_SET) return MACH_SEND_INVALID_RIGHT;
    if (p->kind != PORT_QUEUE) {
        w->kind = p->kind;
        w->a = p->object.a;
        w->b = p->object.b;
        w->c = p->object.c;
        if (p->object.fd >= 0) out_fd(o, w, p->object.fd);
        o->nrights++;
        return 0;
    }
    dx_mach_check_dead(p);
    if (p->dead) {
        if (disposition != MOVE_SEND && disposition != COPY_SEND && disposition != MOVE_SEND_ONCE)
            return MACH_SEND_INVALID_RIGHT;
        w->type = 0;
        w->dead = 1;
        o->nrights++;
        return 0;
    }
    bool ok = disposition == MOVE_RECEIVE || disposition == MAKE_SEND || disposition == MAKE_SEND_ONCE ? p->receive
              : disposition == MOVE_SEND_ONCE ? p->once : p->sends > 0 && !p->once;
    if (!ok) return MACH_SEND_INVALID_RIGHT;
    w->id = p->id;
    if (disposition == MOVE_RECEIVE) out_fd(o, w, p->rfd);
    out_fd(o, w, p->sfd);
    if (w->fds != (disposition == MOVE_RECEIVE ? 2u : 1u)) return MACH_SEND_NO_BUFFER;
    int sender = disposition == MAKE_SEND ? dx_mach_new_sender(p) : -1;
    p->mscount += disposition == MAKE_SEND;
    if (sender >= 0) {
        o->fds[o->nfds++] = sender;
        w->fds++;
    } else if (disposition == MOVE_RECEIVE && p->idle >= 0) out_fd(o, w, p->idle);
    else if ((disposition == MOVE_SEND || disposition == COPY_SEND) && p->hold >= 0) out_fd(o, w, p->hold);
    o->nrights++;
    return 0;
}

/* Drop one reference of a right; the name goes when nothing is left. */
void dx_mach_consume(struct port *p, uint32_t disposition) { /* table_lock held */
    if (disposition == MOVE_RECEIVE) {
        p->receive = false;
        if (p->rfd >= 0) {
            close(p->rfd);
            p->rfd = -1;
        }
        if (p->idle >= 0) close(p->idle);
        p->idle = -1;
        p->mscount = 0;
    } else if (disposition == MOVE_SEND || disposition == MOVE_SEND_ONCE) {
        if (p->sends) p->sends--;
        dx_mach_sends_changed(p);
    } else return;
    if (!p->receive && !p->sends && p->kind != PORT_SET) dx_mach_remove_name(p);
}

/* ---- sending ------------------------------------------------------------------- */

static int64_t now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (int64_t)ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}

/* One packet to `sfd`. Returns a mach_msg result. */
int dx_mach_transmit(int sfd, struct wire *w, struct outgoing *o, struct iovec *data, int ndata, size_t bytes,
                     bool timed, uint32_t timeout) {
    struct iovec iov[2 + 34];
    struct iovec *v = iov;
    int nv = 0, file = -1, result = 0;
    size_t rights = o->nrights * sizeof *o->rights;
    int fds[MAX_FDS];
    unsigned nfds = 0;
    if (o->nfds + 1 > MAX_FDS) return MACH_SEND_NO_BUFFER;
    w->in_file = bytes + rights > INLINE_LIMIT || ndata > 34;
    v[nv++] = (struct iovec){w, sizeof *w};
    if (w->in_file) {
        file = memfd_create("mach_msg", MFD_CLOEXEC);
        if (file < 0) return MACH_SEND_NO_BUFFER;
        struct iovec r = {o->rights, rights};
        bool ok = writev(file, &r, 1) == (ssize_t)rights;
        for (int i = 0; ok && i < ndata; i++) {
            const char *p = data[i].iov_base;
            for (size_t left = data[i].iov_len; left;) {
                ssize_t n = write(file, p, left);
                if (n <= 0) { ok = false; break; }
                p += n;
                left -= (size_t)n;
            }
        }
        if (!ok) {
            close(file);
            return errno == EFAULT ? MACH_SEND_INVALID_MEMORY : MACH_SEND_NO_BUFFER;
        }
        fds[nfds++] = file;
    } else {
        v[nv++] = (struct iovec){o->rights, rights};
        for (int i = 0; i < ndata; i++) v[nv++] = data[i];
    }
    memcpy(fds + nfds, o->fds, o->nfds * sizeof *fds);
    nfds += o->nfds;

    char control[CMSG_SPACE(MAX_FDS * sizeof(int))] __attribute__((aligned(8)));
    struct msghdr mh = {.msg_iov = v, .msg_iovlen = (size_t)nv};
    if (nfds) {
        mh.msg_control = control;
        mh.msg_controllen = CMSG_SPACE(nfds * sizeof(int));
        struct cmsghdr *c = CMSG_FIRSTHDR(&mh);
        c->cmsg_level = SOL_SOCKET;
        c->cmsg_type = SCM_RIGHTS;
        c->cmsg_len = CMSG_LEN(nfds * sizeof(int));
        memcpy(CMSG_DATA(c), fds, nfds * sizeof(int));
    }
    int64_t deadline = now_ms() + timeout;
    for (;;) {
        ssize_t n = sendmsg(sfd, &mh, MSG_DONTWAIT | MSG_NOSIGNAL);
        if (n >= 0) break;
        if (errno == EINTR) continue;
        if (errno != EAGAIN) {
            result = errno == EPIPE || errno == ECONNRESET ? MACH_SEND_INVALID_DEST
                     : errno == EFAULT ? MACH_SEND_INVALID_MEMORY : MACH_SEND_NO_BUFFER;
            if (result == MACH_SEND_NO_BUFFER) dx_log(1, "mach_msg: send failed: %s", strerror(errno));
            break;
        }
        int wait = -1;
        if (timed) {
            int64_t left = deadline - now_ms();
            if (left <= 0) {
                result = MACH_SEND_TIMED_OUT;
                break;
            }
            wait = left > 1000000 ? 1000000 : (int)left;
        }
        struct pollfd pf = {.fd = sfd, .events = POLLOUT};
        poll(&pf, 1, wait);
    }
    if (file >= 0) close(file);
    return result;
}

void dx_mach_fill_sender(struct wire *w) {
    w->pid = getpid();
    w->uid = getuid();
    w->gid = getgid();
}

/* A send that times out gives the message back: what it copied or made is now
 * the sender's to move, and out-of-line data is a copy of its own, so the same
 * message can be sent again after the original is gone. Moved rights and memory
 * have not left. table_lock held. */
static uint32_t give_back_right(struct outgoing *o, unsigned right, unsigned *fd, uint32_t name, uint8_t *disposition) {
    const struct wire_right *w = &o->rights[right];
    unsigned at = *fd;
    *fd += w->fds;
    if (*disposition < COPY_SEND) return name;
    *disposition = w->type == MOVE_SEND_ONCE ? MOVE_SEND_ONCE : MOVE_SEND;
    name = dx_mach_enter_right(w, o->fds + at);
    while (at < *fd) o->fds[at++] = -1;
    return name;
}
static int give_back(struct mach_header *h, struct outgoing *o, uint32_t ndesc) {
    int result = MACH_SEND_TIMED_OUT;
    uint8_t remote = h->bits & 0x1f, local = h->bits >> 8 & 0x1f;
    struct outgoing dest = {0};
    unsigned fd = 0, next = 0;
    if (!dx_mach_out_right(&dest, h->remote, remote)) h->remote = give_back_right(&dest, 0, &fd, h->remote, &remote);
    dx_mach_out_free(&dest);
    fd = 0;
    if (local) h->local = give_back_right(o, 0, &fd, h->local, &local);
    next++;
    h->bits = (h->bits & ~0x1f1fu) | remote | (uint32_t)local << 8;
    char *at = (char *)(h + 1) + 4;
    for (uint32_t i = 0; i < ndesc; i++) {
        uint8_t type = (uint8_t)at[11];
        if (type == DESC_PORT) {
            struct port_descriptor *d = (void *)at;
            d->name = give_back_right(o, next++, &fd, d->name, &d->disposition);
            at += sizeof *d;
            continue;
        }
        if (type == DESC_GUARDED) {
            struct guarded_descriptor *d = (void *)at;
            d->name = give_back_right(o, next++, &fd, d->name, &d->disposition);
            at += sizeof *d;
            continue;
        }
        struct ool_descriptor *d = (void *)at;
        at += sizeof *d;
        size_t len = type == DESC_OOL_PORTS ? (size_t)d->size * sizeof(uint32_t) : d->size;
        if (len && !d->deallocate) {
            void *mem = mmap(NULL, len, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
            if (mem == MAP_FAILED) {
                result |= MACH_MSG_VM_SPACE;
                for (uint32_t k = 0; type == DESC_OOL_PORTS && k < d->size; k++) fd += o->rights[next++].fds;
                d->address = d->size = 0;
                continue;
            }
            memcpy(mem, (void *)d->address, len);
            d->address = (uintptr_t)mem;
        }
        d->deallocate = 1;
        if (type != DESC_OOL_PORTS) continue;
        uint32_t *names = (void *)d->address;
        uint8_t given = d->disposition;
        for (uint32_t k = 0; k < d->size; k++) {
            given = d->disposition;
            names[k] = give_back_right(o, next++, &fd, names[k], &given);
        }
        d->disposition = given;
    }
    return result;
}

static int send_message(struct mach_header *h, uint32_t size, bool timed, uint32_t timeout) {
    if (size < sizeof *h || (size & 3)) return MACH_SEND_MSG_TOO_SMALL;
    uint32_t remote = h->bits & 0x1f, local = h->bits >> 8 & 0x1f;
    bool complex = h->bits & BITS_COMPLEX;
    uint32_t ndesc = complex && size >= sizeof *h + 4 ? *(uint32_t *)(h + 1) : 0;
    struct outgoing o = {0};
    struct taken few[16], *taken = few;
    unsigned ntaken = 0;
    struct iovec *data = NULL;
    int ndata = 0, result = 0;
    struct wire w = {.body = size};
    size_t bytes = size;
    dx_mach_fill_sender(&w);
    if (ndesc > size / 12) return MACH_SEND_MSG_TOO_SMALL;
    data = malloc((ndesc + 1) * sizeof *data);
    if (!data) return MACH_SEND_NO_BUFFER;
    data[ndata++] = (struct iovec){h, size};
    if (ndesc + 1 > 16 && !(taken = malloc((ndesc + 1) * sizeof *taken))) {
        free(data);
        return MACH_SEND_NO_BUFFER;
    }

    pthread_mutex_lock(&dx_mach_table_lock);
    struct port *dest = NULL;
    struct { uint64_t address; uint32_t size; uint8_t disposition; bool ports, unmap; } *drops = NULL;
    unsigned ndrops = 0;
    if (!h->remote || h->remote == ~0u) result = MACH_SEND_INVALID_DEST;
    else if (!(dest = dx_mach_find(h->remote)) || dest->kind != PORT_QUEUE) result = MACH_SEND_INVALID_DEST;
    if (!result) {
        dx_mach_check_dead(dest);
        bool makes = remote == MAKE_SEND || remote == MAKE_SEND_ONCE;
        if (dest->dead) result = MACH_SEND_INVALID_DEST;
        else if (makes ? !dest->receive : !dest->sends) result = MACH_SEND_INVALID_DEST;
    }
    w.via = remote == MOVE_SEND_ONCE || remote == MAKE_SEND_ONCE ? MOVE_SEND_ONCE : MOVE_SEND;
    if (!result) {
        result = local ? dx_mach_out_right(&o, h->local, local) : dx_mach_out_right(&o, 0, COPY_SEND);
        if (result) result = MACH_SEND_INVALID_REPLY;
        if (local) taken[ntaken++] = (struct taken){h->local, (uint8_t)local};
    }
    char *at = (char *)(h + 1) + 4, *end = (char *)h + size;
    if (!result && ndesc) drops = calloc(ndesc, sizeof *drops);
    for (uint32_t i = 0; i < ndesc && !result; i++) {
        if (at + 12 > end) { result = MACH_SEND_MSG_TOO_SMALL; break; }
        uint8_t type = (uint8_t)at[11];
        if (type != DESC_PORT && at + 16 > end) { result = MACH_SEND_MSG_TOO_SMALL; break; }
        if (type == DESC_PORT) {
            struct port_descriptor *d = (void *)at;
            result = dx_mach_out_right(&o, d->name, d->disposition);
            taken[ntaken++] = (struct taken){d->name, d->disposition};
            at += sizeof *d;
        } else if (type == DESC_GUARDED) {
            struct guarded_descriptor *d = (void *)at;
            result = dx_mach_out_right(&o, d->name, d->disposition);
            taken[ntaken++] = (struct taken){d->name, d->disposition};
            at += sizeof *d;
        } else if (type == DESC_OOL || type == DESC_OOL_VOLATILE) {
            struct ool_descriptor *d = (void *)at;
            if (d->size) {
                data[ndata++] = (struct iovec){(void *)d->address, d->size};
                bytes += d->size;
                w.ool += d->size;
            }
            if (d->deallocate && drops) {
                drops[ndrops].address = d->address;
                drops[ndrops].unmap = true;
                drops[ndrops++].size = d->size;
            }
            at += sizeof *d;
        } else if (type == DESC_OOL_PORTS) {
            struct ool_descriptor *d = (void *)at;
            const uint32_t *names = (void *)d->address;
            for (uint32_t k = 0; k < d->size && !result; k++) result = dx_mach_out_right(&o, names[k], d->disposition);
            if (drops) {
                drops[ndrops].address = d->address;
                drops[ndrops].size = d->size;
                drops[ndrops].disposition = d->disposition;
                drops[ndrops].ports = true;
                drops[ndrops].unmap = d->deallocate;
                ndrops++;
            }
            at += sizeof *d;
        } else result = MACH_SEND_INVALID_TYPE;
    }
    dx_mach_hold(dest);
    pthread_mutex_unlock(&dx_mach_table_lock);

    if (!result) {
        w.rights = o.nrights;
        result = dx_mach_transmit(dest->sfd, &w, &o, data, ndata, bytes, timed, timeout);
    }
    pthread_mutex_lock(&dx_mach_table_lock);
    if (!result) {
        for (unsigned i = 0; i < ntaken; i++) {
            struct port *p = dx_mach_find(taken[i].name);
            if (p) dx_mach_consume(p, taken[i].disposition);
        }
        for (unsigned i = 0; i < ndrops; i++) {
            const uint32_t *names = (void *)drops[i].address;
            for (uint32_t k = 0; drops[i].ports && k < drops[i].size; k++) {
                struct port *p = dx_mach_find(names[k]);
                if (p) dx_mach_consume(p, drops[i].disposition);
            }
        }
        if ((remote == MOVE_SEND || remote == MOVE_SEND_ONCE) && dx_mach_find(dest->name) == dest) dx_mach_consume(dest, remote);
    } else if (result == MACH_SEND_TIMED_OUT) result = give_back(h, &o, ndesc);
    if (dest) dx_mach_drop(dest);
    pthread_mutex_unlock(&dx_mach_table_lock);
    if (!result)
        for (unsigned i = 0; i < ndrops; i++) {
            size_t len = drops[i].ports ? drops[i].size * sizeof(uint32_t) : drops[i].size;
            if (!drops[i].unmap || !len) continue;
            dx_vm_forget(drops[i].address, len);
            munmap((void *)drops[i].address, len);
        }
    dx_mach_out_free(&o);
    free(drops);
    free(data);
    if (taken != few) free(taken);
    return result;
}

/* ---- receiving ------------------------------------------------------------------- */

/* Enter a received right in the table and return its name. `fds` are
 * consumed. table_lock held. */
uint32_t dx_mach_enter_right(const struct wire_right *w, int *fds) {
    if (!w->type) return w->dead ? ~0u : 0;
    if (w->kind != PORT_QUEUE) {
        bool ours = w->a == (uint64_t)getpid();
        if (w->kind == PORT_TASK && ours) {
            if (w->fds) close(fds[0]);
            return TASK_SELF;
        }
        if (w->kind == PORT_THREAD && ours) return (uint32_t)w->b;
        if (w->kind == PORT_HOST) return HOST_SELF;
        if (w->kind == PORT_NULL_OBJECT) return BOOTSTRAP_NAME;
        struct port *p = dx_mach_add_port(w->kind);
        if (!p) return 0;
        p->object = (struct dx_kobject){w->kind, w->fds ? dx_mach_high_fd(fds[0]) : -1, w->a, w->b, w->c};
        p->sends = 1;
        return p->name;
    }
    if (w->fds < (w->type == MOVE_RECEIVE ? 2u : 1u)) return 0;
    if (w->type == MOVE_SEND_ONCE) {
        struct port *p = dx_mach_add_port(PORT_QUEUE);
        if (!p) return 0;
        p->once = true;
        p->sends = 1;
        p->sfd = dx_mach_high_fd(fds[0]);
        p->id = w->id;
        return p->name;
    }
    struct port *p = dx_mach_find_id(w->id);
    int sfd = fds[w->type == MOVE_RECEIVE], *end = w->fds > (w->type == MOVE_RECEIVE ? 2u : 1u) ? &fds[w->fds - 1] : NULL;
    if (!p) {
        if (!(p = dx_mach_add_port(PORT_QUEUE))) return 0;
        p->id = w->id;
        p->sfd = dx_mach_high_fd(sfd);
    } else close(sfd);
    if (w->type == MOVE_RECEIVE) {
        p->receive = true;
        p->rfd = dx_mach_high_fd(fds[0]);
        if (end) p->idle = dx_mach_high_fd(*end);
    } else {
        p->sends++;
        if (end && p->hold < 0) p->hold = dx_mach_high_fd(*end);
        else if (end) close(*end);
    }
    return p->name;
}

static uint32_t trailer_size(int option) {
    static const uint8_t sizes[8] = {8, 12, 20, 52, 60, 60, 60, 68};
    unsigned elements = (unsigned)option >> 24 & 0xf;
    return sizes[elements < 8 ? elements : 7];
}

enum { RECEIVE_EMPTY = -1 };
/* Take one message from the port without waiting. */
static int receive_one(struct port *p, struct mach_header *h, uint32_t limit, int option) {
    struct wire w;
    pthread_mutex_lock(&p->receiving);
    ssize_t n;
    do n = recv(p->rfd, &w, sizeof w, MSG_PEEK | MSG_DONTWAIT); while (n < 0 && errno == EINTR);
    if (n != sizeof w) {
        int e = errno;
        pthread_mutex_unlock(&p->receiving);
        return n == 0 || (n < 0 && e != EAGAIN) ? MACH_RCV_PORT_DIED : RECEIVE_EMPTY;
    }
    uint32_t trailer = trailer_size(option);
    bool fits = limit >= w.body && limit - w.body >= trailer;
    if (!fits && (option & MACH_RCV_LARGE)) {
        if (limit >= sizeof *h) {
            h->size = w.body;
            if (option & MACH_RCV_LARGE_IDENTITY) h->local = p->name;
        }
        pthread_mutex_unlock(&p->receiving);
        return MACH_RCV_TOO_LARGE;
    }
    size_t rights_size = w.rights * sizeof(struct wire_right);
    size_t total = rights_size + (size_t)w.body + w.ool;
    char *data = malloc(total ? total : 1);
    char control[CMSG_SPACE(MAX_FDS * sizeof(int))] __attribute__((aligned(8)));
    struct iovec v[2] = {{&w, sizeof w}, {data, w.in_file ? 0 : total}};
    struct msghdr mh = {.msg_iov = v, .msg_iovlen = 2, .msg_control = control, .msg_controllen = sizeof control};
    do n = recvmsg(p->rfd, &mh, MSG_DONTWAIT | MSG_CMSG_CLOEXEC); while (n < 0 && errno == EINTR);
    uint32_t seqno = p->seqno++;
    pthread_mutex_unlock(&p->receiving);
    int fds[MAX_FDS];
    unsigned nfds = 0;
    if (n >= 0)
        for (struct cmsghdr *c = CMSG_FIRSTHDR(&mh); c; c = CMSG_NXTHDR(&mh, c))
            if (c->cmsg_level == SOL_SOCKET && c->cmsg_type == SCM_RIGHTS) {
                nfds = (unsigned)((c->cmsg_len - CMSG_LEN(0)) / sizeof(int));
                memcpy(fds, CMSG_DATA(c), nfds * sizeof(int));
            }
    unsigned fd_at = 0;
    bool whole = n >= 0 && data;
    if (whole && w.in_file) {
        whole = nfds > 0;
        for (size_t got = 0; whole && got < total;) {
            ssize_t r = pread(fds[0], data + got, total - got, (off_t)got);
            if (r <= 0) whole = false;
            else got += (size_t)r;
        }
        if (nfds) close(fds[fd_at++]);
    }
    struct wire_right *rights = (void *)data;
    size_t claimed = 0;
    for (uint32_t i = 0; whole && i < w.rights; i++) claimed += rights[i].fds;
    if (!whole || !fits || !w.rights || w.body < sizeof *h || claimed > nfds - fd_at) {
        for (; fd_at < nfds; fd_at++) close(fds[fd_at]);
        free(data);
        return whole && !fits ? MACH_RCV_TOO_LARGE : RECEIVE_EMPTY;
    }

    memcpy(h, data + rights_size, w.body);
    const char *ool = data + rights_size + w.body;
    pthread_mutex_lock(&dx_mach_table_lock);
    uint32_t reply_type = rights[0].type;
    uint32_t complex = h->bits & BITS_COMPLEX;
    h->remote = dx_mach_enter_right(&rights[0], fds + fd_at);
    fd_at += rights[0].fds;
    h->local = p->name;
    h->voucher = 0;
    h->size = w.body;
    h->bits = complex | reply_type | w.via << 8;
    uint32_t next = 1;
    char *at = (char *)(h + 1) + 4, *end = (char *)h + w.body;
    uint32_t ndesc = complex && w.body >= sizeof *h + 4 ? *(uint32_t *)(h + 1) : 0;
    for (uint32_t i = 0; i < ndesc && at + 12 <= end; i++) {
        uint8_t type = (uint8_t)at[11];
        if (type == DESC_PORT || type == DESC_GUARDED) {
            uint32_t name = 0, kind = MOVE_SEND;
            if (next < w.rights) {
                kind = rights[next].type ? rights[next].type : MOVE_SEND;
                name = dx_mach_enter_right(&rights[next], fds + fd_at);
                fd_at += rights[next++].fds;
            }
            if (type == DESC_PORT) {
                struct port_descriptor *d = (void *)at;
                d->name = name;
                d->disposition = (uint8_t)kind;
                at += sizeof *d;
            } else {
                struct guarded_descriptor *d = (void *)at;
                d->name = name;
                d->disposition = (uint8_t)kind;
                at += sizeof *d;
            }
            continue;
        }
        struct ool_descriptor *d = (void *)at;
        at += sizeof *d;
        size_t len = type == DESC_OOL_PORTS ? (size_t)d->size * sizeof(uint32_t) : d->size;
        void *mem = len ? mmap(NULL, len, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0) : NULL;
        if (mem == MAP_FAILED) mem = NULL;
        d->address = (uintptr_t)mem;
        d->deallocate = 1;
        if (type != DESC_OOL_PORTS) {
            if (mem) memcpy(mem, ool, len);
            ool += len;
            continue;
        }
        uint32_t *names = mem, kind = MOVE_SEND;
        for (uint32_t k = 0; k < d->size && next < w.rights; k++) {
            if (rights[next].type) kind = rights[next].type;
            uint32_t name = dx_mach_enter_right(&rights[next], fds + fd_at);
            fd_at += rights[next++].fds;
            if (names) names[k] = name;
        }
        d->disposition = (uint8_t)kind;
    }
    uint64_t context = p->context;
    pthread_mutex_unlock(&dx_mach_table_lock);
    for (; fd_at < nfds; fd_at++) close(fds[fd_at]);
    free(data);

    struct {
        uint32_t type, size, seqno;
        uint32_t security[2];
        uint32_t audit[8];
        uint32_t context[2];
        int32_t ad;
        uint32_t labels;
    } t = {0, trailer, seqno, {w.uid, w.gid},
           {w.uid, w.uid, w.gid, w.uid, w.gid, (uint32_t)w.pid, 0, 1}, {0, 0}, 0, 0};
    memcpy(t.context, &context, sizeof context);
    memcpy((char *)h + w.body, &t, trailer < sizeof t ? trailer : sizeof t);
    return 0;
}

struct port *dx_mach_hold_receiver(uint32_t name) {
    pthread_mutex_lock(&dx_mach_table_lock);
    struct port *p = dx_mach_find(name);
    if (p && !(p->kind == PORT_SET || p->receive)) p = NULL;
    dx_mach_hold(p);
    pthread_mutex_unlock(&dx_mach_table_lock);
    return p;
}

/* The member of a set with a message, held, or NULL. */
struct port *dx_mach_ready_member(struct port *set, int wait) {
    struct epoll_event ev[8];
    int n = epoll_wait(set->rfd, ev, 8, wait);
    for (int i = 0; i < n; i++) {
        struct port *p = dx_mach_hold_receiver(ev[i].data.u32);
        if (p) return p;
    }
    return NULL;
}

static int receive_message(struct mach_header *h, uint32_t limit, uint32_t name, int option, uint32_t timeout) {
    struct port *p = dx_mach_hold_receiver(name);
    if (!p) return MACH_RCV_INVALID_NAME;
    bool timed = option & MACH_RCV_TIMEOUT;
    int64_t deadline = timed ? now_ms() + timeout : 0;
    int result;
    for (;;) {
        struct port *from = p->kind == PORT_SET ? dx_mach_ready_member(p, 0) : p;
        result = from ? receive_one(from, h, limit, option) : RECEIVE_EMPTY;
        if (from && from != p) {
            dx_mach_drop_unlocked(from);
            if (result == MACH_RCV_PORT_DIED) result = RECEIVE_EMPTY;
        }
        if (result != RECEIVE_EMPTY) break;
        int wait = -1;
        if (timed) {
            int64_t left = deadline - now_ms();
            if (left <= 0) {
                result = MACH_RCV_TIMED_OUT;
                break;
            }
            wait = left > 1000000 ? 1000000 : (int)left;
        }
        struct pollfd pf = {.fd = p->rfd, .events = POLLIN};
        poll(&pf, 1, wait);
        pthread_mutex_lock(&dx_mach_table_lock);
        bool gone = p->kind == PORT_SET ? dx_mach_find(name) != p : !p->receive;
        pthread_mutex_unlock(&dx_mach_table_lock);
        if (gone) {
            result = MACH_RCV_PORT_DIED;
            break;
        }
    }
    dx_mach_drop_unlocked(p);
    return result;
}

/* mach_msg is no cancellation point: a thread cancelled while it waits here
 * goes at its next one, holding no lock. */
static int msg_overwrite(struct mach_header *msg, int option, uint32_t send_size, uint32_t rcv_size,
                         uint32_t rcv_name, uint32_t timeout, uint32_t notify, struct mach_header *rcv) {
    int r = 0, state;
    pthread_setcancelstate(PTHREAD_CANCEL_DISABLE, &state);
    if (option & MACH_SEND_MSG) {
        r = send_message(msg, send_size, option & MACH_SEND_TIMEOUT, timeout);
        if (r) DX_TRACE("mach_msg: send to %#x (id %d) failed: %#x", msg->remote, msg->id, r);
    }
    if (!r && (option & MACH_RCV_MSG)) r = receive_message(rcv ? rcv : msg, rcv_size, rcv_name, option, timeout);
    pthread_setcancelstate(state, NULL);
    return r;
}
int dx_mach_msg(void *msg, int option, uint32_t send_size, uint32_t rcv_size, uint32_t rcv_name,
                uint32_t timeout, uint32_t notify) {
    return msg_overwrite(msg, option, send_size, rcv_size, rcv_name, timeout, notify, NULL);
}
DX_EXPORT("_mach_msg", dx_mach_msg);
static int d_mach_msg_overwrite(void *msg, int option, uint32_t send_size, uint32_t rcv_size, uint32_t rcv_name,
                                uint32_t timeout, uint32_t notify, void *rcv, uint32_t rcv_limit) {
    return msg_overwrite(msg, option, send_size, rcv_size, rcv_name, timeout, notify, rcv);
}
DX_FN(mach_msg_overwrite);
static int d_mach_msg_send(struct mach_header *h) {
    return dx_mach_msg(h, MACH_SEND_MSG, h->size, 0, 0, 0, 0);
}
DX_FN(mach_msg_send);
static int d_mach_msg_receive(struct mach_header *h) {
    return dx_mach_msg(h, MACH_RCV_MSG, 0, h->size, h->local, 0, 0);
}
DX_FN(mach_msg_receive);
