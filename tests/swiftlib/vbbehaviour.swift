// Date.VerbatimFormatStyle with Date.FormatString symbols (in the root locale
// without one), and Date.ParseStrategy (fixed formats, strict and lenient);
// expected from the native toolchain.
import Foundation

func vbbehaviourCases() -> [String] {
  var out: [String] = []
  let utc = TimeZone(identifier: "GMT")!, ny = TimeZone(identifier: "America/New_York")!
  let cal = Calendar(identifier: .gregorian)
  let dates = [Date(timeIntervalSince1970: 1_700_000_000.25), Date(timeIntervalSince1970: 1_709_611_629.5), Date(timeIntervalSince1970: 0)]
  let formats: [(String, Date.FormatString)] = [
    ("ymd", "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits)"),
    ("time24", "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits):\(second: .twoDigits)"),
    ("time12", "\(hour: .defaultDigits(clock: .twelveHour, hourCycle: .oneBased)):\(minute: .twoDigits) \(dayPeriod: .standard(.abbreviated))"),
    ("hourK", "\(hour: .defaultDigits(clock: .twelveHour, hourCycle: .zeroBased))|\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .oneBased))"),
    ("names", "\(weekday: .wide), \(month: .wide) \(day: .defaultDigits), \(year: .twoDigits)"),
    ("short", "\(weekday: .abbreviated) \(weekday: .narrow) \(weekday: .short) \(month: .abbreviated) \(month: .narrow)"),
    ("era", "\(era: .abbreviated) \(era: .wide) \(era: .narrow)"),
    ("quarter", "\(quarter: .oneDigit) \(quarter: .twoDigits) \(quarter: .abbreviated) \(quarter: .wide)"),
    ("week", "\(week: .defaultDigits) \(week: .twoDigits) \(week: .weekOfMonth) \(yearForWeekOfYear: .defaultDigits)"),
    ("doy", "\(dayOfYear: .defaultDigits) \(dayOfYear: .threeDigits) \(day: .ordinalOfDayInMonth)"),
    ("frac", "\(second: .twoDigits).\(secondFraction: .fractional(3)) \(secondFraction: .fractional(1))"),
    ("standalone", "\(standaloneMonth: .wide) \(standaloneWeekday: .abbreviated) \(standaloneQuarter: .abbreviated)"),
    ("padded", "\(year: .padded(6)) \(year: .twoDigits)"),
    ("quote", "'\(year: .defaultDigits)' o'clock"),
    ("zone", "\(timeZone: .iso8601(.short)) \(timeZone: .iso8601(.long)) \(timeZone: .localizedGMT(.long)) \(timeZone: .identifier(.long))"),
  ]
  for (n, f) in formats {
    for tz in [utc, ny] {
      let st = Date.VerbatimFormatStyle(format: f, timeZone: tz, calendar: cal)
      out.append("\(n) \(tz.identifier): " + dates.map { st.format($0) }.joined(separator: " | "))
    }
    let de = Date.VerbatimFormatStyle(format: f, locale: Locale(identifier: "de_DE"), timeZone: utc, calendar: cal)
    out.append("\(n) de: \(de.format(dates[0]))")
  }
  // parsing
  let fixed: Date.FormatString = "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)"
  for s in ["2024-03-05 04:07", "1999-12-31 23:59", "2024-3-5 4:07", "bad", "2024-02-30 10:00"] {
    let strict = try? Date(s, strategy: Date.ParseStrategy(format: fixed, timeZone: utc, isLenient: false))
    let lenient = try? Date(s, strategy: Date.ParseStrategy(format: fixed, timeZone: utc))
    out.append("parse \(s): \(strict.map { "\($0.timeIntervalSince1970)" } ?? "nil") \(lenient.map { "\($0.timeIntervalSince1970)" } ?? "nil")")
  }
  let named: Date.FormatString = "\(day: .defaultDigits) \(month: .abbreviated) \(year: .twoDigits)"
  for s in ["5 Mar 24", "31 Dec 99", "1 Jan 70", "5 mar 24"] {
    out.append("parse named \(s): \((try? Date(s, strategy: .fixed(format: named, timeZone: utc)))?.timeIntervalSince1970 ?? -1)")
  }
  let vs = Date.VerbatimFormatStyle(format: fixed, timeZone: ny, calendar: cal)
  out.append("roundtrip: \((try? vs.parseStrategy.parse(vs.format(dates[1])))?.timeIntervalSince1970 ?? -1)")
  return out
}

let expected_vbbehaviour: [String] = [
  "ymd GMT: 2023-11-14 | 2024-03-05 | 1970-01-01",
  "ymd America/New_York: 2023-11-14 | 2024-03-04 | 1969-12-31",
  "ymd de: 2023-11-14",
  "time24 GMT: 22:13:20 | 04:07:09 | 00:00:00",
  "time24 America/New_York: 17:13:20 | 23:07:09 | 19:00:00",
  "time24 de: 22:13:20",
  "time12 GMT: 10:13 PM | 4:07 AM | 12:00 AM",
  "time12 America/New_York: 5:13 PM | 11:07 PM | 7:00 PM",
  "time12 de: 10:13 PM",
  "hourK GMT: 10|22 | 4|04 | 0|24",
  "hourK America/New_York: 5|17 | 11|23 | 7|19",
  "hourK de: 10|22",
  "names GMT: Tue, M11 14, 23 | Tue, M03 5, 24 | Thu, M01 1, 70",
  "names America/New_York: Tue, M11 14, 23 | Mon, M03 4, 24 | Wed, M12 31, 69",
  "names de: Dienstag, November 14, 23",
  "short GMT: Tue T Tue M11 11 | Tue T Tue M03 3 | Thu T Thu M01 1",
  "short America/New_York: Tue T Tue M11 11 | Mon M Mon M03 3 | Wed W Wed M12 12",
  "short de: Di. D Di. Nov. N",
  "era GMT: CE CE CE | CE CE CE | CE CE CE",
  "era America/New_York: CE CE CE | CE CE CE | CE CE CE",
  "era de: n. Chr. n. Chr. n. Chr.",
  "quarter GMT: 4 04 Q4 Q4 | 1 01 Q1 Q1 | 1 01 Q1 Q1",
  "quarter America/New_York: 4 04 Q4 Q4 | 1 01 Q1 Q1 | 4 04 Q4 Q4",
  "quarter de: 4 04 Q4 4. Quartal",
  "week GMT: 46 46 3 2023 | 10 10 2 2024 | 1 01 1 1970",
  "week America/New_York: 46 46 3 2023 | 10 10 2 2024 | 1 01 5 1970",
  "week de: 46 46 3 2023",
  "doy GMT: 318 318 2 | 65 065 1 | 1 001 1",
  "doy America/New_York: 318 318 2 | 64 064 1 | 365 365 5",
  "doy de: 318 318 2",
  "frac GMT: 20.250 2 | 09.500 5 | 00.000 0",
  "frac America/New_York: 20.250 2 | 09.500 5 | 00.000 0",
  "frac de: 20.250 2",
  "standalone GMT: M11 Tue Q4 | M03 Tue Q1 | M01 Thu Q1",
  "standalone America/New_York: M11 Tue Q4 | M03 Mon Q1 | M12 Wed Q4",
  "standalone de: November Di Q4",
  "padded GMT: 002023 23 | 002024 24 | 001970 70",
  "padded America/New_York: 002023 23 | 002024 24 | 001969 69",
  "padded de: 002023 23",
  "quote GMT: \'2023\' o\'clock | \'2024\' o\'clock | \'1970\' o\'clock",
  "quote America/New_York: \'2023\' o\'clock | \'2024\' o\'clock | \'1969\' o\'clock",
  "quote de: \'2023\' o\'clock",
  "zone GMT: +0000 Z GMT GMT | +0000 Z GMT GMT | +0000 Z GMT GMT",
  "zone America/New_York: -0500 -05:00 GMT-05:00 America/New_York | -0500 -05:00 GMT-05:00 America/New_York | -0500 -05:00 GMT-05:00 America/New_York",
  "zone de: +0000 Z GMT GMT",
  "parse 2024-03-05 04:07: 1709611620.0 1709611620.0",
  "parse 1999-12-31 23:59: 946684740.0 946684740.0",
  "parse 2024-3-5 4:07: 1709611620.0 1709611620.0",
  "parse bad: nil nil",
  "parse 2024-02-30 10:00: nil 1709287200.0",
  "parse named 5 Mar 24: -1.0",
  "parse named 31 Dec 99: -1.0",
  "parse named 1 Jan 70: -1.0",
  "parse named 5 mar 24: -1.0",
  "roundtrip: 1709611620.0",
]


@_silgen_name("swl_vbbehaviour_all") public func vbbehaviourAll() -> Int {
  let got = vbbehaviourCases()
  if got.count != expected_vbbehaviour.count {
    print("vbbehaviour: \(got.count) cases, \(expected_vbbehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_vbbehaviour).enumerated() where g != e {
    print("vbbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
