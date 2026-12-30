// Units and measurements: a value with a unit, converted through each
// dimension's base unit (metres, kilograms, seconds, kelvin, ...). The
// coefficients are Foundation's (a mile is 1609.34 metres), every unit of
// every dimension Foundation has. Plain Swift classes here (there is no
// NSUnit to bridge to).

@objc(NSUnitConverter)
open class UnitConverter: NSObject, @unchecked Sendable {
  public override init() { super.init() }
  @objc open func baseUnitValue(fromValue value: Double) -> Double { return value }
  @objc open func value(fromBaseUnitValue baseUnitValue: Double) -> Double { return baseUnitValue }
}

@objc(NSUnitConverterLinear)
public final class UnitConverterLinear: UnitConverter, @unchecked Sendable {
  @objc public let coefficient: Double
  @objc public let constant: Double
  @objc public init(coefficient: Double, constant: Double = 0) {
    self.coefficient = coefficient
    self.constant = constant
    super.init()
  }
  @objc(initWithCoefficient:) internal convenience init(_coefficient: Double) { self.init(coefficient: _coefficient, constant: 0) }
  @objc public override func baseUnitValue(fromValue value: Double) -> Double { return value * coefficient + constant }
  @objc public override func value(fromBaseUnitValue baseUnitValue: Double) -> Double {
    return (baseUnitValue - constant) / coefficient
  }
}

/// value = reciprocal / base value (fuel efficiency: miles per gallon
/// against litres per 100 km).
internal final class _UnitConverterReciprocal: UnitConverter, @unchecked Sendable {
  let reciprocal: Double
  init(reciprocal: Double) {
    self.reciprocal = reciprocal
    super.init()
  }
  override func baseUnitValue(fromValue value: Double) -> Double { return reciprocal / value }
  override func value(fromBaseUnitValue baseUnitValue: Double) -> Double { return reciprocal / baseUnitValue }
}

@objc(NSUnit)
open class Unit: NSObject, @unchecked Sendable {
  @objc public let symbol: String
  @objc public required init(symbol: String) {
    self.symbol = symbol
    super.init()
  }
  public override func isEqual(_ object: Any?) -> Bool {
    guard let other = object as? Unit, type(of: self) == type(of: other) else { return false }
    return _unitEqual(other)
  }
  open func _unitEqual(_ other: Unit) -> Bool { return symbol == other.symbol }
  public override var hash: Int { return symbol.hashValue }
}

@objc(NSDimension)
open class Dimension: Unit, @unchecked Sendable {
  @objc public let converter: UnitConverter
  @objc public required init(symbol: String, converter: UnitConverter) {
    self.converter = converter
    super.init(symbol: symbol)
  }
  public required init(symbol: String) {
    self.converter = UnitConverterLinear(coefficient: 1)
    super.init(symbol: symbol)
  }
  /// The unit everything in this dimension converts through.
  @objc open class func baseUnit() -> Self { fatalError("\(self) has no base unit") }
  open override func _unitEqual(_ other: Unit) -> Bool {
    guard let d = other as? Dimension, symbol == d.symbol else { return false }
    if let a = converter as? UnitConverterLinear, let b = d.converter as? UnitConverterLinear {
      return a.coefficient == b.coefficient && a.constant == b.constant
    }
    return converter === d.converter
  }
}

/// A unit of a dimension made from a symbol and a coefficient to its base.
private func linear<U: Dimension>(_ symbol: String, _ coefficient: Double, _ constant: Double = 0) -> U {
  return U(symbol: symbol, converter: UnitConverterLinear(coefficient: coefficient, constant: constant))
}

// The units of each dimension, with Foundation's symbols and coefficients
// (read from the Linux toolchain's Foundation).

@objc(NSUnitAcceleration) @objcMembers
public final class UnitAcceleration: Dimension, @unchecked Sendable {
  public override class func baseUnit() -> Self { return metersPerSecondSquared as! Self }
  public static let metersPerSecondSquared: UnitAcceleration = linear("m/s\u{B2}", 1.0)
  public static let gravity: UnitAcceleration = linear("g", 9.81)
}

@objc(NSUnitAngle) @objcMembers
public final class UnitAngle: Dimension, @unchecked Sendable {
  public override class func baseUnit() -> Self { return degrees as! Self }
  public static let degrees: UnitAngle = linear("\u{B0}", 1.0)
  public static let arcMinutes: UnitAngle = linear("\u{2B9}", 0.016666666666666666)
  public static let arcSeconds: UnitAngle = linear("\u{2B9}\u{2B9}", 0.0002777777777777778)
  public static let radians: UnitAngle = linear("rad", 57.29577951308232)
  public static let gradians: UnitAngle = linear("grad", 0.9)
  public static let revolutions: UnitAngle = linear("rev", 360.0)
}

@objc(NSUnitArea) @objcMembers
public final class UnitArea: Dimension, @unchecked Sendable {
  public override class func baseUnit() -> Self { return squareMeters as! Self }
  public static let squareMegameters: UnitArea = linear("Mm\u{B2}", 1000000000000.0)
  public static let squareKilometers: UnitArea = linear("km\u{B2}", 1000000.0)
  public static let squareMeters: UnitArea = linear("m\u{B2}", 1.0)
  public static let squareCentimeters: UnitArea = linear("cm\u{B2}", 0.0001)
  public static let squareMillimeters: UnitArea = linear("mm\u{B2}", 1e-06)
  public static let squareMicrometers: UnitArea = linear("\u{B5}m\u{B2}", 1e-12)
  public static let squareNanometers: UnitArea = linear("nm\u{B2}", 1e-18)
  public static let squareInches: UnitArea = linear("in\u{B2}", 0.00064516)
  public static let squareFeet: UnitArea = linear("ft\u{B2}", 0.092903)
  public static let squareYards: UnitArea = linear("yd\u{B2}", 0.836127)
  public static let squareMiles: UnitArea = linear("mi\u{B2}", 2590000.0)
  public static let acres: UnitArea = linear("ac", 4046.86)
  public static let ares: UnitArea = linear("a", 100.0)
  public static let hectares: UnitArea = linear("ha", 10000.0)
}

@objc(NSUnitConcentrationMass) @objcMembers
public final class UnitConcentrationMass: Dimension, @unchecked Sendable {
  public override class func baseUnit() -> Self { return gramsPerLiter as! Self }
  public static let gramsPerLiter: UnitConcentrationMass = linear("g/L", 1.0)
  public static let milligramsPerDeciliter: UnitConcentrationMass = linear("mg/dL", 0.01)
  public static func millimolesPerLiter(withGramsPerMole gramsPerMole: Double) -> UnitConcentrationMass {
    return linear("mmol/L", 18.0 * gramsPerMole)
  }
}

@objc(NSUnitDispersion) @objcMembers
public final class UnitDispersion: Dimension, @unchecked Sendable {
  public override class func baseUnit() -> Self { return partsPerMillion as! Self }
  public static let partsPerMillion: UnitDispersion = linear("ppm", 1.0)
}

@objc(NSUnitDuration) @objcMembers
public final class UnitDuration: Dimension, @unchecked Sendable {
  public override class func baseUnit() -> Self { return seconds as! Self }
  public static let hours: UnitDuration = linear("h", 3600.0)
  public static let minutes: UnitDuration = linear("m", 60.0)
  public static let seconds: UnitDuration = linear("s", 1.0)
  public static let milliseconds: UnitDuration = linear("ms", 0.001)
  public static let microseconds: UnitDuration = linear("\u{B5}s", 1e-06)
  public static let nanoseconds: UnitDuration = linear("ns", 1e-09)
  public static let picoseconds: UnitDuration = linear("ps", 1e-12)
}

@objc(NSUnitElectricCharge) @objcMembers
public final class UnitElectricCharge: Dimension, @unchecked Sendable {
  public override class func baseUnit() -> Self { return coulombs as! Self }
  public static let coulombs: UnitElectricCharge = linear("C", 1.0)
  public static let megaampereHours: UnitElectricCharge = linear("MAh", 3600000000.0)
  public static let kiloampereHours: UnitElectricCharge = linear("kAh", 3600000.0)
  public static let ampereHours: UnitElectricCharge = linear("Ah", 3600.0)
  public static let milliampereHours: UnitElectricCharge = linear("mAh", 3.6)
  public static let microampereHours: UnitElectricCharge = linear("\u{B5}Ah", 0.0036)
}

@objc(NSUnitElectricCurrent) @objcMembers
public final class UnitElectricCurrent: Dimension, @unchecked Sendable {
  public override class func baseUnit() -> Self { return amperes as! Self }
  public static let megaamperes: UnitElectricCurrent = linear("MA", 1000000.0)
  public static let kiloamperes: UnitElectricCurrent = linear("kA", 1000.0)
  public static let amperes: UnitElectricCurrent = linear("A", 1.0)
  public static let milliamperes: UnitElectricCurrent = linear("mA", 0.001)
  public static let microamperes: UnitElectricCurrent = linear("\u{B5}A", 1e-06)
}

@objc(NSUnitElectricPotentialDifference) @objcMembers
public final class UnitElectricPotentialDifference: Dimension, @unchecked Sendable {
  public override class func baseUnit() -> Self { return volts as! Self }
  public static let megavolts: UnitElectricPotentialDifference = linear("MV", 1000000.0)
  public static let kilovolts: UnitElectricPotentialDifference = linear("kV", 1000.0)
  public static let volts: UnitElectricPotentialDifference = linear("V", 1.0)
  public static let millivolts: UnitElectricPotentialDifference = linear("mV", 0.001)
  public static let microvolts: UnitElectricPotentialDifference = linear("\u{B5}V", 1e-06)
}

@objc(NSUnitElectricResistance) @objcMembers
public final class UnitElectricResistance: Dimension, @unchecked Sendable {
  public override class func baseUnit() -> Self { return ohms as! Self }
  public static let megaohms: UnitElectricResistance = linear("M\u{3A9}", 1000000.0)
  public static let kiloohms: UnitElectricResistance = linear("k\u{3A9}", 1000.0)
  public static let ohms: UnitElectricResistance = linear("\u{3A9}", 1.0)
  public static let milliohms: UnitElectricResistance = linear("m\u{3A9}", 0.001)
  public static let microohms: UnitElectricResistance = linear("\u{B5}\u{3A9}", 1e-06)
}

@objc(NSUnitEnergy) @objcMembers
public final class UnitEnergy: Dimension, @unchecked Sendable {
  public override class func baseUnit() -> Self { return joules as! Self }
  public static let kilojoules: UnitEnergy = linear("kJ", 1000.0)
  public static let joules: UnitEnergy = linear("J", 1.0)
  public static let kilocalories: UnitEnergy = linear("kCal", 4184.0)
  public static let calories: UnitEnergy = linear("cal", 4.184)
  public static let kilowattHours: UnitEnergy = linear("kWh", 3600000.0)
}

@objc(NSUnitFrequency) @objcMembers
public final class UnitFrequency: Dimension, @unchecked Sendable {
  public override class func baseUnit() -> Self { return hertz as! Self }
  public static let terahertz: UnitFrequency = linear("THz", 1000000000000.0)
  public static let gigahertz: UnitFrequency = linear("GHz", 1000000000.0)
  public static let megahertz: UnitFrequency = linear("MHz", 1000000.0)
  public static let kilohertz: UnitFrequency = linear("kHz", 1000.0)
  public static let hertz: UnitFrequency = linear("Hz", 1.0)
  public static let millihertz: UnitFrequency = linear("mHz", 0.001)
  public static let microhertz: UnitFrequency = linear("\u{B5}Hz", 1e-06)
  public static let nanohertz: UnitFrequency = linear("nHz", 1e-09)
  public static let framesPerSecond: UnitFrequency = linear("FPS", 1.0)
}

@objc(NSUnitFuelEfficiency) @objcMembers
public final class UnitFuelEfficiency: Dimension, @unchecked Sendable {
  public override class func baseUnit() -> Self { return litersPer100Kilometers as! Self }
  public static let litersPer100Kilometers: UnitFuelEfficiency = UnitFuelEfficiency(symbol: "L/100km", converter: _UnitConverterReciprocal(reciprocal: 1.0))
  public static let milesPerImperialGallon: UnitFuelEfficiency = UnitFuelEfficiency(symbol: "mpg", converter: _UnitConverterReciprocal(reciprocal: 282.481))
  public static let milesPerGallon: UnitFuelEfficiency = UnitFuelEfficiency(symbol: "mpg", converter: _UnitConverterReciprocal(reciprocal: 235.215))
}

@objc(NSUnitIlluminance) @objcMembers
public final class UnitIlluminance: Dimension, @unchecked Sendable {
  public override class func baseUnit() -> Self { return lux as! Self }
  public static let lux: UnitIlluminance = linear("lx", 1.0)
}

@objc(NSUnitInformationStorage) @objcMembers
public final class UnitInformationStorage: Dimension, @unchecked Sendable {
  public override class func baseUnit() -> Self { return bits as! Self }
  public static let bytes: UnitInformationStorage = linear("B", 8.0)
  public static let bits: UnitInformationStorage = linear("bit", 1.0)
  public static let nibbles: UnitInformationStorage = linear("nibble", 4.0)
  public static let yottabytes: UnitInformationStorage = linear("YB", 8e+24)
  public static let zettabytes: UnitInformationStorage = linear("ZB", 8e+21)
  public static let exabytes: UnitInformationStorage = linear("EB", 8e+18)
  public static let petabytes: UnitInformationStorage = linear("PB", 8000000000000000.0)
  public static let terabytes: UnitInformationStorage = linear("TB", 8000000000000.0)
  public static let gigabytes: UnitInformationStorage = linear("GB", 8000000000.0)
  public static let megabytes: UnitInformationStorage = linear("MB", 8000000.0)
  public static let kilobytes: UnitInformationStorage = linear("kB", 8000.0)
  public static let yottabits: UnitInformationStorage = linear("Yb", 1e+24)
  public static let zettabits: UnitInformationStorage = linear("Zb", 1e+21)
  public static let exabits: UnitInformationStorage = linear("Eb", 1e+18)
  public static let petabits: UnitInformationStorage = linear("Pb", 1000000000000000.0)
  public static let terabits: UnitInformationStorage = linear("Tb", 1000000000000.0)
  public static let gigabits: UnitInformationStorage = linear("Gb", 1000000000.0)
  public static let megabits: UnitInformationStorage = linear("Mb", 1000000.0)
  public static let kilobits: UnitInformationStorage = linear("kb", 1000.0)
  public static let yobibytes: UnitInformationStorage = linear("YiB", 9.671406556917033e+24)
  public static let zebibytes: UnitInformationStorage = linear("ZiB", 9.44473296573929e+21)
  public static let exbibytes: UnitInformationStorage = linear("EiB", 9.223372036854776e+18)
  public static let pebibytes: UnitInformationStorage = linear("PiB", 9007199254740992.0)
  public static let tebibytes: UnitInformationStorage = linear("TiB", 8796093022208.0)
  public static let gibibytes: UnitInformationStorage = linear("GiB", 8589934592.0)
  public static let mebibytes: UnitInformationStorage = linear("MiB", 8388608.0)
  public static let kibibytes: UnitInformationStorage = linear("KiB", 8192.0)
  public static let yobibits: UnitInformationStorage = linear("Yib", 1.2089258196146292e+24)
  public static let zebibits: UnitInformationStorage = linear("Zib", 1.1805916207174113e+21)
  public static let exbibits: UnitInformationStorage = linear("Eib", 1.152921504606847e+18)
  public static let pebibits: UnitInformationStorage = linear("Pib", 1125899906842624.0)
  public static let tebibits: UnitInformationStorage = linear("Tib", 1099511627776.0)
  public static let gibibits: UnitInformationStorage = linear("Gib", 1073741824.0)
  public static let mebibits: UnitInformationStorage = linear("Mib", 1048576.0)
  public static let kibibits: UnitInformationStorage = linear("Kib", 1024.0)
}

@objc(NSUnitLength) @objcMembers
public final class UnitLength: Dimension, @unchecked Sendable {
  public override class func baseUnit() -> Self { return meters as! Self }
  public static let megameters: UnitLength = linear("Mm", 1000000.0)
  public static let kilometers: UnitLength = linear("km", 1000.0)
  public static let hectometers: UnitLength = linear("hm", 100.0)
  public static let decameters: UnitLength = linear("dam", 10.0)
  public static let meters: UnitLength = linear("m", 1.0)
  public static let decimeters: UnitLength = linear("dm", 0.1)
  public static let centimeters: UnitLength = linear("cm", 0.01)
  public static let millimeters: UnitLength = linear("mm", 0.001)
  public static let micrometers: UnitLength = linear("\u{B5}m", 1e-06)
  public static let nanometers: UnitLength = linear("nm", 1e-09)
  public static let picometers: UnitLength = linear("pm", 1e-12)
  public static let inches: UnitLength = linear("in", 0.0254)
  public static let feet: UnitLength = linear("ft", 0.3048)
  public static let yards: UnitLength = linear("yd", 0.9144)
  public static let miles: UnitLength = linear("mi", 1609.34)
  public static let scandinavianMiles: UnitLength = linear("smi", 10000.0)
  public static let lightyears: UnitLength = linear("ly", 9.461e+15)
  public static let nauticalMiles: UnitLength = linear("NM", 1852.0)
  public static let fathoms: UnitLength = linear("ftm", 1.8288)
  public static let furlongs: UnitLength = linear("fur", 201.168)
  public static let astronomicalUnits: UnitLength = linear("ua", 149600000000.0)
  public static let parsecs: UnitLength = linear("pc", 3.086e+16)
}

@objc(NSUnitMass) @objcMembers
public final class UnitMass: Dimension, @unchecked Sendable {
  public override class func baseUnit() -> Self { return kilograms as! Self }
  public static let kilograms: UnitMass = linear("kg", 1.0)
  public static let grams: UnitMass = linear("g", 0.001)
  public static let decigrams: UnitMass = linear("dg", 0.0001)
  public static let centigrams: UnitMass = linear("cg", 1e-05)
  public static let milligrams: UnitMass = linear("mg", 1e-06)
  public static let micrograms: UnitMass = linear("\u{B5}g", 1e-09)
  public static let nanograms: UnitMass = linear("ng", 1e-12)
  public static let picograms: UnitMass = linear("pg", 1e-15)
  public static let ounces: UnitMass = linear("oz", 0.0283495)
  @objc(poundsMass) public static let pounds: UnitMass = linear("lb", 0.453592)
  public static let stones: UnitMass = linear("st", 0.157473)
  public static let metricTons: UnitMass = linear("t", 1000.0)
  public static let shortTons: UnitMass = linear("ton", 907.185)
  public static let carats: UnitMass = linear("ct", 0.0002)
  public static let ouncesTroy: UnitMass = linear("oz t", 0.03110348)
  public static let slugs: UnitMass = linear("slug", 14.5939)
}

@objc(NSUnitPower) @objcMembers
public final class UnitPower: Dimension, @unchecked Sendable {
  public override class func baseUnit() -> Self { return watts as! Self }
  public static let terawatts: UnitPower = linear("TW", 1000000000000.0)
  public static let gigawatts: UnitPower = linear("GW", 1000000000.0)
  public static let megawatts: UnitPower = linear("MW", 1000000.0)
  public static let kilowatts: UnitPower = linear("kW", 1000.0)
  public static let watts: UnitPower = linear("W", 1.0)
  public static let milliwatts: UnitPower = linear("mW", 0.001)
  public static let microwatts: UnitPower = linear("\u{B5}W", 1e-06)
  public static let nanowatts: UnitPower = linear("nW", 1e-09)
  public static let picowatts: UnitPower = linear("pW", 1e-12)
  public static let femtowatts: UnitPower = linear("fW", 1e-15)
  public static let horsepower: UnitPower = linear("hp", 745.7)
}

@objc(NSUnitPressure) @objcMembers
public final class UnitPressure: Dimension, @unchecked Sendable {
  public override class func baseUnit() -> Self { return newtonsPerMetersSquared as! Self }
  public static let newtonsPerMetersSquared: UnitPressure = linear("N/m\u{B2}", 1.0)
  public static let gigapascals: UnitPressure = linear("GPa", 1000000000.0)
  public static let megapascals: UnitPressure = linear("MPa", 1000000.0)
  public static let kilopascals: UnitPressure = linear("kPa", 1000.0)
  public static let hectopascals: UnitPressure = linear("hPa", 100.0)
  public static let inchesOfMercury: UnitPressure = linear("inHg", 3386.39)
  public static let bars: UnitPressure = linear("bar", 100000.0)
  public static let millibars: UnitPressure = linear("mbar", 100.0)
  public static let millimetersOfMercury: UnitPressure = linear("mmHg", 133.322)
  public static let poundsForcePerSquareInch: UnitPressure = linear("psi", 6894.76)
}

@objc(NSUnitSpeed) @objcMembers
public final class UnitSpeed: Dimension, @unchecked Sendable {
  public override class func baseUnit() -> Self { return metersPerSecond as! Self }
  public static let metersPerSecond: UnitSpeed = linear("m/s", 1.0)
  public static let kilometersPerHour: UnitSpeed = linear("km/h", 0.277778)
  public static let milesPerHour: UnitSpeed = linear("mph", 0.44704)
  public static let knots: UnitSpeed = linear("kn", 0.514444)
}

@objc(NSUnitTemperature) @objcMembers
public final class UnitTemperature: Dimension, @unchecked Sendable {
  public override class func baseUnit() -> Self { return kelvin as! Self }
  public static let kelvin: UnitTemperature = linear("K", 1.0)
  public static let celsius: UnitTemperature = linear("\u{B0}C", 1.0, 273.15)
  public static let fahrenheit: UnitTemperature = linear("\u{B0}F", 0.55555555555556, 255.37222222222428)
}

@objc(NSUnitVolume) @objcMembers
public final class UnitVolume: Dimension, @unchecked Sendable {
  public override class func baseUnit() -> Self { return liters as! Self }
  public static let megaliters: UnitVolume = linear("ML", 1000000.0)
  public static let kiloliters: UnitVolume = linear("kL", 1000.0)
  public static let liters: UnitVolume = linear("L", 1.0)
  public static let deciliters: UnitVolume = linear("dl", 0.1)
  public static let centiliters: UnitVolume = linear("cL", 0.01)
  public static let milliliters: UnitVolume = linear("mL", 0.001)
  public static let cubicKilometers: UnitVolume = linear("km\u{B3}", 1000000000000.0)
  public static let cubicMeters: UnitVolume = linear("m\u{B3}", 1000.0)
  public static let cubicDecimeters: UnitVolume = linear("dm\u{B3}", 1.0)
  public static let cubicCentimeters: UnitVolume = linear("cm\u{B3}", 0.001)
  public static let cubicMillimeters: UnitVolume = linear("mm\u{B3}", 1e-06)
  public static let cubicInches: UnitVolume = linear("in\u{B3}", 0.0163871)
  public static let cubicFeet: UnitVolume = linear("ft\u{B3}", 28.3168)
  public static let cubicYards: UnitVolume = linear("yd\u{B3}", 764.555)
  public static let cubicMiles: UnitVolume = linear("mi\u{B3}", 4168000000000.0)
  public static let acreFeet: UnitVolume = linear("af", 1233000.0)
  public static let bushels: UnitVolume = linear("bsh", 35.2391)
  public static let teaspoons: UnitVolume = linear("tsp", 0.00492892)
  public static let tablespoons: UnitVolume = linear("tbsp", 0.0147868)
  public static let fluidOunces: UnitVolume = linear("fl oz", 0.0295735)
  public static let cups: UnitVolume = linear("cup", 0.24)
  public static let pints: UnitVolume = linear("pt", 0.473176)
  public static let quarts: UnitVolume = linear("qt", 0.946353)
  public static let gallons: UnitVolume = linear("gal", 3.78541)
  public static let imperialTeaspoons: UnitVolume = linear("tsp Imperial", 0.00591939)
  public static let imperialTablespoons: UnitVolume = linear("tbsp Imperial", 0.0177582)
  public static let imperialFluidOunces: UnitVolume = linear("fl oz Imperial", 0.0284131)
  public static let imperialPints: UnitVolume = linear("pt Imperial", 0.568261)
  public static let imperialQuarts: UnitVolume = linear("qt Imperial", 1.13652)
  public static let imperialGallons: UnitVolume = linear("gal Imperial", 4.54609)
  public static let metricCups: UnitVolume = linear("metric cup Imperial", 0.25)
}
public struct Measurement<UnitType: Unit>: CustomStringConvertible, CustomDebugStringConvertible {
  public let unit: UnitType
  public var value: Double
  public init(value: Double, unit: UnitType) {
    self.value = value
    self.unit = unit
  }
  public var description: String { return "\(value) \(unit.symbol)" }
  public var debugDescription: String { return description }
}

extension Measurement where UnitType: Dimension {
  public func converted(to otherUnit: UnitType) -> Measurement<UnitType> {
    if unit.isEqual(otherUnit) { return Measurement(value: value, unit: otherUnit) }
    let base = unit.converter.baseUnitValue(fromValue: value)
    return Measurement(value: otherUnit.converter.value(fromBaseUnitValue: base), unit: otherUnit)
  }
  public mutating func convert(to otherUnit: UnitType) { self = converted(to: otherUnit) }
  @_silgen_name("$s10Foundation11MeasurementVAASo11NSDimensionCRbzrlE7convert2toyx_tF")
  public mutating func _objc_convert(to otherUnit: UnitType) {
    self = converted(to: otherUnit)
  }
  internal var _baseValue: Double { return unit.converter.baseUnitValue(fromValue: value) }

  public static func + (a: Measurement, b: Measurement) -> Measurement {
    if a.unit.isEqual(b.unit) { return Measurement(value: a.value + b.value, unit: a.unit) }
    let base = UnitType.baseUnit()
    return Measurement(value: a._baseValue + b._baseValue, unit: base)
  }
  public static func - (a: Measurement, b: Measurement) -> Measurement {
    if a.unit.isEqual(b.unit) { return Measurement(value: a.value - b.value, unit: a.unit) }
    let base = UnitType.baseUnit()
    return Measurement(value: a._baseValue - b._baseValue, unit: base)
  }
}

extension Measurement {
  public static func * (m: Measurement, k: Double) -> Measurement { return Measurement(value: m.value * k, unit: m.unit) }
  public static func * (k: Double, m: Measurement) -> Measurement { return Measurement(value: m.value * k, unit: m.unit) }
  public static func / (m: Measurement, k: Double) -> Measurement { return Measurement(value: m.value / k, unit: m.unit) }
}

extension Measurement: Equatable {
  public static func == (a: Measurement, b: Measurement) -> Bool {
    if a.unit.isEqual(b.unit) { return a.value == b.value }
    if let da = a.unit as? Dimension, let db = b.unit as? Dimension, type(of: da) == type(of: db) {
      return da.converter.baseUnitValue(fromValue: a.value) == db.converter.baseUnitValue(fromValue: b.value)
    }
    return false
  }
}

extension Measurement: Comparable where UnitType: Dimension {
  public static func < (a: Measurement, b: Measurement) -> Bool {
    if a.unit.isEqual(b.unit) { return a.value < b.value }
    return a._baseValue < b._baseValue
  }
}

extension Measurement: Hashable {
  public func hash(into hasher: inout Hasher) {
    if let d = unit as? Dimension { hasher.combine(d.converter.baseUnitValue(fromValue: value)) } else { hasher.combine(value) }
  }
}

extension Measurement: Sendable where UnitType: Sendable {}

extension Measurement: Codable {
  private enum CodingKeys: String, CodingKey { case value, unit }
  private enum UnitKeys: String, CodingKey { case symbol, converter }
  private enum LinearKeys: String, CodingKey { case coefficient, constant }
  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    let value = try c.decode(Double.self, forKey: .value)
    let u = try c.nestedContainer(keyedBy: UnitKeys.self, forKey: .unit)
    let symbol = try u.decode(String.self, forKey: .symbol)
    if let dim = UnitType.self as? Dimension.Type {
      let l = try u.nestedContainer(keyedBy: LinearKeys.self, forKey: .converter)
      let conv = UnitConverterLinear(coefficient: try l.decode(Double.self, forKey: .coefficient),
                                     constant: try l.decode(Double.self, forKey: .constant))
      self.init(value: value, unit: dim.init(symbol: symbol, converter: conv) as! UnitType)
    } else {
      self.init(value: value, unit: UnitType(symbol: symbol))
    }
  }
  public func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(value, forKey: .value)
    var u = c.nestedContainer(keyedBy: UnitKeys.self, forKey: .unit)
    try u.encode(unit.symbol, forKey: .symbol)
    if let d = unit as? Dimension, let l = d.converter as? UnitConverterLinear {
      var lc = u.nestedContainer(keyedBy: LinearKeys.self, forKey: .converter)
      try lc.encode(l.coefficient, forKey: .coefficient)
      try lc.encode(l.constant, forKey: .constant)
    }
  }
}

extension MeasurementFormatter {
  public func string<UnitType: Unit>(from measurement: Measurement<UnitType>) -> String {
    let num = numberFormatter.string(from: NSNumber(value: measurement.value)) ?? "\(measurement.value)"
    var sym = measurement.unit.symbol
    if unitOptions.contains(.temperatureWithoutUnit) && (sym == "\u{B0}C" || sym == "\u{B0}F") {
      sym = "\u{B0}"
    }
    return sym.isEmpty ? num : "\(num)\(sym)"
  }

  @_silgen_name("$sSo22NSMeasurementFormatterC10FoundationE6string4fromSSAC11MeasurementVyxG_tSo6NSUnitCRbzlF")
  public func _objc_string<UnitType: Unit>(from measurement: Measurement<UnitType>) -> String {
    return string(from: measurement)
  }
}
