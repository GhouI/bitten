#import <AppKit/AppKit.h>
#include <stdio.h>
#define CHECK(x) do { if (!(x)) { printf("FAIL %d\n", __LINE__); return 1; } } while (0)
int main(void) {
    @autoreleasepool {
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:@"Plain" action:NULL keyEquivalent:@""];
        CHECK(item.attributedTitle == nil);
        NSFont *font = [NSFont boldSystemFontOfSize:18];
        NSMutableAttributedString *title = [[NSMutableAttributedString alloc] initWithString:@"Styled"
                                          attributes:@{NSFontAttributeName: font}];
        item.attributedTitle = title;
        [title replaceCharactersInRange:NSMakeRange(0, title.length) withString:@"Changed"];
        CHECK([item.attributedTitle.string isEqual:@"Styled"] && [item.title isEqual:@"Plain"]);
        CHECK([[item.attributedTitle attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL] isEqual:font]);
        item.attributedTitle = nil;
        CHECK(item.attributedTitle == nil && [item.title isEqual:@"Plain"]);
    }
    return 0;
}
