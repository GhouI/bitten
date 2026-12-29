/* The accessibility client calls: elements, the values they give, text
 * markers and observers. There is no accessibility server, so of all
 * programs only this one answers; what its objects say is AppKit's to know
 * (AppKitAXBridge.m). */
#include <pthread.h>
#include <string.h>
#include <unistd.h>

#include "carbon.h"

typedef const void *CFTypeRef;
enum {
    kAXErrorFailure = -25200, kAXErrorIllegalArgument = -25201, kAXErrorInvalidUIElement = -25202, kAXErrorInvalidUIElementObserver = -25203,
    kAXErrorCannotComplete = -25204, kAXErrorNotificationAlreadyRegistered = -25209, kAXErrorNotificationNotRegistered = -25210,
};

/* ---- elements ---- */

/* An object of this program's, or with none a whole program, or with no pid
 * whatever has the focus. */
struct element { struct cf_object base; int32_t pid; const void *object; };
static void element_gone(void *o) { if (((struct element *)o)->object) d_CFRelease(((struct element *)o)->object); }
static Boolean element_equal(const void *a, const void *b) {
    const struct element *x = a, *y = b;
    return x->pid == y->pid && x->object == y->object;
}
static CFHashCode element_hash(const void *a) {
    const struct element *e = a;
    return (CFHashCode)e->object >> 4 ^ (CFHashCode)e->pid;
}
static const struct cf_ops element_ops = {element_gone, element_equal, element_hash, NULL};
CF_TYPE_ID(AXUIElement, CF_AX_ELEMENT);
static const struct element *as_element(CFTypeRef e) { return e && d_CFGetTypeID(e) == CF_AX_ELEMENT ? e : NULL; }

static CFTypeRef element_new(int32_t pid, const void *object) {
    struct element *e = cf_alloc(NULL, sizeof *e, CF_AX_ELEMENT, &element_ops);
    if (!e) return NULL;
    e->pid = pid;
    e->object = object ? d_CFRetain(object) : NULL;
    return e;
}
static CFTypeRef bitten_ax_element(const void *object) { return element_new(getpid(), object); }
DX_EXPORT("_bitten_ax_element", bitten_ax_element);
static CFTypeRef d_AXUIElementCreateSystemWide(void) { return element_new(0, NULL); }
DX_FN(AXUIElementCreateSystemWide);
static CFTypeRef d_AXUIElementCreateApplication(int32_t pid) { return element_new(pid, NULL); }
DX_FN(AXUIElementCreateApplication);
static int32_t d_AXUIElementGetPid(CFTypeRef element, int32_t *pid) {
    const struct element *e = as_element(element);
    if (!pid) return kAXErrorIllegalArgument;
    *pid = e ? e->pid : 0;
    return e ? 0 : kAXErrorInvalidUIElement;
}
DX_FN(AXUIElementGetPid);
static int32_t d_AXUIElementSetMessagingTimeout(CFTypeRef element, float timeout) {
    return !as_element(element) ? kAXErrorInvalidUIElement : timeout < 0 ? kAXErrorIllegalArgument : 0;     /* nothing here is waited for */
}
DX_FN(AXUIElementSetMessagingTimeout);

/* The rest AppKit answers, for an element of this program. */
static int32_t reach(CFTypeRef element, const char *name, void *call) {
    const struct element *e = as_element(element);
    if (!e) return kAXErrorInvalidUIElement;
    *(void **)call = !e->pid || e->pid == getpid() ? dx_global_lookup(name) : NULL;
    return *(void **)call ? 0 : kAXErrorCannotComplete;
}
#define OBJECT(e) (((const struct element *)(e))->object)
static int32_t names(CFTypeRef element, int which, CFTypeRef *out) {
    int32_t (*call)(const void *, int, CFTypeRef *);
    if (!out) return kAXErrorIllegalArgument;
    *out = NULL;
    int32_t error = reach(element, "_bn_ax_copy_names", &call);
    return error ? error : call(OBJECT(element), which, out);
}
static int32_t d_AXUIElementCopyAttributeNames(CFTypeRef e, CFTypeRef *out) { return names(e, 0, out); }
DX_FN(AXUIElementCopyAttributeNames);
static int32_t d_AXUIElementCopyActionNames(CFTypeRef e, CFTypeRef *out) { return names(e, 1, out); }
DX_FN(AXUIElementCopyActionNames);
static int32_t d_AXUIElementCopyParameterizedAttributeNames(CFTypeRef e, CFTypeRef *out) { return names(e, 2, out); }
DX_FN(AXUIElementCopyParameterizedAttributeNames);
static int32_t value(CFTypeRef element, CFTypeRef name, CFTypeRef parameter, bool takes_one, CFTypeRef *out) {
    int32_t (*call)(const void *, CFTypeRef, CFTypeRef, bool, CFTypeRef *);
    if (out) *out = NULL;
    if (!out || !name || (takes_one && !parameter)) return kAXErrorIllegalArgument;
    int32_t error = reach(element, "_bn_ax_copy_value", &call);
    return error ? error : call(OBJECT(element), name, parameter, takes_one, out);
}
static int32_t d_AXUIElementCopyAttributeValue(CFTypeRef e, CFTypeRef name, CFTypeRef *out) { return value(e, name, NULL, false, out); }
DX_FN(AXUIElementCopyAttributeValue);
static int32_t d_AXUIElementCopyParameterizedAttributeValue(CFTypeRef e, CFTypeRef name, CFTypeRef parameter, CFTypeRef *out) {
    return value(e, name, parameter, true, out);
}
DX_FN(AXUIElementCopyParameterizedAttributeValue);
static int32_t d_AXUIElementCopyAttributeValues(CFTypeRef e, CFTypeRef name, CFIndex at, CFIndex max, CFTypeRef *out) {
    CFTypeRef all;
    if (out) *out = NULL;
    if (!out || at < 0 || max < 0) return kAXErrorIllegalArgument;
    int32_t error = value(e, name, NULL, false, &all);
    if (error) return error;
    CFIndex n = d_CFGetTypeID(all) == CF_ARRAY ? d_CFArrayGetCount(all) : -1;
    if (n < 0 || (at && at >= n)) error = kAXErrorIllegalArgument;
    else {
        if (max > n - at) max = n - at;
        const void **some = calloc((size_t)max + 1, sizeof *some);
        for (CFIndex i = 0; some && i < max; i++) some[i] = d_CFArrayGetValueAtIndex(all, at + i);
        *out = some ? d_CFArrayCreate(NULL, some, max, &d_kCFTypeArrayCallBacks) : NULL;
        free(some);
        if (!*out) error = kAXErrorFailure;
    }
    d_CFRelease(all);
    return error;
}
DX_FN(AXUIElementCopyAttributeValues);
static int32_t d_AXUIElementGetAttributeValueCount(CFTypeRef e, CFTypeRef name, CFIndex *count) {
    CFTypeRef all;
    if (!count) return kAXErrorIllegalArgument;
    *count = 0;
    int32_t error = value(e, name, NULL, false, &all);
    if (error) return error;
    if (d_CFGetTypeID(all) == CF_ARRAY) *count = d_CFArrayGetCount(all);
    else error = kAXErrorIllegalArgument;
    d_CFRelease(all);
    return error;
}
DX_FN(AXUIElementGetAttributeValueCount);
static CFTypeRef d_AXValueCreate(uint32_t type, const void *bytes);
/* One that has no value has its error in its place, or ends it (option 1). */
static int32_t d_AXUIElementCopyMultipleAttributeValues(CFTypeRef e, const struct cf_array *attributes, uint32_t options, CFTypeRef *out) {
    if (out) *out = NULL;
    if (!out || !attributes) return kAXErrorIllegalArgument;
    CFIndex n = d_CFArrayGetCount(attributes);
    const void **found = calloc((size_t)n + 1, sizeof *found);
    int32_t error = found ? 0 : kAXErrorFailure;
    for (CFIndex i = 0; i < n && !error; i++) {
        int32_t one = value(e, d_CFArrayGetValueAtIndex(attributes, i), NULL, false, &found[i]);
        if (one && (options & 1 || one == kAXErrorInvalidUIElement || one == kAXErrorCannotComplete)) error = one;
        else if (one) found[i] = d_AXValueCreate(5 /* kAXValueAXErrorType */, &one);
    }
    if (!error) *out = d_CFArrayCreate(NULL, found, n, &d_kCFTypeArrayCallBacks);
    for (CFIndex i = 0; found && i < n; i++) if (found[i]) d_CFRelease(found[i]);
    free(found);
    return error;
}
DX_FN(AXUIElementCopyMultipleAttributeValues);
static int32_t d_AXUIElementIsAttributeSettable(CFTypeRef e, CFTypeRef name, Boolean *settable) {
    int32_t (*call)(const void *, CFTypeRef, CFTypeRef, Boolean *);
    if (!settable || !name) return kAXErrorIllegalArgument;
    *settable = 0;
    int32_t error = reach(e, "_bn_ax_set_value", &call);
    return error ? error : call(OBJECT(e), name, NULL, settable);
}
DX_FN(AXUIElementIsAttributeSettable);
static int32_t d_AXUIElementSetAttributeValue(CFTypeRef e, CFTypeRef name, CFTypeRef to) {
    int32_t (*call)(const void *, CFTypeRef, CFTypeRef, Boolean *);
    if (!to || !name) return kAXErrorIllegalArgument;
    int32_t error = reach(e, "_bn_ax_set_value", &call);
    return error ? error : call(OBJECT(e), name, to, NULL);
}
DX_FN(AXUIElementSetAttributeValue);
static int32_t d_AXUIElementPerformAction(CFTypeRef e, CFTypeRef action) {
    int32_t (*call)(const void *, CFTypeRef);
    if (!action) return kAXErrorIllegalArgument;
    int32_t error = reach(e, "_bn_ax_perform", &call);
    return error ? error : call(OBJECT(e), action);
}
DX_FN(AXUIElementPerformAction);
static int32_t d_AXUIElementCopyActionDescription(CFTypeRef e, CFTypeRef action, CFTypeRef *out) {
    CFTypeRef (*describe)(CFTypeRef);
    if (!out || !action) return kAXErrorIllegalArgument;
    int32_t error = reach(e, "_NSAccessibilityActionDescription", &describe);
    if (error) return error;
    *out = describe(action);
    if (*out) d_CFRetain(*out);
    return *out ? 0 : kAXErrorFailure;
}
DX_FN(AXUIElementCopyActionDescription);
/* From the top left of the screen. */
static int32_t d_AXUIElementCopyElementAtPosition(CFTypeRef e, float x, float y, CFTypeRef *out) {
    int32_t (*call)(double, double, CFTypeRef *);
    if (!out) return kAXErrorIllegalArgument;
    *out = NULL;
    int32_t error = reach(e, "_bn_ax_copy_at", &call);
    return error ? error : call(x, y, out);
}
DX_FN(AXUIElementCopyElementAtPosition);
static int32_t d_AXUIElementPostKeyboardEvent(CFTypeRef element, uint16_t character, uint16_t key, Boolean down) {
    const struct element *e = as_element(element);
    if (!e || e->object) return e ? kAXErrorIllegalArgument : kAXErrorInvalidUIElement;
    if (e->pid && e->pid != getpid()) return kAXErrorCannotComplete;
    void *(*make)(void *, uint16_t, bool) = dx_registry_lookup("_CGEventCreateKeyboardEvent");
    void (*text)(void *, unsigned long, const uint16_t *) = dx_registry_lookup("_CGEventKeyboardSetUnicodeString");
    void (*post)(uint32_t, void *) = dx_registry_lookup("_CGEventPost");
    void *event = make ? make(NULL, key, down) : NULL;
    if (!event) return kAXErrorFailure;
    if (character) text(event, 1, &character);
    post(1, event);
    d_CFRelease(event);
    return 0;
}
DX_FN(AXUIElementPostKeyboardEvent);

/* ---- values ---- */

static const uint8_t value_sizes[] = {0, 16, 16, 32, 16, 4};     /* CGPoint, CGSize, CGRect, CFRange, AXError */
struct value { struct cf_object base; uint32_t type; uint8_t bytes[32]; };
static Boolean value_equal(const void *a, const void *b) {
    const struct value *x = a, *y = b;
    return x->type == y->type && !memcmp(x->bytes, y->bytes, sizeof x->bytes);
}
static CFHashCode value_hash(const void *a) { return cf_hash_bytes(((const struct value *)a)->bytes, 32); }
static const struct cf_ops value_ops = {NULL, value_equal, value_hash, NULL};
CF_TYPE_ID(AXValue, CF_AX_VALUE);
static CFTypeRef d_AXValueCreate(uint32_t type, const void *bytes) {
    struct value *v = type && type < sizeof value_sizes && bytes ? cf_alloc(NULL, sizeof *v, CF_AX_VALUE, &value_ops) : NULL;
    if (!v) return NULL;
    v->type = type;
    memcpy(v->bytes, bytes, value_sizes[type]);
    return v;
}
DX_FN(AXValueCreate);
static uint32_t d_AXValueGetType(CFTypeRef v) { return v && d_CFGetTypeID(v) == CF_AX_VALUE ? ((const struct value *)v)->type : 0; }
DX_FN(AXValueGetType);
static Boolean d_AXValueGetValue(CFTypeRef v, uint32_t type, void *out) {
    if (!out || !type || d_AXValueGetType(v) != type) return 0;
    memcpy(out, ((const struct value *)v)->bytes, value_sizes[type]);
    return 1;
}
DX_FN(AXValueGetValue);

/* ---- places in a text ---- */

/* Bytes whose meaning is their maker's. */
struct marker { struct cf_object base; CFIndex length; uint8_t bytes[]; };
static Boolean marker_equal(const void *a, const void *b) {
    const struct marker *x = a, *y = b;
    return x->length == y->length && !memcmp(x->bytes, y->bytes, (size_t)x->length);
}
static CFHashCode marker_hash(const void *a) { return cf_hash_bytes(((const struct marker *)a)->bytes, (size_t)((const struct marker *)a)->length); }
static const struct cf_ops marker_ops = {NULL, marker_equal, marker_hash, NULL};
CF_TYPE_ID(AXTextMarker, CF_AX_MARKER);
static struct marker *d_AXTextMarkerCreate(const void *allocator, const uint8_t *bytes, CFIndex length) {
    struct marker *m = length >= 0 && (bytes || !length) ? cf_alloc(allocator, sizeof *m + (size_t)length, CF_AX_MARKER, &marker_ops) : NULL;
    if (!m) return NULL;
    m->length = length;
    if (length) memcpy(m->bytes, bytes, (size_t)length);
    return m;
}
DX_FN(AXTextMarkerCreate);
static CFIndex d_AXTextMarkerGetLength(const struct marker *m) { return m ? m->length : 0; }
DX_FN(AXTextMarkerGetLength);
static const uint8_t *d_AXTextMarkerGetBytePtr(const struct marker *m) { return m ? m->bytes : NULL; }
DX_FN(AXTextMarkerGetBytePtr);

struct marker_range { struct cf_object base; const struct marker *start, *end; };
static void range_gone(void *o) {
    d_CFRelease(((struct marker_range *)o)->start);
    d_CFRelease(((struct marker_range *)o)->end);
}
static Boolean range_equal(const void *a, const void *b) {
    const struct marker_range *x = a, *y = b;
    return marker_equal(x->start, y->start) && marker_equal(x->end, y->end);
}
static CFHashCode range_hash(const void *a) {
    const struct marker_range *r = a;
    return marker_hash(r->start) * 31 + marker_hash(r->end);
}
static const struct cf_ops range_ops = {range_gone, range_equal, range_hash, NULL};
CF_TYPE_ID(AXTextMarkerRange, CF_AX_MARKER_RANGE);
static struct marker_range *d_AXTextMarkerRangeCreate(const void *allocator, const struct marker *start, const struct marker *end) {
    struct marker_range *r = start && end ? cf_alloc(allocator, sizeof *r, CF_AX_MARKER_RANGE, &range_ops) : NULL;
    if (r) r->start = d_CFRetain(start), r->end = d_CFRetain(end);
    return r;
}
DX_FN(AXTextMarkerRangeCreate);
static const void *d_AXTextMarkerRangeCopyStartMarker(const struct marker_range *r) { return r ? d_CFRetain(r->start) : NULL; }
DX_FN(AXTextMarkerRangeCopyStartMarker);
static const void *d_AXTextMarkerRangeCopyEndMarker(const struct marker_range *r) { return r ? d_CFRetain(r->end) : NULL; }
DX_FN(AXTextMarkerRangeCopyEndMarker);

/* ---- observers ---- */

struct watched { const struct element *element; const struct cf_string *name; void *context; struct watched *next; };
struct notice { CFTypeRef element, name, info; void *context; struct notice *next; };
struct observer {
    struct cf_object base;
    int32_t pid;
    void (*call)(struct observer *, CFTypeRef element, CFTypeRef name, void *context);
    void (*call_with_info)(struct observer *, CFTypeRef element, CFTypeRef name, CFTypeRef info, void *context);
    struct watched *watched;
    struct notice *notices;                           /* to be told when its run loop turns */
    void *source;
    struct observer *next;
};
static struct observer *observers;
static pthread_mutex_t observers_lock = PTHREAD_MUTEX_INITIALIZER;
static void notice_free(struct notice *n) {
    d_CFRelease(n->element);
    d_CFRelease(n->name);
    if (n->info) d_CFRelease(n->info);
    free(n);
}
static void watched_free(struct watched *w) {
    d_CFRelease(w->element);
    d_CFRelease(w->name);
    free(w);
}
static void observer_gone(void *object) {
    struct observer *o = object;
    pthread_mutex_lock(&observers_lock);
    struct observer **at = &observers;
    while (*at && *at != o) at = &(*at)->next;
    if (*at) *at = o->next;
    pthread_mutex_unlock(&observers_lock);
    for (struct watched *w = o->watched, *next; w; w = next) next = w->next, watched_free(w);
    for (struct notice *n = o->notices, *next; n; n = next) next = n->next, notice_free(n);
    void (*invalidate)(void *) = cf_foundation_function("_CFRunLoopSourceInvalidate");
    if (o->source && invalidate) invalidate(o->source);
    d_CFRelease(o->source);
}
static const struct cf_ops observer_ops = {observer_gone, NULL, NULL, NULL};
CF_TYPE_ID(AXObserver, CF_AX_OBSERVER);
static struct observer *as_observer(void *o) { return o && d_CFGetTypeID(o) == CF_AX_OBSERVER ? o : NULL; }

static void deliver(void *info) {
    struct observer *o = info;
    d_CFRetain(o);
    pthread_mutex_lock(&observers_lock);
    struct notice *n = o->notices;
    o->notices = NULL;
    pthread_mutex_unlock(&observers_lock);
    for (struct notice *next; n; n = next) {
        next = n->next;
        if (o->call) o->call(o, n->element, n->name, n->context);
        else o->call_with_info(o, n->element, n->name, n->info, n->context);
        notice_free(n);
    }
    d_CFRelease(o);
}
static int32_t observe(int32_t pid, void *call, void *call_with_info, struct observer **out) {
    /* CFRunLoopSourceContext; the source does not keep the observer */
    struct { CFIndex version; void *info, *retain, *release, *describe, *equal, *hash, *schedule, *cancel; void (*perform)(void *); } context = {.perform = deliver};
    void *(*create)(const void *, CFIndex, void *) = cf_foundation_function("_CFRunLoopSourceCreate");
    if (out) *out = NULL;
    if (!out || (!call && !call_with_info)) return kAXErrorIllegalArgument;
    if (pid != getpid()) return kAXErrorCannotComplete;
    struct observer *o = create ? cf_alloc(NULL, sizeof *o, CF_AX_OBSERVER, &observer_ops) : NULL;
    if (!o) return kAXErrorFailure;
    o->pid = pid;
    o->call = call, o->call_with_info = call_with_info;
    context.info = o;
    o->source = create(NULL, 0, &context);
    pthread_mutex_lock(&observers_lock);
    o->next = observers;
    observers = o;
    pthread_mutex_unlock(&observers_lock);
    *out = o;
    return 0;
}
static int32_t d_AXObserverCreate(int32_t pid, void *call, struct observer **out) { return observe(pid, call, NULL, out); }
DX_FN(AXObserverCreate);
static int32_t d_AXObserverCreateWithInfoCallback(int32_t pid, void *call, struct observer **out) { return observe(pid, NULL, call, out); }
DX_FN(AXObserverCreateWithInfoCallback);
static void *d_AXObserverGetRunLoopSource(void *observer) {
    struct observer *o = as_observer(observer);
    return o ? o->source : NULL;
}
DX_FN(AXObserverGetRunLoopSource);
static struct watched **find_watched(struct observer *o, const struct element *e, CFTypeRef name) {
    struct watched **at = &o->watched;
    while (*at && (!element_equal((*at)->element, e) || !d_CFEqual((*at)->name, name))) at = &(*at)->next;
    return at;
}
static int32_t d_AXObserverAddNotification(void *observer, CFTypeRef element, const struct cf_string *name, void *context) {
    struct observer *o = as_observer(observer);
    const struct element *e = as_element(element);
    if (!o) return kAXErrorInvalidUIElementObserver;
    if (!e || e->pid != o->pid) return e ? kAXErrorIllegalArgument : kAXErrorInvalidUIElement;
    if (!name) return kAXErrorIllegalArgument;
    void (*start)(void) = dx_global_lookup("_bn_ax_start_notices");
    if (!start) return kAXErrorCannotComplete;
    start();
    pthread_mutex_lock(&observers_lock);
    struct watched **at = find_watched(o, e, name), *w = *at ? NULL : calloc(1, sizeof *w);
    int32_t error = *at ? kAXErrorNotificationAlreadyRegistered : w ? 0 : kAXErrorFailure;
    if (w) *w = (struct watched){d_CFRetain(e), d_CFStringCreateCopy(NULL, CF_STR(name)), context, NULL}, *at = w;
    pthread_mutex_unlock(&observers_lock);
    return error;
}
DX_FN(AXObserverAddNotification);
static int32_t d_AXObserverRemoveNotification(void *observer, CFTypeRef element, const struct cf_string *name) {
    struct observer *o = as_observer(observer);
    const struct element *e = as_element(element);
    if (!o || !e || !name) return !o ? kAXErrorInvalidUIElementObserver : !e ? kAXErrorInvalidUIElement : kAXErrorIllegalArgument;
    pthread_mutex_lock(&observers_lock);
    struct watched **at = find_watched(o, e, name), *gone = *at;
    if (gone) *at = gone->next;
    pthread_mutex_unlock(&observers_lock);
    if (!gone) return kAXErrorNotificationNotRegistered;
    watched_free(gone);
    return 0;
}
DX_FN(AXObserverRemoveNotification);
/* Something happened to one of this program's objects (AppKit). Those that
 * watch the object, or the whole program, hear of it. */
static void bitten_ax_notify(const void *object, const struct cf_string *name, CFTypeRef info) {
    void (*signal)(void *) = cf_foundation_function("_CFRunLoopSourceSignal");
    if (!observers || !name || !signal) return;
    CFTypeRef element = bitten_ax_element(object);
    pthread_mutex_lock(&observers_lock);
    for (struct observer *o = observers; o; o = o->next)
        for (struct watched *w = o->watched; w; w = w->next) {
            if ((w->element->object && w->element->object != object) || !d_CFEqual(w->name, name)) continue;
            struct notice *n = calloc(1, sizeof *n), **end = &o->notices;
            if (!n) continue;
            *n = (struct notice){d_CFRetain(element), d_CFRetain(w->name), info ? d_CFRetain(info) : NULL, w->context, NULL};
            while (*end) end = &(*end)->next;
            *end = n;
            signal(o->source);
        }
    pthread_mutex_unlock(&observers_lock);
    d_CFRelease(element);
}
DX_EXPORT("_bitten_ax_notify", bitten_ax_notify);
