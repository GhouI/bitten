// String(format:) differential test: integer, float and string conversions, flags,
// widths, star arguments, positional arguments, locale separators. Expected
// values from Swift 6.3 with swift-foundation; cases whose Linux output differs
// from macOS (%p, %'d, widths on %@, locale scientific notation) are left out.
import Foundation

func sfbCases() -> [String] {
  var r: [String] = []
  r.append(String(format: "%ld %lld %lu %llu %hd %hhd", Int.max, Int64.min, UInt.max, UInt64.max, Int16(-3), Int8(7)))
  r.append(String(format: "%i %u %o %x %X %#x %#o", -7, 7, 64, 255, 255, 255, 8))
  r.append(String(format: "%f|%.2f|%8.3f|%-8.1f|%08.2f|%+.1f", 3.14159, 3.14159, 3.14159, 3.14159, -3.14159, 2.0))
  r.append(String(format: "%e|%.3e|%E|%g|%G|%.3g|%g", 12345.678, 12345.678, 0.000123, 0.0001, 1e20, 3.14159, 100000.0))
  r.append(String(format: "%a", 1.0))
  r.append("cstr".withCString { String(format: "%s", $0) })
  r.append(String(format: "%c%c", 65, 66))
  r.append(String(format: "%C", 0x263A))
  r.append(String(format: "100%%"))
  r.append(String(format: "%*d|%-*d|%.*f", 6, 42, 6, 42, 2, 3.14159))
  r.append(String(format: "%2$@ %1$@", "world", "hello"))
  r.append(String(format: "%1$d %1$d %2$.1f", 3, 2.5))
  r.append(String(format: "%f %f %f", Double.infinity, -Double.infinity, Double.nan))
  r.append(String(format: "%d%%", 50))
  r.append(String(format: "%.0f %.0f %.0f %.0f", 0.5, 1.5, 2.5, -0.5))
  r.append(String(format: "%02d:%02d:%02d", 1, 2, 3))
  r.append(String(format: "%.1f KB", Float(1.25)))
  r.append(String(format: "%5.1f%%", 99.44))
  r.append(String(format: "%@", "é unicode ✓"))
  r.append("ab".withCString { String(format: "[%-6s]", $0) })
  r.append(String(format: "%3$@-%1$@-%2$@", "a", "b", "c"))
  r.append(String(format: "%.2f|%d", locale: Locale(identifier: "de_DE"), 1234.5, 1234567))
  r.append(String(format: "%.1f|%5d|%ld", locale: Locale(identifier: "fr_FR"), -9876.25, 12, 1000))
  r.append(String(format: "%.2f", locale: nil, 1234.5))
  r.append(String(format: "%ld items", locale: Locale(identifier: "en_US"), 1234))
  r.append(String(format: "%.10g", 0.1 + 0.2))
  r.append(String(format: "%g %g %g", 1e-5, 123456.0, 1234567.0))
  r.append(String(format: "%#.3g %#x", 1.0, 0))
  return r
}

let expected_sfbehaviour: [String] = [
  "9223372036854775807 -9223372036854775808 18446744073709551615 18446744073709551615 -3 7",
  "-7 7 100 ff FF 0xff 010",
  "3.141590|3.14|   3.142|3.1     |-0003.14|+2.0",
  "1.234568e+04|1.235e+04|1.230000E-04|0.0001|1E+20|3.14|100000",
  "0x1p+0",
  "cstr",
  "AB",
  "☺",
  "100%",
  "    42|42    |3.14",
  "hello world",
  "3 3 2.5",
  "inf -inf nan",
  "50%",
  "0 2 2 -0",
  "01:02:03",
  "1.2 KB",
  " 99.4%",
  "é unicode ✓",
  "[ab    ]",
  "c-a-b",
  "1.234,50|1.234.567",
  "-9 876,2|   12|1 000",
  "1234.50",
  "1,234 items",
  "0.3",
  "1e-05 123456 1.23457e+06",
  "1.00 0",
]


@_silgen_name("swl_sfbehaviour_all") public func sfbehaviourAll() -> Int {
  let got = sfbCases()
  if got.count != expected_sfbehaviour.count {
    print("sfbehaviour: \(got.count) cases, \(expected_sfbehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_sfbehaviour).enumerated() where g != e {
    print("sfbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
