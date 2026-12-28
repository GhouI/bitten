// Lists: "a, b, and c".

/// A list item, isolated (U+2068 ... U+2069) when it holds a letter written
/// the other way from the locale's language (ICU's rule: Latin in Hebrew,
/// Hebrew in English).
internal func _listItem(_ item: String, _ lang: String) -> String {
  let rtlLocale = ["he", "iw", "ar", "fa", "ur", "yi", "ps", "sd", "ug", "dv", "ckb"].contains(lang)
  func rtl(_ v: UInt32) -> Bool {
    return (0x0590...0x08FF).contains(v) || (0xFB1D...0xFDFF).contains(v) || (0xFE70...0xFEFF).contains(v)
  }
  for u in item.unicodeScalars {
    let strongRTL = rtl(u.value)
    let strongLTR = !strongRTL && (u.properties.isAlphabetic || (0xE000...0xF8FF).contains(u.value))
    if rtlLocale ? strongLTR : strongRTL { return "\u{2068}" + item + "\u{2069}" }
  }
  return item
}

/// The join before a list's last item, changed by that item as ICU does:
/// Spanish "y" is "e" before an i sound ("e iglesia", "e hijo", but "y
/// hielo"), "o" is "u" before an o sound or 8 or 11 ("u ola", "u 8");
/// Hebrew "ו-" loses its hyphen before a Hebrew word.
internal func _listJoin(_ join: String, before item: String, _ lang: String) -> String {
  let low = item.lowercased()
  switch (lang, join) {
  case ("es", " y "):
    let s = Array(low)
    let e = s.first == "i" || (s.count >= 2 && s[0] == "h" && s[1] == "i" && (s.count == 2 || (s[2] != "a" && s[2] != "e")))
    return e ? " e " : join
  case ("es", " o "):
    return low.hasPrefix("o") || low.hasPrefix("ho") || low.hasPrefix("8") || low == "11" ? " u " : join
  case ("he", _) where join.hasSuffix("\u{5D5}-"):
    if let first = item.unicodeScalars.first, (0x05D0...0x05EA).contains(first.value) { return String(join.dropLast()) }
    return join
  default: return join
  }
}

extension _ListCompactLocale {
  /// The locale's row: by identifier, then by language; en_US otherwise.
  static func `for`(_ locale: Locale) -> _ListCompactLocale {
    let lang = locale.languageCode ?? "en", id = lang + "_" + (locale.regionCode ?? "")
    if let row = _listCompactLocales.first(where: { $0.id == id }) { return row }
    return _listCompactLocales.first(where: { $0.id.hasPrefix(lang + "_") }) ?? _listCompactLocales[0]
  }
}

// ---- lists ----

public struct StringStyle: FormatStyle, Sendable {
  public init() {}
  public func format(_ value: String) -> String { return value }
}

public struct ListFormatStyle<Style: FormatStyle, Base: Sequence>: FormatStyle
  where Style.FormatInput == Base.Element, Style.FormatOutput == String
{
  public enum Width: Int, Codable, Hashable, Sendable { case standard, short, narrow }
  public enum ListType: Int, Codable, Hashable, Sendable { case and, or }

  public var width: Width
  public var listType: ListType
  public var locale: Locale
  internal let memberStyle: Style

  public init(memberStyle: Style) {
    self.memberStyle = memberStyle
    width = .standard
    listType = .and
    locale = .autoupdatingCurrent
  }

  public func format(_ value: Base) -> String {
    // the locale's joins (CLDR): between two items, and between the first
    // two, middle and last two of a longer list
    let row = _ListCompactLocale.for(locale)
    let lang = locale.languageCode ?? "en"
    let raw = value.map { memberStyle.format($0) }
    let items = raw.map { _listItem($0, lang) }
    let at = (listType.rawValue * 3 + width.rawValue) * 4
    switch items.count {
    case 0: return ""
    case 1: return items[0]
    case 2: return items[0] + _listJoin(row.lists[at], before: raw[1], lang) + items[1]
    default:
      var out = items[0] + row.lists[at + 1] + items[1]
      for i in 2..<items.count {
        out += (i == items.count - 1 ? _listJoin(row.lists[at + 3], before: raw[i], lang) : row.lists[at + 2]) + items[i]
      }
      return out
    }
  }
  public func locale(_ locale: Locale) -> ListFormatStyle {
    var s = self
    s.locale = locale
    return s
  }

  // FormatStyle is Codable and Hashable: lists compare and code by their settings.
  public static func == (a: ListFormatStyle, b: ListFormatStyle) -> Bool {
    return a.width == b.width && a.listType == b.listType && a.locale == b.locale
  }
  public func hash(into h: inout Hasher) {
    h.combine(width)
    h.combine(listType)
  }
  enum CodingKeys: String, CodingKey { case width, listType }
  public init(from decoder: Decoder) throws {
    throw _FormatError(description: "ListFormatStyle cannot be decoded here")
  }
  public func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(width, forKey: .width)
    try c.encode(listType, forKey: .listType)
  }
}

extension FormatStyle {
  public static func list<Base: Sequence>(type: ListFormatStyle<StringStyle, Base>.ListType,
                                          width: ListFormatStyle<StringStyle, Base>.Width = .standard)
    -> ListFormatStyle<StringStyle, Base> where Self == ListFormatStyle<StringStyle, Base>, Base.Element == String
  {
    var s = ListFormatStyle<StringStyle, Base>(memberStyle: StringStyle())
    s.listType = type
    s.width = width
    return s
  }
  public static func list<MemberStyle: FormatStyle, Base: Sequence>(memberStyle: MemberStyle,
                                                                   type: ListFormatStyle<MemberStyle, Base>.ListType,
                                                                   width: ListFormatStyle<MemberStyle, Base>.Width = .standard)
    -> ListFormatStyle<MemberStyle, Base> where Self == ListFormatStyle<MemberStyle, Base>
  {
    var s = ListFormatStyle<MemberStyle, Base>(memberStyle: memberStyle)
    s.listType = type
    s.width = width
    return s
  }
}

extension Sequence {
  public func formatted<S: FormatStyle>(_ style: S) -> S.FormatOutput where S.FormatInput == Self {
    return style.format(self)
  }
}
extension Sequence where Element == String {
  public func formatted() -> String {
    return ListFormatStyle<StringStyle, Self>(memberStyle: StringStyle()).format(self)
  }
}
