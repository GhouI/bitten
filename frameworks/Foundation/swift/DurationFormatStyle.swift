// Formatting Duration.

import Darwin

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
