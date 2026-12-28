/* Stopping another thread and reading its registers, as garbage collectors,
 * allocators and samplers do. A real-time signal that no Darwin signal maps
 * to brings the thread into stop_handler, which keeps its registers and
 * holds it there until the last thread_resume.
 *
 * The thread may stop while it holds any lock, malloc's among them, so
 * nothing here allocates or takes a lock that is held with the signal
 * unblocked. */
#define _GNU_SOURCE
#include <errno.h>
#include <linux/futex.h>
#include <signal.h>
#include <stdbool.h>
#include <stdint.h>
#include <string.h>
#include <sys/syscall.h>
#include <time.h>
#include <ucontext.h>
#include <unistd.h>

#include "dx.h"
#include "mach.h"

struct registers { /* x86_thread_state64_t */
    uint64_t rax, rbx, rcx, rdx, rdi, rsi, rbp, rsp, r8, r9, r10, r11, r12, r13, r14, r15, rip, rflags, cs, fs, gs;
};
struct stop {
    int tid;
    int count;   /* suspensions not yet resumed; the handler waits on it */
    int stopped; /* the thread is in the handler; suspenders wait on it */
    int changed; /* the registers were set, or the call it is in is to end: 1, 2 */
    struct registers registers;
    uint8_t vectors[512];
};
enum { STOPS = 512, STATE_64 = 4, FLOAT_64 = 5, STATE = 7, FLOAT = 8 };
static struct stop stops[STOPS];
static int guard;

static int stop_signal(void) { return SIGRTMIN + 7; }
static int self(void) { return (int)syscall(SYS_gettid); }
static bool alive(int tid) { return tid > 0 && syscall(SYS_tgkill, getpid(), tid, 0) == 0; }
static void futex_wait(int *word, int seen, const struct timespec *limit) {
    syscall(SYS_futex, word, FUTEX_WAIT_PRIVATE, seen, limit, NULL, 0);
}
static void futex_wake(int *word) { syscall(SYS_futex, word, FUTEX_WAKE_PRIVATE, INT32_MAX, NULL, NULL, 0); }

/* Held only with every signal blocked, so its holder is never stopped. */
static void enter(sigset_t *old) {
    sigset_t all;
    sigfillset(&all);
    pthread_sigmask(SIG_BLOCK, &all, old);
    while (__atomic_exchange_n(&guard, 1, __ATOMIC_ACQUIRE)) syscall(SYS_sched_yield);
}
static void leave(const sigset_t *old) {
    __atomic_store_n(&guard, 0, __ATOMIC_RELEASE);
    pthread_sigmask(SIG_SETMASK, old, NULL);
}

static struct stop *find(int tid) {
    for (int i = 0; i < STOPS; i++)
        if (__atomic_load_n(&stops[i].tid, __ATOMIC_ACQUIRE) == tid) return &stops[i];
    return NULL;
}
static struct stop *claim(int tid) {
    struct stop *s = find(tid);
    for (int i = 0; !s && i < STOPS; i++) {
        if (stops[i].tid && (stops[i].count || stops[i].stopped || alive(stops[i].tid))) continue;
        s = &stops[i];
        __atomic_store_n(&s->tid, tid, __ATOMIC_RELEASE);
    }
    return s;
}

static void read_context(const ucontext_t *context, struct stop *s) {
    const greg_t *g = context->uc_mcontext.gregs;
    s->registers = (struct registers){
        g[REG_RAX], g[REG_RBX], g[REG_RCX], g[REG_RDX], g[REG_RDI], g[REG_RSI], g[REG_RBP], g[REG_RSP],
        g[REG_R8], g[REG_R9], g[REG_R10], g[REG_R11], g[REG_R12], g[REG_R13], g[REG_R14], g[REG_R15],
        g[REG_RIP], g[REG_EFL], g[REG_CSGSFS] & 0xffff, (g[REG_CSGSFS] >> 32) & 0xffff, (g[REG_CSGSFS] >> 16) & 0xffff};
    if (context->uc_mcontext.fpregs) memcpy(s->vectors, context->uc_mcontext.fpregs, sizeof s->vectors);
}

/* What thread_set_state and thread_abort left for the thread. */
static void write_context(ucontext_t *context, struct stop *s) {
    greg_t *g = context->uc_mcontext.gregs;
    const struct registers *r = &s->registers;
    if (s->changed & 1) {
        const struct { int at; uint64_t value; } all[] = {
            {REG_RAX, r->rax}, {REG_RBX, r->rbx}, {REG_RCX, r->rcx}, {REG_RDX, r->rdx}, {REG_RDI, r->rdi}, {REG_RSI, r->rsi},
            {REG_RBP, r->rbp}, {REG_RSP, r->rsp}, {REG_R8, r->r8}, {REG_R9, r->r9}, {REG_R10, r->r10}, {REG_R11, r->r11},
            {REG_R12, r->r12}, {REG_R13, r->r13}, {REG_R14, r->r14}, {REG_R15, r->r15}, {REG_RIP, r->rip}, {REG_EFL, r->rflags}};
        for (size_t i = 0; i < sizeof all / sizeof *all; i++) g[all[i].at] = (greg_t)all[i].value;
        if (context->uc_mcontext.fpregs) memcpy(context->uc_mcontext.fpregs, s->vectors, 416); /* not the reserved tail */
    } else if (s->changed & 2) {
        /* Linux has put the thread back to before the call, to make it again. */
        const uint8_t *next = (const uint8_t *)g[REG_RIP];
        if (next[0] == 0x0f && next[1] == 0x05) {
            g[REG_RIP] += 2;
            g[REG_RAX] = -EINTR;
        }
    }
    s->changed = 0;
}

static void stop_handler(int signal, siginfo_t *info, void *context) {
    (void)signal; (void)info;
    int saved = errno;
    struct stop *s = find(self());
    sigset_t old;
    if (s) {
        enter(&old);
        if (s->count) {
            read_context(context, s);
            __atomic_store_n(&s->stopped, 1, __ATOMIC_RELEASE);
            futex_wake(&s->stopped);
            while (s->count) {
                int seen = s->count;
                leave(&old); /* the handler's own mask still blocks everything */
                futex_wait(&s->count, seen, NULL);
                enter(&old);
            }
            if (s->changed) write_context(context, s);
            __atomic_store_n(&s->stopped, 0, __ATOMIC_RELEASE);
        }
        leave(&old);
    }
    errno = saved;
}

static void install_handler(void) {
    static int installed;
    if (__atomic_load_n(&installed, __ATOMIC_ACQUIRE)) return;
    struct sigaction action = {.sa_sigaction = stop_handler, .sa_flags = SA_SIGINFO | SA_ONSTACK | SA_RESTART};
    sigfillset(&action.sa_mask);
    sigaction(stop_signal(), &action, NULL);
    __atomic_store_n(&installed, 1, __ATOMIC_RELEASE);
}

static int resume(int tid) {
    sigset_t old;
    enter(&old);
    struct stop *s = find(tid);
    bool counted = s && s->count > 0;
    if (counted && --s->count == 0) futex_wake(&s->count);
    leave(&old);
    return counted ? KERN_SUCCESS : KERN_FAILURE;
}

static int suspend(int tid) {
    if (!alive(tid)) return KERN_INVALID_ARGUMENT;
    install_handler();
    sigset_t old;
    enter(&old);
    struct stop *s = claim(tid);
    if (!s) {
        leave(&old);
        return KERN_RESOURCE_SHORTAGE;
    }
    if (s->count++ == 0 && !s->stopped) syscall(SYS_tgkill, getpid(), tid, stop_signal());
    leave(&old); /* a thread that suspends itself stops here */
    if (tid == self()) return KERN_SUCCESS;
    /* A thread that keeps every signal blocked never answers. */
    for (int tries = 0; !__atomic_load_n(&s->stopped, __ATOMIC_ACQUIRE); tries++) {
        if (tries == 200 || !alive(tid)) {
            resume(tid);
            return KERN_FAILURE;
        }
        futex_wait(&s->stopped, 0, &(struct timespec){0, 10000000});
    }
    return KERN_SUCCESS;
}

static int d_thread_suspend(uint32_t thread) { return suspend((int)thread); }
DX_FN(thread_suspend);
static int d_thread_resume(uint32_t thread) { return resume((int)thread); }
DX_FN(thread_resume);

static int d_thread_get_state(uint32_t thread, int flavor, uint32_t *state, uint32_t *count) {
    if (!state || !count) return KERN_INVALID_ARGUMENT;
    bool vectors = flavor == FLOAT_64 || flavor == FLOAT, header = flavor == STATE || flavor == FLOAT;
    if (!vectors && !header && flavor != STATE_64) return KERN_INVALID_ARGUMENT;
    /* x86_float_state64_t: two reserved words, fxsave's 512 bytes, one more */
    uint32_t words = vectors ? 131 : sizeof(struct registers) / 4;
    if (*count < words + (header ? 2 : 0)) return KERN_INVALID_ARGUMENT;
    struct stop mine, *s = &mine;
    if ((int)thread == self()) {
        ucontext_t here;
        getcontext(&here);
        here.uc_mcontext.fpregs = &here.__fpregs_mem;
        read_context(&here, &mine);
    } else {
        int error = suspend((int)thread); /* counted, so a stopped thread stays stopped */
        if (error) return error;
        s = find((int)thread);
    }
    if (header) {
        state[0] = vectors ? FLOAT_64 : STATE_64;
        state[1] = words;
        state += 2;
    }
    if (vectors) {
        memset(state, 0, words * 4);
        memcpy(state + 2, s->vectors, sizeof s->vectors);
    } else {
        memcpy(state, &s->registers, sizeof s->registers);
    }
    *count = words + (header ? 2 : 0);
    if (s != &mine) resume((int)thread);
    return KERN_SUCCESS;
}
DX_FN(thread_get_state);

/* Another thread's registers, for when it goes on. */
static int d_thread_set_state(uint32_t thread, int flavor, const uint32_t *state, uint32_t count) {
    if (!state || (int)thread == self()) return KERN_INVALID_ARGUMENT;
    bool vectors = flavor == FLOAT_64 || flavor == FLOAT, header = flavor == STATE || flavor == FLOAT;
    if (!vectors && !header && flavor != STATE_64) return KERN_INVALID_ARGUMENT;
    uint32_t words = vectors ? 131 : sizeof(struct registers) / 4;
    if (count < words + (header ? 2 : 0) || (header && state[0] != (uint32_t)(vectors ? FLOAT_64 : STATE_64))) return KERN_INVALID_ARGUMENT;
    int error = suspend((int)thread);
    if (error) return error;
    struct stop *s = find((int)thread);
    if (header) state += 2;
    if (vectors) memcpy(s->vectors, state + 2, sizeof s->vectors);
    else memcpy(&s->registers, state, sizeof s->registers);
    s->changed |= 1;
    resume((int)thread);
    return KERN_SUCCESS;
}
DX_FN(thread_set_state);
/* The system call a thread waits in ends as if interrupted. */
static int d_thread_abort(uint32_t thread) {
    if ((int)thread == self()) return KERN_SUCCESS;
    int error = suspend((int)thread);
    if (error) return error;
    find((int)thread)->changed |= 2;
    resume((int)thread);
    return KERN_SUCCESS;
}
DX_FN(thread_abort);
DX_EXPORT("_thread_abort_safely", d_thread_abort);
