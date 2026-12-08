/* VLC uses process-local FIFO Mach semaphores to coordinate media threads. */
#include "darwin.h"

typedef void *pthread_t;
int pthread_create(pthread_t *, void *, void *(*)(void *), void *);
int pthread_join(pthread_t, void **), sched_yield(void);
extern uint32_t mach_task_self_;
int semaphore_create(uint32_t, uint32_t *, int, int);
int semaphore_destroy(uint32_t, uint32_t);
int semaphore_signal(uint32_t), semaphore_wait(uint32_t);
static uint32_t sem;
static int ready, passed;

static void *worker(void *arg) {
    __atomic_store_n(&ready, 1, __ATOMIC_RELEASE);
    int result = semaphore_wait(sem);
    if (!result) __atomic_store_n(&passed, 1, __ATOMIC_RELEASE);
    return (void *)(long)result;
}

int main(void) {
    CHECK(semaphore_create(mach_task_self_, &sem, 0, 1) == 0);
    CHECK(semaphore_wait(sem) == 0); /* consume initial count */
    pthread_t t;
    CHECK(pthread_create(&t, 0, worker, 0) == 0);
    while (!__atomic_load_n(&ready, __ATOMIC_ACQUIRE)) sched_yield();
    CHECK(!__atomic_load_n(&passed, __ATOMIC_ACQUIRE));
    CHECK(semaphore_signal(sem) == 0);
    void *result;
    CHECK(pthread_join(t, &result) == 0 && !result);
    CHECK(__atomic_load_n(&passed, __ATOMIC_ACQUIRE));
    CHECK(semaphore_destroy(mach_task_self_, sem) == 0);
    CHECK(semaphore_signal(sem) != 0 && semaphore_wait(sem) != 0);
    return 0;
}
