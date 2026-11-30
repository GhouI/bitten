// Date.FormatStyle's quarter, week and second-fraction fields, alone and with\nothers (en_US; weeks by the style's calendar).
import Foundation

func dffieldsCases() -> [String] {
  var out: [String] = []
  let tz = TimeZone(identifier: "GMT")!
  let dates = [Date(timeIntervalSince1970: 1_700_000_000.123456), Date(timeIntervalSince1970: 1_704_067_200.5),
               Date(timeIntervalSince1970: 1_719_792_000.987), Date(timeIntervalSince1970: 1_735_603_200)]
  var cal = Calendar(identifier: .gregorian)
  cal.locale = Locale(identifier: "en_US")
  cal.timeZone = tz
  let base = Date.FormatStyle(locale: Locale(identifier: "en_US"), calendar: cal, timeZone: tz)
  var monday = cal
  monday.firstWeekday = 2
  let mondayBase = Date.FormatStyle(locale: Locale(identifier: "en_US"), calendar: monday, timeZone: tz)
  let styles: [(String, Date.FormatStyle)] = [
    ("Q", base.quarter()), ("Q1", base.quarter(.oneDigit)), ("Q2", base.quarter(.twoDigits)), ("Qw", base.quarter(.wide)),
    ("Qn", base.quarter(.narrow)), ("yQ", base.year().quarter()), ("yQw", base.year().quarter(.wide)),
    ("w", base.week()), ("w2", base.week(.twoDigits)), ("W", base.week(.weekOfMonth)), ("yw", base.year().week()),
    ("Mw", base.month().week()), ("yMW", base.year().month(.wide).week(.weekOfMonth)),
    ("S3", base.hour().minute().second().secondFraction(.fractional(3))),
    ("S2", base.second().secondFraction(.fractional(2))), ("S1", base.minute().second().secondFraction(.fractional(1))),
    ("A", base.secondFraction(.milliseconds(1))), ("S6", base.hour().minute().second().secondFraction(.fractional(6))),
    ("yQMd", base.year().quarter().month().day()), ("Gy", base.era().year()), ("yD", base.year().dayOfYear()),
    ("EQ", base.weekday().quarter()), ("hmQ", base.hour().minute().quarter()),
    ("w monday", mondayBase.week()), ("W monday", mondayBase.week(.weekOfMonth)),
  ]
  for (n, s) in styles {
    out.append("\(n): " + dates.map { s.format($0) }.joined(separator: " | "))
  }
  return out
}

let expected_dffields: [String] = [
  "Q: Q4 | Q1 | Q3 | Q4",
  "Q1: 4 | 1 | 3 | 4",
  "Q2: 04 | 01 | 03 | 04",
  "Qw: 4th quarter | 1st quarter | 3rd quarter | 4th quarter",
  "Qn: 4 | 1 | 3 | 4",
  "yQ: Q4 2023 | Q1 2024 | Q3 2024 | Q4 2024",
  "yQw: 4th quarter 2023 | 1st quarter 2024 | 3rd quarter 2024 | 4th quarter 2024",
  "w: 46 | 1 | 27 | 1",
  "w2: 46 | 01 | 27 | 01",
  "W: 3 | 1 | 1 | 5",
  "yw: 2023 (week: 46) | 2024 (week: 1) | 2024 (week: 27) | 2024 (week: 1)",
  "Mw: Nov (week: 46) | Jan (week: 1) | Jul (week: 27) | Dec (week: 1)",
  "yMW: November 2023 ├week of month: 3┤ | January 2024 ├week of month: 1┤ | July 2024 ├week of month: 1┤ | December 2024 ├week of month: 5┤",
  "S3: 10:13:20.123 PM | 12:00:00.500 AM | 12:00:00.987 AM | 12:00:00.000 AM",
  "S2: 20.12 | 0.50 | 0.98 | 0.00",
  "S1: 13:20.1 | 00:00.5 | 00:00.9 | 00:00.0",
  "A: 80000123 | 500 | 987 | 0",
  "S6: 10:13:20.123000 PM | 12:00:00.500000 AM | 12:00:00.987000 AM | 12:00:00.000000 AM",
  "yQMd: Nov 14, 2023 (quarter: Q4) | Jan 1, 2024 (quarter: Q1) | Jul 1, 2024 (quarter: Q3) | Dec 31, 2024 (quarter: Q4)",
  "Gy: 2023 AD | 2024 AD | 2024 AD | 2024 AD",
  "yD: 2023 ├day of year: 318┤ | 2024 ├day of year: 1┤ | 2024 ├day of year: 183┤ | 2024 ├day of year: 366┤",
  "EQ: Tue (quarter: Q4) | Mon (quarter: Q1) | Mon (quarter: Q3) | Tue (quarter: Q4)",
  "hmQ: Q4, 10:13 PM | Q1, 12:00 AM | Q3, 12:00 AM | Q4, 12:00 AM",
  "w monday: 47 | 1 | 27 | 1",
  "W monday: 3 | 1 | 1 | 6",
]


@_silgen_name("swl_dffields_all") public func dffieldsAll() -> Int {
  let got = dffieldsCases()
  if got.count != expected_dffields.count {
    print("dffields: \(got.count) cases, \(expected_dffields.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_dffields).enumerated() where g != e {
    print("dffields case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
