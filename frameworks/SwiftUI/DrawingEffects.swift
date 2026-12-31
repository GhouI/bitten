// Opacity, shadow, blur, clipping, blend modes and colour changes.

import CoreGraphics

/// Draws its content with a change to the graphics state.
internal final class _DrawEffectNode: _ViewNode {
  let apply: (CGContext, CGRect) -> Bool
  /// False for content that is not shown (hidden, fully transparent):
  /// clicks, scroll, and the pointer go through it, as in SwiftUI.
  var hitTestable = true
  /// Extra pixels around its content's drawn bounds (e.g. shadow/blur).
  var margin: CGFloat = 0
  var asLayer = false
  /// Draws over the content, in its layer.
  var finish: ((CGContext, CGRect) -> Void)?
  init(content: _ViewNode, environment: EnvironmentValues, apply: @escaping (CGContext, CGRect) -> Bool) {
    self.apply = apply
    super.init(environment: environment, children: [content])
  }
  override func hit(_ point: CGPoint) -> _ViewNode? { return hitTestable ? super.hit(point) : nil }
  override func hitsContent(_ point: CGPoint) -> Bool { return hitTestable && super.hitsContent(point) }
  override func scroll(at point: CGPoint, dx: CGFloat, dy: CGFloat) -> Bool {
    return hitTestable && super.scroll(at: point, dx: dx, dy: dy)
  }
  override func collectHover(_ point: CGPoint, path: String, into: inout [(String, _HoverNode, CGPoint)]) {
    if hitTestable { super.collectHover(point, path: path, into: &into) }
  }
  override func draw(_ context: CGContext) {
    CGContextSaveGState(context)
    if apply(context, frame) {
      if asLayer { CGContextBeginTransparencyLayer(context, nil) }
      children[0].draw(context)
      finish?(context, frame)
      if asLayer { CGContextEndTransparencyLayer(context) }
    }
    CGContextRestoreGState(context)
  }
}

internal protocol _DrawingModifier: ViewModifier where Body == Never {
  /// Changes `context` for the content; false skips drawing it.
  func apply(_ context: CGContext, _ frame: CGRect, _ environment: EnvironmentValues) -> Bool
  /// Draws over the content, before its layer ends.
  func finish(_ context: CGContext, _ frame: CGRect)
  /// Whether the content is shown at all (hit testing skips it if not).
  var _shows: Bool { get }
  /// Extra pixels this effect can draw outside its content's bounds.
  var _drawnMargin: CGFloat { get }
  /// Whether the change is to the content as one picture.
  var _drawsAsLayer: Bool { get }
}
extension _DrawingModifier {
  func finish(_ context: CGContext, _ frame: CGRect) {}
  var _shows: Bool { return true }
  var _drawnMargin: CGFloat { return 0 }
  var _drawsAsLayer: Bool { return false }
  public static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                               body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let m = modifier.value
    let env = inputs.environment
    let content = body(_Graph(), inputs).node
    let node = _DrawEffectNode(content: content, environment: env) { m.apply($0, $1, env) }
    node.hitTestable = m._shows
    node.margin = m._drawnMargin
    node.asLayer = m._drawsAsLayer
    if m._drawsAsLayer { node.finish = { m.finish($0, $1) } }
    return _ViewOutputs(node)
  }
  public func body(content: Content) -> Never { fatalError("no body") }
}

@_silgen_name("CGContextGetAlpha")
internal func _CGContextGetAlpha(_ c: CGContext) -> CGFloat

@frozen
public struct _OpacityEffect: _DrawingModifier, Animatable, Equatable {
  public var opacity: Double
  @inlinable public init(opacity: Double) { self.opacity = opacity }
  public var animatableData: Double {
    get { return opacity }
    set { opacity = newValue }
  }
  func apply(_ context: CGContext, _ frame: CGRect, _ environment: EnvironmentValues) -> Bool {
    CGContextSetAlpha(context, _CGContextGetAlpha(context) * CGFloat(max(0, min(1, opacity))))
    return opacity > 0
  }
  var _shows: Bool { return opacity > 0 }
}

@frozen
public struct _ShadowEffect: _DrawingModifier, Equatable {
  public var color: Color
  public var radius: CGFloat
  public var offset: CGSize
  @inlinable public init(color: Color, radius: CGFloat, offset: CGSize) {
    self.color = color
    self.radius = radius
    self.offset = offset
  }
  func apply(_ context: CGContext, _ frame: CGRect, _ environment: EnvironmentValues) -> Bool {
    CGContextSetShadowWithColor(context, CGSize(width: offset.width, height: -offset.height), radius * 2,
                                color.resolve(in: environment).cgColor)
    return true
  }
  var _drawnMargin: CGFloat {
    return max(0, radius * 3) + max(Swift.abs(offset.width), Swift.abs(offset.height)) + 2
  }
  /// The shadow of the content as a whole: its parts cast none on each other.
  var _drawsAsLayer: Bool { return true }
  public static func == (a: _ShadowEffect, b: _ShadowEffect) -> Bool {
    return a.color == b.color && a.radius == b.radius && a.offset.width == b.offset.width && a.offset.height == b.offset.height
  }
}

@frozen
public struct _BlurEffect: _DrawingModifier, Equatable {
  public var radius: CGFloat
  public var isOpaque: Bool
  @inlinable public init(radius: CGFloat, opaque: Bool) {
    self.radius = radius
    isOpaque = opaque
  }
  func apply(_ context: CGContext, _ frame: CGRect, _ environment: EnvironmentValues) -> Bool { return true }
  var _drawnMargin: CGFloat { return max(0, radius * 2) }
}

@frozen
public struct _ClipEffect<ClipShape: Shape>: _DrawingModifier {
  public var shape: ClipShape
  public var style: FillStyle
  @inlinable public init(shape: ClipShape, style: FillStyle = FillStyle()) {
    self.shape = shape
    self.style = style
  }
  func apply(_ context: CGContext, _ frame: CGRect, _ environment: EnvironmentValues) -> Bool {
    CGContextAddPath(context, shape.path(in: frame).cgPath)
    if style.isEOFilled { CGContextEOClip(context) } else { CGContextClip(context) }
    return true
  }
}

/// White (or, below 0, black) laid over what is drawn, as far as `amount`.
@frozen
public struct _BrightnessEffect: _DrawingModifier, Equatable {
  public var amount: Double
  @inlinable public init(amount: Double) { self.amount = amount }
  func apply(_ context: CGContext, _ frame: CGRect, _ environment: EnvironmentValues) -> Bool { return true }
  var _drawsAsLayer: Bool { return amount != 0 }
  func finish(_ context: CGContext, _ frame: CGRect) {
    let level: CGFloat = amount > 0 ? 1 : 0
    CGContextSetBlendMode(context, .sourceAtop)
    CGContextSetRGBFillColor(context, level, level, level, CGFloat(min(1, Swift.abs(amount))))
    CGContextFillRect(context, frame.insetBy(dx: -64, dy: -64))
  }
}
@frozen
public struct _SaturationEffect: _DrawingModifier, Equatable {
  public var amount: Double
  @inlinable public init(amount: Double) { self.amount = amount }
  func apply(_ context: CGContext, _ frame: CGRect, _ environment: EnvironmentValues) -> Bool { return true }
}
@frozen
public struct _GrayscaleEffect: _DrawingModifier, Equatable {
  public var amount: Double
  @inlinable public init(amount: Double) { self.amount = amount }
  func apply(_ context: CGContext, _ frame: CGRect, _ environment: EnvironmentValues) -> Bool { return true }
}
@frozen
public struct _BlendModeEffect: _DrawingModifier, Equatable {
  public var blendMode: BlendMode
  @inlinable public init(blendMode: BlendMode) { self.blendMode = blendMode }
  func apply(_ context: CGContext, _ frame: CGRect, _ environment: EnvironmentValues) -> Bool { return true }
  /// The content drawn on its own, then laid on what is under it with the
  /// blend mode (destinationOut erases where the content is).
  public static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                               body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let mode = modifier.value.blendMode._cgMode
    let content = body(_Graph(), inputs).node
    return _ViewOutputs(_LayerEffectNode(content: content, environment: inputs.environment, blendMode: mode))
  }
}
@frozen
public struct _CompositingGroupEffect: _DrawingModifier, Equatable {
  @inlinable public init() {}
  func apply(_ context: CGContext, _ frame: CGRect, _ environment: EnvironmentValues) -> Bool { return true }
  /// The content drawn as one layer: blend modes inside it mix only with
  /// each other.
  public static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                               body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let content = body(_Graph(), inputs).node
    return _ViewOutputs(_LayerEffectNode(content: content, environment: inputs.environment, blendMode: nil))
  }
}

/// Draws its content into a transparency layer, composited (with a blend
/// mode, when it has one) onto what is already drawn.
internal final class _LayerEffectNode: _ViewNode {
  let blendMode: Int32?
  init(content: _ViewNode, environment: EnvironmentValues, blendMode: Int32?) {
    self.blendMode = blendMode
    super.init(environment: environment, children: [content])
  }
  /// Whether a tree has a blend mode that isn't plain source-over.
  static func _blends(_ node: _ViewNode) -> Bool {
    if let e = node as? _LayerEffectNode, let m = e.blendMode, m != 0 { return true }
    for c in node.children where _blends(c) { return true }
    return false
  }
  override func draw(_ context: CGContext) {
    CGContextSaveGState(context)
    if let m = blendMode { CGContextSetBlendMode(context, CGBlendMode(rawValue: m) ?? .normal) }
    CGContextBeginTransparencyLayer(context, nil)
    children[0].draw(context)
    CGContextEndTransparencyLayer(context)
    CGContextRestoreGState(context)
  }
}

extension BlendMode {
  /// CoreGraphics' number for this mode.
  internal var _cgMode: Int32 {
    switch self {
    case .normal: return 0
    case .multiply: return 1
    case .screen: return 2
    case .overlay: return 3
    case .darken: return 4
    case .lighten: return 5
    case .colorDodge: return 6
    case .colorBurn: return 7
    case .softLight: return 8
    case .hardLight: return 9
    case .difference: return 10
    case .exclusion: return 11
    case .hue: return 12
    case .saturation: return 13
    case .color: return 14
    case .luminosity: return 15
    case .sourceAtop: return 20
    case .destinationOver: return 21
    case .destinationOut: return 23
    case .plusDarker: return 26
    case .plusLighter: return 27
    }
  }
}
@frozen
public struct _GeometryGroupEffect: _DrawingModifier, Equatable {
  @inlinable public init() {}
  func apply(_ context: CGContext, _ frame: CGRect, _ environment: EnvironmentValues) -> Bool { return true }
}
@frozen
public struct _HiddenModifier: _DrawingModifier, Equatable {
  @inlinable public init() {}
  func apply(_ context: CGContext, _ frame: CGRect, _ environment: EnvironmentValues) -> Bool { return false }
  var _shows: Bool { return false }
}

public enum BlendMode: Sendable, Equatable, Hashable {
  case normal, multiply, screen, overlay, darken, lighten, colorDodge, colorBurn, softLight, hardLight, difference,
    exclusion, hue, saturation, color, luminosity, sourceAtop, destinationOver, destinationOut, plusDarker,
    plusLighter
}

public enum ColorRenderingMode: Equatable, Hashable, Sendable {
  case nonLinear, linear, extendedLinear
}
