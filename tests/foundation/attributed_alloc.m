// What +alloc gives for an attributed string is the object its initialiser
// returns, as on a Mac: bridges from other languages keep and release the
// first. And +alloc is +allocWithZone:, for a class that overrides that.
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

static int gone;
@interface Watch : NSObject
@end
@implementation Watch
- (void)dealloc { gone++; }
@end

@interface Only : NSObject
@end
@implementation Only
+ (instancetype)allocWithZone:(NSZone *)zone {
    static Only *one;
    if (!one) one = [super allocWithZone:zone];
    return one;
}
@end

/* What such a bridge does: one reference of its own to what +alloc gave and
 * one to what the initialiser gave, released apart. */
static void bridge(Class class, id (^start)(id)) {
    CFTypeRef raw = (__bridge_retained CFTypeRef)[class alloc];
    CFTypeRef made = (__bridge_retained CFTypeRef)start((__bridge id)raw);
    CHECK(raw == made);
    CHECK(CFGetRetainCount(raw) >= 2);
    CFRelease(made);
    CHECK([(__bridge NSAttributedString *)raw length] == 3);
    CFRelease(raw);
}

int main(void) {
    NSDictionary *attributes = @{@"a" : @1};
    NSAttributedString *source = [[NSAttributedString alloc] initWithString:@"abc" attributes:attributes];
    for (Class class in @[ NSAttributedString.class, NSMutableAttributedString.class ]) @autoreleasepool {
        bridge(class, ^id(id s) { return [s initWithString:@"abc"]; });
        bridge(class, ^id(id s) { return [s initWithString:@"abc" attributes:attributes]; });
        bridge(class, ^id(id s) { return [s initWithAttributedString:source]; });
        CHECK([[class alloc] init] != nil && [[class new] length] == 0);
    }

    @autoreleasepool {
        NSAttributedString *held = [[NSAttributedString alloc] initWithString:@"xy" attributes:@{@"w" : [Watch new]}];
        CHECK([[held attribute:@"w" atIndex:1 effectiveRange:NULL] isKindOfClass:Watch.class] && !gone);
        held = nil;
    }
    CHECK(gone == 1);

    /* Only a mutable one changes, and its source does not change with it. */
    NSMutableAttributedString *m = [[NSMutableAttributedString alloc] initWithAttributedString:source];
    [m replaceCharactersInRange:NSMakeRange(0, 1) withString:@"zz"];
    [m addAttribute:@"b" value:@2 range:NSMakeRange(3, 1)];
    CHECK([m.string isEqualToString:@"zzbc"] && [source.string isEqualToString:@"abc"]);
    CHECK([[m attributesAtIndex:3 effectiveRange:NULL] isEqual:@{@"a" : @1, @"b" : @2}]);
    CHECK([[source attributesAtIndex:2 effectiveRange:NULL] isEqual:attributes]);
    NSAttributedString *fixed = [[NSAttributedString alloc] initWithAttributedString:m];
    [m deleteCharactersInRange:NSMakeRange(0, 4)];
    CHECK([fixed.string isEqualToString:@"zzbc"] && fixed.copy == fixed && m.copy != m);
    CHECK([fixed isEqual:[[NSAttributedString alloc] initWithAttributedString:fixed]]);

    CHECK([Only alloc] == [Only alloc] && [Only new] == [[Only alloc] init]);
    puts("attributed alloc ok");
    return 0;
}
