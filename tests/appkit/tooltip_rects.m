/* Tool tip rects, whose tags are tracking areas with an owner that answers
 * the mouse, and transforms put into the graphics context. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

@interface Tips : NSObject {
  @public
    int asked;
    NSInteger tag;
    void *data;
}
@end
@implementation Tips
- (NSString *)view:(NSView *)view stringForToolTip:(NSInteger)t point:(NSPoint)point userData:(void *)d {
    asked++;
    tag = t;
    data = d;
    return @"a tip";
}
@end

@interface NSEvent (EnterExit)
+ (NSEvent *)enterExitEventWithType:(NSEventType)type location:(NSPoint)location modifierFlags:(NSEventModifierFlags)flags
                          timestamp:(NSTimeInterval)time windowNumber:(NSInteger)window context:(NSGraphicsContext *)context
                        eventNumber:(NSInteger)event trackingNumber:(NSInteger)tracking userData:(void *)data;
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSRect whole = NSMakeRect(0, 0, 100, 50);
        NSWindow *w = [[NSWindow alloc] initWithContentRect:whole styleMask:NSWindowStyleMaskBorderless
                                                    backing:NSBackingStoreBuffered defer:NO];
        NSView *v = w.contentView;
        NSUInteger before = v.trackingAreas.count;
        Tips *tips = [Tips new];
        int mark;
        NSInteger tag = [v addToolTipRect:NSMakeRect(10, 10, 20, 20) owner:tips userData:&mark];
        NSInteger other = [v addToolTipRect:NSMakeRect(40, 10, 20, 20) owner:@"fixed" userData:NULL];
        CHECK(tag && other && tag != other && v.trackingAreas.count == before + 2);

        NSTrackingArea *area = (__bridge NSTrackingArea *)(void *)tag;
        CHECK([v.trackingAreas containsObject:area] && area.owner && area.userInfo);
        NSEvent *e = [NSEvent enterExitEventWithType:NSEventTypeMouseEntered location:NSMakePoint(15, 15) modifierFlags:0 timestamp:0
                                        windowNumber:w.windowNumber context:nil eventNumber:0 trackingNumber:tag userData:NULL];
        [area.owner mouseEntered:e];
        CHECK(tips->asked == 1 && tips->tag == tag && tips->data == &mark);
        [area.owner mouseExited:e];

        [v removeToolTip:tag];
        CHECK(v.trackingAreas.count == before + 1);
        [v removeAllToolTips];
        CHECK(v.trackingAreas.count == before);

        CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
        CGContextRef c = CGBitmapContextCreate(NULL, 40, 40, 8, 160, rgb, kCGImageAlphaPremultipliedLast);
        CGColorSpaceRelease(rgb);
        [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:c flipped:NO]];
        NSAffineTransform *move = [NSAffineTransform transform];
        [move translateXBy:5 yBy:7];
        [move concat];
        [move concat];
        CGPoint p = CGContextConvertPointToDeviceSpace(c, CGPointZero);
        CHECK(p.x == 10 && p.y == 14);
        [move set];
        p = CGContextConvertPointToDeviceSpace(c, CGPointZero);
        CHECK(p.x == 5 && p.y == 7);
        NSBezierPath *moved = [move transformBezierPath:[NSBezierPath bezierPathWithRect:NSMakeRect(0, 0, 3, 4)]];
        CHECK(NSEqualRects(moved.bounds, NSMakeRect(5, 7, 3, 4)));
        CGContextRelease(c);

        NSButtonCell *cell = [[NSButtonCell alloc] initTextCell:@"x"];
        CHECK(cell.nextState == NSControlStateValueOn);
        cell.state = NSControlStateValueOn;
        CHECK(cell.nextState == NSControlStateValueOff);
        cell.state = NSControlStateValueOff;
        cell.allowsMixedState = YES;
        CHECK(cell.nextState == NSControlStateValueMixed);
        printf("tool tip rects ok\n");
    }
    return 0;
}
