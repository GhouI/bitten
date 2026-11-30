// Date.FormatStyle parsing: its own text in ten locales back to the date,
// English text in and out of its format, and times alone (1970-01-01 in the
// zone); expected from the native toolchain.
import Foundation

func dpbehaviourCases() -> [String] {
  var out: [String] = []
  let gmt = TimeZone(identifier: "GMT")!
  let d = Date(timeIntervalSince1970: 1_709_611_629)   // 2024-03-05 04:07:09
  for id in ["en_US", "en_GB", "de_DE", "fr_FR", "ja_JP", "es_ES", "it_IT", "ru_RU", "zh_CN", "pt_BR"] {
    let l = Locale(identifier: id)
    var cal = Calendar(identifier: .gregorian); cal.timeZone = gmt
    let styles: [(String, Date.FormatStyle)] = [
      ("numeric", Date.FormatStyle(date: .numeric, time: .omitted, locale: l, calendar: cal, timeZone: gmt)),
      ("abbreviated", Date.FormatStyle(date: .abbreviated, time: .omitted, locale: l, calendar: cal, timeZone: gmt)),
      ("long", Date.FormatStyle(date: .long, time: .omitted, locale: l, calendar: cal, timeZone: gmt)),
      ("complete", Date.FormatStyle(date: .complete, time: .omitted, locale: l, calendar: cal, timeZone: gmt)),
      ("numeric+short", Date.FormatStyle(date: .numeric, time: .shortened, locale: l, calendar: cal, timeZone: gmt)),
      ("abbr+standard", Date.FormatStyle(date: .abbreviated, time: .standard, locale: l, calendar: cal, timeZone: gmt)),
      ("time", Date.FormatStyle(date: .omitted, time: .shortened, locale: l, calendar: cal, timeZone: gmt)),
      ("fields", Date.FormatStyle(locale: l, calendar: cal, timeZone: gmt).year().month(.wide).day()),
      ("fields2", Date.FormatStyle(locale: l, calendar: cal, timeZone: gmt).month(.abbreviated).day().year().hour().minute()),
    ]
    for (n, st) in styles {
      let text = st.format(d)
      let back = try? st.parseStrategy.parse(text)
      let direct = try? Date(text, strategy: st)
      out.append("\(id) \(n): \(back.map { "\($0.timeIntervalSince1970)" } ?? "nil") \(direct.map { "\($0.timeIntervalSince1970)" } ?? "nil")")
    }
  }
  let us = Date.FormatStyle(date: .abbreviated, time: .omitted, locale: Locale(identifier: "en_US"), timeZone: gmt)
  for s in ["Jan 2, 2024", "Jan 2 2024", "January 2, 2024", "2 Jan 2024", "Feb 30, 2024", "jan 2, 2024", ""] {
    out.append("us parse \(s): \((try? us.parse(s))?.timeIntervalSince1970 ?? -1)")
  }
  let num = Date.FormatStyle(date: .numeric, time: .omitted, locale: Locale(identifier: "en_US"), timeZone: gmt)
  for s in ["3/5/2024", "03/05/2024", "3/5/24", "13/5/2024", "3-5-2024"] {
    out.append("numeric parse \(s): \((try? num.parse(s))?.timeIntervalSince1970 ?? -1)")
  }
  let ny = TimeZone(identifier: "America/New_York")!
  let nyTime = Date.FormatStyle(date: .omitted, time: .shortened, locale: Locale(identifier: "en_US"), timeZone: ny)
  out.append("ny time: \((try? nyTime.parse("4:07\u{202F}AM"))?.timeIntervalSince1970 ?? -1)")
  let fixedTime = Date.ParseStrategy(format: "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)", timeZone: ny)
  out.append("ny fixed: \((try? fixedTime.parse("04:07"))?.timeIntervalSince1970 ?? -1)")
  return out
}

let expected_dpbehaviour: [String] = [
  "en_US numeric: 1709596800.0 1709596800.0",
  "en_US abbreviated: 1709596800.0 1709596800.0",
  "en_US long: 1709596800.0 1709596800.0",
  "en_US complete: 1709596800.0 1709596800.0",
  "en_US numeric+short: 1709611620.0 1709611620.0",
  "en_US abbr+standard: 1709611629.0 1709611629.0",
  "en_US time: 14820.0 14820.0",
  "en_US fields: 1709596800.0 1709596800.0",
  "en_US fields2: 1709611620.0 1709611620.0",
  "en_GB numeric: 1709596800.0 1709596800.0",
  "en_GB abbreviated: 1709596800.0 1709596800.0",
  "en_GB long: 1709596800.0 1709596800.0",
  "en_GB complete: 1709596800.0 1709596800.0",
  "en_GB numeric+short: 1709611620.0 1709611620.0",
  "en_GB abbr+standard: 1709611629.0 1709611629.0",
  "en_GB time: 14820.0 14820.0",
  "en_GB fields: 1709596800.0 1709596800.0",
  "en_GB fields2: 1709611620.0 1709611620.0",
  "de_DE numeric: 1709596800.0 1709596800.0",
  "de_DE abbreviated: 1709596800.0 1709596800.0",
  "de_DE long: 1709596800.0 1709596800.0",
  "de_DE complete: 1709596800.0 1709596800.0",
  "de_DE numeric+short: 1709611620.0 1709611620.0",
  "de_DE abbr+standard: 1709611629.0 1709611629.0",
  "de_DE time: 14820.0 14820.0",
  "de_DE fields: 1709596800.0 1709596800.0",
  "de_DE fields2: 1709611620.0 1709611620.0",
  "fr_FR numeric: 1709596800.0 1709596800.0",
  "fr_FR abbreviated: 1709596800.0 1709596800.0",
  "fr_FR long: 1709596800.0 1709596800.0",
  "fr_FR complete: 1709596800.0 1709596800.0",
  "fr_FR numeric+short: 1709611620.0 1709611620.0",
  "fr_FR abbr+standard: 1709611629.0 1709611629.0",
  "fr_FR time: 14820.0 14820.0",
  "fr_FR fields: 1709596800.0 1709596800.0",
  "fr_FR fields2: 1709611620.0 1709611620.0",
  "ja_JP numeric: 1709596800.0 1709596800.0",
  "ja_JP abbreviated: 1709596800.0 1709596800.0",
  "ja_JP long: 1709596800.0 1709596800.0",
  "ja_JP complete: 1709596800.0 1709596800.0",
  "ja_JP numeric+short: 1709611620.0 1709611620.0",
  "ja_JP abbr+standard: 1709611629.0 1709611629.0",
  "ja_JP time: 14820.0 14820.0",
  "ja_JP fields: 1709596800.0 1709596800.0",
  "ja_JP fields2: 1709611620.0 1709611620.0",
  "es_ES numeric: 1709596800.0 1709596800.0",
  "es_ES abbreviated: 1709596800.0 1709596800.0",
  "es_ES long: 1709596800.0 1709596800.0",
  "es_ES complete: 1709596800.0 1709596800.0",
  "es_ES numeric+short: 1709611620.0 1709611620.0",
  "es_ES abbr+standard: 1709611629.0 1709611629.0",
  "es_ES time: 14820.0 14820.0",
  "es_ES fields: 1709596800.0 1709596800.0",
  "es_ES fields2: 1709611620.0 1709611620.0",
  "it_IT numeric: 1709596800.0 1709596800.0",
  "it_IT abbreviated: 1709596800.0 1709596800.0",
  "it_IT long: 1709596800.0 1709596800.0",
  "it_IT complete: 1709596800.0 1709596800.0",
  "it_IT numeric+short: 1709611620.0 1709611620.0",
  "it_IT abbr+standard: 1709611629.0 1709611629.0",
  "it_IT time: 14820.0 14820.0",
  "it_IT fields: 1709596800.0 1709596800.0",
  "it_IT fields2: 1709611620.0 1709611620.0",
  "ru_RU numeric: 1709596800.0 1709596800.0",
  "ru_RU abbreviated: 1709596800.0 1709596800.0",
  "ru_RU long: 1709596800.0 1709596800.0",
  "ru_RU complete: 1709596800.0 1709596800.0",
  "ru_RU numeric+short: 1709611620.0 1709611620.0",
  "ru_RU abbr+standard: 1709611629.0 1709611629.0",
  "ru_RU time: 14820.0 14820.0",
  "ru_RU fields: 1709596800.0 1709596800.0",
  "ru_RU fields2: 1709611620.0 1709611620.0",
  "zh_CN numeric: 1709596800.0 1709596800.0",
  "zh_CN abbreviated: 1709596800.0 1709596800.0",
  "zh_CN long: 1709596800.0 1709596800.0",
  "zh_CN complete: 1709596800.0 1709596800.0",
  "zh_CN numeric+short: 1709611620.0 1709611620.0",
  "zh_CN abbr+standard: 1709611629.0 1709611629.0",
  "zh_CN time: 14820.0 14820.0",
  "zh_CN fields: 1709596800.0 1709596800.0",
  "zh_CN fields2: 1709611620.0 1709611620.0",
  "pt_BR numeric: 1709596800.0 1709596800.0",
  "pt_BR abbreviated: 1709596800.0 1709596800.0",
  "pt_BR long: 1709596800.0 1709596800.0",
  "pt_BR complete: 1709596800.0 1709596800.0",
  "pt_BR numeric+short: 1709611620.0 1709611620.0",
  "pt_BR abbr+standard: 1709611629.0 1709611629.0",
  "pt_BR time: 14820.0 14820.0",
  "pt_BR fields: 1709596800.0 1709596800.0",
  "pt_BR fields2: 1709611620.0 1709611620.0",
  "us parse Jan 2, 2024: 1704153600.0",
  "us parse Jan 2 2024: 1704153600.0",
  "us parse January 2, 2024: 1704153600.0",
  "us parse 2 Jan 2024: -1.0",
  "us parse Feb 30, 2024: 1709251200.0",
  "us parse jan 2, 2024: 1704153600.0",
  "us parse : -1.0",
  "numeric parse 3/5/2024: 1709596800.0",
  "numeric parse 03/05/2024: 1709596800.0",
  "numeric parse 3/5/24: 1709596800.0",
  "numeric parse 13/5/2024: 1736035200.0",
  "numeric parse 3-5-2024: 1709596800.0",
  "ny time: -31503180.0",
  "ny fixed: -31503180.0",
]


@_silgen_name("swl_dpbehaviour_all") public func dpbehaviourAll() -> Int {
  let got = dpbehaviourCases()
  if got.count != expected_dpbehaviour.count {
    print("dpbehaviour: \(got.count) cases, \(expected_dpbehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_dpbehaviour).enumerated() where g != e {
    print("dpbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
