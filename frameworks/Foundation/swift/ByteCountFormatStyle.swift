// Byte counts.

import Darwin

public struct ByteCountFormatStyle: FormatStyle, Sendable {
  public enum Style: Int, Codable, Hashable, Sendable { case file, memory, decimal, binary }
  /// The units a count may be shown in (the same bits as ByteCountFormatter's).
  /// (No units is all of them, as in Apple's: so is an array literal, which
  /// starts from the empty set: `[.kb, .mb]` allows every unit.)
  public struct Units: OptionSet, Codable, Hashable, Sendable {
    public var rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue == 0 ? 0x0FFFF : rawValue }
    public static var bytes: Units { return Units(rawValue: 1 << 0) }
    public static var kb: Units { return Units(rawValue: 1 << 1) }
    public static var mb: Units { return Units(rawValue: 1 << 2) }
    public static var gb: Units { return Units(rawValue: 1 << 3) }
    public static var tb: Units { return Units(rawValue: 1 << 4) }
    public static var pb: Units { return Units(rawValue: 1 << 5) }
    public static var eb: Units { return Units(rawValue: 1 << 6) }
    public static var zb: Units { return Units(rawValue: 1 << 7) }
    public static var ybOrHigher: Units { return Units(rawValue: 0x0FF << 8) }
    public static var all: Units { return Units(rawValue: 0x0FFFF) }
    public static var `default`: Units { return all }
  }
  public var style: Style
  public var allowedUnits: Units
  public var spellsOutZero: Bool
  public var includesActualByteCount: Bool
  public var locale: Locale

  public init(style: Style = .file, allowedUnits: Units = .all, spellsOutZero: Bool = true,
              includesActualByteCount: Bool = false, locale: Locale = .autoupdatingCurrent) {
    self.style = style
    self.allowedUnits = allowedUnits
    self.spellsOutZero = spellsOutZero
    self.includesActualByteCount = includesActualByteCount
    self.locale = locale
  }
  // The largest count each unit shows before the next one takes over,
  // allowing for the unit's rounding (999.95 MB would print as 1,000 MB).
  private static let maxDecimalSizes: [Double] = [999, 999499, 999949999, 999994999999, 999994999999999, 9.223372036854775807e18]
  private static let maxBinarySizes: [Double] = [1023, 1048063, 1073689395, 1099506259066, 1125894409284485, 9.223372036854775807e18]

  /// swift-foundation's algorithm: a zero spelled out (in the languages that
  /// spell it) with kB when kB is allowed, else bytes; otherwise the largest
  /// allowed unit the count reaches, with no, one or two fraction digits for
  /// kB, MB and larger, and the actual count in bytes after it when asked.
  public func format(_ value: Int64) -> String {
    let texts = _ByteCountLocale.for(locale)
    let lang = locale.languageCode ?? "en"
    if spellsOutZero && value == 0 { return allowedUnits.contains(.kb) ? texts.zeroKB : texts.zeroBytes }
    let decimal = style == .file || style == .decimal
    let maxSizes = decimal ? Self.maxDecimalSizes : Self.maxBinarySizes
    // the first allowed unit (counted as Apple's does: unit n's test is the
    // set holding bit n's value, so "all" alone starts at bytes)
    var best = 5
    for n in 0...5 where allowedUnits.contains(Units(rawValue: UInt(n))) { best = n; break }
    let magnitude = Swift.abs(Double(value))
    for (n, size) in maxSizes.enumerated() where allowedUnits.contains(Units(rawValue: 1 << UInt(n))) {
      best = n
      if magnitude < size { break }
    }
    var text: String
    if best == 0 {
      text = _byteText(value, texts, lang)
    } else {
      let unitValue = Double(value) / pow(decimal ? 1000 : 1024, Double(best))
      var settings = _NumberSettings()
      settings.precision = .fractionLength(0...(best == 1 ? 0 : best == 2 ? 1 : 2))
      let number = _formatNumber(unitValue, settings, locale: locale, defaultMaxFraction: 0)
      text = texts.units[best - 1].replacingOccurrences(of: "{0}", with: number)
    }
    if includesActualByteCount { text += texts.open + _byteText(value, texts, lang) + texts.close }
    return text
  }
  /// A count in bytes, its word in the count's plural category.
  private func _byteText(_ value: Int64, _ texts: _ByteCountLocale, _ lang: String) -> String {
    let n = _formatNumber(Double(value), _NumberSettings(), locale: locale, defaultMaxFraction: 0, exact: String(value))
    let sample = _pluralSample(value.magnitude, lang, region: locale.regionCode ?? "")
    let index = [0, 1, 2, 3, 5, 11, 100].firstIndex(of: sample) ?? 6
    return texts.bytes[index].replacingOccurrences(of: "{0}", with: n)
  }
  public func locale(_ locale: Locale) -> ByteCountFormatStyle { var s = self; s.locale = locale; return s }
  public func hash(into h: inout Hasher) { h.combine(style); h.combine(spellsOutZero); h.combine(includesActualByteCount) }
  public static func == (a: Self, b: Self) -> Bool {
    return a.style == b.style && a.spellsOutZero == b.spellsOutZero && a.includesActualByteCount == b.includesActualByteCount
      && a.allowedUnits.rawValue == b.allowedUnits.rawValue && a.locale == b.locale
  }
  enum CodingKeys: String, CodingKey { case style, spellsOutZero, includesActualByteCount }
  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    self.init(style: try c.decode(Style.self, forKey: .style), spellsOutZero: try c.decode(Bool.self, forKey: .spellsOutZero),
              includesActualByteCount: try c.decode(Bool.self, forKey: .includesActualByteCount))
  }
  public func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(style, forKey: .style)
    try c.encode(spellsOutZero, forKey: .spellsOutZero)
    try c.encode(includesActualByteCount, forKey: .includesActualByteCount)
  }
}
extension _ByteCountLocale {
  /// The locale's row: by identifier, then by language; en_US otherwise.
  static func `for`(_ locale: Locale) -> _ByteCountLocale {
    let id = locale.identifier.split(separator: "@").first.map(String.init)?.replacingOccurrences(of: "-", with: "_") ?? ""
    if let row = _byteCountLocales.first(where: { $0.id == id }) { return row }
    let lang = locale.languageCode ?? "en"
    return _byteCountLocales.first(where: { $0.id.hasPrefix(lang + "_") }) ?? _byteCountLocales[0]
  }
}

/// Which of the sample counts 0, 1, 2, 3, 5, 11 and 100 shares a whole
/// number's plural category in a language (CLDR's rules for integers).
internal func _pluralSample(_ n: UInt64, _ lang: String, region: String = "") -> Int {
  let m10 = n % 10, m100 = n % 100
  switch lang {
  case "ja", "zh", "ko", "th", "vi", "id", "ms", "my", "lo", "km": return 100
  case "fr", "hi", "bn", "fa", "gu", "kn", "zu", "am": return n <= 1 ? 1 : 100
  case "pt": return (region == "PT" ? n == 1 : n <= 1) ? 1 : 100
  case "ru", "uk", "be":
    if m10 == 1 && m100 != 11 { return 1 }
    if (2...4).contains(m10) && !(12...14).contains(m100) { return 2 }
    return 5
  case "pl":
    if n == 1 { return 1 }
    if (2...4).contains(m10) && !(12...14).contains(m100) { return 2 }
    return 5
  case "cs", "sk": return n == 1 ? 1 : (2...4).contains(n) ? 2 : 100
  case "he": return n == 1 ? 1 : n == 2 ? 2 : 100
  case "ar":
    if n <= 2 { return Int(n) }
    if (3...10).contains(m100) { return 3 }
    if (11...99).contains(m100) { return 11 }
    return 100
  case "ro": return n == 1 ? 1 : n == 0 || (2...19).contains(m100) ? 2 : 100
  default: return n == 1 ? 1 : 100
  }
}

extension FormatStyle where Self == ByteCountFormatStyle {
  public static func byteCount(style: ByteCountFormatStyle.Style, allowedUnits: ByteCountFormatStyle.Units = .all,
                               spellsOutZero: Bool = true, includesActualByteCount: Bool = false) -> ByteCountFormatStyle {
    return ByteCountFormatStyle(style: style, allowedUnits: allowedUnits, spellsOutZero: spellsOutZero,
                                includesActualByteCount: includesActualByteCount)
  }
}
