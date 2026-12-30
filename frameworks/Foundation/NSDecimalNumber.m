/* NSDecimalNumber: an NSDecimal (38 decimal digits), its arithmetic Swift's
 * Decimal (NSDecimalAdd and the rest, exported from it). */
#import "FoundationInternal.h"
#include <math.h>
#include <objc/runtime.h>

NSCalculationError NSDecimalAdd(NSDecimal *, const NSDecimal *, const NSDecimal *, NSRoundingMode);
NSCalculationError NSDecimalSubtract(NSDecimal *, const NSDecimal *, const NSDecimal *, NSRoundingMode);
NSCalculationError NSDecimalMultiply(NSDecimal *, const NSDecimal *, const NSDecimal *, NSRoundingMode);
NSCalculationError NSDecimalDivide(NSDecimal *, const NSDecimal *, const NSDecimal *, NSRoundingMode);
NSCalculationError NSDecimalPower(NSDecimal *, const NSDecimal *, NSUInteger, NSRoundingMode);
NSComparisonResult NSDecimalCompare(const NSDecimal *, const NSDecimal *);
long _bn_decimal_description(const NSDecimal *, char *, long);
BOOL _bn_decimal_from_string(NSDecimal *, const char *);

NSString *const NSDecimalNumberExactnessException = @"NSDecimalNumberExactnessException";
NSString *const NSDecimalNumberOverflowException = @"NSDecimalNumberOverflowException";
NSString *const NSDecimalNumberUnderflowException = @"NSDecimalNumberUnderflowException";
NSString *const NSDecimalNumberDivideByZeroException = @"NSDecimalNumberDivideByZeroException";

/* The decimal separator of a locale, or of a dictionary of the kind that
 * NSUserDefaults has; "." without one. */
static NSString *separator_of(id locale) {
    NSString *s = [locale isKindOfClass:[NSDictionary class]] ? locale[@"NSDecimalSeparator"]
                : [locale isKindOfClass:[NSLocale class]] ? [locale objectForKey:NSLocaleDecimalSeparator] : nil;
    return s.length ? s : @".";
}
NSString *NSDecimalString(const NSDecimal *d, id locale) {
    char buf[320];
    _bn_decimal_description(d, buf, sizeof buf);
    NSString *s = @(buf), *point = separator_of(locale);
    return [point isEqualToString:@"."] ? s : [s stringByReplacingOccurrencesOfString:@"." withString:point];
}

@implementation NSDecimalNumberHandler {
    NSRoundingMode _mode;
    short _scale;
    BOOL _exactness, _overflow, _underflow, _byZero;
}
+ (NSDecimalNumberHandler *)defaultDecimalNumberHandler {
    static NSDecimalNumberHandler *handler;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        handler = [self decimalNumberHandlerWithRoundingMode:NSRoundPlain scale:NSDecimalNoScale raiseOnExactness:NO raiseOnOverflow:YES
                                            raiseOnUnderflow:YES raiseOnDivideByZero:YES];
    });
    return handler;
}
+ (instancetype)decimalNumberHandlerWithRoundingMode:(NSRoundingMode)mode scale:(short)scale raiseOnExactness:(BOOL)exact
                                     raiseOnOverflow:(BOOL)overflow raiseOnUnderflow:(BOOL)underflow raiseOnDivideByZero:(BOOL)byZero {
    return [[self alloc] initWithRoundingMode:mode scale:scale raiseOnExactness:exact raiseOnOverflow:overflow raiseOnUnderflow:underflow
                          raiseOnDivideByZero:byZero];
}
- (instancetype)initWithRoundingMode:(NSRoundingMode)mode scale:(short)scale raiseOnExactness:(BOOL)exact raiseOnOverflow:(BOOL)overflow
                    raiseOnUnderflow:(BOOL)underflow raiseOnDivideByZero:(BOOL)byZero {
    if ((self = [super init])) {
        _mode = mode;
        _scale = scale;
        _exactness = exact;
        _overflow = overflow;
        _underflow = underflow;
        _byZero = byZero;
    }
    return self;
}
- (instancetype)init {
    return [self initWithRoundingMode:NSRoundPlain scale:NSDecimalNoScale raiseOnExactness:NO raiseOnOverflow:YES raiseOnUnderflow:YES
                  raiseOnDivideByZero:YES];
}
- (NSRoundingMode)roundingMode { return _mode; }
- (short)scale { return _scale; }
/* nil keeps the result, which is not a number for all but a loss of precision. */
- (NSDecimalNumber *)exceptionDuringOperation:(SEL)operation error:(NSCalculationError)error leftOperand:(NSDecimalNumber *)left
                                 rightOperand:(NSDecimalNumber *)right {
    const char *name = sel_getName(operation);
    if (error == NSCalculationLossOfPrecision && _exactness) BNRaise("NSDecimalNumberExactnessException", "NSDecimalNumber exactness exception in %s", name);
    if (error == NSCalculationOverflow && _overflow) BNRaise("NSDecimalNumberOverflowException", "NSDecimalNumber overflow exception in %s", name);
    if (error == NSCalculationUnderflow && _underflow) BNRaise("NSDecimalNumberUnderflowException", "NSDecimalNumber underflow exception in %s", name);
    if (error == NSCalculationDivideByZero && _byZero) BNRaise("NSDecimalNumberDivideByZeroException", "NSDecimalNumber divide by zero exception in %s", name);
    return nil;
}
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeInteger:(NSInteger)_mode forKey:@"NS.roundingMode"];
    [coder encodeInteger:_scale forKey:@"NS.scale"];
    [coder encodeBool:_exactness forKey:@"NS.raise.exactness"];
    [coder encodeBool:_overflow forKey:@"NS.raise.overflow"];
    [coder encodeBool:_underflow forKey:@"NS.raise.underflow"];
    [coder encodeBool:_byZero forKey:@"NS.raise.dividebyzero"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    return [self initWithRoundingMode:(NSRoundingMode)[coder decodeIntegerForKey:@"NS.roundingMode"] scale:(short)[coder decodeIntegerForKey:@"NS.scale"]
                     raiseOnExactness:[coder decodeBoolForKey:@"NS.raise.exactness"] raiseOnOverflow:[coder decodeBoolForKey:@"NS.raise.overflow"]
                     raiseOnUnderflow:[coder decodeBoolForKey:@"NS.raise.underflow"]
                  raiseOnDivideByZero:[coder decodeBoolForKey:@"NS.raise.dividebyzero"]];
}
@end

static id<NSDecimalNumberBehaviors> default_behavior;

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
/* The whole part, exactly; the lowest 64 bits of one that is larger. */
- (unsigned long long)_whole {
    NSDecimal d = _d;
    if (!d._length) return 0;
    d._isNegative = 0;
    NSDecimalRound(&d, &d, 0, NSRoundDown);
    unsigned long long v = 0;
    for (int i = (d._length < 4 ? (int)d._length : 4) - 1; i >= 0; i--) v = v << 16 | d._mantissa[i];
    for (int e = d._exponent; e > 0; e--) v *= 10;
    return _d._isNegative ? -v : v;
}
- (unsigned long long)unsignedLongLongValue { return [self _whole]; }
- (unsigned long)unsignedLongValue { return [self _whole]; }
- (NSUInteger)unsignedIntegerValue { return [self _whole]; }
- (unsigned int)unsignedIntValue { return (unsigned int)[self _whole]; }
- (unsigned short)unsignedShortValue { return (unsigned short)[self _whole]; }
- (unsigned char)unsignedCharValue { return (unsigned char)[self _whole]; }
- (long long)longLongValue { return (long long)[self _whole]; }
- (long)longValue { return (long)[self _whole]; }
- (NSInteger)integerValue { return (NSInteger)[self _whole]; }
- (int)intValue { return (int)[self _whole]; }
- (short)shortValue { return (short)[self _whole]; }
- (char)charValue { return (char)[self _whole]; }
- (BOOL)boolValue { return self.doubleValue != 0; }
- (const char *)objCType { return "d"; }
- (NSString *)stringValue { return NSDecimalString(&_d, nil); }
- (NSString *)description { return self.stringValue; }
- (NSString *)descriptionWithLocale:(id)locale { return NSDecimalString(&_d, locale); }

+ (id<NSDecimalNumberBehaviors>)defaultBehavior {
    @synchronized([NSDecimalNumber class]) { return default_behavior ?: NSDecimalNumberHandler.defaultDecimalNumberHandler; }
}
+ (void)setDefaultBehavior:(id<NSDecimalNumberBehaviors>)behavior {
    @synchronized([NSDecimalNumber class]) { default_behavior = behavior; }
}
/* What an operation gave, rounded as `behavior` says, which also says what
 * an error comes to. */
static NSDecimalNumber *finished(NSDecimalNumber *a, NSDecimalNumber *b, NSDecimal r, NSCalculationError error, id<NSDecimalNumberBehaviors> behavior,
                                 SEL operation) {
    if (!behavior) behavior = NSDecimalNumber.defaultBehavior;
    short scale = behavior.scale;
    if (error <= NSCalculationLossOfPrecision && scale != NSDecimalNoScale) {
        NSDecimal rounded;
        NSDecimalRound(&rounded, &r, scale, behavior.roundingMode);
        if (NSDecimalCompare(&rounded, &r) != NSOrderedSame) error = NSCalculationLossOfPrecision;
        r = rounded;
    }
    if (error != NSCalculationNoError) {
        NSDecimalNumber *instead = [behavior exceptionDuringOperation:operation error:error leftOperand:a rightOperand:b];
        if (instead) return instead;
        if (error != NSCalculationLossOfPrecision) return NSDecimalNumber.notANumber;
    }
    return [[NSDecimalNumber alloc] initWithDecimal:r];
}
typedef NSCalculationError (*decimal_op)(NSDecimal *, const NSDecimal *, const NSDecimal *, NSRoundingMode);
static NSDecimalNumber *calculate(NSDecimalNumber *a, NSDecimalNumber *b, decimal_op op, id<NSDecimalNumberBehaviors> behavior, SEL operation) {
    if (!b) BNRaise("NSInvalidArgumentException", "-[NSDecimalNumber %s]: nil argument", sel_getName(operation));
    NSDecimal r, x = a.decimalValue, y = b.decimalValue;
    NSCalculationError error = op(&r, &x, &y, NSRoundPlain);
    return finished(a, b, r, error, behavior, operation);
}
- (NSDecimalNumber *)decimalNumberByAdding:(NSDecimalNumber *)o { return calculate(self, o, NSDecimalAdd, nil, _cmd); }
- (NSDecimalNumber *)decimalNumberBySubtracting:(NSDecimalNumber *)o { return calculate(self, o, NSDecimalSubtract, nil, _cmd); }
- (NSDecimalNumber *)decimalNumberByMultiplyingBy:(NSDecimalNumber *)o { return calculate(self, o, NSDecimalMultiply, nil, _cmd); }
- (NSDecimalNumber *)decimalNumberByDividingBy:(NSDecimalNumber *)o { return calculate(self, o, NSDecimalDivide, nil, _cmd); }
- (NSDecimalNumber *)decimalNumberByAdding:(NSDecimalNumber *)o withBehavior:(id<NSDecimalNumberBehaviors>)b {
    return calculate(self, o, NSDecimalAdd, b, _cmd);
}
- (NSDecimalNumber *)decimalNumberBySubtracting:(NSDecimalNumber *)o withBehavior:(id<NSDecimalNumberBehaviors>)b {
    return calculate(self, o, NSDecimalSubtract, b, _cmd);
}
- (NSDecimalNumber *)decimalNumberByMultiplyingBy:(NSDecimalNumber *)o withBehavior:(id<NSDecimalNumberBehaviors>)b {
    return calculate(self, o, NSDecimalMultiply, b, _cmd);
}
- (NSDecimalNumber *)decimalNumberByDividingBy:(NSDecimalNumber *)o withBehavior:(id<NSDecimalNumberBehaviors>)b {
    return calculate(self, o, NSDecimalDivide, b, _cmd);
}
- (NSDecimalNumber *)decimalNumberByRaisingToPower:(NSUInteger)p { return [self decimalNumberByRaisingToPower:p withBehavior:nil]; }
- (NSDecimalNumber *)decimalNumberByRaisingToPower:(NSUInteger)p withBehavior:(id<NSDecimalNumberBehaviors>)b {
    NSDecimal r;
    NSCalculationError error = NSDecimalPower(&r, &_d, p, NSRoundPlain);
    return finished(self, nil, r, error, b, _cmd);
}
- (NSDecimalNumber *)decimalNumberByMultiplyingByPowerOf10:(short)p { return [self decimalNumberByMultiplyingByPowerOf10:p withBehavior:nil]; }
- (NSDecimalNumber *)decimalNumberByMultiplyingByPowerOf10:(short)p withBehavior:(id<NSDecimalNumberBehaviors>)b {
    NSDecimal r;
    NSCalculationError error = NSDecimalMultiplyByPowerOf10(&r, &_d, p, NSRoundPlain);
    return finished(self, nil, r, error, b, _cmd);
}
- (NSDecimalNumber *)decimalNumberByRoundingAccordingToBehavior:(id<NSDecimalNumberBehaviors>)b {
    return finished(self, nil, _d, NSCalculationNoError, b, _cmd);
}
+ (NSDecimalNumber *)maximumDecimalNumber { return extreme(0); }
+ (NSDecimalNumber *)minimumDecimalNumber { return extreme(1); }
static NSDecimalNumber *extreme(BOOL negative) {
    NSDecimal d;
    memset(&d, 0xff, sizeof d);
    d._exponent = 127;
    d._length = NSDecimalMaxSize;
    d._isNegative = negative;
    d._reserved = 0;
    return [[NSDecimalNumber alloc] initWithDecimal:d];
}
+ (NSDecimalNumber *)decimalNumberWithString:(NSString *)s locale:(id)locale { return [[self alloc] initWithString:s locale:locale]; }
- (instancetype)initWithString:(NSString *)s locale:(id)locale {
    NSString *point = separator_of(locale);
    if (![point isEqualToString:@"."]) {
        NSRange other = [s rangeOfString:@"."];
        if (other.length) s = [s substringToIndex:other.location]; /* a point ends the number there */
        s = [s stringByReplacingOccurrencesOfString:point withString:@"."];
    }
    return [self initWithString:s];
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

@implementation NSNumber (NSDecimalNumber)
- (NSDecimal)decimalValue {
    return CFNumberIsFloatType((__bridge CFNumberRef)self) ? decimal_from_double(self.doubleValue)
                                                           : [[NSDecimalNumber alloc] initWithString:self.stringValue].decimalValue;
}
- (NSString *)descriptionWithLocale:(id)locale {
    NSString *point = separator_of(locale);
    return [point isEqualToString:@"."] ? self.stringValue : [self.stringValue stringByReplacingOccurrencesOfString:@"." withString:point];
}
@end
