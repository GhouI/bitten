// The nodes of a predicate's tree.

/// Thrown when an expression is encoded or decoded (not supported here).
internal func _predicateArchivingUnsupported() -> Error { return PredicateError(.archiving) }

extension PredicateExpressions {
  public struct VariableID: Hashable, Codable, Sendable {
    let id: UInt
    nonisolated(unsafe) private static var next: UInt = 0
    private static let lock = NSLock()
    init() {
      VariableID.lock.lock()
      VariableID.next &+= 1
      id = VariableID.next
      VariableID.lock.unlock()
    }
    public func encode(to encoder: Encoder) throws {
      var c = encoder.singleValueContainer()
      try c.encode(id)
    }
    public init(from decoder: Decoder) throws { id = try decoder.singleValueContainer().decode(UInt.self) }
  }

  public struct Variable<Output>: StandardPredicateExpression {
    public let key: VariableID
    public init() { key = VariableID() }
    public func evaluate(_ bindings: PredicateBindings) throws -> Output {
      guard let v = bindings[self] else { throw PredicateError.undefinedVariable }
      return v
    }
  }

  public struct KeyPath<Root: PredicateExpression, Output>: PredicateExpression {
    public let root: Root
    public let keyPath: Swift.KeyPath<Root.Output, Output> & Sendable
    public init(root: Root, keyPath: Swift.KeyPath<Root.Output, Output> & Sendable) {
      self.root = root
      self.keyPath = keyPath
    }
    public func evaluate(_ bindings: PredicateBindings) throws -> Output {
      return try root.evaluate(bindings)[keyPath: keyPath]
    }
  }

  public struct Value<Output>: PredicateExpression {
    public let value: Output
    public init(_ value: Output) { self.value = value }
    public func evaluate(_ bindings: PredicateBindings) -> Output { return value }
  }

  public static func build_Arg<T>(_ arg: T) -> Value<T> { return Value(arg) }
  public static func build_Arg<T: PredicateExpression>(_ arg: T) -> T { return arg }
  @preconcurrency
  public static func build_KeyPath<Root, Value>(root: Root, keyPath: Swift.KeyPath<Root.Output, Value> & Sendable)
    -> PredicateExpressions.KeyPath<Root, Value> {
    return KeyPath(root: root, keyPath: keyPath)
  }
}
extension PredicateExpressions.KeyPath: Codable where Root: Codable {
  public func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  public init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension PredicateExpressions.KeyPath: @unchecked Sendable where Root: Sendable {}
extension PredicateExpressions.KeyPath: StandardPredicateExpression where Root: StandardPredicateExpression {}
extension PredicateExpressions.Value: Codable where Output: Codable {
  public func encode(to encoder: Encoder) throws {
    var c = encoder.singleValueContainer()
    try c.encode(value)
  }
  public init(from decoder: Decoder) throws { value = try decoder.singleValueContainer().decode(Output.self) }
}
extension PredicateExpressions.Value: @unchecked Sendable where Output: Sendable {}
extension PredicateExpressions.Value: StandardPredicateExpression where Output: Codable {}

extension PredicateExpressions {
  public enum ArithmeticOperator: Codable, Sendable { case add, subtract, multiply }
  public struct Arithmetic<LHS: PredicateExpression, RHS: PredicateExpression>: PredicateExpression where LHS.Output == RHS.Output, LHS.Output: Numeric {
    public typealias Output = LHS.Output
    public let lhs: LHS
    public let rhs: RHS
    public let op: ArithmeticOperator
    public init(lhs: LHS, rhs: RHS, op: ArithmeticOperator) {
      self.lhs = lhs
      self.rhs = rhs
      self.op = op
    }
    public func evaluate(_ bindings: PredicateBindings) throws -> Output {
      let a = try lhs.evaluate(bindings), b = try rhs.evaluate(bindings)
      switch op {
      case .add: return a + b
      case .subtract: return a - b
      case .multiply: return a * b
      }
    }
  }
  public static func build_Arithmetic<LHS, RHS>(lhs: LHS, rhs: RHS, op: ArithmeticOperator) -> Arithmetic<LHS, RHS> { return Arithmetic(lhs: lhs, rhs: rhs, op: op) }
}
extension PredicateExpressions.Arithmetic: Codable where LHS: Codable, RHS: Codable {
  public func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  public init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension PredicateExpressions.Arithmetic: @unchecked Sendable where LHS: Sendable, RHS: Sendable {}
extension PredicateExpressions.Arithmetic: StandardPredicateExpression where LHS: StandardPredicateExpression, RHS: StandardPredicateExpression {}

extension PredicateExpressions {
  public enum ComparisonOperator: Codable, Sendable { case lessThan, lessThanOrEqual, greaterThan, greaterThanOrEqual }
  public struct Comparison<LHS: PredicateExpression, RHS: PredicateExpression>: PredicateExpression where LHS.Output == RHS.Output, LHS.Output: Comparable {
    public typealias Output = Bool
    public let lhs: LHS
    public let rhs: RHS
    public let op: ComparisonOperator
    public init(lhs: LHS, rhs: RHS, op: ComparisonOperator) {
      self.lhs = lhs
      self.rhs = rhs
      self.op = op
    }
    public func evaluate(_ bindings: PredicateBindings) throws -> Output {
      let a = try lhs.evaluate(bindings), b = try rhs.evaluate(bindings)
      switch op {
      case .lessThan: return a < b
      case .lessThanOrEqual: return a <= b
      case .greaterThan: return a > b
      case .greaterThanOrEqual: return a >= b
      }
    }
  }
  public static func build_Comparison<LHS, RHS>(lhs: LHS, rhs: RHS, op: ComparisonOperator) -> Comparison<LHS, RHS> { return Comparison(lhs: lhs, rhs: rhs, op: op) }
}
extension PredicateExpressions.Comparison: Codable where LHS: Codable, RHS: Codable {
  public func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  public init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension PredicateExpressions.Comparison: @unchecked Sendable where LHS: Sendable, RHS: Sendable {}
extension PredicateExpressions.Comparison: StandardPredicateExpression where LHS: StandardPredicateExpression, RHS: StandardPredicateExpression {}

extension PredicateExpressions {
  public struct Conjunction<LHS: PredicateExpression, RHS: PredicateExpression>: PredicateExpression where LHS.Output == Bool, RHS.Output == Bool {
    public typealias Output = Bool
    public let lhs: LHS
    public let rhs: RHS
    public init(lhs: LHS, rhs: RHS) {
      self.lhs = lhs
      self.rhs = rhs
    }
    public func evaluate(_ bindings: PredicateBindings) throws -> Output {
      return try lhs.evaluate(bindings) && rhs.evaluate(bindings)
    }
  }
  public static func build_Conjunction<LHS, RHS>(lhs: LHS, rhs: RHS) -> Conjunction<LHS, RHS> { return Conjunction(lhs: lhs, rhs: rhs) }
}
extension PredicateExpressions.Conjunction: Codable where LHS: Codable, RHS: Codable {
  public func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  public init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension PredicateExpressions.Conjunction: @unchecked Sendable where LHS: Sendable, RHS: Sendable {}
extension PredicateExpressions.Conjunction: StandardPredicateExpression where LHS: StandardPredicateExpression, RHS: StandardPredicateExpression {}

extension PredicateExpressions {
  public struct Disjunction<LHS: PredicateExpression, RHS: PredicateExpression>: PredicateExpression where LHS.Output == Bool, RHS.Output == Bool {
    public typealias Output = Bool
    public let lhs: LHS
    public let rhs: RHS
    public init(lhs: LHS, rhs: RHS) {
      self.lhs = lhs
      self.rhs = rhs
    }
    public func evaluate(_ bindings: PredicateBindings) throws -> Output {
      return try lhs.evaluate(bindings) || rhs.evaluate(bindings)
    }
  }
  public static func build_Disjunction<LHS, RHS>(lhs: LHS, rhs: RHS) -> Disjunction<LHS, RHS> { return Disjunction(lhs: lhs, rhs: rhs) }
}
extension PredicateExpressions.Disjunction: Codable where LHS: Codable, RHS: Codable {
  public func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  public init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension PredicateExpressions.Disjunction: @unchecked Sendable where LHS: Sendable, RHS: Sendable {}
extension PredicateExpressions.Disjunction: StandardPredicateExpression where LHS: StandardPredicateExpression, RHS: StandardPredicateExpression {}

extension PredicateExpressions {
  public struct Equal<LHS: PredicateExpression, RHS: PredicateExpression>: PredicateExpression where LHS.Output == RHS.Output, LHS.Output: Equatable {
    public typealias Output = Bool
    public let lhs: LHS
    public let rhs: RHS
    public init(lhs: LHS, rhs: RHS) {
      self.lhs = lhs
      self.rhs = rhs
    }
    public func evaluate(_ bindings: PredicateBindings) throws -> Output {
      return try lhs.evaluate(bindings) == rhs.evaluate(bindings)
    }
  }
  public static func build_Equal<LHS, RHS>(lhs: LHS, rhs: RHS) -> Equal<LHS, RHS> { return Equal(lhs: lhs, rhs: rhs) }
}
extension PredicateExpressions.Equal: Codable where LHS: Codable, RHS: Codable {
  public func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  public init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension PredicateExpressions.Equal: @unchecked Sendable where LHS: Sendable, RHS: Sendable {}
extension PredicateExpressions.Equal: StandardPredicateExpression where LHS: StandardPredicateExpression, RHS: StandardPredicateExpression {}

extension PredicateExpressions {
  public struct NotEqual<LHS: PredicateExpression, RHS: PredicateExpression>: PredicateExpression where LHS.Output == RHS.Output, LHS.Output: Equatable {
    public typealias Output = Bool
    public let lhs: LHS
    public let rhs: RHS
    public init(lhs: LHS, rhs: RHS) {
      self.lhs = lhs
      self.rhs = rhs
    }
    public func evaluate(_ bindings: PredicateBindings) throws -> Output {
      return try lhs.evaluate(bindings) != rhs.evaluate(bindings)
    }
  }
  public static func build_NotEqual<LHS, RHS>(lhs: LHS, rhs: RHS) -> NotEqual<LHS, RHS> { return NotEqual(lhs: lhs, rhs: rhs) }
}
extension PredicateExpressions.NotEqual: Codable where LHS: Codable, RHS: Codable {
  public func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  public init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension PredicateExpressions.NotEqual: @unchecked Sendable where LHS: Sendable, RHS: Sendable {}
extension PredicateExpressions.NotEqual: StandardPredicateExpression where LHS: StandardPredicateExpression, RHS: StandardPredicateExpression {}

extension PredicateExpressions {
  public struct Negation<Wrapped: PredicateExpression>: PredicateExpression where Wrapped.Output == Bool {
    public typealias Output = Bool
    public let wrapped: Wrapped
    public init(_ wrapped: Wrapped) {
      self.wrapped = wrapped
    }
    public func evaluate(_ bindings: PredicateBindings) throws -> Output {
      return try !wrapped.evaluate(bindings)
    }
  }
  public static func build_Negation<T>(_ wrapped: T) -> Negation<T> { return Negation(wrapped) }
}
extension PredicateExpressions.Negation: Codable where Wrapped: Codable {
  public func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  public init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension PredicateExpressions.Negation: @unchecked Sendable where Wrapped: Sendable {}
extension PredicateExpressions.Negation: StandardPredicateExpression where Wrapped: StandardPredicateExpression {}

extension PredicateExpressions {
  public struct UnaryMinus<Wrapped: PredicateExpression>: PredicateExpression where Wrapped.Output: SignedNumeric {
    public typealias Output = Wrapped.Output
    public let wrapped: Wrapped
    public init(_ wrapped: Wrapped) {
      self.wrapped = wrapped
    }
    public func evaluate(_ bindings: PredicateBindings) throws -> Output {
      return try -wrapped.evaluate(bindings)
    }
  }
  public static func build_UnaryMinus<T>(_ inner: T) -> UnaryMinus<T> { return UnaryMinus(inner) }
}
extension PredicateExpressions.UnaryMinus: Codable where Wrapped: Codable {
  public func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  public init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension PredicateExpressions.UnaryMinus: @unchecked Sendable where Wrapped: Sendable {}
extension PredicateExpressions.UnaryMinus: StandardPredicateExpression where Wrapped: StandardPredicateExpression {}

extension PredicateExpressions {
  public struct IntDivision<LHS: PredicateExpression, RHS: PredicateExpression>: PredicateExpression where LHS.Output == RHS.Output, LHS.Output: BinaryInteger {
    public typealias Output = LHS.Output
    public let lhs: LHS
    public let rhs: RHS
    public init(lhs: LHS, rhs: RHS) {
      self.lhs = lhs
      self.rhs = rhs
    }
    public func evaluate(_ bindings: PredicateBindings) throws -> Output {
      let d = try rhs.evaluate(bindings)
      if d == 0 { throw PredicateError(.invalidInput("Division by zero")) }
      return try lhs.evaluate(bindings) / d
    }
  }
  public static func build_Division<LHS, RHS>(lhs: LHS, rhs: RHS) -> IntDivision<LHS, RHS> { return IntDivision(lhs: lhs, rhs: rhs) }
}
extension PredicateExpressions.IntDivision: Codable where LHS: Codable, RHS: Codable {
  public func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  public init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension PredicateExpressions.IntDivision: @unchecked Sendable where LHS: Sendable, RHS: Sendable {}
extension PredicateExpressions.IntDivision: StandardPredicateExpression where LHS: StandardPredicateExpression, RHS: StandardPredicateExpression {}

extension PredicateExpressions {
  public struct IntRemainder<LHS: PredicateExpression, RHS: PredicateExpression>: PredicateExpression where LHS.Output == RHS.Output, LHS.Output: BinaryInteger {
    public typealias Output = LHS.Output
    public let lhs: LHS
    public let rhs: RHS
    public init(lhs: LHS, rhs: RHS) {
      self.lhs = lhs
      self.rhs = rhs
    }
    public func evaluate(_ bindings: PredicateBindings) throws -> Output {
      let d = try rhs.evaluate(bindings)
      if d == 0 { throw PredicateError(.invalidInput("Remainder of division by zero")) }
      return try lhs.evaluate(bindings) % d
    }
  }
  public static func build_Remainder<LHS, RHS>(lhs: LHS, rhs: RHS) -> IntRemainder<LHS, RHS> { return IntRemainder(lhs: lhs, rhs: rhs) }
}
extension PredicateExpressions.IntRemainder: Codable where LHS: Codable, RHS: Codable {
  public func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  public init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension PredicateExpressions.IntRemainder: @unchecked Sendable where LHS: Sendable, RHS: Sendable {}
extension PredicateExpressions.IntRemainder: StandardPredicateExpression where LHS: StandardPredicateExpression, RHS: StandardPredicateExpression {}

extension PredicateExpressions {
  public struct FloatDivision<LHS: PredicateExpression, RHS: PredicateExpression>: PredicateExpression where LHS.Output == RHS.Output, LHS.Output: FloatingPoint {
    public typealias Output = LHS.Output
    public let lhs: LHS
    public let rhs: RHS
    public init(lhs: LHS, rhs: RHS) {
      self.lhs = lhs
      self.rhs = rhs
    }
    public func evaluate(_ bindings: PredicateBindings) throws -> Output {
      return try lhs.evaluate(bindings) / rhs.evaluate(bindings)
    }
  }
  public static func build_Division<LHS, RHS>(lhs: LHS, rhs: RHS) -> FloatDivision<LHS, RHS> { return FloatDivision(lhs: lhs, rhs: rhs) }
}
extension PredicateExpressions.FloatDivision: Codable where LHS: Codable, RHS: Codable {
  public func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  public init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension PredicateExpressions.FloatDivision: @unchecked Sendable where LHS: Sendable, RHS: Sendable {}
extension PredicateExpressions.FloatDivision: StandardPredicateExpression where LHS: StandardPredicateExpression, RHS: StandardPredicateExpression {}

extension PredicateExpressions {
  public struct Conditional<Test: PredicateExpression, If: PredicateExpression, Else: PredicateExpression>: PredicateExpression where Test.Output == Bool, If.Output == Else.Output {
    public typealias Output = If.Output
    public let test: Test
    public let trueBranch: If
    public let falseBranch: Else
    public init(test: Test, trueBranch: If, falseBranch: Else) {
      self.test = test
      self.trueBranch = trueBranch
      self.falseBranch = falseBranch
    }
    public func evaluate(_ bindings: PredicateBindings) throws -> Output {
      return try test.evaluate(bindings) ? trueBranch.evaluate(bindings) : falseBranch.evaluate(bindings)
    }
  }
  public static func build_Conditional<Test, If, Else>(_ test: Test, _ trueBranch: If, _ falseBranch: Else) -> Conditional<Test, If, Else> { return Conditional(test: test, trueBranch: trueBranch, falseBranch: falseBranch) }
}
extension PredicateExpressions.Conditional: Codable where Test: Codable, If: Codable, Else: Codable {
  public func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  public init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension PredicateExpressions.Conditional: @unchecked Sendable where Test: Sendable, If: Sendable, Else: Sendable {}
extension PredicateExpressions.Conditional: StandardPredicateExpression where Test: StandardPredicateExpression, If: StandardPredicateExpression, Else: StandardPredicateExpression {}

extension PredicateExpressions {
  public struct NilCoalesce<LHS: PredicateExpression, RHS: PredicateExpression>: PredicateExpression where LHS.Output == Optional<RHS.Output> {
    public typealias Output = RHS.Output
    public let lhs: LHS
    public let rhs: RHS
    public init(lhs: LHS, rhs: RHS) {
      self.lhs = lhs
      self.rhs = rhs
    }
    public func evaluate(_ bindings: PredicateBindings) throws -> Output {
      return try lhs.evaluate(bindings) ?? rhs.evaluate(bindings)
    }
  }
  public static func build_NilCoalesce<LHS, RHS>(lhs: LHS, rhs: RHS) -> NilCoalesce<LHS, RHS> { return NilCoalesce(lhs: lhs, rhs: rhs) }
}
extension PredicateExpressions.NilCoalesce: Codable where LHS: Codable, RHS: Codable {
  public func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  public init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension PredicateExpressions.NilCoalesce: @unchecked Sendable where LHS: Sendable, RHS: Sendable {}
extension PredicateExpressions.NilCoalesce: StandardPredicateExpression where LHS: StandardPredicateExpression, RHS: StandardPredicateExpression {}

extension PredicateExpressions {
  public struct Range<LHS: PredicateExpression, RHS: PredicateExpression>: PredicateExpression where LHS.Output == RHS.Output, LHS.Output: Comparable {
    public typealias Output = Swift.Range<LHS.Output>
    public let lower: LHS
    public let upper: RHS
    public init(lower: LHS, upper: RHS) {
      self.lower = lower
      self.upper = upper
    }
    public func evaluate(_ bindings: PredicateBindings) throws -> Output {
      let l = try lower.evaluate(bindings), u = try upper.evaluate(bindings)
      guard l <= u else { throw PredicateError(.invalidInput("Range requires lowerBound <= upperBound")) }
      return l..<u
    }
  }
  public static func build_Range<LHS, RHS>(lower: LHS, upper: RHS) -> Range<LHS, RHS> { return Range(lower: lower, upper: upper) }
}
extension PredicateExpressions.Range: Codable where LHS: Codable, RHS: Codable {
  public func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  public init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension PredicateExpressions.Range: @unchecked Sendable where LHS: Sendable, RHS: Sendable {}
extension PredicateExpressions.Range: StandardPredicateExpression where LHS: StandardPredicateExpression, RHS: StandardPredicateExpression {}

extension PredicateExpressions {
  public struct ClosedRange<LHS: PredicateExpression, RHS: PredicateExpression>: PredicateExpression where LHS.Output == RHS.Output, LHS.Output: Comparable {
    public typealias Output = Swift.ClosedRange<LHS.Output>
    public let lower: LHS
    public let upper: RHS
    public init(lower: LHS, upper: RHS) {
      self.lower = lower
      self.upper = upper
    }
    public func evaluate(_ bindings: PredicateBindings) throws -> Output {
      let l = try lower.evaluate(bindings), u = try upper.evaluate(bindings)
      guard l <= u else { throw PredicateError(.invalidInput("Range requires lowerBound <= upperBound")) }
      return l...u
    }
  }
  public static func build_ClosedRange<LHS, RHS>(lower: LHS, upper: RHS) -> ClosedRange<LHS, RHS> { return ClosedRange(lower: lower, upper: upper) }
}
extension PredicateExpressions.ClosedRange: Codable where LHS: Codable, RHS: Codable {
  public func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  public init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension PredicateExpressions.ClosedRange: @unchecked Sendable where LHS: Sendable, RHS: Sendable {}
extension PredicateExpressions.ClosedRange: StandardPredicateExpression where LHS: StandardPredicateExpression, RHS: StandardPredicateExpression {}

extension PredicateExpressions {
  public struct RangeExpressionContains<RangeExpression: PredicateExpression, Element: PredicateExpression>: PredicateExpression where RangeExpression.Output: Swift.RangeExpression, Element.Output == RangeExpression.Output.Bound {
    public typealias Output = Bool
    public let range: RangeExpression
    public let element: Element
    public init(range: RangeExpression, element: Element) {
      self.range = range
      self.element = element
    }
    public func evaluate(_ bindings: PredicateBindings) throws -> Output {
      return try range.evaluate(bindings).contains(element.evaluate(bindings))
    }
  }
  public static func build_contains<RangeExpression, Element>(_ range: RangeExpression, _ element: Element) -> RangeExpressionContains<RangeExpression, Element> { return RangeExpressionContains(range: range, element: element) }
}
extension PredicateExpressions.RangeExpressionContains: Codable where RangeExpression: Codable, Element: Codable {
  public func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  public init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension PredicateExpressions.RangeExpressionContains: @unchecked Sendable where RangeExpression: Sendable, Element: Sendable {}
extension PredicateExpressions.RangeExpressionContains: StandardPredicateExpression where RangeExpression: StandardPredicateExpression, Element: StandardPredicateExpression {}

extension PredicateExpressions {
  public struct SequenceContains<LHS: PredicateExpression, RHS: PredicateExpression>: PredicateExpression where LHS.Output: Sequence, LHS.Output.Element: Equatable, RHS.Output == LHS.Output.Element {
    public typealias Output = Bool
    public let sequence: LHS
    public let element: RHS
    public init(sequence: LHS, element: RHS) {
      self.sequence = sequence
      self.element = element
    }
    public func evaluate(_ bindings: PredicateBindings) throws -> Output {
      return try sequence.evaluate(bindings).contains(element.evaluate(bindings))
    }
  }
  @_disfavoredOverload
  public static func build_contains<LHS, RHS>(_ lhs: LHS, _ rhs: RHS) -> SequenceContains<LHS, RHS> { return SequenceContains(sequence: lhs, element: rhs) }
}
extension PredicateExpressions.SequenceContains: Codable where LHS: Codable, RHS: Codable {
  public func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  public init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension PredicateExpressions.SequenceContains: @unchecked Sendable where LHS: Sendable, RHS: Sendable {}
extension PredicateExpressions.SequenceContains: StandardPredicateExpression where LHS: StandardPredicateExpression, RHS: StandardPredicateExpression {}

extension PredicateExpressions {
  public struct SequenceStartsWith<Base: PredicateExpression, Prefix: PredicateExpression>: PredicateExpression where Base.Output: Sequence, Prefix.Output: Sequence, Base.Output.Element == Prefix.Output.Element, Base.Output.Element: Equatable {
    public typealias Output = Bool
    public let base: Base
    public let prefix: Prefix
    public init(base: Base, prefix: Prefix) {
      self.base = base
      self.prefix = prefix
    }
    public func evaluate(_ bindings: PredicateBindings) throws -> Output {
      return try base.evaluate(bindings).starts(with: prefix.evaluate(bindings))
    }
  }
  public static func build_starts<Base, Prefix>(_ base: Base, with prefix: Prefix) -> SequenceStartsWith<Base, Prefix> { return SequenceStartsWith(base: base, prefix: prefix) }
}
extension PredicateExpressions.SequenceStartsWith: Codable where Base: Codable, Prefix: Codable {
  public func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  public init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension PredicateExpressions.SequenceStartsWith: @unchecked Sendable where Base: Sendable, Prefix: Sendable {}
extension PredicateExpressions.SequenceStartsWith: StandardPredicateExpression where Base: StandardPredicateExpression, Prefix: StandardPredicateExpression {}

extension PredicateExpressions {
  public struct SequenceMaximum<Elements: PredicateExpression>: PredicateExpression where Elements.Output: Sequence, Elements.Output.Element: Comparable {
    public typealias Output = Elements.Output.Element?
    public let elements: Elements
    public init(elements: Elements) {
      self.elements = elements
    }
    public func evaluate(_ bindings: PredicateBindings) throws -> Output {
      return try elements.evaluate(bindings).max()
    }
  }
  public static func build_max<Elements>(_ elements: Elements) -> SequenceMaximum<Elements> { return SequenceMaximum(elements: elements) }
}
extension PredicateExpressions.SequenceMaximum: Codable where Elements: Codable {
  public func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  public init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension PredicateExpressions.SequenceMaximum: @unchecked Sendable where Elements: Sendable {}
extension PredicateExpressions.SequenceMaximum: StandardPredicateExpression where Elements: StandardPredicateExpression {}

extension PredicateExpressions {
  public struct SequenceMinimum<Elements: PredicateExpression>: PredicateExpression where Elements.Output: Sequence, Elements.Output.Element: Comparable {
    public typealias Output = Elements.Output.Element?
    public let elements: Elements
    public init(elements: Elements) {
      self.elements = elements
    }
    public func evaluate(_ bindings: PredicateBindings) throws -> Output {
      return try elements.evaluate(bindings).min()
    }
  }
  public static func build_min<Elements>(_ elements: Elements) -> SequenceMinimum<Elements> { return SequenceMinimum(elements: elements) }
}
extension PredicateExpressions.SequenceMinimum: Codable where Elements: Codable {
  public func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  public init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension PredicateExpressions.SequenceMinimum: @unchecked Sendable where Elements: Sendable {}
extension PredicateExpressions.SequenceMinimum: StandardPredicateExpression where Elements: StandardPredicateExpression {}

extension PredicateExpressions {
  public struct CollectionIndexSubscript<Wrapped: PredicateExpression, Index: PredicateExpression>: PredicateExpression where Wrapped.Output: Collection, Index.Output == Wrapped.Output.Index {
    public typealias Output = Wrapped.Output.Element
    public let wrapped: Wrapped
    public let index: Index
    public init(wrapped: Wrapped, index: Index) {
      self.wrapped = wrapped
      self.index = index
    }
    public func evaluate(_ bindings: PredicateBindings) throws -> Output {
      let c = try wrapped.evaluate(bindings), i = try index.evaluate(bindings)
      guard c.indices.contains(i) else { throw PredicateError(.invalidInput("Index out of bounds")) }
      return c[i]
    }
  }
  public static func build_subscript<Wrapped, Index>(_ wrapped: Wrapped, _ index: Index) -> CollectionIndexSubscript<Wrapped, Index> { return CollectionIndexSubscript(wrapped: wrapped, index: index) }
}
extension PredicateExpressions.CollectionIndexSubscript: Codable where Wrapped: Codable, Index: Codable {
  public func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  public init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension PredicateExpressions.CollectionIndexSubscript: @unchecked Sendable where Wrapped: Sendable, Index: Sendable {}
extension PredicateExpressions.CollectionIndexSubscript: StandardPredicateExpression where Wrapped: StandardPredicateExpression, Index: StandardPredicateExpression {}

extension PredicateExpressions {
  public struct CollectionRangeSubscript<Wrapped: PredicateExpression, Range: PredicateExpression>: PredicateExpression where Wrapped.Output: Collection, Range.Output == Swift.Range<Wrapped.Output.Index> {
    public typealias Output = Wrapped.Output.SubSequence
    public let wrapped: Wrapped
    public let range: Range
    public init(wrapped: Wrapped, range: Range) {
      self.wrapped = wrapped
      self.range = range
    }
    public func evaluate(_ bindings: PredicateBindings) throws -> Output {
      let c = try wrapped.evaluate(bindings), r = try range.evaluate(bindings)
      guard r.lowerBound >= c.startIndex && r.upperBound <= c.endIndex else { throw PredicateError(.invalidInput("Range out of bounds")) }
      return c[r]
    }
  }
  public static func build_subscript<Wrapped, Range>(_ wrapped: Wrapped, _ range: Range) -> CollectionRangeSubscript<Wrapped, Range> { return CollectionRangeSubscript(wrapped: wrapped, range: range) }
}
extension PredicateExpressions.CollectionRangeSubscript: Codable where Wrapped: Codable, Range: Codable {
  public func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  public init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension PredicateExpressions.CollectionRangeSubscript: @unchecked Sendable where Wrapped: Sendable, Range: Sendable {}
extension PredicateExpressions.CollectionRangeSubscript: StandardPredicateExpression where Wrapped: StandardPredicateExpression, Range: StandardPredicateExpression {}

extension PredicateExpressions {
  public struct CollectionContainsCollection<Base: PredicateExpression, Other: PredicateExpression>: PredicateExpression where Base.Output: Collection, Other.Output: Collection, Base.Output.Element == Other.Output.Element, Base.Output.Element: Equatable {
    public typealias Output = Bool
    public let base: Base
    public let other: Other
    public init(base: Base, other: Other) {
      self.base = base
      self.other = other
    }
    public func evaluate(_ bindings: PredicateBindings) throws -> Output {
      let b = Array(try base.evaluate(bindings)), o = Array(try other.evaluate(bindings))
      if o.isEmpty { return true }
      if o.count > b.count { return false }
      for i in 0...(b.count - o.count) where Array(b[i..<(i + o.count)]) == o { return true }
      return false
    }
  }
  public static func build_contains<Base, Other>(_ base: Base, _ other: Other) -> CollectionContainsCollection<Base, Other> { return CollectionContainsCollection(base: base, other: other) }
}
extension PredicateExpressions.CollectionContainsCollection: Codable where Base: Codable, Other: Codable {
  public func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  public init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension PredicateExpressions.CollectionContainsCollection: @unchecked Sendable where Base: Sendable, Other: Sendable {}
extension PredicateExpressions.CollectionContainsCollection: StandardPredicateExpression where Base: StandardPredicateExpression, Other: StandardPredicateExpression {}

extension PredicateExpressions {
  public struct StringCaseInsensitiveCompare<Root: PredicateExpression, Other: PredicateExpression>: PredicateExpression where Root.Output: StringProtocol, Other.Output: StringProtocol {
    public typealias Output = ComparisonResult
    public let root: Root
    public let other: Other
    public init(root: Root, other: Other) {
      self.root = root
      self.other = other
    }
    public func evaluate(_ bindings: PredicateBindings) throws -> Output {
      return try root.evaluate(bindings).caseInsensitiveCompare(other.evaluate(bindings))
    }
  }
  public static func build_caseInsensitiveCompare<Root, Other>(_ root: Root, _ other: Other) -> StringCaseInsensitiveCompare<Root, Other> { return StringCaseInsensitiveCompare(root: root, other: other) }
}
extension PredicateExpressions.StringCaseInsensitiveCompare: Codable where Root: Codable, Other: Codable {
  public func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  public init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension PredicateExpressions.StringCaseInsensitiveCompare: @unchecked Sendable where Root: Sendable, Other: Sendable {}
extension PredicateExpressions.StringCaseInsensitiveCompare: StandardPredicateExpression where Root: StandardPredicateExpression, Other: StandardPredicateExpression {}

extension PredicateExpressions {
  public struct StringLocalizedStandardContains<Root: PredicateExpression, Other: PredicateExpression>: PredicateExpression where Root.Output: StringProtocol, Other.Output: StringProtocol {
    public typealias Output = Bool
    public let root: Root
    public let other: Other
    public init(root: Root, other: Other) {
      self.root = root
      self.other = other
    }
    public func evaluate(_ bindings: PredicateBindings) throws -> Output {
      return try root.evaluate(bindings).localizedStandardContains(other.evaluate(bindings))
    }
  }
  public static func build_localizedStandardContains<Root, Other>(_ root: Root, _ other: Other) -> StringLocalizedStandardContains<Root, Other> { return StringLocalizedStandardContains(root: root, other: other) }
}
extension PredicateExpressions.StringLocalizedStandardContains: Codable where Root: Codable, Other: Codable {
  public func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  public init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension PredicateExpressions.StringLocalizedStandardContains: @unchecked Sendable where Root: Sendable, Other: Sendable {}
extension PredicateExpressions.StringLocalizedStandardContains: StandardPredicateExpression where Root: StandardPredicateExpression, Other: StandardPredicateExpression {}

extension PredicateExpressions {
  public struct StringLocalizedCompare<Root: PredicateExpression, Other: PredicateExpression>: PredicateExpression where Root.Output: StringProtocol, Other.Output: StringProtocol {
    public typealias Output = ComparisonResult
    public let root: Root
    public let other: Other
    public init(root: Root, other: Other) {
      self.root = root
      self.other = other
    }
    public func evaluate(_ bindings: PredicateBindings) throws -> Output {
      return try root.evaluate(bindings).localizedCompare(other.evaluate(bindings))
    }
  }
  public static func build_localizedCompare<Root, Other>(_ root: Root, _ other: Other) -> StringLocalizedCompare<Root, Other> { return StringLocalizedCompare(root: root, other: other) }
}
extension PredicateExpressions.StringLocalizedCompare: Codable where Root: Codable, Other: Codable {
  public func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  public init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension PredicateExpressions.StringLocalizedCompare: @unchecked Sendable where Root: Sendable, Other: Sendable {}
extension PredicateExpressions.StringLocalizedCompare: StandardPredicateExpression where Root: StandardPredicateExpression, Other: StandardPredicateExpression {}

extension PredicateExpressions {
  public struct SequenceContainsWhere<LHS: PredicateExpression, RHS: PredicateExpression>: PredicateExpression
  where LHS.Output: Sequence, RHS.Output == Bool {
    public typealias Element = LHS.Output.Element
    public typealias Output = Bool
    public let sequence: LHS
    public let test: RHS
    public let variable: Variable<Element>
    public init(_ sequence: LHS, builder: (Variable<Element>) -> RHS) {
      self.sequence = sequence
      variable = Variable()
      test = builder(variable)
    }
    public func evaluate(_ bindings: PredicateBindings) throws -> Bool {
      var b = bindings
      return try sequence.evaluate(bindings).contains { b[variable] = $0; return try test.evaluate(b) }
    }
  }
  public struct SequenceAllSatisfy<LHS: PredicateExpression, RHS: PredicateExpression>: PredicateExpression
  where LHS.Output: Sequence, RHS.Output == Bool {
    public typealias Element = LHS.Output.Element
    public typealias Output = Bool
    public let sequence: LHS
    public let test: RHS
    public let variable: Variable<Element>
    public init(_ sequence: LHS, builder: (Variable<Element>) -> RHS) {
      self.sequence = sequence
      variable = Variable()
      test = builder(variable)
    }
    public func evaluate(_ bindings: PredicateBindings) throws -> Bool {
      var b = bindings
      return try sequence.evaluate(bindings).allSatisfy { b[variable] = $0; return try test.evaluate(b) }
    }
  }
  public struct Filter<LHS: PredicateExpression, RHS: PredicateExpression>: PredicateExpression
  where LHS.Output: Sequence, RHS.Output == Bool {
    public typealias Element = LHS.Output.Element
    public typealias Output = [Element]
    public let sequence: LHS
    public let filter: RHS
    public let variable: Variable<Element>
    public init(_ sequence: LHS, _ builder: (Variable<Element>) -> RHS) {
      self.sequence = sequence
      variable = Variable()
      filter = builder(variable)
    }
    public func evaluate(_ bindings: PredicateBindings) throws -> [Element] {
      var b = bindings
      return try sequence.evaluate(bindings).filter { b[variable] = $0; return try filter.evaluate(b) }
    }
  }
  public static func build_contains<LHS, RHS>(_ lhs: LHS, where builder: (Variable<LHS.Output.Element>) -> RHS)
    -> SequenceContainsWhere<LHS, RHS> {
    return SequenceContainsWhere(lhs, builder: builder)
  }
  public static func build_allSatisfy<LHS, RHS>(_ lhs: LHS, _ builder: (Variable<LHS.Output.Element>) -> RHS)
    -> SequenceAllSatisfy<LHS, RHS> {
    return SequenceAllSatisfy(lhs, builder: builder)
  }
  public static func build_filter<LHS, RHS>(_ lhs: LHS, _ builder: (Variable<LHS.Output.Element>) -> RHS) -> Filter<LHS, RHS> {
    return Filter(lhs, builder)
  }

  public struct OptionalFlatMap<LHS: PredicateExpression, Wrapped, RHS: PredicateExpression, Result>: PredicateExpression
  where LHS.Output == Optional<Wrapped> {
    public typealias Output = Optional<Result>
    public let wrapped: LHS
    public let transform: RHS
    public let variable: Variable<Wrapped>
    private let _unwrap: (RHS.Output) -> Result?
    public init(_ wrapped: LHS, _ builder: (Variable<Wrapped>) -> RHS) where RHS.Output == Result {
      self.wrapped = wrapped
      variable = Variable()
      transform = builder(variable)
      _unwrap = { $0 }
    }
    public init(_ wrapped: LHS, _ builder: (Variable<Wrapped>) -> RHS) where RHS.Output == Optional<Result> {
      self.wrapped = wrapped
      variable = Variable()
      transform = builder(variable)
      _unwrap = { $0 }
    }
    public func evaluate(_ bindings: PredicateBindings) throws -> Output {
      guard let w = try wrapped.evaluate(bindings) else { return nil }
      var b = bindings
      b[variable] = w
      return _unwrap(try transform.evaluate(b))
    }
  }
  public static func build_flatMap<LHS, RHS, Wrapped, Result>(_ wrapped: LHS, _ builder: (Variable<Wrapped>) -> RHS)
    -> OptionalFlatMap<LHS, Wrapped, RHS, Result> where RHS.Output == Result {
    return OptionalFlatMap(wrapped, builder)
  }
  public static func build_flatMap<LHS, RHS, Wrapped, Result>(_ wrapped: LHS, _ builder: (Variable<Wrapped>) -> RHS)
    -> OptionalFlatMap<LHS, Wrapped, RHS, Result> where RHS.Output == Optional<Result> {
    return OptionalFlatMap(wrapped, builder)
  }

  public struct ForcedUnwrap<Inner: PredicateExpression, Wrapped>: PredicateExpression where Inner.Output == Optional<Wrapped> {
    public typealias Output = Wrapped
    public let inner: Inner
    public init(_ inner: Inner) { self.inner = inner }
    public func evaluate(_ bindings: PredicateBindings) throws -> Wrapped {
      guard let v = try inner.evaluate(bindings) else { throw PredicateError(.forceUnwrapFailure("Found nil when unwrapping value of type '\(Inner.Output.self)'")) }
      return v
    }
  }
  public static func build_ForcedUnwrap<Inner, Wrapped>(_ inner: Inner) -> ForcedUnwrap<Inner, Wrapped> where Inner.Output == Optional<Wrapped> {
    return ForcedUnwrap(inner)
  }

  public struct NilLiteral<Wrapped>: StandardPredicateExpression, Codable, Sendable {
    public typealias Output = Optional<Wrapped>
    public init() {}
    public func evaluate(_ bindings: PredicateBindings) throws -> Optional<Wrapped> { return nil }
    public func encode(to encoder: Encoder) throws {}
    public init(from decoder: Decoder) throws {}
  }
  public static func build_NilLiteral<Wrapped>() -> NilLiteral<Wrapped> { return NilLiteral() }

  public struct ConditionalCast<Input: PredicateExpression, Desired>: PredicateExpression {
    public typealias Output = Optional<Desired>
    public let input: Input
    public init(_ input: Input) { self.input = input }
    public func evaluate(_ bindings: PredicateBindings) throws -> Optional<Desired> { return try input.evaluate(bindings) as? Desired }
  }
  public struct ForceCast<Input: PredicateExpression, Desired>: PredicateExpression {
    public typealias Output = Desired
    public let input: Input
    public init(_ input: Input) { self.input = input }
    public func evaluate(_ bindings: PredicateBindings) throws -> Desired {
      guard let v = try input.evaluate(bindings) as? Desired else {
        throw PredicateError(.forceCastFailure("Could not cast a value of type '\(Input.Output.self)' to '\(Desired.self)'"))
      }
      return v
    }
  }
  public struct TypeCheck<Input: PredicateExpression, Desired>: PredicateExpression {
    public typealias Output = Bool
    public let input: Input
    public init(_ input: Input) { self.input = input }
    public func evaluate(_ bindings: PredicateBindings) throws -> Bool { return try input.evaluate(bindings) is Desired }
  }

  public struct DictionaryKeySubscript<Wrapped: PredicateExpression, Key: PredicateExpression, Value>: PredicateExpression
  where Wrapped.Output == Dictionary<Key.Output, Value> {
    public typealias Output = Optional<Value>
    public let wrapped: Wrapped
    public let key: Key
    public init(wrapped: Wrapped, key: Key) {
      self.wrapped = wrapped
      self.key = key
    }
    public func evaluate(_ bindings: PredicateBindings) throws -> Optional<Value> { return try wrapped.evaluate(bindings)[key.evaluate(bindings)] }
  }
  public struct DictionaryKeyDefaultValueSubscript<Wrapped: PredicateExpression, Key: PredicateExpression, Default: PredicateExpression>: PredicateExpression
  where Wrapped.Output == Dictionary<Key.Output, Default.Output> {
    public typealias Output = Default.Output
    public let wrapped: Wrapped
    public let key: Key
    public let `default`: Default
    public init(wrapped: Wrapped, key: Key, `default`: Default) {
      self.wrapped = wrapped
      self.key = key
      self.default = `default`
    }
    public func evaluate(_ bindings: PredicateBindings) throws -> Default.Output {
      let fallback = try self.default.evaluate(bindings)
      return try wrapped.evaluate(bindings)[key.evaluate(bindings), default: fallback]
    }
  }
  public static func build_subscript<Wrapped, Key, Value>(_ wrapped: Wrapped, _ key: Key) -> DictionaryKeySubscript<Wrapped, Key, Value> {
    return DictionaryKeySubscript(wrapped: wrapped, key: key)
  }
  public static func build_subscript<Wrapped, Key, Default>(_ wrapped: Wrapped, _ key: Key, default: Default)
    -> DictionaryKeyDefaultValueSubscript<Wrapped, Key, Default> {
    return DictionaryKeyDefaultValueSubscript(wrapped: wrapped, key: key, default: `default`)
  }

  public struct PredicateEvaluate<Condition: PredicateExpression, each Input: PredicateExpression>: PredicateExpression
  where Condition.Output == Predicate<repeat (each Input).Output> {
    public typealias Output = Bool
    public let predicate: Condition
    public let input: (repeat each Input)
    public init(predicate: Condition, input: repeat each Input) {
      self.predicate = predicate
      self.input = (repeat each input)
    }
    public func evaluate(_ bindings: PredicateBindings) throws -> Bool {
      let values = (repeat try (each input).evaluate(bindings))
      return try predicate.evaluate(bindings).evaluate(repeat each values)
    }
  }
  public static func build_evaluate<Condition, each Input>(_ predicate: Condition, _ input: repeat each Input)
    -> PredicateEvaluate<Condition, repeat each Input> {
    return PredicateEvaluate(predicate: predicate, input: repeat each input)
  }
}

extension PredicateExpressions.SequenceContainsWhere: Codable where LHS: Codable, RHS: Codable {
  public func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  public init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension PredicateExpressions.SequenceContainsWhere: @unchecked Sendable where LHS: Sendable, RHS: Sendable {}
extension PredicateExpressions.SequenceContainsWhere: StandardPredicateExpression where LHS: StandardPredicateExpression, RHS: StandardPredicateExpression {}
extension PredicateExpressions.SequenceAllSatisfy: Codable where LHS: Codable, RHS: Codable {
  public func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  public init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension PredicateExpressions.SequenceAllSatisfy: @unchecked Sendable where LHS: Sendable, RHS: Sendable {}
extension PredicateExpressions.SequenceAllSatisfy: StandardPredicateExpression where LHS: StandardPredicateExpression, RHS: StandardPredicateExpression {}
extension PredicateExpressions.Filter: Codable where LHS: Codable, RHS: Codable {
  public func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  public init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension PredicateExpressions.Filter: @unchecked Sendable where LHS: Sendable, RHS: Sendable {}
extension PredicateExpressions.Filter: StandardPredicateExpression where LHS: StandardPredicateExpression, RHS: StandardPredicateExpression {}
extension PredicateExpressions.OptionalFlatMap: Codable where LHS: Codable, RHS: Codable {
  public func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  public init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension PredicateExpressions.OptionalFlatMap: @unchecked Sendable where LHS: Sendable, RHS: Sendable {}
extension PredicateExpressions.OptionalFlatMap: StandardPredicateExpression where LHS: StandardPredicateExpression, RHS: StandardPredicateExpression {}
extension PredicateExpressions.ForcedUnwrap: Codable where Inner: Codable {
  public func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  public init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension PredicateExpressions.ForcedUnwrap: @unchecked Sendable where Inner: Sendable {}
extension PredicateExpressions.ForcedUnwrap: StandardPredicateExpression where Inner: StandardPredicateExpression {}
extension PredicateExpressions.ConditionalCast: Codable where Input: Codable {
  public func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  public init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension PredicateExpressions.ConditionalCast: @unchecked Sendable where Input: Sendable {}
extension PredicateExpressions.ConditionalCast: StandardPredicateExpression where Input: StandardPredicateExpression {}
extension PredicateExpressions.ForceCast: Codable where Input: Codable {
  public func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  public init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension PredicateExpressions.ForceCast: @unchecked Sendable where Input: Sendable {}
extension PredicateExpressions.ForceCast: StandardPredicateExpression where Input: StandardPredicateExpression {}
extension PredicateExpressions.TypeCheck: Codable where Input: Codable {
  public func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  public init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension PredicateExpressions.TypeCheck: @unchecked Sendable where Input: Sendable {}
extension PredicateExpressions.TypeCheck: StandardPredicateExpression where Input: StandardPredicateExpression {}
extension PredicateExpressions.DictionaryKeySubscript: Codable where Wrapped: Codable, Key: Codable {
  public func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  public init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension PredicateExpressions.DictionaryKeySubscript: @unchecked Sendable where Wrapped: Sendable, Key: Sendable {}
extension PredicateExpressions.DictionaryKeySubscript: StandardPredicateExpression where Wrapped: StandardPredicateExpression, Key: StandardPredicateExpression {}
extension PredicateExpressions.DictionaryKeyDefaultValueSubscript: Codable where Wrapped: Codable, Key: Codable, Default: Codable {
  public func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  public init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension PredicateExpressions.DictionaryKeyDefaultValueSubscript: @unchecked Sendable where Wrapped: Sendable, Key: Sendable, Default: Sendable {}
extension PredicateExpressions.DictionaryKeyDefaultValueSubscript: StandardPredicateExpression where Wrapped: StandardPredicateExpression, Key: StandardPredicateExpression, Default: StandardPredicateExpression {}
extension PredicateExpressions.PredicateEvaluate: Codable where Condition: Codable, repeat each Input: Codable {
  public func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  public init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension PredicateExpressions.PredicateEvaluate: @unchecked Sendable where Condition: Sendable, repeat each Input: Sendable {}
extension PredicateExpressions.PredicateEvaluate: StandardPredicateExpression
where Condition: StandardPredicateExpression, repeat each Input: StandardPredicateExpression {}
