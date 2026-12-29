/* CAShapeLayer: a stroked and filled path. */
#import "CALayerInternal.h"
#include <math.h>

@implementation CAShapeLayer {
    CGPathRef _path;
    CGColorRef _fillColor, _strokeColor;
}
@synthesize fillRule = _fillRule, strokeStart = _strokeStart, strokeEnd = _strokeEnd, lineWidth = _lineWidth,
            miterLimit = _miterLimit, lineDashPhase = _lineDashPhase, lineCap = _lineCap, lineJoin = _lineJoin,
            lineDashPattern = _lineDashPattern;
- (instancetype)init {
    if ((self = [super init])) {
        _fillColor = CGColorCreateGenericGray(0, 1);
        _fillRule = kCAFillRuleNonZero;
        _strokeEnd = 1;
        _lineWidth = 1;
        _miterLimit = 10;
        _lineCap = kCALineCapButt;
        _lineJoin = kCALineJoinMiter;
    }
    return self;
}
- (void)dealloc {
    ca_set_retained((CFTypeRef *)&_path, NULL);
    ca_set_retained((CFTypeRef *)&_fillColor, NULL);
    ca_set_retained((CFTypeRef *)&_strokeColor, NULL);
}
- (CGPathRef)path { return _path; }
- (void)setPath:(CGPathRef)p {
    CGPathRef copy = p ? CGPathCreateCopy(p) : NULL;
    ca_set_retained((CFTypeRef *)&_path, copy);
    if (copy) CFRelease(copy);
    [self setNeedsDisplay];
}
- (CGColorRef)fillColor { return _fillColor; }
- (void)setFillColor:(CGColorRef)c {
    ca_set_retained((CFTypeRef *)&_fillColor, c);
    [self setNeedsDisplay];
}
- (CGColorRef)strokeColor { return _strokeColor; }
- (void)setStrokeColor:(CGColorRef)c {
    ca_set_retained((CFTypeRef *)&_strokeColor, c);
    [self setNeedsDisplay];
}
- (CGRect)_bn_drawnRect {
    if (!_path) return self.bounds;
    CGFloat stroke = _strokeColor ? _lineWidth * fmax(1, _miterLimit) / 2 : 0;
    return CGRectUnion(self.bounds, CGRectInset(CGPathGetBoundingBox(_path), -stroke, -stroke));
}
- (void)drawInContext:(CGContextRef)ctx {
    [super drawInContext:ctx];
    if (!_path) return;
    if (_fillColor) {
        CGContextSetFillColorWithColor(ctx, _fillColor);
        CGContextAddPath(ctx, _path);
        if ([_fillRule isEqualToString:kCAFillRuleEvenOdd]) CGContextEOFillPath(ctx);
        else CGContextFillPath(ctx);
    }
    if (_strokeColor && _lineWidth > 0) {
        CGContextSetStrokeColorWithColor(ctx, _strokeColor);
        CGContextSetLineWidth(ctx, _lineWidth);
        CGContextSetMiterLimit(ctx, _miterLimit);
        CGContextSetLineCap(ctx, [_lineCap isEqualToString:kCALineCapRound] ? kCGLineCapRound :
                                 [_lineCap isEqualToString:kCALineCapSquare] ? kCGLineCapSquare : kCGLineCapButt);
        CGContextSetLineJoin(ctx, [_lineJoin isEqualToString:kCALineJoinRound] ? kCGLineJoinRound :
                                  [_lineJoin isEqualToString:kCALineJoinBevel] ? kCGLineJoinBevel : kCGLineJoinMiter);
        if (_lineDashPattern.count) {
            CGFloat dashes[16];
            size_t n = 0;
            for (NSNumber *d in _lineDashPattern) if (n < 16) dashes[n++] = d.doubleValue;
            CGContextSetLineDash(ctx, _lineDashPhase, dashes, n);
        }
        CGContextAddPath(ctx, _path);
        CGContextStrokePath(ctx);
    }
}
@end
