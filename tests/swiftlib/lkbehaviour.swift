// Locale keywords (calendar, collation, currency, numbers, hours, fw, rg,\nmeasure; BCP 47 -u- extensions), variants, Components, identifier types,\nregion containment and categories, ISO code lists, alpha-3 codes, Windows\nlocale codes and time zone abbreviations.
import Foundation

func lkbehaviourCases() -> [String] {
  var out: [String] = []
  let ids = ["en_US@calendar=japanese", "de_DE@collation=phonebook;currency=CHF", "de_DE@currency=CHF;collation=phonebook",
             "en_US_POSIX", "ca_ES_VALENCIA", "en_US@rg=gbzzzz", "en_US@hours=h23", "en_US@fw=mon", "en_GB@hours=h12",
             "ja_JP@calendar=japanese;numbers=jpanfin", "th_TH@calendar=buddhist", "ar_EG@numbers=latn", "en_US@numbers=arab",
             "en-US-u-ca-buddhist-nu-thai", "fr-CA-u-hc-h23-fw-sun", "zh_Hant_TW@calendar=roc", "en_US@measure=metric",
             "sr_Latn_RS", "de_DE", "en", "fr_FR@calendar=islamic-civil", "he_IL@calendar=hebrew"]
  for id in ids {
    let l = Locale(identifier: id)
    out.append("\(id): \(l.identifier) cal \(l.calendar.identifier) coll \(l.collation.identifier) variant \(l.variant?.identifier ?? "-") "
               + "cur \(l.currency?.identifier ?? "-") region \(l.region?.identifier ?? "-") lang-region \(l.language.region?.identifier ?? "-") "
               + "hours \(l.hourCycle) fw \(l.firstDayOfWeek) nu \(l.numberingSystem.identifier) ms \(l.measurementSystem.identifier) "
               + "codes \(l.languageCode ?? "-")/\(l.regionCode ?? "-")/\(l.variantCode ?? "-")/\(l.collationIdentifier ?? "-")")
    out.append("  bcp47 \(l.identifier(.bcp47)) cldr \(l.identifier(.cldr)) icu \(l.identifier(.icu))")
    let c = Locale.Components(identifier: id)
    out.append("  components lang \(c.languageComponents.languageCode?.identifier ?? "-") script \(c.languageComponents.script?.identifier ?? "-") "
               + "lregion \(c.languageComponents.region?.identifier ?? "-") cal \(c.calendar.map { "\($0)" } ?? "-") "
               + "coll \(c.collation?.identifier ?? "-") cur \(c.currency?.identifier ?? "-") nu \(c.numberingSystem?.identifier ?? "-") "
               + "fw \(c.firstDayOfWeek.map { "\($0)" } ?? "-") hc \(c.hourCycle.map { "\($0)" } ?? "-") "
               + "ms \(c.measurementSystem?.identifier ?? "-") rg \(c.region?.identifier ?? "-") variant \(c.variant?.identifier ?? "-")")
    out.append("  dict \(Locale.components(fromIdentifier: id).sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" })")
  }
  var comps = Locale.Components(languageCode: "en", script: nil, languageRegion: "US")
  comps.calendar = .japanese; comps.hourCycle = .zeroToTwentyThree; comps.firstDayOfWeek = .monday; comps.currency = "EUR"
  comps.numberingSystem = "arab"; comps.measurementSystem = .metric; comps.region = "GB"
  let built = Locale(components: comps)
  out.append("built \(built.identifier) \(built.calendar.identifier) \(built.hourCycle) \(built.firstDayOfWeek) \(built.currency?.identifier ?? "-") \(built.region?.identifier ?? "-")")
  out.append("fromComponents \(Locale.identifier(fromComponents: ["kCFLocaleLanguageCodeKey": "fr", "kCFLocaleCountryCodeKey": "CA", "calendar": "japanese"]))")

  for r in ["US", "DE", "BR", "JP", "EG", "AU", "001", "150", "019", "419", "EU", "UN", "155", "AQ", "XK", "ZZ", "GB", "142", "030"] {
    let reg = Locale.Region(r)
    out.append("region \(r): iso \(reg.isISORegion) category \(reg.category.map { $0.debugDescription } ?? "-") continent \(reg.continent?.identifier ?? "-") "
               + "containing \(reg.containingRegion?.identifier ?? "-") subcontinent \(reg.subcontinent?.identifier ?? "-") "
               + "sub \(reg.subRegions.map(\.identifier).sorted())")
  }
  for cat in [Locale.Region.Category.world, .continent, .subcontinent, .territory, .grouping] {
    out.append("category \(cat.debugDescription): \(Locale.Region.isoRegions(ofCategory: cat).map(\.identifier).sorted())")
  }
  out.append("europe subcontinents \(Locale.Region("150").subRegions(ofCategory: .subcontinent).map(\.identifier).sorted())")
  out.append("americas territories \(Locale.Region("019").subRegions(ofCategory: .territory).count)")
  out.append("counts \(Locale.availableIdentifiers.count) \(Locale.isoLanguageCodes.count) \(Locale.Region.isoRegions.count) \(Locale.isoRegionCodes.count) "
             + "\(Locale.isoCurrencyCodes.count) \(Locale.commonISOCurrencyCodes.count) \(Locale.Currency.isoCurrencies.count) \(Locale.LanguageCode.isoLanguageCodes.count)")
  out.append("available sample \(Locale.availableIdentifiers.sorted().prefix(8)) \(Locale.availableIdentifiers.contains("zh_Hant_TW"))")
  for lc in ["en", "de", "fr", "zh", "he", "fil", "haw", "eng", "deu", "xx", "und"] {
    let c = Locale.LanguageCode(lc)
    out.append("language \(lc): a2 \(c.identifier(.alpha2) ?? "-") a3 \(c.identifier(.alpha3) ?? "-") iso \(c.isISOLanguage)")
  }
  out.append("named \(Locale.Region.unitedStates.identifier) \(Locale.Region.ålandIslands.identifier) \(Locale.Region.world.identifier) "
             + "\(Locale.LanguageCode.welsh.identifier) \(Locale.LanguageCode.unidentified.identifier) \(Locale.Script.cyrillic.identifier) "
             + "\(Locale.Region.unknown.identifier) \(Locale.Currency.unknown.identifier) \(Locale.Collation.standard.identifier) "
             + "\(Locale.Collation.searchRules.identifier) \(Locale.Variant.posix.identifier)")
  out.append("currency iso \(Locale.Currency("USD").isISOCurrency) \(Locale.Currency("XYZ").isISOCurrency) script \(Locale.Script("Latn").isISOScript)")
  for code in [1033, 1031, 2057, 1041, 2052, 1028, 3082, 1034, 9, 7, 0x0804, 0x7c04, 0x1009, 99999, 0] {
    out.append("lcid \(code): \(Locale.identifier(fromWindowsLocaleCode: code) ?? "nil")")
  }
  for id in ["en_US", "de_DE", "ja_JP", "zh_Hans_CN", "fr", "xx_YY", "es_ES"] {
    out.append("to lcid \(id): \(Locale.windowsLocaleCode(fromIdentifier: id).map(String.init) ?? "nil")")
  }
  let abbrev = TimeZone.abbreviationDictionary
  out.append("abbreviations \(abbrev.count) EST \(abbrev["EST"] ?? "-") CEST \(abbrev["CEST"] ?? "-") JST \(abbrev["JST"] ?? "-") version \(TimeZone.timeZoneDataVersion)")
  out.append("collations de \(Locale.Collation.availableCollations(for: Locale.Language(identifier: "de")).count > 0)")
  let date = Date(timeIntervalSince1970: 1_700_000_000)
  for id in ["de_DE@calendar=gregorian", "en_US@rg=gbzzzz", "fr_FR@numbers=latn"] {
    let f = DateFormatter(); f.locale = Locale(identifier: id); f.timeZone = TimeZone(identifier: "UTC"); f.dateStyle = .long; f.timeStyle = .short
    out.append("formatted \(id): \(f.string(from: date)) \(1234.5.formatted(.number.locale(Locale(identifier: id))))")
  }
  return out
}

let expected_lkbehaviour: [String] = [
  "en_US@calendar=japanese: en_US@calendar=japanese cal japanese coll standard variant - cur USD region US lang-region US hours oneToTwelve fw sunday nu latn ms ussystem codes en/US/-/standard",
  "  bcp47 en-US-u-ca-japanese cldr en_US_u_ca_japanese icu en_US@calendar=japanese",
  "  components lang en script - lregion US cal japanese coll - cur - nu - fw - hc - ms - rg - variant -",
  "  dict [\"calendar=japanese\", \"kCFLocaleCountryCodeKey=US\", \"kCFLocaleLanguageCodeKey=en\"]",
  "de_DE@collation=phonebook;currency=CHF: de_DE@collation=phonebook;currency=CHF cal gregorian coll phonebook variant - cur CHF region DE lang-region DE hours zeroToTwentyThree fw monday nu latn ms metric codes de/DE/-/phonebook",
  "  bcp47 de-DE-u-co-phonebk-cu-chf cldr de_DE_u_co_phonebk_cu_chf icu de_DE@collation=phonebook;currency=CHF",
  "  components lang de script - lregion DE cal - coll phonebook cur CHF nu - fw - hc - ms - rg - variant -",
  "  dict [\"collation=phonebook\", \"currency=CHF\", \"kCFLocaleCountryCodeKey=DE\", \"kCFLocaleLanguageCodeKey=de\"]",
  "de_DE@currency=CHF;collation=phonebook: de_DE@currency=CHF;collation=phonebook cal gregorian coll phonebook variant - cur CHF region DE lang-region DE hours zeroToTwentyThree fw monday nu latn ms metric codes de/DE/-/phonebook",
  "  bcp47 de-DE-u-co-phonebk-cu-chf cldr de_DE_u_co_phonebk_cu_chf icu de_DE@collation=phonebook;currency=CHF",
  "  components lang de script - lregion DE cal - coll phonebook cur CHF nu - fw - hc - ms - rg - variant -",
  "  dict [\"collation=phonebook\", \"currency=CHF\", \"kCFLocaleCountryCodeKey=DE\", \"kCFLocaleLanguageCodeKey=de\"]",
  "en_US_POSIX: en_US_POSIX cal gregorian coll standard variant POSIX cur USD region US lang-region US hours oneToTwelve fw sunday nu latn ms ussystem codes en/US/POSIX/standard",
  "  bcp47 en-US-u-va-posix cldr en_US_u_va_posix icu en_US_POSIX",
  "  components lang en script - lregion US cal - coll - cur - nu - fw - hc - ms - rg - variant POSIX",
  "  dict [\"kCFLocaleCountryCodeKey=US\", \"kCFLocaleLanguageCodeKey=en\", \"kCFLocaleVariantCodeKey=POSIX\"]",
  "ca_ES_VALENCIA: ca_ES_VALENCIA cal gregorian coll standard variant VALENCIA cur EUR region ES lang-region ES hours zeroToTwentyThree fw monday nu latn ms metric codes ca/ES/VALENCIA/standard",
  "  bcp47 ca-ES-valencia cldr ca_ES_valencia icu ca_ES_VALENCIA",
  "  components lang ca script - lregion ES cal - coll - cur - nu - fw - hc - ms - rg - variant VALENCIA",
  "  dict [\"kCFLocaleCountryCodeKey=ES\", \"kCFLocaleLanguageCodeKey=ca\", \"kCFLocaleVariantCodeKey=VALENCIA\"]",
  "en_US@rg=gbzzzz: en_US@rg=gbzzzz cal gregorian coll standard variant - cur GBP region GB lang-region US hours zeroToTwentyThree fw monday nu latn ms uksystem codes en/GB/-/standard",
  "  bcp47 en-US-u-rg-gbzzzz cldr en_US_u_rg_gbzzzz icu en_US@rg=gbzzzz",
  "  components lang en script - lregion US cal - coll - cur - nu - fw - hc - ms - rg GB variant -",
  "  dict [\"kCFLocaleCountryCodeKey=US\", \"kCFLocaleLanguageCodeKey=en\", \"rg=gbzzzz\"]",
  "en_US@hours=h23: en_US@hours=h23 cal gregorian coll standard variant - cur USD region US lang-region US hours zeroToTwentyThree fw sunday nu latn ms ussystem codes en/US/-/standard",
  "  bcp47 en-US-u-hc-h23 cldr en_US_u_hc_h23 icu en_US@hours=h23",
  "  components lang en script - lregion US cal - coll - cur - nu - fw - hc zeroToTwentyThree ms - rg - variant -",
  "  dict [\"hours=h23\", \"kCFLocaleCountryCodeKey=US\", \"kCFLocaleLanguageCodeKey=en\"]",
  "en_US@fw=mon: en_US@fw=mon cal gregorian coll standard variant - cur USD region US lang-region US hours oneToTwelve fw monday nu latn ms ussystem codes en/US/-/standard",
  "  bcp47 en-US-u-fw-mon cldr en_US_u_fw_mon icu en_US@fw=mon",
  "  components lang en script - lregion US cal - coll - cur - nu - fw monday hc - ms - rg - variant -",
  "  dict [\"fw=mon\", \"kCFLocaleCountryCodeKey=US\", \"kCFLocaleLanguageCodeKey=en\"]",
  "en_GB@hours=h12: en_GB@hours=h12 cal gregorian coll standard variant - cur GBP region GB lang-region GB hours oneToTwelve fw monday nu latn ms uksystem codes en/GB/-/standard",
  "  bcp47 en-GB-u-hc-h12 cldr en_GB_u_hc_h12 icu en_GB@hours=h12",
  "  components lang en script - lregion GB cal - coll - cur - nu - fw - hc oneToTwelve ms - rg - variant -",
  "  dict [\"hours=h12\", \"kCFLocaleCountryCodeKey=GB\", \"kCFLocaleLanguageCodeKey=en\"]",
  "ja_JP@calendar=japanese;numbers=jpanfin: ja_JP@calendar=japanese;numbers=jpanfin cal japanese coll standard variant - cur JPY region JP lang-region JP hours zeroToTwentyThree fw sunday nu jpanfin ms metric codes ja/JP/-/standard",
  "  bcp47 ja-JP-u-ca-japanese-nu-jpanfin cldr ja_JP_u_ca_japanese_nu_jpanfin icu ja_JP@calendar=japanese;numbers=jpanfin",
  "  components lang ja script - lregion JP cal japanese coll - cur - nu jpanfin fw - hc - ms - rg - variant -",
  "  dict [\"calendar=japanese\", \"kCFLocaleCountryCodeKey=JP\", \"kCFLocaleLanguageCodeKey=ja\", \"numbers=jpanfin\"]",
  "th_TH@calendar=buddhist: th_TH@calendar=buddhist cal buddhist coll standard variant - cur THB region TH lang-region TH hours zeroToTwentyThree fw sunday nu latn ms metric codes th/TH/-/standard",
  "  bcp47 th-TH-u-ca-buddhist cldr th_TH_u_ca_buddhist icu th_TH@calendar=buddhist",
  "  components lang th script - lregion TH cal buddhist coll - cur - nu - fw - hc - ms - rg - variant -",
  "  dict [\"calendar=buddhist\", \"kCFLocaleCountryCodeKey=TH\", \"kCFLocaleLanguageCodeKey=th\"]",
  "ar_EG@numbers=latn: ar_EG@numbers=latn cal gregorian coll standard variant - cur EGP region EG lang-region EG hours oneToTwelve fw saturday nu latn ms metric codes ar/EG/-/standard",
  "  bcp47 ar-EG-u-nu-latn cldr ar_EG_u_nu_latn icu ar_EG@numbers=latn",
  "  components lang ar script - lregion EG cal - coll - cur - nu latn fw - hc - ms - rg - variant -",
  "  dict [\"kCFLocaleCountryCodeKey=EG\", \"kCFLocaleLanguageCodeKey=ar\", \"numbers=latn\"]",
  "en_US@numbers=arab: en_US@numbers=arab cal gregorian coll standard variant - cur USD region US lang-region US hours oneToTwelve fw sunday nu arab ms ussystem codes en/US/-/standard",
  "  bcp47 en-US-u-nu-arab cldr en_US_u_nu_arab icu en_US@numbers=arab",
  "  components lang en script - lregion US cal - coll - cur - nu arab fw - hc - ms - rg - variant -",
  "  dict [\"kCFLocaleCountryCodeKey=US\", \"kCFLocaleLanguageCodeKey=en\", \"numbers=arab\"]",
  "en-US-u-ca-buddhist-nu-thai: en-US-u-ca-buddhist-nu-thai cal buddhist coll standard variant - cur USD region US lang-region US hours oneToTwelve fw sunday nu thai ms ussystem codes en/US/-/standard",
  "  bcp47 en-US-u-ca-buddhist-nu-thai cldr en_US_u_ca_buddhist_nu_thai icu en_US@calendar=buddhist;numbers=thai",
  "  components lang en script - lregion US cal buddhist coll - cur - nu thai fw - hc - ms - rg - variant -",
  "  dict [\"calendar=buddhist\", \"kCFLocaleCountryCodeKey=US\", \"kCFLocaleLanguageCodeKey=en\", \"numbers=thai\"]",
  "fr-CA-u-hc-h23-fw-sun: fr-CA-u-hc-h23-fw-sun cal gregorian coll standard variant - cur CAD region CA lang-region CA hours zeroToTwentyThree fw sunday nu latn ms metric codes fr/CA/-/standard",
  "  bcp47 fr-CA-u-fw-sun-hc-h23 cldr fr_CA_u_fw_sun_hc_h23 icu fr_CA@fw=sun;hours=h23",
  "  components lang fr script - lregion CA cal - coll - cur - nu - fw sunday hc zeroToTwentyThree ms - rg - variant -",
  "  dict [\"fw=sun\", \"hours=h23\", \"kCFLocaleCountryCodeKey=CA\", \"kCFLocaleLanguageCodeKey=fr\"]",
  "zh_Hant_TW@calendar=roc: zh_Hant_TW@calendar=roc cal roc coll standard variant - cur TWD region TW lang-region TW hours oneToTwelve fw sunday nu latn ms metric codes zh/TW/-/standard",
  "  bcp47 zh-Hant-TW-u-ca-roc cldr zh_Hant_TW_u_ca_roc icu zh_Hant_TW@calendar=roc",
  "  components lang zh script Hant lregion TW cal roc coll - cur - nu - fw - hc - ms - rg - variant -",
  "  dict [\"calendar=roc\", \"kCFLocaleCountryCodeKey=TW\", \"kCFLocaleLanguageCodeKey=zh\", \"kCFLocaleScriptCodeKey=Hant\"]",
  "en_US@measure=metric: en_US@measure=metric cal gregorian coll standard variant - cur USD region US lang-region US hours oneToTwelve fw sunday nu latn ms metric codes en/US/-/standard",
  "  bcp47 en-US-u-ms-metric cldr en_US_u_ms_metric icu en_US@measure=metric",
  "  components lang en script - lregion US cal - coll - cur - nu - fw - hc - ms metric rg - variant -",
  "  dict [\"kCFLocaleCountryCodeKey=US\", \"kCFLocaleLanguageCodeKey=en\", \"measure=metric\"]",
  "sr_Latn_RS: sr_Latn_RS cal gregorian coll standard variant - cur RSD region RS lang-region RS hours zeroToTwentyThree fw monday nu latn ms metric codes sr/RS/-/standard",
  "  bcp47 sr-Latn-RS cldr sr_Latn_RS icu sr_Latn_RS",
  "  components lang sr script Latn lregion RS cal - coll - cur - nu - fw - hc - ms - rg - variant -",
  "  dict [\"kCFLocaleCountryCodeKey=RS\", \"kCFLocaleLanguageCodeKey=sr\", \"kCFLocaleScriptCodeKey=Latn\"]",
  "de_DE: de_DE cal gregorian coll standard variant - cur EUR region DE lang-region DE hours zeroToTwentyThree fw monday nu latn ms metric codes de/DE/-/standard",
  "  bcp47 de-DE cldr de_DE icu de_DE",
  "  components lang de script - lregion DE cal - coll - cur - nu - fw - hc - ms - rg - variant -",
  "  dict [\"kCFLocaleCountryCodeKey=DE\", \"kCFLocaleLanguageCodeKey=de\"]",
  "en: en cal gregorian coll standard variant - cur - region - lang-region - hours oneToTwelve fw sunday nu latn ms ussystem codes en/-/-/standard",
  "  bcp47 en cldr en icu en",
  "  components lang en script - lregion - cal - coll - cur - nu - fw - hc - ms - rg - variant -",
  "  dict [\"kCFLocaleLanguageCodeKey=en\"]",
  "fr_FR@calendar=islamic-civil: fr_FR@calendar=islamic-civil cal islamic-civil coll standard variant - cur EUR region FR lang-region FR hours zeroToTwentyThree fw monday nu latn ms metric codes fr/FR/-/standard",
  "  bcp47 fr-FR-u-ca-islamic-civil cldr fr_FR_u_ca_islamic_civil icu fr_FR@calendar=islamic-civil",
  "  components lang fr script - lregion FR cal islamic-civil coll - cur - nu - fw - hc - ms - rg - variant -",
  "  dict [\"calendar=islamic-civil\", \"kCFLocaleCountryCodeKey=FR\", \"kCFLocaleLanguageCodeKey=fr\"]",
  "he_IL@calendar=hebrew: he_IL@calendar=hebrew cal hebrew coll standard variant - cur ILS region IL lang-region IL hours zeroToTwentyThree fw sunday nu latn ms metric codes he/IL/-/standard",
  "  bcp47 he-IL-u-ca-hebrew cldr he_IL_u_ca_hebrew icu he_IL@calendar=hebrew",
  "  components lang he script - lregion IL cal hebrew coll - cur - nu - fw - hc - ms - rg - variant -",
  "  dict [\"calendar=hebrew\", \"kCFLocaleCountryCodeKey=IL\", \"kCFLocaleLanguageCodeKey=he\"]",
  "built en_US@calendar=japanese;currency=eur;numbers=arab;fw=mon;hours=h23;measure=metric;rg=gbzzzz japanese zeroToTwentyThree monday EUR GB",
  "fromComponents fr_CA@calendar=japanese",
  "region US: iso true category territory continent 019 containing 021 subcontinent 021 sub []",
  "region DE: iso true category territory continent 150 containing 155 subcontinent 155 sub []",
  "region BR: iso true category territory continent 019 containing 005 subcontinent 005 sub []",
  "region JP: iso true category territory continent 142 containing 030 subcontinent 030 sub []",
  "region EG: iso true category territory continent 002 containing 015 subcontinent 015 sub []",
  "region AU: iso true category territory continent 009 containing 053 subcontinent 053 sub []",
  "region 001: iso true category world continent - containing - subcontinent - sub [\"002\", \"009\", \"019\", \"142\", \"150\"]",
  "region 150: iso true category continent continent - containing 001 subcontinent - sub [\"039\", \"151\", \"154\", \"155\"]",
  "region 019: iso true category continent continent - containing 001 subcontinent - sub [\"005\", \"013\", \"021\", \"029\"]",
  "region 419: iso true category grouping continent - containing - subcontinent - sub [\"005\", \"013\", \"029\"]",
  "region EU: iso true category grouping continent - containing - subcontinent - sub [\"AT\", \"BE\", \"BG\", \"CY\", \"CZ\", \"DE\", \"DK\", \"EE\", \"ES\", \"FI\", \"FR\", \"GR\", \"HR\", \"HU\", \"IE\", \"IT\", \"LT\", \"LU\", \"LV\", \"MT\", \"NL\", \"PL\", \"PT\", \"RO\", \"SE\", \"SI\", \"SK\"]",
  "region UN: iso true category grouping continent - containing - subcontinent - sub [\"AD\", \"AE\", \"AF\", \"AG\", \"AL\", \"AM\", \"AO\", \"AR\", \"AT\", \"AU\", \"AZ\", \"BA\", \"BB\", \"BD\", \"BE\", \"BF\", \"BG\", \"BH\", \"BI\", \"BJ\", \"BN\", \"BO\", \"BR\", \"BS\", \"BT\", \"BW\", \"BY\", \"BZ\", \"CA\", \"CD\", \"CF\", \"CG\", \"CH\", \"CI\", \"CL\", \"CM\", \"CN\", \"CO\", \"CR\", \"CU\", \"CV\", \"CY\", \"CZ\", \"DE\", \"DJ\", \"DK\", \"DM\", \"DO\", \"DZ\", \"EC\", \"EE\", \"EG\", \"ER\", \"ES\", \"ET\", \"FI\", \"FJ\", \"FM\", \"FR\", \"GA\", \"GB\", \"GD\", \"GE\", \"GH\", \"GM\", \"GN\", \"GQ\", \"GR\", \"GT\", \"GW\", \"GY\", \"HN\", \"HR\", \"HT\", \"HU\", \"ID\", \"IE\", \"IL\", \"IN\", \"IQ\", \"IR\", \"IS\", \"IT\", \"JM\", \"JO\", \"JP\", \"KE\", \"KG\", \"KH\", \"KI\", \"KM\", \"KN\", \"KP\", \"KR\", \"KW\", \"KZ\", \"LA\", \"LB\", \"LC\", \"LI\", \"LK\", \"LR\", \"LS\", \"LT\", \"LU\", \"LV\", \"LY\", \"MA\", \"MC\", \"MD\", \"ME\", \"MG\", \"MH\", \"MK\", \"ML\", \"MM\", \"MN\", \"MR\", \"MT\", \"MU\", \"MV\", \"MW\", \"MX\", \"MY\", \"MZ\", \"NA\", \"NE\", \"NG\", \"NI\", \"NL\", \"NO\", \"NP\", \"NR\", \"NZ\", \"OM\", \"PA\", \"PE\", \"PG\", \"PH\", \"PK\", \"PL\", \"PT\", \"PW\", \"PY\", \"QA\", \"RO\", \"RS\", \"RU\", \"RW\", \"SA\", \"SB\", \"SC\", \"SD\", \"SE\", \"SG\", \"SI\", \"SK\", \"SL\", \"SM\", \"SN\", \"SO\", \"SR\", \"SS\", \"ST\", \"SV\", \"SY\", \"SZ\", \"TD\", \"TG\", \"TH\", \"TJ\", \"TL\", \"TM\", \"TN\", \"TO\", \"TR\", \"TT\", \"TV\", \"TZ\", \"UA\", \"UG\", \"US\", \"UY\", \"UZ\", \"VC\", \"VE\", \"VN\", \"VU\", \"WS\", \"YE\", \"ZA\", \"ZM\", \"ZW\"]",
  "region 155: iso true category subcontinent continent 150 containing 150 subcontinent - sub [\"AT\", \"BE\", \"CH\", \"DE\", \"FR\", \"LI\", \"LU\", \"MC\", \"NL\"]",
  "region AQ: iso true category territory continent 009 containing QO subcontinent QO sub []",
  "region XK: iso true category territory continent 150 containing 039 subcontinent 039 sub []",
  "region ZZ: iso true category - continent - containing - subcontinent - sub []",
  "region GB: iso true category territory continent 150 containing 154 subcontinent 154 sub []",
  "region 142: iso true category continent continent - containing 001 subcontinent - sub [\"030\", \"034\", \"035\", \"143\", \"145\"]",
  "region 030: iso true category subcontinent continent 142 containing 142 subcontinent - sub [\"CN\", \"HK\", \"JP\", \"KP\", \"KR\", \"MN\", \"MO\", \"TW\"]",
  "category world: [\"001\"]",
  "category continent: [\"002\", \"009\", \"019\", \"142\", \"150\"]",
  "category subcontinent: [\"005\", \"011\", \"013\", \"014\", \"015\", \"017\", \"018\", \"021\", \"029\", \"030\", \"034\", \"035\", \"039\", \"053\", \"054\", \"057\", \"061\", \"143\", \"145\", \"151\", \"154\", \"155\", \"QO\"]",
  "category territory: [\"AC\", \"AD\", \"AE\", \"AF\", \"AG\", \"AI\", \"AL\", \"AM\", \"AO\", \"AQ\", \"AR\", \"AS\", \"AT\", \"AU\", \"AW\", \"AX\", \"AZ\", \"BA\", \"BB\", \"BD\", \"BE\", \"BF\", \"BG\", \"BH\", \"BI\", \"BJ\", \"BL\", \"BM\", \"BN\", \"BO\", \"BQ\", \"BR\", \"BS\", \"BT\", \"BV\", \"BW\", \"BY\", \"BZ\", \"CA\", \"CC\", \"CD\", \"CF\", \"CG\", \"CH\", \"CI\", \"CK\", \"CL\", \"CM\", \"CN\", \"CO\", \"CP\", \"CQ\", \"CR\", \"CU\", \"CV\", \"CW\", \"CX\", \"CY\", \"CZ\", \"DE\", \"DG\", \"DJ\", \"DK\", \"DM\", \"DO\", \"DZ\", \"EA\", \"EC\", \"EE\", \"EG\", \"EH\", \"ER\", \"ES\", \"ET\", \"FI\", \"FJ\", \"FK\", \"FM\", \"FO\", \"FR\", \"GA\", \"GB\", \"GD\", \"GE\", \"GF\", \"GG\", \"GH\", \"GI\", \"GL\", \"GM\", \"GN\", \"GP\", \"GQ\", \"GR\", \"GS\", \"GT\", \"GU\", \"GW\", \"GY\", \"HK\", \"HM\", \"HN\", \"HR\", \"HT\", \"HU\", \"IC\", \"ID\", \"IE\", \"IL\", \"IM\", \"IN\", \"IO\", \"IQ\", \"IR\", \"IS\", \"IT\", \"JE\", \"JM\", \"JO\", \"JP\", \"KE\", \"KG\", \"KH\", \"KI\", \"KM\", \"KN\", \"KP\", \"KR\", \"KW\", \"KY\", \"KZ\", \"LA\", \"LB\", \"LC\", \"LI\", \"LK\", \"LR\", \"LS\", \"LT\", \"LU\", \"LV\", \"LY\", \"MA\", \"MC\", \"MD\", \"ME\", \"MF\", \"MG\", \"MH\", \"MK\", \"ML\", \"MM\", \"MN\", \"MO\", \"MP\", \"MQ\", \"MR\", \"MS\", \"MT\", \"MU\", \"MV\", \"MW\", \"MX\", \"MY\", \"MZ\", \"NA\", \"NC\", \"NE\", \"NF\", \"NG\", \"NI\", \"NL\", \"NO\", \"NP\", \"NR\", \"NU\", \"NZ\", \"OM\", \"PA\", \"PE\", \"PF\", \"PG\", \"PH\", \"PK\", \"PL\", \"PM\", \"PN\", \"PR\", \"PS\", \"PT\", \"PW\", \"PY\", \"QA\", \"RE\", \"RO\", \"RS\", \"RU\", \"RW\", \"SA\", \"SB\", \"SC\", \"SD\", \"SE\", \"SG\", \"SH\", \"SI\", \"SJ\", \"SK\", \"SL\", \"SM\", \"SN\", \"SO\", \"SR\", \"SS\", \"ST\", \"SV\", \"SX\", \"SY\", \"SZ\", \"TA\", \"TC\", \"TD\", \"TF\", \"TG\", \"TH\", \"TJ\", \"TK\", \"TL\", \"TM\", \"TN\", \"TO\", \"TR\", \"TT\", \"TV\", \"TW\", \"TZ\", \"UA\", \"UG\", \"UM\", \"US\", \"UY\", \"UZ\", \"VA\", \"VC\", \"VE\", \"VG\", \"VI\", \"VN\", \"VU\", \"WF\", \"WS\", \"XK\", \"YE\", \"YT\", \"ZA\", \"ZM\", \"ZW\"]",
  "category grouping: [\"003\", \"202\", \"419\", \"EU\", \"EZ\", \"UN\"]",
  "europe subcontinents [\"039\", \"151\", \"154\", \"155\"]",
  "americas territories 57",
  "counts 1034 615 292 292 308 159 308 615",
  "available sample [\"af\", \"af_NA\", \"af_ZA\", \"agq\", \"agq_CM\", \"ain\", \"ain_JP\", \"ak\"] true",
  "language en: a2 en a3 eng iso true",
  "language de: a2 de a3 deu iso true",
  "language fr: a2 fr a3 fra iso true",
  "language zh: a2 zh a3 zho iso true",
  "language he: a2 he a3 heb iso true",
  "language fil: a2 fil a3 fil iso true",
  "language haw: a2 haw a3 haw iso true",
  "language eng: a2 en a3 eng iso true",
  "language deu: a2 de a3 deu iso true",
  "language xx: a2 - a3 - iso false",
  "language und: a2 und a3 und iso true",
  "named US AX 001 cy und Cyrl ZZ xxx standard search posix",
  "currency iso true false script true",
  "lcid 1033: en_US",
  "lcid 1031: de_DE",
  "lcid 2057: en_GB",
  "lcid 1041: ja_JP",
  "lcid 2052: zh_CN",
  "lcid 1028: zh_Hant_TW",
  "lcid 3082: es_ES",
  "lcid 1034: es_ES@collation=traditional",
  "lcid 9: en",
  "lcid 7: de",
  "lcid 2052: zh_CN",
  "lcid 31748: zh_Hant",
  "lcid 4105: en_CA",
  "lcid 99999: nil",
  "lcid 0: root",
  "to lcid en_US: 1033",
  "to lcid de_DE: 1031",
  "to lcid ja_JP: 1041",
  "to lcid zh_Hans_CN: 2052",
  "to lcid fr: 12",
  "to lcid xx_YY: nil",
  "to lcid es_ES: 3082",
  "abbreviations 51 EST America/New_York CEST Europe/Paris JST Asia/Tokyo version 2025b",
  "collations de true",
  "formatted de_DE@calendar=gregorian: 14. November 2023 um 22:13 1.234,5",
  "formatted en_US@rg=gbzzzz: 14 November 2023 at 22:13 1,234.5",
  "formatted fr_FR@numbers=latn: 14 novembre 2023 à 22:13 1 234,5",
]


@_silgen_name("swl_lkbehaviour_all") public func lkbehaviourAll() -> Int {
  let got = lkbehaviourCases()
  if got.count != expected_lkbehaviour.count {
    print("lkbehaviour: \(got.count) cases, \(expected_lkbehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_lkbehaviour).enumerated() where g != e {
    print("lkbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
