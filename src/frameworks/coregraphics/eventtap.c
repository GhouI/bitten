/* CoreGraphics: where input comes from and goes to. The display hands over
 * what is typed and clicked in this program's windows; that is all of the
 * session's input that is seen here. It passes the taps on its way to
 * AppKit, and posted events take the same way. */
#include <pthread.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#include "../display/display.h"
#include "cgevent.h"

static pthread_mutex_t input_lock = PTHREAD_MUTEX_INITIALIZER;
static struct cg_input input;

double cg_input_clock(void) {
    static double start = -1;
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    double now = (double)t.tv_sec + (double)t.tv_nsec / 1e9;
    if (start < 0) start = now;
    return now - start;
}
__attribute__((constructor)) static void start_clock(void) { cg_input_clock(); }
struct cg_input cg_input_state(void) {
    pthread_mutex_lock(&input_lock);
    struct cg_input now = input;
    pthread_mutex_unlock(&input_lock);
    return now;
}
static void remember(const struct cg_event *e) {
    static const struct { uint8_t type, button, down; } buttons[] = {
        {CG_LEFT_DOWN, 0, 1}, {CG_LEFT_UP, 0, 0}, {CG_RIGHT_DOWN, 1, 1}, {CG_RIGHT_UP, 1, 0}, {CG_OTHER_DOWN, 2, 1}, {CG_OTHER_UP, 2, 0}};
    pthread_mutex_lock(&input_lock);
    for (size_t i = 0; i < sizeof buttons / sizeof *buttons; i++)
        if (e->type == buttons[i].type) input.buttons = (input.buttons & ~(1u << buttons[i].button)) | (uint32_t)buttons[i].down << buttons[i].button;
    int64_t key = e->integers[CG_FIELD_KEYCODE];
    if ((e->type == CG_KEY_DOWN || e->type == CG_KEY_UP) && key >= 0 && key < 128) input.keys[key] = e->type == CG_KEY_DOWN;
    if (e->type < CG_KEY_DOWN || e->type > CG_FLAGS_CHANGED) input.pointer = e->location;
    input.flags = e->flags;
    input.counts[e->type & 31]++;
    input.total++;
    input.last = input.times[e->type & 31] = cg_input_clock();
    pthread_mutex_unlock(&input_lock);
}

/* ---- the display's events and ours ---- */

static CGPoint origin_of(uint32_t id) {
    CGPoint at = {0, 0};
    pthread_mutex_lock(&display_lock);
    for (struct window *w = display_windows; w; w = w->next) if (w->id == id) at = (CGPoint){w->x, w->y};
    pthread_mutex_unlock(&display_lock);
    return at;
}
/* The display counts left, middle, right. */
static const uint32_t mouse_types[3][3] = {{CG_LEFT_DOWN, CG_LEFT_UP, CG_LEFT_DRAGGED}, {CG_OTHER_DOWN, CG_OTHER_UP, CG_OTHER_DRAGGED},
                                           {CG_RIGHT_DOWN, CG_RIGHT_UP, CG_RIGHT_DRAGGED}};
static const uint32_t cg_button[3] = {0, 2, 1};

static struct cg_event *from_display(const struct bitten_display_event *d) {
    struct cg_event *e = cg_event_new();
    if (!e) return NULL;
    uint32_t button = d->button < 3 ? d->button : 0;
    CGPoint origin = origin_of(d->window);
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    e->timestamp = (uint64_t)t.tv_sec * 1000000000 + (uint64_t)t.tv_nsec;
    e->flags = d->modifiers;
    e->location = (CGPoint){origin.x + d->x, origin.y + d->y};
    cg_event_set(e, CG_FIELD_TARGET_PID, getpid());
    if (d->type == EV_KEY_DOWN || d->type == EV_KEY_UP) {
        e->type = d->key_code >= 54 && d->key_code <= 63 ? CG_FLAGS_CHANGED : d->type == EV_KEY_DOWN ? CG_KEY_DOWN : CG_KEY_UP;
        e->location = cg_input_state().pointer;
        cg_event_set(e, CG_FIELD_KEYCODE, d->key_code);
        struct cf_string *s = d_CFStringCreateWithCString(NULL, d->characters, CF_UTF8);
        CFIndex n = s ? d_CFStringGetLength(s) : 0;
        e->text_length = n < 20 ? (uint32_t)n : 20;
        if (s) d_CFStringGetCharacters(s, (CFRange){0, e->text_length}, e->text), d_CFRelease(s);
        return e;
    }
    cg_event_set(e, CG_FIELD_WINDOW, d->window);
    if (d->type == EV_SCROLL) {
        e->type = CG_SCROLL;
        double by[2] = {d->dy, d->dx};
        for (uint32_t i = 0; i < 2; i++) {
            cg_event_set(e, CG_FIELD_LINES + i, lround(by[i] / 10));
            cg_event_set(e, CG_FIELD_POINTS + i, lround(by[i]));
            e->doubles[CG_FIELD_FIXED + i] = by[i] / 10;
            e->integers[CG_FIELD_FIXED + i] = lround(by[i] / 10 * 65536);
        }
        cg_event_set(e, CG_FIELD_CONTINUOUS, 1);
        return e;
    }
    e->type = d->type == EV_MOUSE_MOVED ? CG_MOVED : mouse_types[button][d->type == EV_MOUSE_DOWN ? 0 : d->type == EV_MOUSE_UP ? 1 : 2];
    cg_event_set(e, CG_FIELD_BUTTON, d->type == EV_MOUSE_MOVED ? 0 : cg_button[button]);
    cg_event_set(e, CG_FIELD_CLICKS, d->type == EV_MOUSE_DOWN || d->type == EV_MOUSE_UP);
    return e;
}
/* Back again; the window stays as it is. False for what the display has no
 * event for. */
static bool to_display(const struct cg_event *e, struct bitten_display_event *d) {
    d->modifiers = (uint32_t)e->flags;
    if (e->type >= CG_KEY_DOWN && e->type <= CG_FLAGS_CHANGED) {
        d->key_code = (uint32_t)e->integers[CG_FIELD_KEYCODE];
        /* a modifier key's own bit says which way it went */
        d->type = e->type == CG_KEY_UP ? EV_KEY_UP : EV_KEY_DOWN;
        d->characters[0] = 0;
        struct cf_string *s = d_CFStringCreateWithCharacters(NULL, e->text, e->text_length);
        if (s) d_CFStringGetCString(s, d->characters, sizeof d->characters, CF_UTF8), d_CFRelease(s);
        return true;
    }
    CGPoint origin = origin_of(d->window);
    d->x = e->location.x - origin.x, d->y = e->location.y - origin.y;
    if (e->type == CG_SCROLL) {
        d->type = EV_SCROLL;
        d->dy = (double)e->integers[CG_FIELD_POINTS], d->dx = (double)e->integers[CG_FIELD_POINTS + 1];
        return true;
    }
    if (e->type == CG_MOVED) { d->type = EV_MOUSE_MOVED; return true; }
    for (uint32_t b = 0; b < 3; b++)
        for (uint32_t k = 0; k < 3; k++)
            if (mouse_types[b][k] == e->type) {
                static const uint32_t kinds[3] = {EV_MOUSE_DOWN, EV_MOUSE_UP, EV_MOUSE_DRAGGED};
                d->type = kinds[k], d->button = b;
                return true;
            }
    return false;
}

/* ---- taps ---- */

struct mach_port {
    struct cf_object base;
    bool valid, listening, enabled, only_listens;     /* listening: it has a run loop source */
    uint32_t id, where, options;
    uint64_t mask;
    int32_t pid;                                      /* whose events, or 0 for anyone's */
    struct cg_event *(*call)(void *proxy, uint32_t type, struct cg_event *e, void *info);
    void *info;
    struct mach_port *next;
};
static struct mach_port *taps;
static pthread_mutex_t taps_lock = PTHREAD_MUTEX_INITIALIZER;

static void port_gone(void *o) {
    pthread_mutex_lock(&taps_lock);
    for (struct mach_port **at = &taps; *at; at = &(*at)->next) if (*at == o) { *at = (*at)->next; break; }
    pthread_mutex_unlock(&taps_lock);
}
static const struct cf_ops port_ops = {port_gone, NULL, NULL, NULL};
CF_TYPE_ID(CFMachPort, CF_MACH_PORT);

static struct mach_port *tap_new(int32_t pid, uint32_t where, uint32_t place, uint32_t options, uint64_t mask, void *call, void *info) {
    static uint32_t ids;
    struct mach_port *p = call ? cf_alloc(NULL, sizeof *p, CF_MACH_PORT, &port_ops) : NULL;
    if (!p) return NULL;
    p->valid = p->enabled = true;
    p->only_listens = options == 1;                   /* kCGEventTapOptionListenOnly */
    p->where = where, p->options = options, p->mask = mask, p->pid = pid;
    p->call = call, p->info = info;
    pthread_mutex_lock(&taps_lock);
    p->id = ++ids;
    struct mach_port **at = &taps;
    if (place) while (*at) at = &(*at)->next;         /* kCGTailAppendEventTap */
    p->next = *at;
    *at = p;
    pthread_mutex_unlock(&taps_lock);
    return p;
}
static void *d_CGEventTapCreate(uint32_t where, uint32_t place, uint32_t options, uint64_t mask, void *call, void *info) {
    return tap_new(0, where, place, options, mask, call, info);
}
DX_FN(CGEventTapCreate);
/* A tap here sees this program's own input, for which a Mac asks nobody. */
static bool d_CGPreflightListenEventAccess(void) { return true; }
DX_FN(CGPreflightListenEventAccess);
static bool d_CGRequestListenEventAccess(void) { return true; }
DX_FN(CGRequestListenEventAccess);
static bool d_CGPreflightPostEventAccess(void) { return true; }
DX_FN(CGPreflightPostEventAccess);
static bool d_CGRequestPostEventAccess(void) { return true; }
DX_FN(CGRequestPostEventAccess);
static void *d_CGEventTapCreateForPid(int32_t pid, uint32_t place, uint32_t options, uint64_t mask, void *call, void *info) {
    return tap_new(pid, 3 /* kCGAnnotatedSessionEventTap */, place, options, mask, call, info);
}
DX_FN(CGEventTapCreateForPid);
static struct mach_port *as_port(void *port) { return port && d_CFGetTypeID(port) == CF_MACH_PORT ? port : NULL; }
static void d_CGEventTapEnable(void *port, bool enable) {
    struct mach_port *p = as_port(port);
    if (p) p->enabled = enable;
}
DX_FN(CGEventTapEnable);
static bool d_CGEventTapIsEnabled(void *port) {
    struct mach_port *p = as_port(port);
    return p && p->valid && p->enabled;
}
DX_FN(CGEventTapIsEnabled);

/* CFMachPort, of which taps are the only ones here. */
static void d_CFMachPortInvalidate(void *port) {
    struct mach_port *p = as_port(port);
    if (p) p->valid = false;
}
DX_FN(CFMachPortInvalidate);
static Boolean d_CFMachPortIsValid(void *port) {
    struct mach_port *p = as_port(port);
    return p ? p->valid : port != NULL;
}
DX_FN(CFMachPortIsValid);
static void *d_CFMachPortCreateRunLoopSource(const void *allocator, void *port, CFIndex order) {
    struct mach_port *p = as_port(port);
    void *(*create)(const void *, CFIndex, void *) = port ? dx_global_lookup("_CFRunLoopSourceCreate") : NULL;
    if (!create || (p && !p->valid)) return NULL;
    if (p) p->listening = true;
    return create(allocator, order, NULL);
}
DX_FN(CFMachPortCreateRunLoopSource);

/* CGEventTapInformation */
struct tap_information {
    uint32_t id, where, options;
    uint64_t mask;
    int32_t tapping, tapped;
    bool enabled;
    float least, average, most;
};
_Static_assert(sizeof(struct tap_information) == 48, "CGEventTapInformation");
static int32_t d_CGGetEventTapList(uint32_t room, struct tap_information *list, uint32_t *count) {
    uint32_t n = 0;
    pthread_mutex_lock(&taps_lock);
    for (struct mach_port *p = taps; p; p = p->next) {
        if (!p->valid) continue;
        if (list && n < room) list[n] = (struct tap_information){p->id, p->where, p->options, p->mask, getpid(), p->pid, p->enabled, 0, 0, 0};
        if (!list || n < room) n++;
    }
    pthread_mutex_unlock(&taps_lock);
    if (count) *count = n;
    return 0;
}
DX_FN(CGGetEventTapList);

/* Called on the thread that takes the event from the display, not on the one
 * whose run loop has the tap's source: the answer is needed before the event
 * goes on. NULL when a tap has kept it. */
static struct cg_event *through_taps(struct cg_event *e, bool *changed) {
    struct mach_port *in_turn[64];
    size_t n = 0;
    pthread_mutex_lock(&taps_lock);
    for (struct mach_port *p = taps; p && n < 64; p = p->next)
        if (p->valid && p->enabled && p->listening && (!p->pid || p->pid == getpid())) in_turn[n++] = cg_retain(p);
    pthread_mutex_unlock(&taps_lock);
    for (size_t i = 0; i < n; i++) {
        struct mach_port *p = in_turn[i];
        if (e && p->mask >> e->type & 1) {
            struct cg_event *answer = p->call(p, e->type, e, p->info);
            if (!p->only_listens) *changed = true;
            if (!p->only_listens && answer != e) {
                /* another event in its place, which the callback's caller releases */
                cg_release(e);
                e = answer;
            }
        }
        cg_release(p);
    }
    return e;
}

bool carbon_hot_key(uint32_t code, uint64_t flags, bool down);   /* carbon/events.c */
/* An event the display has for AppKit: false when it goes no further. */
bool cg_event_arrives(struct bitten_display_event *d) {
    if (d->type < EV_MOUSE_DOWN || d->type > EV_KEY_UP) return true;       /* a window's own business */
    struct cg_event *e = from_display(d);
    if (!e) return true;
    bool changed = false;
    if (taps) e = through_taps(e, &changed);
    if (!e) return false;
    remember(e);
    bool goes = !changed || to_display(e, d);
    if ((e->type == CG_KEY_DOWN || e->type == CG_KEY_UP) && carbon_hot_key((uint32_t)e->integers[CG_FIELD_KEYCODE], e->flags, e->type == CG_KEY_DOWN)) goes = false;
    cg_release(e);
    return goes;
}

/* ---- posting ---- */

/* The window in front at a point; a button that is down keeps its own. */
static uint32_t window_at(CGPoint at) {
    const struct window *best = NULL;
    pthread_mutex_lock(&display_lock);
    for (const struct window *w = display_windows; w; w = w->next) {
        if (w->closed || !w->rgba || w->flags & 128 /* miniaturized */) continue;
        if (at.x < w->x || at.y < w->y || at.x >= w->x + (double)w->width || at.y >= w->y + (double)w->height) continue;
        if (!best || w->level > best->level || (w->level == best->level && w->front > best->front)) best = w;
    }
    uint32_t id = best ? best->id : 0;
    pthread_mutex_unlock(&display_lock);
    return id;
}
static void d_CGEventPost(int where, const struct cg_event *e) {
    static uint32_t held;
    if (!e) return;
    struct bitten_display_event d = {0};
    if (e->type < CG_KEY_DOWN || e->type > CG_FLAGS_CHANGED) {
        bool down = e->type == CG_LEFT_DOWN || e->type == CG_RIGHT_DOWN || e->type == CG_OTHER_DOWN;
        bool goes_on = e->type != CG_MOVED && e->type != CG_SCROLL && !down;
        d.window = goes_on && held ? held : window_at(e->location);
        if (down) held = d.window;
        else if (e->type == CG_LEFT_UP || e->type == CG_RIGHT_UP || e->type == CG_OTHER_UP) held = 0;
        if (!d.window) return;                        /* what lies there is not ours to click */
    }
    if (to_display(e, &d)) display_push_event(&d);
}
DX_FN(CGEventPost);
static void d_CGEventPostToPid(int32_t pid, const struct cg_event *e) { if (pid == getpid()) d_CGEventPost(0, e); }
DX_FN(CGEventPostToPid);
/* From inside a tap's callback: on to where the tapped event would go. */
static void d_CGEventTapPostEvent(void *proxy, const struct cg_event *e) { d_CGEventPost(0, e); }
DX_FN(CGEventTapPostEvent);
/* A process serial number is {0, 2} for the caller (kCurrentProcess), or
 * holds the process id (carbon.c). */
static void d_CGEventPostToPSN(const uint32_t *process, const struct cg_event *e) {
    if (process && !process[0] && (process[1] == 2 || process[1] == (uint32_t)getpid())) d_CGEventPost(0, e);
}
DX_FN(CGEventPostToPSN);

static int32_t d_CGEnableEventStateCombining(uint32_t on) { return 0; }
DX_FN(CGEnableEventStateCombining);
static int32_t d_CGSetLocalEventsFilterDuringSuppressionState(uint32_t filter, uint32_t state) { return 0; }
DX_FN(CGSetLocalEventsFilterDuringSuppressionState);
static int32_t d_CGSetLocalEventsSuppressionInterval(double seconds) { return 0; }
DX_FN(CGSetLocalEventsSuppressionInterval);
