/* Shared by the files that implement Mach ports: mach_ipc.c, mach_msg.c,
 * mach_bootstrap.c and mach_mig.c. */
#ifndef BITTEN_MACH_IPC_H
#define BITTEN_MACH_IPC_H
#include "dx.h"
#include "mach.h"

enum {
    MOVE_RECEIVE = 16, MOVE_SEND = 17, MOVE_SEND_ONCE = 18, COPY_SEND = 19, MAKE_SEND = 20, MAKE_SEND_ONCE = 21,
};
enum { RIGHT_SEND = 0, RIGHT_RECEIVE = 1, RIGHT_SEND_ONCE = 2, RIGHT_PORT_SET = 3, RIGHT_DEAD_NAME = 4 };
#define TYPE_OF(right) (1u << (16 + (right)))

#define MACH_SEND_MSG 0x1
#define MACH_RCV_LARGE 0x4
#define MACH_RCV_LARGE_IDENTITY 0x8
#define MACH_SEND_TIMEOUT 0x10

#define MACH_MSG_VM_SPACE 0x1000
#define MACH_SEND_INVALID_DEST 0x10000003
#define MACH_SEND_TIMED_OUT 0x10000004
#define MACH_SEND_MSG_TOO_SMALL 0x10000008
#define MACH_SEND_INVALID_REPLY 0x10000009
#define MACH_SEND_INVALID_RIGHT 0x1000000a
#define MACH_SEND_INVALID_MEMORY 0x1000000c
#define MACH_SEND_NO_BUFFER 0x1000000d
#define MACH_SEND_TOO_LARGE 0x1000000e
#define MACH_SEND_INVALID_TYPE 0x1000000f
#define MACH_RCV_INVALID_NAME 0x10004002
#define MACH_RCV_TOO_LARGE 0x10004004
#define MACH_RCV_PORT_DIED 0x10004009

#define NOTIFY_PORT_DESTROYED 69
#define NOTIFY_NO_SENDERS 70
#define NOTIFY_SEND_ONCE 71
#define NOTIFY_DEAD_NAME 72

#define BITS_COMPLEX 0x80000000u

struct mach_header {
    uint32_t bits, size, remote, local, voucher;
    int32_t id;
};
struct port_descriptor { uint32_t name, pad1; uint16_t pad2; uint8_t disposition, type; };
struct ool_descriptor {
    uint64_t address;
    uint8_t deallocate, copy, disposition, type; /* disposition: arrays of ports only */
    uint32_t size;                               /* bytes, or ports in an array */
} __attribute__((packed, aligned(4)));
struct guarded_descriptor {
    uint64_t context;
    uint16_t flags;
    uint8_t disposition, type;
    uint32_t name;
} __attribute__((packed, aligned(4)));
_Static_assert(sizeof(struct port_descriptor) == 12, "port descriptor");
_Static_assert(sizeof(struct ool_descriptor) == 16, "out-of-line descriptor");
_Static_assert(sizeof(struct guarded_descriptor) == 16, "guarded port descriptor");
enum { DESC_PORT = 0, DESC_OOL = 1, DESC_OOL_PORTS = 2, DESC_OOL_VOLATILE = 3, DESC_GUARDED = 4 };

struct port {
    uint32_t name;
    int refs;                 /* the table's, plus one per thread using it */
    int kind;                 /* PORT_QUEUE and friends */
    bool receive;             /* we hold the receive right */
    bool dead;                /* a dead name */
    bool once;                /* a send-once right */
    uint32_t sends;           /* user references to the send right or dead name */
    int rfd, sfd;             /* queue ends; for a set, its epoll and what wakes it when it goes */
    int idle, hold;           /* the senders' pipe: read by the receiver; written by who has send rights */
    uint32_t mscount;         /* send rights made since the receive right came here */
    uint64_t id;
    struct dx_kobject object; /* kinds that are not queues */
    uint64_t context;
    uint32_t qlimit, seqno;
    pthread_mutex_t receiving;
};

/* Port descriptors stay clear of the low numbers, which programs assume are
 * theirs (dup2 targets, inherited descriptors, select). */
#define FD_FLOOR 1024

struct wire_right { /* one per port named in the message */
    uint32_t type;  /* MOVE_RECEIVE, MOVE_SEND, MOVE_SEND_ONCE; 0 for a null port */
    int32_t kind;
    uint32_t fds;
    uint32_t dead;
    uint64_t id, a, b, c;
};
struct wire {
    uint32_t body;   /* msgh_size */
    uint32_t ool;    /* bytes of out-of-line data after it */
    uint32_t rights; /* the first two are the reply port and the voucher's slot */
    uint32_t in_file;
    uint32_t via;    /* right the message was sent through: 17 or 18 */
    int32_t pid;
    uint32_t uid, gid;
};

struct outgoing {
    struct wire_right *rights;
    int *fds;
    unsigned nrights, nfds, cap;
};

/* A mach_port_* call for another process to carry out, and its answer. */
enum task_op {
    CALL_ALLOCATE, CALL_CONSTRUCT, CALL_MOD_REFS, CALL_DEALLOCATE, CALL_DESTROY, CALL_DESTRUCT, CALL_INSERT_RIGHT, CALL_EXTRACT_RIGHT,
    CALL_TYPE, CALL_GET_REFS, CALL_INSERT_MEMBER, CALL_EXTRACT_MEMBER, CALL_MOVE_MEMBER, CALL_GET_ATTRIBUTES, CALL_SET_ATTRIBUTES,
    CALL_SET_CONTEXT, CALL_GET_CONTEXT,
};
struct task_call {
    uint32_t op, name, arg, count;
    int32_t delta, result;
    uint64_t wide;
    uint32_t info[16];
    struct wire_right right;
};

/* mach_ipc.c */
/* Carries out a call from another task here. The right in it is taken, its
 * descriptors with it (-1 is left in their place); one asked for is put in o. */
void dx_mach_serve_call(struct task_call *call, int *fds, struct outgoing *o);
extern pthread_mutex_t dx_mach_table_lock;
bool dx_mach_in_table(uint32_t name);
struct port *dx_mach_find(uint32_t name);
struct port *dx_mach_find_id(uint64_t id);
struct port *dx_mach_add_port(int kind);
struct port *dx_mach_hold(struct port *p);
void dx_mach_drop(struct port *p);
void dx_mach_drop_unlocked(struct port *p);
void dx_mach_remove_name(struct port *p);
int dx_mach_high_fd(int fd);
bool dx_mach_peer_gone(int sfd);
void dx_mach_check_dead(struct port *p);
/* table_lock held, all three. A descriptor to hold for a new send right (or -1),
 * a send right for this task, and what follows when its last one went. */
enum { RIGHT_FDS = 3 }; /* the most one right travels with */
int dx_mach_new_sender(struct port *p);
void dx_mach_make_send(struct port *p);
void dx_mach_sends_changed(struct port *p);
bool dx_mach_has_senders(const struct port *p);
int d_mach_port_allocate(uint32_t task, uint32_t right, uint32_t *name);
uint32_t d_mach_reply_port(void);
int dx_mach_notify_through(int sfd, int32_t id, uint32_t value);
int dx_mach_mod_refs(uint32_t name, uint32_t right, int delta);
int d_mach_port_deallocate(uint32_t task, uint32_t name);

/* mach_remote.c */
/* The descriptor this task's port carries, or -1. table_lock held. */
int dx_mach_task_service(void);
/* Has the task answer; a right in the call goes with it (o, or NULL), and one
 * in the answer comes with call->right.fds descriptors. */
int dx_mach_ask_task(uint32_t task, struct task_call *call, struct outgoing *o, int fds[RIGHT_FDS]);

/* mach_msg.c */
int dx_mach_out_right(struct outgoing *o, uint32_t name, uint32_t disposition);
void dx_mach_out_free(struct outgoing *o);
void dx_mach_consume(struct port *p, uint32_t disposition);
int dx_mach_transmit(int sfd, struct wire *w, struct outgoing *o, struct iovec *data, int ndata, size_t bytes, bool timed, uint32_t timeout);
void dx_mach_fill_sender(struct wire *w);
uint32_t dx_mach_enter_right(const struct wire_right *w, int *fds);
struct port *dx_mach_hold_receiver(uint32_t name);
struct port *dx_mach_ready_member(struct port *set, int wait);

#endif
