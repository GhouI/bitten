/* VLC's localization bootstrap asks for both CoreFoundation lists. */
#include "darwin.h"
typedef const void *Ref;
Ref CFLocaleCopyAvailableLocaleIdentifiers(void), CFLocaleCopyPreferredLanguages(void);
long CFArrayGetCount(Ref);
Ref CFArrayGetValueAtIndex(Ref, long);
const char *CFStringGetCStringPtr(Ref, unsigned);
void CFRelease(Ref);
int setenv(const char *, const char *, int);

int main(void) {
    Ref ids = CFLocaleCopyAvailableLocaleIdentifiers();
    CHECK(ids && CFArrayGetCount(ids) > 100);
    int gb = 0, jp = 0, arabic = 0;
    for (long i = 0; i < CFArrayGetCount(ids); i++) {
        const char *s = CFStringGetCStringPtr(CFArrayGetValueAtIndex(ids, i), 0x08000100);
        CHECK(s && *s);
        gb |= strcmp(s, "en_GB") == 0;
        jp |= strcmp(s, "ja_JP") == 0;
        arabic |= strcmp(s, "ar_IQ") == 0;
    }
    CHECK(gb && jp && arabic);
    CFRelease(ids);
    CHECK(setenv("LC_ALL", "fr_CA.UTF-8", 1) == 0);
    Ref languages = CFLocaleCopyPreferredLanguages();
    CHECK(languages && CFArrayGetCount(languages) == 1);
    CHECK(!strcmp(CFStringGetCStringPtr(CFArrayGetValueAtIndex(languages, 0), 0x08000100), "fr-CA"));
    CFRelease(languages);
    return 0;
}
