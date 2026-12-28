/* CATransform3D, and NSValue holding one. */
#import <QuartzCore/QuartzCore.h>
#include <math.h>
#include <string.h>
#include <sys/param.h>

const CATransform3D CATransform3DIdentity = {1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1};

bool CATransform3DIsIdentity(CATransform3D t) { return CATransform3DEqualToTransform(t, CATransform3DIdentity); }
bool CATransform3DEqualToTransform(CATransform3D a, CATransform3D b) { return memcmp(&a, &b, sizeof a) == 0; }

CATransform3D CATransform3DMakeTranslation(CGFloat tx, CGFloat ty, CGFloat tz) {
    CATransform3D t = CATransform3DIdentity;
    t.m41 = tx; t.m42 = ty; t.m43 = tz;
    return t;
}
CATransform3D CATransform3DMakeScale(CGFloat sx, CGFloat sy, CGFloat sz) {
    CATransform3D t = CATransform3DIdentity;
    t.m11 = sx; t.m22 = sy; t.m33 = sz;
    return t;
}
CATransform3D CATransform3DMakeRotation(CGFloat angle, CGFloat x, CGFloat y, CGFloat z) {
    CGFloat len = sqrt(x * x + y * y + z * z);
    if (len == 0) return CATransform3DIdentity;
    x /= len; y /= len; z /= len;
    CGFloat c = cos(angle), s = sin(angle), k = 1 - c;
    CATransform3D t = CATransform3DIdentity;
    t.m11 = c + x * x * k;     t.m12 = x * y * k + z * s; t.m13 = x * z * k - y * s;
    t.m21 = x * y * k - z * s; t.m22 = c + y * y * k;     t.m23 = y * z * k + x * s;
    t.m31 = x * z * k + y * s; t.m32 = y * z * k - x * s; t.m33 = c + z * z * k;
    return t;
}
/* a then b (row vectors, as Core Animation multiplies). */
CATransform3D CATransform3DConcat(CATransform3D a, CATransform3D b) {
    const CGFloat *p = &a.m11, *q = &b.m11;
    CATransform3D r;
    CGFloat *o = &r.m11;
    for (int i = 0; i < 4; i++)
        for (int j = 0; j < 4; j++) {
            CGFloat v = 0;
            for (int k = 0; k < 4; k++) v += p[i * 4 + k] * q[k * 4 + j];
            o[i * 4 + j] = v;
        }
    return r;
}
CATransform3D CATransform3DTranslate(CATransform3D t, CGFloat tx, CGFloat ty, CGFloat tz) {
    return CATransform3DConcat(CATransform3DMakeTranslation(tx, ty, tz), t);
}
CATransform3D CATransform3DScale(CATransform3D t, CGFloat sx, CGFloat sy, CGFloat sz) {
    return CATransform3DConcat(CATransform3DMakeScale(sx, sy, sz), t);
}
CATransform3D CATransform3DRotate(CATransform3D t, CGFloat angle, CGFloat x, CGFloat y, CGFloat z) {
    return CATransform3DConcat(CATransform3DMakeRotation(angle, x, y, z), t);
}
/* Gauss-Jordan; a singular matrix comes back unchanged, as Apple's does. */
CATransform3D CATransform3DInvert(CATransform3D t) {
    CGFloat a[4][8];
    const CGFloat *m = &t.m11;
    for (int i = 0; i < 4; i++)
        for (int j = 0; j < 8; j++) a[i][j] = j < 4 ? m[i * 4 + j] : (j - 4 == i);
    for (int c = 0; c < 4; c++) {
        int p = c;
        for (int r = c + 1; r < 4; r++) if (fabs(a[r][c]) > fabs(a[p][c])) p = r;
        if (fabs(a[p][c]) < 1e-12) return t;
        for (int j = 0; j < 8; j++) { CGFloat x = a[c][j]; a[c][j] = a[p][j]; a[p][j] = x; }
        CGFloat d = a[c][c];
        for (int j = 0; j < 8; j++) a[c][j] /= d;
        for (int r = 0; r < 4; r++) {
            if (r == c) continue;
            CGFloat f = a[r][c];
            for (int j = 0; j < 8; j++) a[r][j] -= f * a[c][j];
        }
    }
    CATransform3D r;
    CGFloat *o = &r.m11;
    for (int i = 0; i < 4; i++) for (int j = 0; j < 4; j++) o[i * 4 + j] = a[i][j + 4];
    return r;
}
CATransform3D CATransform3DMakeAffineTransform(CGAffineTransform m) {
    CATransform3D t = CATransform3DIdentity;
    t.m11 = m.a; t.m12 = m.b; t.m21 = m.c; t.m22 = m.d; t.m41 = m.tx; t.m42 = m.ty;
    return t;
}
bool CATransform3DIsAffine(CATransform3D t) {
    return t.m13 == 0 && t.m14 == 0 && t.m23 == 0 && t.m24 == 0 && t.m31 == 0 && t.m32 == 0 &&
           t.m33 == 1 && t.m34 == 0 && t.m43 == 0 && t.m44 == 1;
}
CGAffineTransform CATransform3DGetAffineTransform(CATransform3D t) {
    return CGAffineTransformMake(t.m11, t.m12, t.m21, t.m22, t.m41, t.m42);
}

/* Foundation's NSValue holds the encodings it knows; a transform is kept
 * by a subclass of its own, as concrete NSValues are on Apple's systems. */
@interface BNTransform3DValue : NSValue {
@public
    CATransform3D _t;
}
@end
@implementation BNTransform3DValue
- (const char *)objCType { return @encode(CATransform3D); }
- (void)getValue:(void *)value { memcpy(value, &_t, sizeof _t); }
- (void)getValue:(void *)value size:(NSUInteger)size { memcpy(value, &_t, MIN(size, sizeof _t)); }
- (id)copyWithZone:(NSZone *)zone { return self; }
- (BOOL)isEqual:(id)o {
    return [o isKindOfClass:[BNTransform3DValue class]] && CATransform3DEqualToTransform(_t, ((BNTransform3DValue *)o)->_t);
}
- (NSUInteger)hash { return (NSUInteger)(_t.m11 * 31 + _t.m22 * 17 + _t.m41 * 7 + _t.m42); }
- (NSString *)description {
    return [NSString stringWithFormat:@"CATransform3D: {{%g, %g, %g, %g}, {%g, %g, %g, %g}, {%g, %g, %g, %g}, {%g, %g, %g, %g}}",
            _t.m11, _t.m12, _t.m13, _t.m14, _t.m21, _t.m22, _t.m23, _t.m24,
            _t.m31, _t.m32, _t.m33, _t.m34, _t.m41, _t.m42, _t.m43, _t.m44];
}
@end

@implementation NSValue (CATransform3DAdditions)
+ (NSValue *)valueWithCATransform3D:(CATransform3D)t {
    BNTransform3DValue *v = [BNTransform3DValue new];
    v->_t = t;
    return v;
}
- (CATransform3D)CATransform3DValue {
    CATransform3D t = CATransform3DIdentity;
    if (!strcmp(self.objCType, @encode(CATransform3D))) [self getValue:&t];
    return t;
}
@end
