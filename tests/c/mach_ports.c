/* Mach messages inside the process, exception port bookkeeping, task info,
 * and remapping a code page (what libffi does for its trampolines). */
#include "darwin.h"

typedef struct { unsigned bits, size, remote, local, voucher; int id; } header;
typedef struct d_thread *pthread_t;
int pthread_create(pthread_t *, const void *, void *(*)(void *), void *);
int pthread_join(pthread_t, void **);
extern unsigned mach_task_self_, bootstrap_port;
int mach_port_allocate(unsigned, unsigned, unsigned *);
int mach_port_insert_right(unsigned, unsigned, unsigned, unsigned);
int mach_port_destroy(unsigned, unsigned);
int mach_port_move_member(unsigned, unsigned, unsigned);
int mach_msg(header *, int, unsigned, unsigned, unsigned, unsigned, unsigned);
int bootstrap_look_up(unsigned, const char *, unsigned *);
int task_get_exception_ports(unsigned, unsigned, unsigned *, unsigned *, unsigned *, unsigned *, int *);
int task_set_exception_ports(unsigned, unsigned, unsigned, unsigned, int);
int task_info(unsigned, int, void *, unsigned *);
int task_threads(unsigned, unsigned **, unsigned *);
int vm_remap(unsigned, unsigned long *, unsigned long, unsigned long, int, unsigned, unsigned long, int, int *, int *, int);
int vm_allocate(unsigned, unsigned long *, unsigned long, int);
int pthread_cancel(pthread_t);
int usleep(unsigned);
int vm_deallocate(unsigned, unsigned long, unsigned long);

enum { SEND = 1, RECEIVE = 2, LARGE = 4, RECEIVE_TIMEOUT = 0x100 };
struct note { header h; int value; };
struct note_in { header h; int value; char trailer[8]; };

static void *serve(void *arg) {
    unsigned port = *(unsigned *)arg;
    struct note_in in;
    CHECK(mach_msg(&in.h, RECEIVE, 0, sizeof in, port, 0, 0) == 0);
    CHECK(in.h.local == port && in.h.id == 7 && in.value == 41);
    struct note out = {{19, sizeof out, in.h.remote, 0, 0, 107}, in.value + 1};
    CHECK(mach_msg(&out.h, SEND, sizeof out, 0, 0, 0, 0) == 0);
    /* parked until the port goes away */
    CHECK(mach_msg(&in.h, RECEIVE, 0, sizeof in, port, 0, 0) == 0x10004009);
    return arg;
}

static void *wait_forever(void *arg) {
    struct note_in in;
    mach_msg(&in.h, RECEIVE, 0, sizeof in, *(unsigned *)arg, 0, 0);
    return arg;
}

__attribute__((noinline)) static int forty_two(void) { return 42; }

int main(void) {
    unsigned self = mach_task_self_, port = 0, reply = 0, set = 0;
    CHECK(mach_port_allocate(self, 1, &port) == 0 && port);
    CHECK(mach_port_insert_right(self, port, port, 20) == 0);
    CHECK(mach_port_insert_right(self, 0x7f, 0x7f, 20) != 0);
    CHECK(mach_port_allocate(self, 1, &reply) == 0 && reply != port);
    CHECK(mach_port_allocate(self, 3, &set) == 0);
    CHECK(mach_port_move_member(self, reply, set) == 0);

    pthread_t t;
    CHECK(pthread_create(&t, NULL, serve, &port) == 0);
    struct note out = {{19 | 20 << 8, sizeof out, port, reply, 0, 7}, 41};
    CHECK(mach_msg(&out.h, SEND, sizeof out, 0, 0, 0, 0) == 0);
    struct note_in in;
    header small;
    CHECK(mach_msg(&small, RECEIVE | LARGE, 0, sizeof small, set, 0, 0) == 0x10004004);
    CHECK(small.size == sizeof out);
    CHECK(mach_msg(&in.h, RECEIVE, 0, sizeof in, set, 0, 0) == 0);
    CHECK(in.h.id == 107 && in.value == 42 && in.h.local == reply);
    CHECK(mach_msg(&in.h, RECEIVE | RECEIVE_TIMEOUT, 0, sizeof in, reply, 10, 0) == 0x10004003);
    CHECK(mach_port_destroy(self, port) == 0);
    void *r;
    CHECK(pthread_join(t, &r) == 0 && r == &port);
    CHECK(mach_msg(&out.h, SEND, sizeof out, 0, 0, 0, 0) == 0x10000003);

    /* A refused message leaves the sender's buffer alone; one that arrives
     * takes it and brings the receiver a copy. */
    struct { header h; unsigned count; char *address __attribute__((packed, aligned(4))); unsigned char dealloc, copy, pad, type;
             unsigned size; char trailer[8]; } big = {{19 | 0x80000000u, 44, port, 0, 0, 9}, 1, NULL, 1, 0, 0, 1, 4096};
    unsigned long buffer = 0;
    CHECK(vm_allocate(self, &buffer, 4096, 1) == 0);
    *(char *)buffer = 'x';
    big.address = (char *)buffer;
    CHECK(mach_msg(&big.h, SEND, 44, 0, 0, 0, 0) == 0x10000003 && *(char *)buffer == 'x');
    big.h.remote = reply;
    CHECK(mach_msg(&big.h, SEND, 44, 0, 0, 0, 0) == 0);
    CHECK(mach_msg(&big.h, RECEIVE, 0, sizeof big, reply, 0, 0) == 0 && big.h.id == 9);
    CHECK(big.address && *big.address == 'x');

    /* Cancelling a waiting receiver must not take the port layer with it. */
    CHECK(pthread_create(&t, NULL, wait_forever, &reply) == 0);
    usleep(20000);
    CHECK(pthread_cancel(t) == 0);
    usleep(20000);
    struct note wake = {{19, sizeof wake, reply, 0, 0, 1}, 0};
    CHECK(mach_msg(&wake.h, SEND, sizeof wake, 0, 0, 0, 0) == 0 && pthread_join(t, &r) == 0);

    unsigned service = 1;
    CHECK(bootstrap_look_up(bootstrap_port, "org.example.none", &service) == 1102 && !service);

    unsigned masks[14], count = 14, ports[14], behaviors[14];
    int flavors[14];
    CHECK(task_get_exception_ports(self, 0x7e, masks, &count, ports, behaviors, flavors) == 0 && count == 0);
    CHECK(task_set_exception_ports(self, 0x0a, reply, 1, 5) == 0);
    count = 14;
    CHECK(task_get_exception_ports(self, 0x7e, masks, &count, ports, behaviors, flavors) == 0 && count == 1);
    CHECK(masks[0] == 0x0a && ports[0] == reply && behaviors[0] == 1 && flavors[0] == 5);

    struct { uint64_t virt, resident, peak; int rest[6]; } basic;
    unsigned words = sizeof basic / 4;
    CHECK(sizeof basic == 48 && task_info(self, 20, &basic, &words) == 0 && words == 12);
    CHECK(basic.resident > 4096 && basic.virt >= basic.resident);
    unsigned *threads, n;
    CHECK(task_threads(self, &threads, &n) == 0 && n >= 1 && threads[0]);
    CHECK(vm_deallocate(self, (unsigned long)threads, n * 4) == 0);

    unsigned long code = (unsigned long)forty_two, page = code & ~4095ul, at = 0;
    int cur, max;
    CHECK(vm_remap(self, &at, 4096, 0, 1, self, page, 0, &cur, &max, 1) == 0);
    CHECK(at && at != page && (cur & 4) && ((int (*)(void))(at + (code - page)))() == 42);
    puts("mach_ports ok");
    return 0;
}
