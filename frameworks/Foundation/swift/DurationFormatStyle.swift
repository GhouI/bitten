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
    /// Units that come out as zero: left out, or shown with this many digits.
    public struct ZeroValueUnitsDisplayStrategy: Codable, Hashable, Sendable {
      internal var length: Int
      public static var hide: ZeroValueUnitsDisplayStrategy { return .init(length: 0) }
      public static func show(length: Int) -> ZeroValueUnitsDisplayStrategy { return .init(length: length) }
    }
    /// What the smallest unit shows of the rest: digits after the point, and
    /// how it is rounded.
    public struct FractionalPartDisplayStrategy: Codable, Hashable, Sendable {
      public var minimumLength: Int
      public var maximumLength: Int
      private var _rule: Int
      public var roundingRule: FloatingPointRoundingRule {
        get { return Foundation._rule(_rule) }
        set { _rule = _ruleCode(newValue) }
      }
      public var roundingIncrement: Double?
      internal init(_ minimum: Int, _ maximum: Int, _ rule: FloatingPointRoundingRule, _ increment: Double?) {
        minimumLength = minimum
        maximumLength = maximum
        _rule = _ruleCode(rule)
        roundingIncrement = increment
      }
      public init<Range: RangeExpression>(lengthLimits: Range, roundingRule: FloatingPointRoundingRule = .toNearestOrEven,
                                          roundingIncrement: Double? = nil) where Range.Bound == Int {
        let r = lengthLimits.relative(to: 0..<Int.max)
        self.init(r.lowerBound, Swift.max(r.lowerBound, r.upperBound - 1), roundingRule, roundingIncrement)
      }
      public static func show(length: Int, rounded rule: FloatingPointRoundingRule = .toNearestOrEven,
                              increment: Double? = nil) -> FractionalPartDisplayStrategy {
        return .init(length, length, rule, increment)
      }
      public static var hide: FractionalPartDisplayStrategy { return .init(0, 0, .toNearestOrEven, nil) }
      public static func hide(rounded: FloatingPointRoundingRule = .toNearestOrEven) -> FractionalPartDisplayStrategy {
        return .init(0, 0, rounded, nil)
      }
    }
    public var locale: Locale
    public var allowedUnits: Set<Unit>
    public var unitWidth: UnitWidth
    public var maximumUnitCount: Int?
    public var zeroValueUnitsDisplay: ZeroValueUnitsDisplayStrategy
    public var fractionalPartDisplay: FractionalPartDisplayStrategy
    /// How many digits each unit's whole part has: `2...` pads to two.
    public var valueLengthLimits: Range<Int>?

    public init(allowedUnits: Set<Unit>, width: UnitWidth, maximumUnitCount: Int? = nil,
                zeroValueUnits: ZeroValueUnitsDisplayStrategy = .hide, valueLength: Int? = nil,
                fractionalPart: FractionalPartDisplayStrategy = .hide) {
      self.allowedUnits = allowedUnits
      unitWidth = width
      self.maximumUnitCount = maximumUnitCount
      zeroValueUnitsDisplay = zeroValueUnits
      fractionalPartDisplay = fractionalPart
      valueLengthLimits = valueLength.flatMap { $0 > 0 ? Swift.min($0, Int.max - 1)..<Swift.min($0, Int.max - 1) + 1 : nil }
      locale = .autoupdatingCurrent
    }
    public init<ValueRange: RangeExpression>(allowedUnits: Set<Unit>, width: UnitWidth, maximumUnitCount: Int? = nil,
                                             zeroValueUnits: ZeroValueUnitsDisplayStrategy = .hide,
                                             valueLengthLimits: ValueRange,
                                             fractionalPart: FractionalPartDisplayStrategy = .hide) where ValueRange.Bound == Int {
      self.init(allowedUnits: allowedUnits, width: width, maximumUnitCount: maximumUnitCount, zeroValueUnits: zeroValueUnits,
                valueLength: nil, fractionalPart: fractionalPart)
      let r = valueLengthLimits.relative(to: 0..<Int.max)
      self.valueLengthLimits = r == 0..<Int.max ? nil : r
    }

    private static let wide = [("week", "weeks"), ("day", "days"), ("hour", "hours"), ("minute", "minutes"), ("second", "seconds"),
                               ("millisecond", "milliseconds"), ("microsecond", "microseconds"), ("nanosecond", "nanoseconds")]
    private static let short = [("wk", "wks"), ("day", "days"), ("hr", "hr"), ("min", "min"), ("sec", "sec"),
                                ("ms", "ms"), ("μs", "μs"), ("ns", "ns")]
    private static let narrow = ["w", "d", "h", "m", "s", "ms", "μs", "ns"]
    /// Each unit in attoseconds.
    private static let sizes: [Int128] = [604_800, 86_400, 3600, 60, 1].map { $0 * 1_000_000_000_000_000_000 }
      + [1_000_000_000_000_000, 1_000_000_000_000, 1_000_000_000]

    /// How much of each unit is in a duration, largest unit first, rounded
    /// to what the smallest one shows.
    private func amounts(_ total: Int128, _ units: [Int]) -> [Double] {
      guard let smallest = units.last else { return [] }
      let size = UnitsFormatStyle.sizes[smallest]
      var step = size
      for _ in 0..<Swift.min(fractionalPartDisplay.maximumLength, 40) { step /= 10 }
      if let increment = fractionalPartDisplay.roundingIncrement { step = Swift.max(step, Int128(Double(size) * increment)) }
      var rest = total
      if step > 0 {
        let (whole, left) = (total / step, total % step)
        if left != 0 {
          // the two multiples around the total differ by one step away from 0
          let away: Bool
          let twice = left.magnitude * 2
          switch fractionalPartDisplay.roundingRule {
          case .toNearestOrAwayFromZero: away = twice >= step.magnitude
          case .toNearestOrEven: away = twice > step.magnitude || (twice == step.magnitude && whole % 2 != 0)
          case .up: away = total > 0
          case .down: away = total < 0
          case .awayFromZero: away = true
          default: away = false
          }
          rest = (whole + (away ? total.signum() : 0)) * step
        }
      }
      var out: [Double] = []
      for u in units {
        out.append(Double(rest / UnitsFormatStyle.sizes[u]))
        rest %= UnitsFormatStyle.sizes[u]
      }
      out[out.count - 1] += Double(rest) / Double(size)
      return out
    }

    /// The units shown and their amounts: those that are not zero (all of
    /// them when zeros are shown), and no more than maximumUnitCount.
    private func shown(_ total: Int128) -> [(unit: Int, amount: Double)] {
      let hidesZero = zeroValueUnitsDisplay.length <= 0
      let units = allowedUnits.map { $0.index }.sorted()
      let all = Array(zip(units, amounts(total, units)))
      let kept = hidesZero ? all.filter { $0.1 != 0 } : all
      guard let most = maximumUnitCount, allowedUnits.count > most, !(hidesZero && kept.count <= most),
            let first = kept.firstIndex(where: { $0.1 != 0 }) else { return kept.map { ($0.0, $0.1) } }
      let few = kept[first..<Swift.min(kept.count, first + most)].map { $0.0 }
      return zip(few, amounts(total, few)).map { ($0, $1) }
    }

    /// Each unit's text ("2 hours"), and where its number is in it.
    internal func _fields(_ value: Duration) -> [(unit: Int, text: String, number: Range<String.Index>)] {
      let c = value.components
      var list = shown(Int128(c.seconds) * 1_000_000_000_000_000_000 + Int128(c.attoseconds))
      if list.isEmpty, let smallest = allowedUnits.map({ $0.index }).max() { list = [(smallest, 0)] }
      let negative = list.contains { $0.amount < 0 }
      let last = list.count - 1
      return list.enumerated().map { k, item in
        var settings = _NumberSettings()
        var minInteger: Int? = nil, maxInteger: Int? = nil
        if let limits = valueLengthLimits {
          minInteger = Swift.max(limits.lowerBound, zeroValueUnitsDisplay.length)
          maxInteger = limits.upperBound == Int.max ? nil : Swift.max(minInteger!, limits.upperBound - 1)
        } else if zeroValueUnitsDisplay.length > 0 {
          minInteger = zeroValueUnitsDisplay.length
        }
        settings.precision = .init(minFraction: k == last ? Swift.min(fractionalPartDisplay.minimumLength, 40) : 0,
                                   maxFraction: k == last ? Swift.min(fractionalPartDisplay.maximumLength, 40) : 0,
                                   minInteger: minInteger, maxInteger: maxInteger)
        let amount = Swift.abs(item.amount)
        let number = (negative && k == 0 ? "-" : "") + _formatNumber(amount, settings, locale: locale, defaultMaxFraction: 0)
        let one = amount == 1 && (k < last || fractionalPartDisplay.minimumLength == 0)
        let name: String
        switch unitWidth.kind {
        case 0: name = " " + (one ? UnitsFormatStyle.wide[item.unit].0 : UnitsFormatStyle.wide[item.unit].1)
        case 1, 2: name = " " + (one ? UnitsFormatStyle.short[item.unit].0 : UnitsFormatStyle.short[item.unit].1)
        default: name = UnitsFormatStyle.narrow[item.unit]
        }
        let text = number + name
        return (item.unit, text, text.startIndex..<text.index(text.startIndex, offsetBy: number.count))
      }
    }
    internal var _separator: String { return unitWidth.kind >= 2 ? " " : ", " }

    public func format(_ value: Duration) -> String { return _fields(value).map { $0.text }.joined(separator: _separator) }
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
                           valueLength: Int? = nil,
                           fractionalPart: Duration.UnitsFormatStyle.FractionalPartDisplayStrategy = .hide) -> Duration.UnitsFormatStyle {
    return .init(allowedUnits: units, width: width, maximumUnitCount: maximumUnitCount, zeroValueUnits: zeroValueUnits,
                 valueLength: valueLength, fractionalPart: fractionalPart)
  }
  public static func units<ValueRange: RangeExpression>(
    allowed units: Set<Duration.UnitsFormatStyle.Unit> = [.hours, .minutes, .seconds],
    width: Duration.UnitsFormatStyle.UnitWidth = .abbreviated, maximumUnitCount: Int? = nil,
    zeroValueUnits: Duration.UnitsFormatStyle.ZeroValueUnitsDisplayStrategy = .hide, valueLengthLimits: ValueRange,
    fractionalPart: Duration.UnitsFormatStyle.FractionalPartDisplayStrategy = .hide
  ) -> Duration.UnitsFormatStyle where ValueRange.Bound == Int {
    return .init(allowedUnits: units, width: width, maximumUnitCount: maximumUnitCount, zeroValueUnits: zeroValueUnits,
                 valueLengthLimits: valueLengthLimits, fractionalPart: fractionalPart)
  }
}

extension Duration.UnitsFormatStyle {
  /// The same text with each unit's field, and what is number or name in it,
  /// as attributes.
  public var attributed: Attributed { return Attributed(innerStyle: self) }

  @dynamicMemberLookup
  public struct Attributed: FormatStyle, Sendable {
    internal var innerStyle: Duration.UnitsFormatStyle
    public func format(_ duration: Duration) -> AttributedString {
      typealias Scope = AttributeScopes.FoundationAttributes
      let names: [Scope.DurationFieldAttribute.Field] = [.weeks, .days, .hours, .minutes, .seconds, .milliseconds, .microseconds,
                                                         .nanoseconds]
      var out = AttributedString()
      for (k, field) in innerStyle._fields(duration).enumerated() {
        if k > 0 { out += AttributedString(innerStyle._separator) }
        var number = AttributeContainer()
        number[Scope.DurationFieldAttribute.self] = names[field.unit]
        var name = number
        number[Scope.MeasurementAttribute.self] = .value
        name[Scope.MeasurementAttribute.self] = .unit
        out += AttributedString(String(field.text[field.number]), attributes: number)
        let rest = field.text[field.number.upperBound...]
        if rest.hasPrefix(" ") {
          var gap = AttributeContainer()
          gap[Scope.DurationFieldAttribute.self] = names[field.unit]
          out += AttributedString(" ", attributes: gap)
          out += AttributedString(String(rest.dropFirst()), attributes: name)
        } else {
          out += AttributedString(String(rest), attributes: name)
        }
      }
      return out
    }
    public func locale(_ locale: Locale) -> Attributed { return Attributed(innerStyle: innerStyle.locale(locale)) }
    public subscript<T>(dynamicMember key: KeyPath<Duration.UnitsFormatStyle, T>) -> T { return innerStyle[keyPath: key] }
    public subscript<T>(dynamicMember key: WritableKeyPath<Duration.UnitsFormatStyle, T>) -> T {
      get { return innerStyle[keyPath: key] }
      set { innerStyle[keyPath: key] = newValue }
    }
  }
}
