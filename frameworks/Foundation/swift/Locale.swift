// Locale: an identifier such as "en_US". The current locale comes from
// LC_ALL / LC_MESSAGES / LANG, defaulting to en_US.

@_silgen_name("getenv")
internal func _bitten_getenv(_ name: UnsafePointer<CChar>) -> UnsafeMutablePointer<CChar>?

public struct Locale: Hashable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
  public let identifier: String

  /// The identifier is kept as given ("en-US", "de_DE@collation=phonebook");
  /// its parts are read from it as needed.
  public init(identifier: String) { self.identifier = identifier }

  /// A BCP 47 "u" extension's keys and types as ICU keywords.
  internal static func _unicodeExtension(_ tags: [String]) -> [(String, String)] {
    let keys = ["ca": "calendar", "co": "collation", "cu": "currency", "nu": "numbers", "hc": "hours", "fw": "fw",
                "rg": "rg", "sd": "sd", "ms": "measure", "tz": "timezone"]
    let types = ["gregory": "gregorian", "ethioaa": "ethiopic-amete-alem", "dict": "dictionary",
                 "phonebk": "phonebook", "trad": "traditional"]
    var out: [(String, String)] = []
    var i = 0
    while i < tags.count {
      let k = tags[i].lowercased()
      var values: [String] = []
      i += 1
      while i < tags.count && tags[i].count > 2 { values.append(tags[i].lowercased()); i += 1 }
      guard let key = keys[k] else { continue }
      let v = values.joined(separator: "-")
      out.append((key, key == "measure" && v == "imperial" ? "uksystem" : types[v] ?? v))
    }
    return out
  }

  internal static var _environmentIdentifier: String {
    for name in ["LC_ALL", "LC_MESSAGES", "LANG"] {
      if let v = name.withCString({ _bitten_getenv($0) }) {
        let s = String(cString: v)
        if !s.isEmpty && s != "C" && s != "POSIX" { return s }
      }
    }
    return "en_US"
  }

  /// From the environment, as a POSIX locale name: "en_US.UTF-8" is en_US.
  public static var current: Locale {
    var s = _environmentIdentifier
    if let at = s.firstIndex(of: "@") { s = String(s[..<at]) }
    if let dot = s.firstIndex(of: ".") { s = String(s[..<dot]) }
    return Locale(identifier: s.replacingOccurrences(of: "-", with: "_"))
  }
  public static var autoupdatingCurrent: Locale { return current }
  public static var preferredLanguages: [String] {
    return [current._baseIdentifier.replacingOccurrences(of: "_", with: "-")]
  }
  public static var preferredLocales: [Locale] { return [current] }

  /// The identifier without its keywords, character set or BCP 47
  /// extensions, its parts joined by "_".
  internal var _baseIdentifier: String {
    var s: String = identifier
    if let at = s.firstIndex(of: "@") { s = String(s[..<at]) }
    if let dot = s.firstIndex(of: ".") { s = String(s[..<dot]) }
    var tags = s.split(separator: "-", omittingEmptySubsequences: false).flatMap { $0.split(separator: "_", omittingEmptySubsequences: false) }
      .map(String.init)
    if s.contains("-"), let ext = tags.indices.dropFirst().first(where: { tags[$0].count == 1 }) { tags.removeSubrange(ext...) }
    return tags.joined(separator: "_")
  }
  /// The identifier's keywords ("calendar" -> "japanese"), from "@" or from
  /// a BCP 47 "-u-" extension.
  internal var _keywords: [String: String] {
    var d: [String: String] = [:]
    for (k, v) in _keywordList where d[k] == nil { d[k] = v }
    return d
  }
  internal var _keywordList: [(String, String)] {
    let id: String = identifier
    var out: [(String, String)] = []
    if let at = id.firstIndex(of: "@") {
      for pair in id[id.index(after: at)...].split(separator: ";") {
        let kv = pair.split(separator: "=", maxSplits: 1)
        guard kv.count == 2 else { continue }
        out.append((kv[0].trimmingCharacters(in: .whitespaces).lowercased(), kv[1].trimmingCharacters(in: .whitespaces)))
      }
    } else if id.contains("-") {
      let tags = id.split(separator: "-").map(String.init)
      if let u = tags.indices.dropFirst().first(where: { tags[$0].lowercased() == "u" }) {
        out = Locale._unicodeExtension(Array(tags[(u + 1)...]))
      }
    }
    return out
  }
  /// The identifier's parts: language (lowercase), script (four letters),
  /// region (two letters, uppercase, or three digits) and variant (what
  /// follows: "POSIX").
  internal var _subtags: (language: String, script: String?, region: String?, variant: String?) {
    let parts = _baseIdentifier.split(separator: "_", omittingEmptySubsequences: false).map(String.init)
    guard let first = parts.first else { return ("", nil, nil, nil) }
    let lang = first.lowercased()
    var i = 1, script: String? = nil, region: String? = nil
    if i < parts.count && parts[i].count == 4 && parts[i].allSatisfy(\.isLetter) {
      script = parts[i].prefix(1).uppercased() + parts[i].dropFirst().lowercased(); i += 1
    }
    if i < parts.count && ((parts[i].count == 2 && parts[i].allSatisfy(\.isLetter)) || (parts[i].count == 3 && parts[i].allSatisfy(\.isNumber))) {
      region = parts[i].uppercased(); i += 1
    } else if i < parts.count && parts[i].isEmpty {
      i += 1   // "en__POSIX": no region
    }
    let variant = i < parts.count ? parts[i...].joined(separator: "_").uppercased() : nil
    return (lang, script, region, variant?.isEmpty == true ? nil : variant)
  }
  internal var _parts: (language: String, script: String?, region: String?) {
    let p = _subtags
    return (p.language, p.script, p.region)
  }
  public var languageCode: String? {
    let l = _parts.language
    return l.isEmpty ? nil : l
  }
  public var regionCode: String? { return region?.identifier }
  public var scriptCode: String? { return language.script?.identifier }
  public var variantCode: String? { return _subtags.variant }
  public var currencyCode: String? { return currency?.identifier }
  public var collationIdentifier: String? { return collation.identifier }
  public var collatorIdentifier: String? { return identifier }
  public var calendarIdentifier: Calendar.Identifier { return calendar.identifier }

  public var description: String { return identifier }
  public var debugDescription: String { return identifier }
}

extension Locale: Codable {
  public init(from decoder: any Decoder) throws {
    let c = try decoder.singleValueContainer()
    self.init(identifier: try c.decode(String.self))
  }
  public func encode(to encoder: any Encoder) throws {
    var c = encoder.singleValueContainer()
    try c.encode(identifier)
  }
}

// ---- Apple's typed locale parts ----

extension Locale {
  public struct LanguageCode: Hashable, Codable, Sendable, ExpressibleByStringLiteral, CustomDebugStringConvertible {
    public let identifier: String
    public init(_ identifier: String) { self.identifier = identifier }
    public init(stringLiteral value: String) { self.init(value) }
    public var debugDescription: String { return identifier }
  }
  public struct Region: Hashable, Codable, Sendable, ExpressibleByStringLiteral, CustomDebugStringConvertible {
    public let identifier: String
    public init(_ identifier: String) { self.identifier = identifier }
    public init(stringLiteral value: String) { self.init(value) }
    public var debugDescription: String { return identifier }
  }
  public struct Script: Hashable, Codable, Sendable, ExpressibleByStringLiteral, CustomDebugStringConvertible {
    public let identifier: String
    public init(_ identifier: String) { self.identifier = identifier }
    public init(stringLiteral value: String) { self.init(value) }
    public var debugDescription: String { return identifier }
  }
  public struct Currency: Hashable, Codable, Sendable, ExpressibleByStringLiteral, CustomDebugStringConvertible {
    public let identifier: String
    public init(_ identifier: String) { self.identifier = identifier }
    public init(stringLiteral value: String) { self.init(value) }
    public var debugDescription: String { return identifier }
  }
  public struct MeasurementSystem: Hashable, Codable, Sendable, CustomDebugStringConvertible {
    public let identifier: String
    public init(_ identifier: String) { self.identifier = identifier }
    public var debugDescription: String { return identifier }
    public static let metric = MeasurementSystem("metric")
    public static let us = MeasurementSystem("ussystem")
    public static let uk = MeasurementSystem("uksystem")
  }

  /// A language with its script and region (the script, when the
  /// identifier has none, is the language's usual one).
  public struct Language: Hashable, Codable, Sendable {
    public let languageCode: LanguageCode?
    public let script: Script?
    public let region: Region?
    public init(identifier: String) {
      let l = Locale(identifier: identifier)._parts
      languageCode = l.language.isEmpty ? nil : LanguageCode(l.language)
      region = l.region.map { Region($0) }
      script = (l.script ?? Locale._likelyScript(l.language, l.region)).map { Script($0) }
    }
    public init(languageCode: LanguageCode? = nil, script: Script? = nil, region: Region? = nil) {
      self.languageCode = languageCode
      self.script = script
      self.region = region
    }
    /// As ICU finds it in the locale's CLDR data: right to left for the
    /// languages written that way (Arabic, Hebrew, Persian, Urdu, Dhivehi,
    /// Yiddish, Syriac...) and for the script variants CLDR has data for
    /// (Punjabi in Arabic script); another script variant takes its
    /// language's direction (Azerbaijani in Arabic script is left to right,
    /// as CLDR has no data for it); the root locale is left to right.
    public var characterDirection: Locale.LanguageDirection {
      let lang = languageCode?.identifier ?? ""
      if let s = script?.identifier, let known = Locale._scriptDirections[lang + "_" + s] {
        return known ? .rightToLeft : .leftToRight
      }
      return Locale._rightToLeftLanguages.contains(lang) ? .rightToLeft : .leftToRight
    }
    /// Lines go top to bottom.
    public var lineLayoutDirection: Locale.LanguageDirection { return .topToBottom }
    public var minimalIdentifier: String { return languageCode?.identifier ?? "" }
    public var maximalIdentifier: String {
      return [languageCode?.identifier, script?.identifier, region?.identifier].compactMap { $0 }.joined(separator: "-")
    }
  }
  public var language: Language { return Language(identifier: identifier) }

  public typealias LanguageDirection = NSLocale.LanguageDirection
  internal static let _rightToLeftLanguages: Set<String> = ["ar", "he", "iw", "fa", "ur", "dv", "ps", "sd", "ug", "ckb", "yi", "ji",
                                                            "syr", "ks", "mzn", "lrc", "nqo", "arc", "sdh", "bgn", "rhg"]
  /// script variants with CLDR data of their own: right to left or not
  internal static let _scriptDirections: [String: Bool] = ["pa_Arab": true, "uz_Arab": true, "ff_Adlm": true, "sd_Deva": false,
                                                           "ks_Deva": false, "ms_Arab": true, "az_Arab": false]
  public static func characterDirection(forLanguage isoLangCode: String) -> LanguageDirection {
    return Language(identifier: isoLangCode).characterDirection
  }
  public static func lineDirection(forLanguage isoLangCode: String) -> LanguageDirection {
    return Language(identifier: isoLangCode).lineLayoutDirection
  }
  /// The region the locale's preferences follow: an "rg" keyword's
  /// ("gbzzzz", Britain), else the identifier's.
  public var region: Region? {
    if let rg = _keywords["rg"], rg.count >= 2 { return Region(rg.prefix(2).uppercased()) }
    return _parts.region.map { Region($0) }
  }

  public var currency: Currency? {
    if let c = _keywords["currency"] { return Currency(c.uppercased()) }
    guard let r = region?.identifier, let code = Locale._currencyByRegion[r] else { return nil }
    return Currency(code)
  }
  public var currencySymbol: String? {
    guard let code = currency?.identifier else { return nil }
    if let special = Locale._currencySymbols[code + "@" + _parts.language] { return special }
    return Locale._currencySymbols[code] ?? code
  }
  public var measurementSystem: MeasurementSystem {
    if let m = _keywords["measure"] ?? _keywords["ms"] { return MeasurementSystem(m == "imperial" ? "uksystem" : m) }
    let r = region?.identifier
    switch r {
    case "US", "LR", "MM": return .us
    case "GB": return .uk
    default: return r == nil && _parts.language == "en" ? .us : .metric
    }
  }
  public var usesMetricSystem: Bool { return measurementSystem == .metric }
  /// Traditional Chinese quotes with corner brackets, as Japanese does.
  internal var _quoteLanguage: String {
    let p = _parts
    if p.language == "zh" && (p.script == "Hant" || ["TW", "HK", "MO"].contains(p.region ?? "")) { return "ja" }
    return p.language
  }
  public var quotationBeginDelimiter: String? { return Locale._quotes(_quoteLanguage).0 }
  public var quotationEndDelimiter: String? { return Locale._quotes(_quoteLanguage).1 }
  public var alternateQuotationBeginDelimiter: String? { return Locale._quotes(_quoteLanguage).2 }
  public var alternateQuotationEndDelimiter: String? { return Locale._quotes(_quoteLanguage).3 }

  /// The identifier's parts and keywords, as Locale.Components.
  public struct Components: Hashable, Codable, Sendable {
    public var languageComponents: Language.Components
    public var calendar: Calendar.Identifier?
    public var collation: Collation?
    public var currency: Currency?
    public var numberingSystem: NumberingSystem?
    public var firstDayOfWeek: Weekday?
    public var hourCycle: HourCycle?
    public var measurementSystem: MeasurementSystem?
    public var region: Region?
    public var subdivision: Subdivision?
    public var timeZone: TimeZone?
    public var variant: Variant?
    public init(identifier: String) {
      let l = Locale(identifier: identifier)
      let p = l._subtags
      let k = l._keywords
      languageComponents = Language.Components(
        languageCode: p.language.isEmpty ? nil : LanguageCode(p.language), script: p.script.map { Script($0) },
        region: p.region.map { Region($0) })
      calendar = k["calendar"].flatMap(Calendar._identifier(cldr:))
      collation = k["collation"].map { Collation($0) }
      currency = k["currency"].map { Currency($0) }
      numberingSystem = k["numbers"].map { NumberingSystem($0) }
      firstDayOfWeek = k["fw"].flatMap(Weekday.init(rawValue:))
      hourCycle = k["hours"].flatMap(HourCycle.init(keyword:))
      measurementSystem = (k["measure"] ?? k["ms"]).map { MeasurementSystem($0 == "imperial" ? "uksystem" : $0) }
      region = k["rg"].flatMap { $0.count >= 2 ? Region($0.prefix(2).uppercased()) : nil }
      subdivision = k["sd"].map { Subdivision($0) }
      timeZone = nil
      variant = p.variant.map { Variant($0) }
    }
    public init(locale: Locale) { self.init(identifier: locale.identifier) }
    public init(languageCode: LanguageCode? = nil, script: Script? = nil, languageRegion: Region? = nil) {
      languageComponents = Language.Components(languageCode: languageCode, script: script, region: languageRegion)
    }
    /// The identifier these parts make ("en_US@calendar=japanese").
    internal var _identifier: String {
      var id = [languageComponents.languageCode?.identifier ?? "", languageComponents.script?.identifier,
                languageComponents.region?.identifier].compactMap { $0 }.joined(separator: "_")
      if let v = variant { id += (languageComponents.region == nil ? "__" : "_") + v.identifier }
      var k: [String] = []
      if let c = calendar { k.append("calendar=" + c._cldrName) }
      if let c = collation { k.append("collation=" + c.identifier) }
      if let c = currency { k.append("currency=" + c.identifier.lowercased()) }
      if let n = numberingSystem { k.append("numbers=" + n.identifier) }
      if let f = firstDayOfWeek { k.append("fw=" + f.rawValue) }
      if let h = hourCycle { k.append("hours=" + h._keyword) }
      if let m = measurementSystem { k.append("measure=" + m.identifier) }
      if let r = region { k.append("rg=" + r.identifier.lowercased() + "zzzz") }
      if let s = subdivision { k.append("sd=" + s.identifier) }
      return k.isEmpty ? id : id + "@" + k.joined(separator: ";")
    }
  }
  public init(languageCode: LanguageCode? = nil, script: Script? = nil, languageRegion: Region? = nil) {
    self.init(components: Components(languageCode: languageCode, script: script, languageRegion: languageRegion))
  }
  public init(languageComponents: Language.Components) {
    self.init(languageCode: languageComponents.languageCode, script: languageComponents.script, languageRegion: languageComponents.region)
  }
  public init(components: Components) { self.init(identifier: components._identifier) }

  public static func identifier(fromComponents dict: [String: String]) -> String {
    var id = [dict["kCFLocaleLanguageCodeKey"], dict["kCFLocaleScriptCodeKey"], dict["kCFLocaleCountryCodeKey"]]
      .compactMap { $0 }.joined(separator: "_")
    if let v = dict["kCFLocaleVariantCodeKey"] { id += (dict["kCFLocaleCountryCodeKey"] == nil ? "__" : "_") + v }
    let known: Set<String> = ["kCFLocaleLanguageCodeKey", "kCFLocaleScriptCodeKey", "kCFLocaleCountryCodeKey",
                              "kCFLocaleVariantCodeKey"]
    let keywords = dict.filter { !known.contains($0.key) }.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }
    return keywords.isEmpty ? id : id + "@" + keywords.joined(separator: ";")
  }
  public static func components(fromIdentifier id: String) -> [String: String] {
    let l = Locale(identifier: id)
    let p = l._subtags
    var d: [String: String] = l._keywords
    if !p.language.isEmpty { d["kCFLocaleLanguageCodeKey"] = p.language }
    if let s = p.script { d["kCFLocaleScriptCodeKey"] = s }
    if let r = p.region { d["kCFLocaleCountryCodeKey"] = r }
    if let v = p.variant { d["kCFLocaleVariantCodeKey"] = v }
    return d
  }
  public static var availableIdentifiers: [String] { return _list(_availableIdentifiers) }
  public static var isoLanguageCodes: [String] { return _list(_isoLanguages) }
  public static var isoRegionCodes: [String] { return _list(_isoRegions) }
  public static var isoCurrencyCodes: [String] { return _list(_isoCurrencies) }
  public static var commonISOCurrencyCodes: [String] { return _list(_commonCurrencies) }

  internal static func _list(_ s: String) -> [String] { return s.split(separator: " ").map(String.init) }
  internal static func _pairs(_ s: String) -> [(String, String)] {
    return s.split(separator: " ").compactMap { (p: Substring) -> (String, String)? in
      let kv = p.split(separator: "=", maxSplits: 1)
      return kv.count == 2 ? (String(kv[0]), String(kv[1])) : nil
    }
  }
  internal static func _map(_ s: String) -> [String: String] {
    var d: [String: String] = [:]
    for (k, v) in _pairs(s) where d[k] == nil { d[k] = v }
    return d
  }

  // -- data --

  internal static func _likelyScript(_ language: String, _ region: String?) -> String? {
    switch language {
    case "ja": return "Jpan"
    case "ko": return "Kore"
    case "zh": return (region == "TW" || region == "HK" || region == "MO") ? "Hant" : "Hans"
    case "ar", "fa", "ur": return "Arab"
    case "ru", "uk", "bg", "sr", "be", "mk", "kk": return "Cyrl"
    case "el": return "Grek"
    case "he": return "Hebr"
    case "hi", "mr", "ne": return "Deva"
    case "th": return "Thai"
    case "": return nil
    default: return "Latn"
    }
  }
  internal static let _currencyByRegion: [String: String] = _map(_regionCurrencies)
  internal static let _currencySymbols: [String: String] = [
    "USD": "$", "GBP": "£", "JPY": "¥", "CNY": "¥", "KRW": "₩", "INR": "₹", "CAD": "$", "AUD": "$", "CHF": "CHF",
    "RUB": "₽", "BRL": "R$", "MXN": "$", "SEK": "kr", "NOK": "kr", "DKK": "kr.", "PLN": "zł", "TRY": "₺", "CZK": "Kč",
    "EUR": "€", "EGP": "E£", "EGP@ar": "ج.م.\u{200F}", "TWD": "$", "HKD": "HK$", "SGD": "$", "NZD": "$", "ZAR": "R",
    "ILS": "₪", "UAH": "₴", "CAD@en": "CA$", "AUD@en": "A$",
  ]
  internal static func _quotes(_ language: String) -> (String, String, String, String) {
    switch language {
    case "de", "cs": return ("„", "“", "‚", "‘")
    case "fr": return ("«", "»", "«", "»")
    case "ja": return ("「", "」", "『", "』")
    case "zh": return ("“", "”", "‘", "’")
    case "sv", "fi": return ("”", "”", "’", "’")
    case "pl": return ("„", "”", "«", "»")
    case "ru", "uk": return ("«", "»", "„", "“")
    case "ar": return ("\"", "\"", "'", "'")
    default: return ("“", "”", "‘", "’")
    }
  }
}

extension Locale.Language {
  public struct Components: Hashable, Codable, Sendable {
    public var languageCode: Locale.LanguageCode?
    public var script: Locale.Script?
    public var region: Locale.Region?
    public init(languageCode: Locale.LanguageCode? = nil, script: Locale.Script? = nil, region: Locale.Region? = nil) {
      self.languageCode = languageCode
      self.script = script
      self.region = region
    }
  }
}

// MARK: - hour cycle, first weekday, numbering system

extension Locale {
  public enum HourCycle: Codable, Hashable, Sendable {
    /// 0–11, with AM/PM
    case zeroToEleven
    /// 1–12, with AM/PM
    case oneToTwelve
    /// 0–23
    case zeroToTwentyThree
    /// 1–24
    case oneToTwentyFour
  }
  /// The clock the locale tells time on: twelve hours in the regions that
  /// prefer it (CLDR's time data as ICU gives it), else twenty-four; with
  /// no region, as the language's main region does.
  public var hourCycle: HourCycle {
    if let h = _keywords["hours"].flatMap(HourCycle.init(keyword:)) { return h }
    let p = _parts
    if let r = region?.identifier { return Locale._twelveHourRegions.contains(r) ? .oneToTwelve : .zeroToTwentyThree }
    let key = p.script.map { "\(p.language)_\($0)" } ?? p.language
    return Locale._twelveHourLanguages.contains(key) ? .oneToTwelve : .zeroToTwentyThree
  }
  internal static let _twelveHourRegions: Set<String> = [
    "419", "AE", "AG", "AL", "AR", "AS", "AU", "BB", "BD", "BH", "BM", "BN", "BO", "BS", "BT", "CA", "CL", "CO", "CR",
    "CU", "CY", "DJ", "DM", "DO", "DZ", "EC", "EG", "EH", "ER", "ET", "FJ", "FM", "GD", "GH", "GM", "GR", "GT", "GU",
    "GY", "HK", "HN", "IN", "IQ", "JM", "JO", "KH", "KI", "KN", "KP", "KR", "KW", "KY", "LB", "LC", "LR", "LS", "LY",
    "MH", "MO", "MP", "MR", "MW", "MX", "MY", "NA", "NI", "NZ", "OM", "PA", "PE", "PG", "PH", "PK", "PR", "PS", "PW",
    "PY", "QA", "SA", "SB", "SD", "SG", "SL", "SO", "SS", "SV", "SY", "SZ", "TC", "TD", "TN", "TO", "TT", "TW", "UM",
    "US", "UY", "VC", "VE", "VG", "VI", "VU", "WS", "YE", "ZM",
  ]
  internal static let _twelveHourLanguages: Set<String> = [
    "ak", "am", "apw", "ar", "arn", "as", "bem", "bgc", "bho", "bn", "brx", "byn", "ccp", "ceb", "cho", "chr", "cic",
    "ckb", "csw", "doi", "dz", "ee", "el", "en", "fil", "gaa", "gez", "gn", "gu", "haw", "hi", "hi_Latn", "iu", "kab",
    "km", "kn", "ko", "kok", "kok_Deva", "kok_Latn", "kpe", "ks", "ks_Arab", "ks_Deva", "kxv", "kxv_Deva", "kxv_Latn",
    "kxv_Orya", "kxv_Telu", "lkt", "lut", "mai", "mi", "mic", "mid", "ml", "mni", "mni_Beng", "mni_Mtei", "moh", "mr",
    "ms", "ms_Arab", "mus", "naq", "nnp", "nus", "nv", "ny", "om", "or", "osa", "pa", "pa_Arab", "pa_Guru", "pqm",
    "qu", "raj", "sa", "sat", "sat_Deva", "sat_Olck", "sd", "sd_Arab", "sd_Deva", "sm", "so", "sq", "syr", "ta", "te",
    "ti", "tig", "to", "trv", "ur", "ur_Arab", "vai", "vai_Latn", "vai_Vaii", "wal", "xnr", "yue", "yue_Hant",
    "zh_Hant",
  ]

  public enum Weekday: String, Codable, Hashable, Sendable {
    case sunday = "sun", monday = "mon", tuesday = "tue", wednesday = "wed", thursday = "thu", friday = "fri", saturday = "sat"
  }
  /// The day a week starts on in the locale's region.
  public var firstDayOfWeek: Weekday {
    let all: [Weekday] = [.sunday, .monday, .tuesday, .wednesday, .thursday, .friday, .saturday]
    return all[(Calendar._firstWeekday(for: self) - 1 + 7) % 7]
  }

  public struct NumberingSystem: Codable, Hashable, Sendable, CustomDebugStringConvertible, ExpressibleByStringLiteral {
    public let identifier: String
    public init(_ identifier: String) { self.identifier = identifier }
    public init(stringLiteral value: String) { self.init(value) }
    public static var latn: NumberingSystem { return NumberingSystem("latn") }
    public var debugDescription: String { return identifier }
  }
  /// The digits the locale writes numbers with: Western ones, or the
  /// locale's own (Arabic-Indic in Egypt, Persian in Iran).
  public var numberingSystem: NumberingSystem { return NumberingSystem(_numbering.0) }
  /// The numbering systems the locale offers: its default, its own
  /// digits (Devanagari for Hindi) and Western ones.
  public var availableNumberingSystems: [NumberingSystem] { return _numbering.1.map { NumberingSystem($0) } }
}

// MARK: - time zone names

extension NSTimeZone {
  public enum NameStyle: Int, Sendable {
    case standard, shortStandard, daylightSaving, shortDaylightSaving, generic, shortGeneric
  }
}

extension TimeZone {
  /// The zone's name in a locale, as date patterns write it: long or short,
  /// for standard or daylight time, or the generic name.
  public func localizedName(for style: NSTimeZone.NameStyle, locale: Locale?) -> String? {
    let lang = (locale ?? Locale(identifier: "en_US")).identifier
    if lang == "en" || lang.hasPrefix("en_") || lang.hasPrefix("en-") || lang.isEmpty,
       let name = _bnTzEnglishName(identifier, style.rawValue) {
      return String(cString: name)
    }
    let f = DateFormatter()
    f.locale = locale ?? Locale(identifier: "en_US")
    f.timeZone = self
    switch style {
    case .standard: f.dateFormat = "zzzz"
    case .shortStandard: f.dateFormat = "z"
    case .daylightSaving: f.dateFormat = "zzzz"
    case .shortDaylightSaving: f.dateFormat = "z"
    case .generic: f.dateFormat = "vvvv"
    case .shortGeneric: f.dateFormat = "v"
    }
    // a moment in standard (or daylight) time this year
    let wantDaylight = style == .daylightSaving || style == .shortDaylightSaving
    let now = Date()
    var probe = now
    for month in 0..<12 {
      let d = now.addingTimeInterval(Double(month) * 30 * 86400)
      if isDaylightSavingTime(for: d) == wantDaylight { probe = d; break }
    }
    return f.string(from: probe)
  }
}

@_silgen_name("_bn_tz_english_name") func _bnTzEnglishName(_ zone: UnsafePointer<CChar>, _ style: Int) -> UnsafePointer<CChar>?

extension Locale {
  /// Default and available numbering systems where they are not just
  /// Western digits, by language (with script and/or region where those
  /// change them), from CLDR as ICU gives it: "ar" writes Western digits
  /// but "ar_EG" Arabic-Indic ones; "hi" offers Devanagari digits.
  internal static let _numberingSystems: [String: (String, String)] = [
    "am": ("latn", "ethi latn"), "ar": ("latn", "arab latn"), "ar_BH": ("arab", "arab latn"), "ar_DJ": ("arab", "arab latn"),
    "ar_EG": ("arab", "arab latn"), "ar_ER": ("arab", "arab latn"), "ar_IL": ("arab", "arab latn"), "ar_IQ": ("arab", "arab latn"),
    "ar_JO": ("arab", "arab latn"), "ar_KM": ("arab", "arab latn"), "ar_KW": ("arab", "arab latn"), "ar_LB": ("arab", "arab latn"),
    "ar_MR": ("arab", "arab latn"), "ar_OM": ("arab", "arab latn"), "ar_PS": ("arab", "arab latn"), "ar_QA": ("arab", "arab latn"),
    "ar_SA": ("arab", "arab latn"), "ar_SD": ("arab", "arab latn"), "ar_SO": ("arab", "arab latn"), "ar_SS": ("arab", "arab latn"),
    "ar_SY": ("arab", "arab latn"), "ar_TD": ("arab", "arab latn"), "ar_YE": ("arab", "arab latn"), "as": ("beng", "beng latn"),
    "bgc": ("deva", "deva latn"), "bho": ("deva", "deva latn"), "bn": ("latn", "beng latn"), "bo": ("latn", "tibt latn"),
    "brx": ("latn", "deva latn"), "byn": ("latn", "ethi latn"), "ccp": ("cakm", "cakm latn"), "ckb": ("arab", "arab latn"),
    "doi": ("latn", "deva latn"), "dv": ("latn", "arab latn"), "dz": ("tibt", "tibt latn"), "el": ("latn", "grek latn"),
    "fa": ("arabext", "arabext latn"), "ff_Adlm": ("adlm", "adlm latn"), "gu": ("latn", "gujr latn"), "he": ("latn", "hebr latn"),
    "hi": ("latn", "deva latn"), "hi_Latn": ("latn", "latn"), "hy": ("latn", "armn latn"), "ja": ("latn", "jpan jpanfin latn"),
    "jv": ("latn", "java latn"), "ka": ("latn", "geor latn"), "km": ("latn", "khmr latn"), "kn": ("latn", "knda latn"),
    "kok": ("latn", "deva latn"), "kok_Latn": ("latn", "latn"), "ks": ("arabext", "arabext latn"), "ks_Deva": ("latn", "latn"),
    "kxv_Deva": ("latn", "deva latn"), "kxv_Orya": ("latn", "orya latn"), "kxv_Telu": ("latn", "telu latn"), "lo": ("latn", "laoo latn"),
    "lrc": ("arabext", "arabext latn"), "mai": ("latn", "deva latn"), "ml": ("latn", "mlym latn"), "mni": ("beng", "beng latn"),
    "mni_Mtei": ("mtei", "mtei latn"), "mr": ("latn", "deva latn"), "ms_Arab": ("latn", "arab latn"), "my": ("mymr", "mymr latn"),
    "mzn": ("arabext", "arabext latn"), "ne": ("deva", "deva latn"), "nqo": ("nkoo", "nkoo latn"), "om": ("latn", "ethi latn"),
    "or": ("latn", "orya latn"), "pa": ("latn", "guru latn"), "pa_Arab": ("arabext", "arabext latn"), "ps": ("arabext", "arabext latn"),
    "raj": ("deva", "deva latn"), "sa": ("deva", "deva latn"), "sat": ("olck", "olck latn"), "sat_Deva": ("deva", "deva latn"),
    "sd": ("arab", "arab latn"), "sd_Deva": ("latn", "latn"), "ta": ("latn", "taml tamldec latn"), "te": ("latn", "telu latn"),
    "th": ("latn", "thai latn"), "ti": ("latn", "ethi latn"), "tig": ("latn", "ethi latn"), "ug": ("latn", "arabext latn"),
    "ur": ("latn", "arabext latn"), "uz_Arab": ("arabext", "arabext latn"), "vai": ("latn", "vaii latn"), "wal": ("latn", "ethi latn"),
    "xnr": ("latn", "deva latn"), "yi": ("latn", "hebr latn"), "yue": ("latn", "hanidec hant hantfin latn"), "yue_Hans": ("latn", "hanidec hans hansfin latn"),
    "zh": ("latn", "hanidec hans hansfin latn"), "zh_Hant": ("latn", "hanidec hant hantfin latn"),
  ]
  internal var _numbering: (String, [String]) {
    let parts = _baseIdentifier.split(separator: "_").map(String.init)
    let lang = parts.first ?? ""
    var i = 1, script: String? = nil, region: String? = nil
    if i < parts.count && parts[i].count == 4 { script = parts[i]; i += 1 }
    if i < parts.count && (parts[i].count == 2 || parts[i].count == 3) { region = parts[i] }
    if script == nil {
      switch (lang, region ?? "") {
      case ("zh", "TW"), ("zh", "HK"), ("zh", "MO"): script = "Hant"
      case ("yue", "CN"): script = "Hans"
      case ("pa", "PK"), ("uz", "AF"): script = "Arab"
      default: break
      }
    }
    var keys: [String] = []
    if let s = script, let r = region { keys.append("\(lang)_\(s)_\(r)") }
    if let r = region { keys.append("\(lang)_\(r)") }
    if let s = script { keys.append("\(lang)_\(s)") }
    keys.append(lang)
    var found = ("latn", ["latn"])
    for k in keys {
      if let e = Locale._numberingSystems[k] { found = (e.0, e.1.split(separator: " ").map(String.init)); break }
    }
    if let n = _keywords["numbers"] {
      found.0 = n
      if !found.1.contains(n) { found.1.insert(n, at: 0) }
    }
    return found
  }
}

// ---- keywords, collation, variants, regions, codes ----

extension Locale {
  public struct Collation: Hashable, Codable, Sendable, ExpressibleByStringLiteral, CustomDebugStringConvertible {
    public var identifier: String
    public init(_ identifier: String) { self.identifier = identifier }
    public init(stringLiteral value: String) { self.init(value) }
    public var debugDescription: String { return identifier }
    public static let searchRules = Collation("search")
    public static let standard = Collation("standard")
    /// The collations CLDR has (beyond each language's standard order).
    public static var availableCollations: [Collation] {
      return ["big5han", "compat", "dict", "emoji", "eor", "gb2312", "phonebk", "phonetic", "pinyin", "reformed", "search",
              "searchjl", "standard", "stroke", "trad", "unihan", "zhuyin"].map { Collation($0) }
    }
    public static func availableCollations(for language: Language) -> [Collation] {
      var out: [Collation] = [.standard, .searchRules]
      switch language.languageCode?.identifier {
      case "de": out.append("phonebook")
      case "es": out.append("traditional")
      case "zh": out += ["pinyin", "stroke", "zhuyin", "big5han", "gb2312", "unihan"].map { Collation($0) }
      case "ja": out.append("unihan")
      case "ko": out += ["searchjl", "unihan"].map { Collation($0) }
      default: break
      }
      return out
    }
  }
  public struct Variant: Hashable, Codable, Sendable, ExpressibleByStringLiteral, CustomDebugStringConvertible {
    public var identifier: String
    public init(_ identifier: String) { self.identifier = identifier }
    public init(stringLiteral value: String) { self.init(value) }
    public var debugDescription: String { return identifier }
    public static let posix = Variant("posix")
  }
  public struct Subdivision: Hashable, Codable, Sendable, ExpressibleByStringLiteral, CustomDebugStringConvertible {
    public var identifier: String
    public init(_ identifier: String) { self.identifier = identifier }
    public init(stringLiteral value: String) { self.init(value) }
    public var debugDescription: String { return identifier }
    /// The region as a whole ("uszzzz").
    public static func subdivision(for region: Region) -> Subdivision { return Subdivision(region.identifier.lowercased() + "zzzz") }
  }

  /// A "calendar" keyword's calendar (japanese, buddhist...), else the
  /// Gregorian one; its locale is this one.
  public var calendar: Calendar {
    var c = Calendar(identifier: _keywords["calendar"].flatMap(Calendar._identifier(cldr:)) ?? .gregorian)
    c.locale = self
    return c
  }
  public var collation: Collation { return Collation(_keywords["collation"] ?? "standard") }
  public var variant: Variant? { return _subtags.variant.map { Variant($0) } }
  public var subdivision: Subdivision? { return _keywords["sd"].map { Subdivision($0) } }
  public var timeZone: TimeZone? {
    guard let tz = _keywords["timezone"] else { return nil }
    return TimeZone(identifier: tz)
  }

  public enum IdentifierType: Sendable {
    /// "th_TH@calendar=gregorian;numbers=thai"
    case icu
    /// "th-TH-u-ca-gregory-nu-thai"
    case bcp47
    /// "th_TH_u_ca_gregory_nu_thai"
    case cldr
  }
  public func identifier(_ type: IdentifierType) -> String {
    return Locale.identifier(type, from: identifier)
  }
  public static func identifier(_ type: IdentifierType, from string: String) -> String {
    let l = Locale(identifier: string)
    let p = l._subtags
    if type == .icu {
      var id = [p.language, p.script, p.region].compactMap { $0 }.joined(separator: "_")
      if let v = p.variant { id += (p.region == nil ? "__" : "_") + v }
      let keys = l._keywords.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }
      return keys.isEmpty ? id : id + "@" + keys.joined(separator: ";")
    }
    var tags = [p.language.isEmpty ? "und" : p.language.lowercased()]
    if let s = p.script { tags.append(s) }
    if let r = p.region { tags.append(r.uppercased()) }
    let bcp = ["calendar": "ca", "collation": "co", "currency": "cu", "numbers": "nu", "hours": "hc", "fw": "fw", "rg": "rg",
               "sd": "sd", "measure": "ms", "timezone": "tz"]
    let types = ["gregorian": "gregory", "ethiopic-amete-alem": "ethioaa", "dictionary": "dict",
                 "phonebook": "phonebk", "traditional": "trad"]
    let keys = l._keywords.compactMap { k, v -> (String, String)? in
      guard let key = bcp[k] else { return nil }
      let value = types[v] ?? (key == "ms" && v == "uksystem" ? "imperial" : v.lowercased())
      return (key, value)
    }.sorted { $0.0 < $1.0 }
    let variantIsKeyword = p.variant == "POSIX"
    if let v = p.variant, !variantIsKeyword { tags.append(v.lowercased()) }
    if !keys.isEmpty || variantIsKeyword {
      tags.append("u")
      for (k, v) in keys { tags.append(k); tags += v.split(separator: "-").map(String.init) }
      if variantIsKeyword { tags += ["va", "posix"] }
    }
    return tags.joined(separator: type == .bcp47 ? "-" : "_")
  }

  /// "EN_us" -> "en_US": letters cased by part, old language codes
  /// replaced ("iw" -> "he").
  public static func canonicalIdentifier(from string: String) -> String {
    let l = Locale(identifier: string)
    let p = l._subtags
    var lang = p.language.lowercased()
    lang = _replacedLanguages[lang] ?? lang
    var id = [lang, p.script.map { Script($0).identifier }, p.region?.uppercased()].compactMap { $0 }.joined(separator: "_")
    if let v = p.variant { id += (p.region == nil ? "__" : "_") + v.uppercased() }
    let keys = l._keywordList.map { "\($0.0)=\($0.1)" }
    return keys.isEmpty ? id : id + "@" + keys.joined(separator: ";")
  }
  /// "en_us" -> "en-US", a BCP 47 language tag.
  public static func canonicalLanguageIdentifier(from string: String) -> String {
    let c = Locale(identifier: canonicalIdentifier(from: string))
    let p = c._subtags
    return [p.language, p.script, p.region].compactMap { $0 }.joined(separator: "-")
  }
  internal static let _replacedLanguages = ["iw": "he", "in": "id", "ji": "yi", "jw": "jv", "mo": "ro", "tl": "fil", "no": "nb"]

  /// The Windows locale code (LCID): an exact code's locale, else its
  /// language's (the code's low ten bits).
  public static func identifier(fromWindowsLocaleCode code: Int) -> String? {
    guard code >= 0 && code < 0x10000 else { return nil }
    let table = _windowsLocaleTable
    return table[code] ?? table[code & 0x3FF]
  }
  public static func windowsLocaleCode(fromIdentifier identifier: String) -> Int? {
    return _windowsCodeTable[Locale.identifier(.icu, from: identifier)].flatMap { Int($0) }
  }
  internal static let _windowsLocaleTable: [Int: String] = {
    var d: [Int: String] = [:]
    for (k, v) in _pairs(_windowsLocales) { if let n = Int(k) { d[n] = v } }
    return d
  }()
  internal static let _windowsCodeTable: [String: String] = _map(_windowsCodes)
}

extension Locale.HourCycle {
  /// From an "hours" keyword: h11, h12, h23 or h24.
  internal init?(keyword: String) {
    switch keyword.lowercased() {
    case "h11": self = .zeroToEleven
    case "h12": self = .oneToTwelve
    case "h23": self = .zeroToTwentyThree
    case "h24": self = .oneToTwentyFour
    default: return nil
    }
  }
  internal var _keyword: String {
    switch self {
    case .zeroToEleven: return "h11"
    case .oneToTwelve: return "h12"
    case .zeroToTwentyThree: return "h23"
    case .oneToTwentyFour: return "h24"
    }
  }
}

extension Calendar {
  internal static let _cldrNames: [(String, Calendar.Identifier)] = [
    ("gregorian", .gregorian), ("buddhist", .buddhist), ("chinese", .chinese), ("coptic", .coptic),
    ("ethiopic", .ethiopicAmeteMihret), ("ethiopic-amete-alem", .ethiopicAmeteAlem), ("hebrew", .hebrew),
    ("iso8601", .iso8601), ("indian", .indian), ("islamic", .islamic), ("islamic-civil", .islamicCivil),
    ("japanese", .japanese), ("persian", .persian), ("roc", .republicOfChina), ("islamic-tbla", .islamicTabular),
    ("islamic-umalqura", .islamicUmmAlQura),
  ]
  internal static func _identifier(cldr name: String) -> Calendar.Identifier? {
    let aliases = ["gregory": "gregorian", "ethioaa": "ethiopic-amete-alem", "islamicc": "islamic-civil"]
    let n = name.lowercased()
    return _cldrNames.first { $0.0 == (aliases[n] ?? n) }?.1
  }
}
extension Calendar.Identifier {
  internal var _cldrName: String { return Calendar._cldrNames.first { $0.1 == self }?.0 ?? "gregorian" }
}

extension Locale.LanguageCode {
  public enum IdentifierType: Sendable { case alpha2, alpha3 }
  /// The code as two letters ("en") or three ("eng").
  public func identifier(_ type: IdentifierType) -> String? {
    let code = identifier.lowercased()
    let alpha3 = Locale._alpha3Table
    let two = code.count == 2 ? (Locale._isoLanguageSet.contains(code) ? code : nil)
                              : alpha3.first { $0.value == code }?.key ?? (Locale._isoLanguageSet.contains(code) ? code : nil)
    guard let two else { return nil }
    switch type {
    case .alpha2: return two
    case .alpha3: return alpha3[two] ?? (two.count == 3 ? two : nil)
    }
  }
  /// An ISO 639 code, two letters or three.
  public var isISOLanguage: Bool { return identifier(.alpha2) != nil }
  public static var isoLanguageCodes: [Locale.LanguageCode] { return Locale.isoLanguageCodes.map { Locale.LanguageCode($0) } }
  public static let unidentified = Locale.LanguageCode("und")
  public static let uncoded = Locale.LanguageCode("zxx")
  public static let multiple = Locale.LanguageCode("mul")
  public static let unavailable = Locale.LanguageCode("mis")
}
extension Locale {
  internal static let _alpha3Table: [String: String] = _map(_alpha3)
  internal static let _isoLanguageSet = Set(_list(_isoLanguages))
}

extension Locale.Script {
  /// Four letters, as ISO 15924 codes are.
  public var isISOScript: Bool { return identifier.count == 4 && identifier.allSatisfy(\.isLetter) }
  public static let unknown = Locale.Script("Zzzz")
}

extension Locale.Currency {
  public var isISOCurrency: Bool { return Locale._isoCurrencySet.contains(identifier) }
  public static let unknown = Locale.Currency("xxx")
  public static var isoCurrencies: [Locale.Currency] { return Locale.isoCurrencyCodes.map { Locale.Currency($0) } }
}
extension Locale {
  internal static let _isoCurrencySet = Set(_list(_isoCurrencies))
}

extension Locale.NumberingSystem {
  public static var availableNumberingSystems: [Locale.NumberingSystem] {
    var seen = Set<String>()
    var out: [Locale.NumberingSystem] = []
    for (_, v) in Locale._numberingSystems {
      for n in v.1.split(separator: " ") where seen.insert(String(n)).inserted { out.append(Locale.NumberingSystem(String(n))) }
    }
    return out.sorted { $0.identifier < $1.identifier }
  }
}

extension Locale.Region {
  public static let unknown = Locale.Region("ZZ")
  public var isISORegion: Bool { return identifier == "ZZ" || Locale._isoRegionSet.contains(identifier) }
  /// The regions this one is made of: continents of the world, countries
  /// of a subcontinent.
  public var subRegions: [Locale.Region] {
    return Locale._subRegionTable[identifier].map { $0.split(separator: ",").map { Locale.Region(String($0)) } } ?? []
  }
  public var containingRegion: Locale.Region? { return Locale._containingTable[identifier].map { Locale.Region($0) } }
  public var continent: Locale.Region? { return Locale._continentTable[identifier].map { Locale.Region($0) } }
  /// The subcontinent (the containing region below a continent).
  public var subcontinent: Locale.Region? {
    var r = self
    while let up = r.containingRegion {
      if up.category == .subcontinent { return up }
      r = up
    }
    return nil
  }
  public static var isoRegions: [Locale.Region] { return Locale._list(Locale._isoRegions).map { Locale.Region($0) } }

  public struct Category: Codable, Sendable, Hashable, CustomDebugStringConvertible {
    let name: String
    public var debugDescription: String { return name }
    public static let world = Category(name: "world")
    public static let continent = Category(name: "continent")
    public static let subcontinent = Category(name: "subcontinent")
    public static let territory = Category(name: "territory")
    public static let grouping = Category(name: "grouping")
  }
  /// world (001); a continent (in the world); a subcontinent (in a
  /// continent); a territory (a country, two letters); else a grouping
  /// (the European Union, Latin America).
  public var category: Category? {
    guard Locale._isoRegionSet.contains(identifier) else { return nil }
    if identifier == "001" { return .world }
    if identifier.first?.isLetter == true && identifier.count == 2 && !Locale._groupingCodes.contains(identifier) {
      return .territory
    }
    if containingRegion?.identifier == "001" { return .continent }
    if let up = containingRegion, up.containingRegion?.identifier == "001" { return .subcontinent }
    return .grouping
  }
  public static func isoRegions(ofCategory category: Category) -> [Locale.Region] {
    return isoRegions.filter { $0.category == category }
  }
  public func subRegions(ofCategory category: Category) -> [Locale.Region] {
    var out: [Locale.Region] = []
    var queue = subRegions
    var seen = Set<String>()
    while !queue.isEmpty {
      let r = queue.removeFirst()
      guard seen.insert(r.identifier).inserted else { continue }
      if r.category == category { out.append(r) }
      queue += r.subRegions
    }
    return out
  }
}
extension Locale {
  internal static let _isoRegionSet = Set(_list(_isoRegions))
  internal static let _subRegionTable: [String: String] = _map(_subRegions)
  internal static let _containingTable: [String: String] = _map(_containingRegions)
  internal static let _continentTable: [String: String] = _map(_continents)
  /// two-letter codes for groupings, not countries
  internal static let _groupingCodes: Set<String> = ["EU", "EZ", "UN", "QO"]
}

extension TimeZone {
  /// Common abbreviations and the zones they stand for ("EST" ->
  /// "America/New_York").
  public static var abbreviationDictionary: [String: String] {
    get { return _abbreviations.value }
    set { _abbreviations.value = newValue }
  }
  public static var timeZoneDataVersion: String { return Locale._timeZoneDataVersion }
}
private final class _AbbreviationBox: @unchecked Sendable {
  var value: [String: String] = Locale._map(Locale._zoneAbbreviations)
}
private let _abbreviations = _AbbreviationBox()
