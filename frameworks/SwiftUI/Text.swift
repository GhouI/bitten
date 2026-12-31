// Text and LocalizedStringKey. Text keeps Apple's frozen layout.

import CoreGraphics

@usableFromInline
internal class AnyTextStorage: @unchecked Sendable {
  func resolve() -> String { return "" }
  func isEqual(to other: AnyTextStorage) -> Bool { return self === other }
}
final class _ConcatenatedTextStorage: AnyTextStorage, @unchecked Sendable {
  let first: Text, second: Text
  init(_ a: Text, _ b: Text) {
    first = a
    second = b
  }
  override func resolve() -> String { return first._string + second._string }
  override func isEqual(to other: AnyTextStorage) -> Bool {
    guard let o = other as? _ConcatenatedTextStorage else { return false }
    return o === self || (o.first == first && o.second == second)
  }
}
final class _LocalizedTextStorage: AnyTextStorage, @unchecked Sendable {
  let key: LocalizedStringKey, table: String?, bundle: Bundle?
  init(_ key: LocalizedStringKey, table: String?, bundle: Bundle?) {
    self.key = key
    self.table = table
    self.bundle = bundle
  }
  private var translation: String { return (bundle ?? Bundle.main).localizedString(forKey: key.key, value: key.key, table: table) }
  /// The localized text before Markdown is read.
  var source: String { return key.format(translation) }
  /// Its parts, when texts are among its values.
  var pieces: [LocalizedStringKey.FormatArgument.Content] { return key.pieces(translation) }
  /// Its inline Markdown, as SwiftUI reads a string key's ("**bold**",
  /// "`code`", links): only a key without interpolated values, so a value
  /// shown in it (a file name like "__init__.py") stays as it is.
  var markdown: AttributedString? {
    guard key.arguments.isEmpty, _TextMarkdown.mayHaveMarkup(key.key) else { return nil }
    return _TextMarkdown.parse(source)
  }
  override func resolve() -> String {
    if let m = markdown { return String(m.characters) }
    return source
  }
  override func isEqual(to other: AnyTextStorage) -> Bool {
    guard let o = other as? _LocalizedTextStorage else { return false }
    return o === self || (o.key == key && o.table == table && o.bundle === bundle)
  }
}
/// Text drawn from an AttributedString.
final class _AttributedTextStorage: AnyTextStorage, @unchecked Sendable {
  let content: AttributedString
  init(_ content: AttributedString) { self.content = content }
  override func resolve() -> String { return String(content.characters) }
  override func isEqual(to other: AnyTextStorage) -> Bool {
    return (other as? _AttributedTextStorage).map { $0.content == content } ?? false
  }
}
/// Inline Markdown in string keys, parsed once per string.
enum _TextMarkdown {
  nonisolated(unsafe) static var cache: [String: AttributedString] = [:]
  static func mayHaveMarkup(_ s: String) -> Bool {
    return s.contains { $0 == "*" || $0 == "_" || $0 == "`" || $0 == "~" || $0 == "[" || $0 == "\\" || $0 == "<" }
  }
  static func parse(_ s: String) -> AttributedString? {
    if let m = cache[s] { return m }
    let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
    guard let m = try? AttributedString(markdown: s, options: options) else { return nil }
    if cache.count > 4096 { cache.removeAll() }
    cache[s] = m
    return m
  }
}
/// An image among a text's characters.
final class _ImageTextStorage: AnyTextStorage, @unchecked Sendable {
  let image: Image
  init(_ image: Image) { self.image = image }
  override func isEqual(to other: AnyTextStorage) -> Bool { return (other as? _ImageTextStorage)?.image == image }
}
/// One styled stretch of a text's characters.
internal struct _TextRun {
  var count: Int
  var font: Font
  var paint: _Paint?
  var strikethrough: _TextLine?
  var underline: _TextLine?
  /// The image drawn for the run's one character.
  var image: _ViewNode?
  /// Points added after each character, and what the characters are raised by.
  var tracking: CGFloat = 0
  var raised: CGFloat = 0
}
@usableFromInline
internal class AnyTextModifier: @unchecked Sendable {}
/// Strikethrough or underline, or nil for none.
internal final class _TextDecorationModifier: AnyTextModifier, @unchecked Sendable {
  let underline: Bool
  let line: Text.LineStyle?
  init(underline: Bool, line: Text.LineStyle?) {
    self.underline = underline
    self.line = line
  }
}
/// A foreground style that is not a plain colour (`.secondary`, a gradient
/// as its colour...): resolved where the text is, against its environment.
internal final class _TextStyleModifier: AnyTextModifier, @unchecked Sendable {
  let style: AnyShapeStyle
  init(_ style: AnyShapeStyle) { self.style = style }
}

@frozen
public struct Text: Equatable, Sendable {
  @usableFromInline @frozen
  internal enum Storage: Equatable, @unchecked Sendable {
    case verbatim(String)
    case anyTextStorage(AnyTextStorage)
    @usableFromInline static func == (a: Storage, b: Storage) -> Bool {
      switch (a, b) {
      case (.verbatim(let x), .verbatim(let y)): return x == y
      case (.anyTextStorage(let x), .anyTextStorage(let y)): return x.isEqual(to: y)
      default: return false
      }
    }
  }
  @usableFromInline @frozen
  internal enum Modifier: Equatable, @unchecked Sendable {
    case color(Color?)
    case font(Font?)
    case italic
    case weight(Font.Weight?)
    case kerning(CGFloat)
    case tracking(CGFloat)
    case baseline(CGFloat)
    case rounded
    case anyTextModifier(AnyTextModifier)
    @usableFromInline static func == (a: Modifier, b: Modifier) -> Bool {
      switch (a, b) {
      case (.color(let x), .color(let y)): return x == y
      case (.font(let x), .font(let y)): return x == y
      case (.italic, .italic), (.rounded, .rounded): return true
      case (.weight(let x), .weight(let y)): return x == y
      case (.kerning(let x), .kerning(let y)), (.tracking(let x), .tracking(let y)), (.baseline(let x), .baseline(let y)):
        return x == y
      case (.anyTextModifier(let x), .anyTextModifier(let y)): return x === y
      default: return false
      }
    }
  }
  @usableFromInline internal var storage: Storage
  @usableFromInline internal var modifiers: [Modifier] = [Modifier]()

  public init(verbatim content: String) { storage = .verbatim(content) }
  @_disfavoredOverload
  public init(_ resource: LocalizedStringResource) { self.init(verbatim: resource.description) }
  public init<F: FormatStyle>(_ input: F.FormatInput, format: F) where F.FormatInput: Equatable, F.FormatOutput == String {
    self.init(verbatim: format.format(input))
  }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ content: S) { storage = .verbatim(String(content)) }
  public init(_ key: LocalizedStringKey, tableName: String? = nil, bundle: Bundle? = nil, comment: StaticString? = nil) {
    storage = .anyTextStorage(_LocalizedTextStorage(key, table: tableName, bundle: bundle))
  }
  public init(_ image: Image) { storage = .anyTextStorage(_ImageTextStorage(image)) }
  public init(_ date: Date, style: DateStyle) { storage = .verbatim(style.format(date)) }
  /// The attributed string's text, its runs styled (bold, italic, code,
  /// strikethrough, links in the accent colour).
  @_disfavoredOverload
  public init(_ attributedContent: AttributedString) { storage = .anyTextStorage(_AttributedTextStorage(attributedContent)) }

  public struct DateStyle: Sendable {
    let format: @Sendable (Date) -> String
    public static let time = DateStyle { d in d.description }
    public static let date = DateStyle { d in d.description }
    public static let relative = DateStyle { d in "\(Int(-d.timeIntervalSinceNow)) s" }
    public static let offset = relative
    public static let timer = relative
  }

  public enum TruncationMode: Hashable, Sendable {
    case head, tail, middle
  }
  public enum Case: Hashable, Sendable {
    case uppercase, lowercase
  }

  internal var _string: String {
    switch storage {
    case .verbatim(let s): return s
    case .anyTextStorage(let s): return s.resolve()
    }
  }

  private func adding(_ m: Modifier) -> Text {
    var t = self
    t.modifiers.append(m)
    return t
  }
  public func foregroundColor(_ color: Color?) -> Text { return adding(.color(color)) }
  public func foregroundStyle<S: ShapeStyle>(_ style: S) -> Text {
    if let c = style as? Color { return adding(.color(c)) }
    return adding(.anyTextModifier(_TextStyleModifier(AnyShapeStyle(style))))
  }
  public func font(_ font: Font?) -> Text { return adding(.font(font)) }
  public func fontWeight(_ weight: Font.Weight?) -> Text { return adding(.weight(weight)) }
  public func bold() -> Text { return adding(.weight(.bold)) }
  public func bold(_ isActive: Bool) -> Text { return isActive ? bold() : self }
  public func italic() -> Text { return adding(.italic) }
  public func italic(_ isActive: Bool) -> Text { return isActive ? italic() : self }
  public func monospaced(_ isActive: Bool = true) -> Text { return isActive ? adding(.font(.body.monospaced())) : self }
  public func monospacedDigit() -> Text { return self }
  public func kerning(_ kerning: CGFloat) -> Text { return adding(.kerning(kerning)) }
  public func tracking(_ tracking: CGFloat) -> Text { return adding(.tracking(tracking)) }
  public func baselineOffset(_ offset: CGFloat) -> Text { return adding(.baseline(offset)) }
  public func underline(_ isActive: Bool = true, color: Color? = nil) -> Text {
    return underline(isActive, pattern: .solid, color: color)
  }
  public func strikethrough(_ isActive: Bool = true, color: Color? = nil) -> Text {
    return strikethrough(isActive, pattern: .solid, color: color)
  }
  public func underline(_ isActive: Bool = true, pattern: LineStyle.Pattern, color: Color? = nil) -> Text {
    return adding(.anyTextModifier(_TextDecorationModifier(underline: true, line: isActive ? LineStyle(pattern: pattern, color: color) : nil)))
  }
  public func strikethrough(_ isActive: Bool = true, pattern: LineStyle.Pattern, color: Color? = nil) -> Text {
    return adding(.anyTextModifier(_TextDecorationModifier(underline: false, line: isActive ? LineStyle(pattern: pattern, color: color) : nil)))
  }
  public func textCase(_ c: Case?) -> Text {
    switch c {
    case .uppercase?: return Text(verbatim: _string.uppercased())._with(modifiers)
    case .lowercase?: return Text(verbatim: _string.lowercased())._with(modifiers)
    case nil: return self
    }
  }
  public func accessibilityLabel(_ label: LocalizedStringKey) -> Text { return self }
  public func accessibilityLabel<S: StringProtocol>(_ label: S) -> Text { return self }
  private func _with(_ m: [Modifier]) -> Text {
    var t = self
    t.modifiers = m
    return t
  }

  public static func + (a: Text, b: Text) -> Text {
    return Text(storage: .anyTextStorage(_ConcatenatedTextStorage(a, b)))
  }
  private init(storage: Storage) { self.storage = storage }

  /// The text's styled runs when it has more than one style (concatenated
  /// texts, Markdown, an AttributedString, a decoration); nil otherwise.
  internal func _styledRuns(in environment: EnvironmentValues) -> (string: String, runs: [_TextRun])? {
    let r = _resolvedText(in: environment)
    return r.runs.map { (r.string, $0) }
  }
  /// The text's string (localized and its Markdown read once) and, when
  /// it has more than one style, its runs.
  internal func _resolvedText(in environment: EnvironmentValues) -> (string: String, runs: [_TextRun]?) {
    var parts: [(String, _TextRun)] = []
    // whether any part is styled by Markdown, an AttributedString or a decoration
    var rich = false
    func collect(_ t: Text, _ base: _TextRun) {
      var style = base
      for m in t.modifiers {
        switch m {
        case .font(let f?): style.font = f._changed(environment._fontChanges)
        case .weight(let w?): style.font = style.font.weight(w)
        case .italic: style.font = style.font.italic()
        case .color(let c?): style.paint = c.resolve(in: environment).paint
        case .kerning(let x), .tracking(let x): style.tracking = x
        case .baseline(let x): style.raised = x
        case .anyTextModifier(let m as _TextStyleModifier): style.paint = m.style._paint(in: environment)
        case .anyTextModifier(let d as _TextDecorationModifier):
          if d.underline { style.underline = d.line?._line(in: environment) } else { style.strikethrough = d.line?._line(in: environment) }
        default: break
        }
      }
      switch t.storage {
      case .verbatim(let s): parts.append((s, style))
      case .anyTextStorage(let c as _ConcatenatedTextStorage):
        collect(c.first, style)
        collect(c.second, style)
      case .anyTextStorage(let l as _LocalizedTextStorage):
        if let m = l.markdown {
          attributed(m, style)
        } else if l.key.hasTexts {
          rich = true
          for piece in l.pieces {
            switch piece {
            case .string(let s): parts.append((s, style))
            case .text(let t): collect(t, style)
            }
          }
        } else { parts.append((l.source, style)) }
      case .anyTextStorage(let i as _ImageTextStorage):
        rich = true
        var e = environment
        e.font = style.font
        e._fontChanges = _FontChanges()
        style.image = _ImageNode(provider: i.image.provider, paint: style.paint ?? ForegroundStyle()._paint(in: environment), environment: e)
        parts.append(("\u{FFFC}", style))
      case .anyTextStorage(let a as _AttributedTextStorage): attributed(a.content, style)
      case .anyTextStorage(let other): parts.append((other.resolve(), style))
      }
    }
    func attributed(_ a: AttributedString, _ style: _TextRun) {
      rich = true
      for run in a.runs {
        var r = style
        if let i = run.inlinePresentationIntent {
          if i.contains(.stronglyEmphasized) { r.font = r.font.weight(.bold) }
          if i.contains(.emphasized) { r.font = r.font.italic() }
          if i.contains(.code) { r.font = r.font.monospaced() }
          if i.contains(.strikethrough) { r.strikethrough = Text.LineStyle.single._line(in: environment) }
        }
        if run.link != nil { r.paint = Color.accentColor.resolve(in: environment).paint }
        if let f = run[AttributeScopes.SwiftUIAttributes.FontAttribute.self] { r.font = f._changed(environment._fontChanges) }
        if let l = run[AttributeScopes.SwiftUIAttributes.UnderlineStyleAttribute.self] { r.underline = l._line(in: environment) }
        if let l = run[AttributeScopes.SwiftUIAttributes.StrikethroughStyleAttribute.self] { r.strikethrough = l._line(in: environment) }
        if let k = run[AttributeScopes.SwiftUIAttributes.KerningAttribute.self] { r.tracking = k }
        if let k = run[AttributeScopes.SwiftUIAttributes.TrackingAttribute.self] { r.tracking = k }
        if let k = run[AttributeScopes.SwiftUIAttributes.BaselineOffsetAttribute.self] { r.raised = k }
        if let c = run[AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self] { r.paint = c.resolve(in: environment).paint }
        parts.append((String(a[run.range].characters), r))
      }
    }
    collect(self, _TextRun(count: 0, font: environment._font, paint: nil, strikethrough: environment._strikethrough?._line(in: environment),
                           underline: environment._underline?._line(in: environment), tracking: environment._tracking))
    let styled = parts.filter { !$0.0.isEmpty }
    let decorated = styled.contains { $0.1.strikethrough != nil || $0.1.underline != nil || $0.1.tracking != 0 || $0.1.raised != 0 }
    let string = styled.count == 1 ? styled[0].0 : styled.map { $0.0 }.joined()
    // one style throughout: the plain path
    if styled.count <= 1 && !rich && !decorated { return (string, nil) }
    return (string, styled.map { var r = $0.1; r.count = $0.0.count; return r })
  }

  /// The font and colour this text draws with in `environment`.
  internal func _attributes(in environment: EnvironmentValues) -> (Font, _Paint?) {
    var font = environment._font
    var paint: _Paint? = nil
    for m in modifiers {
      switch m {
      case .font(let f?): font = f._changed(environment._fontChanges)
      case .weight(let w?): font = font.weight(w)
      case .italic: font = font.italic()
      case .color(let c?): paint = c.resolve(in: environment).paint
      case .anyTextModifier(let m as _TextStyleModifier): paint = m.style._paint(in: environment)
      default: break
      }
    }
    return (font, paint)
  }
}

extension Text: View {
  public typealias Body = Never
  public var body: Never { fatalError("Text has no body") }
  public static func _makeView(view: _GraphValue<Text>, inputs: _ViewInputs) -> _ViewOutputs {
    let t = view.value
    let (font, paint) = t._attributes(in: inputs.environment)
    let p = paint ?? ForegroundStyle()._paint(in: inputs.environment)
    // (The string comes with the runs: a localized key is looked up and
    // its Markdown read once.)
    var resolved = t._resolvedText(in: inputs.environment)
    if let c = inputs.environment.textCase {
      // (Upper case may have more characters: the runs are counted again.)
      func cased(_ s: String) -> String { return c == .uppercase ? s.uppercased() : s.lowercased() }
      var rest = Substring(resolved.string)
      for i in (resolved.runs ?? []).indices {
        let part = rest.prefix(resolved.runs![i].count)
        rest = rest.dropFirst(part.count)
        resolved.runs![i].count = cased(String(part)).count
      }
      resolved.string = cased(resolved.string)
    }
    let node = _TextNode(string: resolved.string, font: font, paint: p, environment: inputs.environment)
    node.runs = resolved.runs
    return _ViewOutputs(node)
  }
}

/// The color scheme a view asks its window to use; the innermost non-nil wins.
public struct PreferredColorSchemeKey: PreferenceKey {
  public typealias Value = ColorScheme?
  public static var defaultValue: ColorScheme? { return nil }
  public static func reduce(value: inout ColorScheme?, nextValue: () -> ColorScheme?) {
    if let v = nextValue() { value = v }
  }
}

/// Values `Text("\(x)")` formats with a printf specifier (SwiftUI's own,
/// beside Foundation's for String.LocalizationValue).
public protocol _FormatSpecifiable: Equatable {
  associatedtype _Arg: CVarArg
  var _arg: _Arg { get }
  var _specifier: String { get }
}
extension Int: SwiftUI._FormatSpecifiable {}
extension Int8: SwiftUI._FormatSpecifiable {}
extension Int16: SwiftUI._FormatSpecifiable {}
extension Int32: SwiftUI._FormatSpecifiable {}
extension Int64: SwiftUI._FormatSpecifiable {}
extension UInt: SwiftUI._FormatSpecifiable {}
extension UInt8: SwiftUI._FormatSpecifiable {}
extension UInt16: SwiftUI._FormatSpecifiable {}
extension UInt32: SwiftUI._FormatSpecifiable {}
extension UInt64: SwiftUI._FormatSpecifiable {}
extension Float: SwiftUI._FormatSpecifiable {}
extension Double: SwiftUI._FormatSpecifiable {}

@frozen
public struct LocalizedStringKey: Equatable, ExpressibleByStringInterpolation, Sendable {
  @usableFromInline internal var key: String
  @usableFromInline internal var hasFormatting: Bool = false
  @usableFromInline internal var arguments: [FormatArgument] = []

  /// A value in the string: its text, or a Text keeping its styles.
  public struct FormatArgument: Equatable, Sendable {
    enum Content: Equatable, Sendable {
      case string(String)
      case text(Text)
      var string: String {
        switch self {
        case .string(let s): return s
        case .text(let t): return t._string
        }
      }
    }
    let content: Content
    init(_ s: String) { content = .string(s) }
    init(_ t: Text) { content = .text(t) }
  }
  var hasTexts: Bool { return arguments.contains { if case .text = $0.content { return true } else { return false } } }

  public init(_ value: String) { key = value }
  public init(stringLiteral value: String) { key = value }

  public struct StringInterpolation: StringInterpolationProtocol {
    var key: String
    var arguments: [FormatArgument]
    public init(literalCapacity: Int, interpolationCount: Int) {
      key = ""
      arguments = []
    }
    public mutating func appendLiteral(_ literal: String) { key += literal.replacingOccurrences(of: "%", with: "%%") }
    public mutating func appendInterpolation(_ string: String) {
      key += "%@"
      arguments.append(FormatArgument(string))
    }
    public mutating func appendInterpolation<T>(_ value: T) where T: _FormatSpecifiable {
      key += value._specifier
      arguments.append(FormatArgument("\(value)"))
    }
    public mutating func appendInterpolation<T>(_ value: T, specifier: String) where T: _FormatSpecifiable {
      key += "%@"
      arguments.append(FormatArgument(String(format: specifier, value._arg)))
    }
    /// An object, as its formatter writes it.
    public mutating func appendInterpolation<Subject: NSObject>(_ subject: Subject, formatter: Formatter? = nil) {
      key += "%@"
      arguments.append(FormatArgument(formatter?.string(for: subject) ?? subject.description))
    }
    public mutating func appendInterpolation<Subject: ReferenceConvertible>(_ subject: Subject, formatter: Formatter? = nil) {
      key += "%@"
      arguments.append(FormatArgument(formatter?.string(for: subject._bridgeToObjectiveC()) ?? subject.description))
    }
    public mutating func appendInterpolation(_ text: Text) {
      key += "%@"
      arguments.append(FormatArgument(text))
    }
    public mutating func appendInterpolation(_ image: Image) { appendInterpolation(Text(image)) }
  }
  public init(stringInterpolation: StringInterpolation) {
    key = stringInterpolation.key
    arguments = stringInterpolation.arguments
    hasFormatting = true
  }

  /// Fills a (possibly localised) format with the interpolated values.
  /// (A translation may reorder the values with positional specifiers,
  /// "%2$@ %1$lld": each takes the value it names.)
  internal func format(_ fmt: String) -> String {
    guard hasFormatting else { return fmt }
    return pieces(fmt).map { $0.string }.joined()
  }
  internal func pieces(_ fmt: String) -> [FormatArgument.Content] {
    var all: [FormatArgument.Content] = []
    var out = ""
    var next = 0
    var it = fmt.makeIterator()
    while let c = it.next() {
      if c != "%" {
        out.append(c)
        continue
      }
      // Skip flags, width, precision, and length modifiers (h, l, j, t, z, q, L)
      // to reach the conversion character.
      var spec = ""
      while let d = it.next() {
        spec.append(d)
        if d == "@" || d == "%" { break }
        if d.isLetter && d != "h" && d != "l" && d != "j" && d != "t" && d != "z" && d != "q" && d != "L" { break }
      }
      if spec == "%" {
        out.append("%")
        continue
      }
      var index = next
      if let dollar = spec.firstIndex(of: "$"), let n = Int(spec[spec.startIndex..<dollar]), n >= 1 {
        index = n - 1
      } else {
        next += 1
      }
      guard index < arguments.count else { continue }
      if case .string(let s) = arguments[index].content { out += s } else {
        all += [.string(out), arguments[index].content]
        out = ""
      }
    }
    return all + [.string(out)]
  }
}

// _FormatSpecifiable and its conformances are Foundation's (as on Apple's
// systems): frameworks/Foundation/swift/LocalizedStringResource.swift.
