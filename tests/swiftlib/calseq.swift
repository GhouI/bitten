// Weekends by region (isDateInWeekend, dateIntervalOfWeekend, nextWeekend),\nthe date sequences dates(byMatching:) and dates(byAdding:), and adding\nwith wrapping components.
import Foundation

func calseqCases() -> [String] {
  var out: [String] = []
  let f = ISO8601DateFormatter()
  func iso(_ d: Date?) -> String { d.map { f.string(from: $0) } ?? "nil" }
  func iv(_ i: DateInterval?) -> String { i.map { "\(iso($0.start))..\(iso($0.end))" } ?? "nil" }
  var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!
  for id in ["en_US", "de_DE", "ar_EG", "ar_SA", "he_IL", "fa_IR", "ps_AF", "hi_IN", "en_IN", "fr_FR", "en", "ar"] {
    c.locale = Locale(identifier: id)
    let sun = c.date(from: DateComponents(year: 2024, month: 1, day: 7, hour: 12))!
    var days = ""
    var intervals: [String] = []
    for i in 0..<7 {
      let d = sun.addingTimeInterval(Double(i) * 86400)
      if c.isDateInWeekend(d) { days += String(i + 1) }
      intervals.append(iv(c.dateIntervalOfWeekend(containing: d)))
    }
    out.append("\(id) weekend \(days) intervals \(intervals.joined(separator: ","))")
    let wed = sun.addingTimeInterval(3 * 86400)
    out.append("\(id) next \(iv(c.nextWeekend(startingAfter: wed))) prev \(iv(c.nextWeekend(startingAfter: wed, direction: .backward)))")
    for i in 0..<7 {
      let d = sun.addingTimeInterval(Double(i) * 86400)
      var st = Date(timeIntervalSince1970: 0), len: TimeInterval = 0
      let ok = c.nextWeekend(startingAfter: d, start: &st, interval: &len)
      out.append("\(id) day \(i + 1) next \(ok) \(iso(st)) \(len) back \(iv(c.nextWeekend(startingAfter: d, direction: .backward)))")
    }
  }
  c.locale = Locale(identifier: "en_US")
  let start = c.date(from: DateComponents(year: 2024, month: 1, day: 31, hour: 9))!
  func p(_ s: some Sequence<Date>, _ n: Int = 6) -> String { s.prefix(n).map { f.string(from: $0) }.joined(separator: " ") }
  out.append("match \(p(c.dates(byMatching: DateComponents(hour: 9), startingAt: start)))")
  out.append("match range \(p(c.dates(byMatching: DateComponents(hour: 9), startingAt: start, in: start..<start.addingTimeInterval(86400 * 2))))")
  out.append("match minute \(p(c.dates(byMatching: DateComponents(minute: 30), startingAt: start)))")
  out.append("match weekday \(p(c.dates(byMatching: DateComponents(weekday: 2), startingAt: start)))")
  out.append("match 29 feb strict \(p(c.dates(byMatching: DateComponents(month: 2, day: 29), startingAt: start, matchingPolicy: .strict), 3))")
  out.append("match 29 feb next \(p(c.dates(byMatching: DateComponents(month: 2, day: 29), startingAt: start, matchingPolicy: .nextTime), 3))")
  out.append("match back \(p(c.dates(byMatching: DateComponents(hour: 0), startingAt: start, direction: .backward)))")
  out.append("add \(p(c.dates(byAdding: .month, startingAt: start)))")
  out.append("add 2 range \(p(c.dates(byAdding: .day, value: 2, startingAt: start, in: start..<start.addingTimeInterval(86400 * 5))))")
  out.append("add wrap \(p(c.dates(byAdding: .day, startingAt: start, wrappingComponents: true)))")
  out.append("add comps \(p(c.dates(byAdding: DateComponents(month: 1, day: 1), startingAt: start)))")
  out.append("add neg \(p(c.dates(byAdding: .day, value: -1, startingAt: start, in: start.addingTimeInterval(-86400 * 3)..<start)))")
  out.append("add hours \(p(c.dates(byAdding: .hour, value: 10, startingAt: start)))")
  out.append("add years \(p(c.dates(byAdding: .year, startingAt: c.date(from: DateComponents(year: 2024, month: 2, day: 29))!), 5))")
  out.append("add week \(p(c.dates(byAdding: .weekOfYear, startingAt: start), 3))")
  let base = c.date(from: DateComponents(year: 2024, month: 11, day: 30, hour: 23, minute: 50, second: 45))!
  let wraps: [(String, DateComponents)] = [("month 3", DateComponents(month: 3)), ("month -13", DateComponents(month: -13)),
    ("day 1", DateComponents(day: 1)), ("day -31", DateComponents(day: -31)), ("hour 2", DateComponents(hour: 2)),
    ("minute 15", DateComponents(minute: 15)), ("second 20", DateComponents(second: 20)), ("weekday 3", DateComponents(weekday: 3)),
    ("weekday -1", DateComponents(weekday: -1)), ("year 1 month 3", DateComponents(year: 1, month: 3)),
    ("weekOfMonth 1", DateComponents(weekOfMonth: 1)), ("weekOfYear 5", DateComponents(weekOfYear: 5)),
    ("day 1 hour 1", DateComponents(day: 1, hour: 1))]
  for (n, w) in wraps {
    out.append("wrap \(n): \(iso(c.date(byAdding: w, to: base, wrappingComponents: true))) plain \(iso(c.date(byAdding: w, to: base)))")
  }
  for (y, m, d) in [(2024, 1, 2), (2023, 12, 31), (2024, 3, 31), (2021, 1, 1)] {
    let b = c.date(from: DateComponents(year: y, month: m, day: d, hour: 8))!
    let rolls = [-1, 1, 2, 30, -60].map { n -> String in
      "\(n): \(iso(c.date(byAdding: DateComponents(weekOfMonth: n), to: b, wrappingComponents: true)))/\(iso(c.date(byAdding: DateComponents(weekOfYear: n), to: b, wrappingComponents: true)))"
    }
    out.append("rolls \(y)-\(m)-\(d): \(rolls.joined(separator: " "))")
  }
  return out
}

let expected_calseq: [String] = [
  "en_US weekend 17 intervals 2024-01-06T00:00:00Z..2024-01-08T00:00:00Z,nil,nil,nil,nil,nil,2024-01-13T00:00:00Z..2024-01-15T00:00:00Z",
  "en_US next 2024-01-13T00:00:00Z..2024-01-15T00:00:00Z prev 2024-01-06T00:00:00Z..2024-01-08T00:00:00Z",
  "en_US day 1 next true 2024-01-13T00:00:00Z 172800.0 back 2024-01-06T00:00:00Z..2024-01-08T00:00:00Z",
  "en_US day 2 next true 2024-01-13T00:00:00Z 172800.0 back 2024-01-06T00:00:00Z..2024-01-08T00:00:00Z",
  "en_US day 3 next true 2024-01-13T00:00:00Z 172800.0 back 2024-01-06T00:00:00Z..2024-01-08T00:00:00Z",
  "en_US day 4 next true 2024-01-13T00:00:00Z 172800.0 back 2024-01-06T00:00:00Z..2024-01-08T00:00:00Z",
  "en_US day 5 next true 2024-01-13T00:00:00Z 172800.0 back 2024-01-06T00:00:00Z..2024-01-08T00:00:00Z",
  "en_US day 6 next true 2024-01-13T00:00:00Z 172800.0 back 2024-01-06T00:00:00Z..2024-01-08T00:00:00Z",
  "en_US day 7 next true 2024-01-20T00:00:00Z 172800.0 back 2024-01-06T00:00:00Z..2024-01-08T00:00:00Z",
  "de_DE weekend 17 intervals 2024-01-06T00:00:00Z..2024-01-08T00:00:00Z,nil,nil,nil,nil,nil,2024-01-13T00:00:00Z..2024-01-15T00:00:00Z",
  "de_DE next 2024-01-13T00:00:00Z..2024-01-15T00:00:00Z prev 2024-01-06T00:00:00Z..2024-01-08T00:00:00Z",
  "de_DE day 1 next true 2024-01-13T00:00:00Z 172800.0 back 2024-01-06T00:00:00Z..2024-01-08T00:00:00Z",
  "de_DE day 2 next true 2024-01-13T00:00:00Z 172800.0 back 2024-01-06T00:00:00Z..2024-01-08T00:00:00Z",
  "de_DE day 3 next true 2024-01-13T00:00:00Z 172800.0 back 2024-01-06T00:00:00Z..2024-01-08T00:00:00Z",
  "de_DE day 4 next true 2024-01-13T00:00:00Z 172800.0 back 2024-01-06T00:00:00Z..2024-01-08T00:00:00Z",
  "de_DE day 5 next true 2024-01-13T00:00:00Z 172800.0 back 2024-01-06T00:00:00Z..2024-01-08T00:00:00Z",
  "de_DE day 6 next true 2024-01-13T00:00:00Z 172800.0 back 2024-01-06T00:00:00Z..2024-01-08T00:00:00Z",
  "de_DE day 7 next true 2024-01-20T00:00:00Z 172800.0 back 2024-01-06T00:00:00Z..2024-01-08T00:00:00Z",
  "ar_EG weekend 67 intervals nil,nil,nil,nil,nil,2024-01-12T00:00:00Z..2024-01-14T00:00:00Z,2024-01-12T00:00:00Z..2024-01-14T00:00:00Z",
  "ar_EG next 2024-01-12T00:00:00Z..2024-01-14T00:00:00Z prev 2024-01-05T00:00:00Z..2024-01-07T00:00:00Z",
  "ar_EG day 1 next true 2024-01-12T00:00:00Z 172800.0 back 2024-01-05T00:00:00Z..2024-01-07T00:00:00Z",
  "ar_EG day 2 next true 2024-01-12T00:00:00Z 172800.0 back 2024-01-05T00:00:00Z..2024-01-07T00:00:00Z",
  "ar_EG day 3 next true 2024-01-12T00:00:00Z 172800.0 back 2024-01-05T00:00:00Z..2024-01-07T00:00:00Z",
  "ar_EG day 4 next true 2024-01-12T00:00:00Z 172800.0 back 2024-01-05T00:00:00Z..2024-01-07T00:00:00Z",
  "ar_EG day 5 next true 2024-01-12T00:00:00Z 172800.0 back 2024-01-05T00:00:00Z..2024-01-07T00:00:00Z",
  "ar_EG day 6 next true 2024-01-19T00:00:00Z 172800.0 back 2024-01-05T00:00:00Z..2024-01-07T00:00:00Z",
  "ar_EG day 7 next true 2024-01-19T00:00:00Z 172800.0 back 2024-01-12T00:00:00Z..2024-01-14T00:00:00Z",
  "ar_SA weekend 67 intervals nil,nil,nil,nil,nil,2024-01-12T00:00:00Z..2024-01-14T00:00:00Z,2024-01-12T00:00:00Z..2024-01-14T00:00:00Z",
  "ar_SA next 2024-01-12T00:00:00Z..2024-01-14T00:00:00Z prev 2024-01-05T00:00:00Z..2024-01-07T00:00:00Z",
  "ar_SA day 1 next true 2024-01-12T00:00:00Z 172800.0 back 2024-01-05T00:00:00Z..2024-01-07T00:00:00Z",
  "ar_SA day 2 next true 2024-01-12T00:00:00Z 172800.0 back 2024-01-05T00:00:00Z..2024-01-07T00:00:00Z",
  "ar_SA day 3 next true 2024-01-12T00:00:00Z 172800.0 back 2024-01-05T00:00:00Z..2024-01-07T00:00:00Z",
  "ar_SA day 4 next true 2024-01-12T00:00:00Z 172800.0 back 2024-01-05T00:00:00Z..2024-01-07T00:00:00Z",
  "ar_SA day 5 next true 2024-01-12T00:00:00Z 172800.0 back 2024-01-05T00:00:00Z..2024-01-07T00:00:00Z",
  "ar_SA day 6 next true 2024-01-19T00:00:00Z 172800.0 back 2024-01-05T00:00:00Z..2024-01-07T00:00:00Z",
  "ar_SA day 7 next true 2024-01-19T00:00:00Z 172800.0 back 2024-01-12T00:00:00Z..2024-01-14T00:00:00Z",
  "he_IL weekend 67 intervals nil,nil,nil,nil,nil,2024-01-12T00:00:00Z..2024-01-14T00:00:00Z,2024-01-12T00:00:00Z..2024-01-14T00:00:00Z",
  "he_IL next 2024-01-12T00:00:00Z..2024-01-14T00:00:00Z prev 2024-01-05T00:00:00Z..2024-01-07T00:00:00Z",
  "he_IL day 1 next true 2024-01-12T00:00:00Z 172800.0 back 2024-01-05T00:00:00Z..2024-01-07T00:00:00Z",
  "he_IL day 2 next true 2024-01-12T00:00:00Z 172800.0 back 2024-01-05T00:00:00Z..2024-01-07T00:00:00Z",
  "he_IL day 3 next true 2024-01-12T00:00:00Z 172800.0 back 2024-01-05T00:00:00Z..2024-01-07T00:00:00Z",
  "he_IL day 4 next true 2024-01-12T00:00:00Z 172800.0 back 2024-01-05T00:00:00Z..2024-01-07T00:00:00Z",
  "he_IL day 5 next true 2024-01-12T00:00:00Z 172800.0 back 2024-01-05T00:00:00Z..2024-01-07T00:00:00Z",
  "he_IL day 6 next true 2024-01-19T00:00:00Z 172800.0 back 2024-01-05T00:00:00Z..2024-01-07T00:00:00Z",
  "he_IL day 7 next true 2024-01-19T00:00:00Z 172800.0 back 2024-01-12T00:00:00Z..2024-01-14T00:00:00Z",
  "fa_IR weekend 6 intervals nil,nil,nil,nil,nil,2024-01-12T00:00:00Z..2024-01-13T00:00:00Z,nil",
  "fa_IR next 2024-01-12T00:00:00Z..2024-01-13T00:00:00Z prev 2024-01-05T00:00:00Z..2024-01-06T00:00:00Z",
  "fa_IR day 1 next true 2024-01-12T00:00:00Z 86400.0 back 2024-01-05T00:00:00Z..2024-01-06T00:00:00Z",
  "fa_IR day 2 next true 2024-01-12T00:00:00Z 86400.0 back 2024-01-05T00:00:00Z..2024-01-06T00:00:00Z",
  "fa_IR day 3 next true 2024-01-12T00:00:00Z 86400.0 back 2024-01-05T00:00:00Z..2024-01-06T00:00:00Z",
  "fa_IR day 4 next true 2024-01-12T00:00:00Z 86400.0 back 2024-01-05T00:00:00Z..2024-01-06T00:00:00Z",
  "fa_IR day 5 next true 2024-01-12T00:00:00Z 86400.0 back 2024-01-05T00:00:00Z..2024-01-06T00:00:00Z",
  "fa_IR day 6 next true 2024-01-19T00:00:00Z 86400.0 back 2024-01-05T00:00:00Z..2024-01-06T00:00:00Z",
  "fa_IR day 7 next true 2024-01-19T00:00:00Z 86400.0 back 2024-01-12T00:00:00Z..2024-01-13T00:00:00Z",
  "ps_AF weekend 56 intervals nil,nil,nil,nil,2024-01-11T00:00:00Z..2024-01-13T00:00:00Z,2024-01-11T00:00:00Z..2024-01-13T00:00:00Z,nil",
  "ps_AF next 2024-01-11T00:00:00Z..2024-01-13T00:00:00Z prev 2024-01-04T00:00:00Z..2024-01-06T00:00:00Z",
  "ps_AF day 1 next true 2024-01-11T00:00:00Z 172800.0 back 2024-01-04T00:00:00Z..2024-01-06T00:00:00Z",
  "ps_AF day 2 next true 2024-01-11T00:00:00Z 172800.0 back 2024-01-04T00:00:00Z..2024-01-06T00:00:00Z",
  "ps_AF day 3 next true 2024-01-11T00:00:00Z 172800.0 back 2024-01-04T00:00:00Z..2024-01-06T00:00:00Z",
  "ps_AF day 4 next true 2024-01-11T00:00:00Z 172800.0 back 2024-01-04T00:00:00Z..2024-01-06T00:00:00Z",
  "ps_AF day 5 next true 2024-01-18T00:00:00Z 172800.0 back 2024-01-04T00:00:00Z..2024-01-06T00:00:00Z",
  "ps_AF day 6 next true 2024-01-18T00:00:00Z 172800.0 back 2024-01-11T00:00:00Z..2024-01-13T00:00:00Z",
  "ps_AF day 7 next true 2024-01-18T00:00:00Z 172800.0 back 2024-01-11T00:00:00Z..2024-01-13T00:00:00Z",
  "hi_IN weekend 1 intervals 2024-01-07T00:00:00Z..2024-01-08T00:00:00Z,nil,nil,nil,nil,nil,nil",
  "hi_IN next 2024-01-14T00:00:00Z..2024-01-15T00:00:00Z prev 2024-01-07T00:00:00Z..2024-01-08T00:00:00Z",
  "hi_IN day 1 next true 2024-01-14T00:00:00Z 86400.0 back 2023-12-31T00:00:00Z..2024-01-01T00:00:00Z",
  "hi_IN day 2 next true 2024-01-14T00:00:00Z 86400.0 back 2024-01-07T00:00:00Z..2024-01-08T00:00:00Z",
  "hi_IN day 3 next true 2024-01-14T00:00:00Z 86400.0 back 2024-01-07T00:00:00Z..2024-01-08T00:00:00Z",
  "hi_IN day 4 next true 2024-01-14T00:00:00Z 86400.0 back 2024-01-07T00:00:00Z..2024-01-08T00:00:00Z",
  "hi_IN day 5 next true 2024-01-14T00:00:00Z 86400.0 back 2024-01-07T00:00:00Z..2024-01-08T00:00:00Z",
  "hi_IN day 6 next true 2024-01-14T00:00:00Z 86400.0 back 2024-01-07T00:00:00Z..2024-01-08T00:00:00Z",
  "hi_IN day 7 next true 2024-01-14T00:00:00Z 86400.0 back 2024-01-07T00:00:00Z..2024-01-08T00:00:00Z",
  "en_IN weekend 1 intervals 2024-01-07T00:00:00Z..2024-01-08T00:00:00Z,nil,nil,nil,nil,nil,nil",
  "en_IN next 2024-01-14T00:00:00Z..2024-01-15T00:00:00Z prev 2024-01-07T00:00:00Z..2024-01-08T00:00:00Z",
  "en_IN day 1 next true 2024-01-14T00:00:00Z 86400.0 back 2023-12-31T00:00:00Z..2024-01-01T00:00:00Z",
  "en_IN day 2 next true 2024-01-14T00:00:00Z 86400.0 back 2024-01-07T00:00:00Z..2024-01-08T00:00:00Z",
  "en_IN day 3 next true 2024-01-14T00:00:00Z 86400.0 back 2024-01-07T00:00:00Z..2024-01-08T00:00:00Z",
  "en_IN day 4 next true 2024-01-14T00:00:00Z 86400.0 back 2024-01-07T00:00:00Z..2024-01-08T00:00:00Z",
  "en_IN day 5 next true 2024-01-14T00:00:00Z 86400.0 back 2024-01-07T00:00:00Z..2024-01-08T00:00:00Z",
  "en_IN day 6 next true 2024-01-14T00:00:00Z 86400.0 back 2024-01-07T00:00:00Z..2024-01-08T00:00:00Z",
  "en_IN day 7 next true 2024-01-14T00:00:00Z 86400.0 back 2024-01-07T00:00:00Z..2024-01-08T00:00:00Z",
  "fr_FR weekend 17 intervals 2024-01-06T00:00:00Z..2024-01-08T00:00:00Z,nil,nil,nil,nil,nil,2024-01-13T00:00:00Z..2024-01-15T00:00:00Z",
  "fr_FR next 2024-01-13T00:00:00Z..2024-01-15T00:00:00Z prev 2024-01-06T00:00:00Z..2024-01-08T00:00:00Z",
  "fr_FR day 1 next true 2024-01-13T00:00:00Z 172800.0 back 2024-01-06T00:00:00Z..2024-01-08T00:00:00Z",
  "fr_FR day 2 next true 2024-01-13T00:00:00Z 172800.0 back 2024-01-06T00:00:00Z..2024-01-08T00:00:00Z",
  "fr_FR day 3 next true 2024-01-13T00:00:00Z 172800.0 back 2024-01-06T00:00:00Z..2024-01-08T00:00:00Z",
  "fr_FR day 4 next true 2024-01-13T00:00:00Z 172800.0 back 2024-01-06T00:00:00Z..2024-01-08T00:00:00Z",
  "fr_FR day 5 next true 2024-01-13T00:00:00Z 172800.0 back 2024-01-06T00:00:00Z..2024-01-08T00:00:00Z",
  "fr_FR day 6 next true 2024-01-13T00:00:00Z 172800.0 back 2024-01-06T00:00:00Z..2024-01-08T00:00:00Z",
  "fr_FR day 7 next true 2024-01-20T00:00:00Z 172800.0 back 2024-01-06T00:00:00Z..2024-01-08T00:00:00Z",
  "en weekend 17 intervals 2024-01-06T00:00:00Z..2024-01-08T00:00:00Z,nil,nil,nil,nil,nil,2024-01-13T00:00:00Z..2024-01-15T00:00:00Z",
  "en next 2024-01-13T00:00:00Z..2024-01-15T00:00:00Z prev 2024-01-06T00:00:00Z..2024-01-08T00:00:00Z",
  "en day 1 next true 2024-01-13T00:00:00Z 172800.0 back 2024-01-06T00:00:00Z..2024-01-08T00:00:00Z",
  "en day 2 next true 2024-01-13T00:00:00Z 172800.0 back 2024-01-06T00:00:00Z..2024-01-08T00:00:00Z",
  "en day 3 next true 2024-01-13T00:00:00Z 172800.0 back 2024-01-06T00:00:00Z..2024-01-08T00:00:00Z",
  "en day 4 next true 2024-01-13T00:00:00Z 172800.0 back 2024-01-06T00:00:00Z..2024-01-08T00:00:00Z",
  "en day 5 next true 2024-01-13T00:00:00Z 172800.0 back 2024-01-06T00:00:00Z..2024-01-08T00:00:00Z",
  "en day 6 next true 2024-01-13T00:00:00Z 172800.0 back 2024-01-06T00:00:00Z..2024-01-08T00:00:00Z",
  "en day 7 next true 2024-01-20T00:00:00Z 172800.0 back 2024-01-06T00:00:00Z..2024-01-08T00:00:00Z",
  "ar weekend 67 intervals nil,nil,nil,nil,nil,2024-01-12T00:00:00Z..2024-01-14T00:00:00Z,2024-01-12T00:00:00Z..2024-01-14T00:00:00Z",
  "ar next 2024-01-12T00:00:00Z..2024-01-14T00:00:00Z prev 2024-01-05T00:00:00Z..2024-01-07T00:00:00Z",
  "ar day 1 next true 2024-01-12T00:00:00Z 172800.0 back 2024-01-05T00:00:00Z..2024-01-07T00:00:00Z",
  "ar day 2 next true 2024-01-12T00:00:00Z 172800.0 back 2024-01-05T00:00:00Z..2024-01-07T00:00:00Z",
  "ar day 3 next true 2024-01-12T00:00:00Z 172800.0 back 2024-01-05T00:00:00Z..2024-01-07T00:00:00Z",
  "ar day 4 next true 2024-01-12T00:00:00Z 172800.0 back 2024-01-05T00:00:00Z..2024-01-07T00:00:00Z",
  "ar day 5 next true 2024-01-12T00:00:00Z 172800.0 back 2024-01-05T00:00:00Z..2024-01-07T00:00:00Z",
  "ar day 6 next true 2024-01-19T00:00:00Z 172800.0 back 2024-01-05T00:00:00Z..2024-01-07T00:00:00Z",
  "ar day 7 next true 2024-01-19T00:00:00Z 172800.0 back 2024-01-12T00:00:00Z..2024-01-14T00:00:00Z",
  "match 2024-02-01T09:00:00Z 2024-02-02T09:00:00Z 2024-02-03T09:00:00Z 2024-02-04T09:00:00Z 2024-02-05T09:00:00Z 2024-02-06T09:00:00Z",
  "match range 2024-02-01T09:00:00Z",
  "match minute 2024-01-31T09:30:00Z 2024-01-31T10:30:00Z 2024-01-31T11:30:00Z 2024-01-31T12:30:00Z 2024-01-31T13:30:00Z 2024-01-31T14:30:00Z",
  "match weekday 2024-02-05T00:00:00Z 2024-02-12T00:00:00Z 2024-02-19T00:00:00Z 2024-02-26T00:00:00Z 2024-03-04T00:00:00Z 2024-03-11T00:00:00Z",
  "match 29 feb strict 2024-02-29T00:00:00Z 2028-02-29T00:00:00Z 2032-02-29T00:00:00Z",
  "match 29 feb next 2024-02-29T00:00:00Z 2025-03-01T00:00:00Z 2026-03-01T00:00:00Z",
  "match back 2024-01-31T00:00:00Z 2024-01-30T00:00:00Z 2024-01-29T00:00:00Z 2024-01-28T00:00:00Z 2024-01-27T00:00:00Z 2024-01-26T00:00:00Z",
  "add 2024-02-29T09:00:00Z 2024-03-31T09:00:00Z 2024-04-30T09:00:00Z 2024-05-31T09:00:00Z 2024-06-30T09:00:00Z 2024-07-31T09:00:00Z",
  "add 2 range 2024-02-02T09:00:00Z 2024-02-04T09:00:00Z",
  "add wrap 2024-01-01T09:00:00Z 2024-01-02T09:00:00Z 2024-01-03T09:00:00Z 2024-01-04T09:00:00Z 2024-01-05T09:00:00Z 2024-01-06T09:00:00Z",
  "add comps 2024-03-01T09:00:00Z 2024-04-02T09:00:00Z 2024-05-03T09:00:00Z 2024-06-04T09:00:00Z 2024-07-05T09:00:00Z 2024-08-06T09:00:00Z",
  "add neg 2024-01-30T09:00:00Z 2024-01-29T09:00:00Z 2024-01-28T09:00:00Z",
  "add hours 2024-01-31T19:00:00Z 2024-02-01T05:00:00Z 2024-02-01T15:00:00Z 2024-02-02T01:00:00Z 2024-02-02T11:00:00Z 2024-02-02T21:00:00Z",
  "add years 2025-02-28T00:00:00Z 2026-02-28T00:00:00Z 2027-02-28T00:00:00Z 2028-02-29T00:00:00Z 2029-02-28T00:00:00Z",
  "add week 2024-02-07T09:00:00Z 2024-02-14T09:00:00Z 2024-02-21T09:00:00Z",
  "wrap month 3: 2024-02-29T23:50:45Z plain 2025-02-28T23:50:45Z",
  "wrap month -13: 2024-10-30T23:50:45Z plain 2023-10-30T23:50:45Z",
  "wrap day 1: 2024-11-01T23:50:45Z plain 2024-12-01T23:50:45Z",
  "wrap day -31: 2024-11-29T23:50:45Z plain 2024-10-30T23:50:45Z",
  "wrap hour 2: 2024-11-30T01:50:45Z plain 2024-12-01T01:50:45Z",
  "wrap minute 15: 2024-11-30T23:05:45Z plain 2024-12-01T00:05:45Z",
  "wrap second 20: 2024-11-30T23:50:05Z plain 2024-11-30T23:51:05Z",
  "wrap weekday 3: 2024-11-26T23:50:45Z plain 2024-12-03T23:50:45Z",
  "wrap weekday -1: 2024-11-29T23:50:45Z plain 2024-11-29T23:50:45Z",
  "wrap year 1 month 3: 2025-02-28T23:50:45Z plain 2026-02-28T23:50:45Z",
  "wrap weekOfMonth 1: 2024-11-02T23:50:45Z plain 2024-12-07T23:50:45Z",
  "wrap weekOfYear 5: 2024-01-06T23:50:45Z plain 2025-01-04T23:50:45Z",
  "wrap day 1 hour 1: 2024-11-01T00:50:45Z plain 2024-12-02T00:50:45Z",
  "rolls 2024-1-2: -1: 2024-01-30T08:00:00Z/2024-12-24T08:00:00Z 1: 2024-01-09T08:00:00Z/2024-01-09T08:00:00Z 2: 2024-01-16T08:00:00Z/2024-01-16T08:00:00Z 30: 2024-01-02T08:00:00Z/2024-07-30T08:00:00Z -60: 2024-01-02T08:00:00Z/2023-11-07T08:00:00Z",
  "rolls 2023-12-31: -1: 2023-12-24T08:00:00Z/2024-12-22T08:00:00Z 1: 2023-12-01T08:00:00Z/2024-01-07T08:00:00Z 2: 2023-12-03T08:00:00Z/2024-01-14T08:00:00Z 30: 2023-12-31T08:00:00Z/2024-07-28T08:00:00Z -60: 2023-12-31T08:00:00Z/2023-11-05T08:00:00Z",
  "rolls 2024-3-31: -1: 2024-03-24T08:00:00Z/2024-03-24T08:00:00Z 1: 2024-03-01T08:00:00Z/2024-04-07T08:00:00Z 2: 2024-03-03T08:00:00Z/2024-04-14T08:00:00Z 30: 2024-03-31T08:00:00Z/2024-10-27T08:00:00Z -60: 2024-03-31T08:00:00Z/2024-02-04T08:00:00Z",
  "rolls 2021-1-1: -1: 2021-01-31T08:00:00Z/2021-12-24T08:00:00Z 1: 2021-01-08T08:00:00Z/2021-01-08T08:00:00Z 2: 2021-01-15T08:00:00Z/2021-01-15T08:00:00Z 30: 2021-01-01T08:00:00Z/2021-07-30T08:00:00Z -60: 2021-01-01T08:00:00Z/2020-11-06T08:00:00Z",
]


@_silgen_name("swl_calseq_all") public func calseqAll() -> Int {
  let got = calseqCases()
  if got.count != expected_calseq.count {
    print("calseq: \(got.count) cases, \(expected_calseq.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_calseq).enumerated() where g != e {
    print("calseq case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
