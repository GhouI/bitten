// Date.FormatStyle: dates and times in a time zone.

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

    public var capitalizationContext: FormatStyleCapitalizationContext

    public init(date: DateStyle? = nil, time: TimeStyle? = nil, locale: Locale = .autoupdatingCurrent,
                calendar: Calendar = .autoupdatingCurrent, timeZone: Foundation.TimeZone = .autoupdatingCurrent,
                capitalizationContext: FormatStyleCapitalizationContext = .unknown) {
      self.capitalizationContext = capitalizationContext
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
extension ParseableFormatStyle where Self == Date.FormatStyle {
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
