// Date.IntervalFormatStyle: a range of dates, "Feb 17 – 28, 2031",
// "3:46 – 8:59 PM". As in swift-foundation (which asks ICU's interval
// formatter), the style's fields make a skeleton, and the largest field in
// which the two dates differ picks how the range is written: the first date
// alone, both dates joined, both in a skeleton widened by the differing
// fields, or ICU's interval pattern (generated per locale into
// IntervalLocales.swift by tools/gen-interval-locales.py).

extension Date {
  public struct IntervalFormatStyle: Foundation.FormatStyle, Codable, Hashable, Sendable {
    public typealias DateStyle = Date.FormatStyle.DateStyle
    public typealias TimeStyle = Date.FormatStyle.TimeStyle
    public typealias Symbol = Date.FormatStyle.Symbol

    public var locale: Locale
    public var timeZone: TimeZone
    public var calendar: Calendar
    /// the fields shown, keyed as Date.FormatStyle keys them
    internal var _fields: [String: Int] = [:]

    public init(date: DateStyle? = nil, time: TimeStyle? = nil, locale: Locale = .autoupdatingCurrent,
                calendar: Calendar = .autoupdatingCurrent, timeZone: TimeZone = .autoupdatingCurrent) {
      self.locale = locale
      self.calendar = calendar
      self.timeZone = timeZone
      if let d = date, d.rawValue > 0 {
        _fields["y"] = 0
        _fields["M"] = d.rawValue == 1 ? 0 : d.rawValue == 2 ? 2 : 3
        _fields["d"] = 0
        if d.rawValue == 4 { _fields["E"] = 1 }
      }
      if let t = time, t.rawValue > 0 {
        _fields["h"] = 0
        _fields["m"] = 1
        if t.rawValue >= 2 { _fields["s"] = 1 }
        if t.rawValue == 3 { _fields["z"] = 0 }
      }
    }

    private func adding(_ key: String, _ w: Int) -> Self { var s = self; s._fields[key] = w; return s }
    public func year() -> Self { return adding("y", 0) }
    public func month(_ format: Symbol.Month = .abbreviated) -> Self { return adding("M", format.w) }
    public func day() -> Self { return adding("d", 0) }
    public func weekday(_ format: Symbol.Weekday = .abbreviated) -> Self { return adding("E", format.w) }
    public func hour(_ format: Symbol.Hour = .defaultDigits(amPM: .abbreviated)) -> Self { return adding("h", format.w) }
    public func minute() -> Self { return adding("m", 1) }
    public func second() -> Self { return adding("s", 1) }
    public func timeZone(_ format: Symbol.TimeZone = .genericName(.short)) -> Self { return adding("z", format.w) }
    public func locale(_ locale: Locale) -> Self { var s = self; s.locale = locale; return s }

    /// The skeleton of the fields, in the order the table keys use: year,
    /// month, weekday, day, then hour-minute(-second); none is the default
    /// numeric date and short time.
    internal var _skeleton: String {
      let f = _fields.isEmpty ? ["y": 0, "M": 0, "d": 0, "h": 0, "m": 1] : _fields
      var s = ""
      if f["y"] != nil { s += "y" }
      if let m = f["M"] { s += String(repeating: "M", count: m == 0 ? 1 : m == 1 ? 2 : m == 2 ? 3 : 4) }
      if let e = f["E"] { s += e == 1 ? "EEEE" : "E" }
      if f["d"] != nil { s += "d" }
      if f["h"] != nil { s += f["m"] != nil ? "jmm" : "j" }
      if f["s"] != nil { s += "ss" }
      return s
    }

    public func format(_ range: Range<Date>) -> String {
      let a = range.lowerBound, b = range.upperBound
      let skeleton = _skeleton
      let f = DateFormatter()
      f.locale = locale
      f.timeZone = timeZone
      var cal = calendar
      cal.timeZone = timeZone
      f.calendar = cal
      func render(_ pattern: String, _ d: Date) -> String { f.dateFormat = pattern; return f.string(from: d) }
      let pattern = DateFormatter.dateFormat(fromTemplate: skeleton, options: 0, locale: locale) ?? ""
      let zone = _fields["z"] != nil ? " " + _SymbolPattern.timeZone(Swift.max(0, _fields["z"]!)) : ""
      let single = pattern + zone
      // the largest field the dates differ in
      let ca = cal.dateComponents([.era, .year, .month, .day, .hour, .minute, .second], from: a)
      let cb = cal.dateComponents([.era, .year, .month, .day, .hour, .minute, .second], from: b)
      let diff: Int?
      if ca.era != cb.era || ca.year != cb.year { diff = 0 }
      else if ca.month != cb.month { diff = 1 }
      else if ca.day != cb.day { diff = 2 }
      else if (ca.hour ?? 0) / 12 != (cb.hour ?? 0) / 12 { diff = 3 }
      else if ca.hour != cb.hour { diff = 4 }
      else if ca.minute != cb.minute { diff = 5 }
      else if ca.second != cb.second { diff = 6 }
      else { diff = nil }
      guard let d = diff else { return render(single, a) }
      // a difference only in fields not shown: the first date alone
      if d > _smallestShown { return render(single, a) }
      guard zone.isEmpty, let entry = _IntervalText.for(locale).entry(skeleton: skeleton, diff: d) else {
        return render(single, a) + _IntervalText.fallbackSeparator(locale) + render(single, b)
      }
      return Date.IntervalFormatStyle._render(entry, single, a, b, render)
    }

    /// The smallest field shown (0 year ... 6 second), as differences count.
    internal var _smallestShown: Int {
      let f = _fields.isEmpty ? ["y": 0, "M": 0, "d": 0, "h": 0, "m": 1] : _fields
      if f["s"] != nil { return 6 }
      if f["m"] != nil { return 5 }
      if f["h"] != nil { return 4 }
      if f["d"] != nil || f["E"] != nil { return 2 }
      if f["M"] != nil { return 1 }
      return 0
    }

    /// A range written by a table entry: "" the first date alone, "F" both
    /// joined, "P" both in a widened pattern, "I" ICU's interval pattern.
    internal static func _render(_ entry: Substring, _ single: String, _ a: Date, _ b: Date,
                                 _ render: (String, Date) -> String) -> String {
      switch entry.first {
      case nil: return render(single, a)
      case "F": return render(single, a) + entry.dropFirst() + render(single, b)
      case "P":
        let parts = entry.dropFirst().split(separator: "\u{1E}", omittingEmptySubsequences: false)
        return render(String(parts[0]), a) + (parts.count > 1 ? parts[1] : "") + render(String(parts[0]), b)
      default:
        let parts = entry.dropFirst().split(separator: "\u{1E}", omittingEmptySubsequences: false)
        return render(String(parts[0]), a) + render(parts.count > 1 ? String(parts[1]) : "", b)
      }
    }
  }
}

extension Foundation.FormatStyle where Self == Date.IntervalFormatStyle {
  public static var interval: Self { return Date.IntervalFormatStyle() }
}

extension Range where Bound == Date {
  public func formatted() -> String { return Date.IntervalFormatStyle().format(self) }
  public func formatted(date: Date.IntervalFormatStyle.DateStyle, time: Date.IntervalFormatStyle.TimeStyle) -> String {
    return Date.IntervalFormatStyle(date: date, time: time).format(self)
  }
  public func formatted<S: Foundation.FormatStyle>(_ style: S) -> S.FormatOutput where S.FormatInput == Range<Date> {
    return style.format(self)
  }
}

/// One locale's interval entries, split from its generated string.
internal final class _IntervalText: @unchecked Sendable {
  let entries: [Substring]
  init(_ s: String) { entries = s.split(separator: "\u{1F}", omittingEmptySubsequences: false) }

  private static var cache: [String: _IntervalText] = [:]
  private static let lock = NSLock()
  /// the table's skeletons in the style's field order ("jmmMMMd" is "MMMdjmm")
  private static let keys: [String: Int] = {
    var out: [String: Int] = [:]
    for (i, sk) in _intervalSkeletons.enumerated() {
      func count(_ c: Character) -> Int { return sk.filter { $0 == c }.count }
      var s = ""
      if count("y") > 0 { s += "y" }
      s += String(repeating: "M", count: count("M"))
      s += String(repeating: "E", count: count("E"))
      if count("d") > 0 { s += "d" }
      if count("j") > 0 { s += count("m") > 0 ? "jmm" : "j" }
      if count("s") > 0 { s += "ss" }
      out[s] = i
    }
    return out
  }()

  static func `for`(_ locale: Locale) -> _IntervalText {
    let lang = locale.languageCode ?? "en", id = lang + "_" + (locale.regionCode ?? "")
    let row = _intervalLocales.first(where: { $0.id == id }) ?? _intervalLocales.first(where: { $0.id.hasPrefix(lang + "_") })
      ?? _intervalLocales[0]
    lock.lock()
    defer { lock.unlock() }
    if let t = cache[row.id] { return t }
    let t = _IntervalText(row.entries)
    cache[row.id] = t
    return t
  }

  /// The locale's row of a table (its identifier's, its language's, else
  /// the first).
  static func row(_ table: [(id: String, entries: String)], _ locale: Locale) -> (id: String, entries: String) {
    let lang = locale.languageCode ?? "en", id = lang + "_" + (locale.regionCode ?? "")
    return table.first(where: { $0.id == id }) ?? table.first(where: { $0.id.hasPrefix(lang + "_") }) ?? table[0]
  }
  /// What joins two whole dates in the locale (" – " with thin spaces in
  /// English, "～" in Japanese): its tables' first such join.
  static func fallbackSeparator(_ locale: Locale) -> String {
    let t = _IntervalText.for(locale)
    if let f = t.entries.first(where: { $0.first == "F" }) { return String(f.dropFirst()) }
    return " \u{2013} "
  }
  /// DateIntervalFormatter's style pair (date 0-4, time 0-4): the single
  /// date's pattern and the entry for a difference.
  static func style(_ locale: Locale, date: Int, time: Int) -> (single: String, entries: [Substring])? {
    guard date + time > 0, date <= 4, time <= 4 else { return nil }
    let all = row(_intervalStyleLocales, locale).entries.split(separator: "\u{1F}", omittingEmptySubsequences: false)
    let at = (date * 5 + time - 1) * 8
    guard at + 8 <= all.count, !all[at].isEmpty else { return nil }
    return (String(all[at]), Array(all[(at + 1)..<(at + 8)]))
  }

  /// The entry for a skeleton and largest difference (0 year ... 6 second).
  func entry(skeleton: String, diff: Int) -> Substring? {
    guard let i = Self.keys[skeleton] else { return nil }
    let at = i * 7 + diff
    return at < entries.count ? entries[at] : nil
  }
}
