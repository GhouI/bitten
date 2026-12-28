/* CoreGraphics: the window-server side programs query (window lists, event
 * sources) and CGEvent objects. There is no window server: the window list
 * is empty, no button is pressed and no input has arrived. CGEvents are
 * value holders, so programs that read and write their fields work. */
#include <stdarg.h>
#include <string.h>
#include <time.h>

#include "cg.h"

struct cf_string *d___CFStringMakeConstantString(const char *bytes);
typedef const void *CFArrayRef;

#define KEY(name)                                                                \
    static const void *d_##name;                                                 \
    DX_EXPORT("_" #name, &d_##name)
KEY(kCGWindowNumber);
KEY(kCGWindowStoreType);
KEY(kCGWindowLayer);
KEY(kCGWindowBounds);
KEY(kCGWindowSharingState);
KEY(kCGWindowAlpha);
KEY(kCGWindowOwnerPID);
KEY(kCGWindowMemoryUsage);
KEY(kCGWindowOwnerName);
KEY(kCGWindowName);
KEY(kCGWindowIsOnscreen);
KEY(kCGWindowBackingLocationVideoMemory);

__attribute__((constructor)) static void window_keys(void) {
#define SET(n, v) d_##n = d___CFStringMakeConstantString(v)
    SET(kCGWindowNumber, "kCGWindowNumber");
    SET(kCGWindowStoreType, "kCGWindowStoreType");
    SET(kCGWindowLayer, "kCGWindowLayer");
    SET(kCGWindowBounds, "kCGWindowBounds");
    SET(kCGWindowSharingState, "kCGWindowSharingState");
    SET(kCGWindowAlpha, "kCGWindowAlpha");
    SET(kCGWindowOwnerPID, "kCGWindowOwnerPID");
    SET(kCGWindowMemoryUsage, "kCGWindowMemoryUsage");
    SET(kCGWindowOwnerName, "kCGWindowOwnerName");
    SET(kCGWindowName, "kCGWindowName");
    SET(kCGWindowIsOnscreen, "kCGWindowIsOnscreen");
    SET(kCGWindowBackingLocationVideoMemory, "kCGWindowBackingLocationVideoMemory");
#undef SET
}

static CFArrayRef d_CGWindowListCopyWindowInfo(uint32_t option, uint32_t relativeTo) {
    return d_CFArrayCreate(NULL, NULL, 0, dx_registry_lookup("_kCFTypeArrayCallBacks"));
}
DX_FN(CGWindowListCopyWindowInfo);

static CFArrayRef d_CGWindowListCreate(uint32_t option, uint32_t relativeTo) {
    return d_CFArrayCreate(NULL, NULL, 0, NULL);
}
DX_FN(CGWindowListCreate);

/* ---- event sources ----------------------------------------------------------------- */

static bool d_CGEventSourceButtonState(int stateID, uint32_t button) { return false; }
DX_FN(CGEventSourceButtonState);
static bool d_CGEventSourceKeyState(int stateID, uint16_t key) { return false; }
DX_FN(CGEventSourceKeyState);
static uint64_t d_CGEventSourceFlagsState(int stateID) { return 0; }
DX_FN(CGEventSourceFlagsState);

/* No input ever arrives: the time since the last event is the time since
 * the process started. */
static double d_CGEventSourceSecondsSinceLastEventType(int stateID, uint32_t type) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    static double start = -1;
    double now = t.tv_sec + t.tv_nsec / 1e9;
    if (start < 0) start = now;
    return now - start;
}
DX_FN(CGEventSourceSecondsSinceLastEventType);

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

struct cg_event {
    struct cf_object base;
    uint32_t type;
    uint64_t flags, timestamp;
    CGPoint location;
    int64_t integers[256];
    double doubles[256];
};
static const struct cf_ops event_ops = {NULL, NULL, NULL, NULL};

static struct cg_event *event_new(void) { return cf_alloc(NULL, sizeof(struct cg_event), CF_CG_EVENT, &event_ops); }

static struct cg_event *d_CGEventCreate(const void *source) { return event_new(); }
DX_FN(CGEventCreate);

static struct cg_event *d_CGEventCreateCopy(const struct cg_event *e) {
    if (!e) return NULL;
    struct cg_event *c = event_new();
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
        e->integers[9] = key;                         /* kCGKeyboardEventKeycode */
    }
    return e;
}
DX_FN(CGEventCreateKeyboardEvent);

static struct cg_event *d_CGEventCreateMouseEvent(const void *source, uint32_t type, CGPoint at, uint32_t button) {
    struct cg_event *e = event_new();
    if (e) {
        e->type = type;
        e->location = at;
        e->integers[3] = button;                      /* kCGMouseEventButtonNumber */
    }
    return e;
}
DX_FN(CGEventCreateMouseEvent);

/* Wheels: vertical, horizontal, depth. Units: 0 pixels, 1 lines (ten pixels). */
static struct cg_event *d_CGEventCreateScrollWheelEvent(const void *source, uint32_t units, uint32_t wheels, int32_t wheel1, ...) {
    struct cg_event *e = event_new();
    if (!e) return NULL;
    e->type = 22;                                     /* kCGEventScrollWheel */
    e->integers[88] = units == 0;                     /* kCGScrollWheelEventIsContinuous */
    va_list more;
    va_start(more, wheel1);
    for (uint32_t i = 0; i < wheels && i < 3; i++) {
        int32_t by = i ? va_arg(more, int32_t) : wheel1;
        e->integers[11 + i] = units ? by : by / 10;   /* kCGScrollWheelEventDeltaAxis1... */
        e->integers[96 + i] = units ? by * 10 : by;   /* kCGScrollWheelEventPointDeltaAxis1... */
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
static void d_CGEventSetIntegerValueField(struct cg_event *e, uint32_t f, int64_t v) { if (e && f < 256) e->integers[f] = v; }
DX_FN(CGEventSetIntegerValueField);
static double d_CGEventGetDoubleValueField(const struct cg_event *e, uint32_t f) { return e && f < 256 ? e->doubles[f] : 0; }
DX_FN(CGEventGetDoubleValueField);
static void d_CGEventSetDoubleValueField(struct cg_event *e, uint32_t f, double v) { if (e && f < 256) e->doubles[f] = v; }
DX_FN(CGEventSetDoubleValueField);
/* No window server takes events. */
static void d_CGEventPost(int tap, const struct cg_event *e) {}
DX_FN(CGEventPost);
CF_TYPE_ID(CGEvent, CF_CG_EVENT);

/* ---- geometry as dictionaries ({X, Y, Width, Height} of CFNumbers) ------- */

static const char *const RECT_KEYS[] = {"X", "Y", "Width", "Height"};

static struct cf_dict *geometry_dict(const char *const *names, const double *v, int count) {
    const void *keys[4], *vals[4];
    for (int i = 0; i < count; i++) {
        keys[i] = d___CFStringMakeConstantString(names[i]);
        vals[i] = d_CFNumberCreate(NULL, 6 /* kCFNumberDoubleType */, &v[i]);
    }
    struct cf_dict *d = d_CFDictionaryCreate(NULL, keys, vals, count, &d_kCFTypeDictionaryKeyCallBacks,
                                             &d_kCFTypeDictionaryValueCallBacks);
    for (int i = 0; i < count; i++) d_CFRelease(vals[i]);
    return d;
}
static bool geometry_read(const struct cf_dict *d, const char *const *names, double *out, int count) {
    if (!d) return false;
    for (int i = 0; i < count; i++) {
        const void *num = d_CFDictionaryGetValue(d, d___CFStringMakeConstantString(names[i]));
        if (!num || d_CFGetTypeID(num) != CF_NUMBER) return false;
        d_CFNumberGetValue(num, 6, &out[i]);
    }
    return true;
}

static struct cf_dict *d_CGRectCreateDictionaryRepresentation(CGRect r) {
    double v[4] = {r.origin.x, r.origin.y, r.size.width, r.size.height};
    return geometry_dict(RECT_KEYS, v, 4);
}
DX_FN(CGRectCreateDictionaryRepresentation);
static bool d_CGRectMakeWithDictionaryRepresentation(const struct cf_dict *d, CGRect *r) {
    double v[4];
    if (!r || !geometry_read(d, RECT_KEYS, v, 4)) return false;
    *r = (CGRect){{v[0], v[1]}, {v[2], v[3]}};
    return true;
}
DX_FN(CGRectMakeWithDictionaryRepresentation);
static struct cf_dict *d_CGPointCreateDictionaryRepresentation(CGPoint p) {
    double v[2] = {p.x, p.y};
    return geometry_dict(RECT_KEYS, v, 2);
}
DX_FN(CGPointCreateDictionaryRepresentation);
static bool d_CGPointMakeWithDictionaryRepresentation(const struct cf_dict *d, CGPoint *p) {
    double v[2];
    if (!p || !geometry_read(d, RECT_KEYS, v, 2)) return false;
    *p = (CGPoint){v[0], v[1]};
    return true;
}
DX_FN(CGPointMakeWithDictionaryRepresentation);
static struct cf_dict *d_CGSizeCreateDictionaryRepresentation(CGSize s) {
    double v[2] = {s.width, s.height};
    return geometry_dict(RECT_KEYS + 2, v, 2);
}
DX_FN(CGSizeCreateDictionaryRepresentation);
static bool d_CGSizeMakeWithDictionaryRepresentation(const struct cf_dict *d, CGSize *s) {
    double v[2];
    if (!s || !geometry_read(d, RECT_KEYS + 2, v, 2)) return false;
    *s = (CGSize){v[0], v[1]};
    return true;
}
DX_FN(CGSizeMakeWithDictionaryRepresentation);

/* ---- display & window-server queries ---------------------------------- */

static void screen_dims(int *w, int *h) {
    *w = 1440;
    *h = 900;
    const char *env = getenv("BITTEN_SCREEN");
    if (env) {
        int a = 0, b = 0;
        if (sscanf(env, "%dx%d", &a, &b) == 2 && a > 0 && b > 0) { *w = a; *h = b; }
    }
}

static uint32_t d_CGMainDisplayID(void) { return 1; }
DX_FN(CGMainDisplayID);

static int32_t d_CGGetActiveDisplayList(uint32_t max_displays, uint32_t *active, uint32_t *count) {
    if (active && max_displays >= 1) active[0] = 1;
    if (count) *count = 1;
    return 0;
}
DX_FN(CGGetActiveDisplayList);

static CGRect d_CGDisplayBounds(uint32_t display) {
    (void)display;
    int w, h;
    screen_dims(&w, &h);
    return (CGRect){{0, 0}, {(double)w, (double)h}};
}
DX_FN(CGDisplayBounds);
/* Windows are separate surfaces of the host: there is no picture of a whole
 * screen, which is what macOS answers without the screen recording permission. */
static void *d_CGDisplayCreateImage(uint32_t display) { return NULL; }
DX_FN(CGDisplayCreateImage);

static size_t d_CGDisplayPixelsWide(uint32_t display) {
    (void)display;
    int w, h;
    screen_dims(&w, &h);
    return (size_t)w;
}
DX_FN(CGDisplayPixelsWide);

static size_t d_CGDisplayPixelsHigh(uint32_t display) {
    (void)display;
    int w, h;
    screen_dims(&w, &h);
    return (size_t)h;
}
DX_FN(CGDisplayPixelsHigh);

static uint32_t d_CGDisplayModelNumber(uint32_t display) { (void)display; return 1; }
DX_FN(CGDisplayModelNumber);
static uint32_t d_CGDisplayVendorNumber(uint32_t display) { (void)display; return 0x610; }
DX_FN(CGDisplayVendorNumber);
static uint32_t d_CGDisplaySerialNumber(uint32_t display) { (void)display; return 0; }
DX_FN(CGDisplaySerialNumber);
static uint32_t d_CGDisplayUnitNumber(uint32_t display) { (void)display; return 0; }
DX_FN(CGDisplayUnitNumber);
static uint32_t d_CGDisplayIsBuiltin(uint32_t display) { (void)display; return 1; }
DX_FN(CGDisplayIsBuiltin);
static uint8_t d_CGDisplayUsesForceToGray(void) { return 0; }
DX_FN(CGDisplayUsesForceToGray);
static uint32_t d_CGDisplayIsOnline(uint32_t display) { return display == 1 ? 1 : 0; }
DX_FN(CGDisplayIsOnline);
static uint32_t d_CGDisplayIsActive(uint32_t display) { return display == 1 ? 1 : 0; }
DX_FN(CGDisplayIsActive);
static uint32_t d_CGDisplayIsMain(uint32_t display) { return display == 1 ? 1 : 0; }
DX_FN(CGDisplayIsMain);
static uint32_t d_CGDisplayUsesOpenGLAcceleration(uint32_t display) { return display == 1; }
DX_FN(CGDisplayUsesOpenGLAcceleration);
static uint32_t d_CGDisplayIsAsleep(uint32_t display) { (void)display; return 0; }
DX_FN(CGDisplayIsAsleep);
static uint32_t d_CGDisplayIsInMirrorSet(uint32_t display) { (void)display; return 0; }
DX_FN(CGDisplayIsInMirrorSet);
static uint32_t d_CGDisplayMirrorsDisplay(uint32_t display) { (void)display; return 0; }
DX_FN(CGDisplayMirrorsDisplay);
static double d_CGDisplayRotation(uint32_t display) { (void)display; return 0.0; }
DX_FN(CGDisplayRotation);
static CGSize d_CGDisplayScreenSize(uint32_t display) { (void)display; return (CGSize){344.0, 215.0}; }
DX_FN(CGDisplayScreenSize);
static int32_t d_CGGetOnlineDisplayList(uint32_t max_displays, uint32_t *online_displays, uint32_t *display_count) {
    if (online_displays && max_displays >= 1) online_displays[0] = 1;
    if (display_count) *display_count = 1;
    return 0;
}
DX_FN(CGGetOnlineDisplayList);
static uint32_t d_CGDisplayGammaTableCapacity(uint32_t display) { (void)display; return 256; }
DX_FN(CGDisplayGammaTableCapacity);
static int32_t d_CGGetDisplayTransferByFormula(uint32_t display, float *rmin, float *rmax, float *rgam,
                                               float *gmin, float *gmax, float *ggam,
                                               float *bmin, float *bmax, float *bgam) {
    (void)display;
    if (rmin) *rmin = 0;
    if (rmax) *rmax = 1;
    if (rgam) *rgam = 1;
    if (gmin) *gmin = 0;
    if (gmax) *gmax = 1;
    if (ggam) *ggam = 1;
    if (bmin) *bmin = 0;
    if (bmax) *bmax = 1;
    if (bgam) *bgam = 1;
    return 0;
}
DX_FN(CGGetDisplayTransferByFormula);
static int32_t d_CGSetDisplayTransferByFormula(uint32_t display, float rmin, float rmax, float rgam,
                                               float gmin, float gmax, float ggam,
                                               float bmin, float bmax, float bgam) {
    (void)display; (void)rmin; (void)rmax; (void)rgam;
    (void)gmin; (void)gmax; (void)ggam; (void)bmin; (void)bmax; (void)bgam;
    return 0;
}
DX_FN(CGSetDisplayTransferByFormula);
static int32_t d_CGGetDisplayTransferByTable(uint32_t display, uint32_t cap, float *r, float *g, float *b, uint32_t *cnt) {
    (void)display;
    uint32_t n = cap > 256 ? 256 : cap;
    for (uint32_t i = 0; i < n; i++) {
        float v = n > 1 ? (float)i / (float)(n - 1) : 1.0f;
        if (r) r[i] = v;
        if (g) g[i] = v;
        if (b) b[i] = v;
    }
    if (cnt) *cnt = n;
    return 0;
}
DX_FN(CGGetDisplayTransferByTable);
static int32_t d_CGSetDisplayTransferByTable(uint32_t display, uint32_t cap, const float *r, const float *g, const float *b) {
    (void)display; (void)cap; (void)r; (void)g; (void)b;
    return 0;
}
DX_FN(CGSetDisplayTransferByTable);
static void d_CGDisplayRestoreColorSyncSettings(void) {}
DX_FN(CGDisplayRestoreColorSyncSettings);
/* Calls back for each colour profile a device has; no display here has one. */
static void d_ColorSyncIterateDeviceProfiles(void *callback, void *context) { (void)callback, (void)context; }
DX_FN(ColorSyncIterateDeviceProfiles);
static uint32_t d_CGDisplayIsInHWMirrorSet(uint32_t display) { (void)display; return 0; }
DX_FN(CGDisplayIsInHWMirrorSet);
static int32_t d_CGBeginDisplayConfiguration(void **config) {
    if (config) *config = (void *)1;
    return 0;
}
DX_FN(CGBeginDisplayConfiguration);
static int32_t d_CGConfigureDisplayMirrorOfDisplay(void *config, uint32_t display, uint32_t master) {
    (void)config; (void)display; (void)master;
    return 0;
}
DX_FN(CGConfigureDisplayMirrorOfDisplay);
static int32_t d_CGCompleteDisplayConfiguration(void *config, uint32_t option) {
    (void)config; (void)option;
    return 0;
}
DX_FN(CGCompleteDisplayConfiguration);
static int32_t d_CGCancelDisplayConfiguration(void *config) {
    (void)config;
    return 0;
}
DX_FN(CGCancelDisplayConfiguration);
static struct cf_dict *d_CoreDisplay_DisplayCreateInfoDictionary(uint32_t display) {
    (void)display;
    return d_CFDictionaryCreate(NULL, NULL, NULL, 0,
                                dx_registry_lookup("_kCFTypeDictionaryKeyCallBacks"),
                                dx_registry_lookup("_kCFTypeDictionaryValueCallBacks"));
}
DX_FN(CoreDisplay_DisplayCreateInfoDictionary);

struct cg_display_mode {
    struct cf_object base;
    size_t w, h;
    double refresh;
};
static const struct cf_ops display_mode_ops = {NULL, NULL, NULL, NULL};

static struct cg_display_mode *d_CGDisplayCopyDisplayMode(uint32_t display) {
    (void)display;
    int w, h;
    screen_dims(&w, &h);
    struct cg_display_mode *m = cf_alloc(NULL, sizeof *m, CF_CG_EVENT, &display_mode_ops);
    if (m) { m->w = (size_t)w; m->h = (size_t)h; m->refresh = 60.0; }
    return m;
}
DX_FN(CGDisplayCopyDisplayMode);

static double d_CGDisplayModeGetRefreshRate(const struct cg_display_mode *m) { return m ? m->refresh : 60.0; }
DX_FN(CGDisplayModeGetRefreshRate);
static size_t d_CGDisplayModeGetWidth(const struct cg_display_mode *m) { return m ? m->w : 1440; }
DX_FN(CGDisplayModeGetWidth);
static size_t d_CGDisplayModeGetHeight(const struct cg_display_mode *m) { return m ? m->h : 900; }
DX_FN(CGDisplayModeGetHeight);
static size_t d_CGDisplayModeGetPixelWidth(const struct cg_display_mode *m) { return m ? m->w : 1440; }
DX_FN(CGDisplayModeGetPixelWidth);
static size_t d_CGDisplayModeGetPixelHeight(const struct cg_display_mode *m) { return m ? m->h : 900; }
DX_FN(CGDisplayModeGetPixelHeight);

static float display_brightness = 0.75f;
static int32_t d_DisplayServicesGetBrightness(uint32_t display, float *brightness) {
    (void)display;
    if (brightness) *brightness = display_brightness;
    return 0;
}
DX_FN(DisplayServicesGetBrightness);
static int32_t d_DisplayServicesSetBrightness(uint32_t display, float brightness) {
    (void)display;
    display_brightness = brightness;
    return 0;
}
DX_FN(DisplayServicesSetBrightness);
static int32_t d_DisplayServicesCanChangeBrightness(uint32_t display) {
    (void)display;
    return 1;
}
DX_FN(DisplayServicesCanChangeBrightness);
static int32_t d_DisplayServicesBrightnessChanged(uint32_t display, double brightness) {
    (void)display;
    display_brightness = (float)brightness;
    return 0;
}
DX_FN(DisplayServicesBrightnessChanged);
static const void *d_CGDisplayModeRetain(const void *m) { return m ? d_CFRetain(m) : NULL; }
DX_FN(CGDisplayModeRetain);
static void d_CGDisplayModeRelease(const void *m) { if (m) d_CFRelease(m); }
DX_FN(CGDisplayModeRelease);
static int32_t d_CGDisplaySetDisplayMode(uint32_t d, const void *m, const void *o) { (void)d; (void)m; (void)o; return 0; }
DX_FN(CGDisplaySetDisplayMode);
static int32_t d_CGDisplayCapture(uint32_t d) { (void)d; return 0; }
DX_FN(CGDisplayCapture);
static int32_t d_CGDisplayRelease(uint32_t d) { (void)d; return 0; }
DX_FN(CGDisplayRelease);
static int32_t d_CGAcquireDisplayFadeReservation(float secs, uint32_t *token) { (void)secs; if (token) *token = 1; return 0; }
DX_FN(CGAcquireDisplayFadeReservation);
static int32_t d_CGReleaseDisplayFadeReservation(uint32_t token) { (void)token; return 0; }
DX_FN(CGReleaseDisplayFadeReservation);
static int32_t d_CGDisplayFade(uint32_t tok, float dur, float s, float e, float r, float g, float b, uint32_t sync) {
    (void)tok; (void)dur; (void)s; (void)e; (void)r; (void)g; (void)b; (void)sync; return 0;
}
DX_FN(CGDisplayFade);
static void d_CGRestorePermanentDisplayConfiguration(void) {}
DX_FN(CGRestorePermanentDisplayConfiguration);

static const void *d_CGDisplayCreateUUIDFromDisplayID(uint32_t d) {
    (void)d;
    const void *(*create_fn)(const void *) = dx_registry_lookup("_CFUUIDCreate");
    return create_fn ? create_fn(NULL) : NULL;
}
DX_FN(CGDisplayCreateUUIDFromDisplayID);
static uint32_t d_CGDisplayGetDisplayIDFromUUID(const void *uuid) { (void)uuid; return 1; }
DX_FN(CGDisplayGetDisplayIDFromUUID);

static int32_t d_CGWindowLevelForKey(int32_t key) {
    switch (key) {
    case 4: return 0;      /* kCGNormalWindowLevelKey */
    case 5: return 3;      /* kCGFloatingWindowLevelKey */
    case 6: return 8;      /* kCGTornOffMenuWindowLevelKey */
    case 7: return 20;     /* kCGDockWindowLevelKey */
    case 8: return 24;     /* kCGMainMenuWindowLevelKey */
    case 9: return 25;     /* kCGStatusWindowLevelKey */
    case 10: return 8;     /* kCGModalPanelWindowLevelKey */
    case 11: return 101;   /* kCGPopUpMenuWindowLevelKey */
    case 14: return 1000;  /* kCGScreenSaverWindowLevelKey */
    default: return 0;
    }
}
DX_FN(CGWindowLevelForKey);
static int32_t d_CGShieldingWindowLevel(void) { return 2147483628; }
DX_FN(CGShieldingWindowLevel);
static int32_t d_CGWarpMouseCursorPosition(CGPoint p) { (void)p; return 0; }
DX_FN(CGWarpMouseCursorPosition);
static struct cf_dict *d_CGSessionCopyCurrentDictionary(void) {
    return d_CFDictionaryCreate(NULL, NULL, NULL, 0,
                                dx_registry_lookup("_kCFTypeDictionaryKeyCallBacks"),
                                dx_registry_lookup("_kCFTypeDictionaryValueCallBacks"));
}
DX_FN(CGSessionCopyCurrentDictionary);
static uint32_t d_CGSMainConnectionID(void) { return 1; }
DX_FN(CGSMainConnectionID);
static int32_t d_CGSSetWindowBackgroundBlurRadius(uint32_t cid, uint32_t wid, int radius) {
    (void)cid; (void)wid; (void)radius; return 0;
}
DX_FN(CGSSetWindowBackgroundBlurRadius);
static int32_t d_CGSSetSymbolicHotKeyEnabled(int32_t hotKey, bool isEnabled) {
    (void)hotKey; (void)isEnabled; return 0;
}
DX_FN(CGSSetSymbolicHotKeyEnabled);
static bool d_CGSIsSymbolicHotKeyEnabled(int32_t hotKey) { (void)hotKey; return false; }
DX_FN(CGSIsSymbolicHotKeyEnabled);
static uint64_t d_CGSGetActiveSpace(uint32_t cid) { (void)cid; return 1; }
DX_FN(CGSGetActiveSpace);
static CFArrayRef d_CGSCopyManagedDisplaySpaces(uint32_t cid) {
    (void)cid;
    return d_CFArrayCreate(NULL, NULL, 0, dx_registry_lookup("_kCFTypeArrayCallBacks"));
}
DX_FN(CGSCopyManagedDisplaySpaces);
static CFArrayRef d_CGSCopySpacesForWindows(uint32_t cid, int32_t mask, CFArrayRef wids) {
    (void)cid; (void)mask; (void)wids;
    return d_CFArrayCreate(NULL, NULL, 0, dx_registry_lookup("_kCFTypeArrayCallBacks"));
}
DX_FN(CGSCopySpacesForWindows);
static struct cf_string *d_CGSCopyActiveMenuBarDisplayIdentifier(uint32_t cid) {
    (void)cid;
    return d_CFStringCreateWithCString(NULL, "00000000-0000-0000-0000-000000000001", CF_UTF8);
}
DX_FN(CGSCopyActiveMenuBarDisplayIdentifier);
static int32_t d_CGSCopyWindowProperty(uint32_t cid, uint32_t wid, const void *key, const void **out) {
    (void)cid; (void)wid; (void)key;
    if (out) *out = NULL;
    return 1000;
}
DX_FN(CGSCopyWindowProperty);
static CFArrayRef d_CGSCopyWindowsWithOptionsAndTags(uint32_t cid, uint32_t owner, CFArrayRef spaces, uint32_t opts,
                                                     int64_t *setTags, int64_t *clearTags) {
    (void)cid; (void)owner; (void)spaces; (void)opts; (void)setTags; (void)clearTags;
    return d_CFArrayCreate(NULL, NULL, 0, dx_registry_lookup("_kCFTypeArrayCallBacks"));
}
DX_FN(CGSCopyWindowsWithOptionsAndTags);
static CFArrayRef d_CGSHWCaptureWindowList(uint32_t cid, uint32_t *wids, uint32_t count, uint32_t opts) {
    (void)cid; (void)wids; (void)count; (void)opts;
    return d_CFArrayCreate(NULL, NULL, 0, dx_registry_lookup("_kCFTypeArrayCallBacks"));
}
DX_FN(CGSHWCaptureWindowList);
static uint64_t d_CGSManagedDisplayGetCurrentSpace(uint32_t cid, const void *display) {
    (void)cid; (void)display; return 1;
}
DX_FN(CGSManagedDisplayGetCurrentSpace);
static int32_t d_SLSRegisterConnectionNotifyProc(uint32_t cid, void *proc, uint32_t event, void *ctx) {
    (void)cid; (void)proc; (void)event; (void)ctx; return 0;
}
DX_FN(SLSRegisterConnectionNotifyProc);
static int32_t d_SLSRequestNotificationsForWindows(uint32_t cid, uint32_t *wids, int32_t count) {
    (void)cid; (void)wids; (void)count; return 0;
}
DX_FN(SLSRequestNotificationsForWindows);
static int32_t d_SLSSpaceSetFrontPSN(uint32_t cid, uint64_t sid, void *psn) {
    (void)cid; (void)sid; (void)psn; return 0;
}
DX_FN(SLSSpaceSetFrontPSN);
static bool d_SLSWindowIteratorAdvance(const void *it) { (void)it; return false; }
DX_FN(SLSWindowIteratorAdvance);
static struct cf_string *d_SLSWindowIteratorCopyTitle(const void *it) { (void)it; return NULL; }
DX_FN(SLSWindowIteratorCopyTitle);
static float d_SLSWindowIteratorGetAlpha(const void *it) { (void)it; return 1.0f; }
DX_FN(SLSWindowIteratorGetAlpha);
static uint64_t d_SLSWindowIteratorGetAttributes(const void *it) { (void)it; return 0; }
DX_FN(SLSWindowIteratorGetAttributes);
static int32_t d_SLSWindowIteratorGetLevel(const void *it) { (void)it; return 0; }
DX_FN(SLSWindowIteratorGetLevel);
static int32_t d_SLSWindowIteratorGetPID(const void *it) { (void)it; return 0; }
DX_FN(SLSWindowIteratorGetPID);
static uint32_t d_SLSWindowIteratorGetParentID(const void *it) { (void)it; return 0; }
DX_FN(SLSWindowIteratorGetParentID);
static uint32_t d_SLSWindowIteratorGetWindowID(const void *it) { (void)it; return 0; }
DX_FN(SLSWindowIteratorGetWindowID);
static void *d_CGEventTapCreate(uint32_t tap, uint32_t place, uint32_t opts, uint64_t mask,
                                void *cb, void *user) {
    (void)tap; (void)place; (void)opts; (void)mask; (void)cb; (void)user;
    static const uint8_t tag[4] = {'E', 'V', 'N', 'T'};
    return (void *)d_CFDataCreate(NULL, tag, sizeof tag);
}
DX_FN(CGEventTapCreate);
static void d_CGEventTapEnable(void *tap, bool enable) { (void)tap; (void)enable; }
DX_FN(CGEventTapEnable);
static bool d_CGEventTapIsEnabled(void *tap) { return tap != NULL; }
DX_FN(CGEventTapIsEnabled);
static CFArrayRef d_CGWindowListCreateDescriptionFromArray(CFArrayRef arr) {
    (void)arr;
    return d_CFArrayCreate(NULL, NULL, 0, dx_registry_lookup("_kCFTypeArrayCallBacks"));
}
DX_FN(CGWindowListCreateDescriptionFromArray);

static int32_t d_CGDisplayRegisterReconfigurationCallback(void *cb, void *userInfo) {
    (void)cb; (void)userInfo;
    return 0;
}
DX_FN(CGDisplayRegisterReconfigurationCallback);
static int32_t d_CGDisplayRemoveReconfigurationCallback(void *cb, void *userInfo) {
    (void)cb; (void)userInfo;
    return 0;
}
DX_FN(CGDisplayRemoveReconfigurationCallback);

/* ---- events and displays a window server would act on ---- */
static void d_CGEventPostToPSN(const void *process, const struct cg_event *e) { (void)process; (void)e; }
DX_FN(CGEventPostToPSN);
static int32_t d_CGEnableEventStateCombining(uint32_t on) { (void)on; return 0; }
DX_FN(CGEnableEventStateCombining);
static int32_t d_CGSetLocalEventsFilterDuringSuppressionState(uint32_t filter, uint32_t state) { (void)filter; (void)state; return 0; }
DX_FN(CGSetLocalEventsFilterDuringSuppressionState);
static int32_t d_CGSetLocalEventsSuppressionInterval(double seconds) { (void)seconds; return 0; }
DX_FN(CGSetLocalEventsSuppressionInterval);
/* The display has the one mode it runs in. */
static int32_t d_CGConfigureDisplayWithDisplayMode(void *config, uint32_t display, const void *mode, const void *options) {
    (void)config; (void)display; (void)mode; (void)options;
    return 0;
}
DX_FN(CGConfigureDisplayWithDisplayMode);
/* Other programs' windows cannot be read. */
static void *d_CGWindowListCreateImage(CGRect bounds, uint32_t which, uint32_t window, uint32_t options) {
    (void)bounds; (void)which; (void)window; (void)options;
    return NULL;
}
DX_FN(CGWindowListCreateImage);
