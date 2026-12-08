#import <AppKit/AppKit.h>
#include <stdio.h>
#define CHECK(x) do { if (!(x)) { printf("FAIL %d\n", __LINE__); return 1; } } while (0)
@interface MyTouchResponder : NSResponder <NSTouchBarDelegate>
@property NSUInteger creationCount;
@end
@implementation MyTouchResponder
- (NSTouchBar *)makeTouchBar {
    NSTouchBar *bar = [NSTouchBar new];
    bar.defaultItemIdentifiers = @[@"open", NSTouchBarItemIdentifierFlexibleSpace];
    bar.delegate = self;
    return bar;
}
- (NSTouchBarItem *)touchBar:(NSTouchBar *)bar makeItemForIdentifier:(NSString *)ident {
    self.creationCount++;
    if (![ident isEqual:@"open"]) return nil;
    NSCustomTouchBarItem *item = [[NSCustomTouchBarItem alloc] initWithIdentifier:ident];
    item.view = [[NSView alloc] initWithFrame:NSZeroRect];
    return item;
}
@end

int main(void) {
    @autoreleasepool {
        CHECK([NSResponder new].touchBar == nil);
        MyTouchResponder *r = [MyTouchResponder new];
        NSTouchBar *bar = r.touchBar;
        CHECK(bar && bar == r.touchBar && bar.itemIdentifiers.count == 2);
        NSCustomTouchBarItem *item = (NSCustomTouchBarItem *)[bar itemForIdentifier:@"open"];
        CHECK(item.view && [item.identifier isEqual:@"open"]);
        CHECK([bar itemForIdentifier:@"open"] == item && r.creationCount == 1);
        CHECK([bar itemForIdentifier:NSTouchBarItemIdentifierFlexibleSpace] && r.creationCount == 1);
        CHECK([bar itemForIdentifier:@"not supported"] == nil);
    }
    return 0;
}
