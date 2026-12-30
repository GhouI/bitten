/* NSView's geometry: converting between coordinate systems, layers and the
 * backing store, alignment rects, and what of a view is visible. */
#import <AppKit/AppKit.h>
#include <math.h>
#import "AppKitInternal.h"

@implementation NSView (BittenViewGeometry)
- (NSRect)visibleRect {
    NSRect r = self.bounds;
    for (NSView *v = self; v.superview; v = v.superview) {
        NSRect inSuper = [v convertRect:r toView:v.superview];
        inSuper = NSIntersectionRect(inSuper, v.superview.bounds);
        r = [v convertRect:inSuper fromView:v.superview];
        if (NSIsEmptyRect(r)) return NSZeroRect;
    }
    return r;
}
- (NSRect)convertRect:(NSRect)r fromView:(NSView *)view {
    NSPoint a = [self convertPoint:r.origin fromView:view];
    NSPoint b = [self convertPoint:NSMakePoint(NSMaxX(r), NSMaxY(r)) fromView:view];
    return NSMakeRect(MIN(a.x, b.x), MIN(a.y, b.y), fabs(b.x - a.x), fabs(b.y - a.y));
}
- (NSRect)convertRect:(NSRect)r toView:(NSView *)view {
    NSPoint a = [self convertPoint:r.origin toView:view];
    NSPoint b = [self convertPoint:NSMakePoint(NSMaxX(r), NSMaxY(r)) toView:view];
    return NSMakeRect(MIN(a.x, b.x), MIN(a.y, b.y), fabs(b.x - a.x), fabs(b.y - a.y));
}
- (CGFloat)_bn_scale { return self.window ? self.window.backingScaleFactor : 1; }
/* The backing store's y runs up, so a flipped view's is negative there. */
- (CGFloat)_bn_scaleY { return self.isFlipped ? -self._bn_scale : self._bn_scale; }
- (NSPoint)convertPointToBacking:(NSPoint)p { return NSMakePoint(p.x * self._bn_scale, p.y * self._bn_scaleY); }
- (NSPoint)convertPointFromBacking:(NSPoint)p { return NSMakePoint(p.x / self._bn_scale, p.y / self._bn_scaleY); }
- (NSSize)convertSizeToBacking:(NSSize)z { CGFloat s = self._bn_scale; return NSMakeSize(z.width * s, z.height * s); }
- (NSSize)convertSizeFromBacking:(NSSize)z { CGFloat s = self._bn_scale; return NSMakeSize(z.width / s, z.height / s); }
- (NSRect)convertRectToBacking:(NSRect)r {
    NSSize size = [self convertSizeToBacking:r.size];
    CGFloat y = r.origin.y * self._bn_scaleY;
    return NSMakeRect(r.origin.x * self._bn_scale, self.isFlipped ? y - size.height : y, size.width, size.height);
}
- (NSRect)convertRectFromBacking:(NSRect)r {
    NSSize size = [self convertSizeFromBacking:r.size];
    CGFloat y = r.origin.y / self._bn_scaleY;
    return NSMakeRect(r.origin.x / self._bn_scale, self.isFlipped ? y - size.height : y, size.width, size.height);
}
- (NSRect)backingAlignedRect:(NSRect)r options:(NSAlignmentOptions)options {
    NSRect b = [self convertRectToBacking:r];
    CGFloat x0 = round(NSMinX(b)), y0 = round(NSMinY(b)), x1 = round(NSMaxX(b)), y1 = round(NSMaxY(b));
    return [self convertRectFromBacking:NSMakeRect(x0, y0, x1 - x0, y1 - y0)];
}

/* Coordinate systems move; they do not turn. */
- (void)setFrameRotation:(CGFloat)angle {}
- (CGFloat)frameRotation { return 0; }
- (CGFloat)frameCenterRotation { return 0; }
- (void)setFrameCenterRotation:(CGFloat)angle {}
- (void)setBoundsRotation:(CGFloat)angle {}
- (CGFloat)boundsRotation { return 0; }
- (void)rotateByAngle:(CGFloat)angle {}
- (BOOL)isRotatedFromBase { return NO; }
- (BOOL)isRotatedOrScaledFromBase { return NO; }
- (void)translateOriginToPoint:(NSPoint)p {
    NSPoint o = self.bounds.origin;
    [self setBoundsOrigin:NSMakePoint(o.x - p.x, o.y - p.y)];
}
- (void)scaleUnitSquareToSize:(NSSize)unit {
    NSSize s = self.bounds.size;
    if (unit.width > 0 && unit.height > 0) [self setBoundsSize:NSMakeSize(s.width / unit.width, s.height / unit.height)];
}
- (NSSize)convertSize:(NSSize)s fromView:(NSView *)view { return s; }
- (NSSize)convertSize:(NSSize)s toView:(NSView *)view { return s; }
- (NSRect)centerScanRect:(NSRect)r { return bn_pixel_aligned(r, self.window ? self.window.backingScaleFactor : 1); }
- (NSRect)convertRectToLayer:(NSRect)r { return r; }
- (NSRect)convertRectFromLayer:(NSRect)r { return r; }
- (NSSize)convertSizeToLayer:(NSSize)s { return s; }
- (NSSize)convertSizeFromLayer:(NSSize)s { return s; }
- (NSPoint)convertPointToBase:(NSPoint)p { return [self convertPoint:p toView:nil]; }
- (NSPoint)convertPointFromBase:(NSPoint)p { return [self convertPoint:p fromView:nil]; }
- (NSSize)convertSizeToBase:(NSSize)s { return s; }
- (NSSize)convertSizeFromBase:(NSSize)s { return s; }
- (NSRect)convertRectToBase:(NSRect)r { return [self convertRect:r toView:nil]; }
- (NSRect)convertRectFromBase:(NSRect)r { return [self convertRect:r fromView:nil]; }

- (NSEdgeInsets)alignmentRectInsets { return NSEdgeInsetsMake(0, 0, 0, 0); }
- (NSRect)alignmentRectForFrame:(NSRect)frame {
    NSEdgeInsets i = self.alignmentRectInsets;
    return NSMakeRect(frame.origin.x + i.left, frame.origin.y + (self.superview.isFlipped ? i.top : i.bottom), frame.size.width - i.left - i.right,
                      frame.size.height - i.top - i.bottom);
}
- (NSRect)frameForAlignmentRect:(NSRect)rect {
    NSEdgeInsets i = self.alignmentRectInsets;
    return NSMakeRect(rect.origin.x - i.left, rect.origin.y - (self.superview.isFlipped ? i.top : i.bottom), rect.size.width + i.left + i.right,
                      rect.size.height + i.top + i.bottom);
}
- (NSPoint)convertPointToLayer:(NSPoint)p { return p; }
- (NSPoint)convertPointFromLayer:(NSPoint)p { return p; }
@end
