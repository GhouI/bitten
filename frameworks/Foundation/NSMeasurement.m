/* NSMeasurement and its formatter. */
#import "FoundationInternal.h"

/* Units of one dimension have the same base unit; a unit that is no
 * dimension's is only like itself. */
static NSUnit *base_unit(NSUnit *unit) {
    return [unit isKindOfClass:[NSDimension class]] && [unit class] != [NSDimension class] ? [[unit class] baseUnit] : nil;
}
@implementation NSMeasurement
- (instancetype)initWithDoubleValue:(double)doubleValue unit:(NSUnit *)unit {
    if ((self = [super init])) { _doubleValue = doubleValue; _unit = unit; }
    return self;
}
+ (BOOL)supportsSecureCoding { return YES; }
- (instancetype)initWithCoder:(NSCoder *)coder {
    return [self initWithDoubleValue:[coder decodeDoubleForKey:@"NS.value"] unit:[coder decodeObjectOfClass:[NSUnit class] forKey:@"NS.unit"]];
}
- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeDouble:_doubleValue forKey:@"NS.value"];
    [coder encodeObject:_unit forKey:@"NS.unit"];
}
- (id)copyWithZone:(NSZone *)zone { return self; }
- (BOOL)isEqual:(id)object {
    if (![object isKindOfClass:[NSMeasurement class]]) return NO;
    NSMeasurement *other = object;
    if ([_unit isEqual:other.unit]) return _doubleValue == other.doubleValue;
    return [other canBeConvertedToUnit:_unit] && [other measurementByConvertingToUnit:_unit].doubleValue == _doubleValue;
}
- (NSUInteger)hash {
    NSUnit *base = base_unit(_unit);
    return @(base ? [self measurementByConvertingToUnit:base].doubleValue : _doubleValue).hash;
}
- (NSString *)description { return [NSString stringWithFormat:@"%@ %@", @(_doubleValue), _unit.symbol]; }
- (BOOL)canBeConvertedToUnit:(NSUnit *)unit {
    if ([_unit isEqual:unit]) return YES;
    NSUnit *mine = base_unit(_unit);
    return mine && [mine isEqual:base_unit(unit)];
}
- (NSMeasurement *)measurementByConvertingToUnit:(NSUnit *)unit {
    if ([_unit isEqual:unit]) return self;
    if (![self canBeConvertedToUnit:unit])
        [NSException raise:NSInvalidArgumentException format:@"Cannot convert measurement of unit %@ to unit %@", _unit, unit];
    double base = [[(NSDimension *)_unit converter] baseUnitValueFromValue:_doubleValue];
    /* (the base unit's own converter is not asked: that of L/100km would invert) */
    if ([unit isEqual:base_unit(unit)]) return [[NSMeasurement alloc] initWithDoubleValue:base unit:unit];
    return [[NSMeasurement alloc] initWithDoubleValue:[[(NSDimension *)unit converter] valueFromBaseUnitValue:base] unit:unit];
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
