/* The no-senders notification: when the last send right to a port goes, in
 * this task, in a message, or with the process that had it. */
#include "darwin.h"

typedef struct { unsigned bits, size, remote, local, voucher; int id; } header;
struct notice { header h; unsigned char ndr[8]; unsigned count; char room[256]; };
struct carrier { header h; unsigned count; unsigned name, pad; unsigned short pad2; unsigned char disposition, type; char room[256]; };
extern unsigned mach_task_self_, bootstrap_port;
extern char **environ;
int getpid(void), waitpid(int, int *, int), posix_spawn(int *, const char *, const void *, const void *, char *const[], char *const[]);
int mach_port_allocate(unsigned, unsigned, unsigned *), mach_port_deallocate(unsigned, unsigned), mach_port_mod_refs(unsigned, unsigned, unsigned, int);
int mach_port_insert_right(unsigned, unsigned, unsigned, unsigned), mach_port_get_attributes(unsigned, unsigned, int, unsigned *, unsigned *);
int mach_port_request_notification(unsigned, unsigned, int, unsigned, unsigned, unsigned, unsigned *);
int bootstrap_check_in(unsigned, const char *, unsigned *), bootstrap_look_up(unsigned, const char *, unsigned *);
int mach_msg(void *, int, unsigned, unsigned, unsigned, unsigned, unsigned);

enum { SEND = 1, RCV = 2, TIMEOUT = 0x100, TIMED_OUT = 0x10004003, NO_SENDERS = 70, SEND_ONCE = 71 };
enum { MOVE_RECEIVE = 16, MOVE_SEND = 17, COPY_SEND = 19, MAKE_SEND = 20, MAKE_SEND_ONCE = 21 };
static unsigned self;

static unsigned port(void) {
    unsigned p = 0;
    CHECK(!mach_port_allocate(self, 1, &p));
    return p;
}
static int heard(unsigned on, int id, unsigned count) {
    struct notice n = {0};
    return !mach_msg(&n, RCV | TIMEOUT, 0, sizeof n, on, 5000, 0) && n.h.id == id && (id != NO_SENDERS || n.count == count);
}
static int silent(unsigned on) {
    struct notice n;
    return (unsigned)mach_msg(&n, RCV | TIMEOUT, 0, sizeof n, on, 100, 0) == TIMED_OUT;
}
static void carry(unsigned to, unsigned how, unsigned name, unsigned disposition) {
    struct carrier m = {{how | 0x80000000u, 40, to, 0, 0, 5}, 1, name, 0, 0, (unsigned char)disposition, 0};
    CHECK(!mach_msg(&m, SEND, 40, 0, 0, 0, 0));
}
static unsigned carried(unsigned on) {
    struct carrier m = {{0}};
    CHECK(!mach_msg(&m, RCV | TIMEOUT, 0, sizeof m, on, 5000, 0) && m.h.id == 5 && m.name);
    return m.name;
}

static int child(const char *service) {
    unsigned parent = 0, mine = port();
    CHECK(!bootstrap_look_up(bootstrap_port, service, &parent));
    carry(parent, COPY_SEND, mine, MAKE_SEND);
    carried(mine);                                      /* a send right to a port of the parent's */
    carry(parent, COPY_SEND, mine, MAKE_SEND);
    header end;
    mach_msg(&end, RCV | TIMEOUT, 0, sizeof end, mine, 5000, 0);
    return 0;                                           /* and it goes with this process */
}

int main(int argc, char **argv) {
    self = mach_task_self_;
    if (argc > 1) return child(argv[1]);
    unsigned p = port(), notify = port(), carrier = port(), old = 0;

    CHECK(!mach_port_request_notification(self, p, NO_SENDERS, 0, notify, MAKE_SEND_ONCE, &old) && !old);
    CHECK(heard(notify, NO_SENDERS, 0));                /* there is none already */
    CHECK(!mach_port_request_notification(self, p, NO_SENDERS, 1, notify, MAKE_SEND_ONCE, &old) && !old);
    CHECK(silent(notify));                              /* one has to have been made */
    CHECK(!mach_port_insert_right(self, p, p, MAKE_SEND) && !mach_port_insert_right(self, p, p, COPY_SEND));
    CHECK(!mach_port_deallocate(self, p) && silent(notify));
    unsigned status[10], n = 10;
    CHECK(!mach_port_get_attributes(self, p, 2, status, &n) && status[2] == 1 && status[6] == 1);
    CHECK(!mach_port_deallocate(self, p) && heard(notify, NO_SENDERS, 1));
    n = 10;
    CHECK(!mach_port_get_attributes(self, p, 2, status, &n) && status[2] == 1 && status[6] == 0);
    CHECK(!mach_port_insert_right(self, p, p, MAKE_SEND) && !mach_port_deallocate(self, p) && silent(notify)); /* once only */

    carry(carrier, MAKE_SEND_ONCE, p, MAKE_SEND);       /* a right in a message counts */
    CHECK(!mach_port_request_notification(self, p, NO_SENDERS, 0, notify, MAKE_SEND_ONCE, &old) && silent(notify));
    unsigned other = port(), first = 0;                 /* the replaced request's right comes back */
    CHECK(!mach_port_request_notification(self, p, NO_SENDERS, 0, other, MAKE_SEND_ONCE, &first) && first);
    CHECK(!mach_port_deallocate(self, first) && heard(notify, SEND_ONCE, 0));
    CHECK(carried(carrier) == p && silent(other));
    CHECK(!mach_port_deallocate(self, p) && heard(other, NO_SENDERS, 3));

    CHECK(!mach_port_insert_right(self, p, p, MAKE_SEND)); /* the receive right moves, its senders stay */
    carry(carrier, MAKE_SEND_ONCE, p, MOVE_RECEIVE);
    CHECK(mach_port_request_notification(self, p, NO_SENDERS, 0, notify, MAKE_SEND_ONCE, &old) == 17);
    CHECK(carried(carrier) == p && !mach_port_request_notification(self, p, NO_SENDERS, 0, notify, MAKE_SEND_ONCE, &old));
    CHECK(silent(notify) && !mach_port_deallocate(self, p) && heard(notify, NO_SENDERS, 0));

    char service[64];
    snprintf(service, sizeof service, "org.bitten.senders.%d", getpid());
    unsigned meet = 0;
    int pid = 0, result = 0;
    char *args[] = {argv[0], service, 0};
    CHECK(!bootstrap_check_in(bootstrap_port, service, &meet));
    CHECK(!mach_port_request_notification(self, meet, NO_SENDERS, 0, notify, MAKE_SEND_ONCE, &old) && silent(notify));
    CHECK(!posix_spawn(&pid, argv[0], 0, 0, args, environ));
    unsigned theirs = carried(meet);
    carry(theirs, COPY_SEND, p, MAKE_SEND);
    carried(meet);
    CHECK(!mach_port_request_notification(self, p, NO_SENDERS, 0, other, MAKE_SEND_ONCE, &old) && silent(other));
    header end = {COPY_SEND, sizeof end, theirs, 0, 0, 6};
    CHECK(!mach_msg(&end, SEND, sizeof end, 0, 0, 0, 0));
    CHECK(heard(other, NO_SENDERS, 1) && waitpid(pid, &result, 0) == pid && !result);
    CHECK(silent(notify));                              /* the service can still be looked up */
    puts("mach no senders: ok");
    return 0;
}
