// Masks, and effects that change the colours of what is drawn.

import CoreGraphics
import Foundation

// MARK: - masks

/// `mask(_:)`: the view where the mask is opaque.
@frozen
public struct _MaskEffect<Mask: View>: ViewModifier {
  public var mask: Mask
  @inlinable public init(mask: Mask) { self.mask = mask }
  public typealias Body = Never
  public func body(content: Content) -> Never { fatalError("no body") }
  public static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                               body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    return _maskOutputs(modifier.value.mask, .center, inputs, body)
  }
}
/// `mask(alignment:_:)`. Alignment first, then the mask: programs build it
/// inline in that order.
@frozen
public struct _MaskAlignmentEffect<Mask: View>: ViewModifier {
  public var alignment: Alignment
  public var mask: Mask
  @inlinable public init(mask: Mask, alignment: Alignment = .center) {
    self.mask = mask
    self.alignment = alignment
  }
  public typealias Body = Never
  public func body(content: Content) -> Never { fatalError("no body") }
  public static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                               body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let m = modifier.value
    return _maskOutputs(m.mask, m.alignment, inputs, body)
  }
}
private func _maskOutputs<V: View>(_ mask: V, _ alignment: Alignment, _ inputs: _ViewInputs,
                                   _ body: (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
  let content = body(_Graph(), inputs).node
  return _ViewOutputs(_MaskNode(content: content, mask: _layerNode(mask, inputs: inputs.named("mask"), alignment: alignment),
                                alignment: alignment, environment: inputs.environment))
}
internal final class _MaskNode: _ViewNode {
  let mask: _ViewNode
  let alignment: Alignment
  init(content: _ViewNode, mask: _ViewNode, alignment: Alignment, environment: EnvironmentValues) {
    self.mask = mask
    self.alignment = alignment
    super.init(environment: environment, children: [content])
  }
  override func place(in rect: CGRect) {
    super.place(in: rect)
    let s = mask.measure(ProposedViewSize(rect.size))
    mask.place(in: CGRect(origin: alignment.origin(of: mask, s, in: rect), size: s))
  }
  override func draw(_ context: CGContext) {
    CGContextSaveGState(context)
    CGContextBeginTransparencyLayer(context, nil)
    children[0].draw(context)
    // Only what lies under the mask is kept, as far as it is opaque.
    CGContextSetBlendMode(context, .destinationIn)
    CGContextBeginTransparencyLayer(context, nil)
    mask.draw(context)
    CGContextEndTransparencyLayer(context)
    CGContextEndTransparencyLayer(context)
    CGContextRestoreGState(context)
  }
}

// MARK: - colour changes

/// How each colour of a picture changes: red, green, blue and opacity of
/// the result from the red, green, blue of a pixel and one.
internal struct _ColorMatrix {
  var r: (Float, Float, Float, Float), g: (Float, Float, Float, Float), b: (Float, Float, Float, Float)
  /// The opacity's factor (it is multiplied by the pixel's own).
  var a: (Float, Float, Float, Float) = (0, 0, 0, 1)

  static func saturation(_ s: Double) -> _ColorMatrix {
    let s = Float(s), lr: Float = 0.2126 * (1 - s), lg: Float = 0.7152 * (1 - s), lb: Float = 0.0722 * (1 - s)
    return _ColorMatrix(r: (lr + s, lg, lb, 0), g: (lr, lg + s, lb, 0), b: (lr, lg, lb + s, 0))
  }
  static func contrast(_ c: Double) -> _ColorMatrix {
    let c = Float(c), o = 0.5 * (1 - c)
    return _ColorMatrix(r: (c, 0, 0, o), g: (0, c, 0, o), b: (0, 0, c, o))
  }
  static let invert = _ColorMatrix(r: (-1, 0, 0, 1), g: (0, -1, 0, 1), b: (0, 0, -1, 1))
  static func multiply(_ p: _Paint) -> _ColorMatrix {
    return _ColorMatrix(r: (Float(p.r), 0, 0, 0), g: (0, Float(p.g), 0, 0), b: (0, 0, Float(p.b), 0), a: (0, 0, 0, Float(p.a)))
  }
  /// A turn about the grey axis that keeps luminance.
  static func hue(_ angle: Angle) -> _ColorMatrix {
    let c = Float(CGFloat(cos(angle.radians))), s = Float(CGFloat(sin(angle.radians)))
    return _ColorMatrix(r: (0.213 + c * 0.787 - s * 0.213, 0.715 - c * 0.715 - s * 0.715, 0.072 - c * 0.072 + s * 0.928, 0),
                        g: (0.213 - c * 0.213 + s * 0.143, 0.715 + c * 0.285 + s * 0.140, 0.072 - c * 0.072 - s * 0.283, 0),
                        b: (0.213 - c * 0.213 - s * 0.787, 0.715 - c * 0.715 + s * 0.715, 0.072 + c * 0.928 + s * 0.072, 0))
  }
  static let luminanceToAlpha = _ColorMatrix(r: (0, 0, 0, 0), g: (0, 0, 0, 0), b: (0, 0, 0, 0), a: (0.2126, 0.7152, 0.0722, 0))

  /// Changes the pixels of a bitmap of premultiplied BGRA.
  func apply(to p: UnsafeMutablePointer<UInt8>, width: Int, height: Int, stride: Int) {
    @inline(__always) func row(_ m: (Float, Float, Float, Float), _ x: Float, _ y: Float, _ z: Float) -> Float {
      return Swift.max(0, Swift.min(1, m.0 * x + m.1 * y + m.2 * z + m.3))
    }
    for y in 0..<height {
      var q = p + y * stride
      for _ in 0..<width {
        let alpha = Float(q[3])
        if alpha > 0 {
          let x = Float(q[2]) / alpha, y = Float(q[1]) / alpha, z = Float(q[0]) / alpha
          let out = alpha * row(a, x, y, z)
          q[2] = UInt8(row(r, x, y, z) * out + 0.5)
          q[1] = UInt8(row(g, x, y, z) * out + 0.5)
          q[0] = UInt8(row(b, x, y, z) * out + 0.5)
          q[3] = UInt8(out + 0.5)
        }
        q += 4
      }
    }
  }
}

internal protocol _ColorModifier: _NodeModifier {
  /// nil: no change.
  func matrix(in environment: EnvironmentValues) -> _ColorMatrix?
}
extension _ColorModifier {
  func makeNode(content: _ViewNode, environment: EnvironmentValues) -> _ViewNode {
    guard let m = matrix(in: environment) else { return content }
    return _ColorNode(matrix: m, content: content, environment: environment)
  }
}
/// Draws its content as a picture whose colours it changes.
internal final class _ColorNode: _ViewNode {
  let matrix: _ColorMatrix
  init(matrix: _ColorMatrix, content: _ViewNode, environment: EnvironmentValues) {
    self.matrix = matrix
    super.init(environment: environment, children: [content])
  }
  override func draw(_ context: CGContext) {
    // As much as can be seen, with room for shadows around the content.
    let area = frame.insetBy(dx: -64, dy: -64).intersection(CGContextGetClipBoundingBox(context))
    let t = CGContextGetCTM(context)
    let sx = (t.a * t.a + t.b * t.b).squareRoot(), sy = (t.c * t.c + t.d * t.d).squareRoot()
    guard !area.isNull, area._width > 0, area._height > 0, sx > 0, sy > 0 else { return }
    // Whole pixels, so that nothing is resampled in an unturned context.
    let x0 = (area._minX * sx).rounded(.down) / sx, y0 = (area._minY * sy).rounded(.down) / sy
    let w = Int(((area._maxX - x0) * sx).rounded(.up)), h = Int(((area._maxY - y0) * sy).rounded(.up))
    guard w > 0, h > 0, let c = CGBitmapContextCreate(nil, w, h, 8, w * 4, CGColorSpaceCreateDeviceRGB(), 0x2002) else { return }
    CGContextTranslateCTM(c, 0, CGFloat(h))
    CGContextScaleCTM(c, sx, -sy)
    CGContextTranslateCTM(c, -x0, -y0)
    _bn_withoutCulling { children[0].draw(c) }
    guard let data = CGBitmapContextGetData(c) else { return }
    matrix.apply(to: data.assumingMemoryBound(to: UInt8.self), width: w, height: h, stride: CGBitmapContextGetBytesPerRow(c))
    guard let image = CGBitmapContextCreateImage(c) else { return }
    CGContextSaveGState(context)
    CGContextTranslateCTM(context, x0, y0 + CGFloat(h) / sy)
    CGContextScaleCTM(context, 1, -1)
    CGContextDrawImage(context, CGRect(_x: 0, y: 0, width: CGFloat(w) / sx, height: CGFloat(h) / sy), image)
    CGContextRestoreGState(context)
  }
}

@frozen
public struct _SaturationEffect: _ColorModifier, Equatable {
  public var amount: Double
  @inlinable public init(amount: Double) { self.amount = amount }
  func matrix(in environment: EnvironmentValues) -> _ColorMatrix? { return amount == 1 ? nil : .saturation(amount) }
}
@frozen
public struct _GrayscaleEffect: _ColorModifier, Equatable {
  public var amount: Double
  @inlinable public init(amount: Double) { self.amount = amount }
  func matrix(in environment: EnvironmentValues) -> _ColorMatrix? { return amount == 0 ? nil : .saturation(1 - amount) }
}
@frozen
public struct _ContrastEffect: _ColorModifier, Equatable {
  public var amount: Double
  @inlinable public init(amount: Double) { self.amount = amount }
  func matrix(in environment: EnvironmentValues) -> _ColorMatrix? { return amount == 1 ? nil : .contrast(amount) }
}
@frozen
public struct _ColorInvertEffect: _ColorModifier, Equatable {
  @inlinable public init() {}
  func matrix(in environment: EnvironmentValues) -> _ColorMatrix? { return .invert }
}
@frozen
public struct _ColorMultiplyEffect: _ColorModifier, Equatable {
  public var color: Color
  @inlinable public init(color: Color) { self.color = color }
  func matrix(in environment: EnvironmentValues) -> _ColorMatrix? { return .multiply(color.resolve(in: environment).paint) }
}
@frozen
public struct _HueRotationEffect: _ColorModifier, Equatable {
  public var angle: Angle
  @inlinable public init(angle: Angle) { self.angle = angle }
  func matrix(in environment: EnvironmentValues) -> _ColorMatrix? { return angle.radians == 0 ? nil : .hue(angle) }
}
@frozen
public struct _LuminanceToAlphaEffect: _ColorModifier, Equatable {
  @inlinable public init() {}
  func matrix(in environment: EnvironmentValues) -> _ColorMatrix? { return .luminanceToAlpha }
}

extension View {
  @inlinable public func mask<Mask: View>(_ mask: Mask) -> some View { return modifier(_MaskEffect(mask: mask)) }
  @inlinable public func mask<Mask: View>(alignment: Alignment = .center, @ViewBuilder _ mask: () -> Mask) -> some View {
    return modifier(_MaskAlignmentEffect(mask: mask(), alignment: alignment))
  }
  @inlinable public func saturation(_ amount: Double) -> some View { return modifier(_SaturationEffect(amount: amount)) }
  @inlinable public func grayscale(_ amount: Double) -> some View { return modifier(_GrayscaleEffect(amount: amount)) }
  @inlinable public func contrast(_ amount: Double) -> some View { return modifier(_ContrastEffect(amount: amount)) }
  @inlinable public func colorInvert() -> some View { return modifier(_ColorInvertEffect()) }
  @inlinable public func colorMultiply(_ color: Color) -> some View { return modifier(_ColorMultiplyEffect(color: color)) }
  @inlinable public func hueRotation(_ angle: Angle) -> some View { return modifier(_HueRotationEffect(angle: angle)) }
  @inlinable public func luminanceToAlpha() -> some View { return modifier(_LuminanceToAlphaEffect()) }
}

// MARK: - container shapes

/// The shape of the container a view is in, and where that is.
internal final class _ContainerShape: Equatable {
  let path: (CGRect, CGFloat) -> Path
  var frame: CGRect?
  init<S: InsettableShape>(_ shape: S) { path = { shape.inset(by: $1).path(in: $0) } }
  static func == (a: _ContainerShape, b: _ContainerShape) -> Bool { return a === b }
  /// The one of the shape being drawn.
  nonisolated(unsafe) static var current: _ContainerShape?
}
struct _ContainerShapeKey: EnvironmentKey { static var defaultValue: _ContainerShape? { return nil } }
extension EnvironmentValues {
  internal var _containerShape: _ContainerShape? {
    get { return self[_ContainerShapeKey.self] }
    set { self[_ContainerShapeKey.self] = newValue }
  }
}
@frozen
public struct _ContainerShapeModifier<Shape: InsettableShape>: ViewModifier {
  public var shape: Shape
  @inlinable public init(shape: Shape) { self.shape = shape }
  public typealias Body = Never
  public func body(content: Content) -> Never { fatalError("no body") }
  public static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                               body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let shape = _ContainerShape(modifier.value.shape)
    var inside = inputs
    inside.environment._containerShape = shape
    return _ViewOutputs(_ContainerShapeNode(shape: shape, content: body(_Graph(), inside).node, environment: inputs.environment))
  }
}
internal final class _ContainerShapeNode: _ViewNode {
  let shape: _ContainerShape
  init(shape: _ContainerShape, content: _ViewNode, environment: EnvironmentValues) {
    self.shape = shape
    super.init(environment: environment, children: [content])
  }
  override func place(in rect: CGRect) {
    shape.frame = rect
    super.place(in: rect)
  }
}
/// The shape of the container, drawn in as far as this one lies inside it;
/// a rectangle without a container.
@frozen
public struct ContainerRelativeShape: Shape {
  @inlinable public init() {}
  public func path(in rect: CGRect) -> Path { return _path(in: rect, inset: 0) }
  internal func _path(in rect: CGRect, inset: CGFloat) -> Path {
    guard let c = _ContainerShape.current, let f = c.frame else { return Path(rect._insetBy(inset)) }
    let edge = Swift.max(0, Swift.min(rect._minX - f._minX, f._maxX - rect._maxX, rect._minY - f._minY, f._maxY - rect._maxY))
    return c.path(rect._insetBy(-edge), edge + inset)
  }
  public typealias AnimatableData = EmptyAnimatableData
  public typealias Body = _ShapeView<ContainerRelativeShape, ForegroundStyle>
}
extension ContainerRelativeShape: InsettableShape {
  @inlinable public func inset(by amount: CGFloat) -> some InsettableShape { return _Inset(amount: amount) }
  @frozen
  public struct _Inset: InsettableShape {
    public var amount: CGFloat
    @inlinable public init(amount: CGFloat) { self.amount = amount }
    public func path(in rect: CGRect) -> Path { return ContainerRelativeShape()._path(in: rect, inset: amount) }
    @inlinable public func inset(by amount: CGFloat) -> ContainerRelativeShape._Inset { return _Inset(amount: self.amount + amount) }
    public typealias AnimatableData = EmptyAnimatableData
    public typealias Body = _ShapeView<ContainerRelativeShape._Inset, ForegroundStyle>
    public typealias InsetShape = ContainerRelativeShape._Inset
  }
}
extension View {
  @inlinable public func containerShape<T: InsettableShape>(_ shape: T) -> some View {
    return modifier(_ContainerShapeModifier(shape: shape))
  }
}

// MARK: - turning in space

/// `rotation3DEffect`: the view turned about an axis and seen from in
/// front. (The narrowing of what is farther away is not drawn.)
@frozen
public struct _Rotation3DEffect: GeometryEffect, Equatable {
  public var angle: Angle
  public var axis: (x: CGFloat, y: CGFloat, z: CGFloat)
  public var anchor: UnitPoint
  public var anchorZ: CGFloat
  public var perspective: CGFloat
  @inlinable public init(angle: Angle, axis: (x: CGFloat, y: CGFloat, z: CGFloat), anchor: UnitPoint = .center,
                         anchorZ: CGFloat = 0, perspective: CGFloat = 1) {
    self.angle = angle
    self.axis = axis
    self.anchor = anchor
    self.anchorZ = anchorZ
    self.perspective = perspective
  }
  public func effectValue(size: CGSize) -> ProjectionTransform {
    let length = (axis.x * axis.x + axis.y * axis.y + axis.z * axis.z).squareRoot()
    guard length > 0 else { return ProjectionTransform() }
    let x = axis.x / length, y = axis.y / length, z = axis.z / length
    let c = CGFloat(cos(angle.radians)), s = CGFloat(sin(angle.radians)), d = 1 - c
    // The rows the turn takes the x, y and z axes to (row vectors).
    let xx = c + x * x * d, xy = y * x * d + z * s, xz = z * x * d - y * s
    let yx = x * y * d - z * s, yy = c + y * y * d, yz = z * y * d + x * s
    let zx = x * z * d + y * s, zy = y * z * d - x * s, zz = c + z * z * d
    let far = -perspective / Swift.max(size.width, size.height, 1)
    let ax = size.width * anchor.x, ay = size.height * anchor.y
    var out = ProjectionTransform()
    (out.m11, out.m12, out.m13) = (xx, xy, xz * far)
    (out.m21, out.m22, out.m23) = (yx, yy, yz * far)
    let ox = -ax * xx - ay * yx - anchorZ * zx, oy = -ax * xy - ay * yy - anchorZ * zy, oz = -ax * xz - ay * yz - anchorZ * zz
    (out.m31, out.m32, out.m33) = (ox, oy, 1 + (oz + anchorZ) * far)
    // Back from the anchor.
    (out.m11, out.m12) = (out.m11 + ax * out.m13, out.m12 + ay * out.m13)
    (out.m21, out.m22) = (out.m21 + ax * out.m23, out.m22 + ay * out.m23)
    (out.m31, out.m32) = (out.m31 + ax * out.m33, out.m32 + ay * out.m33)
    return out
  }
  public typealias AnimatableData = EmptyAnimatableData
  public static func == (a: _Rotation3DEffect, b: _Rotation3DEffect) -> Bool {
    return a.angle == b.angle && a.axis == b.axis && a.anchor == b.anchor && a.anchorZ == b.anchorZ && a.perspective == b.perspective
  }
}
extension View {
  @inlinable public func rotation3DEffect(_ angle: Angle, axis: (x: CGFloat, y: CGFloat, z: CGFloat), anchor: UnitPoint = .center,
                                          anchorZ: CGFloat = 0, perspective: CGFloat = 1) -> some View {
    return modifier(_Rotation3DEffect(angle: angle, axis: axis, anchor: anchor, anchorZ: anchorZ, perspective: perspective))
  }
}
