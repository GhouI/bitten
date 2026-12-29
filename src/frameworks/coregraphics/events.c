/* CoreGraphics: event sources and CGEvent objects. */
#include <stdarg.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#include "cgevent.h"

/* ---- event sources ----------------------------------------------------------------- */

/* All three states (combined, hardware, the program's own) are what reached
 * this program's windows. */
static bool d_CGEventSourceButtonState(int state, uint32_t button) { return button < 32 && cg_input_state().buttons >> button & 1; }
DX_FN(CGEventSourceButtonState);
static bool d_CGEventSourceKeyState(int state, uint16_t key) { return key < 128 && cg_input_state().keys[key]; }
DX_FN(CGEventSourceKeyState);
static uint64_t d_CGEventSourceFlagsState(int state) { return cg_input_state().flags; }
DX_FN(CGEventSourceFlagsState);

enum { ANY_INPUT = ~0u };                             /* kCGAnyInputEventType */
static double d_CGEventSourceSecondsSinceLastEventType(int state, uint32_t type) {
    struct cg_input in = cg_input_state();
    return cg_input_clock() - (type == ANY_INPUT ? in.last : type < 32 ? in.times[type] : 0);
}
DX_FN(CGEventSourceSecondsSinceLastEventType);
static uint32_t d_CGEventSourceCounterForEventType(int state, uint32_t type) {
    struct cg_input in = cg_input_state();
    return type == ANY_INPUT ? in.total : type < 32 ? in.counts[type] : 0;
}
DX_FN(CGEventSourceCounterForEventType);

static const struct cf_ops event_source_ops = {NULL, NULL, NULL, NULL};
struct cg_event_source { struct cf_object base; int state; };
static void *d_CGEventSourceCreate(int stateID) {
    struct cg_event_source *s = cf_alloc(NULL, sizeof *s, CF_CG_EVENT, &event_source_ops);
    if (s) s->state = stateID;
    return s;
}
DX_FN(CGEventSourceCreate);
static int d_CGEventSourceGetSourceStateID(const struct cg_event_source *s) { return s ? s->state : 0; }
DX_FN(CGEventSourceGetSourceStateID);

/* ---- events ---------------------------------------------------------------------------- */

static const struct cf_ops event_ops = {NULL, NULL, NULL, NULL};

struct cg_event *cg_event_new(void) { return cf_alloc(NULL, sizeof(struct cg_event), CF_CG_EVENT, &event_ops); }
void cg_event_set(struct cg_event *e, uint32_t field, int64_t v) { e->integers[field] = v, e->doubles[field] = (double)v; }

/* A new event is where the pointer is, with the modifiers held down. */
static struct cg_event *event_new(void) {
    struct cg_event *e = cg_event_new();
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    if (!e) return NULL;
    struct cg_input in = cg_input_state();
    e->location = in.pointer;
    e->flags = in.flags;
    e->timestamp = (uint64_t)t.tv_sec * 1000000000 + (uint64_t)t.tv_nsec;
    cg_event_set(e, CG_FIELD_SOURCE_PID, getpid());
    return e;
}

static struct cg_event *d_CGEventCreate(const void *source) { return event_new(); }
DX_FN(CGEventCreate);

static struct cg_event *d_CGEventCreateCopy(const struct cg_event *e) {
    if (!e) return NULL;
    struct cg_event *c = cg_event_new();
    if (!c) return NULL;
    struct cf_object base = c->base;
    memcpy(c, e, sizeof *c);
    c->base = base;
    return c;
}
DX_FN(CGEventCreateCopy);

static struct cg_event *d_CGEventCreateKeyboardEvent(const void *source, uint16_t key, bool down) {
    struct cg_event *e = event_new();
    if (e) {
        e->type = down ? 10 : 11;                     /* kCGEventKeyDown / KeyUp */
        cg_event_set(e, CG_FIELD_KEYCODE, key);
    }
    return e;
}
DX_FN(CGEventCreateKeyboardEvent);

static struct cg_event *d_CGEventCreateMouseEvent(const void *source, uint32_t type, CGPoint at, uint32_t button) {
    struct cg_event *e = event_new();
    if (e) {
        e->type = type;
        e->location = at;
        cg_event_set(e, CG_FIELD_BUTTON, button);
    }
    return e;
}
DX_FN(CGEventCreateMouseEvent);

/* Wheels: vertical, horizontal, depth. Units: 0 pixels, 1 lines (ten pixels). */
static struct cg_event *d_CGEventCreateScrollWheelEvent(const void *source, uint32_t units, uint32_t wheels, int32_t wheel1, ...) {
    struct cg_event *e = event_new();
    if (!e) return NULL;
    e->type = 22;                                     /* kCGEventScrollWheel */
    cg_event_set(e, CG_FIELD_CONTINUOUS, units == 0);
    va_list more;
    va_start(more, wheel1);
    for (uint32_t i = 0; i < wheels && i < 3; i++) {
        int32_t by = i ? va_arg(more, int32_t) : wheel1;
        cg_event_set(e, CG_FIELD_LINES + i, units ? by : by / 10);
        e->doubles[CG_FIELD_FIXED + i] = units ? by : by / 10.0;
        e->integers[CG_FIELD_FIXED + i] = (int64_t)(e->doubles[CG_FIELD_FIXED + i] * 65536);
        cg_event_set(e, CG_FIELD_POINTS + i, units ? by * 10 : by);
    }
    va_end(more);
    return e;
}
DX_FN(CGEventCreateScrollWheelEvent);

static uint32_t d_CGEventGetType(const struct cg_event *e) { return e ? e->type : 0; }
DX_FN(CGEventGetType);
static void d_CGEventSetType(struct cg_event *e, uint32_t t) { if (e) e->type = t; }
DX_FN(CGEventSetType);
static uint64_t d_CGEventGetFlags(const struct cg_event *e) { return e ? e->flags : 0; }
DX_FN(CGEventGetFlags);
static void d_CGEventSetFlags(struct cg_event *e, uint64_t f) { if (e) e->flags = f; }
DX_FN(CGEventSetFlags);
static uint64_t d_CGEventGetTimestamp(const struct cg_event *e) { return e ? e->timestamp : 0; }
DX_FN(CGEventGetTimestamp);
static void d_CGEventSetTimestamp(struct cg_event *e, uint64_t t) { if (e) e->timestamp = t; }
DX_FN(CGEventSetTimestamp);
static CGPoint d_CGEventGetLocation(const struct cg_event *e) { return e ? e->location : (CGPoint){0, 0}; }
DX_FN(CGEventGetLocation);
static void d_CGEventSetLocation(struct cg_event *e, CGPoint p) { if (e) e->location = p; }
DX_FN(CGEventSetLocation);
static int64_t d_CGEventGetIntegerValueField(const struct cg_event *e, uint32_t f) { return e && f < 256 ? e->integers[f] : 0; }
DX_FN(CGEventGetIntegerValueField);
static void d_CGEventSetIntegerValueField(struct cg_event *e, uint32_t f, int64_t v) { if (e && f < 256) cg_event_set(e, f, v); }
DX_FN(CGEventSetIntegerValueField);
static double d_CGEventGetDoubleValueField(const struct cg_event *e, uint32_t f) { return e && f < 256 ? e->doubles[f] : 0; }
DX_FN(CGEventGetDoubleValueField);
static void d_CGEventSetDoubleValueField(struct cg_event *e, uint32_t f, double v) { if (e && f < 256) e->doubles[f] = v, e->integers[f] = (int64_t)v; }
DX_FN(CGEventSetDoubleValueField);

/* The text a key event types; without one, its key's. */
static void d_CGEventKeyboardSetUnicodeString(struct cg_event *e, unsigned long n, const uint16_t *text) {
    if (!e || (n && !text)) return;
    e->text_length = n < 20 ? (uint32_t)n : 20;
    if (n) memcpy(e->text, text, e->text_length * sizeof *text);
}
DX_FN(CGEventKeyboardSetUnicodeString);
static void d_CGEventKeyboardGetUnicodeString(const struct cg_event *e, unsigned long room, unsigned long *n, uint16_t *text) {
    uint32_t have = e ? e->text_length : 0;
    if (have > room) have = (uint32_t)room;
    if (text && have) memcpy(text, e->text, have * sizeof *text);
    if (n) *n = have;
}
DX_FN(CGEventKeyboardGetUnicodeString);

/* An event as bytes. Apple's own layout is not published, so only our own
 * is read back. */
struct flat_event {
    char magic[4];
    uint32_t type, text_length, zero;
    uint64_t flags, timestamp;
    CGPoint location;
    int64_t integers[256];
    double doubles[256];
    uint16_t text[20];
};
static const void *d_CGEventCreateData(const void *allocator, const struct cg_event *e) {
    if (!e) return NULL;
    struct flat_event f = {{'B', 'N', 'E', 'V'}, e->type, e->text_length, 0, e->flags, e->timestamp, e->location, {0}, {0}, {0}};
    memcpy(f.integers, e->integers, sizeof f.integers);
    memcpy(f.doubles, e->doubles, sizeof f.doubles);
    memcpy(f.text, e->text, sizeof f.text);
    return d_CFDataCreate(allocator, (const uint8_t *)&f, sizeof f);
}
DX_FN(CGEventCreateData);
static struct cg_event *d_CGEventCreateFromData(const void *allocator, const struct cf_data *data) {
    struct flat_event f;
    if (!data || d_CFDataGetLength(data) != sizeof f) return NULL;
    memcpy(&f, d_CFDataGetBytePtr(data), sizeof f);
    struct cg_event *e = memcmp(f.magic, "BNEV", 4) || f.text_length > 20 ? NULL : cg_event_new();
    if (!e) return NULL;
    e->type = f.type, e->text_length = f.text_length, e->flags = f.flags, e->timestamp = f.timestamp, e->location = f.location;
    memcpy(e->integers, f.integers, sizeof f.integers);
    memcpy(e->doubles, f.doubles, sizeof f.doubles);
    memcpy(e->text, f.text, sizeof f.text);
    return e;
}
DX_FN(CGEventCreateFromData);
CF_TYPE_ID(CGEvent, CF_CG_EVENT);
