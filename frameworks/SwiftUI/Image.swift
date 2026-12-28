// Image, with Apple's frozen layout.

import CoreGraphics

@usableFromInline
internal class AnyImageProviderBox: @unchecked Sendable {
  var size: CGSize { return CGSize(width: 16, height: 16) }
  var resizable = false
  var name: String { return "" }
  func isEqual(to other: AnyImageProviderBox) -> Bool { return self === other }
  func copy() -> AnyImageProviderBox { return self }
}

let _symbolDebug = getenv("BITTEN_SYMBOL_DEBUG") != nil

@_silgen_name("bn_draw_symbol")
internal func _bn_draw_symbol(_ c: CGContext, _ name: UnsafePointer<CChar>, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat,
                              _ h: CGFloat, _ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat, _ flipped: Int32)

final class _NamedImageBox: AnyImageProviderBox, @unchecked Sendable {
  let n: String
  let system: Bool
  init(_ n: String, system: Bool) {
    self.n = n
    self.system = system
  }
  override var name: String { return n }
  override func isEqual(to other: AnyImageProviderBox) -> Bool {
    guard let o = other as? _NamedImageBox else { return false }
    return o.n == n && o.system == system && o.resizable == resizable
  }
  override func copy() -> AnyImageProviderBox {
    let c = _NamedImageBox(n, system: system)
    c.resizable = resizable
    return c
  }
}

/// An AppKit image (Image(nsImage:), and asset images found by name).
final class _NSImageBox: AnyImageProviderBox, @unchecked Sendable {
  let image: NSImage
  init(_ image: NSImage) { self.image = image }
  override var size: CGSize { return image.size }
  override func isEqual(to other: AnyImageProviderBox) -> Bool {
    guard let o = other as? _NSImageBox else { return false }
    return o.image === image && o.resizable == resizable
  }
  override func copy() -> AnyImageProviderBox {
    let c = _NSImageBox(image)
    c.resizable = resizable
    return c
  }
}

final class _CGImageBox: AnyImageProviderBox, @unchecked Sendable {
  let image: CGImage
  let scale: CGFloat
  init(_ image: CGImage, scale: CGFloat) {
    self.image = image
    self.scale = scale
  }
  override var size: CGSize {
    return CGSize(width: CGFloat(CGImageGetWidth(image)) / scale, height: CGFloat(CGImageGetHeight(image)) / scale)
  }
  override func copy() -> AnyImageProviderBox {
    let c = _CGImageBox(image, scale: scale)
    c.resizable = resizable
    return c
  }
}

@frozen
public struct Image: Equatable, Sendable {
  @usableFromInline internal var provider: AnyImageProviderBox
  internal init(provider: AnyImageProviderBox) { self.provider = provider }

  public init(_ name: String, bundle: Bundle? = nil) {
    // Asset images come from the bundle's catalog through NSImage (a
    // package's resource bundle has its own catalog).
    let found = MainActor.assumeIsolated { () -> NSImage? in
      if let bundle, bundle != Bundle.main { return bundle.image(forResource: NSImage.Name(name)) }
      return NSImage(named: NSImage.Name(name))
    }
    if let image = found {
      provider = _NSImageBox(image)
    } else {
      provider = _NamedImageBox(name, system: false)
    }
  }
  public init(systemName: String) { provider = _NamedImageBox(systemName, system: true) }
  public init(_ name: String, bundle: Bundle? = nil, label: Text) { self.init(name, bundle: bundle) }
  public init(decorative name: String, bundle: Bundle? = nil) { self.init(name, bundle: bundle) }
  public init(nsImage: NSImage) { provider = _NSImageBox(nsImage) }
  public init(_ cgImage: CGImage, scale: CGFloat, orientation: Orientation = .up, label: Text) {
    provider = _CGImageBox(cgImage, scale: scale)
  }
  public init(decorative cgImage: CGImage, scale: CGFloat, orientation: Orientation = .up) {
    provider = _CGImageBox(cgImage, scale: scale)
  }

  @frozen
  public enum Orientation: UInt8, CaseIterable, Hashable, Sendable {
    case up, upMirrored, down, downMirrored, left, leftMirrored, right, rightMirrored
  }
  public enum ResizingMode: Hashable, Sendable { case tile, stretch }
  public enum TemplateRenderingMode: Hashable, Sendable { case template, original }
  public enum Interpolation: Hashable, Sendable { case none, low, medium, high }
  public enum Scale: Hashable, Sendable { case small, medium, large }

  public func resizable(capInsets: EdgeInsets = EdgeInsets(), resizingMode: ResizingMode = .stretch) -> Image {
    let c = provider.copy()
    c.resizable = true
    return Image(provider: c)
  }
  public func renderingMode(_ mode: TemplateRenderingMode?) -> Image { return self }
  public func interpolation(_ interpolation: Interpolation) -> Image { return self }
  public func antialiased(_ isAntialiased: Bool) -> Image { return self }
  public func symbolRenderingMode(_ mode: SymbolRenderingMode?) -> Image { return self }

  public static func == (a: Image, b: Image) -> Bool { return a.provider === b.provider || a.provider.isEqual(to: b.provider) }
}

public struct SymbolRenderingMode: Hashable, Sendable {
  let id: Int
  public static let monochrome = SymbolRenderingMode(id: 0)
  public static let multicolor = SymbolRenderingMode(id: 1)
  public static let hierarchical = SymbolRenderingMode(id: 2)
  public static let palette = SymbolRenderingMode(id: 3)
}

extension Image: View {
  public typealias Body = Never
  public var body: Never { fatalError("Image has no body") }
  public static func _makeView(view: _GraphValue<Image>, inputs: _ViewInputs) -> _ViewOutputs {
    let image = view.value
    return _ViewOutputs(_ImageNode(provider: image.provider, paint: ForegroundStyle()._paint(in: inputs.environment),
                                   environment: inputs.environment))
  }
}

internal final class _ImageNode: _ViewNode {
  override func hitsContent(_ point: CGPoint) -> Bool { return frame._contains(point) }
  let provider: AnyImageProviderBox
  let paint: _Paint
  init(provider: AnyImageProviderBox, paint: _Paint, environment: EnvironmentValues) {
    self.provider = provider
    self.paint = paint
    super.init(environment: environment)
  }
  var symbolSize: CGFloat {
    let base = (environment.font ?? .body)._size * 1.15
    switch environment.imageScale {
    case .small: return base * 0.8
    case .medium: return base
    case .large: return base * 1.3
    }
  }
  override func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize {
    var s = provider.size
    if provider is _NamedImageBox { s = CGSize(width: symbolSize, height: symbolSize) }
    if provider.resizable {
      return CGSize(width: proposal.width ?? s.width, height: proposal.height ?? s.height)
    }
    return s
  }
  override func draw(_ context: CGContext) {
    if let cg = provider as? _CGImageBox {
      // The context is flipped: draw the image upright.
      CGContextSaveGState(context)
      CGContextTranslateCTM(context, frame._minX, frame._maxY)
      CGContextScaleCTM(context, 1, -1)
      CGContextDrawImage(context, CGRect(_x: 0, y: 0, width: frame._width, height: frame._height), cg.image)
      CGContextRestoreGState(context)
      return
    }
    if let box = provider as? _NSImageBox {
      let image = box.image
      let rect = NSMakeRect(frame._minX, frame._minY, frame._width, frame._height)
      let tint = paint
      MainActor.assumeIsolated {
        let previous = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        CGContextSaveGState(context)
        if image.isTemplate {
          // Templates take the foreground colour: draw, then tint what was drawn.
          CGContextClipToRect(context, rect)
          CGContextBeginTransparencyLayerWithRect(context, rect, nil)
          image.draw(in: rect, from: NSZeroRect, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
          CGContextSetBlendMode(context, .sourceAtop)
          CGContextSetRGBFillColor(context, tint.r, tint.g, tint.b, tint.a)
          CGContextFillRect(context, rect)
          CGContextEndTransparencyLayer(context)
        } else {
          image.draw(in: rect, from: NSZeroRect, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        CGContextRestoreGState(context)
        NSGraphicsContext.current = previous
      }
      return
    }
    if let named = provider as? _NamedImageBox, named.system {
      // Drawn from the symbol's name (AppKitSymbols.m); the context is flipped.
      named.n.withCString {
        _bn_draw_symbol(context, $0, frame._minX, frame._minY, frame._width, frame._height,
                        paint.r, paint.g, paint.b, paint.a, 1)
      }
      return
    }
    // Asset images: a rounded placeholder in the foreground colour.
    if _symbolDebug, let named = provider as? _NamedImageBox {
      fputs("bitten: image \(named.n) not found: placeholder\n", stderr)
    }
    let inset = frame._insetBy(min(frame._width, frame._height) * 0.15)
    paint.with(opacity: 0.6).fill(CGPathCreateWithRoundedRect(inset, inset._width * 0.25, inset._height * 0.25, nil),
                                  in: context)
  }
}
