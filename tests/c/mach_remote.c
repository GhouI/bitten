/* Ports in another process, through the task port it sent: rights made in it,
 * given to it and taken from it, and what is answered once it has gone. */
#include "darwin.h"

typedef struct { unsigned bits, size, remote, local, voucher; int id; } header;
struct port_desc { unsigned name, pad1; unsigned pad2 : 16, disposition : 8, type : 8; };
struct message { header h; unsigned count; struct port_desc d; unsigned told[4]; char trailer[80]; };
int getpid(void), waitpid(int, int *, int), posix_spawn(int *, const char *, const void *, const void *, char *const[], char *const[]);
extern unsigned mach_task_self_, bootstrap_port;
extern char **environ;
int bootstrap_check_in(unsigned, const char *, unsigned *), bootstrap_look_up(unsigned, const char *, unsigned *);
int mach_port_allocate(unsigned, unsigned, unsigned *), mach_port_deallocate(unsigned, unsigned);
int mach_port_mod_refs(unsigned, unsigned, unsigned, int), mach_port_get_refs(unsigned, unsigned, unsigned, unsigned *);
int mach_port_type(unsigned, unsigned, unsigned *), mach_port_insert_right(unsigned, unsigned, unsigned, unsigned);
int mach_port_extract_right(unsigned, unsigned, unsigned, unsigned *, unsigned *);
int mach_port_set_attributes(unsigned, unsigned, int, unsigned *, unsigned), mach_port_get_attributes(unsigned, unsigned, int, unsigned *, unsigned *);
int mach_port_set_context(unsigned, unsigned, unsigned long), mach_port_get_context(unsigned, unsigned, unsigned long *);
int mach_port_destroy(unsigned, unsigned), mach_msg(header *, int, unsigned, unsigned, unsigned, unsigned, unsigned);

enum { SEND = 1, RCV = 2, RCV_TIMEOUT = 0x100 };
enum { MOVE_RECEIVE = 16, MOVE_SEND, MOVE_SEND_ONCE, COPY_SEND, MAKE_SEND, MAKE_SEND_ONCE };
enum { RIGHT_SEND, RIGHT_RECEIVE };
#define COMPLEX 0x80000000u
#define SENT (sizeof(struct message) - 80)

static unsigned self;
static int tell(unsigned to, unsigned how, unsigned port, unsigned as, unsigned a, unsigned b, unsigned c) {
    struct message m = {{how | COMPLEX, SENT, to, 0, 0, 7}, 1, {port, 0, 0, as, 0}, {a, b, c, 0}, {0}};
    return mach_msg(&m.h, SEND, SENT, 0, 0, 0, 0);
}
static int hear(unsigned from, struct message *m) { return mach_msg(&m->h, RCV | RCV_TIMEOUT, 0, sizeof *m, from, 5000, 0); }

static int child(const char *service) {
    unsigned parent, mine, kept, spare, refs, type;
    struct message m;
    CHECK(!bootstrap_look_up(bootstrap_port, service, &parent));
    CHECK(!mach_port_allocate(self, RIGHT_RECEIVE, &mine) && !mach_port_insert_right(self, mine, mine, MAKE_SEND));
    CHECK(!mach_port_allocate(self, RIGHT_RECEIVE, &kept) && !mach_port_allocate(self, RIGHT_RECEIVE, &spare));
    CHECK(!tell(parent, COPY_SEND, self, COPY_SEND, mine, kept, spare));
    /* what the parent made here, with a message already in it */
    CHECK(!hear(mine, &m) && m.told[0]);
    struct message in;
    CHECK(!hear(m.told[0], &in) && in.d.name && !mach_port_mod_refs(self, m.told[0], RIGHT_RECEIVE, -1));
    CHECK(!tell(in.d.name, COPY_SEND, 0, COPY_SEND, 99, 0, 0));
    /* it took the send right this had, and gave one for another port */
    CHECK(!mach_port_get_refs(self, mine, RIGHT_SEND, &refs) && refs == 0);
    CHECK(!mach_port_get_refs(self, kept, RIGHT_SEND, &refs) && refs == 1);
    CHECK(mach_port_type(self, spare, &type) == 15);
    CHECK(!hear(mine, &m));
    return 0;
}

int main(int argc, char **argv) {
    self = mach_task_self_;
    if (argc > 1) return child(argv[1]);
    char service[64];
    snprintf(service, sizeof service, "org.bitten.remote.%d", getpid());
    unsigned port, type, refs;
    CHECK(!bootstrap_check_in(bootstrap_port, service, &port));
    int pid, status;
    char *args[] = {argv[0], service, 0};
    CHECK(!posix_spawn(&pid, argv[0], 0, 0, args, environ));
    struct message m;
    CHECK(!hear(port, &m));
    unsigned task = m.d.name, theirs = m.told[0], kept = m.told[1], spare = m.told[2];
    CHECK(task && task != self && !mach_port_type(task, theirs, &type) && type == (1u << 16 | 1u << 17));

    unsigned send, how;
    CHECK(!mach_port_extract_right(task, theirs, MOVE_SEND, &send, &how) && how == MOVE_SEND);
    CHECK(!mach_port_type(self, send, &type) && type == 1u << 16);
    CHECK(!mach_port_type(task, theirs, &type) && type == 1u << 17);
    CHECK(mach_port_extract_right(task, theirs, COPY_SEND, &refs, &how) == 17);
    CHECK(mach_port_extract_right(task, 0x10000003, COPY_SEND, &refs, &how) == 15);

    /* a right goes in by a message to a port made there */
    unsigned endpoint, once, reply, limit = 1, count = 1, got = 0;
    unsigned long context = 0;
    CHECK(!mach_port_allocate(task, RIGHT_RECEIVE, &endpoint) && !mach_port_set_attributes(task, endpoint, 1, &limit, 1));
    CHECK(!mach_port_get_attributes(task, endpoint, 1, &got, &count) && got == 1 && count == 1);
    CHECK(!mach_port_set_context(task, endpoint, 0x123456789a) && !mach_port_get_context(task, endpoint, &context) && context == 0x123456789a);
    CHECK(!mach_port_extract_right(task, endpoint, MAKE_SEND_ONCE, &once, &how) && how == MOVE_SEND_ONCE);
    CHECK(!mach_port_allocate(self, RIGHT_RECEIVE, &reply) && !tell(once, MOVE_SEND_ONCE, reply, MAKE_SEND, 0, 0, 0));

    unsigned another;
    CHECK(!mach_port_extract_right(task, kept, MAKE_SEND, &another, &how) && !mach_port_insert_right(task, kept, another, COPY_SEND));
    CHECK(!mach_port_get_refs(task, kept, RIGHT_SEND, &refs) && refs == 1);
    CHECK(!mach_port_mod_refs(task, kept, RIGHT_SEND, 1) && !mach_port_deallocate(task, kept));
    CHECK(mach_port_insert_right(task, theirs, another, COPY_SEND) == 13);
    /* and a receive right comes out whole */
    unsigned taken;
    CHECK(!mach_port_extract_right(task, spare, MOVE_RECEIVE, &taken, &how) && how == MOVE_RECEIVE);
    CHECK(!mach_port_type(self, taken, &type) && type == 1u << 17 && !mach_port_destroy(self, taken));

    CHECK(!tell(send, COPY_SEND, 0, COPY_SEND, endpoint, 0, 0));
    CHECK(!hear(reply, &m) && m.told[0] == 99);
    CHECK(!tell(send, COPY_SEND, 0, COPY_SEND, 0, 0, 0));
    CHECK(waitpid(pid, &status, 0) == pid && status == 0);
    CHECK(mach_port_allocate(task, RIGHT_RECEIVE, &endpoint) == 0x10000003);
    CHECK(mach_port_allocate(send, RIGHT_RECEIVE, &endpoint) == 16 || mach_port_allocate(send, RIGHT_RECEIVE, &endpoint) == 0x10000003);
    puts("mach_remote ok");
    return 0;
}
