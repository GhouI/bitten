// Visual effects, shaders, keyframes and springs: declared for the programs
// that name them.

public protocol VisualEffect: Sendable {}
public struct EmptyVisualEffect: VisualEffect { public init() {} }
public struct Shader: Equatable, Sendable {
  public struct Argument: Equatable, Sendable {
    public static func float(_ x: Double) -> Argument { return Argument() }
    public static func color(_ c: Color) -> Argument { return Argument() }
    public static func _float(_ x: Float) -> Argument { return Argument() }
    public static func _float2(_ x: Float, _ y: Float) -> Argument { return Argument() }
    public static func _float3(_ x: Float, _ y: Float, _ z: Float) -> Argument { return Argument() }
    public static func _float4(_ x: Float, _ y: Float, _ z: Float, _ w: Float) -> Argument { return Argument() }
    public static var boundingRect: Argument { return Argument() }
  }
  let name: String
  public static func == (a: Shader, b: Shader) -> Bool { return a.name == b.name }
}
@dynamicCallable @dynamicMemberLookup
public struct ShaderFunction: Equatable, Sendable {
  public let name: String
  public func dynamicallyCall(withArguments args: [Shader.Argument]) -> Shader { return Shader(name: name) }
  public subscript(dynamicMember name: String) -> (Shader.Argument...) -> Shader { return { _ in Shader(name: name) } }
  public func callAsFunction(_ arguments: Shader.Argument...) -> Shader { return Shader(name: name) }
}
@dynamicMemberLookup
public struct ShaderLibrary: Equatable, Sendable {
  let id: Int
  public static let `default` = ShaderLibrary(id: 0)
  public static func bundle(_ bundle: Bundle) -> ShaderLibrary { return ShaderLibrary(id: 1) }
  public init(url: URL) { id = 2 }
  public init(data: Data) { id = 3 }
  init(id: Int) { self.id = id }
  public static subscript(dynamicMember name: String) -> ShaderFunction { return ShaderFunction(name: name) }
  public subscript(dynamicMember name: String) -> ShaderFunction { return ShaderFunction(name: name) }
}

public protocol Keyframes<Value> {
  associatedtype Value = Self.Body.Value
  associatedtype Body: Keyframes
  var body: Body { get }
}
extension Never: Keyframes {}
/// Keyframes are not played here: the animator shows its initial value.
public struct _KeyframesSequence<Value, A, B>: Keyframes {
  public typealias Body = Never
  public var body: Never { fatalError("no body") }
  var first: A, second: B
}
@resultBuilder
public struct KeyframesBuilder<Value> {
  public static func buildExpression<K: Keyframes>(_ k: K) -> K where Value == K.Value { return k }
  public static func buildPartialBlock<K: Keyframes>(first k: K) -> K where Value == K.Value { return k }
  public static func buildPartialBlock<A: Keyframes, B: Keyframes>(accumulated: A, next: B) -> some Keyframes<Value>
    where Value == A.Value, A.Value == B.Value {
    return _KeyframesSequence<Value, A, B>(first: accumulated, second: next)
  }
  public static func buildFinalResult<K: Keyframes>(_ k: K) -> K where Value == K.Value { return k }
  public static func buildBlock<K: Keyframes>(_ k: K) -> K { return k }
}
public protocol KeyframeTrackContent<Value> {
  associatedtype Value: Animatable = Self.Body.Value
  associatedtype Body: KeyframeTrackContent
  var body: Body { get }
}
public struct _KeyframeTrackSequence<Value: Animatable, A, B>: KeyframeTrackContent {
  public typealias Body = _KeyframeTrackSequence
  public var body: _KeyframeTrackSequence { return self }
  var first: A, second: B
}
@resultBuilder
public struct KeyframeTrackContentBuilder<Value: Animatable> {
  public static func buildExpression<K: KeyframeTrackContent>(_ k: K) -> K where Value == K.Value { return k }
  public static func buildPartialBlock<K: KeyframeTrackContent>(first k: K) -> K where Value == K.Value { return k }
  public static func buildPartialBlock<A: KeyframeTrackContent, B: KeyframeTrackContent>(accumulated: A, next: B)
    -> some KeyframeTrackContent<Value> where Value == A.Value, A.Value == B.Value {
    return _KeyframeTrackSequence<Value, A, B>(first: accumulated, second: next)
  }
  public static func buildFinalResult<K: KeyframeTrackContent>(_ k: K) -> K where Value == K.Value { return k }
}
public struct KeyframeTrack<Root, Value: Animatable, Content: KeyframeTrackContent>: Keyframes where Value == Content.Value {
  public typealias Body = KeyframeTrack
  public var body: KeyframeTrack { return self }
  let content: Content
  public init(_ keyPath: WritableKeyPath<Root, Value>, @KeyframeTrackContentBuilder<Value> content: () -> Content) {
    self.content = content()
  }
}
extension KeyframeTrack where Root == Value {
  public init(@KeyframeTrackContentBuilder<Root> content: () -> Content) { self.content = content() }
}
public struct LinearKeyframe<Value: Animatable>: KeyframeTrackContent {
  public typealias Body = LinearKeyframe
  public var body: LinearKeyframe { return self }
  public init(_ to: Value, duration: TimeInterval, timingCurve: UnitCurve = .linear) {}
}
public struct SpringKeyframe<Value: Animatable>: KeyframeTrackContent {
  public typealias Body = SpringKeyframe
  public var body: SpringKeyframe { return self }
  public init(_ to: Value, duration: TimeInterval? = nil, spring: Spring = Spring(), startVelocity: Value? = nil) {}
}
public struct CubicKeyframe<Value: Animatable>: KeyframeTrackContent {
  public typealias Body = CubicKeyframe
  public var body: CubicKeyframe { return self }
  public init(_ to: Value, duration: TimeInterval, startVelocity: Value? = nil, endVelocity: Value? = nil) {}
}
public struct MoveKeyframe<Value: Animatable>: KeyframeTrackContent {
  public typealias Body = MoveKeyframe
  public var body: MoveKeyframe { return self }
  public init(_ to: Value) {}
}
public struct UnitCurve: Hashable, Sendable {
  let id: Int
  public static let linear = UnitCurve(id: 0)
  public static let easeIn = UnitCurve(id: 1)
  public static let easeOut = UnitCurve(id: 2)
  public static let easeInOut = UnitCurve(id: 3)
  public static func bezier(startControlPoint: UnitPoint, endControlPoint: UnitPoint) -> UnitCurve { return UnitCurve(id: 4) }
}
public struct Spring: Hashable, Sendable {
  public init(duration: TimeInterval = 0.5, bounce: Double = 0) {}
  public init(response: Double, dampingRatio: Double) {}
}
