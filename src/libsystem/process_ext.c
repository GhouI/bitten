/* What a sandboxed, code-signed, multi-process program asks the system about
 * itself and its threads: the sandbox library, code-signing status, guarded
 * descriptors, thread information and scheduling policy, audit tokens. */
#define _GNU_SOURCE
#include <errno.h>
#include <grp.h>
#include <netinet/in.h>
#include <pthread.h>
#include <sched.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

#include "dx.h"
#include "mach.h"

/* ---- sandbox ----------------------------------------------------------------
 * Profiles are written for macOS paths and services, so none is enforced.
 * The calls succeed, and the process then reports itself as sandboxed, which
 * programs check after asking for it. The container is the boundary. */
static bool sandboxed;
static void *sandbox_object(void) { return calloc(1, 64); }
DX_EXPORT("_sandbox_create_params", sandbox_object);
static int d_sandbox_set_param(void *params, const char *key, const char *value) { return 0; }
DX_FN(sandbox_set_param);
static void d_sandbox_free_params(void *params) { free(params); }
DX_FN(sandbox_free_params);
static void *d_sandbox_compile_string(const char *text, void *params, char **error) {
    if (error) *error = NULL;
    return sandbox_object();
}
DX_FN(sandbox_compile_string);
static void d_sandbox_free_profile(void *profile) { free(profile); }
DX_FN(sandbox_free_profile);
static int d_sandbox_apply(void *profile) {
    sandboxed = true;
    return 0;
}
DX_FN(sandbox_apply);
static int d_sandbox_init(const char *profile, uint64_t flags, char **error) {
    if (error) *error = NULL;
    sandboxed = true;
    return 0;
}
DX_FN(sandbox_init);
static int d_sandbox_init_with_parameters(const char *profile, uint64_t flags, const char *const *params, char **error) {
    return d_sandbox_init(profile, flags, error);
}
DX_FN(sandbox_init_with_parameters);
static void d_sandbox_free_error(char *error) { free(error); }
DX_FN(sandbox_free_error);
/* With no operation: is the process sandboxed? With one: is it denied? */
static int d_sandbox_check(pid_t pid, const char *operation, int filter, ...) {
    return !operation && pid == getpid() && sandboxed;
}
DX_FN(sandbox_check);
static const char *const d_sandbox_read = "com.apple.app-sandbox.read";
static const char *const d_sandbox_read_write = "com.apple.app-sandbox.read-write";
DX_EXPORT("_APP_SANDBOX_READ", &d_sandbox_read);
DX_EXPORT("_APP_SANDBOX_READ_WRITE", &d_sandbox_read_write);
static char *d_sandbox_extension_issue_file(const char *kind, const char *path, uint32_t flags) { return strdup(path); }
DX_FN(sandbox_extension_issue_file);
static int64_t d_sandbox_extension_consume(const char *token) { return 1; }
DX_FN(sandbox_extension_consume);
static int d_sandbox_extension_release(int64_t extension) { return 0; }
DX_FN(sandbox_extension_release);

/* ---- integrity protection and code signing ------------------------------------- */

static int d_csr_get_active_config(uint32_t *config) {
    *config = 0;
    return 0;
}
DX_FN(csr_get_active_config);
static int d_csr_check(uint32_t mask) {
    dx_set_errno(1); /* EPERM: protection is on */
    return -1;
}
DX_FN(csr_check);
/* Status 0: running, with no valid signature to vouch for it. */
static int d_csops(pid_t pid, unsigned op, void *data, size_t size) {
    if (op == 0 && data && size >= sizeof(uint32_t)) {
        *(uint32_t *)data = 0;
        return 0;
    }
    dx_set_errno(22);
    return -1;
}
DX_FN(csops);
static int d_mac_syscall(const char *policy, int call, void *arg) {
    dx_set_errno(78); /* ENOSYS */
    return -1;
}
DX_EXPORT("___mac_syscall", d_mac_syscall);
static int d_posix_spawnattr_set_csm_np(void *attributes, uint32_t flags) { return 0; }
DX_FN(posix_spawnattr_set_csm_np);

/* ---- descriptors --------------------------------------------------------------- */

static int guarded_close(int fd, const uint64_t *guard) {
    int (*close_fd)(int) = dx_registry_lookup("_close");
    return close_fd(fd);
}
DX_EXPORT("_guarded_close_np", guarded_close);
/* Guards catch a program's own mistakes; none is enforced. */
static int d_change_fdguard_np(int fd, const uint64_t *old, unsigned old_flags, const uint64_t *new, unsigned new_flags,
                               int *fd_flags) {
    if (fd_flags) *fd_flags = 0;
    return 0;
}
DX_FN(change_fdguard_np);
static int d_setiopolicy_np(int type, int scope, int policy) { return 0; }
DX_FN(setiopolicy_np);
static int d_getiopolicy_np(int type, int scope) { return 0; }
DX_FN(getiopolicy_np);
static int d_initgroups(const char *user, int group) { return DX_RET(initgroups(user, (gid_t)group)); }
DX_FN(initgroups);

/* msghdr_x: a msghdr and the number of bytes it moved */
struct message_x {
    uint8_t header[48];
    size_t length;
};
static ssize_t each_message(const char *call, int fd, struct message_x *m, unsigned count, int flags) {
    ssize_t (*one)(int, void *, int) = dx_registry_lookup(call);
    unsigned done = 0;
    for (; done < count; done++) {
        ssize_t n = one(fd, m[done].header, done ? flags | 0x80 /* MSG_DONTWAIT */ : flags);
        if (n < 0) return done ? (ssize_t)done : -1;
        m[done].length = (size_t)n;
    }
    return (ssize_t)done;
}
static ssize_t d_sendmsg_x(int fd, struct message_x *m, unsigned count, int flags) {
    return each_message("_sendmsg", fd, m, count, flags);
}
DX_FN(sendmsg_x);
static ssize_t d_recvmsg_x(int fd, struct message_x *m, unsigned count, int flags) {
    return each_message("_recvmsg", fd, m, count, flags);
}
DX_FN(recvmsg_x);
DX_EXPORT("_in6addr_any", &in6addr_any);
DX_EXPORT("_in6addr_loopback", &in6addr_loopback);

/* ---- threads ------------------------------------------------------------------- */

static int override_token;
static void *d_pthread_override_qos_class_start_np(void *thread, unsigned qos, int priority) { return &override_token; }
DX_FN(pthread_override_qos_class_start_np);
static int d_pthread_override_qos_class_end_np(void *override) { return 0; }
DX_FN(pthread_override_qos_class_end_np);

/* Policies are advice about scheduling, which stays with Linux. */
static int policy_set(uint32_t port, int flavor, const int *info, uint32_t count) { return KERN_SUCCESS; }
DX_EXPORT("_thread_policy_set", policy_set);
DX_EXPORT("_task_policy_set", policy_set);
static int policy_get(uint32_t port, int flavor, int *info, uint32_t *count, int *get_default) {
    if (info && count) memset(info, 0, *count * sizeof *info);
    if (get_default) *get_default = 1;
    return KERN_SUCCESS;
}
DX_EXPORT("_thread_policy_get", policy_get);
DX_EXPORT("_task_policy_get", policy_get);
static int d_thread_switch(uint32_t thread, int option, uint32_t ms) {
    if (option == 2 && ms) usleep(ms * 1000); /* SWITCH_OPTION_WAIT */
    else sched_yield();
    return KERN_SUCCESS;
}
DX_FN(thread_switch);
static uint32_t d_task_self_trap(void) { return TASK_SELF; }
DX_FN(task_self_trap);
static int d_task_create_identity_token(uint32_t task, uint32_t *token) {
    *token = task;
    return KERN_SUCCESS;
}
DX_FN(task_create_identity_token);

struct thread_times {
    uint64_t user, system; /* microseconds */
    int state;             /* the letter in /proc */
    char name[64];
};
static bool read_thread(uint32_t tid, struct thread_times *t) {
    char path[64], line[512];
    snprintf(path, sizeof path, "/proc/self/task/%u/stat", tid);
    FILE *f = fopen(path, "re");
    if (!f) return false;
    bool ok = fgets(line, sizeof line, f) != NULL;
    fclose(f);
    char *open = ok ? strchr(line, '(') : NULL, *shut = ok ? strrchr(line, ')') : NULL;
    unsigned long user, system;
    char state;
    if (!open || !shut || sscanf(shut + 2, "%c %*d %*d %*d %*d %*d %*u %*u %*u %*u %*u %lu %lu", &state, &user, &system) != 3)
        return false;
    uint64_t tick = 1000000 / (uint64_t)sysconf(_SC_CLK_TCK);
    *t = (struct thread_times){user * tick, system * tick, state, ""};
    snprintf(t->name, sizeof t->name, "%.*s", (int)(shut - open - 1), open + 1);
    return true;
}
static int d_thread_info(uint32_t thread, int flavor, void *out, uint32_t *count) {
    enum { RUNNING = 1, WAITING = 3, TIMESHARE = 1 };
    struct thread_times t;
    if (!read_thread(thread, &t)) return KERN_INVALID_ARGUMENT;
    int state = t.state == 'R' ? RUNNING : WAITING;
    struct { int32_t user[2], system[2], cpu, policy, state, flags, suspended, slept; } basic = {
        {(int32_t)(t.user / 1000000), (int32_t)(t.user % 1000000)},
        {(int32_t)(t.system / 1000000), (int32_t)(t.system % 1000000)}, 0, TIMESHARE, state, 0, 0, 0};
    struct { uint64_t id, handle, queue; } identifier = {thread, 0, 0};
    struct { uint64_t user, system; int32_t cpu, policy, state, flags, slept, current, base, max; char name[64]; } extended = {
        t.user * 1000, t.system * 1000, 0, TIMESHARE, state, 0, 0, 31, 31, 63, ""};
    memcpy(extended.name, t.name, sizeof t.name);
    const void *from;
    size_t size;
    switch (flavor) {
    case 3: from = &basic; size = sizeof basic; break;           /* THREAD_BASIC_INFO */
    case 4: from = &identifier; size = sizeof identifier; break; /* THREAD_IDENTIFIER_INFO */
    case 5: from = &extended; size = sizeof extended; break;     /* THREAD_EXTENDED_INFO */
    default: return KERN_INVALID_ARGUMENT;
    }
    if (*count * sizeof(int32_t) < size) return KERN_INVALID_ARGUMENT;
    memcpy(out, from, size);
    *count = (uint32_t)(size / sizeof(int32_t));
    return KERN_SUCCESS;
}
DX_FN(thread_info);
/* One frame up the chain that %rbp starts; no pointer authentication here. */
static uintptr_t d_pthread_stack_frame_decode_np(uintptr_t frame, uintptr_t *return_address) {
    if (return_address) *return_address = ((uintptr_t *)frame)[1];
    return *(uintptr_t *)frame;
}
DX_FN(pthread_stack_frame_decode_np);

/* ---- audit tokens ---------------------------------------------------------------- */

struct audit_token { uint32_t val[8]; };
static uint32_t d_audit_token_to_auid(struct audit_token t) { return t.val[0]; }
DX_FN(audit_token_to_auid);
static uint32_t d_audit_token_to_euid(struct audit_token t) { return t.val[1]; }
DX_FN(audit_token_to_euid);
static uint32_t d_audit_token_to_egid(struct audit_token t) { return t.val[2]; }
DX_FN(audit_token_to_egid);
static uint32_t d_audit_token_to_ruid(struct audit_token t) { return t.val[3]; }
DX_FN(audit_token_to_ruid);
static uint32_t d_audit_token_to_rgid(struct audit_token t) { return t.val[4]; }
DX_FN(audit_token_to_rgid);
static int d_audit_token_to_pid(struct audit_token t) { return (int)t.val[5]; }
DX_FN(audit_token_to_pid);
static uint32_t d_audit_token_to_asid(struct audit_token t) { return t.val[6]; }
DX_FN(audit_token_to_asid);
static int d_audit_token_to_pidversion(struct audit_token t) { return (int)t.val[7]; }
DX_FN(audit_token_to_pidversion);

/* ---- compiler support ------------------------------------------------------------- */

/* Atomics too large for the CPU's own instructions, under one lock. */
static pthread_mutex_t atomic_lock = PTHREAD_MUTEX_INITIALIZER;
static void locked_copy(void *to, const void *from, size_t size) {
    pthread_mutex_lock(&atomic_lock);
    memcpy(to, from, size);
    pthread_mutex_unlock(&atomic_lock);
}
static void big_atomic_load(size_t size, const void *from, void *to, int order) { locked_copy(to, from, size); }
DX_EXPORT("___atomic_load", big_atomic_load);
static void big_atomic_store(size_t size, void *to, const void *from, int order) { locked_copy(to, from, size); }
DX_EXPORT("___atomic_store", big_atomic_store);
