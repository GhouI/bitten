/* Gesture recognizers: which presses they take, and which the view still gets. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); return 1; } } while (0)

@interface Seen : NSView
@property int downs, drags, ups;
@end
@implementation Seen
- (void)mouseDown:(NSEvent *)e { self.downs++; }
- (void)mouseDragged:(NSEvent *)e { self.drags++; }
- (void)mouseUp:(NSEvent *)e { self.ups++; }
@end
@interface Target : NSObject <NSGestureRecognizerDelegate>
@property int clicks, doubles;
@property BOOL refuse;
@property NSMutableString *pan;
@property NSPoint moved;
@end
@implementation Target
- (void)clicked:(id)sender { self.clicks++; }
- (void)doubled:(id)sender { self.doubles++; }
- (void)panned:(NSPanGestureRecognizer *)pan {
    [self.pan appendFormat:@"%ld", (long)pan.state];
    self.moved = [pan translationInView:pan.view];
}
- (BOOL)gestureRecognizerShouldBegin:(NSGestureRecognizer *)r { return !self.refuse; }
@end

static NSWindow *window;
static void mouse(NSEventType type, CGFloat x, CGFloat y, NSInteger clicks) {
    [NSApp sendEvent:[NSEvent mouseEventWithType:type location:NSMakePoint(x, y) modifierFlags:0 timestamp:0
                                    windowNumber:window.windowNumber context:nil eventNumber:0 clickCount:clicks pressure:1]];
    /* what the recognizers put back for the view */
    for (NSEvent *e; (e = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:nil inMode:NSDefaultRunLoopMode dequeue:YES]);) [NSApp sendEvent:e];
}
static void click(CGFloat x, CGFloat y, NSInteger clicks) {
    mouse(NSEventTypeLeftMouseDown, x, y, clicks);
    mouse(NSEventTypeLeftMouseUp, x, y, clicks);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 200) styleMask:0 backing:NSBackingStoreBuffered defer:NO];
        Seen *view = [[Seen alloc] initWithFrame:NSMakeRect(0, 0, 200, 200)];
        window.contentView = view;
        Target *target = [Target new];
        target.pan = [NSMutableString string];

        click(50, 50, 1);
        CHECK(view.downs == 1 && view.ups == 1);

        NSClickGestureRecognizer *one = [[NSClickGestureRecognizer alloc] initWithTarget:target action:@selector(clicked:)];
        [view addGestureRecognizer:one];
        CHECK(one.view == view && one.delaysPrimaryMouseButtonEvents);
        click(50, 50, 1);
        CHECK(target.clicks == 1 && view.downs == 1 && view.ups == 1 && one.state == NSGestureRecognizerStatePossible);

        /* a drag is no click: the view gets the press it missed */
        mouse(NSEventTypeLeftMouseDown, 50, 50, 1);
        CHECK(view.downs == 1);
        mouse(NSEventTypeLeftMouseDragged, 80, 50, 1);
        mouse(NSEventTypeLeftMouseUp, 80, 50, 1);
        CHECK(target.clicks == 1 && view.downs == 2 && view.drags == 1 && view.ups == 2);

        /* nor is one the delegate refuses */
        one.delegate = target;
        target.refuse = YES;
        click(50, 50, 1);
        CHECK(target.clicks == 1 && view.downs == 3 && view.ups == 3);
        target.refuse = NO;

        /* a double click, beside the single one */
        NSClickGestureRecognizer *two = [[NSClickGestureRecognizer alloc] initWithTarget:target action:@selector(doubled:)];
        two.numberOfClicksRequired = 2;
        one.enabled = NO;
        [view addGestureRecognizer:two];
        click(50, 50, 1);
        click(50, 50, 2);
        CHECK(target.clicks == 1 && target.doubles == 1 && view.downs == 4);
        [view removeGestureRecognizer:two];

        /* a recognizer on a view gets the presses in its subviews, but not a control's */
        one.enabled = YES;
        NSButton *button = [[NSButton alloc] initWithFrame:NSMakeRect(100, 100, 80, 30)];
        Seen *inner = [[Seen alloc] initWithFrame:NSMakeRect(0, 100, 50, 50)];
        [view addSubview:inner];
        [view addSubview:button];
        click(20, 120, 1);
        CHECK(target.clicks == 2 && inner.downs == 0);
        [view removeGestureRecognizer:one];

        [view addGestureRecognizer:[[NSPanGestureRecognizer alloc] initWithTarget:target action:@selector(panned:)]];
        mouse(NSEventTypeLeftMouseDown, 50, 50, 1);
        mouse(NSEventTypeLeftMouseDragged, 60, 50, 1);
        mouse(NSEventTypeLeftMouseDragged, 75, 45, 1);
        mouse(NSEventTypeLeftMouseUp, 75, 45, 1);
        CHECK([target.pan isEqual:@"123"] && target.moved.x == 25 && target.moved.y == -5);
        puts("gestures: ok");
    }
    return 0;
}
