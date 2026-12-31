// JSONEncoder: Codable values to JSON text.

open class JSONEncoder {
  public struct OutputFormatting: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let prettyPrinted = OutputFormatting(rawValue: 1 << 0)
    public static let sortedKeys = OutputFormatting(rawValue: 1 << 1)
    public static let withoutEscapingSlashes = OutputFormatting(rawValue: 1 << 3)
  }

  public enum DateEncodingStrategy: @unchecked Sendable {
    case deferredToDate
    case secondsSince1970
    case millisecondsSince1970
    case iso8601
    case formatted(DateFormatter)
    case custom((Date, any Encoder) throws -> Void)
  }

  public enum DataEncodingStrategy: @unchecked Sendable {
    case deferredToData
    case base64
    case custom((Data, any Encoder) throws -> Void)
  }

  public enum NonConformingFloatEncodingStrategy: Sendable {
    case `throw`
    case convertToString(positiveInfinity: String, negativeInfinity: String, nan: String)
  }

  public enum KeyEncodingStrategy: @unchecked Sendable {
    case useDefaultKeys
    case convertToSnakeCase
    case custom((_ codingPath: [any CodingKey]) -> any CodingKey)
  }

  open var outputFormatting: OutputFormatting = []
  open var dateEncodingStrategy: DateEncodingStrategy = .deferredToDate
  open var dataEncodingStrategy: DataEncodingStrategy = .base64
  open var nonConformingFloatEncodingStrategy: NonConformingFloatEncodingStrategy = .throw
  open var keyEncodingStrategy: KeyEncodingStrategy = .useDefaultKeys
  open var userInfo: [CodingUserInfoKey: Any] = [:]

  public init() {}

  open func encode<T: Encodable>(_ value: T) throws -> Data {
    let encoder = _JSONEncoderImpl(options: self, codingPath: [])
    let tree = try encoder.box(value)
    if case .unset = tree.kind {
      throw EncodingError.invalidValue(value, EncodingError.Context(codingPath: [],
        debugDescription: "Top-level \(T.self) did not encode any values."))
    }
    var out: [UInt8] = []
    out.reserveCapacity(256)
    _writeJSON(tree, into: &out, options: outputFormatting, indent: 0)
    if _jsonDebug { _jsonLog("encode \(T.self) to \(out.count) bytes") }
    return Data(out)
  }
}

/// Mutable tree nodes while encoding (containers write into them later).
/// The text is written from these directly; a node nothing was encoded
/// into is written as an empty object, as Apple's encoder does.
internal final class _JSONNode {
  enum Kind { case value(_JSONValue), array([_JSONNode]), object([(String, _JSONNode)]), unset }
  var kind: Kind = .unset
  init() {}
  init(_ v: _JSONValue) { kind = .value(v) }
  init(kind: Kind) { self.kind = kind }
  /// Where each key is, once an object has many (a dictionary encoded
  /// with its keys): a repeated key replaces its value, and looking for it
  /// shouldn't be a walk through all the others.
  private var index: [String: Int]?
  func set(_ key: String, _ node: _JSONNode) {
    guard case .object(var o) = kind else {
      kind = .object([(key, node)])
      index = nil
      return
    }
    // The enum lets go of the array first, so it grows in place instead of
    // being copied for every member.
    kind = .unset
    // (an index left from before kind was reset elsewhere doesn't match)
    if let idx = index, idx.count == o.count {
      if let i = idx[key] { o[i].1 = node } else { index![key] = o.count; o.append((key, node)) }
    } else if let i = o.firstIndex(where: { $0.0 == key }) {
      o[i].1 = node
    } else {
      o.append((key, node))
      if o.count > 16 {
        var idx: [String: Int] = [:]
        for (k, (name, _)) in o.enumerated() { idx[name] = k }
        index = idx
      }
    }
    kind = .object(o)
  }
  func append(_ node: _JSONNode) {
    guard case .array(var a) = kind else { kind = .array([node]); return }
    kind = .unset
    a.append(node)
    kind = .array(a)
  }
  var arrayCount: Int { if case .array(let a) = kind { return a.count } else { return 0 } }
}

internal final class _JSONEncoderImpl: Encoder {
  let options: JSONEncoder
  /// Where this value is: a path set outright, or its parent and key (the
  /// path made only when asked for: encoding builds no arrays on the way).
  private var stored: [any CodingKey]?
  private let parent: _JSONEncoderImpl?
  private let parentKey: (any CodingKey)?
  var codingPath: [any CodingKey] {
    get {
      if let s = stored { return s }
      guard let p = parent else { return [] }
      return parentKey.map { p.codingPath + [$0] } ?? p.codingPath
    }
    set { stored = newValue }
  }
  var userInfo: [CodingUserInfoKey: Any] { return options.userInfo }
  let node = _JSONNode()

  init(options: JSONEncoder, codingPath: [any CodingKey]) {
    self.options = options
    self.stored = codingPath
    self.parent = nil
    self.parentKey = nil
  }
  init(options: JSONEncoder, parent: _JSONEncoderImpl, key: (any CodingKey)?) {
    self.options = options
    self.stored = nil
    self.parent = parent
    self.parentKey = key
  }

  func container<Key: CodingKey>(keyedBy type: Key.Type) -> KeyedEncodingContainer<Key> {
    if case .unset = node.kind { node.kind = .object([]) }
    return KeyedEncodingContainer(_JSONKeyedEncoder<Key>(encoder: self, node: node, explicitPath: nil))
  }
  func unkeyedContainer() -> any UnkeyedEncodingContainer {
    if case .unset = node.kind { node.kind = .array([]) }
    return _JSONUnkeyedEncoder(encoder: self, node: node, explicitPath: nil)
  }
  func singleValueContainer() -> any SingleValueEncodingContainer {
    return _JSONSingleEncoder(encoder: self)
  }

  func boxDouble(_ d: Double, at key: (any CodingKey)? = nil, path: [any CodingKey]? = nil) throws -> _JSONValue {
    if d.isNaN || d.isInfinite {
      guard case let .convertToString(pos, neg, nan) = options.nonConformingFloatEncodingStrategy else {
        throw EncodingError.invalidValue(d, EncodingError.Context(codingPath: path ?? key.map { codingPath + [$0] } ?? codingPath,
          debugDescription: "Unable to encode Double.\(d) directly in JSON."))
      }
      return .string(d.isNaN ? nan : d > 0 ? pos : neg)
    }
    var s = d.description
    if s.hasSuffix(".0") { s.removeLast(2) }
    return .number(s)
  }
  /// A Float written with its own shortest digits (0.1, not the Double
  /// 0.10000000149011612 it widens to).
  func boxFloat(_ f: Float, at key: (any CodingKey)? = nil, path: [any CodingKey]? = nil) throws -> _JSONValue {
    if f.isNaN || f.isInfinite { return try boxDouble(Double(f), at: key, path: path) }
    var s = f.description
    if s.hasSuffix(".0") { s.removeLast(2) }
    return .number(s)
  }

  /// Encodes any value into a tree, applying the date and data strategies.
  func box<T: Encodable>(_ value: T, at key: (any CodingKey)? = nil) throws -> _JSONNode {
    return _JSONNode(kind: try boxValue(value, at: key))
  }
  /// The tree of a value (its encoder's node, or a new leaf).
  func boxValue<T: Encodable>(_ value: T, at key: (any CodingKey)? = nil) throws -> _JSONNode.Kind {
    // Plain values (most of them) by their type: no casts, no encoder.
    if T.self == String.self { return .value(.string(unsafeBitCast(value, to: String.self))) }
    if T.self == Int.self { return .value(.number(String(unsafeBitCast(value, to: Int.self)))) }
    if T.self == Bool.self { return .value(.bool(unsafeBitCast(value, to: Bool.self))) }
    if T.self == Double.self { return .value(try boxDouble(unsafeBitCast(value, to: Double.self), at: key)) }
    if T.self == Float.self { return .value(try boxFloat(unsafeBitCast(value, to: Float.self), at: key)) }
    if T.self == Int64.self { return .value(.number(String(unsafeBitCast(value, to: Int64.self)))) }
    if T.self == Int32.self { return .value(.number(String(unsafeBitCast(value, to: Int32.self)))) }
    if T.self == UInt.self { return .value(.number(String(unsafeBitCast(value, to: UInt.self)))) }
    if T.self == UInt64.self { return .value(.number(String(unsafeBitCast(value, to: UInt64.self)))) }
    func path() -> [any CodingKey] { return key.map { codingPath + [$0] } ?? codingPath }
    if T.self == Date.self || T.self == NSDate.self, let date = value as? Date {
      switch options.dateEncodingStrategy {
      case .deferredToDate: break
      case .secondsSince1970: return .value(try boxDouble(date.timeIntervalSince1970))
      case .millisecondsSince1970: return .value(try boxDouble(date.timeIntervalSince1970 * 1000))
      case .iso8601: return .value(.string(_iso8601String(date)))
      case .formatted(let f): return .value(.string(f.string(from: date)))
      case .custom(let f):
        let sub = _JSONEncoderImpl(options: options, codingPath: path())
        try f(date, sub)
        return sub.node.kind
      }
    } else if T.self == Data.self || T.self == NSData.self, let data = value as? Data {
      switch options.dataEncodingStrategy {
      case .deferredToData: break
      case .base64: return .value(.string(data.base64EncodedString()))
      case .custom(let f):
        let sub = _JSONEncoderImpl(options: options, codingPath: path())
        try f(data, sub)
        return sub.node.kind
      }
    } else if T.self == URL.self || T.self == NSURL.self, let url = value as? URL {
      return .value(.string(url.absoluteString))
    } else if T.self == Decimal.self, let d = value as? Decimal {
      // a plain number with the decimal's own digits
      return .value(.number(d.description))
    }
    let sub = _JSONEncoderImpl(options: options, parent: self, key: key)
    try value.encode(to: sub)
    // (one that encoded nothing stays unset: written as an empty object)
    return sub.node.kind
  }

  func key(_ k: any CodingKey) -> String {
    switch options.keyEncodingStrategy {
    case .useDefaultKeys: return k.stringValue
    case .convertToSnakeCase: return _convertToSnakeCase(k.stringValue)
    case .custom(let f): return f(codingPath + [k]).stringValue
    }
  }
}

internal struct _JSONKeyedEncoder<Key: CodingKey>: KeyedEncodingContainerProtocol {
  let encoder: _JSONEncoderImpl
  let node: _JSONNode
  /// A nested container's own path; nil: its encoder's.
  let explicitPath: [any CodingKey]?
  var codingPath: [any CodingKey] { return explicitPath ?? encoder.codingPath }

  mutating func encodeNil(forKey key: Key) throws { node.set(encoder.key(key), _JSONNode(.null)) }
  mutating func encode(_ value: Bool, forKey key: Key) throws { node.set(encoder.key(key), _JSONNode(.bool(value))) }
  mutating func encode(_ value: String, forKey key: Key) throws { node.set(encoder.key(key), _JSONNode(.string(value))) }
  mutating func encode(_ value: Double, forKey key: Key) throws { node.set(encoder.key(key), _JSONNode(try encoder.boxDouble(value, path: codingPath + [key]))) }
  mutating func encode(_ value: Float, forKey key: Key) throws { node.set(encoder.key(key), _JSONNode(try encoder.boxFloat(value, path: codingPath + [key]))) }
  mutating func encode(_ value: Int, forKey key: Key) throws { node.set(encoder.key(key), _JSONNode(.number(String(value)))) }
  mutating func encode(_ value: Int8, forKey key: Key) throws { node.set(encoder.key(key), _JSONNode(.number(String(value)))) }
  mutating func encode(_ value: Int16, forKey key: Key) throws { node.set(encoder.key(key), _JSONNode(.number(String(value)))) }
  mutating func encode(_ value: Int32, forKey key: Key) throws { node.set(encoder.key(key), _JSONNode(.number(String(value)))) }
  mutating func encode(_ value: Int64, forKey key: Key) throws { node.set(encoder.key(key), _JSONNode(.number(String(value)))) }
  mutating func encode(_ value: UInt, forKey key: Key) throws { node.set(encoder.key(key), _JSONNode(.number(String(value)))) }
  mutating func encode(_ value: UInt8, forKey key: Key) throws { node.set(encoder.key(key), _JSONNode(.number(String(value)))) }
  mutating func encode(_ value: UInt16, forKey key: Key) throws { node.set(encoder.key(key), _JSONNode(.number(String(value)))) }
  mutating func encode(_ value: UInt32, forKey key: Key) throws { node.set(encoder.key(key), _JSONNode(.number(String(value)))) }
  mutating func encode(_ value: UInt64, forKey key: Key) throws { node.set(encoder.key(key), _JSONNode(.number(String(value)))) }
  mutating func encode<T: Encodable>(_ value: T, forKey key: Key) throws {
    guard let p = explicitPath else {
      node.set(encoder.key(key), try encoder.box(value, at: key))
      return
    }
    let saved = encoder.codingPath
    encoder.codingPath = p
    defer { encoder.codingPath = saved }
    node.set(encoder.key(key), try encoder.box(value, at: key))
  }
  mutating func nestedContainer<NestedKey: CodingKey>(keyedBy keyType: NestedKey.Type, forKey key: Key) -> KeyedEncodingContainer<NestedKey> {
    let child = _JSONNode()
    child.kind = .object([])
    node.set(encoder.key(key), child)
    return KeyedEncodingContainer(_JSONKeyedEncoder<NestedKey>(encoder: encoder, node: child, explicitPath: codingPath + [key]))
  }
  mutating func nestedUnkeyedContainer(forKey key: Key) -> any UnkeyedEncodingContainer {
    let child = _JSONNode()
    child.kind = .array([])
    node.set(encoder.key(key), child)
    return _JSONUnkeyedEncoder(encoder: encoder, node: child, explicitPath: codingPath + [key])
  }
  mutating func superEncoder() -> any Encoder { return _JSONReferencingEncoder(parent: encoder, node: node, key: _JSONKey.super.stringValue, codingPath: codingPath + [_JSONKey.super]) }
  mutating func superEncoder(forKey key: Key) -> any Encoder {
    return _JSONReferencingEncoder(parent: encoder, node: node, key: encoder.key(key), codingPath: codingPath + [key])
  }
}

internal struct _JSONUnkeyedEncoder: UnkeyedEncodingContainer {
  let encoder: _JSONEncoderImpl
  let node: _JSONNode
  let explicitPath: [any CodingKey]?
  var codingPath: [any CodingKey] { return explicitPath ?? encoder.codingPath }
  var count: Int { return node.arrayCount }

  mutating func encodeNil() throws { node.append(_JSONNode(.null)) }
  mutating func encode(_ value: Bool) throws { node.append(_JSONNode(.bool(value))) }
  mutating func encode(_ value: String) throws { node.append(_JSONNode(.string(value))) }
  mutating func encode(_ value: Double) throws { node.append(_JSONNode(try encoder.boxDouble(value))) }
  mutating func encode(_ value: Float) throws { node.append(_JSONNode(try encoder.boxFloat(value))) }
  mutating func encode(_ value: Int) throws { node.append(_JSONNode(.number(String(value)))) }
  mutating func encode(_ value: Int8) throws { node.append(_JSONNode(.number(String(value)))) }
  mutating func encode(_ value: Int16) throws { node.append(_JSONNode(.number(String(value)))) }
  mutating func encode(_ value: Int32) throws { node.append(_JSONNode(.number(String(value)))) }
  mutating func encode(_ value: Int64) throws { node.append(_JSONNode(.number(String(value)))) }
  mutating func encode(_ value: UInt) throws { node.append(_JSONNode(.number(String(value)))) }
  mutating func encode(_ value: UInt8) throws { node.append(_JSONNode(.number(String(value)))) }
  mutating func encode(_ value: UInt16) throws { node.append(_JSONNode(.number(String(value)))) }
  mutating func encode(_ value: UInt32) throws { node.append(_JSONNode(.number(String(value)))) }
  mutating func encode(_ value: UInt64) throws { node.append(_JSONNode(.number(String(value)))) }
  mutating func encode<T: Encodable>(_ value: T) throws {
    guard let p = explicitPath else {
      node.append(try encoder.box(value, at: _JSONKey(index: count)))
      return
    }
    let saved = encoder.codingPath
    encoder.codingPath = p
    defer { encoder.codingPath = saved }
    node.append(try encoder.box(value, at: _JSONKey(index: count)))
  }
  mutating func nestedContainer<NestedKey: CodingKey>(keyedBy keyType: NestedKey.Type) -> KeyedEncodingContainer<NestedKey> {
    let child = _JSONNode()
    child.kind = .object([])
    let key = _JSONKey(index: count)
    node.append(child)
    return KeyedEncodingContainer(_JSONKeyedEncoder<NestedKey>(encoder: encoder, node: child, explicitPath: codingPath + [key]))
  }
  mutating func nestedUnkeyedContainer() -> any UnkeyedEncodingContainer {
    let child = _JSONNode()
    child.kind = .array([])
    let key = _JSONKey(index: count)
    node.append(child)
    return _JSONUnkeyedEncoder(encoder: encoder, node: child, explicitPath: codingPath + [key])
  }
  mutating func superEncoder() -> any Encoder {
    let child = _JSONNode()
    let key = _JSONKey(index: count)
    node.append(child)
    let sub = _JSONEncoderImpl(options: encoder.options, codingPath: codingPath + [key])
    return _JSONNodeEncoder(inner: sub, target: child)
  }
}

internal struct _JSONSingleEncoder: SingleValueEncodingContainer {
  let encoder: _JSONEncoderImpl
  var codingPath: [any CodingKey] { return encoder.codingPath }

  func put(_ v: _JSONValue) { encoder.node.kind = .value(v) }
  func put(_ k: _JSONNode.Kind) { encoder.node.kind = k }
  mutating func encodeNil() throws { put(.null) }
  mutating func encode(_ value: Bool) throws { put(.bool(value)) }
  mutating func encode(_ value: String) throws { put(.string(value)) }
  mutating func encode(_ value: Double) throws { put(try encoder.boxDouble(value)) }
  mutating func encode(_ value: Float) throws { put(try encoder.boxFloat(value)) }
  mutating func encode(_ value: Int) throws { put(.number(String(value))) }
  mutating func encode(_ value: Int8) throws { put(.number(String(value))) }
  mutating func encode(_ value: Int16) throws { put(.number(String(value))) }
  mutating func encode(_ value: Int32) throws { put(.number(String(value))) }
  mutating func encode(_ value: Int64) throws { put(.number(String(value))) }
  mutating func encode(_ value: UInt) throws { put(.number(String(value))) }
  mutating func encode(_ value: UInt8) throws { put(.number(String(value))) }
  mutating func encode(_ value: UInt16) throws { put(.number(String(value))) }
  mutating func encode(_ value: UInt32) throws { put(.number(String(value))) }
  mutating func encode(_ value: UInt64) throws { put(.number(String(value))) }
  mutating func encode<T: Encodable>(_ value: T) throws { put(try encoder.boxValue(value)) }
}

/// An encoder whose result lands in a given node (for superEncoder).
internal final class _JSONNodeEncoder: Encoder {
  let inner: _JSONEncoderImpl
  let target: _JSONNode
  init(inner: _JSONEncoderImpl, target: _JSONNode) {
    self.inner = inner
    self.target = target
    target.kind = .unset
  }
  var codingPath: [any CodingKey] { return inner.codingPath }
  var userInfo: [CodingUserInfoKey: Any] { return inner.userInfo }
  func container<Key: CodingKey>(keyedBy type: Key.Type) -> KeyedEncodingContainer<Key> {
    if case .unset = target.kind { target.kind = .object([]) }
    return KeyedEncodingContainer(_JSONKeyedEncoder<Key>(encoder: inner, node: target, explicitPath: codingPath))
  }
  func unkeyedContainer() -> any UnkeyedEncodingContainer {
    if case .unset = target.kind { target.kind = .array([]) }
    return _JSONUnkeyedEncoder(encoder: inner, node: target, explicitPath: codingPath)
  }
  func singleValueContainer() -> any SingleValueEncodingContainer {
    return _JSONNodeSingleEncoder(encoder: inner, target: target, codingPath: codingPath)
  }
}

internal struct _JSONNodeSingleEncoder: SingleValueEncodingContainer {
  let encoder: _JSONEncoderImpl
  let target: _JSONNode
  var codingPath: [any CodingKey]
  func put(_ v: _JSONValue) { target.kind = .value(v) }
  func put(_ k: _JSONNode.Kind) { target.kind = k }
  mutating func encodeNil() throws { put(.null) }
  mutating func encode(_ value: Bool) throws { put(.bool(value)) }
  mutating func encode(_ value: String) throws { put(.string(value)) }
  mutating func encode(_ value: Double) throws { put(try encoder.boxDouble(value)) }
  mutating func encode(_ value: Float) throws { put(try encoder.boxFloat(value)) }
  mutating func encode(_ value: Int) throws { put(.number(String(value))) }
  mutating func encode(_ value: Int8) throws { put(.number(String(value))) }
  mutating func encode(_ value: Int16) throws { put(.number(String(value))) }
  mutating func encode(_ value: Int32) throws { put(.number(String(value))) }
  mutating func encode(_ value: Int64) throws { put(.number(String(value))) }
  mutating func encode(_ value: UInt) throws { put(.number(String(value))) }
  mutating func encode(_ value: UInt8) throws { put(.number(String(value))) }
  mutating func encode(_ value: UInt16) throws { put(.number(String(value))) }
  mutating func encode(_ value: UInt32) throws { put(.number(String(value))) }
  mutating func encode(_ value: UInt64) throws { put(.number(String(value))) }
  mutating func encode<T: Encodable>(_ value: T) throws { put(try encoder.boxValue(value)) }
}

/// superEncoder(forKey:) of a keyed container: writes into that key.
internal func _JSONReferencingEncoder(parent: _JSONEncoderImpl, node: _JSONNode, key: String,
                                      codingPath: [any CodingKey]) -> any Encoder {
  let child = _JSONNode()
  node.set(key, child)
  let sub = _JSONEncoderImpl(options: parent.options, codingPath: codingPath)
  return _JSONNodeEncoder(inner: sub, target: child)
}

// MARK: - writing

internal func _writeJSONString(_ s: String, into out: inout [UInt8], escapeSlashes: Bool) {
  out.append(34)
  var s = s
  s.withUTF8 { bytes in
    // Most strings need no escapes: copied whole.
    var plain = true
    for b in bytes where b < 32 || b == 34 || b == 92 || (b == 47 && escapeSlashes) {
      plain = false
      break
    }
    if plain {
      out.append(contentsOf: bytes)
      return
    }
    for b in bytes {
      switch b {
      case 34: out.append(92); out.append(34)
      case 92: out.append(92); out.append(92)
      case 47: if escapeSlashes { out.append(92) }; out.append(47)
      case 10: out.append(92); out.append(110)
      case 13: out.append(92); out.append(114)
      case 9: out.append(92); out.append(116)
      case 8: out.append(92); out.append(98)
      case 12: out.append(92); out.append(102)
      case 0..<32:
        out.append(92); out.append(117); out.append(48); out.append(48)
        out.append(b >> 4 < 10 ? 48 + b >> 4 : 87 + b >> 4)
        let low = b & 15
        out.append(low < 10 ? 48 + low : 87 + low)
      default: out.append(b)
      }
    }
  }
  out.append(34)
}

@inline(__always) private func _writeJSONLiteral(_ s: StaticString, into out: inout [UInt8]) {
  out.append(contentsOf: UnsafeBufferPointer(start: s.utf8Start, count: s.utf8CodeUnitCount))
}
private func _writeJSONNewline(_ level: Int, into out: inout [UInt8]) {
  out.append(10)
  for _ in 0..<(level * 2) { out.append(32) }
}
/// An empty array or object: "[]", or pretty-printed with a blank line
/// inside ("[\n\n  ]"), as swift-foundation writes it.
private func _writeJSONEmpty(_ open: UInt8, _ close: UInt8, pretty: Bool, indent: Int, into out: inout [UInt8]) {
  out.append(open)
  if pretty {
    out.append(10)
    _writeJSONNewline(indent, into: &out)
  }
  out.append(close)
}

internal func _writeJSON(_ v: _JSONValue, into out: inout [UInt8], options: JSONEncoder.OutputFormatting, indent: Int) {
  let pretty = options.contains(.prettyPrinted)
  let escapeSlashes = !options.contains(.withoutEscapingSlashes)
  switch v {
  case .null: _writeJSONLiteral("null", into: &out)
  case .bool(let b): if b { _writeJSONLiteral("true", into: &out) } else { _writeJSONLiteral("false", into: &out) }
  case .number(var n): n.withUTF8 { out.append(contentsOf: $0) }
  case .string(let s): _writeJSONString(s, into: &out, escapeSlashes: escapeSlashes)
  case .array(let items):
    if items.isEmpty { _writeJSONEmpty(91, 93, pretty: pretty, indent: indent, into: &out); return }
    out.append(91)
    for (i, item) in items.enumerated() {
      if i > 0 { out.append(44) }
      if pretty { _writeJSONNewline(indent + 1, into: &out) }
      _writeJSON(item, into: &out, options: options, indent: indent + 1)
    }
    if pretty { _writeJSONNewline(indent, into: &out) }
    out.append(93)
  case .object(let members):
    _writeJSONMembers(members, into: &out, options: options, indent: indent) { item, out in
      _writeJSON(item, into: &out, options: options, indent: indent + 1)
    }
  }
}

/// An encoder's tree, written as it stands.
internal func _writeJSON(_ node: _JSONNode, into out: inout [UInt8], options: JSONEncoder.OutputFormatting, indent: Int) {
  switch node.kind {
  case .value(let v): _writeJSON(v, into: &out, options: options, indent: indent)
  case .unset: _writeJSONEmpty(123, 125, pretty: options.contains(.prettyPrinted), indent: indent, into: &out)
  case .array(let items):
    let pretty = options.contains(.prettyPrinted)
    if items.isEmpty { _writeJSONEmpty(91, 93, pretty: pretty, indent: indent, into: &out); return }
    out.append(91)
    for (i, item) in items.enumerated() {
      if i > 0 { out.append(44) }
      if pretty { _writeJSONNewline(indent + 1, into: &out) }
      _writeJSON(item, into: &out, options: options, indent: indent + 1)
    }
    if pretty { _writeJSONNewline(indent, into: &out) }
    out.append(93)
  case .object(let members):
    _writeJSONMembers(members, into: &out, options: options, indent: indent) { item, out in
      _writeJSON(item, into: &out, options: options, indent: indent + 1)
    }
  }
}

private func _writeJSONMembers<Item>(_ members: [(String, Item)], into out: inout [UInt8],
                                     options: JSONEncoder.OutputFormatting, indent: Int,
                                     _ write: (Item, inout [UInt8]) -> Void) {
  let pretty = options.contains(.prettyPrinted)
  if members.isEmpty { _writeJSONEmpty(123, 125, pretty: pretty, indent: indent, into: &out); return }
  out.append(123)
  let escapeSlashes = !options.contains(.withoutEscapingSlashes)
  var members = members
  if options.contains(.sortedKeys) { members.sort { $0.0 < $1.0 } }
  for (i, (k, item)) in members.enumerated() {
    if i > 0 { out.append(44) }
    if pretty { _writeJSONNewline(indent + 1, into: &out) }
    _writeJSONString(k, into: &out, escapeSlashes: escapeSlashes)
    if pretty { out.append(32); out.append(58); out.append(32) } else { out.append(58) }
    write(item, &out)
  }
  if pretty { _writeJSONNewline(indent, into: &out) }
  out.append(125)
}
