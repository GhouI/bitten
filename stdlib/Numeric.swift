// The numeric protocol tower. Requirements are added as the types they
// mention exist: BinaryInteger will gain CustomStringConvertible
// and `words`; FixedWidthInteger will gain
// LosslessStringConvertible. Programs reach requirements through dispatch
// thunks and method descriptors, so adding requirements later is harmless.

public protocol AdditiveArithmetic: Equatable {
  static var zero: Self { get }
  static func + (lhs: Self, rhs: Self) -> Self
  static func += (lhs: inout Self, rhs: Self)
  static func - (lhs: Self, rhs: Self) -> Self
  static func -= (lhs: inout Self, rhs: Self)
}
extension AdditiveArithmetic where Self: ExpressibleByIntegerLiteral {
  @inlinable public static var zero: Self { return 0 }
}
extension AdditiveArithmetic {
  @_transparent public static prefix func + (x: Self) -> Self { return x }
}

public protocol Numeric: AdditiveArithmetic, ExpressibleByIntegerLiteral {
  init?<T>(exactly source: T) where T: BinaryInteger
  associatedtype Magnitude: Comparable, Numeric
  var magnitude: Magnitude { get }
  static func * (lhs: Self, rhs: Self) -> Self
  static func *= (lhs: inout Self, rhs: Self)
}

public protocol SignedNumeric: Numeric {
  static prefix func - (operand: Self) -> Self
  mutating func negate()
}
extension SignedNumeric {
  @_transparent public static prefix func - (operand: Self) -> Self {
    var result = operand
    result.negate()
    return result
  }
  @_transparent public mutating func negate() { self = 0 - self }
}

public protocol Strideable<Stride>: Comparable {
  associatedtype Stride: Comparable, SignedNumeric
  func distance(to other: Self) -> Stride
  func advanced(by n: Stride) -> Self
  static func _step(after current: (index: Int?, value: Self), from start: Self, by distance: Self.Stride)
    -> (index: Int?, value: Self)
}
extension Strideable {
  @inlinable
  public static func _step(after current: (index: Int?, value: Self), from start: Self, by distance: Self.Stride)
    -> (index: Int?, value: Self) {
    return (nil, current.value.advanced(by: distance))
  }
}

public protocol BinaryInteger: Hashable, Numeric, CustomStringConvertible, Strideable
where Magnitude: BinaryInteger, Magnitude.Magnitude == Magnitude {
  static var isSigned: Bool { get }
  init?<T>(exactly source: T) where T: BinaryFloatingPoint
  init<T>(_ source: T) where T: BinaryFloatingPoint
  init<T>(_ source: T) where T: BinaryInteger
  init<T>(truncatingIfNeeded source: T) where T: BinaryInteger
  init<T>(clamping source: T) where T: BinaryInteger
  associatedtype Words: RandomAccessCollection where Words.Element == UInt, Words.Index == Int
  var words: Words { get }
  var _lowWord: UInt { get }
  var bitWidth: Int { get }
  func _binaryLogarithm() -> Int
  var trailingZeroBitCount: Int { get }
  static func / (lhs: Self, rhs: Self) -> Self
  static func /= (lhs: inout Self, rhs: Self)
  static func % (lhs: Self, rhs: Self) -> Self
  static func %= (lhs: inout Self, rhs: Self)
  override static func + (lhs: Self, rhs: Self) -> Self
  override static func += (lhs: inout Self, rhs: Self)
  override static func - (lhs: Self, rhs: Self) -> Self
  override static func -= (lhs: inout Self, rhs: Self)
  override static func * (lhs: Self, rhs: Self) -> Self
  override static func *= (lhs: inout Self, rhs: Self)
  static prefix func ~ (x: Self) -> Self
  static func & (lhs: Self, rhs: Self) -> Self
  static func &= (lhs: inout Self, rhs: Self)
  static func | (lhs: Self, rhs: Self) -> Self
  static func |= (lhs: inout Self, rhs: Self)
  static func ^ (lhs: Self, rhs: Self) -> Self
  static func ^= (lhs: inout Self, rhs: Self)
  static func >> <RHS: BinaryInteger>(lhs: Self, rhs: RHS) -> Self
  static func >>= <RHS: BinaryInteger>(lhs: inout Self, rhs: RHS)
  static func << <RHS: BinaryInteger>(lhs: Self, rhs: RHS) -> Self
  static func <<= <RHS: BinaryInteger>(lhs: inout Self, rhs: RHS)
  func quotientAndRemainder(dividingBy rhs: Self) -> (quotient: Self, remainder: Self)
  func isMultiple(of other: Self) -> Bool
  func signum() -> Self
}

extension BinaryInteger {
  @inlinable public var _lowWord: UInt { return words.first ?? 0 }
  /// Word i of the value written out to any width.
  @inlinable internal func _word(_ i: Int) -> UInt {
    let w = words
    if i < w.count { return w[w.index(w.startIndex, offsetBy: i)] }
    return Self.isSigned && self < (0 as Self) ? ~0 : 0
  }
  /// This and another value of the same sign compared from the top word.
  @inlinable internal func _isLess<Other: BinaryInteger>(than other: Other, orEqual equal: Bool) -> Bool {
    var i = Swift.max(bitWidth, other.bitWidth) / 64 + 1
    while i >= 0 {
      let a = _word(i), b = other._word(i)
      if a != b { return a < b }
      i -= 1
    }
    return equal
  }
  @inlinable public init() { self = 0 }
  @inlinable
  public func quotientAndRemainder(dividingBy rhs: Self) -> (quotient: Self, remainder: Self) {
    return (self / rhs, self % rhs)
  }
  @inlinable public func isMultiple(of other: Self) -> Bool {
    if other == 0 { return self == 0 }
    return self % other == 0
  }
  @inlinable public func signum() -> Self {
    if self < (0 as Self) { return -1 as Self }
    return self == (0 as Self) ? 0 : 1
  }
  @inlinable public func _binaryLogarithm() -> Int {
    var n = self
    var r = -1
    while n != (0 as Self) { n = n >> (1 as Int); r += 1 }
    return r
  }
  @inlinable public static func >>= <RHS: BinaryInteger>(lhs: inout Self, rhs: RHS) { lhs = lhs >> rhs }
  @inlinable public static func <<= <RHS: BinaryInteger>(lhs: inout Self, rhs: RHS) { lhs = lhs << rhs }
  @inlinable public static func != <Other: BinaryInteger>(lhs: Self, rhs: Other) -> Bool { return !(lhs == rhs) }

  // Comparisons across integer types, as the standard library offers them.
  @inlinable public static func == <Other: BinaryInteger>(lhs: Self, rhs: Other) -> Bool {
    let ln = lhs < (0 as Self), rn = rhs < (0 as Other)
    if ln != rn { return false }
    if lhs.bitWidth > 64 || rhs.bitWidth > 64 {
      return !lhs._isLess(than: rhs, orEqual: false) && lhs._isLess(than: rhs, orEqual: true)
    }
    return lhs._lowWord == rhs._lowWord
  }
  @inlinable public static func < <Other: BinaryInteger>(lhs: Self, rhs: Other) -> Bool {
    let ln = lhs < (0 as Self), rn = rhs < (0 as Other)
    if ln != rn { return ln }
    if lhs.bitWidth > 64 || rhs.bitWidth > 64 { return lhs._isLess(than: rhs, orEqual: false) }
    return lhs._lowWord < rhs._lowWord
  }
  @inlinable public static func > <Other: BinaryInteger>(lhs: Self, rhs: Other) -> Bool { return rhs < lhs }
  @inlinable public static func <= <Other: BinaryInteger>(lhs: Self, rhs: Other) -> Bool { return !(rhs < lhs) }
  @inlinable public static func >= <Other: BinaryInteger>(lhs: Self, rhs: Other) -> Bool { return !(lhs < rhs) }
}

public protocol FixedWidthInteger: BinaryInteger, LosslessStringConvertible
where Magnitude: FixedWidthInteger & UnsignedInteger, Stride: SignedInteger {
  // Apple's declaration also requires Stride: FixedWidthInteger. With both,
  // this compiler's requirement machine does not terminate; nothing we
  // have met binds to the descriptor that requirement would produce.
  static var bitWidth: Int { get }
  static var max: Self { get }
  static var min: Self { get }
  func addingReportingOverflow(_ rhs: Self) -> (partialValue: Self, overflow: Bool)
  func subtractingReportingOverflow(_ rhs: Self) -> (partialValue: Self, overflow: Bool)
  func multipliedReportingOverflow(by rhs: Self) -> (partialValue: Self, overflow: Bool)
  func dividedReportingOverflow(by rhs: Self) -> (partialValue: Self, overflow: Bool)
  func remainderReportingOverflow(dividingBy rhs: Self) -> (partialValue: Self, overflow: Bool)
  func multipliedFullWidth(by other: Self) -> (high: Self, low: Self.Magnitude)
  func dividingFullWidth(_ dividend: (high: Self, low: Self.Magnitude)) -> (quotient: Self, remainder: Self)
  init(_truncatingBits bits: UInt)
  var nonzeroBitCount: Int { get }
  var leadingZeroBitCount: Int { get }
  init(bigEndian value: Self)
  init(littleEndian value: Self)
  var bigEndian: Self { get }
  var littleEndian: Self { get }
  var byteSwapped: Self { get }
  static func &>> (lhs: Self, rhs: Self) -> Self
  static func &>>= (lhs: inout Self, rhs: Self)
  static func &<< (lhs: Self, rhs: Self) -> Self
  static func &<<= (lhs: inout Self, rhs: Self)
  static func &* (lhs: Self, rhs: Self) -> Self
}

extension FixedWidthInteger {
  @inlinable public var bitWidth: Int { return Self.bitWidth }
  @inlinable public init(bigEndian value: Self) { self = value.byteSwapped }
  @inlinable public init(littleEndian value: Self) { self = value }
  @inlinable public var bigEndian: Self { return byteSwapped }
  @inlinable public var littleEndian: Self { return self }
  @inlinable public static func &+ (lhs: Self, rhs: Self) -> Self { return lhs.addingReportingOverflow(rhs).partialValue }
  @inlinable public static func &- (lhs: Self, rhs: Self) -> Self { return lhs.subtractingReportingOverflow(rhs).partialValue }
  @inlinable public static func &+= (lhs: inout Self, rhs: Self) { lhs = lhs &+ rhs }
  @inlinable public static func &-= (lhs: inout Self, rhs: Self) { lhs = lhs &- rhs }
  @inlinable public static func &*= (lhs: inout Self, rhs: Self) { lhs = lhs &* rhs }
  @inlinable public static func &>>= (lhs: inout Self, rhs: Self) { lhs = lhs &>> rhs }
  @inlinable public static func &<<= (lhs: inout Self, rhs: Self) { lhs = lhs &<< rhs }

  /// The truncating conversion every fixed-width integer shares: the low
  /// word of the source, sign-extended or not, cut to Self's width; every
  /// word when Self is wider.
  @inlinable public init<T: BinaryInteger>(truncatingIfNeeded source: T) {
    self.init(_truncatingBits: source._lowWord)
    if Self.bitWidth > 64 {
      var shift = 64
      while shift < Self.bitWidth {
        self |= Self(_truncatingBits: source._word(shift / 64)) &<< Self(_truncatingBits: UInt(bitPattern: shift))
        shift += 64
      }
    }
  }

  /// A checked conversion; traps when the value does not fit.
  @inlinable public init<T: BinaryInteger>(_ source: T) {
    guard let v = Self(exactly: source) else { Builtin.int_trap() }
    self = v
  }

  @inlinable public init?<T: BinaryInteger>(exactly source: T) {
    let negative = source < (0 as T)
    if negative && !Self.isSigned { return nil }
    let candidate = Self(truncatingIfNeeded: source)
    if (candidate < (0 as Self)) != negative { return nil }
    if source.bitWidth > 64 || Self.bitWidth > 64 {
      if candidate != source { return nil }
    } else if T(truncatingIfNeeded: candidate) != source { return nil }
    self = candidate
  }

  @inlinable public init<T: BinaryInteger>(clamping source: T) {
    if let v = Self(exactly: source) { self = v; return }
    self = source < (0 as T) ? Self.min : Self.max
  }

  // Smart shifts: negative amounts shift the other way, over-wide amounts
  // saturate.
  @inlinable public static func >> <RHS: BinaryInteger>(lhs: Self, rhs: RHS) -> Self {
    if rhs < (0 as RHS) { return lhs << (0 - Int(truncatingIfNeeded: rhs)) }
    if rhs >= RHS(truncatingIfNeeded: Self.bitWidth) {
      return lhs < (0 as Self) ? ~(0 as Self) : 0
    }
    return lhs &>> Self(truncatingIfNeeded: rhs)
  }
  @inlinable public static func << <RHS: BinaryInteger>(lhs: Self, rhs: RHS) -> Self {
    if rhs < (0 as RHS) { return lhs >> (0 - Int(truncatingIfNeeded: rhs)) }
    if rhs >= RHS(truncatingIfNeeded: Self.bitWidth) { return 0 }
    return lhs &<< Self(truncatingIfNeeded: rhs)
  }
  @inlinable public static func &>> <Other: BinaryInteger>(lhs: Self, rhs: Other) -> Self {
    return lhs &>> Self(truncatingIfNeeded: rhs)
  }
  @inlinable public static func &<< <Other: BinaryInteger>(lhs: Self, rhs: Other) -> Self {
    return lhs &<< Self(truncatingIfNeeded: rhs)
  }
}

public protocol SignedInteger: BinaryInteger, SignedNumeric {
  static func _maskingAdd(_ lhs: Self, _ rhs: Self) -> Self
  static func _maskingSubtract(_ lhs: Self, _ rhs: Self) -> Self
}
extension SignedInteger {
  @inlinable public static var isSigned: Bool { return true }
}
extension SignedInteger where Self: FixedWidthInteger {
  @inlinable public static func _maskingAdd(_ lhs: Self, _ rhs: Self) -> Self { return lhs &+ rhs }
  @inlinable public static func _maskingSubtract(_ lhs: Self, _ rhs: Self) -> Self { return lhs &- rhs }
}

public protocol UnsignedInteger: BinaryInteger {}
extension UnsignedInteger {
  @inlinable public static var isSigned: Bool { return false }
  @inlinable public var magnitude: Self { return self }
}

/// The absolute value of `x`.
@inlinable
public func abs<T: Comparable & SignedNumeric>(_ x: T) -> T {
  if T.self == T.Magnitude.self { return unsafeBitCast(x.magnitude, to: T.self) }
  return x < (0 as T) ? -x : x
}

extension FixedWidthInteger {
  /// The quotient and remainder of a double-width dividend (high, low) by
  /// self, by shift-and-subtract long division on the magnitudes (no wider
  /// integer type needed).
  @inlinable
  public func dividingFullWidth(_ dividend: (high: Self, low: Magnitude)) -> (quotient: Self, remainder: Self) {
    _precondition(self != 0, "Division by zero")
    let negN = Self.isSigned && dividend.high < 0
    let negD = Self.isSigned && self < 0
    var hi = Magnitude(truncatingIfNeeded: dividend.high)
    var lo = dividend.low
    if negN {
      lo = ~lo &+ 1
      hi = ~hi &+ (lo == 0 ? 1 : 0)
    }
    let d = self.magnitude
    _precondition(hi < d, "Quotient is not representable")
    let width = Magnitude.bitWidth
    var q: Magnitude = 0
    var r = hi
    var i = width - 1
    while i >= 0 {
      let carry = r >> (width - 1)
      r = (r << 1) | ((lo >> i) & 1)
      q = q << 1
      if carry != 0 || r >= d {
        r = r &- d
        q = q | 1
      }
      i -= 1
    }
    if Self.isSigned {
      let limit = Magnitude(truncatingIfNeeded: Self.max) &+ (negN != negD ? 1 : 0)
      _precondition(q <= limit, "Quotient is not representable")
    }
    let quotient = negN != negD ? Self(truncatingIfNeeded: 0 &- q) : Self(truncatingIfNeeded: q)
    let remainder = negN ? Self(truncatingIfNeeded: 0 &- r) : Self(truncatingIfNeeded: r)
    return (quotient, remainder)
  }
}
