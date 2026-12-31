// The Layout protocol and AnyLayout.

import CoreGraphics

public struct LayoutProperties: Sendable {
  public var stackOrientation: Axis?
  public init() { stackOrientation = nil }
}

public struct ViewSpacing: Sendable {
  internal var value: CGFloat
  public static let zero = ViewSpacing(value: 0)
  public init() { value = 8 }
  internal init(value: CGFloat) { self.value = value }
  public func distance(to next: ViewSpacing, along axis: Axis) -> CGFloat { return max(value, next.value) }
  public mutating func formUnion(_ other: ViewSpacing, edges: Edge.Set = .all) { value = max(value, other.value) }
  public func union(_ other: ViewSpacing, edges: Edge.Set = .all) -> ViewSpacing {
    var s = self
    s.formUnion(other, edges: edges)
    return s
  }
}

public struct LayoutSubview: Equatable {
  internal let node: _ViewNode
  internal init(node: _ViewNode) { self.node = node }
  public func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize { return node.measure(proposal) }
  public func dimensions(in proposal: ProposedViewSize) -> ViewDimensions {
    return ViewDimensions(node.measure(proposal), of: node)
  }
  public func place(at position: CGPoint, anchor: UnitPoint = .topLeading, proposal: ProposedViewSize) {
    let s = node.measure(proposal)
    let origin = CGPoint(x: position.x - s.width * anchor.x, y: position.y - s.height * anchor.y)
    node.place(in: CGRect(origin: origin, size: s))
  }
  public var priority: Double { return node.layoutPriority }
  public var spacing: ViewSpacing { return ViewSpacing() }
  public subscript<K: LayoutValueKey>(key: K.Type) -> K.Value {
    return (node.layoutValues[ObjectIdentifier(_LayoutTrait<K>.self)] as? K.Value) ?? K.defaultValue
  }
  public static func == (a: LayoutSubview, b: LayoutSubview) -> Bool { return a.node === b.node }
}

public protocol LayoutValueKey {
  associatedtype Value
  static var defaultValue: Value { get }
}

/// A layout value as a trait of the view that has it.
public struct _LayoutTrait<K: LayoutValueKey>: _ViewTraitKey {
  public static var defaultValue: K.Value { return K.defaultValue }
}
extension View {
  @inlinable public func layoutValue<K: LayoutValueKey>(key: K.Type, value: K.Value) -> some View {
    return _trait(_LayoutTrait<K>.self, value)
  }
}

public struct LayoutSubviews: Equatable, RandomAccessCollection {
  internal let subviews: [LayoutSubview]
  public typealias Element = LayoutSubview
  public typealias Index = Int
  public typealias SubSequence = LayoutSubviews
  public var startIndex: Int { return 0 }
  public var endIndex: Int { return subviews.count }
  public subscript(index: Int) -> LayoutSubview { return subviews[index] }
  public subscript(bounds: Range<Int>) -> LayoutSubviews { return LayoutSubviews(subviews: Array(subviews[bounds])) }
  public var layoutDirection: LayoutDirection { return .leftToRight }
  public static func == (a: LayoutSubviews, b: LayoutSubviews) -> Bool { return a.subviews == b.subviews }
}

public protocol Layout: Animatable {
  static var layoutProperties: LayoutProperties { get }
  associatedtype Cache = Void
  func makeCache(subviews: Subviews) -> Cache
  func updateCache(_ cache: inout Cache, subviews: Subviews)
  func spacing(subviews: Subviews, cache: inout Cache) -> ViewSpacing
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize
  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache)
  func explicitAlignment(of guide: HorizontalAlignment, in bounds: CGRect, proposal: ProposedViewSize,
                         subviews: Subviews, cache: inout Cache) -> CGFloat?
  func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize,
                         subviews: Subviews, cache: inout Cache) -> CGFloat?
  static func _makeLayoutView(root: _GraphValue<Self>, inputs: _ViewInputs,
                              body: (_Graph, _ViewInputs) -> _ViewListOutputs) -> _ViewOutputs
  typealias Subviews = LayoutSubviews
}

extension Layout {
  public static var layoutProperties: LayoutProperties { return LayoutProperties() }
  public func updateCache(_ cache: inout Cache, subviews: Subviews) { cache = makeCache(subviews: subviews) }
  public func spacing(subviews: Subviews, cache: inout Cache) -> ViewSpacing { return ViewSpacing() }
  public func explicitAlignment(of guide: HorizontalAlignment, in bounds: CGRect, proposal: ProposedViewSize,
                                subviews: Subviews, cache: inout Cache) -> CGFloat? { return nil }
  public func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize,
                                subviews: Subviews, cache: inout Cache) -> CGFloat? { return nil }
  public static func _makeLayoutView(root: _GraphValue<Self>, inputs: _ViewInputs,
                                     body: (_Graph, _ViewInputs) -> _ViewListOutputs) -> _ViewOutputs {
    let children = body(_Graph(), inputs).nodes
    return _ViewOutputs(_CustomLayoutNode(layout: root.value, environment: inputs.environment, children: children))
  }
  /// `MyLayout { ... }`: the layout applied to its content.
  public func callAsFunction<V: View>(@ViewBuilder _ content: () -> V) -> some View {
    return _VariadicView.Tree(root: _LayoutRoot(self), content: content())
  }
}
extension Layout where Cache == () {
  public func makeCache(subviews: Subviews) -> () { return () }
}

@frozen
public struct _LayoutRoot<L: Layout>: _VariadicView_UnaryViewRoot, _StackRoot {
  @usableFromInline var layout: L
  @inlinable init(_ layout: L) { self.layout = layout }
  func makeNode(_ children: [_ViewNode], environment: EnvironmentValues) -> _ViewNode {
    return _CustomLayoutNode(layout: layout, environment: environment, children: children)
  }
}

internal final class _CustomLayoutNode<L: Layout>: _ViewNode {
  let layout: L
  var cache: L.Cache?
  init(layout: L, environment: EnvironmentValues, children: [_ViewNode]) {
    self.layout = layout
    super.init(environment: environment, children: children)
  }
  var subviews: LayoutSubviews { return LayoutSubviews(subviews: children.map { LayoutSubview(node: $0) }) }
  func withCache<T>(_ f: (inout L.Cache) -> T) -> T {
    let s = subviews
    var c = cache ?? layout.makeCache(subviews: s)
    let r = f(&c)
    cache = c
    return r
  }
  override func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize {
    let s = subviews
    return withCache { layout.sizeThatFits(proposal: proposal, subviews: s, cache: &$0) }
  }
  override func explicitGuide(_ key: AlignmentKey, in size: CGSize) -> CGFloat? {
    let s = subviews, r = CGRect(origin: CGPoint(x: 0, y: 0), size: size), p = ProposedViewSize(size)
    return withCache {
      key.isVertical ? layout.explicitAlignment(of: VerticalAlignment(key), in: r, proposal: p, subviews: s, cache: &$0)
                     : layout.explicitAlignment(of: HorizontalAlignment(key), in: r, proposal: p, subviews: s, cache: &$0)
    }
  }
  override func place(in rect: CGRect) {
    frame = rect
    let s = subviews
    withCache { layout.placeSubviews(in: rect, proposal: ProposedViewSize(rect.size), subviews: s, cache: &$0) }
  }
}

@frozen
public struct AnyLayout: Layout {
  @usableFromInline var storage: _AnyLayoutBox
  public init<L: Layout>(_ layout: L) { storage = _ConcreteLayoutBox(layout) }
  public typealias Cache = Any
  public typealias AnimatableData = EmptyAnimatableData
  public func makeCache(subviews: Subviews) -> Any { return storage.makeCache(subviews) }
  public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Any) -> CGSize {
    return storage.sizeThatFits(proposal, subviews, &cache)
  }
  public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Any) {
    storage.place(bounds, proposal, subviews, &cache)
  }
}
@usableFromInline class _AnyLayoutBox {
  func makeCache(_ s: LayoutSubviews) -> Any { return () }
  func sizeThatFits(_ p: ProposedViewSize, _ s: LayoutSubviews, _ c: inout Any) -> CGSize { return ._zero }
  func place(_ b: CGRect, _ p: ProposedViewSize, _ s: LayoutSubviews, _ c: inout Any) {}
}
final class _ConcreteLayoutBox<L: Layout>: _AnyLayoutBox {
  let layout: L
  init(_ l: L) { layout = l }
  override func makeCache(_ s: LayoutSubviews) -> Any { return layout.makeCache(subviews: s) }
  override func sizeThatFits(_ p: ProposedViewSize, _ s: LayoutSubviews, _ c: inout Any) -> CGSize {
    var cache = (c as? L.Cache) ?? layout.makeCache(subviews: s)
    defer { c = cache }
    return layout.sizeThatFits(proposal: p, subviews: s, cache: &cache)
  }
  override func place(_ b: CGRect, _ p: ProposedViewSize, _ s: LayoutSubviews, _ c: inout Any) {
    var cache = (c as? L.Cache) ?? layout.makeCache(subviews: s)
    defer { c = cache }
    layout.placeSubviews(in: b, proposal: p, subviews: s, cache: &cache)
  }
}

extension _VStackLayout: Layout {
  public typealias AnimatableData = EmptyAnimatableData
  public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    return makeNode(subviews.subviews.map { $0.node }, environment: EnvironmentValues()).sizeThatFits(proposal)
  }
  public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    makeNode(subviews.subviews.map { $0.node }, environment: EnvironmentValues()).place(in: bounds)
  }
}
extension _HStackLayout: Layout {
  public typealias AnimatableData = EmptyAnimatableData
  public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    return makeNode(subviews.subviews.map { $0.node }, environment: EnvironmentValues()).sizeThatFits(proposal)
  }
  public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    makeNode(subviews.subviews.map { $0.node }, environment: EnvironmentValues()).place(in: bounds)
  }
}
extension _ZStackLayout: Layout {
  public typealias AnimatableData = EmptyAnimatableData
  public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    return makeNode(subviews.subviews.map { $0.node }, environment: EnvironmentValues()).sizeThatFits(proposal)
  }
  public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    makeNode(subviews.subviews.map { $0.node }, environment: EnvironmentValues()).place(in: bounds)
  }
}
public typealias VStackLayout = _VStackLayout
public typealias HStackLayout = _HStackLayout
public typealias ZStackLayout = _ZStackLayout
