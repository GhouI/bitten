/* Mach ports inside one process: a port is a message queue, and mach_msg
 * sends to and receives from it. Crash reporters create a port, park a
 * thread on it and register it for exceptions; nothing in bitten raises
 * Mach exceptions (faults arrive as signals), so that thread just waits.
 * There is no bootstrap server: look-ups report an unknown service. */
#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <limits.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/resource.h>
#include <sys/uio.h>
#include <time.h>
#include <unistd.h>

#include "dx.h"

enum {
    KERN_SUCCESS = 0, KERN_INVALID_ADDRESS = 1, KERN_NO_SPACE = 3, KERN_INVALID_ARGUMENT = 4,
    KERN_FAILURE = 5, KERN_RESOURCE_SHORTAGE = 6, KERN_INVALID_NAME = 15, KERN_INVALID_RIGHT = 17,
    KERN_NOT_SUPPORTED = 46,
    MIG_BAD_ID = -303,
    BOOTSTRAP_UNKNOWN_SERVICE = 1102, BOOTSTRAP_NOT_PRIVILEGED = 1100,
    MACH_SEND_INVALID_DATA = 0x10000002, MACH_SEND_INVALID_DEST = 0x10000003,
    MACH_SEND_TIMED_OUT = 0x10000004, MACH_SEND_MSG_TOO_SMALL = 0x10000008, MACH_SEND_NO_BUFFER = 0x1000000d,
    MACH_RCV_INVALID_NAME = 0x10004002, MACH_RCV_TIMED_OUT = 0x10004003,
    MACH_RCV_TOO_LARGE = 0x10004004, MACH_RCV_PORT_DIED = 0x10004009,
};
enum { MACH_SEND_MSG = 1, MACH_RCV_MSG = 2, MACH_RCV_LARGE = 4, MACH_SEND_TIMEOUT = 0x10, MACH_RCV_TIMEOUT = 0x100 };
enum { QUEUE_LIMIT = 1024, TASK_SELF = 0x103 };
#define MSG_COMPLEX 0x80000000u

struct msg_header {
    uint32_t bits, size, remote, local, voucher;
    int32_t id;
};
_Static_assert(sizeof(struct msg_header) == 24, "Darwin mach_msg_header_t is 24 bytes");
struct msg_trailer { uint32_t type, size; };

struct message {
    struct message *next;
    struct msg_header head; /* followed by the body */
};

struct port {
    struct port *next;
    uint32_t name;
    unsigned kind;        /* the right the port was made with */
    int waiting;
    unsigned queued;
    bool dead;
    struct port *set;     /* the port set this port belongs to */
    struct message *first, *last;
};

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t changed;
static struct port *ports;
/* Clear of the fixed names in sys.c, thread ports and Mach semaphores. */
static uint32_t next_name = 0x20000003;

__attribute__((constructor)) static void ports_init(void) {
    pthread_condattr_t a;
    pthread_condattr_init(&a);
    pthread_condattr_setclock(&a, CLOCK_MONOTONIC);
    pthread_cond_init(&changed, &a);
    pthread_condattr_destroy(&a);
}

static struct port *find(uint32_t name) {
    for (struct port *p = ports; p; p = p->next)
        if (p->name == name && !p->dead) return p;
    return NULL;
}

static uint32_t make_port(unsigned kind) {
    struct port *p = calloc(1, sizeof *p);
    if (!p) return 0;
    p->kind = kind;
    pthread_mutex_lock(&lock);
    p->name = next_name;
    next_name += 0x100;
    p->next = ports;
    ports = p;
    pthread_mutex_unlock(&lock);
    return p->name;
}

static void discard_message(struct message *m, int buffers);
static void drop_messages(struct port *p) {
    while (p->first) {
        struct message *m = p->first;
        p->first = m->next;
        discard_message(m, INT_MAX);
    }
    p->last = NULL;
    p->queued = 0;
}

/* Called locked, with a dead port nobody waits on any more. */
static void reclaim(struct port *p) {
    if (!p->dead || p->waiting) return;
    for (struct port **l = &ports; *l; l = &(*l)->next)
        if (*l == p) { *l = p->next; break; }
    drop_messages(p);
    free(p);
}

static bool destroy_port(uint32_t name) {
    pthread_mutex_lock(&lock);
    struct port *p = find(name);
    if (p) {
        p->dead = true;
        for (struct port *q = ports; q; q = q->next) if (q->set == p) q->set = NULL;
        pthread_cond_broadcast(&changed);
        reclaim(p);
    }
    pthread_mutex_unlock(&lock);
    return p != NULL;
}

/* ---- names and rights ------------------------------------------------------- */

static int d_mach_port_allocate(uint32_t task, unsigned right, uint32_t *name) {
    (void)task;
    if (!name || (right != 1 && right != 3 && right != 4)) return KERN_INVALID_ARGUMENT;
    uint32_t n = make_port(right);
    if (!n) return KERN_RESOURCE_SHORTAGE;
    *name = n;
    return KERN_SUCCESS;
}
DX_FN(mach_port_allocate);
static uint32_t d_mach_reply_port(void) { return make_port(1); }
DX_FN(mach_reply_port);
DX_EXPORT("_mig_get_reply_port", d_mach_reply_port);
static int d_mach_port_destroy(uint32_t task, uint32_t name) {
    (void)task;
    return destroy_port(name) ? KERN_SUCCESS : KERN_INVALID_NAME;
}
DX_FN(mach_port_destroy);
static int d_mach_port_mod_refs(uint32_t task, uint32_t name, unsigned right, int delta) {
    /* Send rights carry no count here; dropping the receive right or the
     * port set right ends the port. */
    if ((right == 1 || right == 3) && delta < 0) return d_mach_port_destroy(task, name);
    return KERN_SUCCESS;
}
DX_FN(mach_port_mod_refs);
static int d_mach_port_insert_right(uint32_t task, uint32_t name, uint32_t poly, unsigned type) {
    (void)task; (void)type;
    if (name != poly) return KERN_INVALID_ARGUMENT;
    pthread_mutex_lock(&lock);
    bool ok = find(name) != NULL;
    pthread_mutex_unlock(&lock);
    return ok ? KERN_SUCCESS : KERN_INVALID_NAME;
}
DX_FN(mach_port_insert_right);
static int move_member(uint32_t member, uint32_t set) {
    pthread_mutex_lock(&lock);
    struct port *m = find(member), *s = set ? find(set) : NULL;
    int rc = !m || (set && !s) ? KERN_INVALID_NAME : s && s->kind != 3 ? KERN_INVALID_RIGHT : KERN_SUCCESS;
    if (!rc) {
        m->set = s;
        pthread_cond_broadcast(&changed);
    }
    pthread_mutex_unlock(&lock);
    return rc;
}
static int d_mach_port_move_member(uint32_t task, uint32_t member, uint32_t set) {
    (void)task;
    return move_member(member, set);
}
DX_FN(mach_port_move_member);
DX_EXPORT("_mach_port_insert_member", d_mach_port_move_member);
static int d_mach_port_extract_member(uint32_t task, uint32_t member, uint32_t set) {
    (void)task; (void)set;
    return move_member(member, 0);
}
DX_FN(mach_port_extract_member);
static int d_mach_port_set_attributes(uint32_t task, uint32_t name, int flavor, void *info, uint32_t count) {
    (void)task; (void)name; (void)flavor; (void)info; (void)count;
    return KERN_SUCCESS;
}
DX_FN(mach_port_set_attributes);

/* ---- mach_msg --------------------------------------------------------------- */

enum { DESC_PORT, DESC_OOL, DESC_OOL_PORTS, DESC_OOL_VOLATILE };

/* Out-of-line memory reaches the receiver as a copy of its own, which it
 * frees with vm_deallocate. The walk calls `each` for every such buffer and
 * stops when it answers false, giving how many buffers it had done. */
typedef bool (*ool_fn)(uint8_t *descriptor, size_t bytes);
static bool each_ool(struct msg_header *h, int limit, int *done, ool_fn each) {
    *done = 0;
    if (!(h->bits & MSG_COMPLEX)) return true;
    uint8_t *p = (uint8_t *)(h + 1), *end = (uint8_t *)h + h->size;
    if (end - p < 4) return false;
    uint32_t count;
    memcpy(&count, p, 4);
    p += 4;
    for (uint32_t i = 0; i < count && *done < limit; i++) {
        if (end - p < 12) return false;
        uint8_t type = p[11];
        if (type == DESC_PORT) { p += 12; continue; }
        if (type > DESC_OOL_VOLATILE || end - p < 16) return false;
        uint32_t n;
        memcpy(&n, p + 12, 4);
        if (!each(p, type == DESC_OOL_PORTS ? (size_t)n * 4 : n)) return false;
        ++*done;
        p += 16;
    }
    return true;
}
static void *ool_address(const uint8_t *d) {
    void *address;
    memcpy(&address, d, 8);
    return address;
}
static bool ool_copy(uint8_t *d, size_t bytes) {
    if (!bytes) return true;
    void *copy = mmap(NULL, bytes, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (copy == MAP_FAILED) return false;
    struct iovec to = {copy, bytes}, from = {ool_address(d), bytes};
    if (process_vm_readv(getpid(), &to, 1, &from, 1, 0) != (ssize_t)bytes) {
        munmap(copy, bytes);
        return false;
    }
    memcpy(d, &copy, 8);
    return true;
}
static bool ool_free(uint8_t *d, size_t bytes) {
    if (bytes) munmap(ool_address(d), bytes);
    return true;
}
/* The sender asked for its buffer to go with the message. */
static bool ool_consume(uint8_t *d, size_t bytes) { return d[8] ? ool_free(d, bytes) : true; }

/* A message nobody will receive takes its buffers with it. */
static void discard_message(struct message *m, int buffers) {
    int done;
    each_ool(&m->head, buffers, &done, ool_free);
    free(m);
}

static void deadline_after(struct timespec *ts, uint32_t ms) {
    clock_gettime(CLOCK_MONOTONIC, ts);
    ts->tv_sec += ms / 1000;
    ts->tv_nsec += (long)(ms % 1000) * 1000000;
    if (ts->tv_nsec >= 1000000000) { ts->tv_sec++; ts->tv_nsec -= 1000000000; }
}

static int send_message(const struct msg_header *h, uint32_t size, bool timed, uint32_t ms) {
    if (size < sizeof *h) return MACH_SEND_MSG_TOO_SMALL;
    struct message *m = malloc(sizeof *m - sizeof m->head + size);
    if (!m) return MACH_SEND_NO_BUFFER;
    memcpy(&m->head, h, size);
    m->next = NULL;
    m->head.size = size;
    /* The receiver sees its own port as local and the reply port as remote. */
    m->head.remote = h->local;
    m->head.local = h->remote;
    m->head.bits = (h->bits & ~0xffffu) | (h->bits & 0xff) << 8 | (h->bits >> 8 & 0xff);
    int copied, consumed;
    if (!each_ool(&m->head, INT_MAX, &copied, ool_copy)) {
        discard_message(m, copied);
        return MACH_SEND_INVALID_DATA;
    }
    struct timespec until;
    if (timed) deadline_after(&until, ms);
    pthread_mutex_lock(&lock);
    struct port *p;
    for (;;) {
        p = find(h->remote);
        if (!p || p->queued < QUEUE_LIMIT) break;
        int e = timed ? pthread_cond_timedwait(&changed, &lock, &until) : pthread_cond_wait(&changed, &lock);
        if (e == ETIMEDOUT) { pthread_mutex_unlock(&lock); discard_message(m, INT_MAX); return MACH_SEND_TIMED_OUT; }
    }
    if (!p || p->kind == 3) { pthread_mutex_unlock(&lock); discard_message(m, INT_MAX); return MACH_SEND_INVALID_DEST; }
    if (p->last) p->last->next = m;
    else p->first = m;
    p->last = m;
    p->queued++;
    pthread_cond_broadcast(&changed);
    pthread_mutex_unlock(&lock);
    each_ool((struct msg_header *)h, INT_MAX, &consumed, ool_consume);
    return KERN_SUCCESS;
}

static struct port *ready_port(struct port *p) {
    if (p->first) return p;
    if (p->kind == 3)
        for (struct port *q = ports; q; q = q->next)
            if (q->set == p && q->first && !q->dead) return q;
    return NULL;
}

static int receive_message(struct msg_header *h, uint32_t limit, uint32_t name, int options, uint32_t ms) {
    struct timespec until;
    bool timed = options & MACH_RCV_TIMEOUT;
    if (timed) deadline_after(&until, ms);
    pthread_mutex_lock(&lock);
    struct port *p = find(name), *from = NULL;
    if (!p) { pthread_mutex_unlock(&lock); return MACH_RCV_INVALID_NAME; }
    p->waiting++;
    int rc = KERN_SUCCESS;
    while (!p->dead && !(from = ready_port(p))) {
        int e = timed ? pthread_cond_timedwait(&changed, &lock, &until) : pthread_cond_wait(&changed, &lock);
        if (e == ETIMEDOUT) { rc = MACH_RCV_TIMED_OUT; break; }
    }
    p->waiting--;
    if (p->dead) rc = MACH_RCV_PORT_DIED;
    if (rc) { reclaim(p); pthread_mutex_unlock(&lock); return rc; }
    struct message *m = from->first;
    uint32_t size = m->head.size, padded = (size + 3) & ~3u;
    bool fits = padded + sizeof(struct msg_trailer) <= limit;
    if (!fits && (options & MACH_RCV_LARGE)) {
        /* The message stays queued; its size tells the caller what to bring. */
        if (limit >= sizeof *h) { *h = m->head; }
        pthread_mutex_unlock(&lock);
        return MACH_RCV_TOO_LARGE;
    }
    from->first = m->next;
    if (!from->first) from->last = NULL;
    from->queued--;
    pthread_cond_broadcast(&changed);
    pthread_mutex_unlock(&lock);
    if (fits) {
        memcpy(h, &m->head, size);
        memcpy((uint8_t *)h + padded, &(struct msg_trailer){0, sizeof(struct msg_trailer)}, sizeof(struct msg_trailer));
        free(m);
        return KERN_SUCCESS;
    }
    discard_message(m, INT_MAX);
    return MACH_RCV_TOO_LARGE;
}

/* mach_msg is no cancellation point: a thread cancelled while it waits here
 * goes at its next one, not holding the lock. */
static int exchange(struct msg_header *h, int options, uint32_t send_size, uint32_t rcv_size, uint32_t rcv_name,
                    uint32_t timeout) {
    int rc = KERN_SUCCESS, state;
    pthread_setcancelstate(PTHREAD_CANCEL_DISABLE, &state);
    if (options & MACH_SEND_MSG) rc = send_message(h, send_size, options & MACH_SEND_TIMEOUT, timeout);
    if (!rc && (options & MACH_RCV_MSG)) rc = receive_message(h, rcv_size, rcv_name, options, timeout);
    pthread_setcancelstate(state, NULL);
    return rc;
}
static int d_mach_msg(struct msg_header *h, int options, uint32_t send_size, uint32_t rcv_size, uint32_t rcv_name,
                      uint32_t timeout, uint32_t notify) {
    (void)notify;
    return exchange(h, options, send_size, rcv_size, rcv_name, timeout);
}
DX_FN(mach_msg);
static int d_mach_msg_send(struct msg_header *h) { return exchange(h, MACH_SEND_MSG, h->size, 0, 0, 0); }
DX_FN(mach_msg_send);
static int d_mach_msg_receive(struct msg_header *h) { return exchange(h, MACH_RCV_MSG, 0, h->size, h->local, 0); }
DX_FN(mach_msg_receive);

/* ---- bootstrap -------------------------------------------------------------- */

static uint32_t d_bootstrap_port = 0x303;
DX_EXPORT("_bootstrap_port", &d_bootstrap_port);
static int d_bootstrap_look_up(uint32_t bp, const char *service, uint32_t *port) {
    (void)bp; (void)service;
    if (port) *port = 0;
    return BOOTSTRAP_UNKNOWN_SERVICE;
}
DX_FN(bootstrap_look_up);
static int d_bootstrap_check_in(uint32_t bp, const char *service, uint32_t *port) {
    (void)bp; (void)service;
    if (port) *port = 0;
    return BOOTSTRAP_NOT_PRIVILEGED;
}
DX_FN(bootstrap_check_in);
static int d_bootstrap_register(uint32_t bp, const char *service, uint32_t port) {
    (void)bp; (void)service; (void)port;
    return BOOTSTRAP_NOT_PRIVILEGED;
}
DX_FN(bootstrap_register);
static int d_bootstrap_create_server(uint32_t bp, const char *cmd, uint32_t uid, int demand, uint32_t *port) {
    (void)bp; (void)cmd; (void)uid; (void)demand;
    if (port) *port = 0;
    return BOOTSTRAP_NOT_PRIVILEGED;
}
DX_FN(bootstrap_create_server);
DX_EXPORT("_bootstrap_create_service", d_bootstrap_check_in);
static int d_bootstrap_subset(uint32_t bp, uint32_t requestor, uint32_t *port) {
    (void)bp; (void)requestor;
    if (port) *port = 0;
    return BOOTSTRAP_NOT_PRIVILEGED;
}
DX_FN(bootstrap_subset);
static const char *d_bootstrap_strerror(int e) {
    switch (e) {
    case KERN_SUCCESS: return "Success";
    case BOOTSTRAP_NOT_PRIVILEGED: return "Permission denied";
    case BOOTSTRAP_UNKNOWN_SERVICE: return "Unknown service name";
    }
    return "unknown error code";
}
DX_FN(bootstrap_strerror);

/* ---- tasks and threads ------------------------------------------------------ */

/* The handler a program installs is remembered, so code that swaps
 * handlers and restores the old ones sees what it stored. */
enum { EXC_SLOTS = 14 };
static struct { uint32_t mask, port, behavior; int flavor; } exc_ports[EXC_SLOTS];
static unsigned exc_count;

static int get_exception_ports(uint32_t mask, uint32_t *masks, uint32_t *count, uint32_t *port,
                               uint32_t *behavior, int *flavor) {
    if (!count) return KERN_INVALID_ARGUMENT;
    uint32_t n = 0, cap = *count;
    pthread_mutex_lock(&lock);
    for (unsigned i = 0; i < exc_count && n < cap; i++) {
        if (!(exc_ports[i].mask & mask)) continue;
        masks[n] = exc_ports[i].mask & mask;
        port[n] = exc_ports[i].port;
        behavior[n] = exc_ports[i].behavior;
        flavor[n] = exc_ports[i].flavor;
        n++;
    }
    pthread_mutex_unlock(&lock);
    *count = n;
    return KERN_SUCCESS;
}
static int set_exception_ports(uint32_t mask, uint32_t port, uint32_t behavior, int flavor) {
    int rc = KERN_SUCCESS;
    pthread_mutex_lock(&lock);
    unsigned kept = 0;
    for (unsigned i = 0; i < exc_count; i++) {
        exc_ports[i].mask &= ~mask;
        if (exc_ports[i].mask) exc_ports[kept++] = exc_ports[i];
    }
    exc_count = kept;
    if (port && mask) {
        if (exc_count == EXC_SLOTS) rc = KERN_RESOURCE_SHORTAGE;
        else {
            exc_ports[exc_count].mask = mask;
            exc_ports[exc_count].port = port;
            exc_ports[exc_count].behavior = behavior;
            exc_ports[exc_count++].flavor = flavor;
        }
    }
    pthread_mutex_unlock(&lock);
    return rc;
}
static int d_task_get_exception_ports(uint32_t task, uint32_t mask, uint32_t *masks, uint32_t *count, uint32_t *port,
                                      uint32_t *behavior, int *flavor) {
    (void)task;
    return get_exception_ports(mask, masks, count, port, behavior, flavor);
}
DX_FN(task_get_exception_ports);
DX_EXPORT("_host_get_exception_ports", d_task_get_exception_ports);
static int d_task_set_exception_ports(uint32_t task, uint32_t mask, uint32_t port, uint32_t behavior, int flavor) {
    (void)task;
    return set_exception_ports(mask, port, behavior, flavor);
}
DX_FN(task_set_exception_ports);
static int d_task_swap_exception_ports(uint32_t task, uint32_t mask, uint32_t port, uint32_t behavior, int flavor,
                                       uint32_t *masks, uint32_t *count, uint32_t *old, uint32_t *old_behavior,
                                       int *old_flavor) {
    (void)task;
    int rc = get_exception_ports(mask, masks, count, old, old_behavior, old_flavor);
    return rc ? rc : set_exception_ports(mask, port, behavior, flavor);
}
DX_FN(task_swap_exception_ports);
static int d_thread_get_exception_ports(uint32_t thread, uint32_t mask, uint32_t *masks, uint32_t *count,
                                        uint32_t *port, uint32_t *behavior, int *flavor) {
    (void)thread; (void)mask; (void)masks; (void)port; (void)behavior; (void)flavor;
    if (!count) return KERN_INVALID_ARGUMENT;
    *count = 0;
    return KERN_SUCCESS;
}
DX_FN(thread_get_exception_ports);
static int d_thread_set_exception_ports(uint32_t thread, uint32_t mask, uint32_t port, uint32_t behavior, int flavor) {
    (void)thread; (void)mask; (void)port; (void)behavior; (void)flavor;
    return KERN_SUCCESS;
}
DX_FN(thread_set_exception_ports);
/* The MIG servers answer FALSE for a message they do not know, and set the
 * reply's error; no exception message is ever produced here. */
static int d_exc_server(const struct msg_header *in, struct msg_header *out) {
    struct { struct msg_header h; uint64_t ndr; int32_t code; } r = {0};
    r.h.bits = in->bits & 0xff;
    r.h.size = 36;
    r.h.remote = in->remote;
    r.h.id = in->id + 100;
    r.code = MIG_BAD_ID;
    memcpy(out, &r, 36);
    return 0;
}
DX_FN(exc_server);
DX_EXPORT("_mach_exc_server", d_exc_server);
static int d_exception_raise(uint32_t port, uint32_t thread, uint32_t task, int exception, int *code, uint32_t count) {
    (void)port; (void)thread; (void)task; (void)exception; (void)code; (void)count;
    return KERN_FAILURE;
}
DX_FN(exception_raise);

static int d_task_for_pid(uint32_t task, int pid, uint32_t *out) {
    (void)task;
    if (!out) return KERN_INVALID_ARGUMENT;
    *out = pid == getpid() ? TASK_SELF : 0;
    return *out ? KERN_SUCCESS : KERN_FAILURE;
}
DX_FN(task_for_pid);
static int d_pid_for_task(uint32_t task, int *pid) {
    if (!pid) return KERN_INVALID_ARGUMENT;
    *pid = task == TASK_SELF ? getpid() : -1;
    return task == TASK_SELF ? KERN_SUCCESS : KERN_FAILURE;
}
DX_FN(pid_for_task);
static int d_task_get_special_port(uint32_t task, int which, uint32_t *port) {
    (void)task;
    if (!port) return KERN_INVALID_ARGUMENT;
    *port = which == 4 ? d_bootstrap_port : which == 1 ? TASK_SELF : 0;
    return *port ? KERN_SUCCESS : KERN_FAILURE;
}
DX_FN(task_get_special_port);

static int d_mach_vm_read(uint32_t task, uint64_t address, uint64_t size, uint64_t *data, uint32_t *count) {
    if (task != TASK_SELF || !data || !count) return KERN_INVALID_ARGUMENT;
    void *copy = mmap(NULL, size ? size : 1, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (copy == MAP_FAILED) return KERN_NO_SPACE;
    /* process_vm_readv reports an unmapped source instead of faulting. */
    struct iovec to = {copy, size}, from = {(void *)address, size};
    if (size && process_vm_readv(getpid(), &to, 1, &from, 1, 0) != (ssize_t)size) {
        munmap(copy, size);
        return KERN_INVALID_ADDRESS;
    }
    *data = (uint64_t)copy;
    *count = (uint32_t)size;
    return KERN_SUCCESS;
}
DX_FN(mach_vm_read);

/* Another thread cannot be stopped or inspected from here. */
static int thread_unsupported(uint32_t thread) { (void)thread; return KERN_NOT_SUPPORTED; }
DX_EXPORT("_thread_suspend", thread_unsupported);
DX_EXPORT("_thread_resume", thread_unsupported);
DX_EXPORT("_task_suspend", thread_unsupported);
DX_EXPORT("_task_resume", thread_unsupported);
static int d_thread_get_state(uint32_t thread, int flavor, void *state, uint32_t *count) {
    (void)thread; (void)flavor; (void)state;
    if (count) *count = 0;
    return KERN_NOT_SUPPORTED;
}
DX_FN(thread_get_state);

/* The kernel hands lists back in memory the caller frees with vm_deallocate. */
static int d_task_threads(uint32_t task, uint32_t **threads, uint32_t *count) {
    if (task != TASK_SELF || !threads || !count) return KERN_INVALID_ARGUMENT;
    DIR *d = opendir("/proc/self/task");
    if (!d) return KERN_FAILURE;
    uint32_t n = 0, cap = 0, *list = NULL;
    for (struct dirent *e; (e = readdir(d));) {
        if (e->d_name[0] == '.') continue;
        if (n == cap) {
            uint32_t *bigger = realloc(list, (cap = cap ? cap * 2 : 64) * sizeof *list);
            if (!bigger) { free(list); closedir(d); return KERN_RESOURCE_SHORTAGE; }
            list = bigger;
        }
        list[n++] = (uint32_t)atoi(e->d_name);
    }
    closedir(d);
    size_t bytes = n * sizeof *list;
    void *out = mmap(NULL, bytes ? bytes : 1, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (out == MAP_FAILED) { free(list); return KERN_RESOURCE_SHORTAGE; }
    if (n) memcpy(out, list, bytes);
    free(list);
    *threads = out;
    *count = n;
    return KERN_SUCCESS;
}
DX_FN(task_threads);

struct mach_time_value { int32_t seconds, microseconds; };
static struct mach_time_value time_value(struct timeval t) {
    return (struct mach_time_value){(int32_t)t.tv_sec, (int32_t)t.tv_usec};
}
static int d_task_info(uint32_t task, int flavor, void *out, uint32_t *count) {
    if (task != TASK_SELF || !out || !count) return KERN_INVALID_ARGUMENT;
    unsigned long pages = 0, resident = 0;
    FILE *f = fopen("/proc/self/statm", "re");
    if (f) {
        if (fscanf(f, "%lu %lu", &pages, &resident) != 2) pages = resident = 0;
        fclose(f);
    }
    uint64_t virt = (uint64_t)pages * 4096, res = (uint64_t)resident * 4096;
    struct rusage ru;
    getrusage(RUSAGE_SELF, &ru);
    uint64_t peak = (uint64_t)ru.ru_maxrss * 1024;
    struct mach_time_value user = time_value(ru.ru_utime), sys = time_value(ru.ru_stime);
    enum { POLICY_TIMESHARE = 1 };
    struct __attribute__((packed)) { int32_t suspend; uint32_t virt, res; struct mach_time_value u, s; int32_t policy; }
        basic32 = {0, (uint32_t)virt, (uint32_t)res, user, sys, POLICY_TIMESHARE};
    struct __attribute__((packed)) { int32_t suspend; uint64_t virt, res; struct mach_time_value u, s; int32_t policy; }
        basic64 = {0, virt, res, user, sys, POLICY_TIMESHARE};
    struct { uint64_t virt, res, peak; struct mach_time_value u, s; int32_t policy, suspend; }
        basic = {virt, res, peak, user, sys, POLICY_TIMESHARE, 0};
    struct { struct mach_time_value u, s; } times = {user, sys};
    /* task_vm_info up to phys_footprint, the count its first revision had. */
    struct {
        uint64_t virt; int32_t regions, page_size; uint64_t res, peak, device, device_peak, internal,
        internal_peak, external, external_peak, reusable, reusable_peak, purgeable_pmap, purgeable_resident,
        purgeable_virtual, compressed, compressed_peak, compressed_lifetime, footprint;
    } vm = {.virt = virt, .page_size = 4096, .res = res, .peak = peak, .internal = res, .internal_peak = peak,
            .footprint = res};
    const void *from;
    size_t size;
    switch (flavor) {
    case 3: from = &times; size = sizeof times; break;       /* TASK_THREAD_TIMES_INFO */
    case 4: from = &basic32; size = sizeof basic32; break;   /* TASK_BASIC_INFO_32 */
    case 5: from = &basic64; size = sizeof basic64; break;   /* TASK_BASIC_INFO_64 */
    case 20: from = &basic; size = sizeof basic; break;      /* MACH_TASK_BASIC_INFO */
    case 22: from = &vm; size = sizeof vm; break;            /* TASK_VM_INFO */
    default: return KERN_INVALID_ARGUMENT;
    }
    size_t room = (size_t)*count * 4;
    if (flavor == 22) { if (size > room) size = room; }
    else if (room < size) return KERN_INVALID_ARGUMENT;
    memcpy(out, from, size);
    *count = (uint32_t)(size / 4);
    return KERN_SUCCESS;
}
DX_FN(task_info);

/* Clock services: 0 counts since boot, 1 is the calendar. */
enum { CLOCK_PORT = 0x20000001 };
static int d_host_get_clock_service(uint32_t host, int id, uint32_t *clock) {
    (void)host;
    if (!clock || (id != 0 && id != 1)) return KERN_INVALID_ARGUMENT;
    *clock = CLOCK_PORT + (uint32_t)id;
    return KERN_SUCCESS;
}
DX_FN(host_get_clock_service);
struct mach_timespec { uint32_t sec; int32_t nsec; };
static int d_clock_get_time(uint32_t clock, struct mach_timespec *t) {
    if (!t || (clock != CLOCK_PORT && clock != CLOCK_PORT + 1)) return KERN_INVALID_ARGUMENT;
    struct timespec ts;
    clock_gettime(clock == CLOCK_PORT ? CLOCK_MONOTONIC : CLOCK_REALTIME, &ts);
    t->sec = (uint32_t)ts.tv_sec;
    t->nsec = (int32_t)ts.tv_nsec;
    return KERN_SUCCESS;
}
DX_FN(clock_get_time);

/* ---- mappings --------------------------------------------------------------- */

static bool region_at(uint64_t address, uint64_t *lo, uint64_t *hi, int *prot, bool *shared) {
    FILE *f = fopen("/proc/self/maps", "re");
    if (!f) return false;
    char line[512], perms[8];
    bool found = false;
    while (!found && fgets(line, sizeof line, f)) {
        unsigned long a, b;
        if (sscanf(line, "%lx-%lx %7s", &a, &b, perms) != 3 || b <= address) continue;
        *lo = a;
        *hi = b;
        /* VM_PROT_READ, WRITE and EXECUTE have the values of PROT_*. */
        *prot = (perms[0] == 'r' ? 1 : 0) | (perms[1] == 'w' ? 2 : 0) | (perms[2] == 'x' ? 4 : 0);
        *shared = perms[3] == 's';
        found = true;
    }
    fclose(f);
    return found;
}

static int d_mach_vm_region_recurse(uint32_t task, uint64_t *address, uint64_t *size, uint32_t *depth, void *info,
                                    uint32_t *count) {
    struct __attribute__((packed)) {
        int32_t protection, max_protection; uint32_t inheritance; uint64_t offset;
        uint32_t user_tag, resident, now_private, swapped, dirtied, refs;
        uint16_t shadow_depth; uint8_t external_pager, share_mode;
        int32_t is_submap, behavior; uint32_t object_id; uint16_t wired, pad; uint32_t reusable; uint64_t object_id_full;
    } r = {0};
    if (task != TASK_SELF || !address || !size || !info || !count) return KERN_INVALID_ARGUMENT;
    uint64_t lo, hi;
    int prot;
    bool shared;
    if (!region_at(*address, &lo, &hi, &prot, &shared)) return KERN_INVALID_ADDRESS;
    r.protection = prot;
    r.max_protection = 7;
    r.inheritance = 1;
    r.resident = (uint32_t)((hi - lo) / 4096);
    r.refs = 1;
    r.share_mode = shared ? 4 : 2; /* SM_SHARED, SM_PRIVATE */
    size_t n = (size_t)*count * 4 < sizeof r ? (size_t)*count * 4 : sizeof r;
    memcpy(info, &r, n);
    *count = (uint32_t)(n / 4);
    *address = lo;
    *size = hi - lo;
    if (depth) *depth = 0;
    return KERN_SUCCESS;
}
DX_FN(mach_vm_region_recurse);

/* vm_remap within the task. Shared mappings are mapped a second time;
 * private ones are copied, which for the read-only code pages callers
 * duplicate (libffi's trampolines) is the same thing. */
static int d_vm_remap(uint32_t target, uint64_t *address, uint64_t size, uint64_t mask, int flags, uint32_t source,
                      uint64_t from, int copy, int *cur, int *max, int inherit) {
    (void)inherit;
    enum { VM_FLAGS_ANYWHERE = 1, VM_FLAGS_OVERWRITE = 0x4000 };
    if (target != TASK_SELF || source != TASK_SELF || !address || !size) return KERN_INVALID_ARGUMENT;
    size = (size + (from & 4095) + 4095) & ~4095ull;
    from &= ~4095ull;
    uint64_t lo, hi;
    int prot;
    bool shared;
    if (!region_at(from, &lo, &hi, &prot, &shared) || lo > from || hi < from + size) return KERN_INVALID_ADDRESS;
    int fixed = flags & VM_FLAGS_ANYWHERE ? 0 : flags & VM_FLAGS_OVERWRITE ? MAP_FIXED : MAP_FIXED_NOREPLACE;
    void *want = fixed ? (void *)*address : NULL, *got;
    size_t slack = !fixed && mask > 4095 ? mask + 1 : 0;
    got = mmap(want, size + slack, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | fixed, -1, 0);
    if (got == MAP_FAILED) return KERN_NO_SPACE;
    if (slack) {
        uint64_t base = (uint64_t)got, at = (base + mask) & ~mask;
        if (at > base) munmap(got, at - base);
        if (base + slack > at) munmap((void *)(at + size), base + slack - at);
        got = (void *)at;
    }
    if (shared && !copy) {
        if (mremap((void *)from, 0, size, MREMAP_MAYMOVE | MREMAP_FIXED, got) == MAP_FAILED) {
            munmap(got, size);
            return KERN_FAILURE;
        }
    } else {
        struct iovec to = {got, size}, src = {(void *)from, size};
        if (process_vm_readv(getpid(), &to, 1, &src, 1, 0) != (ssize_t)size || mprotect(got, size, prot) < 0) {
            munmap(got, size);
            return KERN_FAILURE;
        }
    }
    *address = (uint64_t)got;
    if (cur) *cur = prot;
    if (max) *max = 7;
    return KERN_SUCCESS;
}
DX_FN(vm_remap);
DX_EXPORT("_mach_vm_remap", d_vm_remap);
