/* NSBezierPath over CGPath. */
#include <math.h>
#import "AppKitDrawingPrivate.h"

@implementation NSBezierPath {
    CGMutablePathRef _path;
    CGFloat _lineWidth;
    NSLineCapStyle _cap;
    NSLineJoinStyle _join;
    NSUInteger _winding; /* NSWindingRule: 0 non-zero, 1 even-odd */
    CGFloat _miter, _dash[16], _dashPhase, _flatness;
    NSInteger _dashCount;
}
+ (NSBezierPath *)bezierPath { return [self new]; }
- (instancetype)init {
    if ((self = [super init])) {
        _path = CGPathCreateMutable();
        _lineWidth = 1;
        _miter = 10;
        _flatness = 0.6;
    }
    return self;
}
- (void)dealloc { CGPathRelease(_path); }
- (id)copyWithZone:(NSZone *)zone {
    NSBezierPath *p = [NSBezierPath new];
    CGPathRelease(p->_path);
    p->_path = CGPathCreateMutableCopy(_path);
    p->_lineWidth = _lineWidth;
    p->_cap = _cap;
    p->_join = _join;
    p->_winding = _winding;
    p->_miter = _miter;
    p->_flatness = _flatness;
    [p setLineDash:_dash count:_dashCount phase:_dashPhase];
    return p;
}
+ (NSBezierPath *)bezierPathWithRect:(NSRect)r {
    NSBezierPath *p = [self new];
    [p appendBezierPathWithRect:r];
    return p;
}
+ (NSBezierPath *)bezierPathWithOvalInRect:(NSRect)r {
    NSBezierPath *p = [self new];
    [p appendBezierPathWithOvalInRect:r];
    return p;
}
+ (NSBezierPath *)bezierPathWithRoundedRect:(NSRect)r xRadius:(CGFloat)xr yRadius:(CGFloat)yr {
    NSBezierPath *p = [self new];
    [p appendBezierPathWithRoundedRect:r xRadius:xr yRadius:yr];
    return p;
}
+ (void)fillRect:(NSRect)r { NSRectFill(r); }
+ (void)strokeRect:(NSRect)r { [[self bezierPathWithRect:r] stroke]; }
+ (void)strokeLineFromPoint:(NSPoint)a toPoint:(NSPoint)b {
    NSBezierPath *p = [self new];
    [p moveToPoint:a];
    [p lineToPoint:b];
    [p stroke];
}
- (void)moveToPoint:(NSPoint)p { CGPathMoveToPoint(_path, NULL, p.x, p.y); }
- (void)lineToPoint:(NSPoint)p { CGPathAddLineToPoint(_path, NULL, p.x, p.y); }
- (void)curveToPoint:(NSPoint)e controlPoint1:(NSPoint)c1 controlPoint2:(NSPoint)c2 {
    CGPathAddCurveToPoint(_path, NULL, c1.x, c1.y, c2.x, c2.y, e.x, e.y);
}
- (void)closePath { CGPathCloseSubpath(_path); }
- (void)removeAllPoints {
    CGPathRelease(_path);
    _path = CGPathCreateMutable();
}
- (void)transformUsingAffineTransform:(NSAffineTransform *)t {
    NSAffineTransformStruct s = t.transformStruct;
    CGAffineTransform m = {s.m11, s.m12, s.m21, s.m22, s.tX, s.tY};
    CGMutablePathRef p = CGPathCreateMutableCopyByTransformingPath(_path, &m);
    CGPathRelease(_path);
    _path = p;
}
- (void)appendBezierPath:(NSBezierPath *)other { CGPathAddPath(_path, NULL, other->_path); }
- (void)appendBezierPathWithRect:(NSRect)r { CGPathAddRect(_path, NULL, r); }
- (void)appendBezierPathWithOvalInRect:(NSRect)r { CGPathAddEllipseInRect(_path, NULL, r); }
- (void)appendBezierPathWithRoundedRect:(NSRect)r xRadius:(CGFloat)xr yRadius:(CGFloat)yr {
    xr = fmin(xr, r.size.width / 2);
    yr = fmin(yr, r.size.height / 2);
    if (xr <= 0 || yr <= 0) {
        CGPathAddRect(_path, NULL, r);
        return;
    }
    CGPathAddRoundedRect(_path, NULL, r, xr, yr);
}
- (void)appendBezierPathWithArcWithCenter:(NSPoint)c radius:(CGFloat)radius startAngle:(CGFloat)a0
                                 endAngle:(CGFloat)a1 clockwise:(BOOL)cw {
    CGPathAddArc(_path, NULL, c.x, c.y, radius, a0 * M_PI / 180, a1 * M_PI / 180, cw);
}
- (void)appendBezierPathWithArcWithCenter:(NSPoint)c radius:(CGFloat)radius startAngle:(CGFloat)a0 endAngle:(CGFloat)a1 {
    [self appendBezierPathWithArcWithCenter:c radius:radius startAngle:a0 endAngle:a1 clockwise:NO];
}
- (void)appendBezierPathWithPoints:(NSPoint *)points count:(NSInteger)count {
    if (count <= 0) return;
    if (CGPathIsEmpty(_path)) CGPathMoveToPoint(_path, NULL, points->x, points->y);
    else CGPathAddLineToPoint(_path, NULL, points->x, points->y);
    for (NSInteger i = 1; i < count; i++) CGPathAddLineToPoint(_path, NULL, points[i].x, points[i].y);
}
/* A circular arc tangent to the lines from the current point to p1 and from
 * p1 to p2 (CGPathAddArcToPoint). */
- (void)appendBezierPathWithArcFromPoint:(NSPoint)p1 toPoint:(NSPoint)p2 radius:(CGFloat)radius {
    CGPathAddArcToPoint(_path, NULL, p1.x, p1.y, p2.x, p2.y, radius);
}
- (NSUInteger)windingRule { return _winding; }
- (void)setWindingRule:(NSUInteger)rule { _winding = rule; }
- (void)_bn_apply:(CGContextRef)c {
    CGContextBeginPath(c);
    CGContextAddPath(c, _path);
}
- (void)fill {
    CGContextRef c = current_cg();
    if (!c) return;
    [self _bn_apply:c];
    if (_winding == 1) CGContextEOFillPath(c);
    else CGContextFillPath(c);
}
- (void)stroke {
    CGContextRef c = current_cg();
    if (!c) return;
    CGContextSaveGState(c);
    CGContextSetLineWidth(c, _lineWidth);
    CGContextSetLineCap(c, (CGLineCap)_cap);
    CGContextSetLineJoin(c, (CGLineJoin)_join);
    CGContextSetMiterLimit(c, _miter);
    if (_dashCount) CGContextSetLineDash(c, _dashPhase, _dash, (size_t)_dashCount);
    [self _bn_apply:c];
    CGContextStrokePath(c);
    CGContextRestoreGState(c);
}
- (void)addClip {
    CGContextRef c = current_cg();
    if (!c) return;
    [self _bn_apply:c];
    if (_winding == 1) CGContextEOClip(c);
    else CGContextClip(c);
}
- (void)setClip { [self addClip]; }
- (CGFloat)miterLimit { return _miter; }
- (void)setMiterLimit:(CGFloat)m { _miter = m; }
- (CGFloat)flatness { return _flatness; }
- (void)setFlatness:(CGFloat)f { _flatness = f; }
- (void)setLineDash:(const CGFloat *)pattern count:(NSInteger)n phase:(CGFloat)phase {
    _dashCount = pattern ? MAX(0, MIN(n, 16)) : 0;
    for (NSInteger i = 0; i < _dashCount; i++) _dash[i] = pattern[i];
    _dashPhase = phase;
}
- (void)getLineDash:(CGFloat *)pattern count:(NSInteger *)n phase:(CGFloat *)phase {
    for (NSInteger i = 0; pattern && i < _dashCount; i++) pattern[i] = _dash[i];
    if (n) *n = _dashCount;
    if (phase) *phase = _dashPhase;
}
- (void)_bn_setCGPath:(CGPathRef)path {
    CGPathRelease(_path);
    _path = CGPathCreateMutableCopy(path);
}
+ (NSBezierPath *)_bn_bezierPathWithCGPath:(CGPathRef)path {
    NSBezierPath *p = [self new];
    [p _bn_setCGPath:path];
    return p;
}
- (CGFloat)lineWidth { return _lineWidth; }
- (void)setLineWidth:(CGFloat)w { _lineWidth = w; }
- (NSLineCapStyle)lineCapStyle { return _cap; }
- (void)setLineCapStyle:(NSLineCapStyle)c { _cap = c; }
- (NSLineJoinStyle)lineJoinStyle { return _join; }
- (void)setLineJoinStyle:(NSLineJoinStyle)j { _join = j; }
- (BOOL)isEmpty { return CGPathIsEmpty(_path); }
- (BOOL)containsPoint:(NSPoint)p { return CGPathContainsPoint(_path, NULL, p, _winding == 1); }   /* 1: NSWindingRuleEvenOdd */
- (NSRect)bounds { return CGPathGetBoundingBox(_path); }
- (CGPathRef)CGPath { return _path; }
@end
