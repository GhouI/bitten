// FormatStyle differential test: numbers, percents, parsing, dates, ISO 8601,
// lists, byte counts, durations and currency, as the target app formats them.
// Expected values come from Swift 6.3 with swift-foundation (ICU).
import Foundation

func fsbCases() -> [String] {
  var r: [String] = []
  let us = Locale(identifier: "en_US"), de = Locale(identifier: "de_DE"), fr = Locale(identifier: "fr_FR")
  // Floating point: precision, grouping, locale
  for v in [0.0, 1.5, -2.25, 1234.5678, 1e7, 0.000123, 999.995] {
    r.append(v.formatted(FloatingPointFormatStyle<Double>(locale: us)))
    r.append(v.formatted(FloatingPointFormatStyle<Double>(locale: us).precision(.fractionLength(2))))
    r.append(v.formatted(FloatingPointFormatStyle<Double>(locale: us).precision(.fractionLength(0...1))))
    r.append(v.formatted(FloatingPointFormatStyle<Double>(locale: us).grouping(.never)))
    r.append(v.formatted(FloatingPointFormatStyle<Double>(locale: de).precision(.fractionLength(1))))
    r.append(v.formatted(FloatingPointFormatStyle<Double>(locale: fr)))
    r.append(v.formatted(FloatingPointFormatStyle<Double>(locale: us).precision(.significantDigits(3))))
  }
  // Percent
  for v in [0.0, 0.5, 0.1234, 1.0, 2.5, -0.07] {
    r.append(v.formatted(FloatingPointFormatStyle<Double>.Percent(locale: us)))
    r.append(v.formatted(FloatingPointFormatStyle<Double>.Percent(locale: us).precision(.fractionLength(1))))
    r.append(v.formatted(FloatingPointFormatStyle<Double>.Percent(locale: de).precision(.fractionLength(0))))
  }
  // Integers
  for v in [0, 7, -42, 1234, 1_000_000, Int.max] {
    r.append(v.formatted(IntegerFormatStyle<Int>(locale: us)))
    r.append(v.formatted(IntegerFormatStyle<Int>(locale: de)))
    r.append(v.formatted(IntegerFormatStyle<Int>(locale: us).grouping(.never)))
    r.append(v.formatted(IntegerFormatStyle<Int>(locale: us).notation(.compactName)))
    r.append(v.formatted(IntegerFormatStyle<Int>.Percent(locale: us)))
  }
  r.append(Float(3.25).formatted(FloatingPointFormatStyle<Float>(locale: us).precision(.fractionLength(1))))
  // Parsing
  for s in ["1.5", "1,234.5", "  42", "abc", "-0.25", "1e3"] {
    r.append(String(describing: try? Double(s, format: FloatingPointFormatStyle<Double>(locale: us))))
    r.append(String(describing: try? Double(s, format: FloatingPointFormatStyle<Double>(locale: us), lenient: false)))
  }
  r.append(String(describing: try? Double("1.234,5", format: FloatingPointFormatStyle<Double>(locale: de))))
  // Dates
  let cal = Calendar(identifier: .gregorian)
  let dates = [Date(timeIntervalSince1970: 0), Date(timeIntervalSince1970: 1_700_000_000), Date(timeIntervalSince1970: 1_234_567_890.5)]
  for d in dates {
    for (ds, ts) in [(Date.FormatStyle.DateStyle.abbreviated, Date.FormatStyle.TimeStyle.shortened),
                     (.numeric, .omitted), (.long, .standard), (.complete, .complete), (.omitted, .shortened), (.abbreviated, .omitted)] {
      r.append(d.formatted(Date.FormatStyle(date: ds, time: ts, locale: us, calendar: cal, timeZone: .gmt)))
    }
    r.append(d.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: de, calendar: cal, timeZone: .gmt)))
    r.append(d.formatted(Date.FormatStyle(date: .numeric, time: .standard, locale: Locale(identifier: "en_GB"), calendar: cal, timeZone: TimeZone(identifier: "America/New_York")!)))
    r.append(d.formatted(.iso8601))
    r.append(d.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
    r.append(d.formatted(Date.ISO8601FormatStyle(dateSeparator: .omitted, dateTimeSeparator: .space, timeSeparator: .omitted, timeZoneSeparator: .colon, includingFractionalSeconds: false, timeZone: TimeZone(secondsFromGMT: 3600)!)))
    r.append(d.formatted(Date.ISO8601FormatStyle().year().month().day()))
    r.append(d.formatted(Date.FormatStyle(locale: us, calendar: cal, timeZone: .gmt).year().month(.wide).day()))
    r.append(d.formatted(Date.FormatStyle(locale: us, calendar: cal, timeZone: .gmt).hour().minute()))
    r.append(d.formatted(Date.FormatStyle(locale: us, calendar: cal, timeZone: .gmt).weekday(.abbreviated).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).second(.twoDigits)))
  }
  for s in ["2023-11-14T22:13:20Z", "2023-11-14T22:13:20.123Z", "2023-11-14T23:13:20+01:00", "2023-11-14", "garbage"] {
    r.append(String(describing: (try? Date.ISO8601FormatStyle().parse(s))?.timeIntervalSince1970))
    r.append(String(describing: (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(s))?.timeIntervalSince1970))
  }
  r.append(String(describing: (try? Date.ISO8601FormatStyle().year().month().day().parse("2023-11-14"))?.timeIntervalSince1970))
  // Lists
  for items in [[String](), ["a"], ["a", "b"], ["a", "b", "c"], ["x", "y", "z", "w"]] {
    for (t, w) in [(ListFormatStyle<StringStyle, [String]>.ListType.and, ListFormatStyle<StringStyle, [String]>.Width.standard), (.or, .standard), (.and, .short), (.and, .narrow), (.or, .short)] {
      var st = ListFormatStyle<StringStyle, [String]>.list(type: t, width: w); st.locale = us
      r.append(items.formatted(st))
    }
    var st = ListFormatStyle<StringStyle, [String]>.list(type: .and, width: .standard); st.locale = de
    r.append(items.formatted(st))
  }
  r.append([1, 2, 3].formatted(.list(memberStyle: IntegerFormatStyle<Int>(locale: us), type: .and)))
  // Byte counts and Duration
  for b: Int64 in [0, 1, 950, 999, 1000, 1023, 1024, 1_500_000, 999_499, 1_049_999, 999_999_999, 5_000_000_000, 1_234_567_890_123, -1500] {
    r.append(b.formatted(ByteCountFormatStyle(style: .file, allowedUnits: .all, spellsOutZero: true, includesActualByteCount: false, locale: us)))
    r.append(b.formatted(ByteCountFormatStyle(style: .memory, allowedUnits: .all, spellsOutZero: false, includesActualByteCount: false, locale: us)))
  }
  for d: Duration in [.seconds(0), .seconds(5), .seconds(65), .seconds(3725), .milliseconds(1500)] {
    r.append(d.formatted(Duration.TimeFormatStyle(pattern: .hourMinuteSecond, locale: us)))
    r.append(d.formatted(Duration.TimeFormatStyle(pattern: .minuteSecond, locale: us)))
    r.append(d.formatted(Duration.UnitsFormatStyle(allowedUnits: [.hours, .minutes, .seconds], width: .abbreviated).locale(us)))
    r.append(d.formatted(Duration.UnitsFormatStyle(allowedUnits: [.hours, .minutes, .seconds], width: .wide).locale(us)))
  }
  // Currency
  for v in [0.0, 12.5, -1234.567] {
    r.append(v.formatted(FloatingPointFormatStyle<Double>.Currency(code: "USD", locale: us)))
    r.append(v.formatted(FloatingPointFormatStyle<Double>.Currency(code: "EUR", locale: de)))
  }
  return r
}

let expected_fsbehaviour: [String] = [
  "0",
  "0.00",
  "0",
  "0",
  "0,0",
  "0",
  "0.00",
  "1.5",
  "1.50",
  "1.5",
  "1.5",
  "1,5",
  "1,5",
  "1.50",
  "-2.25",
  "-2.25",
  "-2.2",
  "-2.25",
  "-2,2",
  "-2,25",
  "-2.25",
  "1,234.5678",
  "1,234.57",
  "1,234.6",
  "1234.5678",
  "1.234,6",
  "1 234,5678",
  "1,230",
  "10,000,000",
  "10,000,000.00",
  "10,000,000",
  "10000000",
  "10.000.000,0",
  "10 000 000",
  "10,000,000",
  "0.000123",
  "0.00",
  "0",
  "0.000123",
  "0,0",
  "0,000123",
  "0.000123",
  "999.995",
  "1,000.00",
  "1,000",
  "999.995",
  "1.000,0",
  "999,995",
  "1,000",
  "0%",
  "0.0%",
  "0 %",
  "50%",
  "50.0%",
  "50 %",
  "12.34%",
  "12.3%",
  "12 %",
  "100%",
  "100.0%",
  "100 %",
  "250%",
  "250.0%",
  "250 %",
  "-7%",
  "-7.0%",
  "-7 %",
  "0",
  "0",
  "0",
  "0",
  "0%",
  "7",
  "7",
  "7",
  "7",
  "7%",
  "-42",
  "-42",
  "-42",
  "-42",
  "-42%",
  "1,234",
  "1.234",
  "1234",
  "1.2K",
  "1,234%",
  "1,000,000",
  "1.000.000",
  "1000000",
  "1M",
  "1,000,000%",
  "9,223,372,036,854,775,807",
  "9.223.372.036.854.775.807",
  "9223372036854775807",
  "9,223,372T",
  "9,223,372,036,854,775,807%",
  "3.2",
  "Optional(1.5)",
  "Optional(1.5)",
  "Optional(1234.5)",
  "Optional(1234.5)",
  "Optional(42.0)",
  "Optional(42.0)",
  "nil",
  "nil",
  "Optional(-0.25)",
  "Optional(-0.25)",
  "Optional(1000.0)",
  "Optional(1000.0)",
  "Optional(1234.5)",
  "Jan 1, 1970 at 12:00 AM",
  "1/1/1970",
  "January 1, 1970 at 12:00:00 AM",
  "Thursday, January 1, 1970 at 12:00:00 AM GMT",
  "12:00 AM",
  "Jan 1, 1970",
  "1. Jan. 1970, 0:00",
  "31/12/1969, 19:00:00",
  "1970-01-01T00:00:00Z",
  "1970-01-01T00:00:00.000Z",
  "19700101 010000+01:00",
  "1970-01-01",
  "January 1, 1970",
  "12:00 AM",
  "Thu 12:00:00",
  "Nov 14, 2023 at 10:13 PM",
  "11/14/2023",
  "November 14, 2023 at 10:13:20 PM",
  "Tuesday, November 14, 2023 at 10:13:20 PM GMT",
  "10:13 PM",
  "Nov 14, 2023",
  "14. Nov. 2023, 22:13",
  "14/11/2023, 17:13:20",
  "2023-11-14T22:13:20Z",
  "2023-11-14T22:13:20.000Z",
  "20231114 231320+01:00",
  "2023-11-14",
  "November 14, 2023",
  "10:13 PM",
  "Tue 10:13:20",
  "Feb 13, 2009 at 11:31 PM",
  "2/13/2009",
  "February 13, 2009 at 11:31:30 PM",
  "Friday, February 13, 2009 at 11:31:30 PM GMT",
  "11:31 PM",
  "Feb 13, 2009",
  "13. Feb. 2009, 23:31",
  "13/02/2009, 18:31:30",
  "2009-02-13T23:31:30Z",
  "2009-02-13T23:31:30.500Z",
  "20090214 003130+01:00",
  "2009-02-13",
  "February 13, 2009",
  "11:31 PM",
  "Fri 11:31:30",
  "Optional(1700000000.0)",
  "Optional(1700000000.0)",
  "Optional(1700000000.1230001)",
  "Optional(1700000000.1230001)",
  "Optional(1700000000.0)",
  "Optional(1700000000.0)",
  "nil",
  "nil",
  "nil",
  "nil",
  "Optional(1699920000.0)",
  "",
  "",
  "",
  "",
  "",
  "",
  "a",
  "a",
  "a",
  "a",
  "a",
  "a",
  "a and b",
  "a or b",
  "a & b",
  "a, b",
  "a or b",
  "a und b",
  "a, b, and c",
  "a, b, or c",
  "a, b, & c",
  "a, b, c",
  "a, b, or c",
  "a, b und c",
  "x, y, z, and w",
  "x, y, z, or w",
  "x, y, z, & w",
  "x, y, z, w",
  "x, y, z, or w",
  "x, y, z und w",
  "1, 2, and 3",
  "Zero kB",
  "0 bytes",
  "1 byte",
  "1 byte",
  "950 bytes",
  "950 bytes",
  "1 kB",
  "999 bytes",
  "1 kB",
  "1,000 bytes",
  "1 kB",
  "1 kB",
  "1 kB",
  "1 kB",
  "1.5 MB",
  "1.4 MB",
  "1 MB",
  "976 kB",
  "1 MB",
  "1 MB",
  "1 GB",
  "953.7 MB",
  "5 GB",
  "4.66 GB",
  "1.23 TB",
  "1.12 TB",
  "-2 kB",
  "-1 kB",
  "0:00:00",
  "0:00",
  "0 sec",
  "0 seconds",
  "0:00:05",
  "0:05",
  "5 sec",
  "5 seconds",
  "0:01:05",
  "1:05",
  "1 min, 5 sec",
  "1 minute, 5 seconds",
  "1:02:05",
  "62:05",
  "1 hr, 2 min, 5 sec",
  "1 hour, 2 minutes, 5 seconds",
  "0:00:02",
  "0:02",
  "2 sec",
  "2 seconds",
  "$0.00",
  "0,00 €",
  "$12.50",
  "12,50 €",
  "-$1,234.57",
  "-1.234,57 €",
]


@_silgen_name("swl_fsbehaviour_all") public func fsbehaviourAll() -> Int {
  let got = fsbCases()
  if got.count != expected_fsbehaviour.count {
    print("fsbehaviour: \(got.count) cases, \(expected_fsbehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_fsbehaviour).enumerated() where g != e {
    print("fsbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
