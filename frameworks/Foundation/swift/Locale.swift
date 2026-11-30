// Locale: an identifier such as "en_US". The current locale comes from
// LC_ALL / LC_MESSAGES / LANG, defaulting to en_US.

@_silgen_name("getenv")
internal func _bitten_getenv(_ name: UnsafePointer<CChar>) -> UnsafeMutablePointer<CChar>?

public struct Locale: Hashable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
  public let identifier: String

  public init(identifier: String) { self.identifier = Locale._canonical(identifier) }

  internal static func _canonical(_ id: String) -> String {
    // "en-US.UTF-8" -> "en_US"
    var s = id
    if let dot = s.firstIndex(of: ".") { s = String(s[..<dot]) }
    if let at = s.firstIndex(of: "@") { s = String(s[..<at]) }
    return s.replacingOccurrences(of: "-", with: "_")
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

  public static var current: Locale { return Locale(identifier: _environmentIdentifier) }
  public static var autoupdatingCurrent: Locale { return current }
  public static var preferredLanguages: [String] {
    return [current.identifier.replacingOccurrences(of: "_", with: "-")]
  }

  /// The identifier's parts: language, script (four letters) and region.
  internal var _parts: (language: String, script: String?, region: String?) {
    let parts = identifier.split(separator: "_").map(String.init)
    guard let lang = parts.first else { return ("", nil, nil) }
    var i = 1, script: String? = nil, region: String? = nil
    if i < parts.count && parts[i].count == 4 { script = parts[i]; i += 1 }
    if i < parts.count && (parts[i].count == 2 || parts[i].count == 3) && parts[i] != "POSIX" { region = parts[i] }
    return (lang, script, region)
  }
  public var languageCode: String? {
    let l = _parts.language
    return l.isEmpty ? nil : l
  }
  public var regionCode: String? { return _parts.region }
  public var scriptCode: String? { return language.script?.identifier }
  public var currencyCode: String? { return currency?.identifier }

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
    public init(_ identifier: String) { self.identifier = identifier.lowercased() }
    public init(stringLiteral value: String) { self.init(value) }
    public var debugDescription: String { return identifier }
    public static let english = LanguageCode("en")
    public static let german = LanguageCode("de")
    public static let french = LanguageCode("fr")
    public static let japanese = LanguageCode("ja")
    public static let chinese = LanguageCode("zh")
    public static let spanish = LanguageCode("es")
  }
  public struct Region: Hashable, Codable, Sendable, ExpressibleByStringLiteral, CustomDebugStringConvertible {
    public let identifier: String
    public init(_ identifier: String) { self.identifier = identifier.uppercased() }
    public init(stringLiteral value: String) { self.init(value) }
    public var debugDescription: String { return identifier }
    public static let unitedStates = Region("US")
    public static let unitedKingdom = Region("GB")
    public static let germany = Region("DE")
    public static let japan = Region("JP")
  }
  public struct Script: Hashable, Codable, Sendable, ExpressibleByStringLiteral, CustomDebugStringConvertible {
    public let identifier: String
    public init(_ identifier: String) {
      self.identifier = identifier.prefix(1).uppercased() + identifier.dropFirst().lowercased()
    }
    public init(stringLiteral value: String) { self.init(value) }
    public var debugDescription: String { return identifier }
    public static let latin = Script("Latn")
  }
  public struct Currency: Hashable, Codable, Sendable, ExpressibleByStringLiteral, CustomDebugStringConvertible {
    public let identifier: String
    public init(_ identifier: String) { self.identifier = identifier.uppercased() }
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

  public enum LanguageDirection: UInt, Sendable {
    case unknown = 0, leftToRight = 1, rightToLeft = 2, topToBottom = 3, bottomToTop = 4
  }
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
  public var region: Region? { return _parts.region.map { Region($0) } }

  public var currency: Currency? {
    guard let r = _parts.region, let code = Locale._currencyByRegion[r] else { return nil }
    return Currency(code)
  }
  public var currencySymbol: String? {
    guard let code = currency?.identifier else { return nil }
    if let special = Locale._currencySymbols[code + "@" + _parts.language] { return special }
    return Locale._currencySymbols[code] ?? code
  }
  public var measurementSystem: MeasurementSystem {
    switch _parts.region {
    case "US", "LR", "MM": return .us
    case "GB": return .uk
    default: return _parts.region == nil && _parts.language == "en" ? .us : .metric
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

  /// The identifier's parts, as Locale.Components.
  public struct Components: Hashable, Sendable {
    public var languageComponents: Language.Components
    public var region: Region?
    public init(identifier: String) {
      let p = Locale(identifier: identifier)._parts
      languageComponents = Language.Components(
        languageCode: p.language.isEmpty ? nil : LanguageCode(p.language), script: p.script.map { Script($0) }, region: nil)
      region = p.region.map { Region($0) }
    }
    public init(locale: Locale) { self.init(identifier: locale.identifier) }
    public init(languageCode: LanguageCode? = nil, script: Script? = nil, languageRegion: Region? = nil) {
      languageComponents = Language.Components(languageCode: languageCode, script: script, region: languageRegion)
      region = languageRegion
    }
  }
  public init(components: Components) {
    let parts = [components.languageComponents.languageCode?.identifier, components.languageComponents.script?.identifier,
                 (components.region ?? components.languageComponents.region)?.identifier].compactMap { $0 }
    self.init(identifier: parts.joined(separator: "_"))
  }

  public static func identifier(fromComponents dict: [String: String]) -> String {
    let parts = [dict["kCFLocaleLanguageCodeKey"], dict["kCFLocaleScriptCodeKey"], dict["kCFLocaleCountryCodeKey"]]
    return parts.compactMap { $0 }.joined(separator: "_")
  }
  public static func components(fromIdentifier id: String) -> [String: String] {
    let p = Locale(identifier: id)._parts
    var d: [String: String] = [:]
    if !p.language.isEmpty { d["kCFLocaleLanguageCodeKey"] = p.language }
    if let s = p.script { d["kCFLocaleScriptCodeKey"] = s }
    if let r = p.region { d["kCFLocaleCountryCodeKey"] = r }
    return d
  }
  public static var availableIdentifiers: [String] {
    return ["en_US", "en_GB", "en_CA", "en_AU", "de_DE", "de_CH", "fr_FR", "fr_CA", "es_ES", "es_MX", "it_IT", "ja_JP",
            "zh_Hans_CN", "zh_Hant_TW", "ko_KR", "pt_BR", "pt_PT", "ru_RU", "sv_SE", "nl_NL", "pl_PL", "tr_TR", "ar_EG"]
  }
  public static var isoLanguageCodes: [String] {
    return ["ar", "cs", "da", "de", "el", "en", "es", "fi", "fr", "he", "hi", "id", "it", "ja", "ko", "nb", "nl", "pl", "pt",
            "ru", "sv", "th", "tr", "uk", "vi", "zh"]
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
  internal static let _currencyByRegion: [String: String] = [
    "US": "USD", "GB": "GBP", "JP": "JPY", "CN": "CNY", "KR": "KRW", "IN": "INR", "CA": "CAD", "AU": "AUD", "CH": "CHF",
    "RU": "RUB", "BR": "BRL", "MX": "MXN", "SE": "SEK", "NO": "NOK", "DK": "DKK", "PL": "PLN", "TR": "TRY", "CZ": "CZK",
    "EG": "EGP", "TW": "TWD", "HK": "HKD", "SG": "SGD", "NZ": "NZD", "ZA": "ZAR", "IL": "ILS", "UA": "UAH",
    "DE": "EUR", "FR": "EUR", "ES": "EUR", "IT": "EUR", "NL": "EUR", "PT": "EUR", "AT": "EUR", "BE": "EUR", "FI": "EUR",
    "IE": "EUR", "GR": "EUR", "LU": "EUR",
  ]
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
  public struct Components: Hashable, Sendable {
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
