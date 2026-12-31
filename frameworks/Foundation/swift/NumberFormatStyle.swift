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
    let groups = locale._numberSymbols.groups == 0 ? 3 : locale._numberSymbols.groups
    for (i, c) in int.enumerated() {
      let left = int.count - i - 3
      if i > 0 && left >= 0 && left % groups == 0 { out += sep }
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
/// A number at the start of text, read as macOS does: what follows it does
/// not matter. A lenient reader takes a plus sign, spaces after a sign and
/// groups of any size from two digits; a strict one the locale's own sizes.
internal struct _NumberText {
  /// Plain digits: "-1234.5e3", "inf" or "nan".
  var text = ""
  var isWhole = true
  /// What comes after the number.
  var rest: Substring = ""
  var double: Double { return Double(text) ?? .nan }
  /// The value of a percentage, its digits moved rather than divided.
  var hundredth: Double {
    let parts = text.split(separator: "e")
    guard parts.count > 0, let power = parts.count == 1 ? 0 : Int(parts[1]) else { return double / 100 }
    return Double(parts[0] + "e\(power - 2)") ?? double / 100
  }

  private static let spaces: Set<Character> = [" ", "\u{A0}", "\u{202F}", "\t"]

  init?(_ s: Substring, locale: Locale, lenient: Bool) {
    var at = s.startIndex
    func here() -> Character? { return at < s.endIndex ? s[at] : nil }
    func step() { at = s.index(after: at) }
    var negative = false
    if lenient {
      while let c = here(), c == "+" || c == "-" || c == "\u{2212}" || Self.spaces.contains(c) {
        if c == "-" || c == "\u{2212}" { negative = true }
        step()
      }
    } else if let c = here(), c == "-" || c == "\u{2212}" {
      negative = true
      step()
    }
    let sign = negative ? "-" : ""
    for (name, value) in [("\u{221E}", "inf"), ("NaN", "nan")] where s[at...].hasPrefix(name) {
      text = value == "nan" ? value : sign + value
      isWhole = false
      rest = s[s.index(at, offsetBy: name.count)...]
      return
    }
    func digit(_ c: Character?) -> Int? {
      guard let c, c.unicodeScalars.count == 1, c.unicodeScalars.first!.properties.numericType == .decimal else { return nil }
      return c.wholeNumberValue
    }
    func digits() -> String {
      var out = ""
      while let d = digit(here()) { out += String(d); step() }
      return out
    }
    let point = locale.decimalSeparator ?? "."
    func grouping(_ c: Character) -> Bool {
      return String(c) != point && (Self.spaces.contains(c) || c == "," || c == "." || c == "'" || c == "\u{2019}" || c == "\u{66C}"
                                    || String(c) == locale.groupingSeparator)
    }
    if lenient, let c = here(), grouping(c) { step() }
    var groups = [digits()]
    if !groups[0].isEmpty {
      let first = here()
      while let c = here(), c == first, grouping(c) {
        let before = at
        step()
        let next = digits()
        if next.isEmpty || (lenient && next.count < 2) { at = before; break }
        groups.append(next)
      }
    }
    if !lenient && groups.count > 1 {
      let f = NumberFormatter()
      f.locale = locale
      f.numberStyle = .decimal
      let last = f.groupingSize > 0 ? f.groupingSize : 3, others = f.secondaryGroupingSize > 0 ? f.secondaryGroupingSize : last
      guard groups.last!.count == last, groups[0].count <= others, groups.dropFirst().dropLast().allSatisfy({ $0.count == others })
      else { return nil }
    }
    text = sign + (groups[0].isEmpty ? "0" : groups.joined())
    var any = !groups[0].isEmpty
    if s[at...].hasPrefix(point) {
      let before = at
      at = s.index(at, offsetBy: point.count)
      let fraction = digits()
      if !fraction.isEmpty { text += "." + fraction; isWhole = false; any = true } else if !any { at = before }
    }
    guard any else { return nil }
    if let c = here(), c == "e" || c == "E" {
      let before = at
      step()
      var power = "e"
      if let c = here(), c == "-" || c == "+" { power.append(c); step() }
      let n = digits()
      if n.isEmpty { at = before } else { text += power + n; isWhole = false }
    }
    rest = s[at...]
  }
}

internal enum _NumberKind: Codable, Hashable, Sendable {
  case number, percent, currency(String)
}

/// The number text holds, not yet divided when it is a percentage.
internal func _parse(_ value: String, _ kind: _NumberKind, locale: Locale, lenient: Bool) -> _NumberText? {
  var s = Substring(value.trimmingCharacters(in: .whitespacesAndNewlines))
  switch kind {
  case .number: break
  case .percent:
    guard lenient else {
      let zero = FloatingPointFormatStyle<Double>.Percent(locale: locale).format(0)
      let after = zero.drop { !$0.isNumber }.dropFirst()
      guard let n = _NumberText(s, locale: locale, lenient: false), n.rest.hasPrefix(after) else { return nil }
      return n
    }
    if s.hasPrefix("%") { s = s.dropFirst() }
  case .currency(let code):
    let f = NumberFormatter()
    f.locale = locale
    f.numberStyle = .currency
    f.currencyCode = code
    for name in [f.currencySymbol ?? code, code] where !name.isEmpty {
      guard let r = s.range(of: name) else { continue }
      s = Substring(String(s[..<r.lowerBound]) + String(s[r.upperBound...]))
      break
    }
  }
  return _NumberText(s, locale: locale, lenient: lenient)
}

internal func _numberError(_ value: String, _ why: String) -> CocoaError {
  return CocoaError(.formatting, userInfo: ["NSDebugDescription": "Cannot parse \(value). \(why)"])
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

/// Reads what a floating-point format writes.
public struct FloatingPointParseStrategy<Format: FormatStyle>: ParseStrategy where Format.FormatInput: BinaryFloatingPoint {
  public var formatStyle: Format
  public var lenient: Bool
  internal var _locale: Locale
  internal var _kind: _NumberKind
  internal init(_ format: Format, lenient: Bool, locale: Locale, _ kind: _NumberKind) {
    formatStyle = format
    self.lenient = lenient
    _locale = locale
    _kind = kind
  }
  public func parse(_ value: String) throws -> Format.FormatInput {
    guard let n = _parse(value, _kind, locale: _locale, lenient: lenient) else {
      throw _numberError(value, "String should adhere to the specified format, such as \(formatStyle.format(3.14))")
    }
    if case .percent = _kind { return Format.FormatInput(n.hundredth) }
    return Format.FormatInput(n.double)
  }
}
extension FloatingPointParseStrategy: Sendable where Format: Sendable {}
extension FloatingPointParseStrategy {
  public init<Value>(format: Format, lenient: Bool = true) where Format == FloatingPointFormatStyle<Value> {
    self.init(format, lenient: lenient, locale: format.locale, .number)
  }
  public init<Value>(format: Format, lenient: Bool = true) where Format == FloatingPointFormatStyle<Value>.Percent {
    self.init(format, lenient: lenient, locale: format.locale, .percent)
  }
  public init<Value>(format: Format, lenient: Bool = true) where Format == FloatingPointFormatStyle<Value>.Currency {
    self.init(format, lenient: lenient, locale: format.locale, .currency(format.currencyCode))
  }
}
/// Reads what an integer format writes; a fraction is cut off.
public struct IntegerParseStrategy<Format: FormatStyle>: ParseStrategy where Format.FormatInput: BinaryInteger {
  public var formatStyle: Format
  public var lenient: Bool
  internal var _locale: Locale
  internal var _kind: _NumberKind
  internal init(_ format: Format, lenient: Bool, locale: Locale, _ kind: _NumberKind) {
    formatStyle = format
    self.lenient = lenient
    _locale = locale
    _kind = kind
  }
  public func parse(_ value: String) throws -> Format.FormatInput {
    guard let n = _parse(value, _kind, locale: _locale, lenient: lenient) else {
      throw _numberError(value, "String should adhere to the specified format, such as \(formatStyle.format(123))")
    }
    let outside = "The number does not fall within the valid bounds of the specified output type"
    if n.isWhole, let i = Int64(n.text).flatMap({ Format.FormatInput(exactly: $0) }) ?? UInt64(n.text).flatMap({ Format.FormatInput(exactly: $0) }) {
      return i
    }
    guard n.double.magnitude < 0x1p53 else { throw _numberError(value, "The number does not fall within the lossless floating-point range") }
    guard let i = Format.FormatInput(exactly: n.double.rounded(.towardZero)) else { throw _numberError(value, outside) }
    return i
  }
}
extension IntegerParseStrategy: Sendable where Format: Sendable {}
extension IntegerParseStrategy {
  public init<Value>(format: Format, lenient: Bool = true) where Format == IntegerFormatStyle<Value> {
    self.init(format, lenient: lenient, locale: format.locale, .number)
  }
  public init<Value>(format: Format, lenient: Bool = true) where Format == IntegerFormatStyle<Value>.Percent {
    self.init(format, lenient: lenient, locale: format.locale, .percent)
  }
  public init<Value>(format: Format, lenient: Bool = true) where Format == IntegerFormatStyle<Value>.Currency {
    self.init(format, lenient: lenient, locale: format.locale, .currency(format.currencyCode))
  }
}
extension FloatingPointFormatStyle: ParseableFormatStyle {
  public var parseStrategy: FloatingPointParseStrategy<FloatingPointFormatStyle<Value>> {
    return FloatingPointParseStrategy(format: self, lenient: true)
  }
}
extension FloatingPointFormatStyle.Percent: ParseableFormatStyle {
  public var parseStrategy: FloatingPointParseStrategy<FloatingPointFormatStyle<Value>.Percent> {
    return FloatingPointParseStrategy(format: self, lenient: true)
  }
}
extension IntegerFormatStyle: ParseableFormatStyle {
  public var parseStrategy: IntegerParseStrategy<IntegerFormatStyle<Value>> { return IntegerParseStrategy(format: self, lenient: true) }
}
extension IntegerFormatStyle.Percent: ParseableFormatStyle {
  public var parseStrategy: IntegerParseStrategy<IntegerFormatStyle<Value>.Percent> { return IntegerParseStrategy(format: self, lenient: true) }
}

/// A localized number inside a regex: digits with the locale's grouping and
/// decimal separators, giving the value.
extension FloatingPointFormatStyle: RegexComponent {
  public var regex: Regex<Value> {
    let group = locale.groupingSeparator ?? ",", dec = locale.decimalSeparator ?? "."
    func esc(_ s: String) -> String { return s.map { "\\" + String($0) }.joined() }
    let pattern = "[-+]?[0-9](?:[0-9]|\(esc(group)))*(?:\(esc(dec))[0-9]+)?"
    let loc = locale
    return Regex(_bittenPattern: pattern) { text in _NumberText(text, locale: loc, lenient: true).map { Value($0.double) } }
  }
}

extension RegexComponent where Self == FloatingPointFormatStyle<Double> {
  public static func localizedDouble(locale: Locale) -> FloatingPointFormatStyle<Double> {
    return FloatingPointFormatStyle(locale: locale)
  }
}

extension FormatStyle where Self == FloatingPointFormatStyle<Double> {
  @_alwaysEmitIntoClient public static var number: Self { return Self() }
}
extension FormatStyle where Self == FloatingPointFormatStyle<Double>.Percent {
  @_alwaysEmitIntoClient public static var percent: Self { return Self() }
}
extension FormatStyle where Self == FloatingPointFormatStyle<Float> {
  @_alwaysEmitIntoClient public static var number: Self { return Self() }
}
extension FormatStyle where Self == FloatingPointFormatStyle<Float>.Percent {
  @_alwaysEmitIntoClient public static var percent: Self { return Self() }
}
extension FormatStyle where Self == IntegerFormatStyle<Int> {
  @_alwaysEmitIntoClient public static var number: Self { return Self() }
}
extension FormatStyle where Self == IntegerFormatStyle<Int>.Percent {
  @_alwaysEmitIntoClient public static var percent: Self { return Self() }
}
extension FormatStyle where Self == IntegerFormatStyle<Int8> {
  @_alwaysEmitIntoClient public static var number: Self { return Self() }
}
extension FormatStyle where Self == IntegerFormatStyle<Int8>.Percent {
  @_alwaysEmitIntoClient public static var percent: Self { return Self() }
}
extension FormatStyle where Self == IntegerFormatStyle<Int16> {
  @_alwaysEmitIntoClient public static var number: Self { return Self() }
}
extension FormatStyle where Self == IntegerFormatStyle<Int16>.Percent {
  @_alwaysEmitIntoClient public static var percent: Self { return Self() }
}
extension FormatStyle where Self == IntegerFormatStyle<Int32> {
  @_alwaysEmitIntoClient public static var number: Self { return Self() }
}
extension FormatStyle where Self == IntegerFormatStyle<Int32>.Percent {
  @_alwaysEmitIntoClient public static var percent: Self { return Self() }
}
extension FormatStyle where Self == IntegerFormatStyle<Int64> {
  @_alwaysEmitIntoClient public static var number: Self { return Self() }
}
extension FormatStyle where Self == IntegerFormatStyle<Int64>.Percent {
  @_alwaysEmitIntoClient public static var percent: Self { return Self() }
}
extension FormatStyle where Self == IntegerFormatStyle<UInt> {
  @_alwaysEmitIntoClient public static var number: Self { return Self() }
}
extension FormatStyle where Self == IntegerFormatStyle<UInt>.Percent {
  @_alwaysEmitIntoClient public static var percent: Self { return Self() }
}
extension FormatStyle where Self == IntegerFormatStyle<UInt8> {
  @_alwaysEmitIntoClient public static var number: Self { return Self() }
}
extension FormatStyle where Self == IntegerFormatStyle<UInt8>.Percent {
  @_alwaysEmitIntoClient public static var percent: Self { return Self() }
}
extension FormatStyle where Self == IntegerFormatStyle<UInt16> {
  @_alwaysEmitIntoClient public static var number: Self { return Self() }
}
extension FormatStyle where Self == IntegerFormatStyle<UInt16>.Percent {
  @_alwaysEmitIntoClient public static var percent: Self { return Self() }
}
extension FormatStyle where Self == IntegerFormatStyle<UInt32> {
  @_alwaysEmitIntoClient public static var number: Self { return Self() }
}
extension FormatStyle where Self == IntegerFormatStyle<UInt32>.Percent {
  @_alwaysEmitIntoClient public static var percent: Self { return Self() }
}
extension FormatStyle where Self == IntegerFormatStyle<UInt64> {
  @_alwaysEmitIntoClient public static var number: Self { return Self() }
}
extension FormatStyle where Self == IntegerFormatStyle<UInt64>.Percent {
  @_alwaysEmitIntoClient public static var percent: Self { return Self() }
}
extension FormatStyle {
  @_alwaysEmitIntoClient
  public static func currency<Value>(code: String) -> Self where Self == FloatingPointFormatStyle<Value>.Currency { return Self(code: code) }
  public static func currency<V: BinaryInteger>(code: String) -> Self where Self == IntegerFormatStyle<V>.Currency { return Self(code: code) }
}
extension FloatingPointFormatStyle.Currency: ParseableFormatStyle {
  public var parseStrategy: FloatingPointParseStrategy<FloatingPointFormatStyle<Value>.Currency> {
    return FloatingPointParseStrategy(format: self, lenient: true)
  }
}
extension IntegerFormatStyle.Currency: ParseableFormatStyle {
  public var parseStrategy: IntegerParseStrategy<IntegerFormatStyle<Value>.Currency> { return IntegerParseStrategy(format: self, lenient: true) }
}

extension BinaryInteger {
  public func formatted() -> String { return IntegerFormatStyle<Self>().format(self) }
  /// The value in another integer type's format.
  public func formatted<S: FormatStyle>(_ style: S) -> S.FormatOutput where S.FormatInput: BinaryInteger {
    return style.format(S.FormatInput(self))
  }
  public func formatted<S: FormatStyle>(_ style: S) -> S.FormatOutput where S.FormatInput == Self { return style.format(self) }
  public init(_ value: String, format: IntegerFormatStyle<Self>, lenient: Bool = true) throws {
    self = try IntegerParseStrategy(format: format, lenient: lenient).parse(value)
  }
  public init(_ value: String, format: IntegerFormatStyle<Self>.Percent, lenient: Bool = true) throws {
    self = try IntegerParseStrategy(format: format, lenient: lenient).parse(value)
  }
  public init(_ value: String, format: IntegerFormatStyle<Self>.Currency, lenient: Bool = true) throws {
    self = try IntegerParseStrategy(format: format, lenient: lenient).parse(value)
  }
  public init<S: ParseStrategy>(_ value: S.ParseInput, strategy: S) throws where S.ParseOutput: BinaryInteger {
    self = Self(try strategy.parse(value))
  }
}
extension BinaryFloatingPoint {
  public func formatted() -> String { return FloatingPointFormatStyle<Self>().format(self) }
  public func formatted<S: FormatStyle>(_ style: S) -> S.FormatOutput where S.FormatInput == Self { return style.format(self) }
  public init(_ value: String, format: FloatingPointFormatStyle<Self>, lenient: Bool = true) throws {
    self = try FloatingPointParseStrategy(format: format, lenient: lenient).parse(value)
  }
  public init(_ value: String, format: FloatingPointFormatStyle<Self>.Percent, lenient: Bool = true) throws {
    self = try FloatingPointParseStrategy(format: format, lenient: lenient).parse(value)
  }
  public init(_ value: String, format: FloatingPointFormatStyle<Self>.Currency, lenient: Bool = true) throws {
    self = try FloatingPointParseStrategy(format: format, lenient: lenient).parse(value)
  }
  public init<S: ParseStrategy>(_ value: S.ParseInput, strategy: S) throws where S.ParseOutput: BinaryFloatingPoint {
    self = Self(try strategy.parse(value))
  }
}
