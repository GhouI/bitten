// PropertyListEncoder and PropertyListDecoder: Codable values to and from
// property lists (through PropertyListSerialization), plus FileManager's
// replaceItemAt and NSNotFound for Swift.

/// NSNotFound as Swift sees it.
public var NSNotFound: Int { return Int.max }

// MARK: - encoding

open class PropertyListEncoder {
  open var outputFormat: PropertyListSerialization.PropertyListFormat = .binary
  open var userInfo: [CodingUserInfoKey: Any] = [:]
  public init() {}

  open func encode<Value: Encodable>(_ value: Value) throws -> Data {
    let tree = try encodeToTopLevelContainer(value)
    if outputFormat == .xml { return Data(_plistXML(tree)) }
    return try PropertyListSerialization.data(fromPropertyList: tree, format: outputFormat, options: 0)
  }
  internal func encodeToTopLevelContainer<Value: Encodable>(_ value: Value) throws -> Any {
    let e = _PlistEncoder(userInfo: userInfo)
    guard let tree = try e.box(value, path: []) else {
      throw EncodingError.invalidValue(value, .init(codingPath: [], debugDescription: "Top-level value encoded no value"))
    }
    // A lone number, string, boolean or date is not a property list
    // document (data is let through, as swift-foundation does).
    let fragment: String?
    switch _plistKind(tree) {
    case .integer, .real: fragment = "number"
    case .string: fragment = "string"
    case .boolean: fragment = "boolean"
    case .date: fragment = "date"
    default: fragment = nil
    }
    if let kind = fragment {
      throw EncodingError.invalidValue(value, .init(codingPath: [], debugDescription: "Unable to encode the given top-level value as a property list.",
        underlyingError: EncodingError.invalidValue(value, .init(codingPath: [],
          debugDescription: "Top-level \(Value.self) encoded as \(kind) property list fragment."))))
    }
    return tree
  }
}

/// What a property-list object is.
internal enum _PlistKind { case string, integer, real, boolean, date, data, dictionary, array, other }
private let _plistTrue = NSNumber(value: true), _plistFalse = NSNumber(value: false)
internal func _plistKind(_ v: Any) -> _PlistKind {
  switch v {
  case is String: return .string
  case let n as NSNumber:
    if n === _plistTrue || n === _plistFalse { return .boolean }
    let t = n.objCType.pointee
    return t == 102 || t == 100 ? .real : .integer   // 'f', 'd'
  case is Date: return .date
  case is Data: return .data
  case is [AnyHashable: Any]: return .dictionary
  case is [Any]: return .array
  default: return .other
  }
}

/// A property list as XML, written as swift-foundation (and so macOS's
/// PropertyListEncoder) writes it: tabs, keys in order, empty containers
/// as <dict/> and <array/>, reals in their shortest form, dates to the
/// second, and data in base64 lines that narrow with depth.
internal func _plistXML(_ root: Any) -> [UInt8] {
  var out: [UInt8] = []
  func put(_ s: String) { out.append(contentsOf: s.utf8) }
  func tabs(_ n: Int) { for _ in 0..<n { out.append(9) } }
  func escaped(_ s: String) {
    for b in s.utf8 {
      switch b {
      case 38: put("&amp;")
      case 60: put("&lt;")
      case 62: put("&gt;")
      default: out.append(b)
      }
    }
  }
  func real(_ d: Double) -> String {
    if d.isNaN { return "nan" }
    if d.isInfinite { return d > 0 ? "+infinity" : "-infinity" }
    var s = d.description
    if s.hasSuffix(".0") { s.removeLast(2) }
    return s
  }
  func write(_ v: Any, _ level: Int) {
    tabs(level)
    switch _plistKind(v) {
    case .string:
      put("<string>"); escaped(v as! String); put("</string>\n")
    case .boolean:
      put((v as! NSNumber).boolValue ? "<true/>\n" : "<false/>\n")
    case .integer:
      put("<integer>\((v as! NSNumber).stringValue)</integer>\n")
    case .real:
      let n = v as! NSNumber
      put("<real>\(real(n.doubleValue))</real>\n")
    case .date:
      put("<date>\(_iso8601String(v as! Date))</date>\n")
    case .data:
      put("<data>\n")
      let text = Array((v as! Data).base64EncodedString().utf8)
      let indent = Swift.min(level, 8), width = 76 - 8 * indent
      var i = 0
      while i < text.count {
        tabs(indent)
        out.append(contentsOf: text[i..<Swift.min(i + width, text.count)])
        out.append(10)
        i += width
      }
      tabs(level); put("</data>\n")
    case .dictionary:
      let d = v as! [AnyHashable: Any]
      if d.isEmpty { put("<dict/>\n"); return }
      put("<dict>\n")
      let keys = d.keys.map { "\($0)" }.sorted()
      for k in keys {
        tabs(level + 1); put("<key>"); escaped(k); put("</key>\n")
        write(d[k]!, level + 1)
      }
      tabs(level); put("</dict>\n")
    case .array:
      let a = v as! [Any]
      if a.isEmpty { put("<array/>\n"); return }
      put("<array>\n")
      for item in a { write(item, level + 1) }
      tabs(level); put("</array>\n")
    case .other:
      put("<string>"); escaped("\(v)"); put("</string>\n")
    }
  }
  put("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n")
  put("<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n")
  put("<plist version=\"1.0\">\n")
  write(root, 0)
  put("</plist>\n")
  return out
}

/// Where encoded values accumulate: a reference so nested containers can
/// fill their parent's slot.
private final class _PlistBox {
  enum Kind { case none, value(Any), dict(NSMutableDictionary), array(NSMutableArray) }
  var kind: Kind = .none
  var object: Any? {
    switch kind {
    case .none: return nil
    case .value(let v): return v
    case .dict(let d): return d
    case .array(let a): return a
    }
  }
}

/// How swift-foundation, and so macOS, writes nil: property lists have none.
private let _plistNull = "$null"

private final class _PlistEncoder: Encoder {
  var codingPath: [CodingKey]
  let userInfo: [CodingUserInfoKey: Any]
  let box: _PlistBox
  init(userInfo: [CodingUserInfoKey: Any], path: [CodingKey] = [], box: _PlistBox = _PlistBox()) {
    self.userInfo = userInfo
    codingPath = path
    self.box = box
  }
  /// The property-list object for a value: primitives directly, Date and
  /// Data as themselves, everything else through its encode(to:).
  func box<T: Encodable>(_ value: T, path: [CodingKey]) throws -> Any? {
    switch value {
    case let v as String: return v as NSString
    case let v as Bool: return NSNumber(value: v)
    case let v as Int: return NSNumber(value: v)
    case let v as Int8: return NSNumber(value: v)
    case let v as Int16: return NSNumber(value: v)
    case let v as Int32: return NSNumber(value: v)
    case let v as Int64: return NSNumber(value: v)
    case let v as UInt: return NSNumber(value: v)
    case let v as UInt8: return NSNumber(value: v)
    case let v as UInt16: return NSNumber(value: v)
    case let v as UInt32: return NSNumber(value: v)
    case let v as UInt64: return NSNumber(value: v)
    case let v as Double: return NSNumber(value: v)
    case let v as Float: return NSNumber(value: v)
    case let v as Date: return v as NSDate
    case let v as Data: return v as NSData
    default:
      let e = _PlistEncoder(userInfo: userInfo, path: path)
      try value.encode(to: e)
      return e.box.object ?? NSDictionary()
    }
  }
  func container<Key: CodingKey>(keyedBy type: Key.Type) -> KeyedEncodingContainer<Key> {
    let d: NSMutableDictionary
    if case .dict(let existing) = box.kind {
      d = existing
    } else {
      d = NSMutableDictionary()
      box.kind = .dict(d)
    }
    return KeyedEncodingContainer(_PlistKeyedEncoder<Key>(encoder: self, dict: d, path: codingPath))
  }
  func unkeyedContainer() -> UnkeyedEncodingContainer {
    let a: NSMutableArray
    if case .array(let existing) = box.kind {
      a = existing
    } else {
      a = NSMutableArray()
      box.kind = .array(a)
    }
    return _PlistUnkeyedEncoder(encoder: self, array: a, path: codingPath)
  }
  func singleValueContainer() -> SingleValueEncodingContainer { return _PlistSingleEncoder(encoder: self) }
}

private struct _PlistKeyedEncoder<Key: CodingKey>: KeyedEncodingContainerProtocol {
  let encoder: _PlistEncoder
  let dict: NSMutableDictionary
  let path: [CodingKey]
  var codingPath: [CodingKey] { return path }
  mutating func encodeNil(forKey key: Key) throws { dict.setObject(_plistNull as NSString, forKey: key.stringValue as NSString) }
  mutating func encode<T: Encodable>(_ value: T, forKey key: Key) throws {
    if let v = try encoder.box(value, path: path + [key]) { dict.setObject(v, forKey: key.stringValue as NSString) }
  }
  mutating func nestedContainer<NestedKey: CodingKey>(keyedBy keyType: NestedKey.Type, forKey key: Key)
    -> KeyedEncodingContainer<NestedKey> {
    let d = NSMutableDictionary()
    dict.setObject(d, forKey: key.stringValue as NSString)
    let b = _PlistBox()
    b.kind = .dict(d)
    return _PlistEncoder(userInfo: encoder.userInfo, path: path + [key], box: b).container(keyedBy: keyType)
  }
  mutating func nestedUnkeyedContainer(forKey key: Key) -> UnkeyedEncodingContainer {
    let a = NSMutableArray()
    dict.setObject(a, forKey: key.stringValue as NSString)
    let b = _PlistBox()
    b.kind = .array(a)
    return _PlistEncoder(userInfo: encoder.userInfo, path: path + [key], box: b).unkeyedContainer()
  }
  mutating func superEncoder() -> Encoder { return superEncoder(forKey: Key(stringValue: "super")!) }
  mutating func superEncoder(forKey key: Key) -> Encoder {
    let d = NSMutableDictionary()
    dict.setObject(d, forKey: key.stringValue as NSString)
    let b = _PlistBox()
    b.kind = .dict(d)
    return _PlistEncoder(userInfo: encoder.userInfo, path: path + [key], box: b)
  }
}

private struct _PlistIndexKey: CodingKey {
  var stringValue: String
  var intValue: Int?
  init(_ i: Int) {
    stringValue = "Index \(i)"
    intValue = i
  }
  init?(stringValue: String) { return nil }
  init?(intValue: Int) { self.init(intValue) }
}

private struct _PlistUnkeyedEncoder: UnkeyedEncodingContainer {
  let encoder: _PlistEncoder
  let array: NSMutableArray
  let path: [CodingKey]
  var codingPath: [CodingKey] { return path }
  var count: Int { return array.count }
  mutating func encodeNil() throws { array.add(_plistNull as NSString) }
  mutating func encode<T: Encodable>(_ value: T) throws {
    if let v = try encoder.box(value, path: path + [_PlistIndexKey(count)]) { array.add(v) }
  }
  mutating func nestedContainer<NestedKey: CodingKey>(keyedBy keyType: NestedKey.Type) -> KeyedEncodingContainer<NestedKey> {
    let d = NSMutableDictionary()
    array.add(d)
    let b = _PlistBox()
    b.kind = .dict(d)
    return _PlistEncoder(userInfo: encoder.userInfo, path: path, box: b).container(keyedBy: keyType)
  }
  mutating func nestedUnkeyedContainer() -> UnkeyedEncodingContainer {
    let a = NSMutableArray()
    array.add(a)
    let b = _PlistBox()
    b.kind = .array(a)
    return _PlistEncoder(userInfo: encoder.userInfo, path: path, box: b).unkeyedContainer()
  }
  mutating func superEncoder() -> Encoder {
    let d = NSMutableDictionary()
    array.add(d)
    let b = _PlistBox()
    b.kind = .dict(d)
    return _PlistEncoder(userInfo: encoder.userInfo, path: path, box: b)
  }
}

private struct _PlistSingleEncoder: SingleValueEncodingContainer {
  let encoder: _PlistEncoder
  var codingPath: [CodingKey] { return encoder.codingPath }
  mutating func encodeNil() throws { encoder.box.kind = .value(_plistNull as NSString) }
  mutating func encode<T: Encodable>(_ value: T) throws {
    if let v = try encoder.box(value, path: codingPath) { encoder.box.kind = .value(v) }
  }
}

// MARK: - decoding

open class PropertyListDecoder {
  open var userInfo: [CodingUserInfoKey: Any] = [:]
  public init() {}

  open func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
    var format = PropertyListSerialization.PropertyListFormat.binary
    return try decode(type, from: data, format: &format)
  }
  open func decode<T: Decodable>(_ type: T.Type, from data: Data,
                                 format: inout PropertyListSerialization.PropertyListFormat) throws -> T {
    let tree: Any
    do {
      tree = try PropertyListSerialization.propertyList(from: data, options: [], format: &format)
    } catch {
      throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "The given data was not a valid property list.",
                                              underlyingError: error))
    }
    let d = _PlistDecoder(value: tree, path: [], userInfo: userInfo)
    d.fromXML = format == .xml
    return try d.unbox(type)
  }
}

private final class _PlistDecoder: Decoder {
  let value: Any
  var codingPath: [CodingKey]
  let userInfo: [CodingUserInfoKey: Any]
  /// Read from XML (swift-foundation words some number errors differently
  /// for XML and binary documents).
  var fromXML = false
  init(value: Any, path: [CodingKey], userInfo: [CodingUserInfoKey: Any]) {
    self.value = value
    codingPath = path
    self.userInfo = userInfo
  }
  func child(_ value: Any, _ path: [CodingKey]) -> _PlistDecoder {
    let d = _PlistDecoder(value: value, path: path, userInfo: userInfo)
    d.fromXML = fromXML
    return d
  }
  var isNull: Bool { return value as? String == _plistNull }
  func mismatch<T>(_ t: T.Type) -> DecodingError {
    if isNull { return isNull(t, "Cannot get value of \(t)") }
    let found: String
    switch _plistKind(value) {
    case .string: found = "a string"
    case .integer: found = "an integer"
    case .real: found = "a real number"
    case .boolean: found = "a boolean"
    case .date: found = "a date"
    case .data: found = "a data value"
    case .dictionary: found = "a dictionary"
    case .array: found = "an array"
    case .other: found = "\(type(of: value))"
    }
    return .typeMismatch(t, .init(codingPath: codingPath, debugDescription: "Expected to decode \(t) but found \(found) instead."))
  }
  func isNull<T>(_ t: T.Type, _ what: String) -> DecodingError {
    return .valueNotFound(t, .init(codingPath: codingPath, debugDescription: "\(what) -- found null value instead"))
  }
  /// A number that does not fit the type asked for.
  func doesNotFit<T>(_ n: NSNumber, _ t: T.Type) -> DecodingError {
    let text = _plistKind(n) == .real ? "\(n.doubleValue)" : n.stringValue
    let parsed = _plistKind(n) == .integer || fromXML
    return .dataCorrupted(.init(codingPath: codingPath,
      debugDescription: "\(parsed ? "Parsed property list" : "Property list") number <\(text)> does not fit in \(t)."))
  }
  func integer<I: FixedWidthInteger>(_ t: I.Type) throws -> I {
    guard let n = value as? NSNumber else { throw mismatch(t) }
    switch _plistKind(n) {
    case .integer:
      /* only a number no signed type holds has the unsigned type */
      let unsigned = n.objCType.pointee == 0x51
      guard let x = unsigned ? I(exactly: n.uint64Value) : I(exactly: n.int64Value) else { throw doesNotFit(n, t) }
      return x
    case .real:
      let d = n.doubleValue
      guard d.rounded() == d, let x = I(exactly: d) else { throw doesNotFit(n, t) }
      return x
    default:
      throw mismatch(t)
    }
  }
  func unbox<T: Decodable>(_ type: T.Type) throws -> T {
    func number() throws -> NSNumber {
      guard let n = value as? NSNumber, _plistKind(n) == .integer || _plistKind(n) == .real else { throw mismatch(type) }
      return n
    }
    switch type {
    case is String.Type:
      guard let s = value as? String, !isNull else { throw mismatch(type) }
      return s as! T
    case is Bool.Type:
      guard let n = value as? NSNumber, _plistKind(n) == .boolean else { throw mismatch(type) }
      return n.boolValue as! T
    case is Int.Type: return try integer(Int.self) as! T
    case is Int8.Type: return try integer(Int8.self) as! T
    case is Int16.Type: return try integer(Int16.self) as! T
    case is Int32.Type: return try integer(Int32.self) as! T
    case is Int64.Type: return try integer(Int64.self) as! T
    case is UInt.Type: return try integer(UInt.self) as! T
    case is UInt8.Type: return try integer(UInt8.self) as! T
    case is UInt16.Type: return try integer(UInt16.self) as! T
    case is UInt32.Type: return try integer(UInt32.self) as! T
    case is UInt64.Type: return try integer(UInt64.self) as! T
    case is Double.Type: return try number().doubleValue as! T
    case is Float.Type:
      let n = try number()
      let f = Float(n.doubleValue)
      // (binary documents report a value too large; XML ones read it as infinity)
      if f.isInfinite && n.doubleValue.isFinite && !fromXML { throw doesNotFit(n, Float.self) }
      return f as! T
    case is Date.Type:
      guard let d = value as? Date else { throw mismatch(type) }
      return d as! T
    case is Data.Type:
      guard let d = value as? Data else { throw mismatch(type) }
      return d as! T
    case is URL.Type:
      /* a string is how bitten itself used to write one */
      if let s = value as? String, !isNull {
        guard let u = URL(string: s) else { throw mismatch(type) }
        return u as! T
      }
      if value is [String: Any] { return try URL(from: self) as! T }
      throw mismatch(type)
    default:
      return try T(from: self)
    }
  }
  func container<Key: CodingKey>(keyedBy type: Key.Type) throws -> KeyedDecodingContainer<Key> {
    if isNull { throw isNull([String: Any].self, "Cannot get keyed decoding container") }
    guard let d = value as? [String: Any] else { throw mismatch([String: Any].self) }
    return KeyedDecodingContainer(_PlistKeyedDecoder<Key>(decoder: self, dict: d))
  }
  func unkeyedContainer() throws -> UnkeyedDecodingContainer {
    if isNull { throw isNull([Any].self, "Cannot get unkeyed decoding container") }
    guard let a = value as? [Any] else { throw mismatch([Any].self) }
    return _PlistUnkeyedDecoder(decoder: self, array: a)
  }
  func singleValueContainer() throws -> SingleValueDecodingContainer { return _PlistSingleDecoder(decoder: self) }
}

private struct _PlistKeyedDecoder<Key: CodingKey>: KeyedDecodingContainerProtocol {
  let decoder: _PlistDecoder
  let dict: [String: Any]
  var codingPath: [CodingKey] { return decoder.codingPath }
  var allKeys: [Key] { return dict.keys.compactMap { Key(stringValue: $0) } }
  func contains(_ key: Key) -> Bool { return dict[key.stringValue] != nil }
  func child(_ key: Key) throws -> _PlistDecoder {
    guard let v = dict[key.stringValue] else {
      throw DecodingError.keyNotFound(key, .init(codingPath: codingPath,
        debugDescription: "No value associated with key \(key) (\"\(key.stringValue)\")."))
    }
    return decoder.child(v, codingPath + [key])
  }
  func decodeNil(forKey key: Key) throws -> Bool { return try child(key).isNull }
  func decode<T: Decodable>(_ type: T.Type, forKey key: Key) throws -> T { return try child(key).unbox(type) }
  func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type, forKey key: Key) throws
    -> KeyedDecodingContainer<NestedKey> {
    return try child(key).container(keyedBy: type)
  }
  func nestedUnkeyedContainer(forKey key: Key) throws -> UnkeyedDecodingContainer { return try child(key).unkeyedContainer() }
  func superDecoder() throws -> Decoder { return try child(Key(stringValue: "super")!) }
  func superDecoder(forKey key: Key) throws -> Decoder { return try child(key) }
}

private struct _PlistUnkeyedDecoder: UnkeyedDecodingContainer {
  let decoder: _PlistDecoder
  let array: [Any]
  var currentIndex = 0
  init(decoder: _PlistDecoder, array: [Any]) {
    self.decoder = decoder
    self.array = array
  }
  var codingPath: [CodingKey] { return decoder.codingPath }
  var count: Int? { return array.count }
  var isAtEnd: Bool { return currentIndex >= array.count }
  /// Reads the next item, which stays the next one when that fails.
  mutating func next<T, R>(_ type: T.Type, _ read: (_PlistDecoder) throws -> R) throws -> R {
    guard !isAtEnd else {
      throw DecodingError.valueNotFound(type, .init(codingPath: codingPath + [_PlistIndexKey(currentIndex)],
                                                    debugDescription: "Unkeyed container is at end."))
    }
    let value = try read(decoder.child(array[currentIndex], codingPath + [_PlistIndexKey(currentIndex)]))
    currentIndex += 1
    return value
  }
  mutating func decodeNil() throws -> Bool {
    let isNull = try next(Never.self) { $0.isNull }
    if !isNull { currentIndex -= 1 }
    return isNull
  }
  mutating func decode<T: Decodable>(_ type: T.Type) throws -> T { return try next(type) { try $0.unbox(type) } }
  mutating func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type) throws -> KeyedDecodingContainer<NestedKey> {
    return try next(KeyedDecodingContainer<NestedKey>.self) { try $0.container(keyedBy: type) }
  }
  mutating func nestedUnkeyedContainer() throws -> UnkeyedDecodingContainer { return try next(UnkeyedDecodingContainer.self) { try $0.unkeyedContainer() } }
  mutating func superDecoder() throws -> Decoder { return try next(Decoder.self) { $0 } }
}

private struct _PlistSingleDecoder: SingleValueDecodingContainer {
  let decoder: _PlistDecoder
  var codingPath: [CodingKey] { return decoder.codingPath }
  func decodeNil() -> Bool { return decoder.isNull }
  func decode<T: Decodable>(_ type: T.Type) throws -> T { return try decoder.unbox(type) }
}

// MARK: - FileManager.replaceItemAt

extension FileManager {
  /// Replaces the item at `originalItemURL` with the one at `newItemURL`
  /// (which is moved), keeping a backup under `backupItemName` if asked.
  @discardableResult
  public func replaceItemAt(_ originalItemURL: URL, withItemAt newItemURL: URL, backupItemName: String? = nil,
                            options: FileManager.ItemReplacementOptions = []) throws -> URL? {
    let original = originalItemURL.path
    if fileExists(atPath: original) {
      if let backup = backupItemName {
        let backupPath = String((original as NSString).deletingLastPathComponent) + "/" + backup
        if fileExists(atPath: backupPath) { try removeItem(atPath: backupPath) }
        try moveItem(atPath: original, toPath: backupPath)
      } else {
        try removeItem(atPath: original)
      }
    }
    try moveItem(atPath: newItemURL.path, toPath: original)
    return originalItemURL
  }
}
