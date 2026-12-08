/* VLC's core uses deferred pthread cancellation. */
#include "darwin.h"

typedef void *pthread_t;
int pthread_create(pthread_t *, void *, void *(*)(void *), void *);
int pthread_join(pthread_t, void **);
int pthread_setcancelstate(int, int *);
int pthread_cancel(pthread_t);
void pthread_testcancel(void);
int sched_yield(void);

static int ready, requested, reached;
static void *worker(void *ignored) {
    int previous;
    CHECK(pthread_setcancelstate(0, &previous) == 0 && previous == 1);
    __atomic_store_n(&ready, 1, __ATOMIC_RELEASE);
    while (!__atomic_load_n(&requested, __ATOMIC_ACQUIRE)) sched_yield();
    pthread_testcancel();
    __atomic_store_n(&reached, 1, __ATOMIC_RELEASE);
    CHECK(pthread_setcancelstate(1, &previous) == 0 && previous == 0);
    pthread_testcancel();
    return (void *)123;
}

int main(void) {
    int old = 4;
    CHECK(pthread_setcancelstate(7, &old) == 22 && old == 4);
    pthread_t t;
    CHECK(pthread_create(&t, 0, worker, 0) == 0);
    while (!__atomic_load_n(&ready, __ATOMIC_ACQUIRE)) sched_yield();
    CHECK(pthread_cancel(t) == 0);
    __atomic_store_n(&requested, 1, __ATOMIC_RELEASE);
    void *result;
    CHECK(pthread_join(t, &result) == 0 && result == (void *)1);
    CHECK(__atomic_load_n(&reached, __ATOMIC_ACQUIRE) == 1);
    return 0;
}
