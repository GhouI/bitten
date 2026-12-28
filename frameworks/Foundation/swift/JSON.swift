// What JSONEncoder and JSONDecoder share. Values pass through a small tree
// (_JSONValue); numbers keep their text so integers round-trip exactly.

internal enum _JSONValue {
  case null
  case bool(Bool)
  case number(String)
  case string(String)
  case array([_JSONValue])
  case object([(String, _JSONValue)])

  internal var debugKind: String {
    switch self {
    case .null: return "null"
    case .bool: return "bool"
    case .number: return "number"
    case .string: return "a string"
    case .array: return "an array"
    case .object: return "a dictionary"
    }
  }
}

/// A coding key made from a string or an index.
internal struct _JSONKey: CodingKey {
  /// An index's name ("Index 3") is made only when asked for: every array
  /// element read gets a key, and few are ever named.
  private let name: String?
  var intValue: Int?
  var stringValue: String { return name ?? "Index \(intValue ?? 0)" }
  init(stringValue: String) { name = stringValue; intValue = nil }
  init(intValue: Int) { name = nil; self.intValue = intValue }
  init(index: Int) { self.init(intValue: index) }
  static let `super` = _JSONKey(stringValue: "super")
}

/// [CodingUserInfoKey: any Sendable] as [CodingUserInfoKey: Any], built
/// entry by entry.
internal func _anyUserInfo(_ info: [CodingUserInfoKey: any Sendable]) -> [CodingUserInfoKey: Any] {
  var out: [CodingUserInfoKey: Any] = [:]
  for (k, v) in info { out[k] = v as Any }
  return out
}

// MARK: - key conversion

internal func _convertToSnakeCase(_ key: String) -> String {
  if key.isEmpty { return key }
  var out = ""
  var previousWasLowerOrDigit = false
  let chars = Array(key)
  for (i, c) in chars.enumerated() {
    let isUpper = c.isUppercaseASCIILetter
    if isUpper {
      let nextIsLower = i + 1 < chars.count && chars[i + 1].isLowercaseASCIILetter
      if i > 0 && (previousWasLowerOrDigit || (nextIsLower && out.last != "_")) { out.append("_") }
      out += c.lowercased()
    } else {
      out.append(c)
    }
    previousWasLowerOrDigit = !isUpper && c != "_"
  }
  return out
}

internal func _convertFromSnakeCase(_ key: String) -> String {
  if key.isEmpty { return key }
  let chars = Array(key)
  var lead = 0
  while lead < chars.count && chars[lead] == "_" { lead += 1 }
  if lead == chars.count { return key }
  var trail = chars.count
  while trail > lead && chars[trail - 1] == "_" { trail -= 1 }
  let words = String(chars[lead..<trail]).split(separator: "_", omittingEmptySubsequences: true)
  if words.count <= 1 { return key }
  var out = String(chars[0..<lead]) + String(words[0])
  for w in words.dropFirst() {
    out += w.prefix(1).uppercased() + w.dropFirst().lowercased()
  }
  return out + String(chars[trail..<chars.count])
}

extension Character {
  internal var isUppercaseASCIILetter: Bool { return asciiValue.map { $0 >= 65 && $0 <= 90 } ?? false }
  internal var isLowercaseASCIILetter: Bool { return asciiValue.map { $0 >= 97 && $0 <= 122 } ?? false }
}

// MARK: - ISO 8601 (used by the .iso8601 strategies)

internal func _iso8601String(_ date: Date) -> String {
  var t = time_t(date.timeIntervalSince1970.rounded(.down))
  var p = tm()
  gmtime_r(&t, &p)
  func pad(_ v: Int32, _ w: Int) -> String {
    let s = String(v)
    return String(repeating: "0", count: Swift.max(0, w - s.count)) + s
  }
  return "\(pad(p.tm_year + 1900, 4))-\(pad(p.tm_mon + 1, 2))-\(pad(p.tm_mday, 2))T"
    + "\(pad(p.tm_hour, 2)):\(pad(p.tm_min, 2)):\(pad(p.tm_sec, 2))Z"
}

/// Parses "YYYY-MM-DDTHH:MM:SS[.fff](Z|±HH:MM|±HHMM)" as JSONDecoder's
/// .iso8601 strategy does in swift-foundation (and so macOS): an upper-case
/// T and Z, a zone required, fields out of range carried over.
internal func _iso8601Date(_ s: String) -> Date? {
  let b = Array(s.utf8)
  var i = 0
  func num(_ n: Int) -> Int? {
    guard i + n <= b.count else { return nil }
    var v = 0
    for k in 0..<n {
      let c = b[i + k]
      guard c >= 48 && c <= 57 else { return nil }
      v = v * 10 + Int(c - 48)
    }
    i += n
    return v
  }
  func expect(_ c: UInt8) -> Bool {
    guard i < b.count && b[i] == c else { return false }
    i += 1
    return true
  }
  guard let year = num(4), expect(45), let month = num(2), expect(45), let day = num(2) else { return nil }
  guard i < b.count, b[i] == 84 else { return nil }
  i += 1
  guard let hour = num(2), expect(58), let minute = num(2), expect(58), let second = num(2) else { return nil }
  var fraction = 0.0
  if i < b.count && b[i] == 46 {
    i += 1
    var scale = 0.1
    while i < b.count && b[i] >= 48 && b[i] <= 57 {
      fraction += Double(b[i] - 48) * scale
      scale /= 10
      i += 1
    }
  }
  var offset = 0
  guard i < b.count else { return nil }
  do {
    if b[i] == 90 {
      i += 1
    } else if b[i] == 43 || b[i] == 45 {
      let sign = b[i] == 45 ? -1 : 1
      i += 1
      guard let oh = num(2) else { return nil }
      _ = expect(58)
      let om = num(2) ?? 0
      offset = sign * (oh * 3600 + om * 60)
    } else {
      return nil
    }
  }
  if i != b.count { return nil }
  var p = tm()
  p.tm_year = Int32(year - 1900)
  p.tm_mon = Int32(month - 1)
  p.tm_mday = Int32(day)
  p.tm_hour = Int32(hour)
  p.tm_min = Int32(minute)
  p.tm_sec = Int32(second)
  let t = timegm(&p)
  return Date(timeIntervalSince1970: Double(t) - Double(offset) + fraction)
}
