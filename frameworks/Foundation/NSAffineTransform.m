/* NSAffineTransform. */
#import "FoundationInternal.h"
#include <math.h>

@implementation NSAffineTransform {
    NSAffineTransformStruct _t;
}
+ (NSAffineTransform *)transform { return [self new]; }
- (instancetype)init {
    self = [super init];
    _t = (NSAffineTransformStruct){1, 0, 0, 1, 0, 0};
    return self;
}
- (instancetype)initWithTransform:(NSAffineTransform *)t {
    self = [super init];
    _t = t ? t.transformStruct : (NSAffineTransformStruct){1, 0, 0, 1, 0, 0};
    return self;
}
- (NSAffineTransformStruct)transformStruct { return _t; }
- (void)setTransformStruct:(NSAffineTransformStruct)t { _t = t; }
- (void)prependTransform:(NSAffineTransform *)o {
    NSAffineTransformStruct a = o.transformStruct, b = _t;
    _t = (NSAffineTransformStruct){a.m11 * b.m11 + a.m12 * b.m21, a.m11 * b.m12 + a.m12 * b.m22,
                                   a.m21 * b.m11 + a.m22 * b.m21, a.m21 * b.m12 + a.m22 * b.m22,
                                   a.tX * b.m11 + a.tY * b.m21 + b.tX, a.tX * b.m12 + a.tY * b.m22 + b.tY};
}
- (void)appendTransform:(NSAffineTransform *)o {
    NSAffineTransformStruct a = _t, b = o.transformStruct;
    _t = (NSAffineTransformStruct){a.m11 * b.m11 + a.m12 * b.m21, a.m11 * b.m12 + a.m12 * b.m22,
                                   a.m21 * b.m11 + a.m22 * b.m21, a.m21 * b.m12 + a.m22 * b.m22,
                                   a.tX * b.m11 + a.tY * b.m21 + b.tX, a.tX * b.m12 + a.tY * b.m22 + b.tY};
}
- (void)translateXBy:(CGFloat)x yBy:(CGFloat)y {
    NSAffineTransform *t = [NSAffineTransform new];
    t.transformStruct = (NSAffineTransformStruct){1, 0, 0, 1, x, y};
    [self prependTransform:t];
}
- (void)scaleBy:(CGFloat)s { [self scaleXBy:s yBy:s]; }
- (void)scaleXBy:(CGFloat)x yBy:(CGFloat)y {
    NSAffineTransform *t = [NSAffineTransform new];
    t.transformStruct = (NSAffineTransformStruct){x, 0, 0, y, 0, 0};
    [self prependTransform:t];
}
- (void)rotateByRadians:(CGFloat)a {
    NSAffineTransform *t = [NSAffineTransform new];
    t.transformStruct = (NSAffineTransformStruct){cos(a), sin(a), -sin(a), cos(a), 0, 0};
    [self prependTransform:t];
}
- (void)rotateByDegrees:(CGFloat)a { [self rotateByRadians:a * M_PI / 180]; }
- (void)invert {
    NSAffineTransformStruct t = _t;
    CGFloat det = t.m11 * t.m22 - t.m12 * t.m21;
    if (det == 0) return;
    _t = (NSAffineTransformStruct){t.m22 / det, -t.m12 / det, -t.m21 / det, t.m11 / det,
                                   (t.m21 * t.tY - t.m22 * t.tX) / det, (t.m12 * t.tX - t.m11 * t.tY) / det};
}
- (NSPoint)transformPoint:(NSPoint)p {
    return NSMakePoint(_t.m11 * p.x + _t.m21 * p.y + _t.tX, _t.m12 * p.x + _t.m22 * p.y + _t.tY);
}
- (NSSize)transformSize:(NSSize)s {
    return NSMakeSize(_t.m11 * s.width + _t.m21 * s.height, _t.m12 * s.width + _t.m22 * s.height);
}
- (id)copyWithZone:(NSZone *)zone { return [[NSAffineTransform alloc] initWithTransform:self]; }
@end
