/* A view's own layer asked to display itself, or one inside it: the view
 * updates its layer, or the layer its contents, at the next turn of the run
 * loop. And an animation context's group is one for the layers too. */
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

@interface Updating : NSView
@property int updates;
@end
@implementation Updating
- (BOOL)wantsUpdateLayer { return YES; }
- (void)updateLayer { self.updates++; }
@end
@interface Painter : NSObject <CALayerDelegate>
@property int displays;
@end
@implementation Painter
- (void)displayLayer:(CALayer *)layer { self.displays++; }
@end

static void turn(void) { [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]]; }

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 200) styleMask:NSWindowStyleMaskTitled
                                                         backing:NSBackingStoreBuffered defer:NO];
        Updating *view = [[Updating alloc] initWithFrame:NSMakeRect(10, 10, 100, 100)];
        view.wantsLayer = YES;
        [window.contentView addSubview:view];
        [window makeKeyAndOrderFront:nil];
        turn();
        int before = view.updates;
        CHECK(before > 0);
        turn();
        CHECK(view.updates == before);
        [view.layer setNeedsDisplay];
        turn();
        CHECK(view.updates == before + 1);
        dispatch_async(dispatch_get_global_queue(0, 0), ^{ [view.layer setNeedsDisplay]; });
        turn();
        CHECK(view.updates == before + 2);

        Painter *painter = [Painter new];
        CALayer *inside = [CALayer layer];
        inside.frame = CGRectMake(0, 0, 20, 20);
        inside.delegate = painter;
        [view.layer addSublayer:inside];
        turn();
        int shown = painter.displays;
        [inside setNeedsDisplay];
        turn();
        CHECK(painter.displays == shown + 1);
        turn();
        CHECK(painter.displays == shown + 1);

        [CATransaction flush];
        CHECK(![CATransaction disableActions]);
        [NSAnimationContext beginGrouping];
        [CATransaction setDisableActions:YES];
        CHECK([CATransaction disableActions]);
        [NSAnimationContext endGrouping];
        CHECK(![CATransaction disableActions]);
        puts("view layer display ok");
    }
    return 0;
}
