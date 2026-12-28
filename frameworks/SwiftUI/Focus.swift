// Focus: FocusState and the modifiers that bind it, and focused values.

/// The field `.focused(...)` ties to a focus state: the state's storage
/// and, for a value focus state, the value meaning this field. Targets
/// made by rebuilds for the same storage and value are equal, so the
/// environment of the views under them is unchanged.
class _FocusTarget: Equatable {
  var isFocused: Bool { return false }
  func isFocusedGet() -> Bool { return isFocused }
  func set(_ focused: Bool) {}
  func isSame(as other: _FocusTarget) -> Bool { return false }
  static func == (a: _FocusTarget, b: _FocusTarget) -> Bool { return a === b || a.isSame(as: b) }
}
/// `.focused($isFocused)`.
final class _BoolFocusTarget: _FocusTarget {
  let box: _FocusBox<Bool>
  init(_ box: _FocusBox<Bool>) { self.box = box }
  override var isFocused: Bool { return box.value }
  override func set(_ focused: Bool) { box.value = focused }
  override func isSame(as other: _FocusTarget) -> Bool { return (other as? _BoolFocusTarget)?.box === box }
}
/// `.focused($field, equals: value)`.
final class _ValueFocusTarget<V: Hashable>: _FocusTarget {
  let box: _FocusBox<V>
  let value: V
  init(_ box: _FocusBox<V>, _ value: V) {
    self.box = box
    self.value = value
  }
  override var isFocused: Bool { return box.value == value }
  override func set(_ focused: Bool) {
    if focused {
      box.value = value
    } else if box.value == value {
      box.value = box.resetValue
    }
  }
  override func isSame(as other: _FocusTarget) -> Bool {
    guard let o = other as? _ValueFocusTarget<V> else { return false }
    return o.box === box && o.value == value
  }
}

@frozen @propertyWrapper
public struct FocusState<Value: Hashable>: DynamicProperty {
  // Apple's layout: the value, its location (once installed), the value it
  // resets to.
  @usableFromInline internal var _value: Value
  @usableFromInline internal var _box: _FocusBox<Value>?
  @usableFromInline internal var _reset: Value

  /// As in Apple's SDK, a focus binding wraps a SwiftUI Binding (programs
  /// read its words directly: transaction, location, value).
  @propertyWrapper @frozen
  public struct Binding {
    @usableFromInline internal var binding: SwiftUI.Binding<Value>
    @inlinable internal init(binding: SwiftUI.Binding<Value>) { self.binding = binding }
    public var wrappedValue: Value {
      get { return binding.wrappedValue }
      nonmutating set { binding.wrappedValue = newValue }
    }
    public var projectedValue: Binding { return self }
    /// The focus state's storage (or the stand-in a binding was made with).
    internal var _box: _FocusBox<Value> {
      if let box = binding.location as? _FocusBox<Value> { return box }
      return _FocusBox(binding.wrappedValue, reset: binding.wrappedValue)
    }
  }
  public var wrappedValue: Value {
    get { return _box?.value ?? _value }
    nonmutating set { _box?.value = newValue }
  }
  public var projectedValue: Binding {
    let box = _box ?? _FocusBox(_value, reset: _reset)
    return Binding(binding: SwiftUI.Binding(location: box, transaction: Transaction()))
  }
}
extension FocusState {
  public init() where Value == Bool {
    _value = false
    _box = nil
    _reset = false
  }
  public init<T: Hashable>() where Value == T? {
    _value = nil
    _box = nil
    _reset = nil
  }
}
@usableFromInline
final class _FocusBox<Value>: AnyLocation<Value>, _PrunableState {
  var value: Value {
    didSet {
      if !_bn_sameValue(oldValue, value) {
        if _debugRebuild { _dbg("bitten: focus \(Value.self) changed") }
        _bn_invalidate(owner, placeID: placeID)
      }
    }
  }
  let resetValue: Value
  weak var owner: _RenderContext?
  /// The place whose view keeps the focus state.
  var placeID = -1
  init(_ v: Value, reset: Value) {
    value = v
    resetValue = reset
    super.init()
  }
  override func get() -> Value { return value }
  override func set(_ newValue: Value, transaction: Transaction) { value = newValue }
}
extension FocusState: _GraphInstallable {
  mutating func _install(key: String, inputs: _ViewInputs) {
    let initial = _value
    let reset = _reset
    let context = inputs.base.context
    let box = context.store(key) { _FocusBox(initial, reset: reset) }
    box.owner = context
    box.placeID = context.installPlaceID
    _box = box
  }
}
extension View {
  public func focused(_ condition: FocusState<Bool>.Binding) -> some View {
    return environment(\._focus, _BoolFocusTarget(condition._box))
  }
  public func focused<V: Hashable>(_ binding: FocusState<V>.Binding, equals value: V) -> some View {
    return environment(\._focus, _ValueFocusTarget(binding._box, value))
  }
  public func focusable(_ isFocusable: Bool = true) -> some View { return self }
  public func focusEffectDisabled(_ disabled: Bool = true) -> some View { return self }
  public func focusedSceneValue<T>(_ keyPath: WritableKeyPath<FocusedValues, T?>, _ value: T) -> some View { return self }
  public func focusedValue<T>(_ keyPath: WritableKeyPath<FocusedValues, T?>, _ value: T) -> some View { return self }
}

// MARK: - focused values

public protocol FocusedValueKey {
  associatedtype Value
}
public struct FocusedValues {
  internal var values: [ObjectIdentifier: Any] = [:]
  public subscript<K: FocusedValueKey>(key: K.Type) -> K.Value? {
    get { return values[ObjectIdentifier(key)] as? K.Value }
    set { values[ObjectIdentifier(key)] = newValue }
  }
}
