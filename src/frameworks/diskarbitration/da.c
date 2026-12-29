/* DiskArbitration: descriptions of the machine's disks, being told as they
 * come, go and change, and unmounting and ejecting as far as this process
 * may; where it may not, a dissenter says so, as macOS's daemon would. */
#include "disks.h"

#include <errno.h>
#include <fcntl.h>
#include <linux/cdrom.h>
#include <linux/netlink.h>
#include <poll.h>
#include <pthread.h>
#include <spawn.h>
#include <stdio.h>
#include <string.h>
#include <sys/eventfd.h>
#include <sys/ioctl.h>
#include <sys/mount.h>
#include <sys/socket.h>
#include <sys/wait.h>
#include <unistd.h>

#include "../corefoundation/cf.h"

enum {
    RETURN_ERROR = (int32_t)0xf8da0001, RETURN_BUSY = (int32_t)0xf8da0002, RETURN_NOT_FOUND = (int32_t)0xf8da0006,
    RETURN_NOT_MOUNTED = (int32_t)0xf8da0007, RETURN_NOT_PRIVILEGED = (int32_t)0xf8da0009, RETURN_UNSUPPORTED = (int32_t)0xf8da000c,
};

/* ---- keys ---- */

#define KEYS(X)                                                                                                        \
    X(VolumeKind) X(VolumeMountable) X(VolumeName) X(VolumeNetwork) X(VolumePath) X(VolumeUUID) X(MediaBlockSize)      \
    X(MediaBSDMajor) X(MediaBSDMinor) X(MediaBSDName) X(MediaEjectable) X(MediaEncrypted) X(MediaName)                 \
    X(MediaRemovable) X(MediaSize) X(MediaUUID) X(MediaWhole) X(MediaLeaf) X(MediaWritable) X(DeviceInternal)          \
    X(DeviceModel) X(DeviceProtocol) X(DeviceRevision) X(DeviceVendor)
#define X(name) static const struct cf_string *k##name; DX_EXPORT("_kDADiskDescription" #name "Key", &k##name);
KEYS(X)
#undef X
static const void *match_mountable, *match_whole, *watch_name, *watch_path;
DX_EXPORT("_kDADiskDescriptionMatchVolumeMountable", &match_mountable);
DX_EXPORT("_kDADiskDescriptionMatchMediaWhole", &match_whole);
DX_EXPORT("_kDADiskDescriptionWatchVolumeName", &watch_name);
DX_EXPORT("_kDADiskDescriptionWatchVolumePath", &watch_path);

static const void *one_true(const struct cf_string *key) {
    const void *k = key;
    return d_CFDictionaryCreate(NULL, &k, &d_kCFBooleanTrue, 1, &d_kCFTypeDictionaryKeyCallBacks, &d_kCFTypeDictionaryValueCallBacks);
}
/* After CoreFoundation's own constants, which these are made of. */
__attribute__((constructor(65000))) static void init_keys(void) {
#define X(name) k##name = d___CFStringMakeConstantString("DA" #name);
    KEYS(X)
#undef X
    const void *name = kVolumeName, *path = kVolumePath;
    match_mountable = one_true(kVolumeMountable);
    match_whole = one_true(kMediaWhole);
    watch_name = d_CFArrayCreate(NULL, &name, 1, &d_kCFTypeArrayCallBacks);
    watch_path = d_CFArrayCreate(NULL, &path, 1, &d_kCFTypeArrayCallBacks);
}

/* ---- disks ---- */

struct da_session;
/* A disk keeps the session it came from, whose queue or loop hears of it. */
struct da_disk { struct cf_object base; struct disk disk; struct da_session *session; };
struct da_dissenter { struct cf_object base; int32_t status; struct cf_string *reason; };

static bool same(const struct disk *a, const struct disk *b) {
    return !strcmp(a->device, b->device) && (a->device[0] || !strcmp(a->mount, b->mount));
}
static Boolean disk_equal(const void *a, const void *b) { return same(&((const struct da_disk *)a)->disk, &((const struct da_disk *)b)->disk); }
static CFHashCode disk_hash(const void *object) {
    const struct disk *d = &((const struct da_disk *)object)->disk;
    const char *id = d->device[0] ? d->device : d->mount;
    return cf_hash_bytes(id, strlen(id));
}
static void disk_destroy(void *object) {
    struct da_disk *d = object;
    if (d->session) d_CFRelease(d->session);
}
static const struct cf_ops disk_ops = {.destroy = disk_destroy, .equal = disk_equal, .hash = disk_hash};
static void dissenter_destroy(void *object) {
    struct da_dissenter *d = object;
    if (d->reason) d_CFRelease(d->reason);
}
static const struct cf_ops dissenter_ops = {.destroy = dissenter_destroy};
CF_TYPE_ID(DADisk, CF_DA_DISK);

static struct da_disk *disk_object(const void *allocator, const struct disk *disk, const void *session) {
    struct da_disk *d = cf_alloc(allocator, sizeof *d, CF_DA_DISK, &disk_ops);
    if (d) d->disk = *disk, d->session = (struct da_session *)d_CFRetain(session);
    return d;
}
static struct da_disk *d_DADiskCreateFromBSDName(const void *allocator, const void *session, const char *name) {
    struct disk found;
    return session && name && disks_find_device(name, &found) ? disk_object(allocator, &found, session) : NULL;
}
DX_FN(DADiskCreateFromBSDName);
static struct da_disk *d_DADiskCreateFromVolumePath(const void *allocator, const void *session, const void *url) {
    Boolean (*represent)(const void *, Boolean, uint8_t *, CFIndex) = dx_registry_lookup("_CFURLGetFileSystemRepresentation");
    char path[1024];
    struct disk found;
    if (!session || !url || !represent(url, 1, (uint8_t *)path, sizeof path) || !disks_find_path(path, &found)) return NULL;
    return disk_object(allocator, &found, session);
}
DX_FN(DADiskCreateFromVolumePath);
static const char *d_DADiskGetBSDName(const struct da_disk *d) { return d && d->disk.device[0] ? d->disk.device : NULL; }
DX_FN(DADiskGetBSDName);
static struct da_disk *d_DADiskCopyWholeDisk(const struct da_disk *d) {
    struct disk whole;
    return d && d->disk.device[0] && disks_find_device(d->disk.whole, &whole) ? disk_object(NULL, &whole, d->session) : NULL;
}
DX_FN(DADiskCopyWholeDisk);
/* IOKit's registry here has no media. */
static uint32_t d_DADiskCopyIOMedia(const struct da_disk *d) { return 0; }
DX_FN(DADiskCopyIOMedia);

static void put(struct cf_dict *d, const struct cf_string *key, const void *value) {
    if (!value) return;
    d_CFDictionarySetValue(d, key, value);
    d_CFRelease(value);
}
static void put_text(struct cf_dict *d, const struct cf_string *key, const char *text) {
    if (text[0]) put(d, key, d_CFStringCreateWithCString(NULL, text, CF_UTF8));
}
static void put_bool(struct cf_dict *d, const struct cf_string *key, bool value) {
    d_CFDictionarySetValue(d, key, value ? d_kCFBooleanTrue : d_kCFBooleanFalse);
}
static void put_number(struct cf_dict *d, const struct cf_string *key, int64_t value) { put(d, key, d_CFNumberCreate(NULL, 4, &value)); }
static void put_uuid(struct cf_dict *d, const struct cf_string *key, const char *text) {
    const void *(*parse)(const void *, const void *) = dx_registry_lookup("_CFUUIDCreateFromString");
    if (strlen(text) != 36) return; /* FAT and the like have shorter ones */
    struct cf_string *s = d_CFStringCreateWithCString(NULL, text, CF_UTF8);
    put(d, key, parse(NULL, s));
    d_CFRelease(s);
}
static struct cf_dict *description(const struct disk *d) {
    struct cf_dict *out = d_CFDictionaryCreateMutable(NULL, 0, &d_kCFTypeDictionaryKeyCallBacks, &d_kCFTypeDictionaryValueCallBacks);
    bool whole = !strcmp(d->device, d->whole);
    put_bool(out, kVolumeMountable, d->mount[0] || d->volume_uuid[0]);
    put_bool(out, kVolumeNetwork, d->network);
    put_text(out, kVolumeKind, d->kind);
    put_uuid(out, kVolumeUUID, d->volume_uuid);
    if (d->mount[0]) {
        const void *(*url)(const void *, const uint8_t *, CFIndex, Boolean) = dx_registry_lookup("_CFURLCreateFromFileSystemRepresentation");
        const char *name = strrchr(d->mount, '/') + 1;
        put(out, kVolumePath, url(NULL, (const uint8_t *)d->mount, (CFIndex)strlen(d->mount), 1));
        put_text(out, kVolumeName, d->label[0] ? d->label : name[0] ? name : d->device);
    } else put_text(out, kVolumeName, d->label);
    if (!d->device[0]) return out;
    put_text(out, kMediaBSDName, d->device);
    put_number(out, kMediaBSDMajor, d->major);
    put_number(out, kMediaBSDMinor, d->minor);
    put_number(out, kMediaSize, (int64_t)d->size);
    put_number(out, kMediaBlockSize, d->block_size);
    put_bool(out, kMediaWhole, whole);
    put_bool(out, kMediaWritable, d->writable);
    put_bool(out, kMediaRemovable, d->removable);
    put_bool(out, kMediaEjectable, d->ejectable);
    put_uuid(out, kMediaUUID, d->media_uuid);
    char name[256];
    snprintf(name, sizeof name, "%s%s%s Media", d->vendor, d->vendor[0] && d->model[0] ? " " : "", d->model);
    put_text(out, kMediaName, whole && (d->vendor[0] || d->model[0]) ? name : "");
    put_text(out, kDeviceVendor, d->vendor);
    put_text(out, kDeviceModel, d->model);
    put_text(out, kDeviceRevision, d->revision);
    put_text(out, kDeviceProtocol, d->protocol);
    put_bool(out, kDeviceInternal, d->internal);
    return out;
}
static struct cf_dict *d_DADiskCopyDescription(const struct da_disk *d) {
    struct disk now;
    if (!d) return NULL;
    bool there = d->disk.device[0] ? disks_find_device(d->disk.device, &now) : disks_find_path(d->disk.mount, &now) && same(&now, &d->disk);
    return there ? description(&now) : NULL;
}
DX_FN(DADiskCopyDescription);

static int32_t d_DADissenterGetStatus(const struct da_dissenter *d) { return d->status; }
DX_FN(DADissenterGetStatus);
static struct cf_string *d_DADissenterGetStatusString(const struct da_dissenter *d) { return d->reason; }
DX_FN(DADissenterGetStatusString);
static struct da_dissenter *d_DADissenterCreate(const void *allocator, int32_t status, const struct cf_string *reason) {
    struct da_dissenter *d = cf_alloc(allocator, sizeof *d, CF_DA_DISSENTER, &dissenter_ops);
    if (!d) return NULL;
    d->status = status;
    d->reason = reason ? d_CFStringCreateCopy(NULL, reason) : NULL;
    return d;
}
DX_FN(DADissenterCreate);

/* ---- sessions ---- */

typedef void (*disk_callback)(const struct da_disk *, void *);
typedef void (*change_callback)(const struct da_disk *, const struct cf_array *keys, void *);
enum event { APPEARED, CHANGED, DISAPPEARED };
struct registration {
    enum event event;
    void *callback, *context;
    struct cf_dict *match;
    struct cf_array *watch;
    bool told; /* of the disks there already */
    struct registration *next;
};
/* The registrations and the disks known are touched where the session calls
 * back; the lock is for registering from elsewhere. */
struct da_session {
    struct cf_object base;
    pthread_mutex_t lock;
    struct registration *registrations;
    struct disk *known;
    int known_count;
    void *queue, *loop;
    const void *mode;
    pthread_t watcher;
    int stop; /* an eventfd while it watches, else -1 */
};
static void rescan(void *arg);

/* Calls on the session's queue or run loop, which must be set. */
static bool call_there(struct da_session *s, void (*call)(void *), void *arg) {
    pthread_mutex_lock(&s->lock);
    void *queue = s->queue, *loop = s->loop;
    if (queue) ((void (*)(void *, void *, void (*)(void *)))dx_registry_lookup("_dispatch_async_f"))(queue, arg, call);
    else if (loop) ((void (*)(void *, const void *, void (*)(void *), void *))cf_foundation_function("_bitten_call_on_loop"))(loop, s->mode, call, arg);
    pthread_mutex_unlock(&s->lock);
    return queue || loop;
}
static void look_again(struct da_session *s) {
    /* The watcher may run into the session's end, which waits for it. */
    CFIndex refs = atomic_load(&s->base.refs);
    while (refs > 0 && !atomic_compare_exchange_weak(&s->base.refs, &refs, refs + 1)) {}
    if (refs <= 0) return;
    if (!call_there(s, rescan, s)) d_CFRelease(s);
}
/* Mounts change with a poll on mountinfo, devices with the kernel's news. */
static void *watch(void *arg) {
    struct da_session *s = arg;
    int mounts = open("/proc/self/mountinfo", O_RDONLY | O_CLOEXEC);
    int news = socket(AF_NETLINK, SOCK_RAW | SOCK_CLOEXEC, NETLINK_KOBJECT_UEVENT);
    struct sockaddr_nl address = {.nl_family = AF_NETLINK, .nl_groups = 1};
    if (news >= 0 && bind(news, (struct sockaddr *)&address, sizeof address)) close(news), news = -1;
    for (;;) {
        struct pollfd p[] = {{s->stop, POLLIN, 0}, {mounts, POLLPRI, 0}, {news, POLLIN, 0}};
        if (poll(p, 3, -1) < 0 && errno != EINTR) break;
        if (p[0].revents) break;
        char text[4096];
        bool changed = p[1].revents & (POLLPRI | POLLERR);
        if (p[2].revents) {
            ssize_t n = recv(news, text, sizeof text - 1, 0);
            for (ssize_t i = 0; i < n; i += (ssize_t)strlen(text + i) + 1) {
                text[n] = 0;
                if (!strcmp(text + i, "SUBSYSTEM=block")) changed = true;
            }
        }
        if (changed) look_again(s);
    }
    if (mounts >= 0) close(mounts);
    if (news >= 0) close(news);
    return NULL;
}
static void settle(struct da_session *s) {
    bool want = s->queue || s->loop;
    if (want && s->stop < 0) {
        s->stop = eventfd(0, EFD_CLOEXEC);
        if (pthread_create(&s->watcher, NULL, watch, s)) close(s->stop), s->stop = -1;
        look_again(s);
    } else if (!want && s->stop >= 0) {
        uint64_t one = 1;
        if (write(s->stop, &one, sizeof one) == sizeof one) pthread_join(s->watcher, NULL);
        close(s->stop);
        s->stop = -1;
    }
}

static bool matches(const struct cf_dict *description, const struct cf_dict *match) {
    CFIndex (*count)(const void *) = dx_registry_lookup("_CFDictionaryGetCount");
    void (*get)(const void *, const void **, const void **) = dx_registry_lookup("_CFDictionaryGetKeysAndValues");
    CFIndex n = match ? count(match) : 0;
    const void **keys = calloc((size_t)n * 2 + 1, sizeof *keys);
    if (n) get(match, keys, keys + n);
    bool ok = true;
    for (CFIndex i = 0; ok && i < n; i++) {
        const void *value = d_CFDictionaryGetValue(description, keys[i]);
        ok = value && d_CFEqual(value, keys[n + i]);
    }
    free(keys);
    return ok;
}
static struct cf_array *differences(const struct cf_dict *a, const struct cf_dict *b, const struct cf_array *watch) {
    const void *changed[32];
    CFIndex n = 0;
#define X(name)                                                                                                        \
    {                                                                                                                  \
        const void *old = d_CFDictionaryGetValue(a, k##name), *new = d_CFDictionaryGetValue(b, k##name);               \
        bool watched = !watch;                                                                                         \
        for (CFIndex i = 0; !watched && i < d_CFArrayGetCount(watch); i++)                                             \
            watched = d_CFEqual(d_CFArrayGetValueAtIndex(watch, i), k##name);                                          \
        if (watched && old != new && !(old && new && d_CFEqual(old, new))) changed[n++] = k##name;                     \
    }
    KEYS(X)
#undef X
    return n ? d_CFArrayCreate(NULL, changed, n, &d_kCFTypeArrayCallBacks) : NULL;
}
/* A callback may register and unregister, so each is looked for anew. */
static bool registered(struct da_session *s, const struct registration *r) {
    pthread_mutex_lock(&s->lock);
    const struct registration *each = s->registrations;
    while (each && each != r) each = each->next;
    pthread_mutex_unlock(&s->lock);
    return each;
}
static void tell(struct da_session *s, enum event event, const struct disk *now, const struct disk *before, bool only_new) {
    struct registration *list[64];
    int n = 0;
    pthread_mutex_lock(&s->lock);
    for (struct registration *r = s->registrations; r && n < 64; r = r->next)
        if (r->event == event && r->told != only_new) list[n++] = r;
    pthread_mutex_unlock(&s->lock);
    if (!n) return;
    struct cf_dict *text = description(now), *old = before ? description(before) : NULL;
    struct da_disk *disk = disk_object(NULL, now, s);
    while (n--) { /* they were pushed at the front */
        struct registration *r = list[n];
        if (!registered(s, r) || !matches(text, r->match)) continue;
        struct cf_array *keys = old ? differences(old, text, r->watch) : NULL;
        if (event == CHANGED && keys) ((change_callback)r->callback)(disk, keys, r->context);
        else if (event != CHANGED) ((disk_callback)r->callback)(disk, r->context);
        if (keys) d_CFRelease(keys);
    }
    d_CFRelease(disk);
    d_CFRelease(text);
    if (old) d_CFRelease(old);
}
static void rescan(void *arg) {
    struct da_session *s = arg;
    struct disk *now, *before = s->known;
    int count = s->queue || s->loop ? disks_list(&now) : -1, old = s->known_count;
    if (count >= 0) {
        s->known = NULL;
        s->known_count = 0;
        for (int i = 0; i < old; i++) {
            int k = 0;
            while (k < count && !same(&before[i], &now[k])) k++;
            if (k == count) tell(s, DISAPPEARED, &before[i], NULL, false);
            else if (memcmp(&before[i], &now[k], sizeof *now)) tell(s, CHANGED, &now[k], &before[i], false);
        }
        for (int i = 0; i < count; i++) {
            int k = 0;
            while (k < old && !same(&before[k], &now[i])) k++;
            if (k == old) tell(s, APPEARED, &now[i], NULL, false);
            tell(s, APPEARED, &now[i], NULL, true);
        }
        pthread_mutex_lock(&s->lock);
        for (struct registration *r = s->registrations; r; r = r->next) r->told = true;
        pthread_mutex_unlock(&s->lock);
        s->known = now;
        s->known_count = count;
        free(before);
    }
    d_CFRelease(s);
}

static void forget(struct registration *r) {
    if (r->match) d_CFRelease(r->match);
    if (r->watch) d_CFRelease(r->watch);
    free(r);
}
static void leave(struct da_session *s) {
    pthread_mutex_lock(&s->lock);
    void *queue = s->queue, *loop = s->loop;
    const void *mode = s->mode;
    s->queue = s->loop = NULL;
    s->mode = NULL;
    pthread_mutex_unlock(&s->lock);
    settle(s);
    if (queue) ((void (*)(void *))dx_registry_lookup("_dispatch_release"))(queue);
    if (loop) d_CFRelease(loop);
    if (mode) d_CFRelease(mode);
}
static void session_destroy(void *object) {
    struct da_session *s = object;
    leave(s);
    for (struct registration *r = s->registrations, *next; r; r = next) next = r->next, forget(r);
    free(s->known);
    pthread_mutex_destroy(&s->lock);
}
static const struct cf_ops session_ops = {.destroy = session_destroy};
CF_TYPE_ID(DASession, CF_DA_SESSION);
static struct da_session *d_DASessionCreate(const void *allocator) {
    struct da_session *s = cf_alloc(allocator, sizeof *s, CF_DA_SESSION, &session_ops);
    if (!s) return NULL;
    pthread_mutex_init(&s->lock, NULL);
    s->stop = -1;
    return s;
}
DX_FN(DASessionCreate);
static void d_DASessionScheduleWithRunLoop(struct da_session *s, void *loop, const void *mode) {
    if (!s || !loop || !mode) return;
    leave(s);
    s->loop = (void *)d_CFRetain(loop);
    s->mode = d_CFRetain(mode);
    settle(s);
}
DX_FN(DASessionScheduleWithRunLoop);
static void d_DASessionUnscheduleFromRunLoop(struct da_session *s, void *loop, const void *mode) {
    if (s && s->loop && s->loop == loop && d_CFEqual(s->mode, mode)) leave(s);
}
DX_FN(DASessionUnscheduleFromRunLoop);
static void d_DASessionSetDispatchQueue(struct da_session *s, void *queue) {
    if (!s) return;
    if (queue) ((void (*)(void *))dx_registry_lookup("_dispatch_retain"))(queue);
    leave(s);
    s->queue = queue;
    settle(s);
}
DX_FN(DASessionSetDispatchQueue);

static void add(struct da_session *s, enum event event, const struct cf_dict *match, const struct cf_array *watch, void *callback, void *context) {
    struct registration *r = s && callback ? calloc(1, sizeof *r) : NULL;
    if (!r) return;
    r->event = event;
    r->callback = callback;
    r->context = context;
    r->match = match ? d_CFDictionaryCreateCopy(NULL, match) : NULL;
    r->watch = watch ? d_CFArrayCreateCopy(NULL, watch) : NULL;
    r->told = event != APPEARED;
    pthread_mutex_lock(&s->lock);
    r->next = s->registrations;
    s->registrations = r;
    pthread_mutex_unlock(&s->lock);
    look_again(s);
}
static void d_DARegisterDiskAppearedCallback(struct da_session *s, const struct cf_dict *match, disk_callback callback, void *context) {
    add(s, APPEARED, match, NULL, callback, context);
}
DX_FN(DARegisterDiskAppearedCallback);
static void d_DARegisterDiskDisappearedCallback(struct da_session *s, const struct cf_dict *match, disk_callback callback, void *context) {
    add(s, DISAPPEARED, match, NULL, callback, context);
}
DX_FN(DARegisterDiskDisappearedCallback);
static void d_DARegisterDiskDescriptionChangedCallback(struct da_session *s, const struct cf_dict *match, const struct cf_array *watch,
                                                       change_callback callback, void *context) {
    add(s, CHANGED, match, watch, callback, context);
}
DX_FN(DARegisterDiskDescriptionChangedCallback);
static void d_DAUnregisterCallback(struct da_session *s, void *callback, void *context) {
    if (!s) return;
    pthread_mutex_lock(&s->lock);
    for (struct registration **p = &s->registrations; *p;) {
        struct registration *r = *p;
        if (r->callback != callback || r->context != context) p = &r->next;
        else *p = r->next, forget(r);
    }
    pthread_mutex_unlock(&s->lock);
}
DX_FN(DAUnregisterCallback);

/* ---- unmounting and ejecting ---- */

typedef void (*done_callback)(const struct da_disk *, const struct da_dissenter *, void *);
struct job {
    struct da_disk *disk;
    struct da_session *session;
    uint32_t options;
    bool eject;
    done_callback done;
    void *context;
    int32_t status;
};
static int32_t status_of(int error) {
    return error == EBUSY ? RETURN_BUSY : error == EPERM || error == EACCES ? RETURN_NOT_PRIVILEGED : error == EINVAL ? RETURN_NOT_MOUNTED : RETURN_ERROR;
}
/* udisks does for a desktop's user what the kernel keeps for root. */
static bool ask_udisks(const char *verb, const char *device) {
    char path[80];
    snprintf(path, sizeof path, "/dev/%s", device);
    char *const args[] = {"udisksctl", (char *)verb, "-b", path, "--no-user-interaction", NULL};
    extern char **environ;
    posix_spawn_file_actions_t quiet;
    posix_spawn_file_actions_init(&quiet);
    posix_spawn_file_actions_addopen(&quiet, 1, "/dev/null", O_WRONLY, 0);
    posix_spawn_file_actions_addopen(&quiet, 2, "/dev/null", O_WRONLY, 0);
    pid_t pid;
    int status = -1, failed = posix_spawnp(&pid, args[0], &quiet, NULL, args, environ);
    posix_spawn_file_actions_destroy(&quiet);
    while (!failed && waitpid(pid, &status, 0) < 0 && errno == EINTR) {}
    return !failed && WIFEXITED(status) && !WEXITSTATUS(status);
}
static int32_t unmount_one(const struct disk *d, bool force) {
    if (!d->mount[0]) return RETURN_NOT_MOUNTED;
    if (!umount2(d->mount, force ? MNT_FORCE : 0)) return 0;
    int error = errno;
    return error == EPERM && d->device[0] && ask_udisks("unmount", d->device) ? 0 : status_of(error);
}
static int32_t run(const struct job *j) {
    const struct disk *d = &j->disk->disk;
    if (!j->eject && !(j->options & 1)) {
        struct disk now;
        bool there = d->device[0] ? disks_find_device(d->device, &now) : disks_find_path(d->mount, &now) && same(&now, d);
        return there ? unmount_one(&now, j->options & 0x80000) : RETURN_NOT_FOUND;
    }
    struct disk *all;
    int n = disks_list(&all), found = 0;
    int32_t status = 0;
    for (int i = 0; i < n && !status; i++) {
        if (strcmp(all[i].whole, d->whole) || !all[i].device[0]) continue;
        found++;
        if (j->eject && !all[i].ejectable) status = RETURN_UNSUPPORTED;
        else if (j->eject && all[i].mount[0]) status = RETURN_BUSY;
        else if (!j->eject && all[i].mount[0]) status = unmount_one(&all[i], j->options & 0x80000);
    }
    free(all);
    if (!found) return RETURN_NOT_FOUND;
    if (status || !j->eject) return status;
    char path[80];
    snprintf(path, sizeof path, "/dev/%s", d->whole);
    int fd = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC);
    int error = fd < 0 || ioctl(fd, CDROMEJECT) ? errno : 0;
    if (fd >= 0) close(fd);
    return error && !ask_udisks("power-off", d->whole) ? status_of(error) : 0;
}
static void finish(void *arg) {
    struct job *j = arg;
    struct da_dissenter *no = j->status ? d_DADissenterCreate(NULL, j->status, NULL) : NULL;
    if (j->done) j->done(j->disk, no, j->context);
    if (no) d_CFRelease(no);
    d_CFRelease(j->disk);
    free(j);
}
static void *work(void *arg) {
    struct job *j = arg;
    j->status = run(j);
    struct da_session *s = j->session;
    if (!call_there(s, finish, j)) j->done = NULL, finish(j); /* unscheduled since: nowhere to say it */
    d_CFRelease(s);
    return NULL;
}
static void begin(struct da_disk *d, bool eject, uint32_t options, done_callback done, void *context) {
    struct job *j = d && d->session ? calloc(1, sizeof *j) : NULL;
    if (!j) return;
    *j = (struct job){(struct da_disk *)d_CFRetain(d), (struct da_session *)d_CFRetain(d->session), options, eject, done, context, 0};
    pthread_t thread;
    if (pthread_create(&thread, NULL, work, j)) work(j);
    else pthread_detach(thread);
}
static void d_DADiskUnmount(struct da_disk *d, uint32_t options, done_callback done, void *context) { begin(d, false, options, done, context); }
DX_FN(DADiskUnmount);
static void d_DADiskEject(struct da_disk *d, uint32_t options, done_callback done, void *context) { begin(d, true, options, done, context); }
DX_FN(DADiskEject);
