#import <AppKit/AppKit.h>
#include <stdio.h>

@interface NSCell (BNOverrideFixture)
@property(copy) NSString *accessibilityTitle;
- (BOOL)accessibilitySetOverrideValue:(id)value forAttribute:(NSString *)attribute;
- (id)_bn_accessibilityOverrideValueForAttribute:(NSString *)attribute;
@end

int main(void) {
    @autoreleasepool {
        NSButtonCell *first = [[NSButtonCell alloc] initTextCell:@"Play"];
        NSButtonCell *second = [[NSButtonCell alloc] initTextCell:@"Pause"];
        first.accessibilityTitle = @"Standard title";
        if (![first accessibilitySetOverrideValue:@"Alternate title" forAttribute:@"AXTitle"] ||
            ![first accessibilitySetOverrideValue:@42 forAttribute:@"AXCustom"] ||
            ![[first _bn_accessibilityOverrideValueForAttribute:@"AXTitle"] isEqual:@"Alternate title"] ||
            ![[first _bn_accessibilityOverrideValueForAttribute:@"AXCustom"] isEqual:@42] ||
            [second _bn_accessibilityOverrideValueForAttribute:@"AXTitle"] ||
            ![first.accessibilityTitle isEqual:@"Standard title"])
            return 1;
        if (![first accessibilitySetOverrideValue:nil forAttribute:@"AXTitle"] ||
            [first _bn_accessibilityOverrideValueForAttribute:@"AXTitle"] ||
            [first accessibilitySetOverrideValue:@"bad" forAttribute:@""] ||
            [[[NSSegmentedCell alloc] init] accessibilitySetOverrideValue:@1 forAttribute:@"AXValue"])
            return 2;
        puts("PASS per-cell accessibility attribute overrides, restoration, and validation");
        return 0;
    }
}
