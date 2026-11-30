#!/usr/bin/env python3
"""Generates frameworks/Foundation/swift/ListCompactLocales.swift: per-locale
list joins, compact number names and exponent symbols (and, for
NSListFormatter, frameworks/Foundation/NSListLocales.h: the standard "and"
joins), read from the Linux
Swift toolchain's Foundation (ICU's CLDR data) on this machine.

    tools/gen-list-compact-locales.py [SWIFTC]   (default /opt/swift/usr/bin/swiftc)

Per locale:
- list separators for "and" and "or" lists in the standard, short and narrow
  widths: between two items, and between the first two, middle and last two
  of a longer list (", " / " and "; "、" / "和");
- the compact name of each magnitude from 10^3 to 10^18: the power of ten
  its number is counted in ("12K": 3; "1.2万": 4; none: 0) and its pattern
  for a shown 1 and for other numbers ("{0}K", "{0} тыс.", "{0}万");
- the exponent symbol of scientific notation ("E", "×10^").
(Items of the other writing direction are isolated, and Spanish and Hebrew
change their conjunction by the next item, in code: see _listJoin.)
"""
import json, os, subprocess, sys, tempfile

LOCALES = ["en_US", "en_GB", "en_AU", "en_CA", "en_IN", "de_DE", "de_AT", "de_CH", "fr_FR", "fr_CA", "fr_CH", "es_ES",
           "es_MX", "it_IT", "pt_BR", "pt_PT", "nl_NL", "ja_JP", "zh_CN", "zh_TW", "zh_HK", "ko_KR", "ru_RU", "uk_UA",
           "sv_SE", "nb_NO", "da_DK", "fi_FI", "pl_PL", "cs_CZ", "tr_TR", "el_GR", "he_IL", "hi_IN", "th_TH", "vi_VN",
           "id_ID", "hu_HU", "ro_RO"]

SWIFT = r'''
import Foundation
let marks = ["\u{E000}", "\u{E001}", "\u{E002}", "\u{E003}"]
func between(_ s: String, _ a: String, _ b: String) -> String {
  let r1 = s.range(of: a)!, r2 = s.range(of: b)!
  return String(s[r1.upperBound..<r2.lowerBound])
}
var all: [[String: Any]] = []
for id in CommandLine.arguments.dropFirst() {
  let l = Locale(identifier: id)
  var lists: [String] = []
  for type in [ListFormatStyle<StringStyle, [String]>.ListType.and, .or] {
    for width in [ListFormatStyle<StringStyle, [String]>.Width.standard, .short, .narrow] {
      var st = ListFormatStyle<StringStyle, [String]>.list(type: type, width: width); st.locale = l
      // items of the other writing direction come isolated ("\u{2068}A\u{2069}")
      func unwrap(_ t: String) -> String {
        var t = t
        for m in marks { t = t.replacingOccurrences(of: "\u{2068}" + m + "\u{2069}", with: m) }
        return t
      }
      let two = unwrap(Array(marks.prefix(2)).formatted(st)), four = unwrap(marks.formatted(st))
      guard two.hasPrefix(marks[0]), two.hasSuffix(marks[1]), four.hasPrefix(marks[0]), four.hasSuffix(marks[3]) else {
        fatalError("list pattern with text around it in \(id)")
      }
      lists += [between(two, marks[0], marks[1]), between(four, marks[0], marks[1]), between(four, marks[1], marks[2]),
                between(four, marks[2], marks[3])]
    }
  }
  var divisors: [Int] = [], one: [String] = [], other: [String] = []
  func parse(_ text: String) -> (Int, String) {
    // the shown number's digits, as a pattern around {0}
    let digits = text.unicodeScalars.filter { ("0"..."9").contains($0) }
    guard let first = text.firstIndex(where: { $0.isASCII && $0.isNumber }), let last = text.lastIndex(where: { $0.isASCII && $0.isNumber }) else {
      fatalError("no digits in \(text)")
    }
    return (digits.count, text.replacingCharacters(in: first...last, with: "{0}"))
  }
  for k in 3...18 {
    var p: Int64 = 1; for _ in 0..<k { p *= 10 }
    let (n1, a1) = parse(p.formatted(.number.notation(.compactName).locale(l)))
    let (_, a2) = parse((2 * p).formatted(.number.notation(.compactName).locale(l)))
    divisors.append(n1 == k + 1 ? 0 : k - (n1 - 1))
    one.append(a1)
    other.append(a2)
  }
  let sci = 1e-4.formatted(.number.notation(.scientific).locale(l))
  // "1E-4", "1×10^−4": the symbol between the mantissa and the exponent's sign
  let minus = NumberFormatter().minusSign!
  var exp = String(sci.dropFirst())
  let f = NumberFormatter(); f.locale = l
  for m in [f.minusSign!, minus, "-"] { if let r = exp.range(of: m + "4") { exp = String(exp[..<r.lowerBound]); break } }
  all.append(["id": id, "lists": lists, "divisors": divisors, "one": one, "other": other, "exponent": exp])
}
print(String(data: try! JSONSerialization.data(withJSONObject: all, options: [.sortedKeys]), encoding: .utf8)!)
'''


def swift_string(s):
    out = '"'
    for ch in s:
        if ch in '"\\':
            out += "\\" + ch
        elif ord(ch) < 0x20 or ord(ch) > 0x7E:
            out += "\\u{%X}" % ord(ch)
        else:
            out += ch
    return out + '"'


def c_string(s):
    out = '"'
    for b in s.encode("utf-8"):
        if b in (0x22, 0x5C):
            out += "\\" + chr(b)
        elif 0x20 <= b < 0x7F:
            out += chr(b)
        else:
            out += '\\x%02X""' % b
    return out + '"'


def arr(xs):
    return "[" + ", ".join(swift_string(x) for x in xs) + "]"


def main():
    swiftc = sys.argv[1] if len(sys.argv) > 1 else "/opt/swift/usr/bin/swiftc"
    with tempfile.TemporaryDirectory() as d:
        src = os.path.join(d, "dump.swift")
        open(src, "w").write(SWIFT)
        exe = os.path.join(d, "dump")
        subprocess.run([swiftc, "-O", src, "-o", exe], check=True)
        rows = json.loads(subprocess.run([exe] + LOCALES, check=True, capture_output=True, text=True).stdout)
    lines = ["// Generated by tools/gen-list-compact-locales.py from the Linux Swift",
             "// toolchain's Foundation (ICU's CLDR data); edit that, not this.",
             "",
             "internal struct _ListCompactLocale {",
             "  let id: String",
             "  /// [and, or] x [standard, short, narrow] x [two, start, middle, end]",
             "  let lists: [String]",
             "  /// for 10^3 ... 10^18: the power of ten counted in (0: not compacted),",
             "  /// and the pattern for a shown 1 and for other numbers",
             "  let divisors: [Int]",
             "  let one: [String]",
             "  let other: [String]",
             "  let exponent: String",
             "}",
             "",
             "internal let _listCompactLocales: [_ListCompactLocale] = ["]
    for r in rows:
        lines.append("  _ListCompactLocale(id: %s," % swift_string(r["id"]))
        lines.append("    lists: %s," % arr(r["lists"]))
        lines.append("    divisors: [%s]," % ", ".join(str(x) for x in r["divisors"]))
        lines.append("    one: %s," % arr(r["one"]))
        lines.append("    other: %s," % arr(r["other"]))
        lines.append("    exponent: %s)," % swift_string(r["exponent"]))
    lines.append("]")
    out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "frameworks", "Foundation", "swift",
                       "ListCompactLocales.swift")
    open(out, "w").write("\n".join(lines) + "\n")
    # NSListFormatter's joins: the standard "and" list
    c = ["/* Generated by tools/gen-list-compact-locales.py from the Linux Swift",
         " * toolchain's Foundation (ICU's CLDR data); edit that, not this. The",
         " * standard \"and\" list joins of each locale for NSListFormatter. */",
         "typedef struct {",
         "    const char *id, *two, *start, *middle, *end;",
         "} ListLocaleRow;",
         "",
         "static const ListLocaleRow list_locale_rows[] = {"]
    for r in rows:
        c.append("    {%s}," % ", ".join(c_string(x) for x in [r["id"]] + r["lists"][:4]))
    c.append("};")
    open(os.path.join(os.path.dirname(out), "..", "NSListLocales.h"), "w").write("\n".join(c) + "\n")
    print("wrote %d locales to %s" % (len(rows), os.path.normpath(out)))


if __name__ == "__main__":
    main()
