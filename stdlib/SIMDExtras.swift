// SIMD operations beyond the generated element-wise core (SIMD.swift, from
// tools/gen-simd.py): vector-scalar operators for integers, comparisons with
// a scalar, mask logic, selection, clamping, and the half and even/odd
// views of vectors.

infix operator .& : LogicalConjunctionPrecedence
infix operator .^ : LogicalDisjunctionPrecedence
infix operator .| : LogicalDisjunctionPrecedence
infix operator .&= : AssignmentPrecedence
infix operator .^= : AssignmentPrecedence
infix operator .|= : AssignmentPrecedence
prefix operator .!

extension SIMD where Scalar: FixedWidthInteger {
  @inlinable public static var one: Self { return Self(repeating: 1) }
  @inlinable public static prefix func ~ (a: Self) -> Self { var r = a; for i in r.indices { r[i] = ~a[i] }; return r }
  @inlinable public static func &+ (a: Self, b: Scalar) -> Self { return a &+ Self(repeating: b) }
  @inlinable public static func &+ (a: Scalar, b: Self) -> Self { return Self(repeating: a) &+ b }
  @inlinable public static func &- (a: Self, b: Scalar) -> Self { return a &- Self(repeating: b) }
  @inlinable public static func &- (a: Scalar, b: Self) -> Self { return Self(repeating: a) &- b }
  @inlinable public static func &* (a: Self, b: Scalar) -> Self { return a &* Self(repeating: b) }
  @inlinable public static func &* (a: Scalar, b: Self) -> Self { return Self(repeating: a) &* b }
  @inlinable public static func / (a: Self, b: Scalar) -> Self { return a / Self(repeating: b) }
  @inlinable public static func / (a: Scalar, b: Self) -> Self { return Self(repeating: a) / b }
  @inlinable public static func % (a: Self, b: Scalar) -> Self { return a % Self(repeating: b) }
  @inlinable public static func % (a: Scalar, b: Self) -> Self { return Self(repeating: a) % b }
  @inlinable public static func & (a: Self, b: Scalar) -> Self { return a & Self(repeating: b) }
  @inlinable public static func & (a: Scalar, b: Self) -> Self { return Self(repeating: a) & b }
  @inlinable public static func | (a: Self, b: Scalar) -> Self { return a | Self(repeating: b) }
  @inlinable public static func | (a: Scalar, b: Self) -> Self { return Self(repeating: a) | b }
  @inlinable public static func ^ (a: Self, b: Scalar) -> Self { return a ^ Self(repeating: b) }
  @inlinable public static func ^ (a: Scalar, b: Self) -> Self { return Self(repeating: a) ^ b }
  @inlinable public static func &>> (a: Self, b: Self) -> Self { var r = a; for i in r.indices { r[i] = a[i] &>> b[i] }; return r }
  @inlinable public static func &<< (a: Self, b: Self) -> Self { var r = a; for i in r.indices { r[i] = a[i] &<< b[i] }; return r }
  @inlinable public static func &>> (a: Self, b: Scalar) -> Self { return a &>> Self(repeating: b) }
  @inlinable public static func &<< (a: Self, b: Scalar) -> Self { return a &<< Self(repeating: b) }
  @inlinable public static func &+= (a: inout Self, b: Self) { a = a &+ b }
  @inlinable public static func &-= (a: inout Self, b: Self) { a = a &- b }
  @inlinable public static func &*= (a: inout Self, b: Self) { a = a &* b }
  @inlinable public static func /= (a: inout Self, b: Self) { a = a / b }
  @inlinable public static func %= (a: inout Self, b: Self) { a = a % b }
  @inlinable public static func &= (a: inout Self, b: Self) { a = a & b }
  @inlinable public static func |= (a: inout Self, b: Self) { a = a | b }
  @inlinable public static func ^= (a: inout Self, b: Self) { a = a ^ b }
  @inlinable public var leadingZeroBitCount: Self { var r = self; for i in r.indices { r[i] = Scalar(self[i].leadingZeroBitCount) }; return r }
  @inlinable public var trailingZeroBitCount: Self { var r = self; for i in r.indices { r[i] = Scalar(self[i].trailingZeroBitCount) }; return r }
  @inlinable public var nonzeroBitCount: Self { var r = self; for i in r.indices { r[i] = Scalar(self[i].nonzeroBitCount) }; return r }
}

extension SIMD where Scalar: FloatingPoint {
  @inlinable public static var one: Self { return Self(repeating: 1) }
  @inlinable public static func + (a: Scalar, b: Self) -> Self { return Self(repeating: a) + b }
  @inlinable public static func - (a: Scalar, b: Self) -> Self { return Self(repeating: a) - b }
  @inlinable public static func / (a: Scalar, b: Self) -> Self { return Self(repeating: a) / b }
  @inlinable public static func += (a: inout Self, b: Scalar) { a = a + b }
  @inlinable public static func -= (a: inout Self, b: Scalar) { a = a - b }
  @inlinable public static func /= (a: inout Self, b: Scalar) { a = a / b }
  @inlinable public func addingProduct(_ a: Self, _ b: Self) -> Self {
    var r = self; for i in r.indices { r[i] = self[i].addingProduct(a[i], b[i]) }; return r
  }
  @inlinable public func addingProduct(_ a: Scalar, _ b: Self) -> Self { return addingProduct(Self(repeating: a), b) }
  @inlinable public func addingProduct(_ a: Self, _ b: Scalar) -> Self { return addingProduct(a, Self(repeating: b)) }
  @inlinable public mutating func addProduct(_ a: Self, _ b: Self) { self = addingProduct(a, b) }
  @inlinable public mutating func formSquareRoot() { self = squareRoot() }
  @inlinable public mutating func round(_ rule: FloatingPointRoundingRule) { self = rounded(rule) }
}

extension SIMD where Scalar: Comparable {
  @inlinable public static func .== (a: Self, b: Scalar) -> SIMDMask<MaskStorage> { return a .== Self(repeating: b) }
  @inlinable public static func .== (a: Scalar, b: Self) -> SIMDMask<MaskStorage> { return Self(repeating: a) .== b }
  @inlinable public static func .!= (a: Self, b: Scalar) -> SIMDMask<MaskStorage> { return a .!= Self(repeating: b) }
  @inlinable public static func .!= (a: Scalar, b: Self) -> SIMDMask<MaskStorage> { return Self(repeating: a) .!= b }
  @inlinable public static func .< (a: Self, b: Scalar) -> SIMDMask<MaskStorage> { return a .< Self(repeating: b) }
  @inlinable public static func .< (a: Scalar, b: Self) -> SIMDMask<MaskStorage> { return Self(repeating: a) .< b }
  @inlinable public static func .<= (a: Self, b: Scalar) -> SIMDMask<MaskStorage> { return a .<= Self(repeating: b) }
  @inlinable public static func .<= (a: Scalar, b: Self) -> SIMDMask<MaskStorage> { return Self(repeating: a) .<= b }
  @inlinable public static func .> (a: Self, b: Scalar) -> SIMDMask<MaskStorage> { return a .> Self(repeating: b) }
  @inlinable public static func .> (a: Scalar, b: Self) -> SIMDMask<MaskStorage> { return Self(repeating: a) .> b }
  @inlinable public static func .>= (a: Self, b: Scalar) -> SIMDMask<MaskStorage> { return a .>= Self(repeating: b) }
  @inlinable public static func .>= (a: Scalar, b: Self) -> SIMDMask<MaskStorage> { return Self(repeating: a) .>= b }
  @inlinable public func clamped(lowerBound: Self, upperBound: Self) -> Self {
    return pointwiseMin(pointwiseMax(self, lowerBound), upperBound)
  }
  @inlinable public mutating func clamp(lowerBound: Self, upperBound: Self) {
    self = clamped(lowerBound: lowerBound, upperBound: upperBound)
  }
}

extension SIMD {
  /// self with the lanes where mask is true taken from other.
  @inlinable public func replacing(with other: Self, where mask: SIMDMask<MaskStorage>) -> Self {
    var r = self; for i in r.indices where mask[i] { r[i] = other[i] }; return r
  }
  @inlinable public func replacing(with other: Scalar, where mask: SIMDMask<MaskStorage>) -> Self {
    var r = self; for i in r.indices where mask[i] { r[i] = other }; return r
  }
  @inlinable public mutating func replace(with other: Self, where mask: SIMDMask<MaskStorage>) {
    self = replacing(with: other, where: mask)
  }
  @inlinable public mutating func replace(with other: Scalar, where mask: SIMDMask<MaskStorage>) {
    self = replacing(with: other, where: mask)
  }
}

/// The lanewise smaller and larger of two vectors.
@inlinable public func pointwiseMin<T: SIMD>(_ a: T, _ b: T) -> T where T.Scalar: Comparable {
  var r = a; for i in r.indices where b[i] < a[i] { r[i] = b[i] }; return r
}
@inlinable public func pointwiseMax<T: SIMD>(_ a: T, _ b: T) -> T where T.Scalar: Comparable {
  var r = a; for i in r.indices where b[i] > a[i] { r[i] = b[i] }; return r
}
@inlinable public func pointwiseMin<T: SIMD>(_ a: T, _ b: T) -> T where T.Scalar: FloatingPoint {
  var r = a; for i in r.indices { r[i] = T.Scalar.minimum(a[i], b[i]) }; return r
}
@inlinable public func pointwiseMax<T: SIMD>(_ a: T, _ b: T) -> T where T.Scalar: FloatingPoint {
  var r = a; for i in r.indices { r[i] = T.Scalar.maximum(a[i], b[i]) }; return r
}

extension SIMDMask {
  @inlinable public static prefix func .! (a: SIMDMask) -> SIMDMask { var r = a; for i in r.indices { r[i] = !a[i] }; return r }
  @inlinable public static func .& (a: SIMDMask, b: SIMDMask) -> SIMDMask { var r = a; for i in r.indices { r[i] = a[i] && b[i] }; return r }
  @inlinable public static func .| (a: SIMDMask, b: SIMDMask) -> SIMDMask { var r = a; for i in r.indices { r[i] = a[i] || b[i] }; return r }
  @inlinable public static func .^ (a: SIMDMask, b: SIMDMask) -> SIMDMask { var r = a; for i in r.indices { r[i] = a[i] != b[i] }; return r }
  @inlinable public static func .& (a: SIMDMask, b: Bool) -> SIMDMask { return a .& SIMDMask(repeating: b) }
  @inlinable public static func .& (a: Bool, b: SIMDMask) -> SIMDMask { return SIMDMask(repeating: a) .& b }
  @inlinable public static func .| (a: SIMDMask, b: Bool) -> SIMDMask { return a .| SIMDMask(repeating: b) }
  @inlinable public static func .| (a: Bool, b: SIMDMask) -> SIMDMask { return SIMDMask(repeating: a) .| b }
  @inlinable public static func .&= (a: inout SIMDMask, b: SIMDMask) { a = a .& b }
  @inlinable public static func .|= (a: inout SIMDMask, b: SIMDMask) { a = a .| b }
  @inlinable public static func .^= (a: inout SIMDMask, b: SIMDMask) { a = a .^ b }
}

extension SIMD4 {
  @inlinable public var lowHalf: SIMD2<Scalar> {
    get { return SIMD2(self[0], self[1]) }
    set { self[0] = newValue[0]; self[1] = newValue[1] }
  }
  @inlinable public var highHalf: SIMD2<Scalar> {
    get { return SIMD2(self[2], self[3]) }
    set { self[2] = newValue[0]; self[3] = newValue[1] }
  }
  @inlinable public var evenHalf: SIMD2<Scalar> {
    get { return SIMD2(self[0], self[2]) }
    set { self[0] = newValue[0]; self[2] = newValue[1] }
  }
  @inlinable public var oddHalf: SIMD2<Scalar> {
    get { return SIMD2(self[1], self[3]) }
    set { self[1] = newValue[0]; self[3] = newValue[1] }
  }
}
extension SIMD8 {
  @inlinable public var evenHalf: SIMD4<Scalar> { var r = SIMD4<Scalar>(); for i in 0..<4 { r[i] = self[2 * i] }; return r }
  @inlinable public var oddHalf: SIMD4<Scalar> { var r = SIMD4<Scalar>(); for i in 0..<4 { r[i] = self[2 * i + 1] }; return r }
}
extension SIMD16 {
  @inlinable public var evenHalf: SIMD8<Scalar> { var r = SIMD8<Scalar>(); for i in 0..<8 { r[i] = self[2 * i] }; return r }
  @inlinable public var oddHalf: SIMD8<Scalar> { var r = SIMD8<Scalar>(); for i in 0..<8 { r[i] = self[2 * i + 1] }; return r }
}
