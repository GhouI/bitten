/* CAGradientLayer: colours along a line or around a point. */
#import <QuartzCore/QuartzCore.h>
#include <math.h>
#include <stdlib.h>

@implementation CAGradientLayer
@synthesize colors = _colors, locations = _locations, startPoint = _startPoint, endPoint = _endPoint, type = _type;
- (instancetype)init {
    if ((self = [super init])) {
        _startPoint = CGPointMake(0.5, 0);
        _endPoint = CGPointMake(0.5, 1);
        _type = kCAGradientLayerAxial;
    }
    return self;
}
- (void)drawInContext:(CGContextRef)ctx {
    [super drawInContext:ctx];
    if (_colors.count == 0) return;
    size_t n = _colors.count;
    BOOL haveLocs = _locations.count >= n;
    CGFloat stack_locs[64];
    CGFloat *locs = NULL;
    if (haveLocs) {
        locs = n <= 64 ? stack_locs : malloc(n * sizeof *locs);
        if (!locs) haveLocs = NO;
        else for (size_t i = 0; i < n; i++) locs[i] = _locations[i].doubleValue;
    }
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGGradientRef g = CGGradientCreateWithColors(space, (__bridge CFArrayRef)_colors, haveLocs ? locs : NULL);
    if (locs && locs != stack_locs) free(locs);
    CGColorSpaceRelease(space);
    if (!g) return;
    CGRect b = self.bounds;
    CGPoint s = CGPointMake(b.origin.x + _startPoint.x * b.size.width, b.origin.y + _startPoint.y * b.size.height);
    CGPoint e = CGPointMake(b.origin.x + _endPoint.x * b.size.width, b.origin.y + _endPoint.y * b.size.height);
    CGContextSaveGState(ctx);
    CGContextClipToRect(ctx, b);
    if ([_type isEqualToString:kCAGradientLayerRadial])
        CGContextDrawRadialGradient(ctx, g, s, 0, s, hypot(e.x - s.x, e.y - s.y), kCGGradientDrawsAfterEndLocation);
    else
        CGContextDrawLinearGradient(ctx, g, s, e, kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
    CGContextRestoreGState(ctx);
    CGGradientRelease(g);
}
@end
