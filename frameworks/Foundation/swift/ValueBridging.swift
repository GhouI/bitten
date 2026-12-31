// Calendar, DateComponents, Measurement, NSRange and Decimal as the
// Objective-C classes they stand for, and back.

extension Calendar.Identifier {
  /// Each identifier's name in NSCalendar.
  private static let _names: [(Calendar.Identifier, String)] = [
    (.gregorian, "gregorian"), (.buddhist, "buddhist"), (.chinese, "chinese"), (.coptic, "coptic"),
    (.ethiopicAmeteMihret, "ethiopic"), (.ethiopicAmeteAlem, "ethiopic-amete-alem"), (.hebrew, "hebrew"),
    (.iso8601, "iso8601"), (.indian, "indian"), (.islamic, "islamic"), (.islamicCivil, "islamic-civil"),
    (.japanese, "japanese"), (.persian, "persian"), (.republicOfChina, "roc"), (.islamicTabular, "islamic-tbla"),
    (.islamicUmmAlQura, "islamic-umalqura"),
  ]
  internal var _name: String { return Calendar.Identifier._names.first { $0.0 == self }!.1 }
  internal init?(_name: String) {
    guard let found = Calendar.Identifier._names.first(where: { $0.1 == _name }) else { return nil }
    self = found.0
  }
}

extension Calendar: ReferenceConvertible {
  public typealias ReferenceType = NSCalendar
  internal init(_reference c: NSCalendar) {
    self.init(identifier: Identifier(_name: c.calendarIdentifier) ?? .gregorian)
    timeZone = c.timeZone
    locale = c.locale
    if c.firstWeekday != firstWeekday { firstWeekday = c.firstWeekday }
    if c.minimumDaysInFirstWeek != minimumDaysInFirstWeek { minimumDaysInFirstWeek = c.minimumDaysInFirstWeek }
  }
  public func _bridgeToObjectiveC() -> NSCalendar {
    let c = NSCalendar(calendarIdentifier: identifier._name)!
    c.timeZone = timeZone
    c.locale = locale
    if c.firstWeekday != firstWeekday { c.firstWeekday = firstWeekday }
    if c.minimumDaysInFirstWeek != minimumDaysInFirstWeek { c.minimumDaysInFirstWeek = minimumDaysInFirstWeek }
    return c
  }
  public static func _forceBridgeFromObjectiveC(_ input: NSCalendar, result: inout Calendar?) { result = Calendar(_reference: input) }
  @discardableResult
  public static func _conditionallyBridgeFromObjectiveC(_ input: NSCalendar, result: inout Calendar?) -> Bool {
    result = Calendar(_reference: input)
    return true
  }
  public static func _unconditionallyBridgeFromObjectiveC(_ source: NSCalendar?) -> Calendar {
    return source.map { Calendar(_reference: $0) } ?? Calendar.current
  }
}

extension DateComponents: ReferenceConvertible {
  public typealias ReferenceType = NSDateComponents
  private static let _numbers: [(WritableKeyPath<DateComponents, Int?>, ReferenceWritableKeyPath<NSDateComponents, Int>)] = [
    (\.era, \.era), (\.year, \.year), (\.month, \.month), (\.day, \.day), (\.hour, \.hour), (\.minute, \.minute),
    (\.second, \.second), (\.nanosecond, \.nanosecond), (\.weekday, \.weekday), (\.weekdayOrdinal, \.weekdayOrdinal),
    (\.quarter, \.quarter), (\.weekOfMonth, \.weekOfMonth), (\.weekOfYear, \.weekOfYear),
    (\.yearForWeekOfYear, \.yearForWeekOfYear), (\.dayOfYear, \.dayOfYear),
  ]
  internal init(_reference c: NSDateComponents) {
    self.init()
    calendar = c.calendar.map { Calendar._unconditionallyBridgeFromObjectiveC($0) }
    timeZone = c.timeZone
    for (mine, theirs) in DateComponents._numbers where c[keyPath: theirs] != NSDateComponentUndefined {
      self[keyPath: mine] = c[keyPath: theirs]
    }
    if c.isLeapMonth { isLeapMonth = true }
  }
  public func _bridgeToObjectiveC() -> NSDateComponents {
    let c = NSDateComponents()
    c.calendar = calendar?._bridgeToObjectiveC()
    c.timeZone = timeZone
    for (mine, theirs) in DateComponents._numbers { if let v = self[keyPath: mine] { c[keyPath: theirs] = v } }
    if let leap = isLeapMonth { c.isLeapMonth = leap }
    return c
  }
  public static func _forceBridgeFromObjectiveC(_ input: NSDateComponents, result: inout DateComponents?) {
    result = DateComponents(_reference: input)
  }
  @discardableResult
  public static func _conditionallyBridgeFromObjectiveC(_ input: NSDateComponents, result: inout DateComponents?) -> Bool {
    result = DateComponents(_reference: input)
    return true
  }
  public static func _unconditionallyBridgeFromObjectiveC(_ source: NSDateComponents?) -> DateComponents {
    return source.map { DateComponents(_reference: $0) } ?? DateComponents()
  }
  public var debugDescription: String { return description }
}

extension Measurement: _ObjectiveCBridgeable {
  public typealias _ObjectiveCType = NSMeasurement
  public func _bridgeToObjectiveC() -> NSMeasurement { return NSMeasurement(doubleValue: value, unit: unit) }
  public static func _forceBridgeFromObjectiveC(_ source: NSMeasurement, result: inout Measurement?) {
    result = _unconditionallyBridgeFromObjectiveC(source)
  }
  @discardableResult
  public static func _conditionallyBridgeFromObjectiveC(_ source: NSMeasurement, result: inout Measurement?) -> Bool {
    result = (source.unit as? UnitType).map { Measurement(value: source.doubleValue, unit: $0) }
    return result != nil
  }
  public static func _unconditionallyBridgeFromObjectiveC(_ source: NSMeasurement?) -> Measurement {
    guard let source, let unit = source.unit as? UnitType else { fatalError("NSMeasurement has no \(UnitType.self)") }
    return Measurement(value: source.doubleValue, unit: unit)
  }
}

extension NSRange: _ObjectiveCBridgeable {
  public typealias _ObjectiveCType = NSValue
  public func _bridgeToObjectiveC() -> NSValue { return NSValue(range: self) }
  public static func _forceBridgeFromObjectiveC(_ x: NSValue, result: inout NSRange?) { result = x.rangeValue }
  @discardableResult
  public static func _conditionallyBridgeFromObjectiveC(_ x: NSValue, result: inout NSRange?) -> Bool {
    let type = String(cString: x.objCType)
    guard type.hasPrefix("{_NSRange=") || type.hasPrefix("{NSRange=") else {
      result = nil
      return false
    }
    result = x.rangeValue
    return true
  }
  public static func _unconditionallyBridgeFromObjectiveC(_ source: NSValue?) -> NSRange { return source?.rangeValue ?? NSRange() }
}
extension NSRange: Codable {
  public init(from decoder: Decoder) throws {
    var c = try decoder.unkeyedContainer()
    let location = try c.decode(Int.self)
    self.init(location: location, length: try c.decode(Int.self))
  }
  public func encode(to encoder: Encoder) throws {
    var c = encoder.unkeyedContainer()
    try c.encode(location)
    try c.encode(length)
  }
}

extension Decimal: _ObjectiveCBridgeable {
  public typealias _ObjectiveCType = NSDecimalNumber
  public func _bridgeToObjectiveC() -> NSDecimalNumber { return NSDecimalNumber(decimal: self) }
  public static func _forceBridgeFromObjectiveC(_ x: NSDecimalNumber, result: inout Decimal?) { result = x.decimalValue }
  @discardableResult
  public static func _conditionallyBridgeFromObjectiveC(_ x: NSDecimalNumber, result: inout Decimal?) -> Bool {
    result = x.decimalValue
    return true
  }
  public static func _unconditionallyBridgeFromObjectiveC(_ source: NSDecimalNumber?) -> Decimal { return source?.decimalValue ?? Decimal(0) }
}
