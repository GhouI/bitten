/* Units and measurements. */
#pragma clang assume_nonnull begin

NS_SWIFT_NAME(UnitConverter)
@interface NSUnitConverter : NSObject
- (double)baseUnitValueFromValue:(double)value;
- (double)valueFromBaseUnitValue:(double)baseUnitValue;
@end
NS_SWIFT_NAME(UnitConverterLinear)
@interface NSUnitConverterLinear : NSUnitConverter <NSSecureCoding>
@property (readonly) double coefficient;
@property (readonly) double constant;
- (instancetype)initWithCoefficient:(double)coefficient;
- (instancetype)initWithCoefficient:(double)coefficient constant:(double)constant;
@end
NS_SWIFT_NAME(Unit)
@interface NSUnit : NSObject <NSCopying, NSSecureCoding>
@property (readonly, copy) NSString *symbol;
- (instancetype)initWithSymbol:(NSString *)symbol;
/* The unit written down in a coded measurement. */
+ (instancetype)_bn_unitWithSymbol:(NSString *)symbol converter:(nullable NSUnitConverter *)converter;
@end
NS_SWIFT_NAME(Dimension)
@interface NSDimension : NSUnit
@property (readonly, copy) NSUnitConverter *converter;
- (instancetype)initWithSymbol:(NSString *)symbol converter:(NSUnitConverter *)converter;
/* The unit everything in the dimension converts through. */
+ (instancetype)baseUnit;
@end

NS_SWIFT_NAME(UnitAcceleration)
@interface NSUnitAcceleration : NSDimension
@property (class, readonly, copy) NSUnitAcceleration *metersPerSecondSquared, *gravity;
@end
NS_SWIFT_NAME(UnitAngle)
@interface NSUnitAngle : NSDimension
@property (class, readonly, copy) NSUnitAngle *degrees, *arcMinutes, *arcSeconds, *radians, *gradians, *revolutions;
@end
NS_SWIFT_NAME(UnitArea)
@interface NSUnitArea : NSDimension
@property (class, readonly, copy) NSUnitArea *squareMegameters, *squareKilometers, *squareMeters, *squareCentimeters,
    *squareMillimeters, *squareMicrometers, *squareNanometers, *squareInches, *squareFeet, *squareYards, *squareMiles, *acres,
    *ares, *hectares;
@end
NS_SWIFT_NAME(UnitConcentrationMass)
@interface NSUnitConcentrationMass : NSDimension
@property (class, readonly, copy) NSUnitConcentrationMass *gramsPerLiter, *milligramsPerDeciliter;
+ (NSUnitConcentrationMass *)millimolesPerLiterWithGramsPerMole:(double)gramsPerMole;
@end
NS_SWIFT_NAME(UnitDispersion)
@interface NSUnitDispersion : NSDimension
@property (class, readonly, copy) NSUnitDispersion *partsPerMillion;
@end
NS_SWIFT_NAME(UnitDuration)
@interface NSUnitDuration : NSDimension
@property (class, readonly, copy) NSUnitDuration *hours, *minutes, *seconds, *milliseconds, *microseconds, *nanoseconds,
    *picoseconds;
@end
NS_SWIFT_NAME(UnitElectricCharge)
@interface NSUnitElectricCharge : NSDimension
@property (class, readonly, copy) NSUnitElectricCharge *coulombs, *megaampereHours, *kiloampereHours, *ampereHours,
    *milliampereHours, *microampereHours;
@end
NS_SWIFT_NAME(UnitElectricCurrent)
@interface NSUnitElectricCurrent : NSDimension
@property (class, readonly, copy) NSUnitElectricCurrent *megaamperes, *kiloamperes, *amperes, *milliamperes, *microamperes;
@end
NS_SWIFT_NAME(UnitElectricPotentialDifference)
@interface NSUnitElectricPotentialDifference : NSDimension
@property (class, readonly, copy) NSUnitElectricPotentialDifference *megavolts, *kilovolts, *volts, *millivolts, *microvolts;
@end
NS_SWIFT_NAME(UnitElectricResistance)
@interface NSUnitElectricResistance : NSDimension
@property (class, readonly, copy) NSUnitElectricResistance *megaohms, *kiloohms, *ohms, *milliohms, *microohms;
@end
NS_SWIFT_NAME(UnitEnergy)
@interface NSUnitEnergy : NSDimension
@property (class, readonly, copy) NSUnitEnergy *kilojoules, *joules, *kilocalories, *calories, *kilowattHours;
@end
NS_SWIFT_NAME(UnitFrequency)
@interface NSUnitFrequency : NSDimension
@property (class, readonly, copy) NSUnitFrequency *terahertz, *gigahertz, *megahertz, *kilohertz, *hertz, *millihertz,
    *microhertz, *nanohertz, *framesPerSecond;
@end
NS_SWIFT_NAME(UnitFuelEfficiency)
@interface NSUnitFuelEfficiency : NSDimension
@property (class, readonly, copy) NSUnitFuelEfficiency *litersPer100Kilometers, *milesPerImperialGallon, *milesPerGallon;
@end
NS_SWIFT_NAME(UnitIlluminance)
@interface NSUnitIlluminance : NSDimension
@property (class, readonly, copy) NSUnitIlluminance *lux;
@end
NS_SWIFT_NAME(UnitInformationStorage)
@interface NSUnitInformationStorage : NSDimension
@property (class, readonly, copy) NSUnitInformationStorage *bytes, *bits, *nibbles, *yottabytes, *zettabytes, *exabytes,
    *petabytes, *terabytes, *gigabytes, *megabytes, *kilobytes, *yottabits, *zettabits, *exabits, *petabits, *terabits,
    *gigabits, *megabits, *kilobits, *yobibytes, *zebibytes, *exbibytes, *pebibytes, *tebibytes, *gibibytes, *mebibytes,
    *kibibytes, *yobibits, *zebibits, *exbibits, *pebibits, *tebibits, *gibibits, *mebibits, *kibibits;
@end
NS_SWIFT_NAME(UnitLength)
@interface NSUnitLength : NSDimension
@property (class, readonly, copy) NSUnitLength *megameters, *kilometers, *hectometers, *decameters, *meters, *decimeters,
    *centimeters, *millimeters, *micrometers, *nanometers, *picometers, *inches, *feet, *yards, *miles, *scandinavianMiles,
    *lightyears, *nauticalMiles, *fathoms, *furlongs, *astronomicalUnits, *parsecs;
@end
NS_SWIFT_NAME(UnitMass)
@interface NSUnitMass : NSDimension
@property (class, readonly, copy) NSUnitMass *kilograms, *grams, *decigrams, *centigrams, *milligrams, *micrograms, *nanograms,
    *picograms, *ounces, *stones, *metricTons, *shortTons, *carats, *ouncesTroy, *slugs;
@property (class, readonly, copy) NSUnitMass *poundsMass NS_SWIFT_NAME(pounds);
@end
NS_SWIFT_NAME(UnitPower)
@interface NSUnitPower : NSDimension
@property (class, readonly, copy) NSUnitPower *terawatts, *gigawatts, *megawatts, *kilowatts, *watts, *milliwatts, *microwatts,
    *nanowatts, *picowatts, *femtowatts, *horsepower;
@end
NS_SWIFT_NAME(UnitPressure)
@interface NSUnitPressure : NSDimension
@property (class, readonly, copy) NSUnitPressure *newtonsPerMetersSquared, *gigapascals, *megapascals, *kilopascals,
    *hectopascals, *inchesOfMercury, *bars, *millibars, *millimetersOfMercury, *poundsForcePerSquareInch;
@end
NS_SWIFT_NAME(UnitSpeed)
@interface NSUnitSpeed : NSDimension
@property (class, readonly, copy) NSUnitSpeed *metersPerSecond, *kilometersPerHour, *milesPerHour, *knots;
@end
NS_SWIFT_NAME(UnitTemperature)
@interface NSUnitTemperature : NSDimension
@property (class, readonly, copy) NSUnitTemperature *kelvin, *celsius, *fahrenheit;
@end
NS_SWIFT_NAME(UnitVolume)
@interface NSUnitVolume : NSDimension
@property (class, readonly, copy) NSUnitVolume *megaliters, *kiloliters, *liters, *deciliters, *centiliters, *milliliters,
    *cubicKilometers, *cubicMeters, *cubicDecimeters, *cubicCentimeters, *cubicMillimeters, *cubicInches, *cubicFeet,
    *cubicYards, *cubicMiles, *acreFeet, *bushels, *teaspoons, *tablespoons, *fluidOunces, *cups, *pints, *quarts, *gallons,
    *imperialTeaspoons, *imperialTablespoons, *imperialFluidOunces, *imperialPints, *imperialQuarts, *imperialGallons,
    *metricCups;
@end

NS_SWIFT_NAME(NSMeasurement)
@interface NSMeasurement : NSObject <NSCopying, NSSecureCoding>
@property (readonly) double doubleValue;
@property (readonly, copy) NSUnit *unit;
- (instancetype)initWithDoubleValue:(double)doubleValue unit:(NSUnit *)unit;
- (BOOL)canBeConvertedToUnit:(NSUnit *)unit;
- (NSMeasurement *)measurementByConvertingToUnit:(NSUnit *)unit;
- (NSMeasurement *)measurementByAddingMeasurement:(NSMeasurement *)measurement;
- (NSMeasurement *)measurementBySubtractingMeasurement:(NSMeasurement *)measurement;
@end
#pragma clang assume_nonnull end
