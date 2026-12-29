/* Carbon events: made, posted, waited for and handed to the handlers a
 * program installs. What is typed and clicked goes to NSApplication; a Carbon
 * handler gets the events a program sends itself, and its hot keys, which here
 * are seen while one of the program's own windows has the keys. */
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include "carbon.h"

enum {
    eventAlreadyPostedErr = -9860, eventParameterNotFoundErr = -9870, eventNotHandledErr = -9874,
    eventLoopTimedOutErr = -9875, eventNotInQueueErr = -9877, eventHotKeyExistsErr = -9878, errAEEventNotHandled = -1708,
};
#define ANY CODE('*', '*', '*', '*')

struct event_type { uint32_t class, kind; };
struct parameter { uint32_t name, type; size_t size; struct parameter *next; uint8_t bytes[]; };
struct event {
    int refs;
    struct event_type is;
    double when;
    uint32_t attributes;
    struct parameter *parameters;
    struct event *next;                               /* in the queue */
    int16_t priority;
    bool queued;
};

static double now(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (double)t.tv_sec + (double)t.tv_nsec / 1e9;
}
DX_EXPORT("_GetCurrentEventTime", now);

/* ---- events ---- */

static OSStatus d_CreateEvent(const void *allocator, uint32_t class, uint32_t kind, double when, uint32_t attributes, struct event **out) {
    if (!out) return paramErr;
    struct event *e = *out = calloc(1, sizeof *e);
    if (!e) return memFullErr;
    e->refs = 1;
    e->is = (struct event_type){class, kind};
    e->when = when > 0 ? when : now();
    e->attributes = attributes;
    return noErr;
}
DX_FN(CreateEvent);
static struct event *d_RetainEvent(struct event *e) {
    if (e) __atomic_add_fetch(&e->refs, 1, __ATOMIC_RELAXED);
    return e;
}
DX_FN(RetainEvent);
static void d_ReleaseEvent(struct event *e) {
    if (!e || __atomic_sub_fetch(&e->refs, 1, __ATOMIC_ACQ_REL)) return;
    for (struct parameter *p = e->parameters, *next; p; p = next) next = p->next, free(p);
    free(e);
}
DX_FN(ReleaseEvent);
static uint32_t d_GetEventRetainCount(struct event *e) { return e ? (uint32_t)e->refs : 0; }
DX_FN(GetEventRetainCount);
static uint32_t d_GetEventClass(struct event *e) { return e ? e->is.class : 0; }
DX_FN(GetEventClass);
static uint32_t d_GetEventKind(struct event *e) { return e ? e->is.kind : 0; }
DX_FN(GetEventKind);
static double d_GetEventTime(struct event *e) { return e ? e->when : 0; }
DX_FN(GetEventTime);
static OSStatus d_SetEventTime(struct event *e, double when) {
    if (!e) return paramErr;
    e->when = when;
    return noErr;
}
DX_FN(SetEventTime);

static OSStatus d_SetEventParameter(struct event *e, uint32_t name, uint32_t type, size_t size, const void *bytes) {
    if (!e || (size && !bytes)) return paramErr;
    struct parameter *p = malloc(sizeof *p + size), **at = &e->parameters;
    if (!p) return memFullErr;
    while (*at && (*at)->name != name) at = &(*at)->next;
    struct parameter *old = *at;
    *p = (struct parameter){name, type, size, old ? old->next : NULL};
    if (size) memcpy(p->bytes, bytes, size);
    free(old);
    *at = p;
    return noErr;
}
DX_FN(SetEventParameter);
static OSStatus d_GetEventParameter(struct event *e, uint32_t name, uint32_t type, uint32_t *actual_type, size_t room, size_t *actual_size, void *out) {
    const struct parameter *p = e ? e->parameters : NULL;
    while (p && p->name != name) p = p->next;
    if (!p || (type != ANY && type != p->type)) return eventParameterNotFoundErr;
    if (actual_type) *actual_type = p->type;
    if (actual_size) *actual_size = p->size;
    if (out && room) memcpy(out, p->bytes, p->size < room ? p->size : room);
    return noErr;
}
DX_FN(GetEventParameter);
static struct event *d_CopyEvent(const struct event *e) {
    struct event *copy = NULL;
    if (!e || d_CreateEvent(NULL, e->is.class, e->is.kind, e->when, e->attributes, &copy)) return NULL;
    for (const struct parameter *p = e->parameters; p; p = p->next) d_SetEventParameter(copy, p->name, p->type, p->size, p->bytes);
    return copy;
}
DX_FN(CopyEvent);

/* ---- the queue ---- */

static struct event *queue;
static pthread_mutex_t queue_lock = PTHREAD_MUTEX_INITIALIZER;
static void *event_queue(void) { return &queue; }
DX_EXPORT("_GetMainEventQueue", event_queue);
DX_EXPORT("_GetCurrentEventQueue", event_queue);

static OSStatus d_PostEventToQueue(void *to, struct event *e, int16_t priority) {
    if (!to || !e) return paramErr;
    pthread_mutex_lock(&queue_lock);
    OSStatus status = e->queued ? eventAlreadyPostedErr : noErr;
    if (!status) {
        struct event **at = &queue;
        while (*at && (*at)->priority >= priority) at = &(*at)->next;
        d_RetainEvent(e);
        e->priority = priority, e->queued = true, e->next = *at;
        *at = e;
    }
    pthread_mutex_unlock(&queue_lock);
    return status;
}
DX_FN(PostEventToQueue);
static bool one_of(struct event_type is, size_t count, const struct event_type *types) {
    for (size_t i = 0; i < count; i++) if (types[i].class == is.class && types[i].kind == is.kind) return true;
    return !count;
}
static struct event *take(size_t count, const struct event_type *types, const struct event *exactly, bool remove) {
    pthread_mutex_lock(&queue_lock);
    struct event **at = &queue;
    while (*at && (exactly ? *at != exactly : !one_of((*at)->is, count, types))) at = &(*at)->next;
    struct event *e = *at;
    if (e && remove) *at = e->next, e->next = NULL, e->queued = false;
    pthread_mutex_unlock(&queue_lock);
    return e;
}
static OSStatus d_RemoveEventFromQueue(void *from, struct event *e) {
    if (!e || !take(0, NULL, e, true)) return eventNotInQueueErr;
    d_ReleaseEvent(e);
    return noErr;
}
DX_FN(RemoveEventFromQueue);
static OSStatus d_FlushEventQueue(void *which) {
    for (struct event *e; (e = take(0, NULL, NULL, true));) d_ReleaseEvent(e);
    return which ? noErr : paramErr;
}
DX_FN(FlushEventQueue);
static size_t d_GetNumEventsInQueue(void *which) {
    size_t n = 0;
    pthread_mutex_lock(&queue_lock);
    for (const struct event *e = queue; e; e = e->next) n++;
    pthread_mutex_unlock(&queue_lock);
    return n;
}
DX_FN(GetNumEventsInQueue);
/* Waits in the run loop, whose timers and sources may post what is waited
 * for. A negative time is for ever. */
static OSStatus d_ReceiveNextEvent(size_t count, const struct event_type *types, double timeout, Boolean pull, struct event **out) {
    if (out) *out = NULL;
    int32_t (*run)(const void *, double, Boolean) = cf_foundation_function("_CFRunLoopRunInMode");
    const void **mode = cf_foundation_function("_kCFRunLoopDefaultMode");
    for (double end = now() + timeout;;) {
        struct event *e = take(count, types, NULL, pull);
        if (e) {
            if (out) *out = e;
            else if (pull) d_ReleaseEvent(e);
            return noErr;
        }
        double left = timeout < 0 ? 1 : end - now();
        if (left <= 0) return eventLoopTimedOutErr;
        if (left > 0.05) left = 0.05;
        if (!run || !mode || run(*mode, left, 1) == 1 /* nothing to wait for */) nanosleep(&(struct timespec){0, (long)(left < 0.01 ? left * 1e9 : 1e7)}, NULL);
    }
}
DX_FN(ReceiveNextEvent);

/* ---- handlers ---- */

typedef OSStatus (*handler_fn)(void *call, struct event *e, void *user);
struct handler {
    void *target, *user;
    handler_fn call;
    struct event_type *types;
    size_t count;
    int refs;
    bool gone;
    struct handler *next;
};
static struct handler *handlers;                      /* the latest first, which is asked first */
static char application_target, dispatcher_target, monitor_target;
static __thread struct event *current;

static void *d_GetApplicationEventTarget(void) { return &application_target; }
DX_FN(GetApplicationEventTarget);
static void *d_GetEventDispatcherTarget(void) { return &dispatcher_target; }
DX_FN(GetEventDispatcherTarget);
/* Handlers here watch the input of other programs, which is not seen. */
static void *d_GetEventMonitorTarget(void) { return &monitor_target; }
DX_FN(GetEventMonitorTarget);
static struct event *d_GetCurrentEvent(void) { return current; }
DX_FN(GetCurrentEvent);

static OSStatus d_AddEventTypesToHandler(struct handler *h, size_t count, const struct event_type *types) {
    if (!h || (count && !types)) return paramErr;
    struct event_type *more = realloc(h->types, (h->count + count + 1) * sizeof *more);
    if (!more) return memFullErr;
    if (count) memcpy(more + h->count, types, count * sizeof *types);
    h->types = more;
    h->count += count;
    return noErr;
}
DX_FN(AddEventTypesToHandler);
static OSStatus d_RemoveEventTypesFromHandler(struct handler *h, size_t count, const struct event_type *types) {
    if (!h || (count && !types)) return paramErr;
    size_t kept = 0;
    for (size_t i = 0; i < h->count; i++) if (!count || !one_of(h->types[i], count, types)) h->types[kept++] = h->types[i];
    h->count = kept;
    return noErr;
}
DX_FN(RemoveEventTypesFromHandler);
static OSStatus d_InstallEventHandler(void *target, handler_fn call, size_t count, const struct event_type *types, void *user, struct handler **out) {
    if (!target || !call) return paramErr;
    struct handler *h = calloc(1, sizeof *h);
    if (!h) return memFullErr;
    *h = (struct handler){.target = target, .user = user, .call = call, .refs = 1, .next = handlers};
    OSStatus status = d_AddEventTypesToHandler(h, count, types);
    if (status) { free(h); return status; }
    handlers = h;
    if (out) *out = h;
    return noErr;
}
DX_FN(InstallEventHandler);
static void drop(struct handler *h) {
    if (--h->refs) return;
    struct handler **at = &handlers;
    while (*at && *at != h) at = &(*at)->next;
    if (*at) *at = h->next;
    free(h->types);
    free(h);
}
/* One that is running, or that a running one may go on to, stays until then. */
static OSStatus d_RemoveEventHandler(struct handler *h) {
    if (!h || h->gone) return paramErr;
    h->gone = true;
    drop(h);
    return noErr;
}
DX_FN(RemoveEventHandler);

struct call { struct handler *after; void *target; };
static OSStatus pass_on(struct handler *from, void *target, struct event *e) {
    struct handler *h = from;
    while (h && (h->gone || h->target != target || !h->count || !one_of(e->is, h->count, h->types))) h = h->next;
    if (!h) return eventNotHandledErr;
    struct call call = {h, target};
    struct event *before = current;
    h->refs++;
    current = e;
    OSStatus status = h->call(&call, e, h->user);
    current = before;
    /* one that does not take it leaves it to the next */
    if (status == eventNotHandledErr) status = pass_on(h->next, target, e);
    drop(h);
    return status;
}
static OSStatus d_CallNextEventHandler(struct call *call, struct event *e) {
    return call && e ? pass_on(call->after->next, call->target, e) : paramErr;
}
DX_FN(CallNextEventHandler);
static OSStatus d_SendEventToEventTargetWithOptions(struct event *e, void *target, uint32_t options) {
    if (!e || !target) return paramErr;
    OSStatus status = pass_on(handlers, target, e);
    return status == eventNotHandledErr && target == &dispatcher_target ? pass_on(handlers, &application_target, e) : status;
}
DX_FN(SendEventToEventTargetWithOptions);
static OSStatus d_SendEventToEventTarget(struct event *e, void *target) { return d_SendEventToEventTargetWithOptions(e, target, 0); }
DX_FN(SendEventToEventTarget);

/* Apple events reach NSAppleEventManager without a Carbon event of theirs. */
static OSStatus d_AEProcessEvent(struct event *e) { return e ? errAEEventNotHandled : paramErr; }
DX_FN(AEProcessEvent);

/* ---- hot keys ---- */

struct hot_key { uint32_t code, modifiers; uint64_t id; void *target; bool down; struct hot_key *next; };
static struct hot_key *hot_keys;
/* EventHotKeyID {OSType signature; UInt32 id} travels in one register. */
static OSStatus d_RegisterEventHotKey(uint32_t code, uint32_t modifiers, uint64_t id, void *target, uint32_t options, struct hot_key **out) {
    if (!target || !out) return paramErr;
    for (const struct hot_key *k = hot_keys; k; k = k->next) if (k->code == code && k->modifiers == modifiers) return eventHotKeyExistsErr;
    struct hot_key *k = calloc(1, sizeof *k);
    if (!k) return memFullErr;
    *k = (struct hot_key){code, modifiers, id, target, false, hot_keys};
    hot_keys = *out = k;
    return noErr;
}
DX_FN(RegisterEventHotKey);
static OSStatus d_UnregisterEventHotKey(struct hot_key *gone) {
    struct hot_key **at = &hot_keys;
    while (*at && *at != gone) at = &(*at)->next;
    if (!*at) return paramErr;
    *at = gone->next;
    free(gone);
    return noErr;
}
DX_FN(UnregisterEventHotKey);

/* A key the display brings, before the program sees it; true when it was a
 * hot key, and is used up (coregraphics/eventtap.c). */
bool carbon_hot_key(uint32_t code, uint64_t flags, bool down) {
    /* cmdKey, shiftKey, optionKey, controlKey from a CGEvent's flags */
    uint32_t held = (flags & 0x100000 ? 0x100 : 0) | (flags & 0x20000 ? 0x200 : 0) | (flags & 0x80000 ? 0x800 : 0) | (flags & 0x40000 ? 0x1000 : 0);
    struct hot_key *k = hot_keys;
    while (k && (k->code != code || (down ? k->modifiers != held : !k->down))) k = k->next;
    struct event *e;
    if (!k || (down && k->down)) return k != NULL;     /* it does not repeat */
    k->down = down;
    if (d_CreateEvent(NULL, CODE('k', 'e', 'y', 'b'), down ? 5 : 6 /* kEventHotKeyPressed, Released */, 0, 0, &e)) return true;
    void *target = k->target;
    d_SetEventParameter(e, CODE('-', '-', '-', '-'), CODE('h', 'k', 'i', 'd'), sizeof k->id, &k->id);
    if (pass_on(handlers, &dispatcher_target, e) == eventNotHandledErr && target != &dispatcher_target) pass_on(handlers, target, e);
    d_ReleaseEvent(e);
    return true;
}
