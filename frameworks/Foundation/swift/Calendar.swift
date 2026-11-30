// Calendar and DateComponents: the Gregorian calendar (ISO 8601's too,
// which differs only in the first weekday and minimum days in the first
// week), in a time zone, by civil-date arithmetic on days since the epoch.

public struct Calendar: Hashable, Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
  public enum Identifier: Hashable, Codable, Sendable {
    case gregorian, buddhist, chinese, coptic, ethiopicAmeteMihret, ethiopicAmeteAlem, hebrew, iso8601, indian,
      islamic, islamicCivil, japanese, persian, republicOfChina, islamicTabular, islamicUmmAlQura
  }

  public enum Component: Hashable, Sendable {
    case era, year, month, day, hour, minute, second, weekday, weekdayOrdinal, quarter, weekOfMonth, weekOfYear,
      yearForWeekOfYear, nanosecond, calendar, timeZone, isLeapMonth, dayOfYear, isRepeatedDay
  }

  public enum SearchDirection: Hashable, Sendable { case forward, backward }
  public enum RepeatedTimePolicy: Hashable, Sendable { case first, last }
  public enum MatchingPolicy: Hashable, Sendable { case nextTime, nextTimePreservingSmallerComponents, previousTimePreservingSmallerComponents, strict }

  public let identifier: Identifier
  public var timeZone: TimeZone
  public var locale: Locale?
  internal var _firstWeekday: Int?
  internal var _minimumDaysInFirstWeek: Int?
  /// The locale's first day of the week (CLDR's week data for its region)
  /// unless set; ISO 8601's is Monday.
  public var firstWeekday: Int {
    get { return _firstWeekday ?? (identifier == .iso8601 ? 2 : Calendar._firstWeekday(for: locale)) }
    set { _firstWeekday = newValue }
  }
  public var minimumDaysInFirstWeek: Int {
    get { return _minimumDaysInFirstWeek ?? (identifier == .iso8601 ? 4 : Calendar._minimumDays(for: locale)) }
    set { _minimumDaysInFirstWeek = newValue }
  }

  public init(identifier: Identifier) {
    self.identifier = identifier
    timeZone = TimeZone.current
    locale = Locale.current
  }

  /// The region a locale's week data comes from (its own, or its
  /// language's usual one).
  internal static func _weekRegion(_ locale: Locale?) -> String {
    let l = locale ?? Locale.current
    if let r = l.regionCode { return r }
    switch l.languageCode ?? "en" {
    case "de": return "DE"
    case "fr": return "FR"
    case "es": return "ES"
    case "it": return "IT"
    case "ja": return "JP"
    case "zh": return "CN"
    case "pt": return "BR"
    case "ar": return "EG"
    case "ru": return "RU"
    case "sv": return "SE"
    default: return "US"
    }
  }
  internal static func _firstWeekday(for locale: Locale?) -> Int {
    let days = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
    if let fw = locale?._keywords["fw"], let i = days.firstIndex(of: fw) { return i + 1 }
    let r = _weekRegion(locale)
    let sunday: Set<String> = ["AG", "AS", "BD", "BR", "BS", "BT", "BW", "BZ", "CA", "CN", "CO", "DM", "DO", "ET", "GT", "GU",
                               "HK", "HN", "ID", "IL", "IN", "JM", "JP", "KE", "KH", "KR", "LA", "MH", "MM", "MO", "MT", "MX",
                               "MZ", "NI", "NP", "PA", "PE", "PH", "PK", "PR", "PT", "PY", "SA", "SG", "SV", "TH", "TT", "TW",
                               "UM", "US", "VE", "VI", "WS", "YE", "ZA", "ZW"]
    let saturday: Set<String> = ["AE", "AF", "BH", "DJ", "DZ", "EG", "IQ", "IR", "JO", "KW", "LY", "OM", "QA", "SD", "SY"]
    if sunday.contains(r) { return 1 }
    if saturday.contains(r) { return 7 }
    if r == "MV" { return 6 }
    return 2
  }
  internal static func _minimumDays(for locale: Locale?) -> Int {
    let iso: Set<String> = ["AD", "AN", "AT", "AX", "BE", "BG", "CH", "CZ", "DE", "DK", "EE", "ES", "FI", "FJ", "FO", "FR", "GB",
                            "GF", "GG", "GI", "GP", "GR", "HU", "IE", "IM", "IS", "IT", "JE", "LI", "LT", "LU", "MC", "MQ", "NL",
                            "NO", "PL", "RE", "RU", "SE", "SJ", "SK", "SM", "VA"]
    return iso.contains(_weekRegion(locale)) ? 4 : 1
  }
  public static var current: Calendar { return Calendar(identifier: .gregorian) }
  public static var autoupdatingCurrent: Calendar { return current }

  public var description: String { return "\(identifier) (\(timeZone.identifier))" }
  public var debugDescription: String { return description }

  /// The calendar's names in its locale's language (CLDR's), as a date
  /// formatter for the locale has them.
  internal var _symbolFormatter: DateFormatter {
    let f = DateFormatter()
    f.locale = locale ?? Locale.current
    return f
  }
  internal var _symbols: _CalendarSymbols { return _CalendarSymbols.for(locale ?? Locale.current) }
  public var eraSymbols: [String] { return _symbolFormatter.eraSymbols }
  public var longEraSymbols: [String] { return _symbolFormatter.longEraSymbols }
  public var monthSymbols: [String] { return _symbolFormatter.monthSymbols }
  public var shortMonthSymbols: [String] { return _symbolFormatter.shortMonthSymbols }
  public var veryShortMonthSymbols: [String] { return _symbolFormatter.veryShortMonthSymbols }
  public var standaloneMonthSymbols: [String] { return _symbolFormatter.standaloneMonthSymbols }
  public var shortStandaloneMonthSymbols: [String] { return _symbolFormatter.shortStandaloneMonthSymbols }
  public var veryShortStandaloneMonthSymbols: [String] { return _symbolFormatter.veryShortStandaloneMonthSymbols }
  public var weekdaySymbols: [String] { return _symbolFormatter.weekdaySymbols }
  public var shortWeekdaySymbols: [String] { return _symbolFormatter.shortWeekdaySymbols }
  public var veryShortWeekdaySymbols: [String] { return _symbolFormatter.veryShortWeekdaySymbols }
  public var standaloneWeekdaySymbols: [String] { return _symbolFormatter.standaloneWeekdaySymbols }
  public var shortStandaloneWeekdaySymbols: [String] { return _symbolFormatter.shortStandaloneWeekdaySymbols }
  public var veryShortStandaloneWeekdaySymbols: [String] { return _symbolFormatter.veryShortStandaloneWeekdaySymbols }
  public var quarterSymbols: [String] { return _symbolFormatter.quarterSymbols }
  public var shortQuarterSymbols: [String] { return _symbolFormatter.shortQuarterSymbols }
  public var standaloneQuarterSymbols: [String] { return _symbolFormatter.standaloneQuarterSymbols }
  public var shortStandaloneQuarterSymbols: [String] { return _symbolFormatter.shortStandaloneQuarterSymbols }
  public var amSymbol: String { return _symbolFormatter.amSymbol }
  public var pmSymbol: String { return _symbolFormatter.pmSymbol }

  // MARK: civil dates

  /// Days since 1970-01-01 for a proleptic Gregorian date (month 1...12).
  internal static func days(year y0: Int, month m: Int, day d: Int) -> Int {
    let y = m <= 2 ? y0 - 1 : y0
    let era = (y >= 0 ? y : y - 399) / 400
    let yoe = y - era * 400
    let mp = (m + 9) % 12
    let doy = (153 * mp + 2) / 5 + d - 1
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
    return era * 146097 + doe - 719468
  }
  /// The Gregorian (year, month, day) of a count of days since 1970-01-01.
  internal static func civil(_ z0: Int) -> (year: Int, month: Int, day: Int) {
    let z = z0 + 719468
    let era = (z >= 0 ? z : z - 146096) / 146097
    let doe = z - era * 146097
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
    let y = yoe + era * 400
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
    let mp = (5 * doy + 2) / 153
    let d = doy - (153 * mp + 2) / 5 + 1
    let m = mp < 10 ? mp + 3 : mp - 9
    return (m <= 2 ? y + 1 : y, m, d)
  }
  internal static func isLeap(_ y: Int) -> Bool { return (y % 4 == 0 && y % 100 != 0) || y % 400 == 0 }
  internal static func daysIn(year: Int, month: Int) -> Int {
    switch month {
    case 2: return isLeap(year) ? 29 : 28
    case 4, 6, 9, 11: return 30
    default: return 31
    }
  }

  /// Local seconds since 1970 for a date in this calendar's zone.
  private func local(_ date: Date) -> Double {
    return date.timeIntervalSince1970 + Double(timeZone.secondsFromGMT(for: date))
  }
  /// The date for local seconds since 1970 (zone offsets near transitions
  /// are taken at the result).
  /// The instant a local time names: the earlier one when it occurs twice
  /// (clocks going back), and one taken with the offset before the change
  /// when it doesn't occur (clocks going forward: 2:30 becomes 3:30).
  private func date(local seconds: Double) -> Date {
    func off(_ t: Double) -> Double { return Double(timeZone.secondsFromGMT(for: Date(timeIntervalSince1970: t))) }
    let before = off(seconds - 86400), after = off(seconds + 86400)
    var valid: [Double] = []
    for o in Set([before, after, off(seconds - off(seconds))]) {
      let t = seconds - o
      if off(t) == o { valid.append(t) }
    }
    if let first = valid.min() { return Date(timeIntervalSince1970: first) }
    return Date(timeIntervalSince1970: seconds - before)
  }

  private struct Fields {
    var year = 0, month = 0, day = 0, hour = 0, minute = 0, second = 0, nanosecond = 0, weekday = 0, dayOfYear = 0
  }
  private func fields(_ date: Date) -> Fields {
    let t = local(date)
    let secs = t.rounded(.down)
    let dayIndex = Int((secs / 86400).rounded(.down))
    let sod = Int(secs) - dayIndex * 86400
    let c = Calendar.civil(dayIndex)
    var f = Fields()
    f.year = c.year
    f.month = c.month
    f.day = c.day
    f.hour = sod / 3600
    f.minute = sod / 60 % 60
    f.second = sod % 60
    f.nanosecond = Int(((t - secs) * 1e9).rounded())
    // 1970-01-01 was a Thursday (weekday 5, Sunday = 1).
    f.weekday = ((dayIndex % 7) + 7 + 4) % 7 + 1
    f.dayOfYear = dayIndex - Calendar.days(year: c.year, month: 1, day: 1) + 1
    return f
  }

  // MARK: components

  public func component(_ component: Component, from date: Date) -> Int {
    return dateComponents([component], from: date).value(for: component) ?? 0
  }
  public func dateComponents(_ components: Set<Component>, from date: Date) -> DateComponents {
    let f = fields(date)
    var dc = DateComponents()
    for c in components {
      switch c {
      case .era: dc.era = f.year > 0 ? 1 : 0
      case .year: dc.year = f.year
      case .month: dc.month = f.month
      case .day: dc.day = f.day
      case .hour: dc.hour = f.hour
      case .minute: dc.minute = f.minute
      case .second: dc.second = f.second
      case .nanosecond: dc.nanosecond = f.nanosecond
      case .weekday: dc.weekday = f.weekday
      case .weekdayOrdinal: dc.weekdayOrdinal = (f.day - 1) / 7 + 1
      case .quarter: dc.quarter = (f.month - 1) / 3 + 1
      case .weekOfMonth: dc.weekOfMonth = weekOf(day: f.day, weekday: f.weekday)
      case .weekOfYear: dc.weekOfYear = yearWeek(f).week
      case .yearForWeekOfYear: dc.yearForWeekOfYear = yearWeek(f).year
      case .dayOfYear: dc.dayOfYear = f.dayOfYear
      case .calendar: dc.calendar = self
      case .timeZone: dc.timeZone = timeZone
      case .isLeapMonth: dc.isLeapMonth = false
      case .isRepeatedDay: break
      }
    }
    return dc
  }
  /// The week of the year a day falls in and the year that week belongs to,
  /// as ICU counts them: week 1 is the first week (starting on
  /// `firstWeekday`) with at least `minimumDaysInFirstWeek` days of the year;
  /// days before it are in the previous year's last week, and days in the
  /// week holding the next year's week 1 are in that week.
  private func yearWeek(_ f: Fields) -> (week: Int, year: Int) {
    let minDays = Swift.max(1, Swift.min(7, minimumDaysInFirstWeek))
    let dayIndex = Calendar.days(year: f.year, month: f.month, day: f.day)
    // the day index on which week 1 of a year starts
    func week1Start(_ y: Int) -> Int {
      let jan1 = Calendar.days(year: y, month: 1, day: 1)
      let jan1Weekday = ((jan1 % 7) + 7 + 4) % 7 + 1
      let lead = (jan1Weekday - firstWeekday + 7) % 7
      return 7 - lead >= minDays ? jan1 - lead : jan1 - lead + 7
    }
    let next = week1Start(f.year + 1)
    if dayIndex >= next { return ((dayIndex - next) / 7 + 1, f.year + 1) }
    let this = week1Start(f.year)
    if dayIndex >= this { return ((dayIndex - this) / 7 + 1, f.year) }
    return ((dayIndex - week1Start(f.year - 1)) / 7 + 1, f.year - 1)
  }
  /// The week of a day `n` days into a month, given its weekday: a first
  /// partial week shorter than `minimumDaysInFirstWeek` is week 0.
  private func weekOf(day n: Int, weekday: Int) -> Int {
    let firstWeekdayOfPeriod = ((weekday - 1 - (n - 1)) % 7 + 7) % 7 + 1
    let offset = (firstWeekdayOfPeriod - firstWeekday + 7) % 7
    let minDays = Swift.max(1, Swift.min(7, minimumDaysInFirstWeek))
    return (n - 1 + offset) / 7 + (7 - offset >= minDays ? 1 : 0)
  }
  public func dateComponents(in timeZone: TimeZone, from date: Date) -> DateComponents {
    var c = self
    c.timeZone = timeZone
    var dc = c.dateComponents([.era, .year, .month, .day, .hour, .minute, .second, .nanosecond, .weekday,
                               .weekdayOrdinal, .quarter, .weekOfMonth, .weekOfYear, .yearForWeekOfYear, .dayOfYear],
                              from: date)
    dc.calendar = c
    dc.timeZone = timeZone
    return dc
  }
  public func dateComponents(_ components: Set<Component>, from start: Date, to end: Date) -> DateComponents {
    var dc = DateComponents()
    var cursor = start
    // the seconds left, to the microsecond: a Date's Double is off by a few
    // ten-millionths near today, which would make a minute 59.9999999 seconds
    // and count it as none (ICU likewise counts whole milliseconds)
    func remaining() -> Double { return (end.timeIntervalSince(cursor) * 1e6).rounded() / 1e6 }
    let ordered: [Component] = [.era, .year, .month, .weekOfYear, .weekOfMonth, .day, .hour, .minute, .second, .nanosecond]
    for c in ordered where components.contains(c) {
      switch c {
      case .year, .month:
        var n = 0
        let forward = end >= cursor
        while let next = date(byAdding: c, value: forward ? n + 1 : n - 1, to: cursor),
              forward ? next <= end : next >= end {
          n += forward ? 1 : -1
          if abs(n) > 100000 { break }
        }
        if c == .year { dc.year = n } else { dc.month = n }
        cursor = date(byAdding: c, value: n, to: cursor) ?? cursor
      case .weekOfYear, .weekOfMonth:
        let n = Int((remaining() / 604800).rounded(.towardZero))
        if c == .weekOfYear { dc.weekOfYear = n } else { dc.weekOfMonth = n }
        cursor = cursor.addingTimeInterval(Double(n) * 604800)
      case .day:
        let n = Int((remaining() / 86400).rounded(.towardZero))
        dc.day = n
        cursor = date(byAdding: .day, value: n, to: cursor) ?? cursor
      case .hour:
        let n = Int((remaining() / 3600).rounded(.towardZero))
        dc.hour = n
        cursor = cursor.addingTimeInterval(Double(n) * 3600)
      case .minute:
        let n = Int((remaining() / 60).rounded(.towardZero))
        dc.minute = n
        cursor = cursor.addingTimeInterval(Double(n) * 60)
      case .second:
        let n = Int(remaining().rounded(.towardZero))
        dc.second = n
        cursor = cursor.addingTimeInterval(Double(n))
      case .nanosecond:
        dc.nanosecond = Int((end.timeIntervalSince(cursor) * 1e9).rounded(.towardZero))
      default: break
      }
    }
    return dc
  }

  public func date(from components: DateComponents) -> Date? {
    var c = self
    if let tz = components.timeZone { c.timeZone = tz }
    var year = components.year ?? 2001
    var month = components.month ?? 1
    // Normalize months outside 1...12 into years.
    year += (month - 1 >= 0 ? (month - 1) / 12 : (month - 12) / 12)
    month = ((month - 1) % 12 + 12) % 12 + 1
    var dayIndex: Int
    if let doy = components.dayOfYear, components.day == nil {
      dayIndex = Calendar.days(year: year, month: 1, day: 1) + doy - 1
    } else {
      dayIndex = Calendar.days(year: year, month: month, day: 1) + (components.day ?? 1) - 1
    }
    if let wd = components.weekday, components.day == nil {
      // The weekdayOrdinal-th (default first) `wd` of the month.
      let firstWeekday = ((dayIndex % 7) + 7 + 4) % 7 + 1
      let ordinal = components.weekdayOrdinal ?? 1
      dayIndex += (wd - firstWeekday + 7) % 7 + (ordinal - 1) * 7
    }
    let seconds = Double(dayIndex) * 86400 + Double(components.hour ?? 0) * 3600 + Double(components.minute ?? 0) * 60 +
      Double(components.second ?? 0) + Double(components.nanosecond ?? 0) / 1e9
    return c.date(local: seconds)
  }

  public func startOfDay(for date: Date) -> Date {
    let f = fields(date)
    return self.date(local: Double(Calendar.days(year: f.year, month: f.month, day: f.day)) * 86400)
  }

  // MARK: arithmetic

  public func date(byAdding component: Component, value: Int, to date: Date, wrappingComponents: Bool = false) -> Date? {
    var dc = DateComponents()
    dc.setValue(value, for: component)
    return self.date(byAdding: dc, to: date, wrappingComponents: wrappingComponents)
  }
  public func date(byAdding components: DateComponents, to date: Date, wrappingComponents: Bool = false) -> Date? {
    if wrappingComponents { return _wrappingAdd(components, to: date) }
    var f = fields(date)
    if components.era == nil, components.year == nil, components.month == nil, components.day == nil,
       components.weekOfYear == nil, components.weekOfMonth == nil, components.weekday == nil {
      // Only time units: absolute seconds.
      let secs = Double(components.hour ?? 0) * 3600 + Double(components.minute ?? 0) * 60 +
        Double(components.second ?? 0) + Double(components.nanosecond ?? 0) / 1e9
      return date.addingTimeInterval(secs)
    }
    // the larger unit first, each step keeping the day within its month
    // (Feb 29 + 1 year + 2 months: Feb 28, then Apr 28)
    if let y = components.year, y != 0 {
      f.year += y
      f.day = min(f.day, Calendar.daysIn(year: f.year, month: f.month))
    }
    var months = f.month - 1 + (components.month ?? 0)
    f.year += months >= 0 ? months / 12 : (months - 11) / 12
    months = (months % 12 + 12) % 12
    f.month = months + 1
    f.day = min(f.day, Calendar.daysIn(year: f.year, month: f.month))
    var dayIndex = Calendar.days(year: f.year, month: f.month, day: f.day)
    dayIndex += (components.day ?? 0) + 7 * ((components.weekOfYear ?? 0) + (components.weekOfMonth ?? 0)) +
      (components.weekday ?? 0)
    let seconds = Double(dayIndex) * 86400 + Double(f.hour) * 3600 + Double(f.minute) * 60 + Double(f.second) +
      Double(f.nanosecond) / 1e9 + Double(components.hour ?? 0) * 3600 + Double(components.minute ?? 0) * 60 +
      Double(components.second ?? 0) + Double(components.nanosecond ?? 0) / 1e9
    return self.date(local: seconds)
  }

  public func isDate(_ a: Date, inSameDayAs b: Date) -> Bool { return startOfDay(for: a) == startOfDay(for: b) }
  public func isDateInToday(_ date: Date) -> Bool { return isDate(date, inSameDayAs: Date()) }
  public func isDateInYesterday(_ date: Date) -> Bool {
    return self.date(byAdding: .day, value: 1, to: date).map { isDateInToday($0) } ?? false
  }
  public func isDateInTomorrow(_ date: Date) -> Bool {
    return self.date(byAdding: .day, value: -1, to: date).map { isDateInToday($0) } ?? false
  }
  /// Adding with each unit cycling within the next larger one and no carry
  /// (Jan 31 + 1 day: Jan 1; 23:00 + 2 hours: 01:00 the same day).
  internal func _wrappingAdd(_ c: DateComponents, to date: Date) -> Date? {
    var dc = dateComponents([.year, .month, .day, .hour, .minute, .second, .nanosecond, .weekday], from: date)
    func wrap(_ v: Int, _ add: Int, _ low: Int, _ count: Int) -> Int { return ((v - low + add) % count + count) % count + low }
    if let y = c.year { dc.year! += y }
    if let m = c.month { dc.month = wrap(dc.month!, m, 1, 12) }
    let days = Calendar.daysIn(year: dc.year!, month: dc.month!)
    dc.day = min(dc.day!, days)
    if let d = c.day { dc.day = wrap(dc.day!, d, 1, days) }
    if let w = c.weekday {
      // within the week (from the calendar's first weekday), in days
      let index = (dc.weekday! - firstWeekday + 7) % 7
      dc.day! += wrap(index, w, 0, 7) - index
    }
    if let h = c.hour { dc.hour = wrap(dc.hour!, h, 0, 24) }
    if let m = c.minute { dc.minute = wrap(dc.minute!, m, 0, 60) }
    if let sec = c.second { dc.second = wrap(dc.second!, sec, 0, 60) }
    if let n = c.nanosecond { dc.nanosecond = wrap(dc.nanosecond!, n, 0, 1_000_000_000) }
    dc.weekday = nil
    guard var result = self.date(from: dc) else { return nil }
    // weeks roll as ICU rolls them: the same weekday in the week so many
    // weeks on, counted round the month's (or year's) weeks, kept within
    // the month (or year)
    if let w = c.weekOfMonth, w != 0 {
      let weeks = range(of: .weekOfMonth, in: .month, for: result)?.count ?? 5
      let current = component(.weekOfMonth, from: result)
      let target = wrap(current, w, 1, weeks)
      result = _clamped(result.addingTimeInterval(Double(7 * (target - current)) * 86400), within: .month, of: result)
    }
    if let w = c.weekOfYear, w != 0 {
      // counted round the weeks of the date's week-based year, once (as
      // ICU does: a roll past a whole year more lands outside it)
      let year = component(.yearForWeekOfYear, from: result)
      var last = self.date(from: DateComponents(year: year, month: 12, day: 31, hour: 12)) ?? result
      if component(.yearForWeekOfYear, from: last) != year { last = last.addingTimeInterval(-7 * 86400) }
      let weeks = component(.weekOfYear, from: last)
      var target = component(.weekOfYear, from: result) + w
      if target < 1 { target += weeks } else if target > weeks { target -= weeks }
      result = result.addingTimeInterval(Double(7 * (target - component(.weekOfYear, from: result))) * 86400)
    }
    return result
  }

  /// A date moved into the month (or year) of another, keeping its time:
  /// to the first or last day when it fell before or after.
  internal func _clamped(_ d: Date, within unit: Component, of reference: Date) -> Date {
    guard let span = dateInterval(of: unit, for: reference) else { return d }
    if d < span.start {
      return d.addingTimeInterval((span.start.timeIntervalSince(startOfDay(for: d)) / 86400).rounded(.up) * 86400)
    }
    if d >= span.end {
      return d.addingTimeInterval(-((startOfDay(for: d).timeIntervalSince(span.end) / 86400).rounded(.down) + 1) * 86400)
    }
    return d
  }

  /// The weekend's days (weekday numbers, Sunday 1) in the calendar's
  /// region, as CLDR has them: Saturday and Sunday, but Friday and
  /// Saturday in much of the Middle East, only Sunday in India and Uganda.
  internal var _weekendDays: Set<Int> {
    switch Calendar._weekRegion(locale) {
    case "IN", "UG": return [1]
    case "AF": return [5, 6]
    case "IR": return [6]
    case "BD", "BH", "EG", "IL", "IQ", "JO", "KW", "LY", "OM", "QA", "SA", "SD", "SY", "YE": return [6, 7]
    default: return [1, 7]
    }
  }
  public func isDateInWeekend(_ date: Date) -> Bool {
    return _weekendDays.contains(component(.weekday, from: date))
  }
  /// The whole weekend a date falls in, midnight to midnight.
  public func dateIntervalOfWeekend(containing date: Date) -> DateInterval? {
    guard isDateInWeekend(date) else { return nil }
    var first = startOfDay(for: date)
    while let prev = self.date(byAdding: .day, value: -1, to: first), isDateInWeekend(prev) { first = prev }
    var end = startOfDay(for: date)
    while let next = self.date(byAdding: .day, value: 1, to: end), isDateInWeekend(end) { end = next }
    return DateInterval(start: first, end: end)
  }
  public func dateIntervalOfWeekend(containing date: Date, start: inout Date, interval: inout TimeInterval) -> Bool {
    guard let w = dateIntervalOfWeekend(containing: date) else { return false }
    start = w.start
    interval = w.duration
    return true
  }
  /// The next weekend after a date (one it falls in does not count), or
  /// the one before it.
  public func nextWeekend(startingAfter date: Date, direction: SearchDirection = .forward) -> DateInterval? {
    // forward: the first weekend starting after the date's day; backward:
    // the last one starting before it (the weekend in progress, when the
    // date is not its first day)
    let today = startOfDay(for: date)
    let step = direction == .forward ? 1 : -1
    var day = today
    for _ in 0..<15 {
      guard let next = self.date(byAdding: .day, value: step, to: day) else { return nil }
      day = next
      guard isDateInWeekend(day), let w = dateIntervalOfWeekend(containing: day) else { continue }
      if direction == .forward ? w.start > today : w.start < today { return w }
    }
    return nil
  }
  public func nextWeekend(startingAfter date: Date, start: inout Date, interval: inout TimeInterval,
                          direction: SearchDirection = .forward) -> Bool {
    guard let w = nextWeekend(startingAfter: date, direction: direction) else { return false }
    start = w.start
    interval = w.duration
    return true
  }

  /// The dates after `start` matching the components (as nextDate finds
  /// them one after another), within the range if one is given.
  public func dates(byMatching components: DateComponents, startingAt start: Date, in range: Range<Date>? = nil,
                    matchingPolicy: MatchingPolicy = .nextTime, repeatedTimePolicy: RepeatedTimePolicy = .first,
                    direction: SearchDirection = .forward) -> some Sendable & Sequence<Date> {
    return _DatesByMatching(calendar: self, components: components, start: start, range: range, matchingPolicy: matchingPolicy,
                            repeatedTimePolicy: repeatedTimePolicy, direction: direction)
  }
  /// start + value, start + 2 × value, ... (each from the start), within the
  /// range if one is given.
  public func dates(byAdding component: Component, value: Int = 1, startingAt start: Date, in range: Range<Date>? = nil,
                    wrappingComponents: Bool = false) -> some Sendable & Sequence<Date> {
    var step = DateComponents()
    step.setValue(value, for: component)
    return _DatesByAdding(calendar: self, step: step, start: start, range: range, wrapping: wrappingComponents)
  }
  public func dates(byAdding components: DateComponents, startingAt start: Date, in range: Range<Date>? = nil,
                    wrappingComponents: Bool = false) -> some Sendable & Sequence<Date> {
    return _DatesByAdding(calendar: self, step: components, start: start, range: range, wrapping: wrappingComponents)
  }
  public func isDate(_ a: Date, equalTo b: Date, toGranularity component: Component) -> Bool {
    return compare(a, to: b, toGranularity: component) == .orderedSame
  }
  public func compare(_ a: Date, to b: Date, toGranularity component: Component) -> ComparisonResult {
    let units: [Component]
    switch component {
    case .era, .year: units = [.year]
    case .month, .quarter: units = [.year, .month]
    case .day, .weekday, .dayOfYear: units = [.year, .month, .day]
    case .hour: units = [.year, .month, .day, .hour]
    case .minute: units = [.year, .month, .day, .hour, .minute]
    case .second: units = [.year, .month, .day, .hour, .minute, .second]
    case .weekOfYear, .weekOfMonth, .yearForWeekOfYear:
      let sa = startOfWeek(a), sb = startOfWeek(b)
      return sa == sb ? .orderedSame : (sa < sb ? .orderedAscending : .orderedDescending)
    default: return a == b ? .orderedSame : (a < b ? .orderedAscending : .orderedDescending)
    }
    let ca = dateComponents(Set(units), from: a), cb = dateComponents(Set(units), from: b)
    for u in units {
      let x = ca.value(for: u) ?? 0, y = cb.value(for: u) ?? 0
      if x != y { return x < y ? .orderedAscending : .orderedDescending }
    }
    return .orderedSame
  }
  private func startOfWeek(_ date: Date) -> Date {
    let w = component(.weekday, from: date)
    let back = (w - firstWeekday + 7) % 7
    return startOfDay(for: self.date(byAdding: .day, value: -back, to: date) ?? date)
  }

  public func range(of smaller: Component, in larger: Component, for date: Date) -> Range<Int>? {
    let f = fields(date)
    switch (smaller, larger) {
    case (.day, .month): return 1..<(Calendar.daysIn(year: f.year, month: f.month) + 1)
    case (.day, .year), (.dayOfYear, .year): return 1..<(Calendar.isLeap(f.year) ? 367 : 366)
    case (.month, .year): return 1..<13
    case (.hour, .day): return 0..<24
    case (.minute, .hour): return 0..<60
    case (.second, .minute): return 0..<60
    case (.weekday, .weekOfYear), (.weekday, .weekOfMonth): return 1..<8
    case (.weekOfMonth, .month):
      let last = Calendar.daysIn(year: f.year, month: f.month)
      let lastDate = self.date(from: DateComponents(year: f.year, month: f.month, day: last)) ?? date
      return 1..<(component(.weekOfMonth, from: lastDate) + 1)
    default: return nil
    }
  }
  public func minimumRange(of component: Component) -> Range<Int>? {
    switch component {
    case .month: return 1..<13
    case .day: return 1..<29
    case .hour: return 0..<24
    case .minute, .second: return 0..<60
    case .weekday: return 1..<8
    default: return nil
    }
  }
  public func maximumRange(of component: Component) -> Range<Int>? {
    if component == .day { return 1..<32 }
    return minimumRange(of: component)
  }

  public func dateInterval(of component: Component, for date: Date) -> DateInterval? {
    let f = fields(date)
    let start: Date?
    let end: Date?
    switch component {
    case .day:
      start = startOfDay(for: date)
      end = start.flatMap { self.date(byAdding: .day, value: 1, to: $0) }
    case .month:
      start = self.date(from: DateComponents(year: f.year, month: f.month, day: 1))
      end = start.flatMap { self.date(byAdding: .month, value: 1, to: $0) }
    case .year:
      start = self.date(from: DateComponents(year: f.year, month: 1, day: 1))
      end = start.flatMap { self.date(byAdding: .year, value: 1, to: $0) }
    case .weekOfYear, .weekOfMonth:
      start = startOfWeek(date)
      end = start.flatMap { self.date(byAdding: .day, value: 7, to: $0) }
    case .hour:
      start = self.date(from: DateComponents(year: f.year, month: f.month, day: f.day, hour: f.hour))
      end = start?.addingTimeInterval(3600)
    case .minute:
      start = self.date(from: DateComponents(year: f.year, month: f.month, day: f.day, hour: f.hour, minute: f.minute))
      end = start?.addingTimeInterval(60)
    default: return nil
    }
    guard let s = start, let e = end else { return nil }
    return DateInterval(start: s, end: e)
  }

  /// The next date after `start` (before it, searching backward) whose
  /// components match `components`. Units smaller than the smallest one
  /// given take their least value (matching hour 9 is 9:00:00), larger ones
  /// not given are free. A day the month lacks (the 31st of November) and a
  /// time the clocks skip follow the matching policy: the next time that
  /// exists (the 1st of December 00:00), it with the smaller units kept,
  /// the previous one, or no match (strict).
  public func nextDate(after start: Date, matching components: DateComponents, matchingPolicy: MatchingPolicy,
                       repeatedTimePolicy: RepeatedTimePolicy = .first, direction: SearchDirection = .forward) -> Date? {
    let c = components
    let ranks: [(Int?, Int)] = [(c.era, 0), (c.year, 0), (c.yearForWeekOfYear, 0), (c.quarter, 1), (c.month, 1),
                               (c.weekOfYear, 1), (c.day, 2), (c.weekday, 2), (c.weekdayOrdinal, 2), (c.weekOfMonth, 2),
                               (c.dayOfYear, 2), (c.hour, 3), (c.minute, 4), (c.second, 5), (c.nanosecond, 6)]
    let smallest = ranks.filter { $0.0 != nil }.map { $0.1 }.max() ?? -1
    if smallest < 0 { return nil }
    func values(_ given: Int?, _ rank: Int, _ all: ClosedRange<Int>) -> [Int] {
      if let v = given { return all.contains(v) ? [v] : [] }
      return rank < smallest ? Array(all) : [all.lowerBound]
    }
    let hours = values(c.hour, 3, 0...23), minutes = values(c.minute, 4, 0...59), seconds = values(c.second, 5, 0...59)
    let nanos = Double(c.nanosecond ?? 0) / 1e9
    // the day's own fields: free above the smallest unit given, else 1
    let dayGiven = c.day != nil || c.weekday != nil || c.weekdayOrdinal != nil || c.weekOfMonth != nil || c.dayOfYear != nil
    let firstDayOnly = !dayGiven && smallest < 2
    let firstMonthOnly = c.month == nil && c.quarter == nil && c.weekOfYear == nil && smallest < 1
    let forward = direction == .forward
    let from = fields(start)
    var dayIndex = Calendar.days(year: from.year, month: from.month, day: from.day)
    let startTime = start.timeIntervalSince1970
    func dayMatches(_ f: Fields) -> Bool {
      if let y = c.year, y != f.year { return false }
      if let m = c.month, m != f.month { return false }
      if let q = c.quarter, q != (f.month - 1) / 3 + 1 { return false }
      if let d = c.day, d != f.day { return false }
      if let w = c.weekday, w != f.weekday { return false }
      if let o = c.weekdayOrdinal, o != (f.day - 1) / 7 + 1 { return false }
      if let w = c.weekOfMonth, w != weekOf(day: f.day, weekday: f.weekday) { return false }
      if let d = c.dayOfYear, d != f.dayOfYear { return false }
      if c.weekOfYear != nil || c.yearForWeekOfYear != nil {
        let yw = yearWeek(f)
        if let w = c.weekOfYear, w != yw.week { return false }
        if let y = c.yearForWeekOfYear, y != yw.year { return false }
      }
      if firstDayOnly && f.day != 1 { return false }
      if firstMonthOnly && f.month != 1 { return false }
      return true
    }
    func dayFields(_ index: Int) -> Fields {
      let civil = Calendar.civil(index)
      var f = Fields()
      f.year = civil.year; f.month = civil.month; f.day = civil.day
      f.weekday = ((index % 7) + 7 + 4) % 7 + 1
      f.dayOfYear = index - Calendar.days(year: civil.year, month: 1, day: 1) + 1
      return f
    }
    // the instants of a day's matching times, in search order; a skipped
    // time per the policy
    func times(_ index: Int) -> [Double] {
      var out: [Double] = []
      for h in hours { for m in minutes { for sec in seconds {
        let localSeconds = Double(index) * 86400 + Double(h * 3600 + m * 60 + sec) + nanos
        let t = date(local: localSeconds)
        let got = fields(t)
        if got.hour == h && got.minute == m && got.second == sec {
          // a repeated time: the later of the two when asked
          if repeatedTimePolicy == .last {
            let later = t.addingTimeInterval(3600), lf = fields(later)
            if lf.hour == h && lf.minute == m && lf.day == got.day { out.append(later.timeIntervalSince1970); continue }
          }
          out.append(t.timeIntervalSince1970)
        } else {
          // skipped by a clock change
          switch matchingPolicy {
          case .strict: continue
          case .nextTimePreservingSmallerComponents: out.append(t.timeIntervalSince1970)
          case .nextTime:
            let gapEnd = timeZone.nextDaylightSavingTimeTransition(after: t.addingTimeInterval(-7200))
            out.append((gapEnd ?? t).timeIntervalSince1970)
          case .previousTimePreservingSmallerComponents: out.append(t.timeIntervalSince1970 - 3600)
          }
        }
      } } }
      out.sort()
      return forward ? out : out.reversed()
    }
    // a missing day's time with the smaller units kept: those given, the
    // rest the start's ("the 31st at 9" from 15:33:20 gives 9:33:20)
    func keptTime(_ index: Int) -> [Double] {
      let h = c.hour ?? from.hour, m = c.minute ?? from.minute, sec = c.second ?? from.second
      return [date(local: Double(index) * 86400 + Double(h * 3600 + m * 60 + sec) + nanos).timeIntervalSince1970]
    }
    for _ in 0..<(366 * 12) {
      let f = dayFields(dayIndex)
      var candidates: [Double] = []
      if dayMatches(f) {
        candidates = times(dayIndex)
      } else if let wanted = c.day, matchingPolicy != .strict, c.weekday == nil, c.weekdayOrdinal == nil,
                wanted > 28, wanted <= 31 {
        // a day the month lacks: the day after its last (next time) or its last day
        let last = Calendar.daysIn(year: f.year, month: f.month)
        if wanted > last, c.year.map({ $0 == f.year }) ?? true, c.month.map({ $0 == f.month }) ?? true {
          if matchingPolicy == .previousTimePreservingSmallerComponents, f.day == last {
            candidates = keptTime(dayIndex)
          } else if matchingPolicy != .previousTimePreservingSmallerComponents, f.day == last {
            candidates = matchingPolicy == .nextTime ? [date(local: Double(dayIndex + 1) * 86400).timeIntervalSince1970]
                                                     : keptTime(dayIndex + 1)
          }
        }
      }
      for t in candidates where forward ? t > startTime : t < startTime { return Date(timeIntervalSince1970: t) }
      dayIndex += forward ? 1 : -1
    }
    return nil
  }
  /// Each date after `start` matching `components`, until the block stops.
  public func enumerateDates(startingAfter start: Date, matching components: DateComponents,
                             matchingPolicy: MatchingPolicy, repeatedTimePolicy: RepeatedTimePolicy = .first,
                             direction: SearchDirection = .forward,
                             using block: (_ result: Date?, _ exactMatch: Bool, _ stop: inout Bool) -> Void) {
    var from = start
    var stop = false
    while !stop, let next = nextDate(after: from, matching: components, matchingPolicy: matchingPolicy,
                                     repeatedTimePolicy: repeatedTimePolicy, direction: direction) {
      block(next, true, &stop)
      from = next
    }
  }

  /// Which `smaller` unit `date` falls in, counting from 1, within `larger`.
  public func ordinality(of smaller: Component, in larger: Component, for date: Date) -> Int? {
    let c = dateComponents([.year, .month, .day, .hour, .minute, .second, .weekday, .weekOfYear, .weekOfMonth], from: date)
    let weekdayInWeek = ((c.weekday! - firstWeekday + 7) % 7) + 1
    switch (smaller, larger) {
    case (.day, .year): return ordinalityOfDayInYear(date)
    case (.day, .month): return c.day
    case (.day, .weekOfYear), (.day, .weekOfMonth), (.weekday, .weekOfYear), (.weekday, .weekOfMonth): return weekdayInWeek
    case (.weekday, .month): return (c.day! - 1) / 7 + 1
    case (.month, .year): return c.month
    case (.weekOfYear, .year): return c.weekOfYear
    case (.weekOfMonth, .month): return c.weekOfMonth
    case (.hour, .day): return c.hour! + 1
    case (.minute, .hour): return c.minute! + 1
    case (.second, .minute): return c.second! + 1
    case (.minute, .day): return c.hour! * 60 + c.minute! + 1
    case (.hour, .year): return (ordinalityOfDayInYear(date) - 1) * 24 + c.hour! + 1
    default: return nil
    }
  }
  private func ordinalityOfDayInYear(_ date: Date) -> Int {
    let y = component(.year, from: date)
    guard let jan1 = self.date(from: DateComponents(year: y, month: 1, day: 1)) else { return 1 }
    return (dateComponents([.day], from: startOfDay(for: jan1), to: startOfDay(for: date)).day ?? 0) + 1
  }

  public func date(_ date: Date, matchesComponents components: DateComponents) -> Bool {
    let units: [Component] = [.year, .month, .day, .hour, .minute, .second, .weekday]
    let dc = dateComponents(Set(units), from: date)
    for u in units {
      if let want = components.value(for: u), dc.value(for: u) != want { return false }
    }
    return true
  }
  public func date(bySettingHour hour: Int, minute: Int, second: Int, of date: Date,
                   matchingPolicy: MatchingPolicy = .nextTime, repeatedTimePolicy: RepeatedTimePolicy = .first,
                   direction: SearchDirection = .forward) -> Date? {
    let f = fields(date)
    return self.date(from: DateComponents(year: f.year, month: f.month, day: f.day, hour: hour, minute: minute,
                                          second: second))
  }

  public static func == (a: Calendar, b: Calendar) -> Bool {
    return a.identifier == b.identifier && a.timeZone == b.timeZone && a.firstWeekday == b.firstWeekday &&
      a.minimumDaysInFirstWeek == b.minimumDaysInFirstWeek
  }
  public func hash(into h: inout Hasher) {
    h.combine(identifier)
    h.combine(timeZone)
    h.combine(firstWeekday)
  }
}

extension Calendar: Codable {
  private enum CodingKeys: String, CodingKey { case identifier, timeZone, firstWeekday, minimumDaysInFirstWeek }
  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    self.init(identifier: try c.decode(Identifier.self, forKey: .identifier))
    timeZone = try c.decodeIfPresent(TimeZone.self, forKey: .timeZone) ?? timeZone
    firstWeekday = try c.decodeIfPresent(Int.self, forKey: .firstWeekday) ?? firstWeekday
    minimumDaysInFirstWeek = try c.decodeIfPresent(Int.self, forKey: .minimumDaysInFirstWeek) ?? minimumDaysInFirstWeek
  }
  public func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(identifier, forKey: .identifier)
    try c.encode(timeZone, forKey: .timeZone)
    try c.encode(firstWeekday, forKey: .firstWeekday)
    try c.encode(minimumDaysInFirstWeek, forKey: .minimumDaysInFirstWeek)
  }
}

// MARK: - DateComponents

public struct DateComponents: Hashable, Equatable, Sendable, Codable, CustomStringConvertible {
  public var calendar: Calendar?
  public var timeZone: TimeZone?
  public var era: Int?
  public var year: Int?
  public var month: Int?
  public var day: Int?
  public var hour: Int?
  public var minute: Int?
  public var second: Int?
  public var nanosecond: Int?
  public var weekday: Int?
  public var weekdayOrdinal: Int?
  public var quarter: Int?
  public var weekOfMonth: Int?
  public var weekOfYear: Int?
  public var yearForWeekOfYear: Int?
  public var dayOfYear: Int?
  public var isLeapMonth: Bool?

  public init(calendar: Calendar? = nil, timeZone: TimeZone? = nil, era: Int? = nil, year: Int? = nil,
              month: Int? = nil, day: Int? = nil, hour: Int? = nil, minute: Int? = nil, second: Int? = nil,
              nanosecond: Int? = nil, weekday: Int? = nil, weekdayOrdinal: Int? = nil, quarter: Int? = nil,
              weekOfMonth: Int? = nil, weekOfYear: Int? = nil, yearForWeekOfYear: Int? = nil) {
    self.calendar = calendar
    self.timeZone = timeZone
    self.era = era
    self.year = year
    self.month = month
    self.day = day
    self.hour = hour
    self.minute = minute
    self.second = second
    self.nanosecond = nanosecond
    self.weekday = weekday
    self.weekdayOrdinal = weekdayOrdinal
    self.quarter = quarter
    self.weekOfMonth = weekOfMonth
    self.weekOfYear = weekOfYear
    self.yearForWeekOfYear = yearForWeekOfYear
  }

  public var date: Date? { return (calendar ?? Calendar.current).date(from: self) }
  public var isValidDate: Bool { return isValidDate(in: calendar ?? Calendar.current) }
  public func isValidDate(in calendar: Calendar) -> Bool {
    if let m = month, !(1...12).contains(m) { return false }
    if let d = day {
      let y = year ?? 2001
      let m = month ?? 1
      if !(1...Calendar.daysIn(year: y, month: m)).contains(d) { return false }
    }
    if let h = hour, !(0..<24).contains(h) { return false }
    if let mi = minute, !(0..<60).contains(mi) { return false }
    if let s = second, !(0..<60).contains(s) { return false }
    return true
  }

  public func value(for component: Calendar.Component) -> Int? {
    switch component {
    case .era: return era
    case .year: return year
    case .month: return month
    case .day: return day
    case .hour: return hour
    case .minute: return minute
    case .second: return second
    case .nanosecond: return nanosecond
    case .weekday: return weekday
    case .weekdayOrdinal: return weekdayOrdinal
    case .quarter: return quarter
    case .weekOfMonth: return weekOfMonth
    case .weekOfYear: return weekOfYear
    case .yearForWeekOfYear: return yearForWeekOfYear
    case .dayOfYear: return dayOfYear
    default: return nil
    }
  }
  public mutating func setValue(_ value: Int?, for component: Calendar.Component) {
    switch component {
    case .era: era = value
    case .year: year = value
    case .month: month = value
    case .day: day = value
    case .hour: hour = value
    case .minute: minute = value
    case .second: second = value
    case .nanosecond: nanosecond = value
    case .weekday: weekday = value
    case .weekdayOrdinal: weekdayOrdinal = value
    case .quarter: quarter = value
    case .weekOfMonth: weekOfMonth = value
    case .weekOfYear: weekOfYear = value
    case .yearForWeekOfYear: yearForWeekOfYear = value
    case .dayOfYear: dayOfYear = value
    default: break
    }
  }
  /// As Foundation writes it: each field set and a space ("month: 2 day:
  /// 29 isLeapMonth: false "), isLeapMonth whenever there is a month.
  public var description: String {
    var out = ""
    func add(_ name: String, _ v: Int?) { if let v = v { out += "\(name): \(v) " } }
    if let c = calendar { out += "calendar: \(c) " }
    if let tz = timeZone { out += "timeZone: \(tz) " }
    add("era", era)
    add("year", year)
    add("month", month)
    add("day", day)
    add("hour", hour)
    add("minute", minute)
    add("second", second)
    add("nanosecond", nanosecond)
    add("weekday", weekday)
    add("weekdayOrdinal", weekdayOrdinal)
    add("quarter", quarter)
    add("weekOfMonth", weekOfMonth)
    add("weekOfYear", weekOfYear)
    add("yearForWeekOfYear", yearForWeekOfYear)
    if month != nil { out += "isLeapMonth: \(isLeapMonth ?? false) " }
    return out
  }
}

// MARK: - DateInterval

public struct DateInterval: Hashable, Comparable, Codable, Sendable {
  public var start: Date
  public var duration: TimeInterval
  public var end: Date {
    get { return start.addingTimeInterval(duration) }
    set { duration = newValue.timeIntervalSince(start) }
  }
  public init() {
    start = Date()
    duration = 0
  }
  public init(start: Date, end: Date) {
    precondition(end >= start, "end must not precede start")
    self.start = start
    duration = end.timeIntervalSince(start)
  }
  public init(start: Date, duration: TimeInterval) {
    self.start = start
    self.duration = duration
  }
  public func contains(_ date: Date) -> Bool { return date >= start && date <= end }
  public func intersects(_ other: DateInterval) -> Bool { return start <= other.end && other.start <= end }
  public func intersection(with other: DateInterval) -> DateInterval? {
    guard intersects(other) else { return nil }
    return DateInterval(start: max(start, other.start), end: min(end, other.end))
  }
  public static func < (a: DateInterval, b: DateInterval) -> Bool {
    return a.start < b.start || (a.start == b.start && a.duration < b.duration)
  }
}

/// Month and weekday names and day periods for a few languages (CLDR's
/// format names); English otherwise.
internal struct _CalendarSymbols {
  let months: [String], shortMonths: [String], weekdays: [String], shortWeekdays: [String], am: String, pm: String
  static let english = _CalendarSymbols(
    months: ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November",
             "December"],
    shortMonths: ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"],
    weekdays: ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"],
    shortWeekdays: ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"], am: "AM", pm: "PM")
  static func `for`(_ locale: Locale) -> _CalendarSymbols {
    switch locale.languageCode ?? "en" {
    case "de":
      return _CalendarSymbols(
        months: ["Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August", "September", "Oktober", "November",
                 "Dezember"],
        shortMonths: ["Jan.", "Feb.", "März", "Apr.", "Mai", "Juni", "Juli", "Aug.", "Sept.", "Okt.", "Nov.", "Dez."],
        weekdays: ["Sonntag", "Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag"],
        shortWeekdays: ["So.", "Mo.", "Di.", "Mi.", "Do.", "Fr.", "Sa."], am: "AM", pm: "PM")
    case "fr":
      return _CalendarSymbols(
        months: ["janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre", "octobre",
                 "novembre", "décembre"],
        shortMonths: ["janv.", "févr.", "mars", "avr.", "mai", "juin", "juil.", "août", "sept.", "oct.", "nov.", "déc."],
        weekdays: ["dimanche", "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi"],
        shortWeekdays: ["dim.", "lun.", "mar.", "mer.", "jeu.", "ven.", "sam."], am: "AM", pm: "PM")
    case "es":
      return _CalendarSymbols(
        months: ["enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre",
                 "noviembre", "diciembre"],
        shortMonths: ["ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sept", "oct", "nov", "dic"],
        weekdays: ["domingo", "lunes", "martes", "miércoles", "jueves", "viernes", "sábado"],
        shortWeekdays: ["dom", "lun", "mar", "mié", "jue", "vie", "sáb"], am: "a.\u{00A0}m.", pm: "p.\u{00A0}m.")
    case "it":
      return _CalendarSymbols(
        months: ["gennaio", "febbraio", "marzo", "aprile", "maggio", "giugno", "luglio", "agosto", "settembre", "ottobre",
                 "novembre", "dicembre"],
        shortMonths: ["gen", "feb", "mar", "apr", "mag", "giu", "lug", "ago", "set", "ott", "nov", "dic"],
        weekdays: ["domenica", "lunedì", "martedì", "mercoledì", "giovedì", "venerdì", "sabato"],
        shortWeekdays: ["dom", "lun", "mar", "mer", "gio", "ven", "sab"], am: "AM", pm: "PM")
    case "pt":
      return _CalendarSymbols(
        months: ["janeiro", "fevereiro", "março", "abril", "maio", "junho", "julho", "agosto", "setembro", "outubro",
                 "novembro", "dezembro"],
        shortMonths: ["jan.", "fev.", "mar.", "abr.", "mai.", "jun.", "jul.", "ago.", "set.", "out.", "nov.", "dez."],
        weekdays: ["domingo", "segunda-feira", "terça-feira", "quarta-feira", "quinta-feira", "sexta-feira", "sábado"],
        shortWeekdays: ["dom.", "seg.", "ter.", "qua.", "qui.", "sex.", "sáb."], am: "AM", pm: "PM")
    case "ja":
      return _CalendarSymbols(
        months: (1...12).map { "\($0)月" }, shortMonths: (1...12).map { "\($0)月" },
        weekdays: ["日曜日", "月曜日", "火曜日", "水曜日", "木曜日", "金曜日", "土曜日"],
        shortWeekdays: ["日", "月", "火", "水", "木", "金", "土"], am: "午前", pm: "午後")
    case "zh":
      return _CalendarSymbols(
        months: ["一月", "二月", "三月", "四月", "五月", "六月", "七月", "八月", "九月", "十月", "十一月", "十二月"],
        shortMonths: (1...12).map { "\($0)月" },
        weekdays: ["星期日", "星期一", "星期二", "星期三", "星期四", "星期五", "星期六"],
        shortWeekdays: ["周日", "周一", "周二", "周三", "周四", "周五", "周六"], am: "上午", pm: "下午")
    case "ar":
      let months = ["يناير", "فبراير", "مارس", "أبريل", "مايو", "يونيو", "يوليو", "أغسطس", "سبتمبر", "أكتوبر", "نوفمبر", "ديسمبر"]
      return _CalendarSymbols(
        months: months, shortMonths: months,
        weekdays: ["الأحد", "الاثنين", "الثلاثاء", "الأربعاء", "الخميس", "الجمعة", "السبت"],
        shortWeekdays: ["أحد", "إثنين", "ثلاثاء", "أربعاء", "خميس", "جمعة", "سبت"], am: "ص", pm: "م")
    case "en":
      // British, Australian and similar English write the day periods in lower case.
      if let r = locale.regionCode, ["GB", "AU", "NZ", "IE", "IN", "ZA"].contains(r) {
        return _CalendarSymbols(months: english.months, shortMonths: english.shortMonths, weekdays: english.weekdays,
                                shortWeekdays: english.shortWeekdays, am: "am", pm: "pm")
      }
      return english
    default:
      return english
    }
  }
}
extension Calendar.Identifier: CustomDebugStringConvertible {
  /// The calendar's CLDR (BCP 47) name: "gregorian", "roc", "ethioaa".
  public var debugDescription: String {
    switch self {
    case .ethiopicAmeteAlem: return "ethioaa"
    default: return _cldrName
    }
  }
}

internal struct _DatesByMatching: Sequence, Sendable {
  let calendar: Calendar, components: DateComponents, start: Date, range: Range<Date>?
  let matchingPolicy: Calendar.MatchingPolicy, repeatedTimePolicy: Calendar.RepeatedTimePolicy
  let direction: Calendar.SearchDirection
  struct Iterator: IteratorProtocol {
    let s: _DatesByMatching
    var current: Date
    var done = false
    mutating func next() -> Date? {
      guard !done, let d = s.calendar.nextDate(after: current, matching: s.components, matchingPolicy: s.matchingPolicy,
                                               repeatedTimePolicy: s.repeatedTimePolicy, direction: s.direction),
            d != current else { done = true; return nil }
      if let r = s.range, !r.contains(d) { done = true; return nil }
      current = d
      return d
    }
  }
  func makeIterator() -> Iterator { return Iterator(s: self, current: start) }
}

internal struct _DatesByAdding: Sequence, Sendable {
  let calendar: Calendar, step: DateComponents, start: Date, range: Range<Date>?, wrapping: Bool
  struct Iterator: IteratorProtocol {
    let s: _DatesByAdding
    var n = 0
    var done = false
    mutating func next() -> Date? {
      guard !done else { return nil }
      n += 1
      var c = DateComponents()
      for unit: Calendar.Component in [.era, .year, .quarter, .month, .weekOfYear, .weekOfMonth, .day, .weekday, .hour, .minute,
                                       .second, .nanosecond, .yearForWeekOfYear, .weekdayOrdinal, .dayOfYear] {
        if let v = s.step.value(for: unit), v != Int.max { c.setValue(v * n, for: unit) }
      }
      guard let d = s.calendar.date(byAdding: c, to: s.start, wrappingComponents: s.wrapping) else { done = true; return nil }
      if let r = s.range, !r.contains(d) { done = true; return nil }
      return d
    }
  }
  func makeIterator() -> Iterator { return Iterator(s: self) }
}
