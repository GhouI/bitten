// Date.ISO8601FormatStyle.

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
  @_disfavoredOverload
  public static var iso8601: Date.ISO8601FormatStyle { return Date.ISO8601FormatStyle() }
}
extension ParseableFormatStyle where Self == Date.ISO8601FormatStyle {
  public static var iso8601: Date.ISO8601FormatStyle { return Date.ISO8601FormatStyle() }
}
extension Date {
  public func ISO8601Format(_ style: ISO8601FormatStyle = .init()) -> String { return style.format(self) }
}
extension Date.ISO8601FormatStyle: ParseableFormatStyle {
  public var parseStrategy: Date.ISO8601FormatStyle { return self }
}
