/* CFBundleCopyLocalizationsForPreferences and CFBundleCopyPreferredLocalizationsFromArray. */
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

static BOOL matches(NSArray<NSString *> *available, NSArray<NSString *> *preferences, NSString *expected) {
    CFArrayRef result = CFBundleCopyLocalizationsForPreferences((__bridge CFArrayRef)available,
                                                                (__bridge CFArrayRef)preferences);
    if (!result) return NO;
    NSArray<NSString *> *choices = (__bridge_transfer NSArray<NSString *> *)result;
    return choices.count == 1 && [choices.firstObject isEqualToString:expected];
}

int main(void) {
    @autoreleasepool {
        NSArray *available = @[ @"fr", @"en", @"fr_CA", @"pt_BR" ];
        CHECK(matches(available, @[ @"fr-ca" ], @"fr_CA"));
        CHECK(matches(available, @[ @"fr-FR" ], @"fr"));
        CHECK(matches(available, @[ @"pt-PT" ], @"pt_BR"));
        CHECK(matches(available, @[ @"ja-JP" ], @"en"));
        CHECK(matches(available, @[ @"ja", @"fr_CA" ], @"fr_CA"));

        /* Prefer exact base language over a different regional variant. */
        CHECK(matches(@[ @"en-GB", @"en" ], @[ @"en-US" ], @"en"));
        CHECK(matches(@[ @"fr_CA", @"fr" ], @[ @"fr-FR" ], @"fr"));
        CHECK(matches(@[ @"English", @"fr" ], @[ @"en-US" ], @"English"));

        /* Script-aware matching (e.g. zh-Hans-CN -> zh-Hans, not zh-Hant). */
        CHECK(matches(@[ @"zh-Hant", @"zh-Hans", @"en" ], @[ @"zh-Hans-CN" ], @"zh-Hans"));
        CHECK(matches(@[ @"zh-Hant", @"zh-Hans", @"en" ], @[ @"zh-CN" ], @"zh-Hans"));
        CHECK(matches(@[ @"zh-Hans", @"zh-Hant", @"en" ], @[ @"zh-TW" ], @"zh-Hant"));
        CHECK(matches(@[ @"zh-Hant", @"en" ], @[ @"zh-Hans-CN", @"en" ], @"en"));

        /* Fallback order: en -> English -> Base -> first available -> empty. */
        CHECK(matches(@[ @"de", @"Base" ], @[ @"ja" ], @"Base"));
        CHECK(matches(@[ @"de", @"it" ], @[ @"ja" ], @"de"));
        CHECK(matches(@[ @"de", @"English", @"Base" ], @[ @"ja" ], @"English"));

        /* Empty and NULL inputs. */
        CHECK(CFBundleCopyLocalizationsForPreferences(NULL, NULL) == NULL);
        CHECK(CFBundleCopyPreferredLocalizationsFromArray(NULL) == NULL);
        CFArrayRef emptyRef = CFBundleCopyLocalizationsForPreferences((__bridge CFArrayRef)@[], (__bridge CFArrayRef)@[ @"en" ]);
        CHECK(emptyRef != NULL && CFArrayGetCount(emptyRef) == 0);
        CFRelease(emptyRef);
    }

    /* Verify CF retain ownership survives autorelease pool drain. */
    CFArrayRef owned = NULL;
    @autoreleasepool {
        NSArray *avail = @[ @"en", @"de", @"Base" ];
        owned = CFBundleCopyPreferredLocalizationsFromArray((__bridge CFArrayRef)avail);
        CHECK(owned != NULL && CFArrayGetCount(owned) == 1);
    }
    CHECK(CFArrayGetCount(owned) == 1);
    CFRelease(owned);

    puts("bundle_localizations ok");
    return 0;
}
