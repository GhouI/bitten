// Anchors, and views made from the preferences of others.

import CoreGraphics

/// A value of a view's geometry (its bounds, a point in it), read in the
/// coordinates of another view through its GeometryProxy.
@frozen
public struct Anchor<Value> {
  @usableFromInline internal let box: _AnchorValue<Value>
  internal init(_ box: _AnchorValue<Value>) { self.box = box }
  /// What to anchor, before there is a view.
  @frozen
  public struct Source {
    @usableFromInline internal let box: _AnchorSource<Value>
    internal init(_ read: @escaping (CGRect) -> Value) { box = _AnchorSource(read) }
  }
}
extension Anchor: @unchecked Sendable where Value: Sendable {}
extension Anchor.Source: @unchecked Sendable where Value: Sendable {}
extension Anchor: Equatable where Value: Equatable {
  public static func == (a: Anchor, b: Anchor) -> Bool { return a.box === b.box || a.box.value() == b.box.value() }
}
extension Anchor: Hashable where Value: Hashable {
  public func hash(into hasher: inout Hasher) { hasher.combine(box.value()) }
}

/// The value for a view's frame, given in the coordinates to read it in.
@usableFromInline
internal final class _AnchorSource<Value> {
  let read: (CGRect) -> Value
  init(_ read: @escaping (CGRect) -> Value) { self.read = read }
}
/// The value in a view, where it is placed when asked.
@usableFromInline
internal final class _AnchorValue<Value> {
  let source: _AnchorSource<Value>
  private weak var node: _ViewNode?
  private var last: CGRect
  init(_ source: _AnchorSource<Value>, in node: _ViewNode) {
    self.source = source
    self.node = node
    last = node.frame
  }
  func value(from origin: CGPoint = CGPoint(x: 0, y: 0)) -> Value {
    if let n = node { last = n.frame }
    return source.read(CGRect(origin: CGPoint(x: last._minX - origin.x, y: last._minY - origin.y), size: last.size))
  }
}

extension Anchor.Source where Value == CGRect {
  public static func rect(_ r: CGRect) -> Anchor<CGRect>.Source {
    return .init { CGRect(origin: CGPoint(x: $0._minX + r._minX, y: $0._minY + r._minY), size: r.size) }
  }
  public static var bounds: Anchor<CGRect>.Source { return .init { $0 } }
}
extension Anchor.Source where Value == CGPoint {
  public static func point(_ p: CGPoint) -> Anchor<CGPoint>.Source {
    return .init { CGPoint(x: $0._minX + p.x, y: $0._minY + p.y) }
  }
  public static func unitPoint(_ p: UnitPoint) -> Anchor<CGPoint>.Source {
    return .init { CGPoint(x: $0._minX + $0._width * p.x, y: $0._minY + $0._height * p.y) }
  }
  public static var topLeading: Anchor<CGPoint>.Source { return unitPoint(.topLeading) }
  public static var top: Anchor<CGPoint>.Source { return unitPoint(.top) }
  public static var topTrailing: Anchor<CGPoint>.Source { return unitPoint(.topTrailing) }
  public static var leading: Anchor<CGPoint>.Source { return unitPoint(.leading) }
  public static var center: Anchor<CGPoint>.Source { return unitPoint(.center) }
  public static var trailing: Anchor<CGPoint>.Source { return unitPoint(.trailing) }
  public static var bottomTrailing: Anchor<CGPoint>.Source { return unitPoint(.bottomTrailing) }
  public static var bottom: Anchor<CGPoint>.Source { return unitPoint(.bottom) }
  public static var bottomLeading: Anchor<CGPoint>.Source { return unitPoint(.bottomLeading) }
}
extension Anchor.Source {
  public init<T>(_ array: [Anchor<T>.Source]) where Value == [T] {
    self.init { frame in array.map { $0.box.read(frame) } }
  }
  public init<T>(_ anchor: Anchor<T>.Source?) where Value == T? {
    self.init { frame in anchor.map { $0.box.read(frame) } }
  }
}
extension GeometryProxy {
  /// The anchor's value in this view's coordinates.
  public subscript<T>(anchor: Anchor<T>) -> T { return anchor.box.value(from: frameInHost.origin) }
}

// MARK: - writing anchors into preferences

@frozen
public struct _AnchorWritingModifier<AnchorValue, Key: PreferenceKey>: _NodeModifier {
  public var anchor: Anchor<AnchorValue>.Source
  public var transform: (Anchor<AnchorValue>) -> Key.Value
  @inlinable public init(anchor: Anchor<AnchorValue>.Source, transform: @escaping (Anchor<AnchorValue>) -> Key.Value) {
    self.anchor = anchor
    self.transform = transform
  }
  func makeNode(content: _ViewNode, environment: EnvironmentValues) -> _ViewNode {
    return _PreferenceNode<Key>(value: transform(Anchor(_AnchorValue(anchor.box, in: content))), content: content,
                                environment: environment)
  }
}
@frozen
public struct _AnchorTransformModifier<AnchorValue, Key: PreferenceKey>: _NodeModifier {
  public var anchor: Anchor<AnchorValue>.Source
  public var transform: (inout Key.Value, Anchor<AnchorValue>) -> Void
  @inlinable public init(anchor: Anchor<AnchorValue>.Source, transform: @escaping (inout Key.Value, Anchor<AnchorValue>) -> Void) {
    self.anchor = anchor
    self.transform = transform
  }
  func makeNode(content: _ViewNode, environment: EnvironmentValues) -> _ViewNode {
    let a = Anchor(_AnchorValue(anchor.box, in: content)), change = transform
    return _PreferenceTransformNode<Key>(transform: { change(&$0, a) }, content: content, environment: environment)
  }
}
@frozen
public struct _PreferenceTransformModifier<Key: PreferenceKey>: _NodeModifier {
  public var transform: (inout Key.Value) -> Void
  @inlinable public init(key: Key.Type = Key.self, transform: @escaping (inout Key.Value) -> Void) { self.transform = transform }
  func makeNode(content: _ViewNode, environment: EnvironmentValues) -> _ViewNode {
    return _PreferenceTransformNode<Key>(transform: transform, content: content, environment: environment)
  }
}
/// Changes the value the views inside gave for a preference.
internal final class _PreferenceTransformNode<K: PreferenceKey>: _ViewNode {
  let transform: (inout K.Value) -> Void
  init(transform: @escaping (inout K.Value) -> Void, content: _ViewNode, environment: EnvironmentValues) {
    self.transform = transform
    super.init(environment: environment, children: [content])
  }
  override func preference(_ key: ObjectIdentifier, into values: inout [Any]) {
    guard key == ObjectIdentifier(K.self) else { return super.preference(key, into: &values) }
    var v = children[0].preferenceValue(K.self)
    transform(&v)
    values.append(v)
  }
}
extension _ViewNode {
  /// What this subtree gives for a preference: its values, reduced.
  final func preferenceValue<K: PreferenceKey>(_ key: K.Type) -> K.Value {
    var values: [Any] = []
    preference(ObjectIdentifier(K.self), into: &values)
    var out: K.Value?
    for case let x as K.Value in values {
      if var o = out {
        K.reduce(value: &o) { x }
        out = o
      } else {
        out = x
      }
    }
    return out ?? K.defaultValue
  }
}

// MARK: - views made from preferences

/// The value of a preference while the view it comes from is laid out.
public struct _PreferenceValue<Key: PreferenceKey> {
  internal let box: _PreferenceSource
  public func _force<T: View>(_ transform: @escaping (Key.Value) -> T) -> some View {
    return _PreferenceReadingView(value: self, transform: transform)
  }
}
internal final class _PreferenceSource {
  weak var node: _ViewNode?
}

/// Content made with the value of a preference from the content itself
/// (`overlayPreferenceValue` puts it over the views that wrote it).
@frozen
public struct _DelayedPreferenceView<Key: PreferenceKey, Content: View>: View {
  public var transform: (_PreferenceValue<Key>) -> Content
  @inlinable public init(transform: @escaping (_PreferenceValue<Key>) -> Content) { self.transform = transform }
  public typealias Body = Never
  public var body: Never { return fatalError("_DelayedPreferenceView has no body") }
  nonisolated public static func _makeView(view: _GraphValue<_DelayedPreferenceView>, inputs: _ViewInputs) -> _ViewOutputs {
    let source = _PreferenceSource()
    let node = _makeNode(view.value.transform(_PreferenceValue(box: source)), inputs: inputs.named("delayed"))
    source.node = node
    return _ViewOutputs(node)
  }
}
@frozen
public struct _PreferenceReadingView<Key: PreferenceKey, Content: View>: View {
  public var value: _PreferenceValue<Key>
  public var transform: (Key.Value) -> Content
  @inlinable public init(value: _PreferenceValue<Key>, transform: @escaping (Key.Value) -> Content) {
    self.value = value
    self.transform = transform
  }
  public typealias Body = Never
  public var body: Never { return fatalError("_PreferenceReadingView has no body") }
  nonisolated public static func _makeView(view: _GraphValue<_PreferenceReadingView>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    return _ViewOutputs(_DeferredNode(inputs: inputs.named("preference")) { i in
      _layerNode(v.transform(v.value.box.node?.preferenceValue(Key.self) ?? Key.defaultValue), inputs: i, alignment: .center)
    })
  }
}

/// Builds its content while it is laid out, when the views it reads from
/// have been placed.
internal final class _DeferredNode: _ViewNode {
  weak var context: _RenderContext?
  let path: String
  let pathID: Int
  let make: (_ViewInputs) -> _ViewNode
  private var building = false
  private var builtFor = -1
  init(inputs: _ViewInputs, make: @escaping (_ViewInputs) -> _ViewNode) {
    context = inputs.base.context
    path = inputs.base.path
    pathID = inputs.base.pathID
    self.make = make
    super.init(environment: inputs.environment)
  }
  private func build() {
    guard !building, let ctx = context else { return }
    building = true
    defer { building = false }
    // The old content lives until the new one is made: it may be in use.
    let previous = children
    children = [make(_ViewInputs(_GraphInputs(environment: environment, context: ctx, path: path, pathID: pathID)))]
    builtFor = _measureGeneration
    withExtendedLifetime(previous) {}
  }
  override func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize {
    if building { return ._zero }
    if builtFor != _measureGeneration { build() }
    return children.first?.measure(proposal) ?? ._zero
  }
  override func place(in rect: CGRect) {
    frame = rect
    if building { return }
    build()
    guard let c = children.first else { return }
    c.place(in: CGRect(origin: rect.origin, size: c.measure(ProposedViewSize(rect.size))))
  }
  override func preference(_ key: ObjectIdentifier, into values: inout [Any]) {
    if !building { super.preference(key, into: &values) }
  }
}

/// `overlayPreferenceValue` and `backgroundPreferenceValue` as modifiers.
@frozen
public struct _OverlayPreferenceModifier<Key: PreferenceKey, ContentOverlay: View>: ViewModifier {
  public var transform: (Key.Value) -> ContentOverlay
  @inlinable public init(key: Key.Type = Key.self, transform: @escaping (Key.Value) -> ContentOverlay) { self.transform = transform }
  public static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                               body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    return _preferenceLayer(Key.self, modifier.value.transform, .center, behind: false, inputs, body)
  }
  public func body(content: Content) -> Never { fatalError("no body") }
  public typealias Body = Never
}
@frozen
public struct _BackgroundPreferenceModifier<Key: PreferenceKey, ContentBackground: View>: ViewModifier {
  public var transform: (Key.Value) -> ContentBackground
  @inlinable public init(key: Key.Type = Key.self, transform: @escaping (Key.Value) -> ContentBackground) {
    self.transform = transform
  }
  public static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                               body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    return _preferenceLayer(Key.self, modifier.value.transform, .center, behind: true, inputs, body)
  }
  public func body(content: Content) -> Never { fatalError("no body") }
  public typealias Body = Never
}
/// The same with an alignment.
internal struct _AlignedPreferenceModifier<Key: PreferenceKey, Layer: View>: ViewModifier {
  var transform: (Key.Value) -> Layer
  var alignment: Alignment
  var behind: Bool
  static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                        body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let m = modifier.value
    return _preferenceLayer(Key.self, m.transform, m.alignment, behind: m.behind, inputs, body)
  }
  func body(content: Content) -> Never { fatalError("no body") }
  typealias Body = Never
}
private func _preferenceLayer<K: PreferenceKey, V: View>(_ key: K.Type, _ transform: @escaping (K.Value) -> V, _ alignment: Alignment,
                                                         behind: Bool, _ inputs: _ViewInputs,
                                                         _ body: (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
  let primary = body(_Graph(), inputs).node
  let layer = _DeferredNode(inputs: inputs.named("preference")) { [unowned primary] i in
    _layerNode(transform(primary.preferenceValue(K.self)), inputs: i, alignment: alignment)
  }
  return _ViewOutputs(_LayeredNode(primary: primary, layer: layer, alignment: alignment, behind: behind, environment: inputs.environment))
}

extension PreferenceKey {
  public static func _delay<T: View>(_ transform: @escaping (_PreferenceValue<Self>) -> T) -> some View {
    return _DelayedPreferenceView(transform: transform)
  }
}
extension View {
  @inlinable public func anchorPreference<A, K: PreferenceKey>(key _: K.Type = K.self, value: Anchor<A>.Source,
                                                               transform: @escaping (Anchor<A>) -> K.Value) -> some View {
    return modifier(_AnchorWritingModifier<A, K>(anchor: value, transform: transform))
  }
  @inlinable public func transformAnchorPreference<A, K: PreferenceKey>(key _: K.Type = K.self, value: Anchor<A>.Source,
                                                                        transform: @escaping (inout K.Value, Anchor<A>) -> Void) -> some View {
    return modifier(_AnchorTransformModifier<A, K>(anchor: value, transform: transform))
  }
  public func transformPreference<K: PreferenceKey>(_ key: K.Type = K.self, _ callback: @escaping (inout K.Value) -> Void) -> some View {
    return modifier(_PreferenceTransformModifier<K>(transform: callback))
  }
  public func overlayPreferenceValue<Key: PreferenceKey, T: View>(_ key: Key.Type = Key.self,
                                                                  @ViewBuilder _ transform: @escaping (Key.Value) -> T) -> some View {
    return modifier(_OverlayPreferenceModifier<Key, T>(transform: transform))
  }
  public func overlayPreferenceValue<K: PreferenceKey, V: View>(_ key: K.Type = K.self, alignment: Alignment,
                                                                @ViewBuilder _ transform: @escaping (K.Value) -> V) -> some View {
    return modifier(_AlignedPreferenceModifier<K, V>(transform: transform, alignment: alignment, behind: false))
  }
  public func backgroundPreferenceValue<Key: PreferenceKey, T: View>(_ key: Key.Type = Key.self,
                                                                     @ViewBuilder _ transform: @escaping (Key.Value) -> T) -> some View {
    return modifier(_BackgroundPreferenceModifier<Key, T>(transform: transform))
  }
  public func backgroundPreferenceValue<K: PreferenceKey, V: View>(_ key: K.Type = K.self, alignment: Alignment,
                                                                   @ViewBuilder _ transform: @escaping (K.Value) -> V) -> some View {
    return modifier(_AlignedPreferenceModifier<K, V>(transform: transform, alignment: alignment, behind: true))
  }
}
