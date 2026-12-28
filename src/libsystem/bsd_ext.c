/* BSD and Mach calls that language runtimes (the Java virtual machine, Chez
 * Scheme) make about the machine, its users and their own threads. */
#define _GNU_SOURCE
#include <ctype.h>
#include <dlfcn.h>
#include <errno.h>
#include <limits.h>
#include <netdb.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>
#include <utmpx.h>

#include "dx.h"

DX_PASS(getloadavg);

static int d_lockf(int fd, int command, off_t size) { return DX_RET(lockf(fd, command, size)); }
DX_FN(lockf);
DX_PASS(getpass); DX_PASS(hstrerror); DX_PASS(isascii);
static int d_sethostname(const char *name, int n) { return DX_RET(sethostname(name, (size_t)n)); }
DX_FN(sethostname);
static int d_getdomainname(char *name, int n) { return DX_RET(getdomainname(name, (size_t)n)); }
DX_FN(getdomainname);
/* Quotas are the volume's to keep, and none here has any. */
static int d_quotactl(const char *path, int command, int id, void *data) {
    (void)command; (void)id; (void)data;
    char buf[PATH_MAX];
    if (access(dx_path(path, buf, sizeof buf), F_OK)) return DX_RET(-1);
    dx_set_errno(45); /* ENOTSUP */
    return -1;
}
DX_FN(quotactl);
/* crypt is in a library of its own on Linux, which every system that can log
 * a user in has. */
static char *d_crypt(const char *key, const char *salt) {
    static char *(*host)(const char *, const char *);
    if (!host) {
        void *library = dlopen("libcrypt.so.1", RTLD_LAZY | RTLD_LOCAL);
        if (!library) library = dlopen("libcrypt.so.2", RTLD_LAZY | RTLD_LOCAL);
        if (library) host = (char *(*)(const char *, const char *))dlsym(library, "crypt");
        if (!host) { dx_set_errno(78); return NULL; } /* ENOSYS */
    }
    errno = 0;
    char *r = host(key, salt);
    if (!r || *r == '*') { dx_set_errno(dx_errno_to_darwin(errno ? errno : EINVAL)); return NULL; }
    return r;
}
DX_FN(crypt);
/* A mark in the instruction cache is all this makes on other processors; x86
 * keeps its caches in step. */
static void d_sys_icache_invalidate(void *start, size_t n) { __builtin___clear_cache((char *)start, (char *)start + n); }
DX_FN(sys_icache_invalidate);
static int d___math_errhandling(void) { return 2; } /* MATH_ERREXCEPT */
DX_FN(__math_errhandling);
static void *d___memccpy_chk(void *to, const void *from, int c, size_t n, size_t room) {
    if (n > room) dx_fatal("__memccpy_chk: buffer overflow detected");
    return memccpy(to, from, c, n);
}
DX_FN(__memccpy_chk);

static int d_getpeereid(int fd, uid_t *uid, gid_t *gid) {
    struct ucred peer;
    socklen_t size = sizeof peer;
    int r = getsockopt(fd, SOL_SOCKET, SO_PEERCRED, &peer, &size);
    if (r == 0) {
        *uid = peer.uid;
        *gid = peer.gid;
    }
    return DX_RET(r);
}
DX_FN(getpeereid);

/* ---- who is logged in, and since when the machine runs ------------------------- */

struct d_utmpx {
    char user[256], id[4], line[32];
    int32_t pid;
    int16_t type;
    struct timeval tv;
    char host[256];
    uint32_t pad[16];
};
enum { D_BOOT_TIME = 2, D_OLD_TIME = 3, D_NEW_TIME = 4 };
static int boot_time_sent;
static struct d_utmpx utx_entry;

static struct d_utmpx *utx_from_host(const struct utmpx *h) {
    struct d_utmpx *d = &utx_entry;
    memset(d, 0, sizeof *d);
    memcpy(d->user, h->ut_user, sizeof h->ut_user);
    memcpy(d->id, h->ut_id, sizeof d->id);
    memcpy(d->line, h->ut_line, sizeof d->line);
    memcpy(d->host, h->ut_host, sizeof d->host - 1);
    d->pid = h->ut_pid;
    d->type = h->ut_type == OLD_TIME ? D_OLD_TIME : h->ut_type == NEW_TIME ? D_NEW_TIME : h->ut_type;
    d->tv = (struct timeval){h->ut_tv.tv_sec, h->ut_tv.tv_usec};
    return d;
}
/* The boot time comes first, and from the kernel: containers have no utmp. */
static struct d_utmpx *boot_time(void) {
    long long since = 0;
    char line[256];
    FILE *f = fopen("/proc/stat", "re");
    while (f && fgets(line, sizeof line, f))
        if (sscanf(line, "btime %lld", &since) == 1) break;
    if (f) fclose(f);
    memset(&utx_entry, 0, sizeof utx_entry);
    utx_entry.type = D_BOOT_TIME;
    utx_entry.tv.tv_sec = since;
    return &utx_entry;
}
static void d_setutxent(void) {
    boot_time_sent = 0;
    setutxent();
}
static void d_endutxent(void) {
    boot_time_sent = 0;
    endutxent();
}
static struct d_utmpx *d_getutxent(void) {
    if (!boot_time_sent) {
        boot_time_sent = 1;
        return boot_time();
    }
    struct utmpx *h;
    do h = getutxent(); while (h && h->ut_type == BOOT_TIME);
    return h ? utx_from_host(h) : NULL;
}
DX_FN(setutxent);
DX_FN(endutxent);
DX_FN(getutxent);

/* ---- a thread's times ------------------------------------------------------------- */

#define D_THREAD_BASIC_INFO 3
#define D_THREAD_IDENTIFIER_INFO 4
#define D_THREAD_EXTENDED_INFO 5
enum { KERN_SUCCESS = 0, KERN_INVALID_ARGUMENT = 4 };
enum { TH_STATE_RUNNING = 1, TH_STATE_WAITING = 3 };
struct time_value { int32_t seconds, microseconds; };
struct thread_basic_info {
    struct time_value user, system;
    int32_t cpu_usage, policy, run_state, flags, suspend_count, sleep_time;
};
struct thread_identifier_info { uint64_t thread_id, thread_handle, dispatch_qaddr; };
struct thread_extended_info {
    uint64_t user_ns, system_ns;
    int32_t cpu_usage, policy, run_state, flags, sleep_time, curpri, priority, maxpriority;
    char name[64];
};

/* A thread's port is its Linux thread id (see pthread_mach_thread_np). */
static int d_thread_info(unsigned thread, int flavor, int32_t *info, uint32_t *count) {
    char path[64], text[512], name[64] = "";
    snprintf(path, sizeof path, "/proc/self/task/%u/stat", thread);
    FILE *f = fopen(path, "re");
    if (!f) return KERN_INVALID_ARGUMENT;
    size_t n = fread(text, 1, sizeof text - 1, f);
    fclose(f);
    text[n] = 0;
    char *open = strchr(text, '('), *after = strrchr(text, ')'), state = 0;
    unsigned long long user = 0, system = 0;
    if (!open || !after || sscanf(after + 1, " %c %*d %*d %*d %*d %*d %*u %*u %*u %*u %*u %llu %llu", &state,
                                  &user, &system) != 3) return KERN_INVALID_ARGUMENT;
    snprintf(name, sizeof name, "%.*s", (int)(after - open - 1), open + 1);
    unsigned long long tick = (unsigned long long)sysconf(_SC_CLK_TCK);
    int run = state == 'R' ? TH_STATE_RUNNING : TH_STATE_WAITING;
    union {
        struct thread_basic_info basic;
        struct thread_identifier_info identifier;
        struct thread_extended_info extended;
    } out;
    memset(&out, 0, sizeof out);
    size_t size;
    if (flavor == D_THREAD_BASIC_INFO) {
        out.basic.user = (struct time_value){(int32_t)(user / tick), (int32_t)(user % tick * 1000000 / tick)};
        out.basic.system = (struct time_value){(int32_t)(system / tick), (int32_t)(system % tick * 1000000 / tick)};
        out.basic.policy = 1;
        out.basic.run_state = run;
        size = sizeof out.basic;
    } else if (flavor == D_THREAD_IDENTIFIER_INFO) {
        out.identifier.thread_id = thread;
        size = sizeof out.identifier;
    } else if (flavor == D_THREAD_EXTENDED_INFO) {
        out.extended.user_ns = user * (1000000000 / tick);
        out.extended.system_ns = system * (1000000000 / tick);
        out.extended.policy = 1;
        out.extended.run_state = run;
        out.extended.curpri = out.extended.priority = 31;
        out.extended.maxpriority = 63;
        memcpy(out.extended.name, name, sizeof name);
        size = sizeof out.extended;
    } else {
        return KERN_INVALID_ARGUMENT;
    }
    if (*count < size / 4) return KERN_INVALID_ARGUMENT;
    memcpy(info, &out, size);
    *count = (uint32_t)(size / 4);
    return KERN_SUCCESS;
}
DX_FN(thread_info);
