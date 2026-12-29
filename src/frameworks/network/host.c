/* CFHost: a name's addresses and an address's name, asked of the host's
 * resolver at once or, with a client on a run loop, behind its back. */
#include <pthread.h>
#include <stdbool.h>
#include <string.h>

#include "../corefoundation/cf.h"

typedef const void *CFTypeRef;
enum { ADDRESSES, NAMES, REACHABILITY };
enum { NET_DB = 12 /* kCFStreamErrorDomainNetDB */, EAI_NONAME_ = 8, EAI_BADFLAGS_ = 3 };
struct stream_error { CFIndex domain; int32_t code; };
struct client_context { CFIndex version; void *info; const void *(*retain)(const void *); void (*release)(const void *); void *describe; };
/* As Darwin lays them out (libsystem/net.c). */
struct address_info { int flags, family, type, protocol; uint32_t length; char *name; const uint8_t *address; struct address_info *next; };

struct host {
    struct cf_object base;
    struct cf_array *found[2];                        /* addresses, names */
    bool resolved[2], running;
    unsigned run;                                     /* counts the questions; an old one's answer is dropped */
    int asked;
    struct stream_error error;
    void (*call)(struct host *, int, const struct stream_error *, void *);
    void *info;
    void (*release)(const void *);
    void *source;
    pthread_mutex_t lock;
};
static void host_gone(void *object) {
    struct host *h = object;
    void (*invalidate)(void *) = cf_foundation_function("_CFRunLoopSourceInvalidate");
    if (h->source && invalidate) invalidate(h->source), d_CFRelease(h->source);
    if (h->release && h->info) h->release(h->info);
    for (int i = 0; i < 2; i++) if (h->found[i]) d_CFRelease(h->found[i]);
    pthread_mutex_destroy(&h->lock);
}
static const struct cf_ops host_ops = {host_gone, NULL, NULL, NULL};
CF_TYPE_ID(CFHost, CF_HOST);
static struct host *host_new(const void *allocator, int which, CFTypeRef only) {
    struct host *h = only ? cf_alloc(allocator, sizeof *h, CF_HOST, &host_ops) : NULL;
    if (!h) return NULL;
    pthread_mutex_init(&h->lock, NULL);
    h->found[which] = d_CFArrayCreate(NULL, &only, 1, &d_kCFTypeArrayCallBacks);
    h->resolved[which] = true;
    return h;
}
static struct host *d_CFHostCreateWithName(const void *allocator, const struct cf_string *name) { return host_new(allocator, NAMES, name); }
DX_FN(CFHostCreateWithName);
static struct host *d_CFHostCreateWithAddress(const void *allocator, const struct cf_data *address) { return host_new(allocator, ADDRESSES, address); }
DX_FN(CFHostCreateWithAddress);

static struct cf_array *ask(int which, CFTypeRef from, int32_t *code) {
    char name[1026] = "";
    *code = EAI_NONAME_;
    if (which == NAMES) {
        int (*look)(const void *, uint32_t, char *, uint32_t, char *, uint32_t, int) = dx_registry_lookup("_getnameinfo");
        *code = look(d_CFDataGetBytePtr(from), (uint32_t)d_CFDataGetLength(from), name, sizeof name, NULL, 0, 4 /* NI_NAMEREQD */);
        CFTypeRef s = *code ? NULL : d_CFStringCreateWithCString(NULL, name, CF_UTF8);
        struct cf_array *all = s ? d_CFArrayCreate(NULL, &s, 1, &d_kCFTypeArrayCallBacks) : NULL;
        if (s) d_CFRelease(s);
        return all;
    }
    int (*look)(const char *, const char *, const struct address_info *, struct address_info **) = dx_registry_lookup("_getaddrinfo");
    void (*done)(struct address_info *) = dx_registry_lookup("_freeaddrinfo");
    struct address_info hints = {.type = 1 /* SOCK_STREAM: each address once */}, *list = NULL;
    if (!d_CFStringGetCString(CF_STR((const struct cf_string *)from), name, sizeof name, CF_UTF8) || !*name) return NULL;
    if ((*code = look(name, NULL, &hints, &list))) return NULL;
    const void *found[64];
    CFIndex n = 0;
    for (struct address_info *a = list; a && n < 64; a = a->next) found[n++] = d_CFDataCreate(NULL, a->address, (CFIndex)a->length);
    done(list);
    struct cf_array *all = d_CFArrayCreate(NULL, found, n, &d_kCFTypeArrayCallBacks);
    while (n) d_CFRelease(found[--n]);
    return all;
}
/* Its answer, unless it was called off. */
static bool settle(struct host *h, int which, unsigned run, struct cf_array *found, int32_t code) {
    pthread_mutex_lock(&h->lock);
    bool wanted = h->running && h->run == run;
    if (wanted) {
        struct cf_array *old = h->found[which];
        h->found[which] = found, found = old;
        h->resolved[which] = h->found[which] != NULL;
        h->error = (struct stream_error){code ? NET_DB : 0, code};
        h->running = false;
    }
    pthread_mutex_unlock(&h->lock);
    if (found) d_CFRelease(found);
    return wanted;
}
struct job { struct host *host; int which; unsigned run; CFTypeRef from; };
static void *work(void *p) {
    struct job job = *(struct job *)p;
    int32_t code;
    free(p);
    struct cf_array *found = ask(job.which, job.from, &code);
    if (settle(job.host, job.which, job.run, found, code) && job.host->source) {
        void (*signal)(void *) = cf_foundation_function("_CFRunLoopSourceSignal");
        signal(job.host->source);
    }
    d_CFRelease(job.from);
    d_CFRelease(job.host);
    return NULL;
}
static void tell(void *info) {
    struct host *h = info;
    d_CFRetain(h);
    struct stream_error error = h->error;
    if (h->call) h->call(h, h->asked, &error, h->info);
    d_CFRelease(h);
}

static Boolean d_CFHostStartInfoResolution(struct host *h, int which, struct stream_error *error) {
    struct stream_error local, *e = error ? error : &local;
    *e = (struct stream_error){0, 0};
    if (!h || which < 0 || which > NAMES || !h->found[!which] || !d_CFArrayGetCount(h->found[!which])) {
        *e = (struct stream_error){NET_DB, EAI_BADFLAGS_};
        return 0;
    }
    pthread_mutex_lock(&h->lock);
    bool busy = h->running;
    if (!busy) h->running = true, h->asked = which, h->run++;
    unsigned run = h->run;
    CFTypeRef from = d_CFRetain(d_CFArrayGetValueAtIndex(h->found[!which], 0));
    pthread_mutex_unlock(&h->lock);
    if (busy) { d_CFRelease(from); return 0; }
    if (h->call) {
        struct job *job = malloc(sizeof *job);
        pthread_t thread;
        if (job) {
            *job = (struct job){(struct host *)d_CFRetain(h), which, run, from};
            if (!pthread_create(&thread, NULL, work, job)) { pthread_detach(thread); return 1; }
            free(job);
            d_CFRelease(h);
        }
    }
    int32_t code;
    struct cf_array *found = ask(which, from, &code);
    d_CFRelease(from);
    settle(h, which, run, found, code);
    if (code) *e = (struct stream_error){NET_DB, code};
    if (h->call && h->source) ((void (*)(void *))cf_foundation_function("_CFRunLoopSourceSignal"))(h->source);
    return !code;
}
DX_FN(CFHostStartInfoResolution);
static CFTypeRef known(struct host *h, int which, Boolean *resolved) {
    if (resolved) *resolved = h && h->resolved[which];
    return h ? h->found[which] : NULL;
}
static CFTypeRef d_CFHostGetAddressing(struct host *h, Boolean *resolved) { return known(h, ADDRESSES, resolved); }
DX_FN(CFHostGetAddressing);
static CFTypeRef d_CFHostGetNames(struct host *h, Boolean *resolved) { return known(h, NAMES, resolved); }
DX_FN(CFHostGetNames);
static void d_CFHostCancelInfoResolution(struct host *h, int which) {
    if (!h) return;
    pthread_mutex_lock(&h->lock);
    if (h->asked == which) h->running = false;
    pthread_mutex_unlock(&h->lock);
}
DX_FN(CFHostCancelInfoResolution);
static Boolean d_CFHostSetClient(struct host *h, void *call, const struct client_context *context) {
    if (!h) return 0;
    if (h->release && h->info) h->release(h->info);
    h->call = call;
    h->info = call && context ? context->info : NULL;
    h->release = call && context ? context->release : NULL;
    if (h->info && context->retain) h->info = (void *)context->retain(h->info);
    return 1;
}
DX_FN(CFHostSetClient);
static void on_loop(struct host *h, void *loop, CFTypeRef mode, const char *what) {
    struct { CFIndex version; void *info, *others[7]; void (*perform)(void *); } context = {.info = h, .perform = tell};
    void *(*create)(const void *, CFIndex, void *) = cf_foundation_function("_CFRunLoopSourceCreate");
    void (*call)(void *, void *, CFTypeRef) = dx_global_lookup(what);
    if (!h || !create || !call) return;
    if (!h->source) h->source = create(NULL, 0, &context);
    call(loop, h->source, mode);
}
static void d_CFHostScheduleWithRunLoop(struct host *h, void *loop, CFTypeRef mode) { on_loop(h, loop, mode, "_CFRunLoopAddSource"); }
DX_FN(CFHostScheduleWithRunLoop);
static void d_CFHostUnscheduleFromRunLoop(struct host *h, void *loop, CFTypeRef mode) { on_loop(h, loop, mode, "_CFRunLoopRemoveSource"); }
DX_FN(CFHostUnscheduleFromRunLoop);
