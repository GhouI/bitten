// Animation, transactions and transitions. Nothing is interpolated: changes
// land at once.

import CoreGraphics

/// What an animation is; the struct is one reference wide, like the app expects.
@usableFromInline
internal final class AnimationBoxBase: @unchecked Sendable {
  let name: String
  let duration: Double
  init(name: String, duration: Double) {
    self.name = name
    self.duration = duration
  }
}

@frozen
public struct Animation: Equatable, Sendable, CustomStringConvertible {
  @usableFromInline internal var box: AnimationBoxBase
  public init<A: CustomAnimation>(_ base: A) { box = AnimationBoxBase(name: "\(A.self)", duration: 0.35) }
  init(name: String, duration: Double) { box = AnimationBoxBase(name: name, duration: duration) }
  internal var name: String { return box.name }
  internal var duration: Double { return box.duration }
  public static func == (a: Animation, b: Animation) -> Bool {
    return a.box === b.box || (a.name == b.name && a.duration == b.duration)
  }
  public var description: String { return name }
  public static let `default` = Animation(name: "default", duration: 0.35)
  public static var linear: Animation { return Animation(name: "linear", duration: 0.35) }
  public static func linear(duration: Double) -> Animation { return Animation(name: "linear", duration: duration) }
  public static var easeIn: Animation { return Animation(name: "easeIn", duration: 0.35) }
  public static func easeIn(duration: Double) -> Animation { return Animation(name: "easeIn", duration: duration) }
  public static var easeOut: Animation { return Animation(name: "easeOut", duration: 0.35) }
  public static func easeOut(duration: Double) -> Animation { return Animation(name: "easeOut", duration: duration) }
  public static var easeInOut: Animation { return Animation(name: "easeInOut", duration: 0.35) }
  public static func easeInOut(duration: Double) -> Animation { return Animation(name: "easeInOut", duration: duration) }
  public static func timingCurve(_ p1x: Double, _ p1y: Double, _ p2x: Double, _ p2y: Double, duration: Double = 0.35)
    -> Animation { return Animation(name: "timingCurve", duration: duration) }
  public static func timingCurve(_ curve: UnitCurve, duration: TimeInterval) -> Animation {
    return Animation(name: "timingCurve", duration: duration)
  }
  public static var spring: Animation { return Animation(name: "spring", duration: 0.5) }
  public static func spring(response: Double = 0.5, dampingFraction: Double = 0.825, blendDuration: TimeInterval = 0)
    -> Animation { return Animation(name: "spring", duration: response) }
  public static func spring(duration: TimeInterval = 0.5, bounce: Double = 0, blendDuration: Double = 0) -> Animation {
    return Animation(name: "spring", duration: duration)
  }
  public static func spring(_ spring: Spring, blendDuration: TimeInterval = 0) -> Animation {
    return Animation(name: "spring", duration: 0.5)
  }
  public static func interpolatingSpring(mass: Double = 1.0, stiffness: Double, damping: Double,
                                         initialVelocity: Double = 0.0) -> Animation {
    // Settling time of a damped spring, roughly.
    let zeta = damping / (2 * (stiffness * mass).squareRoot())
    let omega = (stiffness / mass).squareRoot()
    return Animation(name: "interpolatingSpring", duration: zeta > 0 && omega > 0 ? min(4 / (zeta * omega), 2) : 0.5)
  }
  public static func interpolatingSpring(duration: TimeInterval = 0.5, bounce: Double = 0.0,
                                         initialVelocity: Double = 0.0) -> Animation {
    return Animation(name: "interpolatingSpring", duration: duration)
  }
  public static var interpolatingSpring: Animation { return Animation(name: "interpolatingSpring", duration: 0.5) }
  public static var smooth: Animation { return Animation(name: "smooth", duration: 0.5) }
  public static func smooth(duration: TimeInterval = 0.5, extraBounce: Double = 0) -> Animation {
    return Animation(name: "smooth", duration: duration)
  }
  public static var snappy: Animation { return Animation(name: "snappy", duration: 0.5) }
  public static func snappy(duration: TimeInterval = 0.5, extraBounce: Double = 0) -> Animation {
    return Animation(name: "snappy", duration: duration)
  }
  public static var bouncy: Animation { return Animation(name: "bouncy", duration: 0.5) }
  public static func bouncy(duration: TimeInterval = 0.5, extraBounce: Double = 0) -> Animation {
    return Animation(name: "bouncy", duration: duration)
  }
  public static var interactiveSpring: Animation { return Animation(name: "interactiveSpring", duration: 0.15) }
  public static func interactiveSpring(response: Double = 0.15, dampingFraction: Double = 0.86,
                                       blendDuration: TimeInterval = 0.25) -> Animation {
    return Animation(name: "interactiveSpring", duration: response)
  }
  public func delay(_ delay: Double) -> Animation { return self }
  public func speed(_ speed: Double) -> Animation { return self }
  public func repeatCount(_ repeatCount: Int, autoreverses: Bool = true) -> Animation { return self }
  public func repeatForever(autoreverses: Bool = true) -> Animation { return self }
}

public protocol CustomAnimation: Hashable, Sendable {
  func animate<V: VectorArithmetic>(value: V, time: TimeInterval, context: inout AnimationContext<V>) -> V?
}
public struct AnimationContext<Value: VectorArithmetic> {}

public struct AnimationCompletionCriteria: Hashable, Sendable {
  let id: Int
  public static let logicallyComplete = AnimationCompletionCriteria(id: 0)
  public static let removed = AnimationCompletionCriteria(id: 1)
}

/// Runs `body` with `animation` in effect, then `completion`.
public func withAnimation<Result>(_ animation: Animation? = .default, _ body: () throws -> Result) rethrows -> Result {
  return try body()
}
public func withAnimation<Result>(_ animation: Animation? = .default, completionCriteria: AnimationCompletionCriteria = .logicallyComplete,
                                  _ body: () throws -> Result, completion: @escaping () -> Void) rethrows -> Result {
  let r = try body()
  DispatchQueue.main.async { completion() }
  return r
}
public func withTransaction<Result>(_ transaction: Transaction, _ body: () throws -> Result) rethrows -> Result {
  return try body()
}

// MARK: - transitions

@usableFromInline
internal final class AnyTransitionBox: @unchecked Sendable {
  let name: String
  init(name: String) { self.name = name }
}

@frozen
public struct AnyTransition: Sendable {
  @usableFromInline internal let box: AnyTransitionBox
  public init<T: Transition>(_ transition: T) { box = AnyTransitionBox(name: "\(T.self)") }
  init(name: String) { box = AnyTransitionBox(name: name) }
  internal var name: String { return box.name }
  public static let identity = AnyTransition(name: "identity")
  public static let opacity = AnyTransition(name: "opacity")
  public static let slide = AnyTransition(name: "slide")
  public static func move(edge: Edge) -> AnyTransition { return AnyTransition(name: "move") }
  public static func offset(_ offset: CGSize) -> AnyTransition { return AnyTransition(name: "offset") }
  public static func offset(x: CGFloat = 0, y: CGFloat = 0) -> AnyTransition { return AnyTransition(name: "offset") }
  public static var scale: AnyTransition { return AnyTransition(name: "scale") }
  public static func scale(scale: CGFloat, anchor: UnitPoint = .center) -> AnyTransition { return AnyTransition(name: "scale") }
  public static func push(from edge: Edge) -> AnyTransition { return AnyTransition(name: "push") }
  public static func asymmetric(insertion: AnyTransition, removal: AnyTransition) -> AnyTransition { return insertion }
  public static func modifier<E: ViewModifier>(active: E, identity: E) -> AnyTransition {
    return AnyTransition(name: "modifier(\(E.self))")
  }
  public func combined(with other: AnyTransition) -> AnyTransition { return self }
  public func animation(_ animation: Animation?) -> AnyTransition { return self }
}

public protocol Transition {}
extension Transition {
  public func combined<T: Transition>(with other: T) -> some Transition { return _CombinedTransition(first: self, second: other) }
}
extension Transition {
  public func animation(_ animation: Animation?) -> some Transition { return _AnimatedTransition(base: self, animation: animation) }
}
struct _AnimatedTransition<Base: Transition>: Transition {
  let base: Base
  let animation: Animation?
}
/// Moves the view away, towards an edge.
public struct MoveTransition: Transition {
  public var edge: Edge
  public init(edge: Edge) { self.edge = edge }
}
extension Transition where Self == MoveTransition {
  public static func move(edge: Edge) -> MoveTransition { return .init(edge: edge) }
}
public struct _CombinedTransition<A: Transition, B: Transition>: Transition {
  var first: A, second: B
}
public struct IdentityTransition: Transition { public init() {} }
public struct OpacityTransition: Transition { public init() {} }
public struct ScaleTransition: Transition {
  public var scale: Double
  public var anchor: UnitPoint
  public init(_ scale: Double, anchor: UnitPoint = .center) {
    self.scale = scale
    self.anchor = anchor
  }
}
public struct PushTransition: Transition {
  public var edge: Edge
  public init(edge: Edge) { self.edge = edge }
}
public struct BlurReplaceTransition: Transition {
  public struct Configuration: Equatable, Sendable {
    let id: Int
    public static let downUp = Configuration(id: 0)
    public static let upUp = Configuration(id: 1)
  }
  public var configuration: Configuration
  public init(configuration: Configuration) { self.configuration = configuration }
}
extension Transition where Self == IdentityTransition { public static var identity: IdentityTransition { return .init() } }
extension Transition where Self == OpacityTransition { public static var opacity: OpacityTransition { return .init() } }
extension Transition where Self == ScaleTransition {
  public static var scale: ScaleTransition { return .init(0) }
  public static func scale(_ scale: Double, anchor: UnitPoint = .center) -> ScaleTransition { return .init(scale, anchor: anchor) }
}
extension Transition where Self == PushTransition {
  public static func push(from edge: Edge) -> PushTransition { return .init(edge: edge) }
}
extension Transition where Self == BlurReplaceTransition {
  public static var blurReplace: BlurReplaceTransition { return .init(configuration: .downUp) }
  public static func blurReplace(_ config: BlurReplaceTransition.Configuration = .downUp) -> BlurReplaceTransition {
    return .init(configuration: config)
  }
}

public struct ContentTransition: Equatable, Sendable {
  let id: Int
  public static let identity = ContentTransition(id: 0)
  public static let opacity = ContentTransition(id: 1)
  public static let interpolate = ContentTransition(id: 2)
  public static func numericText(countsDown: Bool = false) -> ContentTransition { return ContentTransition(id: 3) }
  public static func numericText(value: Double) -> ContentTransition { return ContentTransition(id: 3) }
  public static let symbolEffect = ContentTransition(id: 4)
}
extension View {
  public func contentTransition(_ transition: ContentTransition) -> some View { return self }
}
