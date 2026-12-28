// View geometry with flipped and unflipped views: point and rect
// conversion through the hierarchy and hit testing.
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
        NSView *root = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 200, 200)];
        Flipped *f = [[Flipped alloc] initWithFrame:NSMakeRect(10, 20, 100, 100)];
        [root addSubview:f];
        NSView *child = [[NSView alloc] initWithFrame:NSMakeRect(5, 10, 20, 30)];
        [f addSubview:child];

        // f's (0, 0) is its top-left: root y = 20 + 100.
        NSPoint p = [f convertPoint:NSMakePoint(0, 0) toView:root];
        CHECK(p.x == 10 && p.y == 120);
        p = [root convertPoint:NSMakePoint(10, 120) toView:f];
        CHECK(p.x == 0 && p.y == 0);
        // child sits 10 down from f's top; its own (0, 0) is its bottom-left,
        // 10 + 30 down from f's top: root y = 120 - 40 = 80.
        p = [child convertPoint:NSMakePoint(0, 0) toView:root];
        CHECK(p.x == 15 && p.y == 80);
        p = [root convertPoint:NSMakePoint(15, 80) toView:child];
        CHECK(p.x == 0 && p.y == 0);
        NSRect r = [child convertRect:child.bounds toView:root];
        CHECK(NSEqualRects(r, NSMakeRect(15, 80, 20, 30)));

        // Hit testing: root (20, 100) is inside child (root y 80...110).
        CHECK([root hitTest:NSMakePoint(20, 100)] == child);
        CHECK([root hitTest:NSMakePoint(20, 40)] == f);
        CHECK([root hitTest:NSMakePoint(150, 150)] == root);

        // Who watches a view hears once of a frame set, and of bounds.
        __block int frames = 0, bounds = 0;
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        [center addObserverForName:NSViewFrameDidChangeNotification object:child queue:nil usingBlock:^(NSNotification *n) { frames++; }];
        [center addObserverForName:NSViewBoundsDidChangeNotification object:child queue:nil usingBlock:^(NSNotification *n) { bounds++; }];
        child.frame = NSMakeRect(1, 2, 30, 40);
        CHECK(frames == 1 && bounds == 0);
        child.frame = child.frame;
        CHECK(frames == 1);
        [child setFrameOrigin:NSMakePoint(5, 5)];
        [child setFrameSize:NSMakeSize(50, 50)];
        CHECK(frames == 3);
        [child setBoundsOrigin:NSMakePoint(5, 0)];
        CHECK(frames == 3 && bounds == 1);
        child.postsFrameChangedNotifications = child.postsBoundsChangedNotifications = NO;
        child.frame = NSMakeRect(0, 0, 10, 10);
        [child setBoundsOrigin:NSZeroPoint];
        CHECK(frames == 3 && bounds == 1);
        puts("appkit geometry ok");
    }
    return 0;
}
