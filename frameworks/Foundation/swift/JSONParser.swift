// JSON text to a tree of _JSONValue.

/// BITTEN_JSON_DEBUG: each decode and encode, with its type and size.
internal let _jsonDebug = _bitten_json_getenv("BITTEN_JSON_DEBUG") != nil
@_silgen_name("getenv") internal func _bitten_json_getenv(_ name: UnsafePointer<CChar>) -> UnsafeMutablePointer<CChar>?
@_silgen_name("write") internal func _bitten_json_write(_ fd: Int32, _ p: UnsafeRawPointer?, _ n: Int) -> Int
internal func _jsonLog(_ s: String) {
  let line = "bitten: json " + s + "\n"
  var copy = line
  copy.withUTF8 { _ = _bitten_json_write(2, $0.baseAddress, $0.count) }
}

internal struct _JSONParser {
  let bytes: UnsafeRawBufferPointer
  var i = 0
  init(_ bytes: UnsafeRawBufferPointer) { self.bytes = bytes }

  struct Failure: Error { let message: String }

  mutating func skipSpace() {
    while i < bytes.count {
      let c = bytes[i]
      if c == 32 || c == 9 || c == 10 || c == 13 { i += 1 } else { break }
    }
  }

  mutating func parseDocument() throws -> _JSONValue {
    // A UTF-8 byte order mark is allowed.
    if bytes.count >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF { i = 3 }
    skipSpace()
    let v = try parseValue(depth: 0)
    skipSpace()
    if i != bytes.count { throw Failure(message: "Garbage at end around character \(i).") }
    return v
  }

  mutating func match4(_ a: UInt8, _ b: UInt8, _ c: UInt8, _ d: UInt8, _ v: _JSONValue) throws -> _JSONValue {
    guard i + 4 <= bytes.count && bytes[i] == a && bytes[i + 1] == b && bytes[i + 2] == c && bytes[i + 3] == d else {
      throw Failure(message: "Invalid value around character \(i).")
    }
    i += 4
    return v
  }

  mutating func match5(_ a: UInt8, _ b: UInt8, _ c: UInt8, _ d: UInt8, _ e: UInt8, _ v: _JSONValue) throws -> _JSONValue {
    guard i + 5 <= bytes.count && bytes[i] == a && bytes[i + 1] == b && bytes[i + 2] == c && bytes[i + 3] == d && bytes[i + 4] == e else {
      throw Failure(message: "Invalid value around character \(i).")
    }
    i += 5
    return v
  }

  mutating func parseValue(depth: Int) throws -> _JSONValue {
    guard depth < 512 else { throw Failure(message: "Too many nested arrays or dictionaries.") }
    guard i < bytes.count else { throw Failure(message: "Unexpected end of file.") }
    switch bytes[i] {
    case 110: return try match4(110, 117, 108, 108, .null)
    case 116: return try match4(116, 114, 117, 101, .bool(true))
    case 102: return try match5(102, 97, 108, 115, 101, .bool(false))
    case 34: return .string(try parseString())
    case 91:
      i += 1
      var items: [_JSONValue] = []
      skipSpace()
      if i < bytes.count && bytes[i] == 93 { i += 1; return .array(items) }
      while true {
        skipSpace()
        items.append(try parseValue(depth: depth + 1))
        skipSpace()
        guard i < bytes.count else { throw Failure(message: "Unexpected end of file in array.") }
        if bytes[i] == 44 {
          // one trailing comma is allowed, as in Apple's parser
          i += 1
          skipSpace()
          if i < bytes.count && bytes[i] == 93 { i += 1; return .array(items) }
          continue
        }
        if bytes[i] == 93 { i += 1; return .array(items) }
        throw Failure(message: "Badly formed array around character \(i).")
      }
    case 123:
      i += 1
      var members: [(String, _JSONValue)] = []
      skipSpace()
      if i < bytes.count && bytes[i] == 125 { i += 1; return .object(members) }
      while true {
        skipSpace()
        guard i < bytes.count, bytes[i] == 34 else { throw Failure(message: "No string key in object around character \(i).") }
        let key = try parseString()
        skipSpace()
        guard i < bytes.count, bytes[i] == 58 else { throw Failure(message: "No value for key in object around character \(i).") }
        i += 1
        skipSpace()
        members.append((key, try parseValue(depth: depth + 1)))
        skipSpace()
        guard i < bytes.count else { throw Failure(message: "Unexpected end of file in object.") }
        if bytes[i] == 44 {
          i += 1
          skipSpace()
          if i < bytes.count && bytes[i] == 125 { i += 1; return .object(members) }
          continue
        }
        if bytes[i] == 125 { i += 1; return .object(members) }
        throw Failure(message: "Badly formed object around character \(i).")
      }
    case 45, 48...57:
      let start = i
      if bytes[i] == 45 { i += 1 }
      var digits = 0
      while i < bytes.count, bytes[i] >= 48 && bytes[i] <= 57 { i += 1; digits += 1 }
      if digits == 0 { throw Failure(message: "Invalid number around character \(start).") }
      // A leading zero stands alone: no digits after it, and (as
      // swift-foundation, and so macOS, has it) no exponent either.
      let lead = bytes[start] == 45 ? start + 1 : start
      if bytes[lead] == 48 && (digits > 1 || (i < bytes.count && (bytes[i] == 101 || bytes[i] == 69))) {
        throw Failure(message: "Invalid number around character \(start).")
      }
      if i < bytes.count && bytes[i] == 46 {
        i += 1
        var frac = 0
        while i < bytes.count, bytes[i] >= 48 && bytes[i] <= 57 { i += 1; frac += 1 }
        if frac == 0 { throw Failure(message: "Invalid number around character \(start).") }
      }
      if i < bytes.count && (bytes[i] == 101 || bytes[i] == 69) {
        i += 1
        if i < bytes.count && (bytes[i] == 43 || bytes[i] == 45) { i += 1 }
        var exp = 0
        while i < bytes.count, bytes[i] >= 48 && bytes[i] <= 57 { i += 1; exp += 1 }
        if exp == 0 { throw Failure(message: "Invalid number around character \(start).") }
      }
      return .number(String(decoding: bytes[start..<i], as: UTF8.self))
    default:
      throw Failure(message: "Invalid value around character \(i).")
    }
  }

  mutating func hex4() throws -> UInt32 {
    guard i + 4 <= bytes.count else { throw Failure(message: "Invalid escape sequence around character \(i).") }
    var v: UInt32 = 0
    for _ in 0..<4 {
      let c = bytes[i]
      let d: UInt32
      switch c {
      case 48...57: d = UInt32(c - 48)
      case 65...70: d = UInt32(c - 55)
      case 97...102: d = UInt32(c - 87)
      default: throw Failure(message: "Invalid escape sequence around character \(i).")
      }
      v = v << 4 | d
      i += 1
    }
    return v
  }

  mutating func parseString() throws -> String {
    i += 1 // opening quote
    // Most strings have no escapes: decoded from the input in place.
    var j = i
    while j < bytes.count, bytes[j] != 34, bytes[j] != 92, bytes[j] >= 32 { j += 1 }
    if j < bytes.count, bytes[j] == 34 {
      let s = String(decoding: bytes[i..<j], as: UTF8.self)
      i = j + 1
      return s
    }
    var out: [UInt8] = []
    while true {
      guard i < bytes.count else { throw Failure(message: "Unterminated string.") }
      let c = bytes[i]
      if c == 34 { i += 1; break }
      if c < 32 { throw Failure(message: "Unescaped control character around character \(i).") }
      if c != 92 { out.append(c); i += 1; continue }
      i += 1
      guard i < bytes.count else { throw Failure(message: "Unterminated string.") }
      let e = bytes[i]
      i += 1
      switch e {
      case 34: out.append(34)
      case 92: out.append(92)
      case 47: out.append(47)
      case 98: out.append(8)
      case 102: out.append(12)
      case 110: out.append(10)
      case 114: out.append(13)
      case 116: out.append(9)
      case 117:
        var v = try hex4()
        // A high surrogate must be followed by a \u low surrogate; any
        // other surrogate makes the document invalid.
        let bad = Failure(message: "Invalid surrogate around character \(i - 6).")
        if v >= 0xD800 && v < 0xDC00 {
          guard i + 6 <= bytes.count && bytes[i] == 92 && bytes[i + 1] == 117 else { throw bad }
          i += 2
          let lo = try hex4()
          guard lo >= 0xDC00 && lo < 0xE000 else { throw bad }
          v = 0x10000 + ((v - 0xD800) << 10) + (lo - 0xDC00)
        } else if v >= 0xDC00 && v < 0xE000 {
          throw bad
        }
        out.append(contentsOf: String(Unicode.Scalar(v) ?? "\u{FFFD}").utf8)
      default:
        throw Failure(message: "Invalid escape sequence around character \(i - 1).")
      }
    }
    return String(decoding: out, as: UTF8.self)
  }
}
