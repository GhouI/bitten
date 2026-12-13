/* Foundation NSLocale language directions, ISO lists, and mounted volumes. */
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

int main(void) {
    @autoreleasepool {
        /* LTR languages */
        CHECK([NSLocale characterDirectionForLanguage:@"en"] == NSLocaleLanguageDirectionLeftToRight);
        CHECK([NSLocale characterDirectionForLanguage:@"en-GB"] == NSLocaleLanguageDirectionLeftToRight);
        CHECK([NSLocale characterDirectionForLanguage:@"fr_FR"] == NSLocaleLanguageDirectionLeftToRight);
        CHECK([NSLocale characterDirectionForLanguage:@"ja"] == NSLocaleLanguageDirectionLeftToRight);
        CHECK([NSLocale characterDirectionForLanguage:@"zh-Hans"] == NSLocaleLanguageDirectionLeftToRight);
        CHECK([NSLocale characterDirectionForLanguage:@"az"] == NSLocaleLanguageDirectionLeftToRight);
        CHECK([NSLocale characterDirectionForLanguage:@"kk"] == NSLocaleLanguageDirectionLeftToRight);
        CHECK([NSLocale characterDirectionForLanguage:@"ku"] == NSLocaleLanguageDirectionLeftToRight);
        CHECK([NSLocale characterDirectionForLanguage:@"pa"] == NSLocaleLanguageDirectionLeftToRight);
        CHECK([NSLocale characterDirectionForLanguage:@"uz"] == NSLocaleLanguageDirectionLeftToRight);

        /* RTL languages (ISO 639-1, 639-2 T/B, 639-3, legacy codes) */
        CHECK([NSLocale characterDirectionForLanguage:@"ar"] == NSLocaleLanguageDirectionRightToLeft);
        CHECK([NSLocale characterDirectionForLanguage:@"AR-IQ"] == NSLocaleLanguageDirectionRightToLeft);
        CHECK([NSLocale characterDirectionForLanguage:@"ara"] == NSLocaleLanguageDirectionRightToLeft);
        CHECK([NSLocale characterDirectionForLanguage:@"he"] == NSLocaleLanguageDirectionRightToLeft);
        CHECK([NSLocale characterDirectionForLanguage:@"heb"] == NSLocaleLanguageDirectionRightToLeft);
        CHECK([NSLocale characterDirectionForLanguage:@"iw"] == NSLocaleLanguageDirectionRightToLeft);
        CHECK([NSLocale characterDirectionForLanguage:@"fa"] == NSLocaleLanguageDirectionRightToLeft);
        CHECK([NSLocale characterDirectionForLanguage:@"fas"] == NSLocaleLanguageDirectionRightToLeft);
        CHECK([NSLocale characterDirectionForLanguage:@"per"] == NSLocaleLanguageDirectionRightToLeft);
        CHECK([NSLocale characterDirectionForLanguage:@"ur"] == NSLocaleLanguageDirectionRightToLeft);
        CHECK([NSLocale characterDirectionForLanguage:@"urd"] == NSLocaleLanguageDirectionRightToLeft);
        CHECK([NSLocale characterDirectionForLanguage:@"yi"] == NSLocaleLanguageDirectionRightToLeft);
        CHECK([NSLocale characterDirectionForLanguage:@"ji"] == NSLocaleLanguageDirectionRightToLeft);
        CHECK([NSLocale characterDirectionForLanguage:@"ps"] == NSLocaleLanguageDirectionRightToLeft);
        CHECK([NSLocale characterDirectionForLanguage:@"sd"] == NSLocaleLanguageDirectionRightToLeft);
        CHECK([NSLocale characterDirectionForLanguage:@"ug"] == NSLocaleLanguageDirectionRightToLeft);
        CHECK([NSLocale characterDirectionForLanguage:@"dv"] == NSLocaleLanguageDirectionRightToLeft);
        CHECK([NSLocale characterDirectionForLanguage:@"syr"] == NSLocaleLanguageDirectionRightToLeft);
        CHECK([NSLocale characterDirectionForLanguage:@"ckb"] == NSLocaleLanguageDirectionRightToLeft);

        /* Script subtag overrides (RTL scripts and LTR script overrides) */
        CHECK([NSLocale characterDirectionForLanguage:@"az-Arab"] == NSLocaleLanguageDirectionRightToLeft);
        CHECK([NSLocale characterDirectionForLanguage:@"kk-Arab"] == NSLocaleLanguageDirectionRightToLeft);
        CHECK([NSLocale characterDirectionForLanguage:@"ku-Arab"] == NSLocaleLanguageDirectionRightToLeft);
        CHECK([NSLocale characterDirectionForLanguage:@"pa-Arab"] == NSLocaleLanguageDirectionRightToLeft);
        CHECK([NSLocale characterDirectionForLanguage:@"uz-Arab"] == NSLocaleLanguageDirectionRightToLeft);
        CHECK([NSLocale characterDirectionForLanguage:@"en-Hebr"] == NSLocaleLanguageDirectionRightToLeft);
        CHECK([NSLocale characterDirectionForLanguage:@"und-Syrc"] == NSLocaleLanguageDirectionRightToLeft);
        CHECK([NSLocale characterDirectionForLanguage:@"und-Thaa"] == NSLocaleLanguageDirectionRightToLeft);
        CHECK([NSLocale characterDirectionForLanguage:@"und-Nkoo"] == NSLocaleLanguageDirectionRightToLeft);
        CHECK([NSLocale characterDirectionForLanguage:@"ff-Adlm"] == NSLocaleLanguageDirectionRightToLeft);
        CHECK([NSLocale characterDirectionForLanguage:@"sd-Deva"] == NSLocaleLanguageDirectionLeftToRight);
        CHECK([NSLocale characterDirectionForLanguage:@"ks-Deva"] == NSLocaleLanguageDirectionLeftToRight);
        CHECK([NSLocale characterDirectionForLanguage:@"ar-Latn"] == NSLocaleLanguageDirectionLeftToRight);

        /* Line direction */
        NSString *nilLang = nil;
        CHECK([NSLocale lineDirectionForLanguage:@"en-GB"] == NSLocaleLanguageDirectionTopToBottom);
        CHECK([NSLocale lineDirectionForLanguage:@"ar-SA"] == NSLocaleLanguageDirectionTopToBottom);
        CHECK([NSLocale lineDirectionForLanguage:@""] == NSLocaleLanguageDirectionUnknown);
        CHECK([NSLocale lineDirectionForLanguage:nilLang] == NSLocaleLanguageDirectionUnknown);

        /* Unknown / invalid */
        CHECK([NSLocale characterDirectionForLanguage:@""] == NSLocaleLanguageDirectionUnknown);
        CHECK([NSLocale characterDirectionForLanguage:nilLang] == NSLocaleLanguageDirectionUnknown);
        CHECK([NSLocale characterDirectionForLanguage:@"123"] == NSLocaleLanguageDirectionUnknown);

        /* Direct CoreFoundation calls */
        CHECK(CFLocaleGetLanguageCharacterDirection((__bridge CFStringRef)@"fa") ==
              kCFLocaleLanguageDirectionRightToLeft);
        CHECK(CFLocaleGetLanguageLineDirection((__bridge CFStringRef)@"fa") ==
              kCFLocaleLanguageDirectionTopToBottom);

        /* NSLocale ISO lists */
        CHECK(NSLocale.availableLocaleIdentifiers.count > 500);
        CHECK([NSLocale.ISOLanguageCodes containsObject:@"en"]);
        CHECK([NSLocale.ISOCountryCodes containsObject:@"US"]);
        CHECK([NSLocale.ISOCurrencyCodes containsObject:@"USD"]);
        CHECK([NSLocale.commonISOCurrencyCodes containsObject:@"EUR"]);

        /* NSFileManager mounted volumes and NSURL volume properties */
        NSArray<NSURL *> *vols = [[NSFileManager defaultManager]
            mountedVolumeURLsIncludingResourceValuesForKeys:nil options:(1UL << 1)];
        CHECK(vols.count > 0);
        NSURL *root = [NSURL fileURLWithPath:@"/" isDirectory:YES];
        id vname = nil, vlocal = nil, veject = nil;
        NSError *err = nil;
        CHECK([root getResourceValue:&vname forKey:NSURLVolumeLocalizedNameKey error:&err] &&
              [vname isEqualToString:@"/"]);
        CHECK([root getResourceValue:&vlocal forKey:NSURLVolumeIsLocalKey error:&err] &&
              [vlocal isKindOfClass:[NSNumber class]]);
        CHECK([root getResourceValue:&veject forKey:NSURLVolumeIsEjectableKey error:&err] &&
              ![veject boolValue]);
    }
    printf("localedirection ok\n");
    return 0;
}
