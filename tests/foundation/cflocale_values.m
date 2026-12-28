/* CFLocale separators, language tags, calendar arithmetic, the system version, and bundle package info. */
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <string.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAILED %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); return 1; } } while (0)

struct units { int years, months, days, hours, minutes; double seconds; };
CFStringRef CFLocaleCreateCanonicalLanguageIdentifierFromString(CFAllocatorRef, CFStringRef);
double CFAbsoluteTimeAddGregorianUnits(double, const void *, struct units);
CFDictionaryRef _CFCopySystemVersionDictionary(void);
extern const CFStringRef _kCFSystemVersionProductVersionKey;

#define str(s) ((__bridge CFStringRef)@s)
static int is(const void *s, const char *want) {
    const char *got = s ? [(__bridge NSString *)s UTF8String] : "(null)";
    if (strcmp(got, want)) printf("got \"%s\", want \"%s\"\n", got, want);
    return !strcmp(got, want);
}

int main(void) {
    CFLocaleRef de = CFLocaleCreate(0, str("de_DE")), us = CFLocaleCreate(0, str("en_US"));
    CHECK(is(CFLocaleGetValue(de, kCFLocaleDecimalSeparator), ",") && is(CFLocaleGetValue(de, kCFLocaleGroupingSeparator), "."));
    CHECK(is(CFLocaleGetValue(us, kCFLocaleDecimalSeparator), ".") && is(CFLocaleGetValue(us, kCFLocaleGroupingSeparator), ","));
    CHECK(is(CFLocaleCreateCanonicalLanguageIdentifierFromString(0, str("ZH_hans_cn")), "zh-Hans-CN"));

    /* 2001-01-31 + 1 month is 2001-02-28; 2004-02-29 + 1 year is 2005-02-28. */
    CHECK(CFAbsoluteTimeAddGregorianUnits(30 * 86400.0 + 0.5, NULL, ((struct units){.months = 1})) == 58 * 86400.0 + 0.5);
    CHECK(CFAbsoluteTimeAddGregorianUnits(1154 * 86400.0, NULL, (struct units){.years = 1}) == 1519 * 86400.0);
    CHECK(CFAbsoluteTimeAddGregorianUnits(0, NULL, (struct units){.months = -1, .hours = 2, .seconds = 1.5}) == -31 * 86400.0 + 7201.5);
    NSTimeZone *east = [NSTimeZone timeZoneForSecondsFromGMT:7200];
    double late = 58 * 86400.0 + 23 * 3600.0; /* 28 February 2001 23:00 UTC, 1 March 01:00 there */
    CHECK(CFAbsoluteTimeAddGregorianUnits(late, (__bridge const void *)east, (struct units){.months = 1}) == late + 31 * 86400.0);

    CFDictionaryRef version = _CFCopySystemVersionDictionary();
    NSLocale *chinese = [NSLocale localeWithLocaleIdentifier:@"zh_Hans_CN"];
    CHECK([[chinese objectForKey:NSLocaleScriptCode] isEqual:@"Hans"] && [chinese.countryCode isEqual:@"CN"]);
    CHECK([[[NSLocale localeWithLocaleIdentifier:@"fr_FR"] objectForKey:NSLocaleDecimalSeparator] isEqual:@","]);
    CHECK(version && is(CFDictionaryGetValue(version, _kCFSystemVersionProductVersionKey), "15.0"));
    puts("cflocale values: ok");
    return 0;
}
