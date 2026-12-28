/* CFString formatting and NSString case and normalization, which share code. */
#import <Foundation/Foundation.h>
#include <stdio.h>

#define CHECK(x) do { if (!(x)) { printf("FAILED %s:%d: %s\n", __FILE__, __LINE__, #x); return 1; } } while (0)

int main(void) {
    @autoreleasepool {
        CFStringRef s = CFStringCreateWithFormat(NULL, NULL, ((__bridge CFStringRef)@"%@ has %d of %.1f%% in %s"), ((__bridge CFStringRef)@"Caf\u00e9"), 3, 12.5, "x");
        CHECK([(__bridge NSString *)s isEqualToString:@"Caf\u00e9 has 3 of 12.5% in x"]);
        CFMutableStringRef m = CFStringCreateMutableCopy(NULL, 0, s);
        CFStringAppendFormat(m, NULL, ((__bridge CFStringRef)@" [%05ld]"), 42L);
        CHECK([(__bridge NSString *)m hasSuffix:@"in x [00042]"]);
        CFRelease(m);
        CFRelease(s);

        CHECK([@"stra\u00dfe \u0436".uppercaseString isEqualToString:@"STRASSE \u0416"]);
        CHECK([@"\u00c9T\u00c9 \u03a9".lowercaseString isEqualToString:@"\u00e9t\u00e9 \u03c9"]);
        CHECK([@"hello wORLD, don't".capitalizedString isEqualToString:@"Hello World, Don't"]);
        CHECK(@"\u00e9".decomposedStringWithCanonicalMapping.length == 2);
        CHECK([@"e\u0301".precomposedStringWithCanonicalMapping isEqualToString:@"\u00e9"]);
        CHECK([@"\ufb01".precomposedStringWithCompatibilityMapping isEqualToString:@"fi"]);
        CHECK(@"".uppercaseString.length == 0);
        puts("cfstring format: ok");
    }
    return 0;
}
