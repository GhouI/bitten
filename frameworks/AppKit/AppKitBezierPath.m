/* NSBezierPath over CGPath. */
#import <CoreText/CoreText.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>
#import "AppKitDrawingPrivate.h"

/* NSBezierPathElement: move, line, curve, close. Quadratic curves come out
 * as the cubic ones they equal. */
typedef void (^BNElementVisitor)(NSInteger index, NSInteger kind, const CGPoint *points, BOOL *stop);
static void visit_elements(CGPathRef path, BNElementVisitor visit) {
    __block NSInteger index = 0;
    __block CGPoint current = CGPointZero, start = CGPointZero;
    __block BOOL stop = NO;
    CGPathApplyWithBlock(path, ^(const CGPathElement *e) {
        if (stop) return;
        CGPoint q[3];
        switch (e->type) {
        case kCGPathElementMoveToPoint:
            visit(index++, 0, e->points, &stop);
            current = start = e->points[0];
            break;
        case kCGPathElementAddLineToPoint:
            visit(index++, 1, e->points, &stop);
            current = e->points[0];
            break;
        case kCGPathElementAddQuadCurveToPoint:
            q[0] = CGPointMake(current.x + 2 * (e->points[0].x - current.x) / 3, current.y + 2 * (e->points[0].y - current.y) / 3);
            q[1] = CGPointMake(e->points[1].x + 2 * (e->points[0].x - e->points[1].x) / 3,
                               e->points[1].y + 2 * (e->points[0].y - e->points[1].y) / 3);
            q[2] = e->points[1];
            visit(index++, 2, q, &stop);
            current = q[2];
            break;
        case kCGPathElementAddCurveToPoint:
            visit(index++, 2, e->points, &stop);
            current = e->points[2];
            break;
        case kCGPathElementCloseSubpath:
            visit(index++, 3, &start, &stop);
            current = start;
            break;
        }
    });
}
/* What a new path starts with. */
static CGFloat default_flatness = 0.6, default_width = 1, default_miter = 10;
static NSLineCapStyle default_cap = NSLineCapStyleButt;
static NSLineJoinStyle default_join = NSLineJoinStyleMiter;
static NSWindingRule default_winding = NSWindingRuleNonZero;

@implementation NSBezierPath {
    CGMutablePathRef _path;
    CGFloat _lineWidth;
    NSLineCapStyle _cap;
    NSLineJoinStyle _join;
    NSWindingRule _winding;
    CGFloat _miter, _dash[16], _dashPhase, _flatness;
    NSInteger _dashCount;
}
+ (NSBezierPath *)bezierPath { return [self new]; }
- (instancetype)init {
    if ((self = [super init])) {
        _path = CGPathCreateMutable();
        _lineWidth = default_width;
        _miter = default_miter;
        _flatness = default_flatness;
        _cap = default_cap;
        _join = default_join;
        _winding = default_winding;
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
+ (void)clipRect:(NSRect)r { [[self bezierPathWithRect:r] addClip]; }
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
- (NSWindingRule)windingRule { return _winding; }
- (void)setWindingRule:(NSWindingRule)rule { _winding = rule; }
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
- (void)setCGPath:(CGPathRef)path {
    CGMutablePathRef old = _path; /* it may be this path's own */
    _path = path ? CGPathCreateMutableCopy(path) : CGPathCreateMutable();
    CGPathRelease(old);
}
+ (NSBezierPath *)bezierPathWithCGPath:(CGPathRef)path {
    NSBezierPath *p = [self new];
    p.CGPath = path;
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
+ (CGFloat)defaultFlatness { return default_flatness; }
+ (void)setDefaultFlatness:(CGFloat)f { default_flatness = f; }
+ (CGFloat)defaultLineWidth { return default_width; }
+ (void)setDefaultLineWidth:(CGFloat)w { default_width = w; }
+ (CGFloat)defaultMiterLimit { return default_miter; }
+ (void)setDefaultMiterLimit:(CGFloat)m { default_miter = m; }
+ (NSLineCapStyle)defaultLineCapStyle { return default_cap; }
+ (void)setDefaultLineCapStyle:(NSLineCapStyle)c { default_cap = c; }
+ (NSLineJoinStyle)defaultLineJoinStyle { return default_join; }
+ (void)setDefaultLineJoinStyle:(NSLineJoinStyle)j { default_join = j; }
+ (NSWindingRule)defaultWindingRule { return default_winding; }
+ (void)setDefaultWindingRule:(NSWindingRule)w { default_winding = w; }
- (NSInteger)elementCount {
    __block NSInteger n = 0;
    visit_elements(self.CGPath, ^(NSInteger i, NSInteger kind, const CGPoint *p, BOOL *stop) { n++; });
    return n;
}
- (NSUInteger)elementAtIndex:(NSInteger)wanted associatedPoints:(NSPoint *)points {
    __block NSInteger found = -1;
    visit_elements(self.CGPath, ^(NSInteger i, NSInteger kind, const CGPoint *p, BOOL *stop) {
        if (i != wanted) return;
        found = kind;
        if (points) memcpy(points, p, (kind == 2 ? 3 : 1) * sizeof *points);
        *stop = YES;
    });
    if (found < 0) [NSException raise:NSRangeException format:@"-[NSBezierPath elementAtIndex:]: index %ld out of bounds", (long)wanted];
    return (NSUInteger)found;
}
- (NSUInteger)elementAtIndex:(NSInteger)index { return [self elementAtIndex:index associatedPoints:NULL]; }
- (NSPoint)currentPoint { return CGPathGetCurrentPoint(self.CGPath); }
- (NSRect)controlPointBounds { return CGPathGetBoundingBox(self.CGPath); }
- (NSBezierPath *)bezierPathByFlatteningPath {
    NSBezierPath *flat = [NSBezierPath bezierPath];
    __block NSPoint from = NSZeroPoint;
    visit_elements(self.CGPath, ^(NSInteger i, NSInteger kind, const CGPoint *p, BOOL *stop) {
        if (kind == 0) [flat moveToPoint:p[0]];
        else if (kind == 1) [flat lineToPoint:p[0]];
        else if (kind == 3) [flat closePath];
        else {
            CGFloat length = hypot(p[0].x - from.x, p[0].y - from.y) + hypot(p[1].x - p[0].x, p[1].y - p[0].y) +
                             hypot(p[2].x - p[1].x, p[2].y - p[1].y);
            int steps = (int)fmax(2, fmin(100, sqrt(length / fmax(default_flatness, 0.05)) * 2));
            for (int k = 1; k <= steps; k++) {
                CGFloat t = (CGFloat)k / steps, u = 1 - t;
                [flat lineToPoint:NSMakePoint(
                    u * u * u * from.x + 3 * u * u * t * p[0].x + 3 * u * t * t * p[1].x + t * t * t * p[2].x,
                    u * u * u * from.y + 3 * u * u * t * p[0].y + 3 * u * t * t * p[1].y + t * t * t * p[2].y)];
            }
        }
        from = kind == 2 ? p[2] : p[0];
    });
    flat.lineWidth = self.lineWidth;
    flat.windingRule = self.windingRule;
    return flat;
}
- (void)appendBezierPathWithCGGlyphs:(const CGGlyph *)glyphs count:(NSInteger)n inFont:(NSFont *)font {
    CGPoint at = self.isEmpty ? CGPointZero : self.currentPoint;
    for (NSInteger i = 0; i < n; i++) {
        CGAffineTransform t = CGAffineTransformMakeTranslation(at.x, at.y);
        CGPathRef outline = CTFontCreatePathForGlyph((__bridge CTFontRef)font, glyphs[i], &t);
        if (outline) [self appendBezierPath:[NSBezierPath bezierPathWithCGPath:outline]];
        CGPathRelease(outline);
        CGSize advance = CGSizeZero;
        CTFontGetAdvancesForGlyphs((__bridge CTFontRef)font, kCTFontOrientationHorizontal, &glyphs[i], &advance, 1);
        at.x += advance.width;
    }
}
/* NSGlyph is 32 bits wide, CGGlyph 16. */
- (void)appendBezierPathWithGlyphs:(const unsigned *)glyphs count:(NSInteger)n inFont:(NSFont *)font {
    CGGlyph *narrow = n > 0 ? malloc((size_t)n * sizeof *narrow) : NULL;
    if (!narrow) return;
    for (NSInteger i = 0; i < n; i++) narrow[i] = (CGGlyph)glyphs[i];
    [self appendBezierPathWithCGGlyphs:narrow count:n inFont:font];
    free(narrow);
}
/* Each subpath from its end to its start. */
- (NSBezierPath *)bezierPathByReversingPath {
    typedef struct { int curve; CGPoint from, c1, c2, to; } segment;
    NSBezierPath *reversed = [self copy];
    [reversed removeAllPoints];
    __block CGPoint at = CGPointZero, start = CGPointZero;
    __block BOOL closed = NO, begun = NO;
    NSMutableData *segments = [NSMutableData data];
    void (^finish)(void) = ^{
        const segment *s = segments.bytes;
        size_t n = segments.length / sizeof *s;
        if (begun) [reversed moveToPoint:at];
        while (n--) {
            if (s[n].curve) [reversed curveToPoint:s[n].from controlPoint1:s[n].c2 controlPoint2:s[n].c1];
            else [reversed lineToPoint:s[n].from];
        }
        if (closed) [reversed closePath];
        segments.length = 0;
        begun = closed = NO;
    };
    void (^add)(segment) = ^(segment s) {
        if (closed) finish();
        begun = YES;
        [segments appendBytes:&s length:sizeof s];
        at = s.to;
    };
    CGPathApplyWithBlock(self.CGPath, ^(const CGPathElement *e) {
        const CGPoint *p = e->points;
        switch (e->type) {
        case kCGPathElementMoveToPoint:
            finish();
            begun = YES;
            at = start = p[0];
            break;
        case kCGPathElementAddLineToPoint: add((segment){0, at, CGPointZero, CGPointZero, p[0]}); break;
        case kCGPathElementAddQuadCurveToPoint: {
            CGPoint a = {at.x + (p[0].x - at.x) * 2 / 3, at.y + (p[0].y - at.y) * 2 / 3};
            CGPoint b = {p[1].x + (p[0].x - p[1].x) * 2 / 3, p[1].y + (p[0].y - p[1].y) * 2 / 3};
            add((segment){1, at, a, b, p[1]});
            break;
        }
        case kCGPathElementAddCurveToPoint: add((segment){1, at, p[0], p[1], p[2]}); break;
        case kCGPathElementCloseSubpath:
            if (!CGPointEqualToPoint(at, start)) add((segment){0, at, CGPointZero, CGPointZero, start});
            closed = YES;
            break;
        }
    });
    finish();
    return reversed;
}
@end
