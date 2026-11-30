// Date.AnchoredRelativeFormatStyle (dates around a fixed anchor, allowed
// fields) and language directions; expected from the native toolchain.
import Foundation

func anbehaviourCases() -> [String] {
  var out: [String] = []
  let gmt = TimeZone(identifier: "GMT")!
  var cal = Calendar(identifier: .gregorian); cal.timeZone = gmt
  let anchor = cal.date(from: DateComponents(year: 2024, month: 3, day: 15, hour: 12, minute: 0))!
  let offsets: [Double] = [-1, 30, -90, 3600 * 1.6, -3600 * 23, 86400 * 1.2, -86400 * 2.6, 86400 * 6, 86400 * 9, -86400 * 35,
                           86400 * 70, 86400 * 400, -86400 * 800, 0]
  for id in ["en_US", "de_DE", "fr_FR", "ja_JP", "ru_RU"] {
    let l = Locale(identifier: id)
    for (pn, p) in [("named", Date.AnchoredRelativeFormatStyle.Presentation.named), ("numeric", .numeric)] {
      let st = Date.AnchoredRelativeFormatStyle(anchor: anchor, presentation: p, unitsStyle: .wide, locale: l, calendar: cal)
      out.append("\(id) \(pn): " + offsets.map { st.format(anchor.addingTimeInterval($0)) }.joined(separator: " | "))
    }
  }
  let us = Locale(identifier: "en_US")
  let fieldSets: [(String, Set<Date.AnchoredRelativeFormatStyle.Field>)] = [
    ("days", [.day]), ("hours+minutes", [.hour, .minute]), ("weeks+days", [.week, .day]), ("months", [.month]),
    ("years+seconds", [.year, .second]), ("none", []),
  ]
  for (n, fs) in fieldSets {
    let st = Date.AnchoredRelativeFormatStyle(anchor: anchor, allowedFields: fs, presentation: .numeric, unitsStyle: .abbreviated,
                                              locale: us, calendar: cal)
    out.append("allowed \(n): " + offsets.map { st.format(anchor.addingTimeInterval($0)) }.joined(separator: " | "))
  }
  var named = Date.AnchoredRelativeFormatStyle(anchor: anchor, presentation: .named, locale: us, calendar: cal)
  named.capitalizationContext = .beginningOfSentence
  out.append("capitalized: \(named.format(anchor.addingTimeInterval(86400))) \(named.format(anchor.addingTimeInterval(-86400 * 7)))")
  for lang in ["en", "ar", "he", "fa", "ur", "dv", "en-US", "ja", "zh-Hant", "sr-Latn", "az-Arab", "pa-Arab", "ckb", "yi", "syr", ""] {
    let language = Locale.Language(identifier: lang)
    out.append("direction \(lang): \(language.characterDirection.rawValue) \(language.lineLayoutDirection.rawValue) \(Locale.characterDirection(forLanguage: lang).rawValue) \(Locale.lineDirection(forLanguage: lang).rawValue)")
  }
  return out
}

let expected_anbehaviour: [String] = [
  "en_US named: in 1 second | 30 seconds ago | in 2 minutes | 2 hours ago | in 23 hours | yesterday | in 3 days | 6 days ago | 2 weeks ago | next month | 2 months ago | last year | in 2 years | now",
  "en_US numeric: in 1 second | 30 seconds ago | in 2 minutes | 2 hours ago | in 23 hours | 1 day ago | in 3 days | 6 days ago | 2 weeks ago | in 1 month | 2 months ago | 1 year ago | in 2 years | in 0 seconds",
  "de_DE named: in 1 Sekunde | vor 30 Sekunden | in 2 Minuten | vor 2 Stunden | in 23 Stunden | gestern | in 3 Tagen | vor 6 Tagen | vor 2 Wochen | nächsten Monat | vor 2 Monaten | letztes Jahr | in 2 Jahren | jetzt",
  "de_DE numeric: in 1 Sekunde | vor 30 Sekunden | in 2 Minuten | vor 2 Stunden | in 23 Stunden | vor 1 Tag | in 3 Tagen | vor 6 Tagen | vor 2 Wochen | in 1 Monat | vor 2 Monaten | vor 1 Jahr | in 2 Jahren | in 0 Sekunden",
  "fr_FR named: dans 1 seconde | il y a 30 secondes | dans 2 minutes | il y a 2 heures | dans 23 heures | hier | dans 3 jours | il y a 6 jours | il y a 2 semaines | le mois prochain | il y a 2 mois | l’année dernière | dans 2 ans | maintenant",
  "fr_FR numeric: dans 1 seconde | il y a 30 secondes | dans 2 minutes | il y a 2 heures | dans 23 heures | il y a 1 jour | dans 3 jours | il y a 6 jours | il y a 2 semaines | dans 1 mois | il y a 2 mois | il y a 1 an | dans 2 ans | dans 0 seconde",
  "ja_JP named: 1 秒後 | 30 秒前 | 2 分後 | 2 時間前 | 23 時間後 | 昨日 | 3 日後 | 6 日前 | 2 週間前 | 来月 | 2 か月前 | 昨年 | 2 年後 | 今",
  "ja_JP numeric: 1 秒後 | 30 秒前 | 2 分後 | 2 時間前 | 23 時間後 | 1 日前 | 3 日後 | 6 日前 | 2 週間前 | 1 か月後 | 2 か月前 | 1 年前 | 2 年後 | 0 秒後",
  "ru_RU named: через 1 секунду | 30 секунд назад | через 2 минуты | 2 часа назад | через 23 часа | вчера | через 3 дня | 6 дней назад | 2 недели назад | в следующем месяце | 2 месяца назад | в прошлом году | через 2 года | сейчас",
  "ru_RU numeric: через 1 секунду | 30 секунд назад | через 2 минуты | 2 часа назад | через 23 часа | 1 день назад | через 3 дня | 6 дней назад | 2 недели назад | через 1 месяц | 2 месяца назад | 1 год назад | через 2 года | через 0 секунд",
  "allowed days: in 0 days | in 0 days | in 0 days | in 0 days | in 1 day | 1 day ago | in 3 days | 6 days ago | 9 days ago | in 35 days | 70 days ago | 400 days ago | in 800 days | in 0 days",
  "allowed hours+minutes: in 0 min. | 1 min. ago | in 2 min. | 2 hr. ago | in 23 hr. | 29 hr. ago | in 62 hr. | 144 hr. ago | 216 hr. ago | in 840 hr. | 1,680 hr. ago | 9,600 hr. ago | in 19,200 hr. | in 0 min.",
  "allowed weeks+days: in 0 days | in 0 days | in 0 days | in 0 days | in 1 day | 1 day ago | in 3 days | 6 days ago | 2 wk. ago | in 5 wk. | 10 wk. ago | 57 wk. ago | in 114 wk. | in 0 days",
  "allowed months: in 0 mo. | in 0 mo. | in 0 mo. | in 0 mo. | in 0 mo. | in 0 mo. | in 0 mo. | in 0 mo. | in 0 mo. | in 1 mo. | 2 mo. ago | 13 mo. ago | in 26 mo. | in 0 mo.",
  "allowed years+seconds: in 1 sec. | 30 sec. ago | in 90 sec. | 5,760 sec. ago | in 82,800 sec. | 103,680 sec. ago | in 224,640 sec. | 518,400 sec. ago | 777,600 sec. ago | in 3,024,000 sec. | 6,048,000 sec. ago | 1 yr. ago | in 2 yr. | in 0 sec.",
  "allowed none:  |  |  |  |  |  |  |  |  |  |  |  |  | ",
  "capitalized: Yesterday Next week",
  "direction en: 1 3 1 3",
  "direction ar: 2 3 2 3",
  "direction he: 2 3 2 3",
  "direction fa: 2 3 2 3",
  "direction ur: 2 3 2 3",
  "direction dv: 2 3 2 3",
  "direction en-US: 1 3 1 3",
  "direction ja: 1 3 1 3",
  "direction zh-Hant: 1 3 1 3",
  "direction sr-Latn: 1 3 1 3",
  "direction az-Arab: 1 3 1 3",
  "direction pa-Arab: 2 3 2 3",
  "direction ckb: 2 3 2 3",
  "direction yi: 2 3 2 3",
  "direction syr: 2 3 2 3",
  "direction : 1 3 1 3",
]


@_silgen_name("swl_anbehaviour_all") public func anbehaviourAll() -> Int {
  let got = anbehaviourCases()
  if got.count != expected_anbehaviour.count {
    print("anbehaviour: \(got.count) cases, \(expected_anbehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_anbehaviour).enumerated() where g != e {
    print("anbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
