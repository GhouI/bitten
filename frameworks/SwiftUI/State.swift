// State and bindings, and the property wrappers that own reference types.
// State, Binding, StateObject and ObservedObject are @frozen in Apple's
// SwiftUI and programs initialise them inline, so their stored properties
// are Apple's.

/// Where a piece of state lives once a view is attached to the graph.
open class AnyLocationBase {
  init() {}
}
open class AnyLocation<Value>: AnyLocationBase {
  open func get() -> Value { fatalError("abstract") }
  open func set(_ value: Value, transaction: Transaction) { fatalError("abstract") }
}
final class StoredLocation<Value>: AnyLocation<Value>, _PrunableState {
  /// The value, read and written under a lock: tasks set state from any
  /// thread while the main thread builds views reading it.
  private var _value: Value
  var value: Value {
    get {
      _bn_swiftui_lock(_bn_stateLock)
      defer { _bn_swiftui_unlock(_bn_stateLock) }
      return _value
    }
    set {
      _bn_swiftui_lock(_bn_stateLock)
      let old = _value
      _value = newValue
      _bn_swiftui_unlock(_bn_stateLock)
      _ = old   // released outside the lock
    }
  }
  /// The host whose graph keeps this state (none outside a graph), and the
  /// place whose view owns it (re-evaluated when it changes).
  weak var owner: _RenderContext?
  var placeID = -1
  init(_ value: Value) { _value = value }
  func attach(owner: _RenderContext, placeID: Int) {
    _bn_swiftui_lock(_bn_stateLock)
    self.owner = owner
    self.placeID = placeID
    _bn_swiftui_unlock(_bn_stateLock)
  }
  override func get() -> Value { return value }
  override func set(_ value: Value, transaction: Transaction) {
    _bn_swiftui_lock(_bn_stateLock)
    let old = _value
    _value = value
    let o = owner
    let pid = placeID
    _bn_swiftui_unlock(_bn_stateLock)
    // As SwiftUI: storing the value already there changes nothing on screen.
    if !_bn_sameValue(old, value) {
      if _debugRebuild { _dbg("bitten: state \(Value.self) changed") }
      _bn_invalidate(o, placeID: pid)
    }
  }
}
/// Guards stored state's values (held for a copy, never while calling out).
internal let _bn_stateLock: UnsafeMutablePointer<UInt32> = {
  let l = UnsafeMutablePointer<UInt32>.allocate(capacity: 1)
  l.initialize(to: 0)
  return l
}()

/// A change to state kept in `owner`'s graph: the place `placeID` names is
/// re-evaluated (or, with none, every place) and that host rebuilds (it
/// hands new values on to any it hosts in turn); without an owner, every
/// host does.
internal func _bn_invalidate(_ owner: _RenderContext?, placeID: Int = -1) {
  if let o = owner { o.invalidate(placeID: placeID) } else { _GraphHost.invalidate() }
}

/// Whether `a` and `b` are the same value, as far as can be told: equal
/// when the type is Equatable (false when it can't be compared).
internal func _bn_sameValue<T>(_ a: T, _ b: T) -> Bool {
  guard let ea = a as? any Equatable else { return false }
  return ea._bn_isEqual(to: b)
}
extension Equatable {
  internal func _bn_isEqual(to other: Any) -> Bool {
    guard let o = other as? Self else { return false }
    return self == o
  }
}
/// A value that never changes (`Binding.constant`): writes go nowhere, so
/// copies of the binding can't change each other's value.
final class ConstantLocation<Value>: AnyLocation<Value> {
  let value: Value
  init(_ value: Value) { self.value = value }
  override func get() -> Value { return value }
  override func set(_ value: Value, transaction: Transaction) {}
}
final class FunctionalLocation<Value>: AnyLocation<Value> {
  let getter: () -> Value
  let setter: (Value, Transaction) -> Void
  init(get: @escaping () -> Value, set: @escaping (Value, Transaction) -> Void) {
    getter = get
    setter = set
  }
  override func get() -> Value { return getter() }
  override func set(_ value: Value, transaction: Transaction) { setter(value, transaction) }
}

/// Animation and other context for a state change.
@frozen public struct Transaction {
  @usableFromInline internal var plist: PropertyList
  @inlinable public init() { plist = PropertyList() }
}
@frozen public struct PropertyList {
  @usableFromInline internal var elements: AnyObject?
  @inlinable public init() { elements = nil }
}

@frozen @propertyWrapper
public struct State<Value>: DynamicProperty {
  @usableFromInline internal var _value: Value
  @usableFromInline internal var _location: AnyLocation<Value>?

  @inlinable public init(wrappedValue value: Value) {
    _value = value
    _location = nil
  }
  @inlinable public init(initialValue value: Value) {
    _value = value
    _location = nil
  }

  /// The storage is attached when the view first appears; until then (and
  /// for values outside a view graph) the inline value is used.
  public var wrappedValue: Value {
    get { return _location?.get() ?? _value }
    nonmutating set { _location?.set(newValue, transaction: Transaction()) }
  }
  public var projectedValue: Binding<Value> {
    let location = _location ?? StoredLocation(_value)
    return Binding(location: location, transaction: Transaction())
  }
  public mutating func update() {
    if _location == nil { _location = StoredLocation(_value) }
  }
}
extension State: _GraphInstallable {
  mutating func _install(key: String, inputs: _ViewInputs) {
    let initial = _value
    let context = inputs.base.context
    let box = context.store(key) { StoredLocation(initial) }
    box.attach(owner: context, placeID: context.installPlaceID)
    _location = box
  }
}
extension ObservedObject: _GraphInstallable {
  mutating func _install(key: String, inputs: _ViewInputs) {
    _ObservedObjectWatch.watch(wrappedValue, key: key, inputs: inputs)
  }
}
/// Rebuilds the host when an observed object announces a change. One
/// subscription per property and object.
final class _ObservedObjectWatch: _PrunableState {
  var object: ObjectIdentifier?
  var cancellable: AnyCancellable?
  /// The place whose view watches (re-evaluated on a change).
  var placeID = -1
  static func watch<O: ObservableObject>(_ o: O, key: String, inputs: _ViewInputs) {
    let context = inputs.base.context
    let w = context.store(key + "#watch") { _ObservedObjectWatch() }
    w.placeID = context.installPlaceID
    if w.object == ObjectIdentifier(o) { return }
    w.object = ObjectIdentifier(o)
    // Weakly: the object usually outlives the view, and holding the host's
    // context from its publisher would keep the whole tree alive.
    w.cancellable = o.objectWillChange.sink { [weak context, weak w] _ in
      if _debugRebuild { _dbg("bitten: \(O.self) will change") }
      context?.invalidate(placeID: w?.placeID ?? -1)
    }
  }
  deinit { cancellable?.cancel() }
}
extension StateObject: _GraphInstallable {
  /// The object made the first time the view is in the graph, kept at its
  /// place for as long as the view stays (the thunk a rebuilt view brings
  /// is not run again); a view that already holds its object (updated, or
  /// a value installed before) keeps the graph's, and is watched the same.
  mutating func _install(key: String, inputs: _ViewInputs) {
    let box: _ObjectBox<ObjectType>
    switch storage {
    case .initially(let make):
      box = inputs.base.context.store(key) { _ObjectBox(make()) }
    case .object(let held):
      box = inputs.base.context.store(key) { _ObjectBox(held.wrappedValue) }
    }
    storage = .object(ObservedObject(wrappedValue: box.object))
    _ObservedObjectWatch.watch(box.object, key: key, inputs: inputs)
  }
}
extension LazyState: _GraphInstallable {
  mutating func _install(key: String, inputs: _ViewInputs) {
    let me = self
    let context = inputs.base.context
    let box = context.store(key) { _LazyStateBox(me._resolved()) }
    box.attach(owner: context, placeID: context.installPlaceID)
    _box = box
  }
}
final class _ObjectBox<T: AnyObject>: _PrunableState {
  let object: T
  init(_ o: T) { object = o }
}

extension State where Value: ExpressibleByNilLiteral {
  @inlinable public init() { self.init(wrappedValue: nil) }
}

@frozen @propertyWrapper @dynamicMemberLookup
public struct Binding<Value> {
  public var transaction: Transaction
  @usableFromInline internal var location: AnyLocation<Value>
  @usableFromInline internal var _value: Value

  init(location: AnyLocation<Value>, transaction: Transaction) {
    self.location = location
    self.transaction = transaction
    self._value = location.get()
  }
  public init(get: @escaping () -> Value, set: @escaping (Value) -> Void) {
    self.init(location: FunctionalLocation(get: get, set: { v, _ in set(v) }), transaction: Transaction())
  }
  public init(get: @escaping () -> Value, set: @escaping (Value, Transaction) -> Void) {
    self.init(location: FunctionalLocation(get: get, set: set), transaction: Transaction())
  }
  public init(projectedValue: Binding<Value>) { self = projectedValue }
  public static func constant(_ value: Value) -> Binding<Value> {
    return Binding(location: ConstantLocation(value), transaction: Transaction())
  }

  public var wrappedValue: Value {
    get { return location.get() }
    nonmutating set { location.set(newValue, transaction: transaction) }
  }
  public var projectedValue: Binding<Value> { return self }

  public subscript<Subject>(dynamicMember keyPath: WritableKeyPath<Value, Subject>) -> Binding<Subject> {
    let base = location
    return Binding<Subject>(location: FunctionalLocation(
      get: { base.get()[keyPath: keyPath] },
      set: { v, t in
        var whole = base.get()
        whole[keyPath: keyPath] = v
        base.set(whole, transaction: t)
      }), transaction: transaction)
  }
  public func animation(_ animation: Animation? = .default) -> Binding<Value> {
    var t = transaction
    t.animation = animation
    return self.transaction(t)
  }
  public func transaction(_ transaction: Transaction) -> Binding<Value> {
    var b = self
    b.transaction = transaction
    return b
  }
}
extension Binding: DynamicProperty {}
/// A binding to a collection is a collection of bindings to its elements.
extension Binding: Sequence where Value: MutableCollection {
  public typealias Element = Binding<Value.Element>
  public typealias Iterator = IndexingIterator<Binding<Value>>
  public typealias SubSequence = Slice<Binding<Value>>
}
extension Binding: Collection where Value: MutableCollection {
  public typealias Index = Value.Index
  public typealias Indices = Value.Indices
  public var startIndex: Value.Index { return wrappedValue.startIndex }
  public var endIndex: Value.Index { return wrappedValue.endIndex }
  public var indices: Value.Indices { return wrappedValue.indices }
  public func index(after i: Value.Index) -> Value.Index { return wrappedValue.index(after: i) }
  public func formIndex(after i: inout Value.Index) { wrappedValue.formIndex(after: &i) }
  public subscript(position: Value.Index) -> Binding<Value.Element> {
    let base = location
    return Binding<Value.Element>(location: FunctionalLocation(
      get: { base.get()[position] },
      set: { v, t in
        var whole = base.get()
        whole[position] = v
        base.set(whole, transaction: t)
      }), transaction: transaction)
  }
}
extension Binding: BidirectionalCollection where Value: BidirectionalCollection, Value: MutableCollection {
  public func index(before i: Value.Index) -> Value.Index { return wrappedValue.index(before: i) }
  public func formIndex(before i: inout Value.Index) { wrappedValue.formIndex(before: &i) }
}
extension Binding: RandomAccessCollection where Value: MutableCollection, Value: RandomAccessCollection {}
extension Binding: Identifiable where Value: Identifiable {
  public var id: Value.ID { return wrappedValue.id }
}

@frozen @propertyWrapper
public struct ObservedObject<ObjectType: ObservableObject>: DynamicProperty {
  @usableFromInline internal var _seed = 0
  public var wrappedValue: ObjectType
  public init(wrappedValue: ObjectType) { self.wrappedValue = wrappedValue }
  public init(initialValue: ObjectType) { self.wrappedValue = initialValue }
  public var projectedValue: Wrapper { return Wrapper(root: wrappedValue) }

  @dynamicMemberLookup @frozen
  public struct Wrapper {
    let root: ObjectType
    public subscript<Subject>(dynamicMember keyPath: ReferenceWritableKeyPath<ObjectType, Subject>) -> Binding<Subject> {
      let r = root
      return Binding(get: { r[keyPath: keyPath] }, set: { r[keyPath: keyPath] = $0 })
    }
  }
}

@frozen @propertyWrapper
public struct StateObject<ObjectType: ObservableObject>: DynamicProperty {
  @usableFromInline @frozen internal enum Storage {
    case initially(() -> ObjectType)
    case object(ObservedObject<ObjectType>)
  }
  @usableFromInline internal var storage: Storage

  @inlinable public init(wrappedValue thunk: @autoclosure @escaping () -> ObjectType) {
    storage = .initially(thunk)
  }
  public var wrappedValue: ObjectType {
    switch storage {
    case .initially(let make): return _StateObjectCache.object(for: make)
    case .object(let o): return o.wrappedValue
    }
  }
  public var projectedValue: ObservedObject<ObjectType>.Wrapper {
    return ObservedObject(wrappedValue: wrappedValue).projectedValue
  }
  public mutating func update() {
    if case .initially(let make) = storage {
      storage = .object(ObservedObject(wrappedValue: _StateObjectCache.object(for: make)))
    }
  }
}

/// Before a StateObject is attached to the graph, accessing its wrappedValue
/// creates a fresh instance (as in SwiftUI, which warns that unattached
/// access constructs a new object each time).
enum _StateObjectCache {
  static func object<T: AnyObject>(for make: () -> T) -> T {
    let made = make()
    return made
  }
}

@propertyWrapper
public struct NSApplicationDelegateAdaptor<DelegateType: NSObject & NSApplicationDelegate>: DynamicProperty {
  @MainActor public init(_ delegateType: DelegateType.Type = DelegateType.self) {
    _AppHost.shared.installDelegate(DelegateType.self)
  }
  @MainActor public var wrappedValue: DelegateType {
    return _AppHost.shared.makeDelegate() as! DelegateType
  }
}
extension NSApplicationDelegateAdaptor where DelegateType: ObservableObject {
  /// An observable delegate is in the environment of every scene, and its
  /// changes evaluate the app again.
  @MainActor public init(_ delegateType: DelegateType.Type = DelegateType.self) {
    let host = _AppHost.shared
    host.installDelegate(DelegateType.self)
    host.watchDelegate = { d, inputs in
      guard let object = d as? DelegateType else { return }
      _ObservedObjectWatch.watch(object, key: "delegate", inputs: inputs)
      host.config.environment = [{ $0[keyPath: DelegateType.environmentStore] = object }]
    }
  }
  @MainActor public var projectedValue: ObservedObject<DelegateType>.Wrapper { return ObservedObject(wrappedValue: wrappedValue).projectedValue }
}

/// State whose initial value is computed on first use (`@State var model =
/// Model()` for observable classes). Frozen with its storage first, as
/// Apple's: programs write `.value(...)` storage into it directly.
@frozen @propertyWrapper
public struct LazyState<Value>: DynamicProperty {
  @usableFromInline internal enum Storage {
    case value(Value)
    case initially(() -> Value)
  }
  @usableFromInline internal var storage: Storage
  /// The graph's storage, once the view is installed.
  @usableFromInline internal var _box: _LazyStateBox<Value>?

  public init(wrappedValue thunk: @autoclosure @escaping () -> Value) {
    storage = .initially(thunk)
    _box = nil
  }
  /// The value, made from the initial thunk if needed.
  internal func _resolved() -> Value {
    switch storage {
    case .value(let v): return v
    case .initially(let make): return make()
    }
  }
  internal var _location: _LazyStateBox<Value> {
    if let b = _box { return b }
    return _LazyStateBox(_resolved())
  }
  public var wrappedValue: Value {
    get { return _location.value }
    nonmutating set { _location.value = newValue }
  }
  public var projectedValue: Binding<Value> {
    let b = _location
    return Binding(get: { b.value }, set: { b.value = $0 })
  }
}

@usableFromInline
internal final class _LazyStateBox<Value>: _PrunableState {
  private var _value: Value
  var value: Value {
    get {
      _bn_swiftui_lock(_bn_stateLock)
      defer { _bn_swiftui_unlock(_bn_stateLock) }
      return _value
    }
    set {
      _bn_swiftui_lock(_bn_stateLock)
      let old = _value
      _value = newValue
      let o = owner
      let pid = placeID
      _bn_swiftui_unlock(_bn_stateLock)
      if !_bn_sameValue(old, newValue) {
        if _debugRebuild { _dbg("bitten: state \(Value.self) changed") }
        _bn_invalidate(o, placeID: pid)
      }
    }
  }
  /// The host whose graph keeps this state, and the place whose view owns it.
  weak var owner: _RenderContext?
  var placeID = -1
  init(_ v: Value) { _value = v }
  func attach(owner: _RenderContext, placeID: Int) {
    _bn_swiftui_lock(_bn_stateLock)
    self.owner = owner
    self.placeID = placeID
    _bn_swiftui_unlock(_bn_stateLock)
  }
}
/// Shows the value kept (for debugging output such as BITTEN_VIEW_DEBUG).
extension _LazyStateBox: CustomStringConvertible {
  @usableFromInline var description: String {
    let m = Mirror(reflecting: value)
    if m.displayStyle == .class, !m.children.isEmpty {
      let fields = m.children.map { "\($0.label ?? "_"): \(String(describing: $0.value).prefix(120))" }
      return "state(\(type(of: value)) { \(fields.joined(separator: ", ")) })"
    }
    return "state(\(String(describing: value)))"
  }
}
