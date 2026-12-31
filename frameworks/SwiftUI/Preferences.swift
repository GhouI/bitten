// Preferences. Programs conform to the protocols here and in CustomLayout,
// ViewRepresentable, Commands, Toolbar and ContentStyles and bind their
// witnesses by requirement, so the requirement lists are Apple's.

import CoreGraphics

public protocol PreferenceKey {
  associatedtype Value
  static var defaultValue: Value { get }
  static func reduce(value: inout Value, nextValue: () -> Value)
  static var _includesRemovedValues: Bool { get }
  static var _isReadableByHost: Bool { get }
  static func _preferenceValuesEqual(_ a: Value, _ b: Value) -> Bool
}
extension PreferenceKey {
  public static func _preferenceValuesEqual(_ a: Value, _ b: Value) -> Bool { return false }
  public static var _includesRemovedValues: Bool { return false }
  public static var _isReadableByHost: Bool { return false }
}
extension PreferenceKey where Value: Equatable {
  public static func _preferenceValuesEqual(_ a: Value, _ b: Value) -> Bool { return a == b }
}
extension PreferenceKey where Value: ExpressibleByNilLiteral {
  public static var defaultValue: Value { return nil }
}

/// Preference values written by views, read by `onPreferenceChange`. Values
/// flow up through the node tree: each node merges its children's, and one
/// that writes a value takes the place of those written inside it.
internal final class _PreferenceNode<K: PreferenceKey>: _ViewNode {
  let value: K.Value
  init(value: K.Value, content: _ViewNode, environment: EnvironmentValues) {
    self.value = value
    super.init(environment: environment, children: [content])
  }
  override func preference(_ key: ObjectIdentifier, into values: inout [Any]) {
    if key == ObjectIdentifier(K.self) { values.append(value) } else { super.preference(key, into: &values) }
  }
}

@frozen
public struct _PreferenceWritingModifier<Key: PreferenceKey>: ViewModifier {
  public var value: Key.Value
  @inlinable public init(key: Key.Type = Key.self, value: Key.Value) { self.value = value }
  public static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                               body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let content = body(_Graph(), inputs).node
    return _ViewOutputs(_PreferenceNode<Key>(value: modifier.value.value, content: content, environment: inputs.environment))
  }
  public func body(content: Content) -> Never { fatalError("no body") }
  public typealias Body = Never
}

@frozen
public struct _PreferenceActionModifier<Key: PreferenceKey>: ViewModifier where Key.Value: Equatable {
  public var action: (Key.Value) -> Void
  @inlinable public init(action: @escaping (Key.Value) -> Void) { self.action = action }
  public static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                               body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let content = body(_Graph(), inputs).node
    let action = modifier.value.action
    let last = inputs.base.context.store(inputs.base.path + "#pref") { _Box<Key.Value?>(nil) }
    let node = _CallbackNode(content: content, environment: inputs.environment)
    node.afterLayout = { n in
      let v = n.preferenceValue(Key.self)
      if last.value != v {
        last.value = v
        _GraphHost.afterPlacement { action(v) }
      }
    }
    return _ViewOutputs(node)
  }
  public func body(content: Content) -> Never { fatalError("no body") }
  public typealias Body = Never
}

extension View {
  public func preference<K: PreferenceKey>(key: K.Type = K.self, value: K.Value) -> some View {
    return modifier(_PreferenceWritingModifier<K>(value: value))
  }
  public func onPreferenceChange<K: PreferenceKey>(_ key: K.Type = K.self,
                                                   perform action: @escaping (K.Value) -> Void) -> some View
    where K.Value: Equatable {
    return modifier(_PreferenceActionModifier<K>(action: action))
  }
}

final class _Box<T>: _PrunableState {
  var value: T
  init(_ v: T) { value = v }
}

/// A node that runs callbacks as it is laid out.
internal final class _CallbackNode: _ViewNode {
  var afterLayout: ((_ViewNode) -> Void)?
  init(content: _ViewNode, environment: EnvironmentValues) {
    super.init(environment: environment, children: [content])
  }
  override func place(in rect: CGRect) {
    super.place(in: rect)
    afterLayout?(self)
  }
}
