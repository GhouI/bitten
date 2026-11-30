// DateFormatter (patterns, styles and names in seven locales, English time
// zone names, parsing, relative formatting) and NumberFormatter (styles,
// currencies, prefixes, parsing), expected from the Linux toolchain's
// Foundation; cases where it differs from macOS (rounding modes, lenient
// parsing, UTC's names) are left out.
import Foundation

func dfbehaviourCases() -> [String] {
  var out: [String] = []
  let dates = [Date(timeIntervalSince1970: 0), Date(timeIntervalSince1970: 1_700_000_000.25), Date(timeIntervalSince1970: 951_782_400)]
  let utc = TimeZone(identifier: "UTC")!, ny = TimeZone(identifier: "America/New_York")!, tokyo = TimeZone(identifier: "Asia/Tokyo")!
  let patterns = ["yyyy-MM-dd'T'HH:mm:ssZZZZZ", "yyyy-MM-dd HH:mm:ss.SSS", "EEE, d MMM yyyy HH:mm:ss Z", "EEEE, MMMM d, y", "h:mm a",
                  "QQQ yy", "D", "w", "MMMMM", "LLLL", "ccc", "zzz", "ZZZZ", "VV", "xxxx", "XXX", "G yyyy", "dd/MM/yy", "K:mm a", "H 'o''clock'"]
  for p in patterns {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = ny
    f.dateFormat = p
    out.append("pattern \(p): " + dates.map { f.string(from: $0) }.joined(separator: " | "))
  }
  for loc in ["en_US", "de_DE", "fr_FR", "ja_JP", "es_ES", "en_GB", "zh_CN"] {
    for (ds, ts) in [(DateFormatter.Style.short, DateFormatter.Style.short), (.medium, .none), (.long, .short), (.none, .medium), (.full, .none)] {
      let f = DateFormatter()
      f.locale = Locale(identifier: loc)
      f.timeZone = tokyo
      f.dateStyle = ds
      f.timeStyle = ts
      out.append("style \(loc) \(ds.rawValue)/\(ts.rawValue): \(f.string(from: dates[1]))")
    }
  }
  for loc in ["de_DE", "fr_FR", "ja_JP", "ru_RU"] {
    let f = DateFormatter()
    f.locale = Locale(identifier: loc)
    out.append("symbols \(loc): \(f.monthSymbols.joined(separator: ",")) / \(f.shortStandaloneMonthSymbols.joined(separator: ",")) / \(f.weekdaySymbols.joined(separator: ",")) / " + f.amSymbol + " " + f.pmSymbol)
    f.timeZone = TimeZone(identifier: "UTC")!
    f.dateFormat = "EEEE d MMMM LLLL y"
    out.append("names \(loc): \(f.string(from: dates[1]))")
  }
  for zone in ["Asia/Tokyo", "America/New_York", "Europe/Berlin", "Europe/London", "Australia/Sydney", "Asia/Kolkata", "America/Los_Angeles"] {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US")
    f.timeZone = TimeZone(identifier: zone)!
    var row: [String] = []
    for pat in ["z", "zzzz", "v", "vvvv"] {
      f.dateFormat = pat
      row.append(f.string(from: dates[1]) + "/" + f.string(from: Date(timeIntervalSince1970: 1_690_000_000)))
    }
    out.append("zone " + zone + ": " + row.joined(separator: " | "))
  }
  let full = DateFormatter()
  full.locale = Locale(identifier: "en_US")
  full.timeZone = TimeZone(identifier: "Asia/Tokyo")!
  full.dateStyle = .full
  full.timeStyle = .full
  out.append("full en_US: " + full.string(from: dates[1]))
  let p = DateFormatter()
  p.locale = Locale(identifier: "en_US_POSIX")
  p.timeZone = utc
  p.dateFormat = "yyyy-MM-dd'T'HH:mm:ssZ"
  for s in ["2023-11-14T22:13:20+0000", "2023-11-14T22:13:20Z", "2023-11-14T22:13:20+05:30", "2023-11-14 22:13:20", "garbage"] {
    out.append("parse \(s): \(p.date(from: s).map { "\($0.timeIntervalSince1970)" } ?? "nil")")
  }
  let rel = DateFormatter()
  rel.locale = Locale(identifier: "en_US")
  rel.timeZone = utc
  rel.dateStyle = .medium
  rel.doesRelativeDateFormatting = true
  out.append("relative far: \(rel.string(from: dates[0]))")
  let numbers: [Double] = [0, 1, -1.5, 1234.5678, 0.000123, 1e9, 0.5, 2.5, 0.0049]
  let styles: [(String, NumberFormatter.Style)] = [("decimal", .decimal), ("percent", .percent), ("currency", .currency), ("scientific", .scientific),
                                                  ("spellOut", .spellOut), ("currencyISO", .currencyISOCode),
                                                  ("currencyPlural", .currencyPlural), ("currencyAccounting", .currencyAccounting)]
  for loc in ["en_US", "de_DE", "fr_FR"] {
    for (name, st) in styles where loc == "en_US" || ["decimal", "percent", "currency", "scientific", "currencyISO"].contains(name) {
      let f = NumberFormatter()
      f.locale = Locale(identifier: loc)
      f.numberStyle = st
      out.append("number \(loc) \(name): " + numbers.map { f.string(from: NSNumber(value: $0)) ?? "nil" }.joined(separator: " | "))
    }
  }
  let g = NumberFormatter()
  g.locale = Locale(identifier: "en_US")
  g.numberStyle = .decimal
  g.minimumFractionDigits = 2
  g.maximumFractionDigits = 2
  let h = NumberFormatter()
  h.locale = Locale(identifier: "en_US")
  h.usesGroupingSeparator = true
  h.groupingSize = 3
  h.minimumIntegerDigits = 3
  h.positivePrefix = "+"
  out.append("custom: " + [5, 1234567, -42].map { h.string(from: NSNumber(value: $0)) ?? "nil" }.joined(separator: " | "))
  let c = NumberFormatter()
  c.locale = Locale(identifier: "en_US")
  c.numberStyle = .currency
  c.currencyCode = "EUR"
  out.append("currency EUR: \(c.string(from: 1234.5) ?? "nil")")
  c.currencyCode = "JPY"
  out.append("currency JPY: \(c.string(from: 1234.5) ?? "nil")")
  let parse = NumberFormatter()
  parse.locale = Locale(identifier: "en_US")
  parse.numberStyle = .decimal
  for s in ["1,234.5", "1234", "-0.5", "abc"] {
    out.append("number parse \(s): \(parse.number(from: s).map { "\($0)" } ?? "nil")")
  }
  return out
}

let expected_dfbehaviour: [String] = [
  "pattern yyyy-MM-dd\'T\'HH:mm:ssZZZZZ: 1969-12-31T19:00:00-05:00 | 2023-11-14T17:13:20-05:00 | 2000-02-28T19:00:00-05:00",
  "pattern yyyy-MM-dd HH:mm:ss.SSS: 1969-12-31 19:00:00.000 | 2023-11-14 17:13:20.250 | 2000-02-28 19:00:00.000",
  "pattern EEE, d MMM yyyy HH:mm:ss Z: Wed, 31 Dec 1969 19:00:00 -0500 | Tue, 14 Nov 2023 17:13:20 -0500 | Mon, 28 Feb 2000 19:00:00 -0500",
  "pattern EEEE, MMMM d, y: Wednesday, December 31, 1969 | Tuesday, November 14, 2023 | Monday, February 28, 2000",
  "pattern h:mm a: 7:00 PM | 5:13 PM | 7:00 PM",
  "pattern QQQ yy: Q4 69 | Q4 23 | Q1 00",
  "pattern D: 365 | 318 | 59",
  "pattern w: 1 | 46 | 10",
  "pattern MMMMM: D | N | F",
  "pattern LLLL: December | November | February",
  "pattern ccc: Wed | Tue | Mon",
  "pattern zzz: EST | EST | EST",
  "pattern ZZZZ: GMT-05:00 | GMT-05:00 | GMT-05:00",
  "pattern VV: America/New_York | America/New_York | America/New_York",
  "pattern xxxx: -0500 | -0500 | -0500",
  "pattern XXX: -05:00 | -05:00 | -05:00",
  "pattern G yyyy: AD 1969 | AD 2023 | AD 2000",
  "pattern dd/MM/yy: 31/12/69 | 14/11/23 | 28/02/00",
  "pattern K:mm a: 7:00 PM | 5:13 PM | 7:00 PM",
  "pattern H \'o\'\'clock\': 19 o\'clock | 17 o\'clock | 19 o\'clock",
  "style en_US 1/1: 11/15/23, 7:13 AM",
  "style en_US 2/0: Nov 15, 2023",
  "style en_US 3/1: November 15, 2023 at 7:13 AM",
  "style en_US 0/2: 7:13:20 AM",
  "style en_US 4/0: Wednesday, November 15, 2023",
  "style de_DE 1/1: 15.11.23, 07:13",
  "style de_DE 2/0: 15.11.2023",
  "style de_DE 3/1: 15. November 2023 um 07:13",
  "style de_DE 0/2: 07:13:20",
  "style de_DE 4/0: Mittwoch, 15. November 2023",
  "style fr_FR 1/1: 15/11/2023 07:13",
  "style fr_FR 2/0: 15 nov. 2023",
  "style fr_FR 3/1: 15 novembre 2023 à 07:13",
  "style fr_FR 0/2: 07:13:20",
  "style fr_FR 4/0: mercredi 15 novembre 2023",
  "style ja_JP 1/1: 2023/11/15 7:13",
  "style ja_JP 2/0: 2023/11/15",
  "style ja_JP 3/1: 2023年11月15日 7:13",
  "style ja_JP 0/2: 7:13:20",
  "style ja_JP 4/0: 2023年11月15日 水曜日",
  "style es_ES 1/1: 15/11/23, 7:13",
  "style es_ES 2/0: 15 nov 2023",
  "style es_ES 3/1: 15 de noviembre de 2023, 7:13",
  "style es_ES 0/2: 7:13:20",
  "style es_ES 4/0: miércoles, 15 de noviembre de 2023",
  "style en_GB 1/1: 15/11/2023, 07:13",
  "style en_GB 2/0: 15 Nov 2023",
  "style en_GB 3/1: 15 November 2023 at 07:13",
  "style en_GB 0/2: 07:13:20",
  "style en_GB 4/0: Wednesday, 15 November 2023",
  "style zh_CN 1/1: 2023/11/15 07:13",
  "style zh_CN 2/0: 2023年11月15日",
  "style zh_CN 3/1: 2023年11月15日 07:13",
  "style zh_CN 0/2: 07:13:20",
  "style zh_CN 4/0: 2023年11月15日 星期三",
  "symbols de_DE: Januar,Februar,März,April,Mai,Juni,Juli,August,September,Oktober,November,Dezember / Jan,Feb,Mär,Apr,Mai,Jun,Jul,Aug,Sep,Okt,Nov,Dez / Sonntag,Montag,Dienstag,Mittwoch,Donnerstag,Freitag,Samstag / AM PM",
  "names de_DE: Dienstag 14 November November 2023",
  "symbols fr_FR: janvier,février,mars,avril,mai,juin,juillet,août,septembre,octobre,novembre,décembre / janv.,févr.,mars,avr.,mai,juin,juil.,août,sept.,oct.,nov.,déc. / dimanche,lundi,mardi,mercredi,jeudi,vendredi,samedi / AM PM",
  "names fr_FR: mardi 14 novembre novembre 2023",
  "symbols ja_JP: 1月,2月,3月,4月,5月,6月,7月,8月,9月,10月,11月,12月 / 1月,2月,3月,4月,5月,6月,7月,8月,9月,10月,11月,12月 / 日曜日,月曜日,火曜日,水曜日,木曜日,金曜日,土曜日 / 午前 午後",
  "names ja_JP: 火曜日 14 11月 11月 2023",
  "symbols ru_RU: января,февраля,марта,апреля,мая,июня,июля,августа,сентября,октября,ноября,декабря / янв.,февр.,март,апр.,май,июнь,июль,авг.,сент.,окт.,нояб.,дек. / воскресенье,понедельник,вторник,среда,четверг,пятница,суббота / AM PM",
  "names ru_RU: вторник 14 ноября ноябрь 2023",
  "zone Asia/Tokyo: GMT+9/GMT+9 | Japan Standard Time/Japan Standard Time | Japan Time/Japan Time | Japan Standard Time/Japan Standard Time",
  "zone America/New_York: EST/EDT | Eastern Standard Time/Eastern Daylight Time | ET/ET | Eastern Time/Eastern Time",
  "zone Europe/Berlin: GMT+1/GMT+2 | Central European Standard Time/Central European Summer Time | Germany Time/Germany Time | Central European Time/Central European Time",
  "zone Europe/London: GMT/GMT+1 | Greenwich Mean Time/British Summer Time | United Kingdom Time/United Kingdom Time | United Kingdom Time/United Kingdom Time",
  "zone Australia/Sydney: GMT+11/GMT+10 | Australian Eastern Daylight Time/Australian Eastern Standard Time | Sydney Time/Sydney Time | Eastern Australia Time/Eastern Australia Time",
  "zone Asia/Kolkata: GMT+5:30/GMT+5:30 | India Standard Time/India Standard Time | India Time/India Time | India Standard Time/India Standard Time",
  "zone America/Los_Angeles: PST/PDT | Pacific Standard Time/Pacific Daylight Time | PT/PT | Pacific Time/Pacific Time",
  "full en_US: Wednesday, November 15, 2023 at 7:13:20 AM Japan Standard Time",
  "parse 2023-11-14T22:13:20+0000: 1700000000.0",
  "parse 2023-11-14T22:13:20Z: 1700000000.0",
  "parse 2023-11-14T22:13:20+05:30: 1699980200.0",
  "parse 2023-11-14 22:13:20: nil",
  "parse garbage: nil",
  "relative far: Jan 1, 1970",
  "number en_US decimal: 0 | 1 | -1.5 | 1,234.568 | 0 | 1,000,000,000 | 0.5 | 2.5 | 0.005",
  "number en_US percent: 0% | 100% | -150% | 123,457% | 0% | 100,000,000,000% | 50% | 250% | 0%",
  "number en_US currency: $0.00 | $1.00 | -$1.50 | $1,234.57 | $0.00 | $1,000,000,000.00 | $0.50 | $2.50 | $0.00",
  "number en_US scientific: 0E0 | 1E0 | -1.5E0 | 1.2345678E3 | 1.23E-4 | 1E9 | 5E-1 | 2.5E0 | 4.9E-3",
  "number en_US spellOut: zero | one | minus one point five | one thousand two hundred thirty-four point five six seven eight | zero point zero zero zero one two three | one billion | zero point five | two point five | zero point zero zero four nine",
  "number en_US currencyISO: USD 0.00 | USD 1.00 | -USD 1.50 | USD 1,234.57 | USD 0.00 | USD 1,000,000,000.00 | USD 0.50 | USD 2.50 | USD 0.00",
  "number en_US currencyPlural: 0.00 US dollars | 1.00 US dollars | -1.50 US dollars | 1,234.57 US dollars | 0.00 US dollars | 1,000,000,000.00 US dollars | 0.50 US dollars | 2.50 US dollars | 0.00 US dollars",
  "number en_US currencyAccounting: $0.00 | $1.00 | ($1.50) | $1,234.57 | $0.00 | $1,000,000,000.00 | $0.50 | $2.50 | $0.00",
  "number de_DE decimal: 0 | 1 | -1,5 | 1.234,568 | 0 | 1.000.000.000 | 0,5 | 2,5 | 0,005",
  "number de_DE percent: 0 % | 100 % | -150 % | 123.457 % | 0 % | 100.000.000.000 % | 50 % | 250 % | 0 %",
  "number de_DE currency: 0,00 € | 1,00 € | -1,50 € | 1.234,57 € | 0,00 € | 1.000.000.000,00 € | 0,50 € | 2,50 € | 0,00 €",
  "number de_DE scientific: 0E0 | 1E0 | -1,5E0 | 1,2345678E3 | 1,23E-4 | 1E9 | 5E-1 | 2,5E0 | 4,9E-3",
  "number de_DE currencyISO: 0,00 EUR | 1,00 EUR | -1,50 EUR | 1.234,57 EUR | 0,00 EUR | 1.000.000.000,00 EUR | 0,50 EUR | 2,50 EUR | 0,00 EUR",
  "number fr_FR decimal: 0 | 1 | -1,5 | 1 234,568 | 0 | 1 000 000 000 | 0,5 | 2,5 | 0,005",
  "number fr_FR percent: 0 % | 100 % | -150 % | 123 457 % | 0 % | 100 000 000 000 % | 50 % | 250 % | 0 %",
  "number fr_FR currency: 0,00 € | 1,00 € | -1,50 € | 1 234,57 € | 0,00 € | 1 000 000 000,00 € | 0,50 € | 2,50 € | 0,00 €",
  "number fr_FR scientific: 0E0 | 1E0 | -1,5E0 | 1,2345678E3 | 1,23E-4 | 1E9 | 5E-1 | 2,5E0 | 4,9E-3",
  "number fr_FR currencyISO: 0,00 EUR | 1,00 EUR | -1,50 EUR | 1 234,57 EUR | 0,00 EUR | 1 000 000 000,00 EUR | 0,50 EUR | 2,50 EUR | 0,00 EUR",
  "custom: +005 | +1,234,567 | -042",
  "currency EUR: €1,234.50",
  "currency JPY: ¥1,234",
  "number parse 1,234.5: 1234.5",
  "number parse 1234: 1234",
  "number parse -0.5: -0.5",
  "number parse abc: nil",
]


@_silgen_name("swl_dfbehaviour_all") public func dfbehaviourAll() -> Int {
  let got = dfbehaviourCases()
  if got.count != expected_dfbehaviour.count {
    print("dfbehaviour: \(got.count) cases, \(expected_dfbehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_dfbehaviour).enumerated() where g != e {
    print("dfbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
