/* Carbon (HIToolbox) and the pieces of CoreServices Mac apps still call:
 * Text Input Sources (TIS), UCKeyTranslate, Carbon Event handlers and
 * hot keys, LMGetKbdType, Launch Services registration and quarantine keys.
 *
 * Keyboard: one input source, the US keyboard layout. It is a CF
 * dictionary of its properties, so TISGetInputSourceProperty is a lookup
 * and CFRetain/CFRelease work on it. Its layout data
 * (kTISPropertyUnicodeKeyLayoutData) is a table of bitten's own format
 * (not Apple's 'uchr' resource), which UCKeyTranslate below reads: the
 * ANSI virtual key codes, unshifted and shifted, with Control, Caps Lock
 * and the function keys.
 *
 * Carbon events: with no window server there are no keyboard or hot-key
 * events, so handlers and hot keys are accepted, kept, and never called.
 * Written from Apple's public documentation and headers' documented
 * values. */
#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "dx.h"

typedef const void *CFTypeRef;
typedef int32_t OSStatus;

enum {
    noErr = 0,
    paramErr = -50,
    eventParameterNotFoundErr = -9870,
    kUCKeyActionDown = 0, kUCKeyActionUp = 1, kUCKeyActionAutoKey = 2, kUCKeyActionDisplay = 3,
};

/* ---- CoreFoundation, by symbol ------------------------------------------ */

static void *cf(const char *name) {
    void *p = dx_registry_lookup(name);
    if (!p) dx_fatal("carbon: %s is missing", name);
    return p;
}

static CFTypeRef cfstr(const char *s) {
    CFTypeRef (*make)(const char *) = cf("___CFStringMakeConstantString");
    return make(s);
}

/* ---- constants ----------------------------------------------------------- */

#define CF_CONSTANT(name)                                                        \
    static CFTypeRef d_##name;                                                   \
    DX_EXPORT("_" #name, &d_##name)
CF_CONSTANT(kTISPropertyInputSourceCategory);
CF_CONSTANT(kTISPropertyInputSourceType);
CF_CONSTANT(kTISPropertyInputSourceIsASCIICapable);
CF_CONSTANT(kTISPropertyInputSourceIsEnableCapable);
CF_CONSTANT(kTISPropertyInputSourceIsSelectCapable);
CF_CONSTANT(kTISPropertyInputSourceIsEnabled);
CF_CONSTANT(kTISPropertyInputSourceIsSelected);
CF_CONSTANT(kTISPropertyInputSourceID);
CF_CONSTANT(kTISPropertyBundleID);
CF_CONSTANT(kTISPropertyInputModeID);
CF_CONSTANT(kTISPropertyLocalizedName);
CF_CONSTANT(kTISPropertyInputSourceLanguages);
CF_CONSTANT(kTISPropertyUnicodeKeyLayoutData);
CF_CONSTANT(kTISCategoryKeyboardInputSource);
CF_CONSTANT(kTISCategoryPaletteInputSource);
CF_CONSTANT(kTISCategoryInkInputSource);
CF_CONSTANT(kTISTypeKeyboardLayout);
CF_CONSTANT(kTISTypeKeyboardInputMethodWithoutModes);
CF_CONSTANT(kTISTypeKeyboardInputMethodModeEnabled);
CF_CONSTANT(kTISTypeKeyboardInputMode);
CF_CONSTANT(kTISTypeCharacterPalette);
CF_CONSTANT(kTISTypeKeyboardViewer);
CF_CONSTANT(kTISTypeInk);
CF_CONSTANT(kTISNotifySelectedKeyboardInputSourceChanged);
CF_CONSTANT(kTISNotifyEnabledKeyboardInputSourcesChanged);
CF_CONSTANT(kLSQuarantineAgentNameKey);
CF_CONSTANT(kLSQuarantineAgentBundleIdentifierKey);
CF_CONSTANT(kLSQuarantineTimeStampKey);
CF_CONSTANT(kLSQuarantineTypeKey);
CF_CONSTANT(kLSQuarantineTypeWebDownload);
CF_CONSTANT(kLSQuarantineTypeOtherDownload);
CF_CONSTANT(kLSQuarantineTypeEmailAttachment);
CF_CONSTANT(kLSQuarantineTypeInstantMessageAttachment);
CF_CONSTANT(kLSQuarantineTypeCalendarEventAttachment);
CF_CONSTANT(kLSQuarantineTypeOtherAttachment);
CF_CONSTANT(kLSQuarantineOriginURLKey);
CF_CONSTANT(kLSQuarantineDataURLKey);
CF_CONSTANT(kAXTrustedCheckOptionPrompt);
CF_CONSTANT(kLSSharedFileListSessionLoginItems);
CF_CONSTANT(kLSSharedFileListGlobalLoginItems);
CF_CONSTANT(kLSSharedFileListItemLast);
CF_CONSTANT(kLSSharedFileListItemBeforeFirst);

/* Values as Apple's frameworks define them. */
__attribute__((constructor)) static void carbon_constants(void) {
#define SET(name, value) d_##name = cfstr(value)
    SET(kTISPropertyInputSourceCategory, "TISPropertyInputSourceCategory");
    SET(kTISPropertyInputSourceType, "TISPropertyInputSourceType");
    SET(kTISPropertyInputSourceIsASCIICapable, "TISPropertyInputSourceIsASCIICapable");
    SET(kTISPropertyInputSourceIsEnableCapable, "TISPropertyInputSourceIsEnableCapable");
    SET(kTISPropertyInputSourceIsSelectCapable, "TISPropertyInputSourceIsSelectCapable");
    SET(kTISPropertyInputSourceIsEnabled, "TISPropertyInputSourceIsEnabled");
    SET(kTISPropertyInputSourceIsSelected, "TISPropertyInputSourceIsSelected");
    SET(kTISPropertyInputSourceID, "TISPropertyInputSourceID");
    SET(kTISPropertyBundleID, "TISPropertyBundleID");
    SET(kTISPropertyInputModeID, "TISPropertyInputModeID");
    SET(kTISPropertyLocalizedName, "TISPropertyLocalizedName");
    SET(kTISPropertyInputSourceLanguages, "TISPropertyInputSourceLanguages");
    SET(kTISPropertyUnicodeKeyLayoutData, "TISPropertyUnicodeKeyLayoutData");
    SET(kTISCategoryKeyboardInputSource, "TISCategoryKeyboardInputSource");
    SET(kTISCategoryPaletteInputSource, "TISCategoryPaletteInputSource");
    SET(kTISCategoryInkInputSource, "TISCategoryInkInputSource");
    SET(kTISTypeKeyboardLayout, "TISTypeKeyboardLayout");
    SET(kLSSharedFileListSessionLoginItems, "com.apple.LSSharedFileList.SessionLoginItems");
    SET(kLSSharedFileListGlobalLoginItems, "com.apple.LSSharedFileList.GlobalLoginItems");
    SET(kLSSharedFileListItemLast, "kLSSharedFileListItemLast");
    SET(kLSSharedFileListItemBeforeFirst, "kLSSharedFileListItemBeforeFirst");
    SET(kTISTypeKeyboardInputMethodWithoutModes, "TISTypeKeyboardInputMethodWithoutModes");
    SET(kTISTypeKeyboardInputMethodModeEnabled, "TISTypeKeyboardInputMethodModeEnabled");
    SET(kTISTypeKeyboardInputMode, "TISTypeKeyboardInputMode");
    SET(kTISTypeCharacterPalette, "TISTypeCharacterPalette");
    SET(kTISTypeKeyboardViewer, "TISTypeKeyboardViewer");
    SET(kTISTypeInk, "TISTypeInk");
    SET(kTISNotifySelectedKeyboardInputSourceChanged, "AppleSelectedInputSourcesChangedNotification");
    SET(kTISNotifyEnabledKeyboardInputSourcesChanged, "AppleEnabledInputSourcesChangedNotification");
    SET(kLSQuarantineAgentNameKey, "LSQuarantineAgentName");
    SET(kLSQuarantineAgentBundleIdentifierKey, "LSQuarantineAgentBundleIdentifier");
    SET(kLSQuarantineTimeStampKey, "LSQuarantineTimeStamp");
    SET(kLSQuarantineTypeKey, "LSQuarantineType");
    SET(kLSQuarantineTypeWebDownload, "LSQuarantineTypeWebDownload");
    SET(kLSQuarantineTypeOtherDownload, "LSQuarantineTypeOtherDownload");
    SET(kLSQuarantineTypeEmailAttachment, "LSQuarantineTypeEmailAttachment");
    SET(kLSQuarantineTypeInstantMessageAttachment, "LSQuarantineTypeInstantMessageAttachment");
    SET(kLSQuarantineTypeCalendarEventAttachment, "LSQuarantineTypeCalendarEventAttachment");
    SET(kLSQuarantineTypeOtherAttachment, "LSQuarantineTypeOtherAttachment");
    SET(kLSQuarantineOriginURLKey, "LSQuarantineOriginURL");
    SET(kLSQuarantineDataURLKey, "LSQuarantineDataURL");
    SET(kAXTrustedCheckOptionPrompt, "AXTrustedCheckOptionPrompt");
#undef SET
}

/* ---- the US keyboard layout ------------------------------------------- */

/* Characters for the ANSI virtual key codes (kVK_ANSI_* and friends),
 * unshifted and shifted. 0 means no character. */
static const char US_PLAIN[128] = {
    [0] = 'a', [1] = 's', [2] = 'd', [3] = 'f', [4] = 'h', [5] = 'g', [6] = 'z', [7] = 'x',
    [8] = 'c', [9] = 'v', [10] = '\xa7', [11] = 'b', [12] = 'q', [13] = 'w', [14] = 'e', [15] = 'r',
    [16] = 'y', [17] = 't', [18] = '1', [19] = '2', [20] = '3', [21] = '4', [22] = '6', [23] = '5',
    [24] = '=', [25] = '9', [26] = '7', [27] = '-', [28] = '8', [29] = '0', [30] = ']', [31] = 'o',
    [32] = 'u', [33] = '[', [34] = 'i', [35] = 'p', [36] = '\r', [37] = 'l', [38] = 'j', [39] = '\'',
    [40] = 'k', [41] = ';', [42] = '\\', [43] = ',', [44] = '/', [45] = 'n', [46] = 'm', [47] = '.',
    [48] = '\t', [49] = ' ', [50] = '`', [51] = '\b', [52] = 0x03, [53] = 0x1b,
    [65] = '.', [67] = '*', [69] = '+', [71] = 0x1b, [75] = '/', [76] = 0x03, [78] = '-', [81] = '=',
    [82] = '0', [83] = '1', [84] = '2', [85] = '3', [86] = '4', [87] = '5', [88] = '6', [89] = '7',
    [91] = '8', [92] = '9',
    [96] = 0x10, [97] = 0x10, [98] = 0x10, [99] = 0x10, [100] = 0x10, [101] = 0x10, [103] = 0x10,
    [105] = 0x10, [107] = 0x10, [109] = 0x10, [111] = 0x10, [113] = 0x10, [114] = 0x05,
    [115] = 0x01, [116] = 0x0b, [117] = 0x7f, [118] = 0x10, [119] = 0x04, [120] = 0x10,
    [121] = 0x0c, [122] = 0x10, [123] = 0x1c, [124] = 0x1d, [125] = 0x1f, [126] = 0x1e,
};

static const char US_SHIFT_DIGITS[] = ")!@#$%^&*(";

static char us_shifted(int code) {
    char c = US_PLAIN[code];
    if (c >= 'a' && c <= 'z') return (char)(c - 32);
    if (c >= '0' && c <= '9' && code < 30) return US_SHIFT_DIGITS[c - '0'];
    switch (c) {
    case '-': return '_';
    case '=': return '+';
    case '[': return '{';
    case ']': return '}';
    case '\\': return '|';
    case ';': return ':';
    case '\'': return '"';
    case ',': return code == 43 ? '<' : c;
    case '.': return code == 47 ? '>' : c;
    case '/': return code == 44 ? '?' : c;
    case '`': return '~';
    case '\xa7': return '\xb1';
    default: return c;
    }
}

/* The layout data handed out as kTISPropertyUnicodeKeyLayoutData. */
struct layout {
    char magic[8];                       /* "bittenKL" */
    uint16_t plain[128], shifted[128];
};

static void fill_layout(struct layout *l) {
    memcpy(l->magic, "bittenKL", 8);
    for (int i = 0; i < 128; i++) {
        l->plain[i] = (uint8_t)US_PLAIN[i];
        l->shifted[i] = (uint8_t)us_shifted(i);
    }
}

static OSStatus d_UCKeyTranslate(const void *layout, uint16_t code, uint16_t action, uint32_t modifiers,
                                 uint32_t keyboardType, uint32_t options, uint32_t *deadKeyState,
                                 unsigned long maxLength, unsigned long *actualLength, uint16_t *out) {
    const struct layout *l = layout;
    if (!l || memcmp(l->magic, "bittenKL", 8) || !actualLength) return paramErr;
    if (deadKeyState) *deadKeyState = 0;
    *actualLength = 0;
    if (action == kUCKeyActionUp || code >= 128) return noErr;
    /* modifierKeyState is (EventModifiers >> 8) & 0xff: cmd 1, shift 2,
     * caps lock 4, option 8, control 16. */
    int shift = (modifiers & 2) != 0, caps = (modifiers & 4) != 0, control = (modifiers & 16) != 0;
    uint16_t ch = shift ? l->shifted[code] : l->plain[code];
    if (caps && !shift && ch >= 'a' && ch <= 'z') ch -= 32;
    if (control) {
        uint16_t base = l->plain[code];
        if (base >= 'a' && base <= 'z') ch = (uint16_t)(base - 'a' + 1);
        else if (base == '[') ch = 0x1b;
        else if (base == '\\') ch = 0x1c;
        else if (base == ']') ch = 0x1d;
    }
    if (!ch) return noErr;
    if (maxLength < 1 || !out) return paramErr;
    out[0] = ch;
    *actualLength = 1;
    return noErr;
}
DX_FN(UCKeyTranslate);

/* ---- Text Input Sources ------------------------------------------------- */

static CFTypeRef us_source;
static pthread_once_t us_once = PTHREAD_ONCE_INIT;

static void make_us_source(void) {
    void *(*create_mutable)(CFTypeRef, long, const void *, const void *) = cf("_CFDictionaryCreateMutable");
    void (*set)(void *, CFTypeRef, CFTypeRef) = cf("_CFDictionarySetValue");
    CFTypeRef (*array)(CFTypeRef, const void **, long, const void *) = cf("_CFArrayCreate");
    CFTypeRef (*data)(CFTypeRef, const void *, long) = cf("_CFDataCreate");
    CFTypeRef yes = *(CFTypeRef *)cf("_kCFBooleanTrue");
    void *d = create_mutable(NULL, 0, cf("_kCFTypeDictionaryKeyCallBacks"), cf("_kCFTypeDictionaryValueCallBacks"));
    struct layout l;
    fill_layout(&l);
    const void *languages[] = {cfstr("en")};
    set(d, d_kTISPropertyInputSourceID, cfstr("com.apple.keylayout.US"));
    set(d, d_kTISPropertyLocalizedName, cfstr("U.S."));
    set(d, d_kTISPropertyInputSourceCategory, d_kTISCategoryKeyboardInputSource);
    set(d, d_kTISPropertyInputSourceType, d_kTISTypeKeyboardLayout);
    set(d, d_kTISPropertyInputSourceIsASCIICapable, yes);
    set(d, d_kTISPropertyInputSourceIsEnableCapable, yes);
    set(d, d_kTISPropertyInputSourceIsSelectCapable, yes);
    set(d, d_kTISPropertyInputSourceIsEnabled, yes);
    set(d, d_kTISPropertyInputSourceIsSelected, yes);
    set(d, d_kTISPropertyInputSourceLanguages, array(NULL, languages, 1, cf("_kCFTypeArrayCallBacks")));
    set(d, d_kTISPropertyUnicodeKeyLayoutData, data(NULL, &l, sizeof l));
    us_source = d;
}

static CFTypeRef copy_us_source(void) {
    pthread_once(&us_once, make_us_source);
    CFTypeRef (*retain)(CFTypeRef) = cf("_CFRetain");
    return retain(us_source);
}

static CFTypeRef d_TISCopyCurrentKeyboardLayoutInputSource(void) { return copy_us_source(); }
DX_FN(TISCopyCurrentKeyboardLayoutInputSource);
static CFTypeRef d_TISCopyCurrentKeyboardInputSource(void) { return copy_us_source(); }
DX_FN(TISCopyCurrentKeyboardInputSource);
/* No input method replaces the keyboard layout. */
static CFTypeRef d_TISCopyInputMethodKeyboardLayoutOverride(void) { return NULL; }
DX_FN(TISCopyInputMethodKeyboardLayoutOverride);
static CFTypeRef d_TISCopyCurrentASCIICapableKeyboardLayoutInputSource(void) { return copy_us_source(); }
DX_FN(TISCopyCurrentASCIICapableKeyboardLayoutInputSource);
static CFTypeRef d_TISCopyCurrentASCIICapableKeyboardInputSource(void) { return copy_us_source(); }
DX_FN(TISCopyCurrentASCIICapableKeyboardInputSource);
static CFTypeRef d_TISCopyInputSourceForLanguage(CFTypeRef language) { return copy_us_source(); }
DX_FN(TISCopyInputSourceForLanguage);

static CFTypeRef d_TISGetInputSourceProperty(CFTypeRef source, CFTypeRef key) {
    if (!source || !key) return NULL;
    CFTypeRef (*get)(CFTypeRef, CFTypeRef) = cf("_CFDictionaryGetValue");
    return get(source, key);
}
DX_FN(TISGetInputSourceProperty);

/* The list of sources: just the one, whatever the filter asks. */
static CFTypeRef d_TISCreateInputSourceList(CFTypeRef properties, unsigned char includeAllInstalled) {
    CFTypeRef (*array)(CFTypeRef, const void **, long, const void *) = cf("_CFArrayCreate");
    CFTypeRef src = copy_us_source();
    CFTypeRef list = array(NULL, &src, 1, cf("_kCFTypeArrayCallBacks"));
    void (*release)(CFTypeRef) = cf("_CFRelease");
    release(src);
    return list;
}
DX_FN(TISCreateInputSourceList);
static CFTypeRef d_TISCreateASCIICapableInputSourceList(void) { return d_TISCreateInputSourceList(NULL, 0); }
DX_FN(TISCreateASCIICapableInputSourceList);
/* Text goes to the key window; there is no document to set anything on. */
static OSStatus d_TSMSetDocumentProperty(void *document, uint32_t tag, uint32_t size, const void *data) { return document ? noErr : -50; }
DX_FN(TSMSetDocumentProperty);
static OSStatus d_TSMRemoveDocumentProperty(void *document, uint32_t tag) { return document ? noErr : -50; }
DX_FN(TSMRemoveDocumentProperty);

static OSStatus d_TISSelectInputSource(CFTypeRef source) { return noErr; }
DX_FN(TISSelectInputSource);
static OSStatus d_TISEnableInputSource(CFTypeRef source) { return noErr; }
DX_FN(TISEnableInputSource);

/* An ADB-era keyboard type number: 40 is the ANSI extended keyboard. */
static uint8_t d_LMGetKbdType(void) { return 40; }
DX_FN(LMGetKbdType);
DX_EXPORT("_LMGetKbdLast", d_LMGetKbdType);
static uint32_t d_KBGetLayoutType(int16_t type) {
    (void)type;
    return 0x414e5349; /* 'ANSI' */
}
DX_FN(KBGetLayoutType);

/* ---- Carbon events and hot keys ------------------------------------------ */

struct event_handler { void *target, *proc, *user; };
struct hot_key { uint32_t code, modifiers; uint64_t id; };

static int application_target, dispatcher_target;

static void *d_GetApplicationEventTarget(void) { return &application_target; }
DX_FN(GetApplicationEventTarget);
static void *d_GetEventDispatcherTarget(void) { return &dispatcher_target; }
DX_FN(GetEventDispatcherTarget);

static OSStatus d_InstallEventHandler(void *target, void *proc, unsigned long count, const void *types,
                                      void *user, struct event_handler **out) {
    if (!target || !proc) return paramErr;
    struct event_handler *h = calloc(1, sizeof *h);
    if (!h) return -108;                                  /* memFullErr */
    h->target = target;
    h->proc = proc;
    h->user = user;
    if (out) *out = h;
    return noErr;
}
DX_FN(InstallEventHandler);

static OSStatus d_RemoveEventHandler(struct event_handler *h) {
    free(h);
    return noErr;
}
DX_FN(RemoveEventHandler);

/* EventHotKeyID {OSType signature; UInt32 id} travels in one register. */
static OSStatus d_RegisterEventHotKey(uint32_t code, uint32_t modifiers, uint64_t id, void *target,
                                      uint32_t options, struct hot_key **out) {
    struct hot_key *k = calloc(1, sizeof *k);
    if (!k) return -108;
    k->code = code;
    k->modifiers = modifiers;
    k->id = id;
    if (out) *out = k;
    return noErr;
}
DX_FN(RegisterEventHotKey);

static OSStatus d_UnregisterEventHotKey(struct hot_key *k) {
    free(k);
    return noErr;
}
DX_FN(UnregisterEventHotKey);

/* No event ever reaches a handler, so no event has parameters. */
static OSStatus d_GetEventParameter(void *event, uint32_t name, uint32_t type, uint32_t *actualType,
                                    unsigned long size, unsigned long *actualSize, void *data) {
    return eventParameterNotFoundErr;
}
DX_FN(GetEventParameter);

static uint32_t d_GetEventClass(void *event) { return 0; }
DX_FN(GetEventClass);
static uint32_t d_GetEventKind(void *event) { return 0; }
DX_FN(GetEventKind);

/* ---- Launch Services ------------------------------------------------------ */

/* Registration is how an app tells Launch Services where it lives; there
 * is no Launch Services database here, so it succeeds and records
 * nothing. */
static OSStatus d_LSRegisterURL(CFTypeRef url, unsigned char update) { return noErr; }
DX_FN(LSRegisterURL);

/* ---- Accessibility (HIServices / ApplicationServices) -------------------- */

static uint8_t d_AXIsProcessTrusted(void) { return 1; }
DX_FN(AXIsProcessTrusted);

static uint8_t d_AXIsProcessTrustedWithOptions(CFTypeRef options) {
    (void)options;
    return 1;
}
DX_FN(AXIsProcessTrustedWithOptions);

static int32_t d_AXUIElementPostKeyboardEvent(CFTypeRef application, uint16_t character, uint16_t key, uint8_t down) { return 0; }
DX_FN(AXUIElementPostKeyboardEvent);
static CFTypeRef d_AXUIElementCreateSystemWide(void) { return NULL; }
DX_FN(AXUIElementCreateSystemWide);

static CFTypeRef d_AXUIElementCreateApplication(int32_t pid) {
    (void)pid;
    return NULL;
}
DX_FN(AXUIElementCreateApplication);

static int32_t d_AXUIElementCopyAttributeValue(CFTypeRef element, CFTypeRef attr, CFTypeRef *value) {
    (void)element; (void)attr;
    if (value) *value = NULL;
    return -25200; /* kAXErrorFailure */
}
DX_FN(AXUIElementCopyAttributeValue);

static int32_t d_AXUIElementSetAttributeValue(CFTypeRef element, CFTypeRef attr, CFTypeRef value) {
    (void)element; (void)attr; (void)value;
    return -25200;
}
DX_FN(AXUIElementSetAttributeValue);

static int32_t d_AXUIElementCopyAttributeNames(CFTypeRef element, CFTypeRef *names) {
    (void)element;
    if (names) *names = NULL;
    return -25200;
}
DX_FN(AXUIElementCopyAttributeNames);

static int32_t d_AXUIElementIsAttributeSettable(CFTypeRef element, CFTypeRef attr, uint8_t *settable) {
    (void)element; (void)attr;
    if (settable) *settable = 0;
    return -25200;
}
DX_FN(AXUIElementIsAttributeSettable);

static int32_t d_AXUIElementPerformAction(CFTypeRef element, CFTypeRef action) {
    (void)element; (void)action;
    return -25200;
}
DX_FN(AXUIElementPerformAction);

static int32_t d_AXUIElementSetMessagingTimeout(CFTypeRef element, float timeout) {
    (void)element; (void)timeout;
    return 0;
}
DX_FN(AXUIElementSetMessagingTimeout);

static int32_t d_AXUIElementGetPid(CFTypeRef element, int32_t *pid) {
    (void)element;
    if (pid) *pid = 0;
    return -25204; /* kAXErrorFailure */
}
DX_FN(AXUIElementGetPid);

static int32_t d_AXUIElementGetAttributeValueCount(CFTypeRef element, CFTypeRef attr, long *count) {
    (void)element; (void)attr;
    if (count) *count = 0;
    return -25205; /* kAXErrorAttributeUnsupported */
}
DX_FN(AXUIElementGetAttributeValueCount);

static int32_t d_AXUIElementCopyAttributeValues(CFTypeRef element, CFTypeRef attr, long idx, long max, CFTypeRef *values) {
    (void)element; (void)attr; (void)idx; (void)max;
    if (values) *values = NULL;
    return -25205;
}
DX_FN(AXUIElementCopyAttributeValues);

static int32_t d_AXUIElementCopyElementAtPosition(CFTypeRef app, float x, float y, CFTypeRef *element) {
    (void)app; (void)x; (void)y;
    if (element) *element = NULL;
    return -25204;
}
DX_FN(AXUIElementCopyElementAtPosition);

static int32_t d_AXUIElementCopyMultipleAttributeValues(CFTypeRef element, CFTypeRef attrs, uint32_t opts, CFTypeRef *values) {
    (void)element; (void)attrs; (void)opts;
    if (values) *values = NULL;
    return -25205;
}
DX_FN(AXUIElementCopyMultipleAttributeValues);

static unsigned long d_AXUIElementGetTypeID(void) { return 901; }
DX_FN(AXUIElementGetTypeID);
static unsigned long d_AXValueGetTypeID(void) { return 902; }
DX_FN(AXValueGetTypeID);
static uint32_t d_AXValueGetType(CFTypeRef value) { (void)value; return 0; }
DX_FN(AXValueGetType);
static int32_t d_AXObserverCreate(int32_t pid, void *cb, CFTypeRef *out) {
    (void)pid; (void)cb;
    if (out) *out = NULL;
    return -25204;
}
DX_FN(AXObserverCreate);
static int32_t d_AXObserverAddNotification(CFTypeRef obs, CFTypeRef el, CFTypeRef notif, void *refcon) {
    (void)obs; (void)el; (void)notif; (void)refcon;
    return 0;
}
DX_FN(AXObserverAddNotification);
static int32_t d_AXObserverRemoveNotification(CFTypeRef obs, CFTypeRef el, CFTypeRef notif) {
    (void)obs; (void)el; (void)notif;
    return 0;
}
DX_FN(AXObserverRemoveNotification);
static CFTypeRef d_AXObserverGetRunLoopSource(CFTypeRef obs) { (void)obs; return NULL; }
DX_FN(AXObserverGetRunLoopSource);

static int32_t d_AddEventTypesToHandler(void *handler, uint32_t n, const void *list) {
    (void)handler; (void)n; (void)list;
    return 0;
}
DX_FN(AddEventTypesToHandler);
static int32_t d_RemoveEventTypesFromHandler(void *handler, uint32_t n, const void *list) {
    (void)handler; (void)n; (void)list;
    return 0;
}
DX_FN(RemoveEventTypesFromHandler);

static uint8_t d_AXValueGetValue(CFTypeRef value, uint32_t type, void *out) {
    (void)value; (void)type; (void)out;
    return 0;
}
DX_FN(AXValueGetValue);

static CFTypeRef d_AXValueCreate(uint32_t type, const void *value) {
    (void)type; (void)value;
    return NULL;
}
DX_FN(AXValueCreate);

static uint32_t d_GetCurrentKeyModifiers(void) { return 0; }
DX_FN(GetCurrentKeyModifiers);
static uint32_t d_GetCurrentEventKeyModifiers(void) { return 0; }
DX_FN(GetCurrentEventKeyModifiers);

/* Carbon / HIServices Process Manager */
typedef struct {
    uint32_t highLongOfPSN;
    uint32_t lowLongOfPSN;
} bn_psn_t;

static int32_t d_GetProcessForPID(int32_t pid, bn_psn_t *psn) {
    if (!psn || pid <= 0) return -600; /* procNotFound */
    psn->highLongOfPSN = 0;
    psn->lowLongOfPSN = (uint32_t)pid;
    return 0;
}
DX_FN(GetProcessForPID);

static int32_t d_GetProcessPID(const bn_psn_t *psn, int32_t *pid) {
    if (!psn || !pid) return -50;
    *pid = (int32_t)psn->lowLongOfPSN;
    return 0;
}
DX_FN(GetProcessPID);

static int32_t d_GetCurrentProcess(bn_psn_t *psn) {
    if (!psn) return -50;
    psn->highLongOfPSN = 0;
    psn->lowLongOfPSN = (uint32_t)getpid();
    return 0;
}
DX_FN(GetCurrentProcess);

static int32_t d_SameProcess(const bn_psn_t *a, const bn_psn_t *b, uint8_t *same) {
    if (!a || !b || !same) return -50;
    *same = (a->highLongOfPSN == b->highLongOfPSN && a->lowLongOfPSN == b->lowLongOfPSN) ? 1 : 0;
    return 0;
}
DX_FN(SameProcess);

static int32_t d_GetProcessInformation(const bn_psn_t *psn, void *info) {
    if (!psn || !info) return -50;
    /* ProcessInfoRec: uint32_t processInfoLength at +0; preserve caller length & pointers. */
    return 0;
}
DX_FN(GetProcessInformation);

/* The menu bar names the app after its bundle. */
static int32_t d_CPSSetProcessName(const bn_psn_t *psn, const char *name) { (void)psn; (void)name; return 0; }
DX_FN(CPSSetProcessName);

static int32_t d_SetFrontProcess(const bn_psn_t *psn) { (void)psn; return 0; }
DX_FN(SetFrontProcess);

static int32_t d_SetFrontProcessWithOptions(const bn_psn_t *psn, uint32_t opts) {
    (void)psn; (void)opts;
    return 0;
}
DX_FN(SetFrontProcessWithOptions);

static int32_t d_TransformProcessType(const bn_psn_t *psn, uint32_t state) {
    (void)psn; (void)state;
    return 0;
}
DX_FN(TransformProcessType);
/* What Chromium's helper processes, which show nothing, tell the window
 * server and Launch Services about themselves. */
static int32_t d_SetApplicationIsDaemon(unsigned char daemon) { return 0; }
DX_FN(SetApplicationIsDaemon);
static int32_t d_CGSSetDenyWindowServerConnections(unsigned char deny) { return 0; }
DX_FN(CGSSetDenyWindowServerConnections);
static void d__LSSetApplicationLaunchServicesServerConnectionStatus(uint64_t flags, const void *allow) {}
DX_FN(_LSSetApplicationLaunchServicesServerConnectionStatus);
static void d__CSCheckFixDisable(void) {}
DX_FN(_CSCheckFixDisable);

static int32_t d_SLPSPostEventRecordTo(bn_psn_t *psn, uint8_t *bytes) {
    (void)psn; (void)bytes;
    return 0;
}
DX_EXPORT("_SLPSPostEventRecordTo", d_SLPSPostEventRecordTo);
DX_EXPORT("__SLPSPostEventRecordTo", d_SLPSPostEventRecordTo);

static int32_t d_SLPSSetFrontProcessWithOptions(bn_psn_t *psn, uint32_t wid, uint32_t mode) {
    (void)psn; (void)wid; (void)mode;
    return 0;
}
DX_EXPORT("__SLPSSetFrontProcessWithOptions", d_SLPSSetFrontProcessWithOptions);
DX_EXPORT("_SLPSSetFrontProcessWithOptions", d_SLPSSetFrontProcessWithOptions);

/* LaunchServices Shared File List (Login Items) */
static CFTypeRef d_LSSharedFileListCreate(CFTypeRef alloc, CFTypeRef listType, CFTypeRef opts) {
    (void)alloc; (void)listType; (void)opts;
    CFTypeRef (*mk)(CFTypeRef, long, const void *) = cf("_CFArrayCreateMutable");
    return mk(NULL, 0, dx_registry_lookup("_kCFTypeArrayCallBacks"));
}
DX_FN(LSSharedFileListCreate);

static CFTypeRef d_LSSharedFileListCopySnapshot(CFTypeRef list, uint32_t *outSeed) {
    (void)list;
    if (outSeed) *outSeed = 1;
    CFTypeRef (*mk)(CFTypeRef, const void **, long, const void *) = cf("_CFArrayCreate");
    return mk(NULL, NULL, 0, dx_registry_lookup("_kCFTypeArrayCallBacks"));
}
DX_FN(LSSharedFileListCopySnapshot);

static CFTypeRef d_LSSharedFileListInsertItemURL(CFTypeRef list, CFTypeRef insertAfter,
                                                 CFTypeRef displayName, void *iconRef,
                                                 CFTypeRef url, CFTypeRef propsToSet,
                                                 CFTypeRef propsToClear) {
    (void)list; (void)insertAfter; (void)displayName; (void)iconRef;
    (void)url; (void)propsToSet; (void)propsToClear;
    return cfstr("login-item");
}
DX_FN(LSSharedFileListInsertItemURL);

static int32_t d_LSSharedFileListItemRemove(CFTypeRef list, CFTypeRef item) {
    (void)list; (void)item;
    return 0;
}
DX_FN(LSSharedFileListItemRemove);

static CFTypeRef d_LSSharedFileListItemCopyDisplayName(CFTypeRef item) {
    (void)item;
    return cfstr("");
}
DX_FN(LSSharedFileListItemCopyDisplayName);

static CFTypeRef d_LSSharedFileListItemCopyResolvedURL(CFTypeRef item, uint32_t flags, CFTypeRef *outError) {
    (void)item; (void)flags;
    if (outError) *outError = NULL;
    return NULL;
}
DX_FN(LSSharedFileListItemCopyResolvedURL);
