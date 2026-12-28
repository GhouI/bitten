/* Threads and tasks from outside: registers set, system calls ended, alarms
 * as messages, the ports a task hands on, and dyld's lock around it all. */
#include "darwin.h"

typedef void *pthread_t;
int pthread_create(pthread_t *, const void *, void *(*)(void *), void *), pthread_join(pthread_t, void **);
unsigned pthread_mach_thread_np(pthread_t), mach_thread_self(void), mach_host_self(void);
int thread_suspend(unsigned), thread_resume(unsigned), thread_abort(unsigned);
int thread_get_state(unsigned, int, unsigned *, unsigned *), thread_set_state(unsigned, int, const unsigned *, unsigned);
int usleep(unsigned), pause(void), pipe(int *);
ssize_t read(int, void *, size_t);
int host_get_clock_service(unsigned, int, unsigned *);
struct timespec32 { unsigned sec; int nsec; };
int clock_alarm(unsigned, int, struct timespec32, unsigned), clock_get_time(unsigned, struct timespec32 *);
extern unsigned mach_task_self_;
int mach_port_allocate(unsigned, int, unsigned *), mach_msg(void *, int, unsigned, unsigned, unsigned, unsigned, unsigned);
int task_get_special_port(unsigned, int, unsigned *), task_set_special_port(unsigned, int, unsigned);
int host_set_exception_ports(unsigned, unsigned, unsigned, int, int);
int thread_swap_exception_ports(unsigned, unsigned, unsigned, int, int, unsigned *, unsigned *, unsigned *, int *, int *);
char *mach_error_string(int);
void _dyld_atfork_prepare(void), _dyld_atfork_parent(void);
unsigned char _dyld_shared_cache_contains_path(const char *);
void *dlopen(const char *, int);

struct registers { uint64_t rax, rbx, rcx, rdx, rdi, rsi, rbp, rsp, r8, r9, r10, r11, r12, r13, r14, r15, rip, rflags, cs, fs, gs; };
enum { STATE_64 = 4, WORDS = sizeof(struct registers) / 4 };

static volatile unsigned long spins;
static volatile int leave;
static void *spin(void *unused) {
    unsigned long in = 7, out;
    /* rbx is 7 until someone else changes it */
    __asm__ volatile("movq %1, %%rbx\n1: incq %2\n cmpq $7, %%rbx\n je 1b\n movq %%rbx, %0" : "=r"(out) : "r"(in), "m"(spins) : "rbx", "memory");
    return (void *)out;
}
static int fds[2];
static void *wait_for_input(void *unused) {
    char c;
    errno = 0;
    return (void *)(read(fds[0], &c, 1) < 0 ? (long)errno : 0);
}

int main(void) {
    pthread_t t;
    void *result;
    CHECK(!pthread_create(&t, NULL, spin, NULL));
    while (!spins) usleep(1000);
    unsigned port = pthread_mach_thread_np(t), count = WORDS;
    struct registers r;
    _dyld_atfork_prepare();
    CHECK(!thread_suspend(port));
    _dyld_atfork_parent();
    CHECK(!thread_get_state(port, STATE_64, (unsigned *)&r, &count) && r.rbx == 7);
    r.rbx = 42;
    CHECK(!thread_set_state(port, STATE_64, (unsigned *)&r, count) && !thread_resume(port));
    CHECK(!pthread_join(t, &result) && result == (void *)42);
    CHECK(thread_set_state(mach_thread_self(), STATE_64, (unsigned *)&r, count) == 4);

    CHECK(!pipe(fds) && !pthread_create(&t, NULL, wait_for_input, NULL));
    usleep(50000);
    port = pthread_mach_thread_np(t);
    CHECK(!thread_suspend(port) && !thread_resume(port)); /* stopping alone does not end the call */
    usleep(20000);
    CHECK(!thread_abort(port) && !pthread_join(t, &result) && result == (void *)4); /* EINTR */

    unsigned clock, alarms;
    struct timespec32 start, end;
    struct { unsigned bits, size, remote, local, voucher; int id; uint64_t ndr; int code, type; struct timespec32 at; char trailer[72]; } m;
    CHECK(!host_get_clock_service(mach_host_self(), 0, &clock) && !mach_port_allocate(mach_task_self_, 1, &alarms));
    CHECK(!clock_get_time(clock, &start));
    CHECK(!clock_alarm(clock, 1, (struct timespec32){0, 60000000}, alarms) && !clock_alarm(clock, 1, (struct timespec32){0, 20000000}, alarms));
    for (int i = 1; i <= 2; i++) {
        CHECK(!mach_msg(&m, 2 | 0x100, 0, sizeof m, alarms, 5000, 0) && m.id == 3125107 && m.code == 0 && m.type == 1);
        clock_get_time(clock, &end);
        long ms = (end.sec - start.sec) * 1000L + (end.nsec - start.nsec) / 1000000;
        CHECK(ms >= (i == 1 ? 19 : 59));
    }
    CHECK(clock_alarm(clock, 1, (struct timespec32){0, -1}, alarms) == 18 && clock_alarm(12345, 1, (struct timespec32){0, 0}, alarms) == 4);

    unsigned bootstrap, now;
    CHECK(!task_get_special_port(mach_task_self_, 4, &bootstrap) && bootstrap);
    CHECK(!task_set_special_port(mach_task_self_, 4, alarms) && !task_get_special_port(mach_task_self_, 4, &now) && now == alarms);
    CHECK(!task_set_special_port(mach_task_self_, 4, bootstrap) && task_set_special_port(mach_task_self_, 1, 0) == 8);
    CHECK(host_set_exception_ports(mach_host_self(), 2, 0, 1, 0) == 4);
    unsigned masks[14], ports[14], n = 14;
    int behaviors[14], flavors[14];
    CHECK(!thread_swap_exception_ports(mach_thread_self(), 2, 0, 1, 0, masks, &n, ports, behaviors, flavors) && n == 0);
    CHECK(!strcmp(mach_error_string(5), "(os/kern) failure") && !strcmp(mach_error_string(0x10004003), "(ipc/rcv) timed out"));

    CHECK(_dyld_shared_cache_contains_path("/usr/lib/libz.1.dylib") && !_dyld_shared_cache_contains_path("/usr/lib/libnothing.dylib"));
    CHECK(_dyld_shared_cache_contains_path("/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit"));
    CHECK(!_dyld_shared_cache_contains_path("/System/Library/Frameworks/AppKit.framework/Other") && !_dyld_shared_cache_contains_path("/tmp"));
    return 0;
}
