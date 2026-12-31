#!/usr/bin/env python3
"""Generates the number symbols of each locale for NSNumberFormatter
(frameworks/Foundation/NSNumberLocales.h) and the Swift number styles
(frameworks/Foundation/swift/NumberLocales.swift), read from the Linux
Swift toolchain's Foundation (ICU's CLDR data) on this machine.

    tools/gen-number-locales.py [SWIFTC]   (default /opt/swift/usr/bin/swiftc)

Per locale: the decimal and grouping separators, the minimum grouping
digits (2: 1000 stays "1000" and 10000 is "10 000"), the size of the groups
before the last when it is another (2 in India: 12,34,567), the minus sign, the
percent pattern ("#%", "#\\u00A0%", "%#") and the positive and negative
currency patterns as CLDR gives them ("¤#", "#\\u00A0¤", "¤\\u00A0-#"; # the
digits, ¤ the symbol, - the minus sign; a symbol ending in a letter gets a
no-break space before digits where it is put in) and the symbols it writes for common currencies
("USD=US$" lines). Locales writing other digits (Arabic) are left
out; lookups go by identifier, then language, then en_US.
"""
import json, os, subprocess, sys, tempfile

LOCALES = ["en_US", "en_GB", "en_AU", "en_CA", "en_IN", "de_DE", "de_AT", "de_CH", "fr_FR", "fr_CA", "fr_CH", "es_ES",
           "es_MX", "it_IT", "pt_BR", "pt_PT", "nl_NL", "ja_JP", "zh_CN", "zh_TW", "zh_HK", "ko_KR", "ru_RU", "uk_UA",
           "sv_SE", "nb_NO", "da_DK", "fi_FI", "pl_PL", "cs_CZ", "tr_TR", "el_GR", "he_IL", "hi_IN", "th_TH", "vi_VN",
           "id_ID", "hu_HU", "ro_RO"]

SWIFT = r'''
import Foundation
var all: [[String: Any]] = []
for id in CommandLine.arguments.dropFirst() {
  let l = Locale(identifier: id)
  let f = NumberFormatter(); f.locale = l; f.numberStyle = .decimal
  let p = NumberFormatter(); p.locale = l; p.numberStyle = .percent
  let c = NumberFormatter(); c.locale = l; c.numberStyle = .currency; c.currencyCode = "EUR"
  let g = NumberFormatter(); g.locale = l; g.numberStyle = .decimal; g.minimumFractionDigits = 2
  let minus = f.minusSign!
  c.currencyCode = "EUR"
  let sym = c.currencySymbol!
  func pattern(_ text: String, _ digits: String) -> String {
    var t = text
    if let r = t.range(of: digits) { t.replaceSubrange(r, with: "#") } else { return "" }
    if let r = t.range(of: sym) { t.replaceSubrange(r, with: "\u{A4}") }
    if let r = t.range(of: minus) { t.replaceSubrange(r, with: "-") }
    if let r = t.range(of: p.percentSymbol!) { t.replaceSubrange(r, with: "%") }
    return t
  }
  var symbols: [String] = []
  for code in ["USD", "EUR", "GBP", "JPY", "CNY", "KRW", "INR", "CAD", "AUD", "CHF", "RUB", "BRL", "MXN", "SEK", "NOK",
               "DKK", "PLN", "TRY", "CZK", "HKD", "TWD", "NZD", "SGD", "ZAR", "UAH", "HUF", "RON", "ILS", "THB", "VND", "IDR"] {
    c.currencyCode = code
    symbols.append(code + "=" + c.currencySymbol!)
  }
  c.currencyCode = "EUR"
  // a pattern's digits as one "#" ("¤#,##0.00" is "¤#")
  func bare(_ format: String) -> String {
    var out = "", inDigits = false
    for ch in format {
      if "#0,.".contains(ch) { if !inDigits { out.append("#"); inDigits = true } } else { out.append(ch); inDigits = false }
    }
    return out
  }
  all.append(["symbols": symbols.joined(separator: "\n"), "id": id, "decimal": f.decimalSeparator!, "group": f.groupingSeparator!, "minus": minus,
              "minGrouping": f.string(from: 1000) == "1000" ? 2 : 1,
              "groups": 12345678.formatted(.number.locale(l)).filter { !$0.isNumber }.count == 3 ? 2 : 0,
              "percent": pattern(p.string(from: 0.12)!, "12"),
              "currency": bare(c.positiveFormat!),
              "currencyNegative": c.negativeFormat!.contains("-") ? bare(c.negativeFormat!) : "-" + bare(c.positiveFormat!)])
}
print(String(data: try! JSONSerialization.data(withJSONObject: all, options: [.sortedKeys]), encoding: .utf8)!)
'''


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


def main():
    swiftc = sys.argv[1] if len(sys.argv) > 1 else "/opt/swift/usr/bin/swiftc"
    with tempfile.TemporaryDirectory() as d:
        src = os.path.join(d, "dump.swift")
        open(src, "w").write(SWIFT)
        exe = os.path.join(d, "dump")
        subprocess.run([swiftc, "-O", src, "-o", exe], check=True)
        rows = json.loads(subprocess.run([exe] + LOCALES, check=True, capture_output=True, text=True).stdout)
    for r in rows:
        for k in ("percent", "currency", "currencyNegative"):
            if r[k].count("#") != 1:
                raise SystemExit("unexpected %s pattern for %s: %r" % (k, r["id"], r[k]))
    here = os.path.dirname(os.path.abspath(__file__))
    head = ["Generated by tools/gen-number-locales.py from the Linux Swift toolchain's",
            "Foundation (ICU's CLDR data); edit that, not this. Number symbols per",
            "locale: separators, minimum grouping digits, the size of groups before the",
            "last (0: the same as the last), minus sign, and percent and",
            "currency patterns (# the digits, \\u00A4 the symbol, - the minus sign)."]
    c = ["/* " + head[0]] + [" * " + h for h in head[1:]] + [" */",
         "typedef struct {",
         "    const char *id, *decimal, *group, *minus;",
         "    int minGrouping, groups;",
         "    const char *percent, *currency, *currencyNegative;",
         "    const char *symbols; /* \"USD=US$\\nEUR=\u20ac...\" */",
         "} NumberLocaleRow;",
         "",
         "static const NumberLocaleRow number_locale_rows[] = {"]
    for r in rows:
        c.append("    {%s}," % ", ".join([c_string(r["id"]), c_string(r["decimal"]), c_string(r["group"]),
                                          c_string(r["minus"]), str(r["minGrouping"]), str(r["groups"]), c_string(r["percent"]),
                                          c_string(r["currency"]), c_string(r["currencyNegative"]),
                                          c_string(r["symbols"])]))
    c.append("};")
    open(os.path.join(here, "..", "frameworks", "Foundation", "NSNumberLocales.h"), "w").write("\n".join(c) + "\n")
    s = ["// " + h for h in head] + ["",
         "internal struct _NumberLocale {",
         "  let id: String, decimal: String, group: String, minus: String",
         "  let minGrouping: Int, groups: Int",
         "  let percent: String, currency: String, currencyNegative: String",
         "}",
         "",
         "internal let _numberLocales: [_NumberLocale] = ["]
    for r in rows:
        s.append("  _NumberLocale(id: %s, decimal: %s, group: %s, minus: %s, minGrouping: %d, groups: %d," % (
            swift_string(r["id"]), swift_string(r["decimal"]), swift_string(r["group"]), swift_string(r["minus"]),
            r["minGrouping"], r["groups"]))
        s.append("                percent: %s, currency: %s, currencyNegative: %s)," % (
            swift_string(r["percent"]), swift_string(r["currency"]), swift_string(r["currencyNegative"])))
    s.append("]")
    open(os.path.join(here, "..", "frameworks", "Foundation", "swift", "NumberLocales.swift"), "w").write("\n".join(s) + "\n")
    print("wrote %d locales" % len(rows))


if __name__ == "__main__":
    main()
