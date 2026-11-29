// Format styles for byte counts, durations, lists, percentages and\ncurrencies, and measurement conversions, in en_US (expected from\nswift-foundation; its Linux default locale, en_001, words some units\ndifferently).
import Foundation

func fmbehaviourCases() -> [String] {
  var out: [String] = []
  let en = Locale(identifier: "en_US")
  // byte counts
  for n: Int64 in [0, 1, 999, 1000, 1023, 1024, 1_500_000, 123_456_789, 5_000_000_000] {
    out.append("bytes \(n): \(n.formatted(.byteCount(style: .file).locale(en))) | \(n.formatted(.byteCount(style: .memory).locale(en))) | \(n.formatted(.byteCount(style: .binary).locale(en)))")
  }
  // measurements
  out.append("convert \(Measurement(value: 1, unit: UnitLength.miles).converted(to: .kilometers).value) \(Measurement(value: 100, unit: UnitTemperature.fahrenheit).converted(to: .celsius).value)")
  // durations
  let dur: Duration = .seconds(3725)
  out.append("units \(dur.formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated).locale(en))) | \(dur.formatted(.units(allowed: [.minutes], width: .wide).locale(en))) | \(dur.formatted(.time(pattern: .hourMinuteSecond).locale(en)))")
  out.append("units2 \(Duration.milliseconds(1500).formatted(.units(allowed: [.seconds, .milliseconds], width: .narrow).locale(en))) | \(Duration.seconds(59).formatted(.time(pattern: .minuteSecond).locale(en)))")
  for d in [Duration.seconds(1), .seconds(2), .seconds(120), .seconds(3600), .seconds(7200), .seconds(86400 * 2), .milliseconds(2)] {
    out.append("unit \(d.formatted(.units(allowed: [.days, .hours, .minutes, .seconds, .milliseconds], width: .abbreviated).locale(en))) | \(d.formatted(.units(allowed: [.days, .hours, .minutes, .seconds, .milliseconds], width: .narrow).locale(en))) | \(d.formatted(.units(allowed: [.days, .hours, .minutes, .seconds, .milliseconds], width: .wide).locale(en)))")
  }
  // lists
  out.append("list \(["a", "b", "c"].formatted(.list(type: .and).locale(en))) | \(["a", "b"].formatted(.list(type: .or).locale(en))) | \(["x"].formatted(.list(type: .and).locale(en)))")
  // percent and currency
  out.append("percent \(0.1234.formatted(.percent.locale(en))) | \(0.5.formatted(.percent.precision(.fractionLength(1)).locale(en)))")
  out.append("currency \(1234.5.formatted(.currency(code: "USD").locale(en))) | \(1234.5.formatted(.currency(code: "EUR").locale(Locale(identifier: "de_DE"))))")
  return out
}

let expected_fmbehaviour: [String] = [
  "bytes 0: Zero kB | Zero kB | Zero kB",
  "bytes 1: 1 byte | 1 byte | 1 byte",
  "bytes 999: 1 kB | 999 bytes | 999 bytes",
  "bytes 1000: 1 kB | 1,000 bytes | 1,000 bytes",
  "bytes 1023: 1 kB | 1 kB | 1 kB",
  "bytes 1024: 1 kB | 1 kB | 1 kB",
  "bytes 1500000: 1.5 MB | 1.4 MB | 1.4 MB",
  "bytes 123456789: 123.5 MB | 117.7 MB | 117.7 MB",
  "bytes 5000000000: 5 GB | 4.66 GB | 4.66 GB",
  "convert 1.60934 37.77777777778033",
  "units 1 hr, 2 min, 5 sec | 62 minutes | 1:02:05",
  "units2 1s 500ms | 0:59",
  "unit 1 sec | 1s | 1 second",
  "unit 2 sec | 2s | 2 seconds",
  "unit 2 min | 2m | 2 minutes",
  "unit 1 hr | 1h | 1 hour",
  "unit 2 hr | 2h | 2 hours",
  "unit 2 days | 2d | 2 days",
  "unit 2 ms | 2ms | 2 milliseconds",
  "list a, b, and c | a or b | x",
  "percent 12.34% | 50.0%",
  "currency $1,234.50 | 1.234,50 €",
]


@_silgen_name("swl_fmbehaviour_all") public func fmbehaviourAll() -> Int {
  let got = fmbehaviourCases()
  if got.count != expected_fmbehaviour.count {
    print("fmbehaviour: \(got.count) cases, \(expected_fmbehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_fmbehaviour).enumerated() where g != e {
    print("fmbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
