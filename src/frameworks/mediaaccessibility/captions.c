/* MediaAccessibility: how the user wants captions to look. Nobody has set
 * anything here, so these are defaults, and each says that what the content
 * asks for goes before it. */
#include "../coregraphics/cg.h"
#include "../corefoundation/cf.h"

enum { USE_CONTENT_IF_AVAILABLE = 1, EDGE_NONE = 1 };
static const void *d_kMACaptionAppearanceSettingsChangedNotification;
DX_EXPORT("_kMACaptionAppearanceSettingsChangedNotification", &d_kMACaptionAppearanceSettingsChangedNotification);
__attribute__((constructor)) static void constants(void) {
    d_kMACaptionAppearanceSettingsChangedNotification = d___CFStringMakeConstantString("kMACaptionAppearanceSettingsChangedNotification");
}
static void content_first(long *behavior) {
    if (behavior) *behavior = USE_CONTENT_IF_AVAILABLE;
}
static const void *gray(double level, long *behavior) {
    content_first(behavior);
    const void *(*make)(CGFloat, CGFloat) = dx_registry_lookup("_CGColorCreateGenericGray");
    return make ? make(level, 1) : NULL;
}
static const void *d_MACaptionAppearanceCopyForegroundColor(long domain, long *behavior) { (void)domain; return gray(1, behavior); }
DX_FN(MACaptionAppearanceCopyForegroundColor);
static const void *d_MACaptionAppearanceCopyBackgroundColor(long domain, long *behavior) { (void)domain; return gray(0, behavior); }
DX_FN(MACaptionAppearanceCopyBackgroundColor);
static const void *d_MACaptionAppearanceCopyWindowColor(long domain, long *behavior) { (void)domain; return gray(0, behavior); }
DX_FN(MACaptionAppearanceCopyWindowColor);
#define NUMBER(name, value) \
    static CGFloat d_MACaptionAppearanceGet##name(long domain, long *behavior) { (void)domain; content_first(behavior); return value; } \
    DX_FN(MACaptionAppearanceGet##name)
NUMBER(ForegroundOpacity, 1);
NUMBER(BackgroundOpacity, 1);
NUMBER(WindowOpacity, 0);
NUMBER(WindowRoundedCornerRadius, 0);
NUMBER(RelativeCharacterSize, 1);
static long d_MACaptionAppearanceGetTextEdgeStyle(long domain, long *behavior) { (void)domain; content_first(behavior); return EDGE_NONE; }
DX_FN(MACaptionAppearanceGetTextEdgeStyle);
static const void *d_MACaptionAppearanceCopyFontDescriptorForStyle(long domain, long *behavior, long style) {
    (void)domain;
    content_first(behavior);
    /* default, then monospaced and proportional with serifs, the same without, casual, cursive, small capitals */
    static const char *const fonts[8] = {"Helvetica", "Courier", "Times New Roman", "Menlo", "Helvetica", "Comic Sans MS", "Apple Chancery", "Copperplate"};
    const void *(*make)(const void *, CGFloat, const void *) = dx_registry_lookup("_CTFontDescriptorCreateWithNameAndSize");
    return make ? make(d___CFStringMakeConstantString(fonts[style > 0 && style < 8 ? style : 0]), 0, NULL) : NULL;
}
DX_FN(MACaptionAppearanceCopyFontDescriptorForStyle);
