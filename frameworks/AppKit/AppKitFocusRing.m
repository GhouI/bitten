/* Focus rings: around the shape that the view with the keyboard, or its
 * cell, says is its mask, or around what is drawn after NSSetFocusRingStyle. */
#import <objc/runtime.h>
#import "AppKitAssociated.h"
#import "AppKitDrawingPrivate.h"
#import "AppKitInternal.h"

#define RING_WIDTH 3.0
#define RING_REACH 5.0 /* what repainting one takes around its shape */

@interface NSSliderCell (BittenKnob)
- (NSRect)knobRectFlipped:(BOOL)flipped;
@end

void bitten_cg_set_focus_ring(CGContextRef c, int where, CGFloat width, CGColorRef color);

void NSSetFocusRingStyle(NSFocusRingPlacement placement) {
    CGContextRef c = current_cg();
    if (c) bitten_cg_set_focus_ring(c, (int)placement + 1, RING_WIDTH, NSColor.keyboardFocusIndicatorColor.CGColor);
}

@implementation NSView (BittenFocusRingMask)
+ (NSFocusRingType)defaultFocusRingType { return NSFocusRingTypeExterior; }
- (NSFocusRingType)focusRingType { return [assoc(self, @selector(focusRingType)) unsignedIntegerValue]; }
- (void)setFocusRingType:(NSFocusRingType)t {
    set_assoc(self, @selector(focusRingType), @(t));
    [self noteFocusRingMaskChanged];
}
- (NSRect)focusRingMaskBounds { return NSZeroRect; }
- (void)drawFocusRingMask { NSRectFill(self.bounds); }
- (void)noteFocusRingMaskChanged {
    if (self.window._bn_ringView == self) [self setKeyboardFocusRingNeedsDisplayInRect:self.bounds];
}
- (void)setKeyboardFocusRingNeedsDisplayInRect:(NSRect)r {
    if (!NSIsEmptyRect(r)) [self setNeedsDisplayInRect:NSInsetRect(r, -RING_REACH, -RING_REACH)];
}
- (void)_bn_drawFocusRing:(CGContextRef)c flipped:(BOOL)flipped {
    NSWindow *w = self.window;
    if (!w.isKeyWindow || w._bn_ringView != self) return;
    NSRect mask = self.focusRingMaskBounds;
    if (NSIsEmptyRect(mask)) return;
    NSGraphicsContext *previous = [NSGraphicsContext currentContext];
    NSAppearance *before = [NSAppearance _bn_swapDrawingAppearance:self.effectiveAppearance];
    size_t depth = bitten_cg_gstate_depth(c);
    CGContextSaveGState(c);
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:c flipped:flipped]];
    NSSetFocusRingStyle(NSFocusRingOnly);
    CGContextBeginTransparencyLayerWithRect(c, mask, NULL);
    [[NSColor blackColor] set];
    [self drawFocusRingMask];
    bitten_cg_restore_to_depth(c, depth + 2);
    CGContextEndTransparencyLayer(c);
    bitten_cg_restore_to_depth(c, depth);
    [NSGraphicsContext setCurrentContext:previous];
    [NSAppearance _bn_swapDrawingAppearance:before];
}
@end

@implementation NSWindow (BittenFocusRing)
/* A field's editor has the keyboard for the field. */
- (NSView *)_bn_ringView {
    id first = self.firstResponder;
    if ([first isKindOfClass:[NSTextView class]] && [first isFieldEditor]) first = [first delegate];
    return [first isKindOfClass:[NSView class]] && [first focusRingType] != NSFocusRingTypeNone ? first : nil;
}
- (void)_bn_ringChanged {
    NSView *before = assoc(self, @selector(_bn_ringView)), *now = self.isKeyWindow ? self._bn_ringView : nil;
    if (before == now) return;
    objc_setAssociatedObject(self, @selector(_bn_ringView), now, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (before.window == self) [before setKeyboardFocusRingNeedsDisplayInRect:before.focusRingMaskBounds];
    [now setKeyboardFocusRingNeedsDisplayInRect:now.focusRingMaskBounds];
}
@end

/* ---- controls and their cells ---- */

@implementation NSControl (BittenFocusRing)
- (NSFocusRingType)focusRingType {
    NSNumber *own = assoc(self, @selector(focusRingType));
    return own ? own.unsignedIntegerValue : [(NSCell *)self.cell focusRingType];
}
- (void)setFocusRingType:(NSFocusRingType)t {
    [super setFocusRingType:t];
    [(NSCell *)self.cell setFocusRingType:t];
}
- (NSRect)focusRingMaskBounds { return [(NSCell *)self.cell focusRingMaskBoundsForFrame:self.bounds inView:self]; }
- (void)drawFocusRingMask { [(NSCell *)self.cell drawFocusRingMaskWithFrame:self.bounds inView:self]; }
@end

@implementation NSCell (BittenFocusRing)
+ (NSFocusRingType)defaultFocusRingType { return NSFocusRingTypeExterior; }
- (NSRect)focusRingMaskBoundsForFrame:(NSRect)frame inView:(NSView *)view { return NSZeroRect; }
- (void)drawFocusRingMaskWithFrame:(NSRect)frame inView:(NSView *)view {}
@end

static void fill_rounded(NSRect r, CGFloat radius) {
    radius = MIN(radius, MIN(r.size.width, r.size.height) / 2);
    [[NSBezierPath bezierPathWithRoundedRect:r xRadius:radius yRadius:radius] fill];
}

@implementation NSTextFieldCell (BittenFocusRing)
- (NSRect)focusRingMaskBoundsForFrame:(NSRect)frame inView:(NSView *)view { return frame; }
- (void)drawFocusRingMaskWithFrame:(NSRect)frame inView:(NSView *)view {
    BOOL round = self.isBezeled && self.bezelStyle == NSTextFieldRoundedBezel;
    if (round || [self isKindOfClass:[NSSearchFieldCell class]]) fill_rounded(frame, 6);
    else NSRectFill(frame);
}
@end

@implementation NSImageCell (BittenFocusRing)
- (NSRect)focusRingMaskBoundsForFrame:(NSRect)frame inView:(NSView *)view { return self.image ? [self imageRectForBounds:frame] : NSZeroRect; }
- (void)drawFocusRingMaskWithFrame:(NSRect)frame inView:(NSView *)view { [self.image drawInRect:[self imageRectForBounds:frame]]; }
@end

@implementation NSSliderCell (BittenFocusRing)
- (NSRect)focusRingMaskBoundsForFrame:(NSRect)frame inView:(NSView *)view { return [self knobRectFlipped:view.isFlipped]; }
- (void)drawFocusRingMaskWithFrame:(NSRect)frame inView:(NSView *)view {
    [[NSBezierPath bezierPathWithOvalInRect:[self knobRectFlipped:view.isFlipped]] fill];
}
@end

@implementation NSSegmentedCell (BittenFocusRing)
- (NSRect)focusRingMaskBoundsForFrame:(NSRect)frame inView:(NSView *)view { return frame; }
- (void)drawFocusRingMaskWithFrame:(NSRect)frame inView:(NSView *)view { fill_rounded(frame, 6); }
@end

@implementation NSStepperCell (BittenFocusRing)
- (NSRect)focusRingMaskBoundsForFrame:(NSRect)frame inView:(NSView *)view { return frame; }
- (void)drawFocusRingMaskWithFrame:(NSRect)frame inView:(NSView *)view { fill_rounded(frame, 5); }
@end
