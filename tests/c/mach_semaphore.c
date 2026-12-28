/* Process-local Mach semaphores (create, destroy, signal, signal_all, wait,
 * timedwait, wait_signal, FIFO wake order, and destroy-while-waiting). */
#include "darwin.h"

typedef void *pthread_t;
struct d_mach_timespec { uint32_t tv_sec; int32_t tv_nsec; };

int pthread_create(pthread_t *, void *, void *(*)(void *), void *);
int pthread_join(pthread_t, void **);
int sched_yield(void);
int usleep(unsigned);

extern uint32_t mach_task_self_;
int semaphore_create(uint32_t, uint32_t *, int, int);
int semaphore_destroy(uint32_t, uint32_t);
int semaphore_signal(uint32_t);
int semaphore_signal_all(uint32_t);
int semaphore_wait(uint32_t);
int semaphore_timedwait(uint32_t, struct d_mach_timespec);
int semaphore_wait_signal(uint32_t, uint32_t);

enum {
    D_KERN_SUCCESS = 0,
    D_KERN_INVALID_ARGUMENT = 4,
    D_KERN_INVALID_POLICY = 28,
    D_KERN_TERMINATED = 37,
    D_KERN_OPERATION_TIMED_OUT = 49,
    D_SYNC_POLICY_FIFO = 0,
};

struct order_ctx {
    uint32_t sem;
    int id;
    int ready;
    int *order;
    int *pos;
};

static void *order_worker(void *arg) {
    struct order_ctx *c = arg;
    __atomic_store_n(&c->ready, 1, __ATOMIC_RELEASE);
    int r = semaphore_wait(c->sem);
    if (r == D_KERN_SUCCESS) {
        int idx = __atomic_fetch_add(c->pos, 1, __ATOMIC_SEQ_CST);
        c->order[idx] = c->id;
    }
    return (void *)(long)r;
}

struct wait_ctx {
    uint32_t sem;
    int ready;
};

static void *wait_worker(void *arg) {
    struct wait_ctx *c = arg;
    __atomic_store_n(&c->ready, 1, __ATOMIC_RELEASE);
    return (void *)(long)semaphore_wait(c->sem);
}

struct handoff_ctx {
    uint32_t wait_sem, sig_sem;
};

static void *handoff_worker(void *arg) {
    struct handoff_ctx *c = arg;
    return (void *)(long)semaphore_wait_signal(c->wait_sem, c->sig_sem);
}

int main(void) {
    uint32_t sem = 0;
    CHECK(semaphore_create(mach_task_self_, &sem, 99, 0) == D_KERN_INVALID_POLICY);
    CHECK(semaphore_create(mach_task_self_, &sem, D_SYNC_POLICY_FIFO, -1) == D_KERN_INVALID_ARGUMENT);
    CHECK(semaphore_create(0, &sem, D_SYNC_POLICY_FIFO, 0) == D_KERN_INVALID_ARGUMENT);

    CHECK(semaphore_create(mach_task_self_, &sem, D_SYNC_POLICY_FIFO, 1) == D_KERN_SUCCESS);
    CHECK(semaphore_wait(sem) == D_KERN_SUCCESS);

    /* Zero and short relative timeouts + invalid mach_timespec_t validation. */
    CHECK(semaphore_timedwait(sem, (struct d_mach_timespec){0, -1}) == D_KERN_INVALID_ARGUMENT);
    CHECK(semaphore_timedwait(sem, (struct d_mach_timespec){0, 1000000000}) == D_KERN_INVALID_ARGUMENT);
    CHECK(semaphore_timedwait(sem, (struct d_mach_timespec){0, 0}) == D_KERN_OPERATION_TIMED_OUT);
    CHECK(semaphore_timedwait(sem, (struct d_mach_timespec){0, 5000000}) == D_KERN_OPERATION_TIMED_OUT);

    /* FIFO wake ordering across two waiters. */
    int order[2] = {0, 0}, pos = 0;
    struct order_ctx c1 = {sem, 1, 0, order, &pos}, c2 = {sem, 2, 0, order, &pos};
    pthread_t t1, t2;
    CHECK(pthread_create(&t1, 0, order_worker, &c1) == 0);
    while (!__atomic_load_n(&c1.ready, __ATOMIC_ACQUIRE)) sched_yield();
    usleep(10000);
    CHECK(pthread_create(&t2, 0, order_worker, &c2) == 0);
    while (!__atomic_load_n(&c2.ready, __ATOMIC_ACQUIRE)) sched_yield();
    usleep(10000);

    CHECK(semaphore_signal(sem) == D_KERN_SUCCESS);
    void *r1 = 0, *r2 = 0;
    CHECK(pthread_join(t1, &r1) == 0 && (long)r1 == D_KERN_SUCCESS);
    CHECK(semaphore_signal(sem) == D_KERN_SUCCESS);
    CHECK(pthread_join(t2, &r2) == 0 && (long)r2 == D_KERN_SUCCESS);
    CHECK(order[0] == 1 && order[1] == 2);

    /* semaphore_signal_all wakes all waiters without preposting extra count. */
    struct wait_ctx w1 = {sem, 0}, w2 = {sem, 0};
    CHECK(pthread_create(&t1, 0, wait_worker, &w1) == 0);
    CHECK(pthread_create(&t2, 0, wait_worker, &w2) == 0);
    while (!__atomic_load_n(&w1.ready, __ATOMIC_ACQUIRE) ||
           !__atomic_load_n(&w2.ready, __ATOMIC_ACQUIRE)) sched_yield();
    usleep(10000);
    CHECK(semaphore_signal_all(sem) == D_KERN_SUCCESS);
    CHECK(pthread_join(t1, &r1) == 0 && (long)r1 == D_KERN_SUCCESS);
    CHECK(pthread_join(t2, &r2) == 0 && (long)r2 == D_KERN_SUCCESS);
    CHECK(semaphore_timedwait(sem, (struct d_mach_timespec){0, 0}) == D_KERN_OPERATION_TIMED_OUT);

    /* semaphore_wait_signal atomic handoff. */
    uint32_t sem2 = 0;
    CHECK(semaphore_create(mach_task_self_, &sem2, D_SYNC_POLICY_FIFO, 0) == D_KERN_SUCCESS);
    struct handoff_ctx hc = {sem, sem2};
    CHECK(pthread_create(&t1, 0, handoff_worker, &hc) == 0);
    CHECK(semaphore_wait(sem2) == D_KERN_SUCCESS);
    CHECK(semaphore_signal(sem) == D_KERN_SUCCESS);
    CHECK(pthread_join(t1, &r1) == 0 && (long)r1 == D_KERN_SUCCESS);
    CHECK(semaphore_destroy(mach_task_self_, sem2) == D_KERN_SUCCESS);

    /* Destroying a semaphore while a waiter is blocked returns KERN_TERMINATED. */
    struct wait_ctx dw = {sem, 0};
    CHECK(pthread_create(&t1, 0, wait_worker, &dw) == 0);
    while (!__atomic_load_n(&dw.ready, __ATOMIC_ACQUIRE)) sched_yield();
    usleep(10000);
    CHECK(semaphore_destroy(mach_task_self_, sem) == D_KERN_SUCCESS);
    CHECK(pthread_join(t1, &r1) == 0 && (long)r1 == D_KERN_TERMINATED);

    /* Operations on destroyed semaphore fail with KERN_INVALID_ARGUMENT. */
    CHECK(semaphore_signal(sem) == D_KERN_INVALID_ARGUMENT);
    CHECK(semaphore_signal_all(sem) == D_KERN_INVALID_ARGUMENT);
    CHECK(semaphore_wait(sem) == D_KERN_INVALID_ARGUMENT);
    CHECK(semaphore_timedwait(sem, (struct d_mach_timespec){0, 0}) == D_KERN_INVALID_ARGUMENT);

    puts("mach semaphore ok");
    return 0;
}
