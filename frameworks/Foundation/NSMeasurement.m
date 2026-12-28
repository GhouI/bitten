/* NSMeasurement and its formatter. */
#import "FoundationInternal.h"

@interface NSMeasurement : NSObject <NSCopying>
@property (readonly) double doubleValue;
@property (readonly, copy) id unit;
- (instancetype)initWithDoubleValue:(double)doubleValue unit:(id)unit;
@end
@implementation NSMeasurement
- (instancetype)initWithDoubleValue:(double)doubleValue unit:(id)unit {
    if ((self = [super init])) { _doubleValue = doubleValue; _unit = unit; }
    return self;
}
- (id)copyWithZone:(NSZone *)zone { return self; }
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
