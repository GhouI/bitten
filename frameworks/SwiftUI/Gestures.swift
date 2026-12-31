// Gestures.

import CoreGraphics

@frozen
public struct GestureMask: OptionSet, Sendable {
  public let rawValue: UInt32
  public init(rawValue: UInt32) { self.rawValue = rawValue }
  public static let none = GestureMask([])
  public static let gesture = GestureMask(rawValue: 1)
  public static let subviews = GestureMask(rawValue: 2)
  public static let all = GestureMask(rawValue: 3)
}

/// What a gesture does with clicks and drags on its view's node.
public struct _GestureHandlers {
  var tap: ((CGPoint) -> Void)?
  var changed: ((CGPoint, CGPoint) -> Void)?
  var ended: ((CGPoint, CGPoint) -> Void)?
  init(tap: ((CGPoint) -> Void)? = nil, changed: ((CGPoint, CGPoint) -> Void)? = nil,
       ended: ((CGPoint, CGPoint) -> Void)? = nil) {
    self.tap = tap
    self.changed = changed
    self.ended = ended
  }
}

public protocol Gesture {
  associatedtype Value
  associatedtype Body: Gesture
  var body: Body { get }
  func _handlers() -> _GestureHandlers
}
extension Gesture {
  public var body: Never { fatalError("primitive gesture") }
  public func _handlers() -> _GestureHandlers { return _GestureHandlers() }
}
extension Never: Gesture {
  public typealias Value = Never
}

public struct TapGesture: Gesture {
  public var count: Int
  var action: (() -> Void)?
  public init(count: Int = 1) {
    self.count = count
    action = nil
  }
  public typealias Value = ()
  public typealias Body = Never
  public func _handlers() -> _GestureHandlers {
    let a = action
    return _GestureHandlers(tap: { _ in a?() })
  }
}

/// Gestures whose values are drags: a drag gesture, with actions added
/// (`.onChanged { }.onEnded { }` keeps both).
internal protocol _DragGestureChain {}

public struct DragGesture: Gesture {
  public struct Value: Equatable, Sendable {
    public var time: Date
    public var location: CGPoint
    public var startLocation: CGPoint
    public var translation: CGSize {
      return CGSize(width: location.x - startLocation.x, height: location.y - startLocation.y)
    }
    public var velocity: CGSize { return CGSize(width: 0, height: 0) }
    public var predictedEndLocation: CGPoint { return location }
    public var predictedEndTranslation: CGSize { return translation }
    public static func == (a: Value, b: Value) -> Bool {
      return a.location.x == b.location.x && a.location.y == b.location.y && a.startLocation.x == b.startLocation.x &&
        a.startLocation.y == b.startLocation.y
    }
  }
  public var minimumDistance: CGFloat
  public init(minimumDistance: CGFloat = 10) { self.minimumDistance = minimumDistance }
  public init<C: CoordinateSpaceProtocol>(minimumDistance: CGFloat = 10, coordinateSpace: C) {
    self.minimumDistance = minimumDistance
  }
  @_disfavoredOverload
  public init(minimumDistance: CGFloat = 10, coordinateSpace: CoordinateSpace) { self.minimumDistance = minimumDistance }
  public typealias Body = Never
}

public struct _ChangedGesture<Content: Gesture>: Gesture where Content.Value: Equatable {
  let content: Content
  let action: (Content.Value) -> Void
  public typealias Value = Content.Value
  public typealias Body = Never
  public func _handlers() -> _GestureHandlers {
    var h = content._handlers()
    if Content.self is _DragGestureChain.Type {
      let a = action
      let prior = h.changed
      h.changed = { start, p in
        prior?(start, p)
        a(DragGesture.Value(time: Date(), location: p, startLocation: start) as! Content.Value)
      }
    }
    return h
  }
}
public struct _EndedGesture<Content: Gesture>: Gesture {
  let content: Content
  let action: (Content.Value) -> Void
  public typealias Value = Content.Value
  public typealias Body = Never
  public func _handlers() -> _GestureHandlers {
    var h = content._handlers()
    let a = action
    if Content.self is _DragGestureChain.Type {
      let prior = h.ended
      h.ended = { start, p in
        prior?(start, p)
        a(DragGesture.Value(time: Date(), location: p, startLocation: start) as! Content.Value)
      }
    } else if Content.Value.self == Void.self {
      let prior = h.tap
      h.tap = { p in
        prior?(p)
        a(() as! Content.Value)
      }
    }
    return h
  }
}
extension DragGesture: _DragGestureChain {}
extension _ChangedGesture: _DragGestureChain where Content: _DragGestureChain {}
extension _EndedGesture: _DragGestureChain where Content: _DragGestureChain {}

public struct _MapGesture<Content: Gesture, Value>: Gesture {
  let content: Content
  let transform: (Content.Value) -> Value
  public typealias Body = Never
  public func _handlers() -> _GestureHandlers { return content._handlers() }
}
public struct AnyGesture<Value>: Gesture {
  let handlers: () -> _GestureHandlers
  public init<T: Gesture>(_ gesture: T) where Value == T.Value { handlers = { gesture._handlers() } }
  public typealias Body = Never
  public func _handlers() -> _GestureHandlers { return handlers() }
}
extension Gesture {
  public func onEnded(_ action: @escaping (Value) -> Void) -> _EndedGesture<Self> {
    return _EndedGesture(content: self, action: action)
  }
  public func map<T>(_ body: @escaping (Value) -> T) -> _MapGesture<Self, T> {
    return _MapGesture(content: self, transform: body)
  }
}
extension Gesture where Value: Equatable {
  public func onChanged(_ action: @escaping (Value) -> Void) -> _ChangedGesture<Self> {
    return _ChangedGesture(content: self, action: action)
  }
}

internal struct _GestureModifier<G: Gesture>: ViewModifier {
  var gesture: G
  typealias Body = Never
  func body(content: Content) -> Never { fatalError("no body") }
  static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                        body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let h = modifier.value.gesture._handlers()
    let node = _ControlNode(environment: inputs.environment, children: [body(_Graph(), inputs).node])
    if let t = h.tap { node.onTap = t }
    if h.changed != nil || h.ended != nil {
      node.onDrag = { start, p, ended in
        if ended { h.ended?(start, p) } else { h.changed?(start, p) }
      }
    }
    return _ViewOutputs(node)
  }
}

extension View {
  public func gesture<G: Gesture>(_ gesture: G, including mask: GestureMask = .all) -> some View {
    return modifier(_GestureModifier(gesture: gesture))
  }
  public func simultaneousGesture<G: Gesture>(_ gesture: G, including mask: GestureMask = .all) -> some View {
    return modifier(_GestureModifier(gesture: gesture))
  }
  public func highPriorityGesture<G: Gesture>(_ gesture: G, including mask: GestureMask = .all) -> some View {
    return modifier(_GestureModifier(gesture: gesture))
  }
  public func onTapGesture(count: Int = 1, perform action: @escaping () -> Void) -> some View {
    var g = TapGesture(count: count)
    g.action = action
    return modifier(_GestureModifier(gesture: g))
  }
  public func onTapGesture<C: CoordinateSpaceProtocol>(count: Int = 1, coordinateSpace: C,
                                                       perform action: @escaping (CGPoint) -> Void) -> some View {
    return modifier(_PointTapModifier(action: action))
  }
  public func onLongPressGesture(minimumDuration: Double = 0.5, maximumDistance: CGFloat = 10,
                                 perform action: @escaping () -> Void,
                                 onPressingChanged: ((Bool) -> Void)? = nil) -> some View {
    return onTapGesture(perform: action)
  }
}
internal struct _PointTapModifier: ViewModifier {
  var action: (CGPoint) -> Void
  typealias Body = Never
  func body(content: Content) -> Never { fatalError("no body") }
  static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                        body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let a = modifier.value.action
    let node = _ControlNode(environment: inputs.environment, children: [body(_Graph(), inputs).node])
    node.onTap = { [unowned node] p in a(CGPoint(x: p.x - node.frame._minX, y: p.y - node.frame._minY)) }
    return _ViewOutputs(node)
  }
}
