// Formatting and parsing integers and floating point: precision, grouping,
// signs, percentages, currencies.

import Darwin
import _StringProcessing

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
