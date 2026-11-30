// Date.HTTPFormatStyle: dates as HTTP writes them (RFC 9110 section 5.6.7).
// Formatting gives the preferred IMF-fixdate, "Sun, 06 Nov 1994 08:49:37 GMT";
// parsing also takes the two obsolete forms a recipient must accept, RFC
// 850's "Sunday, 06-Nov-94 08:49:37 GMT" and asctime's
// "Sun Nov  6 08:49:37 1994". Names are matched as written (the RFC's are
// case-sensitive) and the time is always GMT; fractions of a second are
// dropped.

extension Date {
  public struct HTTPFormatStyle: Sendable, Hashable, Codable {
    public init() {}
  }
}

extension Date.HTTPFormatStyle: FormatStyle {
  public func format(_ value: Date) -> String {
    let p = _DateParts(value, TimeZone(secondsFromGMT: 0)!)
    func two(_ n: Int) -> String { return n < 10 ? "0\(n)" : "\(n)" }
    let year = String(repeating: "0", count: Swift.max(0, 4 - "\(p.year)".count)) + "\(p.year)"
    return "\(_httpDays[p.weekday]), \(two(p.day)) \(_httpMonths[p.month - 1]) \(year) "
      + "\(two(p.hour)):\(two(p.minute)):\(two(p.second)) GMT"
  }
}

extension Date.HTTPFormatStyle: ParseStrategy {
  public func parse(_ value: String) throws -> Date {
    guard let d = Date.HTTPFormatStyle._parse(Array(value.utf8)) else {
      throw CocoaError(.formatting, userInfo: ["NSDebugDescription": "Cannot parse \(value) as an HTTP date."])
    }
    return d
  }

  /// IMF-fixdate, then RFC 850, then asctime; the whole text must match.
  static func _parse(_ s: [UInt8]) -> Date? {
    var i = 0
    func literal(_ text: String) -> Bool {
      let b = Array(text.utf8)
      guard i + b.count <= s.count, Array(s[i..<i + b.count]) == b else { return false }
      i += b.count
      return true
    }
    func digits(_ count: Int) -> Int? {
      guard i + count <= s.count else { return nil }
      var v = 0
      for k in 0..<count {
        let c = s[i + k]
        guard c >= 48 && c <= 57 else { return nil }
        v = v * 10 + Int(c - 48)
      }
      i += count
      return v
    }
    func name(_ names: [String]) -> Int? {
      for (n, text) in names.enumerated() where literal(text) { return n }
      return nil
    }
    func build(_ year: Int, _ month: Int, _ day: Int, _ h: Int, _ m: Int, _ sec: Int, weekday: Int?) -> Date? {
      guard (1...12).contains(month + 1), day >= 1, day <= Calendar.daysIn(year: year, month: month + 1), h < 24, m < 60,
            sec <= 60 else { return nil }
      let days = Calendar.days(year: year, month: month + 1, day: day)
      let t = Double(days) * 86400 + Double(h * 3600 + m * 60 + Swift.min(sec, 59)) - Date.timeIntervalBetween1970AndReferenceDate
      let date = Date(timeIntervalSinceReferenceDate: t)
      // the day name, when given, must be that date's
      if let weekday, _DateParts(date, TimeZone(secondsFromGMT: 0)!).weekday != weekday { return nil }
      return date
    }
    func time() -> (Int, Int, Int)? {
      guard let h = digits(2), literal(":"), let m = digits(2), literal(":"), let sec = digits(2) else { return nil }
      return (h, m, sec)
    }

    // IMF-fixdate: "Sun, 06 Nov 1994 08:49:37 GMT"
    i = 0
    if let wd = name(_httpDays), literal(", "), let day = digits(2), literal(" "), let mon = name(_httpMonths), literal(" "),
       let year = digits(4), literal(" "), let (h, m, sec) = time(), literal(" GMT"), i == s.count {
      return build(year, mon, day, h, m, sec, weekday: wd)
    }
    // RFC 850: "Sunday, 06-Nov-94 08:49:37 GMT" (a two-digit year more
    // than 50 years ahead is taken as the past century's)
    i = 0
    if let wd = name(_httpLongDays), literal(", "), let day = digits(2), literal("-"), let mon = name(_httpMonths),
       literal("-"), let yy = digits(2), literal(" "), let (h, m, sec) = time(), literal(" GMT"), i == s.count {
      let now = _DateParts(Date(), TimeZone(secondsFromGMT: 0)!).year
      var year = now - now % 100 + yy
      if year > now + 50 { year -= 100 }
      return build(year, mon, day, h, m, sec, weekday: wd)
    }
    // asctime: "Sun Nov  6 08:49:37 1994" (the day padded with a space)
    i = 0
    if let wd = name(_httpDays), literal(" "), let mon = name(_httpMonths), literal(" ") {
      var day: Int? = nil
      if literal(" ") { day = digits(1) } else { day = digits(2) }
      if let day, literal(" "), let (h, m, sec) = time(), literal(" "), let year = digits(4), i == s.count {
        return build(year, mon, day, h, m, sec, weekday: wd)
      }
    }
    return nil
  }
}

extension Date.HTTPFormatStyle: ParseableFormatStyle {
  public var parseStrategy: Date.HTTPFormatStyle { return self }
}

extension FormatStyle where Self == Date.HTTPFormatStyle {
  public static var http: Date.HTTPFormatStyle { return Date.HTTPFormatStyle() }
}

extension ParseStrategy where Self == Date.HTTPFormatStyle {
  public static var http: Date.HTTPFormatStyle { return Date.HTTPFormatStyle() }
}

private let _httpDays = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
private let _httpLongDays = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
private let _httpMonths = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
