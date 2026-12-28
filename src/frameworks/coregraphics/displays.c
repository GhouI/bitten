/* CoreGraphics' display modes, capture and cursor calls: what games use to
 * take over the screen. There is one display, in one mode. */
#include <stdbool.h>
#include <stddef.h>

#include "../corefoundation/cf.h"

typedef struct { double x, y; } point;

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
static int32_t d_CGDisplayMoveCursorToPoint(uint32_t display, point p) {
    (void)display, (void)p;
    return 0;
}
DX_FN(CGDisplayMoveCursorToPoint);
