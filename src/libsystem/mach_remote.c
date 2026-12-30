/* Rights in another process: the mach_port_* calls with a task port that is
 * not our own, which on a Mac need nothing of that process.
 *
 * Its names are in its memory, so it has to answer. The first time a process
 * gives its task port away it starts a thread for that, and the port carries
 * a descriptor to ask through: who holds the port may ask, no one else. A task
 * port got from a process number carries none, like a Mac's port that only
 * names a task. A stopped process answers once it goes on. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <pthread.h>
#include <signal.h>
#include <stdbool.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

#include "mach_ipc.h"

enum { MOST_FDS = 1 + RIGHT_FDS }; /* where to answer, and a right's */

static bool put(int s, const struct task_call *call, const int *fds, unsigned n) {
    struct iovec v = {(void *)call, sizeof *call};
    char control[CMSG_SPACE(MOST_FDS * sizeof(int))] __attribute__((aligned(8)));
    struct msghdr mh = {.msg_iov = &v, .msg_iovlen = 1};
    if (n) {
        mh.msg_control = control;
        mh.msg_controllen = CMSG_SPACE(n * sizeof(int));
        struct cmsghdr *c = CMSG_FIRSTHDR(&mh);
        c->cmsg_level = SOL_SOCKET;
        c->cmsg_type = SCM_RIGHTS;
        c->cmsg_len = CMSG_LEN(n * sizeof(int));
        memcpy(CMSG_DATA(c), fds, n * sizeof(int));
    }
    ssize_t r;
    do r = sendmsg(s, &mh, MSG_NOSIGNAL); while (r < 0 && errno == EINTR);
    return r == sizeof *call;
}
/* False at the end, or for something that is not a call. */
static bool get(int s, struct task_call *call, int *fds, unsigned *n, bool *ended) {
    struct iovec v = {call, sizeof *call};
    char control[CMSG_SPACE(MOST_FDS * sizeof(int))] __attribute__((aligned(8)));
    struct msghdr mh = {.msg_iov = &v, .msg_iovlen = 1, .msg_control = control, .msg_controllen = sizeof control};
    ssize_t r;
    do r = recvmsg(s, &mh, MSG_CMSG_CLOEXEC); while (r < 0 && errno == EINTR);
    *n = 0;
    *ended = r <= 0;
    if (r > 0)
        for (struct cmsghdr *c = CMSG_FIRSTHDR(&mh); c; c = CMSG_NXTHDR(&mh, c))
            if (c->cmsg_level == SOL_SOCKET && c->cmsg_type == SCM_RIGHTS) {
                *n = (unsigned)((c->cmsg_len - CMSG_LEN(0)) / sizeof(int));
                memcpy(fds, CMSG_DATA(c), *n * sizeof(int));
            }
    return r == sizeof *call;
}

static void *answer(void *served) {
    int s = (int)(intptr_t)served;
    pthread_setname_np(pthread_self(), "mach-task");
    for (;;) {
        struct task_call call;
        int fds[MOST_FDS];
        unsigned n;
        bool ended, whole = get(s, &call, fds, &n, &ended);
        if (ended) break;
        if (whole && n && call.right.fds == n - 1) {
            struct outgoing o = {0};
            dx_mach_serve_call(&call, fds + 1, &o);
            for (unsigned i = 1; i < n; i++) if (fds[i] >= 0) close(fds[i]);
            put(fds[0], &call, o.fds, o.nfds);
            dx_mach_out_free(&o);
            close(fds[0]);
        } else
            for (unsigned i = 0; i < n; i++) close(fds[i]);
    }
    close(s);
    return NULL;
}

int dx_mach_task_service(void) { /* table_lock held */
    static int offered = -1;
    static pid_t by;
    if (offered >= 0 && by == getpid()) return offered;
    if (offered >= 0) close(offered); /* of the process this one was forked from */
    offered = -1;
    int sv[2];
    if (socketpair(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC, 0, sv) < 0) return -1;
    sv[0] = dx_mach_high_fd(sv[0]);
    sv[1] = dx_mach_high_fd(sv[1]);
    pthread_t t;
    pthread_attr_t a;
    pthread_attr_init(&a);
    pthread_attr_setdetachstate(&a, PTHREAD_CREATE_DETACHED);
    sigset_t all, old;
    sigfillset(&all);
    pthread_sigmask(SIG_SETMASK, &all, &old);
    int e = pthread_create(&t, &a, answer, (void *)(intptr_t)sv[0]);
    pthread_sigmask(SIG_SETMASK, &old, NULL);
    pthread_attr_destroy(&a);
    if (e) {
        close(sv[0]);
        close(sv[1]);
        return -1;
    }
    by = getpid();
    return offered = sv[1];
}

int dx_mach_ask_task(uint32_t task, struct task_call *call, struct outgoing *o, int fds[RIGHT_FDS]) {
    pthread_mutex_lock(&dx_mach_table_lock);
    struct port *p = dx_mach_find(task);
    int result = !p || p->dead ? MACH_SEND_INVALID_DEST : p->kind != PORT_TASK || p->object.fd < 0 ? KERN_INVALID_TASK : KERN_SUCCESS;
    int to = result ? -1 : fcntl(p->object.fd, F_DUPFD_CLOEXEC, FD_FLOOR);
    pid_t pid = result ? 0 : (pid_t)p->object.a;
    pthread_mutex_unlock(&dx_mach_table_lock);
    if (result) return result;
    int sv[2];
    if (to < 0 || socketpair(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC, 0, sv) < 0) {
        if (to >= 0) close(to);
        return KERN_RESOURCE_SHORTAGE;
    }
    int out[MOST_FDS] = {sv[1]};
    unsigned n = 1;
    for (unsigned i = 0; o && i < o->nfds && n < MOST_FDS; i++) out[n++] = o->fds[i];
    bool sent = put(to, call, out, n), ended = true;
    close(to);
    close(sv[1]);
    result = MACH_SEND_INVALID_DEST;
    /* A process forked from the one asked may keep the question alive after it. */
    struct pollfd pf = {.fd = sv[0], .events = POLLIN};
    int ready = 0;
    while (sent && (ready = poll(&pf, 1, 1000)) <= 0)
        if (ready == 0 && kill(pid, 0) < 0 && errno == ESRCH) break;
    int got[MOST_FDS];
    n = 0;
    if (ready > 0 && get(sv[0], call, got, &n, &ended) && call->right.fds == n && n <= RIGHT_FDS) {
        result = call->result;
        for (unsigned i = 0; i < n; i++) fds[i] = got[i];
    } else
        while (n) close(got[--n]);
    close(sv[0]);
    return result;
}
