// Date.IntervalFormatStyle: ranges differing in each field, in ten locales and
// several styles; expected from the native toolchain.
import Foundation

func ivbehaviourCases() -> [String] {
  var out: [String] = []
  let gmt = TimeZone(identifier: "GMT")!
  var cal = Calendar(identifier: .gregorian); cal.timeZone = gmt
  func at(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int) -> Date {
    return cal.date(from: DateComponents(year: 2024 + y, month: mo, day: d, hour: h, minute: mi))!
  }
  // ranges differing in each field, with ordinary values
  let start = at(0, 3, 5, 10, 30)
  let ranges: [(String, Date)] = [("same", start), ("min", at(0, 3, 5, 10, 45)), ("hour", at(0, 3, 5, 11, 15)),
                                  ("ampm", at(0, 3, 5, 14, 0)), ("day", at(0, 3, 9, 9, 0)), ("month", at(0, 7, 1, 8, 0)),
                                  ("year", at(1, 1, 2, 8, 0))]
  for id in ["en_US", "en_GB", "de_DE", "fr_FR", "ja_JP", "es_ES", "ru_RU", "zh_CN", "it_IT", "ko_KR"] {
    let l = Locale(identifier: id)
    let styles: [(String, Date.IntervalFormatStyle)] = [
      ("default", Date.IntervalFormatStyle(locale: l, calendar: cal, timeZone: gmt)),
      ("abbr", Date.IntervalFormatStyle(date: .abbreviated, time: .omitted, locale: l, calendar: cal, timeZone: gmt)),
      ("long", Date.IntervalFormatStyle(date: .long, time: .omitted, locale: l, calendar: cal, timeZone: gmt)),
      ("complete", Date.IntervalFormatStyle(date: .complete, time: .omitted, locale: l, calendar: cal, timeZone: gmt)),
      ("abbr+short", Date.IntervalFormatStyle(date: .abbreviated, time: .shortened, locale: l, calendar: cal, timeZone: gmt)),
      ("time", Date.IntervalFormatStyle(date: .omitted, time: .shortened, locale: l, calendar: cal, timeZone: gmt)),
      ("monthday", Date.IntervalFormatStyle(locale: l, calendar: cal, timeZone: gmt).month().day()),
      ("monthyear", Date.IntervalFormatStyle(locale: l, calendar: cal, timeZone: gmt).month(.wide).year()),
    ]
    for (sn, st) in styles {
      out.append("\(id) \(sn): " + ranges.map { (start..<$0.1).formatted(st) }.joined(separator: " | "))
    }
  }
  return out
}

let expected_ivbehaviour: [String] = [
  "en_US default: 3/5/2024, 10:30 AM | 3/5/2024, 10:30 – 10:45 AM | 3/5/2024, 10:30 – 11:15 AM | 3/5/2024, 10:30 AM – 2:00 PM | 3/5/2024, 10:30 AM – 3/9/2024, 9:00 AM | 3/5/2024, 10:30 AM – 7/1/2024, 8:00 AM | 3/5/2024, 10:30 AM – 1/2/2025, 8:00 AM",
  "en_US abbr: Mar 5, 2024 | Mar 5, 2024 | Mar 5, 2024 | Mar 5, 2024 | Mar 5 – 9, 2024 | Mar 5 – Jul 1, 2024 | Mar 5, 2024 – Jan 2, 2025",
  "en_US long: March 5, 2024 | March 5, 2024 | March 5, 2024 | March 5, 2024 | March 5 – 9, 2024 | March 5 – July 1, 2024 | March 5, 2024 – January 2, 2025",
  "en_US complete: Tuesday, March 5, 2024 | Tuesday, March 5, 2024 | Tuesday, March 5, 2024 | Tuesday, March 5, 2024 | Tuesday, March 5 – Saturday, March 9, 2024 | Tuesday, March 5 – Monday, July 1, 2024 | Tuesday, March 5, 2024 – Thursday, January 2, 2025",
  "en_US abbr+short: Mar 5, 2024 at 10:30 AM | Mar 5, 2024, 10:30 – 10:45 AM | Mar 5, 2024, 10:30 – 11:15 AM | Mar 5, 2024, 10:30 AM – 2:00 PM | Mar 5, 2024 at 10:30 AM – Mar 9, 2024 at 9:00 AM | Mar 5, 2024 at 10:30 AM – Jul 1, 2024 at 8:00 AM | Mar 5, 2024 at 10:30 AM – Jan 2, 2025 at 8:00 AM",
  "en_US time: 10:30 AM | 10:30 – 10:45 AM | 10:30 – 11:15 AM | 10:30 AM – 2:00 PM | 3/5/2024, 10:30 AM – 3/9/2024, 9:00 AM | 3/5/2024, 10:30 AM – 7/1/2024, 8:00 AM | 3/5/2024, 10:30 AM – 1/2/2025, 8:00 AM",
  "en_US monthday: Mar 5 | Mar 5 | Mar 5 | Mar 5 | Mar 5 – 9 | Mar 5 – Jul 1 | Mar 5, 2024 – Jan 2, 2025",
  "en_US monthyear: March 2024 | March 2024 | March 2024 | March 2024 | March 2024 | March – July 2024 | March 2024 – January 2025",
  "en_GB default: 05/03/2024, 10:30 | 05/03/2024, 10:30 – 10:45 | 05/03/2024, 10:30 – 11:15 | 05/03/2024, 10:30 – 14:00 | 05/03/2024, 10:30 – 09/03/2024, 09:00 | 05/03/2024, 10:30 – 01/07/2024, 08:00 | 05/03/2024, 10:30 – 02/01/2025, 08:00",
  "en_GB abbr: 5 Mar 2024 | 5 Mar 2024 | 5 Mar 2024 | 5 Mar 2024 | 5 – 9 Mar 2024 | 5 Mar – 1 Jul 2024 | 5 Mar 2024 – 2 Jan 2025",
  "en_GB long: 5 March 2024 | 5 March 2024 | 5 March 2024 | 5 March 2024 | 5 – 9 March 2024 | 5 March – 1 July 2024 | 5 March 2024 – 2 January 2025",
  "en_GB complete: Tuesday, 5 March 2024 | Tuesday, 5 March 2024 | Tuesday, 5 March 2024 | Tuesday, 5 March 2024 | Tuesday 5 March – Saturday 9 March 2024 | Tuesday 5 March – Monday 1 July 2024 | Tuesday 5 March 2024 – Thursday 2 January 2025",
  "en_GB abbr+short: 5 Mar 2024 at 10:30 | 5 Mar 2024, 10:30 – 10:45 | 5 Mar 2024, 10:30 – 11:15 | 5 Mar 2024, 10:30 – 14:00 | 5 Mar 2024 at 10:30 – 9 Mar 2024 at 09:00 | 5 Mar 2024 at 10:30 – 1 Jul 2024 at 08:00 | 5 Mar 2024 at 10:30 – 2 Jan 2025 at 08:00",
  "en_GB time: 10:30 | 10:30 – 10:45 | 10:30 – 11:15 | 10:30 – 14:00 | 05/03/2024, 10:30 – 09/03/2024, 09:00 | 05/03/2024, 10:30 – 01/07/2024, 08:00 | 05/03/2024, 10:30 – 02/01/2025, 08:00",
  "en_GB monthday: 5 Mar | 5 Mar | 5 Mar | 5 Mar | 5 – 9 Mar | 5 Mar – 1 Jul | 5 Mar 2024 – 2 Jan 2025",
  "en_GB monthyear: March 2024 | March 2024 | March 2024 | March 2024 | March 2024 | March – July 2024 | March 2024 – January 2025",
  "de_DE default: 5.3.2024, 10:30 | 5.3.2024, 10:30–10:45 Uhr | 5.3.2024, 10:30–11:15 Uhr | 5.3.2024, 10:30–14:00 Uhr | 5.3.2024, 10:30 – 9.3.2024, 09:00 | 5.3.2024, 10:30 – 1.7.2024, 08:00 | 5.3.2024, 10:30 – 2.1.2025, 08:00",
  "de_DE abbr: 5. März 2024 | 5. März 2024 | 5. März 2024 | 5. März 2024 | 5.–9. März 2024 | 5. März – 1. Juli 2024 | 5. März 2024 – 2. Jan. 2025",
  "de_DE long: 5. März 2024 | 5. März 2024 | 5. März 2024 | 5. März 2024 | 5.–9. März 2024 | 5. März – 1. Juli 2024 | 5. März 2024 – 2. Januar 2025",
  "de_DE complete: Dienstag, 5. März 2024 | Dienstag, 5. März 2024 | Dienstag, 5. März 2024 | Dienstag, 5. März 2024 | Dienstag, 5. – Samstag, 9. März 2024 | Dienstag, 5. März – Montag, 1. Juli 2024 | Dienstag, 5. März 2024 – Donnerstag, 2. Januar 2025",
  "de_DE abbr+short: 5. März 2024, 10:30 | 5. März 2024, 10:30–10:45 Uhr | 5. März 2024, 10:30–11:15 Uhr | 5. März 2024, 10:30–14:00 Uhr | 5. März 2024, 10:30 – 9. März 2024, 09:00 | 5. März 2024, 10:30 – 1. Juli 2024, 08:00 | 5. März 2024, 10:30 – 2. Jan. 2025, 08:00",
  "de_DE time: 10:30 | 10:30–10:45 Uhr | 10:30–11:15 Uhr | 10:30–14:00 Uhr | 5.3.2024, 10:30 – 9.3.2024, 09:00 | 5.3.2024, 10:30 – 1.7.2024, 08:00 | 5.3.2024, 10:30 – 2.1.2025, 08:00",
  "de_DE monthday: 5. März | 5. März | 5. März | 5. März | 5.–9. März | 5. März – 1. Juli | 5. März 2024 – 2. Jan. 2025",
  "de_DE monthyear: März 2024 | März 2024 | März 2024 | März 2024 | März 2024 | März–Juli 2024 | März 2024 – Januar 2025",
  "fr_FR default: 05/03/2024 10:30 | 05/03/2024, 10:30 – 10:45 | 05/03/2024, 10:30 – 11:15 | 05/03/2024, 10:30 – 14:00 | 05/03/2024 10:30 – 09/03/2024 09:00 | 05/03/2024 10:30 – 01/07/2024 08:00 | 05/03/2024 10:30 – 02/01/2025 08:00",
  "fr_FR abbr: 5 mars 2024 | 5 mars 2024 | 5 mars 2024 | 5 mars 2024 | 5–9 mars 2024 | 5 mars – 1 juil. 2024 | 5 mars 2024 – 2 janv. 2025",
  "fr_FR long: 5 mars 2024 | 5 mars 2024 | 5 mars 2024 | 5 mars 2024 | 5–9 mars 2024 | 5 mars – 1 juillet 2024 | 5 mars 2024 – 2 janvier 2025",
  "fr_FR complete: mardi 5 mars 2024 | mardi 5 mars 2024 | mardi 5 mars 2024 | mardi 5 mars 2024 | mardi 5 – samedi 9 mars 2024 | mardi 5 mars – lundi 1 juillet 2024 | mardi 5 mars 2024 – jeudi 2 janvier 2025",
  "fr_FR abbr+short: 5 mars 2024 à 10:30 | 5 mars 2024, 10:30 – 10:45 | 5 mars 2024, 10:30 – 11:15 | 5 mars 2024, 10:30 – 14:00 | 5 mars 2024 à 10:30 – 9 mars 2024 à 09:00 | 5 mars 2024 à 10:30 – 1 juil. 2024 à 08:00 | 5 mars 2024 à 10:30 – 2 janv. 2025 à 08:00",
  "fr_FR time: 10:30 | 10:30 – 10:45 | 10:30 – 11:15 | 10:30 – 14:00 | 05/03/2024 10:30 – 09/03/2024 09:00 | 05/03/2024 10:30 – 01/07/2024 08:00 | 05/03/2024 10:30 – 02/01/2025 08:00",
  "fr_FR monthday: 5 mars | 5 mars | 5 mars | 5 mars | 5–9 mars | 5 mars – 1 juil. | 5 mars 2024 – 2 janv. 2025",
  "fr_FR monthyear: mars 2024 | mars 2024 | mars 2024 | mars 2024 | mars 2024 | mars – juillet 2024 | mars 2024 – janvier 2025",
  "ja_JP default: 2024/3/5 10:30 | 2024/3/5 10時30分～10時45分 | 2024/3/5 10時30分～11時15分 | 2024/3/5 10時30分～14時00分 | 2024/3/5 10:30～2024/3/9 9:00 | 2024/3/5 10:30～2024/7/1 8:00 | 2024/3/5 10:30～2025/1/2 8:00",
  "ja_JP abbr: 2024年3月5日 | 2024年3月5日 | 2024年3月5日 | 2024年3月5日 | 2024年3月5日～9日 | 2024年3月5日～7月1日 | 2024年3月5日～2025年1月2日",
  "ja_JP long: 2024年3月5日 | 2024年3月5日 | 2024年3月5日 | 2024年3月5日 | 2024年3月5日～9日 | 2024年3月5日～7月1日 | 2024年3月5日～2025年1月2日",
  "ja_JP complete: 2024年3月5日 火曜日 | 2024年3月5日 火曜日 | 2024年3月5日 火曜日 | 2024年3月5日 火曜日 | 2024年3月5日(火曜日)～9日(土曜日) | 2024年3月5日(火曜日)～7月1日(月曜日) | 2024年3月5日(火曜日)～2025年1月2日(木曜日)",
  "ja_JP abbr+short: 2024年3月5日 10:30 | 2024年3月5日 10時30分～10時45分 | 2024年3月5日 10時30分～11時15分 | 2024年3月5日 10時30分～14時00分 | 2024年3月5日 10:30～2024年3月9日 9:00 | 2024年3月5日 10:30～2024年7月1日 8:00 | 2024年3月5日 10:30～2025年1月2日 8:00",
  "ja_JP time: 10:30 | 10時30分～10時45分 | 10時30分～11時15分 | 10時30分～14時00分 | 2024/3/5 10:30～2024/3/9 9:00 | 2024/3/5 10:30～2024/7/1 8:00 | 2024/3/5 10:30～2025/1/2 8:00",
  "ja_JP monthday: 3月5日 | 3月5日 | 3月5日 | 3月5日 | 3月5日～9日 | 3月5日～7月1日 | 2024年3月5日～2025年1月2日",
  "ja_JP monthyear: 2024年3月 | 2024年3月 | 2024年3月 | 2024年3月 | 2024年3月 | 2024年3月～7月 | 2024年3月～2025年1月",
  "es_ES default: 5/3/2024, 10:30 | 5/3/2024, 10:30 – 10:45 | 5/3/2024, 10:30 – 11:15 | 5/3/2024, 10:30 – 14:00 | 5/3/2024, 10:30 – 9/3/2024, 9:00 | 5/3/2024, 10:30 – 1/7/2024, 8:00 | 5/3/2024, 10:30 – 2/1/2025, 8:00",
  "es_ES abbr: 5 mar 2024 | 5 mar 2024 | 5 mar 2024 | 5 mar 2024 | 5 – 9 mar 2024 | 5 mar – 1 jul 2024 | 5 mar 2024 – 2 ene 2025",
  "es_ES long: 5 de marzo de 2024 | 5 de marzo de 2024 | 5 de marzo de 2024 | 5 de marzo de 2024 | 5 – 9 de marzo de 2024 | 5 de marzo – 1 de julio de 2024 | 5 de marzo de 2024 – 2 de enero de 2025",
  "es_ES complete: martes, 5 de marzo de 2024 | martes, 5 de marzo de 2024 | martes, 5 de marzo de 2024 | martes, 5 de marzo de 2024 | martes, 5 de marzo – sábado, 9 de marzo de 2024 | martes, 5 de marzo – lunes, 1 de julio de 2024 | martes, 5 de marzo de 2024 – jueves, 2 de enero de 2025",
  "es_ES abbr+short: 5 mar 2024, 10:30 | 5 mar 2024, 10:30 – 10:45 | 5 mar 2024, 10:30 – 11:15 | 5 mar 2024, 10:30 – 14:00 | 5 mar 2024, 10:30 – 9 mar 2024, 9:00 | 5 mar 2024, 10:30 – 1 jul 2024, 8:00 | 5 mar 2024, 10:30 – 2 ene 2025, 8:00",
  "es_ES time: 10:30 | 10:30 – 10:45 | 10:30 – 11:15 | 10:30 – 14:00 | 5/3/2024, 10:30 – 9/3/2024, 9:00 | 5/3/2024, 10:30 – 1/7/2024, 8:00 | 5/3/2024, 10:30 – 2/1/2025, 8:00",
  "es_ES monthday: 5 mar | 5 mar | 5 mar | 5 mar | 5 – 9 mar | 5 mar – 1 jul | 5 mar 2024 – 2 ene 2025",
  "es_ES monthyear: marzo de 2024 | marzo de 2024 | marzo de 2024 | marzo de 2024 | marzo de 2024 | marzo – julio de 2024 | marzo de 2024 – enero de 2025",
  "ru_RU default: 05.03.2024, 10:30 | 05.03.2024, 10:30—10:45 | 05.03.2024, 10:30—11:15 | 05.03.2024, 10:30—14:00 | 05.03.2024, 10:30 — 09.03.2024, 09:00 | 05.03.2024, 10:30 — 01.07.2024, 08:00 | 05.03.2024, 10:30 — 02.01.2025, 08:00",
  "ru_RU abbr: 5 марта 2024 г. | 5 марта 2024 г. | 5 марта 2024 г. | 5 марта 2024 г. | 5—9 марта 2024 г. | 5 марта — 1 июля 2024 г. | 5 марта 2024 — 2 янв. 2025 г.",
  "ru_RU long: 5 марта 2024 г. | 5 марта 2024 г. | 5 марта 2024 г. | 5 марта 2024 г. | 5—9 марта 2024 г. | 5 марта — 1 июля 2024 г. | 5 марта 2024 — 2 января 2025 г.",
  "ru_RU complete: вторник, 5 марта 2024 г. | вторник, 5 марта 2024 г. | вторник, 5 марта 2024 г. | вторник, 5 марта 2024 г. | вторник, 5 — суббота, 9 марта 2024 г. | вторник, 5 марта — понедельник, 1 июля 2024 г. | вторник, 5 марта 2024 — четверг, 2 января 2025 г.",
  "ru_RU abbr+short: 5 марта 2024 г., 10:30 | 5 марта 2024 г., 10:30—10:45 | 5 марта 2024 г., 10:30—11:15 | 5 марта 2024 г., 10:30—14:00 | 5 марта 2024 г., 10:30 — 9 марта 2024 г., 09:00 | 5 марта 2024 г., 10:30 — 1 июля 2024 г., 08:00 | 5 марта 2024 г., 10:30 — 2 янв. 2025 г., 08:00",
  "ru_RU time: 10:30 | 10:30—10:45 | 10:30—11:15 | 10:30—14:00 | 05.03.2024, 10:30 — 09.03.2024, 09:00 | 05.03.2024, 10:30 — 01.07.2024, 08:00 | 05.03.2024, 10:30 — 02.01.2025, 08:00",
  "ru_RU monthday: 5 марта | 5 марта | 5 марта | 5 марта | 5—9 марта | 5 марта — 1 июля | 5 марта 2024 — 2 янв. 2025 г.",
  "ru_RU monthyear: март 2024 г. | март 2024 г. | март 2024 г. | март 2024 г. | март 2024 г. | март — июль 2024 г. | март 2024 — январь 2025 г.",
  "zh_CN default: 2024/3/5 10:30 | 2024/3/5 10:30 – 10:45 | 2024/3/5 10:30 – 11:15 | 2024/3/5 10:30 – 14:00 | 2024/3/5 10:30 – 2024/3/9 09:00 | 2024/3/5 10:30 – 2024/7/1 08:00 | 2024/3/5 10:30 – 2025/1/2 08:00",
  "zh_CN abbr: 2024年3月5日 | 2024年3月5日 | 2024年3月5日 | 2024年3月5日 | 2024年3月5日至9日 | 2024年3月5日至7月1日 | 2024年3月5日至2025年1月2日",
  "zh_CN long: 2024年3月5日 | 2024年3月5日 | 2024年3月5日 | 2024年3月5日 | 2024年3月5日至9日 | 2024年3月5日至7月1日 | 2024年3月5日至2025年1月2日",
  "zh_CN complete: 2024年3月5日 星期二 | 2024年3月5日 星期二 | 2024年3月5日 星期二 | 2024年3月5日 星期二 | 2024年3月5日星期二至9日星期六 | 2024年3月5日星期二至7月1日星期一 | 2024年3月5日星期二至2025年1月2日星期四",
  "zh_CN abbr+short: 2024年3月5日 10:30 | 2024年3月5日 10:30 – 10:45 | 2024年3月5日 10:30 – 11:15 | 2024年3月5日 10:30 – 14:00 | 2024年3月5日 10:30 – 2024年3月9日 09:00 | 2024年3月5日 10:30 – 2024年7月1日 08:00 | 2024年3月5日 10:30 – 2025年1月2日 08:00",
  "zh_CN time: 10:30 | 10:30 – 10:45 | 10:30 – 11:15 | 10:30 – 14:00 | 2024/3/5 10:30 – 2024/3/9 09:00 | 2024/3/5 10:30 – 2024/7/1 08:00 | 2024/3/5 10:30 – 2025/1/2 08:00",
  "zh_CN monthday: 3月5日 | 3月5日 | 3月5日 | 3月5日 | 3月5日至9日 | 3月5日至7月1日 | 2024年3月5日至2025年1月2日",
  "zh_CN monthyear: 2024年3月 | 2024年3月 | 2024年3月 | 2024年3月 | 2024年3月 | 2024年3月至7月 | 2024年3月至2025年1月",
  "it_IT default: 05/03/2024, 10:30 | 05/03/2024, 10:30–10:45 | 05/03/2024, 10:30–11:15 | 05/03/2024, 10:30–14:00 | 05/03/2024, 10:30 – 09/03/2024, 09:00 | 05/03/2024, 10:30 – 01/07/2024, 08:00 | 05/03/2024, 10:30 – 02/01/2025, 08:00",
  "it_IT abbr: 5 mar 2024 | 5 mar 2024 | 5 mar 2024 | 5 mar 2024 | 5–9 mar 2024 | 5 mar – 1 lug 2024 | 5 mar 2024 – 2 gen 2025",
  "it_IT long: 5 marzo 2024 | 5 marzo 2024 | 5 marzo 2024 | 5 marzo 2024 | 5–9 marzo 2024 | 5 marzo – 1 luglio 2024 | 5 marzo 2024 – 2 gennaio 2025",
  "it_IT complete: martedì 5 marzo 2024 | martedì 5 marzo 2024 | martedì 5 marzo 2024 | martedì 5 marzo 2024 | martedì 5 – sabato 9 marzo 2024 | martedì 5 marzo – lunedì 1 luglio 2024 | martedì 5 marzo 2024 – giovedì 2 gennaio 2025",
  "it_IT abbr+short: 5 mar 2024, 10:30 | 5 mar 2024, 10:30–10:45 | 5 mar 2024, 10:30–11:15 | 5 mar 2024, 10:30–14:00 | 5 mar 2024, 10:30 – 9 mar 2024, 09:00 | 5 mar 2024, 10:30 – 1 lug 2024, 08:00 | 5 mar 2024, 10:30 – 2 gen 2025, 08:00",
  "it_IT time: 10:30 | 10:30–10:45 | 10:30–11:15 | 10:30–14:00 | 05/03/2024, 10:30 – 09/03/2024, 09:00 | 05/03/2024, 10:30 – 01/07/2024, 08:00 | 05/03/2024, 10:30 – 02/01/2025, 08:00",
  "it_IT monthday: 5 mar | 5 mar | 5 mar | 5 mar | 5–9 mar | 5 mar – 1 lug | 5 mar 2024 – 2 gen 2025",
  "it_IT monthyear: marzo 2024 | marzo 2024 | marzo 2024 | marzo 2024 | marzo 2024 | marzo–luglio 2024 | marzo 2024 – gennaio 2025",
  "ko_KR default: 2024. 3. 5. 오전 10:30 | 2024. 3. 5. 오전 10:30~10:45 | 2024. 3. 5. 오전 10:30~11:15 | 2024. 3. 5. 오전 10:30 ~ 오후 2:00 | 2024. 3. 5. 오전 10:30 ~ 2024. 3. 9. 오전 9:00 | 2024. 3. 5. 오전 10:30 ~ 2024. 7. 1. 오전 8:00 | 2024. 3. 5. 오전 10:30 ~ 2025. 1. 2. 오전 8:00",
  "ko_KR abbr: 2024년 3월 5일 | 2024년 3월 5일 | 2024년 3월 5일 | 2024년 3월 5일 | 2024년 3월 5일~9일 | 2024년 3월 5일 ~ 7월 1일 | 2024년 3월 5일 ~ 2025년 1월 2일",
  "ko_KR long: 2024년 3월 5일 | 2024년 3월 5일 | 2024년 3월 5일 | 2024년 3월 5일 | 2024년 3월 5일~9일 | 2024년 3월 5일 ~ 7월 1일 | 2024년 3월 5일 ~ 2025년 1월 2일",
  "ko_KR complete: 2024년 3월 5일 화요일 | 2024년 3월 5일 화요일 | 2024년 3월 5일 화요일 | 2024년 3월 5일 화요일 | 2024년 3월 5일 화요일 ~ 9일 토요일 | 2024년 3월 5일 화요일 ~ 7월 1일 월요일 | 2024년 3월 5일 화요일 ~ 2025년 1월 2일 목요일",
  "ko_KR abbr+short: 2024년 3월 5일 오전 10:30 | 2024년 3월 5일 오전 10:30~10:45 | 2024년 3월 5일 오전 10:30~11:15 | 2024년 3월 5일 오전 10:30 ~ 오후 2:00 | 2024년 3월 5일 오전 10:30 ~ 2024년 3월 9일 오전 9:00 | 2024년 3월 5일 오전 10:30 ~ 2024년 7월 1일 오전 8:00 | 2024년 3월 5일 오전 10:30 ~ 2025년 1월 2일 오전 8:00",
  "ko_KR time: 오전 10:30 | 오전 10:30~10:45 | 오전 10:30~11:15 | 오전 10:30 ~ 오후 2:00 | 2024. 3. 5. 오전 10:30 ~ 2024. 3. 9. 오전 9:00 | 2024. 3. 5. 오전 10:30 ~ 2024. 7. 1. 오전 8:00 | 2024. 3. 5. 오전 10:30 ~ 2025. 1. 2. 오전 8:00",
  "ko_KR monthday: 3월 5일 | 3월 5일 | 3월 5일 | 3월 5일 | 3월 5일~9일 | 3월 5일 ~ 7월 1일 | 2024년 3월 5일 ~ 2025년 1월 2일",
  "ko_KR monthyear: 2024년 3월 | 2024년 3월 | 2024년 3월 | 2024년 3월 | 2024년 3월 | 2024년 3월 ~ 7월 | 2024년 3월 ~ 2025년 1월",
]


@_silgen_name("swl_ivbehaviour_all") public func ivbehaviourAll() -> Int {
  let got = ivbehaviourCases()
  if got.count != expected_ivbehaviour.count {
    print("ivbehaviour: \(got.count) cases, \(expected_ivbehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_ivbehaviour).enumerated() where g != e {
    print("ivbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
