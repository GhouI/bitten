// Strings to and from Data.

extension String {
  public func data(using encoding: String.Encoding, allowLossyConversion: Bool = false) -> Data? {
    return Substring(self).data(using: encoding, allowLossyConversion: allowLossyConversion)
  }
}
extension StringProtocol {
  @_disfavoredOverload
  public func data(using encoding: String.Encoding, allowLossyConversion: Bool = false) -> Data? {
    switch encoding {
    case .utf8: return Data(String(self).utf8)
    case .ascii where !allowLossyConversion:
      var out: [UInt8] = []
      for s in unicodeScalars {
        if s.value < 128 { out.append(UInt8(s.value)) } else { return nil }
      }
      return Data(out)
    case .isoLatin1 where !allowLossyConversion:
      var out: [UInt8] = []
      for s in unicodeScalars {
        if s.value < 256 { out.append(UInt8(s.value)) } else { return nil }
      }
      return Data(out)
    case .utf16, .utf16LittleEndian, .utf16BigEndian:
      var out: [UInt8] = encoding == .utf16 ? [0xFF, 0xFE] : []
      for u in String(self).utf16 {
        if encoding == .utf16BigEndian { out.append(UInt8(u >> 8)); out.append(UInt8(u & 255)) }
        else { out.append(UInt8(u & 255)); out.append(UInt8(u >> 8)) }
      }
      return Data(out)
    default:
      return (String(self) as NSString).data(usingEncoding: encoding.rawValue, allowLossyConversion: allowLossyConversion)
    }
  }

  public func write(to url: URL, atomically useAuxiliaryFile: Bool, encoding enc: String.Encoding) throws {
    guard let d = data(using: enc) else { throw NSError._bn_error(withDomain: NSCocoaErrorDomain, code: 517, filePath: nil, underlyingPOSIX: 0) }
    try d.write(to: url, options: useAuxiliaryFile ? .atomic : [])
  }
  public func write<T: StringProtocol>(toFile path: T, atomically useAuxiliaryFile: Bool, encoding enc: String.Encoding) throws {
    try write(to: URL(fileURLWithPath: String(path)), atomically: useAuxiliaryFile, encoding: enc)
  }
}

extension String {
  public init?(data: __shared Data, encoding: Encoding) {
    let bytes = Array(data)
    guard let s = String(bytes: bytes, encoding: encoding) else { return nil }
    self = s
  }

  public init?<S: Sequence>(bytes: __shared S, encoding: Encoding) where S.Element == UInt8 {
    let b = Array(bytes)
    switch encoding {
    case .utf8:
      let s = String(decoding: b, as: UTF8.self)
      if Array(s.utf8) != b { return nil }
      self = s
    case .ascii:
      if b.contains(where: { $0 >= 128 }) { return nil }
      self = String(decoding: b, as: UTF8.self)
    case .isoLatin1:
      var view = String.UnicodeScalarView()
      for x in b { view.append(Unicode.Scalar(x)) }
      self = String(view)
    case .utf16, .utf16LittleEndian, .utf16BigEndian:
      var units: [UInt16] = []
      var i = 0
      var big = encoding == .utf16BigEndian
      if encoding == .utf16 && b.count >= 2 {
        if b[0] == 0xFE && b[1] == 0xFF { big = true; i = 2 } else if b[0] == 0xFF && b[1] == 0xFE { i = 2 }
      }
      if (b.count - i) % 2 != 0 { return nil }
      while i + 1 < b.count {
        units.append(big ? UInt16(b[i]) << 8 | UInt16(b[i + 1]) : UInt16(b[i + 1]) << 8 | UInt16(b[i]))
        i += 2
      }
      self = String(decoding: units, as: UTF16.self)
    default:
      guard let s = b.withUnsafeBytes({ NSString(bytes: $0.baseAddress ?? UnsafeRawPointer(bitPattern: 1)!, length: b.count, encoding: encoding.rawValue) })
      else { return nil }
      self = s as String
    }
  }

  public init(contentsOf url: __shared URL, encoding enc: Encoding) throws {
    let d = try Data(contentsOf: url)
    guard let s = String(data: d, encoding: enc) else {
      throw NSError._bn_error(withDomain: NSCocoaErrorDomain, code: 261, filePath: url.path, underlyingPOSIX: 0)
    }
    self = s
  }
  public init(contentsOfFile path: __shared String, encoding enc: Encoding) throws {
    try self.init(contentsOf: URL(fileURLWithPath: path), encoding: enc)
  }
  public init(contentsOf url: __shared URL) throws {
    try self.init(contentsOf: url, encoding: .utf8)
  }
  public init(contentsOfFile path: __shared String) throws { try self.init(contentsOf: URL(fileURLWithPath: path)) }
  /// The text, in the encoding its first bytes or its content show.
  public init(contentsOf url: __shared URL, usedEncoding: inout Encoding) throws {
    var used: UInt = 0
    self = try NSString(contentsOf: url, usedEncoding: &used) as String
    usedEncoding = Encoding(rawValue: used)
  }
  public init(contentsOfFile path: __shared String, usedEncoding: inout Encoding) throws {
    try self.init(contentsOf: URL(fileURLWithPath: path), usedEncoding: &usedEncoding)
  }
  public init?(utf8String bytes: UnsafePointer<CChar>) {
    guard let s = String(validatingCString: bytes) else { return nil }
    self = s
  }
  public init?(utf8String bytes: [CChar]) {
    guard let s = String(validating: bytes.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self) else { return nil }
    self = s
  }
  public init?(bytesNoCopy bytes: UnsafeMutableRawPointer, length: Int, encoding: Encoding, freeWhenDone flag: Bool) {
    defer { if flag { free(bytes) } }
    self.init(data: Data(bytes: bytes, count: length), encoding: encoding)
  }
}
