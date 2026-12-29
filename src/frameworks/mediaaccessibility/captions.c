/* MediaAccessibility: how the user wants captions to look. There is no
 * settings window for it here, so these are macOS's looks before anyone
 * changes them: white text on black, and content's own look wins. */
#include "../corefoundation/cf.h"

enum { CONTENT_IF_AVAILABLE = 1, NO_EDGE = 1 }; /* MACaptionAppearanceBehavior, MACaptionAppearanceTextEdgeStyle */

static const void *d_kMACaptionAppearanceSettingsChangedNotification;
DX_EXPORT("_kMACaptionAppearanceSettingsChangedNotification", &d_kMACaptionAppearanceSettingsChangedNotification);
__attribute__((constructor)) static void notification_name(void) {
    d_kMACaptionAppearanceSettingsChangedNotification = d___CFStringMakeConstantString("com.apple.mediaaccessibility.captionAppearanceSettingsChanged");
}

static void defer(long *behavior) { if (behavior) *behavior = CONTENT_IF_AVAILABLE; }
static const void *colour(double level, long *behavior) {
    const void *(*make)(double, double, double, double) = dx_registry_lookup("_CGColorCreateGenericRGB");
    defer(behavior);
    return make(level, level, level, 1);
}
static const void *d_MACaptionAppearanceCopyForegroundColor(long domain, long *behavior) { return colour(1, behavior); }
DX_FN(MACaptionAppearanceCopyForegroundColor);
static const void *d_MACaptionAppearanceCopyBackgroundColor(long domain, long *behavior) { return colour(0, behavior); }
DX_FN(MACaptionAppearanceCopyBackgroundColor);
static const void *d_MACaptionAppearanceCopyWindowColor(long domain, long *behavior) { return colour(0, behavior); }
DX_FN(MACaptionAppearanceCopyWindowColor);

static double full(long domain, long *behavior) { defer(behavior); return 1; }
static double none(long domain, long *behavior) { defer(behavior); return 0; }
DX_EXPORT("_MACaptionAppearanceGetForegroundOpacity", full);
DX_EXPORT("_MACaptionAppearanceGetBackgroundOpacity", full);
DX_EXPORT("_MACaptionAppearanceGetRelativeCharacterSize", full);
DX_EXPORT("_MACaptionAppearanceGetWindowOpacity", none); /* the text's background, but no box around it all */
DX_EXPORT("_MACaptionAppearanceGetWindowRoundedCornerRadius", none);
static long d_MACaptionAppearanceGetTextEdgeStyle(long domain, long *behavior) { defer(behavior); return NO_EDGE; }
DX_FN(MACaptionAppearanceGetTextEdgeStyle);

static const void *d_MACaptionAppearanceCopyFontDescriptorForStyle(long domain, long *behavior, long style) {
    /* default, monospaced and proportional with serifs and without, casual, cursive, small capitals */
    static const char *const names[] = {"Helvetica", "Courier", "Times New Roman", "Menlo", "Helvetica", "Comic Sans MS", "Snell Roundhand", "Copperplate"};
    const void *(*make)(const void *, double) = dx_registry_lookup("_CTFontDescriptorCreateWithNameAndSize");
    defer(behavior);
    const void *name = d_CFStringCreateWithCString(NULL, names[style > 0 && style < 8 ? style : 0], CF_UTF8);
    const void *font = make(name, 0);
    d_CFRelease(name);
    return font;
}
DX_FN(MACaptionAppearanceCopyFontDescriptorForStyle);
