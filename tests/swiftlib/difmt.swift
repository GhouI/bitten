// DateIntervalFormatter: date and time styles and templates, for ranges that\ndiffer in each field, in four locales.
import Foundation

func difmtCases() -> [String] {
  var out: [String] = []
  let base = Date(timeIntervalSince1970: 1_700_000_000)   // 2023-11-14 22:13:20 GMT
  let ends: [(String, Double)] = [("same", 0), ("minutes", 600), ("hours", 3600 * 3), ("ampm", 3600 * 13), ("days", 86400 * 2),
                                  ("months", 86400 * 40), ("years", 86400 * 400)]
  let styles: [(String, DateIntervalFormatter.Style, DateIntervalFormatter.Style)] = [
    ("short/none", .short, .none), ("medium/none", .medium, .none), ("long/none", .long, .none), ("full/none", .full, .none),
    ("none/short", .none, .short), ("none/medium", .none, .medium), ("short/short", .short, .short), ("medium/short", .medium, .short),
    ("long/short", .long, .short)]
  for id in ["en_US", "de_DE", "ja_JP", "fr_FR"] {
    let f = DateIntervalFormatter()
    f.locale = Locale(identifier: id)
    f.timeZone = TimeZone(identifier: "GMT")
    var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "GMT")!
    f.calendar = cal
    for (n, d, t) in styles {
      f.dateStyle = d; f.timeStyle = t
      out.append("\(id) \(n): " + ends.map { f.string(from: base, to: base.addingTimeInterval($0.1)) ?? "nil" }.joined(separator: " | "))
    }
    for template in ["yMMMd", "MMMd", "jm", "yMMMEd", "yMd jm", "MMMM"] {
      f.dateTemplate = template
      out.append("\(id) template \(template): " + ends.map { f.string(from: base, to: base.addingTimeInterval($0.1)) ?? "nil" }.joined(separator: " | "))
    }
    f.dateStyle = .medium; f.timeStyle = .none
    out.append("\(id) interval: \(f.string(from: DateInterval(start: base, duration: 86400 * 3)) ?? "nil") template after style: \(f.dateTemplate ?? "nil")")
  }
  return out
}

let expected_difmt: [String] = [
  "en_US short/none: 11/14/23 | 11/14/23 | 11/14/23 – 11/15/23 | 11/14/23 – 11/15/23 | 11/14/23 – 11/16/23 | 11/14/23 – 12/24/23 | 11/14/23 – 12/18/24",
  "en_US medium/none: Nov 14, 2023 | Nov 14, 2023 | Nov 14 – 15, 2023 | Nov 14 – 15, 2023 | Nov 14 – 16, 2023 | Nov 14 – Dec 24, 2023 | Nov 14, 2023 – Dec 18, 2024",
  "en_US long/none: November 14, 2023 | November 14, 2023 | November 14 – 15, 2023 | November 14 – 15, 2023 | November 14 – 16, 2023 | November 14 – December 24, 2023 | November 14, 2023 – December 18, 2024",
  "en_US full/none: Tuesday, November 14, 2023 | Tuesday, November 14, 2023 | Tuesday, November 14 – Wednesday, November 15, 2023 | Tuesday, November 14 – Wednesday, November 15, 2023 | Tuesday, November 14 – Thursday, November 16, 2023 | Tuesday, November 14 – Sunday, December 24, 2023 | Tuesday, November 14, 2023 – Wednesday, December 18, 2024",
  "en_US none/short: 10:13 PM | 10:13 – 10:23 PM | 11/14/2023, 10:13 PM – 11/15/2023, 1:13 AM | 11/14/2023, 10:13 PM – 11/15/2023, 11:13 AM | 11/14/2023, 10:13 PM – 11/16/2023, 10:13 PM | 11/14/2023, 10:13 PM – 12/24/2023, 10:13 PM | 11/14/2023, 10:13 PM – 12/18/2024, 10:13 PM",
  "en_US none/medium: 10:13:20 PM | 10:13:20 PM – 10:23:20 PM | 11/14/2023, 10:13:20 PM – 11/15/2023, 1:13:20 AM | 11/14/2023, 10:13:20 PM – 11/15/2023, 11:13:20 AM | 11/14/2023, 10:13:20 PM – 11/16/2023, 10:13:20 PM | 11/14/2023, 10:13:20 PM – 12/24/2023, 10:13:20 PM | 11/14/2023, 10:13:20 PM – 12/18/2024, 10:13:20 PM",
  "en_US short/short: 11/14/23, 10:13 PM | 11/14/23, 10:13 – 10:23 PM | 11/14/23, 10:13 PM – 11/15/23, 1:13 AM | 11/14/23, 10:13 PM – 11/15/23, 11:13 AM | 11/14/23, 10:13 PM – 11/16/23, 10:13 PM | 11/14/23, 10:13 PM – 12/24/23, 10:13 PM | 11/14/23, 10:13 PM – 12/18/24, 10:13 PM",
  "en_US medium/short: Nov 14, 2023 at 10:13 PM | Nov 14, 2023, 10:13 – 10:23 PM | Nov 14, 2023 at 10:13 PM – Nov 15, 2023 at 1:13 AM | Nov 14, 2023 at 10:13 PM – Nov 15, 2023 at 11:13 AM | Nov 14, 2023 at 10:13 PM – Nov 16, 2023 at 10:13 PM | Nov 14, 2023 at 10:13 PM – Dec 24, 2023 at 10:13 PM | Nov 14, 2023 at 10:13 PM – Dec 18, 2024 at 10:13 PM",
  "en_US long/short: November 14, 2023 at 10:13 PM | November 14, 2023, 10:13 – 10:23 PM | November 14, 2023 at 10:13 PM – November 15, 2023 at 1:13 AM | November 14, 2023 at 10:13 PM – November 15, 2023 at 11:13 AM | November 14, 2023 at 10:13 PM – November 16, 2023 at 10:13 PM | November 14, 2023 at 10:13 PM – December 24, 2023 at 10:13 PM | November 14, 2023 at 10:13 PM – December 18, 2024 at 10:13 PM",
  "en_US template yMMMd: Nov 14, 2023 | Nov 14, 2023 | Nov 14 – 15, 2023 | Nov 14 – 15, 2023 | Nov 14 – 16, 2023 | Nov 14 – Dec 24, 2023 | Nov 14, 2023 – Dec 18, 2024",
  "en_US template MMMd: Nov 14 | Nov 14 | Nov 14 – 15 | Nov 14 – 15 | Nov 14 – 16 | Nov 14 – Dec 24 | Nov 14, 2023 – Dec 18, 2024",
  "en_US template jm: 10:13 PM | 10:13 – 10:23 PM | 11/14/2023, 10:13 PM – 11/15/2023, 1:13 AM | 11/14/2023, 10:13 PM – 11/15/2023, 11:13 AM | 11/14/2023, 10:13 PM – 11/16/2023, 10:13 PM | 11/14/2023, 10:13 PM – 12/24/2023, 10:13 PM | 11/14/2023, 10:13 PM – 12/18/2024, 10:13 PM",
  "en_US template yMMMEd: Tue, Nov 14, 2023 | Tue, Nov 14, 2023 | Tue, Nov 14 – Wed, Nov 15, 2023 | Tue, Nov 14 – Wed, Nov 15, 2023 | Tue, Nov 14 – Thu, Nov 16, 2023 | Tue, Nov 14 – Sun, Dec 24, 2023 | Tue, Nov 14, 2023 – Wed, Dec 18, 2024",
  "en_US template yMd jm: 11/14/2023, 10:13 PM | 11/14/2023, 10:13 – 10:23 PM | 11/14/2023, 10:13 PM – 11/15/2023, 1:13 AM | 11/14/2023, 10:13 PM – 11/15/2023, 11:13 AM | 11/14/2023, 10:13 PM – 11/16/2023, 10:13 PM | 11/14/2023, 10:13 PM – 12/24/2023, 10:13 PM | 11/14/2023, 10:13 PM – 12/18/2024, 10:13 PM",
  "en_US template MMMM: November | November | November | November | November | November – December | November 2023 – December 2024",
  "en_US interval: Nov 14 – 17, 2023 template after style: MMMM",
  "de_DE short/none: 14.11.23 | 14.11.23 | 14.–15.11.23 | 14.–15.11.23 | 14.–16.11.23 | 14.11. – 24.12.23 | 14.11.23 – 18.12.24",
  "de_DE medium/none: 14.11.2023 | 14.11.2023 | 14.–15.11.2023 | 14.–15.11.2023 | 14.–16.11.2023 | 14.11. – 24.12.2023 | 14.11.2023 – 18.12.2024",
  "de_DE long/none: 14. November 2023 | 14. November 2023 | 14.–15. November 2023 | 14.–15. November 2023 | 14.–16. November 2023 | 14. November – 24. Dezember 2023 | 14. November 2023 – 18. Dezember 2024",
  "de_DE full/none: Dienstag, 14. November 2023 | Dienstag, 14. November 2023 | Dienstag, 14. – Mittwoch, 15. November 2023 | Dienstag, 14. – Mittwoch, 15. November 2023 | Dienstag, 14. – Donnerstag, 16. November 2023 | Dienstag, 14. November – Sonntag, 24. Dezember 2023 | Dienstag, 14. November 2023 – Mittwoch, 18. Dezember 2024",
  "de_DE none/short: 22:13 | 22:13–22:23 Uhr | 14.11.2023, 22:13 – 15.11.2023, 01:13 | 14.11.2023, 22:13 – 15.11.2023, 11:13 | 14.11.2023, 22:13 – 16.11.2023, 22:13 | 14.11.2023, 22:13 – 24.12.2023, 22:13 | 14.11.2023, 22:13 – 18.12.2024, 22:13",
  "de_DE none/medium: 22:13:20 | 22:13:20 – 22:23:20 | 14.11.2023, 22:13:20 – 15.11.2023, 01:13:20 | 14.11.2023, 22:13:20 – 15.11.2023, 11:13:20 | 14.11.2023, 22:13:20 – 16.11.2023, 22:13:20 | 14.11.2023, 22:13:20 – 24.12.2023, 22:13:20 | 14.11.2023, 22:13:20 – 18.12.2024, 22:13:20",
  "de_DE short/short: 14.11.23, 22:13 | 14.11.23, 22:13–22:23 Uhr | 14.11.23, 22:13 – 15.11.23, 01:13 | 14.11.23, 22:13 – 15.11.23, 11:13 | 14.11.23, 22:13 – 16.11.23, 22:13 | 14.11.23, 22:13 – 24.12.23, 22:13 | 14.11.23, 22:13 – 18.12.24, 22:13",
  "de_DE medium/short: 14.11.2023, 22:13 | 14.11.2023, 22:13–22:23 Uhr | 14.11.2023, 22:13 – 15.11.2023, 01:13 | 14.11.2023, 22:13 – 15.11.2023, 11:13 | 14.11.2023, 22:13 – 16.11.2023, 22:13 | 14.11.2023, 22:13 – 24.12.2023, 22:13 | 14.11.2023, 22:13 – 18.12.2024, 22:13",
  "de_DE long/short: 14. November 2023 um 22:13 | 14. November 2023, 22:13–22:23 Uhr | 14. November 2023 um 22:13 – 15. November 2023 um 01:13 | 14. November 2023 um 22:13 – 15. November 2023 um 11:13 | 14. November 2023 um 22:13 – 16. November 2023 um 22:13 | 14. November 2023 um 22:13 – 24. Dezember 2023 um 22:13 | 14. November 2023 um 22:13 – 18. Dezember 2024 um 22:13",
  "de_DE template yMMMd: 14. Nov. 2023 | 14. Nov. 2023 | 14.–15. Nov. 2023 | 14.–15. Nov. 2023 | 14.–16. Nov. 2023 | 14. Nov. – 24. Dez. 2023 | 14. Nov. 2023 – 18. Dez. 2024",
  "de_DE template MMMd: 14. Nov. | 14. Nov. | 14.–15. Nov. | 14.–15. Nov. | 14.–16. Nov. | 14. Nov. – 24. Dez. | 14. Nov. 2023 – 18. Dez. 2024",
  "de_DE template jm: 22:13 | 22:13–22:23 Uhr | 14.11.2023, 22:13 – 15.11.2023, 01:13 | 14.11.2023, 22:13 – 15.11.2023, 11:13 | 14.11.2023, 22:13 – 16.11.2023, 22:13 | 14.11.2023, 22:13 – 24.12.2023, 22:13 | 14.11.2023, 22:13 – 18.12.2024, 22:13",
  "de_DE template yMMMEd: Di. 14. Nov. 2023 | Di. 14. Nov. 2023 | Di. 14. – Mi. 15. Nov. 2023 | Di. 14. – Mi. 15. Nov. 2023 | Di. 14. – Do. 16. Nov. 2023 | Di. 14. Nov. – So. 24. Dez. 2023 | Di. 14. Nov. 2023 – Mi. 18. Dez. 2024",
  "de_DE template yMd jm: 14.11.2023, 22:13 | 14.11.2023, 22:13–22:23 Uhr | 14.11.2023, 22:13 – 15.11.2023, 01:13 | 14.11.2023, 22:13 – 15.11.2023, 11:13 | 14.11.2023, 22:13 – 16.11.2023, 22:13 | 14.11.2023, 22:13 – 24.12.2023, 22:13 | 14.11.2023, 22:13 – 18.12.2024, 22:13",
  "de_DE template MMMM: November | November | November | November | November | November–Dezember | November 2023 – Dezember 2024",
  "de_DE interval: 14.–17.11.2023 template after style: MMMM",
  "ja_JP short/none: 2023/11/14 | 2023/11/14 | 2023/11/14～2023/11/15 | 2023/11/14～2023/11/15 | 2023/11/14～2023/11/16 | 2023/11/14～2023/12/24 | 2023/11/14～2024/12/18",
  "ja_JP medium/none: 2023/11/14 | 2023/11/14 | 2023/11/14～2023/11/15 | 2023/11/14～2023/11/15 | 2023/11/14～2023/11/16 | 2023/11/14～2023/12/24 | 2023/11/14～2024/12/18",
  "ja_JP long/none: 2023/11/14 | 2023/11/14 | 2023/11/14～2023/11/15 | 2023/11/14～2023/11/15 | 2023/11/14～2023/11/16 | 2023/11/14～2023/12/24 | 2023/11/14～2024/12/18",
  "ja_JP full/none: 2023/11/14火曜日 | 2023/11/14火曜日 | 2023/11/14(火曜日)～2023/11/15(水曜日) | 2023/11/14(火曜日)～2023/11/15(水曜日) | 2023/11/14(火曜日)～2023/11/16(木曜日) | 2023/11/14(火曜日)～2023/12/24(日曜日) | 2023/11/14(火曜日)～2024/12/18(水曜日)",
  "ja_JP none/short: 22:13 | 22時13分～22時23分 | 2023/11/14 22:13～2023/11/15 1:13 | 2023/11/14 22:13～2023/11/15 11:13 | 2023/11/14 22:13～2023/11/16 22:13 | 2023/11/14 22:13～2023/12/24 22:13 | 2023/11/14 22:13～2024/12/18 22:13",
  "ja_JP none/medium: 22:13:20 | 22:13:20～22:23:20 | 2023/11/14 22:13:20～2023/11/15 1:13:20 | 2023/11/14 22:13:20～2023/11/15 11:13:20 | 2023/11/14 22:13:20～2023/11/16 22:13:20 | 2023/11/14 22:13:20～2023/12/24 22:13:20 | 2023/11/14 22:13:20～2024/12/18 22:13:20",
  "ja_JP short/short: 2023/11/14 22:13 | 2023/11/14 22時13分～22時23分 | 2023/11/14 22:13～2023/11/15 1:13 | 2023/11/14 22:13～2023/11/15 11:13 | 2023/11/14 22:13～2023/11/16 22:13 | 2023/11/14 22:13～2023/12/24 22:13 | 2023/11/14 22:13～2024/12/18 22:13",
  "ja_JP medium/short: 2023/11/14 22:13 | 2023/11/14 22時13分～22時23分 | 2023/11/14 22:13～2023/11/15 1:13 | 2023/11/14 22:13～2023/11/15 11:13 | 2023/11/14 22:13～2023/11/16 22:13 | 2023/11/14 22:13～2023/12/24 22:13 | 2023/11/14 22:13～2024/12/18 22:13",
  "ja_JP long/short: 2023/11/14 22:13 | 2023/11/14 22時13分～22時23分 | 2023/11/14 22:13～2023/11/15 1:13 | 2023/11/14 22:13～2023/11/15 11:13 | 2023/11/14 22:13～2023/11/16 22:13 | 2023/11/14 22:13～2023/12/24 22:13 | 2023/11/14 22:13～2024/12/18 22:13",
  "ja_JP template yMMMd: 2023年11月14日 | 2023年11月14日 | 2023年11月14日～15日 | 2023年11月14日～15日 | 2023年11月14日～16日 | 2023年11月14日～12月24日 | 2023年11月14日～2024年12月18日",
  "ja_JP template MMMd: 11月14日 | 11月14日 | 11月14日～15日 | 11月14日～15日 | 11月14日～16日 | 11月14日～12月24日 | 2023年11月14日～2024年12月18日",
  "ja_JP template jm: 22:13 | 22時13分～22時23分 | 2023/11/14 22:13～2023/11/15 1:13 | 2023/11/14 22:13～2023/11/15 11:13 | 2023/11/14 22:13～2023/11/16 22:13 | 2023/11/14 22:13～2023/12/24 22:13 | 2023/11/14 22:13～2024/12/18 22:13",
  "ja_JP template yMMMEd: 2023年11月14日(火) | 2023年11月14日(火) | 2023年11月14日(火)～15日(水) | 2023年11月14日(火)～15日(水) | 2023年11月14日(火)～16日(木) | 2023年11月14日(火)～12月24日(日) | 2023年11月14日(火)～2024年12月18日(水)",
  "ja_JP template yMd jm: 2023/11/14 22:13 | 2023/11/14 22時13分～22時23分 | 2023/11/14 22:13～2023/11/15 1:13 | 2023/11/14 22:13～2023/11/15 11:13 | 2023/11/14 22:13～2023/11/16 22:13 | 2023/11/14 22:13～2023/12/24 22:13 | 2023/11/14 22:13～2024/12/18 22:13",
  "ja_JP template MMMM: 11月 | 11月 | 11月 | 11月 | 11月 | 11月～12月 | 2023年11月～2024年12月",
  "ja_JP interval: 2023/11/14～2023/11/17 template after style: MMMM",
  "fr_FR short/none: 14/11/2023 | 14/11/2023 | 14/11/2023 – 15/11/2023 | 14/11/2023 – 15/11/2023 | 14/11/2023 – 16/11/2023 | 14/11/2023 – 24/12/2023 | 14/11/2023 – 18/12/2024",
  "fr_FR medium/none: 14 nov. 2023 | 14 nov. 2023 | 14–15 nov. 2023 | 14–15 nov. 2023 | 14–16 nov. 2023 | 14 nov. – 24 déc. 2023 | 14 nov. 2023 – 18 déc. 2024",
  "fr_FR long/none: 14 novembre 2023 | 14 novembre 2023 | 14–15 novembre 2023 | 14–15 novembre 2023 | 14–16 novembre 2023 | 14 novembre – 24 décembre 2023 | 14 novembre 2023 – 18 décembre 2024",
  "fr_FR full/none: mardi 14 novembre 2023 | mardi 14 novembre 2023 | mardi 14 – mercredi 15 novembre 2023 | mardi 14 – mercredi 15 novembre 2023 | mardi 14 – jeudi 16 novembre 2023 | mardi 14 novembre – dimanche 24 décembre 2023 | mardi 14 novembre 2023 – mercredi 18 décembre 2024",
  "fr_FR none/short: 22:13 | 22:13 – 22:23 | 14/11/2023 22:13 – 15/11/2023 01:13 | 14/11/2023 22:13 – 15/11/2023 11:13 | 14/11/2023 22:13 – 16/11/2023 22:13 | 14/11/2023 22:13 – 24/12/2023 22:13 | 14/11/2023 22:13 – 18/12/2024 22:13",
  "fr_FR none/medium: 22:13:20 | 22:13:20 – 22:23:20 | 14/11/2023 22:13:20 – 15/11/2023 01:13:20 | 14/11/2023 22:13:20 – 15/11/2023 11:13:20 | 14/11/2023 22:13:20 – 16/11/2023 22:13:20 | 14/11/2023 22:13:20 – 24/12/2023 22:13:20 | 14/11/2023 22:13:20 – 18/12/2024 22:13:20",
  "fr_FR short/short: 14/11/2023 22:13 | 14/11/2023, 22:13 – 22:23 | 14/11/2023 22:13 – 15/11/2023 01:13 | 14/11/2023 22:13 – 15/11/2023 11:13 | 14/11/2023 22:13 – 16/11/2023 22:13 | 14/11/2023 22:13 – 24/12/2023 22:13 | 14/11/2023 22:13 – 18/12/2024 22:13",
  "fr_FR medium/short: 14 nov. 2023 à 22:13 | 14 nov. 2023, 22:13 – 22:23 | 14 nov. 2023 à 22:13 – 15 nov. 2023 à 01:13 | 14 nov. 2023 à 22:13 – 15 nov. 2023 à 11:13 | 14 nov. 2023 à 22:13 – 16 nov. 2023 à 22:13 | 14 nov. 2023 à 22:13 – 24 déc. 2023 à 22:13 | 14 nov. 2023 à 22:13 – 18 déc. 2024 à 22:13",
  "fr_FR long/short: 14 novembre 2023 à 22:13 | 14 novembre 2023, 22:13 – 22:23 | 14 novembre 2023 à 22:13 – 15 novembre 2023 à 01:13 | 14 novembre 2023 à 22:13 – 15 novembre 2023 à 11:13 | 14 novembre 2023 à 22:13 – 16 novembre 2023 à 22:13 | 14 novembre 2023 à 22:13 – 24 décembre 2023 à 22:13 | 14 novembre 2023 à 22:13 – 18 décembre 2024 à 22:13",
  "fr_FR template yMMMd: 14 nov. 2023 | 14 nov. 2023 | 14–15 nov. 2023 | 14–15 nov. 2023 | 14–16 nov. 2023 | 14 nov. – 24 déc. 2023 | 14 nov. 2023 – 18 déc. 2024",
  "fr_FR template MMMd: 14 nov. | 14 nov. | 14–15 nov. | 14–15 nov. | 14–16 nov. | 14 nov. – 24 déc. | 14 nov. 2023 – 18 déc. 2024",
  "fr_FR template jm: 22:13 | 22:13 – 22:23 | 14/11/2023 22:13 – 15/11/2023 01:13 | 14/11/2023 22:13 – 15/11/2023 11:13 | 14/11/2023 22:13 – 16/11/2023 22:13 | 14/11/2023 22:13 – 24/12/2023 22:13 | 14/11/2023 22:13 – 18/12/2024 22:13",
  "fr_FR template yMMMEd: mar. 14 nov. 2023 | mar. 14 nov. 2023 | mar. 14 – mer. 15 nov. 2023 | mar. 14 – mer. 15 nov. 2023 | mar. 14 – jeu. 16 nov. 2023 | mar. 14 nov. – dim. 24 déc. 2023 | mar. 14 nov. 2023 – mer. 18 déc. 2024",
  "fr_FR template yMd jm: 14/11/2023 22:13 | 14/11/2023, 22:13 – 22:23 | 14/11/2023 22:13 – 15/11/2023 01:13 | 14/11/2023 22:13 – 15/11/2023 11:13 | 14/11/2023 22:13 – 16/11/2023 22:13 | 14/11/2023 22:13 – 24/12/2023 22:13 | 14/11/2023 22:13 – 18/12/2024 22:13",
  "fr_FR template MMMM: novembre | novembre | novembre | novembre | novembre | novembre – décembre | novembre 2023 – décembre 2024",
  "fr_FR interval: 14–17 nov. 2023 template after style: MMMM",
]


@_silgen_name("swl_difmt_all") public func difmtAll() -> Int {
  let got = difmtCases()
  if got.count != expected_difmt.count {
    print("difmt: \(got.count) cases, \(expected_difmt.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_difmt).enumerated() where g != e {
    print("difmt case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
