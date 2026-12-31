// Bindable and AppStorage, namespaces, EquatableView, and views that follow a
// publisher.

@propertyWrapper @dynamicMemberLookup
public struct Bindable<Value> {
  public var wrappedValue: Value
  public var projectedValue: Bindable<Value> { return self }
  @usableFromInline internal init(_unchecked value: Value) { wrappedValue = value }
}
extension Bindable where Value: AnyObject, Value: Observable {
  public init(wrappedValue: Value) { self.init(_unchecked: wrappedValue) }
  public init(_ wrappedValue: Value) { self.init(_unchecked: wrappedValue) }
  public init(projectedValue: Bindable<Value>) { self = projectedValue }
}
extension Bindable where Value: AnyObject {
  public subscript<Subject>(dynamicMember keyPath: ReferenceWritableKeyPath<Value, Subject>) -> Binding<Subject> {
    let root = wrappedValue
    return Binding(get: { root[keyPath: keyPath] }, set: { root[keyPath: keyPath] = $0 })
  }
}

/// A user default, read and written through `UserDefaults`; writes
/// rebuild the views that read it.
@frozen @propertyWrapper
public struct AppStorage<Value>: DynamicProperty {
  @usableFromInline let _location: _AppStorageLocation<Value>
  public var wrappedValue: Value {
    get { return _location.get() }
    nonmutating set { _location.set(newValue) }
  }
  public var projectedValue: Binding<Value> {
    let l = _location
    return Binding(get: { l.get() }, set: { l.set($0) })
  }
}
@usableFromInline
final class _AppStorageLocation<Value> {
  let key: String, store: UserDefaults, dflt: Value
  let read: (UserDefaults, String) -> Value?
  let write: (UserDefaults, String, Value) -> Void
  init(key: String, store: UserDefaults?, dflt: Value, read: @escaping (UserDefaults, String) -> Value?,
       write: @escaping (UserDefaults, String, Value) -> Void) {
    self.key = key
    self.store = store ?? .standard
    self.dflt = dflt
    self.read = read
    self.write = write
  }
  func get() -> Value { return read(store, key) ?? dflt }
  func set(_ v: Value) {
    write(store, key, v)
    _GraphHost.invalidate()
  }
}
/// A view's AppStorage, watched: a write to the user default made
/// elsewhere (by the program, another view, another process's domain
/// reload) re-evaluates the view when the value it reads changed.
extension AppStorage: _GraphInstallable {
  mutating func _install(key: String, inputs: _ViewInputs) {
    let context = inputs.base.context
    let w = context.store(key + "#defaults") { _AppStorageWatch() }
    w.watch(_location, context: context, placeID: context.installPlaceID)
  }
}
final class _AppStorageWatch: _PrunableState {
  var token: NSObjectProtocol?
  var location: AnyObject?
  var placeID = -1
  /// Whether the value differs from the one last seen (and remembers it).
  /// Guarded by `_bn_stateLock` because `NSUserDefaultsDidChangeNotification`
  /// fires on whichever thread wrote to `UserDefaults`.
  var changed: (() -> Bool)?
  func watch<V>(_ l: _AppStorageLocation<V>, context: _RenderContext, placeID: Int) {
    _bn_swiftui_lock(_bn_stateLock)
    self.placeID = placeID
    if let have = location as? _AppStorageLocation<V>, have.key == l.key, have.store === l.store {
      _bn_swiftui_unlock(_bn_stateLock)
      return
    }
    let oldToken = token
    token = nil
    location = l
    var last = l.get()
    changed = {
      let now = l.get()
      if _bn_sameValue(now, last) { return false }
      last = now
      return true
    }
    _bn_swiftui_unlock(_bn_stateLock)
    if let t = oldToken { NotificationCenter.default.removeObserver(t) }
    let name = NSNotification.Name("NSUserDefaultsDidChangeNotification")
    let me = _WeakAppStorageWatch(self), ctx = _WeakContext(context)
    let newToken = NotificationCenter.default.addObserver(forName: name, object: l.store, queue: nil) { _ in
      guard let w = me.watch else { return }
      _bn_swiftui_lock(_bn_stateLock)
      let didChange = w.changed?() == true
      let pid = w.placeID
      _bn_swiftui_unlock(_bn_stateLock)
      if didChange { ctx.context?.invalidate(placeID: pid) }
    }
    _bn_swiftui_lock(_bn_stateLock)
    token = newToken
    _bn_swiftui_unlock(_bn_stateLock)
  }
  deinit {
    _bn_swiftui_lock(_bn_stateLock)
    let t = token
    token = nil
    _bn_swiftui_unlock(_bn_stateLock)
    if let t { NotificationCenter.default.removeObserver(t) }
  }
}
final class _WeakAppStorageWatch: @unchecked Sendable {
  weak var watch: _AppStorageWatch?
  init(_ w: _AppStorageWatch) { watch = w }
}
extension AppStorage {
  public init(wrappedValue: Value, _ key: String, store: UserDefaults? = nil) where Value == Bool {
    _location = _AppStorageLocation(key: key, store: store, dflt: wrappedValue,
                                    read: { $0.object(forKey: $1) == nil ? nil : $0.bool(forKey: $1) },
                                    write: { $0.set($2, forKey: $1) })
  }
  public init(wrappedValue: Value, _ key: String, store: UserDefaults? = nil) where Value == Int {
    _location = _AppStorageLocation(key: key, store: store, dflt: wrappedValue,
                                    read: { $0.object(forKey: $1) == nil ? nil : $0.integer(forKey: $1) },
                                    write: { $0.set($2, forKey: $1) })
  }
  public init(wrappedValue: Value, _ key: String, store: UserDefaults? = nil) where Value == Double {
    _location = _AppStorageLocation(key: key, store: store, dflt: wrappedValue,
                                    read: { $0.object(forKey: $1) == nil ? nil : $0.double(forKey: $1) },
                                    write: { $0.set($2, forKey: $1) })
  }
  public init(wrappedValue: Value, _ key: String, store: UserDefaults? = nil) where Value == String {
    _location = _AppStorageLocation(key: key, store: store, dflt: wrappedValue, read: { $0.string(forKey: $1) },
                                    write: { $0.set($2, forKey: $1) })
  }
  public init(wrappedValue: Value, _ key: String, store: UserDefaults? = nil) where Value == Data {
    _location = _AppStorageLocation(key: key, store: store, dflt: wrappedValue, read: { $0.data(forKey: $1) },
                                    write: { $0.set($2, forKey: $1) })
  }
  public init(wrappedValue: Value, _ key: String, store: UserDefaults? = nil)
    where Value: RawRepresentable, Value.RawValue == String {
    _location = _AppStorageLocation(key: key, store: store, dflt: wrappedValue,
                                    read: { $0.string(forKey: $1).flatMap(Value.init(rawValue:)) },
                                    write: { $0.set($2.rawValue, forKey: $1) })
  }
  public init(wrappedValue: Value, _ key: String, store: UserDefaults? = nil)
    where Value: RawRepresentable, Value.RawValue == Int {
    _location = _AppStorageLocation(key: key, store: store, dflt: wrappedValue,
                                    read: { $0.object(forKey: $1) == nil ? nil : Value(rawValue: $0.integer(forKey: $1)) },
                                    write: { $0.set($2.rawValue, forKey: $1) })
  }
}

/// A default that may not be there: nil then, and written as nil it goes.
extension AppStorage {
  private init<W>(_optional key: String, _ store: UserDefaults?, read: @escaping (UserDefaults, String) -> W?,
                  write: @escaping (UserDefaults, String, W) -> Void) where Value == W? {
    _location = _AppStorageLocation(key: key, store: store, dflt: nil,
                                    read: { d, k in d.object(forKey: k) == nil ? nil : .some(read(d, k)) },
                                    write: { d, k, v in if let v = v { write(d, k, v) } else { d.removeObject(forKey: k) } })
  }
  public init<R: RawRepresentable>(_ key: String, store: UserDefaults? = nil) where Value == R?, R.RawValue == String {
    self.init(_optional: key, store, read: { $0.string(forKey: $1).flatMap(R.init(rawValue:)) }, write: { $0.set($2.rawValue, forKey: $1) })
  }
  public init<R: RawRepresentable>(_ key: String, store: UserDefaults? = nil) where Value == R?, R.RawValue == Int {
    self.init(_optional: key, store, read: { R(rawValue: $0.integer(forKey: $1)) }, write: { $0.set($2.rawValue, forKey: $1) })
  }
  public init(wrappedValue: Value, _ key: String, store: UserDefaults? = nil) where Value == URL {
    _location = _AppStorageLocation(key: key, store: store, dflt: wrappedValue, read: { $0.url(forKey: $1) }, write: { $0.set($2, forKey: $1) })
  }
}
extension AppStorage where Value: ExpressibleByNilLiteral {
  public init(_ key: String, store: UserDefaults? = nil) where Value == Bool? {
    self.init(_optional: key, store, read: { $0.bool(forKey: $1) }, write: { $0.set($2, forKey: $1) })
  }
  public init(_ key: String, store: UserDefaults? = nil) where Value == Int? {
    self.init(_optional: key, store, read: { $0.integer(forKey: $1) }, write: { $0.set($2, forKey: $1) })
  }
  public init(_ key: String, store: UserDefaults? = nil) where Value == Double? {
    self.init(_optional: key, store, read: { $0.double(forKey: $1) }, write: { $0.set($2, forKey: $1) })
  }
  public init(_ key: String, store: UserDefaults? = nil) where Value == String? {
    self.init(_optional: key, store, read: { $0.string(forKey: $1) }, write: { $0.set($2, forKey: $1) })
  }
  public init(_ key: String, store: UserDefaults? = nil) where Value == URL? {
    self.init(_optional: key, store, read: { $0.url(forKey: $1) }, write: { $0.set($2, forKey: $1) })
  }
  public init(_ key: String, store: UserDefaults? = nil) where Value == Data? {
    self.init(_optional: key, store, read: { $0.data(forKey: $1) }, write: { $0.set($2, forKey: $1) })
  }
}

@frozen @propertyWrapper
public struct Namespace: DynamicProperty {
  @usableFromInline var id: Int
  @inlinable public init() { id = 0 }
  @frozen
  public struct ID: Hashable, Sendable {
    @usableFromInline var id: Int
  }
  public var wrappedValue: ID { return ID(id: id) }
}
extension Namespace: _GraphInstallable {
  mutating func _install(key: String, inputs: _ViewInputs) { id = key.hashValue }
}
@frozen
public struct MatchedGeometryProperties: OptionSet, Sendable {
  public let rawValue: UInt32
  public init(rawValue: UInt32) { self.rawValue = rawValue }
  public static let position = MatchedGeometryProperties(rawValue: 1)
  public static let size = MatchedGeometryProperties(rawValue: 2)
  public static let frame: MatchedGeometryProperties = [.position, .size]
}
extension View {
  public func matchedGeometryEffect<ID: Hashable>(id: ID, in namespace: Namespace.ID,
                                                  properties: MatchedGeometryProperties = .frame,
                                                  anchor: UnitPoint = .center, isSource: Bool = true) -> some View {
    return self
  }
}

@frozen
public struct EquatableView<Content: Equatable & View>: View {
  public var content: Content
  @inlinable public init(content: Content) { self.content = content }
  public typealias Body = Never
  public var body: Never { return fatalError("EquatableView has no body") }
  nonisolated public static func _makeView(view: _GraphValue<EquatableView>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    return Content._makeView(view: _GraphValue({ v.content }), inputs: inputs)
  }
}
extension View where Self: Equatable {
  @inlinable public func equatable() -> EquatableView<Self> { return EquatableView(content: self) }
}

/// `.onReceive(publisher)`: the action runs for each value, while the view
/// is in its host.
@frozen
public struct SubscriptionView<PublisherType: Publisher, Content: View>: View where PublisherType.Failure == Never {
  public var content: Content
  public var publisher: PublisherType
  public var action: (PublisherType.Output) -> Void
  @inlinable public init(content: Content, publisher: PublisherType, action: @escaping (PublisherType.Output) -> Void) {
    self.content = content
    self.publisher = publisher
    self.action = action
  }
  public typealias Body = Never
  public var body: Never { return fatalError("SubscriptionView has no body") }
  nonisolated public static func _makeView(view: _GraphValue<SubscriptionView>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    let context = inputs.base.context
    let key = inputs.base.path + "#sub"
    let box = context.store(key) { _SubscriptionBox() }
    box.action = { v.action($0 as! PublisherType.Output) }
    // Replace the subscription only when the publisher demonstrably changed
    // (Equatable publishers by ==, class publishers by identity). Non-Equatable
    // struct publishers (e.g. Combine operators with closures) keep their
    // subscription across rebuilds so rebuilding does not reset operator state
    // or re-emit initial @Published values in a loop.
    let same: Bool
    if let prev = box.publisher as? PublisherType {
      if let eq = v.publisher as? any Equatable {
        same = eq._bn_isEqual(to: prev)
      } else if PublisherType.self is AnyClass {
        same = (prev as AnyObject) === (v.publisher as AnyObject)
      } else {
        same = true
      }
    } else {
      same = false
    }
    if box.cancellable == nil || !same {
      box.cancel()
      box.publisher = v.publisher
      // Weakly: the publisher keeps its subscription, which must not keep
      // the box (and through it the view's action) after the view is gone.
      box.cancellable = v.publisher.sink { [weak box] value in box?.action?(value) }
    }
    context.lifecycle(key + "-life", appear: nil, disappear: { [weak box] in box?.cancel() })
    return Content._makeView(view: _GraphValue({ v.content }), inputs: inputs.named("content"))
  }
}
/// An onReceive subscription, kept while its view stays: cancelled when
/// the view goes (its state is dropped then too) or its host does.
final class _SubscriptionBox: _PrunableState {
  var cancellable: AnyCancellable?
  var action: ((Any) -> Void)?
  var publisher: Any?
  func cancel() {
    cancellable?.cancel()
    cancellable = nil
    publisher = nil
  }
  deinit { cancellable?.cancel() }
}
extension View {
  @inlinable public func onReceive<P: Publisher>(_ publisher: P, perform action: @escaping (P.Output) -> Void) -> some View
    where P.Failure == Never {
    return SubscriptionView(content: self, publisher: publisher, action: action)
  }
}
