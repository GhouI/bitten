/* VLC brackets its window transition with screen-update calls. */
#import <AppKit/AppKit.h>

static NSUInteger draws;
@interface CounterView : NSView
@end
@implementation CounterView
- (void)drawRect:(NSRect)dirty {
    draws++;
    [[NSColor blueColor] setFill];
    NSRectFill(dirty);
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(10, 10, 100, 100)
            styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
        window.contentView = [[CounterView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
        [window orderFront:nil];
        [window display];
        NSUInteger before = draws;
        if (before == 0) return 1;
        NSDisableScreenUpdates();
        NSDisableScreenUpdates();
        [window display];
        if (draws != before) return 2;
        NSEnableScreenUpdates();
        [window displayIfNeeded];
        if (draws != before) return 3;
        NSEnableScreenUpdates();
        [window displayIfNeeded];
        if (draws <= before) return 4;
        [window close];
    }
    return 0;
}
