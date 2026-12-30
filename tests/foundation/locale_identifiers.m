/* A locale identifier taken apart, put together and made canonical, and what
 * a locale says of itself, by NSLocale and CFLocale alike. */
#import <Foundation/Foundation.h>
#include <stdio.h>

static int failures;
#define CHECK(x) do { if (!(x)) { printf("FAILED line %d: %s\n", __LINE__, #x); failures++; } } while (0)
#define IS(got, want) do { id g_ = (id)(got), w_ = (id)(want); if (g_ != w_ && ![g_ isEqual:w_]) { \
    printf("FAILED line %d: %s is %s\n", __LINE__, #got, [[g_ description] UTF8String] ?: "nil"); failures++; } } while (0)
static NSLocale *locale(NSString *identifier) { return [NSLocale localeWithLocaleIdentifier:identifier]; }

int main(void) {
    @autoreleasepool {
        /* Apple's example, and every part at once */
        NSDictionary *parts = [NSLocale componentsFromLocaleIdentifier:@"en_US@calendar=japanese"];
        IS(parts, (@{NSLocaleLanguageCode : @"en", NSLocaleCountryCode : @"US", @"calendar" : NSCalendarIdentifierJapanese}));
        IS([NSLocale localeIdentifierFromComponents:parts], @"en_US@calendar=japanese");
        IS(([NSLocale localeIdentifierFromComponents:@{NSLocaleLanguageCode : @"en", NSLocaleCountryCode : @"US", NSLocaleCalendar : @"japanese"}]),
           @"en_US@calendar=japanese");
        NSString *whole = @"zh_Hant_TW_POSIX@collation=stroke;currency=USD";
        parts = [NSLocale componentsFromLocaleIdentifier:whole];
        CHECK(parts.count == 6);
        IS(parts[NSLocaleScriptCode], @"Hant");
        IS(parts[NSLocaleVariantCode], @"POSIX");
        IS(parts[NSLocaleCollationIdentifier], @"stroke");
        IS([NSLocale localeIdentifierFromComponents:parts], whole);
        IS([NSLocale componentsFromLocaleIdentifier:@"de"], @{NSLocaleLanguageCode : @"de"});
        IS([NSLocale localeIdentifierFromComponents:[NSLocale componentsFromLocaleIdentifier:@"en__POSIX"]], @"en__POSIX");

        IS([NSLocale canonicalLocaleIdentifierFromString:@"English"], @"en");
        IS([NSLocale canonicalLocaleIdentifierFromString:@"Norwegian"], @"nb");
        IS([NSLocale canonicalLocaleIdentifierFromString:@"ZH-hans-cn"], @"zh_Hans_CN");
        IS([NSLocale canonicalLocaleIdentifierFromString:@"iw_IL"], @"he_IL");
        CHECK([NSLocale windowsLocaleCodeFromLocaleIdentifier:@"fr_FR"] == 0x40c && [NSLocale windowsLocaleCodeFromLocaleIdentifier:@"de_CH"] == 0x807);
        IS([NSLocale localeIdentifierFromWindowsLocaleCode:0x411], @"ja_JP");
        IS([NSLocale localeIdentifierFromWindowsLocaleCode:0x409], @"en_US");

        NSLocale *l = locale(@"en_US@rg=gbzzzz;collation=phonebook");
        IS(l.languageCode, @"en");
        IS(l.countryCode, @"US");
        IS(l.regionCode, @"GB");
        IS(l.languageIdentifier, @"en-US");
        IS(l.collationIdentifier, @"phonebook");
        CHECK(!l.variantCode && !l.scriptCode && !l.usesMetricSystem);
        CHECK(!locale(@"en").regionCode && !locale(@"en").collationIdentifier);
        IS(locale(@"en_US_POSIX").variantCode, @"POSIX");
        IS(locale(@"en_US_POSIX").countryCode, @"US");
        NSLocale *german = locale(@"de_DE");
        IS(german.quotationBeginDelimiter, @"\u201e");
        IS([german objectForKey:NSLocaleQuotationEndDelimiterKey], @"\u201c");
        IS(german.alternateQuotationBeginDelimiter, @"\u201a");
        IS(german.decimalSeparator, @",");
        IS(german.groupingSeparator, @".");
        IS(german.currencyCode, @"EUR");
        IS(german.currencySymbol, @"\u20ac");
        IS(german.collatorIdentifier, @"de_DE");
        IS(german.calendarIdentifier, NSCalendarIdentifierGregorian);
        CHECK(german.usesMetricSystem);
        CHECK([german.exemplarCharacterSet characterIsMember:0xdf] && ![german.exemplarCharacterSet characterIsMember:0x416]);
        CHECK([[locale(@"ru") objectForKey:NSLocaleExemplarCharacterSet] characterIsMember:0x416]);
        IS([[locale(@"ja_JP@calendar=japanese") objectForKey:NSLocaleCalendar] calendarIdentifier], NSCalendarIdentifierJapanese);

        CFLocaleRef cf = CFLocaleCreate(NULL, CFSTR("en-us_POSIX@calendar=japanese"));
        IS((__bridge id)CFLocaleGetIdentifier(cf), @"en_US_POSIX@calendar=japanese");
        IS((__bridge id)CFLocaleGetValue(cf, (__bridge CFStringRef)@"calendar"), @"japanese");
        IS((__bridge id)CFLocaleGetValue(cf, (__bridge CFStringRef)NSLocaleVariantCode), @"POSIX");
        IS((__bridge_transfer id)CFRetain(CFLocaleGetIdentifier(CFLocaleCreate(NULL, CFSTR("en__POSIX")))), @"en__POSIX");
        CFTypeRef calendar;
        @autoreleasepool { calendar = CFLocaleGetValue(cf, (__bridge CFStringRef)NSLocaleCalendar); }
        IS([(__bridge NSCalendar *)calendar calendarIdentifier], @"japanese");
        CFLocaleRef fr = CFLocaleCreate(NULL, CFSTR("fr_FR"));
        IS((__bridge id)CFLocaleGetValue(fr, (__bridge CFStringRef)NSLocaleQuotationBeginDelimiterKey), @"\u00ab");
        IS((__bridge id)CFLocaleGetValue(fr, (__bridge CFStringRef)NSLocaleUsesMetricSystem), @YES);
        IS((__bridge_transfer id)CFLocaleCreateCanonicalLocaleIdentifierFromString(NULL, CFSTR("Japanese")), @"ja");
        IS((__bridge_transfer id)CFLocaleCreateLocaleIdentifierFromComponents(NULL, (__bridge CFDictionaryRef)parts), whole);
        IS((__bridge_transfer id)CFLocaleCreateComponentsFromLocaleIdentifier(NULL, CFSTR("pt_BR")),
           (@{NSLocaleLanguageCode : @"pt", NSLocaleCountryCode : @"BR"}));
    }
    if (failures) return 1;
    puts("locale identifiers: ok");
    return 0;
}
