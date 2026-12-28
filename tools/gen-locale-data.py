#!/usr/bin/env python3
"""Generates frameworks/Foundation/swift/LocaleData.swift: the lists and
relations Locale answers from, read from the Linux Swift toolchain's
Foundation (ICU's CLDR data) on this machine.

    tools/gen-locale-data.py [SWIFTC]   (default /opt/swift/usr/bin/swiftc)

What is read: the available locale identifiers; ISO language codes, with
their three-letter (alpha-3) codes; ISO regions (countries and the
numbered groupings such as 150, Europe), each region's containing region
and continent and each grouping's subregions; ISO currency codes and the
common ones; the time zone abbreviations and data version; and Windows
locale codes (LCIDs) to identifiers and back (a code not listed is read
by its low ten bits, its language); each country's currency; and the
named regions, languages and scripts (Locale.Region.japan).

Lists are space-separated strings and relations "key=value" pairs, which
Foundation splits when first asked.
"""
import json, os, re, subprocess, sys, tempfile

SWIFT = r'''
import Foundation
var out: [String: Any] = [:]
out["available"] = Locale.availableIdentifiers.sorted()
let langs = Locale.LanguageCode.isoLanguageCodes.map(\.identifier)
out["languages"] = langs
out["alpha3"] = langs.compactMap { l -> String? in
  guard let a = Locale.LanguageCode(l).identifier(.alpha3), a != l else { return nil }
  return l + "=" + a
}
let regions = Locale.Region.isoRegions
out["regions"] = regions.map(\.identifier)
out["containing"] = regions.compactMap { r in r.containingRegion.map { r.identifier + "=" + $0.identifier } }
out["continent"] = regions.compactMap { r in r.continent.map { r.identifier + "=" + $0.identifier } }
out["sub"] = ([Locale.Region.world] + regions).compactMap { r -> String? in
  let s = r.subRegions.map(\.identifier)
  return s.isEmpty ? nil : r.identifier + "=" + s.joined(separator: ",")
}
out["currencies"] = Locale.Currency.isoCurrencies.map(\.identifier)
out["common"] = Locale.commonISOCurrencyCodes
out["abbreviations"] = TimeZone.abbreviationDictionary.sorted { $0.key < $1.key }.map { $0.key + "=" + $0.value }
out["tzversion"] = TimeZone.timeZoneDataVersion
var lcids: [String] = []
for code in 0..<0x10000 {
  if let id = Locale.identifier(fromWindowsLocaleCode: code) { lcids.append(String(code) + "=" + id) }
}
out["lcids"] = lcids
out["tolcid"] = Locale.availableIdentifiers.sorted().compactMap { id in
  Locale.windowsLocaleCode(fromIdentifier: id).map { id + "=" + String($0) }
}
out["regionCurrency"] = regions.compactMap { r -> String? in
  guard r.isISORegion, let c = Locale(identifier: "und_" + r.identifier).currency, c.identifier != "XXX" else { return nil }
  return r.identifier + "=" + c.identifier
}
var named: [String] = []
//NAMED
print(String(data: try! JSONSerialization.data(withJSONObject: out), encoding: .utf8)!)
'''


def swift_string(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def wrapped(items, indent="    "):
    """A long space-joined string, split into literal pieces concatenated."""
    lines, line = [], ""
    for it in items:
        piece = it + " "
        if len(line) + len(piece) > 100:
            lines.append(line)
            line = ""
        line += piece
    lines.append(line)
    lines[-1] = lines[-1].rstrip()
    return (" +\n" + indent).join(swift_string(l) for l in lines)


def main():
    swiftc = sys.argv[1] if len(sys.argv) > 1 else "/opt/swift/usr/bin/swiftc"
    # The named values (Locale.Region.japan, Locale.LanguageCode.welsh), from
    # the module's synthesized interface.
    iface = subprocess.run([os.path.join(os.path.dirname(swiftc), "swift-synthesize-interface"), "-module-name",
                            "FoundationEssentials", "-target", "x86_64-unknown-linux-gnu", "-sdk", "/", "-I",
                            os.path.join(os.path.dirname(swiftc), "..", "lib", "swift", "linux")],
                           capture_output=True, text=True, check=True).stdout
    named = sorted(set(re.findall(r"public static (?:var|let) (\w+): Locale\.(Region|LanguageCode|Script)\b", iface)))
    prints = "\n".join('named.append("%s %s=\\(Locale.%s.%s.identifier)")' % (t, n, t, n) for n, t in named)
    program = SWIFT.replace("//NAMED", prints + '\nout["named"] = named')
    with tempfile.TemporaryDirectory() as d:
        src = os.path.join(d, "dump.swift")
        open(src, "w").write(program)
        exe = os.path.join(d, "dump")
        subprocess.run([swiftc, "-O", src, "-o", exe], check=True)
        data = json.loads(subprocess.run([exe], capture_output=True, text=True, check=True).stdout)
    # A code's low ten bits are its language: kept are the language codes
    # and the codes naming something other than their language's locale.
    lcid = {int(p.split("=", 1)[0]): p.split("=", 1)[1] for p in data["lcids"]}
    data["lcids"] = ["%d=%s" % (k, v) for k, v in sorted(lcid.items()) if k < 0x400 or v != lcid.get(k & 0x3FF)]
    data["sub"] = list(dict.fromkeys(data["sub"]))
    fields = [("available", "_availableIdentifiers"), ("languages", "_isoLanguages"), ("alpha3", "_alpha3"),
              ("regions", "_isoRegions"), ("containing", "_containingRegions"), ("continent", "_continents"),
              ("sub", "_subRegions"), ("currencies", "_isoCurrencies"), ("common", "_commonCurrencies"),
              ("abbreviations", "_zoneAbbreviations"), ("lcids", "_windowsLocales"), ("tolcid", "_windowsCodes"),
              ("regionCurrency", "_regionCurrencies")]
    out = ["// Generated by tools/gen-locale-data.py from the Linux Swift toolchain's",
           "// Foundation (ICU's CLDR data); edit that, not this. Space-separated",
           "// lists, and relations as key=value.",
           "",
           "extension Locale {"]
    for key, name in fields:
        out.append("  internal static let %s: String =" % name)
        out.append("    " + wrapped(data[key]))
    out.append("  internal static let _timeZoneDataVersion = %s" % swift_string(data["tzversion"]))
    out.append("}")
    for t in ("Region", "LanguageCode", "Script"):
        out.append("")
        out.append("extension Locale.%s {" % t)
        for entry in data["named"]:
            kind, rest = entry.split(" ", 1)
            name, ident = rest.split("=", 1)
            if kind == t and name not in ("unknown", "unidentified", "uncoded", "multiple", "unavailable"):
                out.append('  public static var %s: Locale.%s { return Locale.%s(%s) }' % (name, t, t, swift_string(ident)))
        out.append("}")
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "frameworks", "Foundation", "swift",
                        "LocaleData.swift")
    open(path, "w").write("\n".join(out) + "\n")
    sub_keys = {entry.split("=", 1)[0] for entry in data["sub"]}
    countries = sorted(r for r in data["regions"] if len(r) == 2 and r.isalpha() and r not in sub_keys)
    c_path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..",
                          "src", "frameworks", "corefoundation", "locale_ids.h")
    c_tables = [
        ("cf_locale_ids", data["available"]),
        ("cf_iso_language_codes", data["languages"]),
        ("cf_iso_country_codes", countries),
        ("cf_iso_currency_codes", data["currencies"]),
        ("cf_common_iso_currency_codes", data["common"]),
    ]
    c_out = ["/* Generated by tools/gen-locale-data.py; see LocaleData.swift. */"]
    for cname, items in c_tables:
        c_out.append("static const char *const %s[] = {" % cname)
        for i in range(0, len(items), 8):
            c_out.append("    " + ", ".join(swift_string(x) for x in items[i:i + 8]) + ",")
        c_out.append("};")
    with open(c_path, "w") as f:
        f.write("\n".join(c_out) + "\n")
    print("wrote %s: %s" % (os.path.normpath(path), ", ".join("%s %d" % (k, len(data[k])) for k, _ in fields)))


if __name__ == "__main__":
    main()
