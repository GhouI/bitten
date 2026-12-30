// A titled window put on the screen, or given another size there, keeps its top
// edge below the menu bar; a subclass can say otherwise.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

@interface FreeWindow : NSWindow
@end
@implementation FreeWindow
- (NSRect)constrainFrameRect:(NSRect)frame toScreen:(NSScreen *)screen { return frame; }
@end

static NSWindow *window(Class kind, NSRect frame, NSWindowStyleMask style) {
    NSWindow *w = [[kind alloc] initWithContentRect:NSMakeRect(0, 0, 200, 100) styleMask:style backing:NSBackingStoreBuffered defer:NO];
    w.releasedWhenClosed = NO;
    [w setFrame:frame display:NO];
    return w;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSScreen *screen = [NSScreen mainScreen];
        NSRect all = screen.frame, usable = screen.visibleFrame;
        CHECK(NSMaxY(usable) < NSMaxY(all));
        NSWindowStyleMask plain = NSWindowStyleMaskTitled, sized = plain | NSWindowStyleMaskResizable;
        NSRect high = NSMakeRect(30, NSMaxY(all) - 150, 300, 150);

        NSWindow *w = window([NSWindow class], high, plain);
        CHECK(NSEqualRects(w.frame, high)); /* not on the screen yet */
        [w orderFront:nil];
        CHECK(NSMaxY(w.frame) == NSMaxY(usable) && NSEqualSizes(w.frame.size, high.size) && w.frame.origin.x == 30);
        [w setFrameOrigin:high.origin];     /* moved, it goes where it is told */
        CHECK(NSEqualRects(w.frame, high));
        [w setFrame:NSInsetRect(high, -10, -10) display:NO];
        CHECK(NSMaxY(w.frame) == NSMaxY(usable) && w.frame.size.height == 170);
        [w orderOut:nil];

        NSRect tall = NSMakeRect(30, 0, 300, NSHeight(all) + 100);
        w = window([NSWindow class], tall, sized);
        [w orderFront:nil];
        CHECK(NSHeight(w.frame) == NSHeight(usable) && NSMaxY(w.frame) == NSMaxY(usable));
        [w orderOut:nil];
        NSRect low = NSMakeRect(30, -60, 300, 150);
        w = window([NSWindow class], low, sized);
        [w orderFront:nil];
        CHECK(NSEqualRects(w.frame, low));
        [w orderOut:nil];

        for (NSWindow *free in @[ window([NSWindow class], high, NSWindowStyleMaskBorderless), window([FreeWindow class], high, plain) ]) {
            [free orderFront:nil];
            CHECK(NSEqualRects(free.frame, high));
            [free orderOut:nil];
        }
        puts("window constrain: ok");
    }
    return 0;
}
