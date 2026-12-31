// Gradients as shape styles and views, and the standard styles named for what
// they fill: separators, fills, links, placeholders, window backgrounds.
import CoreGraphics

// MARK: - painting a gradient

/// A gradient for a shape's frame: its colours, and its line, circles or
/// angles in unit coordinates.
internal final class _GradientPaint {
  enum Geometry {
    case linear(UnitPoint, UnitPoint)
    case radial(UnitPoint, CGFloat, CGFloat)
    /// Radii as fractions of the frame's sides.
    case elliptical(UnitPoint, CGFloat, CGFloat)
    case angular(UnitPoint, Angle, Angle)
  }
  let stops: [(paint: _Paint, location: CGFloat)]
  let geometry: Geometry
  init(stops: [(paint: _Paint, location: CGFloat)], geometry: Geometry) {
    self.stops = stops
    self.geometry = geometry
  }
  convenience init(_ gradient: Gradient, _ geometry: Geometry, in environment: EnvironmentValues) {
    self.init(stops: gradient.stops.map { ($0.color._paint(in: environment), $0.location) }, geometry: geometry)
  }
  func with(opacity: CGFloat) -> _GradientPaint {
    return _GradientPaint(stops: stops.map { ($0.paint.with(opacity: opacity), $0.location) }, geometry: geometry)
  }
  /// The colour at `t` along the gradient.
  func color(at t: CGFloat) -> _Paint {
    guard let first = stops.first else { return .clear }
    if t <= first.location { return first.paint }
    for (a, b) in zip(stops, stops.dropFirst()) where t <= b.location {
      let span = b.location - a.location, f = span > 0 ? (t - a.location) / span : 1
      func mix(_ x: CGFloat, _ y: CGFloat) -> CGFloat { return x + (y - x) * f }
      return _Paint(r: mix(a.paint.r, b.paint.r), g: mix(a.paint.g, b.paint.g), b: mix(a.paint.b, b.paint.b), a: mix(a.paint.a, b.paint.a))
    }
    return stops[stops.count - 1].paint
  }
  /// Fills the context's clip with the gradient of the frame `rect`.
  func draw(in rect: CGRect, _ context: CGContext) {
    var parts: [CGFloat] = [], places: [CGFloat] = []
    for s in stops {
      parts += [s.paint.r, s.paint.g, s.paint.b, s.paint.a]
      places.append(s.location)
    }
    func point(_ u: UnitPoint) -> CGPoint { return CGPoint(x: rect._minX + u.x * rect._width, y: rect._minY + u.y * rect._height) }
    let beyond = CGGradientDrawingOptions(rawValue: 3)
    switch geometry {
    case .linear(let a, let b):
      guard let g = CGGradientCreateWithColorComponents(CGColorSpaceCreateDeviceRGB(), parts, places, places.count) else { return }
      CGContextDrawLinearGradient(context, g, point(a), point(b), beyond)
    case .radial(let c, let r0, let r1):
      guard let g = CGGradientCreateWithColorComponents(CGColorSpaceCreateDeviceRGB(), parts, places, places.count) else { return }
      CGContextDrawRadialGradient(context, g, point(c), r0, point(c), r1, beyond)
    case .elliptical(let c, let r0, let r1):
      guard rect._width > 0, rect._height > 0,
            let g = CGGradientCreateWithColorComponents(CGColorSpaceCreateDeviceRGB(), parts, places, places.count) else { return }
      CGContextSaveGState(context)
      CGContextTranslateCTM(context, rect._minX, rect._minY)
      CGContextScaleCTM(context, rect._width, rect._height)
      let p = CGPoint(x: c.x, y: c.y)
      CGContextDrawRadialGradient(context, g, p, r0, p, r1, beyond)
      CGContextRestoreGState(context)
    case .angular(let c, let from, let to):
      // Wedges of a degree, with hard edges so that no line shows between
      // them (the shape's own edge is the clip's).
      CGContextSaveGState(context)
      defer { CGContextRestoreGState(context) }
      CGContextSetShouldAntialias(context, false)
      let p = point(c), far = 2 * (rect._width + rect._height)
      let start = from.radians, sweep = to.radians - start
      let turn = 2 * Double.pi, size = min(abs(sweep), turn)
      // What the angles leave out has the nearer end's colour.
      let rest = turn - size
      for i in 0..<360 {
        let at = turn * (Double(i) + 0.5) / 360
        let t = size > 0 && at <= size ? at / abs(sweep) : at - size < rest / 2 ? 1 : 0
        let sign: Double = sweep < 0 ? -1 : 1
        let a0 = start + sign * turn * Double(i) / 360, a1 = start + sign * turn * (Double(i) + (i == 359 ? 1 : 1.5)) / 360
        let paint = color(at: CGFloat(t))
        CGContextSetRGBFillColor(context, paint.r, paint.g, paint.b, paint.a)
        CGContextMoveToPoint(context, p.x, p.y)
        CGContextAddLineToPoint(context, p.x + far * cos(CGFloat(a0)), p.y + far * sin(CGFloat(a0)))
        CGContextAddLineToPoint(context, p.x + far * cos(CGFloat(a1)), p.y + far * sin(CGFloat(a1)))
        CGContextFillPath(context)
      }
    }
  }
}

extension Gradient {
  /// Sets the shape's paint: the gradient, with the colour in its middle for
  /// what draws in one colour only.
  internal func _apply(_ geometry: _GradientPaint.Geometry, to shape: inout _ShapeStyle_Shape) {
    guard !stops.isEmpty else { return }
    let g = _GradientPaint(self, geometry, in: shape.environment)
    var p = stops[stops.count / 2].color._paint(in: shape.environment)
    p.gradient = g
    shape.paint = p
  }
}

// MARK: - gradients

@frozen
public struct LinearGradient: ShapeStyle, View, Sendable {
  internal var gradient: Gradient
  internal var startPoint: UnitPoint
  internal var endPoint: UnitPoint
  public init(gradient: Gradient, startPoint: UnitPoint, endPoint: UnitPoint) {
    self.gradient = gradient
    self.startPoint = startPoint
    self.endPoint = endPoint
  }
  public init(colors: [Color], startPoint: UnitPoint, endPoint: UnitPoint) {
    self.init(gradient: Gradient(colors: colors), startPoint: startPoint, endPoint: endPoint)
  }
  public init(stops: [Gradient.Stop], startPoint: UnitPoint, endPoint: UnitPoint) {
    self.init(gradient: Gradient(stops: stops), startPoint: startPoint, endPoint: endPoint)
  }
  public func _apply(to shape: inout _ShapeStyle_Shape) { gradient._apply(.linear(startPoint, endPoint), to: &shape) }
  public typealias Body = _ShapeView<Rectangle, LinearGradient>
  public var body: _ShapeView<Rectangle, LinearGradient> { return _ShapeView(shape: Rectangle(), style: self) }
}

@frozen
public struct RadialGradient: ShapeStyle, View, Sendable {
  internal var gradient: Gradient
  internal var center: UnitPoint
  internal var startRadius: CGFloat
  internal var endRadius: CGFloat
  public init(gradient: Gradient, center: UnitPoint, startRadius: CGFloat, endRadius: CGFloat) {
    self.gradient = gradient
    self.center = center
    self.startRadius = startRadius
    self.endRadius = endRadius
  }
  public init(colors: [Color], center: UnitPoint, startRadius: CGFloat, endRadius: CGFloat) {
    self.init(gradient: Gradient(colors: colors), center: center, startRadius: startRadius, endRadius: endRadius)
  }
  public init(stops: [Gradient.Stop], center: UnitPoint, startRadius: CGFloat, endRadius: CGFloat) {
    self.init(gradient: Gradient(stops: stops), center: center, startRadius: startRadius, endRadius: endRadius)
  }
  public func _apply(to shape: inout _ShapeStyle_Shape) { gradient._apply(.radial(center, startRadius, endRadius), to: &shape) }
  public typealias Body = _ShapeView<Rectangle, RadialGradient>
  public var body: _ShapeView<Rectangle, RadialGradient> { return _ShapeView(shape: Rectangle(), style: self) }
}

@frozen
public struct EllipticalGradient: ShapeStyle, View, Sendable {
  internal var gradient: Gradient
  internal var center: UnitPoint
  internal var startRadiusFraction: CGFloat
  internal var endRadiusFraction: CGFloat
  public init(gradient: Gradient, center: UnitPoint = .center, startRadiusFraction: CGFloat = 0, endRadiusFraction: CGFloat = 0.5) {
    self.gradient = gradient
    self.center = center
    self.startRadiusFraction = startRadiusFraction
    self.endRadiusFraction = endRadiusFraction
  }
  public init(colors: [Color], center: UnitPoint = .center, startRadiusFraction: CGFloat = 0, endRadiusFraction: CGFloat = 0.5) {
    self.init(gradient: Gradient(colors: colors), center: center, startRadiusFraction: startRadiusFraction, endRadiusFraction: endRadiusFraction)
  }
  public init(stops: [Gradient.Stop], center: UnitPoint = .center, startRadiusFraction: CGFloat = 0, endRadiusFraction: CGFloat = 0.5) {
    self.init(gradient: Gradient(stops: stops), center: center, startRadiusFraction: startRadiusFraction, endRadiusFraction: endRadiusFraction)
  }
  public func _apply(to shape: inout _ShapeStyle_Shape) {
    gradient._apply(.elliptical(center, startRadiusFraction, endRadiusFraction), to: &shape)
  }
  public typealias Body = _ShapeView<Rectangle, EllipticalGradient>
  public var body: _ShapeView<Rectangle, EllipticalGradient> { return _ShapeView(shape: Rectangle(), style: self) }
}

@frozen
public struct AngularGradient: ShapeStyle, View, Sendable {
  internal var gradient: Gradient
  internal var center: UnitPoint
  internal var startAngle: Angle
  internal var endAngle: Angle
  public init(gradient: Gradient, center: UnitPoint, startAngle: Angle = .zero, endAngle: Angle = .zero) {
    self.gradient = gradient
    self.center = center
    self.startAngle = startAngle
    self.endAngle = endAngle
  }
  public init(colors: [Color], center: UnitPoint, startAngle: Angle, endAngle: Angle) {
    self.init(gradient: Gradient(colors: colors), center: center, startAngle: startAngle, endAngle: endAngle)
  }
  public init(stops: [Gradient.Stop], center: UnitPoint, startAngle: Angle, endAngle: Angle) {
    self.init(gradient: Gradient(stops: stops), center: center, startAngle: startAngle, endAngle: endAngle)
  }
  /// A whole turn from `angle`.
  public init(gradient: Gradient, center: UnitPoint, angle: Angle = .zero) {
    self.init(gradient: gradient, center: center, startAngle: angle, endAngle: Angle(radians: angle.radians + 2 * .pi))
  }
  public init(colors: [Color], center: UnitPoint, angle: Angle = .zero) {
    self.init(gradient: Gradient(colors: colors), center: center, angle: angle)
  }
  public init(stops: [Gradient.Stop], center: UnitPoint, angle: Angle = .zero) {
    self.init(gradient: Gradient(stops: stops), center: center, angle: angle)
  }
  public func _apply(to shape: inout _ShapeStyle_Shape) { gradient._apply(.angular(center, startAngle, endAngle), to: &shape) }
  public typealias Body = _ShapeView<Rectangle, AngularGradient>
  public var body: _ShapeView<Rectangle, AngularGradient> { return _ShapeView(shape: Rectangle(), style: self) }
}

@usableFromInline
internal class AnyGradientBox: @unchecked Sendable {
  let gradient: Gradient
  init(_ gradient: Gradient) { self.gradient = gradient }
}
/// A gradient of any kind: from its first colour at the top to its last.
@frozen
public struct AnyGradient: Hashable, ShapeStyle, Sendable {
  @usableFromInline internal var provider: AnyGradientBox
  public init(_ gradient: Gradient) { provider = AnyGradientBox(gradient) }
  public static func == (a: AnyGradient, b: AnyGradient) -> Bool { return a.provider.gradient == b.provider.gradient }
  public func hash(into hasher: inout Hasher) { hasher.combine(provider.gradient) }
  public func _apply(to shape: inout _ShapeStyle_Shape) { provider.gradient._apply(.linear(.top, .bottom), to: &shape) }
}
extension Color {
  /// The colour's standard gradient: a little lighter at the top.
  public var gradient: AnyGradient {
    return AnyGradient(Gradient(colors: [Color(box: _MixColorBox(self, .white, 0.2)), self]))
  }
}

extension ShapeStyle where Self == LinearGradient {
  public static func linearGradient(_ gradient: Gradient, startPoint: UnitPoint, endPoint: UnitPoint) -> LinearGradient {
    return LinearGradient(gradient: gradient, startPoint: startPoint, endPoint: endPoint)
  }
  public static func linearGradient(colors: [Color], startPoint: UnitPoint, endPoint: UnitPoint) -> LinearGradient {
    return LinearGradient(colors: colors, startPoint: startPoint, endPoint: endPoint)
  }
  public static func linearGradient(stops: [Gradient.Stop], startPoint: UnitPoint, endPoint: UnitPoint) -> LinearGradient {
    return LinearGradient(stops: stops, startPoint: startPoint, endPoint: endPoint)
  }
}
extension ShapeStyle where Self == RadialGradient {
  public static func radialGradient(_ gradient: Gradient, center: UnitPoint, startRadius: CGFloat, endRadius: CGFloat) -> RadialGradient {
    return RadialGradient(gradient: gradient, center: center, startRadius: startRadius, endRadius: endRadius)
  }
  public static func radialGradient(colors: [Color], center: UnitPoint, startRadius: CGFloat, endRadius: CGFloat) -> RadialGradient {
    return RadialGradient(colors: colors, center: center, startRadius: startRadius, endRadius: endRadius)
  }
  public static func radialGradient(stops: [Gradient.Stop], center: UnitPoint, startRadius: CGFloat, endRadius: CGFloat) -> RadialGradient {
    return RadialGradient(stops: stops, center: center, startRadius: startRadius, endRadius: endRadius)
  }
}
extension ShapeStyle where Self == EllipticalGradient {
  public static func ellipticalGradient(_ gradient: Gradient, center: UnitPoint = .center, startRadiusFraction: CGFloat = 0,
                                        endRadiusFraction: CGFloat = 0.5) -> EllipticalGradient {
    return EllipticalGradient(gradient: gradient, center: center, startRadiusFraction: startRadiusFraction, endRadiusFraction: endRadiusFraction)
  }
  public static func ellipticalGradient(colors: [Color], center: UnitPoint = .center, startRadiusFraction: CGFloat = 0,
                                        endRadiusFraction: CGFloat = 0.5) -> EllipticalGradient {
    return EllipticalGradient(colors: colors, center: center, startRadiusFraction: startRadiusFraction, endRadiusFraction: endRadiusFraction)
  }
  public static func ellipticalGradient(stops: [Gradient.Stop], center: UnitPoint = .center, startRadiusFraction: CGFloat = 0,
                                        endRadiusFraction: CGFloat = 0.5) -> EllipticalGradient {
    return EllipticalGradient(stops: stops, center: center, startRadiusFraction: startRadiusFraction, endRadiusFraction: endRadiusFraction)
  }
}
extension ShapeStyle where Self == AngularGradient {
  public static func angularGradient(_ gradient: Gradient, center: UnitPoint, startAngle: Angle, endAngle: Angle) -> AngularGradient {
    return AngularGradient(gradient: gradient, center: center, startAngle: startAngle, endAngle: endAngle)
  }
  public static func angularGradient(colors: [Color], center: UnitPoint, startAngle: Angle, endAngle: Angle) -> AngularGradient {
    return AngularGradient(colors: colors, center: center, startAngle: startAngle, endAngle: endAngle)
  }
  public static func angularGradient(stops: [Gradient.Stop], center: UnitPoint, startAngle: Angle, endAngle: Angle) -> AngularGradient {
    return AngularGradient(stops: stops, center: center, startAngle: startAngle, endAngle: endAngle)
  }
  public static func conicGradient(_ gradient: Gradient, center: UnitPoint, angle: Angle = .zero) -> AngularGradient {
    return AngularGradient(gradient: gradient, center: center, angle: angle)
  }
  public static func conicGradient(colors: [Color], center: UnitPoint, angle: Angle = .zero) -> AngularGradient {
    return AngularGradient(colors: colors, center: center, angle: angle)
  }
  public static func conicGradient(stops: [Gradient.Stop], center: UnitPoint, angle: Angle = .zero) -> AngularGradient {
    return AngularGradient(stops: stops, center: center, angle: angle)
  }
}

// MARK: - styles by purpose

extension ShapeStyle {
  /// Applies black where it is light and white where it is dark.
  fileprivate func _applyInk(_ light: Double, _ dark: Double, to shape: inout _ShapeStyle_Shape) {
    let isDark = shape.environment.colorScheme == .dark
    (isDark ? Color.white : .black).opacity(isDark ? dark : light)._apply(to: &shape)
  }
}

public struct SeparatorShapeStyle: ShapeStyle {
  public init() {}
  public func _apply(to shape: inout _ShapeStyle_Shape) { _applyInk(0.1, 0.1, to: &shape) }
}
/// A fill for shapes on a background; its levels (.fill.secondary) are fainter.
public struct FillShapeStyle: ShapeStyle {
  public init() {}
  public func _apply(to shape: inout _ShapeStyle_Shape) { _applyInk(0.1, 0.12, to: &shape) }
}
public struct PlaceholderTextShapeStyle: ShapeStyle {
  public init() {}
  public func _apply(to shape: inout _ShapeStyle_Shape) { _applyInk(0.25, 0.25, to: &shape) }
}
public struct LinkShapeStyle: ShapeStyle {
  public init() {}
  public func _apply(to shape: inout _ShapeStyle_Shape) { Color.blue._apply(to: &shape) }
}
public struct WindowBackgroundShapeStyle: ShapeStyle {
  public init() {}
  public func _apply(to shape: inout _ShapeStyle_Shape) { Color._windowBackground._apply(to: &shape) }
}
extension ShapeStyle where Self == SeparatorShapeStyle { public static var separator: SeparatorShapeStyle { return .init() } }
extension ShapeStyle where Self == FillShapeStyle { public static var fill: FillShapeStyle { return .init() } }
extension ShapeStyle where Self == PlaceholderTextShapeStyle { public static var placeholder: PlaceholderTextShapeStyle { return .init() } }
extension ShapeStyle where Self == LinkShapeStyle { public static var link: LinkShapeStyle { return .init() } }
extension ShapeStyle where Self == WindowBackgroundShapeStyle {
  public static var windowBackground: WindowBackgroundShapeStyle { return .init() }
}
extension ShapeStyle where Self == HierarchicalShapeStyle {
  public static var quinary: HierarchicalShapeStyle { return .quinary }
}

/// Fainter levels of any style.
extension ShapeStyle {
  @_alwaysEmitIntoClient public var secondary: some ShapeStyle { return HierarchicalShapeStyleModifier(base: self, level: 1) }
  @_alwaysEmitIntoClient public var tertiary: some ShapeStyle { return HierarchicalShapeStyleModifier(base: self, level: 2) }
  @_alwaysEmitIntoClient public var quaternary: some ShapeStyle { return HierarchicalShapeStyleModifier(base: self, level: 3) }
  @_alwaysEmitIntoClient public var quinary: some ShapeStyle { return HierarchicalShapeStyleModifier(base: self, level: 4) }
}

/// A style that is a view of its own fills a rectangle.
extension ShapeStyle where Self: View, Body == _ShapeView<Rectangle, Self> {
  public var body: Body { return _ShapeView(shape: Rectangle(), style: self) }
}
