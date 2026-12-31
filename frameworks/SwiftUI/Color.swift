// Color, with Apple's frozen layout, and Gradient.

import CoreGraphics

@usableFromInline
internal class AnyColorBox: @unchecked Sendable {
  func resolve(in environment: EnvironmentValues) -> Color.Resolved { return Color.Resolved(red: 0, green: 0, blue: 0) }
  func isEqual(to other: AnyColorBox) -> Bool { return self === other }
  /// Hashes what isEqual compares (equal colours hash alike).
  func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
  var description: String { return "Color" }
}

final class _RGBColorBox: AnyColorBox, @unchecked Sendable {
  let color: Color.Resolved
  let name: String?
  init(_ c: Color.Resolved, name: String? = nil) {
    color = c
    self.name = name
  }
  override func resolve(in environment: EnvironmentValues) -> Color.Resolved { return color }
  override func isEqual(to other: AnyColorBox) -> Bool {
    guard let o = other as? _RGBColorBox else { return false }
    return o.color == color
  }
  override func hash(into hasher: inout Hasher) { hasher.combine(color) }
  override var description: String { return name ?? "#\(color)" }
}

/// Colours that depend on the environment (primary and secondary follow the
/// colour scheme).
final class _DynamicColorBox: AnyColorBox, @unchecked Sendable {
  let light: Color.Resolved, dark: Color.Resolved
  let name: String
  init(_ name: String, light: Color.Resolved, dark: Color.Resolved) {
    self.name = name
    self.light = light
    self.dark = dark
  }
  override func resolve(in environment: EnvironmentValues) -> Color.Resolved {
    // (On a selected row's highlight, what reads on dark.)
    return environment.colorScheme == .dark || environment.backgroundProminence == .increased ? dark : light
  }
  override func isEqual(to other: AnyColorBox) -> Bool { return (other as? _DynamicColorBox)?.name == name }
  override func hash(into hasher: inout Hasher) { hasher.combine(name) }
  override var description: String { return name }
}

final class _OpacityColorBox: AnyColorBox, @unchecked Sendable {
  let base: Color, opacity: Double
  init(_ base: Color, _ opacity: Double) {
    self.base = base
    self.opacity = opacity
  }
  override func resolve(in environment: EnvironmentValues) -> Color.Resolved {
    var r = base.provider.resolve(in: environment)
    r.opacity *= Float(opacity)
    return r
  }
  override func isEqual(to other: AnyColorBox) -> Bool {
    guard let o = other as? _OpacityColorBox else { return false }
    return o.base == base && o.opacity == opacity
  }
  override func hash(into hasher: inout Hasher) {
    hasher.combine(base)
    hasher.combine(opacity)
  }
  override var description: String { return "\(opacity * 100)% \(base)" }
}

final class _NSColorBox: AnyColorBox, @unchecked Sendable {
  let color: NSColor
  init(_ c: NSColor) { color = c }
  override func resolve(in environment: EnvironmentValues) -> Color.Resolved {
    return Color.Resolved(cgColor: color.cgColor)
  }
  /// The same colour object, or one equal to it (NSColor's isEqual:).
  override func isEqual(to other: AnyColorBox) -> Bool {
    guard let o = other as? _NSColorBox else { return false }
    return o.color === color || o.color.isEqual(color)
  }
  override func hash(into hasher: inout Hasher) { hasher.combine(color.hash) }
  override var description: String { return "\(color)" }
}

@frozen
public struct Color: Hashable, CustomStringConvertible, Sendable {
  @usableFromInline internal var provider: AnyColorBox
  internal init(box: AnyColorBox) { provider = box }

  public enum RGBColorSpace: Hashable, Sendable {
    case sRGB
    case sRGBLinear
    case displayP3
  }

  @frozen
  public struct Resolved: Hashable, Sendable {
    public var linearRed: Float
    public var linearGreen: Float
    public var linearBlue: Float
    public var opacity: Float

    static func toLinear(_ c: Float) -> Float {
      return c <= 0.04045 ? c / 12.92 : Float(Foundation.pow(Double((c + 0.055) / 1.055), 2.4))
    }
    static func toSRGB(_ c: Float) -> Float {
      return c <= 0.0031308 ? c * 12.92 : 1.055 * Float(Foundation.pow(Double(c), 1 / 2.4)) - 0.055
    }
    public init(colorSpace: RGBColorSpace = .sRGB, red: Float, green: Float, blue: Float, opacity: Float = 1) {
      if colorSpace == .sRGBLinear {
        linearRed = red
        linearGreen = green
        linearBlue = blue
      } else {
        linearRed = Color.Resolved.toLinear(red)
        linearGreen = Color.Resolved.toLinear(green)
        linearBlue = Color.Resolved.toLinear(blue)
      }
      self.opacity = opacity
    }
    internal init(cgColor: CGColor) {
      let n = CGColorGetNumberOfComponents(cgColor)
      guard let c = CGColorGetComponents(cgColor), n > 0 else {
        self.init(red: 0, green: 0, blue: 0)
        return
      }
      if n >= 3 {
        self.init(red: Float(c[0]), green: Float(c[1]), blue: Float(c[2]), opacity: Float(CGColorGetAlpha(cgColor)))
      } else {
        self.init(red: Float(c[0]), green: Float(c[0]), blue: Float(c[0]), opacity: Float(CGColorGetAlpha(cgColor)))
      }
    }
    public var red: Float {
      get { return Color.Resolved.toSRGB(linearRed) }
      set { linearRed = Color.Resolved.toLinear(newValue) }
    }
    public var green: Float {
      get { return Color.Resolved.toSRGB(linearGreen) }
      set { linearGreen = Color.Resolved.toLinear(newValue) }
    }
    public var blue: Float {
      get { return Color.Resolved.toSRGB(linearBlue) }
      set { linearBlue = Color.Resolved.toLinear(newValue) }
    }
    public var cgColor: CGColor {
      return CGColorCreateSRGB(CGFloat(red), CGFloat(green), CGFloat(blue), CGFloat(opacity))
    }
    internal var paint: _Paint {
      return _Paint(r: CGFloat(red), g: CGFloat(green), b: CGFloat(blue), a: CGFloat(opacity))
    }
  }

  public init(_ colorSpace: RGBColorSpace = .sRGB, red: Double, green: Double, blue: Double, opacity: Double = 1) {
    provider = _RGBColorBox(Resolved(colorSpace: colorSpace, red: Float(red), green: Float(green), blue: Float(blue),
                                     opacity: Float(opacity)))
  }
  public init(_ colorSpace: RGBColorSpace = .sRGB, white: Double, opacity: Double = 1) {
    self.init(colorSpace, red: white, green: white, blue: white, opacity: opacity)
  }
  public init(hue: Double, saturation: Double, brightness: Double, opacity: Double = 1) {
    let h = (hue - Foundation.floor(hue)) * 6, i = Int(h), f = h - Double(i)
    let p = brightness * (1 - saturation), q = brightness * (1 - saturation * f), t = brightness * (1 - saturation * (1 - f))
    let rgb: (Double, Double, Double)
    switch i % 6 {
    case 0: rgb = (brightness, t, p)
    case 1: rgb = (q, brightness, p)
    case 2: rgb = (p, brightness, t)
    case 3: rgb = (p, q, brightness)
    case 4: rgb = (t, p, brightness)
    default: rgb = (brightness, p, q)
    }
    self.init(.sRGB, red: rgb.0, green: rgb.1, blue: rgb.2, opacity: opacity)
  }
  public init(_ resolved: Resolved) { provider = _RGBColorBox(resolved) }
  public init(nsColor: NSColor) { provider = _NSColorBox(nsColor) }
  public init(_ nsColor: NSColor) { self.init(nsColor: nsColor) }
  public init(cgColor: CGColor) { provider = _RGBColorBox(Resolved(cgColor: cgColor)) }
  /// A named colour from the asset catalogue; without one, a neutral grey.
  public init(_ name: String, bundle: Bundle? = nil) {
    provider = _RGBColorBox(Resolved(red: 0.5, green: 0.5, blue: 0.5), name: name)
  }

  public func resolve(in environment: EnvironmentValues) -> Resolved { return provider.resolve(in: environment) }
  public func opacity(_ opacity: Double) -> Color { return Color(box: _OpacityColorBox(self, opacity)) }
  public func mix(with other: Color, by fraction: Double, in colorSpace: Gradient.ColorSpace = .perceptual) -> Color {
    return Color(box: _MixColorBox(self, other, fraction))
  }
  public var cgColor: CGColor? { return provider.resolve(in: EnvironmentValues()).cgColor }

  public static func == (a: Color, b: Color) -> Bool { return a.provider === b.provider || a.provider.isEqual(to: b.provider) }
  public func hash(into hasher: inout Hasher) { provider.hash(into: &hasher) }
  public var description: String { return provider.description }

  static func named(_ n: String, _ r: Float, _ g: Float, _ b: Float, _ a: Float = 1) -> Color {
    return Color(box: _RGBColorBox(Resolved(red: r, green: g, blue: b, opacity: a), name: n))
  }
  public static let black = Color.named("black", 0, 0, 0)
  public static let white = Color.named("white", 1, 1, 1)
  public static let gray = Color.named("gray", 0.557, 0.557, 0.576)
  public static let red = Color.named("red", 1, 0.231, 0.188)
  public static let orange = Color.named("orange", 1, 0.584, 0)
  public static let yellow = Color.named("yellow", 1, 0.8, 0)
  public static let green = Color.named("green", 0.204, 0.78, 0.349)
  public static let mint = Color.named("mint", 0, 0.78, 0.745)
  public static let teal = Color.named("teal", 0.188, 0.69, 0.78)
  public static let cyan = Color.named("cyan", 0.196, 0.678, 0.902)
  public static let blue = Color.named("blue", 0, 0.478, 1)
  public static let indigo = Color.named("indigo", 0.345, 0.337, 0.839)
  public static let purple = Color.named("purple", 0.686, 0.322, 0.871)
  public static let pink = Color.named("pink", 1, 0.176, 0.333)
  public static let brown = Color.named("brown", 0.635, 0.518, 0.369)
  public static let clear = Color.named("clear", 0, 0, 0, 0)
  public static let primary = Color(box: _DynamicColorBox("primary", light: Resolved(red: 0, green: 0, blue: 0, opacity: 0.85),
                                                          dark: Resolved(red: 1, green: 1, blue: 1, opacity: 0.85)))
  public static let secondary = Color(box: _DynamicColorBox("secondary", light: Resolved(red: 0, green: 0, blue: 0, opacity: 0.5),
                                                            dark: Resolved(red: 1, green: 1, blue: 1, opacity: 0.55)))
  public static var accentColor: Color { return .blue }
  static let _windowBackground = Color(box: _DynamicColorBox("windowBackground", light: Resolved(red: 0.925, green: 0.925, blue: 0.925),
                                                             dark: Resolved(red: 0.196, green: 0.196, blue: 0.196)))
  static let _controlBackground = Color(box: _DynamicColorBox("controlBackground", light: Resolved(red: 1, green: 1, blue: 1),
                                                              dark: Resolved(red: 0.37, green: 0.37, blue: 0.37)))
}

final class _MixColorBox: AnyColorBox, @unchecked Sendable {
  let a: Color, b: Color, t: Double
  init(_ a: Color, _ b: Color, _ t: Double) {
    self.a = a
    self.b = b
    self.t = t
  }
  override func resolve(in environment: EnvironmentValues) -> Color.Resolved {
    let x = a.provider.resolve(in: environment), y = b.provider.resolve(in: environment)
    let f = Float(t)
    return Color.Resolved(colorSpace: .sRGBLinear, red: x.linearRed + (y.linearRed - x.linearRed) * f,
                          green: x.linearGreen + (y.linearGreen - x.linearGreen) * f,
                          blue: x.linearBlue + (y.linearBlue - x.linearBlue) * f,
                          opacity: x.opacity + (y.opacity - x.opacity) * f)
  }
  override func isEqual(to other: AnyColorBox) -> Bool {
    guard let o = other as? _MixColorBox else { return false }
    return o.a == a && o.b == b && o.t == t
  }
  override func hash(into hasher: inout Hasher) {
    hasher.combine(a)
    hasher.combine(b)
    hasher.combine(t)
  }
  override var description: String { return "\(a) mixed with \(b) by \(t)" }
}

extension Color: ShapeStyle {
  public func _apply(to shape: inout _ShapeStyle_Shape) {
    shape.paint = provider.resolve(in: shape.environment).paint
  }
}
extension Color.Resolved: ShapeStyle {
  public func _apply(to shape: inout _ShapeStyle_Shape) { shape.paint = paint }
  public typealias Resolved = Never
}

extension Color: View {
  public typealias Body = Never
  public var body: Never { fatalError("Color has no body") }
  public static func _makeView(view: _GraphValue<Color>, inputs: _ViewInputs) -> _ViewOutputs {
    let c = view.value
    return _ShapeView<Rectangle, Color>._makeView(view: _GraphValue({ _ShapeView(shape: Rectangle(), style: c) }),
                                                  inputs: inputs)
  }
}

extension NSColor {
  public convenience init(_ color: Color) {
    let r = color.resolve(in: EnvironmentValues())
    self.init(srgbRed: CGFloat(r.red), green: CGFloat(r.green), blue: CGFloat(r.blue), alpha: CGFloat(r.opacity))
  }
}

public enum ColorScheme: Hashable, CaseIterable, Sendable {
  case light
  case dark
}

// MARK: - gradients

@frozen
public struct Gradient: Hashable, Sendable {
  @frozen
  public struct Stop: Hashable, Sendable {
    public var color: Color
    public var location: CGFloat
    public init(color: Color, location: CGFloat) {
      self.color = color
      self.location = location
    }
  }
  public var stops: [Stop]
  public init(stops: [Stop]) { self.stops = stops }
  public init(colors: [Color]) {
    let n = colors.count
    stops = colors.enumerated().map { Stop(color: $0.element, location: n > 1 ? CGFloat($0.offset) / CGFloat(n - 1) : 0) }
  }

  public struct ColorSpace: Hashable, Sendable {
    let id: Int
    public static let device = ColorSpace(id: 0)
    public static let perceptual = ColorSpace(id: 1)
  }
}
