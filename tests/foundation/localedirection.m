/* Cocoa VLC asks NSLocale for its UI language orientation. */
#import <Foundation/Foundation.h>

int main(void) {
    @autoreleasepool {
        if ([NSLocale characterDirectionForLanguage:@"en-GB"] != NSLocaleLanguageDirectionLeftToRight)
            return 1;
        if ([NSLocale characterDirectionForLanguage:@"AR-IQ"] != NSLocaleLanguageDirectionRightToLeft)
            return 2;
        if ([NSLocale characterDirectionForLanguage:@"he"] != NSLocaleLanguageDirectionRightToLeft)
            return 3;
        if ([NSLocale characterDirectionForLanguage:@""] != NSLocaleLanguageDirectionUnknown)
            return 4;
        if (CFLocaleGetLanguageCharacterDirection((__bridge CFStringRef)@"fa") !=
                kCFLocaleLanguageDirectionRightToLeft) return 5;
    }
    return 0;
}
