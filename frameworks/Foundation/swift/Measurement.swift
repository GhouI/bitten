// Measurement: a value with a unit, converted through its dimension's base
// unit. The units themselves are NSUnit's classes (NSUnit.m).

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
    // (the base unit's own converter is not asked: that of L/100km would invert)
    if otherUnit.isEqual(type(of: unit).baseUnit()) { return Measurement(value: base, unit: otherUnit) }
    return Measurement(value: otherUnit.converter.value(fromBaseUnitValue: base), unit: otherUnit)
  }
  public mutating func convert(to otherUnit: UnitType) { self = converted(to: otherUnit) }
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
      self.init(value: value, unit: dim._bn_unit(withSymbol: symbol, converter: conv) as! UnitType)
    } else {
      self.init(value: value, unit: UnitType._bn_unit(withSymbol: symbol, converter: nil))
    }
  }
  public func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(value, forKey: .value)
    var u = c.nestedContainer(keyedBy: UnitKeys.self, forKey: .unit)
    try u.encode(unit.symbol, forKey: .symbol)
    if let d = unit as? Dimension {
      guard let l = d.converter as? UnitConverterLinear else {
        preconditionFailure("Cannot encode a UnitConverter that is not linear.")
      }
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
}
