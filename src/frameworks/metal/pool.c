/* Work spread over the processors. One job runs at a time; a second caller,
 * or a job started inside another, does its own work itself. */
#include <pthread.h>
#include <signal.h>
#include <stdlib.h>
#include <unistd.h>

#include "render.h"

static struct {
    pthread_mutex_t busy, lock;
    pthread_cond_t start, end;
    void (*fn)(void *, uint32_t);
    void *context;
    uint32_t n, next, running, job;
    int workers;
    pid_t owner;
} pool = {.busy = PTHREAD_MUTEX_INITIALIZER, .lock = PTHREAD_MUTEX_INITIALIZER, .start = PTHREAD_COND_INITIALIZER,
          .end = PTHREAD_COND_INITIALIZER};

static void take(void (*fn)(void *, uint32_t), void *context, uint32_t n) {
    for (uint32_t i; (i = __atomic_fetch_add(&pool.next, 1, __ATOMIC_RELAXED)) < n;) fn(context, i);
}

static void *worker(void *unused) {
    uint32_t seen = 0;
    pthread_mutex_lock(&pool.lock);
    for (;;) {
        while (pool.job == seen || !pool.fn) pthread_cond_wait(&pool.start, &pool.lock);
        seen = pool.job;
        void (*fn)(void *, uint32_t) = pool.fn;
        void *context = pool.context;
        uint32_t n = pool.n;
        pool.running++;
        pthread_mutex_unlock(&pool.lock);
        take(fn, context, n);
        pthread_mutex_lock(&pool.lock);
        if (--pool.running == 0) pthread_cond_signal(&pool.end);
    }
    return NULL;
}

/* The workers are host threads that never run the program's code, so its signals pass them by. */
static void start_workers(void) {
    long n = sysconf(_SC_NPROCESSORS_ONLN);
    const char *limit = getenv("BITTEN_METAL_THREADS");
    if (limit && *limit) n = atol(limit);
    if (n > 64) n = 64;
    sigset_t all, old;
    sigfillset(&all);
    sigdelset(&all, SIGSEGV);
    sigdelset(&all, SIGBUS);
    sigdelset(&all, SIGFPE);
    sigdelset(&all, SIGILL);
    pthread_sigmask(SIG_SETMASK, &all, &old);
    pool.workers = 0;
    for (long i = 1; i < n; i++) {
        pthread_t t;
        if (pthread_create(&t, NULL, worker, NULL)) break;
        pthread_detach(t);
        pool.workers++;
    }
    pthread_sigmask(SIG_SETMASK, &old, NULL);
    pool.owner = getpid();
}

void bn_parallel(uint32_t n, void (*fn)(void *, uint32_t), void *context) {
    if (n <= 1 || pthread_mutex_trylock(&pool.busy)) {
        for (uint32_t i = 0; i < n; i++) fn(context, i);
        return;
    }
    if (pool.owner != getpid()) start_workers();
    pthread_mutex_lock(&pool.lock);
    pool.fn = fn;
    pool.context = context;
    pool.n = n;
    __atomic_store_n(&pool.next, 0, __ATOMIC_RELAXED);
    pool.job++;
    if (pool.workers) pthread_cond_broadcast(&pool.start);
    pthread_mutex_unlock(&pool.lock);
    take(fn, context, n);
    pthread_mutex_lock(&pool.lock);
    pool.fn = NULL;      /* a worker that has not woken yet has nothing to do */
    while (pool.running) pthread_cond_wait(&pool.end, &pool.lock);
    pthread_mutex_unlock(&pool.lock);
    pthread_mutex_unlock(&pool.busy);
}
