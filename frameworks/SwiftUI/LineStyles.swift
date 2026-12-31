// Lines under and through text: Text.LineStyle, the modifiers that set it
// for a view, and the attributes of attributed strings.

import AppKit
import CoreGraphics

extension Text {
  public struct LineStyle: Hashable, Sendable {
    public struct Pattern: Sendable, Hashable {
      /// How long the line's strokes and the gaps after them are, in turn.
      let lengths: [CGFloat]
      public static let solid = Pattern(lengths: [])
      public static let dot = Pattern(lengths: [2, 2])
      public static let dash = Pattern(lengths: [6, 3])
      public static let dashDot = Pattern(lengths: [6, 3, 2, 3])
      public static let dashDotDot = Pattern(lengths: [6, 3, 2, 3, 2, 3])
    }
    let pattern: Pattern
    let color: Color?
    public init(pattern: Pattern = .solid, color: Color? = nil) {
      self.pattern = pattern
      self.color = color
    }
    /// The same line as AppKit's style, or nil for none.
    public init?(nsUnderlineStyle: NSUnderlineStyle) {
      if nsUnderlineStyle.isEmpty { return nil }
      switch nsUnderlineStyle.rawValue & 0x700 {
      case 0x100: self.init(pattern: .dot)
      case 0x200: self.init(pattern: .dash)
      case 0x300: self.init(pattern: .dashDot)
      case 0x400: self.init(pattern: .dashDotDot)
      default: self.init()
      }
    }
    public static let single = LineStyle()
    func _line(in environment: EnvironmentValues) -> _TextLine {
      return _TextLine(lengths: pattern.lengths, paint: color?.resolve(in: environment).paint)
    }
  }
}

/// A line as it is drawn: without a paint, in the text's own.
struct _TextLine {
  let lengths: [CGFloat]
  let paint: _Paint?
  func draw(from p: CGPoint, width: CGFloat, _ text: _Paint, in context: CGContext) {
    let paint = self.paint ?? text
    if lengths.isEmpty { return paint.fill(CGPathCreateWithRect(CGRect(_x: p.x, y: p.y, width: width, height: 1), nil), in: context) }
    var x: CGFloat = 0, i = 0
    while x < width {
      let n = lengths[i % lengths.count]
      if i % 2 == 0 { paint.fill(CGPathCreateWithRect(CGRect(_x: p.x + x, y: p.y, width: Swift.min(n, width - x), height: 1), nil), in: context) }
      x += n
      i += 1
    }
  }
}
extension _TextRun {
  func width(_ part: Substring) -> CGFloat {
    if let image { return image.measure(.unspecified).width + tracking }
    return _TextRenderer.width(String(part), font: font, tracking: tracking)
  }
}

struct _UnderlineKey: EnvironmentKey { static let defaultValue: Text.LineStyle? = nil }
struct _StrikethroughKey: EnvironmentKey { static let defaultValue: Text.LineStyle? = nil }
extension EnvironmentValues {
  internal var _underline: Text.LineStyle? {
    get { return self[_UnderlineKey.self] }
    set { self[_UnderlineKey.self] = newValue }
  }
  internal var _strikethrough: Text.LineStyle? {
    get { return self[_StrikethroughKey.self] }
    set { self[_StrikethroughKey.self] = newValue }
  }
}
extension View {
  public func underline(_ isActive: Bool = true, pattern: Text.LineStyle.Pattern = .solid, color: Color? = nil) -> some View {
    return environment(\._underline, isActive ? Text.LineStyle(pattern: pattern, color: color) : nil)
  }
  public func strikethrough(_ isActive: Bool = true, pattern: Text.LineStyle.Pattern = .solid, color: Color? = nil) -> some View {
    return environment(\._strikethrough, isActive ? Text.LineStyle(pattern: pattern, color: color) : nil)
  }
}

extension AttributeScopes.SwiftUIAttributes {
  public enum StrikethroughStyleAttribute: AttributedStringKey {
    public typealias Value = Text.LineStyle
    public static var name: String { return "SwiftUI.StrikethroughStyle" }
  }
  public enum UnderlineStyleAttribute: AttributedStringKey {
    public typealias Value = Text.LineStyle
    public static var name: String { return "SwiftUI.UnderlineStyle" }
  }
  public enum KerningAttribute: AttributedStringKey {
    public typealias Value = CGFloat
    public static var name: String { return "SwiftUI.Kern" }
  }
  public enum TrackingAttribute: AttributedStringKey {
    public typealias Value = CGFloat
    public static var name: String { return "SwiftUI.Tracking" }
  }
  public enum BaselineOffsetAttribute: AttributedStringKey {
    public typealias Value = CGFloat
    public static var name: String { return "SwiftUI.BaselineOffset" }
  }
}
