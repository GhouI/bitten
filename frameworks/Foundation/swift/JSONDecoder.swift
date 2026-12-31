// JSONDecoder: Codable values from JSON text.

open class JSONDecoder {
  public enum DateDecodingStrategy: @unchecked Sendable {
    case deferredToDate
    case secondsSince1970
    case millisecondsSince1970
    case iso8601
    case formatted(DateFormatter)
    case custom((_ decoder: any Decoder) throws -> Date)
  }

  public enum DataDecodingStrategy: @unchecked Sendable {
    case deferredToData
    case base64
    case custom((_ decoder: any Decoder) throws -> Data)
  }

  public enum NonConformingFloatDecodingStrategy: Sendable {
    case `throw`
    case convertFromString(positiveInfinity: String, negativeInfinity: String, nan: String)
  }

  public enum KeyDecodingStrategy: @unchecked Sendable {
    case useDefaultKeys
    case convertFromSnakeCase
    case custom((_ codingPath: [any CodingKey]) -> any CodingKey)
  }

  open var dateDecodingStrategy: DateDecodingStrategy = .deferredToDate
  open var dataDecodingStrategy: DataDecodingStrategy = .base64
  open var nonConformingFloatDecodingStrategy: NonConformingFloatDecodingStrategy = .throw
  open var keyDecodingStrategy: KeyDecodingStrategy = .useDefaultKeys
  open var userInfo: [CodingUserInfoKey: Any] = [:]
  open var allowsJSON5: Bool = false
  open var assumesTopLevelDictionary: Bool = false

  public init() {}

  open func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
    if _jsonDebug { _jsonLog("decode \(T.self) from \(data.count) bytes") }
    let tree: _JSONValue
    do {
      tree = try data.withUnsafeBytes { raw in
        var parser = _JSONParser(raw)
        return try parser.parseDocument()
      }
    } catch let f as _JSONParser.Failure {
      throw DecodingError.dataCorrupted(DecodingError.Context(codingPath: [],
        debugDescription: "The given data was not valid JSON.",
        underlyingError: _JSONParserError(message: f.message)))
    }
    let decoder = _JSONDecoderImpl(options: self, value: tree, codingPath: [])
    return try decoder.unbox(tree, as: T.self)
  }
}

internal struct _JSONParserError: Error { let message: String }

/// The descriptions of type mismatches, made once per type and kind of
/// value found. Programs decode values of unknown shape by trying one
/// type after another, so most attempts fail; writing the type's name into
/// a new message each time was most of their cost.
internal enum _JSONMismatchText {
  struct Key: Hashable {
    let type: ObjectIdentifier
    let kind: String
  }
  nonisolated(unsafe) static var texts: [Key: String] = [:]
  static let lock: UnsafeMutablePointer<UInt32> = {
    let l = UnsafeMutablePointer<UInt32>.allocate(capacity: 1)
    l.initialize(to: 0)
    return l
  }()
  static func text(_ type: Any.Type, _ kind: String, _ make: () -> String) -> String {
    let key = Key(type: ObjectIdentifier(type), kind: kind)
    _bitten_json_lock(lock)
    let have = texts[key]
    _bitten_json_unlock(lock)
    if let t = have { return t }
    let t = make()
    _bitten_json_lock(lock)
    texts[key] = t
    _bitten_json_unlock(lock)
    return t
  }
}
@_silgen_name("os_unfair_lock_lock") internal func _bitten_json_lock(_ l: UnsafeMutablePointer<UInt32>)
@_silgen_name("os_unfair_lock_unlock") internal func _bitten_json_unlock(_ l: UnsafeMutablePointer<UInt32>)

internal final class _JSONDecoderImpl: Decoder {
  let options: JSONDecoder
  let value: _JSONValue
  /// Where this value is: its parent and key, or a path given outright.
  /// The path is only made when asked for (errors, and programs that read
  /// it): decoding builds no arrays on the way down.
  private let parent: _JSONDecoderImpl?
  private let key: (any CodingKey)?
  private var given: [any CodingKey]
  /// Made once when first asked for (programs that try one type after
  /// another ask on every mismatch); a decoder's place never changes.
  private var madePath: [any CodingKey]?
  var codingPath: [any CodingKey] {
    if let m = madePath { return m }
    let made: [any CodingKey]
    if let p = parent {
      made = key.map { p.codingPath + [$0] } ?? p.codingPath
    } else {
      made = key.map { given + [$0] } ?? given
    }
    madePath = made
    return made
  }
  var userInfo: [CodingUserInfoKey: Any] { return options.userInfo }

  init(options: JSONDecoder, value: _JSONValue, codingPath: [any CodingKey]) {
    self.options = options
    self.value = value
    self.parent = nil
    self.key = nil
    self.given = codingPath
  }
  init(options: JSONDecoder, value: _JSONValue, parent: _JSONDecoderImpl, key: (any CodingKey)?) {
    self.options = options
    self.value = value
    self.parent = parent
    self.key = key
    self.given = []
  }

  func mismatchAny(_ type: Any.Type, _ v: _JSONValue, path: [any CodingKey]) -> DecodingError {
    if type == Float.self { return mismatch(Float.self, v, path: path) }
    return mismatch(Double.self, v, path: path)
  }
  func mismatch<T>(_ type: T.Type, _ v: _JSONValue, path: [any CodingKey]) -> DecodingError {
    // (a Bool reports null as a mismatch, as swift-foundation does)
    if case .null = v, type != Bool.self {
      return DecodingError.valueNotFound(type, DecodingError.Context(codingPath: path,
        debugDescription: _JSONMismatchText.text(type, "") { "Cannot get value of type \(type) -- found null value instead" }))
    }
    let kind = v.debugKind
    return DecodingError.typeMismatch(type, DecodingError.Context(codingPath: path,
      debugDescription: _JSONMismatchText.text(type, kind) { "Expected to decode \(type) but found \(kind) instead." }))
  }

  func container<Key: CodingKey>(keyedBy type: Key.Type) throws -> KeyedDecodingContainer<Key> {
    guard case .object(let members) = value else {
      if case .null = value {
        throw DecodingError.valueNotFound([String: Any].self, DecodingError.Context(codingPath: codingPath,
          debugDescription: "Cannot get keyed decoding container -- found null value instead"))
      }
      throw mismatch([String: Any].self, value, path: codingPath)
    }
    var list = members
    switch options.keyDecodingStrategy {
    case .useDefaultKeys: break
    case .convertFromSnakeCase: list = members.map { (_convertFromSnakeCase($0.0), $0.1) }
    case .custom(let f): list = members.map { (f(codingPath + [_JSONKey(stringValue: $0.0)]).stringValue, $0.1) }
    }
    return KeyedDecodingContainer(_JSONKeyedDecoder<Key>(decoder: self, members: _JSONMembers(list)))
  }
  func unkeyedContainer() throws -> any UnkeyedDecodingContainer {
    guard case .array(let items) = value else {
      if case .null = value {
        throw DecodingError.valueNotFound([Any].self, DecodingError.Context(codingPath: codingPath,
          debugDescription: "Cannot get unkeyed decoding container -- found null value instead"))
      }
      throw mismatch([Any].self, value, path: codingPath)
    }
    return _JSONUnkeyedDecoder(decoder: self, items: items)
  }
  func singleValueContainer() throws -> any SingleValueDecodingContainer {
    return _JSONSingleDecoder(decoder: self, value: value)
  }

  // Primitive conversions.
  func unboxBool(_ v: _JSONValue, path: @autoclosure () -> [any CodingKey]) throws -> Bool {
    guard case .bool(let b) = v else { throw mismatch(Bool.self, v, path: path()) }
    return b
  }
  func unboxString(_ v: _JSONValue, path: @autoclosure () -> [any CodingKey]) throws -> String {
    guard case .string(let s) = v else { throw mismatch(String.self, v, path: path()) }
    return s
  }
  /// A number that no value of the type can hold: swift-foundation (and
  /// so macOS) reports the whole document as not valid JSON.
  var unrepresentable: DecodingError {
    return DecodingError.dataCorrupted(DecodingError.Context(codingPath: [], debugDescription: "The given data was not valid JSON."))
  }
  func unboxFloat(_ v: _JSONValue, path: @autoclosure () -> [any CodingKey]) throws -> Float {
    if case .number = v {
      let d = try unboxDouble(v, path: path())
      let f = Float(d)
      if f.isInfinite { throw unrepresentable }
      return f
    }
    if case .string = v { return Float(try unboxDouble(v, path: path(), as: Float.self)) }
    throw mismatch(Float.self, v, path: path())
  }
  func unboxDouble(_ v: _JSONValue, path: @autoclosure () -> [any CodingKey], as type: Any.Type = Double.self) throws -> Double {
    switch v {
    case .number(let n):
      guard let d = Double(n), d.isFinite else { throw unrepresentable }
      return d
    case .string(let s):
      if case let .convertFromString(pos, neg, nan) = options.nonConformingFloatDecodingStrategy {
        if s == pos { return .infinity }
        if s == neg { return -.infinity }
        if s == nan { return .nan }
      }
      throw mismatchAny(type, v, path: path())
    default:
      throw mismatchAny(type, v, path: path())
    }
  }
  func unboxInteger<T: FixedWidthInteger>(_ v: _JSONValue, as type: T.Type, path: @autoclosure () -> [any CodingKey]) throws -> T {
    guard case .number(let n) = v else { throw mismatch(type, v, path: path()) }
    if let exact = T(n) { return exact }
    // "1.0" or "1e3": accept when the value is an exact integer representable without precision loss.
    if n.utf8.contains(where: { $0 == 46 || $0 == 101 || $0 == 69 }),
       let d = Double(n), d.isFinite, d.rounded() == d, abs(d) < 9007199254740992.0, let x = T(exactly: d) {
      return x
    }
    throw unrepresentable
  }

  func unbox<T: Decodable>(_ v: _JSONValue, as type: T.Type, key: (any CodingKey)? = nil) throws -> T {
    func path() -> [any CodingKey] { return key.map { codingPath + [$0] } ?? codingPath }
    func child() -> _JSONDecoderImpl { return _JSONDecoderImpl(options: options, value: v, parent: self, key: key) }
    if type == Date.self {
      switch options.dateDecodingStrategy {
      case .deferredToDate: break
      case .secondsSince1970: return Date(timeIntervalSince1970: try unboxDouble(v, path: path())) as! T
      case .millisecondsSince1970: return Date(timeIntervalSince1970: try unboxDouble(v, path: path()) / 1000) as! T
      case .iso8601:
        let s = try unboxString(v, path: path())
        guard let d = _iso8601Date(s) else {
          // Apple reports the enclosing decoder's path here, not the key's.
          throw DecodingError.dataCorrupted(DecodingError.Context(codingPath: codingPath, debugDescription: "Expected date string to be ISO8601-formatted."))
        }
        return d as! T
      case .formatted(let formatter):
        guard let d = formatter.date(from: try unboxString(v, path: path())) else {
          throw DecodingError.dataCorrupted(DecodingError.Context(codingPath: path(), debugDescription: "Date string does not match format expected by formatter."))
        }
        return d as! T
      case .custom(let f):
        return try f(child()) as! T
      }
    } else if type == Data.self {
      switch options.dataDecodingStrategy {
      case .deferredToData: break
      case .base64:
        let s = try unboxString(v, path: path())
        guard let d = Data(base64Encoded: s) else {
          throw DecodingError.dataCorrupted(DecodingError.Context(codingPath: path(), debugDescription: "Encountered Data is not valid Base64."))
        }
        return d as! T
      case .custom(let f):
        return try f(child()) as! T
      }
    } else if type == Decimal.self {
      // (swift-foundation reports anything but a number with no description)
      guard case .number(let text) = v, let d = Decimal(string: text) else {
        throw DecodingError.typeMismatch(Decimal.self, DecodingError.Context(codingPath: path(), debugDescription: ""))
      }
      return d as! T
    } else if type == URL.self {
      if case .object = v { return try URL(from: child()) as! T }
      let s = try unboxString(v, path: path())
      guard let u = URL(string: s) else {
        throw DecodingError.dataCorrupted(DecodingError.Context(codingPath: path(), debugDescription: "Invalid URL string."))
      }
      return u as! T
    }
    return try T(from: child())
  }
}

/// An object's members as decoding looks them up: in order (the first of
/// a repeated key wins), searched directly when there are few, through a
/// dictionary made once when there are many.
internal struct _JSONMembers {
  let list: [(String, _JSONValue)]
  let index: [String: _JSONValue]?
  init(_ list: [(String, _JSONValue)]) {
    self.list = list
    if list.count > 8 {
      var d: [String: _JSONValue] = [:]
      for (k, v) in list where d[k] == nil { d[k] = v }
      index = d
    } else {
      index = nil
    }
  }
  subscript(key: String) -> _JSONValue? {
    if let d = index { return d[key] }
    for (k, v) in list where k == key { return v }
    return nil
  }
  var keys: [String] {
    // a repeated key counts once (rare: checked directly when small)
    if index == nil {
      var out: [String] = []
      out.reserveCapacity(list.count)
      for (k, _) in list where !out.contains(k) { out.append(k) }
      return out
    }
    var seen = Set<String>(minimumCapacity: list.count)
    return list.compactMap { seen.insert($0.0).inserted ? $0.0 : nil }
  }
}

internal struct _JSONKeyedDecoder<Key: CodingKey>: KeyedDecodingContainerProtocol {
  let decoder: _JSONDecoderImpl
  let members: _JSONMembers
  var codingPath: [any CodingKey] { return decoder.codingPath }
  func path(_ key: any CodingKey) -> [any CodingKey] { return decoder.codingPath + [key] }

  var allKeys: [Key] { return members.keys.compactMap { Key(stringValue: $0) } }
  func contains(_ key: Key) -> Bool { return members[key.stringValue] != nil }

  func value(_ key: Key) throws -> _JSONValue {
    guard let v = members[key.stringValue] else {
      throw DecodingError.keyNotFound(key, DecodingError.Context(codingPath: codingPath,
        debugDescription: "No value associated with key \(key) (\"\(key.stringValue)\")."))
    }
    return v
  }
  func decodeNil(forKey key: Key) throws -> Bool {
    if case .null = try value(key) { return true }
    return false
  }
  func decode(_ type: Bool.Type, forKey key: Key) throws -> Bool { return try decoder.unboxBool(try value(key), path: path(key)) }
  func decode(_ type: String.Type, forKey key: Key) throws -> String { return try decoder.unboxString(try value(key), path: path(key)) }
  func decode(_ type: Double.Type, forKey key: Key) throws -> Double { return try decoder.unboxDouble(try value(key), path: path(key)) }
  func decode(_ type: Float.Type, forKey key: Key) throws -> Float { return try decoder.unboxFloat(try value(key), path: path(key)) }
  func decode(_ type: Int.Type, forKey key: Key) throws -> Int { return try decoder.unboxInteger(try value(key), as: type, path: path(key)) }
  func decode(_ type: Int8.Type, forKey key: Key) throws -> Int8 { return try decoder.unboxInteger(try value(key), as: type, path: path(key)) }
  func decode(_ type: Int16.Type, forKey key: Key) throws -> Int16 { return try decoder.unboxInteger(try value(key), as: type, path: path(key)) }
  func decode(_ type: Int32.Type, forKey key: Key) throws -> Int32 { return try decoder.unboxInteger(try value(key), as: type, path: path(key)) }
  func decode(_ type: Int64.Type, forKey key: Key) throws -> Int64 { return try decoder.unboxInteger(try value(key), as: type, path: path(key)) }
  func decode(_ type: UInt.Type, forKey key: Key) throws -> UInt { return try decoder.unboxInteger(try value(key), as: type, path: path(key)) }
  func decode(_ type: UInt8.Type, forKey key: Key) throws -> UInt8 { return try decoder.unboxInteger(try value(key), as: type, path: path(key)) }
  func decode(_ type: UInt16.Type, forKey key: Key) throws -> UInt16 { return try decoder.unboxInteger(try value(key), as: type, path: path(key)) }
  func decode(_ type: UInt32.Type, forKey key: Key) throws -> UInt32 { return try decoder.unboxInteger(try value(key), as: type, path: path(key)) }
  func decode(_ type: UInt64.Type, forKey key: Key) throws -> UInt64 { return try decoder.unboxInteger(try value(key), as: type, path: path(key)) }
  func decode<T: Decodable>(_ type: T.Type, forKey key: Key) throws -> T {
    return try decoder.unbox(try value(key), as: type, key: key)
  }
  func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type, forKey key: Key) throws -> KeyedDecodingContainer<NestedKey> {
    return try _JSONDecoderImpl(options: decoder.options, value: try value(key), parent: decoder, key: key).container(keyedBy: type)
  }
  func nestedUnkeyedContainer(forKey key: Key) throws -> any UnkeyedDecodingContainer {
    return try _JSONDecoderImpl(options: decoder.options, value: try value(key), parent: decoder, key: key).unkeyedContainer()
  }
  func superDecoder() throws -> any Decoder {
    return _JSONDecoderImpl(options: decoder.options, value: members["super"] ?? .null, parent: decoder, key: _JSONKey.super)
  }
  func superDecoder(forKey key: Key) throws -> any Decoder {
    return _JSONDecoderImpl(options: decoder.options, value: members[key.stringValue] ?? .null, parent: decoder, key: key)
  }
}

internal struct _JSONUnkeyedDecoder: UnkeyedDecodingContainer {
  let decoder: _JSONDecoderImpl
  let items: [_JSONValue]
  var codingPath: [any CodingKey] { return decoder.codingPath }
  var currentIndex = 0
  func path(_ key: any CodingKey) -> [any CodingKey] { return decoder.codingPath + [key] }

  init(decoder: _JSONDecoderImpl, items: [_JSONValue]) {
    self.decoder = decoder
    self.items = items
  }

  var count: Int? { return items.count }
  var isAtEnd: Bool { return currentIndex >= items.count }

  /// The next item, which stays the next one until it has been read.
  mutating func next<T>(_ type: T.Type) throws -> (_JSONValue, _JSONKey) {
    guard !isAtEnd else {
      throw DecodingError.valueNotFound(type, DecodingError.Context(codingPath: path(_JSONKey(index: currentIndex)),
        debugDescription: "Unkeyed container is at end."))
    }
    let v = items[currentIndex]
    let key = _JSONKey(index: currentIndex)
    return (v, key)
  }

  mutating func decodeNil() throws -> Bool {
    guard !isAtEnd else { throw DecodingError.valueNotFound(Any?.self, DecodingError.Context(codingPath: codingPath, debugDescription: "Unkeyed container is at end.")) }
    if case .null = items[currentIndex] { currentIndex += 1; return true }
    return false
  }
  mutating func decode(_ type: Bool.Type) throws -> Bool {
    let (v, k) = try next(type)
    let value = try decoder.unboxBool(v, path: path(k))
    currentIndex += 1
    return value
  }
  mutating func decode(_ type: String.Type) throws -> String {
    let (v, k) = try next(type)
    let value = try decoder.unboxString(v, path: path(k))
    currentIndex += 1
    return value
  }
  mutating func decode(_ type: Double.Type) throws -> Double {
    let (v, k) = try next(type)
    let value = try decoder.unboxDouble(v, path: path(k))
    currentIndex += 1
    return value
  }
  mutating func decode(_ type: Float.Type) throws -> Float {
    let (v, k) = try next(type)
    let value = try decoder.unboxFloat(v, path: path(k))
    currentIndex += 1
    return value
  }
  mutating func decode(_ type: Int.Type) throws -> Int {
    let (v, k) = try next(type)
    let value = try decoder.unboxInteger(v, as: type, path: path(k))
    currentIndex += 1
    return value
  }
  mutating func decode(_ type: Int8.Type) throws -> Int8 {
    let (v, k) = try next(type)
    let value = try decoder.unboxInteger(v, as: type, path: path(k))
    currentIndex += 1
    return value
  }
  mutating func decode(_ type: Int16.Type) throws -> Int16 {
    let (v, k) = try next(type)
    let value = try decoder.unboxInteger(v, as: type, path: path(k))
    currentIndex += 1
    return value
  }
  mutating func decode(_ type: Int32.Type) throws -> Int32 {
    let (v, k) = try next(type)
    let value = try decoder.unboxInteger(v, as: type, path: path(k))
    currentIndex += 1
    return value
  }
  mutating func decode(_ type: Int64.Type) throws -> Int64 {
    let (v, k) = try next(type)
    let value = try decoder.unboxInteger(v, as: type, path: path(k))
    currentIndex += 1
    return value
  }
  mutating func decode(_ type: UInt.Type) throws -> UInt {
    let (v, k) = try next(type)
    let value = try decoder.unboxInteger(v, as: type, path: path(k))
    currentIndex += 1
    return value
  }
  mutating func decode(_ type: UInt8.Type) throws -> UInt8 {
    let (v, k) = try next(type)
    let value = try decoder.unboxInteger(v, as: type, path: path(k))
    currentIndex += 1
    return value
  }
  mutating func decode(_ type: UInt16.Type) throws -> UInt16 {
    let (v, k) = try next(type)
    let value = try decoder.unboxInteger(v, as: type, path: path(k))
    currentIndex += 1
    return value
  }
  mutating func decode(_ type: UInt32.Type) throws -> UInt32 {
    let (v, k) = try next(type)
    let value = try decoder.unboxInteger(v, as: type, path: path(k))
    currentIndex += 1
    return value
  }
  mutating func decode(_ type: UInt64.Type) throws -> UInt64 {
    let (v, k) = try next(type)
    let value = try decoder.unboxInteger(v, as: type, path: path(k))
    currentIndex += 1
    return value
  }
  mutating func decode<T: Decodable>(_ type: T.Type) throws -> T {
    let (v, k) = try next(type)
    let value = try decoder.unbox(v, as: type, key: k)
    currentIndex += 1
    return value
  }
  mutating func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type) throws -> KeyedDecodingContainer<NestedKey> {
    let (v, k) = try next(type)
    let value = try _JSONDecoderImpl(options: decoder.options, value: v, parent: decoder, key: k).container(keyedBy: type)
    currentIndex += 1
    return value
  }
  mutating func nestedUnkeyedContainer() throws -> any UnkeyedDecodingContainer {
    let (v, k) = try next([Any].self)
    let value = try _JSONDecoderImpl(options: decoder.options, value: v, parent: decoder, key: k).unkeyedContainer()
    currentIndex += 1
    return value
  }
  mutating func superDecoder() throws -> any Decoder {
    let (v, k) = try next(Any.self)
    let value = _JSONDecoderImpl(options: decoder.options, value: v, parent: decoder, key: k)
    currentIndex += 1
    return value
  }
}

internal struct _JSONSingleDecoder: SingleValueDecodingContainer {
  let decoder: _JSONDecoderImpl
  let value: _JSONValue
  var codingPath: [any CodingKey] { return decoder.codingPath }

  func decodeNil() -> Bool { if case .null = value { return true }; return false }
  func decode(_ type: Bool.Type) throws -> Bool { return try decoder.unboxBool(value, path: codingPath) }
  func decode(_ type: String.Type) throws -> String { return try decoder.unboxString(value, path: codingPath) }
  func decode(_ type: Double.Type) throws -> Double { return try decoder.unboxDouble(value, path: codingPath) }
  func decode(_ type: Float.Type) throws -> Float { return try decoder.unboxFloat(value, path: codingPath) }
  func decode(_ type: Int.Type) throws -> Int { return try decoder.unboxInteger(value, as: type, path: codingPath) }
  func decode(_ type: Int8.Type) throws -> Int8 { return try decoder.unboxInteger(value, as: type, path: codingPath) }
  func decode(_ type: Int16.Type) throws -> Int16 { return try decoder.unboxInteger(value, as: type, path: codingPath) }
  func decode(_ type: Int32.Type) throws -> Int32 { return try decoder.unboxInteger(value, as: type, path: codingPath) }
  func decode(_ type: Int64.Type) throws -> Int64 { return try decoder.unboxInteger(value, as: type, path: codingPath) }
  func decode(_ type: UInt.Type) throws -> UInt { return try decoder.unboxInteger(value, as: type, path: codingPath) }
  func decode(_ type: UInt8.Type) throws -> UInt8 { return try decoder.unboxInteger(value, as: type, path: codingPath) }
  func decode(_ type: UInt16.Type) throws -> UInt16 { return try decoder.unboxInteger(value, as: type, path: codingPath) }
  func decode(_ type: UInt32.Type) throws -> UInt32 { return try decoder.unboxInteger(value, as: type, path: codingPath) }
  func decode(_ type: UInt64.Type) throws -> UInt64 { return try decoder.unboxInteger(value, as: type, path: codingPath) }
  func decode<T: Decodable>(_ type: T.Type) throws -> T { return try decoder.unbox(value, as: type) }
}
