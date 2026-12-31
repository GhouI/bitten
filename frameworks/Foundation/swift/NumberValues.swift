// Numbers from an NSNumber: `truncating:` keeps what fits, `exactly:` gives
// nil when the value would change.

import CoreGraphics

extension Int {
  @available(swift, deprecated: 4, renamed: "init(truncating:)")
  public init(_ number: __shared NSNumber) { self = number.intValue }
  public init(truncating number: __shared NSNumber) { self = number.intValue }
  public init?(exactly number: __shared NSNumber) {
    let v = number.intValue
    guard NSNumber(value: v).isEqual(number) else { return nil }
    self = v
  }
}
extension UInt {
  @available(swift, deprecated: 4, renamed: "init(truncating:)")
  public init(_ number: __shared NSNumber) { self = number.uintValue }
  public init(truncating number: __shared NSNumber) { self = number.uintValue }
  public init?(exactly number: __shared NSNumber) {
    let v = number.uintValue
    guard NSNumber(value: v).isEqual(number) else { return nil }
    self = v
  }
}
extension Int8 {
  @available(swift, deprecated: 4, renamed: "init(truncating:)")
  public init(_ number: __shared NSNumber) { self = number.int8Value }
  public init(truncating number: __shared NSNumber) { self = number.int8Value }
  public init?(exactly number: __shared NSNumber) {
    let v = number.int8Value
    guard NSNumber(value: v).isEqual(number) else { return nil }
    self = v
  }
}
extension UInt8 {
  @available(swift, deprecated: 4, renamed: "init(truncating:)")
  public init(_ number: __shared NSNumber) { self = number.uint8Value }
  public init(truncating number: __shared NSNumber) { self = number.uint8Value }
  public init?(exactly number: __shared NSNumber) {
    let v = number.uint8Value
    guard NSNumber(value: v).isEqual(number) else { return nil }
    self = v
  }
}
extension Int16 {
  @available(swift, deprecated: 4, renamed: "init(truncating:)")
  public init(_ number: __shared NSNumber) { self = number.int16Value }
  public init(truncating number: __shared NSNumber) { self = number.int16Value }
  public init?(exactly number: __shared NSNumber) {
    let v = number.int16Value
    guard NSNumber(value: v).isEqual(number) else { return nil }
    self = v
  }
}
extension UInt16 {
  @available(swift, deprecated: 4, renamed: "init(truncating:)")
  public init(_ number: __shared NSNumber) { self = number.uint16Value }
  public init(truncating number: __shared NSNumber) { self = number.uint16Value }
  public init?(exactly number: __shared NSNumber) {
    let v = number.uint16Value
    guard NSNumber(value: v).isEqual(number) else { return nil }
    self = v
  }
}
extension Int32 {
  @available(swift, deprecated: 4, renamed: "init(truncating:)")
  public init(_ number: __shared NSNumber) { self = number.int32Value }
  public init(truncating number: __shared NSNumber) { self = number.int32Value }
  public init?(exactly number: __shared NSNumber) {
    let v = number.int32Value
    guard NSNumber(value: v).isEqual(number) else { return nil }
    self = v
  }
}
extension UInt32 {
  @available(swift, deprecated: 4, renamed: "init(truncating:)")
  public init(_ number: __shared NSNumber) { self = number.uint32Value }
  public init(truncating number: __shared NSNumber) { self = number.uint32Value }
  public init?(exactly number: __shared NSNumber) {
    let v = number.uint32Value
    guard NSNumber(value: v).isEqual(number) else { return nil }
    self = v
  }
}
extension Int64 {
  @available(swift, deprecated: 4, renamed: "init(truncating:)")
  public init(_ number: __shared NSNumber) { self = number.int64Value }
  public init(truncating number: __shared NSNumber) { self = number.int64Value }
  public init?(exactly number: __shared NSNumber) {
    let v = number.int64Value
    guard NSNumber(value: v).isEqual(number) else { return nil }
    self = v
  }
}
extension UInt64 {
  @available(swift, deprecated: 4, renamed: "init(truncating:)")
  public init(_ number: __shared NSNumber) { self = number.uint64Value }
  public init(truncating number: __shared NSNumber) { self = number.uint64Value }
  public init?(exactly number: __shared NSNumber) {
    let v = number.uint64Value
    guard NSNumber(value: v).isEqual(number) else { return nil }
    self = v
  }
}
extension Float {
  @available(swift, deprecated: 4, renamed: "init(truncating:)")
  public init(_ number: __shared NSNumber) { self = number.floatValue }
  public init(truncating number: __shared NSNumber) { self = number.floatValue }
  public init?(exactly number: __shared NSNumber) {
    let v = number.floatValue
    guard v.isNaN || Double(v) == number.doubleValue else { return nil }
    self = v
  }
}
extension Double {
  @available(swift, deprecated: 4, renamed: "init(truncating:)")
  public init(_ number: __shared NSNumber) { self = number.doubleValue }
  public init(truncating number: __shared NSNumber) { self = number.doubleValue }
  public init?(exactly number: __shared NSNumber) {
    let v = number.doubleValue
    guard NSNumber(value: v).isEqual(number) || v.isNaN else { return nil }
    self = v
  }
}
extension Bool {
  @available(swift, deprecated: 4, renamed: "init(truncating:)")
  public init(_ number: __shared NSNumber) { self = number.boolValue }
  public init(truncating number: __shared NSNumber) { self = number.boolValue }
  public init?(exactly number: __shared NSNumber) {
    if number == NSNumber(value: true) || number == NSNumber(value: 1) { self = true } else if number == NSNumber(value: false)
      || number == NSNumber(value: 0) { self = false } else { return nil }
  }
}
extension CGFloat {
  @available(swift, deprecated: 4, renamed: "init(truncating:)")
  public init(_ number: __shared NSNumber) { self = CGFloat(number.doubleValue) }
  public init(truncating number: __shared NSNumber) { self = CGFloat(number.doubleValue) }
  public init?(exactly number: __shared NSNumber) {
    guard let v = Double(exactly: number) else { return nil }
    self = CGFloat(v)
  }
}
