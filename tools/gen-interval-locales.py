#!/usr/bin/env python3
"""Generates frameworks/Foundation/swift/IntervalLocales.swift: how
Date.IntervalFormatStyle writes a range in each locale, read from the Linux
Swift toolchain's Foundation (swift-foundation over ICU's CLDR data).

    tools/gen-interval-locales.py [SWIFTC]   (default /opt/swift/usr/bin/swiftc)

For each locale, skeleton (the fields of a date style, time style or both)
and largest field in which the two dates differ (year, month, day, AM/PM,
hour, minute, second), one of:
- "" : the range is written as its first date alone (they differ only in
  fields the skeleton does not show);
- "F" + separator : both dates in the skeleton's pattern, joined ("2/17/2031,
  3:46 PM – 2/28/2031, 3:46 PM");
- "P" + pattern + U+001E + separator : both dates in a skeleton widened by
  the fields that differ (a range across days in an hours-and-minutes
  skeleton gives each date its day: "2031. 02. 17. 15:46 – 2031. 02. 28.
  20:59");
- "I" + first + U+001E + second : ICU's interval pattern, its first part
  written with the first date and the rest with the second ("MMM d – " and
  "d, y": "Feb 17 – 28, 2031").
A second table does the same for DateIntervalFormatter's date and time
style pairs (ICU there works from the letters of the styles' patterns),
each led by the pattern a range of one date is written in.
ICU has no API for these patterns, so they are read back from formatted
ranges: two dates whose fields all print differently, the text split into
the skeleton pattern's fields and literals, and the pattern cut at the
first field that repeats, as ICU cuts it. Each pattern is checked by
formatting the range with it again.
"""
import json, os, subprocess, sys, tempfile

LOCALES = ["en_US", "en_GB", "en_AU", "en_CA", "en_IN", "de_DE", "de_AT", "de_CH", "fr_FR", "fr_CA", "fr_CH", "es_ES",
           "es_MX", "it_IT", "pt_BR", "pt_PT", "nl_NL", "ja_JP", "zh_CN", "zh_TW", "zh_HK", "ko_KR", "ru_RU", "uk_UA",
           "sv_SE", "nb_NO", "da_DK", "fi_FI", "pl_PL", "cs_CZ", "tr_TR", "el_GR", "he_IL", "hi_IN", "th_TH", "vi_VN",
           "id_ID", "hu_HU", "ro_RO"]

# skeletons Date.IntervalFormatStyle builds from its styles and common fields
SKELETONS = ["yMd", "yMMMd", "yMMMMd", "yMMMMEEEEd", "jmm", "jmmss", "yMdjmm", "yMdjmmss", "yMMMdjmm", "yMMMdjmmss",
             "yMMMMdjmm", "yMMMMdjmmss", "yMMMMEEEEdjmm", "yMMMMEEEEdjmmss", "MMMd", "MMMMd", "yMMM", "yMMMM", "MMMEd",
             "yMMMEd", "Ed", "d", "y", "MMM", "jmmMMMd", "Ejmm", "MMMM", "yMMMMEd", "MMMMEEEEd"]

SWIFT = r'''
import Foundation
let gmt = TimeZone(identifier: "GMT")!
var cal = Calendar(identifier: .gregorian); cal.timeZone = gmt
func at(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int, _ s: Int) -> Date {
  return cal.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi, second: s))!
}
// first dates and the second date for each largest difference; every field prints differently
let diffs: [(String, Date, Date)] = [
  ("year", at(2031, 2, 17, 15, 46, 7), at(2042, 11, 28, 20, 59, 38)),
  ("month", at(2031, 2, 17, 15, 46, 7), at(2031, 11, 28, 20, 59, 38)),
  ("day", at(2031, 2, 17, 15, 46, 7), at(2031, 2, 28, 20, 59, 38)),
  ("ampm", at(2031, 2, 17, 9, 46, 7), at(2031, 2, 17, 20, 59, 38)),
  ("hour", at(2031, 2, 17, 15, 46, 7), at(2031, 2, 17, 20, 59, 38)),
  ("minute", at(2031, 2, 17, 15, 46, 7), at(2031, 2, 17, 15, 59, 38)),
  ("second", at(2031, 2, 17, 15, 46, 7), at(2031, 2, 17, 15, 46, 38)),
]
func style(_ sk: String, _ l: Locale) -> Date.IntervalFormatStyle {
  var st = Date.IntervalFormatStyle(locale: l, calendar: cal, timeZone: gmt)
  if sk.contains("y") { st = st.year() }
  let m = sk.filter { $0 == "M" }.count
  if m > 0 { st = st.month(m == 1 ? .defaultDigits : m == 3 ? .abbreviated : .wide) }
  if sk.contains("d") { st = st.day() }
  let e = sk.filter { $0 == "E" }.count
  if e > 0 { st = st.weekday(e == 4 ? .wide : .abbreviated) }
  if sk.contains("j") { st = st.hour() }
  if sk.contains("mm") { st = st.minute() }
  if sk.contains("ss") { st = st.second() }
  return st
}
// a pattern's tokens: (letter, count) or (0, literal)
func tokens(_ p: String) -> [(Character, Int, String)] {
  var out: [(Character, Int, String)] = []
  var i = p.startIndex
  while i < p.endIndex {
    let c = p[i]
    if c == "'" {
      var lit = ""
      var j = p.index(after: i)
      while j < p.endIndex {
        if p[j] == "'" {
          let k = p.index(after: j)
          if k < p.endIndex && p[k] == "'" { lit.append("'"); j = p.index(after: k); continue }
          break
        }
        lit.append(p[j]); j = p.index(after: j)
      }
      out.append(("\0", 0, lit)); i = j < p.endIndex ? p.index(after: j) : j
    } else if c.isLetter && c.isASCII {
      var n = 0; var j = i
      while j < p.endIndex && p[j] == c { n += 1; j = p.index(after: j) }
      out.append((c, n, "")); i = j
    } else { out.append(("\0", 0, String(c))); i = p.index(after: i) }
  }
  return out
}
func quote(_ s: String) -> String {
  if s.isEmpty { return "" }
  if s.allSatisfy({ !$0.isLetter && $0 != "'" }) { return s }
  return "'" + s.replacingOccurrences(of: "'", with: "''") + "'"
}
func classOf(_ c: Character) -> Character {
  switch c { case "L": return "M"; case "H", "k", "K": return "h"; case "c", "e": return "E"; case "b", "B": return "a"; default: return c }
}
var all: [[String: Any]] = []
for id in CommandLine.arguments.dropFirst() {
  let l = Locale(identifier: id)
  let f = DateFormatter(); f.locale = l; f.timeZone = gmt; f.calendar = cal
  func render(_ p: String, _ d: Date) -> String { f.dateFormat = p; return f.string(from: d) }
  // the entries for one skeleton or style: p the single date's pattern,
  // sk the skeleton widened ranges extend, text the formatted range
  func entriesFor(_ p: String, _ sk: String, _ format: (Date, Date) -> String) -> [String] {
    var entries: [String] = []
    let fieldTokens = tokens(p).filter { $0.0 != "\0" }
    // field forms the interval may use: the pattern's own first, then every
    // width of every field (a range across years in "MMM d" shows the year)
    var forms: [String] = fieldTokens.map { String(repeating: $0.0, count: $0.1) }
    for alt in ["h", "hh", "H", "HH", "a", "B", "d", "dd", "M", "MM", "MMM", "MMMM", "LLL", "LLLL", "y", "yy", "E", "EEEE", "ccc", "cccc", "m", "mm", "s", "ss"]
      where !forms.contains(alt) { forms.append(alt) }
    for (_, d1, d2) in diffs {
      let text = format(d1, d2)
      if text == render(p, d1) { entries.append(""); continue }
      var done = false
      // both dates joined
      let a = render(p, d1), b = render(p, d2)
      if text.hasPrefix(a) && text.hasSuffix(b) && text.count > a.count + b.count {
        entries.append("F" + String(text.dropFirst(a.count).dropLast(b.count))); done = true
      }
      if done { continue }
      // both dates in a skeleton widened by the fields that differ ("jmm" across days)
      for ext in ["y", "yM", "yMd", "yMM", "yMMdd", "yMMM", "yMMMd", "yMMMM", "yMMMMd", "Md", "MMMd", "d", "yMEd", "yMMMEd", "yMMMMEEEEd"] {
        guard let wp = DateFormatter.dateFormat(fromTemplate: ext + sk, options: 0, locale: l) else { continue }
        let a = render(wp, d1), b = render(wp, d2)
        if text.hasPrefix(a) && text.hasSuffix(b) && text.count > a.count + b.count {
          entries.append("P" + wp + "\u{1E}" + String(text.dropFirst(a.count).dropLast(b.count))); done = true; break
        }
      }
      if done { continue }
      // split the text into fields (longest rendering first) and literals
      let pattern = readBack(text, [d1, d2], forms)
      // cut at the first field whose class repeats
      var seen = Set<Character>(), cut = pattern.count
      for (i, t) in pattern.enumerated() where !t.0.isEmpty {
        let k = classOf(t.0.first!)
        if seen.contains(k) { cut = i; break }
        seen.insert(k)
      }
      func join(_ ts: ArraySlice<(String, String)>) -> String { ts.map { $0.0.isEmpty ? quote($0.1) : $0.0 }.joined() }
      let first = join(pattern[..<cut]), second = join(pattern[cut...])
      if cut < pattern.count && render(first, d1) + render(second, d2) == text {
        entries.append("I" + first + "\u{1E}" + second)
      } else {
        FileHandle.standardError.write("unread: \(id) \(sk) \(text)\n".data(using: .utf8)!)
        entries.append("F – ")
      }
    }
    return entries
  }
  // a text split into fields (as forms, longest rendering first) and literals
  func readBack(_ text: String, _ dates: [Date], _ forms: [String]) -> [(String, String)] {
    var cands: [(String, String)] = []
    for form in forms { for d in dates { let r = render(form, d); if !r.isEmpty { cands.append((r, form)) } } }
    cands.sort { $0.0.count > $1.0.count }
    var pattern: [(String, String)] = []   // (form or "", literal)
    var rest = Substring(text)
    while !rest.isEmpty {
      if let c = cands.first(where: { rest.hasPrefix($0.0) }), c.0.first!.isNumber || c.0.first!.isLetter {
        pattern.append((c.1, "")); rest = rest.dropFirst(c.0.count)
      } else {
        if let last = pattern.last, last.0.isEmpty { pattern[pattern.count - 1].1.append(rest.first!) } else { pattern.append(("", String(rest.first!))) }
        rest = rest.dropFirst()
      }
    }
    return pattern
  }
  // a pattern both texts are, field by field: at each step the longest
  // form that prints each date as its text goes on, else a literal both share
  func readBoth(_ t1: String, _ d1: Date, _ t2: String, _ d2: Date, _ forms: [String]) -> String {
    var r1 = Substring(t1), r2 = Substring(t2), out = "", literal = ""
    while !r1.isEmpty && !r2.isEmpty {
      var best: (String, Int)? = nil
      for form in forms {
        let a = render(form, d1), b = render(form, d2)
        guard !a.isEmpty, !b.isEmpty, a.first!.isLetter || a.first!.isNumber, r1.hasPrefix(a), r2.hasPrefix(b) else { continue }
        if best == nil || a.count + b.count > best!.1 { best = (form, a.count + b.count) }
      }
      if let (form, _) = best {
        out += quote(literal); literal = ""
        out += form
        r1 = r1.dropFirst(render(form, d1).count); r2 = r2.dropFirst(render(form, d2).count)
      } else if r1.first == r2.first {
        literal.append(r1.first!); r1 = r1.dropFirst(); r2 = r2.dropFirst()
      } else { return "" }
    }
    return r1.isEmpty && r2.isEmpty ? out + quote(literal) : ""
  }
  var entries: [String] = []
  for sk in SKELETONS_LIST {
    let p = DateFormatter.dateFormat(fromTemplate: sk, options: 0, locale: l) ?? ""
    entries += entriesFor(p, sk, { (d1, d2) in (d1..<d2).formatted(style(sk, l)) })
  }
  // DateIntervalFormatter's styles: each pair's single-date pattern (read
  // back from a range of one date), then its entries
  var styleEntries: [String] = []
  for ds in 0...4 { for ts in 0...4 where ds + ts > 0 {
    let fmt = DateIntervalFormatter()
    fmt.locale = l; fmt.timeZone = gmt; fmt.calendar = cal
    fmt.dateStyle = DateIntervalFormatter.Style(rawValue: UInt(ds))!
    fmt.timeStyle = DateIntervalFormatter.Style(rawValue: UInt(ts))!
    // read from two dates at once, so padding and the clock show (15:46
    // and 7:06, the 17th and the 7th)
    let d1 = diffs[0].1, d0 = at(2031, 2, 7, 7, 6, 8)
    let one = fmt.string(from: d1, to: d1), zero = fmt.string(from: d0, to: d0)
    let forms = ["EEEE", "MMMM", "MMM", "MM", "M", "dd", "d", "y", "yy", "HH", "H", "hh", "h", "mm", "m", "ss", "s", "a",
                 "zzzz", "z", "E", "B", "cccc", "ccc", "LLLL", "LLL"]
    var p = readBoth(one, d1, zero, d0, forms)
    if render(p, d1) != one || render(p, d0) != zero {
      FileHandle.standardError.write("unread style: \(id) \(ds)\(ts) \(one)\n".data(using: .utf8)!)
      p = ""
    }
    let letters = String(p.filter { $0.isASCII && $0.isLetter && $0 != "a" })
    let timeSk = ts == 0 ? "" : (ts == 1 ? "jmm" : "jmmss")
    styleEntries.append(p)
    styleEntries += entriesFor(p, timeSk.isEmpty ? letters : timeSk, { (a, b) in fmt.string(from: a, to: b) })
  } }
  all.append(["id": id, "entries": entries, "styles": styleEntries])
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


def main():
    swiftc = sys.argv[1] if len(sys.argv) > 1 else "/opt/swift/usr/bin/swiftc"
    src_text = SWIFT.replace("SKELETONS_LIST", "[" + ", ".join('"%s"' % s for s in SKELETONS) + "]")
    with tempfile.TemporaryDirectory() as d:
        src = os.path.join(d, "dump.swift")
        open(src, "w").write(src_text)
        exe = os.path.join(d, "dump")
        subprocess.run([swiftc, "-O", src, "-o", exe], check=True)
        r = subprocess.run([exe] + LOCALES, check=True, capture_output=True, text=True)
        if r.stderr:
            sys.stderr.write(r.stderr)
        rows = json.loads(r.stdout)
    lines = ["// Generated by tools/gen-interval-locales.py from the Linux Swift toolchain's",
             "// Foundation (swift-foundation over ICU's CLDR data); edit that, not this.",
             "// Per locale, U+001F-separated, for each skeleton and largest difference",
             "// (year, month, day, AM/PM, hour, minute, second): \"\" (the first date",
             "// alone), \"F\" + separator (both dates joined), or \"I\" + the first and",
             "// second parts of ICU's interval pattern, split by U+001E.",
             "",
             "internal let _intervalSkeletons: [String] = [%s]" % ", ".join(swift_string(s) for s in SKELETONS),
             "",
             "internal let _intervalLocales: [(id: String, entries: String)] = ["]
    for r in rows:
        lines.append("  (%s, %s)," % (swift_string(r["id"]), swift_string("\x1f".join(r["entries"]))))
    lines.append("]")
    lines.append("")
    lines.append("// DateIntervalFormatter's date and time styles (date 0-4, time 0-4, not both")
    lines.append("// 0): the single date's pattern, then the seven entries as above.")
    lines.append("internal let _intervalStyleLocales: [(id: String, entries: String)] = [")
    for r in rows:
        lines.append("  (%s, %s)," % (swift_string(r["id"]), swift_string("\x1f".join(r["styles"]))))
    lines.append("]")
    out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "frameworks", "Foundation", "swift",
                       "IntervalLocales.swift")
    open(out, "w").write("\n".join(lines) + "\n")
    print("wrote %d locales to %s" % (len(rows), os.path.normpath(out)))


if __name__ == "__main__":
    main()
