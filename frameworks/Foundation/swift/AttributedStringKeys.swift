// Foundation's attributes, how attributes are written down, and the scopes
// that say which attributes that covers.
//
// An encoded attributed string is what swift-foundation (Apache License 2.0
// with Runtime Library Exception) writes: the text alone when it has no
// attributes; else text and attributes by turns, one pair a run, with the
// attributes in a table of their own past ten runs.

extension AttributeScopes.FoundationAttributes {
  @frozen public enum LinkAttribute: CodableAttributedStringKey {
    public typealias Value = URL
    public static var name: String { return "NSLink" }
  }
  @frozen public enum LanguageIdentifierAttribute: CodableAttributedStringKey, MarkdownDecodableAttributedStringKey {
    public typealias Value = String
    public static var name: String { return "NSLanguage" }
    public static var markdownName: String { return "languageIdentifier" }
  }
  @frozen public enum PersonNameComponentAttribute: CodableAttributedStringKey {
    public typealias Value = Component
    public static var name: String { return "NSPersonNameComponentKey" }
    public enum Component: String, Codable, Sendable {
      case givenName, familyName, middleName, namePrefix, nameSuffix, nickname, delimiter
    }
  }
  public struct NumberFormatAttributes: AttributeScope {
    public let numberSymbol: SymbolAttribute
    public let numberPart: NumberPartAttribute
    @frozen public enum NumberPartAttribute: CodableAttributedStringKey {
      public enum NumberPart: Int, Codable, Sendable { case integer, fraction }
      public typealias Value = NumberPart
      public static var name: String { return "Foundation.NumberFormatPart" }
    }
    @frozen public enum SymbolAttribute: CodableAttributedStringKey {
      public enum Symbol: Int, Codable, Sendable { case groupingSeparator, sign, decimalSeparator, currency, percent }
      public typealias Value = Symbol
      public static var name: String { return "Foundation.NumberFormatSymbol" }
    }
  }
  @frozen public enum DateFieldAttribute: CodableAttributedStringKey {
    public typealias Value = Field
    public static var name: String { return "Foundation.DateFormatField" }
    /// A field is written down as its letter in a date pattern.
    public enum Field: Hashable, Codable, Sendable {
      case era, year, relatedGregorianYear, quarter, month, weekOfYear, weekOfMonth, weekday, weekdayOrdinal, day, dayOfYear, amPM,
        hour, minute, second, secondFraction, timeZone
      private static let letters: [(Field, Character, String)] = [
        (.era, "G", ""), (.year, "y", "YuU"), (.relatedGregorianYear, "r", ""), (.quarter, "Q", "q"), (.month, "M", "L"),
        (.weekOfYear, "w", ""), (.weekOfMonth, "W", ""), (.weekday, "E", "ec"), (.weekdayOrdinal, "F", ""), (.day, "d", "g"),
        (.dayOfYear, "D", ""), (.amPM, "a", "bB"), (.hour, "h", "HkK"), (.minute, "m", ""), (.second, "s", "A"),
        (.secondFraction, "S", ""), (.timeZone, "z", "vZOVXx"),
      ]
      public init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard text.count == 1, let c = text.first, let found = Field.letters.first(where: { $0.1 == c || $0.2.contains(c) }) else {
          throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Invalid Field pattern <\(text)>."))
        }
        self = found.0
      }
      public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(String(Field.letters.first { $0.0 == self }!.1))
      }
    }
  }
  @frozen public enum InlinePresentationIntentAttribute: CodableAttributedStringKey {
    public typealias Value = InlinePresentationIntent
    public static var name: String { return "NSInlinePresentationIntent" }
  }
  @frozen public enum PresentationIntentAttribute: CodableAttributedStringKey {
    public typealias Value = PresentationIntent
    public static var name: String { return "NSPresentationIntent" }
  }
  @frozen public enum ImageURLAttribute: CodableAttributedStringKey {
    public typealias Value = URL
    public static var name: String { return "NSImageURL" }
  }
  @frozen public enum MarkdownSourcePositionAttribute: CodableAttributedStringKey {
    public typealias Value = AttributedString.MarkdownSourcePosition
    public static var name: String { return "NSMarkdownSourcePosition" }
  }
  @frozen public enum AlternateDescriptionAttribute: CodableAttributedStringKey {
    public typealias Value = String
    public static var name: String { return "NSAlternateDescription" }
  }
  @frozen public enum ReplacementIndexAttribute: CodableAttributedStringKey {
    public typealias Value = Int
    public static var name: String { return "NSReplacementIndex" }
  }
  public struct MeasurementAttribute: CodableAttributedStringKey {
    public typealias Value = Component
    public static var name: String { return "Foundation.MeasurementAttribute" }
    public enum Component: Int, Codable, Sendable { case value, unit }
  }
  @frozen public enum ByteCountAttribute: CodableAttributedStringKey {
    public typealias Value = Component
    public static var name: String { return "Foundation.ByteCountAttribute" }
    public enum Component: Codable, Hashable, Sendable { case value, spelledOutValue, unit(Unit), actualByteCount }
    public enum Unit: Codable, Sendable { case byte, kb, mb, gb, tb, pb, eb, zb, yb }
  }
  @frozen public enum DurationFieldAttribute: CodableAttributedStringKey {
    public typealias Value = Field
    public static var name: String { return "Foundation.DurationFieldAttribute" }
    public enum Field: Int, Codable, Sendable {
      case weeks, days, hours, minutes, seconds, microseconds, milliseconds, nanoseconds
    }
  }
}
extension InlinePresentationIntent: Codable {}

// ---- coding -------------------------------------------------------------------

public protocol EncodableAttributedStringKey: AttributedStringKey {
  static func encode(_ value: Value, to encoder: Encoder) throws
}
public protocol DecodableAttributedStringKey: AttributedStringKey {
  static func decode(from decoder: Decoder) throws -> Value
}
public typealias CodableAttributedStringKey = EncodableAttributedStringKey & DecodableAttributedStringKey
extension EncodableAttributedStringKey where Value: Encodable {
  public static func encode(_ value: Value, to encoder: Encoder) throws { try value.encode(to: encoder) }
}
extension DecodableAttributedStringKey where Value: Decodable {
  public static func decode(from decoder: Decoder) throws -> Value { return try Value(from: decoder) }
}
extension EncodableAttributedStringKey where Value: NSSecureCoding & NSObject {
  public static func encode(_ value: Value, to encoder: Encoder) throws {
    var c = encoder.singleValueContainer()
    try c.encode(try NSKeyedArchiver.archivedData(withRootObject: value, requiringSecureCoding: true))
  }
}
extension DecodableAttributedStringKey where Value: NSSecureCoding & NSObject {
  public static func decode(from decoder: Decoder) throws -> Value {
    let data = try decoder.singleValueContainer().decode(Data.self)
    guard let value = try NSKeyedUnarchiver.unarchivedObject(ofClass: Value.self, from: data) else {
      throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Unable to unarchive object, result was nil"))
    }
    return value
  }
}

/// An attribute Markdown can name: `^[text](name: value)`.
public protocol MarkdownDecodableAttributedStringKey: AttributedStringKey {
  static func decodeMarkdown(from decoder: Decoder) throws -> Value
  static var markdownName: String { get }
}
extension MarkdownDecodableAttributedStringKey {
  public static var markdownName: String { return name }
}
extension MarkdownDecodableAttributedStringKey where Self: DecodableAttributedStringKey {
  public static func decodeMarkdown(from decoder: Decoder) throws -> Value { return try decode(from: decoder) }
}

/// An attribute whose value is another kind of object in an
/// NSAttributedString.
public protocol ObjectiveCConvertibleAttributedStringKey: AttributedStringKey {
  associatedtype ObjectiveCValue: NSObject
  static func objectiveCValue(for value: Value) throws -> ObjectiveCValue
  static func value(for object: ObjectiveCValue) throws -> Value
}
extension ObjectiveCConvertibleAttributedStringKey where Value: RawRepresentable, Value.RawValue == Int, ObjectiveCValue == NSNumber {
  public static func objectiveCValue(for value: Value) throws -> ObjectiveCValue { return NSNumber(value: value.rawValue) }
  public static func value(for object: ObjectiveCValue) throws -> Value {
    guard let v = Value(rawValue: object.intValue) else { throw CocoaError(.coderInvalidValue) }
    return v
  }
}
extension ObjectiveCConvertibleAttributedStringKey where Value: RawRepresentable, Value.RawValue == String, ObjectiveCValue == NSString {
  public static func objectiveCValue(for value: Value) throws -> ObjectiveCValue { return value.rawValue as NSString }
  public static func value(for object: ObjectiveCValue) throws -> Value {
    guard let v = Value(rawValue: object as String) else { throw CocoaError(.coderInvalidValue) }
    return v
  }
}

/// The attributes that are written and read: a scope's.
public struct AttributeScopeCodableConfiguration: @unchecked Sendable {
  internal let _keys: [String: any AttributedStringKey.Type]
  internal init(_ keys: [String: any AttributedStringKey.Type]) { _keys = keys }
}
extension AttributeScope {
  public static var encodingConfiguration: AttributeScopeCodableConfiguration { return .init(_scopeKeys(Self.self)) }
  public static var decodingConfiguration: AttributeScopeCodableConfiguration { return .init(_scopeKeys(Self.self)) }
}

private let _scopeLock = NSLock()
nonisolated(unsafe) private var _scopeCache: [ObjectIdentifier: [String: any AttributedStringKey.Type]] = [:]

/// The keys a scope has, those of the scopes in it included. A scope is a
/// struct with a field for each; only the fields' types say anything, so a
/// value of zeros is as good as any.
internal func _scopeKeys(_ scope: any AttributeScope.Type) -> [String: any AttributedStringKey.Type] {
  _scopeLock.lock()
  let known = _scopeCache[ObjectIdentifier(scope)]
  _scopeLock.unlock()
  if let known { return known }
  func fields<S: AttributeScope>(_: S.Type) -> [Any.Type] {
    let size = Swift.max(MemoryLayout<S>.size, 1)
    let zeros = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16)
    defer { zeros.deallocate() }
    memset(zeros, 0, size)
    return Mirror(reflecting: zeros.assumingMemoryBound(to: S.self).pointee).children.map { type(of: $0.value) }
  }
  var keys: [String: any AttributedStringKey.Type] = [:]
  for field in fields(scope) {
    if let key = field as? any AttributedStringKey.Type { keys[key.name] = key }
    if let inner = field as? any AttributeScope.Type { keys.merge(_scopeKeys(inner)) { _, new in new } }
  }
  _scopeLock.lock()
  _scopeCache[ObjectIdentifier(scope)] = keys
  _scopeLock.unlock()
  return keys
}

/// Foundation's keys and those of the interface frameworks the program has.
internal func _defaultKeys() -> [String: any AttributedStringKey.Type] {
  var keys = _scopeKeys(AttributeScopes.FoundationAttributes.self)
  for name in ["$s10Foundation15AttributeScopesO6AppKitE0dE10AttributesVN", "$s10Foundation15AttributeScopesO7SwiftUIE0D12UIAttributesVN",
               "$s10Foundation15AttributeScopesO13AccessibilityE0D10AttributesVN"] {
    guard let found = dlsym(UnsafeMutableRawPointer(bitPattern: -2), name),
          let scope = unsafeBitCast(found, to: Any.Type.self) as? any AttributeScope.Type else { continue }
    keys.merge(_scopeKeys(scope)) { _, new in new }
  }
  return keys
}

private struct _AttributeName: CodingKey {
  var stringValue: String
  var intValue: Int? { return nil }
  init(stringValue: String) { self.stringValue = stringValue }
  init?(intValue: Int) { return nil }
}
private func _encode(_ attributes: _Attributes, to encoder: Encoder, _ configuration: AttributeScopeCodableConfiguration) throws {
  var c = encoder.container(keyedBy: _AttributeName.self)
  for (name, value) in attributes.sorted(by: { $0.key < $1.key }) {
    guard let key = configuration._keys[name] as? any EncodableAttributedStringKey.Type else { continue }
    func write<K: EncodableAttributedStringKey>(_: K.Type) throws {
      guard let v = value.base as? K.Value else { return }
      try K.encode(v, to: c.superEncoder(forKey: _AttributeName(stringValue: name)))
    }
    try write(key)
  }
}
private func _decode(from decoder: Decoder, _ configuration: AttributeScopeCodableConfiguration) throws -> _Attributes {
  let c = try decoder.container(keyedBy: _AttributeName.self)
  var out: _Attributes = [:]
  for name in c.allKeys {
    guard let key = configuration._keys[name.stringValue] as? any DecodableAttributedStringKey.Type else { continue }
    func read<K: DecodableAttributedStringKey>(_: K.Type) throws -> AnyHashable {
      return AnyHashable(try K.decode(from: try c.superDecoder(forKey: name)))
    }
    out[name.stringValue] = try read(key)
  }
  return out
}

extension AttributedString: Codable {
  public func encode(to encoder: Encoder) throws { try encode(to: encoder, configuration: .init(_defaultKeys())) }
  public init(from decoder: Decoder) throws { try self.init(from: decoder, configuration: .init(_defaultKeys())) }
}
extension AttributedString: CodableWithConfiguration {
  private enum CodingKeys: String, CodingKey { case runs, attributeTable }

  public func encode(to encoder: Encoder, configuration: AttributeScopeCodableConfiguration) throws {
    if _runs.allSatisfy({ $0.attributes.isEmpty }) {
      var c = encoder.singleValueContainer()
      try c.encode(_string)
      return
    }
    var runs: UnkeyedEncodingContainer
    var table: UnkeyedEncodingContainer?
    if _runs.count <= 10 {
      runs = encoder.unkeyedContainer()
    } else {
      var top = encoder.container(keyedBy: CodingKeys.self)
      runs = top.nestedUnkeyedContainer(forKey: .runs)
      table = top.nestedUnkeyedContainer(forKey: .attributeTable)
    }
    var places: [_Attributes: Int] = [:]
    var at = _string.startIndex
    for run in _runs {
      let end = _string.index(at, offsetBy: run.count)
      try runs.encode(String(_string[at..<end]))
      if table != nil, !run.attributes.isEmpty {
        if places[run.attributes] == nil {
          places[run.attributes] = places.count
          try _encode(run.attributes, to: table!.superEncoder(), configuration)
        }
        try runs.encode(places[run.attributes]!)
      } else {
        try _encode(run.attributes, to: runs.superEncoder(), configuration)
      }
      at = end
    }
  }

  public init(from decoder: Decoder, configuration: AttributeScopeCodableConfiguration) throws {
    if let c = try? decoder.singleValueContainer(), let text = try? c.decode(String.self) {
      self.init(text)
      return
    }
    func bad(_ message: String) -> DecodingError {
      return .dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: message))
    }
    var runs: UnkeyedDecodingContainer
    var table: [_Attributes]?
    if let c = try? decoder.unkeyedContainer() {
      runs = c
    } else {
      let top = try decoder.container(keyedBy: CodingKeys.self)
      runs = try top.nestedUnkeyedContainer(forKey: .runs)
      var rows = try top.nestedUnkeyedContainer(forKey: .attributeTable)
      var read: [_Attributes] = []
      while !rows.isAtEnd { read.append(try _decode(from: try rows.superDecoder(), configuration)) }
      table = read
    }
    self.init()
    var any = false
    while !runs.isAtEnd {
      let text = try runs.decode(String.self)
      let attributes: _Attributes
      if let place = try? runs.decode(Int.self) {
        guard let table else { throw bad("Attribute table index present with no reference attribute table") }
        guard table.indices.contains(place) else {
          throw bad("Attribute table index \(place) is not within the bounds of the attribute table [0...\(table.count - 1)]")
        }
        attributes = table[place]
      } else {
        attributes = try _decode(from: try runs.superDecoder(), configuration)
      }
      if text.isEmpty && (any || !runs.isAtEnd) {
        throw bad("When multiple runs are present, runs with empty substrings are not allowed")
      }
      if text.isEmpty && !attributes.isEmpty { throw bad("Runs of empty substrings cannot contain attributes") }
      any = true
      var container = AttributeContainer()
      container._storage = attributes
      self += AttributedString(text, attributes: container)
    }
    if !any { throw bad("Runs container must not be empty") }
  }
}
extension AttributeContainer: CodableWithConfiguration {
  public func encode(to encoder: Encoder, configuration: AttributeScopeCodableConfiguration) throws {
    try _encode(_storage, to: encoder, configuration)
  }
  public init(from decoder: Decoder, configuration: AttributeScopeCodableConfiguration) throws {
    self.init()
    _storage = try _decode(from: decoder, configuration)
  }
}
extension CodableConfiguration where ConfigurationProvider: AttributeScope {
  public init(wrappedValue: T, from keyPath: KeyPath<AttributeScopes, ConfigurationProvider.Type>) { self.init(wrappedValue: wrappedValue) }
}

// ---- dictionaries and NSAttributedString, one scope's attributes only -----------

/// The values `keys` has, as they are in Swift. A value of the wrong kind is
/// an error, or left out when `lenient`.
private func _values(_ dictionary: [NSAttributedString.Key: Any], _ keys: [String: any AttributedStringKey.Type],
                     lenient: Bool) throws -> _Attributes {
  var out: _Attributes = [:]
  for (name, object) in dictionary {
    guard let key = keys[name.rawValue] else { continue }
    func convert<K: AttributedStringKey>(_: K.Type) throws -> AnyHashable {
      if let special = K.self as? any ObjectiveCConvertibleAttributedStringKey.Type {
        func through<C: ObjectiveCConvertibleAttributedStringKey>(_: C.Type) throws -> AnyHashable {
          guard let o = object as? C.ObjectiveCValue else { throw CocoaError(.coderInvalidValue) }
          return AnyHashable(try C.value(for: o))
        }
        return try through(special)
      }
      if let known = _attributeValue(K.name, object) { return known }
      guard let v = object as? K.Value else { throw CocoaError(.coderInvalidValue) }
      return AnyHashable(v)
    }
    do { out[name.rawValue] = try convert(key) } catch { if !lenient { throw error } }
  }
  return out
}
private func _objects(_ attributes: _Attributes, _ keys: [String: any AttributedStringKey.Type],
                      lenient: Bool) throws -> [NSAttributedString.Key: Any] {
  var out: [NSAttributedString.Key: Any] = [:]
  for (name, value) in attributes {
    guard let key = keys[name] else { continue }
    func convert<K: AttributedStringKey>(_: K.Type) throws -> Any {
      if let special = K.self as? any ObjectiveCConvertibleAttributedStringKey.Type {
        func through<C: ObjectiveCConvertibleAttributedStringKey>(_: C.Type) throws -> Any {
          guard let v = value.base as? C.Value else { throw CocoaError(.coderInvalidValue) }
          return try C.objectiveCValue(for: v)
        }
        return try through(special)
      }
      return _attributeObject(value.base)
    }
    do { out[NSAttributedString.Key(rawValue: name)] = try convert(key) } catch { if !lenient { throw error } }
  }
  return out
}

extension AttributeContainer {
  public init(_ dictionary: [NSAttributedString.Key: Any]) {
    self.init()
    _storage = try! _values(dictionary, _defaultKeys(), lenient: true)
  }
  public init<S: AttributeScope>(_ dictionary: [NSAttributedString.Key: Any], including scope: KeyPath<AttributeScopes, S.Type>) throws {
    try self.init(dictionary, including: S.self)
  }
  public init<S: AttributeScope>(_ dictionary: [NSAttributedString.Key: Any], including scope: S.Type) throws {
    self.init()
    _storage = try _values(dictionary, _scopeKeys(scope), lenient: false)
  }
}
extension Dictionary where Key == NSAttributedString.Key, Value == Any {
  public init(_ container: AttributeContainer) { self = try! _objects(container._storage, _defaultKeys(), lenient: true) }
  public init<S: AttributeScope>(_ container: AttributeContainer, including scope: KeyPath<AttributeScopes, S.Type>) throws {
    try self.init(container, including: S.self)
  }
  public init<S: AttributeScope>(_ container: AttributeContainer, including scope: S.Type) throws {
    self = try _objects(container._storage, _scopeKeys(scope), lenient: false)
  }
}
extension NSAttributedString {
  public convenience init<S: AttributeScope>(_ attrStr: AttributedString, including scope: KeyPath<AttributeScopes, S.Type>) throws {
    try self.init(attrStr, including: S.self)
  }
  public convenience init<S: AttributeScope>(_ attrStr: AttributedString, including scope: S.Type) throws {
    let keys = _scopeKeys(scope)
    let m = NSMutableAttributedString(string: attrStr._string)
    var location = 0
    var at = attrStr._string.startIndex
    for run in attrStr._runs {
      let end = attrStr._string.index(at, offsetBy: run.count)
      let length = attrStr._string[at..<end].utf16.count
      m.setAttributes(try _objects(run.attributes, keys, lenient: false), range: NSRange(location: location, length: length))
      location += length
      at = end
    }
    self.init(attributedString: m)
  }
  public convenience init(markdown: String, options: AttributedString.MarkdownParsingOptions = .init(), baseURL: URL? = nil) throws {
    self.init(try AttributedString(markdown: markdown, options: options, baseURL: baseURL))
  }
  public convenience init(markdown: Data, options: AttributedString.MarkdownParsingOptions = .init(), baseURL: URL? = nil) throws {
    self.init(try AttributedString(markdown: markdown, options: options, baseURL: baseURL))
  }
  public convenience init(contentsOfMarkdownFile fileURL: URL, options: AttributedString.MarkdownParsingOptions = .init(),
                          baseURL: URL? = nil) throws {
    self.init(try AttributedString(markdown: try Data(contentsOf: fileURL), options: options, baseURL: baseURL))
  }
}
extension AttributedString {
  public init<S: AttributeScope>(_ nsStr: NSAttributedString, including scope: KeyPath<AttributeScopes, S.Type>) throws {
    try self.init(nsStr, including: S.self)
  }
  public init<S: AttributeScope>(_ nsStr: NSAttributedString, including scope: S.Type) throws {
    let keys = _scopeKeys(scope)
    self.init()
    var location = 0
    while location < nsStr.length {
      var range = NSRange(location: 0, length: 0)
      let attributes = nsStr.attributes(at: location, effectiveRange: &range)
      let end = range.location + range.length
      var container = AttributeContainer()
      container._storage = try _values(attributes, keys, lenient: false)
      self += AttributedString((nsStr.string as NSString).substring(with: NSRange(location: location, length: end - location)),
                               attributes: container)
      location = end
    }
  }
  public init<S: AttributeScope>(markdown: String, including scope: KeyPath<AttributeScopes, S.Type>,
                                 options: MarkdownParsingOptions = .init(), baseURL: URL? = nil) throws {
    try self.init(markdown: markdown, including: S.self, options: options, baseURL: baseURL)
  }
  public init<S: AttributeScope>(markdown: String, including scope: S.Type, options: MarkdownParsingOptions = .init(),
                                 baseURL: URL? = nil) throws {
    try self.init(markdown: markdown, options: options, baseURL: baseURL)
  }
  public init<S: AttributeScope>(markdown: Data, including scope: KeyPath<AttributeScopes, S.Type>,
                                 options: MarkdownParsingOptions = .init(), baseURL: URL? = nil) throws {
    try self.init(markdown: markdown, options: options, baseURL: baseURL)
  }
}

// ---- where Markdown text came from -----------------------------------------------

extension AttributedString {
  /// Lines and columns count from 1, columns in UTF-8 bytes, and the end is
  /// the last byte.
  public struct MarkdownSourcePosition: Hashable, Codable, Sendable {
    public let startLine: Int, startColumn: Int, endLine: Int, endColumn: Int
    public init(startLine: Int, startColumn: Int, endLine: Int, endColumn: Int) {
      self.startLine = startLine
      self.startColumn = startColumn
      self.endLine = endLine
      self.endColumn = endColumn
    }
  }
}
extension Range where Bound == String.Index {
  public init?<S: StringProtocol>(_ position: AttributedString.MarkdownSourcePosition, in target: S) {
    let bytes = target.utf8
    func index(_ line: Int, _ column: Int, past: Bool) -> String.Index? {
      var at = bytes.startIndex, n = 1
      while n < line {
        guard let newline = bytes[at...].firstIndex(of: 10) else { return nil }
        at = bytes.index(after: newline)
        n += 1
      }
      guard var i = bytes.index(at, offsetBy: column - 1, limitedBy: bytes.endIndex) else { return nil }
      if past {
        guard i < bytes.endIndex else { return nil }
        repeat { i = bytes.index(after: i) } while i < bytes.endIndex && bytes[i] & 0xC0 == 0x80
      }
      return i
    }
    guard let lower = index(position.startLine, position.startColumn, past: false),
          let upper = index(position.endLine, position.endColumn, past: true), lower <= upper else { return nil }
    self = lower..<upper
  }
}
extension NSRange {
  public init?<S: StringProtocol>(_ position: AttributedString.MarkdownSourcePosition, in target: S) {
    guard let r = Range<String.Index>(position, in: target) else { return nil }
    self.init(r, in: target)
  }
  public init<R: RangeExpression, S: AttributedStringProtocol>(_ region: R, in target: S) where R.Bound == AttributedString.Index {
    let text = target._bnBase
    let r = region.relative(to: target._whole.characters.isEmpty ? AttributedString.CharacterView(text, text.startIndex, text.endIndex)
      : AttributedString.CharacterView(text, target.startIndex._i, target.endIndex._i))
    precondition(r.lowerBound >= target.startIndex && r.upperBound <= target.endIndex, "Range out of bounds")
    self.init(location: text.utf16.distance(from: target.startIndex._i, to: r.lowerBound._i),
              length: text.utf16.distance(from: r.lowerBound._i, to: r.upperBound._i))
  }
}
extension Range where Bound == AttributedString.Index {
  public init?<S: AttributedStringProtocol>(_ range: NSRange, in string: S) {
    let units = string._bnBase.utf16
    guard range.location != NSNotFound, range.location >= 0, range.length >= 0,
          let lower = units.index(string.startIndex._i, offsetBy: range.location, limitedBy: string.endIndex._i),
          let upper = units.index(lower, offsetBy: range.length, limitedBy: string.endIndex._i),
          let a = AttributedString.Index(lower, within: string), let b = AttributedString.Index(upper, within: string) else { return nil }
    self = a..<b
  }
}

// ---- for strings and substrings alike -------------------------------------------

extension AttributedStringProtocol {
  internal var _whole: AttributedString {
    if let s = self as? AttributedString { return s }
    return (self as! AttributedSubstring)._materialize()
  }
  public func settingAttributes(_ attributes: AttributeContainer) -> AttributedString {
    var s = _whole
    s.setAttributes(attributes)
    return s
  }
  public func mergingAttributes(_ attributes: AttributeContainer, mergePolicy: AttributedString.AttributeMergePolicy = .keepNew)
    -> AttributedString {
    var s = _whole
    s.mergeAttributes(attributes, mergePolicy: mergePolicy)
    return s
  }
  public func replacingAttributes(_ attributes: AttributeContainer, with others: AttributeContainer) -> AttributedString {
    var s = _whole
    s.replaceAttributes(attributes, with: others)
    return s
  }
}
