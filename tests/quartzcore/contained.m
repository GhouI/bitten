/* A view whose contents live in a sublayer of its backing layer. */
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>
#include <stdlib.h>
#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

/* A backing layer that leaves its display to a sublayer, whose delegate is
 * the same view (Qt's container layer). */
@interface Container : CALayer
@end
@implementation Container
- (void)setNeedsDisplayInRect:(CGRect)r { [self.sublayers.firstObject setNeedsDisplayInRect:r]; }
- (void)setNeedsDisplay { [self setNeedsDisplayInRect:CGRectInfinite]; }
- (void)layoutSublayers {
    [super layoutSublayers];
    self.sublayers.firstObject.frame = self.bounds;
}
@end
@interface Contained : NSView
@property CALayer *content;
@property int shown;
@end
@implementation Contained
- (CALayer *)makeBackingLayer {
    Container *c = [Container layer];
    self.content = [CALayer layer];
    self.content.delegate = (id)self;
    [c addSublayer:self.content];
    return c;
}
- (void)displayLayer:(CALayer *)layer { self.shown += layer == self.content; }
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 50, 50) styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered defer:NO];
        Contained *view = [[Contained alloc] initWithFrame:NSMakeRect(0, 0, 50, 50)];
        view.wantsLayer = YES;
        w.contentView = view;
        [w makeKeyAndOrderFront:nil];
        [w display];
        CHECK(view.shown > 0);
        CHECK(NSEqualRects(view.content.frame, view.bounds) && view.bounds.size.width == 50);
        [w close];
    }
    puts("contained layer ok");
    return 0;
}
