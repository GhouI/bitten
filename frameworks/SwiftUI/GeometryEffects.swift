// Offset, scale and rotation. The modifier types here and in DrawingEffects,
// LayoutEffects and Effects keep Apple's frozen layouts: Apple's inlinable
// modifiers build them inside programs.

import CoreGraphics

public struct ProjectionTransform: Equatable, Sendable {
  public var m11: CGFloat = 1, m12: CGFloat = 0, m13: CGFloat = 0
  public var m21: CGFloat = 0, m22: CGFloat = 1, m23: CGFloat = 0
  public var m31: CGFloat = 0, m32: CGFloat = 0, m33: CGFloat = 1
  public init() {}
  public init(_ t: CGAffineTransform) {
    m11 = t.a; m12 = t.b; m21 = t.c; m22 = t.d; m31 = t.tx; m32 = t.ty
  }
  public var isIdentity: Bool { return self == ProjectionTransform() }
  /// Without the part that narrows with distance.
  var affine: CGAffineTransform {
    let w = m33 == 0 ? 1 : m33
    // The same at the origin's distance, turned the same way.
    return CGAffineTransformMake((m11 - m31 / w * m13) / w, (m12 - m32 / w * m13) / w, (m21 - m31 / w * m23) / w,
                                 (m22 - m32 / w * m23) / w, m31 / w, m32 / w)
  }
}

public protocol GeometryEffect: Animatable, ViewModifier where Body == Never {
  func effectValue(size: CGSize) -> ProjectionTransform
}
extension GeometryEffect {
  public static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                               body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let m = modifier.value
    let content = body(_Graph(), inputs).node
    return _ViewOutputs(_TransformNode(content: content, environment: inputs.environment) { m.effectValue(size: $0).affine })
  }
  public func body(content: Content) -> Never { fatalError("no body") }
}

/// Draws (and hit-tests) its content through a transform of the content's
/// frame, computed from its size; layout is unchanged.
internal final class _TransformNode: _ViewNode {
  let transform: (CGSize) -> CGAffineTransform
  init(content: _ViewNode, environment: EnvironmentValues, transform: @escaping (CGSize) -> CGAffineTransform) {
    self.transform = transform
    super.init(environment: environment, children: [content])
  }
  /// A point in the host's space, in the content's (untransformed) space;
  /// nil when the transform is singular (a zero scale: nothing is shown,
  /// so nothing is hit).
  func untransformed(_ point: CGPoint) -> CGPoint? {
    let m = transform(frame.size)
    let det = m.a * m.d - m.b * m.c
    guard det != 0, det.isFinite else { return nil }
    let t = CGAffineTransformInvert(m)
    let local = CGPoint(x: point.x - frame._minX, y: point.y - frame._minY)
    return CGPoint(x: t.a * local.x + t.c * local.y + t.tx + frame._minX, y: t.b * local.x + t.d * local.y + t.ty + frame._minY)
  }
  override func hitsContent(_ point: CGPoint) -> Bool {
    guard let p = untransformed(point) else { return false }
    return children[0].hitsContent(p)
  }
  override func scroll(at point: CGPoint, dx: CGFloat, dy: CGFloat) -> Bool {
    guard let p = untransformed(point) else { return false }
    return children[0].scroll(at: p, dx: dx, dy: dy)
  }
  override func collectHover(_ point: CGPoint, path: String, into: inout [(String, _HoverNode, CGPoint)]) {
    guard let p = untransformed(point) else { return }
    children[0].collectHover(p, path: path + "/0", into: &into)
  }
  override func draw(_ context: CGContext) {
    let t = transform(frame.size)
    CGContextSaveGState(context)
    CGContextTranslateCTM(context, frame._minX, frame._minY)
    CGContextConcatCTM(context, t)
    CGContextTranslateCTM(context, -frame._minX, -frame._minY)
    _bn_withoutCulling { children[0].draw(context) }
    CGContextRestoreGState(context)
  }
  override func collectGestures(_ point: CGPoint, map: @escaping (CGPoint) -> CGPoint, into: inout [(_GestureNode, (CGPoint) -> CGPoint)]) {
    guard let p = untransformed(point) else { return }
    children[0].collectGestures(p, map: { [self] q in untransformed(map(q)) ?? q }, into: &into)
  }
  override func hit(_ point: CGPoint) -> _ViewNode? {
    guard let p = untransformed(point) else { return nil }
    return children[0].hit(p)
  }
}

@frozen
public struct _OffsetEffect: GeometryEffect, Equatable {
  public var offset: CGSize
  @inlinable public init(offset: CGSize) { self.offset = offset }
  public func effectValue(size: CGSize) -> ProjectionTransform {
    return ProjectionTransform(CGAffineTransformMakeTranslation(offset.width, offset.height))
  }
  public var animatableData: CGSize.AnimatableData {
    get { return AnimatablePair(offset.width, offset.height) }
    set { offset = CGSize(width: newValue.first, height: newValue.second) }
  }
  public static func == (a: _OffsetEffect, b: _OffsetEffect) -> Bool {
    return a.offset.width == b.offset.width && a.offset.height == b.offset.height
  }
}

@frozen
public struct _ScaleEffect: GeometryEffect, Equatable {
  public var scale: CGSize
  public var anchor: UnitPoint
  @inlinable public init(scale: CGSize, anchor: UnitPoint = .center) {
    self.scale = scale
    self.anchor = anchor
  }
  public func effectValue(size: CGSize) -> ProjectionTransform {
    let ax = size.width * anchor.x, ay = size.height * anchor.y
    var t = CGAffineTransformMakeTranslation(ax, ay)
    t = CGAffineTransformScale(t, scale.width, scale.height)
    t = CGAffineTransformTranslate(t, -ax, -ay)
    return ProjectionTransform(t)
  }
  public typealias AnimatableData = EmptyAnimatableData
  public static func == (a: _ScaleEffect, b: _ScaleEffect) -> Bool {
    return a.scale.width == b.scale.width && a.scale.height == b.scale.height && a.anchor == b.anchor
  }
}

@frozen
public struct _RotationEffect: GeometryEffect, Equatable {
  public var angle: Angle
  public var anchor: UnitPoint
  @inlinable public init(angle: Angle, anchor: UnitPoint = .center) {
    self.angle = angle
    self.anchor = anchor
  }
  public func effectValue(size: CGSize) -> ProjectionTransform {
    let ax = size.width * anchor.x, ay = size.height * anchor.y
    var t = CGAffineTransformMakeTranslation(ax, ay)
    t = CGAffineTransformRotate(t, CGFloat(angle.radians))
    t = CGAffineTransformTranslate(t, -ax, -ay)
    return ProjectionTransform(t)
  }
  public typealias AnimatableData = EmptyAnimatableData
}

extension CGSize {
  public typealias AnimatableData = AnimatablePair<CGFloat, CGFloat>
}
