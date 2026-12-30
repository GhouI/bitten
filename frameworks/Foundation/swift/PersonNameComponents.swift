// PersonNameComponents, PersonNameComponentsFormatter and
// PersonNameComponents.FormatStyle. A name is written as Apple documents
// the styles: short is the nickname or given name; medium (and the
// default) the given and family names; long every part, prefix to suffix;
// abbreviated the initials. Names in Chinese, Japanese or Korean script go
// family name first, without spaces ("山田太郎").

public struct PersonNameComponents: Hashable, Equatable, Sendable, Codable {
  public var namePrefix: String?
  public var givenName: String?
  public var middleName: String?
  public var familyName: String?
  public var nameSuffix: String?
  public var nickname: String?
  /// The name as it is said (kana for a name in kanji); not encoded.
  public var phoneticRepresentation: PersonNameComponents? {
    get { return _phonetic?.value }
    set { _phonetic = newValue.map(_PhoneticBox.init) }
  }
  private var _phonetic: _PhoneticBox?

  public init() {}
  public init(namePrefix: String? = nil, givenName: String? = nil, middleName: String? = nil, familyName: String? = nil,
              nameSuffix: String? = nil, nickname: String? = nil, phoneticRepresentation: PersonNameComponents? = nil) {
    self.namePrefix = namePrefix
    self.givenName = givenName
    self.middleName = middleName
    self.familyName = familyName
    self.nameSuffix = nameSuffix
    self.nickname = nickname
    self.phoneticRepresentation = phoneticRepresentation
  }

  enum CodingKeys: String, CodingKey { case namePrefix, givenName, middleName, familyName, nameSuffix, nickname }
  public init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    namePrefix = try c.decodeIfPresent(String.self, forKey: .namePrefix)
    givenName = try c.decodeIfPresent(String.self, forKey: .givenName)
    middleName = try c.decodeIfPresent(String.self, forKey: .middleName)
    familyName = try c.decodeIfPresent(String.self, forKey: .familyName)
    nameSuffix = try c.decodeIfPresent(String.self, forKey: .nameSuffix)
    nickname = try c.decodeIfPresent(String.self, forKey: .nickname)
  }
  public func encode(to encoder: any Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encodeIfPresent(namePrefix, forKey: .namePrefix)
    try c.encodeIfPresent(givenName, forKey: .givenName)
    try c.encodeIfPresent(middleName, forKey: .middleName)
    try c.encodeIfPresent(familyName, forKey: .familyName)
    try c.encodeIfPresent(nameSuffix, forKey: .nameSuffix)
    try c.encodeIfPresent(nickname, forKey: .nickname)
  }
}

/// The phonetic name, boxed so the struct can hold one of its own kind.
private final class _PhoneticBox: Hashable, @unchecked Sendable {
  let value: PersonNameComponents
  init(_ value: PersonNameComponents) { self.value = value }
  static func == (a: _PhoneticBox, b: _PhoneticBox) -> Bool { return a.value == b.value }
  func hash(into h: inout Hasher) { h.combine(value) }
}

extension PersonNameComponents: CustomStringConvertible, CustomDebugStringConvertible {
  public var description: String { return formatted(.name(style: .long)) }
  public var debugDescription: String {
    let parts: [(String, String?)] = [("namePrefix", namePrefix), ("givenName", givenName), ("middleName", middleName),
                                      ("familyName", familyName), ("nameSuffix", nameSuffix), ("nickname", nickname)]
    return parts.compactMap { k, v in v.map { "\(k): \($0)" } }.joined(separator: " ")
  }
}

extension PersonNameComponents {
  /// Whether the name is written in Han, kana or Hangul.
  internal var _isEastAsian: Bool {
    let text = (familyName ?? "") + (givenName ?? "")
    guard !text.isEmpty else { return false }
    return text.unicodeScalars.contains { s in
      switch s.value {
      case 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xAC00...0xD7AF, 0x1100...0x11FF, 0xF900...0xFAFF,
           0x20000...0x2FA1F: return true
      default: return false
      }
    }
  }

  /// The name in a style (0 default, 1 short, 2 medium, 3 long, 4
  /// abbreviated), each part with what NSPersonNameComponentKey calls it.
  internal func _parts(style: Int) -> [(name: String, text: String)] {
    func part(_ name: String, _ s: String?) -> (name: String, text: String)? { return s.flatMap { $0.isEmpty ? nil : (name, $0) } }
    let given = part("givenName", givenName), family = part("familyName", familyName), middle = part("middleName", middleName)
    let prefix = part("namePrefix", namePrefix), suffix = part("nameSuffix", nameSuffix), nick = part("nickname", nickname)
    let east = _isEastAsian
    func join(_ parts: [(name: String, text: String)?]) -> [(name: String, text: String)] {
      var out: [(name: String, text: String)] = []
      for p in parts.compactMap({ $0 }) {
        if !out.isEmpty && !east { out.append(("delimiter", " ")) }
        out.append(p)
      }
      return out
    }
    switch style {
    case 1: return [east ? family ?? given ?? nick : nick ?? given ?? family].compactMap { $0 }
    case 3: return join(east ? [prefix, family, middle, given, suffix] : [prefix, given, middle, family, suffix])
    case 4:
      func initial(_ p: (name: String, text: String)?) -> (name: String, text: String)? {
        return p.map { ($0.name, String($0.text.prefix(1)).uppercased()) }
      }
      return (east ? [initial(family ?? given)] : [initial(given), initial(family)]).compactMap { $0 }
    default: return join(east ? [family, given] : [given, family])
    }
  }
  internal func _formatted(style: Int) -> String { return _parts(style: style).map { $0.text }.joined() }

  public func formatted() -> String { return _formatted(style: 0) }
  public func formatted<S: Foundation.FormatStyle>(_ style: S) -> S.FormatOutput where S.FormatInput == PersonNameComponents {
    return style.format(self)
  }

  public struct FormatStyle: Foundation.FormatStyle, Codable, Hashable, Sendable {
    public enum Style: Int, Codable, Hashable, Sendable { case short, medium, long, abbreviated }
    public var style: Style
    public var locale: Locale
    public init(style: Style = .medium, locale: Locale = .autoupdatingCurrent) {
      self.style = style
      self.locale = locale
    }
    public func format(_ value: PersonNameComponents) -> String {
      switch style {
      case .short: return value._formatted(style: 1)
      case .medium: return value._formatted(style: 2)
      case .long: return value._formatted(style: 3)
      case .abbreviated: return value._formatted(style: 4)
      }
    }
    public func locale(_ locale: Locale) -> Self { var s = self; s.locale = locale; return s }
  }
}

extension Foundation.FormatStyle where Self == PersonNameComponents.FormatStyle {
  public static func name(style: PersonNameComponents.FormatStyle.Style) -> Self { return Self(style: style) }
}

@objc(NSPersonNameComponentsFormatter)
open class PersonNameComponentsFormatter: Formatter {
  @objc(NSPersonNameComponentsFormatterStyle) public enum Style: Int, @unchecked Sendable { case `default` = 0, short, medium, long, abbreviated }
  @objc open var style: Style = .default
  /// Writes the phonetic name instead (when there is one).
  @objc(phonetic) open var isPhonetic: Bool {
    @objc(isPhonetic) get { return _isPhonetic }
    set { _isPhonetic = newValue }
  }
  private var _isPhonetic = false
  @objc open var locale: Locale! = Locale.current

  public override init() { super.init() }
  public required init?(coder: NSCoder) { super.init() }

  open class func localizedString(from components: PersonNameComponents, style nameFormatStyle: Style,
                                  options nameOptions: Options = []) -> String {
    let f = PersonNameComponentsFormatter()
    f.style = nameFormatStyle
    f.isPhonetic = nameOptions.contains(.phonetic)
    return f.string(from: components)
  }
  @objc(localizedStringFromPersonNameComponents:style:options:)
  open class func _localizedString(_ components: PersonNameComponents, _ style: Style, _ options: UInt) -> String {
    return localizedString(from: components, style: style, options: Options(rawValue: options))
  }
  public struct Options: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let phonetic = Options(rawValue: 1 << 1)
  }

  @objc(stringFromPersonNameComponents:) open func string(from components: PersonNameComponents) -> String {
    let name = isPhonetic ? (components.phoneticRepresentation ?? components) : components
    return name._formatted(style: style.rawValue)
  }
  open override func string(for obj: Any?) -> String? {
    guard let c = obj as? PersonNameComponents else { return nil }
    return string(from: c)
  }
  /// The parts of a written name: "Given Family", "Given Middle Family",
  /// a prefix or suffix where it is one of the usual ones; a name in Han,
  /// kana or Hangul is read family name first.
  @objc(personNameComponentsFromString:) open func personNameComponents(from string: String) -> PersonNameComponents? {
    let text = string.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return nil }
    var result = PersonNameComponents()
    var words = text.split(separator: " ").map(String.init)
    let prefixes: Set<String> = ["Mr.", "Mrs.", "Ms.", "Miss", "Dr.", "Prof.", "Mr", "Mrs", "Ms", "Dr", "Prof", "Sir", "Dame"]
    let suffixes: Set<String> = ["Jr.", "Sr.", "Jr", "Sr", "II", "III", "IV", "PhD", "Ph.D.", "MD", "M.D.", "Esq."]
    if words.count > 1, prefixes.contains(words[0]) { result.namePrefix = words.removeFirst() }
    if words.count > 1, let last = words.last.map({ $0.trimmingCharacters(in: CharacterSet(charactersIn: ",")) }),
       suffixes.contains(last) {
      result.nameSuffix = last
      words.removeLast()
      if let l = words.last, l.hasSuffix(",") { words[words.count - 1] = String(l.dropLast()) }
    }
    var probe = PersonNameComponents()
    probe.familyName = text
    if words.count == 1 && probe._isEastAsian {
      // family name first: one or two characters, the rest given
      let chars = Array(text)
      let familyLength = chars.count >= 4 ? 2 : 1
      result.familyName = String(chars.prefix(familyLength))
      if chars.count > familyLength { result.givenName = String(chars.dropFirst(familyLength)) }
      return result
    }
    switch words.count {
    case 0: return nil
    case 1: result.givenName = words[0]
    default:
      result.givenName = words.first
      result.familyName = words.last
      if words.count > 2 { result.middleName = words[1..<(words.count - 1)].joined(separator: " ") }
    }
    return result
  }
  @objc(annotatedStringFromPersonNameComponents:)
  open func annotatedString(from components: PersonNameComponents) -> NSAttributedString {
    let name = isPhonetic ? (components.phoneticRepresentation ?? components) : components
    let out = NSMutableAttributedString()
    for part in name._parts(style: style.rawValue) {
      let key = NSAttributedString.Key(rawValue: "NSPersonNameComponentKey")
      out.append(NSAttributedString(string: part.text, attributes: [key: part.name]))
    }
    return out
  }
}

extension PersonNameComponents: _ObjectiveCBridgeable {
  public func _bridgeToObjectiveC() -> NSPersonNameComponents {
    let n = NSPersonNameComponents()
    n.namePrefix = namePrefix
    n.givenName = givenName
    n.middleName = middleName
    n.familyName = familyName
    n.nameSuffix = nameSuffix
    n.nickname = nickname
    n.phoneticRepresentation = phoneticRepresentation?._bridgeToObjectiveC()
    return n
  }
  public static func _forceBridgeFromObjectiveC(_ source: NSPersonNameComponents, result: inout PersonNameComponents?) {
    var phonetic: PersonNameComponents? = nil
    if let p = source.phoneticRepresentation { _forceBridgeFromObjectiveC(p, result: &phonetic) }
    result = PersonNameComponents(namePrefix: source.namePrefix, givenName: source.givenName, middleName: source.middleName,
                                  familyName: source.familyName, nameSuffix: source.nameSuffix, nickname: source.nickname,
                                  phoneticRepresentation: phonetic)
  }
  @discardableResult
  public static func _conditionallyBridgeFromObjectiveC(_ source: NSPersonNameComponents,
                                                        result: inout PersonNameComponents?) -> Bool {
    _forceBridgeFromObjectiveC(source, result: &result)
    return true
  }
  public static func _unconditionallyBridgeFromObjectiveC(_ source: NSPersonNameComponents?) -> PersonNameComponents {
    var r: PersonNameComponents? = nil
    if let s = source { _forceBridgeFromObjectiveC(s, result: &r) }
    return r ?? PersonNameComponents()
  }
}
