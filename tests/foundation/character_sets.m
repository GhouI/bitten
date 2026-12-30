/* Character sets over all of Unicode: planes past the first, the general
 * categories, and strings searched, split and trimmed by whole characters. */
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)
#define SAME(a, ...) do { id a_ = (a), b_ = (__VA_ARGS__); if (!(a_ == b_ || [a_ isEqual:b_])) { \
    printf("FAIL %s:%d: %s is %s\n", __FILE__, __LINE__, #a, [a_ description].UTF8String); exit(1); } } while (0)

static BOOL in(NSCharacterSet *set, const uint32_t *members, int n) {
    for (int i = 0; i < n; i++) if (![set longCharacterIsMember:members[i]]) { printf("U+%04X\n", members[i]); return NO; }
    return YES;
}
static BOOL out(NSCharacterSet *set, const uint32_t *others, int n) {
    for (int i = 0; i < n; i++) if ([set longCharacterIsMember:others[i]]) { printf("U+%04X\n", others[i]); return NO; }
    return YES;
}
#define HAS(set, ...) CHECK(in(NSCharacterSet.set, (const uint32_t[]){__VA_ARGS__}, sizeof((const uint32_t[]){__VA_ARGS__}) / 4))
#define LACKS(set, ...) CHECK(out(NSCharacterSet.set, (const uint32_t[]){__VA_ARGS__}, sizeof((const uint32_t[]){__VA_ARGS__}) / 4))

int main(void) {
    @autoreleasepool {
        /* Two faces share their first half. */
        NSCharacterSet *grin = [NSCharacterSet characterSetWithCharactersInString:@"\U0001F600!"];
        CHECK([grin longCharacterIsMember:0x1F600] && ![grin longCharacterIsMember:0x1F601] && ![grin characterIsMember:0xd83d] && [grin characterIsMember:'!']);
        CHECK([grin hasMemberInPlane:1] && [grin hasMemberInPlane:0] && ![grin hasMemberInPlane:2]);
        CHECK(![grin.invertedSet longCharacterIsMember:0x1F600] && [grin.invertedSet longCharacterIsMember:0x1F601] && [grin.invertedSet longCharacterIsMember:0x10ffff]);
        SAME(grin.invertedSet.invertedSet, grin);
        CHECK(grin.invertedSet.invertedSet.hash == grin.hash);
        CHECK(grin.bitmapRepresentation.length == 8192 + 8193);
        SAME([NSCharacterSet characterSetWithBitmapRepresentation:grin.bitmapRepresentation], grin);
        SAME([NSKeyedUnarchiver unarchivedObjectOfClass:[NSCharacterSet class]
                                               fromData:[NSKeyedArchiver archivedDataWithRootObject:grin requiringSecureCoding:YES error:NULL] error:NULL], grin);

        NSMutableCharacterSet *m = [NSMutableCharacterSet characterSetWithRange:NSMakeRange(0xfff0, 0x20020)];
        CHECK([m longCharacterIsMember:0xfff0] && [m longCharacterIsMember:0x1abcd] && [m longCharacterIsMember:0x3000f] && ![m longCharacterIsMember:0x30010]);
        [m removeCharactersInRange:NSMakeRange(0x10000, 0x10000)];
        CHECK(![m hasMemberInPlane:1] && [m hasMemberInPlane:2]);
        [m addCharactersInString:@"\U0001F600"];
        CHECK([m isSupersetOfSet:[NSCharacterSet characterSetWithCharactersInString:@"\U0001F600"]] && ![m isSupersetOfSet:grin]);
        [m formIntersectionWithCharacterSet:grin];
        SAME(m, [NSCharacterSet characterSetWithCharactersInString:@"\U0001F600"]);
        [m formUnionWithCharacterSet:grin];
        SAME(m, grin);
        [m removeCharactersInString:@"!\U0001F600"];
        SAME(m, [NSMutableCharacterSet new]);

        HAS(uppercaseLetterCharacterSet, 'A', 0xc9, 0x3a3 /* Σ */, 0x416 /* Ж */, 0x1c5 /* ǅ */, 0x1d400);
        LACKS(uppercaseLetterCharacterSet, 'a', 0x3c3, 0x436, '1');
        HAS(lowercaseLetterCharacterSet, 'z', 0x3c3, 0x436, 0xdf);
        LACKS(lowercaseLetterCharacterSet, 'Z', 0x416, 0x5d0);
        HAS(decimalDigitCharacterSet, '7', 0x663 /* Arabic */, 0x967, 0x1d7ce);
        LACKS(decimalDigitCharacterSet, 0xbd /* ½ */, 'a', 0x2167);
        HAS(letterCharacterSet, 'a', 0x5d0, 0x4e2d, 0x20000, 0x301);
        LACKS(letterCharacterSet, '1', 0x3001, 0x1F600, 0x20ac);
        HAS(alphanumericCharacterSet, 'a', 0xbd, 0x2167, 0x663);
        HAS(punctuationCharacterSet, '.', '_', 0x201c, 0x3001, 0x5be, 0x61f);
        LACKS(punctuationCharacterSet, '+', '$', 'a', ' ');
        HAS(symbolCharacterSet, '+', '$', 0x20ac, 0x1F600, 0x2192);
        HAS(nonBaseCharacterSet, 0x301, 0x5b0, 0x20d0);
        HAS(controlCharacterSet, 0, 0x1b, 0x7f, 0xad, 0x200e, 0xe0041);
        LACKS(controlCharacterSet, ' ', 'a');
        HAS(capitalizedLetterCharacterSet, 0x1c5);
        LACKS(capitalizedLetterCharacterSet, 'A');
        HAS(decomposableCharacterSet, 0xe9, 0x1e00, 0xfb01);
        LACKS(decomposableCharacterSet, 'e', 0xac00);
        HAS(illegalCharacterSet, 0xffff, 0x1fffe, 0x378);
        LACKS(illegalCharacterSet, 'a', 0x1F600);
        HAS(whitespaceCharacterSet, ' ', '\t', 0xa0, 0x3000);
        LACKS(whitespaceCharacterSet, '\n', 0x2028);
        HAS(whitespaceAndNewlineCharacterSet, ' ', '\n', 0x85, 0x2028);

        NSCharacterSet *one = [NSCharacterSet characterSetWithCharactersInString:@"\U0001F600"];
        SAME([@"a\U0001F600b\U0001F601c" componentsSeparatedByCharactersInSet:one], @[ @"a", @"b\U0001F601c" ]);
        SAME([@"\U0001F600\U0001F601x\U0001F600" stringByTrimmingCharactersInSet:one], @"\U0001F601x");
        SAME([@"" componentsSeparatedByCharactersInSet:one], @[ @"" ]);
        CHECK(NSEqualRanges([@"\U0001F601\U0001F600" rangeOfCharacterFromSet:one], NSMakeRange(2, 2)));
        CHECK(NSEqualRanges([@"\U0001F600\U0001F601" rangeOfCharacterFromSet:one options:NSBackwardsSearch], NSMakeRange(0, 2)));
        CHECK([@"\U0001F601x" rangeOfCharacterFromSet:one options:NSAnchoredSearch].location == NSNotFound);
        SAME([[@"x\U0001F600y" componentsSeparatedByCharactersInSet:NSCharacterSet.illegalCharacterSet] componentsJoinedByString:@""], @"x\U0001F600y");

        NSScanner *scanner = [NSScanner scannerWithString:@"ab\U0001F601\U0001F600\U0001F600z"];
        NSString *found = nil;
        CHECK([scanner scanUpToCharactersFromSet:one intoString:&found]);
        SAME(found, @"ab\U0001F601");
        CHECK([scanner scanCharactersFromSet:one intoString:&found] && scanner.scanLocation == 8);
        SAME(found, @"\U0001F600\U0001F600");
    }
    puts("character sets ok");
    return 0;
}
