/* CIVector: a few numbers, as filters take positions, rectangles and
 * transforms. */
#import <CoreImage/CoreImage.h>
#include <stdlib.h>
#include <string.h>

@implementation CIVector {
    CGFloat *_v;
    size_t _count;
}
+ (BOOL)supportsSecureCoding { return YES; }
+ (instancetype)vectorWithValues:(const CGFloat *)values count:(size_t)count { return [[self alloc] initWithValues:values count:count]; }
+ (instancetype)vectorWithX:(CGFloat)x { return [[self alloc] initWithX:x]; }
+ (instancetype)vectorWithX:(CGFloat)x Y:(CGFloat)y { return [[self alloc] initWithX:x Y:y]; }
+ (instancetype)vectorWithX:(CGFloat)x Y:(CGFloat)y Z:(CGFloat)z { return [[self alloc] initWithX:x Y:y Z:z]; }
+ (instancetype)vectorWithX:(CGFloat)x Y:(CGFloat)y Z:(CGFloat)z W:(CGFloat)w { return [[self alloc] initWithX:x Y:y Z:z W:w]; }
+ (instancetype)vectorWithCGPoint:(CGPoint)p { return [[self alloc] initWithCGPoint:p]; }
+ (instancetype)vectorWithCGRect:(CGRect)r { return [[self alloc] initWithCGRect:r]; }
+ (instancetype)vectorWithCGAffineTransform:(CGAffineTransform)t { return [[self alloc] initWithCGAffineTransform:t]; }
+ (instancetype)vectorWithString:(NSString *)s { return [[self alloc] initWithString:s]; }

- (instancetype)initWithValues:(const CGFloat *)values count:(size_t)count {
    if (!(self = [super init])) return nil;
    _v = calloc(count ? count : 1, sizeof *_v);
    if (values && count) memcpy(_v, values, count * sizeof *_v);
    _count = count;
    return self;
}
- (instancetype)init { return [self initWithValues:NULL count:0]; }
- (instancetype)initWithX:(CGFloat)x { return [self initWithValues:&x count:1]; }
- (instancetype)initWithX:(CGFloat)x Y:(CGFloat)y { return [self initWithValues:(CGFloat[]){x, y} count:2]; }
- (instancetype)initWithX:(CGFloat)x Y:(CGFloat)y Z:(CGFloat)z { return [self initWithValues:(CGFloat[]){x, y, z} count:3]; }
- (instancetype)initWithX:(CGFloat)x Y:(CGFloat)y Z:(CGFloat)z W:(CGFloat)w {
    return [self initWithValues:(CGFloat[]){x, y, z, w} count:4];
}
- (instancetype)initWithCGPoint:(CGPoint)p { return [self initWithX:p.x Y:p.y]; }
- (instancetype)initWithCGRect:(CGRect)r { return [self initWithX:r.origin.x Y:r.origin.y Z:r.size.width W:r.size.height]; }
- (instancetype)initWithCGAffineTransform:(CGAffineTransform)t {
    return [self initWithValues:(CGFloat[]){t.a, t.b, t.c, t.d, t.tx, t.ty} count:6];
}
/* "[1 2 3]", as -stringRepresentation writes it. */
- (instancetype)initWithString:(NSString *)s {
    CGFloat values[64];
    size_t n = 0;
    const char *at = s.UTF8String ?: "";
    while (*at == ' ' || *at == '[') at++;
    while (n < 64) {
        char *end;
        double v = strtod(at, &end);
        if (end == at) break;
        values[n++] = v;
        for (at = end; *at == ' ' || *at == ',';) at++;
    }
    return [self initWithValues:values count:n];
}
- (instancetype)initWithCoder:(NSCoder *)c { return [self initWithString:[c decodeObjectOfClass:[NSString class] forKey:@"CIVector"]]; }
- (void)encodeWithCoder:(NSCoder *)c {
    NSMutableString *exact = [NSMutableString string];
    for (size_t i = 0; i < _count; i++) [exact appendFormat:i ? @" %.17g" : @"%.17g", _v[i]];
    [c encodeObject:exact forKey:@"CIVector"];
}
- (void)dealloc { free(_v); }
- (id)copyWithZone:(NSZone *)zone { return self; }

- (CGFloat)valueAtIndex:(size_t)i { return i < _count ? _v[i] : 0; }
- (size_t)count { return _count; }
- (CGFloat)X { return [self valueAtIndex:0]; }
- (CGFloat)Y { return [self valueAtIndex:1]; }
- (CGFloat)Z { return [self valueAtIndex:2]; }
- (CGFloat)W { return [self valueAtIndex:3]; }
- (CGPoint)CGPointValue { return CGPointMake(self.X, self.Y); }
- (CGRect)CGRectValue { return CGRectMake(self.X, self.Y, self.Z, self.W); }
- (CGAffineTransform)CGAffineTransformValue {
    return CGAffineTransformMake(self.X, self.Y, self.Z, self.W, [self valueAtIndex:4], [self valueAtIndex:5]);
}
- (NSString *)stringRepresentation {
    NSMutableString *s = [NSMutableString stringWithString:@"["];
    for (size_t i = 0; i < _count; i++) [s appendFormat:i ? @" %g" : @"%g", _v[i]];
    [s appendString:@"]"];
    return s;
}
- (NSString *)description { return self.stringRepresentation; }
- (BOOL)isEqual:(id)o {
    if (![o isKindOfClass:[CIVector class]] || [o count] != _count) return NO;
    for (size_t i = 0; i < _count; i++)
        if ([o valueAtIndex:i] != _v[i]) return NO;
    return YES;
}
- (NSUInteger)hash { return (NSUInteger)(self.X * 31 + self.Y * 17 + self.Z * 7 + self.W) + _count; }
@end
