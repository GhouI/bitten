// DateIntervalFormatter: a range of dates in a date and time style, or in a
// template ("yMMMd"). A template is formatted as Date.IntervalFormatStyle
// formats its fields. Styles follow tables read from the toolchain's
// DateIntervalFormatter (IntervalLocales.swift): per locale and style pair,
// the pattern one date is written in and how each kind of range is
// written ("Nov 14, 2023, 10:13 – 10:23 PM"; "Nov 14 – 15, 2023"; a time
// range across days with its dates).

@objc(NSDateIntervalFormatter) @objcMembers
open class DateIntervalFormatter: Formatter {
  @objc(NSDateIntervalFormatterStyle) public enum Style: UInt, @unchecked Sendable {
    case none = 0, short = 1, medium = 2, long = 3, full = 4
  }

  open var locale: Locale! = Locale.current
  open var calendar: Calendar! = Calendar.current
  open var timeZone: TimeZone! = TimeZone.current
  /// Setting a style formats by the styles; setting a template, by it (the
  /// template is kept and still read back after a style is set).
  open var dateStyle: Style = .none { didSet { _usesTemplate = false } }
  open var timeStyle: Style = .none { didSet { _usesTemplate = false } }
  private var _template: String? = nil
  private var _usesTemplate = false
  /// The template set, or the skeleton of the styles' fields.
  open var dateTemplate: String! {
    get { return _template ?? _styleSkeleton }
    set { _template = newValue; _usesTemplate = newValue != nil }
  }

  public override init() { super.init() }
  public required init?(coder: NSCoder) { super.init() }

  @objc(stringFromDate:toDate:) open func string(from fromDate: Date, to toDate: Date) -> String {
    let (a, b) = fromDate <= toDate ? (fromDate, toDate) : (fromDate, toDate)
    if _usesTemplate, let t = _template { return _templateStyle(t).format(a..<Swift.max(a, b)) }
    if dateStyle == .none && timeStyle == .none { return "" }
    return _styled(a, b)
  }
  @objc(stringFromDateInterval:) open func string(from dateInterval: DateInterval) -> String? {
    return string(from: dateInterval.start, to: dateInterval.end)
  }
  open override func string(for obj: Any?) -> String? {
    guard let i = obj as? DateInterval else { return nil }
    return string(from: i)
  }

  // ---- styles

  private var _cal: Calendar {
    var c = calendar ?? Calendar(identifier: .gregorian)
    c.timeZone = timeZone ?? TimeZone.current
    return c
  }
  private var _dateSkeleton: String { return ["", "yMd", "yMMMd", "yMMMMd", "yMMMMEEEEd"][Int(dateStyle.rawValue)] }
  private var _timeSkeleton: String { return ["", "jmm", "jmmss", "jmmss", "jmmss"][Int(timeStyle.rawValue)] }
  private var _styleSkeleton: String { return _dateSkeleton + _timeSkeleton }

  private func _formatter(_ pattern: String) -> DateFormatter {
    let f = DateFormatter()
    f.locale = locale
    f.timeZone = timeZone
    f.calendar = _cal
    f.dateFormat = pattern
    return f
  }
  private var _stylePattern: String {
    let f = DateFormatter()
    f.locale = locale
    f.dateStyle = DateFormatter.Style(rawValue: dateStyle.rawValue) ?? .none
    f.timeStyle = DateFormatter.Style(rawValue: timeStyle.rawValue) ?? .none
    return f.dateFormat
  }

  /// 0 era/year, 1 month, 2 day, 3 AM/PM, 4 hour, 5 minute, 6 second; nil
  /// when they agree to the second.
  private func _difference(_ a: Date, _ b: Date) -> Int? {
    let units: Set<Calendar.Component> = [.era, .year, .month, .day, .hour, .minute, .second]
    let ca = _cal.dateComponents(units, from: a), cb = _cal.dateComponents(units, from: b)
    if ca.era != cb.era || ca.year != cb.year { return 0 }
    if ca.month != cb.month { return 1 }
    if ca.day != cb.day { return 2 }
    if (ca.hour ?? 0) / 12 != (cb.hour ?? 0) / 12 { return 3 }
    if ca.hour != cb.hour { return 4 }
    if ca.minute != cb.minute { return 5 }
    if ca.second != cb.second { return 6 }
    return nil
  }

  private func _styled(_ a: Date, _ b: Date) -> String {
    let loc = locale ?? Locale.current
    func render(_ p: String, _ d: Date) -> String { return _formatter(p).string(from: d) }
    guard let style = _IntervalText.style(loc, date: Int(dateStyle.rawValue), time: Int(timeStyle.rawValue)) else {
      // no table: the style's pattern, once or twice
      let p = _stylePattern
      guard _difference(a, b) != nil else { return render(p, a) }
      return render(p, a) + _IntervalText.fallbackSeparator(loc) + render(p, b)
    }
    guard let diff = _difference(a, b) else { return render(style.single, a) }
    return Date.IntervalFormatStyle._render(style.entries[diff], style.single, a, b, render)
  }

  private func _intervalStyle(_ skeleton: String) -> Date.IntervalFormatStyle {
    var s = Date.IntervalFormatStyle(locale: locale ?? Locale.current, calendar: _cal, timeZone: timeZone ?? TimeZone.current)
    s._fields = Date.IntervalFormatStyle._fields(skeleton: skeleton)
    return s
  }
  private func _templateStyle(_ template: String) -> Date.IntervalFormatStyle {
    return _intervalStyle(template)
  }
}

extension Date.IntervalFormatStyle {
  /// A skeleton's fields as the style keys them (y, M width, E width, d,
  /// h for any hour, m, s, z).
  internal static func _fields(skeleton: String) -> [String: Int] {
    var fields: [String: Int] = [:]
    var counts: [Character: Int] = [:]
    for c in skeleton where c.isLetter { counts[c, default: 0] += 1 }
    if counts["y"] != nil || counts["Y"] != nil { fields["y"] = 0 }
    if let m = counts["M"] ?? counts["L"] { fields["M"] = m == 1 ? 0 : m == 2 ? 1 : m == 3 ? 2 : 3 }
    if let e = counts["E"] ?? counts["c"] { fields["E"] = e >= 4 ? 1 : 0 }
    if counts["d"] != nil { fields["d"] = 0 }
    if counts["j"] != nil || counts["h"] != nil || counts["H"] != nil || counts["k"] != nil || counts["K"] != nil { fields["h"] = 0 }
    if counts["m"] != nil { fields["m"] = 1 }
    if counts["s"] != nil { fields["s"] = 1 }
    if counts["z"] != nil || counts["v"] != nil { fields["z"] = 0 }
    return fields
  }
}
