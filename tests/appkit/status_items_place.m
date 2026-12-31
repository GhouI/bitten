// The window that has the status items stays on the screen as they come and change.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

@interface Owner : NSObject <NSMenuDelegate>
@property NSStatusItem *item;
@property NSMenu *menu;
@property int clicks, opened;
@end
@implementation Owner
- (void)clicked:(id)sender {
    if (++self.clicks > 1) return;
    self.item.menu = self.menu;
    [self.item.button performClick:nil];
    self.item.menu = nil;
}
- (void)menuWillOpen:(NSMenu *)menu { self.opened++; }
@end

static void check(NSStatusItem *item) {
    NSWindow *panel = item.button.window;
    CHECK(panel.isVisible && NSContainsRect(NSScreen.mainScreen.visibleFrame, panel.frame));
}
int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        dispatch_async(dispatch_get_main_queue(), ^{
            NSStatusItem *one = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
            one.button.title = @"One";
            check(one);
            one.length = 200;
            check(one);
            NSStatusItem *two = [NSStatusBar.systemStatusBar statusItemWithLength:40];
            check(one);
            check(two);
            // Dimmed, but still working.
            NSStatusBarButton *button = one.button;
            CHECK(!button.appearsDisabled);
            NSBitmapImageRep *before = [button bitmapImageRepForCachingDisplayInRect:button.bounds];
            [button cacheDisplayInRect:button.bounds toBitmapImageRep:before];
            button.appearsDisabled = YES;
            CHECK(button.appearsDisabled && button.isEnabled);
            NSBitmapImageRep *after = [button bitmapImageRepForCachingDisplayInRect:button.bounds];
            [button cacheDisplayInRect:button.bounds toBitmapImageRep:after];
            CGFloat most[2] = {0, 0};
            for (NSInteger y = 0; y < before.pixelsHigh; y++)
                for (NSInteger x = 0; x < before.pixelsWide; x++) {
                    most[0] = MAX(most[0], [before colorAtX:x y:y].alphaComponent);
                    most[1] = MAX(most[1], [after colorAtX:x y:y].alphaComponent);
                }
            CHECK(most[0] > 0.7 && most[1] > 0.1 && most[1] < most[0] / 2);
            // An action that opens a menu by setting it and clicking again.
            Owner *owner = [Owner new];
            owner.item = two;
            owner.menu = [[NSMenu alloc] initWithTitle:@"Two"];
            [owner.menu addItemWithTitle:@"First" action:NULL keyEquivalent:@""];
            owner.menu.delegate = owner;
            two.button.target = owner;
            two.button.action = @selector(clicked:);
            [two.button performClick:nil];
            CHECK(owner.clicks == 1 && owner.opened == 1);
            [owner.menu cancelTracking];
            [two.button performClick:nil];
            CHECK(owner.clicks == 2 && owner.opened == 1);
            puts("status items: ok");
            exit(0);
        });
        [NSApp run];
    }
    return 1;
}
