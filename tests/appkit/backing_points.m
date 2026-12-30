/* Backing store coordinates run up: a flipped view's points are negative
 * there, its rectangles keep their size, and all come back the same. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

@interface Flipped : NSView
@end
@implementation Flipped
- (BOOL)isFlipped { return YES; }
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 100) styleMask:0 backing:NSBackingStoreBuffered defer:NO];
        CGFloat s = w.backingScaleFactor;
        NSPoint p = NSMakePoint(10, 20);
        NSRect r = NSMakeRect(10, 20, 30, 40);
        for (int flipped = 0; flipped < 2; flipped++) {
            NSView *v = [(flipped ? [Flipped alloc] : [NSView alloc]) initWithFrame:NSMakeRect(0, 0, 200, 100)];
            [w.contentView addSubview:v];
            NSPoint b = [v convertPointToBacking:p];
            CHECK(b.x == 10 * s && b.y == (flipped ? -20 : 20) * s);
            CHECK(NSEqualPoints([v convertPointFromBacking:b], p));
            NSRect br = [v convertRectToBacking:r];
            CHECK(NSEqualRects(br, NSMakeRect(10 * s, (flipped ? -60 : 20) * s, 30 * s, 40 * s)));
            CHECK(NSEqualRects([v convertRectFromBacking:br], r));
            CHECK(NSEqualSizes([v convertSizeToBacking:r.size], NSMakeSize(30 * s, 40 * s)));
            CHECK(NSEqualRects([v backingAlignedRect:NSMakeRect(9.9, 20.1, 30.2, 39.8) options:NSAlignAllEdgesNearest], r));
        }
    }
    puts("backing_points ok");
    return 0;
}
