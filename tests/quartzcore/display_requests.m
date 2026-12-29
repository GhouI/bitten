// A layer class may send -setNeedsDisplay on to -setNeedsDisplayInRect:, or the
// other way round, and pass that on to its superclass: neither of CALayer's
// methods calls the other one through the class.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>
#include <stdlib.h>
#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

static int asked; /* how often the class was, since it was last looked at */
static int count(void) {
    int n = asked;
    asked = 0;
    return n;
}

#define RELAYS(base)                                                                                \
    @interface base##InRect : base                                                                  \
    @end                                                                                            \
    @implementation base##InRect                                                                    \
    - (void)setNeedsDisplay { [self setNeedsDisplayInRect:CGRectInfinite]; }                        \
    - (void)setNeedsDisplayInRect:(CGRect)r { asked++; [super setNeedsDisplayInRect:r]; }           \
    @end                                                                                            \
    @interface base##Whole : base                                                                   \
    @end                                                                                            \
    @implementation base##Whole                                                                     \
    - (void)setNeedsDisplay { asked++; [super setNeedsDisplay]; }                                   \
    - (void)setNeedsDisplayInRect:(CGRect)r { [self setNeedsDisplay]; }                             \
    @end
RELAYS(CALayer)
RELAYS(CAOpenGLLayer)
RELAYS(CAMetalLayer)
RELAYS(CAShapeLayer)

/* A backing layer whose contents are a sublayer's, as Qt has it: what it is
 * asked to display, the sublayer is too. */
@interface Container : CALayer
@end
@implementation Container
- (void)setNeedsDisplay { [self setNeedsDisplayInRect:CGRectInfinite]; }
- (void)setNeedsDisplayInRect:(CGRect)r {
    [super setNeedsDisplayInRect:r];
    [self.sublayers.firstObject setNeedsDisplayInRect:r];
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
        Class classes[] = {[CALayerInRect class], [CALayerWhole class], [CAOpenGLLayerInRect class], [CAOpenGLLayerWhole class],
                           [CAMetalLayerInRect class], [CAMetalLayerWhole class], [CAShapeLayerInRect class], [CAShapeLayerWhole class]};
        for (size_t i = 0; i < sizeof classes / sizeof *classes; i++) {
            CALayer *l = [classes[i] layer];
            [l displayIfNeeded];
            CHECK(!l.needsDisplay);
            count();
            [l setNeedsDisplay];
            CHECK(l.needsDisplay && count() == 1);
            [l displayIfNeeded];
            CHECK(!l.needsDisplay);
            [l setNeedsDisplayInRect:CGRectMake(1, 2, 3, 4)];
            CHECK(l.needsDisplay && count() == 1);
            [l displayIfNeeded];
            CHECK(!l.needsDisplay);
        }

        [NSApplication sharedApplication];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 50, 50) styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered defer:NO];
        Contained *view = [[Contained alloc] initWithFrame:NSMakeRect(0, 0, 50, 50)];
        view.wantsLayer = YES;
        w.contentView = view;
        [w makeKeyAndOrderFront:nil];
        [w display];
        CHECK(view.shown > 0);
        for (int i = 0; i < 2; i++) { /* and again when asked again */
            int shown = view.shown;
            CHECK(!view.content.needsDisplay);
            if (i) [view.layer setNeedsDisplayInRect:CGRectMake(0, 0, 10, 10)];
            else [view.layer setNeedsDisplay];
            CHECK(view.layer.needsDisplay && view.content.needsDisplay);
            [w display];
            CHECK(view.shown > shown && !view.content.needsDisplay);
        }
        [w close];
    }
    puts("quartzcore display_requests ok");
    return 0;
}
