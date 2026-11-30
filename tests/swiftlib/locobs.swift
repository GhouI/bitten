// Locale hour cycle, first weekday and numbering systems; TimeZone.localizedName\nin English; Observations (values after changes, coalesced; untilFinished;\ntyped throws).
import Foundation
import Observation

@Observable final class Counter: @unchecked Sendable { var x = 0; var y = "a" }

func locobsCases() async -> [String] {
  var out: [String] = []
  for id in ["en_US", "de_DE", "ja_JP", "en_GB", "fr_CA", "ko_KR", "en_IN", "zh_TW", "ar_EG", "es_MX"] {
    let l = Locale(identifier: id)
    out.append("\(id): hours \(l.hourCycle) week \(l.firstDayOfWeek) numbers \(l.numberingSystem.identifier)")
  }
  for id in ["ar_SA", "hi_IN", "fa_IR", "th_TH", "bn_BD", "mr_IN", "ar", "ar_MA", "zh_TW", "zh_CN", "pa_PK", "pa_IN", "uz_AF", "ne_NP", "my_MM", "hi_Latn_IN", "ja_JP", "ta_IN", "sr_RS"] {
    out.append("\(id) numbers \(Locale(identifier: id).numberingSystem.identifier) available \(Locale(identifier: id).availableNumberingSystems.map(\.identifier).sorted())")
  }
  let styles: [(String, NSTimeZone.NameStyle)] = [("standard", .standard), ("shortStandard", .shortStandard), ("daylight", .daylightSaving),
                                                   ("shortDaylight", .shortDaylightSaving), ("generic", .generic), ("shortGeneric", .shortGeneric)]
  for tz in ["America/New_York", "Europe/Berlin", "Asia/Tokyo", "America/Los_Angeles", "Australia/Sydney", "Asia/Kolkata", "Europe/London",
             "Asia/Shanghai", "America/Phoenix", "Pacific/Auckland", "America/Sao_Paulo"] {
    for loc in ["en_US"] {
      let z = TimeZone(identifier: tz)!
      out.append("\(tz) \(loc): " + styles.map { "\($0.0)=\(z.localizedName(for: $0.1, locale: Locale(identifier: loc)) ?? "nil")" }.joined(separator: " "))
    }
  }

  let c = Counter()
  var seen: [Int] = []
  var it = Observations { c.x }.makeAsyncIterator()
  if let v = await it.next() { seen.append(v) }
  c.x = 1; c.x = 2
  if let v = await it.next() { seen.append(v) }
  c.y = "b"  // not read by the closure
  c.x = 5
  if let v = await it.next() { seen.append(v) }
  out.append("observations \(seen)")
  let d = Counter()
  var upTo: [String] = []
  let seq = Observations<Int, Never>.untilFinished { d.x >= 3 ? .finish : .next(d.x) }
  var it2 = seq.makeAsyncIterator()
  while let v = await it2.next() {
    upTo.append("\(v)")
    d.x += 1
  }
  out.append("until finished \(upTo) then \(String(describing: await it2.next()))")
  struct Boom: Error {}
  var it3 = Observations<Int, Boom> { () throws(Boom) -> Int in if d.y == "a" { return 1 }; throw Boom() }.makeAsyncIterator()
  var thrown: [String] = []
  do { thrown.append("\(try await it3.next() ?? -1)"); d.y = "z"; thrown.append("\(try await it3.next() ?? -1)") } catch { thrown.append("threw") }
  do { thrown.append("after \(String(describing: try await it3.next()))") } catch { thrown.append("threw again") }
  out.append("throwing \(thrown)")
  return out
}

let expected_locobs: [String] = [
  "en_US: hours oneToTwelve week sunday numbers latn",
  "de_DE: hours zeroToTwentyThree week monday numbers latn",
  "ja_JP: hours zeroToTwentyThree week sunday numbers latn",
  "en_GB: hours zeroToTwentyThree week monday numbers latn",
  "fr_CA: hours oneToTwelve week sunday numbers latn",
  "ko_KR: hours oneToTwelve week sunday numbers latn",
  "en_IN: hours oneToTwelve week sunday numbers latn",
  "zh_TW: hours oneToTwelve week sunday numbers latn",
  "ar_EG: hours oneToTwelve week saturday numbers arab",
  "es_MX: hours oneToTwelve week sunday numbers latn",
  "ar_SA numbers arab available [\"arab\", \"latn\"]",
  "hi_IN numbers latn available [\"deva\", \"latn\"]",
  "fa_IR numbers arabext available [\"arabext\", \"latn\"]",
  "th_TH numbers latn available [\"latn\", \"thai\"]",
  "bn_BD numbers latn available [\"beng\", \"latn\"]",
  "mr_IN numbers latn available [\"deva\", \"latn\"]",
  "ar numbers latn available [\"arab\", \"latn\"]",
  "ar_MA numbers latn available [\"arab\", \"latn\"]",
  "zh_TW numbers latn available [\"hanidec\", \"hant\", \"hantfin\", \"latn\"]",
  "zh_CN numbers latn available [\"hanidec\", \"hans\", \"hansfin\", \"latn\"]",
  "pa_PK numbers arabext available [\"arabext\", \"latn\"]",
  "pa_IN numbers latn available [\"guru\", \"latn\"]",
  "uz_AF numbers arabext available [\"arabext\", \"latn\"]",
  "ne_NP numbers deva available [\"deva\", \"latn\"]",
  "my_MM numbers mymr available [\"latn\", \"mymr\"]",
  "hi_Latn_IN numbers latn available [\"latn\"]",
  "ja_JP numbers latn available [\"jpan\", \"jpanfin\", \"latn\"]",
  "ta_IN numbers latn available [\"latn\", \"taml\", \"tamldec\"]",
  "sr_RS numbers latn available [\"latn\"]",
  "America/New_York en_US: standard=Eastern Standard Time shortStandard=EST daylight=Eastern Daylight Time shortDaylight=EDT generic=Eastern Time shortGeneric=ET",
  "Europe/Berlin en_US: standard=Central European Standard Time shortStandard=GMT+1 daylight=Central European Summer Time shortDaylight=GMT+2 generic=Central European Time shortGeneric=Germany Time",
  "Asia/Tokyo en_US: standard=Japan Standard Time shortStandard=GMT+9 daylight=Japan Daylight Time shortDaylight=GMT+9 generic=Japan Standard Time shortGeneric=Japan Time",
  "America/Los_Angeles en_US: standard=Pacific Standard Time shortStandard=PST daylight=Pacific Daylight Time shortDaylight=PDT generic=Pacific Time shortGeneric=PT",
  "Australia/Sydney en_US: standard=Australian Eastern Standard Time shortStandard=GMT+10 daylight=Australian Eastern Daylight Time shortDaylight=GMT+11 generic=Eastern Australia Time shortGeneric=Sydney Time",
  "Asia/Kolkata en_US: standard=India Standard Time shortStandard=GMT+5:30 daylight=GMT+05:30 shortDaylight=GMT+5:30 generic=India Standard Time shortGeneric=India Time",
  "Europe/London en_US: standard=Greenwich Mean Time shortStandard=GMT daylight=British Summer Time shortDaylight=GMT+1 generic=United Kingdom Time shortGeneric=United Kingdom Time",
  "Asia/Shanghai en_US: standard=China Standard Time shortStandard=GMT+8 daylight=China Daylight Time shortDaylight=GMT+8 generic=China Standard Time shortGeneric=China mainland Time",
  "America/Phoenix en_US: standard=Mountain Standard Time shortStandard=MST daylight=Mountain Daylight Time shortDaylight=MDT generic=Mountain Standard Time shortGeneric=MST",
  "Pacific/Auckland en_US: standard=New Zealand Standard Time shortStandard=GMT+12 daylight=New Zealand Daylight Time shortDaylight=GMT+13 generic=New Zealand Time shortGeneric=New Zealand Time",
  "America/Sao_Paulo en_US: standard=Brasilia Standard Time shortStandard=GMT-3 daylight=Brasilia Summer Time shortDaylight=GMT-3 generic=Brasilia Standard Time shortGeneric=Sao Paulo Time",
  "observations [0, 2, 5]",
  "until finished [\"0\", \"1\", \"2\"] then nil",
  "throwing [\"1\", \"threw\", \"after nil\"]",
]


func locobsCompare(_ got: [String]) -> Int {
  if got.count != expected_locobs.count {
    print("locobs: \(got.count) cases, \(expected_locobs.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_locobs).enumerated() where g != e {
    print("locobs case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}

@_silgen_name("swl_locobs_finish") func locobsFinish(_ bad: Int)

@_silgen_name("swl_locobs_start")
public func locobsStart() {
  Task { locobsFinish(locobsCompare(await locobsCases())) }
}
