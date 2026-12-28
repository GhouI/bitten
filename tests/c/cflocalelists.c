/* CoreFoundation locale identifier, ISO code lists, preferred languages, and text directions. */
#include "darwin.h"

typedef const void *Ref;
Ref CFLocaleCopyAvailableLocaleIdentifiers(void);
Ref CFLocaleCopyISOLanguageCodes(void);
Ref CFLocaleCopyISOCountryCodes(void);
Ref CFLocaleCopyISOCurrencyCodes(void);
Ref CFLocaleCopyCommonISOCurrencyCodes(void);
Ref CFLocaleCopyPreferredLanguages(void);
long CFLocaleGetLanguageCharacterDirection(Ref);
long CFLocaleGetLanguageLineDirection(Ref);
Ref CFStringCreateWithCString(Ref, const char *, unsigned);
long CFArrayGetCount(Ref);
Ref CFArrayGetValueAtIndex(Ref, long);
const char *CFStringGetCStringPtr(Ref, unsigned);
void CFRelease(Ref);
int setenv(const char *, const char *, int);

static int array_contains(Ref array, const char *needle) {
    long n = CFArrayGetCount(array);
    for (long i = 0; i < n; i++) {
        const char *s = CFStringGetCStringPtr(CFArrayGetValueAtIndex(array, i), 0x08000100);
        CHECK(s && *s);
        if (!strcmp(s, needle)) return 1;
    }
    return 0;
}

static long char_dir(const char *tag) {
    Ref s = CFStringCreateWithCString(0, tag, 0x08000100);
    long d = CFLocaleGetLanguageCharacterDirection(s);
    CFRelease(s);
    return d;
}

static long line_dir(const char *tag) {
    Ref s = CFStringCreateWithCString(0, tag, 0x08000100);
    long d = CFLocaleGetLanguageLineDirection(s);
    CFRelease(s);
    return d;
}

int main(void) {
    Ref ids = CFLocaleCopyAvailableLocaleIdentifiers();
    CHECK(ids && CFArrayGetCount(ids) > 500);
    CHECK(array_contains(ids, "en_GB") && array_contains(ids, "ja_JP") &&
          array_contains(ids, "ar_IQ") && array_contains(ids, "zh_Hans_CN") &&
          array_contains(ids, "sr_Latn_RS"));
    CFRelease(ids);

    Ref langs = CFLocaleCopyISOLanguageCodes();
    CHECK(langs && CFArrayGetCount(langs) > 100);
    CHECK(array_contains(langs, "en") && array_contains(langs, "ar") &&
          array_contains(langs, "he") && array_contains(langs, "zh") &&
          array_contains(langs, "ja"));
    CFRelease(langs);

    Ref countries = CFLocaleCopyISOCountryCodes();
    CHECK(countries && CFArrayGetCount(countries) > 200);
    CHECK(array_contains(countries, "US") && array_contains(countries, "GB") &&
          array_contains(countries, "JP") && array_contains(countries, "BR"));
    CHECK(!array_contains(countries, "001") && !array_contains(countries, "EU"));
    CFRelease(countries);

    Ref currencies = CFLocaleCopyISOCurrencyCodes();
    Ref common = CFLocaleCopyCommonISOCurrencyCodes();
    CHECK(currencies && common && CFArrayGetCount(currencies) > CFArrayGetCount(common));
    CHECK(CFArrayGetCount(common) > 100);
    CHECK(array_contains(currencies, "USD") && array_contains(currencies, "EUR") &&
          array_contains(common, "USD") && array_contains(common, "JPY"));
    CFRelease(common);
    CFRelease(currencies);

    CHECK(setenv("LC_ALL", "fr_CA.UTF-8", 1) == 0);
    Ref preferred = CFLocaleCopyPreferredLanguages();
    CHECK(preferred && CFArrayGetCount(preferred) == 1);
    CHECK(!strcmp(CFStringGetCStringPtr(CFArrayGetValueAtIndex(preferred, 0), 0x08000100), "fr-CA"));
    CFRelease(preferred);

    CHECK(setenv("LC_ALL", "zh_Hans_CN.UTF-8", 1) == 0);
    preferred = CFLocaleCopyPreferredLanguages();
    CHECK(preferred && CFArrayGetCount(preferred) == 1);
    CHECK(!strcmp(CFStringGetCStringPtr(CFArrayGetValueAtIndex(preferred, 0), 0x08000100), "zh-Hans-CN"));
    CFRelease(preferred);

    CHECK(setenv("LC_ALL", "POSIX", 1) == 0);
    preferred = CFLocaleCopyPreferredLanguages();
    CHECK(preferred && CFArrayGetCount(preferred) == 1);
    CHECK(!strcmp(CFStringGetCStringPtr(CFArrayGetValueAtIndex(preferred, 0), 0x08000100), "en-US"));
    CFRelease(preferred);

    /* Language character and line layout directions. */
    CHECK(char_dir("en-US") == 1 && char_dir("ja") == 1 && char_dir("az") == 1);
    CHECK(char_dir("ar") == 2 && char_dir("ara") == 2 && char_dir("he") == 2 && char_dir("heb") == 2);
    CHECK(char_dir("iw") == 2 && char_dir("fa") == 2 && char_dir("per") == 2 && char_dir("ur") == 2);
    CHECK(char_dir("yi") == 2 && char_dir("ji") == 2 && char_dir("ps") == 2 && char_dir("sd") == 2);
    CHECK(char_dir("ug") == 2 && char_dir("dv") == 2 && char_dir("syr") == 2 && char_dir("ckb") == 2);
    CHECK(char_dir("az-Arab") == 2 && char_dir("kk-Arab") == 2 && char_dir("ku-Arab") == 2);
    CHECK(char_dir("pa-Arab") == 2 && char_dir("uz-Arab") == 2 && char_dir("ff-Adlm") == 2);
    CHECK(char_dir("en-Hebr") == 2 && char_dir("und-Syrc") == 2 && char_dir("und-Thaa") == 2 && char_dir("und-Nkoo") == 2);
    CHECK(char_dir("sd-Deva") == 1 && char_dir("ks-Deva") == 1 && char_dir("ar-Latn") == 1);
    CHECK(char_dir("") == 0 && char_dir("123") == 0 && CFLocaleGetLanguageCharacterDirection(0) == 0);

    CHECK(line_dir("en") == 3 && line_dir("ar-SA") == 3 && line_dir("zh-Hant") == 3);
    CHECK(line_dir("") == 0 && CFLocaleGetLanguageLineDirection(0) == 0);

    puts("CFLocale lists and directions ok");
    return 0;
}
