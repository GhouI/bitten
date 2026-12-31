// Liquid Glass: the material behind controls and views, its shapes in
// groups, and the button styles made with it.

import CoreGraphics

/// How a glass background looks. (Nothing here bends the light behind it: it
/// is a translucent face with a bright rim.)
public struct Glass: Equatable, Sendable {
  enum Variant: Sendable { case regular, clear, identity }
  let variant: Variant
  var color: Color?
  var isInteractive = false
  public static var regular: Glass { return Glass(variant: .regular) }
  public static var clear: Glass { return Glass(variant: .clear) }
  /// No glass at all.
  public static var identity: Glass { return Glass(variant: .identity) }
  public func tint(_ color: Color?) -> Glass {
    var g = self
    g.color = color
    return g
  }
  /// Whether it answers the pointer.
  public func interactive(_ isEnabled: Bool = true) -> Glass {
    var g = self
    g.isInteractive = isEnabled
    return g
  }
}
/// The shape of glass that isn't given one: a capsule.
public struct DefaultGlassEffectShape: Shape {
  public init() {}
  public func path(in rect: CGRect) -> Path { return Capsule().path(in: rect) }
}
struct _GlassFace<S: Shape>: View {
  let glass: Glass
  let shape: S
  var body: some View {
    if glass.variant != .identity {
      ZStack {
        shape.fill(Color._windowBackground.opacity(glass.variant == .clear ? 0.35 : 0.8))
        if let c = glass.color { shape.fill(c.opacity(0.75)) }
        shape.stroke(Color.white.opacity(0.35), lineWidth: 1)
        shape.stroke(Color.primary.opacity(0.12), lineWidth: 0.5)
      }
    }
  }
}
extension View {
  public func glassEffect<S: Shape>(_ glass: Glass = .regular, in shape: S = DefaultGlassEffectShape()) -> some View {
    return background { _GlassFace(glass: glass, shape: shape) }
  }
  /// (Glass doesn't change from one shape to another here, so which shapes
  /// belong together makes no difference.)
  public func glassEffectID<ID: Hashable & Sendable>(_ id: ID?, in namespace: Namespace.ID) -> some View { return self }
  public func glassEffectUnion<ID: Hashable & Sendable>(id: ID?, namespace: Namespace.ID) -> some View { return self }
  public func glassEffectTransition(_ transition: GlassEffectTransition) -> some View { return self }
}
public struct GlassEffectTransition: Sendable {
  let id: Int
  public static var matchedGeometry: GlassEffectTransition { return .init(id: 0) }
  public static var materialize: GlassEffectTransition { return .init(id: 1) }
  public static var identity: GlassEffectTransition { return .init(id: 2) }
}
/// Glass shapes drawn together. (They keep their own outlines.)
public struct GlassEffectContainer<Content: View>: View {
  let spacing: CGFloat?
  let content: Content
  public init(spacing: CGFloat? = nil, @ViewBuilder content: () -> Content) {
    self.spacing = spacing
    self.content = content()
  }
  public var body: some View { content }
}

public struct GlassButtonStyle: PrimitiveButtonStyle {
  let glass: Glass
  public init() { glass = .regular }
  public init(_ glass: Glass) { self.glass = glass }
  public func makeBody(configuration: Configuration) -> some View {
    Button(role: configuration.role, action: configuration.trigger) {
      configuration.label.padding(.horizontal, 12).padding(.vertical, 5).contentShape(Capsule()).glassEffect(glass.interactive())
    }.buttonStyle(.plain)
  }
}
public struct GlassProminentButtonStyle: PrimitiveButtonStyle {
  public init() {}
  public func makeBody(configuration: Configuration) -> some View {
    Button(role: configuration.role, action: configuration.trigger) {
      configuration.label.foregroundStyle(Color.white).padding(.horizontal, 12).padding(.vertical, 5).contentShape(Capsule())
        .background(Capsule().fill(.tint))
    }.buttonStyle(.plain)
  }
}
extension PrimitiveButtonStyle where Self == GlassButtonStyle {
  public static var glass: GlassButtonStyle { return .init() }
  public static func glass(_ glass: Glass) -> GlassButtonStyle { return .init(glass) }
}
extension PrimitiveButtonStyle where Self == GlassProminentButtonStyle {
  public static var glassProminent: GlassProminentButtonStyle { return .init() }
}
