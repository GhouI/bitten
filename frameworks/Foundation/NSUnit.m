/* NSUnit, its dimensions and their converters. The symbols and coefficients
 * are Foundation's (a mile is 1609.34 metres), every unit of every dimension
 * it has, as the open-source Foundation gives them. */
#import "FoundationInternal.h"

@implementation NSUnitConverter
- (double)baseUnitValueFromValue:(double)value { return value; }
- (double)valueFromBaseUnitValue:(double)value { return value; }
@end

@implementation NSUnitConverterLinear
+ (BOOL)supportsSecureCoding { return YES; }
- (instancetype)initWithCoefficient:(double)coefficient { return [self initWithCoefficient:coefficient constant:0]; }
- (instancetype)initWithCoefficient:(double)coefficient constant:(double)constant {
    if ((self = [super init])) {
        _coefficient = coefficient;
        _constant = constant;
    }
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    return [self initWithCoefficient:[coder decodeDoubleForKey:@"NS.coefficient"] constant:[coder decodeDoubleForKey:@"NS.constant"]];
}
- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeDouble:_coefficient forKey:@"NS.coefficient"];
    [coder encodeDouble:_constant forKey:@"NS.constant"];
}
- (double)baseUnitValueFromValue:(double)value { return value * _coefficient + _constant; }
- (double)valueFromBaseUnitValue:(double)value { return (value - _constant) / _coefficient; }
- (BOOL)isEqual:(id)other {
    return [other isKindOfClass:[NSUnitConverterLinear class]] && _coefficient == [other coefficient] && _constant == [other constant];
}
- (NSUInteger)hash { return @(_coefficient).hash ^ @(_constant).hash; }
@end

/* value = reciprocal / base value: miles per gallon against litres per 100 km.
 * Not a linear converter: what writes a linear one down by its coefficient
 * must not take it for one. */
@interface NSUnitConverterReciprocal : NSUnitConverter <NSSecureCoding>
@property (readonly) double reciprocal;
- (instancetype)initWithReciprocal:(double)reciprocal;
@end
@implementation NSUnitConverterReciprocal
+ (BOOL)supportsSecureCoding { return YES; }
- (instancetype)initWithReciprocal:(double)reciprocal {
    if ((self = [super init])) _reciprocal = reciprocal;
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)coder { return [self initWithReciprocal:[coder decodeDoubleForKey:@"NS.reciprocal"]]; }
- (void)encodeWithCoder:(NSCoder *)coder { [coder encodeDouble:_reciprocal forKey:@"NS.reciprocal"]; }
- (double)baseUnitValueFromValue:(double)value { return _reciprocal / value; }
- (double)valueFromBaseUnitValue:(double)value { return _reciprocal / value; }
- (BOOL)isEqual:(id)other { return [other isKindOfClass:[NSUnitConverterReciprocal class]] && _reciprocal == [other reciprocal]; }
- (NSUInteger)hash { return @(_reciprocal).hash; }
@end

@implementation NSUnit
+ (BOOL)supportsSecureCoding { return YES; }
+ (instancetype)_bn_unitWithSymbol:(NSString *)symbol converter:(NSUnitConverter *)converter {
    return converter ? [(NSDimension *)[self alloc] initWithSymbol:symbol converter:converter] : [[self alloc] initWithSymbol:symbol];
}
- (instancetype)initWithSymbol:(NSString *)symbol {
    if ((self = [super init])) _symbol = [symbol copy];
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    return [self initWithSymbol:[coder decodeObjectOfClass:[NSString class] forKey:@"NS.symbol"] ?: @""];
}
- (void)encodeWithCoder:(NSCoder *)coder { [coder encodeObject:_symbol forKey:@"NS.symbol"]; }
- (id)copyWithZone:(NSZone *)zone { return self; }
- (BOOL)isEqual:(id)other { return self == other || ([other class] == [self class] && [_symbol isEqual:[other symbol]]); }
- (NSUInteger)hash { return _symbol.hash; }
@end

@implementation NSDimension
+ (BOOL)supportsSecureCoding { return YES; }
+ (instancetype)baseUnit {
    [NSException raise:NSInvalidArgumentException format:@"*** You must override baseUnit in your class %@ to define its base unit.", self];
    return nil;
}
- (instancetype)initWithSymbol:(NSString *)symbol {
    return [self initWithSymbol:symbol converter:[[NSUnitConverterLinear alloc] initWithCoefficient:1]];
}
- (instancetype)initWithSymbol:(NSString *)symbol converter:(NSUnitConverter *)converter {
    if ((self = [super initWithSymbol:symbol])) _converter = converter;
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    NSString *symbol = [coder decodeObjectOfClass:[NSString class] forKey:@"NS.symbol"];
    return [self initWithSymbol:symbol ?: @"" converter:[coder decodeObjectOfClass:[NSUnitConverter class] forKey:@"NS.converter"]];
}
- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeObject:_converter forKey:@"NS.converter"];
}
- (BOOL)isEqual:(id)other { return [super isEqual:other] && [_converter isEqual:[other converter]]; }
@end

/* Each unit is made once. */
#define UNIT(NAME, SYMBOL, CONVERTER) \
    + (instancetype)NAME { \
        static id unit; \
        static dispatch_once_t once; \
        dispatch_once(&once, ^{ \
            unit = [[self alloc] initWithSymbol:SYMBOL converter:CONVERTER]; \
        }); \
        return unit; \
    }
#define LINEAR(NAME, SYMBOL, ...) UNIT(NAME, SYMBOL, [[NSUnitConverterLinear alloc] initWithCoefficient:__VA_ARGS__])
#define RECIPROCAL(NAME, SYMBOL, VALUE) UNIT(NAME, SYMBOL, [[NSUnitConverterReciprocal alloc] initWithReciprocal:VALUE])

@implementation NSUnitAcceleration
+ (instancetype)baseUnit { return [self metersPerSecondSquared]; }
LINEAR(metersPerSecondSquared, @"m/s²", 1.0)
LINEAR(gravity, @"g", 9.81)
@end

@implementation NSUnitAngle
+ (instancetype)baseUnit { return [self degrees]; }
LINEAR(degrees, @"°", 1.0)
LINEAR(arcMinutes, @"ʹ", 0.016666666666666666)
LINEAR(arcSeconds, @"ʹʹ", 0.0002777777777777778)
LINEAR(radians, @"rad", 57.29577951308232)
LINEAR(gradians, @"grad", 0.9)
LINEAR(revolutions, @"rev", 360.0)
@end

@implementation NSUnitArea
+ (instancetype)baseUnit { return [self squareMeters]; }
LINEAR(squareMegameters, @"Mm²", 1000000000000.0)
LINEAR(squareKilometers, @"km²", 1000000.0)
LINEAR(squareMeters, @"m²", 1.0)
LINEAR(squareCentimeters, @"cm²", 0.0001)
LINEAR(squareMillimeters, @"mm²", 1e-06)
LINEAR(squareMicrometers, @"µm²", 1e-12)
LINEAR(squareNanometers, @"nm²", 1e-18)
LINEAR(squareInches, @"in²", 0.00064516)
LINEAR(squareFeet, @"ft²", 0.092903)
LINEAR(squareYards, @"yd²", 0.836127)
LINEAR(squareMiles, @"mi²", 2590000.0)
LINEAR(acres, @"ac", 4046.86)
LINEAR(ares, @"a", 100.0)
LINEAR(hectares, @"ha", 10000.0)
@end

@implementation NSUnitConcentrationMass
+ (instancetype)baseUnit { return [self gramsPerLiter]; }
LINEAR(gramsPerLiter, @"g/L", 1.0)
LINEAR(milligramsPerDeciliter, @"mg/dL", 0.01)
+ (NSUnitConcentrationMass *)millimolesPerLiterWithGramsPerMole:(double)gramsPerMole {
    return [[self alloc] initWithSymbol:@"mmol/L" converter:[[NSUnitConverterLinear alloc] initWithCoefficient:18 * gramsPerMole]];
}
@end

@implementation NSUnitDispersion
+ (instancetype)baseUnit { return [self partsPerMillion]; }
LINEAR(partsPerMillion, @"ppm", 1.0)
@end

@implementation NSUnitDuration
+ (instancetype)baseUnit { return [self seconds]; }
LINEAR(hours, @"h", 3600.0)
LINEAR(minutes, @"m", 60.0)
LINEAR(seconds, @"s", 1.0)
LINEAR(milliseconds, @"ms", 0.001)
LINEAR(microseconds, @"µs", 1e-06)
LINEAR(nanoseconds, @"ns", 1e-09)
LINEAR(picoseconds, @"ps", 1e-12)
@end

@implementation NSUnitElectricCharge
+ (instancetype)baseUnit { return [self coulombs]; }
LINEAR(coulombs, @"C", 1.0)
LINEAR(megaampereHours, @"MAh", 3600000000.0)
LINEAR(kiloampereHours, @"kAh", 3600000.0)
LINEAR(ampereHours, @"Ah", 3600.0)
LINEAR(milliampereHours, @"mAh", 3.6)
LINEAR(microampereHours, @"µAh", 0.0036)
@end

@implementation NSUnitElectricCurrent
+ (instancetype)baseUnit { return [self amperes]; }
LINEAR(megaamperes, @"MA", 1000000.0)
LINEAR(kiloamperes, @"kA", 1000.0)
LINEAR(amperes, @"A", 1.0)
LINEAR(milliamperes, @"mA", 0.001)
LINEAR(microamperes, @"µA", 1e-06)
@end

@implementation NSUnitElectricPotentialDifference
+ (instancetype)baseUnit { return [self volts]; }
LINEAR(megavolts, @"MV", 1000000.0)
LINEAR(kilovolts, @"kV", 1000.0)
LINEAR(volts, @"V", 1.0)
LINEAR(millivolts, @"mV", 0.001)
LINEAR(microvolts, @"µV", 1e-06)
@end

@implementation NSUnitElectricResistance
+ (instancetype)baseUnit { return [self ohms]; }
LINEAR(megaohms, @"MΩ", 1000000.0)
LINEAR(kiloohms, @"kΩ", 1000.0)
LINEAR(ohms, @"Ω", 1.0)
LINEAR(milliohms, @"mΩ", 0.001)
LINEAR(microohms, @"µΩ", 1e-06)
@end

@implementation NSUnitEnergy
+ (instancetype)baseUnit { return [self joules]; }
LINEAR(kilojoules, @"kJ", 1000.0)
LINEAR(joules, @"J", 1.0)
LINEAR(kilocalories, @"kCal", 4184.0)
LINEAR(calories, @"cal", 4.184)
LINEAR(kilowattHours, @"kWh", 3600000.0)
@end

@implementation NSUnitFrequency
+ (instancetype)baseUnit { return [self hertz]; }
LINEAR(terahertz, @"THz", 1000000000000.0)
LINEAR(gigahertz, @"GHz", 1000000000.0)
LINEAR(megahertz, @"MHz", 1000000.0)
LINEAR(kilohertz, @"kHz", 1000.0)
LINEAR(hertz, @"Hz", 1.0)
LINEAR(millihertz, @"mHz", 0.001)
LINEAR(microhertz, @"µHz", 1e-06)
LINEAR(nanohertz, @"nHz", 1e-09)
LINEAR(framesPerSecond, @"FPS", 1.0)
@end

@implementation NSUnitFuelEfficiency
+ (instancetype)baseUnit { return [self litersPer100Kilometers]; }
RECIPROCAL(litersPer100Kilometers, @"L/100km", 1.0)
RECIPROCAL(milesPerImperialGallon, @"mpg", 282.481)
RECIPROCAL(milesPerGallon, @"mpg", 235.215)
@end

@implementation NSUnitIlluminance
+ (instancetype)baseUnit { return [self lux]; }
LINEAR(lux, @"lx", 1.0)
@end

@implementation NSUnitInformationStorage
+ (instancetype)baseUnit { return [self bits]; }
LINEAR(bytes, @"B", 8.0)
LINEAR(bits, @"bit", 1.0)
LINEAR(nibbles, @"nibble", 4.0)
LINEAR(yottabytes, @"YB", 8e+24)
LINEAR(zettabytes, @"ZB", 8e+21)
LINEAR(exabytes, @"EB", 8e+18)
LINEAR(petabytes, @"PB", 8000000000000000.0)
LINEAR(terabytes, @"TB", 8000000000000.0)
LINEAR(gigabytes, @"GB", 8000000000.0)
LINEAR(megabytes, @"MB", 8000000.0)
LINEAR(kilobytes, @"kB", 8000.0)
LINEAR(yottabits, @"Yb", 1e+24)
LINEAR(zettabits, @"Zb", 1e+21)
LINEAR(exabits, @"Eb", 1e+18)
LINEAR(petabits, @"Pb", 1000000000000000.0)
LINEAR(terabits, @"Tb", 1000000000000.0)
LINEAR(gigabits, @"Gb", 1000000000.0)
LINEAR(megabits, @"Mb", 1000000.0)
LINEAR(kilobits, @"kb", 1000.0)
LINEAR(yobibytes, @"YiB", 9.671406556917033e+24)
LINEAR(zebibytes, @"ZiB", 9.44473296573929e+21)
LINEAR(exbibytes, @"EiB", 9.223372036854776e+18)
LINEAR(pebibytes, @"PiB", 9007199254740992.0)
LINEAR(tebibytes, @"TiB", 8796093022208.0)
LINEAR(gibibytes, @"GiB", 8589934592.0)
LINEAR(mebibytes, @"MiB", 8388608.0)
LINEAR(kibibytes, @"KiB", 8192.0)
LINEAR(yobibits, @"Yib", 1.2089258196146292e+24)
LINEAR(zebibits, @"Zib", 1.1805916207174113e+21)
LINEAR(exbibits, @"Eib", 1.152921504606847e+18)
LINEAR(pebibits, @"Pib", 1125899906842624.0)
LINEAR(tebibits, @"Tib", 1099511627776.0)
LINEAR(gibibits, @"Gib", 1073741824.0)
LINEAR(mebibits, @"Mib", 1048576.0)
LINEAR(kibibits, @"Kib", 1024.0)
@end

@implementation NSUnitLength
+ (instancetype)baseUnit { return [self meters]; }
LINEAR(megameters, @"Mm", 1000000.0)
LINEAR(kilometers, @"km", 1000.0)
LINEAR(hectometers, @"hm", 100.0)
LINEAR(decameters, @"dam", 10.0)
LINEAR(meters, @"m", 1.0)
LINEAR(decimeters, @"dm", 0.1)
LINEAR(centimeters, @"cm", 0.01)
LINEAR(millimeters, @"mm", 0.001)
LINEAR(micrometers, @"µm", 1e-06)
LINEAR(nanometers, @"nm", 1e-09)
LINEAR(picometers, @"pm", 1e-12)
LINEAR(inches, @"in", 0.0254)
LINEAR(feet, @"ft", 0.3048)
LINEAR(yards, @"yd", 0.9144)
LINEAR(miles, @"mi", 1609.34)
LINEAR(scandinavianMiles, @"smi", 10000.0)
LINEAR(lightyears, @"ly", 9.461e+15)
LINEAR(nauticalMiles, @"NM", 1852.0)
LINEAR(fathoms, @"ftm", 1.8288)
LINEAR(furlongs, @"fur", 201.168)
LINEAR(astronomicalUnits, @"ua", 149600000000.0)
LINEAR(parsecs, @"pc", 3.086e+16)
@end

@implementation NSUnitMass
+ (instancetype)baseUnit { return [self kilograms]; }
LINEAR(kilograms, @"kg", 1.0)
LINEAR(grams, @"g", 0.001)
LINEAR(decigrams, @"dg", 0.0001)
LINEAR(centigrams, @"cg", 1e-05)
LINEAR(milligrams, @"mg", 1e-06)
LINEAR(micrograms, @"µg", 1e-09)
LINEAR(nanograms, @"ng", 1e-12)
LINEAR(picograms, @"pg", 1e-15)
LINEAR(ounces, @"oz", 0.0283495)
LINEAR(poundsMass, @"lb", 0.453592)
LINEAR(stones, @"st", 0.157473)
LINEAR(metricTons, @"t", 1000.0)
LINEAR(shortTons, @"ton", 907.185)
LINEAR(carats, @"ct", 0.0002)
LINEAR(ouncesTroy, @"oz t", 0.03110348)
LINEAR(slugs, @"slug", 14.5939)
@end

@implementation NSUnitPower
+ (instancetype)baseUnit { return [self watts]; }
LINEAR(terawatts, @"TW", 1000000000000.0)
LINEAR(gigawatts, @"GW", 1000000000.0)
LINEAR(megawatts, @"MW", 1000000.0)
LINEAR(kilowatts, @"kW", 1000.0)
LINEAR(watts, @"W", 1.0)
LINEAR(milliwatts, @"mW", 0.001)
LINEAR(microwatts, @"µW", 1e-06)
LINEAR(nanowatts, @"nW", 1e-09)
LINEAR(picowatts, @"pW", 1e-12)
LINEAR(femtowatts, @"fW", 1e-15)
LINEAR(horsepower, @"hp", 745.7)
@end

@implementation NSUnitPressure
+ (instancetype)baseUnit { return [self newtonsPerMetersSquared]; }
LINEAR(newtonsPerMetersSquared, @"N/m²", 1.0)
LINEAR(gigapascals, @"GPa", 1000000000.0)
LINEAR(megapascals, @"MPa", 1000000.0)
LINEAR(kilopascals, @"kPa", 1000.0)
LINEAR(hectopascals, @"hPa", 100.0)
LINEAR(inchesOfMercury, @"inHg", 3386.39)
LINEAR(bars, @"bar", 100000.0)
LINEAR(millibars, @"mbar", 100.0)
LINEAR(millimetersOfMercury, @"mmHg", 133.322)
LINEAR(poundsForcePerSquareInch, @"psi", 6894.76)
@end

@implementation NSUnitSpeed
+ (instancetype)baseUnit { return [self metersPerSecond]; }
LINEAR(metersPerSecond, @"m/s", 1.0)
LINEAR(kilometersPerHour, @"km/h", 0.277778)
LINEAR(milesPerHour, @"mph", 0.44704)
LINEAR(knots, @"kn", 0.514444)
@end

@implementation NSUnitTemperature
+ (instancetype)baseUnit { return [self kelvin]; }
LINEAR(kelvin, @"K", 1.0)
LINEAR(celsius, @"°C", 1.0 constant:273.15)
LINEAR(fahrenheit, @"°F", 0.55555555555556 constant:255.37222222222428)
@end

@implementation NSUnitVolume
+ (instancetype)baseUnit { return [self liters]; }
LINEAR(megaliters, @"ML", 1000000.0)
LINEAR(kiloliters, @"kL", 1000.0)
LINEAR(liters, @"L", 1.0)
LINEAR(deciliters, @"dl", 0.1)
LINEAR(centiliters, @"cL", 0.01)
LINEAR(milliliters, @"mL", 0.001)
LINEAR(cubicKilometers, @"km³", 1000000000000.0)
LINEAR(cubicMeters, @"m³", 1000.0)
LINEAR(cubicDecimeters, @"dm³", 1.0)
LINEAR(cubicCentimeters, @"cm³", 0.001)
LINEAR(cubicMillimeters, @"mm³", 1e-06)
LINEAR(cubicInches, @"in³", 0.0163871)
LINEAR(cubicFeet, @"ft³", 28.3168)
LINEAR(cubicYards, @"yd³", 764.555)
LINEAR(cubicMiles, @"mi³", 4168000000000.0)
LINEAR(acreFeet, @"af", 1233000.0)
LINEAR(bushels, @"bsh", 35.2391)
LINEAR(teaspoons, @"tsp", 0.00492892)
LINEAR(tablespoons, @"tbsp", 0.0147868)
LINEAR(fluidOunces, @"fl oz", 0.0295735)
LINEAR(cups, @"cup", 0.24)
LINEAR(pints, @"pt", 0.473176)
LINEAR(quarts, @"qt", 0.946353)
LINEAR(gallons, @"gal", 3.78541)
LINEAR(imperialTeaspoons, @"tsp Imperial", 0.00591939)
LINEAR(imperialTablespoons, @"tbsp Imperial", 0.0177582)
LINEAR(imperialFluidOunces, @"fl oz Imperial", 0.0284131)
LINEAR(imperialPints, @"pt Imperial", 0.568261)
LINEAR(imperialQuarts, @"qt Imperial", 1.13652)
LINEAR(imperialGallons, @"gal Imperial", 4.54609)
LINEAR(metricCups, @"metric cup Imperial", 0.25)
@end
