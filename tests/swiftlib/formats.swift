// FormatStyle (numbers, percentages, currencies, compact names, byte
// counts, dates, ISO 8601, durations, lists) and parsing strategies, against
// swift-foundation on Linux with fixed locales and UTC (expected strings
// made by running the same cases there).
import Foundation

func formatCases() -> [String] {
  var out: [String] = []
  func add(_ s: String) { out.append(s) }
  let us = Locale(identifier: "en_US"), de = Locale(identifier: "de_DE")
  let utc = TimeZone(identifier: "UTC")!
  let when = Date(timeIntervalSince1970: 1_700_000_000)
  // numbers
  add(1234567.891.formatted(.number.locale(us))); add(1234567.891.formatted(.number.locale(de)))
  add(0.256.formatted(.percent.locale(us))); add(42.formatted(.number.locale(us)))
  add(3.14159.formatted(.number.precision(.fractionLength(2)).locale(us)))
  add(1234.5.formatted(.currency(code: "USD").locale(us))); add(1234.5.formatted(.currency(code: "EUR").locale(de)))
  add(1500.formatted(.number.notation(.compactName).locale(us))); add(1_200_000.formatted(.number.notation(.compactName).locale(us)))
  add(12345.678.formatted(.number.grouping(.never).locale(us))); add(0.5.formatted(.number.precision(.significantDigits(3)).locale(us)))
  add(7.formatted(.number.precision(.integerLength(3)).locale(us))); add((-5.25).formatted(.number.sign(strategy: .always()).locale(us)))
  add(1234.5678.formatted(.number.rounded(rule: .down, increment: 0.1).locale(us)))
  add(Int64(1_500_000).formatted(.byteCount(style: .file))); add(Int64(2048).formatted(.byteCount(style: .memory)))
  // dates
  var ds = Date.FormatStyle(date: .numeric, time: .shortened, locale: us, timeZone: utc); add(when.formatted(ds))
  ds = Date.FormatStyle(date: .abbreviated, time: .omitted, locale: us, timeZone: utc); add(when.formatted(ds))
  ds = Date.FormatStyle(date: .long, time: .standard, locale: us, timeZone: utc); add(when.formatted(ds))
  ds = Date.FormatStyle(date: .complete, time: .omitted, locale: us, timeZone: utc); add(when.formatted(ds))
  add(when.formatted(Date.FormatStyle(locale: us, timeZone: utc).year().month(.wide).day()))
  add(when.formatted(Date.FormatStyle(locale: us, timeZone: utc).hour().minute()))
  add(when.formatted(Date.FormatStyle(locale: us, timeZone: utc).weekday(.wide)))
  add(when.formatted(.iso8601)); add(when.formatted(Date.ISO8601FormatStyle().year().month().day()))
  add(String(describing: try? Date("2024-03-05T06:07:08Z", strategy: .iso8601).timeIntervalSince1970))
  // durations
  add(Duration.seconds(3725).formatted(.time(pattern: .hourMinuteSecond))); add(Duration.seconds(65).formatted(.time(pattern: .minuteSecond)))
  add(Duration.seconds(3725).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated).locale(Locale(identifier: "en_US"))))
  add(Duration.milliseconds(1500).formatted(.units(allowed: [.seconds, .milliseconds], width: .wide)))
  add(String(describing: Duration.seconds(1.5))); add(String(describing: Duration.milliseconds(250) * 3))
  add("\(Duration.seconds(90).components.seconds) \(Duration.seconds(1) / Duration.milliseconds(250))")
  // lists and measurements
  add(["a", "b", "c"].formatted(.list(type: .and).locale(us))); add(["x", "y"].formatted(.list(type: .or).locale(us)))
  // person names
  // parsing
  add(String(describing: try? Double("1,234.5", format: .number.locale(us))))
  add(String(describing: try? Int("42", format: .number.locale(us))))
  add(String(describing: try? Decimal("12.50", format: .currency(code: "USD").locale(us))))
  return out
}

let expectedFormats: [String] = [
  "1,234,567.891",
  "1.234.567,891",
  "25.6%",
  "42",
  "3.14",
  "$1,234.50",
  "1.234,50\u{00A0}€",
  "1.5K",
  "1.2M",
  "12345.678",
  "0.500",
  "007",
  "-5.25",
  "1,234.5",
  "1.5 MB",
  "2 kB",
  "11/14/2023, 10:13\u{202F}PM",
  "Nov 14, 2023",
  "November 14, 2023 at 10:13:20\u{202F}PM",
  "Tuesday, November 14, 2023",
  "November 14, 2023",
  "10:13\u{202F}PM",
  "Tuesday",
  "2023-11-14T22:13:20Z",
  "2023-11-14",
  "Optional(1709618828.0)",
  "1:02:05",
  "1:05",
  "1 hr, 2 min, 5 sec",
  "1 second, 500 milliseconds",
  "1.5 seconds",
  "0.75 seconds",
  "90 4.0",
  "a, b, and c",
  "x or y",
  "Optional(1234.5)",
  "Optional(42)",
  "Optional(12.5)",
]

@_silgen_name("swl_formats_all") public func formatsAll() -> Int {
  let got = formatCases()
  if got.count != expectedFormats.count {
    print("formats: \(got.count) cases, \(expectedFormats.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expectedFormats).enumerated() where g != e {
    print("formats case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
