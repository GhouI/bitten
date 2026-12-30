// Locale.localizedString(for...): the names of languages, regions, scripts,
// variants, calendars, collations, currencies and whole locale identifiers
// in a locale's language, from the generated tables (DisplayNames.swift).
// A locale without a table of its own uses its language's (Traditional
// Chinese: Taiwan's or Hong Kong's), else English.

extension Locale {
  /// The names for this locale: its table over its language's first.
  internal var _displayNames: [String: String] {
    let key = _displayTableID
    if let cached = _DisplayNameCache.shared.get(key) { return cached }
    var names: [String: String] = [:]
    func load(_ id: String) {
      guard let row = Locale._displayNameRows.first(where: { $0.id == id }) else { return }
      if let base = row.base { load(base) }
      for line in row.names.split(separator: "\n") {
        guard let sep = line.firstIndex(of: "\u{1F}") else { continue }
        let name = String(line[line.index(after: sep)...])
        names[String(line[..<sep])] = name.isEmpty ? nil : name
      }
    }
    load(key)
    _DisplayNameCache.shared.set(key, names)
    return names
  }
  /// The table this locale's names come from.
  internal var _displayTableID: String {
    let p = _subtags
    let rows = Locale._displayNameRows
    let exact = [p.language, p.region].compactMap { $0 }.joined(separator: "_")
    if rows.contains(where: { $0.id == exact }) { return exact }
    if p.language == "zh" {
      if p.region == "HK" || p.region == "MO" { return "zh_HK" }
      return p.script == "Hant" || p.region == "TW" ? "zh_TW" : "zh_CN"
    }
    return rows.first { $0.id.hasPrefix(p.language + "_") }?.id ?? "en_US"
  }

  public func localizedString(forLanguageCode languageCode: String) -> String? {
    let code = languageCode.split(whereSeparator: { $0 == "_" || $0 == "-" }).first.map { $0.lowercased() } ?? ""
    return _displayNames["L" + code]
  }
  public func localizedString(forRegionCode regionCode: String) -> String? {
    return _displayNames["R" + regionCode.uppercased()]
  }
  public func localizedString(forScriptCode scriptCode: String) -> String? {
    return _displayNames["S" + scriptCode.prefix(1).uppercased() + scriptCode.dropFirst().lowercased()]
  }
  public func localizedString(forVariantCode variantCode: String) -> String? {
    let names = _displayNames
    return names["V" + variantCode.uppercased()] ?? names["W" + variantCode.uppercased()]
  }
  public func localizedString(for calendarIdentifier: Calendar.Identifier) -> String? {
    return _displayNames["C" + calendarIdentifier._cldrName]
  }
  public func localizedString(forCurrencyCode currencyCode: String) -> String? {
    return _displayNames["$" + currencyCode.uppercased()]
  }
  public func localizedString(forCollationIdentifier collationIdentifier: String) -> String? {
    let aliases = ["phonebk": "phonebook", "trad": "traditional", "dict": "dictionary"]
    let id = collationIdentifier.lowercased()
    return _displayNames["O" + (aliases[id] ?? id)]
  }
  public func localizedString(forCollatorIdentifier collatorIdentifier: String) -> String? {
    return localizedString(forIdentifier: collatorIdentifier)
  }

  /// A whole identifier's name: the language's (or a language and script's
  /// own name), then the script, region, variant and keywords, as the
  /// locale puts them ("English (United States, Computer)"); nil when a
  /// part has no name.
  public func localizedString(forIdentifier identifier: String) -> String? {
    // a part this language has no name for: the whole name in English (as
    // ICU falls back)
    if let name = Locale._identifierName(identifier, _displayNames) { return name }
    if _displayTableID == "en_US" { return nil }
    return Locale._identifierName(identifier, Locale(identifier: "en_US")._displayNames)
  }

  internal static func _identifierName(_ identifier: String, _ names: [String: String]) -> String? {
    let l = Locale(identifier: identifier)
    let p = l._subtags
    guard !p.language.isEmpty else { return nil }
    var parts: [String] = []
    var name: String
    var merged = false
    if let s = p.script, let special = names["N\(p.language)_\(s)"] {
      name = special
    } else if let s = p.script, let special = names["M\(p.language)_\(s)"] {
      name = special
      merged = true
    } else {
      guard let n = names["L" + p.language] else { return nil }
      name = n
      if let s = p.script {
        guard let sn = names["S" + s] else { return nil }
        parts.append(sn)
      }
    }
    if let r = p.region {
      guard let rn = names["R" + r] else { return nil }
      parts.append(rn)
    }
    if let v = p.variant {
      guard let vn = names["V" + v] else { return nil }
      parts.append(vn)
    }
    let open = names["Popen"] ?? " (", sep = names["Psep"] ?? ", ", close = names["Pclose"] ?? ")"
    for (k, v) in l._keywordList {
      var segment: String
      if k == "currency" {
        guard let cn = names["$" + v.uppercased()], let prefix = names["Pcurrency"] else { return nil }
        segment = prefix + cn
      } else {
        guard let text = names["K\(k)=\(v.lowercased())"] else { return nil }
        segment = text
      }
      // the tables keep the separator before a keyword's text
      if segment.hasPrefix(sep) { segment.removeFirst(sep.count) }
      parts.append(segment)
    }
    if !parts.isEmpty {
      if merged && name.hasSuffix(close) {
        name = String(name.dropLast(close.count)) + sep + parts.joined(separator: sep) + close
      } else {
        name += open + parts.joined(separator: sep) + close
      }
    }
    return name
  }
}

private final class _DisplayNameCache: @unchecked Sendable {
  static let shared = _DisplayNameCache()
  private var tables: [String: [String: String]] = [:]
  private let lock = NSLock()
  func get(_ key: String) -> [String: String]? { lock.lock(); defer { lock.unlock() }; return tables[key] }
  func set(_ key: String, _ value: [String: String]) { lock.lock(); tables[key] = value; lock.unlock() }
}

/// For NSLocale: a name in a display locale's language, as a C string the
/// caller frees (kind: L language, R region, S script, V variant, $
/// currency, O collation, C calendar, I identifier), or NULL.
@_cdecl("_bn_locale_display_name")
public func _bnLocaleDisplayName(_ display: UnsafePointer<CChar>, _ kind: CChar,
                                 _ code: UnsafePointer<CChar>) -> UnsafeMutablePointer<CChar>? {
  let l = Locale(identifier: String(cString: display))
  let c = String(cString: code)
  let name: String?
  switch UInt8(bitPattern: kind) {
  case UInt8(ascii: "L"): name = l.localizedString(forLanguageCode: c)
  case UInt8(ascii: "R"): name = l.localizedString(forRegionCode: c)
  case UInt8(ascii: "S"): name = l.localizedString(forScriptCode: c)
  case UInt8(ascii: "V"): name = l.localizedString(forVariantCode: c)
  case UInt8(ascii: "$"): name = l.localizedString(forCurrencyCode: c)
  case UInt8(ascii: "O"): name = l.localizedString(forCollationIdentifier: c)
  case UInt8(ascii: "C"): name = Calendar._identifier(cldr: c).flatMap { l.localizedString(for: $0) }
  default: name = l.localizedString(forIdentifier: c)
  }
  return name.map { strdup($0) }
}

/// For NSLocale: what a locale's identifier says or implies, as a C string
/// the caller frees, or NULL.
@_cdecl("_bn_locale_value")
public func _bnLocaleValue(_ identifier: UnsafePointer<CChar>, _ kind: CChar) -> UnsafeMutablePointer<CChar>? {
  let l = Locale(identifier: String(cString: identifier))
  let tags = l._subtags
  let value: String?
  switch UInt8(bitPattern: kind) {
  case UInt8(ascii: "l"): value = l.languageCode
  case UInt8(ascii: "s"): value = tags.script
  case UInt8(ascii: "r"): value = tags.region
  case UInt8(ascii: "v"): value = tags.variant
  case UInt8(ascii: "g"): value = l.region?.identifier
  case UInt8(ascii: "k"): value = l._keywordList.map { $0.0 + "=" + $0.1 }.joined(separator: ";")
  case UInt8(ascii: "c"): value = l.calendar.identifier._cldrName
  case UInt8(ascii: "o"): value = l._keywords["collation"]
  case UInt8(ascii: "m"): value = l.measurementSystem == .us ? "U.S." : l.measurementSystem == .uk ? "U.K." : "Metric"
  case UInt8(ascii: "Q"): value = l.quotationBeginDelimiter
  case UInt8(ascii: "q"): value = l.quotationEndDelimiter
  case UInt8(ascii: "A"): value = l.alternateQuotationBeginDelimiter
  case UInt8(ascii: "a"): value = l.alternateQuotationEndDelimiter
  case UInt8(ascii: "x"): value = l._exemplarRanges?.ranges
  case UInt8(ascii: "n"): value = _englishLanguageCodes[String(cString: identifier).lowercased()]
  default: value = nil
  }
  return value.map { strdup($0) }
}
/// Languages by their English names, which old programs use as identifiers.
private let _englishLanguageCodes: [String: String] = {
  let english = Locale(identifier: "en")
  var codes: [String: String] = [:]
  for code in Locale.isoLanguageCodes {
    if let name = english.localizedString(forLanguageCode: code)?.lowercased(), codes[name] == nil { codes[name] = code }
  }
  codes["norwegian"] = "nb"
  codes["farsi"] = "fa"
  codes["flemish"] = "nl_BE"
  for name in ["simplified chinese", "chinese, simplified"] { codes[name] = "zh_Hans" }
  for name in ["traditional chinese", "chinese, traditional"] { codes[name] = "zh_Hant" }
  for name in ["brazilian portuguese", "portuguese, brazilian"] { codes[name] = "pt_BR" }
  return codes
}()

extension Locale {
  /// The characters the locale's language is written with (CLDR's standard
  /// exemplars and their case mappings; ExemplarSets.swift), nil for a
  /// language without data.
  public var exemplarCharacterSet: CharacterSet? {
    guard let (key, ranges) = _exemplarRanges else { return nil }
    if let cached = _ExemplarCache.shared.get(key) { return cached }
    var set = CharacterSet()
    for item in ranges.split(separator: " ") {
      let ends = item.split(separator: "-").compactMap { UInt32($0, radix: 16) }.compactMap(Unicode.Scalar.init)
      if ends.count == 2 { set.insert(charactersIn: ends[0]...ends[1]) } else if let s = ends.first { set.insert(s) }
    }
    _ExemplarCache.shared.set(key, set)
    return set
  }
  internal var _exemplarRanges: (key: String, ranges: String)? {
    let p = _subtags
    let full: String = [p.language, p.script, p.region].compactMap { $0 }.joined(separator: "_")
    let keys = [full,
                p.script.map { "\(p.language)_\($0)" }, p.region.map { "\(p.language)_\($0)" }, p.language].compactMap { $0 }
    guard let key = keys.first(where: { Locale._exemplarSets[$0] != nil }), let ranges = Locale._exemplarSets[key] else { return nil }
    return (key, ranges)
  }
}

private final class _ExemplarCache: @unchecked Sendable {
  static let shared = _ExemplarCache()
  private var sets: [String: CharacterSet] = [:]
  private let lock = NSLock()
  func get(_ key: String) -> CharacterSet? { lock.lock(); defer { lock.unlock() }; return sets[key] }
  func set(_ key: String, _ value: CharacterSet) { lock.lock(); sets[key] = value; lock.unlock() }
}
