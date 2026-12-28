/* thread_suspend holds a thread still until as many thread_resume calls,
 * thread_get_state reads its registers, and neither needs malloc's locks. */
#include "darwin.h"

typedef struct pthread *thread;
int pthread_create(thread *, const void *, void *(*)(void *), void *);
int pthread_join(thread, void **);
unsigned pthread_mach_thread_np(thread);
unsigned mach_thread_self(void);
int thread_suspend(unsigned), thread_resume(unsigned);
int thread_get_state(unsigned, int, unsigned *, unsigned *);
int usleep(unsigned);

static volatile unsigned long ticks;
static volatile int done, parked, awake;
static unsigned self_name;

static void *spin(void *arg) {
    (void)arg;
    while (!done) {
        __asm__ volatile("movq $0x5eed1234, %%r15\n movl $2000, %%ecx\n 1: decl %%ecx\n jnz 1b" ::: "r15", "rcx", "cc");
        ticks++;
    }
    return 0;
}
static void *allocate(void *arg) {
    (void)arg;
    while (!done) free(malloc(100000));
    return 0;
}
static void *park(void *arg) {
    (void)arg;
    self_name = mach_thread_self();
    parked = 1;
    CHECK(thread_suspend(self_name) == 0);
    awake = 1;
    return 0;
}
static int still(void) {
    unsigned long seen = ticks;
    usleep(20000);
    return ticks == seen;
}

int main(void) {
    thread t, busy, sleeper;
    unsigned long registers[21];
    unsigned state[44], count = 42;
    int found = 0;
    CHECK(pthread_create(&t, 0, spin, 0) == 0);
    unsigned name = pthread_mach_thread_np(t);
    while (!ticks) usleep(1000);
    CHECK(!still());
    CHECK(thread_resume(name) != 0); /* it was not suspended */

    CHECK(thread_suspend(name) == 0 && still());
    CHECK(thread_get_state(name, 4, (unsigned *)registers, &count) == 0 && count == 42);
    CHECK(registers[16] && registers[7] && still());
    count = 44;
    CHECK(thread_get_state(name, 7, state, &count) == 0 && count == 44 && state[0] == 4 && state[1] == 42);
    CHECK(*(unsigned long *)(state + 2 + 32) == registers[16]);
    count = 41;
    CHECK(thread_get_state(name, 4, state, &count) != 0);
    CHECK(thread_suspend(name) == 0 && thread_resume(name) == 0 && still()); /* counted */
    CHECK(thread_resume(name) == 0 && !still());

    /* stopped again at once, it is stopped each time */
    for (int i = 0; i < 2000; i++) {
        CHECK(thread_suspend(name) == 0);
        unsigned long seen = ticks;
        count = 42;
        CHECK(thread_get_state(name, 4, (unsigned *)registers, &count) == 0);
        found += registers[15] == 0x5eed1234;
        CHECK(ticks == seen && thread_resume(name) == 0);
    }
    CHECK(found > 1000);
    count = 42; /* a running thread's registers can be read too */
    CHECK(thread_get_state(name, 4, (unsigned *)registers, &count) == 0 && !still());

    /* a thread stopped inside malloc */
    CHECK(pthread_create(&busy, 0, allocate, 0) == 0);
    for (int i = 0; i < 500; i++) {
        CHECK(thread_suspend(pthread_mach_thread_np(busy)) == 0);
        CHECK(thread_resume(pthread_mach_thread_np(busy)) == 0);
    }

    CHECK(pthread_create(&sleeper, 0, park, 0) == 0);
    while (!parked) usleep(1000);
    usleep(20000);
    CHECK(!awake);
    while (thread_resume(self_name) != 0) usleep(1000);
    CHECK(pthread_join(sleeper, 0) == 0 && awake);

    done = 1;
    CHECK(pthread_join(t, 0) == 0 && pthread_join(busy, 0) == 0);
    CHECK(thread_suspend(name) != 0); /* gone */
    puts("thread_suspend ok");
    return 0;
}
