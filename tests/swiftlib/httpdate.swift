// Date.HTTPFormatStyle (RFC 9110 section 5.6.7): IMF-fixdate out; the three
// HTTP date forms in, matched exactly, with the day name checked against
// the date. (The Linux toolchain has no HTTPFormatStyle, so the expected
// values are the RFC's examples and dates worked out by hand.)
import Foundation

@_silgen_name("swl_httpdate_all") public func httpdateAll() -> Int {
  var bad = 0
  func check(_ got: String, _ want: String, _ what: String) {
    if got != want { print("httpdate \(what): \(got.debugDescription), want \(want.debugDescription)"); bad += 1 }
  }
  let rfc = Date(timeIntervalSince1970: 784_111_777)   // 1994-11-06 08:49:37 GMT, a Sunday
  check(rfc.formatted(.http), "Sun, 06 Nov 1994 08:49:37 GMT", "format rfc")
  check(Date(timeIntervalSince1970: 1_700_000_000.75).formatted(.http), "Tue, 14 Nov 2023 22:13:20 GMT", "format fraction")
  check(Date(timeIntervalSince1970: 0).formatted(.http), "Thu, 01 Jan 1970 00:00:00 GMT", "format epoch")
  check(Date(timeIntervalSince1970: 951_782_400).formatted(.http), "Tue, 29 Feb 2000 00:00:00 GMT", "format leap day")
  check(Date(timeIntervalSince1970: -1).formatted(.http), "Wed, 31 Dec 1969 23:59:59 GMT", "format before epoch")
  check(Date.HTTPFormatStyle().format(rfc), "Sun, 06 Nov 1994 08:49:37 GMT", "format style")

  let parses: [(String, Double?)] = [
    ("Sun, 06 Nov 1994 08:49:37 GMT", 784_111_777),
    ("Sunday, 06-Nov-94 08:49:37 GMT", 784_111_777),
    ("Sun Nov  6 08:49:37 1994", 784_111_777),
    ("Tue, 14 Nov 2023 22:13:20 GMT", 1_700_000_000),
    ("Tue, 29 Feb 2000 00:00:00 GMT", 951_782_400),
    ("Mon, 06 Nov 1994 08:49:37 GMT", nil),     // wrong day name
    ("sun, 06 Nov 1994 08:49:37 GMT", nil),     // names are case-sensitive
    ("Sun, 6 Nov 1994 08:49:37 GMT", nil),      // the day has two digits
    ("Sun, 06 Nov 1994 08:49:37 +0000", nil),   // only GMT
    ("Sun, 06 Nov 1994 08:49:37 GMT ", nil),    // nothing after
    ("06 Nov 1994 08:49:37 GMT", nil),          // the day name is required
    ("Wed, 30 Feb 2000 00:00:00 GMT", nil),     // no such day
    ("Sun, 06 Nov 1994 24:00:00 GMT", nil),
    ("Sun Nov 06 08:49:37 1994", 784_111_777),  // asctime with a zero
    ("", nil),
  ]
  for (text, want) in parses {
    let got = try? Date.HTTPFormatStyle().parse(text)
    check(got.map { "\($0.timeIntervalSince1970)" } ?? "nil", want.map { "\($0)" } ?? "nil", "parse \(text.debugDescription)")
  }
  check((try? Date("Sun, 06 Nov 1994 08:49:37 GMT", strategy: .http)).map { "\($0.timeIntervalSince1970)" } ?? "nil",
        "784111777.0", "Date(_:strategy: .http)")
  let style = Date.HTTPFormatStyle()
  check("\(style == Date.HTTPFormatStyle())", "true", "equatable")
  if let data = try? JSONEncoder().encode(style), (try? JSONDecoder().decode(Date.HTTPFormatStyle.self, from: data)) != nil {} else {
    check("codable failed", "", "codable")
  }
  return bad
}
