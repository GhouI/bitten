// Gestures: what they are made of, and the recognizers that follow a press
// for them. A press goes to every gesture around the point it is at
// (GestureArbiter.swift); each recognizer says how far its gesture is.

import AppKit
import CoreGraphics
import Foundation

@frozen
public struct GestureMask: OptionSet, Sendable {
  public let rawValue: UInt32
  public init(rawValue: UInt32) { self.rawValue = rawValue }
  public static let none = GestureMask([])
  public static let gesture = GestureMask(rawValue: 1)
  public static let subviews = GestureMask(rawValue: 2)
  public static let all = GestureMask(rawValue: 3)
}

/// What a gesture is made with: where its view is.
public struct _GestureInputs {
  let space: _GestureSpace
  var view: _ViewInputs
}
public struct _GestureOutputs<Value> {
  let recognizer: _Recognizer<Value>
}

public protocol Gesture<Value> {
  associatedtype Value
  associatedtype Body: Gesture
  static func _makeGesture(gesture: _GraphValue<Self>, inputs: _GestureInputs) -> _GestureOutputs<Value>
  var body: Body { get }
}
extension Gesture where Value == Body.Value {
  /// A gesture made of others: its own properties are kept beside the view's.
  public static func _makeGesture(gesture: _GraphValue<Self>, inputs: _GestureInputs) -> _GestureOutputs<Value> {
    var g = gesture.value, inner = inputs
    inner.view = inputs.view.named("gesture")
    _installDynamicProperties(&g, inputs: inner.view)
    let body = g.body
    return Body._makeGesture(gesture: _GraphValue({ body }), inputs: inner)
  }
}
extension Never: Gesture {
  public typealias Value = Never
  public static func _makeGesture(gesture: _GraphValue<Never>, inputs: _GestureInputs) -> _GestureOutputs<Never> { fatalError("no gesture") }
}
extension Gesture where Body == Never {
  public var body: Never { fatalError("primitive gesture") }
}
extension Optional: Gesture where Wrapped: Gesture {
  public typealias Value = Wrapped.Value
  public typealias Body = Never
  public static func _makeGesture(gesture: _GraphValue<Optional>, inputs: _GestureInputs) -> _GestureOutputs<Wrapped.Value> {
    guard let g = gesture.value else { return .init(recognizer: _NoRecognizer()) }
    return Wrapped._makeGesture(gesture: _GraphValue({ g }), inputs: inputs)
  }
}
public struct AnyGesture<Value>: Gesture {
  let make: (_GestureInputs) -> _Recognizer<Value>
  public init<T: Gesture>(_ gesture: T) where Value == T.Value { make = { gesture._recognizer($0) } }
  public typealias Body = Never
  public static func _makeGesture(gesture: _GraphValue<AnyGesture>, inputs: _GestureInputs) -> _GestureOutputs<Value> {
    return .init(recognizer: gesture.value.make(inputs))
  }
}
extension Gesture {
  func _recognizer(_ inputs: _GestureInputs) -> _Recognizer<Value> {
    return Self._makeGesture(gesture: _GraphValue({ self }), inputs: inputs).recognizer
  }
}

// MARK: - recognizers

struct _GestureEvent {
  enum Kind { case down, moved, up, timer }
  let kind: Kind
  /// In the host's space, now and where the press began.
  let point: CGPoint, start: CGPoint
  let time: TimeInterval
  let clicks: Int
  let modifiers: EventModifiers
  var distance: CGFloat { return ((point.x - start.x) * (point.x - start.x) + (point.y - start.y) * (point.y - start.y)).squareRoot() }
}
/// The spaces a gesture's points can be given in.
final class _GestureSpace {
  let frame: CGRect
  let map: (CGPoint) -> CGPoint
  let named: [_NamedSpace]
  weak var host: NSView?
  init(frame: CGRect, named: [_NamedSpace], host: NSView?, map: @escaping (CGPoint) -> CGPoint) {
    self.frame = frame
    self.named = named
    self.host = host
    self.map = map
  }
  func point(_ p: CGPoint, in space: CoordinateSpace) -> CGPoint {
    switch space {
    case .global: return p
    case .local:
      let q = map(p)
      return CGPoint(x: q.x - frame._minX, y: q.y - frame._minY)
    case .named(let name):
      guard let s = named.last(where: { $0.name == name }) else { return p }
      let q = map(p)
      return CGPoint(x: q.x - s.frame._minX, y: q.y - s.frame._minY)
    }
  }
}
extension CoordinateSpaceProtocol {
  var _space: CoordinateSpace {
    if self is LocalCoordinateSpace { return .local }
    if let n = self as? NamedCoordinateSpace { return .named(n.name) }
    return .global
  }
}

public class _AnyRecognizer {
  /// Possible: it may still be the gesture. Active: it is, and goes on.
  enum Phase { case possible, active, ended, failed }
  var phase = Phase.possible
  /// When it wants to be asked again though nothing happens.
  var deadline: TimeInterval?
  /// The program's closures to run once this gesture is the one that counts.
  var actions: [() -> Void] = []
  /// Whether gestures with less priority wait while this one is possible.
  var blocks: Bool { return true }
  var followsDrags: Bool { return false }
  func handle(_ e: _GestureEvent) {}
  /// Another gesture was recognized instead.
  func cancel() { phase = .failed }
  func takeActions() -> [() -> Void] {
    defer { actions = [] }
    return actions
  }
}
public class _Recognizer<Value>: _AnyRecognizer {
  var value: Value?
}
final class _NoRecognizer<Value>: _Recognizer<Value> {
  override init() {
    super.init()
    phase = .failed
  }
}

final class _TapRecognizer<Value>: _Recognizer<Value> {
  let count: Int
  let make: (CGPoint) -> Value
  private var taps = 0
  init(count: Int, _ make: @escaping (CGPoint) -> Value) {
    self.count = Swift.max(1, count)
    self.make = make
  }
  override func handle(_ e: _GestureEvent) {
    switch e.kind {
    case .down:
      if e.clicks <= 1 { taps = 0 }
      deadline = nil
    case .moved: if e.distance > 10 { phase = .failed }
    case .up:
      taps += 1
      if taps < count {
        deadline = e.time + NSEvent.doubleClickInterval
      } else {
        value = make(e.point)
        phase = .ended
      }
    case .timer: if let d = deadline, e.time >= d { phase = .failed }
    }
  }
}
public struct TapGesture: Gesture {
  public var count: Int
  public init(count: Int = 1) { self.count = count }
  public typealias Value = ()
  public typealias Body = Never
  public static func _makeGesture(gesture: _GraphValue<TapGesture>, inputs: _GestureInputs) -> _GestureOutputs<Void> {
    return .init(recognizer: _TapRecognizer(count: gesture.value.count) { _ in () })
  }
}
public struct SpatialTapGesture: Gesture {
  public struct Value: Equatable, @unchecked Sendable {
    public var location: CGPoint
  }
  public var count: Int
  public var coordinateSpace: CoordinateSpace
  public init<C: CoordinateSpaceProtocol>(count: Int = 1, coordinateSpace: C = LocalCoordinateSpace()) {
    self.count = count
    self.coordinateSpace = coordinateSpace._space
  }
  @_disfavoredOverload
  public init(count: Int = 1, coordinateSpace: CoordinateSpace = .local) {
    self.count = count
    self.coordinateSpace = coordinateSpace
  }
  public typealias Body = Never
  public static func _makeGesture(gesture: _GraphValue<SpatialTapGesture>, inputs: _GestureInputs) -> _GestureOutputs<Value> {
    let g = gesture.value, space = inputs.space
    return .init(recognizer: _TapRecognizer(count: g.count) { Value(location: space.point($0, in: g.coordinateSpace)) })
  }
}

final class _LongPressRecognizer: _Recognizer<Bool> {
  let duration: Double, distance: CGFloat
  init(_ duration: Double, _ distance: CGFloat) {
    self.duration = duration
    self.distance = distance
  }
  override func handle(_ e: _GestureEvent) {
    switch e.kind {
    case .down:
      value = true
      deadline = e.time + duration
      if duration <= 0 { phase = .ended }
    case .moved: if e.distance > distance { phase = .failed }
    case .up: phase = deadline.map { e.time >= $0 } == true ? .ended : .failed
    case .timer: if let d = deadline, e.time >= d { phase = .ended }
    }
  }
}
/// Its value is true from the press on; it ends when held long enough.
public struct LongPressGesture: Gesture {
  public var minimumDuration: Double
  public var maximumDistance: CGFloat
  public init(minimumDuration: Double = 0.5, maximumDistance: CGFloat = 10) {
    self.minimumDuration = minimumDuration
    self.maximumDistance = maximumDistance
  }
  public typealias Value = Bool
  public typealias Body = Never
  public static func _makeGesture(gesture: _GraphValue<LongPressGesture>, inputs: _GestureInputs) -> _GestureOutputs<Bool> {
    return .init(recognizer: _LongPressRecognizer(gesture.value.minimumDuration, gesture.value.maximumDistance))
  }
}

final class _DragRecognizer: _Recognizer<DragGesture.Value> {
  let distance: CGFloat
  let place: (CGPoint) -> CGPoint
  private var last: (time: TimeInterval, point: CGPoint)?
  private var velocity = CGSize(width: 0, height: 0)
  init(_ distance: CGFloat, _ place: @escaping (CGPoint) -> CGPoint) {
    self.distance = distance
    self.place = place
  }
  override var followsDrags: Bool { return true }
  override func handle(_ e: _GestureEvent) {
    if e.kind == .timer { return }
    let p = place(e.point)
    if let l = last, e.time > l.time {
      velocity = CGSize(width: (p.x - l.point.x) / CGFloat(e.time - l.time), height: (p.y - l.point.y) / CGFloat(e.time - l.time))
    }
    last = (e.time, p)
    if phase == .possible && e.kind != .up && e.distance >= distance { phase = .active }
    if phase == .active { value = .init(time: Date(), location: p, startLocation: place(e.start), velocity: velocity) }
    if e.kind == .up { phase = phase == .active ? .ended : .failed }
  }
}
public struct DragGesture: Gesture {
  public struct Value: Equatable, @unchecked Sendable {
    public var time: Date
    public var location: CGPoint
    public var startLocation: CGPoint
    public var translation: CGSize {
      return CGSize(width: location.x - startLocation.x, height: location.y - startLocation.y)
    }
    /// Points a second.
    public internal(set) var velocity: CGSize
    /// Where the drag would come to rest, slowing down from its velocity.
    public var predictedEndLocation: CGPoint {
      return CGPoint(x: location.x + velocity.width * 0.25, y: location.y + velocity.height * 0.25)
    }
    public var predictedEndTranslation: CGSize {
      return CGSize(width: translation.width + velocity.width * 0.25, height: translation.height + velocity.height * 0.25)
    }
  }
  public var minimumDistance: CGFloat
  public var coordinateSpace: CoordinateSpace
  public init(minimumDistance: CGFloat = 10) { self.init(minimumDistance: minimumDistance, coordinateSpace: CoordinateSpace.local) }
  public init<C: CoordinateSpaceProtocol>(minimumDistance: CGFloat = 10, coordinateSpace: C) {
    self.init(minimumDistance: minimumDistance, coordinateSpace: coordinateSpace._space)
  }
  @_disfavoredOverload
  public init(minimumDistance: CGFloat = 10, coordinateSpace: CoordinateSpace) {
    self.minimumDistance = minimumDistance
    self.coordinateSpace = coordinateSpace
  }
  public typealias Body = Never
  public static func _makeGesture(gesture: _GraphValue<DragGesture>, inputs: _GestureInputs) -> _GestureOutputs<Value> {
    let g = gesture.value, space = inputs.space
    return .init(recognizer: _DragRecognizer(g.minimumDistance) { space.point($0, in: g.coordinateSpace) })
  }
}

/// Moves the window with the pointer.
public struct WindowDragGesture: Gesture {
  public struct Value: Equatable, Sendable {}
  public init() {}
  public typealias Body = Never
  final class Recognizer: _Recognizer<Value> {
    let space: _GestureSpace
    private var from: (pointer: NSPoint, window: NSPoint)?
    init(_ space: _GestureSpace) { self.space = space }
    override var followsDrags: Bool { return true }
    override func handle(_ e: _GestureEvent) {
      guard e.kind != .timer, let window = MainActor.assumeIsolated({ space.host?.window }) else { return }
      MainActor.assumeIsolated {
        let now = NSEvent.mouseLocation
        if e.kind == .down { from = (now, window.frame.origin) }
        guard let f = from else { return }
        if phase == .possible && e.kind == .moved && e.distance >= 3 { phase = .active }
        if phase == .active {
          value = Value()
          let to = NSPoint(x: f.window.x + now.x - f.pointer.x, y: f.window.y + now.y - f.pointer.y)
          actions.append { MainActor.assumeIsolated { window.setFrameOrigin(to) } }
        }
        if e.kind == .up { phase = phase == .active ? .ended : .failed }
      }
    }
  }
  public static func _makeGesture(gesture: _GraphValue<WindowDragGesture>, inputs: _GestureInputs) -> _GestureOutputs<Value> {
    return .init(recognizer: Recognizer(inputs.space))
  }
}

// Two fingers on a trackpad. No such events arrive here, so these are never
// recognized; they must not keep a mouse's gestures waiting either.
public struct MagnificationGesture: Gesture {
  public typealias Value = CGFloat
  public var minimumScaleDelta: CGFloat
  public init(minimumScaleDelta: CGFloat = 0.01) { self.minimumScaleDelta = minimumScaleDelta }
  public typealias Body = Never
  public static func _makeGesture(gesture: _GraphValue<MagnificationGesture>, inputs: _GestureInputs) -> _GestureOutputs<CGFloat> {
    return .init(recognizer: _NoRecognizer())
  }
}
public struct RotationGesture: Gesture {
  public typealias Value = Angle
  public var minimumAngleDelta: Angle
  public init(minimumAngleDelta: Angle = .degrees(1)) { self.minimumAngleDelta = minimumAngleDelta }
  public typealias Body = Never
  public static func _makeGesture(gesture: _GraphValue<RotationGesture>, inputs: _GestureInputs) -> _GestureOutputs<Angle> {
    return .init(recognizer: _NoRecognizer())
  }
}
public struct MagnifyGesture: Gesture {
  public struct Value: Equatable, @unchecked Sendable {
    public var time: Date
    public var magnification: CGFloat
    public var velocity: CGFloat
    public var startAnchor: UnitPoint
    public var startLocation: CGPoint
  }
  public var minimumScaleDelta: CGFloat
  public init(minimumScaleDelta: CGFloat = 0.01) { self.minimumScaleDelta = minimumScaleDelta }
  public typealias Body = Never
  public static func _makeGesture(gesture: _GraphValue<MagnifyGesture>, inputs: _GestureInputs) -> _GestureOutputs<Value> {
    return .init(recognizer: _NoRecognizer())
  }
}
public struct RotateGesture: Gesture {
  public struct Value: Equatable, @unchecked Sendable {
    public var time: Date
    public var rotation: Angle
    public var velocity: Angle
    public var startAnchor: UnitPoint
    public var startLocation: CGPoint
  }
  public var minimumAngleDelta: Angle
  public init(minimumAngleDelta: Angle = .degrees(1)) { self.minimumAngleDelta = minimumAngleDelta }
  public typealias Body = Never
  public static func _makeGesture(gesture: _GraphValue<RotateGesture>, inputs: _GestureInputs) -> _GestureOutputs<Value> {
    return .init(recognizer: _NoRecognizer())
  }
}

// MARK: - gestures made from one other

/// Follows another gesture's recognizer.
class _OuterRecognizer<Inner, Value>: _Recognizer<Value> {
  let inner: _Recognizer<Inner>
  init(_ inner: _Recognizer<Inner>) {
    self.inner = inner
    super.init()
    phase = inner.phase
  }
  override var blocks: Bool { return inner.blocks }
  override var followsDrags: Bool { return inner.followsDrags }
  override func handle(_ e: _GestureEvent) {
    inner.handle(e)
    phase = inner.phase
    deadline = inner.deadline
    actions += inner.takeActions()
    followed()
  }
  /// The inner gesture went on.
  func followed() {}
  override func cancel() {
    inner.cancel()
    super.cancel()
  }
}
final class _CallbackRecognizer<Value>: _OuterRecognizer<Value, Value> {
  var changed: ((Value) -> Bool)?
  var ended: ((Value) -> Void)?
  var action: ((Value) -> Void)?
  override func followed() {
    value = inner.value
    guard let v = value else { return }
    switch phase {
    case .possible, .active: if changed?(v) == true, let a = action { actions.append { a(v) } }
    case .ended: if let a = ended { actions.append { a(v) } }
    case .failed: break
    }
  }
}
public struct _ChangedGesture<Content: Gesture>: Gesture where Content.Value: Equatable {
  let content: Content
  let action: (Content.Value) -> Void
  public typealias Value = Content.Value
  public typealias Body = Never
  public static func _makeGesture(gesture: _GraphValue<_ChangedGesture>, inputs: _GestureInputs) -> _GestureOutputs<Content.Value> {
    let g = gesture.value, r = _CallbackRecognizer(g.content._recognizer(inputs))
    var last: Content.Value?
    r.changed = { v in
      defer { last = v }
      return last != v
    }
    r.action = g.action
    return .init(recognizer: r)
  }
}
public struct _EndedGesture<Content: Gesture>: Gesture {
  let content: Content
  let action: (Content.Value) -> Void
  public typealias Value = Content.Value
  public typealias Body = Never
  public static func _makeGesture(gesture: _GraphValue<_EndedGesture>, inputs: _GestureInputs) -> _GestureOutputs<Content.Value> {
    let g = gesture.value, r = _CallbackRecognizer(g.content._recognizer(inputs))
    r.ended = g.action
    return .init(recognizer: r)
  }
}
final class _MapRecognizer<Inner, Value>: _OuterRecognizer<Inner, Value> {
  let transform: (Inner) -> Value
  init(_ inner: _Recognizer<Inner>, _ transform: @escaping (Inner) -> Value) {
    self.transform = transform
    super.init(inner)
  }
  override func followed() { value = inner.value.map(transform) }
}
public struct _MapGesture<Content: Gesture, Value>: Gesture {
  let content: Content
  let transform: (Content.Value) -> Value
  public typealias Body = Never
  public static func _makeGesture(gesture: _GraphValue<_MapGesture>, inputs: _GestureInputs) -> _GestureOutputs<Value> {
    let g = gesture.value
    return .init(recognizer: _MapRecognizer(g.content._recognizer(inputs), g.transform))
  }
}
final class _ModifiersRecognizer<Value>: _OuterRecognizer<Value, Value> {
  let modifiers: EventModifiers
  init(_ inner: _Recognizer<Value>, _ modifiers: EventModifiers) {
    self.modifiers = modifiers
    super.init(inner)
  }
  override func handle(_ e: _GestureEvent) {
    if e.kind == .down && !e.modifiers.isSuperset(of: modifiers) { return cancel() }
    super.handle(e)
  }
  override func followed() { value = inner.value }
}
/// Only while some modifier keys are down.
public struct _ModifiersGesture<Content: Gesture>: Gesture {
  let content: Content
  let modifiers: EventModifiers
  public typealias Value = Content.Value
  public typealias Body = Never
  public static func _makeGesture(gesture: _GraphValue<_ModifiersGesture>, inputs: _GestureInputs) -> _GestureOutputs<Content.Value> {
    return .init(recognizer: _ModifiersRecognizer(gesture.value.content._recognizer(inputs), gesture.value.modifiers))
  }
}

// MARK: - state while a gesture goes on

/// A value a gesture sets while it goes on, and which goes back to what it
/// was when the gesture ends or something else takes its place.
@propertyWrapper @frozen
public struct GestureState<Value>: DynamicProperty {
  @usableFromInline internal var state: State<Value>
  @usableFromInline internal let reset: (Binding<Value>) -> Void
  public init(wrappedValue: Value) { self.init(initialValue: wrappedValue) }
  public init(initialValue: Value) {
    state = State(initialValue: initialValue)
    reset = { $0.wrappedValue = initialValue }
  }
  public init(wrappedValue: Value, resetTransaction: Transaction) { self.init(initialValue: wrappedValue, resetTransaction: resetTransaction) }
  public init(initialValue: Value, resetTransaction: Transaction) {
    state = State(initialValue: initialValue)
    reset = { $0.transaction(resetTransaction).wrappedValue = initialValue }
  }
  public init(wrappedValue: Value, reset: @escaping (Value, inout Transaction) -> Void) { self.init(initialValue: wrappedValue, reset: reset) }
  public init(initialValue: Value, reset: @escaping (Value, inout Transaction) -> Void) {
    state = State(initialValue: initialValue)
    self.reset = { b in
      var t = Transaction()
      reset(b.wrappedValue, &t)
      b.transaction(t).wrappedValue = initialValue
    }
  }
  public var wrappedValue: Value { return state.wrappedValue }
  public var projectedValue: GestureState<Value> { return self }
}
extension GestureState where Value: ExpressibleByNilLiteral {
  public init(resetTransaction: Transaction = Transaction()) { self.init(initialValue: nil, resetTransaction: resetTransaction) }
  public init(reset: @escaping (Value, inout Transaction) -> Void) { self.init(initialValue: nil, reset: reset) }
}
final class _StateRecognizer<Value, S>: _OuterRecognizer<Value, Value> {
  let state: GestureState<S>
  let update: (Value, inout S, inout Transaction) -> Void
  private var isSet = false
  init(_ inner: _Recognizer<Value>, _ state: GestureState<S>, _ update: @escaping (Value, inout S, inout Transaction) -> Void) {
    self.state = state
    self.update = update
    super.init(inner)
  }
  override func followed() {
    value = inner.value
    switch phase {
    case .possible, .active:
      guard let v = value else { return }
      actions.append { [self] in
        isSet = true
        let b = state.state.projectedValue
        var s = b.wrappedValue, t = Transaction()
        update(v, &s, &t)
        b.transaction(t).wrappedValue = s
      }
    case .ended: actions.append { [self] in back() }
    case .failed: back()
    }
  }
  private func back() {
    if isSet { state.reset(state.state.projectedValue) }
    isSet = false
  }
  override func cancel() {
    super.cancel()
    back()
  }
}
public struct GestureStateGesture<Base: Gesture, State>: Gesture {
  public var base: Base
  public var state: GestureState<State>
  public var body: (Base.Value, inout State, inout Transaction) -> Void
  public init(base: Base, state: GestureState<State>, body: @escaping (Base.Value, inout State, inout Transaction) -> Void) {
    self.base = base
    self.state = state
    self.body = body
  }
  public typealias Value = Base.Value
  public typealias Body = Never
  public static func _makeGesture(gesture: _GraphValue<GestureStateGesture>, inputs: _GestureInputs) -> _GestureOutputs<Base.Value> {
    let g = gesture.value
    return .init(recognizer: _StateRecognizer(g.base._recognizer(inputs), g.state, g.body))
  }
}

// MARK: - gestures made from two

/// Both at once; it ends when both have.
public struct SimultaneousGesture<First: Gesture, Second: Gesture>: Gesture {
  public struct Value {
    public var first: First.Value?
    public var second: Second.Value?
  }
  public var first: First
  public var second: Second
  public init(_ first: First, _ second: Second) {
    self.first = first
    self.second = second
  }
  public typealias Body = Never
  final class Recognizer: _Recognizer<Value> {
    let a: _Recognizer<First.Value>, b: _Recognizer<Second.Value>
    init(_ a: _Recognizer<First.Value>, _ b: _Recognizer<Second.Value>) {
      self.a = a
      self.b = b
      super.init()
      follow()
    }
    override var followsDrags: Bool { return a.followsDrags || b.followsDrags }
    private func follow() {
      let both = [a.phase, b.phase]
      phase = both == [.failed, .failed] ? .failed : both.allSatisfy { $0 == .ended || $0 == .failed } ? .ended
        : both.contains(.active) || both.contains(.ended) ? .active : .possible
      deadline = [a.deadline, b.deadline].compactMap { $0 }.min()
      if a.phase != .failed && a.value != nil || b.phase != .failed && b.value != nil {
        value = Value(first: a.phase == .failed ? nil : a.value, second: b.phase == .failed ? nil : b.value)
      }
    }
    override func handle(_ e: _GestureEvent) {
      if a.phase == .possible || a.phase == .active { a.handle(e) }
      if b.phase == .possible || b.phase == .active { b.handle(e) }
      actions += a.takeActions() + b.takeActions()
      follow()
    }
    override func cancel() {
      if a.phase != .ended { a.cancel() }
      if b.phase != .ended { b.cancel() }
      super.cancel()
    }
  }
  public static func _makeGesture(gesture: _GraphValue<SimultaneousGesture>, inputs: _GestureInputs) -> _GestureOutputs<Value> {
    return .init(recognizer: Recognizer(gesture.value.first._recognizer(inputs), gesture.value.second._recognizer(inputs)))
  }
}
extension SimultaneousGesture.Value: Equatable where First.Value: Equatable, Second.Value: Equatable {}
extension SimultaneousGesture.Value: Hashable where First.Value: Hashable, Second.Value: Hashable {}
extension SimultaneousGesture.Value: Sendable where First.Value: Sendable, Second.Value: Sendable {}

/// One after the other: the second begins where the first ended.
public struct SequenceGesture<First: Gesture, Second: Gesture>: Gesture {
  public enum Value {
    case first(First.Value)
    case second(First.Value, Second.Value?)
  }
  public var first: First
  public var second: Second
  public init(_ first: First, _ second: Second) {
    self.first = first
    self.second = second
  }
  public typealias Body = Never
  final class Recognizer: _Recognizer<Value> {
    let a: _Recognizer<First.Value>, b: _Recognizer<Second.Value>
    init(_ a: _Recognizer<First.Value>, _ b: _Recognizer<Second.Value>) {
      self.a = a
      self.b = b
      super.init()
      if a.phase == .failed || b.phase == .failed { phase = .failed }
    }
    override var followsDrags: Bool { return a.followsDrags || b.followsDrags }
    override func handle(_ e: _GestureEvent) {
      if a.phase != .ended {
        a.handle(e)
        actions += a.takeActions()
        deadline = a.deadline
        if let v = a.value { value = .first(v) }
        phase = a.phase == .ended ? .active : a.phase
        guard a.phase == .ended, let v = a.value else { return }
        value = .second(v, nil)
        deadline = nil
        // The button is still down: the second gesture's press began here.
        if e.kind != .up { b.handle(_GestureEvent(kind: .down, point: e.point, start: e.start, time: e.time, clicks: 1, modifiers: e.modifiers)) }
      } else {
        b.handle(e)
      }
      actions += b.takeActions()
      deadline = b.deadline
      if let v = a.value { value = .second(v, b.value) }
      phase = b.phase == .ended || b.phase == .failed ? b.phase : .active
    }
    override func cancel() {
      if a.phase != .ended { a.cancel() }
      b.cancel()
      super.cancel()
    }
  }
  public static func _makeGesture(gesture: _GraphValue<SequenceGesture>, inputs: _GestureInputs) -> _GestureOutputs<Value> {
    return .init(recognizer: Recognizer(gesture.value.first._recognizer(inputs), gesture.value.second._recognizer(inputs)))
  }
}
extension SequenceGesture.Value: Equatable where First.Value: Equatable, Second.Value: Equatable {}
extension SequenceGesture.Value: Sendable where First.Value: Sendable, Second.Value: Sendable {}

/// The first, or when that fails the second.
public struct ExclusiveGesture<First: Gesture, Second: Gesture>: Gesture {
  public enum Value {
    case first(First.Value)
    case second(Second.Value)
  }
  public var first: First
  public var second: Second
  public init(_ first: First, _ second: Second) {
    self.first = first
    self.second = second
  }
  public typealias Body = Never
  final class Recognizer: _Recognizer<Value> {
    let a: _Recognizer<First.Value>, b: _Recognizer<Second.Value>
    init(_ a: _Recognizer<First.Value>, _ b: _Recognizer<Second.Value>) {
      self.a = a
      self.b = b
      super.init()
      if a.phase == .failed && b.phase == .failed { phase = .failed }
    }
    override var followsDrags: Bool { return a.followsDrags || b.followsDrags }
    override func handle(_ e: _GestureEvent) {
      if a.phase == .possible || a.phase == .active { a.handle(e) }
      if a.phase != .active && a.phase != .ended && (b.phase == .possible || b.phase == .active) { b.handle(e) }
      deadline = [a.deadline, b.deadline].compactMap { $0 }.min()
      actions += a.takeActions()
      switch a.phase {
      case .active, .ended:
        if b.phase != .failed { b.cancel() }
        _ = b.takeActions()
        value = a.value.map { .first($0) }
        phase = a.phase
      case .possible:
        // (What the second would do waits for the first to fail.)
        value = a.value.map { .first($0) }
      case .failed:
        actions += b.takeActions()
        value = b.value.map { .second($0) }
        phase = b.phase
      }
    }
    override func cancel() {
      a.cancel()
      b.cancel()
      super.cancel()
    }
  }
  public static func _makeGesture(gesture: _GraphValue<ExclusiveGesture>, inputs: _GestureInputs) -> _GestureOutputs<Value> {
    return .init(recognizer: Recognizer(gesture.value.first._recognizer(inputs), gesture.value.second._recognizer(inputs)))
  }
}
extension ExclusiveGesture.Value: Equatable where First.Value: Equatable, Second.Value: Equatable {}
extension ExclusiveGesture.Value: Sendable where First.Value: Sendable, Second.Value: Sendable {}

extension Gesture {
  public func onEnded(_ action: @escaping (Value) -> Void) -> _EndedGesture<Self> {
    return _EndedGesture(content: self, action: action)
  }
  public func map<T>(_ body: @escaping (Value) -> T) -> _MapGesture<Self, T> {
    return _MapGesture(content: self, transform: body)
  }
  public func modifiers(_ modifiers: EventModifiers) -> _ModifiersGesture<Self> { return _ModifiersGesture(content: self, modifiers: modifiers) }
  public func updating<State>(_ state: GestureState<State>, body: @escaping (Value, inout State, inout Transaction) -> Void) -> GestureStateGesture<Self, State> {
    return GestureStateGesture(base: self, state: state, body: body)
  }
  public func simultaneously<Other: Gesture>(with other: Other) -> SimultaneousGesture<Self, Other> { return SimultaneousGesture(self, other) }
  public func sequenced<Other: Gesture>(before other: Other) -> SequenceGesture<Self, Other> { return SequenceGesture(self, other) }
  public func exclusively<Other: Gesture>(before other: Other) -> ExclusiveGesture<Self, Other> { return ExclusiveGesture(self, other) }
}
extension Gesture where Value: Equatable {
  public func onChanged(_ action: @escaping (Value) -> Void) -> _ChangedGesture<Self> {
    return _ChangedGesture(content: self, action: action)
  }
}

// MARK: - on views

internal struct _GestureModifier<G: Gesture>: ViewModifier {
  var gesture: G
  var kind = _GestureNode.Kind.normal
  var mask = GestureMask.all
  typealias Body = Never
  func body(content: Content) -> Never { fatalError("no body") }
  static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                        body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let m = modifier.value
    let node = _GestureNode(environment: inputs.environment, children: [body(_Graph(), inputs).node])
    node.kind = m.kind
    node.mask = m.mask
    let own = inputs.named("#gesture")
    node.make = { m.gesture._recognizer(_GestureInputs(space: $0, view: own)) }
    return _ViewOutputs(node)
  }
}
/// Several gestures can be around one point: the innermost has the first
/// say, but one with high priority comes before those inside it.
internal final class _GestureNode: _ViewNode {
  enum Kind { case normal, simultaneous, highPriority }
  var kind = Kind.normal
  var mask = GestureMask.all
  var make: (_GestureSpace) -> _AnyRecognizer = { _ in _NoRecognizer<Never>() }
  var takesPresses: Bool { return mask.contains(.gesture) && environment.isEnabled }
  override func hit(_ point: CGPoint) -> _ViewNode? {
    guard frame._contains(point) else { return nil }
    if mask.contains(.subviews), let inner = super.hit(point) { return inner }
    return takesPresses && kind != .simultaneous && hitsContent(point) ? self : nil
  }
  override func collectGestures(_ point: CGPoint, map: @escaping (CGPoint) -> CGPoint, into: inout [(_GestureNode, (CGPoint) -> CGPoint)]) {
    guard hitsContent(point) else { return }
    if takesPresses { into.append((self, map)) }
    if mask.contains(.subviews) { super.collectGestures(point, map: map, into: &into) }
  }
}

extension View {
  public func gesture<G: Gesture>(_ gesture: G, including mask: GestureMask = .all) -> some View {
    return modifier(_GestureModifier(gesture: gesture, mask: mask))
  }
  public func gesture<G: Gesture>(_ gesture: G, isEnabled: Bool) -> some View {
    return modifier(_GestureModifier(gesture: gesture, mask: isEnabled ? .all : .subviews))
  }
  public func simultaneousGesture<G: Gesture>(_ gesture: G, including mask: GestureMask = .all) -> some View {
    return modifier(_GestureModifier(gesture: gesture, kind: .simultaneous, mask: mask))
  }
  public func simultaneousGesture<G: Gesture>(_ gesture: G, isEnabled: Bool) -> some View {
    return modifier(_GestureModifier(gesture: gesture, kind: .simultaneous, mask: isEnabled ? .all : .subviews))
  }
  public func highPriorityGesture<G: Gesture>(_ gesture: G, including mask: GestureMask = .all) -> some View {
    return modifier(_GestureModifier(gesture: gesture, kind: .highPriority, mask: mask))
  }
  public func highPriorityGesture<G: Gesture>(_ gesture: G, isEnabled: Bool) -> some View {
    return modifier(_GestureModifier(gesture: gesture, kind: .highPriority, mask: isEnabled ? .all : .subviews))
  }
  public func onTapGesture(count: Int = 1, perform action: @escaping () -> Void) -> some View {
    return modifier(_GestureModifier(gesture: TapGesture(count: count).onEnded { action() }))
  }
  public func onTapGesture<C: CoordinateSpaceProtocol>(count: Int = 1, coordinateSpace: C = LocalCoordinateSpace(),
                                                       perform action: @escaping (CGPoint) -> Void) -> some View {
    return modifier(_GestureModifier(gesture: SpatialTapGesture(count: count, coordinateSpace: coordinateSpace).onEnded { action($0.location) }))
  }
  @_disfavoredOverload
  public func onTapGesture(count: Int = 1, coordinateSpace: CoordinateSpace, perform action: @escaping (CGPoint) -> Void) -> some View {
    return modifier(_GestureModifier(gesture: SpatialTapGesture(count: count, coordinateSpace: coordinateSpace).onEnded { action($0.location) }))
  }
  public func onLongPressGesture(minimumDuration: Double = 0.5, maximumDistance: CGFloat = 10,
                                 perform action: @escaping () -> Void,
                                 onPressingChanged: ((Bool) -> Void)? = nil) -> some View {
    return modifier(_GestureModifier(gesture: _PressGesture(press: LongPressGesture(minimumDuration: minimumDuration, maximumDistance: maximumDistance),
                                                            action: action, pressing: onPressingChanged)))
  }
  @_disfavoredOverload
  public func onLongPressGesture(minimumDuration: Double = 0.5, maximumDistance: CGFloat = 10,
                                 pressing: ((Bool) -> Void)? = nil, perform action: @escaping () -> Void) -> some View {
    return onLongPressGesture(minimumDuration: minimumDuration, maximumDistance: maximumDistance, perform: action, onPressingChanged: pressing)
  }
}
/// A long press that tells when pressing begins and when it is over,
/// whichever way.
struct _PressGesture: Gesture {
  let press: LongPressGesture
  let action: () -> Void
  let pressing: ((Bool) -> Void)?
  typealias Value = Bool
  typealias Body = Never
  final class Recognizer: _OuterRecognizer<Bool, Bool> {
    let action: () -> Void, pressing: ((Bool) -> Void)?
    private var isPressing = false
    init(_ g: _PressGesture, _ inputs: _GestureInputs) {
      action = g.action
      pressing = g.pressing
      super.init(g.press._recognizer(inputs))
    }
    private func tell(_ on: Bool) {
      if isPressing != on { pressing?(on) }
      isPressing = on
    }
    override func followed() {
      value = inner.value
      switch phase {
      case .possible, .active: if !isPressing { actions.append { [self] in tell(true) } }
      case .ended: actions += [action, { [self] in tell(false) }]
      case .failed: tell(false)
      }
    }
    override func cancel() {
      super.cancel()
      tell(false)
    }
  }
  static func _makeGesture(gesture: _GraphValue<_PressGesture>, inputs: _GestureInputs) -> _GestureOutputs<Bool> {
    return .init(recognizer: Recognizer(gesture.value, inputs))
  }
}
