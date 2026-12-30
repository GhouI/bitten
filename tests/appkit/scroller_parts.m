/* NSScroller by itself: where its parts are, what it draws, and what the
 * mouse makes of it. */
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(x) do { if (!(x)) { printf("FAILED line %d: %s\n", __LINE__, #x); failures++; } } while (0)

@interface NSView (Bitmaps)
- (NSBitmapImageRep *)bitmapImageRepForCachingDisplayInRect:(NSRect)r;
- (void)cacheDisplayInRect:(NSRect)r toBitmapImageRep:(NSBitmapImageRep *)rep;
@end
@interface Target : NSObject
@property int count;
@property NSScrollerPart part;
@end
@implementation Target
- (void)scrolled:(NSScroller *)sender {
    self.count++;
    self.part = sender.hitPart;
}
@end

static NSEvent *mouse(NSEventType type, NSWindow *window, NSScroller *s, CGFloat x, CGFloat y) {
    return [NSEvent mouseEventWithType:type location:[s convertPoint:NSMakePoint(x, y) toView:nil] modifierFlags:0 timestamp:0
                          windowNumber:window.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1];
}
static CGFloat alpha(NSBitmapImageRep *rep, NSInteger x, NSInteger y) { return [rep colorAtX:x y:y].alphaComponent; }

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 300) styleMask:NSWindowStyleMaskTitled
                                                         backing:NSBackingStoreBuffered defer:NO];
        NSScroller *s = [[NSScroller alloc] initWithFrame:NSMakeRect(100, 50, 15, 200)];
        [window.contentView addSubview:s];
        s.scrollerStyle = NSScrollerStyleLegacy;
        s.enabled = YES;
        s.knobProportion = 0.25;
        s.doubleValue = 0.5;
        CHECK(NSEqualRects([s rectForPart:NSScrollerKnob], NSMakeRect(0, 75, 15, 50)));
        CHECK(NSEqualRects([s rectForPart:NSScrollerDecrementPage], NSMakeRect(0, 0, 15, 75)));
        CHECK(NSEqualRects([s rectForPart:NSScrollerIncrementPage], NSMakeRect(0, 125, 15, 75)));
        CHECK(NSEqualRects([s rectForPart:NSScrollerKnobSlot], s.bounds) && NSIsEmptyRect([s rectForPart:NSScrollerIncrementLine]));
        CHECK(s.usableParts == NSAllScrollerParts && s.hitPart == NSScrollerNoPart);
        CHECK([s testPart:NSMakePoint(105, 240)] == NSScrollerDecrementPage); /* the top of the window's space */
        CHECK([s testPart:NSMakePoint(105, 150)] == NSScrollerKnob && [s testPart:NSMakePoint(105, 60)] == NSScrollerIncrementPage);
        CHECK([s testPart:NSMakePoint(20, 60)] == NSScrollerNoPart);
        CHECK([NSScroller scrollerWidthForControlSize:NSControlSizeRegular scrollerStyle:NSScrollerStyleOverlay] > 0);
        s.floatValue = 2;
        CHECK(s.doubleValue == 1);
        s.doubleValue = 0.5;

        NSBitmapImageRep *rep = [s bitmapImageRepForCachingDisplayInRect:s.bounds];
        [s cacheDisplayInRect:s.bounds toBitmapImageRep:rep];
        NSInteger scale = rep.pixelsWide / 15;
        CHECK(alpha(rep, 7 * scale, 100 * scale) > alpha(rep, 7 * scale, 30 * scale) + 0.2);

        Target *target = [Target new];
        s.target = target;
        s.action = @selector(scrolled:);
        [NSApp postEvent:mouse(NSEventTypeLeftMouseDragged, window, s, 7, 137.5) atStart:NO];
        [NSApp postEvent:mouse(NSEventTypeLeftMouseUp, window, s, 7, 137.5) atStart:NO];
        [s mouseDown:mouse(NSEventTypeLeftMouseDown, window, s, 7, 100)];
        CHECK(s.doubleValue == 0.75 && target.count == 1 && target.part == NSScrollerKnob);
        [NSApp postEvent:mouse(NSEventTypeLeftMouseUp, window, s, 7, 10) atStart:NO];
        [s mouseDown:mouse(NSEventTypeLeftMouseDown, window, s, 7, 10)];
        CHECK(target.count == 2 && target.part == NSScrollerDecrementPage && s.hitPart == NSScrollerNoPart && s.doubleValue == 0.75);

        NSScroller *across = [[NSScroller alloc] initWithFrame:NSMakeRect(0, 0, 100, 15)];
        across.knobProportion = 0.4;
        across.doubleValue = 1;
        CHECK(NSEqualRects([across rectForPart:NSScrollerKnob], NSMakeRect(60, 0, 40, 15)));
        across.frame = NSMakeRect(0, 0, 20, 15);
        CHECK(across.usableParts == NSNoScrollerParts && NSIsEmptyRect([across rectForPart:NSScrollerKnob]));
    }
    if (failures) return 1;
    puts("scroller parts: ok");
    return 0;
}
