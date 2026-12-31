// Font, with Apple's frozen layout.

import CoreGraphics
import CoreText

@usableFromInline
internal class AnyFontBox: @unchecked Sendable {
  var size: CGFloat { return 13 }
  var weight: Font.Weight { return .regular }
  var design: Font.Design { return .default }
  var italic: Bool { return false }
  func isEqual(to other: AnyFontBox) -> Bool { return self === other }
}

final class _FontBox: AnyFontBox, @unchecked Sendable {
  let s: CGFloat, w: Font.Weight, d: Font.Design, i: Bool
  init(size: CGFloat, weight: Font.Weight, design: Font.Design, italic: Bool = false) {
    s = size
    w = weight
    d = design
    i = italic
  }
  override var size: CGFloat { return s }
  override var weight: Font.Weight { return w }
  override var design: Font.Design { return d }
  override var italic: Bool { return i }
  override func isEqual(to other: AnyFontBox) -> Bool {
    guard let o = other as? _FontBox else { return false }
    return o.s == s && o.w == w && o.d == d && o.i == i
  }
}

@frozen
public struct Font: Hashable, Sendable {
  @usableFromInline internal let provider: AnyFontBox
  internal init(provider: AnyFontBox) { self.provider = provider }

  @frozen
  public struct Weight: Hashable, Sendable {
    @usableFromInline internal var value: CGFloat
    @usableFromInline internal init(value: CGFloat) { self.value = value }
    public static let ultraLight = Weight(value: -0.8)
    public static let thin = Weight(value: -0.6)
    public static let light = Weight(value: -0.4)
    public static let regular = Weight(value: 0)
    public static let medium = Weight(value: 0.23)
    public static let semibold = Weight(value: 0.3)
    public static let bold = Weight(value: 0.4)
    public static let heavy = Weight(value: 0.56)
    public static let black = Weight(value: 0.62)
  }

  public enum Design: Hashable, Sendable {
    case `default`
    case serif
    case rounded
    case monospaced
  }

  public enum TextStyle: Hashable, CaseIterable, Sendable {
    case largeTitle, title, title2, title3, headline, subheadline, body, callout, footnote, caption, caption2
    /// macOS point sizes.
    var size: CGFloat {
      switch self {
      case .largeTitle: return 26
      case .title: return 22
      case .title2: return 17
      case .title3: return 15
      case .headline, .body: return 13
      case .subheadline: return 11
      case .callout: return 12
      case .footnote, .caption, .caption2: return 10
      }
    }
    var weight: Weight { return self == .headline ? .bold : .regular }
  }

  public static func system(_ style: TextStyle, design: Design? = nil, weight: Weight? = nil) -> Font {
    return Font(provider: _FontBox(size: style.size, weight: weight ?? style.weight, design: design ?? .default))
  }
  @_disfavoredOverload
  public static func system(_ style: TextStyle, design: Design = .default) -> Font {
    return system(style, design: design, weight: nil)
  }
  public static func system(size: CGFloat, weight: Weight? = nil, design: Design? = nil) -> Font {
    return Font(provider: _FontBox(size: size, weight: weight ?? .regular, design: design ?? .default))
  }
  @_disfavoredOverload
  public static func system(size: CGFloat, weight: Weight = .regular, design: Design = .default) -> Font {
    return system(size: size, weight: Optional(weight), design: Optional(design))
  }
  public static func custom(_ name: String, size: CGFloat) -> Font {
    return Font(provider: _FontBox(size: size, weight: .regular, design: .default))
  }
  public static func custom(_ name: String, size: CGFloat, relativeTo textStyle: TextStyle) -> Font {
    return custom(name, size: size)
  }
  public static func custom(_ name: String, fixedSize: CGFloat) -> Font { return custom(name, size: fixedSize) }
  public init(_ font: CTFont) {
    provider = _FontBox(size: CTFontGetSize(font), weight: .regular, design: .default)
  }
  public init(_ font: NSFont) {
    provider = _FontBox(size: font.pointSize, weight: .regular, design: .default)
  }

  public static let largeTitle = Font.system(.largeTitle)
  public static let title = Font.system(.title)
  public static let title2 = Font.system(.title2)
  public static let title3 = Font.system(.title3)
  public static let headline = Font.system(.headline)
  public static let subheadline = Font.system(.subheadline)
  public static let body = Font.system(.body)
  public static let callout = Font.system(.callout)
  public static let footnote = Font.system(.footnote)
  public static let caption = Font.system(.caption)
  public static let caption2 = Font.system(.caption2)

  private func with(size: CGFloat? = nil, weight: Weight? = nil, design: Design? = nil, italic: Bool? = nil) -> Font {
    let p = provider
    return Font(provider: _FontBox(size: size ?? p.size, weight: weight ?? p.weight, design: design ?? p.design,
                                   italic: italic ?? p.italic))
  }
  public func weight(_ weight: Weight) -> Font { return with(weight: weight) }
  public func bold() -> Font { return with(weight: .bold) }
  public func italic() -> Font { return with(italic: true) }
  public func monospaced() -> Font { return with(design: .monospaced) }
  public func monospacedDigit() -> Font { return self }
  public func smallCaps() -> Font { return self }
  public func leading(_ leading: Font.Leading) -> Font { return self }
  public enum Leading: Hashable, Sendable { case standard, tight, loose }

  public static func == (a: Font, b: Font) -> Bool { return a.provider === b.provider || a.provider.isEqual(to: b.provider) }
  public func hash(into hasher: inout Hasher) {
    hasher.combine(provider.size)
    hasher.combine(provider.weight)
  }
  internal var _size: CGFloat { return provider.size }
  internal func _scaled(_ scale: CGFloat) -> Font { return with(size: provider.size * scale) }
}
