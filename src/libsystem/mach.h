/* Mach port rights and messages between the files that implement them
 * (mach_ipc.c, mach_msg.c, mach_vm.c) and those that wait on ports (kqueue, dispatch). */
#ifndef BITTEN_MACH_H
#define BITTEN_MACH_H
#include <stdint.h>
#include <sys/types.h>

#define TASK_SELF 0x103u
#define HOST_SELF 0x203u
#define BOOTSTRAP_NAME 0x707u

enum {
    KERN_SUCCESS = 0, KERN_INVALID_ADDRESS = 1, KERN_PROTECTION_FAILURE = 2, KERN_NO_SPACE = 3,
    KERN_INVALID_ARGUMENT = 4, KERN_FAILURE = 5, KERN_RESOURCE_SHORTAGE = 6, KERN_NO_ACCESS = 8, KERN_NOT_IN_SET = 12,
    KERN_NAME_EXISTS = 13, KERN_INVALID_NAME = 15, KERN_INVALID_TASK = 16, KERN_INVALID_RIGHT = 17,
    KERN_INVALID_VALUE = 18, KERN_INVALID_CAPABILITY = 20, KERN_NOT_SUPPORTED = 46,
};

/* Rights to things that are not message queues travel as descriptions. */
enum port_kind { PORT_QUEUE = 0, PORT_SET, PORT_TASK, PORT_THREAD, PORT_HOST, PORT_MEMORY, PORT_FILE, PORT_SURFACE, PORT_NULL_OBJECT };

/* What a send right to a kernel object names: a descriptor and three words. */
struct dx_kobject {
    int kind;
    int fd; /* or -1 */
    uint64_t a, b, c;
};
/* A new send right naming `o` (which gives up its descriptor), or 0. */
uint32_t dx_mach_make_kobject(const struct dx_kobject *o);
/* Fills *o when `name` is a right of that kind. o->fd stays owned by the right. */
int dx_mach_get_kobject(uint32_t name, int kind, struct dx_kobject *o);

/* A descriptor readable when the port (or a member of the port set) has a
 * message; the caller closes it. -1 when `name` has no receive right. */
int dx_mach_poll_fd(uint32_t name);
/* A descriptor that reports a hangup when the send right's port dies. */
int dx_mach_death_fd(uint32_t name);
/* The port with a message waiting: `name`, a member of the set, or 0. */
uint32_t dx_mach_ready_port(uint32_t name);
/* mach_port_extract_right for this task. */
int dx_mach_extract_right(uint32_t name, uint32_t disposition, uint32_t *out, uint32_t *type);
/* The process behind a task port (this one for mach_task_self), or -1. */
pid_t dx_mach_task_pid(uint32_t task);

/* [address, address + size) is about to be unmapped. */
void dx_vm_forget(uint64_t address, uint64_t size);

#define MACH_RCV_MSG 0x2
#define MACH_RCV_TIMEOUT 0x100
#define MACH_RCV_TIMED_OUT 0x10004003
int dx_mach_msg(void *msg, int option, uint32_t send_size, uint32_t rcv_size, uint32_t rcv_name,
                uint32_t timeout, uint32_t notify);
#endif
