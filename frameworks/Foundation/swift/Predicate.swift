// Predicate: a condition over values, built by the #Predicate macro as a
// tree of PredicateExpressions and evaluated against inputs bound to its
// variables. (Archiving predicates is not supported: encoding or decoding
// an expression throws.)

@freestanding(expression)
public macro Predicate<each Input>(_ body: (repeat each Input) -> Bool) -> Predicate<repeat each Input> =
  #externalMacro(module: "FoundationMacros", type: "PredicateMacro")

/// The macro on this toolchain names the type "FoundationEssentials.Predicate"
/// (Linux's module); this makes that name the Foundation type.
public enum FoundationEssentials {
  public typealias Predicate<each Input> = Foundation.Predicate<repeat each Input>
}

public protocol PredicateExpression<Output> {
  associatedtype Output
  func evaluate(_ bindings: PredicateBindings) throws -> Output
}
public protocol StandardPredicateExpression<Output>: PredicateExpression, Codable, Sendable {}

public struct PredicateError: Error, Hashable, CustomDebugStringConvertible {
  internal enum _Kind: Hashable, Sendable {
    case undefinedVariable, forceUnwrapFailure(String?), forceCastFailure(String?), invalidInput(String?), archiving
  }
  internal let _kind: _Kind
  internal init(_ kind: _Kind) { _kind = kind }
  public static let undefinedVariable = PredicateError(.undefinedVariable)
  public static let forceUnwrapFailure = PredicateError(.forceUnwrapFailure(nil))
  public static let forceCastFailure = PredicateError(.forceCastFailure(nil))
  public static let invalidInput = PredicateError(.invalidInput(nil))
  public var debugDescription: String {
    switch _kind {
    case .undefinedVariable: return "Encountered an undefined variable"
    case .forceUnwrapFailure(let s): return s ?? "Attempted to force unwrap a nil value"
    case .forceCastFailure(let s): return s ?? "Failed to cast a value to the desired type"
    case .invalidInput(let s): return s ?? "The provided input was invalid"
    case .archiving: return "Predicates cannot be archived here"
    }
  }
  public static func == (a: Self, b: Self) -> Bool {
    switch (a._kind, b._kind) {
    case (.undefinedVariable, .undefinedVariable), (.forceUnwrapFailure, .forceUnwrapFailure),
         (.forceCastFailure, .forceCastFailure), (.invalidInput, .invalidInput), (.archiving, .archiving): return true
    default: return false
    }
  }
  public func hash(into h: inout Hasher) {
    switch _kind {
    case .undefinedVariable: h.combine(0)
    case .forceUnwrapFailure: h.combine(1)
    case .forceCastFailure: h.combine(2)
    case .invalidInput: h.combine(3)
    case .archiving: h.combine(4)
    }
  }
}

/// Values bound to a predicate's variables while it is evaluated.
public struct PredicateBindings {
  private var storage: [(id: PredicateExpressions.VariableID, value: Any)] = []
  public init<each T>(_ value: repeat (PredicateExpressions.Variable<each T>, each T)) {
    repeat storage.append(((each value).0.key, (each value).1))
  }
  public subscript<T>(_ variable: PredicateExpressions.Variable<T>) -> T? {
    get { return storage.first { $0.id == variable.key }?.value as? T }
    set {
      let at = storage.firstIndex { $0.id == variable.key }
      if let v = newValue {
        if let at { storage[at].value = v } else { storage.append((variable.key, v)) }
      } else if let at {
        storage.remove(at: at)
      }
    }
  }
  /// The values bound to some variables, bound to others too.
  internal func _rebound(from: [PredicateExpressions.VariableID], to: [PredicateExpressions.VariableID]) -> Self {
    var copy = self
    for (a, b) in zip(from, to) {
      if let v = storage.first(where: { $0.id == a })?.value { copy.storage.append((b, v)) }
    }
    return copy
  }
  public func binding<T>(_ variable: PredicateExpressions.Variable<T>, to value: T) -> Self {
    var copy = self
    copy[variable] = value
    return copy
  }
}
extension PredicateBindings: @unchecked Sendable {}

public struct Predicate<each Input>: Sendable {
  internal var _expression: any StandardPredicateExpression<Bool>
  public var expression: any StandardPredicateExpression<Bool> { return _expression }
  public let variable: (repeat PredicateExpressions.Variable<each Input>)
  public init(_ builder: (repeat PredicateExpressions.Variable<each Input>) -> any StandardPredicateExpression<Bool>) {
    variable = (repeat _makeVariable((each Input).self))
    _expression = builder(repeat each variable)
  }
  internal init(_variables: (repeat PredicateExpressions.Variable<each Input>), expression: any StandardPredicateExpression<Bool>) {
    variable = _variables
    _expression = expression
  }
  public func evaluate(_ input: repeat each Input) throws -> Bool {
    return try expression.evaluate(PredicateBindings(repeat (each variable, each input)))
  }
}
private func _makeVariable<T>(_: T.Type) -> PredicateExpressions.Variable<T> { return PredicateExpressions.Variable<T>() }

extension Predicate {
  /// Always (or never) true.
  public static var `true`: Self {
    return Predicate(_variables: (repeat _makeVariable((each Input).self)), expression: PredicateExpressions.Value(true))
  }
  public static var `false`: Self {
    return Predicate(_variables: (repeat _makeVariable((each Input).self)), expression: PredicateExpressions.Value(false))
  }
}

extension Sequence {
  public func filter(_ predicate: Predicate<Element>) throws -> [Element] {
    return try filter { try predicate.evaluate($0) }
  }
}

@frozen public enum PredicateExpressions {}
extension PredicateExpressions: Sendable {}

extension Predicate {
  /// All the subpredicates hold (true when there are none).
  public init(all subpredicates: some BidirectionalCollection<Self>) where repeat each Input: Sendable {
    self = Predicate._combined(Array(subpredicates), all: true)
  }
  /// Any of the subpredicates holds (false when there are none).
  public init(any subpredicates: some BidirectionalCollection<Self>) where repeat each Input: Sendable {
    self = Predicate._combined(Array(subpredicates), all: false)
  }
  private static func _combined(_ parts: [Self], all: Bool) -> Self {
    // a fresh predicate's variables stand for the joined one's inputs
    let base = Predicate.true
    let outer = base._variableIDs
    let joined = parts.map { ($0.expression, $0._variableIDs) }
    let check: (PredicateBindings) throws -> Bool = { bindings in
      for (expression, ids) in joined {
        let r = try expression.evaluate(bindings._rebound(from: outer, to: ids))
        if r != all { return r }
      }
      return all
    }
    return base._replacing(expression: _Combined(check: check))
  }
  /// The same variables with another expression.
  internal func _replacing(expression: any StandardPredicateExpression<Bool>) -> Self {
    var copy = self
    copy._expression = expression
    return copy
  }
  /// The keys of the predicate's variables, in order.
  internal var _variableIDs: [PredicateExpressions.VariableID] {
    var ids: [PredicateExpressions.VariableID] = []
    repeat ids.append((each variable).key)
    return ids
  }
}

/// The predicates `init(all:)` and `init(any:)` join, evaluated with the
/// outer predicate's inputs.
internal struct _Combined: StandardPredicateExpression {
  typealias Output = Bool
  let check: (PredicateBindings) throws -> Bool
  init(check: @escaping (PredicateBindings) throws -> Bool) { self.check = check }
  func evaluate(_ bindings: PredicateBindings) throws -> Bool { return try check(bindings) }
  func encode(to encoder: Encoder) throws { throw _predicateArchivingUnsupported() }
  init(from decoder: Decoder) throws { throw _predicateArchivingUnsupported() }
}
extension _Combined: @unchecked Sendable {}
