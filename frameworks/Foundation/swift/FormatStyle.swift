// FormatStyle and what its styles share (NumberFormatStyle, DateFormatStyle and
// the other files of that name). Formatting follows ICU's output for the common
// locales closely enough for display; locales outside the separator table use
// the en_US separators.

public protocol FormatStyle: Decodable, Encodable, Hashable {
  associatedtype FormatInput
  associatedtype FormatOutput
  func format(_ value: FormatInput) -> FormatOutput
  func locale(_ locale: Locale) -> Self
}
extension FormatStyle {
  public func locale(_ locale: Locale) -> Self { return self }
}

public protocol ParseStrategy: Decodable, Encodable, Hashable {
  associatedtype ParseInput
  associatedtype ParseOutput
  func parse(_ value: ParseInput) throws -> ParseOutput
}
public protocol ParseableFormatStyle: FormatStyle {
  associatedtype Strategy: ParseStrategy where Strategy.ParseInput == FormatOutput, Strategy.ParseOutput == FormatInput
  var parseStrategy: Strategy { get }
}

internal struct _FormatError: Error, CustomStringConvertible {
  let description: String
}

// ---- the locale's separators ----

extension Locale {
  internal var _language: String { return languageCode ?? "en" }
  /// The locale's number symbols (generated from CLDR): by identifier,
  /// then language, then en_US.
  internal var _numberSymbols: _NumberLocale {
    let lang = _language, id = lang + "_" + (regionCode ?? "")
    if let row = _numberLocales.first(where: { $0.id == id }) { return row }
    return _numberLocales.first(where: { $0.id.hasPrefix(lang + "_") }) ?? _numberLocales[0]
  }
  /// (Arabic, written with its own digits, is not in the table: its
  /// separators are the Arabic ones outside the Maghreb.)
  private var _arabicSeparators: Bool { return _language == "ar" && !["MA", "DZ", "TN", "LY"].contains(regionCode ?? "") }
  public var decimalSeparator: String? { return _arabicSeparators ? "\u{066B}" : _numberSymbols.decimal }
  public var groupingSeparator: String? { return _arabicSeparators ? "\u{066C}" : _numberSymbols.group }
  /// The text before and after a percentage's digits ("", "\u{A0}%"; "%", "").
  internal var _percentAffixes: (String, String) {
    let parts = _numberSymbols.percent.split(separator: "#", omittingEmptySubsequences: false).map(String.init)
    return (parts[0], parts.count > 1 ? parts[1] : "")
  }
}
