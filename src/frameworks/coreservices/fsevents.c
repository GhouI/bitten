/* FSEvents: changes under whole directory trees, over inotify. Each started
 * stream has a thread that watches every directory of its trees, gathers
 * changes for the stream's latency and hands them to its dispatch queue (the
 * main queue for a run loop). Directories on other file systems than their
 * root's are not entered. There is no log of past events: a stream asked to
 * start in the past is told at once that its history is done. */
#include <dirent.h>
#include <errno.h>
#include <limits.h>
#include <poll.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/eventfd.h>
#include <sys/inotify.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#include "../corefoundation/cf.h"

enum { USE_CF_TYPES = 1, NO_DEFER = 2, WATCH_ROOT = 4, FILE_EVENTS = 0x10, EXTENDED_DATA = 0x40 };
enum {
    MUST_SCAN = 1, HISTORY_DONE = 0x10, ROOT_CHANGED = 0x20, CREATED = 0x100, REMOVED = 0x200,
    INODE_META = 0x400, RENAMED = 0x800, MODIFIED = 0x1000, IS_FILE = 0x10000, IS_DIR = 0x20000, IS_LINK = 0x40000,
};
#define SINCE_NOW UINT64_MAX
#define WATCHED (IN_CREATE | IN_DELETE | IN_MODIFY | IN_ATTRIB | IN_MOVED_FROM | IN_MOVED_TO | IN_DELETE_SELF | \
                 IN_MOVE_SELF | IN_EXCL_UNLINK)

struct stream;
typedef void (*stream_callback)(const struct stream *, void *info, size_t count, void *paths, const uint32_t *flags,
                                const uint64_t *ids);
struct stream_context {
    CFIndex version;
    void *info;
    const void *(*retain)(const void *);
    void (*release)(const void *);
    struct cf_string *(*describe)(const void *);
};
struct watch {
    int wd;
    bool root;
    char *path;
};
struct event {
    char *path;
    uint32_t flags;
    uint64_t id;
};
struct batch {
    struct batch *next;
    struct event *events;
    size_t count;
};
struct stream {
    _Atomic int refs;
    stream_callback callback;
    struct stream_context context;
    char **roots;
    size_t root_count;
    double latency;
    uint32_t flags;
    uint64_t since;
    _Atomic uint64_t latest;
    void *queue;
    _Atomic bool running;
    pthread_t thread;
    int notify, stop;
    pthread_mutex_t delivering; /* recursive: held around the callback, so batches arrive in order */
    pthread_mutex_t lock;       /* what follows, and reading `notify` */
    pthread_cond_t settled;
    bool watching; /* every directory that was there at the start is watched */
    struct timespec started;
    struct batch *batches; /* to deliver, oldest first */
    struct watch *watches;
    size_t watch_count, watch_capacity;
    struct event *events;
    size_t event_count, event_capacity;
};

/* Ids grow from one run of a program to the next, as programs save them. */
static _Atomic uint64_t last_id;
static uint64_t start_ids(void) {
    uint64_t id = atomic_load(&last_id);
    if (id) return id;
    struct timespec now;
    clock_gettime(CLOCK_REALTIME, &now);
    uint64_t first = (uint64_t)now.tv_sec * 1000000 + (uint64_t)now.tv_nsec / 1000;
    return atomic_compare_exchange_strong(&last_id, &id, first) ? first : id;
}
static uint64_t next_id(void) {
    start_ids();
    return atomic_fetch_add(&last_id, 1) + 1;
}
static uint64_t d_FSEventsGetCurrentEventId(void) { return start_ids(); }
DX_FN(FSEventsGetCurrentEventId);

static void dispatch_object(const char *function, void *object) {
    void (*fn)(void *) = (void (*)(void *))dx_registry_lookup(function);
    if (object && fn) fn(object);
}

static struct stream *stream_retain(struct stream *s) {
    atomic_fetch_add(&s->refs, 1);
    return s;
}
static void free_batch(struct batch *b) {
    for (size_t i = 0; i < b->count; i++) free(b->events[i].path);
    free(b->events);
    free(b);
}
static void drop_batches(struct stream *s) {
    for (struct batch *b; (b = s->batches);) {
        s->batches = b->next;
        free_batch(b);
    }
}
static void stream_release(struct stream *s) {
    if (atomic_fetch_sub(&s->refs, 1) != 1) return;
    if (s->context.release && s->context.info) s->context.release(s->context.info);
    dispatch_object("_dispatch_release", s->queue);
    for (size_t i = 0; i < s->root_count; i++) free(s->roots[i]);
    free(s->roots);
    free(s->watches);
    for (size_t i = 0; i < s->event_count; i++) free(s->events[i].path);
    free(s->events);
    drop_batches(s);
    pthread_cond_destroy(&s->settled);
    pthread_mutex_destroy(&s->lock);
    pthread_mutex_destroy(&s->delivering);
    free(s);
}

/* ---- delivery ---- */
static void *cf_paths(const struct stream *s, const struct event *events, size_t count) {
    const void **items = calloc(count + 1, sizeof *items);
    if (!items) return NULL;
    for (size_t i = 0; i < count; i++) {
        items[i] = d_CFStringCreateWithCString(NULL, events[i].path, CF_UTF8);
        if (!items[i]) items[i] = d_CFStringCreateWithCString(NULL, events[i].path, CF_LATIN1);
        if (!(s->flags & EXTENDED_DATA)) continue;
        const void *key = d___CFStringMakeConstantString("path"), *path = items[i];
        items[i] = d_CFDictionaryCreate(NULL, &key, &path, 1, &d_kCFTypeDictionaryKeyCallBacks,
                                        &d_kCFTypeDictionaryValueCallBacks);
        d_CFRelease(path);
    }
    void *array = d_CFArrayCreate(NULL, items, (CFIndex)count, &d_kCFTypeArrayCallBacks);
    for (size_t i = 0; i < count; i++) d_CFRelease(items[i]);
    free(items);
    return array;
}
static void deliver_batch(struct stream *s, struct batch *b) {
    const char **paths = calloc(b->count, sizeof *paths);
    uint32_t *flags = calloc(b->count, sizeof *flags);
    uint64_t *ids = calloc(b->count, sizeof *ids);
    void *array = s->flags & USE_CF_TYPES ? cf_paths(s, b->events, b->count) : NULL;
    if (paths && flags && ids) {
        for (size_t i = 0; i < b->count; i++) {
            paths[i] = b->events[i].path;
            flags[i] = b->events[i].flags;
            ids[i] = b->events[i].id;
            if (ids[i]) atomic_store(&s->latest, ids[i]);
        }
        s->callback(s, s->context.info, b->count, array ? array : (void *)paths, flags, ids);
    }
    if (array) d_CFRelease(array);
    free(paths);
    free(flags);
    free(ids);
}
/* Delivers what is batched, waiting for a callback another thread is in. */
static void deliver_all(struct stream *s) {
    pthread_mutex_lock(&s->delivering);
    for (;;) {
        pthread_mutex_lock(&s->lock);
        struct batch *b = atomic_load(&s->running) ? s->batches : NULL;
        if (b) s->batches = b->next;
        pthread_mutex_unlock(&s->lock);
        if (!b) break;
        deliver_batch(s, b);
        free_batch(b);
    }
    pthread_mutex_unlock(&s->delivering);
}
static void deliver(void *arg) {
    deliver_all(arg);
    stream_release(arg);
}
/* Batches what was gathered so far; true when there was something. */
static bool make_batch(struct stream *s) {
    pthread_mutex_lock(&s->lock);
    struct batch *b = s->event_count ? malloc(sizeof *b) : NULL;
    if (b) {
        *b = (struct batch){NULL, s->events, s->event_count};
        s->events = NULL;
        s->event_count = s->event_capacity = 0;
        struct batch **last = &s->batches;
        while (*last) last = &(*last)->next;
        *last = b;
    }
    pthread_mutex_unlock(&s->lock);
    return b;
}
static void send(struct stream *s) {
    void (*async_f)(void *, void *, void (*)(void *)) =
        (void (*)(void *, void *, void (*)(void *)))dx_registry_lookup("_dispatch_async_f");
    if (make_batch(s)) async_f(s->queue, stream_retain(s), deliver);
}

/* ---- gathering; the stream's lock is held ---- */
static void add_event(struct stream *s, const char *path, uint32_t flags, bool directory) {
    char name[PATH_MAX + 1];
    size_t n = strlen(path);
    bool slash = directory && !(s->flags & FILE_EVENTS) && n && path[n - 1] != '/';
    if ((size_t)snprintf(name, sizeof name, "%s%s", path, slash ? "/" : "") >= sizeof name) return;
    uint64_t id = flags & ROOT_CHANGED ? 0 : next_id();
    for (size_t i = s->event_count; i-- > 0 && s->event_count - i <= 64;) {
        if (strcmp(s->events[i].path, name)) continue;
        s->events[i].flags |= flags;
        s->events[i].id = id;
        return;
    }
    void *grown;
    if (!cf_grow(s->events, &s->event_capacity, s->event_count + 1, sizeof *s->events, &grown)) return;
    s->events = grown;
    char *copy = strdup(name);
    if (copy) s->events[s->event_count++] = (struct event){copy, flags, id};
}
static struct watch *watch_of(struct stream *s, int wd) {
    for (size_t i = 0; i < s->watch_count; i++)
        if (s->watches[i].wd == wd) return &s->watches[i];
    return NULL;
}
static void drop_watch(struct stream *s, struct watch *w) {
    free(w->path);
    *w = s->watches[--s->watch_count];
}
/* A directory that was moved away takes the ones inside it along. */
static void drop_tree(struct stream *s, const char *path) {
    size_t n = strlen(path);
    for (size_t i = 0; i < s->watch_count;) {
        struct watch *w = &s->watches[i];
        if (w->root || strncmp(w->path, path, n) || (w->path[n] && w->path[n] != '/')) { i++; continue; }
        inotify_rm_watch(s->notify, w->wd);
        drop_watch(s, w);
    }
}
static bool add_watch(struct stream *s, const char *path, bool root) {
    int wd = inotify_add_watch(s->notify, path, WATCHED);
    if (wd < 0) {
        static _Atomic bool told;
        if (errno == ENOSPC && !atomic_exchange(&told, true))
            fprintf(stderr, "bitten: FSEvents: the limit of inotify watches is reached "
                            "(fs.inotify.max_user_watches); some directories are not watched\n");
        return false;
    }
    struct watch *w = watch_of(s, wd);
    if (w) return true;
    void *grown;
    char *copy = strdup(path);
    if (!copy || !cf_grow(s->watches, &s->watch_capacity, s->watch_count + 1, sizeof *s->watches, &grown)) {
        free(copy);
        inotify_rm_watch(s->notify, wd);
        return false;
    }
    s->watches = grown;
    s->watches[s->watch_count++] = (struct watch){wd, root, copy};
    return true;
}

static bool since_start(const struct stream *s, struct timespec t) {
    return t.tv_sec > s->started.tv_sec || (t.tv_sec == s->started.tv_sec && t.tv_nsec >= s->started.tv_nsec);
}
/* Watches the directories below `path`, which is watched. With `report`, what
 * is found is new and was perhaps made before its directory was watched.
 * Without, these are the directories there at the start: one that changed
 * between the start and its watch is reported as one to scan. The lock is
 * taken for each directory, so a large tree does not hold up the others. */
static void add_below(struct stream *s, const char *path, dev_t device, bool report) {
    DIR *dir = atomic_load(&s->running) ? opendir(path) : NULL;
    if (!dir) return;
    struct stat own;
    bool missed = !report && !fstat(dirfd(dir), &own) && since_start(s, own.st_mtim);
    for (struct dirent *e; (e = readdir(dir));) {
        char child[PATH_MAX];
        struct stat st;
        if (!strcmp(e->d_name, ".") || !strcmp(e->d_name, "..")) continue;
        if ((size_t)snprintf(child, sizeof child, "%s/%s", strcmp(path, "/") ? path : "", e->d_name) >= sizeof child) continue;
        if (lstat(child, &st)) continue;
        bool directory = S_ISDIR(st.st_mode);
        if (!report && since_start(s, st.st_ctim)) missed = true;
        if (!directory && !report) continue;
        bool enter = directory && st.st_dev == device;
        pthread_mutex_lock(&s->lock);
        if (report && s->flags & FILE_EVENTS)
            add_event(s, child, CREATED | (directory ? IS_DIR : S_ISLNK(st.st_mode) ? IS_LINK : IS_FILE), directory);
        else if (report && directory) add_event(s, child, 0, true);
        if (enter) enter = add_watch(s, child, false);
        pthread_mutex_unlock(&s->lock);
        if (enter) add_below(s, child, device, report);
    }
    closedir(dir);
    if (!missed) return;
    pthread_mutex_lock(&s->lock);
    add_event(s, path, MUST_SCAN, true);
    pthread_mutex_unlock(&s->lock);
}

static void take_event(struct stream *s, const struct inotify_event *e, char *entered) {
    if (e->mask & IN_Q_OVERFLOW) {
        for (size_t i = 0; i < s->root_count; i++) add_event(s, s->roots[i], MUST_SCAN, true);
        return;
    }
    struct watch *w = watch_of(s, e->wd);
    if (!w) return;
    if (e->mask & (IN_DELETE_SELF | IN_MOVE_SELF)) {
        if (w->root && s->flags & WATCH_ROOT) add_event(s, w->path, ROOT_CHANGED, true);
        return;
    }
    if (e->mask & IN_IGNORED) {
        drop_watch(s, w);
        return;
    }
    bool directory = e->mask & IN_ISDIR, named = e->len && e->name[0];
    char path[PATH_MAX];
    if ((size_t)snprintf(path, sizeof path, "%s%s%s", named && !strcmp(w->path, "/") ? "" : w->path, named ? "/" : "",
                         named ? e->name : "") >= sizeof path) return;
    if (!named && e->mask & IN_ATTRIB && !w->root) return; /* its parent reports the same */
    if (s->flags & FILE_EVENTS) {
        struct stat st;
        uint32_t flags = directory ? IS_DIR : !lstat(path, &st) && S_ISLNK(st.st_mode) ? IS_LINK : IS_FILE;
        if (e->mask & IN_CREATE) flags |= CREATED;
        if (e->mask & IN_DELETE) flags |= REMOVED;
        if (e->mask & (IN_MOVED_FROM | IN_MOVED_TO)) flags |= RENAMED;
        if (e->mask & IN_MODIFY) flags |= MODIFIED;
        if (e->mask & IN_ATTRIB) flags |= INODE_META;
        add_event(s, path, flags, directory);
    } else {
        add_event(s, w->path, 0, true);
    }
    if (directory && e->mask & IN_MOVED_FROM) drop_tree(s, path);
    if (directory && e->mask & (IN_CREATE | IN_MOVED_TO) && add_watch(s, path, false)) strcpy(entered, path);
}
/* Reads what inotify has; true once something was gathered. */
static bool gather(struct stream *s) {
    _Alignas(struct inotify_event) char buffer[16384];
    for (;;) {
        char *found[128];
        size_t count = 0;
        pthread_mutex_lock(&s->lock);
        ssize_t n = read(s->notify, buffer, 4096);
        for (char *p = buffer; n > 0 && p < buffer + n;) {
            const struct inotify_event *e = (const void *)p;
            char entered[PATH_MAX] = "";
            take_event(s, e, entered);
            if (entered[0]) found[count++] = strdup(entered); /* at most 4096 / sizeof *e of them */
            p += sizeof *e + e->len;
        }
        bool any = s->event_count > 0;
        pthread_mutex_unlock(&s->lock);
        for (size_t i = 0; i < count; i++) {
            struct stat st;
            if (found[i] && !lstat(found[i], &st)) add_below(s, found[i], st.st_dev, true);
            free(found[i]);
        }
        if (n <= 0) return any;
    }
}
_Static_assert(4096 / sizeof(struct inotify_event) / 2 <= 128, "a named event is at least twice the bare size");

static double seconds(void) {
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return (double)now.tv_sec + (double)now.tv_nsec / 1e9;
}
static void *stream_main(void *arg) {
    struct stream *s = arg;
    for (size_t i = 0; i < s->root_count; i++) {
        struct stat st;
        if (!stat(s->roots[i], &st) && S_ISDIR(st.st_mode)) add_below(s, s->roots[i], st.st_dev, false);
    }
    pthread_mutex_lock(&s->lock);
    s->watching = true;
    double due = s->event_count ? seconds() : 0, sent = 0; /* when to send what is gathered; 0 when nothing is */
    pthread_cond_broadcast(&s->settled);
    pthread_mutex_unlock(&s->lock);
    while (atomic_load(&s->running)) {
        double wait = due ? due - seconds() : 0;
        if (due && wait <= 0) {
            send(s);
            sent = seconds();
            due = 0;
            continue;
        }
        struct pollfd fds[2] = {{.fd = s->stop, .events = POLLIN}, {.fd = s->notify, .events = POLLIN}};
        int ready = poll(fds, 2, due ? (int)(wait * 1000) + 1 : -1);
        if (ready < 0 && errno != EINTR) break;
        if (ready <= 0 || !(fds[1].revents & POLLIN) || !gather(s) || due) continue;
        double now = seconds();
        due = s->flags & NO_DEFER && now - sent > s->latency ? now : now + s->latency;
    }
    return NULL;
}

/* ---- the calls ---- */
static struct stream *d_FSEventStreamCreate(const void *allocator, stream_callback callback, const struct stream_context *context,
                                            const struct cf_array *paths, uint64_t since, double latency, uint32_t flags) {
    (void)allocator;
    CFIndex count = paths ? d_CFArrayGetCount(paths) : 0;
    struct stream *s = callback && count ? calloc(1, sizeof *s) : NULL;
    if (!s) return NULL;
    atomic_init(&s->refs, 1);
    pthread_mutexattr_t recursive;
    pthread_mutexattr_init(&recursive);
    pthread_mutexattr_settype(&recursive, PTHREAD_MUTEX_RECURSIVE);
    pthread_mutex_init(&s->delivering, &recursive);
    pthread_mutexattr_destroy(&recursive);
    pthread_mutex_init(&s->lock, NULL);
    pthread_cond_init(&s->settled, NULL);
    s->callback = callback;
    s->since = since;
    s->latency = latency > 0 ? latency : 0;
    s->flags = flags;
    s->notify = s->stop = -1;
    s->roots = calloc((size_t)count, sizeof *s->roots);
    for (CFIndex i = 0; s->roots && i < count; i++) {
        char path[PATH_MAX], mapped[PATH_MAX], real[PATH_MAX];
        const struct cf_string *text = CF_STR((const struct cf_string *)d_CFArrayGetValueAtIndex(paths, i));
        if (!text || d_CFGetTypeID(text) != CF_STRING || !d_CFStringGetCString(text, path, sizeof path, CF_UTF8)) continue;
        const char *host = dx_path(path, mapped, sizeof mapped);
        char *root = strdup(realpath(host, real) ? real : path);
        if (root) s->roots[s->root_count++] = root;
    }
    if (!s->root_count) {
        stream_release(s);
        return NULL;
    }
    if (context) {
        s->context = *context;
        if (context->retain && context->info) s->context.info = (void *)context->retain(context->info);
    }
    return s;
}
DX_FN(FSEventStreamCreate);
static struct stream *d_FSEventStreamRetain(struct stream *s) { return s ? stream_retain(s) : NULL; }
DX_FN(FSEventStreamRetain);
static void d_FSEventStreamSetDispatchQueue(struct stream *s, void *queue) {
    if (!s || s->queue == queue) return;
    dispatch_object("_dispatch_retain", queue);
    dispatch_object("_dispatch_release", s->queue);
    s->queue = queue;
}
DX_FN(FSEventStreamSetDispatchQueue);
static void d_FSEventStreamScheduleWithRunLoop(struct stream *s, void *loop, const void *mode) {
    (void)loop; (void)mode;
    d_FSEventStreamSetDispatchQueue(s, dx_registry_lookup("__dispatch_main_q"));
}
DX_FN(FSEventStreamScheduleWithRunLoop);

static void d_FSEventStreamStop(struct stream *s) {
    if (!s || !atomic_exchange(&s->running, false)) return;
    uint64_t one = 1;
    ssize_t n = write(s->stop, &one, sizeof one);
    (void)n;
    pthread_join(s->thread, NULL);
    pthread_mutex_lock(&s->lock);
    close(s->notify);
    close(s->stop);
    s->notify = s->stop = -1;
    while (s->watch_count) drop_watch(s, s->watches);
    while (s->event_count) free(s->events[--s->event_count].path);
    drop_batches(s);
    pthread_mutex_unlock(&s->lock);
}
DX_FN(FSEventStreamStop);

static Boolean d_FSEventStreamStart(struct stream *s) {
    if (!s || !s->queue || atomic_load(&s->running)) return 0;
    s->notify = inotify_init1(IN_NONBLOCK | IN_CLOEXEC);
    s->stop = eventfd(0, EFD_CLOEXEC);
    if (s->notify >= 0 && s->stop >= 0) {
        atomic_store(&s->running, true);
        pthread_mutex_lock(&s->lock);
        s->watching = false;
        clock_gettime(CLOCK_REALTIME_COARSE, &s->started); /* the clock of file times */
        for (size_t i = 0; i < s->root_count; i++) add_watch(s, s->roots[i], true);
        if (s->since != SINCE_NOW) add_event(s, s->roots[0], HISTORY_DONE, true);
        pthread_mutex_unlock(&s->lock);
        send(s);
        if (!pthread_create(&s->thread, NULL, stream_main, s)) return 1;
        atomic_store(&s->running, false);
    }
    if (s->notify >= 0) close(s->notify);
    if (s->stop >= 0) close(s->stop);
    s->notify = s->stop = -1;
    return 0;
}
DX_FN(FSEventStreamStart);
static void d_FSEventStreamInvalidate(struct stream *s) {
    if (!s) return;
    d_FSEventStreamStop(s);
    d_FSEventStreamSetDispatchQueue(s, NULL);
}
DX_FN(FSEventStreamInvalidate);
static void d_FSEventStreamUnscheduleFromRunLoop(struct stream *s, void *loop, const void *mode) {
    (void)loop; (void)mode;
    d_FSEventStreamInvalidate(s);
}
DX_FN(FSEventStreamUnscheduleFromRunLoop);
static void d_FSEventStreamRelease(struct stream *s) {
    if (!s) return;
    if (atomic_load(&s->refs) == 1) d_FSEventStreamStop(s);
    stream_release(s);
}
DX_FN(FSEventStreamRelease);

/* What happened so far, once every directory is watched. */
static void gather_settled(struct stream *s) {
    pthread_mutex_lock(&s->lock);
    while (!s->watching && atomic_load(&s->running)) pthread_cond_wait(&s->settled, &s->lock);
    pthread_mutex_unlock(&s->lock);
    gather(s);
}
/* Calls back on this thread with what happened so far, or waits until
 * another one has. */
static void d_FSEventStreamFlushSync(struct stream *s) {
    if (!s || !atomic_load(&s->running)) return;
    stream_retain(s);
    gather_settled(s);
    make_batch(s);
    deliver_all(s);
    stream_release(s);
}
DX_FN(FSEventStreamFlushSync);
static uint64_t d_FSEventStreamFlushAsync(struct stream *s) {
    if (!s || !atomic_load(&s->running)) return 0;
    gather_settled(s);
    send(s);
    return atomic_load(&last_id);
}
DX_FN(FSEventStreamFlushAsync);
static uint64_t d_FSEventStreamGetLatestEventId(const struct stream *s) { return s ? atomic_load(&s->latest) : 0; }
DX_FN(FSEventStreamGetLatestEventId);
static struct cf_array *d_FSEventStreamCopyPathsBeingWatched(const struct stream *s) {
    const void **items = s ? calloc(s->root_count + 1, sizeof *items) : NULL;
    if (!items) return NULL;
    for (size_t i = 0; i < s->root_count; i++) items[i] = d_CFStringCreateWithCString(NULL, s->roots[i], CF_UTF8);
    struct cf_array *paths = d_CFArrayCreate(NULL, items, (CFIndex)s->root_count, &d_kCFTypeArrayCallBacks);
    for (size_t i = 0; i < s->root_count; i++) d_CFRelease(items[i]);
    free(items);
    return paths;
}
DX_FN(FSEventStreamCopyPathsBeingWatched);
