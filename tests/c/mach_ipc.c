/* Mach ports between processes: a child finds its parent through the
 * bootstrap port, rights and memory entries travel in messages, and the
 * parent hears when the child's port dies. Also kevent on ports. */
#include "darwin.h"

typedef struct { unsigned bits, size, remote, local, voucher; int id; } header;
struct port_desc { unsigned name, pad1; unsigned pad2 : 16, disposition : 8, type : 8; };
struct __attribute__((packed, aligned(4))) ool_desc {
    unsigned long address;
    unsigned deallocate : 8, copy : 8, pad : 8, type : 8;
    unsigned size;
};
struct kevent64 {
    unsigned long ident;
    short filter;
    unsigned short flags;
    unsigned fflags;
    long data;
    unsigned long udata, ext[2];
};
char *strcpy(char *, const char *);
ssize_t write(int, const void *, size_t);
ssize_t read(int, void *, size_t);
int pipe(int[2]);
int getpid(void);
int waitpid(int, int *, int);
int kqueue(void);
extern unsigned mach_task_self_, bootstrap_port;
extern char **environ;
int bootstrap_check_in(unsigned, const char *, unsigned *);
int bootstrap_look_up(unsigned, const char *, unsigned *);
int mach_port_allocate(unsigned, unsigned, unsigned *);
int mach_port_deallocate(unsigned, unsigned);
int mach_port_mod_refs(unsigned, unsigned, unsigned, int);
int mach_port_get_refs(unsigned, unsigned, unsigned, unsigned *);
int mach_port_type(unsigned, unsigned, unsigned *);
int mach_port_insert_right(unsigned, unsigned, unsigned, unsigned);
int mach_port_insert_member(unsigned, unsigned, unsigned);
int mach_port_request_notification(unsigned, unsigned, int, unsigned, unsigned, unsigned, unsigned *);
int mach_msg(header *, int, unsigned, unsigned, unsigned, unsigned, unsigned);
void mach_msg_destroy(header *);
int mach_make_memory_entry_64(unsigned, unsigned long *, unsigned long, int, unsigned *, unsigned);
int mach_vm_map(unsigned, unsigned long *, unsigned long, unsigned long, int, unsigned, unsigned long, int, int, int, int);
int mach_vm_deallocate(unsigned, unsigned long, unsigned long);
int pid_for_task(unsigned, int *);
int fileport_makeport(int, unsigned *);
int fileport_makefd(unsigned);
int kevent64(int, const struct kevent64 *, int, struct kevent64 *, int, unsigned, const void *);
int posix_spawn(int *, const char *, const void *, const void *, char *const[], char *const[]);

enum { SEND = 1, RCV = 2, RCV_TIMEOUT = 0x100, SEND_TIMEOUT = 0x10, AUDIT = 3 << 24 };
enum { MOVE_RECEIVE = 16, MOVE_SEND, MOVE_SEND_ONCE, COPY_SEND, MAKE_SEND, MAKE_SEND_ONCE };
#define COMPLEX 0x80000000u
#define BIG 300000

struct hello { header h; unsigned count; struct port_desc task, mine; };
struct reply { header h; unsigned count; struct port_desc memory, file; struct ool_desc big; int answer; };
union in { header h; struct hello hello; struct reply reply; struct { header h; char ndr[8]; unsigned name; } note; char room[512]; };

static unsigned self;

static int child(const char *service) {
    unsigned parent = 0, mine = 0, reply = 0;
    CHECK(bootstrap_look_up(bootstrap_port, service, &parent) == 0 && parent);
    CHECK(mach_port_allocate(self, 1, &mine) == 0 && mach_port_allocate(self, 1, &reply) == 0);
    struct hello m = {{COPY_SEND | MAKE_SEND_ONCE << 8 | COMPLEX, sizeof m, parent, reply, 0, 1}, 2,
                      {self, 0, 0, COPY_SEND, 0}, {mine, 0, 0, MAKE_SEND, 0}};
    CHECK(mach_msg(&m.h, SEND, sizeof m, 0, 0, 0, 0) == 0);
    static union in in;
    CHECK(mach_msg(&in.h, RCV, 0, sizeof in, reply, 0, 0) == 0);
    CHECK(in.h.id == 2 && in.reply.answer == 42 && in.reply.count == 3);
    unsigned long at = 0;
    CHECK(mach_vm_map(self, &at, 8192, 0, 1, in.reply.memory.name, 0, 0, 3, 3, 1) == 0);
    CHECK(!strcmp((char *)at, "from the parent"));
    strcpy((char *)at + 4096, "from the child");
    const unsigned char *big = (void *)in.reply.big.address;
    CHECK(in.reply.big.size == BIG);
    for (int i = 0; i < BIG; i++) CHECK(big[i] == (unsigned char)(i * 7));
    int fd = fileport_makefd(in.reply.file.name);
    CHECK(fd >= 0 && write(fd, "!", 1) == 1);
    CHECK(mach_msg(&in.h, RCV, 0, sizeof in, mine, 0, 0) == 0 && in.h.id == 3);
    return 0;
}

int main(int argc, char **argv) {
    self = mach_task_self_;
    if (argc > 1) return child(argv[1]);
    char service[64];
    snprintf(service, sizeof service, "org.bitten.test.%d", getpid());
    unsigned port = 0, again = 0, refs = 0, type = 0;
    CHECK(bootstrap_look_up(bootstrap_port, service, &again) == 1102);
    CHECK(bootstrap_check_in(bootstrap_port, service, &port) == 0);
    CHECK(bootstrap_look_up(bootstrap_port, service, &again) == 0 && again == port); /* one name per port */
    CHECK(mach_port_get_refs(self, port, 0, &refs) == 0 && refs == 1);
    CHECK(mach_port_deallocate(self, port) == 0);

    int pid = 0, status = 0;
    char *args[] = {argv[0], service, 0};
    CHECK(posix_spawn(&pid, argv[0], 0, 0, args, environ) == 0);

    /* wait for the child's message with a kqueue, through a port set */
    unsigned set = 0;
    CHECK(mach_port_allocate(self, 3, &set) == 0 && mach_port_insert_member(self, port, set) == 0);
    int kq = kqueue();
    static union in in;
    struct kevent64 ev = {.ident = set, .filter = -8, .flags = 1, .fflags = RCV | AUDIT, .udata = 77,
                          .ext = {(unsigned long)&in, sizeof in}};
    CHECK(kevent64(kq, &ev, 1, 0, 0, 0, 0) == 0);
    CHECK(kevent64(kq, 0, 0, &ev, 1, 0, 0) == 1);
    CHECK(ev.filter == -8 && ev.udata == 77 && ev.fflags == 0 && ev.data == port && ev.ext[1] == sizeof in.hello);
    CHECK(in.h.id == 1 && in.h.local == port && (in.h.bits & 0xffff) == (MOVE_SEND_ONCE | MOVE_SEND << 8));
    unsigned *audit = (unsigned *)((char *)&in + in.h.size) + 5;
    CHECK(audit[5] == (unsigned)pid);
    int task_pid = 0;
    CHECK(pid_for_task(in.hello.task.name, &task_pid) == 0 && task_pid == pid);
    unsigned theirs = in.hello.mine.name, notify = 0;
    CHECK(kevent64(kq, 0, 0, &ev, 1, 1 /* immediate */, 0) == 0);

    CHECK(mach_port_allocate(self, 1, &notify) == 0);
    CHECK(mach_port_request_notification(self, theirs, 72, 0, notify, MAKE_SEND_ONCE, &again) == 0);

    unsigned long size = 8192, at = 0;
    unsigned memory = 0, readonly = 0, file = 0;
    CHECK(mach_make_memory_entry_64(self, &size, 0, 0x20000 | 3, &memory, 0) == 0 && size == 8192);
    CHECK(mach_vm_map(self, &at, size, 0, 1, memory, 0, 0, 3, 3, 1) == 0);
    strcpy((char *)at, "from the parent");
    size = 4096;
    CHECK(mach_make_memory_entry_64(self, &size, at, 1, &readonly, 0) == 0);
    unsigned long view = 0;
    CHECK(mach_vm_map(self, &view, 4096, 0, 1, readonly, 0, 0, 3, 3, 1) != 0);
    CHECK(mach_vm_map(self, &view, 4096, 0, 1, readonly, 0, 0, 1, 1, 1) == 0 && !strcmp((char *)view, "from the parent"));
    CHECK(mach_vm_deallocate(self, view, 4096) == 0);

    /* an entry for the end of a mapping whose start is gone */
    unsigned long four = 4 * 4096, base = 0, last = 4096;
    unsigned whole = 0, tail = 0;
    CHECK(mach_make_memory_entry_64(self, &four, 0, 0x20000 | 3, &whole, 0) == 0);
    CHECK(mach_vm_map(self, &base, four, 0, 1, whole, 0, 0, 3, 3, 1) == 0);
    *(char *)(base + 3 * 4096) = 'z';
    CHECK(mach_vm_deallocate(self, base + 4096, 4096) == 0);
    CHECK(mach_make_memory_entry_64(self, &last, base + 3 * 4096, 1, &tail, 0) == 0);
    CHECK(mach_vm_map(self, &view, 4096, 0, 1, tail, 0, 0, 1, 1, 1) == 0 && *(char *)view == 'z');
    *(char *)(base + 3 * 4096) = 'y';
    CHECK(*(char *)view == 'y');
    int fds[2];
    CHECK(pipe(fds) == 0 && fileport_makeport(fds[1], &file) == 0);
    static unsigned char big[BIG];
    for (int i = 0; i < BIG; i++) big[i] = (unsigned char)(i * 7);
    struct reply r = {{MOVE_SEND_ONCE | COMPLEX, sizeof r, in.h.remote, 0, 0, 2}, 3, {memory, 0, 0, MOVE_SEND, 0},
                      {file, 0, 0, MOVE_SEND, 0}, {(unsigned long)big, 0, 0, 0, 1, BIG}, 42};
    CHECK(mach_msg(&r.h, SEND, sizeof r, 0, 0, 0, 0) == 0);
    CHECK(mach_port_type(self, memory, &type) == 15); /* moved away */
    char c = 0;
    CHECK(read(fds[0], &c, 1) == 1 && c == '!');
    CHECK(!strcmp((char *)at + 4096, "from the child"));

    header bye = {COPY_SEND, sizeof bye, theirs, 0, 0, 3};
    CHECK(mach_msg(&bye, SEND, sizeof bye, 0, 0, 0, 0) == 0);
    CHECK(waitpid(pid, &status, 0) == pid && status == 0);
    CHECK(mach_msg(&in.h, RCV, 0, sizeof in, notify, 0, 0) == 0);
    CHECK(in.h.id == 72 && in.note.name == theirs);
    CHECK(mach_port_type(self, theirs, &type) == 0 && type == 1 << 20);
    CHECK(mach_msg(&bye, SEND | SEND_TIMEOUT, sizeof bye, 0, 0, 0, 0) == 0x10000003);

    /* a receive right sent to ourselves keeps its queue */
    unsigned a = 0, b = 0;
    CHECK(mach_port_allocate(self, 1, &a) == 0 && mach_port_allocate(self, 1, &b) == 0);
    CHECK(mach_port_insert_right(self, a, a, MAKE_SEND) == 0);
    header one = {COPY_SEND, sizeof one, a, 0, 0, 9};
    CHECK(mach_msg(&one, SEND, sizeof one, 0, 0, 0, 0) == 0);
    struct { header h; unsigned count; struct port_desc d; } carry = {{MAKE_SEND | COMPLEX, sizeof carry, b, 0, 0, 10}, 1,
                                                                      {a, 0, 0, MOVE_RECEIVE, 0}};
    CHECK(mach_msg(&carry.h, SEND, sizeof carry, 0, 0, 0, 0) == 0);
    CHECK(mach_msg(&in.h, RCV | RCV_TIMEOUT, 0, sizeof in, a, 0, 0) == 0x10004002);
    CHECK(mach_msg(&in.h, RCV, 0, sizeof in, b, 0, 0) == 0 && in.h.id == 10 && in.hello.task.name == a);
    CHECK(mach_msg(&in.h, RCV, 0, sizeof in, a, 0, 0) == 0 && in.h.id == 9);
    puts("mach_ipc ok");
    return 0;
}
