// FormatStyle and the styles built on it: numbers (integers, floating
// point, percentages; precision, grouping, the locale's separators), lists
// ("a, b, and c"), and dates (Date.FormatStyle's date and time styles in
// the local time zone). Formatting follows ICU's output for the common
// locales closely enough for display; locales outside the separator table
// use the en_US separators.
import Darwin
import _StringProcessing

public protocol FormatStyle: Decodable, Encodable, Hashable {
  associatedtype FormatInput
  associatedtype FormatOutput
  func format(_ value: FormatInput) -> FormatOutput
  func locale(_ locale: Locale) -> Self
}
extension FormatStyle {
  public func locale(_ locale: Locale) -> Self { return self }
}

public protocol ParseStrategy: Decodable, Encodable, Hashable {
  associatedtype ParseInput
  associatedtype ParseOutput
  func parse(_ value: ParseInput) throws -> ParseOutput
}
public protocol ParseableFormatStyle: FormatStyle {
  associatedtype Strategy: ParseStrategy where Strategy.ParseInput == FormatOutput, Strategy.ParseOutput == FormatInput
  var parseStrategy: Strategy { get }
}

internal struct _FormatError: Error, CustomStringConvertible {
  let description: String
}

// ---- the locale's separators ----

extension Locale {
  internal var _language: String { return languageCode ?? "en" }
  /// The locale's number symbols (generated from CLDR): by identifier,
  /// then language, then en_US.
  internal var _numberSymbols: _NumberLocale {
    let lang = _language, id = lang + "_" + (regionCode ?? "")
    if let row = _numberLocales.first(where: { $0.id == id }) { return row }
    return _numberLocales.first(where: { $0.id.hasPrefix(lang + "_") }) ?? _numberLocales[0]
  }
  /// (Arabic, written with its own digits, is not in the table: its
  /// separators are the Arabic ones outside the Maghreb.)
  private var _arabicSeparators: Bool { return _language == "ar" && !["MA", "DZ", "TN", "LY"].contains(regionCode ?? "") }
  public var decimalSeparator: String? { return _arabicSeparators ? "\u{066B}" : _numberSymbols.decimal }
  public var groupingSeparator: String? { return _arabicSeparators ? "\u{066C}" : _numberSymbols.group }
  /// The text before and after a percentage's digits ("", "\u{A0}%"; "%", "").
  internal var _percentAffixes: (String, String) {
    let parts = _numberSymbols.percent.split(separator: "#", omittingEmptySubsequences: false).map(String.init)
    return (parts[0], parts.count > 1 ? parts[1] : "")
  }
}

// ---- numbers ----

public enum NumberFormatStyleConfiguration {
  public struct Precision: Codable, Hashable, Sendable {
    internal var minFraction: Int? = nil
    internal var maxFraction: Int? = nil
    internal var minSignificant: Int? = nil
    internal var maxSignificant: Int? = nil
    internal var minInteger: Int? = nil
    internal var maxInteger: Int? = nil

    public static func significantDigits<R: RangeExpression>(_ limits: R) -> Precision where R.Bound == Int {
      let r = limits.relative(to: 1..<18)
      return Precision(minSignificant: r.lowerBound, maxSignificant: r.upperBound - 1)
    }
    public static func significantDigits(_ digits: Int) -> Precision {
      return Precision(minSignificant: digits, maxSignificant: digits)
    }
    public static func fractionLength<R: RangeExpression>(_ limits: R) -> Precision where R.Bound == Int {
      let r = limits.relative(to: 0..<16)
      return Precision(minFraction: r.lowerBound, maxFraction: r.upperBound - 1)
    }
    public static func fractionLength(_ length: Int) -> Precision {
      return Precision(minFraction: length, maxFraction: length)
    }
    public static func integerLength(_ length: Int) -> Precision { return Precision(minInteger: length) }
    public static func integerLength<R: RangeExpression>(_ limits: R) -> Precision where R.Bound == Int {
      let r = limits.relative(to: 0..<100)
      return Precision(minInteger: r.lowerBound, maxInteger: r.upperBound - 1)
    }
    public static func integerAndFractionLength(integer: Int, fraction: Int) -> Precision {
      return Precision(minFraction: fraction, maxFraction: fraction, minInteger: integer)
    }
  }

  public struct Grouping: Codable, Hashable, Sendable {
    internal let on: Bool
    public static var automatic: Grouping { return Grouping(on: true) }
    public static var never: Grouping { return Grouping(on: false) }
  }

  public struct SignDisplayStrategy: Codable, Hashable, Sendable {
    internal var positive = false, zero = false, negative = true
    public static var automatic: SignDisplayStrategy { return SignDisplayStrategy() }
    public static var never: SignDisplayStrategy { return SignDisplayStrategy(positive: false, zero: false, negative: false) }
    public static func always(includingZero: Bool = true) -> SignDisplayStrategy {
      return SignDisplayStrategy(positive: true, zero: includingZero, negative: true)
    }
  }

  public struct DecimalSeparatorDisplayStrategy: Codable, Hashable, Sendable {
    internal let always: Bool
    public static var automatic: DecimalSeparatorDisplayStrategy { return .init(always: false) }
    public static var always: DecimalSeparatorDisplayStrategy { return .init(always: true) }
  }

  public struct Notation: Codable, Hashable, Sendable {
    internal let kind: Int   // 0 automatic, 1 scientific, 2 compact name
    public static var automatic: Notation { return Notation(kind: 0) }
    public static var scientific: Notation { return Notation(kind: 1) }
    public static var compactName: Notation { return Notation(kind: 2) }
  }

  public typealias RoundingRule = FloatingPointRoundingRule
}

public typealias CurrencyFormatStyleConfiguration = NumberFormatStyleConfiguration
public typealias NumberFormatStyleConfigurationSignDisplayStrategy = NumberFormatStyleConfiguration.SignDisplayStrategy

/// Everything a number style says about the digits.
public struct _NumberSettings: Codable, Hashable, Sendable {
  public init() {}
  var precision: NumberFormatStyleConfiguration.Precision? = nil
  var grouping = true
  var sign = NumberFormatStyleConfiguration.SignDisplayStrategy.automatic
  var notation = NumberFormatStyleConfiguration.Notation.automatic
  var decimalAlways = false
  var roundingRule: Int? = nil       // a FloatingPointRoundingRule's code
  var roundingIncrement: Double? = nil
  var scale: Double = 1
}

internal func _ruleCode(_ r: FloatingPointRoundingRule) -> Int {
  switch r {
  case .toNearestOrAwayFromZero: return 0
  case .toNearestOrEven: return 1
  case .up: return 2
  case .down: return 3
  case .towardZero: return 4
  case .awayFromZero: return 5
  @unknown default: return 1
  }
}
internal func _rule(_ code: Int?) -> FloatingPointRoundingRule {
  switch code {
  case 0: return .toNearestOrAwayFromZero
  case 2: return .up
  case 3: return .down
  case 4: return .towardZero
  case 5: return .awayFromZero
  default: return .toNearestOrEven
  }
}

/// A value's shortest decimal digits: 0.d1d2... times 10^point.
internal struct _DecimalDigits {
  var digits: [UInt8]
  var point: Int

  init(_ value: Double) {
    let v = Swift.abs(value)
    if v == 0 { digits = [0]; point = 1; return }
    var text = ""
    for prec in 1...17 {
      var buf = [CChar](repeating: 0, count: 64)
      _ = buf.withUnsafeMutableBufferPointer { p in withVaList([prec - 1, v]) { vsnprintf(p.baseAddress!, 64, "%.*e", $0) } }
      text = String(cString: buf)
      if Double(text) == v { break }
    }
    let parts = text.split(separator: "e")
    digits = parts[0].compactMap { c -> UInt8? in c.wholeNumberValue.map { UInt8($0) } }
    point = (Int(parts[1]) ?? 0) + 1
  }

  /// Rounded to `fraction` digits after the point by `rule`.
  mutating func round(fraction: Int, rule: FloatingPointRoundingRule, negative: Bool) {
    let keep = point + fraction
    if keep >= digits.count { return }
    var up = false
    if keep < 0 {
      let any = digits.contains { $0 != 0 }
      switch rule {
      case .up: up = any && !negative
      case .down: up = any && negative
      case .awayFromZero: up = any
      default: up = false
      }
      digits = up ? [1] : [0]
      point = up ? -fraction + 1 : 1
      return
    }
    let first = digits[keep]
    let rest = digits[(keep + 1)...].contains { $0 != 0 }
    let any = first != 0 || rest
    let last = keep > 0 ? digits[keep - 1] : 0
    switch rule {
    case .up: up = any && !negative
    case .down: up = any && negative
    case .towardZero: up = false
    case .awayFromZero: up = any
    case .toNearestOrAwayFromZero: up = first >= 5
    default: up = first > 5 || (first == 5 && (rest || last % 2 == 1))
    }
    digits.removeSubrange(keep...)
    if up {
      var i = keep - 1
      while i >= 0 && digits[i] == 9 { digits[i] = 0; i -= 1 }
      if i >= 0 { digits[i] += 1 } else { digits.insert(1, at: 0); point += 1 }
    }
    if digits.isEmpty { digits = [0]; point = 1 }
  }
}

/// A number as the style shows it: precision, grouping, sign, notation,
/// rounding and the locale's separators.
internal func _formatNumber(_ input: Double, _ settings: _NumberSettings, locale: Locale, defaultMaxFraction: Int,
                            prefix: String = "", suffix: String = "", exact: String? = nil, exactShift: Int = 0) -> String {
  var value = input * settings.scale
  if value.isNaN { return "NaN" }
  if value.isInfinite { return value < 0 ? "-∞" : "∞" }
  let rule = _rule(settings.roundingRule)
  var minF = settings.precision?.minFraction ?? 0
  var maxF = settings.precision?.maxFraction ?? defaultMaxFraction
  if let inc = settings.roundingIncrement, inc > 0 {
    value = (value / inc).rounded(rule) * inc
    let incDigits = _DecimalDigits(inc)
    maxF = Swift.max(0, incDigits.digits.count - incDigits.point)
  }
  var suffix = suffix, prefix = prefix
  var exponent: Int? = nil
  var settings = settings
  var compactGrouping = false
  if settings.notation.kind == 2 {
    // compact names in the locale's way (CLDR): "1.5K", "12 тыс.", "1.2万".
    // ICU's rounding (two significant digits, whole numbers from 10 up)
    // comes first, and the name goes by the rounded magnitude ("999.6" is
    // "1K"); numbers are grouped from 10,000 ("25,000T", "1234").
    let row = _ListCompactLocale.for(locale)
    func power(_ a: Double) -> Int {
      guard a >= 1000 else { return 0 }
      return row.divisors[Swift.min(18, Int(log10(a).rounded(.down))) - 3]
    }
    func places(_ scaled: Double) -> Int { return settings.precision == nil ? (scaled < 9.95 ? 1 : 0) : maxF }
    let magnitude = Swift.abs(value)
    func shown(_ div: Int) -> Double {
      let scaled = magnitude / pow(10, Double(div))
      let f = pow(10, Double(places(scaled)))
      return (scaled * f).rounded(rule) / f
    }
    var div = power(magnitude)
    let reached = power(shown(div) * pow(10, Double(div)))
    if reached != div { div = reached }
    let scaled = magnitude / pow(10, Double(div))
    value = value < 0 ? -scaled : scaled
    if settings.precision == nil { maxF = places(scaled); minF = 0 }
    compactGrouping = true
    let full = shown(div) * pow(10, Double(div))
    if full >= 1000 {
      let m = Swift.min(18, Int(log10(full).rounded(.down))) - 3
      let parts = (shown(div) == 1 ? row.one : row.other)[m].components(separatedBy: "{0}")
      prefix += parts[0]
      suffix = (parts.count > 1 ? parts[1] : "") + suffix
    }
  } else if settings.notation.kind == 1 && value != 0 {
    var e = Int(log10(Swift.abs(value)).rounded(.down))
    value /= pow(10, Double(e))
    if Swift.abs(value) >= 10 { value /= 10; e += 1 }
    exponent = e
    if settings.precision == nil { maxF = 6 }
  }
  let negative = value < 0 || (value == 0 && value.sign == .minus)
  var d = _DecimalDigits(value)
  if let e = exact, settings.notation.kind == 0, settings.roundingIncrement == nil,
     let shift = settings.scale == 1 ? 0 : settings.scale == 100 ? 2 : nil {
    // The number's own digits ("123.45", an integer's or a Decimal's): a
    // Double has only 53 bits of them. A scale of 100 moves the point.
    let parts = e.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
    let whole = parts[0].compactMap { c -> UInt8? in c.wholeNumberValue.map { UInt8($0) } }
    let frac = parts.count > 1 ? parts[1].compactMap { c -> UInt8? in c.wholeNumberValue.map { UInt8($0) } } : []
    var all = whole + frac, point = whole.count + shift + exactShift
    while let first = all.first, first == 0 { all.removeFirst(); point -= 1 }
    while let last = all.last, last == 0 { all.removeLast() }
    if !all.isEmpty { d.digits = all; d.point = point }
  }
  if let maxS = settings.precision?.maxSignificant {
    d.round(fraction: maxS - d.point, rule: rule, negative: negative)
    let minS = settings.precision?.minSignificant ?? 1
    maxF = Swift.max(0, d.digits.count - d.point)
    minF = Swift.max(0, minS - d.point)
  } else {
    d.round(fraction: maxF, rule: rule, negative: negative)
  }
  // integer digits
  var int = ""
  for i in 0..<Swift.max(d.point, 0) { int.append(i < d.digits.count ? Character(String(d.digits[i])) : "0") }
  if int.isEmpty { int = "0" }
  if let minI = settings.precision?.minInteger, int.count < minI {
    int = String(repeating: "0", count: minI - int.count) + int
  }
  if let maxI = settings.precision?.maxInteger, int.count > maxI { int = String(int.suffix(maxI)) }
  // a locale with minimum grouping digits 2 leaves "1000" whole
  if settings.grouping && int.count > 3 && settings.notation.kind != 1 &&
     ((locale._numberSymbols.minGrouping < 2 && !compactGrouping) || int.count > 4) {
    let sep = locale.groupingSeparator ?? ","
    var out = ""
    for (i, c) in int.enumerated() {
      if i > 0 && (int.count - i) % 3 == 0 { out += sep }
      out.append(c)
    }
    int = out
  }
  // fraction digits
  var frac = ""
  if d.point < 0 { frac = String(repeating: "0", count: -d.point) }
  if Swift.max(d.point, 0) < d.digits.count {
    for i in Swift.max(d.point, 0)..<d.digits.count { frac.append(Character(String(d.digits[i]))) }
  }
  while frac.count > minF && frac.last == "0" { frac.removeLast() }
  while frac.count < minF { frac.append("0") }
  var body = int
  if !frac.isEmpty || settings.decimalAlways { body += (locale.decimalSeparator ?? ".") + frac }
  if let e = exponent {
    let row = _ListCompactLocale.for(locale)
    body += row.exponent + (e < 0 ? locale._numberSymbols.minus + "\(-e)" : "\(e)")
  }
  let isZero = !d.digits.contains { $0 != 0 }
  let sign: String
  // a negative value rounded to zero keeps its sign, as ICU writes it ("-0.00")
  if isZero { sign = settings.sign.zero ? "+" : negative && settings.sign.negative ? locale._numberSymbols.minus : "" }
  else if negative { sign = settings.sign.negative ? locale._numberSymbols.minus : "" }
  else { sign = settings.sign.positive ? "+" : "" }
  return sign + prefix + body + suffix
}

/// A number written with the locale's separators, back to a Double.
internal func _parseNumber(_ s: String, locale: Locale, lenient: Bool) -> Double? {
  var t = s.trimmingCharacters(in: .whitespaces)
  let group = locale.groupingSeparator ?? ",", dec = locale.decimalSeparator ?? "."
  t = t.replacingOccurrences(of: group, with: "")
  if dec != "." { t = t.replacingOccurrences(of: dec, with: ".") }
  if lenient { t = t.replacingOccurrences(of: " ", with: "") }
  var percent = false
  if t.hasSuffix("%") { percent = true; t.removeLast() }
  guard let v = Double(t) else { return nil }
  return percent ? v / 100 : v
}

/// The settings shared by the number styles, as modifiers.
public protocol _BittenNumberStyle {
  var _settings: _NumberSettings { get set }
}
extension _BittenNumberStyle {
  internal func _with(_ change: (inout _NumberSettings) -> Void) -> Self { var s = self; change(&s._settings); return s }
}

public struct IntegerFormatStyle<Value: BinaryInteger>: FormatStyle, Sendable, _BittenNumberStyle {
  public var locale: Locale
  public var _settings = _NumberSettings()

  public func precision(_ p: NumberFormatStyleConfiguration.Precision) -> Self { return _with { $0.precision = p } }
  public func grouping(_ g: NumberFormatStyleConfiguration.Grouping) -> Self { return _with { $0.grouping = g.on } }
  public func sign(strategy: NumberFormatStyleConfiguration.SignDisplayStrategy) -> Self { return _with { $0.sign = strategy } }
  public func notation(_ n: NumberFormatStyleConfiguration.Notation) -> Self { return _with { $0.notation = n } }
  public func decimalSeparator(strategy: NumberFormatStyleConfiguration.DecimalSeparatorDisplayStrategy) -> Self {
    return _with { $0.decimalAlways = strategy.always }
  }
  public func rounded(rule: FloatingPointRoundingRule = .toNearestOrEven, increment: Int? = nil) -> Self {
    return _with { $0.roundingRule = _ruleCode(rule); $0.roundingIncrement = increment.map(Double.init) }
  }
  public func scale(_ multiplicand: Double) -> Self { return _with { $0.scale = multiplicand } }

  public init(locale: Locale = .autoupdatingCurrent) { self.locale = locale }

  public func format(_ value: Value) -> String {
    return _formatNumber(Double(value), _settings, locale: locale, defaultMaxFraction: 0, exact: String(value))
  }
  public func locale(_ locale: Locale) -> IntegerFormatStyle { var s = self; s.locale = locale; return s }

  public struct Percent: FormatStyle, Sendable, _BittenNumberStyle {
    public var locale: Locale
    public var _settings = _NumberSettings()

  public func precision(_ p: NumberFormatStyleConfiguration.Precision) -> Self { return _with { $0.precision = p } }
  public func grouping(_ g: NumberFormatStyleConfiguration.Grouping) -> Self { return _with { $0.grouping = g.on } }
  public func sign(strategy: NumberFormatStyleConfiguration.SignDisplayStrategy) -> Self { return _with { $0.sign = strategy } }
  public func notation(_ n: NumberFormatStyleConfiguration.Notation) -> Self { return _with { $0.notation = n } }
  public func decimalSeparator(strategy: NumberFormatStyleConfiguration.DecimalSeparatorDisplayStrategy) -> Self {
    return _with { $0.decimalAlways = strategy.always }
  }
  public func rounded(rule: FloatingPointRoundingRule = .toNearestOrEven, increment: Int? = nil) -> Self {
    return _with { $0.roundingRule = _ruleCode(rule); $0.roundingIncrement = increment.map(Double.init) }
  }
  public func scale(_ multiplicand: Double) -> Self { return _with { $0.scale = multiplicand } }
    public init(locale: Locale = .autoupdatingCurrent) { self.locale = locale }
    public func format(_ value: Value) -> String {
      return _formatNumber(Double(value), _settings, locale: locale, defaultMaxFraction: 0, prefix: locale._percentAffixes.0,
                           suffix: locale._percentAffixes.1, exact: String(value))
    }
    public func locale(_ locale: Locale) -> Percent { var s = self; s.locale = locale; return s }
  }

  public struct Currency: FormatStyle, Sendable, _BittenNumberStyle {
    public var locale: Locale
    public let currencyCode: String
    public var _settings = _NumberSettings()

  public func precision(_ p: NumberFormatStyleConfiguration.Precision) -> Self { return _with { $0.precision = p } }
  public func grouping(_ g: NumberFormatStyleConfiguration.Grouping) -> Self { return _with { $0.grouping = g.on } }
  public func sign(strategy: NumberFormatStyleConfiguration.SignDisplayStrategy) -> Self { return _with { $0.sign = strategy } }
  public func notation(_ n: NumberFormatStyleConfiguration.Notation) -> Self { return _with { $0.notation = n } }
  public func decimalSeparator(strategy: NumberFormatStyleConfiguration.DecimalSeparatorDisplayStrategy) -> Self {
    return _with { $0.decimalAlways = strategy.always }
  }
  public func rounded(rule: FloatingPointRoundingRule = .toNearestOrEven, increment: Int? = nil) -> Self {
    return _with { $0.roundingRule = _ruleCode(rule); $0.roundingIncrement = increment.map(Double.init) }
  }
  public func scale(_ multiplicand: Double) -> Self { return _with { $0.scale = multiplicand } }
    public init(code: String, locale: Locale = .autoupdatingCurrent) { currencyCode = code; self.locale = locale }
    public func format(_ value: Value) -> String { return _formatCurrency(Double(value), currencyCode, _settings, locale) }
    public func locale(_ locale: Locale) -> Currency { var s = self; s.locale = locale; return s }
  }
}

public struct FloatingPointFormatStyle<Value: BinaryFloatingPoint>: FormatStyle, Sendable, _BittenNumberStyle {
  public var locale: Locale
  public var _settings = _NumberSettings()

  public func precision(_ p: NumberFormatStyleConfiguration.Precision) -> Self { return _with { $0.precision = p } }
  public func grouping(_ g: NumberFormatStyleConfiguration.Grouping) -> Self { return _with { $0.grouping = g.on } }
  public func sign(strategy: NumberFormatStyleConfiguration.SignDisplayStrategy) -> Self { return _with { $0.sign = strategy } }
  public func notation(_ n: NumberFormatStyleConfiguration.Notation) -> Self { return _with { $0.notation = n } }
  public func decimalSeparator(strategy: NumberFormatStyleConfiguration.DecimalSeparatorDisplayStrategy) -> Self {
    return _with { $0.decimalAlways = strategy.always }
  }
  public func rounded(rule: FloatingPointRoundingRule = .toNearestOrEven, increment: Double? = nil) -> Self {
    return _with { $0.roundingRule = _ruleCode(rule); $0.roundingIncrement = increment }
  }
  public func scale(_ multiplicand: Double) -> Self { return _with { $0.scale = multiplicand } }

  public init(locale: Locale = .autoupdatingCurrent) { self.locale = locale }

  public func format(_ value: Value) -> String {
    return _formatNumber(Double(value), _settings, locale: locale, defaultMaxFraction: 6)
  }
  public func locale(_ locale: Locale) -> FloatingPointFormatStyle { var s = self; s.locale = locale; return s }

  public struct Percent: FormatStyle, Sendable, _BittenNumberStyle {
    public var locale: Locale
    public var _settings = _NumberSettings()

  public func precision(_ p: NumberFormatStyleConfiguration.Precision) -> Self { return _with { $0.precision = p } }
  public func grouping(_ g: NumberFormatStyleConfiguration.Grouping) -> Self { return _with { $0.grouping = g.on } }
  public func sign(strategy: NumberFormatStyleConfiguration.SignDisplayStrategy) -> Self { return _with { $0.sign = strategy } }
  public func notation(_ n: NumberFormatStyleConfiguration.Notation) -> Self { return _with { $0.notation = n } }
  public func decimalSeparator(strategy: NumberFormatStyleConfiguration.DecimalSeparatorDisplayStrategy) -> Self {
    return _with { $0.decimalAlways = strategy.always }
  }
  public func rounded(rule: FloatingPointRoundingRule = .toNearestOrEven, increment: Double? = nil) -> Self {
    return _with { $0.roundingRule = _ruleCode(rule); $0.roundingIncrement = increment }
  }
  public func scale(_ multiplicand: Double) -> Self { return _with { $0.scale = multiplicand } }
    public init(locale: Locale = .autoupdatingCurrent) { self.locale = locale }
    public func format(_ value: Value) -> String {
      return _formatNumber(Double(value) * 100, _settings, locale: locale, defaultMaxFraction: 6, prefix: locale._percentAffixes.0,
                           suffix: locale._percentAffixes.1)
    }
    public func locale(_ locale: Locale) -> Percent { var s = self; s.locale = locale; return s }
  }

  public struct Currency: FormatStyle, Sendable, _BittenNumberStyle {
    public var locale: Locale
    public let currencyCode: String
    public var _settings = _NumberSettings()

  public func precision(_ p: NumberFormatStyleConfiguration.Precision) -> Self { return _with { $0.precision = p } }
  public func grouping(_ g: NumberFormatStyleConfiguration.Grouping) -> Self { return _with { $0.grouping = g.on } }
  public func sign(strategy: NumberFormatStyleConfiguration.SignDisplayStrategy) -> Self { return _with { $0.sign = strategy } }
  public func notation(_ n: NumberFormatStyleConfiguration.Notation) -> Self { return _with { $0.notation = n } }
  public func decimalSeparator(strategy: NumberFormatStyleConfiguration.DecimalSeparatorDisplayStrategy) -> Self {
    return _with { $0.decimalAlways = strategy.always }
  }
  public func rounded(rule: FloatingPointRoundingRule = .toNearestOrEven, increment: Double? = nil) -> Self {
    return _with { $0.roundingRule = _ruleCode(rule); $0.roundingIncrement = increment }
  }
  public func scale(_ multiplicand: Double) -> Self { return _with { $0.scale = multiplicand } }
    public init(code: String, locale: Locale = .autoupdatingCurrent) { currencyCode = code; self.locale = locale }
    public func format(_ value: Value) -> String { return _formatCurrency(Double(value), currencyCode, _settings, locale) }
    public func locale(_ locale: Locale) -> Currency { var s = self; s.locale = locale; return s }
  }
}

/// A currency amount in the locale's way (symbol, its place, the code's
/// usual fraction digits), through NumberFormatter.
internal func _formatCurrency(_ value: Double, _ code: String, _ settings: _NumberSettings, _ locale: Locale,
                              exact: Decimal? = nil) -> String {
  let f = NumberFormatter()
  f.locale = locale
  f.numberStyle = .currency
  f.currencyCode = code
  if let p = settings.precision {
    if let mn = p.minFraction { f.minimumFractionDigits = mn }
    if let mx = p.maxFraction { f.maximumFractionDigits = mx }
  }
  if !settings.grouping { f.usesGroupingSeparator = false }
  if let d = exact, settings.scale == 1 { return f.string(from: NSDecimalNumber(decimal: d)) ?? "" }
  return f.string(from: NSNumber(value: value * settings.scale)) ?? ""
}
internal func _parseCurrency(_ text: String, _ code: String, _ locale: Locale) -> Double? {
  let f = NumberFormatter()
  f.locale = locale
  f.numberStyle = .currency
  f.currencyCode = code
  if let n = f.number(from: text) { return n.doubleValue }
  f.isLenient = true
  if let n = f.number(from: text) { return n.doubleValue }
  return _parseNumber(text, locale: locale, lenient: true)
}

extension FloatingPointFormatStyle: ParseableFormatStyle {
  public struct Strategy: ParseStrategy, Sendable {
    public let locale: Locale
    public let lenient: Bool
    public func parse(_ value: String) throws -> Value {
      guard let v = _parseNumber(value, locale: locale, lenient: lenient) else {
        throw _FormatError(description: "Cannot parse \(value) as a number")
      }
      return Value(v)
    }
  }
  public var parseStrategy: Strategy { return Strategy(locale: locale, lenient: true) }
}
extension IntegerFormatStyle: ParseableFormatStyle {
  public struct Strategy: ParseStrategy, Sendable {
    public let locale: Locale
    public let lenient: Bool
    public func parse(_ value: String) throws -> Value {
      guard let v = _parseNumber(value, locale: locale, lenient: lenient), v == v.rounded(.towardZero),
            let i = Value(exactly: v) else {
        throw _FormatError(description: "Cannot parse \(value) as an integer")
      }
      return i
    }
  }
  public var parseStrategy: Strategy { return Strategy(locale: locale, lenient: true) }
}

/// A localized number inside a regex: digits with the locale's grouping and
/// decimal separators, giving the value.
extension FloatingPointFormatStyle: RegexComponent {
  public var regex: Regex<Value> {
    let group = locale.groupingSeparator ?? ",", dec = locale.decimalSeparator ?? "."
    func esc(_ s: String) -> String { return s.map { "\\" + String($0) }.joined() }
    let pattern = "[-+]?[0-9](?:[0-9]|\(esc(group)))*(?:\(esc(dec))[0-9]+)?"
    let loc = locale
    return Regex(_bittenPattern: pattern) { text in _parseNumber(String(text), locale: loc, lenient: true).map { Value($0) } }
  }
}

extension RegexComponent where Self == FloatingPointFormatStyle<Double> {
  public static func localizedDouble(locale: Locale) -> FloatingPointFormatStyle<Double> {
    return FloatingPointFormatStyle(locale: locale)
  }
}

extension FormatStyle where Self == FloatingPointFormatStyle<Double> {
  public static var number: FloatingPointFormatStyle<Double> { return FloatingPointFormatStyle() }
}
extension FormatStyle where Self == FloatingPointFormatStyle<Double>.Percent {
  public static var percent: FloatingPointFormatStyle<Double>.Percent { return .init() }
}
extension FormatStyle where Self == FloatingPointFormatStyle<Double>.Currency {
  public static func currency(code: String) -> FloatingPointFormatStyle<Double>.Currency { return .init(code: code) }
}
extension FormatStyle where Self == IntegerFormatStyle<Int> {
  public static var number: IntegerFormatStyle<Int> { return IntegerFormatStyle() }
}
extension FormatStyle where Self == IntegerFormatStyle<Int>.Percent {
  public static var percent: IntegerFormatStyle<Int>.Percent { return .init() }
}
extension FormatStyle where Self == IntegerFormatStyle<Int>.Currency {
  public static func currency(code: String) -> IntegerFormatStyle<Int>.Currency { return .init(code: code) }
}

extension BinaryInteger {
  public func formatted() -> String { return IntegerFormatStyle<Self>().format(self) }
  public func formatted<S: FormatStyle>(_ style: S) -> S.FormatOutput where S.FormatInput == Self { return style.format(self) }
  public init(_ value: String, format: IntegerFormatStyle<Self>, lenient: Bool = true) throws {
    self = try IntegerFormatStyle<Self>.Strategy(locale: format.locale, lenient: lenient).parse(value)
  }
}
extension BinaryFloatingPoint {
  public func formatted() -> String { return FloatingPointFormatStyle<Self>().format(self) }
  public func formatted<S: FormatStyle>(_ style: S) -> S.FormatOutput where S.FormatInput == Self { return style.format(self) }
  public init(_ value: String, format: FloatingPointFormatStyle<Self>, lenient: Bool = true) throws {
    guard let v = _parseNumber(value, locale: format.locale, lenient: lenient) else {
      throw _FormatError(description: "Cannot parse \(value) as a number")
    }
    self.init(v)
  }
}

// ---- Decimal ----

extension Decimal {
  public struct FormatStyle: Foundation.FormatStyle, Sendable, _BittenNumberStyle {
    public var locale: Locale
    public var _settings = _NumberSettings()

  public func precision(_ p: NumberFormatStyleConfiguration.Precision) -> Self { return _with { $0.precision = p } }
  public func grouping(_ g: NumberFormatStyleConfiguration.Grouping) -> Self { return _with { $0.grouping = g.on } }
  public func sign(strategy: NumberFormatStyleConfiguration.SignDisplayStrategy) -> Self { return _with { $0.sign = strategy } }
  public func notation(_ n: NumberFormatStyleConfiguration.Notation) -> Self { return _with { $0.notation = n } }
  public func decimalSeparator(strategy: NumberFormatStyleConfiguration.DecimalSeparatorDisplayStrategy) -> Self {
    return _with { $0.decimalAlways = strategy.always }
  }
  public func rounded(rule: FloatingPointRoundingRule = .toNearestOrEven, increment: Double? = nil) -> Self {
    return _with { $0.roundingRule = _ruleCode(rule); $0.roundingIncrement = increment }
  }
  public func scale(_ multiplicand: Double) -> Self { return _with { $0.scale = multiplicand } }
    public init(locale: Locale = .autoupdatingCurrent) { self.locale = locale }
    public func format(_ value: Decimal) -> String {
      // from the Decimal's own digits, which a Double would round
      return _formatNumber(NSDecimalNumber(decimal: value).doubleValue, _settings, locale: locale, defaultMaxFraction: 6,
                           exact: value.description)
    }
    public func locale(_ locale: Locale) -> FormatStyle { var s = self; s.locale = locale; return s }

    public struct Percent: Foundation.FormatStyle, Sendable, _BittenNumberStyle {
      public var locale: Locale
      public var _settings = _NumberSettings()

  public func precision(_ p: NumberFormatStyleConfiguration.Precision) -> Self { return _with { $0.precision = p } }
  public func grouping(_ g: NumberFormatStyleConfiguration.Grouping) -> Self { return _with { $0.grouping = g.on } }
  public func sign(strategy: NumberFormatStyleConfiguration.SignDisplayStrategy) -> Self { return _with { $0.sign = strategy } }
  public func notation(_ n: NumberFormatStyleConfiguration.Notation) -> Self { return _with { $0.notation = n } }
  public func decimalSeparator(strategy: NumberFormatStyleConfiguration.DecimalSeparatorDisplayStrategy) -> Self {
    return _with { $0.decimalAlways = strategy.always }
  }
  public func rounded(rule: FloatingPointRoundingRule = .toNearestOrEven, increment: Double? = nil) -> Self {
    return _with { $0.roundingRule = _ruleCode(rule); $0.roundingIncrement = increment }
  }
  public func scale(_ multiplicand: Double) -> Self { return _with { $0.scale = multiplicand } }
      public init(locale: Locale = .autoupdatingCurrent) { self.locale = locale }
      /// 0.12 is "12%": the value times 100, from its own digits.
      public func format(_ value: Decimal) -> String {
        return _formatNumber(NSDecimalNumber(decimal: value).doubleValue * 100, _settings, locale: locale, defaultMaxFraction: 6,
                             prefix: locale._percentAffixes.0, suffix: locale._percentAffixes.1, exact: value.description,
                             exactShift: 2)
      }
      public func locale(_ locale: Locale) -> Percent { var s = self; s.locale = locale; return s }
    }

    public struct Currency: Foundation.FormatStyle, Sendable, _BittenNumberStyle {
      public var locale: Locale
      public let currencyCode: String
      public var _settings = _NumberSettings()

  public func precision(_ p: NumberFormatStyleConfiguration.Precision) -> Self { return _with { $0.precision = p } }
  public func grouping(_ g: NumberFormatStyleConfiguration.Grouping) -> Self { return _with { $0.grouping = g.on } }
  public func sign(strategy: NumberFormatStyleConfiguration.SignDisplayStrategy) -> Self { return _with { $0.sign = strategy } }
  public func notation(_ n: NumberFormatStyleConfiguration.Notation) -> Self { return _with { $0.notation = n } }
  public func decimalSeparator(strategy: NumberFormatStyleConfiguration.DecimalSeparatorDisplayStrategy) -> Self {
    return _with { $0.decimalAlways = strategy.always }
  }
  public func rounded(rule: FloatingPointRoundingRule = .toNearestOrEven, increment: Double? = nil) -> Self {
    return _with { $0.roundingRule = _ruleCode(rule); $0.roundingIncrement = increment }
  }
  public func scale(_ multiplicand: Double) -> Self { return _with { $0.scale = multiplicand } }
      public init(code: String, locale: Locale = .autoupdatingCurrent) { currencyCode = code; self.locale = locale }
      public func format(_ value: Decimal) -> String {
        return _formatCurrency(NSDecimalNumber(decimal: value).doubleValue, currencyCode, _settings, locale, exact: value)
      }
      public func locale(_ locale: Locale) -> Currency { var s = self; s.locale = locale; return s }
    }
  }
  public func formatted() -> String { return FormatStyle().format(self) }
  public func formatted<S: Foundation.FormatStyle>(_ style: S) -> S.FormatOutput where S.FormatInput == Decimal {
    return style.format(self)
  }
  public init(_ value: String, format: FormatStyle, lenient: Bool = true) throws {
    guard let v = _parseNumber(value, locale: format.locale, lenient: lenient) else {
      throw _FormatError(description: "Cannot parse \(value) as a number")
    }
    self = NSDecimalNumber(value: v).decimalValue
  }
  public init(_ value: String, format: FormatStyle.Percent, lenient: Bool = true) throws {
    guard let v = _parseNumber(value, locale: format.locale, lenient: lenient) else {
      throw _FormatError(description: "Cannot parse \(value) as a percentage")
    }
    // "12%" is 0.12, "12" alone too
    self = Decimal(string: String(value.contains("%") ? v : v / 100)) ?? NSDecimalNumber(value: v).decimalValue
  }
  public init(_ value: String, format: FormatStyle.Currency, lenient: Bool = true) throws {
    guard let v = _parseCurrency(value, format.currencyCode, format.locale) else {
      throw _FormatError(description: "Cannot parse \(value) as an amount")
    }
    self = NSDecimalNumber(string: String(v)).decimalValue
  }
}
extension FormatStyle where Self == Decimal.FormatStyle {
  public static var number: Decimal.FormatStyle { return Decimal.FormatStyle() }
}
extension FormatStyle where Self == Decimal.FormatStyle.Percent {
  public static var percent: Decimal.FormatStyle.Percent { return Decimal.FormatStyle.Percent() }
}
extension FormatStyle where Self == Decimal.FormatStyle.Currency {
  public static func currency(code: String) -> Decimal.FormatStyle.Currency { return .init(code: code) }
}

// ---- byte counts ----

public struct ByteCountFormatStyle: FormatStyle, Sendable {
  public enum Style: Int, Codable, Hashable, Sendable { case file, memory, decimal, binary }
  /// The units a count may be shown in (the same bits as ByteCountFormatter's).
  /// (No units is all of them, as in Apple's: so is an array literal, which
  /// starts from the empty set: `[.kb, .mb]` allows every unit.)
  public struct Units: OptionSet, Codable, Hashable, Sendable {
    public var rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue == 0 ? 0x0FFFF : rawValue }
    public static var bytes: Units { return Units(rawValue: 1 << 0) }
    public static var kb: Units { return Units(rawValue: 1 << 1) }
    public static var mb: Units { return Units(rawValue: 1 << 2) }
    public static var gb: Units { return Units(rawValue: 1 << 3) }
    public static var tb: Units { return Units(rawValue: 1 << 4) }
    public static var pb: Units { return Units(rawValue: 1 << 5) }
    public static var eb: Units { return Units(rawValue: 1 << 6) }
    public static var zb: Units { return Units(rawValue: 1 << 7) }
    public static var ybOrHigher: Units { return Units(rawValue: 0x0FF << 8) }
    public static var all: Units { return Units(rawValue: 0x0FFFF) }
    public static var `default`: Units { return all }
  }
  public var style: Style
  public var allowedUnits: Units
  public var spellsOutZero: Bool
  public var includesActualByteCount: Bool
  public var locale: Locale

  public init(style: Style = .file, allowedUnits: Units = .all, spellsOutZero: Bool = true,
              includesActualByteCount: Bool = false, locale: Locale = .autoupdatingCurrent) {
    self.style = style
    self.allowedUnits = allowedUnits
    self.spellsOutZero = spellsOutZero
    self.includesActualByteCount = includesActualByteCount
    self.locale = locale
  }
  // The largest count each unit shows before the next one takes over,
  // allowing for the unit's rounding (999.95 MB would print as 1,000 MB).
  private static let maxDecimalSizes: [Double] = [999, 999499, 999949999, 999994999999, 999994999999999, 9.223372036854775807e18]
  private static let maxBinarySizes: [Double] = [1023, 1048063, 1073689395, 1099506259066, 1125894409284485, 9.223372036854775807e18]

  /// swift-foundation's algorithm: a zero spelled out (in the languages that
  /// spell it) with kB when kB is allowed, else bytes; otherwise the largest
  /// allowed unit the count reaches, with no, one or two fraction digits for
  /// kB, MB and larger, and the actual count in bytes after it when asked.
  public func format(_ value: Int64) -> String {
    let texts = _ByteCountLocale.for(locale)
    let lang = locale.languageCode ?? "en"
    if spellsOutZero && value == 0 { return allowedUnits.contains(.kb) ? texts.zeroKB : texts.zeroBytes }
    let decimal = style == .file || style == .decimal
    let maxSizes = decimal ? Self.maxDecimalSizes : Self.maxBinarySizes
    // the first allowed unit (counted as Apple's does: unit n's test is the
    // set holding bit n's value, so "all" alone starts at bytes)
    var best = 5
    for n in 0...5 where allowedUnits.contains(Units(rawValue: UInt(n))) { best = n; break }
    let magnitude = Swift.abs(Double(value))
    for (n, size) in maxSizes.enumerated() where allowedUnits.contains(Units(rawValue: 1 << UInt(n))) {
      best = n
      if magnitude < size { break }
    }
    var text: String
    if best == 0 {
      text = _byteText(value, texts, lang)
    } else {
      let unitValue = Double(value) / pow(decimal ? 1000 : 1024, Double(best))
      var settings = _NumberSettings()
      settings.precision = .fractionLength(0...(best == 1 ? 0 : best == 2 ? 1 : 2))
      let number = _formatNumber(unitValue, settings, locale: locale, defaultMaxFraction: 0)
      text = texts.units[best - 1].replacingOccurrences(of: "{0}", with: number)
    }
    if includesActualByteCount { text += texts.open + _byteText(value, texts, lang) + texts.close }
    return text
  }
  /// A count in bytes, its word in the count's plural category.
  private func _byteText(_ value: Int64, _ texts: _ByteCountLocale, _ lang: String) -> String {
    let n = _formatNumber(Double(value), _NumberSettings(), locale: locale, defaultMaxFraction: 0, exact: String(value))
    let sample = _pluralSample(value.magnitude, lang, region: locale.regionCode ?? "")
    let index = [0, 1, 2, 3, 5, 11, 100].firstIndex(of: sample) ?? 6
    return texts.bytes[index].replacingOccurrences(of: "{0}", with: n)
  }
  public func locale(_ locale: Locale) -> ByteCountFormatStyle { var s = self; s.locale = locale; return s }
  public func hash(into h: inout Hasher) { h.combine(style); h.combine(spellsOutZero); h.combine(includesActualByteCount) }
  public static func == (a: Self, b: Self) -> Bool {
    return a.style == b.style && a.spellsOutZero == b.spellsOutZero && a.includesActualByteCount == b.includesActualByteCount
      && a.allowedUnits.rawValue == b.allowedUnits.rawValue && a.locale == b.locale
  }
  enum CodingKeys: String, CodingKey { case style, spellsOutZero, includesActualByteCount }
  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    self.init(style: try c.decode(Style.self, forKey: .style), spellsOutZero: try c.decode(Bool.self, forKey: .spellsOutZero),
              includesActualByteCount: try c.decode(Bool.self, forKey: .includesActualByteCount))
  }
  public func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(style, forKey: .style)
    try c.encode(spellsOutZero, forKey: .spellsOutZero)
    try c.encode(includesActualByteCount, forKey: .includesActualByteCount)
  }
}
extension _ByteCountLocale {
  /// The locale's row: by identifier, then by language; en_US otherwise.
  static func `for`(_ locale: Locale) -> _ByteCountLocale {
    let id = locale.identifier.split(separator: "@").first.map(String.init)?.replacingOccurrences(of: "-", with: "_") ?? ""
    if let row = _byteCountLocales.first(where: { $0.id == id }) { return row }
    let lang = locale.languageCode ?? "en"
    return _byteCountLocales.first(where: { $0.id.hasPrefix(lang + "_") }) ?? _byteCountLocales[0]
  }
}

/// Which of the sample counts 0, 1, 2, 3, 5, 11 and 100 shares a whole
/// number's plural category in a language (CLDR's rules for integers).
internal func _pluralSample(_ n: UInt64, _ lang: String, region: String = "") -> Int {
  let m10 = n % 10, m100 = n % 100
  switch lang {
  case "ja", "zh", "ko", "th", "vi", "id", "ms", "my", "lo", "km": return 100
  case "fr", "hi", "bn", "fa", "gu", "kn", "zu", "am": return n <= 1 ? 1 : 100
  case "pt": return (region == "PT" ? n == 1 : n <= 1) ? 1 : 100
  case "ru", "uk", "be":
    if m10 == 1 && m100 != 11 { return 1 }
    if (2...4).contains(m10) && !(12...14).contains(m100) { return 2 }
    return 5
  case "pl":
    if n == 1 { return 1 }
    if (2...4).contains(m10) && !(12...14).contains(m100) { return 2 }
    return 5
  case "cs", "sk": return n == 1 ? 1 : (2...4).contains(n) ? 2 : 100
  case "he": return n == 1 ? 1 : n == 2 ? 2 : 100
  case "ar":
    if n <= 2 { return Int(n) }
    if (3...10).contains(m100) { return 3 }
    if (11...99).contains(m100) { return 11 }
    return 100
  case "ro": return n == 1 ? 1 : n == 0 || (2...19).contains(m100) ? 2 : 100
  default: return n == 1 ? 1 : 100
  }
}

/// A list item, isolated (U+2068 ... U+2069) when it holds a letter written
/// the other way from the locale's language (ICU's rule: Latin in Hebrew,
/// Hebrew in English).
internal func _listItem(_ item: String, _ lang: String) -> String {
  let rtlLocale = ["he", "iw", "ar", "fa", "ur", "yi", "ps", "sd", "ug", "dv", "ckb"].contains(lang)
  func rtl(_ v: UInt32) -> Bool {
    return (0x0590...0x08FF).contains(v) || (0xFB1D...0xFDFF).contains(v) || (0xFE70...0xFEFF).contains(v)
  }
  for u in item.unicodeScalars {
    let strongRTL = rtl(u.value)
    let strongLTR = !strongRTL && (u.properties.isAlphabetic || (0xE000...0xF8FF).contains(u.value))
    if rtlLocale ? strongLTR : strongRTL { return "\u{2068}" + item + "\u{2069}" }
  }
  return item
}

/// The join before a list's last item, changed by that item as ICU does:
/// Spanish "y" is "e" before an i sound ("e iglesia", "e hijo", but "y
/// hielo"), "o" is "u" before an o sound or 8 or 11 ("u ola", "u 8");
/// Hebrew "ו-" loses its hyphen before a Hebrew word.
internal func _listJoin(_ join: String, before item: String, _ lang: String) -> String {
  let low = item.lowercased()
  switch (lang, join) {
  case ("es", " y "):
    let s = Array(low)
    let e = s.first == "i" || (s.count >= 2 && s[0] == "h" && s[1] == "i" && (s.count == 2 || (s[2] != "a" && s[2] != "e")))
    return e ? " e " : join
  case ("es", " o "):
    return low.hasPrefix("o") || low.hasPrefix("ho") || low.hasPrefix("8") || low == "11" ? " u " : join
  case ("he", _) where join.hasSuffix("\u{5D5}-"):
    if let first = item.unicodeScalars.first, (0x05D0...0x05EA).contains(first.value) { return String(join.dropLast()) }
    return join
  default: return join
  }
}

extension _ListCompactLocale {
  /// The locale's row: by identifier, then by language; en_US otherwise.
  static func `for`(_ locale: Locale) -> _ListCompactLocale {
    let lang = locale.languageCode ?? "en", id = lang + "_" + (locale.regionCode ?? "")
    if let row = _listCompactLocales.first(where: { $0.id == id }) { return row }
    return _listCompactLocales.first(where: { $0.id.hasPrefix(lang + "_") }) ?? _listCompactLocales[0]
  }
}

extension FormatStyle where Self == ByteCountFormatStyle {
  public static func byteCount(style: ByteCountFormatStyle.Style, allowedUnits: ByteCountFormatStyle.Units = .all,
                               spellsOutZero: Bool = true, includesActualByteCount: Bool = false) -> ByteCountFormatStyle {
    return ByteCountFormatStyle(style: style, allowedUnits: allowedUnits, spellsOutZero: spellsOutZero,
                                includesActualByteCount: includesActualByteCount)
  }
}

// ---- lists ----

public struct StringStyle: FormatStyle, Sendable {
  public init() {}
  public func format(_ value: String) -> String { return value }
}

public struct ListFormatStyle<Style: FormatStyle, Base: Sequence>: FormatStyle
  where Style.FormatInput == Base.Element, Style.FormatOutput == String
{
  public enum Width: Int, Codable, Hashable, Sendable { case standard, short, narrow }
  public enum ListType: Int, Codable, Hashable, Sendable { case and, or }

  public var width: Width
  public var listType: ListType
  public var locale: Locale
  internal let memberStyle: Style

  public init(memberStyle: Style) {
    self.memberStyle = memberStyle
    width = .standard
    listType = .and
    locale = .autoupdatingCurrent
  }

  public func format(_ value: Base) -> String {
    // the locale's joins (CLDR): between two items, and between the first
    // two, middle and last two of a longer list
    let row = _ListCompactLocale.for(locale)
    let lang = locale.languageCode ?? "en"
    let raw = value.map { memberStyle.format($0) }
    let items = raw.map { _listItem($0, lang) }
    let at = (listType.rawValue * 3 + width.rawValue) * 4
    switch items.count {
    case 0: return ""
    case 1: return items[0]
    case 2: return items[0] + _listJoin(row.lists[at], before: raw[1], lang) + items[1]
    default:
      var out = items[0] + row.lists[at + 1] + items[1]
      for i in 2..<items.count {
        out += (i == items.count - 1 ? _listJoin(row.lists[at + 3], before: raw[i], lang) : row.lists[at + 2]) + items[i]
      }
      return out
    }
  }
  public func locale(_ locale: Locale) -> ListFormatStyle {
    var s = self
    s.locale = locale
    return s
  }

  // FormatStyle is Codable and Hashable: lists compare and code by their settings.
  public static func == (a: ListFormatStyle, b: ListFormatStyle) -> Bool {
    return a.width == b.width && a.listType == b.listType && a.locale == b.locale
  }
  public func hash(into h: inout Hasher) {
    h.combine(width)
    h.combine(listType)
  }
  enum CodingKeys: String, CodingKey { case width, listType }
  public init(from decoder: Decoder) throws {
    throw _FormatError(description: "ListFormatStyle cannot be decoded here")
  }
  public func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(width, forKey: .width)
    try c.encode(listType, forKey: .listType)
  }
}

extension FormatStyle {
  public static func list<Base: Sequence>(type: ListFormatStyle<StringStyle, Base>.ListType,
                                          width: ListFormatStyle<StringStyle, Base>.Width = .standard)
    -> ListFormatStyle<StringStyle, Base> where Self == ListFormatStyle<StringStyle, Base>, Base.Element == String
  {
    var s = ListFormatStyle<StringStyle, Base>(memberStyle: StringStyle())
    s.listType = type
    s.width = width
    return s
  }
  public static func list<MemberStyle: FormatStyle, Base: Sequence>(memberStyle: MemberStyle,
                                                                   type: ListFormatStyle<MemberStyle, Base>.ListType,
                                                                   width: ListFormatStyle<MemberStyle, Base>.Width = .standard)
    -> ListFormatStyle<MemberStyle, Base> where Self == ListFormatStyle<MemberStyle, Base>
  {
    var s = ListFormatStyle<MemberStyle, Base>(memberStyle: memberStyle)
    s.listType = type
    s.width = width
    return s
  }
}

extension Sequence {
  public func formatted<S: FormatStyle>(_ style: S) -> S.FormatOutput where S.FormatInput == Self {
    return style.format(self)
  }
}
extension Sequence where Element == String {
  public func formatted() -> String {
    return ListFormatStyle<StringStyle, Self>(memberStyle: StringStyle()).format(self)
  }
}

// ---- dates ----

extension Date {
  public struct FormatStyle: Foundation.FormatStyle, Sendable {
    public struct DateStyle: Codable, Hashable, Sendable {
      internal let rawValue: Int
      public static var omitted: DateStyle { return DateStyle(rawValue: 0) }
      public static var numeric: DateStyle { return DateStyle(rawValue: 1) }
      public static var abbreviated: DateStyle { return DateStyle(rawValue: 2) }
      public static var long: DateStyle { return DateStyle(rawValue: 3) }
      public static var complete: DateStyle { return DateStyle(rawValue: 4) }
    }
    public struct TimeStyle: Codable, Hashable, Sendable {
      internal let rawValue: Int
      public static var omitted: TimeStyle { return TimeStyle(rawValue: 0) }
      public static var shortened: TimeStyle { return TimeStyle(rawValue: 1) }
      public static var standard: TimeStyle { return TimeStyle(rawValue: 2) }
      public static var complete: TimeStyle { return TimeStyle(rawValue: 3) }
    }

    /// The fields a style built field by field shows, and how.
    public struct Symbol: Sendable {
      public struct Era: Codable, Hashable, Sendable { let w: Int; public static var abbreviated: Era { .init(w: 0) }; public static var wide: Era { .init(w: 1) }; public static var narrow: Era { .init(w: 2) } }
      public struct Year: Codable, Hashable, Sendable { let w: Int; public static var defaultDigits: Year { .init(w: 0) }; public static var twoDigits: Year { .init(w: 1) }; public static func padded(_ n: Int) -> Year { .init(w: 100 + n) } }
      public struct Month: Codable, Hashable, Sendable {
        let w: Int
        public static var defaultDigits: Month { .init(w: 0) }; public static var twoDigits: Month { .init(w: 1) }
        public static var abbreviated: Month { .init(w: 2) }; public static var wide: Month { .init(w: 3) }; public static var narrow: Month { .init(w: 4) }
      }
      public struct Day: Codable, Hashable, Sendable { let w: Int; public static var defaultDigits: Day { .init(w: 0) }; public static var twoDigits: Day { .init(w: 1) }; public static var ordinalOfDayInMonth: Day { .init(w: 2) } }
      public struct DayOfYear: Codable, Hashable, Sendable { let w: Int; public static var defaultDigits: DayOfYear { .init(w: 0) }; public static var twoDigits: DayOfYear { .init(w: 1) }; public static var threeDigits: DayOfYear { .init(w: 2) } }
      public struct Weekday: Codable, Hashable, Sendable {
        let w: Int
        public static var abbreviated: Weekday { .init(w: 0) }; public static var wide: Weekday { .init(w: 1) }
        public static var narrow: Weekday { .init(w: 2) }; public static var short: Weekday { .init(w: 3) }; public static var oneDigit: Weekday { .init(w: 4) }
      }
      public struct Hour: Codable, Hashable, Sendable {
        let w: Int
        public static var defaultDigits: Hour { .init(w: 0) }
        public static func defaultDigits(amPM: AMPMStyle) -> Hour { .init(w: amPM.w == 0 ? 10 : 0) }
        public static func twoDigits(amPM: AMPMStyle) -> Hour { .init(w: amPM.w == 0 ? 11 : 1) }
        public struct AMPMStyle: Codable, Hashable, Sendable { let w: Int; public static var omitted: AMPMStyle { .init(w: 0) }; public static var narrow: AMPMStyle { .init(w: 1) }; public static var abbreviated: AMPMStyle { .init(w: 2) }; public static var wide: AMPMStyle { .init(w: 3) } }
      }
      public struct Minute: Codable, Hashable, Sendable { let w: Int; public static var defaultDigits: Minute { .init(w: 0) }; public static var twoDigits: Minute { .init(w: 1) } }
      public struct Second: Codable, Hashable, Sendable { let w: Int; public static var defaultDigits: Second { .init(w: 0) }; public static var twoDigits: Second { .init(w: 1) } }
      /// (w: 0 "z", 1 "zzzz", 2 "v", 3 "vvvv", 4 "Z", 5 "ZZZZZ", 6 "O", 7 "OOOO",
      /// 8 "V", 9 "VV", 10 "VVV", 11 "VVVV"; -1 omitted)
      public struct TimeZone: Codable, Hashable, Sendable {
        let w: Int
        public enum Width: Sendable { case short, long }
        public static var abbreviated: TimeZone { .init(w: 0) }
        public static func specificName(_ width: Width) -> TimeZone { .init(w: width == .short ? 0 : 1) }
        public static func genericName(_ width: Width) -> TimeZone { .init(w: width == .short ? 2 : 3) }
        public static func iso8601(_ width: Width) -> TimeZone { .init(w: width == .short ? 4 : 5) }
        public static func localizedGMT(_ width: Width) -> TimeZone { .init(w: width == .short ? 6 : 7) }
        public static func identifier(_ width: Width) -> TimeZone { .init(w: width == .short ? 8 : 9) }
        public static var exemplarLocation: TimeZone { .init(w: 10) }
        public static var genericLocation: TimeZone { .init(w: 11) }
        public static var omitted: TimeZone { .init(w: -1) }
      }
    }

    public var date: DateStyle?
    public var time: TimeStyle?
    public var locale: Locale
    public var timeZone: Foundation.TimeZone
    public var calendar: Calendar
    internal var _fields: [String: Int] = [:]

    public init(date: DateStyle? = nil, time: TimeStyle? = nil, locale: Locale = .autoupdatingCurrent,
                calendar: Calendar = .autoupdatingCurrent, timeZone: Foundation.TimeZone = .autoupdatingCurrent) {
      self.date = date
      self.time = time
      self.locale = locale
      self.calendar = calendar
      self.timeZone = timeZone
    }

    public func format(_ value: Date) -> String {
      let d = date ?? (time == nil ? .numeric : .omitted)
      let t = time ?? (date == nil ? .shortened : .omitted)
      if _localizedPatterns(locale), let text = _formatLocalized(value, date: d, time: t) { return text }
      let c = _DateParts(value, timeZone)
      if !_fields.isEmpty { return _formatFields(c) }
      return _formatDate(c, date: d, time: t, locale: locale)
    }
    public func locale(_ locale: Locale) -> FormatStyle { var s = self; s.locale = locale; return s }

    internal func adding(_ key: String, _ w: Int) -> FormatStyle { var s = self; s._fields[key] = w; return s }
    public func era(_ f: Symbol.Era = .abbreviated) -> FormatStyle { return adding("G", f.w) }
    public func year(_ f: Symbol.Year = .defaultDigits) -> FormatStyle { return adding("y", f.w) }
    public func month(_ f: Symbol.Month = .abbreviated) -> FormatStyle { return adding("M", f.w) }
    public func day(_ f: Symbol.Day = .defaultDigits) -> FormatStyle { return adding("d", f.w) }
    public func dayOfYear(_ f: Symbol.DayOfYear = .defaultDigits) -> FormatStyle { return adding("D", f.w) }
    public func weekday(_ f: Symbol.Weekday = .abbreviated) -> FormatStyle { return adding("E", f.w) }
    public func hour(_ f: Symbol.Hour = .defaultDigits(amPM: .abbreviated)) -> FormatStyle { return adding("h", f.w) }
    public func minute(_ f: Symbol.Minute = .twoDigits) -> FormatStyle { return adding("m", f.w) }
    public func second(_ f: Symbol.Second = .twoDigits) -> FormatStyle { return adding("s", f.w) }
    public func timeZone(_ f: Symbol.TimeZone = .specificName(.short)) -> FormatStyle { return adding("z", f.w) }
    /// (Symbol widths: Q oneDigit 1 ... narrow 5; week 0, 1 or 2 for the
    /// week of the month; a fraction is its pattern, "SSS" or "AAA")
    public func quarter(_ f: Symbol.Quarter = .abbreviated) -> FormatStyle {
      var s = self; s._fields["Q"] = f.w < 0 ? nil : f.w - 1; return s
    }
    public func week(_ f: Symbol.Week = .defaultDigits) -> FormatStyle {
      var s = self; s._fields["w"] = nil; s._fields["W"] = nil
      if f.w >= 0 { s._fields[f.w == 2 ? "W" : "w"] = f.w }
      return s
    }
    public func secondFraction(_ f: Symbol.SecondFraction) -> FormatStyle {
      var s = self; s._fields["S"] = nil; s._fields["A"] = nil
      if let c = f.pattern.first { s._fields[String(c)] = f.pattern.count }
      return s
    }

    /// The skeleton of the fields asked for or of the styles ("yMMMd",
    /// "jmmss"), nil where the locale tables have none (eras, narrow or
    /// padded fields, zones).
    internal func _skeletons(date d: DateStyle, time t: TimeStyle) -> (date: String, time: String)? {
      if _fields.isEmpty {
        let date = ["", "yMd", "yMMMd", "yMMMMd", "yMMMMdEEEE"][d.rawValue]
        return (date, ["", "jmm", "jmmss", "jmmss"][t.rawValue])
      }
      var date = "", time = ""
      for (k, w) in _fields {
        switch (k, w) {
        case ("y", 0), ("d", 0): break
        case ("M", 0...3), ("E", 0), ("E", 1), ("h", 0), ("h", 10), ("m", _), ("s", _): break
        default: return nil
        }
      }
      if _fields["y"] != nil { date += "y" }
      if let m = _fields["M"] { date += String(repeating: "M", count: m + 1) }
      if _fields["d"] != nil { date += "d" }
      if let e = _fields["E"] { date += e == 1 ? "EEEE" : "E" }
      switch (_fields["h"] != nil, _fields["m"] != nil, _fields["s"] != nil) {
      case (false, false, false): break
      case (true, true, false): time = "jmm"
      case (true, true, true): time = "jmmss"
      default: return nil
      }
      return (date, time)
    }

    /// Formats with the locale's own pattern for the skeleton (generated
    /// from CLDR, which also joins a date and a time the locale's way:
    /// "14. November 2023 um 22:13") through DateFormatter.
    internal func _formatLocalized(_ value: Date, date d: DateStyle, time t: TimeStyle) -> String? {
      guard let (dateSkeleton, timeSkeleton) = _skeletons(date: d, time: t), !(dateSkeleton + timeSkeleton).isEmpty,
            let pattern = DateFormatter.dateFormat(fromTemplate: dateSkeleton + timeSkeleton, options: 0, locale: locale),
            !pattern.isEmpty else { return nil }
      let f = DateFormatter()
      f.locale = locale
      f.timeZone = timeZone
      // a style's time takes the hour in its fewest digits ("4:07", where the
      // locale's skeleton pads it: "04:07"); a field-by-field hour keeps it
      f.dateFormat = _fields.isEmpty ? _oneDigitHour(pattern) : pattern
      let text = f.string(from: value)
      return _fields.isEmpty && t.rawValue == 3 ? text + " " + _DateParts(value, timeZone).zoneName : text
    }

    /// The second's fraction to so many digits, truncated, at millisecond
    /// precision (as ICU keeps it).
    internal func _fractionDigits(_ date: Date, _ digits: Int) -> String {
      // whole milliseconds of the date, as ICU counts them
      let ms = Int((date.timeIntervalSince1970 * 1000).rounded(.down)) % 1000
      let msOfSecond = ms < 0 ? ms + 1000 : ms
      var text = String(repeating: "0", count: Swift.max(0, 3 - "\(msOfSecond)".count)) + "\(msOfSecond)"
      if digits <= 3 { text = String(text.prefix(digits)) } else { text += String(repeating: "0", count: digits - 3) }
      return text
    }

    /// en_US's patterns for the fields asked for (ICU's skeletons).
    internal func _formatFields(_ c: _DateParts) -> String {
      var datePart = ""
      let month = _fields["M"], day = _fields["d"], year = _fields["y"], weekday = _fields["E"]
      func monthText(_ w: Int) -> String {
        switch w {
        case 0: return "\(c.month)"
        case 1: return c.month < 10 ? "0\(c.month)" : "\(c.month)"
        case 2: return String(_monthNames[c.month - 1].prefix(3))
        case 4: return String(_monthNames[c.month - 1].prefix(1))
        default: return _monthNames[c.month - 1]
        }
      }
      func dayText(_ w: Int) -> String { return w == 1 && c.day < 10 ? "0\(c.day)" : "\(c.day)" }
      func yearText(_ w: Int) -> String {
        if w == 1 { let y = c.year % 100; return y < 10 ? "0\(y)" : "\(y)" }
        if w > 100 && w < 200 { let t = "\(c.year)"; return String(repeating: "0", count: Swift.max(0, w - 100 - t.count)) + t }
        return "\(c.year)"
      }
      let numericMonth = month.map { $0 <= 1 } ?? false
      switch (year, month, day) {
      case let (y?, m?, d?):
        datePart = numericMonth ? "\(monthText(m))/\(dayText(d))/\(yearText(y))" : "\(monthText(m)) \(dayText(d)), \(yearText(y))"
      case let (nil, m?, d?): datePart = numericMonth ? "\(monthText(m))/\(dayText(d))" : "\(monthText(m)) \(dayText(d))"
      case let (y?, m?, nil): datePart = numericMonth ? "\(monthText(m))/\(yearText(y))" : "\(monthText(m)) \(yearText(y))"
      case let (y?, nil, nil): datePart = yearText(y)
      case let (nil, m?, nil): datePart = monthText(m)
      case let (nil, nil, d?): datePart = dayText(d)
      case let (y?, nil, d?): datePart = "\(dayText(d)) \(yearText(y))"
      default: break
      }
      if let w = weekday {
        let name = _dayNames[c.weekday]
        let text = w == 1 ? name : w == 2 ? String(name.prefix(1)) : w == 3 ? String(name.prefix(2)) : w == 4 ? "\(c.weekday + 1)" : String(name.prefix(3))
        datePart = datePart.isEmpty ? text : "\(text), \(datePart)"
      }
      if let e = _fields["G"] { datePart += (datePart.isEmpty ? "" : " ") + (e == 1 ? "Anno Domini" : e == 2 ? "A" : "AD") }
      // fields the pattern has no place for go after it, as ICU's pattern
      // generator appends them ("Nov 14, 2023 (quarter: Q4)")
      var cal = calendar
      cal.timeZone = timeZone
      func padded(_ v: Int, _ n: Int) -> String { let t = "\(v)"; return String(repeating: "0", count: Swift.max(0, n - t.count)) + t }
      if let q = _fields["Q"] {
        let n = (c.month - 1) / 3 + 1
        let text = q == 0 || q == 4 ? "\(n)" : q == 1 ? padded(n, 2) : q == 3 ? ["1st", "2nd", "3rd", "4th"][n - 1] + " quarter" : "Q\(n)"
        if datePart.isEmpty { datePart = text }
        else if month == nil && day == nil && weekday == nil && year != nil && _fields["G"] == nil { datePart = text + " " + datePart }
        else { datePart += " (quarter: \(text))" }
      }
      if let w = _fields["w"] {
        let text = padded(cal.component(.weekOfYear, from: c.date), w == 1 ? 2 : 1)
        datePart += datePart.isEmpty ? text : " (week: \(text))"
      }
      if _fields["W"] != nil {
        let text = "\(cal.component(.weekOfMonth, from: c.date))"
        datePart += datePart.isEmpty ? text : " \u{251C}week of month: \(text)\u{2524}"
      }
      if let dy = _fields["D"] {
        let text = padded(c.dayOfYear, dy == 1 ? 2 : dy == 2 ? 3 : 1)
        datePart += datePart.isEmpty ? text : " \u{251C}day of year: \(text)\u{2524}"
      }
      var timePart = ""
      let hour = _fields["h"], minute = _fields["m"], second = _fields["s"]
      if hour != nil || minute != nil || second != nil {
        var pieces: [String] = []
        // The marker can be left out of a 12-hour clock; the clock stays the locale's.
        let twelve = !_uses24HourClock(locale)
        let ampm = twelve && (hour.map { $0 < 10 } ?? false)
        if let h = hour {
          let v = twelve ? (c.hour % 12 == 0 ? 12 : c.hour % 12) : c.hour
          pieces.append(h % 10 == 1 && v < 10 ? "0\(v)" : "\(v)")
        }
        if minute != nil { pieces.append(c.minute < 10 ? "0\(c.minute)" : "\(c.minute)") }
        if second != nil {
          var text = minute == nil && hour == nil ? "\(c.second)" : (c.second < 10 ? "0\(c.second)" : "\(c.second)")
          if let digits = _fields["S"] { text += "." + _fractionDigits(c.date, digits) }
          pieces.append(text)
        }
        timePart = pieces.joined(separator: ":")
        if ampm { timePart += c.hour < 12 ? "\u{202F}AM" : "\u{202F}PM" }
      }
      if let digits = _fields["A"] {
        // milliseconds since the day began, at least so many digits
        let ms = Int((c.date.timeIntervalSince1970 * 1000).rounded(.down) - (cal.startOfDay(for: c.date).timeIntervalSince1970 * 1000).rounded(.down))
        timePart += (timePart.isEmpty ? "" : " ") + padded(ms, digits)
      }
      if _fields["z"] != nil { timePart += (timePart.isEmpty ? "" : " ") + c.zoneName }
      if datePart.isEmpty { return timePart }
      if timePart.isEmpty { return datePart }
      // a weekday alone goes before the time with a space ("Thu 10:13:20")
      if year == nil && month == nil && day == nil && weekday != nil { return datePart + " " + timePart }
      // a named month joins its time with " at " ("Nov 14 at 10:13 PM")
      return datePart + (month != nil && !numericMonth ? " at " : ", ") + timePart
    }
  }

  public func formatted() -> String { return FormatStyle(date: .numeric, time: .shortened).format(self) }
  public func formatted(date: FormatStyle.DateStyle, time: FormatStyle.TimeStyle) -> String {
    return FormatStyle(date: date, time: time).format(self)
  }
  public func formatted<S: Foundation.FormatStyle>(_ style: S) -> S.FormatOutput where S.FormatInput == Date {
    return style.format(self)
  }
  /// A date parsed by a strategy (`Date("...", strategy: .iso8601)`).
  public init<T: Foundation.ParseStrategy>(_ value: T.ParseInput, strategy: T) throws where T.ParseOutput == Date {
    self = try strategy.parse(value)
  }
}

extension Date.FormatStyle: Hashable {
  public static func == (a: Date.FormatStyle, b: Date.FormatStyle) -> Bool {
    return a.date == b.date && a.time == b.time && a.locale == b.locale && a.timeZone == b.timeZone && a._fields == b._fields
  }
  public func hash(into h: inout Hasher) { h.combine(date); h.combine(time); h.combine(_fields) }
}
extension Date.FormatStyle: Codable {
  enum CodingKeys: String, CodingKey { case date, time }
  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    self.init(date: try c.decodeIfPresent(DateStyle.self, forKey: .date), time: try c.decodeIfPresent(TimeStyle.self, forKey: .time))
  }
  public func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encodeIfPresent(date, forKey: .date)
    try c.encodeIfPresent(time, forKey: .time)
  }
}

extension FormatStyle where Self == Date.FormatStyle {
  public static var dateTime: Date.FormatStyle { return Date.FormatStyle() }
}

private let _monthNames = ["January", "February", "March", "April", "May", "June", "July", "August", "September",
                           "October", "November", "December"]
private let _dayNames = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

/// A date's fields in a time zone.
internal struct _DateParts {
  var year = 0, month = 1, day = 1, hour = 0, minute = 0, second = 0, weekday = 0, dayOfYear = 1, offset = 0
  var zoneName = "GMT"
  var date = Date(timeIntervalSinceReferenceDate: 0)
  init(_ value: Date, _ zone: TimeZone) {
    date = value
    offset = zone.secondsFromGMT(for: value)
    var t = time_t((value.timeIntervalSince1970 + Double(offset)).rounded(.down))
    var tmv = tm()
    gmtime_r(&t, &tmv)
    year = Int(tmv.tm_year) + 1900
    month = Int(tmv.tm_mon) + 1
    day = Int(tmv.tm_mday)
    hour = Int(tmv.tm_hour)
    minute = Int(tmv.tm_min)
    second = Int(tmv.tm_sec)
    weekday = Int(tmv.tm_wday)
    dayOfYear = Int(tmv.tm_yday) + 1
    let off = offset / 60
    zoneName = off == 0 ? "GMT" : "GMT\(off < 0 ? "-" : "+")\(Swift.abs(off) / 60)\(Swift.abs(off) % 60 == 0 ? "" : ":\(Swift.abs(off) % 60)")"
  }
}

/// Whether Date.FormatStyle takes the locale's generated patterns rather than
/// the built-in en_US ones: any locale but English, and the English ones
/// with their own data.
internal func _localizedPatterns(_ locale: Locale) -> Bool {
  let lang = locale.languageCode ?? "en"
  if lang != "en" { return true }
  return ["GB", "AU", "CA", "IN"].contains(locale.regionCode ?? "")
}

/// A date pattern with its two-digit hours ("HH", "hh") made one-digit,
/// quoted literals left alone.
internal func _oneDigitHour(_ p: String) -> String {
  var out = "", quoted = false, prev: Character? = nil
  for ch in p {
    if ch == "'" { quoted.toggle() }
    if !quoted && (ch == "H" || ch == "h") && prev == ch { continue }
    out.append(ch)
    prev = ch == "'" ? nil : ch
  }
  return out
}

/// Whether the locale's clock runs to 24 hours (its "j" hour).
internal func _uses24HourClock(_ locale: Locale) -> Bool {
  switch (locale.languageCode ?? "en", locale.regionCode ?? "") {
  case ("en", "GB"), ("en", "IE"), ("de", _), ("fr", _), ("es", _), ("it", _), ("pt", _), ("ru", _), ("ja", _): return true
  default: return false
  }
}

/// The locale's patterns (CLDR, as ICU's skeletons give them). en_US:
/// "11/26/2026", "Nov 26, 2026", "November 26, 2026", "Thursday, November
/// 26, 2026"; "3:05 PM", "3:05:09 PM", "3:05:09 PM GMT+1"; a date other
/// than a numeric one joins its time with " at ". British English, German
/// and French put the day first and use a 24-hour clock.
internal func _formatDate(_ c: _DateParts, date: Date.FormatStyle.DateStyle, time: Date.FormatStyle.TimeStyle,
                          locale: Locale = Locale(identifier: "en_US")) -> String {
  let sym = _CalendarSymbols.for(locale)
  let lang = locale.languageCode ?? "en", region = locale.regionCode ?? ""
  func two(_ v: Int) -> String { return v < 10 ? "0\(v)" : "\(v)" }
  let month = sym.months[c.month - 1], short = sym.shortMonths[c.month - 1], weekday = sym.weekdays[c.weekday]
  var datePart = "", joiner = ", ", twentyFour = true
  switch (lang, region) {
  case ("de", _):
    switch date.rawValue {
    case 1: datePart = "\(c.day).\(c.month).\(c.year)"
    case 2: datePart = "\(c.day). \(short) \(c.year)"
    case 3: datePart = "\(c.day). \(month) \(c.year)"
    case 4: datePart = "\(weekday), \(c.day). \(month) \(c.year)"
    default: break
    }
    if date.rawValue >= 3 { joiner = " um " }
  case ("fr", _):
    switch date.rawValue {
    case 1: datePart = "\(two(c.day))/\(two(c.month))/\(c.year)"
    case 2: datePart = "\(c.day) \(short) \(c.year)"
    case 3: datePart = "\(c.day) \(month) \(c.year)"
    case 4: datePart = "\(weekday) \(c.day) \(month) \(c.year)"
    default: break
    }
    if date.rawValue >= 3 { joiner = " à " }
  case ("en", "GB"), ("en", "IE"), ("en", "AU"), ("en", "NZ"):
    switch date.rawValue {
    case 1: datePart = "\(two(c.day))/\(two(c.month))/\(c.year)"
    case 2: datePart = "\(c.day) \(short) \(c.year)"
    case 3: datePart = "\(c.day) \(month) \(c.year)"
    case 4: datePart = "\(weekday) \(c.day) \(month) \(c.year)"
    default: break
    }
    if date.rawValue >= 2 { joiner = " at " }
  default:
    twentyFour = false
    switch date.rawValue {
    case 1: datePart = "\(c.month)/\(c.day)/\(c.year)"
    case 2: datePart = "\(short) \(c.day), \(c.year)"
    case 3: datePart = "\(month) \(c.day), \(c.year)"
    case 4: datePart = "\(weekday), \(month) \(c.day), \(c.year)"
    default: break
    }
    if date.rawValue >= 2 { joiner = " at " }
  }
  var parts: [String] = []
  if !datePart.isEmpty { parts.append(datePart) }
  if time.rawValue > 0 {
    let mm = two(c.minute), ss = two(c.second)
    var t: String
    if twentyFour {
      // the hour as the locale's skeleton gives it: "H" in German, "HH" elsewhere
      let h = lang == "de" ? "\(c.hour)" : two(c.hour)
      t = time.rawValue == 1 ? "\(h):\(mm)" : "\(h):\(mm):\(ss)"
    } else {
      let h = c.hour % 12 == 0 ? 12 : c.hour % 12
      t = time.rawValue == 1 ? "\(h):\(mm)" : "\(h):\(mm):\(ss)"
      t += "\u{202F}" + (c.hour < 12 ? sym.am : sym.pm)
    }
    if time.rawValue == 3 { t += " " + c.zoneName }
    parts.append(t)
  }
  return parts.joined(separator: joiner)
}

// ---- ISO 8601 ----

extension Date {
  /// "2026-11-26T05:04:03Z": the date, time and zone with the chosen
  /// separators; parsing takes the same shape.
  public struct ISO8601FormatStyle: Foundation.FormatStyle, Sendable {
    public enum DateSeparator: String, Codable, Hashable, Sendable { case dash = "-", omitted = "" }
    public enum DateTimeSeparator: String, Codable, Hashable, Sendable { case standard = "'T'", space = "' '" }
    public enum TimeSeparator: String, Codable, Hashable, Sendable { case colon = ":", omitted = "" }
    public enum TimeZoneSeparator: String, Codable, Hashable, Sendable { case colon = ":", omitted = "" }

    public var dateSeparator: DateSeparator
    public var dateTimeSeparator: DateTimeSeparator
    public var timeSeparator: TimeSeparator
    public var timeZoneSeparator: TimeZoneSeparator
    public var includingFractionalSeconds: Bool
    public var timeZone: TimeZone

    public init(dateSeparator: DateSeparator = .dash, dateTimeSeparator: DateTimeSeparator = .standard,
                timeSeparator: TimeSeparator = .colon, timeZoneSeparator: TimeZoneSeparator = .omitted,
                includingFractionalSeconds: Bool = false, timeZone: TimeZone = TimeZone(secondsFromGMT: 0)!) {
      self.dateSeparator = dateSeparator
      self.dateTimeSeparator = dateTimeSeparator
      self.timeSeparator = timeSeparator
      self.timeZoneSeparator = timeZoneSeparator
      self.includingFractionalSeconds = includingFractionalSeconds
      self.timeZone = timeZone
    }

    internal var _dateTimeSeparator: String { return dateTimeSeparator == .standard ? "T" : " " }
    /// The parts asked for one by one (all of them when none was).
    internal var _parts: Set<String> = []

    internal func adding(_ p: String) -> ISO8601FormatStyle { var s = self; s._parts.insert(p); return s }
    public func year() -> ISO8601FormatStyle { return adding("year") }
    public func month() -> ISO8601FormatStyle { return adding("month") }
    public func day() -> ISO8601FormatStyle { return adding("day") }
    public func weekOfYear() -> ISO8601FormatStyle { return adding("week") }
    public func time(includingFractionalSeconds: Bool) -> ISO8601FormatStyle {
      var s = adding("time")
      s.includingFractionalSeconds = includingFractionalSeconds
      return s
    }
    public func timeZone(separator: TimeZoneSeparator) -> ISO8601FormatStyle {
      var s = adding("zone")
      s.timeZoneSeparator = separator
      return s
    }
    public func dateSeparator(_ sep: DateSeparator) -> ISO8601FormatStyle { var s = self; s.dateSeparator = sep; return s }
    public func dateTimeSeparator(_ sep: DateTimeSeparator) -> ISO8601FormatStyle { var s = self; s.dateTimeSeparator = sep; return s }
    public func timeSeparator(_ sep: TimeSeparator) -> ISO8601FormatStyle { var s = self; s.timeSeparator = sep; return s }
    public func timeZoneSeparator(_ sep: TimeZoneSeparator) -> ISO8601FormatStyle { var s = self; s.timeZoneSeparator = sep; return s }

    public func format(_ value: Date) -> String {
      if !_parts.isEmpty { return _formatParts(value) }
      return _formatAll(value)
    }
    internal func _formatParts(_ value: Date) -> String {
      let offset = timeZone.secondsFromGMT(for: value)
      let c = _DateParts(value, timeZone)
      func two(_ v: Int) -> String { return v < 10 ? "0\(v)" : "\(v)" }
      let ds = dateSeparator.rawValue, ts = timeSeparator.rawValue
      var date: [String] = []
      let week = _parts.contains("week")
      let iso = Date.ISO8601FormatStyle._isoWeek(value.timeIntervalSince1970 + Double(offset))
      if _parts.contains("year") { date.append(week ? "\(iso.year)" : "\(c.year)") }
      if _parts.contains("month") { date.append(two(c.month)) }
      if week { date.append("W" + two(iso.week)) }
      if _parts.contains("day") { date.append(week ? two(iso.weekday) : two(c.day)) }
      var out = date.joined(separator: ds)
      if _parts.contains("time") {
        if !out.isEmpty { out += _dateTimeSeparator }
        out += "\(two(c.hour))\(ts)\(two(c.minute))\(ts)\(two(c.second))"
        if includingFractionalSeconds {
          let t = value.timeIntervalSince1970
          let ms = Int(((t - t.rounded(.down)) * 1000).rounded()) % 1000
          out += "." + (ms < 10 ? "00\(ms)" : ms < 100 ? "0\(ms)" : "\(ms)")
        }
      }
      if _parts.contains("zone") {
        if offset == 0 { out += "Z" } else {
          let a = Swift.abs(offset), h = a / 3600, m = (a % 3600) / 60
          out += (offset < 0 ? "-" : "+") + two(h) + timeZoneSeparator.rawValue + two(m)
        }
      }
      return out
    }

    internal func _formatAll(_ value: Date) -> String {
      let offset = timeZone.secondsFromGMT(for: value)
      let t = value.timeIntervalSince1970 + Double(offset)
      var secs = time_t(t.rounded(.down))
      var tmv = tm()
      gmtime_r(&secs, &tmv)
      func two(_ v: Int32) -> String { return v < 10 ? "0\(v)" : "\(v)" }
      let ds = dateSeparator.rawValue, ts = timeSeparator.rawValue
      var s = "\(Int(tmv.tm_year) + 1900)\(ds)\(two(tmv.tm_mon + 1))\(ds)\(two(tmv.tm_mday))"
      s += _dateTimeSeparator
      s += "\(two(tmv.tm_hour))\(ts)\(two(tmv.tm_min))\(ts)\(two(tmv.tm_sec))"
      if includingFractionalSeconds {
        let ms = Int(((t - t.rounded(.down)) * 1000).rounded()) % 1000
        s += "." + (ms < 10 ? "00\(ms)" : ms < 100 ? "0\(ms)" : "\(ms)")
      }
      if offset == 0 {
        s += "Z"
      } else {
        let a = Swift.abs(offset), h = a / 3600, m = (a % 3600) / 60
        s += (offset < 0 ? "-" : "+") + (h < 10 ? "0\(h)" : "\(h)") + timeZoneSeparator.rawValue + (m < 10 ? "0\(m)" : "\(m)")
      }
      return s
    }

    /// ISO 8601 week date of a local time (seconds since 1970 with the
    /// zone's offset added): week-numbering year, week and weekday
    /// (Monday 1).
    internal static func _isoWeek(_ local: Double) -> (year: Int, week: Int, weekday: Int) {
      let days = Int((local / 86400).rounded(.down))
      let weekday = ((days % 7 + 7) % 7 + 3) % 7 + 1   // 1970-01-01 was a Thursday
      // the Thursday of this week decides the year
      let thursday = days - weekday + 4
      var secs = time_t(thursday * 86400)
      var t = tm()
      gmtime_r(&secs, &t)
      let year = Int(t.tm_year) + 1900
      let week = Int(t.tm_yday) / 7 + 1
      return (year, week, weekday)
    }
    /// Days since 1970 of the Monday of week 1 of an ISO week-numbering year.
    internal static func _isoWeekOneMonday(_ year: Int) -> Int {
      var t = tm()
      t.tm_year = Int32(year - 1900)
      t.tm_mon = 0
      t.tm_mday = 4
      let jan4 = Int(timegm(&t) / 86400)
      let weekday = ((jan4 % 7 + 7) % 7 + 3) % 7 + 1
      return jan4 - (weekday - 1)
    }

    /// Dates in this style's shape, as swift-foundation reads them: its
    /// fields in order with its separators exactly; fractional seconds and
    /// the colon in an offset optional; fields it leaves out are 1970-01-01
    /// and midnight.
    public func parse(_ value: String) throws -> Date {
      let fail = _FormatError(description: "Cannot parse \(value) as an ISO 8601 date")
      let chars = Array(value)
      var i = 0
      func number(_ n: Int) -> Int? {
        guard i + n <= chars.count else { return nil }
        var v = 0
        for c in chars[i..<(i + n)] {
          guard c.isASCII, let d = c.wholeNumberValue else { return nil }
          v = v * 10 + d
        }
        i += n
        return v
      }
      func expect(_ sep: String) -> Bool {
        for c in sep {
          guard i < chars.count, chars[i] == c else { return false }
          i += 1
        }
        return true
      }
      let all = _parts.isEmpty
      let wantYear = all || _parts.contains("year"), wantMonth = all || _parts.contains("month")
      let wantWeek = !all && _parts.contains("week"), wantDay = all || _parts.contains("day")
      let wantTime = all || _parts.contains("time"), wantZone = all || _parts.contains("zone")
      var y = 1970, mo = 1, d = 1, week = 1
      var first = true
      func dateField(_ n: Int, _ prefix: String = "") throws -> Int {
        if !first { guard expect(dateSeparator.rawValue) else { throw fail } }
        first = false
        guard expect(prefix), let v = number(n) else { throw fail }
        return v
      }
      if wantYear { y = try dateField(4) }
      if wantMonth { mo = try dateField(2) }
      if wantWeek { week = try dateField(2, "W") }
      if wantDay { d = try dateField(2) }
      var h = 0, mi = 0, se = 0
      var frac = 0.0
      if wantTime {
        if !first { guard expect(_dateTimeSeparator) else { throw fail } }
        guard let hh = number(2), expect(timeSeparator.rawValue), let mm = number(2), expect(timeSeparator.rawValue),
              let ss = number(2) else { throw fail }
        h = hh; mi = mm; se = ss
        if i < chars.count, chars[i] == "." {
          i += 1
          var digits = "0."
          while i < chars.count, chars[i].isASCII, let dgt = chars[i].wholeNumberValue {
            digits += String(dgt)
            i += 1
          }
          guard digits.count > 2 else { throw fail }
          frac = Double(digits) ?? 0
        }
      }
      var offset: Int? = nil
      if wantZone && i < chars.count {
        if chars[i] == "Z" {
          i += 1
          offset = 0
        } else if chars[i] == "+" || chars[i] == "-" {
          let neg = chars[i] == "-"
          i += 1
          guard let oh = number(2) else { throw fail }
          if i < chars.count, chars[i] == ":" { i += 1 }
          guard let om = number(2) else { throw fail }
          offset = (oh * 3600 + om * 60) * (neg ? -1 : 1)
        } else {
          throw fail
        }
      }
      guard i == chars.count, h < 25, mi < 60, se < 61 else { throw fail }
      var days: Int
      if wantWeek {
        guard (1...53).contains(week), (1...7).contains(d) else { throw fail }
        days = Date.ISO8601FormatStyle._isoWeekOneMonday(y) + (week - 1) * 7 + (d - 1)
      } else {
        guard (1...12).contains(mo), (1...31).contains(d) else { throw fail }
        var tmv = tm()
        tmv.tm_year = Int32(y - 1900)
        tmv.tm_mon = Int32(mo - 1)
        tmv.tm_mday = Int32(d)
        days = Int(timegm(&tmv) / 86400)
      }
      let local = Double(days * 86400 + h * 3600 + mi * 60 + se)
      let zone = offset ?? timeZone.secondsFromGMT(for: Date(timeIntervalSince1970: local))
      // Dates count from 2001: the fraction is added there, as Apple's does.
      return Date(timeIntervalSinceReferenceDate: local - Double(zone) - Date.timeIntervalBetween1970AndReferenceDate + frac)
    }
  }
}

extension Date.ISO8601FormatStyle: ParseStrategy {
  public typealias ParseInput = String
  public typealias ParseOutput = Date
}

extension FormatStyle where Self == Date.ISO8601FormatStyle {
  public static var iso8601: Date.ISO8601FormatStyle { return Date.ISO8601FormatStyle() }
}
extension ParseStrategy where Self == Date.ISO8601FormatStyle {
  public static var iso8601: Date.ISO8601FormatStyle { return Date.ISO8601FormatStyle() }
}
extension Date.ISO8601FormatStyle: ParseableFormatStyle {
  public var parseStrategy: Date.ISO8601FormatStyle { return self }
}

// ---- durations ----

extension Duration {
  /// "1:02:05": hours, minutes and seconds on a clock face.
  public struct TimeFormatStyle: FormatStyle, Sendable {
    public struct Pattern: Codable, Hashable, Sendable {
      internal let kind: Int
      /// The leading field's minimum digits, and the seconds' fraction digits.
      internal var padLength = 1
      internal var fractionLength = 0
      internal init(kind: Int, padLength: Int = 1, fractionLength: Int = 0) {
        self.kind = kind
        self.padLength = padLength
        self.fractionLength = fractionLength
      }
      public static var hourMinute: Pattern { return Pattern(kind: 0) }
      public static var hourMinuteSecond: Pattern { return Pattern(kind: 1) }
      public static var minuteSecond: Pattern { return Pattern(kind: 2) }
      public static func hourMinute(padHourToLength: Int, roundSeconds: FloatingPointRoundingRule = .toNearestOrEven) -> Pattern {
        return Pattern(kind: 0, padLength: padHourToLength)
      }
      public static func hourMinuteSecond(padHourToLength: Int, fractionalSecondsLength: Int = 0,
                                          roundFractionalSeconds: FloatingPointRoundingRule = .toNearestOrEven) -> Pattern {
        return Pattern(kind: 1, padLength: padHourToLength, fractionLength: fractionalSecondsLength)
      }
      public static func minuteSecond(padMinuteToLength: Int, fractionalSecondsLength: Int = 0,
                                      roundFractionalSeconds: FloatingPointRoundingRule = .toNearestOrEven) -> Pattern {
        return Pattern(kind: 2, padLength: padMinuteToLength, fractionLength: fractionalSecondsLength)
      }
    }
    public var pattern: Pattern
    public var locale: Locale
    public init(pattern: Pattern, locale: Locale = .autoupdatingCurrent) {
      self.pattern = pattern
      self.locale = locale
    }
    public func format(_ value: Duration) -> String {
      let seconds = Double(value.components.seconds) + Double(value.components.attoseconds) / 1e18
      let neg = seconds < 0
      let frac = Swift.max(0, Swift.min(pattern.fractionLength, 9))
      // whole units of the smallest field shown (seconds, or their fraction)
      let scale = pow(10.0, Double(frac))
      let ticks = Int((Swift.abs(seconds) * scale).rounded(.toNearestOrEven))
      let whole = ticks / Int(scale), fraction = ticks % Int(scale)
      func two(_ v: Int) -> String { return v < 10 ? "0\(v)" : "\(v)" }
      // the leading field: padded, with the locale's grouping (1,440:00)
      func lead(_ v: Int) -> String {
        var digits = String(v)
        if digits.count < pattern.padLength { digits = String(repeating: "0", count: pattern.padLength - digits.count) + digits }
        let sep = locale.groupingSeparator ?? ","
        guard digits.count > 3, !sep.isEmpty else { return digits }
        var out = ""
        for (i, c) in digits.enumerated() {
          if i > 0 && (digits.count - i) % 3 == 0 { out += sep }
          out.append(c)
        }
        return out
      }
      let fractionText = frac > 0 ? (locale.decimalSeparator ?? ".") + {
        let f = String(fraction)
        return String(repeating: "0", count: frac - f.count) + f
      }() : ""
      let body: String
      switch pattern.kind {
      case 0:
        let minutes = Int((Swift.abs(seconds) / 60).rounded())
        body = "\(lead(minutes / 60)):\(two(minutes % 60))"
      case 1: body = "\(lead(whole / 3600)):\(two(whole / 60 % 60)):\(two(whole % 60))\(fractionText)"
      default: body = "\(lead(whole / 60)):\(two(whole % 60))\(fractionText)"
      }
      return (neg && ticks != 0 ? "-" : "") + body
    }
    public func locale(_ locale: Locale) -> TimeFormatStyle { var s = self; s.locale = locale; return s }
  }

  /// "1 hr, 2 min, 5 sec": the allowed units, largest first.
  public struct UnitsFormatStyle: FormatStyle, Sendable {
    public struct Unit: Codable, Hashable, Sendable {
      internal let index: Int
      public static var weeks: Unit { .init(index: 0) }
      public static var days: Unit { .init(index: 1) }
      public static var hours: Unit { .init(index: 2) }
      public static var minutes: Unit { .init(index: 3) }
      public static var seconds: Unit { .init(index: 4) }
      public static var milliseconds: Unit { .init(index: 5) }
      public static var microseconds: Unit { .init(index: 6) }
      public static var nanoseconds: Unit { .init(index: 7) }
    }
    public struct UnitWidth: Codable, Hashable, Sendable {
      internal let kind: Int
      public static var wide: UnitWidth { .init(kind: 0) }
      public static var abbreviated: UnitWidth { .init(kind: 1) }
      public static var condensedAbbreviated: UnitWidth { .init(kind: 2) }
      public static var narrow: UnitWidth { .init(kind: 3) }
    }
    public enum ZeroValueUnitsDisplayStrategy: Codable, Hashable, Sendable { case hide, show(length: Int) }
    public var allowedUnits: Set<Unit>
    public var unitWidth: UnitWidth
    public var maximumUnitCount: Int?
    public var zeroValueUnitsDisplay: ZeroValueUnitsDisplayStrategy
    public var locale: Locale

    public init(allowedUnits: Set<Unit>, width: UnitWidth, maximumUnitCount: Int? = nil,
                zeroValueUnits: ZeroValueUnitsDisplayStrategy = .hide, locale: Locale = .autoupdatingCurrent) {
      self.allowedUnits = allowedUnits
      unitWidth = width
      self.maximumUnitCount = maximumUnitCount
      zeroValueUnitsDisplay = zeroValueUnits
      self.locale = locale
    }

    private static let sizes: [Double] = [604_800, 86_400, 3600, 60, 1, 1e-3, 1e-6, 1e-9]
    private static let wide = [("week", "weeks"), ("day", "days"), ("hour", "hours"), ("minute", "minutes"), ("second", "seconds"),
                               ("millisecond", "milliseconds"), ("microsecond", "microseconds"), ("nanosecond", "nanoseconds")]
    private static let short = [("wk", "wks"), ("day", "days"), ("hr", "hr"), ("min", "min"), ("sec", "sec"),
                                ("ms", "ms"), ("μs", "μs"), ("ns", "ns")]
    private static let narrow = ["w", "d", "h", "m", "s", "ms", "μs", "ns"]

    public func format(_ value: Duration) -> String {
      let total = Swift.abs(Double(value.components.seconds) + Double(value.components.attoseconds) / 1e18)
      let units = allowedUnits.map { $0.index }.sorted()
      guard !units.isEmpty else { return "" }
      let sizes = UnitsFormatStyle.sizes
      // The units shown: from the first that is not zero (the smallest
      // allowed when all are), at most maximumUnitCount of them. The total
      // is rounded to the smallest of those, which can carry into a larger
      // unit (3,599 s in minutes is 60 min: 1 hr), so look again after.
      func shown(_ t: Double) -> [Int] {
        var first = units.firstIndex { (t / sizes[$0] + 1e-9).rounded(.down) >= 1 } ?? units.count - 1
        if case .show = zeroValueUnitsDisplay { first = 0 }   // zero units shown, leading ones too
        var list = Array(units[first...])
        if let m = maximumUnitCount, m > 0, list.count > m { list = Array(list.prefix(m)) }
        return list
      }
      var list = shown(total)
      let unit = sizes[list.last!]
      let rounded = (total / unit).rounded(.toNearestOrEven) * unit
      list = shown(rounded)
      var rest = rounded
      var parts: [String] = []
      for (k, u) in list.enumerated() {
        let size = sizes[u]
        let last = k == list.count - 1
        let count = last ? (rest / size).rounded(.toNearestOrEven) : (rest / size + 1e-9).rounded(.down)
        rest -= count * size
        if count == 0 {
          if case .show = zeroValueUnitsDisplay {} else { continue }
        }
        parts.append(label(count, u))
      }
      if parts.isEmpty { parts.append(label(0, list.last!)) }
      return parts.joined(separator: unitWidth.kind >= 2 ? " " : ", ")
    }
    /// "3 hours", "3 hr" (abbreviated and condensed) or "3h" (narrow).
    private func label(_ count: Double, _ u: Int) -> String {
      let n = count == count.rounded() ? "\(Int(count))" : "\(count)"
      switch unitWidth.kind {
      case 0: return "\(n) \(count == 1 ? UnitsFormatStyle.wide[u].0 : UnitsFormatStyle.wide[u].1)"
      case 1, 2: return "\(n) \(count == 1 ? UnitsFormatStyle.short[u].0 : UnitsFormatStyle.short[u].1)"
      default: return "\(n)\(UnitsFormatStyle.narrow[u])"
      }
    }
    public func locale(_ locale: Locale) -> UnitsFormatStyle { var s = self; s.locale = locale; return s }
  }

  public func formatted() -> String { return TimeFormatStyle(pattern: .hourMinuteSecond).format(self) }
  public func formatted<S: FormatStyle>(_ style: S) -> S.FormatOutput where S.FormatInput == Duration { return style.format(self) }
}
extension FormatStyle where Self == Duration.TimeFormatStyle {
  public static func time(pattern: Duration.TimeFormatStyle.Pattern) -> Duration.TimeFormatStyle { return .init(pattern: pattern) }
}
extension FormatStyle where Self == Duration.UnitsFormatStyle {
  public static func units(allowed units: Set<Duration.UnitsFormatStyle.Unit> = [.hours, .minutes, .seconds],
                           width: Duration.UnitsFormatStyle.UnitWidth = .abbreviated, maximumUnitCount: Int? = nil,
                           zeroValueUnits: Duration.UnitsFormatStyle.ZeroValueUnitsDisplayStrategy = .hide,
                           valueLength: Int? = nil, fractionalPart: Int? = nil) -> Duration.UnitsFormatStyle {
    return .init(allowedUnits: units, width: width, maximumUnitCount: maximumUnitCount, zeroValueUnits: zeroValueUnits)
  }
}
