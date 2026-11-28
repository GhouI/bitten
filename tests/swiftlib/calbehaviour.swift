// Calendar arithmetic across daylight-saving changes, components between
// dates, ordinality, matching and enumeration, time zones, DateComponents
// and DateInterval; JSONSerialization; binary property lists; Data, against
// the Linux toolchain's Foundation (expected strings made by running the
// same cases there; time-zone abbreviations and bridged class names, which
// differ between the platforms, are left out).
import Foundation

struct BP: Codable { var n: Int; var s: String; var d: Double; var a: [Bool] }

func calendarCases() -> [String] {
  var out: [String] = []
  func add(_ s: String) { out.append(s) }
  var cal = Calendar(identifier: .gregorian)
  let ny = TimeZone(identifier: "America/New_York")!
  cal.timeZone = ny
  // DST: 2024-03-10 02:00 local jumps to 03:00; 2024-11-03 01:00 repeats
  let beforeSpring = cal.date(from: DateComponents(year: 2024, month: 3, day: 9, hour: 12))!
  let plusDay = cal.date(byAdding: .day, value: 1, to: beforeSpring)!
  add("spring +1 day \(plusDay.timeIntervalSince(beforeSpring)) \(cal.component(.hour, from: plusDay))")
  let plus24h = cal.date(byAdding: .hour, value: 24, to: beforeSpring)!
  add("spring +24h hour \(cal.component(.hour, from: plus24h))")
  add("offsets \(ny.secondsFromGMT(for: beforeSpring)) \(ny.secondsFromGMT(for: plusDay)) \(ny.isDaylightSavingTime(for: plusDay))")
  add("transition \(ny.nextDaylightSavingTimeTransition(after: beforeSpring)!.timeIntervalSince1970)")
  let gap = cal.date(from: DateComponents(year: 2024, month: 3, day: 10, hour: 2, minute: 30))!
  add("gap time \(cal.component(.hour, from: gap)):\(cal.component(.minute, from: gap))")
  // components between
  let a = cal.date(from: DateComponents(year: 2024, month: 1, day: 31))!
  let b = cal.date(from: DateComponents(year: 2024, month: 3, day: 1, hour: 5))!
  let diff = cal.dateComponents([.month, .day, .hour], from: a, to: b)
  add("between \(diff.month!) \(diff.day!) \(diff.hour!)")
  add("end of month \(cal.dateComponents([.month, .day], from: cal.date(byAdding: .month, value: 1, to: a)!).description)")
  // ordinality and ranges
  let d = cal.date(from: DateComponents(year: 2024, month: 2, day: 29))!
  add("ordinality \(cal.ordinality(of: .day, in: .year, for: d)!) \(cal.ordinality(of: .weekday, in: .weekOfYear, for: d)!) \(cal.range(of: .day, in: .month, for: d)!)")
  add("weekday \(cal.component(.weekday, from: d)) weekOfYear \(cal.component(.weekOfYear, from: d)) quarter \(cal.component(.quarter, from: d))")
  var iso = Calendar(identifier: .iso8601); iso.timeZone = TimeZone(identifier: "UTC")!
  add("iso week \(iso.component(.weekOfYear, from: d)) firstWeekday \(iso.firstWeekday) \(cal.firstWeekday)")
  // matching
  let next = cal.nextDate(after: d, matching: DateComponents(hour: 9, minute: 30), matchingPolicy: .nextTime)!
  add("next 9:30 \(cal.dateComponents([.month, .day, .hour, .minute], from: next).description)")
  let nextMonday = cal.nextDate(after: d, matching: DateComponents(weekday: 2), matchingPolicy: .nextTime)!
  add("next monday \(cal.component(.day, from: nextMonday)) \(cal.component(.month, from: nextMonday))")
  var count = 0
  cal.enumerateDates(startingAfter: d, matching: DateComponents(day: 1), matchingPolicy: .nextTime) { _, _, stop in
    count += 1; if count == 3 { stop = true }
  }
  add("enumerated \(count)")
  add("startOfDay \(cal.startOfDay(for: plusDay).timeIntervalSince1970) isWeekend \(cal.isDateInWeekend(d))")
  add("dateInterval \(cal.dateInterval(of: .month, for: d)!.duration / 86400)")
  add("same day \(cal.isDate(a, inSameDayAs: cal.date(byAdding: .hour, value: 3, to: a)!)) compare \(cal.compare(a, to: b, toGranularity: .month).rawValue)")
  // time zones
  add("tz \(ny.identifier) \(TimeZone(secondsFromGMT: 19800)!.identifier) \(TimeZone(abbreviation: "PST")?.identifier ?? "nil")")
  let tokyo = TimeZone(identifier: "Asia/Tokyo")!
  add("tokyo \(tokyo.secondsFromGMT(for: beforeSpring)) dst \(tokyo.isDaylightSavingTime(for: beforeSpring))")
  // DateComponents and intervals
  var dc = DateComponents(year: 2024, month: 13, day: 1)
  add("valid \(dc.isValidDate(in: cal)) \(String(describing: cal.date(from: dc).map { cal.component(.month, from: $0) }))")
  dc = DateComponents(calendar: cal, year: 2024, month: 2, day: 30)
  add("feb30 \(dc.isValidDate) \(String(describing: dc.date.map { cal.component(.day, from: $0) }))")
  let interval = DateInterval(start: a, end: b)
  add("interval \(interval.duration / 3600) contains \(interval.contains(d)) intersects \(interval.intersects(DateInterval(start: b, duration: 10)))")
  // JSONSerialization
  let obj: [String: Any] = ["b": [1, 2.5, true, NSNull()], "a": "x\"y", "c": ["k": 1]]
  add(String(decoding: try! JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]), as: UTF8.self))
  add(String(decoding: try! JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys, .prettyPrinted]), as: UTF8.self))
  let parsed = try! JSONSerialization.jsonObject(with: Data(#"{"n":1,"f":1.5,"t":true,"z":null,"s":"é","l":[1,"2"]}"#.utf8)) as! [String: Any]
  add(parsed.keys.sorted().joined(separator: " "))
  add("\((parsed["n"] as! NSNumber).intValue) \((parsed["f"] as! NSNumber).doubleValue) \((parsed["t"] as! NSNumber).boolValue) \(parsed["z"] is NSNull) \(parsed["s"] as! String)")
  add("fragments \(String(describing: try? JSONSerialization.jsonObject(with: Data("42".utf8), options: .fragmentsAllowed)))")
  add("valid \(JSONSerialization.isValidJSONObject(obj)) \(JSONSerialization.isValidJSONObject(["x": Date()]))")
  // binary property list round trip
  let pe = PropertyListEncoder(); pe.outputFormat = .binary
  let bin = try! pe.encode(BP(n: 3, s: "s", d: 0.5, a: [true]))
  add("bplist \(bin.prefix(8).map { String(format: "%02x", $0) }.joined()) \(bin.count)")
  let back = try! PropertyListDecoder().decode(BP.self, from: bin)
  add("bplist back \(back.n) \(back.s) \(back.d) \(back.a)")
  var fmt = PropertyListSerialization.PropertyListFormat.xml
  _ = try! PropertyListSerialization.propertyList(from: bin, options: [], format: &fmt)
  add("format \(fmt == .binary)")
  // Data
  let data = Data((0..<60).map { UInt8($0) })
  add(data.base64EncodedString(options: [.lineLength64Characters]).replacingOccurrences(of: "\r\n", with: "|"))
  add(String(describing: Data(base64Encoded: "AAEC\n", options: .ignoreUnknownCharacters)?.count))
  add("\(data[10..<20].count) \(data.firstIndex(of: 30)!) \(Data([1, 2, 3]).reversed()) \(Data(repeating: 7, count: 3).map { $0 })")
  return out
}

let expectedCalendar: [String] = [
  "spring +1 day 82800.0 12",
  "spring +24h hour 13",
  "offsets -18000 -14400 true",
  "transition 1710054000.0",
  "gap time 3:30",
  "between 1 1 5",
  "end of month month: 2 day: 29 isLeapMonth: false ",
  "ordinality 60 5 1..<30",
  "weekday 5 weekOfYear 9 quarter 1",
  "iso week 9 firstWeekday 2 1",
  "next 9:30 month: 2 day: 29 hour: 9 minute: 30 isLeapMonth: false ",
  "next monday 4 3",
  "enumerated 3",
  "startOfDay 1710046800.0 isWeekend false",
  "dateInterval 29.0",
  "same day true compare -1",
  "tz America/New_York GMT+0530 America/Los_Angeles",
  "tokyo 32400 dst false",
  "valid false Optional(1)",
  "feb30 false Optional(1)",
  "interval 725.0 contains true intersects true",
  "{\"a\":\"x\\\"y\",\"b\":[1,2.5,true,null],\"c\":{\"k\":1}}",
  "{\n  \"a\" : \"x\\\"y\",\n  \"b\" : [\n    1,\n    2.5,\n    true,\n    null\n  ],\n  \"c\" : {\n    \"k\" : 1\n  }\n}",
  "f l n s t z",
  "1 1.5 true true é",
  "fragments Optional(42)",
  "valid true false",
  "bplist 62706c6973743030 80",
  "bplist back 3 s 0.5 [true]",
  "format true",
  "AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8gISIjJCUmJygpKissLS4v|MDEyMzQ1Njc4OTo7",
  "Optional(3)",
  "10 30 ReversedCollection<Data>(_base: 3 bytes) [7, 7, 7]",
]

@_silgen_name("swl_calbehaviour_all") public func calendarAll() -> Int {
  let got = calendarCases()
  if got.count != expectedCalendar.count {
    print("calbehaviour: \(got.count) cases, \(expectedCalendar.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expectedCalendar).enumerated() where g != e {
    print("calbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
