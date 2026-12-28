// DateComponents.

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
