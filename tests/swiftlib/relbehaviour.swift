// Durations formatted: Duration.UnitsFormatStyle (allowed units, widths,
// maximum unit count, zero units) and Duration.TimeFormatStyle patterns
// (fractional seconds, padding), in en_US (expected from swift-foundation).
import Foundation

func relbehaviourCases() -> [String] {
  var out: [String] = []
  let en = Locale(identifier: "en_US")
  var cal = Calendar(identifier: .gregorian); cal.locale = en; cal.timeZone = TimeZone(identifier: "UTC")!
  let spans: [Int64] = [0, 59, 61, 3599, 3600, 3661, 86_400, 257_000, 1_000_000]
  for t in spans {
    let d = Duration.seconds(t)
    out.append("narrow \(t): \(d.formatted(.units(allowed: [.days, .hours, .minutes], width: .narrow).locale(en)))")
    out.append("abbr2 \(t): \(d.formatted(.units(allowed: [.days, .hours], width: .abbreviated, maximumUnitCount: 2).locale(en)))")
    out.append("wide \(t): \(d.formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide).locale(en)))")
    out.append("condensed \(t): \(d.formatted(.units(allowed: [.days, .hours, .minutes, .seconds], width: .condensedAbbreviated, maximumUnitCount: 2).locale(en)))")
    out.append("hms \(t): \(d.formatted(.time(pattern: .hourMinuteSecond).locale(en)))")
    out.append("hm \(t): \(d.formatted(.time(pattern: .hourMinute).locale(en)))")
    out.append("ms \(t): \(d.formatted(.time(pattern: .minuteSecond).locale(en)))")
  }
  out.append("frac: \(Duration.milliseconds(61_250).formatted(.time(pattern: .minuteSecond(padMinuteToLength: 2, fractionalSecondsLength: 2)).locale(en)))")
  out.append("zero units: \(Duration.seconds(0).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated, zeroValueUnits: .show(length: 1)).locale(en)))")
  return out
}

let expected_relbehaviour: [String] = [
  "narrow 0: 0m",
  "abbr2 0: 0 hr",
  "wide 0: 0 seconds",
  "condensed 0: 0 sec",
  "hms 0: 0:00:00",
  "hm 0: 0:00",
  "ms 0: 0:00",
  "narrow 59: 1m",
  "abbr2 59: 0 hr",
  "wide 59: 59 seconds",
  "condensed 59: 59 sec",
  "hms 59: 0:00:59",
  "hm 59: 0:01",
  "ms 59: 0:59",
  "narrow 61: 1m",
  "abbr2 61: 0 hr",
  "wide 61: 1 minute, 1 second",
  "condensed 61: 1 min 1 sec",
  "hms 61: 0:01:01",
  "hm 61: 0:01",
  "ms 61: 1:01",
  "narrow 3599: 1h",
  "abbr2 3599: 1 hr",
  "wide 3599: 59 minutes, 59 seconds",
  "condensed 3599: 59 min 59 sec",
  "hms 3599: 0:59:59",
  "hm 3599: 1:00",
  "ms 3599: 59:59",
  "narrow 3600: 1h",
  "abbr2 3600: 1 hr",
  "wide 3600: 1 hour",
  "condensed 3600: 1 hr",
  "hms 3600: 1:00:00",
  "hm 3600: 1:00",
  "ms 3600: 60:00",
  "narrow 3661: 1h 1m",
  "abbr2 3661: 1 hr",
  "wide 3661: 1 hour, 1 minute, 1 second",
  "condensed 3661: 1 hr 1 min",
  "hms 3661: 1:01:01",
  "hm 3661: 1:01",
  "ms 3661: 61:01",
  "narrow 86400: 1d",
  "abbr2 86400: 1 day",
  "wide 86400: 24 hours",
  "condensed 86400: 1 day",
  "hms 86400: 24:00:00",
  "hm 86400: 24:00",
  "ms 86400: 1,440:00",
  "narrow 257000: 2d 23h 23m",
  "abbr2 257000: 2 days, 23 hr",
  "wide 257000: 71 hours, 23 minutes, 20 seconds",
  "condensed 257000: 2 days 23 hr",
  "hms 257000: 71:23:20",
  "hm 257000: 71:23",
  "ms 257000: 4,283:20",
  "narrow 1000000: 11d 13h 47m",
  "abbr2 1000000: 11 days, 14 hr",
  "wide 1000000: 277 hours, 46 minutes, 40 seconds",
  "condensed 1000000: 11 days 14 hr",
  "hms 1000000: 277:46:40",
  "hm 1000000: 277:47",
  "ms 1000000: 16,666:40",
  "frac: 01:01.25",
  "zero units: 0 hr, 0 min",
]


@_silgen_name("swl_relbehaviour_all") public func relbehaviourAll() -> Int {
  let got = relbehaviourCases()
  if got.count != expected_relbehaviour.count {
    print("relbehaviour: \(got.count) cases, \(expected_relbehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_relbehaviour).enumerated() where g != e {
    print("relbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
