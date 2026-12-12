/* POSIX deferred pthread cancellation with Darwin constant translation. */
#include "darwin.h"

typedef void *pthread_t;
int pthread_create(pthread_t *, void *, void *(*)(void *), void *);
int pthread_join(pthread_t, void **);
int pthread_setcancelstate(int, int *);
int pthread_setcanceltype(int, int *);
int pthread_cancel(pthread_t);
void pthread_testcancel(void);
int sched_yield(void);

enum {
    D_CANCEL_DISABLE = 0,
    D_CANCEL_ENABLE = 1,
    D_CANCEL_ASYNCHRONOUS = 0,
    D_CANCEL_DEFERRED = 2,
};

static int ready, requested, reached;

static void *worker(void *ignored) {
    (void)ignored;
    int previous = -1;
    CHECK(pthread_setcanceltype(D_CANCEL_ASYNCHRONOUS, &previous) == 0 &&
          previous == D_CANCEL_DEFERRED);
    CHECK(pthread_setcanceltype(D_CANCEL_DEFERRED, &previous) == 0 &&
          previous == D_CANCEL_ASYNCHRONOUS);
    CHECK(pthread_setcancelstate(D_CANCEL_DISABLE, &previous) == 0 &&
          previous == D_CANCEL_ENABLE);
    __atomic_store_n(&ready, 1, __ATOMIC_RELEASE);
    while (!__atomic_load_n(&requested, __ATOMIC_ACQUIRE)) sched_yield();
    pthread_testcancel();
    __atomic_store_n(&reached, 1, __ATOMIC_RELEASE);
    CHECK(pthread_setcancelstate(D_CANCEL_ENABLE, &previous) == 0 &&
          previous == D_CANCEL_DISABLE);
    pthread_testcancel();
    return (void *)123;
}

int main(void) {
    int old = 4;
    CHECK(pthread_setcancelstate(7, &old) == 22 && old == 4);
    CHECK(pthread_setcanceltype(1, &old) == 22 && old == 4); /* Linux ASYNC (1) is invalid on Darwin */
    CHECK(pthread_setcanceltype(9, &old) == 22 && old == 4);

    pthread_t t;
    CHECK(pthread_create(&t, 0, worker, 0) == 0);
    while (!__atomic_load_n(&ready, __ATOMIC_ACQUIRE)) sched_yield();
    CHECK(pthread_cancel(t) == 0);
    __atomic_store_n(&requested, 1, __ATOMIC_RELEASE);
    void *result = 0;
    CHECK(pthread_join(t, &result) == 0 && result == (void *)1); /* Darwin PTHREAD_CANCELED */
    CHECK(__atomic_load_n(&reached, __ATOMIC_ACQUIRE) == 1);
    puts("pthread cancel ok");
    return 0;
}
