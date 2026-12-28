/* What goes away with Mach ports and memory entries: a deleted kevent watch,
 * a thread waiting on a destroyed port set, descriptors, sent arrays, and
 * access above a lowered maximum protection. */
#include "darwin.h"

typedef struct { unsigned bits, size, remote, local, voucher; int id; } header;
struct __attribute__((packed, aligned(4))) ports_desc {
    unsigned long address;
    unsigned deallocate : 8, copy : 8, disposition : 8, type : 8;
    unsigned count;
};
struct kevent64 {
    unsigned long ident;
    short filter;
    unsigned short flags;
    unsigned fflags;
    long data;
    unsigned long udata, ext[2];
};
struct timespec64 { long sec, nsec; };
typedef struct pthread *thread;
extern unsigned mach_task_self_;
int kqueue(void);
int kevent64(int, const struct kevent64 *, int, struct kevent64 *, int, unsigned, const void *);
unsigned long clock(void);
int usleep(unsigned);
int fcntl(int, int, ...);
int pthread_create(thread *, const void *, void *(*)(void *), void *);
int pthread_join(thread, void **);
int mach_port_allocate(unsigned, unsigned, unsigned *);
int mach_port_destroy(unsigned, unsigned);
int mach_port_deallocate(unsigned, unsigned);
int mach_port_mod_refs(unsigned, unsigned, unsigned, int);
int mach_port_insert_right(unsigned, unsigned, unsigned, unsigned);
int mach_msg(header *, int, unsigned, unsigned, unsigned, unsigned, unsigned);
int mach_make_memory_entry_64(unsigned, unsigned long *, unsigned long, int, unsigned *, unsigned);
int mach_vm_allocate(unsigned, unsigned long *, unsigned long, int);
int mach_vm_deallocate(unsigned, unsigned long, unsigned long);
int mach_vm_protect(unsigned, unsigned long, unsigned long, int, int);
int mach_vm_remap(unsigned, unsigned long *, unsigned long, unsigned long, int, unsigned, unsigned long, int, int *, int *, int);
int mach_vm_read_overwrite(unsigned, unsigned long, unsigned long, unsigned long, unsigned long *);
int mach_vm_region(unsigned, unsigned long *, unsigned long *, int, void *, unsigned *, unsigned *);

enum { SEND = 1, RCV = 2, COPY_SEND = 19, MAKE_SEND = 20, PORT_DIED = 0x10004009 };

static unsigned self;

static void *wait_on(void *set) {
    static char room[2][256];
    static int turn;
    header *h = (void *)room[turn++];
    return (void *)(long)mach_msg(h, RCV, 0, 256, (unsigned)(long)set, 0, 0);
}
static int open_descriptors(void) {
    int n = 0;
    for (int fd = 0; fd < 4096; fd++) n += fcntl(fd, 1) >= 0;
    return n;
}
static int protection(unsigned long at) {
    unsigned long size = 0;
    int info[16];
    unsigned count = 9, object = 0;
    return mach_vm_region(self, &at, &size, 9, info, &count, &object) ? -1 : info[0];
}

int main(void) {
    self = mach_task_self_;
    unsigned port = 0, set = 0;
    CHECK(mach_port_allocate(self, 1, &port) == 0 && mach_port_insert_right(self, port, port, MAKE_SEND) == 0);

    /* a message nobody takes must not keep a deleted watch busy */
    header one = {COPY_SEND, sizeof one, port, 0, 0, 1};
    int kq = kqueue();
    struct kevent64 ev = {.ident = port, .filter = -8, .flags = 1}, out;
    CHECK(kevent64(kq, &ev, 1, 0, 0, 0, 0) == 0 && kevent64(kq, &ev, 1, 0, 0, 0, 0) == 0); /* added twice */
    CHECK(mach_msg(&one, SEND, sizeof one, 0, 0, 0, 0) == 0);
    CHECK(kevent64(kq, 0, 0, &out, 1, 0, 0) == 1 && out.data == port);
    ev.flags = 2;
    CHECK(kevent64(kq, &ev, 1, 0, 0, 0, 0) == 0);
    struct timespec64 wait = {0, 300000000};
    unsigned long before = clock();
    CHECK(kevent64(kq, 0, 0, &out, 1, 0, &wait) == 0);
    CHECK(clock() - before < 150000);

    /* both ways to destroy a set wake its receiver */
    for (int way = 0; way < 2; way++) {
        thread t;
        void *result = 0;
        CHECK(mach_port_allocate(self, 3, &set) == 0);
        CHECK(pthread_create(&t, 0, wait_on, (void *)(long)set) == 0);
        usleep(50000);
        CHECK((way ? mach_port_destroy(self, set) : mach_port_mod_refs(self, set, 3, -1)) == 0);
        CHECK(pthread_join(t, &result) == 0 && (int)(long)result == PORT_DIED);
    }

    int count = open_descriptors();
    for (int i = 0; i < 20; i++) {
        unsigned long at = 0, size = 8192, again = 0;
        unsigned entry = 0;
        int cur, max;
        CHECK(mach_vm_allocate(self, &at, size, 1) == 0);
        if (i & 1) {
            CHECK(mach_make_memory_entry_64(self, &size, at, 3, &entry, 0) == 0);
            CHECK(mach_port_deallocate(self, entry) == 0);
        } else {
            CHECK(mach_vm_remap(self, &again, size, 0, 1, self, at, 0, &cur, &max, 1) == 0);
            *(int *)at = i + 1;
            CHECK(*(int *)again == i + 1 && mach_vm_deallocate(self, again, size) == 0);
        }
        CHECK(mach_vm_deallocate(self, at, size) == 0);
    }
    CHECK(open_descriptors() == count);

    /* an array of ports is unmapped when the sender says so, and only then */
    for (int deallocate = 0; deallocate < 2; deallocate++) {
        unsigned long names = 0, got = 0;
        unsigned copy = 0;
        CHECK(mach_vm_allocate(self, &names, 4096, 1) == 0);
        *(unsigned *)names = port;
        struct { header h; unsigned count; struct ports_desc d; } m = {
            {COPY_SEND | 0x80000000u, sizeof m, port, 0, 0, 2}, 1, {names, deallocate, 0, COPY_SEND, 2, 1}};
        CHECK(mach_msg(&m.h, SEND, sizeof m, 0, 0, 0, 0) == 0);
        CHECK((mach_vm_read_overwrite(self, names, 4, (unsigned long)&copy, &got) != 0) == deallocate);
    }

    unsigned long at = 0;
    CHECK(mach_vm_allocate(self, &at, 8192, 1) == 0);
    CHECK(mach_vm_protect(self, at, 4096, 1, 7) == 0 && protection(at) == 3); /* a higher limit adds nothing */
    CHECK(mach_vm_protect(self, at, 4096, 1, 1) == 0 && protection(at) == 1 && protection(at + 4096) == 3);
    puts("mach_lifetime ok");
    return 0;
}
