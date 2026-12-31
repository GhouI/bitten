// View modifiers for behaviour (hit testing, appearing, tasks, value changes),
// background shapes, and the functions that apply modifiers.

import CoreGraphics

@frozen
public struct _AllowsHitTestingModifier: _NodeModifier {
  public var allowsHitTesting: Bool
  @inlinable public init(allowsHitTesting: Bool) { self.allowsHitTesting = allowsHitTesting }
  func makeNode(content: _ViewNode, environment: EnvironmentValues) -> _ViewNode {
    return allowsHitTesting ? content : _NoHitNode(environment: environment, children: [content])
  }
}
internal final class _NoHitNode: _ViewNode {
  override func hit(_ point: CGPoint) -> _ViewNode? { return nil }
  override func hitsContent(_ point: CGPoint) -> Bool { return false }
  override func scroll(at point: CGPoint, dx: CGFloat, dy: CGFloat) -> Bool { return false }
  override func collectHover(_ point: CGPoint, path: String, into: inout [(String, _HoverNode, CGPoint)]) {}
}
/// contentShape: the whole frame counts as content for gestures.
internal final class _ContentShapeNode: _ViewNode {
  override func hitsContent(_ point: CGPoint) -> Bool { return frame._contains(point) }
}

@frozen
public struct _ContentShapeModifier<ContentShape: Shape>: _NodeModifier {
  public var shape: ContentShape
  public var eoFill: Bool
  @inlinable public init(shape: ContentShape, eoFill: Bool = false) {
    self.shape = shape
    self.eoFill = eoFill
  }
  func makeNode(content: _ViewNode, environment: EnvironmentValues) -> _ViewNode {
    return _ContentShapeNode(environment: environment, children: [content])
  }
}

/// onAppear/onDisappear: appear runs once when the view joins its host;
/// disappear when it leaves it (the host's next rebuild no longer has it).
@frozen
public struct _AppearanceActionModifier: ViewModifier {
  public var appear: (() -> Void)?
  public var disappear: (() -> Void)?
  @inlinable public init(appear: (() -> Void)? = nil, disappear: (() -> Void)? = nil) {
    self.appear = appear
    self.disappear = disappear
  }
  public static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                               body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let m = modifier.value
    let context = inputs.base.context
    let key = inputs.base.path + "#appear"
    context.lifecycle(key, appear: m.appear, disappear: m.disappear)
    return body(_Graph(), inputs)
  }
  public func body(content: Content) -> Never { fatalError("no body") }
  public typealias Body = Never
}

/// `.task`: started when the view appears, cancelled when it goes.
@frozen
public struct _TaskModifier: ViewModifier {
  @usableFromInline internal var action: @Sendable () async -> Void
  @usableFromInline internal var priority: TaskPriority
  @inlinable internal init(priority: TaskPriority, action: @escaping @Sendable () async -> Void) {
    self.action = action
    self.priority = priority
  }
  public static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                               body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let m = modifier.value
    let box = inputs.base.context.store(inputs.base.path + "#task") { _TaskBox() }
    let key = inputs.base.path + "#task-life"
    inputs.base.context.lifecycle(key, appear: {
      box.task = Task(priority: m.priority) { await m.action() }
    }, disappear: { box.reset() })
    return body(_Graph(), inputs)
  }
  public func body(content: Content) -> Never { fatalError("no body") }
  public typealias Body = Never
}
/// A view's task: cancelled and forgotten when the view goes, so one that
/// comes back runs its task again.
final class _TaskBox: _PrunableState {
  var task: Task<Void, Never>?
  var value: Any?
  func reset() {
    task?.cancel()
    task = nil
    value = nil
  }
  deinit { task?.cancel() }
}

@frozen
public struct _TaskValueModifier<Value: Equatable>: ViewModifier {
  @usableFromInline internal var action: @Sendable () async -> Void
  @usableFromInline internal var priority: TaskPriority
  @usableFromInline internal var value: Value
  public init(value: Value, priority: TaskPriority, action: @escaping @Sendable () async -> Void) {
    self.action = action
    self.priority = priority
    self.value = value
  }
  public static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                               body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let m = modifier.value
    let box = inputs.base.context.store(inputs.base.path + "#taskv") { _TaskBox() }
    if (box.value as? Value) != m.value || box.task == nil {
      box.task?.cancel()
      box.value = m.value
      box.task = Task(priority: m.priority) { await m.action() }
    }
    inputs.base.context.lifecycle(inputs.base.path + "#taskv-life", appear: nil, disappear: { box.reset() })
    return body(_Graph(), inputs)
  }
  public func body(content: Content) -> Never { fatalError("no body") }
  public typealias Body = Never
}

/// The task a modifier starts.
private func _startTask(_ name: String, on executor: (any TaskExecutor)?, priority: TaskPriority,
                        _ action: @escaping @isolated(any) () async -> Void) -> Task<Void, Never> {
  nonisolated(unsafe) let action = action
  return Task(name: name, executorPreference: executor, priority: priority, operation: action)
}

/// `task(name:executorPreference:priority:_:)`.
public struct _TaskModifier2: ViewModifier {
  let name: String
  let executorPreference: (any TaskExecutor)?
  let priority: TaskPriority
  let action: @isolated(any) () async -> Void
  public init(name: String, executorPreference: (any TaskExecutor)?, priority: TaskPriority,
              action: __owned @escaping @isolated(any) () async -> Void) {
    self.name = name
    self.executorPreference = executorPreference
    self.priority = priority
    self.action = action
  }
  public static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                               body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let m = modifier.value
    let box = inputs.base.context.store(inputs.base.path + "#task") { _TaskBox() }
    inputs.base.context.lifecycle(inputs.base.path + "#task-life", appear: {
      box.task = _startTask(m.name, on: m.executorPreference, priority: m.priority, m.action)
    }, disappear: { box.reset() })
    return body(_Graph(), inputs)
  }
  public func body(content: Content) -> Never { fatalError("no body") }
  public typealias Body = Never
}

/// `task(id:name:executorPreference:priority:_:)`: started again when `id` changes.
public struct _TaskValueModifier2<ID: Equatable>: ViewModifier {
  let id: ID
  let name: String
  let executorPreference: (any TaskExecutor)?
  let priority: TaskPriority
  let action: @isolated(any) () async -> Void
  public init(id: ID, name: String, executorPreference: (any TaskExecutor)?, priority: TaskPriority,
              action: __owned @escaping @isolated(any) () async -> Void) {
    self.id = id
    self.name = name
    self.executorPreference = executorPreference
    self.priority = priority
    self.action = action
  }
  public static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                               body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let m = modifier.value
    let box = inputs.base.context.store(inputs.base.path + "#taskv") { _TaskBox() }
    if (box.value as? ID) != m.id || box.task == nil {
      box.task?.cancel()
      box.value = m.id
      box.task = _startTask(m.name, on: m.executorPreference, priority: m.priority, m.action)
    }
    inputs.base.context.lifecycle(inputs.base.path + "#taskv-life", appear: nil, disappear: { box.reset() })
    return body(_Graph(), inputs)
  }
  public func body(content: Content) -> Never { fatalError("no body") }
  public typealias Body = Never
}

/// The old `onChange(of:perform:)`.
@frozen
public struct _ValueActionModifier<Value: Equatable>: ViewModifier {
  public var value: Value
  public var action: (Value) -> Void
  @inlinable public init(value: Value, action: @escaping (Value) -> Void) {
    self.value = value
    self.action = action
  }
  public static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                               body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let m = modifier.value
    _valueChanged(m.value, key: inputs.base.path + "#change", inputs: inputs, initial: false) { _, new in m.action(new) }
    return body(_Graph(), inputs)
  }
  public func body(content: Content) -> Never { fatalError("no body") }
  public typealias Body = Never
}

/// Calls `action(old, new)` after this update when `value` differs from
/// the last one seen at `key` (or the first time, when `initial`).
internal func _valueChanged<V: Equatable>(_ value: V, key: String, inputs: _ViewInputs, initial: Bool,
                                          _ action: @escaping (V, V) -> Void) {
  let box = inputs.base.context.store(key) { _Box<V?>(nil) }
  let old = box.value
  box.value = value
  if let o = old {
    if o != value { _GraphHost.afterPlacement { action(o, value) } }
  } else if initial {
    _GraphHost.afterPlacement { action(value, value) }
  }
}

@frozen
public struct _AnimationModifier<Value: Equatable>: ViewModifier {
  public var animation: Animation?
  public var value: Value
  @inlinable public init(animation: Animation?, value: Value) {
    self.animation = animation
    self.value = value
  }
  public static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                               body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    return body(_Graph(), inputs)
  }
  public func body(content: Content) -> Never { fatalError("no body") }
  public typealias Body = Never
}

@frozen
public struct _TransactionModifier: ViewModifier {
  public var transform: (inout Transaction) -> Void
  @inlinable public init(transform: @escaping (inout Transaction) -> Void) { self.transform = transform }
  public static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                               body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    return body(_Graph(), inputs)
  }
  public func body(content: Content) -> Never { fatalError("no body") }
  public typealias Body = Never
}

@frozen
public struct _BackgroundShapeModifier<Style: ShapeStyle, Bg: Shape>: _NodeModifier {
  public var style: Style
  public var shape: Bg
  public var fillStyle: FillStyle
  @inlinable public init(style: Style, shape: Bg, fillStyle: FillStyle) {
    self.style = style
    self.shape = shape
    self.fillStyle = fillStyle
  }
  func makeNode(content: _ViewNode, environment: EnvironmentValues) -> _ViewNode {
    let fill = _ShapeNode(shape: shape, paint: style._paint(in: environment), eoFill: fillStyle.isEOFilled, stroke: nil,
                          environment: environment)
    return _LayeredNode(primary: content, layer: fill, alignment: .center, behind: true, environment: environment)
  }
}

public protocol InsettableShape: Shape {
  associatedtype InsetShape: InsettableShape
  func inset(by amount: CGFloat) -> InsetShape
}
extension Rectangle: InsettableShape {
  @inlinable public func inset(by amount: CGFloat) -> some InsettableShape { return _Inset(amount: amount) }
  @frozen
  public struct _Inset: InsettableShape {
    public var amount: CGFloat
    @inlinable public init(amount: CGFloat) { self.amount = amount }
    public func path(in rect: CGRect) -> Path { return Path(rect._insetBy(amount)) }
    @inlinable public func inset(by amount: CGFloat) -> Rectangle._Inset { return _Inset(amount: self.amount + amount) }
    public var animatableData: CGFloat {
      get { return amount }
      set { amount = newValue }
    }
    public typealias AnimatableData = CGFloat
    public typealias Body = _ShapeView<Rectangle._Inset, ForegroundStyle>
    public typealias InsetShape = Rectangle._Inset
  }
}
extension RoundedRectangle: InsettableShape {
  public func inset(by amount: CGFloat) -> RoundedRectangle._Inset { return _Inset(base: self, amount: amount) }
}
extension RoundedRectangle._Inset: InsettableShape {
  public func inset(by a: CGFloat) -> RoundedRectangle._Inset { return RoundedRectangle._Inset(base: base, amount: amount + a) }
}
extension Circle: InsettableShape {
  public func inset(by amount: CGFloat) -> Circle._Inset { return _Inset(amount: amount) }
}
extension Circle._Inset: InsettableShape {
  public func inset(by a: CGFloat) -> Circle._Inset { return Circle._Inset(amount: amount + a) }
}
extension Capsule: InsettableShape {
  @inlinable public func inset(by amount: CGFloat) -> some InsettableShape { return _Inset(amount: amount) }
  @frozen
  public struct _Inset: InsettableShape {
    public var amount: CGFloat
    @inlinable public init(amount: CGFloat) { self.amount = amount }
    public func path(in rect: CGRect) -> Path { return Capsule().path(in: rect._insetBy(amount)) }
    @inlinable public func inset(by amount: CGFloat) -> Capsule._Inset { return _Inset(amount: self.amount + amount) }
    public var animatableData: CGFloat {
      get { return amount }
      set { amount = newValue }
    }
    public typealias AnimatableData = CGFloat
    public typealias Body = _ShapeView<Capsule._Inset, ForegroundStyle>
    public typealias InsetShape = Capsule._Inset
  }
}
extension InsettableShape {
  /// The shape's outline, wholly inside it.
  @inlinable public func strokeBorder<S: ShapeStyle>(_ content: S, style: StrokeStyle, antialiased: Bool = true) -> some View {
    return inset(by: style.lineWidth * 0.5).stroke(style: style).fill(content, style: FillStyle(antialiased: antialiased))
  }
  @inlinable public func strokeBorder(style: StrokeStyle, antialiased: Bool = true) -> some View {
    return inset(by: style.lineWidth * 0.5).stroke(style: style).fill(style: FillStyle(antialiased: antialiased))
  }
  @inlinable public func strokeBorder<S: ShapeStyle>(_ content: S, lineWidth: CGFloat = 1, antialiased: Bool = true) -> some View {
    return strokeBorder(content, style: StrokeStyle(lineWidth: lineWidth), antialiased: antialiased)
  }
  @inlinable public func strokeBorder(lineWidth: CGFloat = 1, antialiased: Bool = true) -> some View {
    return strokeBorder(style: StrokeStyle(lineWidth: lineWidth), antialiased: antialiased)
  }
}
extension View {
  @inlinable public func border<S: ShapeStyle>(_ content: S, width: CGFloat = 1) -> some View {
    return overlay(Rectangle().strokeBorder(content, lineWidth: width))
  }
}

@frozen
public struct _InsettableBackgroundShapeModifier<Style: ShapeStyle, Bg: InsettableShape>: _NodeModifier {
  public var style: Style
  public var shape: Bg
  public var fillStyle: FillStyle
  @inlinable public init(style: Style, shape: Bg, fillStyle: FillStyle) {
    self.style = style
    self.shape = shape
    self.fillStyle = fillStyle
  }
  func makeNode(content: _ViewNode, environment: EnvironmentValues) -> _ViewNode {
    let fill = _ShapeNode(shape: shape, paint: style._paint(in: environment), eoFill: fillStyle.isEOFilled, stroke: nil,
                          environment: environment)
    return _LayeredNode(primary: content, layer: fill, alignment: .center, behind: true, environment: environment)
  }
}

@frozen
public struct _StrokedShape<S: Shape>: Shape {
  public var shape: S
  public var style: StrokeStyle
  @inlinable public init(shape: S, style: StrokeStyle) {
    self.shape = shape
    self.style = style
  }
  public func path(in rect: CGRect) -> Path { return shape.path(in: rect).strokedPath(style) }
  public typealias AnimatableData = EmptyAnimatableData
  public typealias Body = _ShapeView<_StrokedShape, ForegroundStyle>
}

@frozen
public struct _TrimmedShape<S: Shape>: Shape {
  public var shape: S
  public var startFraction: CGFloat
  public var endFraction: CGFloat
  @inlinable public init(shape: S, startFraction: CGFloat = 0, endFraction: CGFloat = 1) {
    self.shape = shape
    self.startFraction = startFraction
    self.endFraction = endFraction
  }
  public func path(in rect: CGRect) -> Path { return shape.path(in: rect).trimmedPath(from: startFraction, to: endFraction) }
  public typealias AnimatableData = EmptyAnimatableData
  public typealias Body = _ShapeView<_TrimmedShape, ForegroundStyle>
}

extension Shape {
  @inlinable public func trim(from startFraction: CGFloat = 0, to endFraction: CGFloat = 1) -> some Shape {
    return _TrimmedShape(shape: self, startFraction: startFraction, endFraction: endFraction)
  }
}

// MARK: - the modifier functions

extension View {
  public func offset(_ offset: CGSize) -> some View { return modifier(_OffsetEffect(offset: offset)) }
  public func offset(x: CGFloat = 0, y: CGFloat = 0) -> some View {
    return modifier(_OffsetEffect(offset: CGSize(width: x, height: y)))
  }
  public func opacity(_ opacity: Double) -> some View { return modifier(_OpacityEffect(opacity: opacity)) }
  public func scaleEffect(_ scale: CGSize, anchor: UnitPoint = .center) -> some View {
    return modifier(_ScaleEffect(scale: scale, anchor: anchor))
  }
  public func scaleEffect(_ s: CGFloat, anchor: UnitPoint = .center) -> some View {
    return scaleEffect(CGSize(width: s, height: s), anchor: anchor)
  }
  public func scaleEffect(x: CGFloat = 1, y: CGFloat = 1, anchor: UnitPoint = .center) -> some View {
    return scaleEffect(CGSize(width: x, height: y), anchor: anchor)
  }
  public func rotationEffect(_ angle: Angle, anchor: UnitPoint = .center) -> some View {
    return modifier(_RotationEffect(angle: angle, anchor: anchor))
  }
  public func shadow(color: Color = Color(.sRGBLinear, white: 0, opacity: 0.33), radius: CGFloat, x: CGFloat = 0,
                     y: CGFloat = 0) -> some View {
    return modifier(_ShadowEffect(color: color, radius: radius, offset: CGSize(width: x, height: y)))
  }
  public func blur(radius: CGFloat, opaque: Bool = false) -> some View {
    return modifier(_BlurEffect(radius: radius, opaque: opaque))
  }
  public func clipShape<S: Shape>(_ shape: S, style: FillStyle = FillStyle()) -> some View {
    return modifier(_ClipEffect(shape: shape, style: style))
  }
  public func clipped(antialiased: Bool = false) -> some View {
    return modifier(_ClipEffect(shape: Rectangle(), style: FillStyle(antialiased: antialiased)))
  }
  public func cornerRadius(_ radius: CGFloat, antialiased: Bool = true) -> some View {
    return clipShape(RoundedRectangle(cornerRadius: radius), style: FillStyle(antialiased: antialiased))
  }
  @inlinable public func brightness(_ amount: Double) -> some View { return modifier(_BrightnessEffect(amount: amount)) }
  public func blendMode(_ blendMode: BlendMode) -> some View { return modifier(_BlendModeEffect(blendMode: blendMode)) }
  public func compositingGroup() -> some View { return modifier(_CompositingGroupEffect()) }
  public func geometryGroup() -> some View { return modifier(_GeometryGroupEffect()) }
  public func drawingGroup(opaque: Bool = false, colorMode: ColorRenderingMode = .nonLinear) -> some View {
    return modifier(_CompositingGroupEffect())
  }
  public func hidden() -> some View { return modifier(_HiddenModifier()) }
  public func fixedSize(horizontal: Bool, vertical: Bool) -> some View {
    return modifier(_FixedSizeLayout(horizontal: horizontal, vertical: vertical))
  }
  public func fixedSize() -> some View { return modifier(_FixedSizeLayout()) }
  public func aspectRatio(_ aspectRatio: CGFloat? = nil, contentMode: ContentMode) -> some View {
    return modifier(_AspectRatioLayout(aspectRatio: aspectRatio, contentMode: contentMode))
  }
  public func aspectRatio(_ aspectRatio: CGSize, contentMode: ContentMode) -> some View {
    return self.aspectRatio(aspectRatio.height > 0 ? aspectRatio.width / aspectRatio.height : nil, contentMode: contentMode)
  }
  public func scaledToFit() -> some View { return aspectRatio(contentMode: .fit) }
  public func scaledToFill() -> some View { return aspectRatio(contentMode: .fill) }
  public func position(_ position: CGPoint) -> some View { return modifier(_PositionLayout(position: position)) }
  public func position(x: CGFloat = 0, y: CGFloat = 0) -> some View { return position(CGPoint(x: x, y: y)) }
  public func allowsHitTesting(_ enabled: Bool) -> some View {
    return modifier(_AllowsHitTestingModifier(allowsHitTesting: enabled))
  }
  public func contentShape<S: Shape>(_ shape: S, eoFill: Bool = false) -> some View {
    return modifier(_ContentShapeModifier(shape: shape, eoFill: eoFill))
  }
  public func onAppear(perform action: (() -> Void)? = nil) -> some View {
    return modifier(_AppearanceActionModifier(appear: action))
  }
  public func onDisappear(perform action: (() -> Void)? = nil) -> some View {
    return modifier(_AppearanceActionModifier(disappear: action))
  }
  public func task(priority: TaskPriority = .userInitiated, _ action: @escaping @Sendable () async -> Void) -> some View {
    return modifier(_TaskModifier(priority: priority, action: action))
  }
  public func task<T: Equatable>(id value: T, priority: TaskPriority = .userInitiated,
                                 _ action: @escaping @Sendable () async -> Void) -> some View {
    return modifier(_TaskValueModifier(value: value, priority: priority, action: action))
  }
  public func onChange<V: Equatable>(of value: V, perform action: @escaping (V) -> Void) -> some View {
    return modifier(_ValueActionModifier(value: value, action: action))
  }
  public func onChange<V: Equatable>(of value: V, initial: Bool = false, _ action: @escaping (V, V) -> Void) -> some View {
    return modifier(_ValueActionModifier2(value: value, initial: initial, action: action))
  }
  public func onChange<V: Equatable>(of value: V, initial: Bool = false, _ action: @escaping () -> Void) -> some View {
    return modifier(_ValueActionModifier2(value: value, initial: initial, action: { _, _ in action() }))
  }
  public func animation<V: Equatable>(_ animation: Animation?, value: V) -> some View {
    return modifier(_AnimationModifier(animation: animation, value: value))
  }
  public func animation(_ animation: Animation?) -> some View {
    return modifier(_AnimationModifier(animation: animation, value: 0))
  }
  public func animation<V: View>(_ animation: Animation?, @ViewBuilder body: (PlaceholderContentView<Self>) -> V) -> some View {
    return body(PlaceholderContentView(content: self))
  }
  public func transaction(_ transform: @escaping (inout Transaction) -> Void) -> some View {
    return modifier(_TransactionModifier(transform: transform))
  }
  public func transaction<V: View>(_ transform: @escaping (inout Transaction) -> Void,
                                   @ViewBuilder body: (PlaceholderContentView<Self>) -> V) -> some View {
    return body(PlaceholderContentView(content: self))
  }
}

struct _ValueActionModifier2<Value: Equatable>: ViewModifier {
  var value: Value
  var initial: Bool
  var action: (Value, Value) -> Void
  static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                        body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let m = modifier.value
    _valueChanged(m.value, key: inputs.base.path + "#change2", inputs: inputs, initial: m.initial, m.action)
    return body(_Graph(), inputs)
  }
  func body(content: Content) -> Never { fatalError("no body") }
  typealias Body = Never
}

/// The content an `animation(_:body:)` or `transaction(_:body:)` closure
/// is given.
public struct PlaceholderContentView<Value: View>: View {
  let content: Value
  public typealias Body = Never
  public var body: Never { fatalError("no body") }
  public static func _makeView(view: _GraphValue<PlaceholderContentView>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    return Value._makeView(view: _GraphValue({ v.content }), inputs: inputs)
  }
}
