/* The looks of captions nobody has changed. */
#include "darwin.h"

typedef const void *Ref;
Ref MACaptionAppearanceCopyForegroundColor(long, long *), MACaptionAppearanceCopyBackgroundColor(long, long *), MACaptionAppearanceCopyWindowColor(long, long *);
Ref MACaptionAppearanceCopyFontDescriptorForStyle(long, long *, long);
double MACaptionAppearanceGetForegroundOpacity(long, long *), MACaptionAppearanceGetBackgroundOpacity(long, long *), MACaptionAppearanceGetWindowOpacity(long, long *);
double MACaptionAppearanceGetRelativeCharacterSize(long, long *), MACaptionAppearanceGetWindowRoundedCornerRadius(long, long *);
long MACaptionAppearanceGetTextEdgeStyle(long, long *);
extern Ref kMACaptionAppearanceSettingsChangedNotification;
const double *CGColorGetComponents(Ref);
Ref CTFontDescriptorCopyAttribute(Ref, Ref);
extern Ref kCTFontNameAttribute;
long CFStringGetLength(Ref);

int main(void) {
    long behavior = 9;
    const double *c = CGColorGetComponents(MACaptionAppearanceCopyForegroundColor(1, &behavior));
    CHECK(c[0] == 1 && c[1] == 1 && c[2] == 1 && c[3] == 1 && behavior == 1); /* the content's own wins */
    CHECK(CGColorGetComponents(MACaptionAppearanceCopyBackgroundColor(1, NULL))[0] == 0 && MACaptionAppearanceCopyWindowColor(1, NULL));
    CHECK(MACaptionAppearanceGetForegroundOpacity(1, NULL) == 1 && MACaptionAppearanceGetBackgroundOpacity(1, NULL) == 1);
    behavior = 9;
    CHECK(MACaptionAppearanceGetWindowOpacity(1, &behavior) == 0 && behavior == 1 && MACaptionAppearanceGetWindowRoundedCornerRadius(1, NULL) == 0);
    CHECK(MACaptionAppearanceGetRelativeCharacterSize(1, NULL) == 1 && MACaptionAppearanceGetTextEdgeStyle(1, NULL) == 1);
    Ref font = MACaptionAppearanceCopyFontDescriptorForStyle(1, NULL, 1);
    CHECK(font && CFStringGetLength(CTFontDescriptorCopyAttribute(font, kCTFontNameAttribute)) > 0);
    CHECK(MACaptionAppearanceCopyFontDescriptorForStyle(1, NULL, 99) && CFStringGetLength(kMACaptionAppearanceSettingsChangedNotification) > 0);
    puts("caption looks ok");
    return 0;
}
