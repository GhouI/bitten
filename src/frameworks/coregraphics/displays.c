/* CoreGraphics: displays, their modes, capture and cursor calls: what games
 * use to take over the screen. There is one display, in one mode. */
#include <stdlib.h>

#include "cg.h"

void bitten_display_screen(double *width, double *height); /* display.c */
static void screen_dims(int *w, int *h) {
    double width, height;
    bitten_display_screen(&width, &height);
    *w = (int)width;
    *h = (int)height;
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
static void *d_CGDisplayCreateImageForRect(uint32_t display, CGRect r) { return NULL; }
DX_FN(CGDisplayCreateImageForRect);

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

/* A display keeps its UUID, so programs can remember things about it. */
static const void *d_CGDisplayCreateUUIDFromDisplayID(uint32_t display) {
    struct uuid { uint8_t bytes[16]; } id = {"bitten.display."};
    const void *(*create)(const void *, struct uuid) = dx_registry_lookup("_CFUUIDCreateFromUUIDBytes");
    id.bytes[15] = (uint8_t)display;
    return display == 1 ? create(NULL, id) : NULL;
}
DX_FN(CGDisplayCreateUUIDFromDisplayID);
static uint32_t d_CGDisplayGetDisplayIDFromUUID(const void *uuid) {
    const void *own = d_CGDisplayCreateUUIDFromDisplayID(1);
    bool same = uuid && d_CFEqual(uuid, own);
    d_CFRelease(own);
    return same;
}
DX_FN(CGDisplayGetDisplayIDFromUUID);
static int32_t d_CGWarpMouseCursorPosition(CGPoint p) { (void)p; return 0; }
DX_FN(CGWarpMouseCursorPosition);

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
/* The display has the one mode it runs in. */
static int32_t d_CGConfigureDisplayWithDisplayMode(void *config, uint32_t display, const void *mode, const void *options) {
    (void)config; (void)display; (void)mode; (void)options;
    return 0;
}
DX_FN(CGConfigureDisplayWithDisplayMode);

/* ---- modes, capture and the cursor ---- */

/* Whether to list also the modes that differ only in pixels a point. */
static const void *d_kCGDisplayShowDuplicateLowResolutionModes;
DX_EXPORT("_kCGDisplayShowDuplicateLowResolutionModes", &d_kCGDisplayShowDuplicateLowResolutionModes);
__attribute__((constructor)) static void mode_keys(void) {
    d_kCGDisplayShowDuplicateLowResolutionModes = d___CFStringMakeConstantString("kCGDisplayResolution");
}
/* Every mode the display has. */
static struct cf_array *d_CGDisplayCopyAllDisplayModes(uint32_t display, const void *options) {
    (void)options;
    const void *(*current)(uint32_t) = dx_registry_lookup("_CGDisplayCopyDisplayMode");
    const void *mode = current(display);
    struct cf_array *modes = d_CFArrayCreate(NULL, &mode, 1, &d_kCFTypeArrayCallBacks);
    d_CFRelease(mode);
    return modes;
}
DX_FN(CGDisplayCopyAllDisplayModes);
static struct cf_string *d_CGDisplayModeCopyPixelEncoding(const void *mode) {
    (void)mode;
    return d_CFStringCreateWithCString(NULL, "--------RRRRRRRRGGGGGGGGBBBBBBBB", CF_UTF8);
}
DX_FN(CGDisplayModeCopyPixelEncoding);
static uint32_t d_CGDisplayModeGetIOFlags(const void *mode) {
    (void)mode;
    return 7; /* valid, safe, default */
}
DX_FN(CGDisplayModeGetIOFlags);
static int32_t d_CGDisplayModeGetIODisplayModeID(const void *mode) {
    (void)mode;
    return 1;
}
DX_FN(CGDisplayModeGetIODisplayModeID);
static bool d_CGDisplayModeIsUsableForDesktopGUI(const void *mode) { return mode != NULL; }
DX_FN(CGDisplayModeIsUsableForDesktopGUI);

static uint32_t d_CGDisplayIDToOpenGLDisplayMask(uint32_t display) { return display == 1; }
DX_FN(CGDisplayIDToOpenGLDisplayMask);
static uint32_t d_CGOpenGLDisplayMaskToDisplayID(uint32_t mask) { return mask & 1; }
DX_FN(CGOpenGLDisplayMaskToDisplayID);
static uint32_t d_CGDisplayIOServicePort(uint32_t display) {
    (void)display;
    return 0;
}
DX_FN(CGDisplayIOServicePort);

static void *d_CGDisplayCopyColorSpace(uint32_t display) {
    (void)display;
    void *(*create)(void) = dx_registry_lookup("_CGColorSpaceCreateDeviceRGB");
    return create();
}
DX_FN(CGDisplayCopyColorSpace);

/* Nothing else draws on the display, so capturing it changes nothing. The
 * pointer is the viewer's: a program can neither move nor hide it here. */
static int32_t succeed(void) { return 0; }
DX_EXPORT("_CGCaptureAllDisplays", succeed);
DX_EXPORT("_CGReleaseAllDisplays", succeed);
DX_EXPORT("_CGDisplayHideCursor", succeed);
DX_EXPORT("_CGDisplayShowCursor", succeed);
DX_EXPORT("_CGAssociateMouseAndMouseCursorPosition", succeed);
static int32_t d_CGDisplayMoveCursorToPoint(uint32_t display, CGPoint p) {
    (void)display, (void)p;
    return 0;
}
DX_FN(CGDisplayMoveCursorToPoint);

/* ---- which displays a point or rectangle is on ---- */

static int32_t matching(CGRect r, uint32_t max, uint32_t *displays, uint32_t *count) {
    CGRect (*bounds)(uint32_t) = dx_registry_lookup("_CGDisplayBounds");
    CGRect d = bounds(1);
    bool on = r.origin.x < d.origin.x + d.size.width && r.origin.x + r.size.width >= d.origin.x &&
              r.origin.y < d.origin.y + d.size.height && r.origin.y + r.size.height >= d.origin.y;
    if (on && displays && max) displays[0] = 1;
    if (count) *count = on;
    return 0;
}
static int32_t d_CGGetDisplaysWithPoint(CGPoint p, uint32_t max, uint32_t *displays, uint32_t *count) {
    return matching((CGRect){p, {0, 0}}, max, displays, count);
}
DX_FN(CGGetDisplaysWithPoint);
static int32_t d_CGGetDisplaysWithRect(CGRect r, uint32_t max, uint32_t *displays, uint32_t *count) {
    return matching(r, max, displays, count);
}
DX_FN(CGGetDisplaysWithRect);

/* The one graphics device there is, whichever display is asked about. */
static void *d_CGDirectDisplayCopyCurrentMetalDevice(uint32_t display) {
    void *(*open)(const char *, int) = dx_registry_lookup("_dlopen");
    void *(*make)(void) = dx_global_lookup("_MTLCreateSystemDefaultDevice");
    if (!make && open && open("/System/Library/Frameworks/Metal.framework/Metal", 1)) make = dx_global_lookup("_MTLCreateSystemDefaultDevice");
    return display == 1 && make ? make() : NULL;
}
DX_FN(CGDirectDisplayCopyCurrentMetalDevice);
