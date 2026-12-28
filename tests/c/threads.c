/* pthreads, static-initialised Darwin mutexes, TSD keys and signals. */
#include "darwin.h"

typedef struct { long sig; char opaque[56]; } pthread_mutex_t;
typedef struct { long sig; char opaque[40]; } pthread_cond_t;
typedef void *pthread_t;
#define PTHREAD_MUTEX_INITIALIZER {0x32AAABA7, {0}}
#define PTHREAD_COND_INITIALIZER {0x3CB0B1BB, {0}}
int pthread_create(pthread_t *, void *, void *(*)(void *), void *);
int pthread_join(pthread_t, void **);
int pthread_mutex_lock(pthread_mutex_t *);
int pthread_mutex_unlock(pthread_mutex_t *);
int pthread_cond_wait(pthread_cond_t *, pthread_mutex_t *);
int pthread_cond_broadcast(pthread_cond_t *);
int pthread_key_create(unsigned long *, void (*)(void *));
int pthread_setspecific(unsigned long, const void *);
void *pthread_getspecific(unsigned long);
pthread_t pthread_self(void);
int pthread_kill(pthread_t, int);

struct sigaction { void (*handler)(int, void *, void *); uint32_t mask; int flags; };
int sigaction(int, const struct sigaction *, struct sigaction *);
#define SIGUSR1 30
#define SA_SIGINFO 0x40
struct siginfo { int si_signo, si_errno, si_code; };

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t cond = PTHREAD_COND_INITIALIZER;
static int total, started, go;
static unsigned long key;
static int destroyed;
static volatile int got_signal;
__thread int per_thread = 5;

/* destructors run on each exiting thread at once: add atomically */
static void dtor(void *p) { __atomic_fetch_add(&destroyed, (int)(long)p, __ATOMIC_SEQ_CST); }

static void *worker(void *arg) {
    long id = (long)arg;
    CHECK(per_thread == 5);
    per_thread += (int)id;
    CHECK(pthread_setspecific(key, (void *)id) == 0);
    pthread_mutex_lock(&lock);
    started++;
    pthread_cond_broadcast(&cond);
    while (!go) pthread_cond_wait(&cond, &lock);
    pthread_mutex_unlock(&lock);
    for (int i = 0; i < 10000; i++) {
        pthread_mutex_lock(&lock);
        total++;
        pthread_mutex_unlock(&lock);
    }
    CHECK(pthread_getspecific(key) == (void *)id);
    CHECK(per_thread == 5 + (int)id);
    return (void *)(id * 2);
}

static void on_usr1(int sig, void *info, void *ctx) {
    struct siginfo *si = info;
    if (sig == SIGUSR1 && si->si_signo == SIGUSR1 && ctx) got_signal = 1;
}

unsigned pthread_mach_thread_np(pthread_t);
pthread_t pthread_from_mach_thread_np(unsigned);
pthread_t pthread_self(void);
static unsigned gone;
static void *by_port(void *arg) {
    gone = pthread_mach_thread_np(pthread_self());
    return pthread_from_mach_thread_np(gone) == pthread_self() ? arg : NULL;
}

int main(void) {
    CHECK(pthread_key_create(&key, dtor) == 0);
    pthread_t t[4];
    for (long i = 0; i < 4; i++) CHECK(pthread_create(&t[i], NULL, worker, (void *)(i + 1)) == 0);
    pthread_mutex_lock(&lock);
    while (started < 4) pthread_cond_wait(&cond, &lock);
    go = 1;
    pthread_cond_broadcast(&cond);
    pthread_mutex_unlock(&lock);
    for (long i = 0; i < 4; i++) {
        void *r;
        CHECK(pthread_join(t[i], &r) == 0);
        CHECK(r == (void *)((i + 1) * 2));
    }
    CHECK(total == 40000);
    CHECK(destroyed == 1 + 2 + 3 + 4);

    struct sigaction sa = {on_usr1, 0, SA_SIGINFO};
    CHECK(sigaction(SIGUSR1, &sa, NULL) == 0);
    CHECK(pthread_kill(pthread_self(), SIGUSR1) == 0);
    CHECK(got_signal == 1);

    /* libc++ __shared_mutex_base and chrono clocks */
    extern void sm_ctor(void *) __asm__("__ZNSt3__119__shared_mutex_baseC1Ev");
    extern void sm_dtor(void *) __asm__("__ZNSt3__119__shared_mutex_baseD1Ev");
    extern void sm_lock(void *) __asm__("__ZNSt3__119__shared_mutex_base4lockEv");
    extern void sm_unlock(void *) __asm__("__ZNSt3__119__shared_mutex_base6unlockEv");
    extern int sm_try_lock(void *) __asm__("__ZNSt3__119__shared_mutex_base8try_lockEv");
    extern void sm_lock_shared(void *) __asm__("__ZNSt3__119__shared_mutex_base11lock_sharedEv");
    extern void sm_unlock_shared(void *) __asm__("__ZNSt3__119__shared_mutex_base13unlock_sharedEv");
    extern int64_t steady_now(void) __asm__("__ZNSt3__16chrono12steady_clock3nowEv");
    extern int64_t sys_now(void) __asm__("__ZNSt3__16chrono12system_clock3nowEv");
    extern int64_t sys_to_t(const int64_t *) __asm__("__ZNSt3__16chrono12system_clock9to_time_tERKNS0_10time_pointIS1_NS0_8durationIxNS_5ratioILl1ELl1000000EEEEEEE");
    uint64_t sm_buf[24] = {0};
    sm_ctor(sm_buf);
    sm_lock_shared(sm_buf);
    sm_lock_shared(sm_buf);
    sm_unlock_shared(sm_buf);
    sm_unlock_shared(sm_buf);
    CHECK(sm_try_lock(sm_buf) == 1);
    sm_unlock(sm_buf);
    sm_lock(sm_buf);
    sm_unlock(sm_buf);
    sm_dtor(sm_buf);
    int64_t t1 = steady_now(), t2 = steady_now();
    CHECK(t1 > 0 && t2 >= t1);
    int64_t s1 = sys_now();
    CHECK(s1 > 1000000000000000LL && sys_to_t(&s1) == s1 / 1000000LL);

    /* libc++ __shared_weak_count lock & __release_weak */
    struct { void **vptr; long shared_owners; long weak_owners; } swc = { 0, 0, 1 };
    static int zero_weak_called;
    void (*on_zero_weak)(void *) = NULL;
    extern void *swc_lock(void *) __asm__("__ZNSt3__119__shared_weak_count4lockEv");
    extern void swc_rel_weak(void *) __asm__("__ZNSt3__119__shared_weak_count14__release_weakEv");
    CHECK(swc_lock(&swc) == &swc && swc.shared_owners == 1);
    swc.shared_owners = -1;
    CHECK(swc_lock(&swc) == NULL);
    void *vt[5] = { 0, 0, 0, 0, (void *)on_zero_weak };
    swc.vptr = vt;
    swc_rel_weak(&swc);
    CHECK(swc.weak_owners == 0);
    (void)zero_weak_called;

    /* libc++ promise<void> / future<void> / __assoc_sub_state */
    struct { void *state; } pr = { NULL }, fut = { NULL };
    extern void pr_ctor(void *) __asm__("__ZNSt3__17promiseIvEC1Ev");
    extern void pr_dtor(void *) __asm__("__ZNSt3__17promiseIvED1Ev");
    extern void *pr_get_fut(void *, void *) __asm__("__ZNSt3__17promiseIvE10get_futureEv");
    extern void pr_set_val(void *) __asm__("__ZNSt3__17promiseIvE9set_valueEv");
    extern void fut_dtor(void *) __asm__("__ZNSt3__16futureIvED1Ev");
    extern void assoc_wait(void *) __asm__("__ZNSt3__117__assoc_sub_state4waitEv");
    pr_ctor(&pr);
    CHECK(pr.state != NULL);
    pr_get_fut(&fut, &pr);
    CHECK(fut.state == pr.state);
    pr_set_val(&pr);
    assoc_wait(fut.state);
    fut_dtor(&fut);
    pr_dtor(&pr);

    pthread_t other;
    void *found = NULL;
    CHECK(pthread_from_mach_thread_np(pthread_mach_thread_np(pthread_self())) == pthread_self());
    CHECK(!pthread_create(&other, NULL, by_port, &other) && !pthread_join(other, &found) && found == &other);
    CHECK(!pthread_from_mach_thread_np(gone));

    puts("threads ok");
    return 0;
}
