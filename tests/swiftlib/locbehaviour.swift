// Locale and TimeZone: identifiers and components, separators, currency,
// measurement system, quotation marks, calendars per locale, time zone
// offsets, daylight saving and transitions, against swift-foundation (ICU) on
// Linux (expected strings made by running the same cases there).
import Foundation

func localeCases() -> [String] {
  var out: [String] = []
  func add(_ s: String) { out.append(s) }
  for id in ["en_US", "en_GB", "de_DE", "fr_CA", "ja_JP", "pt_BR", "zh_Hans_CN", "ar_EG", "sv_SE", "en_US_POSIX"] {
    let l = Locale(identifier: id)
    add("\(id): \(l.identifier) lang \(l.language.languageCode?.identifier ?? "-") region \(l.region?.identifier ?? "-") script \(l.language.script?.identifier ?? "-") dec \(l.decimalSeparator ?? "-") group \(l.groupingSeparator ?? "-") cur \(l.currency?.identifier ?? "-") sym \(l.currencySymbol ?? "-") metric \(l.measurementSystem == .metric) quote \(l.quotationBeginDelimiter ?? "-")\(l.quotationEndDelimiter ?? "-")")
  }
  let en = Locale(identifier: "en_US")
  add("components \(Locale.Components(identifier: "fr_CA").languageComponents.languageCode?.identifier ?? "-") \(Locale.identifier(fromComponents: ["kCFLocaleLanguageCodeKey": "es", "kCFLocaleCountryCodeKey": "MX"]))")
  // calendars by locale
  for id in ["en_US", "en_GB", "de_DE", "ar_EG"] {
    var c = Calendar(identifier: .gregorian); c.locale = Locale(identifier: id)
    add("calendar \(id) first \(c.firstWeekday) min \(c.minimumDaysInFirstWeek) weekday \(c.shortWeekdaySymbols.first ?? "-") month \(c.monthSymbols[0]) am \(c.amSymbol)")
  }
  // time zones
  for name in ["America/New_York", "Europe/London", "Asia/Kolkata", "Australia/Lord_Howe", "America/St_Johns", "Asia/Kathmandu"] {
    let tz = TimeZone(identifier: name)!
    let winter = Date(timeIntervalSince1970: 1_704_067_200)  // 2024-01-01
    let summer = Date(timeIntervalSince1970: 1_719_792_000)  // 2024-07-01
    add("tz \(tz.identifier) \(tz.secondsFromGMT(for: winter)) \(tz.secondsFromGMT(for: summer)) dst \(tz.isDaylightSavingTime(for: summer)) \(tz.daylightSavingTimeOffset(for: summer)) next \(tz.nextDaylightSavingTimeTransition(after: winter).map { Int($0.timeIntervalSince1970) } ?? -1)")
  }
  add("tz misc \(TimeZone(identifier: "Nowhere/Fake") == nil) \(TimeZone(secondsFromGMT: 19800)!.secondsFromGMT()) \(TimeZone(secondsFromGMT: -3600)!.secondsFromGMT()) \(TimeZone(abbreviation: "UTC")!.secondsFromGMT()) \(TimeZone.knownTimeZoneIdentifiers.contains("Europe/Paris"))")
  return out
}

let expected_locbehaviour: [String] = [
  "en_US: en_US lang en region US script Latn dec . group , cur USD sym $ metric false quote “”",
  "en_GB: en_GB lang en region GB script Latn dec . group , cur GBP sym £ metric false quote “”",
  "de_DE: de_DE lang de region DE script Latn dec , group . cur EUR sym € metric true quote „“",
  "fr_CA: fr_CA lang fr region CA script Latn dec , group   cur CAD sym $ metric true quote «»",
  "ja_JP: ja_JP lang ja region JP script Jpan dec . group , cur JPY sym ¥ metric true quote 「」",
  "pt_BR: pt_BR lang pt region BR script Latn dec , group . cur BRL sym R$ metric true quote “”",
  "zh_Hans_CN: zh_Hans_CN lang zh region CN script Hans dec . group , cur CNY sym ¥ metric true quote “”",
  "ar_EG: ar_EG lang ar region EG script Arab dec ٫ group ٬ cur EGP sym ج.م.‏ metric true quote \"\"",
  "sv_SE: sv_SE lang sv region SE script Latn dec , group   cur SEK sym kr metric true quote ””",
  "en_US_POSIX: en_US_POSIX lang en region US script Latn dec . group , cur USD sym $ metric false quote “”",
  "components fr es_MX",
  "calendar en_US first 1 min 1 weekday Sun month January am AM",
  "calendar en_GB first 2 min 4 weekday Sun month January am am",
  "calendar de_DE first 2 min 4 weekday So. month Januar am AM",
  "calendar ar_EG first 7 min 1 weekday أحد month يناير am ص",
  "tz America/New_York -18000 -14400 dst true 3600.0 next 1710054000",
  "tz Europe/London 0 3600 dst true 3600.0 next 1711846800",
  "tz Asia/Kolkata 19800 19800 dst false 0.0 next -1",
  "tz Australia/Lord_Howe 39600 37800 dst false 0.0 next 1712415600",
  "tz America/St_Johns -12600 -9000 dst true 3600.0 next 1710048600",
  "tz Asia/Kathmandu 20700 20700 dst false 0.0 next -1",
  "tz misc true 19800 -3600 0 true",
]


@_silgen_name("swl_locbehaviour_all") public func locbehaviourAll() -> Int {
  let got = localeCases()
  if got.count != expected_locbehaviour.count {
    print("locbehaviour: \(got.count) cases, \(expected_locbehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_locbehaviour).enumerated() where g != e {
    print("locbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
