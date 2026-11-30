// Date.FormatString ("\(year: .defaultDigits)-\(month: .twoDigits)"),
// Date.VerbatimFormatStyle and Date.ParseStrategy: a fixed date pattern
// built from typed symbols, formatted and parsed through DateFormatter
// (in CLDR's root locale unless a locale is given), as in swift-foundation.

extension Date.FormatStyle.Symbol {
  /// (w: 0 "Y", 1 "YY", 100 + n: n digits; -1 omitted)
  public struct YearForWeekOfYear: Codable, Hashable, Sendable {
    let w: Int
    public static var defaultDigits: Self { .init(w: 0) }
    public static var twoDigits: Self { .init(w: 1) }
    public static func padded(_ length: Int) -> Self { .init(w: 100 + Swift.max(1, length)) }
    public static var omitted: Self { .init(w: -1) }
  }
  /// (w: 1 ... 5 "Q" ... "QQQQQ"; -1 omitted)
  public struct Quarter: Codable, Hashable, Sendable {
    let w: Int
    public static var oneDigit: Self { .init(w: 1) }
    public static var twoDigits: Self { .init(w: 2) }
    public static var abbreviated: Self { .init(w: 3) }
    public static var wide: Self { .init(w: 4) }
    public static var narrow: Self { .init(w: 5) }
    public static var omitted: Self { .init(w: -1) }
  }
  /// The quarter on its own ("q" ... "qqqqq").
  public struct StandaloneQuarter: Codable, Hashable, Sendable {
    let w: Int
    public static var oneDigit: Self { .init(w: 1) }
    public static var twoDigits: Self { .init(w: 2) }
    public static var abbreviated: Self { .init(w: 3) }
    public static var wide: Self { .init(w: 4) }
    public static var narrow: Self { .init(w: 5) }
  }
  /// The month on its own ("L" ... "LLLLL").
  public struct StandaloneMonth: Codable, Hashable, Sendable {
    let w: Int
    public static var defaultDigits: Self { .init(w: 1) }
    public static var twoDigits: Self { .init(w: 2) }
    public static var abbreviated: Self { .init(w: 3) }
    public static var wide: Self { .init(w: 4) }
    public static var narrow: Self { .init(w: 5) }
  }
  /// (w: 0 "w", 1 "ww", 2 "W"; -1 omitted)
  public struct Week: Codable, Hashable, Sendable {
    let w: Int
    public static var defaultDigits: Self { .init(w: 0) }
    public static var twoDigits: Self { .init(w: 1) }
    public static var weekOfMonth: Self { .init(w: 2) }
    public static var omitted: Self { .init(w: -1) }
  }
  /// The weekday on its own ("c", "ccc" ... "cccccc").
  public struct StandaloneWeekday: Codable, Hashable, Sendable {
    let w: Int
    public static var oneDigit: Self { .init(w: 1) }
    public static var abbreviated: Self { .init(w: 3) }
    public static var wide: Self { .init(w: 4) }
    public static var narrow: Self { .init(w: 5) }
    public static var short: Self { .init(w: 6) }
  }
  /// AM and PM, noon and midnight, or the locale's periods of the day.
  public struct DayPeriod: Codable, Hashable, Sendable {
    let pattern: String
    public enum Width: Sendable { case abbreviated, wide, narrow }
    private static func letters(_ c: String, _ width: Width) -> String {
      return String(repeating: c, count: width == .abbreviated ? 1 : width == .wide ? 4 : 5)
    }
    public static func standard(_ width: Width) -> Self { .init(pattern: letters("a", width)) }
    public static func with12s(_ width: Width) -> Self { .init(pattern: letters("b", width)) }
    public static func conversational(_ width: Width) -> Self { .init(pattern: letters("B", width)) }
    public static var omitted: Self { .init(pattern: "") }
  }
  /// An hour on a named clock: "h", "hh" (12, one-based), "K", "KK" (12,
  /// zero-based), "H", "HH" (24, zero-based), "k", "kk" (24, one-based).
  public struct VerbatimHour: Codable, Hashable, Sendable {
    let pattern: String
    public struct Clock: Codable, Hashable, Sendable {
      let twelve: Bool
      public static var twentyFourHour: Self { .init(twelve: false) }
      public static var twelveHour: Self { .init(twelve: true) }
    }
    public struct HourCycle: Codable, Hashable, Sendable {
      let oneBased: Bool
      public static var zeroBased: Self { .init(oneBased: false) }
      public static var oneBased: Self { .init(oneBased: true) }
    }
    private static func letter(_ clock: Clock, _ cycle: HourCycle) -> String {
      switch (clock.twelve, cycle.oneBased) {
      case (true, true): return "h"
      case (true, false): return "K"
      case (false, false): return "H"
      case (false, true): return "k"
      }
    }
    public static func defaultDigits(clock: Clock, hourCycle: HourCycle) -> Self { .init(pattern: letter(clock, hourCycle)) }
    public static func twoDigits(clock: Clock, hourCycle: HourCycle) -> Self {
      let l = letter(clock, hourCycle)
      return .init(pattern: l + l)
    }
  }
  /// Fractions of a second ("S" repeated, up to 9) or milliseconds in the
  /// day ("A" repeated).
  public struct SecondFraction: Codable, Hashable, Sendable {
    let pattern: String
    private static func repeated(_ c: String, _ n: Int) -> String { String(repeating: c, count: Swift.min(9, Swift.max(1, n))) }
    public static func fractional(_ n: Int) -> Self { .init(pattern: repeated("S", n)) }
    public static func milliseconds(_ n: Int) -> Self { .init(pattern: repeated("A", n)) }
    public static var omitted: Self { .init(pattern: "") }
  }
}

extension Date.FormatStyle.Symbol.Era { public static var omitted: Self { .init(w: -1) } }
extension Date.FormatStyle.Symbol.Year {
  public static func relatedGregorian(minimumLength: Int = 1) -> Self { .init(w: 200 + Swift.max(1, minimumLength)) }
  public static func extended(minimumLength: Int = 1) -> Self { .init(w: 300 + Swift.max(1, minimumLength)) }
  public static var omitted: Self { .init(w: -1) }
}
extension Date.FormatStyle.Symbol.Month { public static var omitted: Self { .init(w: -1) } }
extension Date.FormatStyle.Symbol.Day {
  public static func julianModified(minimumLength: Int = 1) -> Self { .init(w: 100 + Swift.max(1, minimumLength)) }
  public static var omitted: Self { .init(w: -1) }
}
extension Date.FormatStyle.Symbol.DayOfYear { public static var omitted: Self { .init(w: -1) } }
extension Date.FormatStyle.Symbol.Weekday {
  public static var twoDigits: Self { .init(w: 5) }
  public static var omitted: Self { .init(w: -1) }
}
extension Date.FormatStyle.Symbol.Minute { public static var omitted: Self { .init(w: -1) } }
extension Date.FormatStyle.Symbol.Second { public static var omitted: Self { .init(w: -1) } }

/// The pattern letters of each symbol.
internal enum _SymbolPattern {
  static func repeated(_ c: String, _ n: Int) -> String { n <= 0 ? "" : String(repeating: c, count: n) }
  static func era(_ w: Int) -> String { [0: "G", 1: "GGGG", 2: "GGGGG"][w] ?? "" }
  static func year(_ w: Int, _ c: String = "y") -> String {
    switch w {
    case 0: return c
    case 1: return c + c
    case 101...199: return repeated(c, w - 100)
    case 201...299: return repeated("r", w - 200)
    case 301...399: return repeated("u", w - 300)
    default: return ""
    }
  }
  static func month(_ w: Int) -> String { w < 0 ? "" : repeated("M", w + 1) }
  static func day(_ w: Int) -> String {
    switch w {
    case 0: return "d"
    case 1: return "dd"
    case 2: return "F"
    case 101...199: return repeated("g", w - 100)
    default: return ""
    }
  }
  static func dayOfYear(_ w: Int) -> String { w < 0 ? "" : repeated("D", w + 1) }
  static func weekday(_ w: Int) -> String { [0: "EEE", 1: "EEEE", 2: "EEEEE", 3: "EEEEEE", 4: "e", 5: "ee"][w] ?? "" }
  static func timeZone(_ w: Int) -> String {
    ["z", "zzzz", "v", "vvvv", "Z", "ZZZZZ", "O", "OOOO", "V", "VV", "VVV", "VVVV"].indices.contains(w)
      ? ["z", "zzzz", "v", "vvvv", "Z", "ZZZZZ", "O", "OOOO", "V", "VV", "VVV", "VVVV"][w] : ""
  }
}

extension String {
  /// Text as a literal in a date pattern: quoted, '' for a quote.
  fileprivate func _asDateFormatLiteral() -> String {
    guard !isEmpty else { return self }
    guard contains(where: { $0 != "'" }) else { return String(repeating: "'", count: 2 * count) }
    var result = "'"
    for ch in self { if ch == "'" { result += "''" } else { result.append(ch) } }
    return result + "'"
  }
}

extension Date {
  /// A date pattern built from literals and typed symbols.
  public struct FormatString: Hashable, Sendable, ExpressibleByStringInterpolation {
    internal var rawFormat: String = ""
    public init(stringInterpolation: StringInterpolation) { rawFormat = stringInterpolation.format }
    public init(stringLiteral value: String) { rawFormat = value._asDateFormatLiteral() }

    public struct StringInterpolation: StringInterpolationProtocol, Sendable {
      public typealias StringLiteralType = String
      internal var format = ""
      public init(literalCapacity: Int, interpolationCount: Int) {}
      public mutating func appendLiteral(_ literal: String) { format += literal._asDateFormatLiteral() }
      public mutating func appendInterpolation(era: Date.FormatStyle.Symbol.Era) { format += _SymbolPattern.era(era.w) }
      public mutating func appendInterpolation(year: Date.FormatStyle.Symbol.Year) { format += _SymbolPattern.year(year.w) }
      public mutating func appendInterpolation(yearForWeekOfYear: Date.FormatStyle.Symbol.YearForWeekOfYear) {
        format += _SymbolPattern.year(yearForWeekOfYear.w, "Y")
      }
      public mutating func appendInterpolation(quarter: Date.FormatStyle.Symbol.Quarter) {
        format += _SymbolPattern.repeated("Q", quarter.w)
      }
      public mutating func appendInterpolation(standaloneQuarter: Date.FormatStyle.Symbol.StandaloneQuarter) {
        format += _SymbolPattern.repeated("q", standaloneQuarter.w)
      }
      public mutating func appendInterpolation(month: Date.FormatStyle.Symbol.Month) { format += _SymbolPattern.month(month.w) }
      public mutating func appendInterpolation(standaloneMonth: Date.FormatStyle.Symbol.StandaloneMonth) {
        format += _SymbolPattern.repeated("L", standaloneMonth.w)
      }
      public mutating func appendInterpolation(week: Date.FormatStyle.Symbol.Week) {
        format += [0: "w", 1: "ww", 2: "W"][week.w] ?? ""
      }
      public mutating func appendInterpolation(day: Date.FormatStyle.Symbol.Day) { format += _SymbolPattern.day(day.w) }
      public mutating func appendInterpolation(dayOfYear: Date.FormatStyle.Symbol.DayOfYear) {
        format += _SymbolPattern.dayOfYear(dayOfYear.w)
      }
      public mutating func appendInterpolation(weekday: Date.FormatStyle.Symbol.Weekday) {
        format += _SymbolPattern.weekday(weekday.w)
      }
      public mutating func appendInterpolation(standaloneWeekday: Date.FormatStyle.Symbol.StandaloneWeekday) {
        format += _SymbolPattern.repeated("c", standaloneWeekday.w)
      }
      public mutating func appendInterpolation(dayPeriod: Date.FormatStyle.Symbol.DayPeriod) { format += dayPeriod.pattern }
      public mutating func appendInterpolation(hour: Date.FormatStyle.Symbol.VerbatimHour) { format += hour.pattern }
      public mutating func appendInterpolation(minute: Date.FormatStyle.Symbol.Minute) {
        format += minute.w < 0 ? "" : minute.w == 1 ? "mm" : "m"
      }
      public mutating func appendInterpolation(second: Date.FormatStyle.Symbol.Second) {
        format += second.w < 0 ? "" : second.w == 1 ? "ss" : "s"
      }
      public mutating func appendInterpolation(secondFraction: Date.FormatStyle.Symbol.SecondFraction) {
        format += secondFraction.pattern
      }
      public mutating func appendInterpolation(timeZone: Date.FormatStyle.Symbol.TimeZone) {
        format += _SymbolPattern.timeZone(timeZone.w)
      }
    }
  }

  /// A date in a fixed pattern: the symbols as written, in the root locale
  /// unless a locale is given.
  public struct VerbatimFormatStyle: Foundation.FormatStyle, Codable, Hashable, Sendable {
    public var timeZone: TimeZone
    public var calendar: Calendar
    public var locale: Locale?
    internal var formatPattern: String

    public init(format: FormatString, locale: Locale? = nil, timeZone: TimeZone, calendar: Calendar) {
      self.formatPattern = format.rawFormat
      self.locale = locale
      self.timeZone = timeZone
      self.calendar = calendar
    }
    public func format(_ value: Date) -> String {
      return _patternFormatter(formatPattern, locale: locale, timeZone: timeZone, calendar: calendar).string(from: value)
    }
    public func locale(_ locale: Locale) -> Self { var s = self; s.locale = locale; return s }
  }

  /// Dates read in a fixed pattern.
  public struct ParseStrategy: Foundation.ParseStrategy, Codable, Hashable, Sendable {
    public var isLenient: Bool
    public var twoDigitStartDate: Date
    public var locale: Locale?
    public var timeZone: TimeZone
    public var calendar: Calendar
    public private(set) var format: String

    public init(format: FormatString, locale: Locale? = nil, timeZone: TimeZone,
                calendar: Calendar = Calendar(identifier: .gregorian), isLenient: Bool = true,
                twoDigitStartDate: Date = Date(timeIntervalSince1970: 0)) {
      self.init(_pattern: format.rawFormat, locale: locale, timeZone: timeZone, calendar: calendar, isLenient: isLenient,
                twoDigitStartDate: twoDigitStartDate)
    }
    internal init(_pattern: String, locale: Locale?, timeZone: TimeZone, calendar: Calendar, isLenient: Bool,
                  twoDigitStartDate: Date) {
      self.format = _pattern
      self.locale = locale
      self.timeZone = timeZone
      self.calendar = calendar
      self.isLenient = isLenient
      self.twoDigitStartDate = twoDigitStartDate
    }
    public func parse(_ value: String) throws -> Date {
      let f = _patternFormatter(format, locale: locale, timeZone: timeZone, calendar: calendar)
      f.isLenient = isLenient
      f.twoDigitStartDate = twoDigitStartDate
      // fields the text leaves out are ICU's cleared ones: 1 January, 00:00,
      // of the epoch's year in the zone (1969 west of GMT); DateFormatter's
      // own default is 2000-01-01
      var gregorian = Calendar(identifier: .gregorian)
      gregorian.timeZone = timeZone
      let year = gregorian.component(.year, from: Date(timeIntervalSince1970: 0))
      f.defaultDate = gregorian.date(from: DateComponents(year: year, month: 1, day: 1))
      guard let d = f.date(from: value) else {
        throw CocoaError(.formatting, userInfo: ["NSDebugDescription": "Cannot parse \(value). String should adhere to the specified format, such as \(f.string(from: Date()))"])
      }
      return d
    }
  }
}

extension Date.VerbatimFormatStyle: ParseableFormatStyle {
  public var parseStrategy: Date.ParseStrategy {
    return Date.ParseStrategy(_pattern: formatPattern, locale: locale, timeZone: timeZone, calendar: calendar, isLenient: false,
                              twoDigitStartDate: Date(timeIntervalSince1970: 0))
  }
}

extension Foundation.FormatStyle where Self == Date.VerbatimFormatStyle {
  public static func verbatim(_ format: Date.FormatString, locale: Locale? = nil, timeZone: TimeZone,
                              calendar: Calendar) -> Date.VerbatimFormatStyle {
    return Date.VerbatimFormatStyle(format: format, locale: locale, timeZone: timeZone, calendar: calendar)
  }
}

extension Foundation.ParseStrategy where Self == Date.ParseStrategy {
  public static func fixed(format: Date.FormatString, timeZone: TimeZone, locale: Locale? = nil) -> Self {
    return Date.ParseStrategy(format: format, locale: locale, timeZone: timeZone)
  }
}

/// A DateFormatter for a pattern; without a locale, CLDR's root locale,
/// which names no months or weekdays ("M11", "Tue", "CE").
internal func _patternFormatter(_ pattern: String, locale: Locale?, timeZone: TimeZone, calendar: Calendar) -> DateFormatter {
  let f = DateFormatter()
  f.locale = locale ?? Locale(identifier: "root")
  f.timeZone = timeZone
  f.calendar = calendar
  f.dateFormat = pattern
  return f
}

// MARK: parsing with a Date.FormatStyle

extension Date.FormatStyle {
  /// The pattern the style's text is read with: the locale's pattern for
  /// the skeleton of its styles or fields (as swift-foundation asks ICU for
  /// one), with the zone after a complete time.
  internal var _parsePattern: String {
    let d = date ?? (time == nil ? .numeric : .omitted)
    let t = time ?? (date == nil ? .shortened : .omitted)
    if let (ds, ts) = _skeletons(date: d, time: t), !(ds + ts).isEmpty,
       let p = DateFormatter.dateFormat(fromTemplate: ds + ts, options: 0, locale: locale), !p.isEmpty {
      return _fields.isEmpty && t == .complete ? p + " z" : p
    }
    // fields without a generated pattern: their letters in skeleton order
    var parts: [String] = []
    if let w = _fields["G"] { parts.append(_SymbolPattern.era(w)) }
    if let w = _fields["y"] { parts.append(_SymbolPattern.year(w)) }
    if let w = _fields["M"] { parts.append(_SymbolPattern.month(w)) }
    if let w = _fields["d"] { parts.append(_SymbolPattern.day(w)) }
    if let w = _fields["D"] { parts.append(_SymbolPattern.dayOfYear(w)) }
    if let w = _fields["E"] { parts.append(_SymbolPattern.weekday(w == 0 ? 0 : w == 1 ? 1 : w == 2 ? 2 : w == 3 ? 3 : 4)) }
    var time: [String] = []
    if let w = _fields["h"] { time.append(w % 10 == 1 ? "hh" : "h") }
    if let w = _fields["m"] { time.append(w == 1 ? "mm" : "m") }
    if let w = _fields["s"] { time.append(w == 1 ? "ss" : "s") }
    var pattern = parts.joined(separator: " ")
    if !time.isEmpty { pattern += (pattern.isEmpty ? "" : " ") + time.joined(separator: ":") + (_fields["h"].map { $0 < 10 } ?? false ? " a" : "") }
    if let w = _fields["z"] { pattern += " " + _SymbolPattern.timeZone(Swift.max(0, w)) }
    return pattern
  }
}

extension Date.FormatStyle: ParseableFormatStyle {
  public var parseStrategy: Date.ParseStrategy {
    return Date.ParseStrategy(_pattern: _parsePattern, locale: locale, timeZone: timeZone, calendar: calendar, isLenient: true,
                              twoDigitStartDate: Date(timeIntervalSince1970: 0))
  }
}

extension Date.FormatStyle: Foundation.ParseStrategy {
  public func parse(_ value: String) throws -> Date { return try parseStrategy.parse(value) }
}
