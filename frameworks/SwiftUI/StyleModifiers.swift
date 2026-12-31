// What views read from the environment (fonts, foreground and background
// styles, tint) and the modifiers that set it.

import CoreGraphics

struct _ColorSchemeKey: EnvironmentKey { static let defaultValue = ColorScheme.light }
struct _FontKey: EnvironmentKey { static let defaultValue: Font? = nil }
struct _ForegroundStyleKey: EnvironmentKey { static let defaultValue: AnyShapeStyle? = nil }
struct _BackgroundStyleKey: EnvironmentKey { static let defaultValue: AnyShapeStyle? = nil }
struct _TintKey: EnvironmentKey { static let defaultValue: AnyShapeStyle? = nil }
struct _ImageScaleKey: EnvironmentKey { static let defaultValue = Image.Scale.medium }
struct _TruncationModeKey: EnvironmentKey { static let defaultValue = Text.TruncationMode.tail }
struct _IsEnabledKey: EnvironmentKey { static let defaultValue = true }
struct _LineLimitKey: EnvironmentKey { static let defaultValue: Int? = nil }
struct _MultilineAlignmentKey: EnvironmentKey { static let defaultValue = TextAlignment.leading }

extension EnvironmentValues {
  public var colorScheme: ColorScheme {
    get { return self[_ColorSchemeKey.self] }
    set { self[_ColorSchemeKey.self] = newValue }
  }
  public var font: Font? {
    get { return self[_FontKey.self] }
    set { self[_FontKey.self] = newValue }
  }
  internal var _foregroundStyle: AnyShapeStyle? {
    get { return self[_ForegroundStyleKey.self] }
    set { self[_ForegroundStyleKey.self] = newValue }
  }
  /// The foreground style, when it is a colour.
  public var foregroundColor: Color? {
    get { return _foregroundStyle?.storage.color }
    set { _foregroundStyle = newValue.map { AnyShapeStyle($0) } }
  }
  internal var _backgroundStyle: AnyShapeStyle? {
    get { return self[_BackgroundStyleKey.self] }
    set { self[_BackgroundStyleKey.self] = newValue }
  }
  public var backgroundStyle: AnyShapeStyle? {
    get { return _backgroundStyle }
    set { _backgroundStyle = newValue }
  }
  public var tint: AnyShapeStyle? {
    get { return self[_TintKey.self] }
    set { self[_TintKey.self] = newValue }
  }
  public var tintColor: Color? {
    get { return tint?.storage.color }
    set { tint = newValue.map { AnyShapeStyle($0) } }
  }
  public var imageScale: Image.Scale {
    get { return self[_ImageScaleKey.self] }
    set { self[_ImageScaleKey.self] = newValue }
  }
  public var truncationMode: Text.TruncationMode {
    get { return self[_TruncationModeKey.self] }
    set { self[_TruncationModeKey.self] = newValue }
  }
  public var isEnabled: Bool {
    get { return self[_IsEnabledKey.self] }
    set { self[_IsEnabledKey.self] = newValue }
  }
  public var lineLimit: Int? {
    get { return self[_LineLimitKey.self] }
    set { self[_LineLimitKey.self] = newValue }
  }
  public var multilineTextAlignment: TextAlignment {
    get { return self[_MultilineAlignmentKey.self] }
    set { self[_MultilineAlignmentKey.self] = newValue }
  }
}

@frozen
public enum TextAlignment: Hashable, CaseIterable, Sendable {
  case leading, center, trailing
}

// MARK: - environment-writing modifiers

/// Modifiers that change the environment of their content.
internal protocol _EnvironmentModifier: ViewModifier where Body == Never {
  func _modify(_ environment: inout EnvironmentValues)
}
extension _EnvironmentModifier {
  /// The content's environment: the one made last time at this place when
  /// it holds the same values (the views under it then find it unchanged).
  static func _environment(_ m: Self, _ inputs: _ViewInputs) -> EnvironmentValues {
    var env = inputs.environment
    m._modify(&env)
    return inputs.base.context.intern(env, at: inputs.base.pathID)
  }
  public static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                               body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    var i = inputs
    i.environment = _environment(modifier.value, inputs)
    return body(_Graph(), i)
  }
  public static func _makeViewList(modifier: _GraphValue<Self>, inputs: _ViewListInputs,
                                   body: @escaping (_Graph, _ViewListInputs) -> _ViewListOutputs) -> _ViewListOutputs {
    var i = inputs
    i.base.environment = _environment(modifier.value, inputs.base)
    return body(_Graph(), i)
  }
  public func body(content: Content) -> Never { fatalError("no body") }
}

@frozen
public struct _EnvironmentKeyWritingModifier<Value>: _EnvironmentModifier {
  public var keyPath: WritableKeyPath<EnvironmentValues, Value>
  public var value: Value
  @inlinable public init(keyPath: WritableKeyPath<EnvironmentValues, Value>, value: Value) {
    self.keyPath = keyPath
    self.value = value
  }
  func _modify(_ environment: inout EnvironmentValues) { environment[keyPath: keyPath] = value }
}

@frozen
public struct _EnvironmentKeyTransformModifier<Value>: _EnvironmentModifier {
  public var keyPath: WritableKeyPath<EnvironmentValues, Value>
  public var transform: (inout Value) -> ()
  @inlinable public init(keyPath: WritableKeyPath<EnvironmentValues, Value>, transform: @escaping (inout Value) -> ()) {
    self.keyPath = keyPath
    self.transform = transform
  }
  func _modify(_ environment: inout EnvironmentValues) { transform(&environment[keyPath: keyPath]) }
}

@frozen
public struct _ForegroundStyleModifier<Style: ShapeStyle>: _EnvironmentModifier {
  public var style: Style
  @inlinable public init(style: Style) { self.style = style }
  func _modify(_ environment: inout EnvironmentValues) { environment._foregroundStyle = AnyShapeStyle(style) }
}
@frozen
public struct _ForegroundStyleModifier2<S1: ShapeStyle, S2: ShapeStyle>: _EnvironmentModifier {
  public var primary: S1
  public var secondary: S2
  @inlinable public init(primary: S1, secondary: S2) {
    self.primary = primary
    self.secondary = secondary
  }
  func _modify(_ environment: inout EnvironmentValues) { environment._foregroundStyle = AnyShapeStyle(primary) }
}
@frozen
public struct _ForegroundStyleModifier3<S1: ShapeStyle, S2: ShapeStyle, S3: ShapeStyle>: _EnvironmentModifier {
  public var primary: S1
  public var secondary: S2
  public var tertiary: S3
  @inlinable public init(primary: S1, secondary: S2, tertiary: S3) {
    self.primary = primary
    self.secondary = secondary
    self.tertiary = tertiary
  }
  func _modify(_ environment: inout EnvironmentValues) { environment._foregroundStyle = AnyShapeStyle(primary) }
}

@frozen
public struct _BackgroundStyleModifier<Style: ShapeStyle>: _NodeModifier {
  public var style: Style
  public var ignoresSafeAreaEdges: Edge.Set
  @inlinable public init(style: Style, ignoresSafeAreaEdges: Edge.Set) {
    self.style = style
    self.ignoresSafeAreaEdges = ignoresSafeAreaEdges
  }
  func makeNode(content: _ViewNode, environment: EnvironmentValues) -> _ViewNode {
    let fill = _ShapeNode(shape: Rectangle(), paint: style._paint(in: environment), eoFill: false, stroke: nil,
                          environment: environment)
    return _LayeredNode(primary: content, layer: fill, alignment: .center, behind: true, environment: environment)
  }
}

/// `overlay(_:ignoresSafeAreaEdges:)`.
@frozen
public struct _OverlayStyleModifier<Style: ShapeStyle>: _NodeModifier {
  public var style: Style
  public var ignoresSafeAreaEdges: Edge.Set
  @inlinable public init(style: Style, ignoresSafeAreaEdges: Edge.Set) {
    self.style = style
    self.ignoresSafeAreaEdges = ignoresSafeAreaEdges
  }
  func makeNode(content: _ViewNode, environment: EnvironmentValues) -> _ViewNode {
    let fill = _ShapeNode(shape: Rectangle(), paint: style._paint(in: environment), eoFill: false, stroke: nil,
                          environment: environment)
    return _LayeredNode(primary: content, layer: fill, alignment: .center, behind: false, environment: environment)
  }
}

@frozen
public struct _EnvironmentBackgroundStyleModifier<Style: ShapeStyle>: _EnvironmentModifier {
  public var style: Style
  @inlinable public init(style: Style) { self.style = style }
  func _modify(_ environment: inout EnvironmentValues) { environment._backgroundStyle = AnyShapeStyle(style) }
}

@frozen
public struct _BackgroundModifier<Background: View>: ViewModifier {
  public var background: Background
  public var alignment: Alignment
  @inlinable public init(background: Background, alignment: Alignment = .center) {
    self.background = background
    self.alignment = alignment
  }
  public static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                               body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let m = modifier.value
    let content = body(_Graph(), inputs).node
    let layer = _layerNode(m.background, inputs: inputs.named("bg"), alignment: m.alignment)
    return _ViewOutputs(_LayeredNode(primary: content, layer: layer, alignment: m.alignment, behind: true,
                                     environment: inputs.environment))
  }
  public func body(content: Content) -> Never { fatalError("no body") }
  public typealias Body = Never
}

@frozen
public struct _OverlayModifier<Overlay: View>: ViewModifier {
  public var overlay: Overlay
  public var alignment: Alignment
  @inlinable public init(overlay: Overlay, alignment: Alignment = .center) {
    self.overlay = overlay
    self.alignment = alignment
  }
  public static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                               body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let m = modifier.value
    let content = body(_Graph(), inputs).node
    let layer = _layerNode(m.overlay, inputs: inputs.named("ov"), alignment: m.alignment)
    return _ViewOutputs(_LayeredNode(primary: content, layer: layer, alignment: m.alignment, behind: false,
                                     environment: inputs.environment))
  }
  public func body(content: Content) -> Never { fatalError("no body") }
  public typealias Body = Never
}

/// A background's or overlay's content: several views are layered as in a
/// ZStack with the modifier's alignment (as SwiftUI does), not stacked.
internal func _layerNode<V: View>(_ view: V, inputs: _ViewInputs, alignment: Alignment) -> _ViewNode {
  let nodes = _makeNodes(view, inputs: inputs)
  if nodes.count == 1 { return nodes[0] }
  if nodes.isEmpty { return _EmptyNode(environment: inputs.environment) }
  return _ZStackNode(alignment: alignment, environment: inputs.environment, children: nodes)
}

/// Content with a background or overlay laid out in the content's frame.
internal final class _LayeredNode: _ViewNode {
  let alignment: Alignment
  let behind: Bool
  init(primary: _ViewNode, layer: _ViewNode, alignment: Alignment, behind: Bool, environment: EnvironmentValues) {
    self.alignment = alignment
    self.behind = behind
    super.init(environment: environment, children: [primary, layer])
  }
  override func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize { return children[0].measure(proposal) }
  override func place(in rect: CGRect) {
    frame = rect
    children[0].place(in: rect)
    let s = children[1].measure(ProposedViewSize(rect.size))
    let at = alignment.origin(of: children[1], s, in: rect)
    // The layer lines up with the content's own guides.
    let dx = children[0].guide(alignment.horizontal.key, in: rect.size) - alignment.horizontal.offset(in: rect.size)
    let dy = children[0].guide(alignment.vertical.key, in: rect.size) - alignment.vertical.offset(in: rect.size)
    children[1].place(in: CGRect(origin: CGPoint(x: at.x + dx, y: at.y + dy), size: s))
  }
  override func explicitGuide(_ key: AlignmentKey, in size: CGSize) -> CGFloat? { return children[0].explicitGuide(key, in: size) }
  override func draw(_ context: CGContext) {
    if behind {
      children[1].draw(context)
      children[0].draw(context)
    } else {
      children[0].draw(context)
      children[1].draw(context)
    }
  }
  override func collectPlatformViews(_ into: inout [NSView]) {
    if behind {
      children[1].collectPlatformViews(&into)
      children[0].collectPlatformViews(&into)
    } else {
      children[0].collectPlatformViews(&into)
      children[1].collectPlatformViews(&into)
    }
  }
  override func hit(_ point: CGPoint) -> _ViewNode? {
    guard frame._contains(point) else { return nil }
    if behind { return children[0].hit(point) ?? children[1].hit(point) }
    return children[1].hit(point) ?? children[0].hit(point)
  }
  override var pressOrder: [_ViewNode] { return behind ? children : children.reversed() }
}

extension View {
  @inlinable public func environment<V>(_ keyPath: WritableKeyPath<EnvironmentValues, V>, _ value: V) -> some View {
    return modifier(_EnvironmentKeyWritingModifier(keyPath: keyPath, value: value))
  }
  @inlinable public func transformEnvironment<V>(_ keyPath: WritableKeyPath<EnvironmentValues, V>,
                                                 transform: @escaping (inout V) -> Void) -> some View {
    return modifier(_EnvironmentKeyTransformModifier(keyPath: keyPath, transform: transform))
  }
  public func foregroundStyle<S: ShapeStyle>(_ style: S) -> some View {
    return modifier(_ForegroundStyleModifier(style: style))
  }
  public func foregroundStyle<S1: ShapeStyle, S2: ShapeStyle>(_ primary: S1, _ secondary: S2) -> some View {
    return modifier(_ForegroundStyleModifier2(primary: primary, secondary: secondary))
  }
  public func foregroundStyle<S1: ShapeStyle, S2: ShapeStyle, S3: ShapeStyle>(_ primary: S1, _ secondary: S2,
                                                                              _ tertiary: S3) -> some View {
    return modifier(_ForegroundStyleModifier3(primary: primary, secondary: secondary, tertiary: tertiary))
  }
  public func foregroundColor(_ color: Color?) -> some View {
    return modifier(_EnvironmentKeyWritingModifier(keyPath: \._foregroundStyle, value: color.map { AnyShapeStyle($0) }))
  }
  public func tint<S: ShapeStyle>(_ tint: S?) -> some View {
    return modifier(_EnvironmentKeyWritingModifier(keyPath: \.tint, value: tint.map { AnyShapeStyle($0) }))
  }
  public func tint(_ tint: Color?) -> some View {
    return modifier(_EnvironmentKeyWritingModifier(keyPath: \.tint, value: tint.map { AnyShapeStyle($0) }))
  }
  public func font(_ font: Font?) -> some View {
    return environment(\.font, font)
  }
  public func colorScheme(_ colorScheme: ColorScheme) -> some View {
    return environment(\.colorScheme, colorScheme)
  }
  public func preferredColorScheme(_ colorScheme: ColorScheme?) -> some View {
    return transformEnvironment(\.colorScheme) { c in if let s = colorScheme { c = s } }
      .preference(key: PreferredColorSchemeKey.self, value: colorScheme)
  }
  public func disabled(_ disabled: Bool) -> some View {
    return transformEnvironment(\.isEnabled) { e in if disabled { e = false } }
  }
  public func multilineTextAlignment(_ alignment: TextAlignment) -> some View {
    return environment(\.multilineTextAlignment, alignment)
  }
  public func truncationMode(_ mode: Text.TruncationMode) -> some View {
    return environment(\.truncationMode, mode)
  }
  public func imageScale(_ scale: Image.Scale) -> some View {
    return environment(\.imageScale, scale)
  }

  public func background<S: ShapeStyle>(_ style: S, ignoresSafeAreaEdges edges: Edge.Set = .all) -> some View {
    return modifier(_BackgroundStyleModifier(style: style, ignoresSafeAreaEdges: edges))
  }
  public func background(ignoresSafeAreaEdges edges: Edge.Set = .all) -> some View {
    return modifier(_BackgroundStyleModifier(style: BackgroundStyle(), ignoresSafeAreaEdges: edges))
  }
  public func background<V: View>(alignment: Alignment = .center, @ViewBuilder content: () -> V) -> some View {
    return modifier(_BackgroundModifier(background: content(), alignment: alignment))
  }
  public func background<S: ShapeStyle, T: Shape>(_ style: S, in shape: T, fillStyle: FillStyle = FillStyle()) -> some View {
    return modifier(_BackgroundModifier(background: shape.fill(style, style: fillStyle), alignment: .center))
  }
  public func background<T: Shape>(in shape: T, fillStyle: FillStyle = FillStyle()) -> some View {
    return modifier(_BackgroundModifier(background: shape.fill(BackgroundStyle(), style: fillStyle), alignment: .center))
  }
  @_disfavoredOverload
  public func background<S: ShapeStyle, T: InsettableShape>(_ style: S, in shape: T, fillStyle: FillStyle = FillStyle()) -> some View {
    return modifier(_BackgroundModifier(background: shape.fill(style, style: fillStyle), alignment: .center))
  }
  @_disfavoredOverload
  public func background<T: InsettableShape>(in shape: T, fillStyle: FillStyle = FillStyle()) -> some View {
    return modifier(_BackgroundModifier(background: shape.fill(BackgroundStyle(), style: fillStyle), alignment: .center))
  }
  public func backgroundStyle<S: ShapeStyle>(_ style: S) -> some View {
    return modifier(_EnvironmentBackgroundStyleModifier(style: style))
  }
  public func overlay<V: View>(alignment: Alignment = .center, @ViewBuilder content: () -> V) -> some View {
    return modifier(_OverlayModifier(overlay: content(), alignment: alignment))
  }
  public func overlay<S: ShapeStyle>(_ style: S, ignoresSafeAreaEdges edges: Edge.Set = .all) -> some View {
    return modifier(_OverlayStyleModifier(style: style, ignoresSafeAreaEdges: edges))
  }
  public func overlay<S: ShapeStyle, T: Shape>(_ style: S, in shape: T, fillStyle: FillStyle = FillStyle()) -> some View {
    return modifier(_OverlayModifier(overlay: shape.fill(style, style: fillStyle), alignment: .center))
  }
}
