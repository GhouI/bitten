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
 * any time, so that end says nothing about whether senders remain. A pipe
 * does: every send right, in a task or in a message, has its writing end open,
 * and the receiver, which reads, sees the hangup when none is left (the
 * no-senders notification). It opens a new writing end for each right it makes.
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
#include <stdlib.h>
#include <sys/epoll.h>
#include <sys/eventfd.h>
#include <sys/random.h>
#include <sys/resource.h>
#include <sys/socket.h>
#include <sys/un.h>

#include "mach_ipc.h"

/* ---- port names ------------------------------------------------------------ */

#define NAME_BASE 0x10000000u
#define MAX_PORTS (1u << 20)
pthread_mutex_t dx_mach_table_lock = PTHREAD_MUTEX_INITIALIZER;
static struct port **table;
static uint8_t *generations;
static uint32_t table_size, table_next = 1;

bool dx_mach_in_table(uint32_t name) { return name >= NAME_BASE && name < NAME_BASE + (MAX_PORTS << 8); }

struct port *dx_mach_find(uint32_t name) { /* table_lock held */
    if (!dx_mach_in_table(name)) return NULL;
    uint32_t i = (name - NAME_BASE) >> 8;
    struct port *p = i < table_size ? table[i] : NULL;
    return p && p->name == name ? p : NULL;
}
struct port *dx_mach_find_id(uint64_t id) {
    for (uint32_t i = 1; i < table_size; i++)
        if (table[i] && table[i]->kind == PORT_QUEUE && !table[i]->once && !table[i]->dead && table[i]->id == id)
            return table[i];
    return NULL;
}
struct port *dx_mach_add_port(int kind) {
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
    p->rfd = p->sfd = p->object.fd = p->idle = p->hold = -1;
    p->qlimit = 5;
    pthread_mutex_init(&p->receiving, NULL);
    table[i] = p;
    return p;
}
struct port *dx_mach_hold(struct port *p) {
    if (p) p->refs++;
    return p;
}
void dx_mach_drop(struct port *p) { /* table_lock held */
    if (--p->refs) return;
    if (p->rfd >= 0) close(p->rfd);
    if (p->sfd >= 0) close(p->sfd);
    if (p->object.fd >= 0) close(p->object.fd);
    if (p->idle >= 0) close(p->idle);
    if (p->hold >= 0) close(p->hold);
    pthread_mutex_destroy(&p->receiving);
    free(p);
}
void dx_mach_drop_unlocked(struct port *p) {
    pthread_mutex_lock(&dx_mach_table_lock);
    dx_mach_drop(p);
    pthread_mutex_unlock(&dx_mach_table_lock);
}
void dx_mach_remove_name(struct port *p) {
    table[(p->name - NAME_BASE) >> 8] = NULL;
    dx_mach_drop(p);
}

/* ---- descriptors ------------------------------------------------------------ */

int dx_mach_high_fd(int fd) {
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
    p->rfd = dx_mach_high_fd(sv[0]);
    p->sfd = dx_mach_high_fd(sv[1]);
    p->receive = true;
    p->id = new_identity();
    return true;
}
bool dx_mach_peer_gone(int sfd) {
    struct pollfd pf = {.fd = sfd};
    return poll(&pf, 1, 0) > 0 && (pf.revents & (POLLHUP | POLLERR));
}
/* A send right whose port died is a dead name from then on. */
void dx_mach_check_dead(struct port *p) {
    if (p->kind != PORT_QUEUE || p->receive || p->dead || !dx_mach_peer_gone(p->sfd)) return;
    p->dead = true;
    p->once = false;
    if (!p->sends) p->sends = 1;
}

/* ---- who can send ------------------------------------------------------------ */

int dx_mach_new_sender(struct port *p) {
    if (p->idle >= 0) {
        char path[32];
        snprintf(path, sizeof path, "/proc/self/fd/%d", p->idle);
        return dx_mach_high_fd(open(path, O_WRONLY | O_CLOEXEC));
    }
    int ends[2];
    if (pipe2(ends, O_CLOEXEC) < 0) return -1;
    p->idle = dx_mach_high_fd(ends[0]);
    return dx_mach_high_fd(ends[1]);
}
void dx_mach_make_send(struct port *p) {
    p->mscount++;
    int fd = dx_mach_new_sender(p);
    if (p->hold < 0) p->hold = fd;
    else if (fd >= 0) close(fd);
    p->sends++;
}
void dx_mach_sends_changed(struct port *p) {
    if (p->sends || p->hold < 0) return;
    close(p->hold);
    p->hold = -1;
}
bool dx_mach_has_senders(const struct port *p) {
    return p->sends || (p->idle >= 0 && !dx_mach_peer_gone(p->idle));
}

/* ---- naming rights ------------------------------------------------------------------ */

static int ask(uint32_t task, struct task_call *c) { /* a call that no right goes with */
    int fds[RIGHT_FDS];
    return dx_mach_ask_task(task, c, NULL, fds);
}
int d_mach_port_allocate(uint32_t task, uint32_t right, uint32_t *name) {
    if (!name || (right != RIGHT_RECEIVE && right != RIGHT_PORT_SET && right != RIGHT_DEAD_NAME))
        return KERN_INVALID_VALUE;
    if (task != TASK_SELF) {
        struct task_call c = {.op = CALL_ALLOCATE, .arg = right};
        int r = ask(task, &c);
        if (!r) *name = c.name;
        return r;
    }
    pthread_mutex_lock(&dx_mach_table_lock);
    struct port *p = dx_mach_add_port(right == RIGHT_PORT_SET ? PORT_SET : PORT_QUEUE);
    bool ok = p != NULL;
    if (p && right == RIGHT_PORT_SET) ok = (p->rfd = dx_mach_high_fd(epoll_create1(EPOLL_CLOEXEC))) >= 0;
    else if (p && right == RIGHT_DEAD_NAME) { p->dead = true; p->sends = 1; }
    else if (p) ok = make_queue(p);
    if (ok) *name = p->name;
    else if (p) dx_mach_remove_name(p);
    pthread_mutex_unlock(&dx_mach_table_lock);
    return ok ? KERN_SUCCESS : KERN_RESOURCE_SHORTAGE;
}
DX_FN(mach_port_allocate);
uint32_t d_mach_reply_port(void) {
    uint32_t name = 0;
    d_mach_port_allocate(TASK_SELF, RIGHT_RECEIVE, &name);
    return name;
}
DX_FN(mach_reply_port);

struct port_options { uint32_t flags, qlimit; uint64_t reserved[2]; };
#define MPO_QLIMIT 0x2
#define MPO_INSERT_SEND_RIGHT 0x10
static int d_mach_port_construct(uint32_t task, const struct port_options *o, uint64_t context, uint32_t *name) {
    if (task != TASK_SELF) {
        struct task_call c = {.op = CALL_CONSTRUCT, .wide = context, .arg = o ? o->flags : 0, .count = o ? o->qlimit : 0};
        int r = ask(task, &c);
        if (!r) *name = c.name;
        return r;
    }
    int r = d_mach_port_allocate(task, RIGHT_RECEIVE, name);
    if (r) return r;
    pthread_mutex_lock(&dx_mach_table_lock);
    struct port *p = dx_mach_find(*name);
    p->context = context;
    if (o && (o->flags & MPO_INSERT_SEND_RIGHT)) dx_mach_make_send(p);
    if (o && (o->flags & MPO_QLIMIT)) p->qlimit = o->qlimit;
    pthread_mutex_unlock(&dx_mach_table_lock);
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
    if (p->refs > 1 && (p->sfd = dx_mach_high_fd(eventfd(1, EFD_CLOEXEC))) >= 0) {
        struct epoll_event ee = {.events = EPOLLIN};
        epoll_ctl(p->rfd, EPOLL_CTL_ADD, p->sfd, &ee);
    }
    dx_mach_remove_name(p);
}

int dx_mach_notify_through(int sfd, int32_t id, uint32_t value) {
    struct {
        struct mach_header h;
        uint8_t ndr[8];
        uint32_t value;
    } m = {{MOVE_SEND_ONCE, sizeof m, 0, 0, 0, id}, {0, 0, 0, 0, 1, 0, 0, 0}, value};
    if (id == NOTIFY_SEND_ONCE) m.h.size = sizeof m.h;
    struct wire_right none = {0};
    struct outgoing o = {&none, NULL, 1, 0, 1};
    struct wire w = {.body = m.h.size, .rights = 1, .via = MOVE_SEND_ONCE};
    dx_mach_fill_sender(&w);
    struct iovec v = {&m, m.h.size};
    return dx_mach_transmit(sfd, &w, &o, &v, 1, m.h.size, true, 0);
}

int dx_mach_mod_refs(uint32_t name, uint32_t right, int delta) {
    if (!dx_mach_in_table(name)) return name ? KERN_SUCCESS : KERN_INVALID_NAME;
    int result = KERN_SUCCESS, orphan = -1;
    pthread_mutex_lock(&dx_mach_table_lock);
    struct port *p = dx_mach_find(name);
    if (p) dx_mach_check_dead(p);
    if (!p) result = KERN_INVALID_NAME;
    else switch (right) {
    case RIGHT_RECEIVE:
        if (!p->receive) result = KERN_INVALID_RIGHT;
        else if (delta == -1) {
            destroy_receive(p);
            if (!p->sends) dx_mach_remove_name(p);
            else dx_mach_check_dead(p);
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
            dx_mach_sends_changed(p);
            if (!p->sends && !p->receive) {
                if (p->once && !p->dead) orphan = fcntl(p->sfd, F_DUPFD_CLOEXEC, FD_FLOOR);
                dx_mach_remove_name(p);
            }
        }
        break;
    }
    default: result = KERN_INVALID_VALUE;
    }
    pthread_mutex_unlock(&dx_mach_table_lock);
    if (orphan >= 0) { /* a send-once right always produces exactly one message */
        dx_mach_notify_through(orphan, NOTIFY_SEND_ONCE, 0);
        close(orphan);
    }
    return result;
}
static int d_mach_port_mod_refs(uint32_t task, uint32_t name, uint32_t right, int delta) {
    if (task != TASK_SELF) {
        struct task_call c = {.op = CALL_MOD_REFS, .name = name, .arg = right, .delta = delta};
        return ask(task, &c);
    }
    return dx_mach_mod_refs(name, right, delta);
}
DX_FN(mach_port_mod_refs);
int d_mach_port_deallocate(uint32_t task, uint32_t name) {
    if (task != TASK_SELF) {
        struct task_call c = {.op = CALL_DEALLOCATE, .name = name};
        return ask(task, &c);
    }
    if (!dx_mach_in_table(name)) return name ? KERN_SUCCESS : KERN_INVALID_NAME;
    pthread_mutex_lock(&dx_mach_table_lock);
    struct port *p = dx_mach_find(name);
    if (p) dx_mach_check_dead(p);
    uint32_t right = !p ? 0 : p->dead ? RIGHT_DEAD_NAME : p->once ? RIGHT_SEND_ONCE : RIGHT_SEND;
    pthread_mutex_unlock(&dx_mach_table_lock);
    return p ? dx_mach_mod_refs(name, right, -1) : KERN_INVALID_NAME;
}
DX_FN(mach_port_deallocate);
static int d_mach_port_destroy(uint32_t task, uint32_t name) {
    if (task != TASK_SELF) {
        struct task_call c = {.op = CALL_DESTROY, .name = name};
        return ask(task, &c);
    }
    if (!dx_mach_in_table(name)) return name ? KERN_SUCCESS : KERN_INVALID_NAME;
    pthread_mutex_lock(&dx_mach_table_lock);
    struct port *p = dx_mach_find(name);
    if (p) {
        if (p->receive) destroy_receive(p);
        if (p->kind == PORT_SET) remove_set(p);
        else dx_mach_remove_name(p);
    }
    pthread_mutex_unlock(&dx_mach_table_lock);
    return p ? KERN_SUCCESS : KERN_INVALID_NAME;
}
DX_FN(mach_port_destroy);
static int d_mach_port_destruct(uint32_t task, uint32_t name, int send_delta, uint64_t guard) {
    if (task != TASK_SELF) {
        struct task_call c = {.op = CALL_DESTRUCT, .name = name, .delta = send_delta};
        return ask(task, &c);
    }
    if (send_delta) dx_mach_mod_refs(name, RIGHT_SEND, send_delta);
    return dx_mach_mod_refs(name, RIGHT_RECEIVE, -1);
}
DX_FN(mach_port_destruct);

static int insert_there(uint32_t task, uint32_t name, uint32_t from, uint32_t disposition) {
    struct task_call c = {.op = CALL_INSERT_RIGHT, .name = name};
    struct outgoing o = {0};
    int fds[RIGHT_FDS];
    pthread_mutex_lock(&dx_mach_table_lock);
    int result = dx_mach_out_right(&o, from, disposition) || !o.rights[0].type ? KERN_INVALID_CAPABILITY : KERN_SUCCESS;
    pthread_mutex_unlock(&dx_mach_table_lock);
    if (!result) {
        c.right = o.rights[0];
        result = dx_mach_ask_task(task, &c, &o, fds);
    }
    if (!result) {
        pthread_mutex_lock(&dx_mach_table_lock);
        struct port *p = dx_mach_find(from);
        if (p) dx_mach_consume(p, disposition);
        pthread_mutex_unlock(&dx_mach_table_lock);
    }
    dx_mach_out_free(&o);
    return result;
}
static int d_mach_port_insert_right(uint32_t task, uint32_t name, uint32_t from, uint32_t disposition) {
    if (task != TASK_SELF) return insert_there(task, name, from, disposition);
    int result = KERN_SUCCESS;
    pthread_mutex_lock(&dx_mach_table_lock);
    struct port *p = dx_mach_find(name);
    if (!p) result = KERN_INVALID_NAME;
    else if (from != name) result = KERN_NAME_EXISTS; /* naming a right anew is not supported */
    else if (disposition == MAKE_SEND && p->receive) dx_mach_make_send(p);
    else if (disposition == COPY_SEND && p->sends && !p->once) p->sends++;
    else if (disposition != MOVE_SEND || !p->sends) result = KERN_INVALID_CAPABILITY;
    pthread_mutex_unlock(&dx_mach_table_lock);
    return result;
}
DX_FN(mach_port_insert_right);
int dx_mach_extract_right(uint32_t name, uint32_t disposition, uint32_t *out, uint32_t *type) {
    int result = KERN_SUCCESS;
    if (!dx_mach_in_table(name)) {
        *out = name;
        *type = MOVE_SEND;
        return result;
    }
    pthread_mutex_lock(&dx_mach_table_lock);
    struct port *p = dx_mach_find(name);
    if (!p) result = KERN_INVALID_NAME;
    else if (disposition == MAKE_SEND_ONCE && p->receive) {
        struct port *q = dx_mach_add_port(PORT_QUEUE);
        if (q && (q->sfd = fcntl(p->sfd, F_DUPFD_CLOEXEC, FD_FLOOR)) >= 0) {
            q->id = p->id;
            q->once = true;
            q->sends = 1;
            *out = q->name;
            *type = MOVE_SEND_ONCE;
        } else {
            if (q) dx_mach_remove_name(q);
            result = KERN_RESOURCE_SHORTAGE;
        }
    } else if ((disposition == MAKE_SEND && p->receive) || (disposition == COPY_SEND && p->sends && !p->once)) {
        if (disposition == MAKE_SEND) dx_mach_make_send(p);
        else p->sends++;
        *out = name;
        *type = MOVE_SEND;
    } else if ((disposition == MOVE_SEND || disposition == MOVE_SEND_ONCE) && p->sends) {
        *out = name;
        *type = disposition;
    } else result = KERN_INVALID_RIGHT;
    pthread_mutex_unlock(&dx_mach_table_lock);
    return result;
}
static int d_mach_port_extract_right(uint32_t task, uint32_t name, uint32_t disposition, uint32_t *out, uint32_t *type) {
    if (task != TASK_SELF) {
        struct task_call c = {.op = CALL_EXTRACT_RIGHT, .name = name, .arg = disposition};
        int fds[RIGHT_FDS], r = dx_mach_ask_task(task, &c, NULL, fds);
        if (r) return r;
        pthread_mutex_lock(&dx_mach_table_lock);
        *out = dx_mach_enter_right(&c.right, fds);
        pthread_mutex_unlock(&dx_mach_table_lock);
        *type = c.right.type;
        return *out ? KERN_SUCCESS : KERN_RESOURCE_SHORTAGE;
    }
    return dx_mach_extract_right(name, disposition, out, type);
}
DX_FN(mach_port_extract_right);

static int d_mach_port_type(uint32_t task, uint32_t name, uint32_t *type) {
    if (task != TASK_SELF) {
        struct task_call c = {.op = CALL_TYPE, .name = name};
        int r = ask(task, &c);
        if (!r) *type = c.arg;
        return r;
    }
    if (!dx_mach_in_table(name)) {
        *type = name ? TYPE_OF(RIGHT_SEND) : 0;
        return name ? KERN_SUCCESS : KERN_INVALID_NAME;
    }
    pthread_mutex_lock(&dx_mach_table_lock);
    struct port *p = dx_mach_find(name);
    if (p) {
        dx_mach_check_dead(p);
        *type = p->kind == PORT_SET ? TYPE_OF(RIGHT_PORT_SET)
                : p->dead ? TYPE_OF(RIGHT_DEAD_NAME)
                : p->once ? TYPE_OF(RIGHT_SEND_ONCE)
                : (p->receive ? TYPE_OF(RIGHT_RECEIVE) : 0) | (p->sends ? TYPE_OF(RIGHT_SEND) : 0);
    }
    pthread_mutex_unlock(&dx_mach_table_lock);
    return p ? KERN_SUCCESS : KERN_INVALID_NAME;
}
DX_FN(mach_port_type);
static int d_mach_port_get_refs(uint32_t task, uint32_t name, uint32_t right, uint32_t *refs) {
    if (task != TASK_SELF) {
        struct task_call c = {.op = CALL_GET_REFS, .name = name, .arg = right};
        int r = ask(task, &c);
        if (!r) *refs = c.count;
        return r;
    }
    uint32_t type = 0;
    int r = d_mach_port_type(task, name, &type);
    if (r) return r;
    *refs = 0;
    if (!(type & TYPE_OF(right))) return KERN_SUCCESS;
    *refs = 1;
    if (!dx_mach_in_table(name) || right == RIGHT_RECEIVE || right == RIGHT_PORT_SET) return KERN_SUCCESS;
    pthread_mutex_lock(&dx_mach_table_lock);
    struct port *p = dx_mach_find(name);
    if (p) *refs = p->sends;
    pthread_mutex_unlock(&dx_mach_table_lock);
    return KERN_SUCCESS;
}
DX_FN(mach_port_get_refs);

/* ---- port sets -------------------------------------------------------------------- */

static int set_member(uint32_t name, uint32_t set, bool add) {
    int result = KERN_SUCCESS;
    pthread_mutex_lock(&dx_mach_table_lock);
    struct port *p = dx_mach_find(name), *s = dx_mach_find(set);
    if (!p || !s) result = KERN_INVALID_NAME;
    else if (!p->receive || s->kind != PORT_SET) result = KERN_INVALID_RIGHT;
    else {
        struct epoll_event ev = {.events = EPOLLIN, .data.u32 = p->name};
        if (epoll_ctl(s->rfd, add ? EPOLL_CTL_ADD : EPOLL_CTL_DEL, p->rfd, &ev) < 0 && !(add && errno == EEXIST))
            result = add ? KERN_RESOURCE_SHORTAGE : KERN_NOT_IN_SET;
    }
    pthread_mutex_unlock(&dx_mach_table_lock);
    return result;
}
static int d_mach_port_insert_member(uint32_t task, uint32_t name, uint32_t set) {
    if (task != TASK_SELF) {
        struct task_call c = {.op = CALL_INSERT_MEMBER, .name = name, .arg = set};
        return ask(task, &c);
    }
    return set_member(name, set, true);
}
DX_FN(mach_port_insert_member);
static int d_mach_port_extract_member(uint32_t task, uint32_t name, uint32_t set) {
    if (task != TASK_SELF) {
        struct task_call c = {.op = CALL_EXTRACT_MEMBER, .name = name, .arg = set};
        return ask(task, &c);
    }
    return set_member(name, set, false);
}
DX_FN(mach_port_extract_member);
static int d_mach_port_move_member(uint32_t task, uint32_t name, uint32_t after) {
    if (task != TASK_SELF) {
        struct task_call c = {.op = CALL_MOVE_MEMBER, .name = name, .arg = after};
        return ask(task, &c);
    }
    pthread_mutex_lock(&dx_mach_table_lock);
    struct port *p = dx_mach_find(name);
    for (uint32_t i = 1; p && p->receive && i < table_size; i++)
        if (table[i] && table[i]->kind == PORT_SET && table[i]->name != after)
            epoll_ctl(table[i]->rfd, EPOLL_CTL_DEL, p->rfd, NULL);
    pthread_mutex_unlock(&dx_mach_table_lock);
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
    if (task != TASK_SELF) {
        struct task_call c = {.op = CALL_GET_ATTRIBUTES, .name = name, .arg = (uint32_t)flavor, .count = *count < 16 ? *count : 16};
        int r = ask(task, &c);
        if (!r) { /* no more than there is room for, whatever the other process says */
            if (c.count < *count) *count = c.count;
            if (*count > 16) *count = 16;
            memcpy(info, c.info, *count * sizeof *info);
        }
        return r;
    }
    pthread_mutex_lock(&dx_mach_table_lock);
    struct port *p = dx_mach_find(name);
    int result = !p ? KERN_INVALID_NAME : !p->receive ? KERN_INVALID_RIGHT : KERN_SUCCESS;
    if (!result && flavor == 1 && *count >= 1) { /* MACH_PORT_LIMITS_INFO */
        info[0] = p->qlimit;
        *count = 1;
    } else if (!result && flavor == 2 && *count >= sizeof(struct port_status) / 4) { /* MACH_PORT_RECEIVE_STATUS */
        struct pollfd pf = {.fd = p->rfd, .events = POLLIN};
        struct port_status s = {.seqno = p->seqno, .qlimit = p->qlimit, .srights = dx_mach_has_senders(p), .mscount = p->mscount};
        s.msgcount = poll(&pf, 1, 0) > 0;
        memcpy(info, &s, sizeof s);
        *count = sizeof s / 4;
    } else if (!result) result = KERN_INVALID_ARGUMENT;
    pthread_mutex_unlock(&dx_mach_table_lock);
    return result;
}
DX_FN(mach_port_get_attributes);
static int d_mach_port_set_attributes(uint32_t task, uint32_t name, int flavor, const uint32_t *info, uint32_t count) {
    if (task != TASK_SELF) {
        struct task_call c = {.op = CALL_SET_ATTRIBUTES, .name = name, .arg = (uint32_t)flavor, .count = count < 16 ? count : 16};
        memcpy(c.info, info, c.count * sizeof *info);
        return ask(task, &c);
    }
    pthread_mutex_lock(&dx_mach_table_lock);
    struct port *p = dx_mach_find(name);
    if (p && flavor == 1 && count >= 1) p->qlimit = info[0];
    pthread_mutex_unlock(&dx_mach_table_lock);
    return p ? KERN_SUCCESS : KERN_INVALID_NAME;
}
DX_FN(mach_port_set_attributes);
static int d_mach_port_set_context(uint32_t task, uint32_t name, uint64_t context) {
    if (task != TASK_SELF) {
        struct task_call c = {.op = CALL_SET_CONTEXT, .name = name, .wide = context};
        return ask(task, &c);
    }
    pthread_mutex_lock(&dx_mach_table_lock);
    struct port *p = dx_mach_find(name);
    if (p) p->context = context;
    pthread_mutex_unlock(&dx_mach_table_lock);
    return p ? KERN_SUCCESS : KERN_INVALID_NAME;
}
DX_FN(mach_port_set_context);
static int d_mach_port_get_context(uint32_t task, uint32_t name, uint64_t *context) {
    if (task != TASK_SELF) {
        struct task_call c = {.op = CALL_GET_CONTEXT, .name = name};
        int r = ask(task, &c);
        if (!r) *context = c.wide;
        return r;
    }
    pthread_mutex_lock(&dx_mach_table_lock);
    struct port *p = dx_mach_find(name);
    if (p) *context = p->context;
    pthread_mutex_unlock(&dx_mach_table_lock);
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
    if (task != TASK_SELF) return KERN_NOT_SUPPORTED;
    struct port *p = dx_mach_hold_receiver(name);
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
    dx_mach_drop_unlocked(p);
    return result;
}
DX_FN(mach_port_peek);

/* ---- for another task (mach_remote.c) -------------------------------------------------- */

/* Naming a right anew is not supported here either. */
static int insert_from(struct task_call *c, int *fds) {
    int result = KERN_SUCCESS;
    pthread_mutex_lock(&dx_mach_table_lock);
    struct port *p = dx_mach_find(c->name);
    if (!p) result = KERN_NO_SPACE;
    else if (c->right.kind != PORT_QUEUE || c->right.type != MOVE_SEND || dx_mach_find_id(c->right.id) != p) result = KERN_NAME_EXISTS;
    else {
        dx_mach_enter_right(&c->right, fds);
        for (uint32_t i = 0; i < c->right.fds; i++) fds[i] = -1;
    }
    pthread_mutex_unlock(&dx_mach_table_lock);
    return result;
}
static int extract_for(struct task_call *c, struct outgoing *o) {
    int result = KERN_INVALID_RIGHT;
    pthread_mutex_lock(&dx_mach_table_lock);
    struct port *p = dx_mach_find(c->name);
    if (!p && (!c->name || dx_mach_in_table(c->name))) result = KERN_INVALID_NAME;
    else if (!dx_mach_out_right(o, c->name, c->arg) && o->rights[0].type) {
        c->right = o->rights[0];
        if (p) dx_mach_consume(p, c->arg);
        result = KERN_SUCCESS;
    }
    pthread_mutex_unlock(&dx_mach_table_lock);
    return result;
}
void dx_mach_serve_call(struct task_call *c, int *fds, struct outgoing *o) {
    struct port_options options = {.flags = c->arg, .qlimit = c->count};
    int r = KERN_INVALID_ARGUMENT;
    if ((c->op == CALL_GET_ATTRIBUTES || c->op == CALL_SET_ATTRIBUTES) && c->count > 16) c->count = 16;
    switch ((enum task_op)c->op) {
    case CALL_ALLOCATE: r = d_mach_port_allocate(TASK_SELF, c->arg, &c->name); break;
    case CALL_CONSTRUCT: r = d_mach_port_construct(TASK_SELF, &options, c->wide, &c->name); break;
    case CALL_MOD_REFS: r = d_mach_port_mod_refs(TASK_SELF, c->name, c->arg, c->delta); break;
    case CALL_DEALLOCATE: r = d_mach_port_deallocate(TASK_SELF, c->name); break;
    case CALL_DESTROY: r = d_mach_port_destroy(TASK_SELF, c->name); break;
    case CALL_DESTRUCT: r = d_mach_port_destruct(TASK_SELF, c->name, c->delta, 0); break;
    case CALL_INSERT_RIGHT: r = insert_from(c, fds); break;
    case CALL_EXTRACT_RIGHT: r = extract_for(c, o); break;
    case CALL_TYPE: r = d_mach_port_type(TASK_SELF, c->name, &c->arg); break;
    case CALL_GET_REFS: r = d_mach_port_get_refs(TASK_SELF, c->name, c->arg, &c->count); break;
    case CALL_INSERT_MEMBER: r = d_mach_port_insert_member(TASK_SELF, c->name, c->arg); break;
    case CALL_EXTRACT_MEMBER: r = d_mach_port_extract_member(TASK_SELF, c->name, c->arg); break;
    case CALL_MOVE_MEMBER: r = d_mach_port_move_member(TASK_SELF, c->name, c->arg); break;
    case CALL_GET_ATTRIBUTES: r = d_mach_port_get_attributes(TASK_SELF, c->name, (int)c->arg, c->info, &c->count); break;
    case CALL_SET_ATTRIBUTES: r = d_mach_port_set_attributes(TASK_SELF, c->name, (int)c->arg, c->info, c->count); break;
    case CALL_SET_CONTEXT: r = d_mach_port_set_context(TASK_SELF, c->name, c->wide); break;
    case CALL_GET_CONTEXT: r = d_mach_port_get_context(TASK_SELF, c->name, &c->wide); break;
    }
    if (c->op != CALL_EXTRACT_RIGHT || r) memset(&c->right, 0, sizeof c->right);
    c->result = r;
}

/* ---- for kqueue, dispatch and kernel objects ------------------------------------------ */

int dx_mach_poll_fd(uint32_t name) {
    struct port *p = dx_mach_hold_receiver(name);
    if (!p) return -1;
    int fd = fcntl(p->rfd, F_DUPFD_CLOEXEC, FD_FLOOR);
    dx_mach_drop_unlocked(p);
    return fd;
}
int dx_mach_death_fd(uint32_t name) {
    pthread_mutex_lock(&dx_mach_table_lock);
    struct port *p = dx_mach_find(name);
    int fd = p && p->sfd >= 0 ? fcntl(p->sfd, F_DUPFD_CLOEXEC, FD_FLOOR) : -1;
    pthread_mutex_unlock(&dx_mach_table_lock);
    return fd;
}
uint32_t dx_mach_ready_port(uint32_t name) {
    struct port *p = dx_mach_hold_receiver(name);
    if (!p) return 0;
    uint32_t ready = 0;
    if (p->kind == PORT_SET) {
        struct port *m = dx_mach_ready_member(p, 0);
        if (m) {
            ready = m->name;
            dx_mach_drop_unlocked(m);
        }
    } else {
        struct pollfd pf = {.fd = p->rfd, .events = POLLIN};
        if (poll(&pf, 1, 0) > 0 && (pf.revents & POLLIN)) ready = name;
    }
    dx_mach_drop_unlocked(p);
    return ready;
}
uint32_t dx_mach_make_kobject(const struct dx_kobject *o) {
    pthread_mutex_lock(&dx_mach_table_lock);
    struct port *p = dx_mach_add_port(o->kind);
    uint32_t name = 0;
    if (p) {
        p->object = *o;
        p->object.fd = dx_mach_high_fd(o->fd);
        p->sends = 1;
        name = p->name;
    } else if (o->fd >= 0) close(o->fd);
    pthread_mutex_unlock(&dx_mach_table_lock);
    return name;
}
int dx_mach_get_kobject(uint32_t name, int kind, struct dx_kobject *o) {
    pthread_mutex_lock(&dx_mach_table_lock);
    struct port *p = dx_mach_find(name);
    bool ok = p && p->kind == kind;
    if (ok) *o = p->object;
    pthread_mutex_unlock(&dx_mach_table_lock);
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
