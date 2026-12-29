/* CIVector, and CIDetector, which has nothing to detect with. */
#import <CoreImage/CoreImage.h>
#include <stdlib.h>
#include <string.h>

@implementation CIVector {
    CGFloat *_values;
}
- (instancetype)initWithValues:(const CGFloat *)values count:(size_t)count {
    if ((self = [super init])) {
        _values = calloc(count ? count : 1, sizeof *_values);
        _count = count;
        if (count) memcpy(_values, values, count * sizeof *_values);
    }
    return self;
}
- (void)dealloc { free(_values); }
- (instancetype)initWithX:(CGFloat)x { return [self initWithValues:&x count:1]; }
- (instancetype)initWithX:(CGFloat)x Y:(CGFloat)y { return [self initWithValues:(CGFloat[]){x, y} count:2]; }
- (instancetype)initWithX:(CGFloat)x Y:(CGFloat)y Z:(CGFloat)z { return [self initWithValues:(CGFloat[]){x, y, z} count:3]; }
- (instancetype)initWithX:(CGFloat)x Y:(CGFloat)y Z:(CGFloat)z W:(CGFloat)w { return [self initWithValues:(CGFloat[]){x, y, z, w} count:4]; }
- (instancetype)initWithCGPoint:(CGPoint)p { return [self initWithX:p.x Y:p.y]; }
- (instancetype)initWithCGRect:(CGRect)r { return [self initWithX:r.origin.x Y:r.origin.y Z:r.size.width W:r.size.height]; }
- (instancetype)initWithCGAffineTransform:(CGAffineTransform)t { return [self initWithValues:(CGFloat[]){t.a, t.b, t.c, t.d, t.tx, t.ty} count:6]; }
/* "[1 2 3]" */
- (instancetype)initWithString:(NSString *)representation {
    NSCharacterSet *between = [NSCharacterSet characterSetWithCharactersInString:@"[] ,\t\n"];
    CGFloat values[64];
    size_t n = 0;
    for (NSString *part in [representation componentsSeparatedByCharactersInSet:between])
        if (part.length && n < 64) values[n++] = part.doubleValue;
    return [self initWithValues:values count:n];
}
+ (instancetype)vectorWithValues:(const CGFloat *)values count:(size_t)count { return [[self alloc] initWithValues:values count:count]; }
+ (instancetype)vectorWithX:(CGFloat)x { return [[self alloc] initWithX:x]; }
+ (instancetype)vectorWithX:(CGFloat)x Y:(CGFloat)y { return [[self alloc] initWithX:x Y:y]; }
+ (instancetype)vectorWithX:(CGFloat)x Y:(CGFloat)y Z:(CGFloat)z { return [[self alloc] initWithX:x Y:y Z:z]; }
+ (instancetype)vectorWithX:(CGFloat)x Y:(CGFloat)y Z:(CGFloat)z W:(CGFloat)w { return [[self alloc] initWithX:x Y:y Z:z W:w]; }
+ (instancetype)vectorWithCGPoint:(CGPoint)p { return [[self alloc] initWithCGPoint:p]; }
+ (instancetype)vectorWithCGRect:(CGRect)r { return [[self alloc] initWithCGRect:r]; }
+ (instancetype)vectorWithCGAffineTransform:(CGAffineTransform)t { return [[self alloc] initWithCGAffineTransform:t]; }
+ (instancetype)vectorWithString:(NSString *)representation { return [[self alloc] initWithString:representation]; }

- (CGFloat)valueAtIndex:(size_t)i { return i < _count ? _values[i] : 0; }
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
    NSMutableArray *parts = [NSMutableArray array];
    for (size_t i = 0; i < _count; i++) [parts addObject:[NSString stringWithFormat:@"%g", _values[i]]];
    return [NSString stringWithFormat:@"[%@]", [parts componentsJoinedByString:@" "]];
}
- (NSString *)description { return self.stringRepresentation; }
- (id)copyWithZone:(NSZone *)zone { return self; }
- (BOOL)isEqual:(id)other {
    if (![other isKindOfClass:[CIVector class]] || [other count] != _count) return NO;
    for (size_t i = 0; i < _count; i++) if ([other valueAtIndex:i] != _values[i]) return NO;
    return YES;
}
- (NSUInteger)hash { return _count * 31 + (NSUInteger)(int64_t)(self.X * 100) + (NSUInteger)(int64_t)(self.Y * 1000); }
@end

NSString *const CIDetectorTypeFace = @"CIDetectorTypeFace", *const CIDetectorTypeText = @"CIDetectorTypeText";
NSString *const CIDetectorAccuracy = @"CIDetectorAccuracy", *const CIDetectorAccuracyLow = @"CIDetectorAccuracyLow",
    *const CIDetectorAccuracyHigh = @"CIDetectorAccuracyHigh";

@implementation CIDetector
+ (CIDetector *)detectorOfType:(NSString *)type context:(CIContext *)context options:(NSDictionary *)options { return nil; }
- (NSArray *)featuresInImage:(CIImage *)image { return @[]; }
- (NSArray *)featuresInImage:(CIImage *)image options:(NSDictionary *)options { return @[]; }
@end
