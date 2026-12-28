/* Mach ports and messages (mach_port_*, mach_msg*, bootstrap_*, fileport_*).
 *
 * There is no server process: each port is a Linux SOCK_SEQPACKET socket
 * pair. The receive right is one end; a send right is a descriptor for the
 * other. The kernel then does the hard parts. A right moves to another
 * process as SCM_RIGHTS, a receive right moves with the messages queued on
 * it, messages keep their boundaries and order, and when the last holder of
 * the receive end goes away every sender sees a hangup, which is a dead name.
 *
 * The receiver keeps the sending end too, since it can make send rights at
 * any time. The cost is that the kernel cannot tell it that no senders
 * remain, so no-senders notifications are accepted and never sent.
 *
 * Each port has a random 64-bit identity that travels with its rights, so a
 * task that is sent a right it already has gets the name it already uses.
 *
 * Bootstrap names are abstract Unix sockets owned by the process that
 * checked in; looking one up connects and is handed a send right. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <pthread.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>
#include <sys/epoll.h>
#include <sys/eventfd.h>
#include <sys/mman.h>
#include <sys/random.h>
#include <sys/resource.h>
#include <sys/socket.h>
#include <sys/uio.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>

#include "dx.h"
#include "mach.h"

enum {
    MOVE_RECEIVE = 16, MOVE_SEND = 17, MOVE_SEND_ONCE = 18, COPY_SEND = 19, MAKE_SEND = 20, MAKE_SEND_ONCE = 21,
};
enum { RIGHT_SEND = 0, RIGHT_RECEIVE = 1, RIGHT_SEND_ONCE = 2, RIGHT_PORT_SET = 3, RIGHT_DEAD_NAME = 4 };
#define TYPE_OF(right) (1u << (16 + (right)))

#define MACH_SEND_MSG 0x1
#define MACH_RCV_LARGE 0x4
#define MACH_RCV_LARGE_IDENTITY 0x8
#define MACH_SEND_TIMEOUT 0x10

#define MACH_SEND_INVALID_DEST 0x10000003
#define MACH_SEND_TIMED_OUT 0x10000004
#define MACH_SEND_MSG_TOO_SMALL 0x10000008
#define MACH_SEND_INVALID_REPLY 0x10000009
#define MACH_SEND_INVALID_RIGHT 0x1000000a
#define MACH_SEND_INVALID_MEMORY 0x1000000c
#define MACH_SEND_NO_BUFFER 0x1000000d
#define MACH_SEND_TOO_LARGE 0x1000000e
#define MACH_SEND_INVALID_TYPE 0x1000000f
#define MACH_RCV_INVALID_NAME 0x10004002
#define MACH_RCV_TOO_LARGE 0x10004004
#define MACH_RCV_PORT_DIED 0x10004009

#define NOTIFY_PORT_DESTROYED 69
#define NOTIFY_NO_SENDERS 70
#define NOTIFY_SEND_ONCE 71
#define NOTIFY_DEAD_NAME 72

#define BITS_COMPLEX 0x80000000u

struct mach_header {
    uint32_t bits, size, remote, local, voucher;
    int32_t id;
};
struct port_descriptor { uint32_t name, pad1; uint16_t pad2; uint8_t disposition, type; };
struct ool_descriptor {
    uint64_t address;
    uint8_t deallocate, copy, disposition, type; /* disposition: arrays of ports only */
    uint32_t size;                               /* bytes, or ports in an array */
} __attribute__((packed, aligned(4)));
struct guarded_descriptor {
    uint64_t context;
    uint16_t flags;
    uint8_t disposition, type;
    uint32_t name;
} __attribute__((packed, aligned(4)));
_Static_assert(sizeof(struct port_descriptor) == 12, "port descriptor");
_Static_assert(sizeof(struct ool_descriptor) == 16, "out-of-line descriptor");
_Static_assert(sizeof(struct guarded_descriptor) == 16, "guarded port descriptor");
enum { DESC_PORT = 0, DESC_OOL = 1, DESC_OOL_PORTS = 2, DESC_OOL_VOLATILE = 3, DESC_GUARDED = 4 };

/* ---- port names ------------------------------------------------------------ */

struct port {
    uint32_t name;
    int refs;                 /* the table's, plus one per thread using it */
    int kind;                 /* PORT_QUEUE and friends */
    bool receive;             /* we hold the receive right */
    bool dead;                /* a dead name */
    bool once;                /* a send-once right */
    uint32_t sends;           /* user references to the send right or dead name */
    int rfd, sfd;             /* queue ends; for a set, its epoll and what wakes it when it goes */
    uint64_t id;
    struct dx_kobject object; /* kinds that are not queues */
    uint64_t context;
    uint32_t qlimit, seqno;
    pthread_mutex_t receiving;
};

#define NAME_BASE 0x10000000u
#define MAX_PORTS (1u << 20)
static pthread_mutex_t table_lock = PTHREAD_MUTEX_INITIALIZER;
static struct port **table;
static uint8_t *generations;
static uint32_t table_size, table_next = 1;

static bool in_table(uint32_t name) { return name >= NAME_BASE && name < NAME_BASE + (MAX_PORTS << 8); }

static struct port *find(uint32_t name) { /* table_lock held */
    if (!in_table(name)) return NULL;
    uint32_t i = (name - NAME_BASE) >> 8;
    struct port *p = i < table_size ? table[i] : NULL;
    return p && p->name == name ? p : NULL;
}
static struct port *find_id(uint64_t id) {
    for (uint32_t i = 1; i < table_size; i++)
        if (table[i] && table[i]->kind == PORT_QUEUE && !table[i]->once && !table[i]->dead && table[i]->id == id)
            return table[i];
    return NULL;
}
static struct port *add_port(int kind) {
    uint32_t i = 0;
    for (uint32_t n = 1; n < table_size; n++) {
        uint32_t at = table_next + n - 1;
        if (at >= table_size) at = at - table_size + 1;
        if (!table[at]) { i = at; break; }
    }
    if (!i) {
        uint32_t size = table_size ? table_size * 2 : 256;
        if (size > MAX_PORTS) return NULL;
        struct port **t = realloc(table, size * sizeof *t);
        uint8_t *g = realloc(generations, size);
        if (t) table = t;
        if (g) generations = g;
        if (!t || !g) return NULL;
        memset(table + table_size, 0, (size - table_size) * sizeof *t);
        memset(generations + table_size, 0, size - table_size);
        i = table_size ? table_size : 1;
        table_size = size;
    }
    struct port *p = calloc(1, sizeof *p);
    if (!p) return NULL;
    table_next = i + 1 < table_size ? i + 1 : 1;
    generations[i] = (uint8_t)(generations[i] + 4);
    p->name = NAME_BASE + (i << 8) + (generations[i] | 3);
    p->refs = 1;
    p->kind = kind;
    p->rfd = p->sfd = p->object.fd = -1;
    p->qlimit = 5;
    pthread_mutex_init(&p->receiving, NULL);
    table[i] = p;
    return p;
}
static struct port *hold(struct port *p) {
    if (p) p->refs++;
    return p;
}
static void drop(struct port *p) { /* table_lock held */
    if (--p->refs) return;
    if (p->rfd >= 0) close(p->rfd);
    if (p->sfd >= 0) close(p->sfd);
    if (p->object.fd >= 0) close(p->object.fd);
    pthread_mutex_destroy(&p->receiving);
    free(p);
}
static void drop_unlocked(struct port *p) {
    pthread_mutex_lock(&table_lock);
    drop(p);
    pthread_mutex_unlock(&table_lock);
}
static void remove_name(struct port *p) {
    table[(p->name - NAME_BASE) >> 8] = NULL;
    drop(p);
}

/* ---- descriptors ------------------------------------------------------------ */

/* Port descriptors stay clear of the low numbers, which programs assume are
 * theirs (dup2 targets, inherited descriptors, select). */
#define FD_FLOOR 1024
static int high_fd(int fd) {
    if (fd < 0) return fd;
    static bool raised;
    if (!raised) {
        struct rlimit rl;
        if (getrlimit(RLIMIT_NOFILE, &rl) == 0 && rl.rlim_cur < 65536 && rl.rlim_cur < rl.rlim_max) {
            rl.rlim_cur = rl.rlim_max < 65536 ? rl.rlim_max : 65536;
            setrlimit(RLIMIT_NOFILE, &rl);
        }
        raised = true;
    }
    if (fd >= FD_FLOOR) return fd;
    int high = fcntl(fd, F_DUPFD_CLOEXEC, FD_FLOOR);
    if (high < 0) return fd;
    close(fd);
    return high;
}
static uint64_t new_identity(void) {
    uint64_t id = 0;
    while (!id)
        if (getrandom(&id, sizeof id, 0) != sizeof id) id = (uintptr_t)&id ^ (uint64_t)clock() << 32;
    return id;
}
static bool make_queue(struct port *p) {
    int sv[2];
    if (socketpair(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC, 0, sv) < 0) return false;
    p->rfd = high_fd(sv[0]);
    p->sfd = high_fd(sv[1]);
    p->receive = true;
    p->id = new_identity();
    return true;
}
static bool peer_gone(int sfd) {
    struct pollfd pf = {.fd = sfd};
    return poll(&pf, 1, 0) > 0 && (pf.revents & (POLLHUP | POLLERR));
}
/* A send right whose port died is a dead name from then on. */
static void check_dead(struct port *p) {
    if (p->kind != PORT_QUEUE || p->receive || p->dead || !peer_gone(p->sfd)) return;
    p->dead = true;
    p->once = false;
    if (!p->sends) p->sends = 1;
}

/* ---- wire format ------------------------------------------------------------- */

struct wire_right { /* one per port named in the message */
    uint32_t type;  /* MOVE_RECEIVE, MOVE_SEND, MOVE_SEND_ONCE; 0 for a null port */
    int32_t kind;
    uint32_t fds;
    uint32_t dead;
    uint64_t id, a, b, c;
};
struct wire {
    uint32_t body;   /* msgh_size */
    uint32_t ool;    /* bytes of out-of-line data after it */
    uint32_t rights; /* the first two are the reply port and the voucher's slot */
    uint32_t in_file;
    uint32_t via;    /* right the message was sent through: 17 or 18 */
    int32_t pid;
    uint32_t uid, gid;
};
#define INLINE_LIMIT 32768
#define MAX_FDS 253

struct outgoing {
    struct wire_right *rights;
    int *fds;
    unsigned nrights, nfds, cap;
};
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
    int *f = realloc(o->fds, 2 * cap * sizeof *f);
    if (!f) return false;
    o->fds = f;
    o->cap = cap;
    return true;
}
static void out_free(struct outgoing *o) {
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
static int out_right(struct outgoing *o, uint32_t name, uint32_t disposition) {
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
    if (!in_table(name)) { /* names that stand for kernel objects */
        w->kind = name == TASK_SELF ? PORT_TASK : name == HOST_SELF ? PORT_HOST
                  : name == BOOTSTRAP_NAME ? PORT_NULL_OBJECT : PORT_THREAD;
        w->a = getpid();
        w->b = name;
        o->nrights++;
        return 0;
    }
    struct port *p = find(name);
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
    check_dead(p);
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
    o->nrights++;
    return 0;
}

/* Drop one reference of a right; the name goes when nothing is left. */
static void consume(struct port *p, uint32_t disposition) { /* table_lock held */
    if (disposition == MOVE_RECEIVE) {
        p->receive = false;
        if (p->rfd >= 0) {
            close(p->rfd);
            p->rfd = -1;
        }
    } else if (disposition == MOVE_SEND || disposition == MOVE_SEND_ONCE) {
        if (p->sends) p->sends--;
    } else return;
    if (!p->receive && !p->sends && p->kind != PORT_SET) remove_name(p);
}

/* ---- sending ------------------------------------------------------------------- */

static int64_t now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (int64_t)ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}

/* One packet to `sfd`. Returns a mach_msg result. */
static int transmit(int sfd, struct wire *w, struct outgoing *o, struct iovec *data, int ndata, size_t bytes,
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

static void fill_sender(struct wire *w) {
    w->pid = getpid();
    w->uid = getuid();
    w->gid = getgid();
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
    fill_sender(&w);
    if (ndesc > size / 12) return MACH_SEND_MSG_TOO_SMALL;
    data = malloc((ndesc + 1) * sizeof *data);
    if (!data) return MACH_SEND_NO_BUFFER;
    data[ndata++] = (struct iovec){h, size};
    if (ndesc + 1 > 16 && !(taken = malloc((ndesc + 1) * sizeof *taken))) {
        free(data);
        return MACH_SEND_NO_BUFFER;
    }

    pthread_mutex_lock(&table_lock);
    struct port *dest = NULL;
    struct { uint64_t address; uint32_t size; uint8_t disposition; bool ports, unmap; } *drops = NULL;
    unsigned ndrops = 0;
    if (!h->remote || h->remote == ~0u) result = MACH_SEND_INVALID_DEST;
    else if (!(dest = find(h->remote)) || dest->kind != PORT_QUEUE) result = MACH_SEND_INVALID_DEST;
    if (!result) {
        check_dead(dest);
        bool makes = remote == MAKE_SEND || remote == MAKE_SEND_ONCE;
        if (dest->dead) result = MACH_SEND_INVALID_DEST;
        else if (makes ? !dest->receive : !dest->sends) result = MACH_SEND_INVALID_DEST;
    }
    w.via = remote == MOVE_SEND_ONCE || remote == MAKE_SEND_ONCE ? MOVE_SEND_ONCE : MOVE_SEND;
    if (!result) {
        result = local ? out_right(&o, h->local, local) : out_right(&o, 0, COPY_SEND);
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
            result = out_right(&o, d->name, d->disposition);
            taken[ntaken++] = (struct taken){d->name, d->disposition};
            at += sizeof *d;
        } else if (type == DESC_GUARDED) {
            struct guarded_descriptor *d = (void *)at;
            result = out_right(&o, d->name, d->disposition);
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
            for (uint32_t k = 0; k < d->size && !result; k++) result = out_right(&o, names[k], d->disposition);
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
    hold(dest);
    pthread_mutex_unlock(&table_lock);

    if (!result) {
        w.rights = o.nrights;
        result = transmit(dest->sfd, &w, &o, data, ndata, bytes, timed, timeout);
    }
    pthread_mutex_lock(&table_lock);
    if (!result) {
        for (unsigned i = 0; i < ntaken; i++) {
            struct port *p = find(taken[i].name);
            if (p) consume(p, taken[i].disposition);
        }
        for (unsigned i = 0; i < ndrops; i++) {
            const uint32_t *names = (void *)drops[i].address;
            for (uint32_t k = 0; drops[i].ports && k < drops[i].size; k++) {
                struct port *p = find(names[k]);
                if (p) consume(p, drops[i].disposition);
            }
        }
        if ((remote == MOVE_SEND || remote == MOVE_SEND_ONCE) && find(dest->name) == dest) consume(dest, remote);
    }
    if (dest) drop(dest);
    pthread_mutex_unlock(&table_lock);
    if (!result)
        for (unsigned i = 0; i < ndrops; i++) {
            size_t len = drops[i].ports ? drops[i].size * sizeof(uint32_t) : drops[i].size;
            if (!drops[i].unmap || !len) continue;
            dx_vm_forget(drops[i].address, len);
            munmap((void *)drops[i].address, len);
        }
    out_free(&o);
    free(drops);
    free(data);
    if (taken != few) free(taken);
    return result;
}

/* ---- receiving ------------------------------------------------------------------- */

/* Enter a received right in the table and return its name. `fds` are
 * consumed. table_lock held. */
static uint32_t enter_right(const struct wire_right *w, int *fds) {
    if (!w->type) return w->dead ? ~0u : 0;
    if (w->kind != PORT_QUEUE) {
        bool ours = w->a == (uint64_t)getpid();
        if (w->kind == PORT_TASK && ours) return TASK_SELF;
        if (w->kind == PORT_THREAD && ours) return (uint32_t)w->b;
        if (w->kind == PORT_HOST) return HOST_SELF;
        if (w->kind == PORT_NULL_OBJECT) return BOOTSTRAP_NAME;
        struct port *p = add_port(w->kind);
        if (!p) return 0;
        p->object = (struct dx_kobject){w->kind, w->fds ? high_fd(fds[0]) : -1, w->a, w->b, w->c};
        p->sends = 1;
        return p->name;
    }
    if (w->fds < (w->type == MOVE_RECEIVE ? 2u : 1u)) return 0;
    if (w->type == MOVE_SEND_ONCE) {
        struct port *p = add_port(PORT_QUEUE);
        if (!p) return 0;
        p->once = true;
        p->sends = 1;
        p->sfd = high_fd(fds[0]);
        p->id = w->id;
        return p->name;
    }
    struct port *p = find_id(w->id);
    int sfd = fds[w->fds - 1];
    if (!p) {
        if (!(p = add_port(PORT_QUEUE))) return 0;
        p->id = w->id;
        p->sfd = high_fd(sfd);
    } else close(sfd);
    if (w->type == MOVE_RECEIVE) {
        p->receive = true;
        p->rfd = high_fd(fds[0]);
    } else p->sends++;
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
    pthread_mutex_lock(&table_lock);
    uint32_t reply_type = rights[0].type;
    uint32_t complex = h->bits & BITS_COMPLEX;
    h->remote = enter_right(&rights[0], fds + fd_at);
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
                name = enter_right(&rights[next], fds + fd_at);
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
            uint32_t name = enter_right(&rights[next], fds + fd_at);
            fd_at += rights[next++].fds;
            if (names) names[k] = name;
        }
        d->disposition = (uint8_t)kind;
    }
    uint64_t context = p->context;
    pthread_mutex_unlock(&table_lock);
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

static struct port *hold_receiver(uint32_t name) {
    pthread_mutex_lock(&table_lock);
    struct port *p = find(name);
    if (p && !(p->kind == PORT_SET || p->receive)) p = NULL;
    hold(p);
    pthread_mutex_unlock(&table_lock);
    return p;
}

/* The member of a set with a message, held, or NULL. */
static struct port *ready_member(struct port *set, int wait) {
    struct epoll_event ev[8];
    int n = epoll_wait(set->rfd, ev, 8, wait);
    for (int i = 0; i < n; i++) {
        struct port *p = hold_receiver(ev[i].data.u32);
        if (p) return p;
    }
    return NULL;
}

static int receive_message(struct mach_header *h, uint32_t limit, uint32_t name, int option, uint32_t timeout) {
    struct port *p = hold_receiver(name);
    if (!p) return MACH_RCV_INVALID_NAME;
    bool timed = option & MACH_RCV_TIMEOUT;
    int64_t deadline = timed ? now_ms() + timeout : 0;
    int result;
    for (;;) {
        struct port *from = p->kind == PORT_SET ? ready_member(p, 0) : p;
        result = from ? receive_one(from, h, limit, option) : RECEIVE_EMPTY;
        if (from && from != p) {
            drop_unlocked(from);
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
        pthread_mutex_lock(&table_lock);
        bool gone = p->kind == PORT_SET ? find(name) != p : !p->receive;
        pthread_mutex_unlock(&table_lock);
        if (gone) {
            result = MACH_RCV_PORT_DIED;
            break;
        }
    }
    drop_unlocked(p);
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

/* ---- naming rights ------------------------------------------------------------------ */

static int d_mach_port_allocate(uint32_t task, uint32_t right, uint32_t *name) {
    if (!name || (right != RIGHT_RECEIVE && right != RIGHT_PORT_SET && right != RIGHT_DEAD_NAME))
        return KERN_INVALID_VALUE;
    pthread_mutex_lock(&table_lock);
    struct port *p = add_port(right == RIGHT_PORT_SET ? PORT_SET : PORT_QUEUE);
    bool ok = p != NULL;
    if (p && right == RIGHT_PORT_SET) ok = (p->rfd = high_fd(epoll_create1(EPOLL_CLOEXEC))) >= 0;
    else if (p && right == RIGHT_DEAD_NAME) { p->dead = true; p->sends = 1; }
    else if (p) ok = make_queue(p);
    if (ok) *name = p->name;
    else if (p) remove_name(p);
    pthread_mutex_unlock(&table_lock);
    return ok ? KERN_SUCCESS : KERN_RESOURCE_SHORTAGE;
}
DX_FN(mach_port_allocate);
static uint32_t d_mach_reply_port(void) {
    uint32_t name = 0;
    d_mach_port_allocate(TASK_SELF, RIGHT_RECEIVE, &name);
    return name;
}
DX_FN(mach_reply_port);

struct port_options { uint32_t flags, qlimit; uint64_t reserved[2]; };
#define MPO_QLIMIT 0x2
#define MPO_INSERT_SEND_RIGHT 0x10
static int d_mach_port_construct(uint32_t task, const struct port_options *o, uint64_t context, uint32_t *name) {
    int r = d_mach_port_allocate(task, RIGHT_RECEIVE, name);
    if (r) return r;
    pthread_mutex_lock(&table_lock);
    struct port *p = find(*name);
    p->context = context;
    if (o && (o->flags & MPO_INSERT_SEND_RIGHT)) p->sends = 1;
    if (o && (o->flags & MPO_QLIMIT)) p->qlimit = o->qlimit;
    pthread_mutex_unlock(&table_lock);
    return 0;
}
DX_FN(mach_port_construct);

/* The receive right is going away for good: wake anyone waiting on it here
 * and tell every sender, whoever still has a copy of the descriptor. */
static void destroy_receive(struct port *p) { /* table_lock held */
    p->receive = false;
    if (p->rfd >= 0) shutdown(p->rfd, SHUT_RDWR);
}

/* Threads waiting on the set hold its epoll open: give them something to see. */
static void remove_set(struct port *p) { /* table_lock held */
    if (p->refs > 1 && (p->sfd = high_fd(eventfd(1, EFD_CLOEXEC))) >= 0) {
        struct epoll_event ee = {.events = EPOLLIN};
        epoll_ctl(p->rfd, EPOLL_CTL_ADD, p->sfd, &ee);
    }
    remove_name(p);
}

static int notify_through(int sfd, int32_t id, uint32_t value) {
    struct {
        struct mach_header h;
        uint8_t ndr[8];
        uint32_t value;
    } m = {{MOVE_SEND_ONCE, sizeof m, 0, 0, 0, id}, {0, 0, 0, 0, 1, 0, 0, 0}, value};
    if (id == NOTIFY_SEND_ONCE) m.h.size = sizeof m.h;
    struct wire_right none = {0};
    struct outgoing o = {&none, NULL, 1, 0, 1};
    struct wire w = {.body = m.h.size, .rights = 1, .via = MOVE_SEND_ONCE};
    fill_sender(&w);
    struct iovec v = {&m, m.h.size};
    return transmit(sfd, &w, &o, &v, 1, m.h.size, true, 0);
}

static int mod_refs(uint32_t name, uint32_t right, int delta) {
    if (!in_table(name)) return name ? KERN_SUCCESS : KERN_INVALID_NAME;
    int result = KERN_SUCCESS, orphan = -1;
    pthread_mutex_lock(&table_lock);
    struct port *p = find(name);
    if (p) check_dead(p);
    if (!p) result = KERN_INVALID_NAME;
    else switch (right) {
    case RIGHT_RECEIVE:
        if (!p->receive) result = KERN_INVALID_RIGHT;
        else if (delta == -1) {
            destroy_receive(p);
            if (!p->sends) remove_name(p);
            else check_dead(p);
        } else if (delta) result = KERN_INVALID_VALUE;
        break;
    case RIGHT_PORT_SET:
        if (p->kind != PORT_SET) result = KERN_INVALID_RIGHT;
        else if (delta == -1) remove_set(p);
        else if (delta) result = KERN_INVALID_VALUE;
        break;
    case RIGHT_SEND: case RIGHT_SEND_ONCE: case RIGHT_DEAD_NAME: {
        bool is = right == RIGHT_DEAD_NAME ? p->dead : right == RIGHT_SEND_ONCE ? p->once && !p->dead
                  : p->sends && !p->once && !p->dead;
        /* a send right that died under the caller is released the same way */
        if (!is && !(right == RIGHT_SEND && p->dead && delta < 0)) result = KERN_INVALID_RIGHT;
        else if (delta < 0 && (uint32_t)-delta > p->sends) result = KERN_INVALID_VALUE;
        else {
            p->sends += (uint32_t)delta;
            if (!p->sends && !p->receive) {
                if (p->once && !p->dead) orphan = fcntl(p->sfd, F_DUPFD_CLOEXEC, FD_FLOOR);
                remove_name(p);
            }
        }
        break;
    }
    default: result = KERN_INVALID_VALUE;
    }
    pthread_mutex_unlock(&table_lock);
    if (orphan >= 0) { /* a send-once right always produces exactly one message */
        notify_through(orphan, NOTIFY_SEND_ONCE, 0);
        close(orphan);
    }
    return result;
}
static int d_mach_port_mod_refs(uint32_t task, uint32_t name, uint32_t right, int delta) {
    return mod_refs(name, right, delta);
}
DX_FN(mach_port_mod_refs);
static int d_mach_port_deallocate(uint32_t task, uint32_t name) {
    if (!in_table(name)) return name ? KERN_SUCCESS : KERN_INVALID_NAME;
    pthread_mutex_lock(&table_lock);
    struct port *p = find(name);
    if (p) check_dead(p);
    uint32_t right = !p ? 0 : p->dead ? RIGHT_DEAD_NAME : p->once ? RIGHT_SEND_ONCE : RIGHT_SEND;
    pthread_mutex_unlock(&table_lock);
    return p ? mod_refs(name, right, -1) : KERN_INVALID_NAME;
}
DX_FN(mach_port_deallocate);
static int d_mach_port_destroy(uint32_t task, uint32_t name) {
    if (!in_table(name)) return name ? KERN_SUCCESS : KERN_INVALID_NAME;
    pthread_mutex_lock(&table_lock);
    struct port *p = find(name);
    if (p) {
        if (p->receive) destroy_receive(p);
        if (p->kind == PORT_SET) remove_set(p);
        else remove_name(p);
    }
    pthread_mutex_unlock(&table_lock);
    return p ? KERN_SUCCESS : KERN_INVALID_NAME;
}
DX_FN(mach_port_destroy);
static int d_mach_port_destruct(uint32_t task, uint32_t name, int send_delta, uint64_t guard) {
    if (send_delta) mod_refs(name, RIGHT_SEND, send_delta);
    return mod_refs(name, RIGHT_RECEIVE, -1);
}
DX_FN(mach_port_destruct);

static int d_mach_port_insert_right(uint32_t task, uint32_t name, uint32_t from, uint32_t disposition) {
    int result = KERN_SUCCESS;
    pthread_mutex_lock(&table_lock);
    struct port *p = find(name);
    if (!p) result = KERN_INVALID_NAME;
    else if (from != name) result = KERN_NAME_EXISTS; /* naming a right anew is not supported */
    else if (disposition == MAKE_SEND && p->receive) p->sends++;
    else if (disposition == COPY_SEND && p->sends && !p->once) p->sends++;
    else if (disposition != MOVE_SEND || !p->sends) result = KERN_INVALID_CAPABILITY;
    pthread_mutex_unlock(&table_lock);
    return result;
}
DX_FN(mach_port_insert_right);
static int d_mach_port_extract_right(uint32_t task, uint32_t name, uint32_t disposition, uint32_t *out,
                                     uint32_t *type) {
    int result = KERN_SUCCESS;
    if (!in_table(name)) {
        *out = name;
        *type = MOVE_SEND;
        return result;
    }
    pthread_mutex_lock(&table_lock);
    struct port *p = find(name);
    if (!p) result = KERN_INVALID_NAME;
    else if (disposition == MAKE_SEND_ONCE && p->receive) {
        struct port *q = add_port(PORT_QUEUE);
        if (q && (q->sfd = fcntl(p->sfd, F_DUPFD_CLOEXEC, FD_FLOOR)) >= 0) {
            q->id = p->id;
            q->once = true;
            q->sends = 1;
            *out = q->name;
            *type = MOVE_SEND_ONCE;
        } else {
            if (q) remove_name(q);
            result = KERN_RESOURCE_SHORTAGE;
        }
    } else if ((disposition == MAKE_SEND && p->receive) || (disposition == COPY_SEND && p->sends && !p->once)) {
        p->sends++;
        *out = name;
        *type = MOVE_SEND;
    } else if ((disposition == MOVE_SEND || disposition == MOVE_SEND_ONCE) && p->sends) {
        *out = name;
        *type = disposition;
    } else result = KERN_INVALID_RIGHT;
    pthread_mutex_unlock(&table_lock);
    return result;
}
DX_FN(mach_port_extract_right);

static int d_mach_port_type(uint32_t task, uint32_t name, uint32_t *type) {
    if (!in_table(name)) {
        *type = name ? TYPE_OF(RIGHT_SEND) : 0;
        return name ? KERN_SUCCESS : KERN_INVALID_NAME;
    }
    pthread_mutex_lock(&table_lock);
    struct port *p = find(name);
    if (p) {
        check_dead(p);
        *type = p->kind == PORT_SET ? TYPE_OF(RIGHT_PORT_SET)
                : p->dead ? TYPE_OF(RIGHT_DEAD_NAME)
                : p->once ? TYPE_OF(RIGHT_SEND_ONCE)
                : (p->receive ? TYPE_OF(RIGHT_RECEIVE) : 0) | (p->sends ? TYPE_OF(RIGHT_SEND) : 0);
    }
    pthread_mutex_unlock(&table_lock);
    return p ? KERN_SUCCESS : KERN_INVALID_NAME;
}
DX_FN(mach_port_type);
static int d_mach_port_get_refs(uint32_t task, uint32_t name, uint32_t right, uint32_t *refs) {
    uint32_t type = 0;
    int r = d_mach_port_type(task, name, &type);
    if (r) return r;
    *refs = 0;
    if (!(type & TYPE_OF(right))) return KERN_SUCCESS;
    *refs = 1;
    if (!in_table(name) || right == RIGHT_RECEIVE || right == RIGHT_PORT_SET) return KERN_SUCCESS;
    pthread_mutex_lock(&table_lock);
    struct port *p = find(name);
    if (p) *refs = p->sends;
    pthread_mutex_unlock(&table_lock);
    return KERN_SUCCESS;
}
DX_FN(mach_port_get_refs);

/* ---- port sets -------------------------------------------------------------------- */

static int set_member(uint32_t name, uint32_t set, bool add) {
    int result = KERN_SUCCESS;
    pthread_mutex_lock(&table_lock);
    struct port *p = find(name), *s = find(set);
    if (!p || !s) result = KERN_INVALID_NAME;
    else if (!p->receive || s->kind != PORT_SET) result = KERN_INVALID_RIGHT;
    else {
        struct epoll_event ev = {.events = EPOLLIN, .data.u32 = p->name};
        if (epoll_ctl(s->rfd, add ? EPOLL_CTL_ADD : EPOLL_CTL_DEL, p->rfd, &ev) < 0 && !(add && errno == EEXIST))
            result = add ? KERN_RESOURCE_SHORTAGE : KERN_NOT_IN_SET;
    }
    pthread_mutex_unlock(&table_lock);
    return result;
}
static int d_mach_port_insert_member(uint32_t task, uint32_t name, uint32_t set) { return set_member(name, set, true); }
DX_FN(mach_port_insert_member);
static int d_mach_port_extract_member(uint32_t task, uint32_t name, uint32_t set) { return set_member(name, set, false); }
DX_FN(mach_port_extract_member);
static int d_mach_port_move_member(uint32_t task, uint32_t name, uint32_t after) {
    pthread_mutex_lock(&table_lock);
    struct port *p = find(name);
    for (uint32_t i = 1; p && p->receive && i < table_size; i++)
        if (table[i] && table[i]->kind == PORT_SET && table[i]->name != after)
            epoll_ctl(table[i]->rfd, EPOLL_CTL_DEL, p->rfd, NULL);
    pthread_mutex_unlock(&table_lock);
    return !p ? KERN_INVALID_NAME : after ? set_member(name, after, true) : KERN_SUCCESS;
}
DX_FN(mach_port_move_member);

/* ---- attributes --------------------------------------------------------------------- */

struct port_status {
    uint32_t pset, seqno, mscount, qlimit, msgcount, sorights;
    int32_t srights, pdrequest, nsrequest;
    uint32_t flags;
};
static int d_mach_port_get_attributes(uint32_t task, uint32_t name, int flavor, uint32_t *info, uint32_t *count) {
    pthread_mutex_lock(&table_lock);
    struct port *p = find(name);
    int result = !p ? KERN_INVALID_NAME : !p->receive ? KERN_INVALID_RIGHT : KERN_SUCCESS;
    if (!result && flavor == 1 && *count >= 1) { /* MACH_PORT_LIMITS_INFO */
        info[0] = p->qlimit;
        *count = 1;
    } else if (!result && flavor == 2 && *count >= sizeof(struct port_status) / 4) { /* MACH_PORT_RECEIVE_STATUS */
        struct pollfd pf = {.fd = p->rfd, .events = POLLIN};
        struct port_status s = {.seqno = p->seqno, .qlimit = p->qlimit, .srights = p->sends != 0};
        s.msgcount = poll(&pf, 1, 0) > 0;
        memcpy(info, &s, sizeof s);
        *count = sizeof s / 4;
    } else if (!result) result = KERN_INVALID_ARGUMENT;
    pthread_mutex_unlock(&table_lock);
    return result;
}
DX_FN(mach_port_get_attributes);
static int d_mach_port_set_attributes(uint32_t task, uint32_t name, int flavor, const uint32_t *info, uint32_t count) {
    pthread_mutex_lock(&table_lock);
    struct port *p = find(name);
    if (p && flavor == 1 && count >= 1) p->qlimit = info[0];
    pthread_mutex_unlock(&table_lock);
    return p ? KERN_SUCCESS : KERN_INVALID_NAME;
}
DX_FN(mach_port_set_attributes);
static int d_mach_port_set_context(uint32_t task, uint32_t name, uint64_t context) {
    pthread_mutex_lock(&table_lock);
    struct port *p = find(name);
    if (p) p->context = context;
    pthread_mutex_unlock(&table_lock);
    return p ? KERN_SUCCESS : KERN_INVALID_NAME;
}
DX_FN(mach_port_set_context);
static int d_mach_port_get_context(uint32_t task, uint32_t name, uint64_t *context) {
    pthread_mutex_lock(&table_lock);
    struct port *p = find(name);
    if (p) *context = p->context;
    pthread_mutex_unlock(&table_lock);
    return p ? KERN_SUCCESS : KERN_INVALID_NAME;
}
DX_FN(mach_port_get_context);
/* Guards catch a program's own mistakes; the context is kept, nothing is enforced. */
static int d_mach_port_guard(uint32_t task, uint32_t name, uint64_t guard, int strict) {
    return d_mach_port_set_context(task, name, guard);
}
DX_FN(mach_port_guard);
static int d_mach_port_unguard(uint32_t task, uint32_t name, uint64_t guard) {
    return d_mach_port_set_context(task, name, 0);
}
DX_FN(mach_port_unguard);
static int d_mach_port_peek(uint32_t task, uint32_t name, uint32_t trailer, uint32_t *seqno, uint32_t *size,
                            int32_t *id, void *info, uint32_t *count) {
    struct port *p = hold_receiver(name);
    if (!p) return KERN_INVALID_NAME;
    struct wire w;
    int result = KERN_FAILURE;
    if (p->kind != PORT_SET && recv(p->rfd, &w, sizeof w, MSG_PEEK | MSG_DONTWAIT) == sizeof w) {
        if (size) *size = w.body;
        if (seqno) *seqno = p->seqno;
        if (id) *id = 0;
        if (count) *count = 0;
        result = KERN_SUCCESS;
    }
    drop_unlocked(p);
    return result;
}
DX_FN(mach_port_peek);

/* ---- for kqueue, dispatch and kernel objects ------------------------------------------ */

int dx_mach_poll_fd(uint32_t name) {
    struct port *p = hold_receiver(name);
    if (!p) return -1;
    int fd = fcntl(p->rfd, F_DUPFD_CLOEXEC, FD_FLOOR);
    drop_unlocked(p);
    return fd;
}
int dx_mach_death_fd(uint32_t name) {
    pthread_mutex_lock(&table_lock);
    struct port *p = find(name);
    int fd = p && p->sfd >= 0 ? fcntl(p->sfd, F_DUPFD_CLOEXEC, FD_FLOOR) : -1;
    pthread_mutex_unlock(&table_lock);
    return fd;
}
uint32_t dx_mach_ready_port(uint32_t name) {
    struct port *p = hold_receiver(name);
    if (!p) return 0;
    uint32_t ready = 0;
    if (p->kind == PORT_SET) {
        struct port *m = ready_member(p, 0);
        if (m) {
            ready = m->name;
            drop_unlocked(m);
        }
    } else {
        struct pollfd pf = {.fd = p->rfd, .events = POLLIN};
        if (poll(&pf, 1, 0) > 0 && (pf.revents & POLLIN)) ready = name;
    }
    drop_unlocked(p);
    return ready;
}
uint32_t dx_mach_make_kobject(const struct dx_kobject *o) {
    pthread_mutex_lock(&table_lock);
    struct port *p = add_port(o->kind);
    uint32_t name = 0;
    if (p) {
        p->object = *o;
        p->object.fd = high_fd(o->fd);
        p->sends = 1;
        name = p->name;
    } else if (o->fd >= 0) close(o->fd);
    pthread_mutex_unlock(&table_lock);
    return name;
}
int dx_mach_get_kobject(uint32_t name, int kind, struct dx_kobject *o) {
    pthread_mutex_lock(&table_lock);
    struct port *p = find(name);
    bool ok = p && p->kind == kind;
    if (ok) *o = p->object;
    pthread_mutex_unlock(&table_lock);
    return ok;
}
pid_t dx_mach_task_pid(uint32_t task) {
    struct dx_kobject o;
    if (task == TASK_SELF) return getpid();
    return dx_mach_get_kobject(task, PORT_TASK, &o) ? (pid_t)o.a : -1;
}
static int d_pid_for_task(uint32_t task, int *pid) {
    *pid = dx_mach_task_pid(task);
    return *pid < 0 ? KERN_FAILURE : KERN_SUCCESS;
}
DX_FN(pid_for_task);
static int task_port(int pid, uint32_t *task) {
    if (pid == getpid()) {
        *task = TASK_SELF;
        return KERN_SUCCESS;
    }
    *task = kill(pid, 0) == 0 ? dx_mach_make_kobject(&(struct dx_kobject){PORT_TASK, -1, (uint64_t)pid, 0, 0}) : 0;
    return *task ? KERN_SUCCESS : KERN_FAILURE;
}
static int d_task_for_pid(uint32_t self, int pid, uint32_t *task) { return task_port(pid, task); }
DX_FN(task_for_pid);
static int d_task_name_for_pid(uint32_t self, int pid, uint32_t *task) { return task_port(pid, task); }
DX_FN(task_name_for_pid);

/* fileport: a descriptor as a send right */
static int d_fileport_makeport(int fd, uint32_t *port) {
    int copy = fcntl(fd, F_DUPFD_CLOEXEC, FD_FLOOR);
    if (copy < 0) return DX_RET(-1);
    *port = dx_mach_make_kobject(&(struct dx_kobject){PORT_FILE, copy, 0, 0, 0});
    return 0;
}
DX_FN(fileport_makeport);
static int d_fileport_makefd(uint32_t port) {
    struct dx_kobject o;
    if (!dx_mach_get_kobject(port, PORT_FILE, &o)) {
        dx_set_errno(22);
        return -1;
    }
    return DX_RET(fcntl(o.fd, F_DUPFD_CLOEXEC, 0));
}
DX_FN(fileport_makefd);

/* ---- the watcher: dead names and bootstrap lookups ---------------------------------------- */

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
                if (peer_gone(w->notify)) unlink_watch(w); /* the receive right is gone */
                else answer_lookup(w);
            } else if (w) {
                /* The notification carries a reference to the dead name. */
                pthread_mutex_lock(&table_lock);
                struct port *p = find(w->name);
                if (p) check_dead(p);
                if (p && p->dead) p->sends++;
                pthread_mutex_unlock(&table_lock);
                if (p) notify_through(w->notify, NOTIFY_DEAD_NAME, w->name);
                unlink_watch(w);
            }
            pthread_mutex_unlock(&watch_lock);
        }
    }
    return NULL;
}
static bool add_watch(struct watch *w, uint32_t events) { /* watch_lock held */
    if (watch_epoll < 0) {
        watch_epoll = high_fd(epoll_create1(EPOLL_CLOEXEC));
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
    if (id != NOTIFY_DEAD_NAME) return KERN_SUCCESS; /* see the top of the file */
    pthread_mutex_lock(&watch_lock);
    for (struct watch *w = watches, *next; w; w = next) { /* a new request replaces the old one */
        next = w->next;
        if (w->what == WATCH_DEATH && w->name == name) unlink_watch(w);
    }
    int result = KERN_SUCCESS;
    pthread_mutex_lock(&table_lock);
    struct port *p = find(name), *to = find(notify);
    struct watch *w = NULL;
    if (!in_table(name)) result = KERN_SUCCESS;
    else if (!p) result = KERN_INVALID_NAME;
    else if (p->kind != PORT_QUEUE || p->sfd < 0) result = KERN_SUCCESS;
    else if (notify && (!to || to->sfd < 0)) result = KERN_INVALID_CAPABILITY;
    else if (notify && (w = calloc(1, sizeof *w))) {
        w->what = WATCH_DEATH;
        w->name = name;
        w->fd = fcntl(p->sfd, F_DUPFD_CLOEXEC, FD_FLOOR);
        w->notify = fcntl(to->sfd, F_DUPFD_CLOEXEC, FD_FLOOR);
        if (disposition == MOVE_SEND_ONCE) consume(to, MOVE_SEND_ONCE);
    }
    pthread_mutex_unlock(&table_lock);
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
    w->fd = high_fd(socket(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC, 0));
    snprintf(w->service, sizeof w->service, "%s", service);
    if (w->fd < 0 || bind(w->fd, (struct sockaddr *)&a, len) < 0 || listen(w->fd, 64) < 0) {
        if (w->fd >= 0) close(w->fd);
        free(w);
        return BOOTSTRAP_NAME_IN_USE;
    }
    pthread_mutex_lock(&table_lock);
    struct port *p = find(name);
    if (p && p->sfd >= 0) {
        w->notify = fcntl(p->sfd, F_DUPFD_CLOEXEC, FD_FLOOR);
        w->id = p->id;
    }
    pthread_mutex_unlock(&table_lock);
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
        mod_refs(*name, RIGHT_RECEIVE, -1);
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
            pthread_mutex_lock(&table_lock);
            *name = enter_right(&r, &sfd);
            pthread_mutex_unlock(&table_lock);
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

/* ---- helpers MIG-generated code links against -------------------------------------------- */

static const uint8_t ndr_record[8] = {0, 0, 0, 0, 1, 0, 0, 0};
DX_EXPORT("_NDR_record", ndr_record);
static _Thread_local uint32_t mig_reply;
static uint32_t d_mig_get_reply_port(void) {
    if (!mig_reply) mig_reply = d_mach_reply_port();
    return mig_reply;
}
DX_FN(mig_get_reply_port);
static void d_mig_put_reply_port(uint32_t port) {}
DX_FN(mig_put_reply_port);
static void d_mig_dealloc_reply_port(uint32_t port) {
    if (mig_reply) mod_refs(mig_reply, RIGHT_RECEIVE, -1);
    mig_reply = 0;
}
DX_FN(mig_dealloc_reply_port);

static void destroy_right(uint32_t name, uint32_t type) {
    if (!name || name == ~0u) return;
    if (type == MOVE_RECEIVE) mod_refs(name, RIGHT_RECEIVE, -1);
    else if (type == MOVE_SEND || type == MOVE_SEND_ONCE) d_mach_port_deallocate(TASK_SELF, name);
}
static void d_mach_msg_destroy(struct mach_header *h) {
    destroy_right(h->remote, h->bits & 0x1f);
    if (!(h->bits & BITS_COMPLEX)) return;
    char *at = (char *)(h + 1) + 4;
    for (uint32_t i = 0, n = *(uint32_t *)(h + 1); i < n; i++) {
        uint8_t type = (uint8_t)at[11];
        if (type == DESC_PORT) {
            struct port_descriptor *d = (void *)at;
            destroy_right(d->name, d->disposition);
            at += sizeof *d;
            continue;
        }
        if (type == DESC_GUARDED) {
            struct guarded_descriptor *d = (void *)at;
            destroy_right(d->name, d->disposition);
        } else {
            struct ool_descriptor *d = (void *)at;
            size_t len = d->size;
            if (type == DESC_OOL_PORTS) {
                for (uint32_t k = 0; k < d->size; k++) destroy_right(((uint32_t *)d->address)[k], d->disposition);
                len *= sizeof(uint32_t);
            }
            if (d->address && len) munmap((void *)d->address, len);
        }
        at += 16;
    }
}
DX_FN(mach_msg_destroy);

static int serve(int (*demux)(void *, void *), uint32_t max, uint32_t name, int option, bool once) {
    int result;
    max += 68; /* the largest trailer */
    struct mach_header *in = malloc(max), *out = malloc(max);
    do {
        result = dx_mach_msg(in, MACH_RCV_MSG | option, 0, max, name, 0, 0);
        if (result) break;
        memset(out, 0, sizeof *out + 12);
        demux(in, out);
        int code = *(int *)((char *)out + 32); /* mig_reply_error_t.RetCode */
        if (!(out->bits & BITS_COMPLEX) && code) {
            if (code == -305) continue; /* MIG_NO_REPLY */
            in->remote = 0;
            d_mach_msg_destroy(in);
        }
        if (out->remote) result = dx_mach_msg(out, MACH_SEND_MSG, out->size, 0, 0, 0, 0);
        if (result == MACH_SEND_INVALID_DEST) result = 0;
    } while (!result && !once);
    free(in);
    free(out);
    return result;
}
static int d_mach_msg_server(int (*demux)(void *, void *), uint32_t max, uint32_t name, int option) {
    return serve(demux, max, name, option, false);
}
DX_FN(mach_msg_server);
static int d_mach_msg_server_once(int (*demux)(void *, void *), uint32_t max, uint32_t name, int option) {
    return serve(demux, max, name, option, true);
}
DX_FN(mach_msg_server_once);
