#!/usr/bin/env python3
"""Generates frameworks/Foundation/NSDateFormatterLocales.h: per-locale date
names and style formats for NSDateFormatter, read from the Linux Swift
toolchain's Foundation (ICU's CLDR data) on this machine.

    tools/gen-date-locales.py [SWIFTC]   (default /opt/swift/usr/bin/swiftc)

For each locale: month and weekday names (format and standalone, wide and
abbreviated), the AM and PM symbols, and the date format of every
dateStyle/timeStyle pair (none, short, medium, long, full) and the pattern
for each skeleton Date.FormatStyle builds (year, month, day, weekday and
hour-minute(-second) fields; dateFormatFromTemplate). English (en_US)
stays built into NSDateFormatter.m; these rows are looked up by identifier,
then by language (en_US's skeleton patterns are a table of their own). "root" is CLDR's root locale ("M11", "CE", "Q4"), which
fixed (verbatim) formats without a locale use. Each row also has the
names only patterns show: eras, quarters, and narrow and six-letter
months and weekdays.
"""
import json, os, subprocess, sys, tempfile

LOCALES = ["en_GB", "en_AU", "en_CA", "en_IN", "de_DE", "de_AT", "de_CH", "fr_FR", "fr_CA", "fr_CH", "es_ES", "es_MX",
           "it_IT", "pt_BR", "pt_PT", "nl_NL", "ja_JP", "zh_CN", "zh_TW", "zh_HK", "ko_KR", "ru_RU", "uk_UA", "sv_SE",
           "nb_NO", "da_DK", "fi_FI", "pl_PL", "cs_CZ", "tr_TR", "el_GR", "he_IL", "ar_SA", "hi_IN", "th_TH", "vi_VN",
           "id_ID", "hu_HU", "ro_RO", "root"]

SWIFT = r'''
import Foundation
let ids = CommandLine.arguments.dropFirst()
var all: [[String: Any]] = []
for id in ids {
  // Gregorian names and patterns, as bitten's formatter computes
  // Gregorian dates (Saudi Arabia's default is the Islamic calendar,
  // Thailand's the Buddhist one)
  let gregorian = Locale(identifier: id == "root" ? id : id + "@calendar=gregorian")
  let f = DateFormatter()
  f.locale = gregorian
  f.calendar = Calendar(identifier: .gregorian)
  var styles: [String] = []
  for d in 0...4 {
    for t in 0...4 {
      f.dateStyle = DateFormatter.Style(rawValue: UInt(d))!
      f.timeStyle = DateFormatter.Style(rawValue: UInt(t))!
      styles.append(f.dateFormat ?? "")
    }
  }
  var skeletons: [String] = []
  for y in ["", "y"] { for m in ["", "M", "MM", "MMM", "MMMM"] { for d in ["", "d"] { for e in ["", "E", "EEEE"] { for t in ["", "jmm", "jmmss"] {
    let sk = y + m + d + e + t
    skeletons.append(sk.isEmpty ? "" : (DateFormatter.dateFormat(fromTemplate: sk, options: 0, locale: gregorian) ?? ""))
  } } } } }
  // names only patterns show: eras, quarters, narrow and six-letter forms
  let g = DateFormatter(); g.locale = gregorian; g.calendar = Calendar(identifier: .gregorian)
  g.timeZone = TimeZone(identifier: "UTC")!
  func shown(_ pattern: String, _ d: Date) -> String { g.dateFormat = pattern; return g.string(from: d) }
  let bc = Date(timeIntervalSince1970: -65_000_000_000), ad = Date(timeIntervalSince1970: 0)
  var eras: [String] = []
  for p in ["G", "GGGG", "GGGGG"] { eras += [shown(p, bc), shown(p, ad)] }
  var quarters: [String] = []
  for p in ["QQQ", "QQQQ", "QQQQQ", "qqq", "qqqq", "qqqqq"] {
    for m in [1, 4, 7, 10] { quarters.append(shown(p, Date(timeIntervalSince1970: Double((m - 1) * 31 * 86400 + 86400)))) }
  }
  // 2023-01-01 is a Sunday: day k of January is weekday k (Sunday first)
  func monthDate(_ m: Int) -> Date { return Date(timeIntervalSince1970: 1_672_574_400 + Double((m - 1) * 31 * 86400)) }
  func weekdayDate(_ k: Int) -> Date { return Date(timeIntervalSince1970: 1_672_574_400 + Double(k * 86400)) }
  let narrowMonths = (1...12).map { shown("MMMMM", monthDate($0)) }, narrowAloneMonths = (1...12).map { shown("LLLLL", monthDate($0)) }
  let narrowWeekdays = (0..<7).map { shown("EEEEE", weekdayDate($0)) }, narrowAloneWeekdays = (0..<7).map { shown("ccccc", weekdayDate($0)) }
  let shorterWeekdays = (0..<7).map { shown("EEEEEE", weekdayDate($0)) }, shorterAloneWeekdays = (0..<7).map { shown("cccccc", weekdayDate($0)) }
  all.append(["eras": eras, "quarters": quarters, "narrowMonths": narrowMonths, "narrowAloneMonths": narrowAloneMonths,
              "narrowWeekdays": narrowWeekdays, "narrowAloneWeekdays": narrowAloneWeekdays,
              "shorterWeekdays": shorterWeekdays, "shorterAloneWeekdays": shorterAloneWeekdays,
              "skeletons": skeletons, "id": id, "months": f.monthSymbols, "shortMonths": f.shortMonthSymbols,
              "standaloneMonths": f.standaloneMonthSymbols, "shortStandaloneMonths": f.shortStandaloneMonthSymbols,
              "weekdays": f.weekdaySymbols, "shortWeekdays": f.shortWeekdaySymbols,
              "standaloneWeekdays": f.standaloneWeekdaySymbols, "shortStandaloneWeekdays": f.shortStandaloneWeekdaySymbols,
              "am": f.amSymbol, "pm": f.pmSymbol, "styles": styles])
}
let data = try! JSONSerialization.data(withJSONObject: all, options: [.sortedKeys])
print(String(data: data, encoding: .utf8)!)
'''


def c_string(s):
    out = '"'
    for b in s.encode("utf-8"):
        if b in (0x22, 0x5C):
            out += "\\" + chr(b)
        elif 0x20 <= b < 0x7F:
            out += chr(b)
        else:
            out += "\\x%02X" % b
            out += '""'  # end the escape so a following hex digit is not taken into it
    return out + '"'


def main():
    swiftc = sys.argv[1] if len(sys.argv) > 1 else "/opt/swift/usr/bin/swiftc"
    with tempfile.TemporaryDirectory() as d:
        src = os.path.join(d, "dump.swift")
        open(src, "w").write(SWIFT)
        exe = os.path.join(d, "dump")
        subprocess.run([swiftc, "-O", src, "-o", exe], check=True)
        rows = json.loads(subprocess.run([exe] + LOCALES, check=True, capture_output=True, text=True).stdout)
        en_us = json.loads(subprocess.run([exe, "en_US"], check=True, capture_output=True, text=True).stdout)[0]
    lines = ["/* Generated by tools/gen-date-locales.py from the Linux Swift toolchain's",
             " * Foundation (ICU's CLDR data); edit that, not this. */",
             "typedef struct {",
             "    const char *id;",
             "    const char *months[12], *shortMonths[12], *standaloneMonths[12], *shortStandaloneMonths[12];",
             "    const char *weekdays[7], *shortWeekdays[7], *standaloneWeekdays[7], *shortStandaloneWeekdays[7];",
             "    const char *am, *pm;",
             "    const char *styles[25]; /* [dateStyle * 5 + timeStyle] */",
             "    /* patterns for skeletons y? M{0,4} d? E{0,1,4} (jmm|jmmss)?, at",
             "     * (((year * 5 + month) * 2 + day) * 3 + weekday) * 3 + time */",
             "    const char *skeletons[180];",
             "    const char *eras[6]; /* G, GGGG, GGGGG: before, then after the epoch */",
             "    const char *quarters[24]; /* QQQ, QQQQ, QQQQQ, qqq, qqqq, qqqqq: four each */",
             "    const char *narrowMonths[12], *narrowAloneMonths[12];",
             "    const char *narrowWeekdays[7], *narrowAloneWeekdays[7], *shorterWeekdays[7], *shorterAloneWeekdays[7];",
             "} DateLocaleRow;",
             "",
             "static const DateLocaleRow date_locale_rows[] = {"]
    def arr(xs):
        return "{" + ", ".join(c_string(x) for x in xs) + "}"
    for r in rows:
        lines.append("    {%s," % c_string(r["id"]))
        for k in ["months", "shortMonths", "standaloneMonths", "shortStandaloneMonths",
                  "weekdays", "shortWeekdays", "standaloneWeekdays", "shortStandaloneWeekdays"]:
            lines.append("     %s," % arr(r[k]))
        lines.append("     %s, %s," % (c_string(r["am"]), c_string(r["pm"])))
        lines.append("     %s," % arr(r["styles"]))
        lines.append("     %s," % arr(r["skeletons"]))
        for k in ["eras", "quarters", "narrowMonths", "narrowAloneMonths", "narrowWeekdays", "narrowAloneWeekdays",
                  "shorterWeekdays"]:
            lines.append("     %s," % arr(r[k]))
        lines.append("     %s}," % arr(r["shorterAloneWeekdays"]))
    lines.append("};")
    lines.append("")
    lines.append("/* en_US's patterns for the same skeletons (its names stay built in) */")
    lines.append("static const char *const en_us_skeletons[180] = %s;" % arr(en_us["skeletons"]))
    out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "frameworks", "Foundation", "NSDateFormatterLocales.h")
    open(out, "w").write("\n".join(lines) + "\n")
    print("wrote %d locales to %s" % (len(rows), os.path.normpath(out)))


if __name__ == "__main__":
    main()
