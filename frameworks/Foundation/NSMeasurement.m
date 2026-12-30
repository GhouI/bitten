/* NSMeasurement and its formatter. */
#import "FoundationInternal.h"

@interface NSMeasurement : NSObject <NSCopying>
@property (readonly) double doubleValue;
@property (readonly, copy) id unit;
- (instancetype)initWithDoubleValue:(double)doubleValue unit:(id)unit;
- (BOOL)canBeConvertedToUnit:(id)unit;
- (NSMeasurement *)measurementByConvertingToUnit:(id)unit;
@end
/* The units are swift/Measurement.swift's. */
@protocol BNUnitConverter
- (double)baseUnitValueFromValue:(double)value;
- (double)valueFromBaseUnitValue:(double)value;
@end
@protocol BNDimension
+ (NSObject *)baseUnit;
- (id<BNUnitConverter>)converter;
@end
/* Units of one dimension have the same base unit; a unit that is no
 * dimension's is only like itself. */
static NSObject *base_unit(id unit) {
    Class dimension = NSClassFromString(@"NSDimension");
    return dimension && [unit isKindOfClass:dimension] && [unit class] != dimension ? [(Class<BNDimension>)[unit class] baseUnit] : nil;
}
@implementation NSMeasurement
- (instancetype)initWithDoubleValue:(double)doubleValue unit:(id)unit {
    if ((self = [super init])) { _doubleValue = doubleValue; _unit = unit; }
    return self;
}
- (id)copyWithZone:(NSZone *)zone { return self; }
- (BOOL)canBeConvertedToUnit:(id)unit {
    if ([_unit isEqual:unit]) return YES;
    id mine = base_unit(_unit);
    return mine && [mine isEqual:base_unit(unit)];
}
- (NSMeasurement *)measurementByConvertingToUnit:(id)unit {
    if ([_unit isEqual:unit]) return self;
    if (![self canBeConvertedToUnit:unit])
        [NSException raise:NSInvalidArgumentException format:@"Cannot convert measurement of unit %@ to unit %@", _unit, unit];
    double base = [[(id<BNDimension>)_unit converter] baseUnitValueFromValue:_doubleValue];
    return [[NSMeasurement alloc] initWithDoubleValue:[[(id<BNDimension>)unit converter] valueFromBaseUnitValue:base] unit:unit];
}
- (NSMeasurement *)measurementByAddingMeasurement:(NSMeasurement *)other {
    return [[NSMeasurement alloc] initWithDoubleValue:_doubleValue + [other measurementByConvertingToUnit:_unit].doubleValue unit:_unit];
}
- (NSMeasurement *)measurementBySubtractingMeasurement:(NSMeasurement *)other {
    return [[NSMeasurement alloc] initWithDoubleValue:_doubleValue - [other measurementByConvertingToUnit:_unit].doubleValue unit:_unit];
}
@end

@implementation NSMeasurementFormatter {
    NSMeasurementFormatterUnitOptions _unitOptions;
    NSFormattingUnitStyle _unitStyle;
    NSLocale *_locale;
    NSNumberFormatter *_numberFormatter;
}
- (instancetype)init {
    if ((self = [super init])) {
        _unitStyle = NSFormattingUnitStyleMedium;
        _locale = [NSLocale currentLocale];
        _numberFormatter = [NSNumberFormatter new];
        _numberFormatter.numberStyle = NSNumberFormatterDecimalStyle;
    }
    return self;
}
- (NSMeasurementFormatterUnitOptions)unitOptions { return _unitOptions; }
- (void)setUnitOptions:(NSMeasurementFormatterUnitOptions)o { _unitOptions = o; }
- (NSFormattingUnitStyle)unitStyle { return _unitStyle; }
- (void)setUnitStyle:(NSFormattingUnitStyle)s { _unitStyle = s; }
- (NSLocale *)locale { return _locale ?: [NSLocale currentLocale]; }
- (void)setLocale:(NSLocale *)l { _locale = l ? [l copy] : [NSLocale currentLocale]; }
- (NSNumberFormatter *)numberFormatter { return _numberFormatter ?: [NSNumberFormatter new]; }
- (void)setNumberFormatter:(NSNumberFormatter *)nf { _numberFormatter = nf ?: [NSNumberFormatter new]; }
- (NSString *)stringFromUnit:(id)unit {
    if ([unit respondsToSelector:@selector(symbol)]) {
        NSString *sym = [unit performSelector:@selector(symbol)];
        if ([sym isKindOfClass:[NSString class]]) return sym;
    }
    return @"";
}
- (NSString *)stringFromMeasurement:(id)measurement {
    double val = [measurement respondsToSelector:@selector(doubleValue)]
        ? ((double (*)(id, SEL))objc_msgSend)(measurement, @selector(doubleValue)) : 0.0;
    id unit = [measurement respondsToSelector:@selector(unit)] ? [measurement performSelector:@selector(unit)] : nil;
    NSString *num = [self.numberFormatter stringFromNumber:@(val)] ?: [NSString stringWithFormat:@"%g", val];
    NSString *sym = [self stringFromUnit:unit];
    if (_unitOptions & NSMeasurementFormatterUnitOptionsTemperatureWithoutUnit) {
        if ([sym isEqualToString:@"°C"] || [sym isEqualToString:@"°F"]) sym = @"°";
    }
    return sym.length ? [NSString stringWithFormat:@"%@%@", num, sym] : num;
}
- (NSString *)stringForObjectValue:(id)obj {
    return [self stringFromMeasurement:obj];
}
@end
