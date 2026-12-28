/* NSDecimalNumber: an NSDecimal (38 decimal digits), its arithmetic Swift's
 * Decimal (NSDecimalAdd and the rest, exported from it). */
#import "FoundationInternal.h"
#include <math.h>

NSCalculationError NSDecimalAdd(NSDecimal *, const NSDecimal *, const NSDecimal *, NSRoundingMode);
NSCalculationError NSDecimalSubtract(NSDecimal *, const NSDecimal *, const NSDecimal *, NSRoundingMode);
NSCalculationError NSDecimalMultiply(NSDecimal *, const NSDecimal *, const NSDecimal *, NSRoundingMode);
NSCalculationError NSDecimalDivide(NSDecimal *, const NSDecimal *, const NSDecimal *, NSRoundingMode);
NSCalculationError NSDecimalPower(NSDecimal *, const NSDecimal *, NSUInteger, NSRoundingMode);
NSComparisonResult NSDecimalCompare(const NSDecimal *, const NSDecimal *);
long _bn_decimal_description(const NSDecimal *, char *, long);
BOOL _bn_decimal_from_string(NSDecimal *, const char *);

@implementation NSDecimalNumber {
    NSDecimal _d;
}
/* the mantissa's words, then the power of ten, as Foundation computes it
 * (not always the nearest double: 1.234567890123457e+19) */
static double decimal_to_double(const NSDecimal *d) {
    if (d->_length == 0) return d->_isNegative ? NAN : 0;
    double m = 0;
    for (int i = d->_length - 1; i >= 0; i--) m = m * 65536.0 + d->_mantissa[i];
    double v = m * pow(10.0, d->_exponent);
    return d->_isNegative ? -v : v;
}
static NSDecimal decimal_from_double(double v) {
    NSDecimal d;
    memset(&d, 0, sizeof d);
    d._isCompact = 1;
    if (isnan(v) || isinf(v)) { d._isNegative = 1; return d; }
    if (v == 0) return d;
    /* the shortest digits that read back as v */
    char buf[40];
    for (int prec = 1; prec <= 17; prec++) {
        snprintf(buf, sizeof buf, "%.*e", prec - 1, v);
        if (strtod(buf, NULL) == v) break;
    }
    _bn_decimal_from_string(&d, buf);
    return d;
}
+ (NSDecimalNumber *)zero { return [[self alloc] initWithDouble:0]; }
+ (NSDecimalNumber *)one { return [[self alloc] initWithDouble:1]; }
+ (NSDecimalNumber *)notANumber { return [[self alloc] initWithDouble:NAN]; }
+ (NSDecimalNumber *)decimalNumberWithString:(NSString *)s { return [[self alloc] initWithString:s]; }
+ (NSDecimalNumber *)decimalNumberWithMantissa:(unsigned long long)m exponent:(short)e isNegative:(BOOL)neg {
    return [[self alloc] initWithMantissa:m exponent:e isNegative:neg];
}
+ (NSDecimalNumber *)decimalNumberWithDecimal:(NSDecimal)dcm { return [[self alloc] initWithDecimal:dcm]; }
- (instancetype)initWithDecimal:(NSDecimal)dcm {
    self = [super init];
    _d = dcm;
    return self;
}
- (instancetype)initWithDouble:(double)v { return [self initWithDecimal:decimal_from_double(v)]; }
- (instancetype)initWithString:(NSString *)s {
    NSDecimal d;
    memset(&d, 0, sizeof d);
    if (!s || !_bn_decimal_from_string(&d, s.UTF8String)) { memset(&d, 0, sizeof d); d._isNegative = 1; }
    return [self initWithDecimal:d];
}
- (instancetype)initWithMantissa:(unsigned long long)m exponent:(short)e isNegative:(BOOL)neg {
    char buf[48];
    snprintf(buf, sizeof buf, "%s%llue%d", neg ? "-" : "", m, (int)e);
    return [self initWithString:@(buf)];
}
- (NSDecimal)decimalValue { return _d; }
- (double)doubleValue { return decimal_to_double(&_d); }
- (float)floatValue { return (float)self.doubleValue; }
- (long long)longLongValue { return (long long)self.doubleValue; }
- (NSInteger)integerValue { return (NSInteger)self.doubleValue; }
- (int)intValue { return (int)self.doubleValue; }
- (BOOL)boolValue { return self.doubleValue != 0; }
- (const char *)objCType { return "d"; }
- (NSString *)stringValue {
    char buf[64];
    _bn_decimal_description(&_d, buf, sizeof buf);
    return @(buf);
}
- (NSString *)description { return self.stringValue; }
- (NSString *)descriptionWithLocale:(id)locale { return self.stringValue; }
typedef NSCalculationError (*decimal_op)(NSDecimal *, const NSDecimal *, const NSDecimal *, NSRoundingMode);
- (NSDecimalNumber *)_with:(NSDecimalNumber *)o op:(decimal_op)op {
    NSDecimal r, b = o.decimalValue;
    op(&r, &_d, &b, NSRoundPlain);
    return [[NSDecimalNumber alloc] initWithDecimal:r];
}
- (NSDecimalNumber *)decimalNumberByAdding:(NSDecimalNumber *)o { return [self _with:o op:NSDecimalAdd]; }
- (NSDecimalNumber *)decimalNumberBySubtracting:(NSDecimalNumber *)o { return [self _with:o op:NSDecimalSubtract]; }
- (NSDecimalNumber *)decimalNumberByMultiplyingBy:(NSDecimalNumber *)o { return [self _with:o op:NSDecimalMultiply]; }
- (NSDecimalNumber *)decimalNumberByDividingBy:(NSDecimalNumber *)o { return [self _with:o op:NSDecimalDivide]; }
- (NSDecimalNumber *)decimalNumberByRaisingToPower:(NSUInteger)p {
    NSDecimal r;
    NSDecimalPower(&r, &_d, p, NSRoundPlain);
    return [[NSDecimalNumber alloc] initWithDecimal:r];
}
- (NSComparisonResult)compare:(NSNumber *)o {
    if ([o isKindOfClass:[NSDecimalNumber class]]) {
        NSDecimal b = [(NSDecimalNumber *)o decimalValue];
        return NSDecimalCompare(&_d, &b);
    }
    double a = self.doubleValue, v = o.doubleValue;
    return a < v ? NSOrderedAscending : a > v ? NSOrderedDescending : NSOrderedSame;
}
- (BOOL)isEqual:(id)o { return [o isKindOfClass:[NSNumber class]] && [self compare:o] == NSOrderedSame; }
- (NSUInteger)hash { return (NSUInteger)self.doubleValue; }
- (id)copyWithZone:(NSZone *)zone { return self; }
@end
