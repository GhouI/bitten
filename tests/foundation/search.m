// Foundation: finding and splitting strings: -rangeOfString: with ranges,
// backwards, anchored and case-insensitive searches, and
// -componentsSeparatedByString: with empty parts, separators at the ends,
// overlapping separators and long strings.
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)
#define AT(r, loc, len) ((r).location == (loc) && (r).length == (len))
#define NONE(r) ((r).location == NSNotFound)

int main(void) {
    @autoreleasepool {
        NSString *h = @"hello";
        CHECK(AT([h rangeOfString:@"l"], 2, 1));
        CHECK(AT([h rangeOfString:@"l" options:NSBackwardsSearch], 3, 1));
        CHECK(AT([h rangeOfString:@"he" options:NSAnchoredSearch], 0, 2));
        CHECK(NONE([h rangeOfString:@"el" options:NSAnchoredSearch]));
        CHECK(AT([h rangeOfString:@"lo" options:NSAnchoredSearch | NSBackwardsSearch], 3, 2));
        CHECK(NONE([h rangeOfString:@"ll" options:NSAnchoredSearch | NSBackwardsSearch]));
        CHECK(AT([h rangeOfString:@"l" options:0 range:NSMakeRange(0, 3)], 2, 1));
        CHECK(AT([h rangeOfString:@"l" options:0 range:NSMakeRange(3, 2)], 3, 1));
        CHECK(NONE([h rangeOfString:@"l" options:0 range:NSMakeRange(4, 1)]));
        CHECK(NONE([h rangeOfString:@"llo" options:0 range:NSMakeRange(0, 4)]));
        CHECK(AT([@"HeLLo" rangeOfString:@"ll" options:NSCaseInsensitiveSearch], 2, 2));
        CHECK(NONE([h rangeOfString:@""]) && NONE([h rangeOfString:@"hello!"]));
        CHECK([h containsString:@"ell"] && ![h containsString:@"elo"]);

        CHECK([[@"a,b,,c" componentsSeparatedByString:@","] isEqual:(@[ @"a", @"b", @"", @"c" ])]);
        CHECK([[@",a," componentsSeparatedByString:@","] isEqual:(@[ @"", @"a", @"" ])]);
        CHECK([[@"" componentsSeparatedByString:@","] isEqual:@[ @"" ]]);
        CHECK([[@"abc" componentsSeparatedByString:@"abcd"] isEqual:@[ @"abc" ]]);
        CHECK([[@"aaa" componentsSeparatedByString:@"aa"] isEqual:(@[ @"", @"a" ])]);
        CHECK([[@"x::y::z" componentsSeparatedByString:@"::"] isEqual:(@[ @"x", @"y", @"z" ])]);
        CHECK([[@"naïve→ok→done" componentsSeparatedByString:@"→"] isEqual:(@[ @"naïve", @"ok", @"done" ])]);

        NSMutableString *big = [NSMutableString string];
        for (int i = 0; i < 20000; i++) [big appendFormat:@"%d\n", i];
        NSArray *lines = [big componentsSeparatedByString:@"\n"];
        CHECK(lines.count == 20001 && [lines[12345] isEqual:@"12345"] && [lines.lastObject isEqual:@""]);
        CHECK([[@"a-b-c" stringByReplacingOccurrencesOfString:@"-" withString:@"+"] isEqual:@"a+b+c"]);
    }
    puts("foundation search ok");
    return 0;
}
