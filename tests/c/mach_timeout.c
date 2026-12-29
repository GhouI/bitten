/* A send that times out hands the message back as if it had been received:
 * copied and made rights become the sender's to move and out-of-line data a
 * copy of its own, so the message can be sent again once the original is gone. */
#include "darwin.h"

typedef struct { unsigned bits, size, remote, local, voucher; int id; } header;
struct port_desc { unsigned name, pad1; unsigned pad2 : 16, disposition : 8, type : 8; };
struct __attribute__((packed, aligned(4))) ool_desc {
    unsigned long address;
    unsigned deallocate : 8, copy : 8, disposition : 8, type : 8;
    unsigned size;
};
extern unsigned mach_task_self_;
void *memset(void *, int, size_t);
int fcntl(int, int, ...);
int mach_port_allocate(unsigned, unsigned, unsigned *);
int mach_port_deallocate(unsigned, unsigned);
int mach_port_get_refs(unsigned, unsigned, unsigned, unsigned *);
int mach_port_mod_refs(unsigned, unsigned, unsigned, int);
int mach_port_insert_right(unsigned, unsigned, unsigned, unsigned);
int mach_msg(header *, int, unsigned, unsigned, unsigned, unsigned, unsigned);
void mach_msg_destroy(header *);
int mach_vm_allocate(unsigned, unsigned long *, unsigned long, int);
int mach_vm_deallocate(unsigned, unsigned long, unsigned long);
int mach_vm_read_overwrite(unsigned, unsigned long, unsigned long, unsigned long, unsigned long *);

enum { SEND = 1, RCV = 2, SEND_TIMEOUT = 0x10, RCV_TIMEOUT = 0x100, TIMED_OUT = 0x10000004 };
enum { MOVE_RECEIVE = 16, MOVE_SEND, MOVE_SEND_ONCE, COPY_SEND, MAKE_SEND, MAKE_SEND_ONCE };
#define COMPLEX 0x80000000u
#define DATA 40000

struct message {
    header h;
    unsigned count;
    struct port_desc copied, made, once, moved;
    struct ool_desc data, given, ports;
};
static unsigned self;

static unsigned sends(unsigned port) {
    unsigned refs = 0;
    return mach_port_get_refs(self, port, 0, &refs) ? 0 : refs;
}
static int open_descriptors(void) {
    int n = 0;
    for (int fd = 0; fd < 4096; fd++) n += fcntl(fd, 1) >= 0;
    return n;
}
static int mapped(unsigned long at) {
    unsigned long got = 0;
    char c;
    return mach_vm_read_overwrite(self, at, 1, (unsigned long)&c, &got) == 0;
}

int main(void) {
    self = mach_task_self_;
    static union { header h; struct message m; char room[1024]; } in;
    int before = 0;
    for (int round = 0; round < 4; round++) {
        int destroy = round & 1; /* give up on the message instead of sending it again */
        unsigned queue = 0, port = 0, mine = 0;
        CHECK(mach_port_allocate(self, 1, &queue) == 0 && mach_port_insert_right(self, queue, queue, MAKE_SEND) == 0);
        CHECK(mach_port_allocate(self, 1, &port) == 0 && mach_port_insert_right(self, port, port, MAKE_SEND) == 0);
        CHECK(mach_port_allocate(self, 1, &mine) == 0);
        header filler = {COPY_SEND, sizeof filler, queue, 0, 0, 1};
        int sent = 0, r;
        while (!(r = mach_msg(&filler, SEND | SEND_TIMEOUT, sizeof filler, 0, 0, 0, 0))) sent++;
        CHECK(r == TIMED_OUT && sent > 0);
        CHECK(filler.bits == MOVE_SEND && filler.remote == queue && sends(queue) == 2);

        static unsigned char data[DATA];
        static unsigned names[2];
        for (int i = 0; i < DATA; i++) data[i] = (unsigned char)(i * 7);
        names[0] = names[1] = port;
        unsigned long given = 0;
        CHECK(mach_vm_allocate(self, &given, 4096, 1) == 0);
        *(int *)given = 1234;
        struct message m = {{COPY_SEND | MAKE_SEND_ONCE << 8 | COMPLEX, sizeof m, queue, port, 0, 2}, 7,
                            {port, 0, 0, COPY_SEND, 0}, {port, 0, 0, MAKE_SEND, 0}, {port, 0, 0, MAKE_SEND_ONCE, 0},
                            {mine, 0, 0, MOVE_RECEIVE, 0}, {(unsigned long)data, 0, 1, 0, 1, DATA}, {given, 1, 1, 0, 1, 4096},
                            {(unsigned long)names, 0, 1, COPY_SEND, 2, 2}};
        CHECK(mach_msg(&m.h, SEND | SEND_TIMEOUT, sizeof m, 0, 0, 0, 0) == TIMED_OUT);
        CHECK(m.h.bits == (MOVE_SEND | MOVE_SEND_ONCE << 8 | COMPLEX) && m.h.remote == queue && m.h.id == 2);
        CHECK(m.h.local && m.h.local != port && sends(queue) == 3);
        CHECK(m.copied.name == port && m.copied.disposition == MOVE_SEND);
        CHECK(m.made.name == port && m.made.disposition == MOVE_SEND);
        CHECK(m.once.name && m.once.name != port && m.once.disposition == MOVE_SEND_ONCE);
        CHECK(m.moved.name == mine && m.moved.disposition == MOVE_RECEIVE);
        CHECK(m.data.address != (unsigned long)data && m.data.deallocate == 1 && m.data.size == DATA);
        CHECK(m.given.deallocate == 1 && *(int *)m.given.address == 1234);
        CHECK(m.ports.address != (unsigned long)names && m.ports.deallocate == 1 && m.ports.disposition == MOVE_SEND);
        CHECK(sends(port) == 5); /* ours, two descriptors, two in the array */

        memset(data, 0xff, sizeof data);
        names[0] = names[1] = 0;
        unsigned long copy = m.data.address;
        if (destroy) {
            unsigned local = m.h.local;
            mach_msg_destroy(&m.h);
            CHECK(!mapped(copy) && sends(port) == 1 && sends(queue) == 2);
            CHECK(mach_port_deallocate(self, local) == 0);
        }
        for (int i = 0; i < sent; i++) CHECK(mach_msg(&in.h, RCV | RCV_TIMEOUT, 0, sizeof in, queue, 0, 0) == 0 && in.h.id == 1);
        if (!destroy) {
            CHECK(mach_msg(&m.h, SEND | SEND_TIMEOUT, sizeof m, 0, 0, 0, 0) == 0);
            CHECK(!mapped(copy) && sends(port) == 1 && sends(queue) == 2);
            CHECK(mach_msg(&in.h, RCV | RCV_TIMEOUT, 0, sizeof in, queue, 0, 0) == 0 && in.h.id == 2);
            const unsigned char *got = (void *)in.m.data.address;
            for (int i = 0; i < DATA; i++) CHECK(got[i] == (unsigned char)(i * 7));
            CHECK(*(int *)in.m.given.address == 1234 && in.m.copied.name == port && in.m.made.name == port);
            CHECK(((unsigned *)in.m.ports.address)[1] == port && sends(port) == 5);
            header bye = {MOVE_SEND_ONCE, sizeof bye, in.h.remote, 0, 0, 3};
            CHECK(mach_msg(&bye, SEND, sizeof bye, 0, 0, 0, 0) == 0);
            in.h.bits &= COMPLEX;
            in.h.remote = 0;
            mach_msg_destroy(&in.h);
            CHECK(mach_msg(&in.h, RCV | RCV_TIMEOUT, 0, sizeof in, port, 0, 0) == 0 && in.h.id == 3);
            CHECK(sends(port) == 1);
        }
        CHECK(mach_port_deallocate(self, queue) == 0 && mach_port_deallocate(self, queue) == 0);
        CHECK(mach_port_mod_refs(self, queue, 1, -1) == 0 && mach_port_deallocate(self, port) == 0);
        CHECK(mach_port_mod_refs(self, port, 1, -1) == 0);
        if (!round) before = open_descriptors();
        CHECK(open_descriptors() == before);
    }

    /* memory the message does not own stays when the message is destroyed */
    unsigned long at = 0;
    CHECK(mach_vm_allocate(self, &at, 4096, 1) == 0);
    struct { header h; unsigned count; struct ool_desc d; } kept = {{COMPLEX, sizeof kept, 0, 0, 0, 4}, 1, {at, 0, 1, 0, 1, 4096}};
    mach_msg_destroy(&kept.h);
    CHECK(mapped(at));
    puts("mach_timeout ok");
    return 0;
}
