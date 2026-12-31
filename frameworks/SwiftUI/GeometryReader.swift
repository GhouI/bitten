// Coordinate spaces, GeometryReader and onGeometryChange.

import CoreGraphics

public protocol CoordinateSpaceProtocol {}
public struct LocalCoordinateSpace: CoordinateSpaceProtocol { public init() {} }
public struct GlobalCoordinateSpace: CoordinateSpaceProtocol { public init() {} }
public struct NamedCoordinateSpace: CoordinateSpaceProtocol, Equatable {
  let name: AnyHashable
  public static func named<N: Hashable>(_ name: N) -> NamedCoordinateSpace { return NamedCoordinateSpace(name: AnyHashable(name)) }
}
extension CoordinateSpaceProtocol where Self == LocalCoordinateSpace { public static var local: LocalCoordinateSpace { return .init() } }
extension CoordinateSpaceProtocol where Self == GlobalCoordinateSpace { public static var global: GlobalCoordinateSpace { return .init() } }
extension CoordinateSpaceProtocol where Self == NamedCoordinateSpace {
  public static func named<N: Hashable>(_ name: N) -> NamedCoordinateSpace { return NamedCoordinateSpace(name: AnyHashable(name)) }
}
extension View {
  public func coordinateSpace(_ name: NamedCoordinateSpace) -> some View { return modifier(_CoordinateSpaceModifier(name: name.name)) }
  @inlinable public func coordinateSpace<T: Hashable>(name: T) -> some View { return modifier(_CoordinateSpaceModifier(name: name)) }
}

/// Names the view's coordinate space for the views inside it. (Programs
/// make this themselves.)
@frozen
public struct _CoordinateSpaceModifier<Name: Hashable>: ViewModifier {
  public var name: Name
  @inlinable public init(name: Name) { self.name = name }
  public static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                               body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let name = modifier.value.name, any = AnyHashable(name)
    let space = inputs.base.context.store(inputs.base.path + "#space") { _NamedSpace() }
    space.name = any.base as? AnyHashable ?? any
    var inside = inputs
    inside.environment._namedSpaces.append(space)
    let content = body(_Graph(), inside).node
    return _ViewOutputs(_SpaceNode(space: space, content: content, environment: inputs.environment))
  }
  public func body(content: Content) -> Never { fatalError("no body") }
  public typealias Body = Never
}
/// A named space, and where its view was last placed.
internal final class _NamedSpace: Equatable {
  var name = AnyHashable(0)
  var frame = CGRect._zero
  static func == (a: _NamedSpace, b: _NamedSpace) -> Bool { return a === b }
}
internal final class _SpaceNode: _ViewNode {
  let space: _NamedSpace
  init(space: _NamedSpace, content: _ViewNode, environment: EnvironmentValues) {
    self.space = space
    super.init(environment: environment, children: [content])
  }
  override func place(in rect: CGRect) {
    space.frame = rect
    super.place(in: rect)
  }
}
struct _NamedSpacesKey: EnvironmentKey { static let defaultValue: [_NamedSpace] = [] }
extension EnvironmentValues {
  internal var _namedSpaces: [_NamedSpace] {
    get { return self[_NamedSpacesKey.self] }
    set { self[_NamedSpacesKey.self] = newValue }
  }
}

public struct GeometryProxy {
  let frameInHost: CGRect
  var spaces: [_NamedSpace] = []
  public var size: CGSize { return frameInHost.size }
  public var safeAreaInsets: EdgeInsets { return EdgeInsets() }
  public func frame<S: CoordinateSpaceProtocol>(in space: S) -> CGRect {
    if space is LocalCoordinateSpace { return CGRect(origin: CGPoint(x: 0, y: 0), size: size) }
    if let n = space as? NamedCoordinateSpace { return frame(named: n.name) }
    return frameInHost
  }
  public func frame(in coordinateSpace: CoordinateSpace) -> CGRect {
    switch coordinateSpace {
    case .local: return CGRect(origin: CGPoint(x: 0, y: 0), size: size)
    case .global: return frameInHost
    case .named(let name): return frame(named: name)
    }
  }
  /// In the innermost space of that name; the whole window's with none.
  private func frame(named name: AnyHashable) -> CGRect {
    guard let s = spaces.last(where: { $0.name == name }) else { return frameInHost }
    return CGRect(origin: CGPoint(x: frameInHost._minX - s.frame._minX, y: frameInHost._minY - s.frame._minY), size: size)
  }
  public func bounds(of space: NamedCoordinateSpace) -> CGRect? { return CGRect(origin: CGPoint(x: 0, y: 0), size: size) }
}

/// Frozen in Apple's SwiftUI: programs get it back from `init(content:)` in
/// registers, not through an indirect result.
@frozen
public struct GeometryReader<Content: View>: View {
  public var content: (GeometryProxy) -> Content
  public init(@ViewBuilder content: @escaping (GeometryProxy) -> Content) { self.content = content }
  public typealias Body = Never
  public var body: Never { return fatalError("GeometryReader has no body") }
  nonisolated public static func _makeView(view: _GraphValue<GeometryReader>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    if _debugGraph { _dbg("bitten: geometry reader of \(Content.self)") }
    return _ViewOutputs(_GeometryNode(inputs: inputs.named("geometry"), environment: inputs.environment) { proxy, i in
      _makeNode(v.content(proxy), inputs: i)
    })
  }
}

/// Takes all it is offered and builds its content once its frame is
/// known (content placed at the top leading corner). Holds the render
/// context weakly so cached nodes in `_GraphPlace` do not retain-cycle it.
internal final class _GeometryNode: _ViewNode {
  weak var context: _RenderContext?
  let path: String
  let pathID: Int
  let make: (GeometryProxy, _ViewInputs) -> _ViewNode
  init(inputs: _ViewInputs, environment: EnvironmentValues, make: @escaping (GeometryProxy, _ViewInputs) -> _ViewNode) {
    self.context = inputs.base.context
    self.path = inputs.base.path
    self.pathID = inputs.base.pathID
    self.make = make
    super.init(environment: environment)
  }
  override func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize { return proposal.replacingUnspecifiedDimensions() }
  override func place(in rect: CGRect) {
    frame = rect
    guard let ctx = context else { return }
    let inputs = _ViewInputs(_GraphInputs(environment: environment, context: ctx, path: path, pathID: pathID))
    // The old content stays alive until the new one is placed: placing can
    // run program code that still holds parts of it.
    let previous = children
    let child = make(GeometryProxy(frameInHost: rect, spaces: environment._namedSpaces), inputs)
    children = [child]
    defer { withExtendedLifetime(previous) {} }
    let s = child.measure(ProposedViewSize(rect.size))
    child.place(in: CGRect(origin: rect.origin, size: s))
  }
}

@frozen
public struct _GeometryActionModifier<Value: Equatable>: ViewModifier {
  @usableFromInline var value: (GeometryProxy) -> Value
  @usableFromInline var action: (Value) -> Void
  public init(value: @escaping (GeometryProxy) -> Value, action: @escaping (Value) -> Void) {
    self.value = value
    self.action = action
  }
  public static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                               body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let m = modifier.value
    let last = inputs.base.context.store(inputs.base.path + "#geo") { _Box<Value?>(nil) }
    let node = _CallbackNode(content: body(_Graph(), inputs).node, environment: inputs.environment)
    node.afterLayout = { n in
      let v = m.value(GeometryProxy(frameInHost: n.frame, spaces: n.environment._namedSpaces))
      if last.value != v {
        last.value = v
        _GraphHost.afterPlacement { m.action(v) }
      }
    }
    return _ViewOutputs(node)
  }
  public func body(content: Content) -> Never { fatalError("no body") }
  public typealias Body = Never
}
/// The value a geometry change action saw last, kept at the view's place:
/// the two-value action is given it with the new one.
final class _GeometryChangeBox<Value>: _PrunableState {
  var value: Value?
}
/// `onGeometryChange(for:of:action:)` with the old and new values.
internal struct _GeometryChangeModifier<Value: Equatable>: ViewModifier {
  var value: (GeometryProxy) -> Value
  var action: (Value, Value) -> Void
  typealias Body = Never
  func body(content: Content) -> Never { fatalError("no body") }
  static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                        body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let m = modifier.value
    let last = inputs.base.context.store(inputs.base.path + "#geo2") { _GeometryChangeBox<Value>() }
    let node = _CallbackNode(content: body(_Graph(), inputs).node, environment: inputs.environment)
    node.afterLayout = { n in
      let v = m.value(GeometryProxy(frameInHost: n.frame, spaces: n.environment._namedSpaces))
      let old = last.value
      if old != v {
        last.value = v
        _GraphHost.afterPlacement { m.action(old ?? v, v) }
      }
    }
    return _ViewOutputs(node)
  }
}
extension View {
  public func onGeometryChange<T: Equatable>(for type: T.Type, of transform: @escaping (GeometryProxy) -> T,
                                             action: @escaping (T) -> Void) -> some View {
    return modifier(_GeometryActionModifier(value: transform, action: action))
  }
  public func onGeometryChange<T: Equatable>(for type: T.Type, of transform: @escaping (GeometryProxy) -> T,
                                             action: @escaping (T, T) -> Void) -> some View {
    return modifier(_GeometryChangeModifier(value: transform, action: action))
  }
}
