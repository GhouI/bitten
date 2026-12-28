/* CoreGraphics: the window server's side: window lists, window levels, the
 * session and spaces. There is no window server: the window list is empty and
 * other programs' windows cannot be read. */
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
static CFArrayRef d_CGWindowListCreateDescriptionFromArray(CFArrayRef arr) {
    (void)arr;
    return d_CFArrayCreate(NULL, NULL, 0, dx_registry_lookup("_kCFTypeArrayCallBacks"));
}
DX_FN(CGWindowListCreateDescriptionFromArray);
/* Other programs' windows cannot be read. */
static void *d_CGWindowListCreateImage(CGRect bounds, uint32_t which, uint32_t window, uint32_t options) {
    (void)bounds; (void)which; (void)window; (void)options;
    return NULL;
}
DX_FN(CGWindowListCreateImage);
