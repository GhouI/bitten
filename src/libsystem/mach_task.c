/* Tasks, threads, exception ports and clocks, as far as a program looks at
 * itself. Ports and messages are in mach_ipc.c, mappings in mach_vm.c.
 * Nothing in bitten raises Mach exceptions (faults arrive as signals), so
 * the handlers programs register are remembered and never called. */
#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/resource.h>
#include <sys/uio.h>
#include <time.h>
#include <unistd.h>

#include "dx.h"
#include "mach.h"

enum { MIG_BAD_ID = -303 };

struct msg_header {
    uint32_t bits, size, remote, local, voucher;
    int32_t id;
};

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;

/* ---- tasks and threads ------------------------------------------------------ */

/* The handler a program installs is remembered, so code that swaps
 * handlers and restores the old ones sees what it stored. */
enum { EXC_SLOTS = 14 };
static struct { uint32_t mask, port, behavior; int flavor; } exc_ports[EXC_SLOTS];
static unsigned exc_count;

static int get_exception_ports(uint32_t mask, uint32_t *masks, uint32_t *count, uint32_t *port,
                               uint32_t *behavior, int *flavor) {
    if (!count) return KERN_INVALID_ARGUMENT;
    uint32_t n = 0, cap = *count;
    pthread_mutex_lock(&lock);
    for (unsigned i = 0; i < exc_count && n < cap; i++) {
        if (!(exc_ports[i].mask & mask)) continue;
        masks[n] = exc_ports[i].mask & mask;
        port[n] = exc_ports[i].port;
        behavior[n] = exc_ports[i].behavior;
        flavor[n] = exc_ports[i].flavor;
        n++;
    }
    pthread_mutex_unlock(&lock);
    *count = n;
    return KERN_SUCCESS;
}
static int set_exception_ports(uint32_t mask, uint32_t port, uint32_t behavior, int flavor) {
    int rc = KERN_SUCCESS;
    pthread_mutex_lock(&lock);
    unsigned kept = 0;
    for (unsigned i = 0; i < exc_count; i++) {
        exc_ports[i].mask &= ~mask;
        if (exc_ports[i].mask) exc_ports[kept++] = exc_ports[i];
    }
    exc_count = kept;
    if (port && mask) {
        if (exc_count == EXC_SLOTS) rc = KERN_RESOURCE_SHORTAGE;
        else {
            exc_ports[exc_count].mask = mask;
            exc_ports[exc_count].port = port;
            exc_ports[exc_count].behavior = behavior;
            exc_ports[exc_count++].flavor = flavor;
        }
    }
    pthread_mutex_unlock(&lock);
    return rc;
}
static int d_task_get_exception_ports(uint32_t task, uint32_t mask, uint32_t *masks, uint32_t *count, uint32_t *port,
                                      uint32_t *behavior, int *flavor) {
    (void)task;
    return get_exception_ports(mask, masks, count, port, behavior, flavor);
}
DX_FN(task_get_exception_ports);
DX_EXPORT("_host_get_exception_ports", d_task_get_exception_ports);
/* The host's own take its privileged port, which only root is given. */
static int host_not_privileged(void) { return KERN_INVALID_ARGUMENT; }
DX_EXPORT("_host_set_exception_ports", host_not_privileged);
DX_EXPORT("_host_swap_exception_ports", host_not_privileged);
static int d_task_set_exception_ports(uint32_t task, uint32_t mask, uint32_t port, uint32_t behavior, int flavor) {
    (void)task;
    return set_exception_ports(mask, port, behavior, flavor);
}
DX_FN(task_set_exception_ports);
static int d_task_swap_exception_ports(uint32_t task, uint32_t mask, uint32_t port, uint32_t behavior, int flavor,
                                       uint32_t *masks, uint32_t *count, uint32_t *old, uint32_t *old_behavior,
                                       int *old_flavor) {
    (void)task;
    int rc = get_exception_ports(mask, masks, count, old, old_behavior, old_flavor);
    return rc ? rc : set_exception_ports(mask, port, behavior, flavor);
}
DX_FN(task_swap_exception_ports);
static int d_thread_get_exception_ports(uint32_t thread, uint32_t mask, uint32_t *masks, uint32_t *count,
                                        uint32_t *port, uint32_t *behavior, int *flavor) {
    (void)thread; (void)mask; (void)masks; (void)port; (void)behavior; (void)flavor;
    if (!count) return KERN_INVALID_ARGUMENT;
    *count = 0;
    return KERN_SUCCESS;
}
DX_FN(thread_get_exception_ports);
static int d_thread_set_exception_ports(uint32_t thread, uint32_t mask, uint32_t port, uint32_t behavior, int flavor) {
    (void)thread; (void)mask; (void)port; (void)behavior; (void)flavor;
    return KERN_SUCCESS;
}
DX_FN(thread_set_exception_ports);
static int d_thread_swap_exception_ports(uint32_t thread, uint32_t mask, uint32_t port, uint32_t behavior, int flavor,
                                         uint32_t *masks, uint32_t *count, uint32_t *old, uint32_t *old_behavior,
                                         int *old_flavor) {
    int rc = d_thread_get_exception_ports(thread, mask, masks, count, old, old_behavior, old_flavor);
    return rc ? rc : d_thread_set_exception_ports(thread, mask, port, behavior, flavor);
}
DX_FN(thread_swap_exception_ports);
/* There are no vouchers to put in a message. */
static bool d_voucher_mach_msg_set(void *header) { (void)header; return false; }
DX_FN(voucher_mach_msg_set);
/* The MIG servers answer FALSE for a message they do not know, and set the
 * reply's error; no exception message is ever produced here. */
static int d_exc_server(const struct msg_header *in, struct msg_header *out) {
    struct { struct msg_header h; uint64_t ndr; int32_t code; } r = {0};
    r.h.bits = in->bits & 0xff;
    r.h.size = 36;
    r.h.remote = in->remote;
    r.h.id = in->id + 100;
    r.code = MIG_BAD_ID;
    memcpy(out, &r, 36);
    return 0;
}
DX_FN(exc_server);
DX_EXPORT("_mach_exc_server", d_exc_server);
static int d_exception_raise(uint32_t port, uint32_t thread, uint32_t task, int exception, int *code, uint32_t count) {
    (void)port; (void)thread; (void)task; (void)exception; (void)code; (void)count;
    return KERN_FAILURE;
}
DX_FN(exception_raise);

enum { TASK_KERNEL_PORT = 1, TASK_BOOTSTRAP_PORT = 4, SPECIAL_PORTS = 16 };
static uint32_t special_ports[SPECIAL_PORTS] = {[TASK_KERNEL_PORT] = TASK_SELF, [TASK_BOOTSTRAP_PORT] = BOOTSTRAP_NAME};
static int d_task_get_special_port(uint32_t task, int which, uint32_t *port) {
    (void)task;
    if (!port || which < 0 || which >= SPECIAL_PORTS) return KERN_INVALID_ARGUMENT;
    *port = __atomic_load_n(&special_ports[which], __ATOMIC_ACQUIRE);
    return *port ? KERN_SUCCESS : KERN_FAILURE;
}
DX_FN(task_get_special_port);
static int d_task_set_special_port(uint32_t task, int which, uint32_t port) {
    if (task != TASK_SELF || which < 0 || which >= SPECIAL_PORTS) return KERN_INVALID_ARGUMENT;
    if (which == TASK_KERNEL_PORT) return KERN_NO_ACCESS;
    __atomic_store_n(&special_ports[which], port, __ATOMIC_RELEASE);
    return KERN_SUCCESS;
}
DX_FN(task_set_special_port);

/* A task that stopped itself could not start itself again. */
static int task_unsupported(uint32_t task) { (void)task; return KERN_NOT_SUPPORTED; }
DX_EXPORT("_task_suspend", task_unsupported);
DX_EXPORT("_task_resume", task_unsupported);

/* The kernel hands lists back in memory the caller frees with vm_deallocate. */
static int d_task_threads(uint32_t task, uint32_t **threads, uint32_t *count) {
    if (task != TASK_SELF || !threads || !count) return KERN_INVALID_ARGUMENT;
    DIR *d = opendir("/proc/self/task");
    if (!d) return KERN_FAILURE;
    uint32_t n = 0, cap = 0, *list = NULL;
    for (struct dirent *e; (e = readdir(d));) {
        if (e->d_name[0] == '.') continue;
        if (n == cap) {
            uint32_t *bigger = realloc(list, (cap = cap ? cap * 2 : 64) * sizeof *list);
            if (!bigger) { free(list); closedir(d); return KERN_RESOURCE_SHORTAGE; }
            list = bigger;
        }
        list[n++] = (uint32_t)atoi(e->d_name);
    }
    closedir(d);
    size_t bytes = n * sizeof *list;
    void *out = mmap(NULL, bytes ? bytes : 1, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (out == MAP_FAILED) { free(list); return KERN_RESOURCE_SHORTAGE; }
    if (n) memcpy(out, list, bytes);
    free(list);
    *threads = out;
    *count = n;
    return KERN_SUCCESS;
}
DX_FN(task_threads);

struct mach_time_value { int32_t seconds, microseconds; };
static struct mach_time_value time_value(struct timeval t) {
    return (struct mach_time_value){(int32_t)t.tv_sec, (int32_t)t.tv_usec};
}
/* What debuggers and crash reporters read about the loaded images: dyld's
 * own list. dyld is not here, so its header describes nothing but its name. */
struct dyld_header {
    uint32_t magic, cpu, subtype, filetype, commands, commands_size, flags, reserved;
    struct { uint32_t cmd, size; char name[16]; uint64_t address, length, offset, file_length; uint32_t most, initial, sections, flags; } text;
    struct { uint32_t cmd, size; uint8_t uuid[16]; } uuid;
};
static const struct dyld_header dyld_header = {
    0xfeedfacf, 0x01000007, 3, 7 /* dylinker */, 2, sizeof dyld_header.text + sizeof dyld_header.uuid, 0, 0,
    {0x19, sizeof dyld_header.text, "__TEXT", 0, 4096, 0, 4096, 5, 5, 0, 0},
    {0x1b, sizeof dyld_header.uuid, "bitten dyld\0\0\0\0"},
};
struct dyld_image { const void *header; const char *path; uintptr_t modified; };
static void images_changed(int mode, uint32_t count, const struct dyld_image *images) { (void)mode; (void)count; (void)images; }
static struct {
    uint32_t version, count;
    const struct dyld_image *images;
    void (*changed)(int, uint32_t, const struct dyld_image *);
    bool detached, initialized;
    const void *dyld, *jit;
    const char *dyld_version, *error;
    uintptr_t termination, symbols, order, uuid_count;
    const void *uuids, *self;
    uintptr_t initial, error_kind;
    const char *error_client, *error_target, *error_symbol;
    uintptr_t cache_slide;
    uint8_t cache_uuid[16];
} image_infos = {.version = 13, .changed = images_changed, .initialized = true, .dyld = &dyld_header, .dyld_version = "1.0", .self = &image_infos};
static void list_images(void) {
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    pthread_mutex_lock(&lock);
    uint32_t n = dx_image_count();
    if (n != image_infos.count) {
        struct dyld_image *images = calloc(n, sizeof *images); /* the old list may still be read */
        for (uint32_t i = 0; images && i < n; i++) images[i] = (struct dyld_image){dx_image_header(i), dx_image_name(i), 0};
        if (images) {
            image_infos.images = images;
            image_infos.count = n;
            if (!image_infos.initial) image_infos.initial = n;
        }
    }
    pthread_mutex_unlock(&lock);
}
static int d_task_info(uint32_t task, int flavor, void *out, uint32_t *count) {
    if (task != TASK_SELF || !out || !count) return KERN_INVALID_ARGUMENT;
    unsigned long pages = 0, resident = 0;
    FILE *f = fopen("/proc/self/statm", "re");
    if (f) {
        if (fscanf(f, "%lu %lu", &pages, &resident) != 2) pages = resident = 0;
        fclose(f);
    }
    uint64_t virt = (uint64_t)pages * 4096, res = (uint64_t)resident * 4096;
    struct rusage ru;
    getrusage(RUSAGE_SELF, &ru);
    uint64_t peak = (uint64_t)ru.ru_maxrss * 1024;
    struct mach_time_value user = time_value(ru.ru_utime), sys = time_value(ru.ru_stime);
    enum { POLICY_TIMESHARE = 1 };
    struct __attribute__((packed)) { int32_t suspend; uint32_t virt, res; struct mach_time_value u, s; int32_t policy; }
        basic32 = {0, (uint32_t)virt, (uint32_t)res, user, sys, POLICY_TIMESHARE};
    struct __attribute__((packed)) { int32_t suspend; uint64_t virt, res; struct mach_time_value u, s; int32_t policy; }
        basic64 = {0, virt, res, user, sys, POLICY_TIMESHARE};
    struct { uint64_t virt, res, peak; struct mach_time_value u, s; int32_t policy, suspend; }
        basic = {virt, res, peak, user, sys, POLICY_TIMESHARE, 0};
    struct { struct mach_time_value u, s; } times = {user, sys};
    /* task_vm_info up to phys_footprint, the count its first revision had. */
    struct {
        uint64_t virt; int32_t regions, page_size; uint64_t res, peak, device, device_peak, internal,
        internal_peak, external, external_peak, reusable, reusable_peak, purgeable_pmap, purgeable_resident,
        purgeable_virtual, compressed, compressed_peak, compressed_lifetime, footprint;
    } vm = {.virt = virt, .page_size = 4096, .res = res, .peak = peak, .internal = res, .internal_peak = peak,
            .footprint = res};
    struct __attribute__((packed)) { uint64_t address, size; int32_t format; } dyld = {(uintptr_t)&image_infos, sizeof image_infos, 1 /* 64-bit */};
    const void *from;
    size_t size;
    switch (flavor) {
    case 3: from = &times; size = sizeof times; break;       /* TASK_THREAD_TIMES_INFO */
    case 4: from = &basic32; size = sizeof basic32; break;   /* TASK_BASIC_INFO_32 */
    case 5: from = &basic64; size = sizeof basic64; break;   /* TASK_BASIC_INFO_64 */
    case 17: list_images(); from = &dyld; size = sizeof dyld; break; /* TASK_DYLD_INFO */
    case 20: from = &basic; size = sizeof basic; break;      /* MACH_TASK_BASIC_INFO */
    case 22: from = &vm; size = sizeof vm; break;            /* TASK_VM_INFO */
    default: return KERN_INVALID_ARGUMENT;
    }
    size_t room = (size_t)*count * 4;
    if (flavor == 22) { if (size > room) size = room; }
    else if (room < size) return KERN_INVALID_ARGUMENT;
    memcpy(out, from, size);
    *count = (uint32_t)(size / 4);
    return KERN_SUCCESS;
}
DX_FN(task_info);

/* Clock services: 0 counts since boot, 1 is the calendar. */
enum { CLOCK_PORT = 0x20000001 };
static int d_host_get_clock_service(uint32_t host, int id, uint32_t *clock) {
    (void)host;
    if (!clock || (id != 0 && id != 1)) return KERN_INVALID_ARGUMENT;
    *clock = CLOCK_PORT + (uint32_t)id;
    return KERN_SUCCESS;
}
DX_FN(host_get_clock_service);
struct mach_timespec { uint32_t sec; int32_t nsec; };
static int d_clock_get_time(uint32_t clock, struct mach_timespec *t) {
    if (!t || (clock != CLOCK_PORT && clock != CLOCK_PORT + 1)) return KERN_INVALID_ARGUMENT;
    struct timespec ts;
    clock_gettime(clock == CLOCK_PORT ? CLOCK_MONOTONIC : CLOCK_REALTIME, &ts);
    t->sec = (uint32_t)ts.tv_sec;
    t->nsec = (int32_t)ts.tv_nsec;
    return KERN_SUCCESS;
}
DX_FN(clock_get_time);

/* A message to the port when the time comes. The alarms wait in a list, in
 * order, for one thread that sleeps until the first. */
struct alarm_message { /* clock_alarm_reply */
    struct msg_header h;
    uint64_t ndr;
    int32_t code, type;
    struct mach_timespec time;
};
struct alarm {
    struct alarm *next;
    struct timespec at; /* CLOCK_MONOTONIC */
    uint32_t port;
    int type;
};
static struct alarm *alarms;
static pthread_mutex_t alarm_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t alarm_change;
static bool before(const struct timespec *a, const struct timespec *b) {
    return a->tv_sec != b->tv_sec ? a->tv_sec < b->tv_sec : a->tv_nsec < b->tv_nsec;
}
static void *alarm_thread(void *unused) {
    pthread_mutex_lock(&alarm_lock);
    for (;;) {
        struct timespec now;
        clock_gettime(CLOCK_MONOTONIC, &now);
        struct alarm *a = alarms;
        if (!a) pthread_cond_wait(&alarm_change, &alarm_lock);
        else if (before(&now, &a->at)) pthread_cond_timedwait(&alarm_change, &alarm_lock, &(struct timespec){a->at.tv_sec, a->at.tv_nsec});
        else {
            alarms = a->next;
            pthread_mutex_unlock(&alarm_lock);
            enum { MOVE_SEND_ONCE = 18, ALARM_REPLY = 3125107, SEND = 1, SEND_TIMEOUT = 0x10 };
            struct alarm_message m = {.h = {.bits = MOVE_SEND_ONCE, .size = sizeof m, .remote = a->port, .id = ALARM_REPLY},
                                      .ndr = 0x100000000, .type = a->type, .time = {(uint32_t)now.tv_sec, (int32_t)now.tv_nsec}};
            dx_mach_msg(&m, SEND | SEND_TIMEOUT, sizeof m, 0, 0, 0, 0);
            free(a);
            pthread_mutex_lock(&alarm_lock);
        }
    }
    return unused;
}
static void alarm_start(void) {
    pthread_condattr_t monotonic;
    pthread_condattr_init(&monotonic);
    pthread_condattr_setclock(&monotonic, CLOCK_MONOTONIC);
    pthread_cond_init(&alarm_change, &monotonic);
    pthread_t thread;
    if (!pthread_create(&thread, NULL, alarm_thread, NULL)) pthread_detach(thread);
}
static int d_clock_alarm(uint32_t clock, int type, struct mach_timespec time, uint32_t port) {
    enum { TIME_ABSOLUTE = 0, TIME_RELATIVE = 1, SECOND = 1000000000 };
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    if ((clock != CLOCK_PORT && clock != CLOCK_PORT + 1) || (type != TIME_ABSOLUTE && type != TIME_RELATIVE)) return KERN_INVALID_ARGUMENT;
    if (time.nsec < 0 || time.nsec >= SECOND) return KERN_INVALID_VALUE;
    uint32_t reply, sent;
    int error = dx_mach_extract_right(port, 21 /* MAKE_SEND_ONCE */, &reply, &sent);
    if (error) return error;
    struct alarm *a = malloc(sizeof *a);
    if (!a) return KERN_RESOURCE_SHORTAGE;
    struct timespec now, own;
    clock_gettime(CLOCK_MONOTONIC, &now);
    clock_gettime(clock == CLOCK_PORT ? CLOCK_MONOTONIC : CLOCK_REALTIME, &own);
    int64_t delay = (int64_t)time.sec * SECOND + time.nsec;
    if (type == TIME_ABSOLUTE) delay -= own.tv_sec * (int64_t)SECOND + own.tv_nsec;
    if (delay < 0) delay = 0;
    int64_t at = now.tv_sec * (int64_t)SECOND + now.tv_nsec + delay;
    *a = (struct alarm){.at = {at / SECOND, at % SECOND}, .port = reply, .type = type};
    pthread_once(&once, alarm_start);
    pthread_mutex_lock(&alarm_lock);
    struct alarm **place = &alarms;
    while (*place && !before(&a->at, &(*place)->at)) place = &(*place)->next;
    a->next = *place;
    *place = a;
    pthread_cond_signal(&alarm_change);
    pthread_mutex_unlock(&alarm_lock);
    return KERN_SUCCESS;
}
DX_FN(clock_alarm);
