// Date.ISO8601FormatStyle: separators, fractional seconds, time zones,\ndate-only, time-only and week fields, formatting and parsing (expected from\nswift-foundation).
import Foundation

func isobehaviourCases() -> [String] {
  var out: [String] = []
  let dates = [Date(timeIntervalSince1970: 0), Date(timeIntervalSince1970: 1_700_000_000.123456), Date(timeIntervalSince1970: -86_400.5),
               Date(timeIntervalSince1970: 4_102_444_800)]
  let utc = TimeZone(identifier: "UTC")!, tokyo = TimeZone(identifier: "Asia/Tokyo")!, ny = TimeZone(identifier: "America/New_York")!
  let styles: [(String, Date.ISO8601FormatStyle)] = [
    ("default", .init()),
    ("app", .init(dateSeparator: .dash, dateTimeSeparator: .standard, timeSeparator: .colon, timeZoneSeparator: .omitted,
                  includingFractionalSeconds: true, timeZone: utc)),
    ("fraction", .init(includingFractionalSeconds: true)),
    ("tokyo", .init(timeZone: tokyo)),
    ("ny-colon", .init(timeZoneSeparator: .colon, timeZone: ny)),
    ("omit", .init(dateSeparator: .omitted, dateTimeSeparator: .space, timeSeparator: .omitted, timeZoneSeparator: .omitted, timeZone: tokyo)),
    ("date only", Date.ISO8601FormatStyle().year().month().day()),
    ("time only", Date.ISO8601FormatStyle().time(includingFractionalSeconds: true)),
    ("week", Date.ISO8601FormatStyle().year().weekOfYear().day()),
  ]
  for (name, st) in styles {
    for d in dates {
      let s = st.format(d)
      let back = (try? st.parse(s)).map { String(format: "%.3f", $0.timeIntervalSince1970) } ?? "fail"
      out.append("\(name): \(s) -> \(back)")
    }
  }
  let parser = Date.ISO8601FormatStyle(dateSeparator: .dash, dateTimeSeparator: .standard, timeSeparator: .colon,
                                       timeZoneSeparator: .omitted, includingFractionalSeconds: true, timeZone: utc)
  for s in ["2023-11-14T22:13:20.123Z", "2023-11-14T22:13:20.1Z", "2023-11-14T22:13:20Z", "2023-11-14T22:13:20.123+0100",
            "2023-11-14T22:13:20.123+01:00", "2023-11-14 22:13:20.123Z", "2023-11-14T22:13:20.123456789Z", "garbage"] {
    out.append("parse \(s): \((try? parser.parse(s)).map { String(format: "%.6f", $0.timeIntervalSince1970) } ?? "fail")")
  }
  let plain = Date.ISO8601FormatStyle()
  for s in ["2023-11-14T22:13:20Z", "2023-11-14T22:13:20.5Z", "2023-11-14T22:13:20+05:30", "20231114T221320Z"] {
    out.append("plain \(s): \((try? plain.parse(s)).map { String(format: "%.3f", $0.timeIntervalSince1970) } ?? "fail")")
  }
  out.append(Date(timeIntervalSince1970: 1_700_000_000).formatted(.iso8601))
  return out
}

let expected_isobehaviour: [String] = [
  "default: 1970-01-01T00:00:00Z -> 0.000",
  "default: 2023-11-14T22:13:20Z -> 1700000000.000",
  "default: 1969-12-30T23:59:59Z -> -86401.000",
  "default: 2100-01-01T00:00:00Z -> 4102444800.000",
  "app: 1970-01-01T00:00:00.000Z -> 0.000",
  "app: 2023-11-14T22:13:20.123Z -> 1700000000.123",
  "app: 1969-12-30T23:59:59.500Z -> -86400.500",
  "app: 2100-01-01T00:00:00.000Z -> 4102444800.000",
  "fraction: 1970-01-01T00:00:00.000Z -> 0.000",
  "fraction: 2023-11-14T22:13:20.123Z -> 1700000000.123",
  "fraction: 1969-12-30T23:59:59.500Z -> -86400.500",
  "fraction: 2100-01-01T00:00:00.000Z -> 4102444800.000",
  "tokyo: 1970-01-01T09:00:00+0900 -> 0.000",
  "tokyo: 2023-11-15T07:13:20+0900 -> 1700000000.000",
  "tokyo: 1969-12-31T08:59:59+0900 -> -86401.000",
  "tokyo: 2100-01-01T09:00:00+0900 -> 4102444800.000",
  "ny-colon: 1969-12-31T19:00:00-05:00 -> 0.000",
  "ny-colon: 2023-11-14T17:13:20-05:00 -> 1700000000.000",
  "ny-colon: 1969-12-30T18:59:59-05:00 -> -86401.000",
  "ny-colon: 2099-12-31T19:00:00-05:00 -> 4102444800.000",
  "omit: 19700101 090000+0900 -> 0.000",
  "omit: 20231115 071320+0900 -> 1700000000.000",
  "omit: 19691231 085959+0900 -> -86401.000",
  "omit: 21000101 090000+0900 -> 4102444800.000",
  "date only: 1970-01-01 -> 0.000",
  "date only: 2023-11-14 -> 1699920000.000",
  "date only: 1969-12-30 -> -172800.000",
  "date only: 2100-01-01 -> 4102444800.000",
  "time only: 00:00:00.000 -> 0.000",
  "time only: 22:13:20.123 -> 80000.123",
  "time only: 23:59:59.500 -> 86399.500",
  "time only: 00:00:00.000 -> 0.000",
  "week: 1970-W01-04 -> 0.000",
  "week: 2023-W46-02 -> 1699920000.000",
  "week: 1970-W01-02 -> -172800.000",
  "week: 2099-W53-05 -> 4102444800.000",
  "parse 2023-11-14T22:13:20.123Z: 1700000000.123000",
  "parse 2023-11-14T22:13:20.1Z: 1700000000.100000",
  "parse 2023-11-14T22:13:20Z: 1700000000.000000",
  "parse 2023-11-14T22:13:20.123+0100: 1699996400.123000",
  "parse 2023-11-14T22:13:20.123+01:00: 1699996400.123000",
  "parse 2023-11-14 22:13:20.123Z: fail",
  "parse 2023-11-14T22:13:20.123456789Z: 1700000000.123457",
  "parse garbage: fail",
  "plain 2023-11-14T22:13:20Z: 1700000000.000",
  "plain 2023-11-14T22:13:20.5Z: 1700000000.500",
  "plain 2023-11-14T22:13:20+05:30: 1699980200.000",
  "plain 20231114T221320Z: fail",
  "2023-11-14T22:13:20Z",
]


@_silgen_name("swl_isobehaviour_all") public func isobehaviourAll() -> Int {
  let got = isobehaviourCases()
  if got.count != expected_isobehaviour.count {
    print("isobehaviour: \(got.count) cases, \(expected_isobehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_isobehaviour).enumerated() where g != e {
    print("isobehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
