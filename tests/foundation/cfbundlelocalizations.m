/* VLC chooses its localization through the C bundle API. */
#import <Foundation/Foundation.h>

static int matches(NSArray *available, NSArray *preferences, NSString *expected) {
    CFArrayRef result = CFBundleCopyLocalizationsForPreferences((__bridge CFArrayRef)available,
                                                               (__bridge CFArrayRef)preferences);
    NSArray *choices = (__bridge_transfer NSArray *)result;
    return choices.count == 1 && [choices.firstObject isEqualToString:expected];
}

int main(void) {
    @autoreleasepool {
        NSArray *available = @[ @"fr", @"en", @"fr_CA", @"pt_BR" ];
        if (!matches(available, @[ @"fr-ca" ], @"fr_CA")) return 1;
        if (!matches(available, @[ @"pt-PT" ], @"pt_BR")) return 2;
        if (!matches(available, @[ @"ja-JP" ], @"en")) return 3;
        if (!matches(available, @[ @"ja", @"fr_CA" ], @"fr_CA")) return 4;
    }
    return 0;
}
