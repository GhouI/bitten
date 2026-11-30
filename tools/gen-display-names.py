#!/usr/bin/env python3
"""Generates frameworks/Foundation/swift/DisplayNames.swift: the names
Locale.localizedString(for...) gives, per display locale, read from the
Linux Swift toolchain's Foundation (ICU's CLDR data) on this machine.

    tools/gen-display-names.py [SWIFTC]   (default /opt/swift/usr/bin/swiftc)

For each display locale (those NSDateFormatter has tables for, and en_US):
the names of languages (those of the available locales), of language and
script pairs that have a name of their own ("Chinese, Simplified", or
"Kashmiri (Naskh)" whose bracket takes a region too), of
regions, scripts, variants, calendars, collations and currencies, the text
a keyword adds to a locale's name ("Calendar=Japanese Calendar"), and the
pattern names are put together with: the opening, the separator and the
closing ("English (United States, Computer)"; Japanese uses "（", "、"
and "）"). A locale after the first of its language keeps only the names
that differ from that one's.

Each locale's names are one string: lines of a kind letter, a code and a
name, separated by U+001F.
"""
import json, os, subprocess, sys, tempfile

LOCALES = ["en_US", "en_GB", "en_AU", "en_CA", "en_IN", "de_DE", "de_AT", "de_CH", "fr_FR", "fr_CA", "fr_CH", "es_ES",
           "es_MX", "it_IT", "pt_BR", "pt_PT", "nl_NL", "ja_JP", "zh_CN", "zh_TW", "zh_HK", "ko_KR", "ru_RU", "uk_UA",
           "sv_SE", "nb_NO", "da_DK", "fi_FI", "pl_PL", "cs_CZ", "tr_TR", "el_GR", "he_IL", "ar_SA", "hi_IN", "th_TH",
           "vi_VN", "id_ID", "hu_HU", "ro_RO"]

SWIFT = r'''
import Foundation
let available = Locale.availableIdentifiers
var languages = Set<String>(), pairs = Set<String>(), scripts: Set<String> = ["Latn", "Cyrl", "Arab", "Hans", "Hant", "Jpan",
  "Kore", "Grek", "Hebr", "Deva", "Thai", "Beng", "Taml", "Telu", "Knda", "Mlym", "Gujr", "Guru", "Orya", "Sinh", "Ethi",
  "Geor", "Armn", "Khmr", "Laoo", "Mymr", "Tibt", "Mong", "Hira", "Kana", "Hang", "Hani", "Brai", "Zyyy", "Zzzz"]
var variants: Set<String> = ["POSIX", "VALENCIA", "POLYTON", "REVISED", "SAAHO", "PINYIN", "WADEGILE", "MONOTON", "FONIPA",
  "AREVELA", "AREVMDA", "SCOTLAND", "BAKU1926", "BISKE", "BOONT", "NJIVA", "OSOJS", "ROZAJ", "SOLBA", "1901", "1996", "1994",
  "1606NICT", "1694ACAD", "ALALC97", "LIPAW", "NEDIS", "UCCOR", "UCRCOR", "ULSTER", "HEPBURN", "KKCOR", "TARASK"]
for id in available {
  let p = id.split(separator: "_").map(String.init)
  languages.insert(p[0])
  if p.count > 1 && p[1].count == 4 { scripts.insert(p[1]); pairs.insert(p[0] + "_" + p[1]) }
  if let last = p.last, p.count > 1, last.count > 3, last.uppercased() == last, last.count != 4 { variants.insert(last) }
}
let regions = Locale.Region.isoRegions.map(\.identifier)
var currencies = Set(Locale.commonISOCurrencyCodes)
for r in regions { if let c = Locale(identifier: "und_" + r).currency?.identifier { currencies.insert(c) } }
let calendars: [Calendar.Identifier] = [.gregorian, .buddhist, .chinese, .coptic, .ethiopicAmeteMihret, .ethiopicAmeteAlem,
  .hebrew, .iso8601, .indian, .islamic, .islamicCivil, .japanese, .persian, .republicOfChina, .islamicTabular, .islamicUmmAlQura]
let calendarKeys = ["gregorian", "buddhist", "chinese", "coptic", "ethiopic", "ethiopic-amete-alem", "hebrew", "iso8601",
  "indian", "islamic", "islamic-civil", "japanese", "persian", "roc", "islamic-tbla", "islamic-umalqura"]
let collations = ["big5han", "compat", "dictionary", "emoji", "eor", "gb2312", "phonebook", "phonetic", "pinyin", "reformed",
  "search", "searchjl", "standard", "stroke", "traditional", "unihan", "zhuyin", "ducet"]
let numbers = ["arab", "arabext", "beng", "deva", "fullwide", "gujr", "guru", "hanidec", "hans", "hansfin", "hant", "hantfin",
  "hebr", "jpan", "jpanfin", "khmr", "knda", "laoo", "latn", "mlym", "mymr", "orya", "roman", "romanlow", "taml", "tamldec",
  "telu", "thai", "tibt", "grek", "geor", "armn", "ethi"]
let weekdays = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
var all: [String: [String]] = [:]
for display in CommandLine.arguments.dropFirst() {
  let l = Locale(identifier: display)
  var rows: [String] = []
  func add(_ kind: String, _ code: String, _ name: String?) { if let name { rows.append(kind + code + "\u{1F}" + name) } }
  for c in languages.sorted() { add("L", c, l.localizedString(forLanguageCode: c)) }
  for r in regions { add("R", r, l.localizedString(forRegionCode: r)) }
  for s in scripts.sorted() { add("S", s, l.localizedString(forScriptCode: s)) }
  // a variant the language has no name for is named in English, and a
  // locale with it is named in English as a whole (W: the name alone)
  let catalan = l.localizedString(forLanguageCode: "ca") ?? ""
  for v in variants.sorted() {
    guard let name = l.localizedString(forVariantCode: v) else { continue }
    let own = l.localizedString(forIdentifier: "ca_ES_" + v)?.hasPrefix(catalan) ?? false
    add(own ? "V" : "W", v, name)
  }
  for (k, c) in zip(calendarKeys, calendars) { add("C", k, l.localizedString(for: c)) }
  for c in collations { add("O", c, l.localizedString(forCollationIdentifier: c)) }
  for c in currencies.sorted() { add("$", c, l.localizedString(forCurrencyCode: c)) }
  // the pattern: from Serbian in Latin script in Serbia
  let whole = l.localizedString(forIdentifier: "sr_Latn_RS") ?? ""
  let lang = l.localizedString(forLanguageCode: "sr") ?? "", script = l.localizedString(forScriptCode: "Latn") ?? ""
  let region = l.localizedString(forRegionCode: "RS") ?? ""
  var open = " (", sep = ", ", close = ")"
  if whole.hasPrefix(lang), let s = whole.range(of: script), let r = whole.range(of: region, range: s.upperBound..<whole.endIndex) {
    open = String(whole[whole.index(whole.startIndex, offsetBy: lang.count)..<s.lowerBound])
    sep = String(whole[s.upperBound..<r.lowerBound])
    close = String(whole[r.upperBound...])
    add("P", "open", open); add("P", "sep", sep); add("P", "close", close)
  }
  // language and script pairs named otherwise than the two names: a name
  // the details go inside the bracket of (M: "Chinese (Simplified, Taiwan)"
  // in German) or after (N: "Chinese, Simplified (Taiwan)"), told by how a
  // region joins it
  let fr = l.localizedString(forRegionCode: "FR") ?? ""
  for pair in pairs.sorted() {
    let p = pair.split(separator: "_").map(String.init)
    guard let named = l.localizedString(forIdentifier: pair), let ln = l.localizedString(forLanguageCode: p[0]),
          let sn = l.localizedString(forScriptCode: p[1]) else { continue }
    if named == ln + open + sn + close { continue }
    let withRegion = l.localizedString(forIdentifier: pair + "_FR") ?? ""
    if withRegion == named + open + fr + close {
      add("N", pair, named)
    } else if named.hasSuffix(close), withRegion == String(named.dropLast(close.count)) + sep + fr + close {
      add("M", pair, named)
    } else {
      add("N", pair, named)
    }
  }
  // what a keyword adds: the text after the region in "en_US@key=value"
  let base = l.localizedString(forIdentifier: "en_US") ?? ""
  func keyword(_ key: String, _ value: String) -> String? {
    guard let named = l.localizedString(forIdentifier: "en_US@\(key)=\(value)") else { return nil }
    guard let usName = l.localizedString(forRegionCode: "US"), let at = named.range(of: usName),
          let baseAt = base.range(of: usName) else { return nil }
    let tail = String(named[at.upperBound...]), baseTail = String(base[baseAt.upperBound...])
    guard tail.hasSuffix(baseTail) else { return nil }
    let middle = String(tail.dropLast(baseTail.count))
    return middle
  }
  for k in calendarKeys { add("K", "calendar=" + k, keyword("calendar", k)) }
  for c in collations { add("K", "collation=" + c, keyword("collation", c)) }
  for n in numbers { add("K", "numbers=" + n, keyword("numbers", n)) }
  for w in weekdays { add("K", "fw=" + w, keyword("fw", w)) }
  // a currency keyword: the key's text before the currency's name
  if let chf = keyword("currency", "CHF"), let name = l.localizedString(forCurrencyCode: "CHF"), chf.hasSuffix(name) {
    add("P", "currency", String(chf.dropLast(name.count)))
  }
  all[display] = rows
}
print(String(data: try! JSONSerialization.data(withJSONObject: all), encoding: .utf8)!)
'''


def swift_string(s):
    out = '"'
    for ch in s:
        if ch == "\\":
            out += "\\\\"
        elif ch == '"':
            out += '\\"'
        elif ch == "\n":
            out += "\\n"
        elif ord(ch) == 0x1F:
            out += "\\u{1F}"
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
        data = json.loads(subprocess.run([exe] + LOCALES, capture_output=True, text=True, check=True).stdout)
    out = ["// Generated by tools/gen-display-names.py from the Linux Swift toolchain's",
           "// Foundation (ICU's CLDR data); edit that, not this. Per display locale:",
           "// lines of a kind (L language, N language and script, M one whose bracket",
           "// takes the details, R region, S script, V variant (W one only English",
           "// names), C calendar, O collation, $ currency, K keyword, P pattern), a",
           "// code, U+001F and the name, joined by newlines; a locale after the first",
           "// of its language lists only what differs (\"base\" names that one).",
           "",
           "extension Locale {",
           "  internal static let _displayNameRows: [(id: String, base: String?, names: String)] = ["]
    first = {}
    total = 0
    for loc in LOCALES:
        lang = loc.split("_")[0]
        rows = data[loc]
        base = first.get(lang)
        if base is None:
            first[lang] = loc
            kept = rows
        else:
            base_rows = set(data[base])
            base_keys = {r.split("\x1f")[0] for r in data[base]}
            own_keys = {r.split("\x1f")[0] for r in rows}
            kept = [r for r in rows if r not in base_rows]
            # a name the base has and this locale lacks: an empty one
            kept += [k + "\x1f" for k in sorted(base_keys - own_keys)]
        text = "\n".join(kept)
        total += len(text.encode())
        out.append("    (%s, %s, %s)," % (swift_string(loc), swift_string(base) if base else "nil", swift_string(text)))
    out.append("  ]")
    out.append("}")
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "frameworks", "Foundation", "swift",
                        "DisplayNames.swift")
    open(path, "w").write("\n".join(out) + "\n")
    print("wrote %d locales (%d bytes of names) to %s" % (len(LOCALES), total, os.path.normpath(path)))


if __name__ == "__main__":
    main()
