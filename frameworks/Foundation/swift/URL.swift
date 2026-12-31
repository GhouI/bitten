// URL: a value type over NSURL. Parsing and the components come from the
// Objective-C NSURL; path manipulation is done here on the string form.

public struct URL: Equatable, Hashable, Sendable {
  nonisolated(unsafe) internal let _url: NSURL // immutable once made

  internal init(_nsurl: NSURL) { _url = _nsurl }

  public enum DirectoryHint: Sendable, Hashable {
    case isDirectory
    case notDirectory
    case checkFileSystem
    case inferFromPath
  }

  // ---- creating ----------------------------------------------------------------

  /// As on macOS 14 and later, characters a URL cannot hold (spaces,
  /// non-ASCII) are percent-encoded rather than making the string invalid.
  public init?(string: __shared String) {
    self.init(string: string, encodingInvalidCharacters: true)
  }
  public init?(string: __shared String, encodingInvalidCharacters: Bool) {
    guard !string.isEmpty, let checked = URL._checked(string, encoding: encodingInvalidCharacters) else { return nil }
    if let u = NSURL(string: checked) {
      _url = u
    } else if encodingInvalidCharacters, let u = NSURL(string: URL._percentEncodeInvalid(checked)) {
      _url = u
    } else {
      return nil
    }
  }

  /// The string as RFC 3986 allows each part of it, as swift-foundation
  /// (and so macOS 14 and later) parses it: a host may hold only its own
  /// characters (or be an IP literal in brackets); in the path, query and
  /// fragment, other characters (and a "%" that starts no escape) are
  /// percent-encoded as UTF-8, or make the string invalid when not encoding.
  static func _checked(_ s: String, encoding: Bool) -> String? {
    let b = Array(s.utf8)
    func isAlpha(_ c: UInt8) -> Bool { return (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A) }
    func isDigit(_ c: UInt8) -> Bool { return c >= 0x30 && c <= 0x39 }
    func isHex(_ c: UInt8) -> Bool { return isDigit(c) || (c >= 0x41 && c <= 0x46) || (c >= 0x61 && c <= 0x66) }
    func unreserved(_ c: UInt8) -> Bool { return isAlpha(c) || isDigit(c) || c == 0x2D || c == 0x2E || c == 0x5F || c == 0x7E }
    func subDelim(_ c: UInt8) -> Bool { return "!$&'()*+,;=".utf8.contains(c) }
    var i = 0
    var out: [UInt8] = []
    // scheme
    if let first = b.first, isAlpha(first) {
      var j = 1
      while j < b.count, isAlpha(b[j]) || isDigit(b[j]) || b[j] == 0x2B || b[j] == 0x2D || b[j] == 0x2E { j += 1 }
      if j < b.count, b[j] == 0x3A { out.append(contentsOf: b[0...j]); i = j + 1 }
    }
    // authority: userinfo@host:port, the host checked
    if i + 1 < b.count, b[i] == 0x2F, b[i + 1] == 0x2F {
      out.append(contentsOf: [0x2F, 0x2F])
      i += 2
      var end = i
      while end < b.count, b[end] != 0x2F, b[end] != 0x3F, b[end] != 0x23 { end += 1 }
      let authority = b[i..<end]
      var hostStart = authority.startIndex
      if let at = authority.lastIndex(of: 0x40) { hostStart = at + 1 }
      var hostEnd = authority.endIndex
      if hostStart < hostEnd, b[hostStart] == 0x5B {
        guard let close = authority[hostStart...].firstIndex(of: 0x5D) else { return nil }
        // (an address, with a zone after an escaped "%": [fe80::1%25en0])
        for c in b[(hostStart + 1)..<close] where !(unreserved(c) || subDelim(c) || c == 0x3A || c == 0x25) { return nil }
        hostEnd = close + 1
      } else {
        if let colon = authority[hostStart...].firstIndex(of: 0x3A) { hostEnd = colon }
        var k = hostStart
        while k < hostEnd {
          let c = b[k]
          if c == 0x25 {
            guard k + 2 < hostEnd, isHex(b[k + 1]), isHex(b[k + 2]) else { return nil }
            k += 3
            continue
          }
          if !(unreserved(c) || subDelim(c)) { return nil }
          k += 1
        }
      }
      out.append(contentsOf: authority)
      i = end
    }
    // path, query and fragment
    var part = 0   // 0 path, 1 query, 2 fragment
    while i < b.count {
      let c = b[i]
      if c == 0x3F && part == 0 { part = 1; out.append(c); i += 1; continue }
      if c == 0x23 && part < 2 { part = 2; out.append(c); i += 1; continue }
      if c == 0x25 {
        if i + 2 < b.count, isHex(b[i + 1]), isHex(b[i + 2]) {
          out.append(contentsOf: b[i...(i + 2)])
          i += 3
          continue
        }
      } else if unreserved(c) || subDelim(c) || c == 0x3A || c == 0x40 || c == 0x2F || (part > 0 && c == 0x3F) {
        out.append(c)
        i += 1
        continue
      }
      guard encoding else { return nil }
      let hex = Array("0123456789ABCDEF".utf8)
      out.append(0x25)
      out.append(hex[Int(c >> 4)])
      out.append(hex[Int(c & 15)])
      i += 1
    }
    return String(decoding: out, as: UTF8.self)
  }
  /// The reference resolved against the base as RFC 3986 says ("../x?y"
  /// against https://h.com/a/b/c is https://h.com/a/x?y).
  public init?(string: __shared String, relativeTo url: __shared URL?) {
    guard let base = url else {
      self.init(string: string)
      return
    }
    guard let checked = URL._checked(string, encoding: true), let u = NSURL(string: checked, relativeTo: base._url as URL) else { return nil }
    self = u as URL
  }
  public init(fileURLWithPath path: __shared String) {
    _url = NSURL(fileURLWithPath: URL._expandingTilde(path))
  }
  public init(for directory: NSSearchPathDirectory, in domain: NSSearchPathDomainMask,
              appropriateFor url: URL? = nil, create shouldCreate: Bool = false) throws {
    let ns = try FileManager.default.url(for: directory, in: domain, appropriateFor: url, create: shouldCreate)
    self = ns
  }
  public init(fileURLWithPath path: __shared String, isDirectory: Bool) {
    _url = NSURL(fileURLWithPath: URL._expandingTilde(path), isDirectory: isDirectory)
  }
  public init(fileURLWithPath path: __shared String, relativeTo base: __shared URL?) {
    _url = NSURL(fileURLWithPath: URL._expandingTilde(path), relativeTo: base)
  }
  public init(fileURLWithPath path: __shared String, isDirectory: Bool, relativeTo base: __shared URL?) {
    _url = NSURL(fileURLWithPath: URL._expandingTilde(path), isDirectory: isDirectory, relativeTo: base)
  }
  public init(filePath path: String, directoryHint: DirectoryHint = .inferFromPath, relativeTo base: URL? = nil) {
    var p = path
    switch directoryHint {
    case .isDirectory: self.init(fileURLWithPath: p, isDirectory: true, relativeTo: base)
    case .notDirectory:
      // (a trailing slash is dropped: the hint says it is no directory)
      while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
      self.init(fileURLWithPath: p, isDirectory: false, relativeTo: base)
    case .checkFileSystem: self.init(fileURLWithPath: p, relativeTo: base)
    case .inferFromPath: self.init(fileURLWithPath: p, isDirectory: p.hasSuffix("/"), relativeTo: base)
    }
  }
  public init(fileURLWithFileSystemRepresentation path: UnsafePointer<Int8>, isDirectory: Bool, relativeTo base: __shared URL?) {
    self.init(fileURLWithPath: String(cString: path), isDirectory: isDirectory, relativeTo: base)
  }
  public init?(dataRepresentation: __shared Data, relativeTo base: __shared URL?, isAbsolute: Bool = false) {
    guard !dataRepresentation.isEmpty else { return nil }
    _url = isAbsolute ? NSURL(absoluteURLWithDataRepresentation: dataRepresentation, relativeTo: base)
                      : NSURL(dataRepresentation: dataRepresentation, relativeTo: base)
  }

  // ---- reading ------------------------------------------------------------------

  public var absoluteString: String { return _url.absoluteString ?? "" }
  public var absoluteURL: URL { return _url.absoluteURL ?? self }
  public var baseURL: URL? { return _url.baseURL }
  public var relativeString: String { return _url.relativeString }
  public var dataRepresentation: Data { return _url.dataRepresentation }
  public var scheme: String? { return _url.scheme }
  public var host: String? { return _url.host }
  public func host(percentEncoded: Bool = true) -> String? {
    guard let h = URLComponents(url: self, resolvingAgainstBaseURL: true)?.percentEncodedHost ?? _url.host else { return nil }
    return percentEncoded ? h : URL._percentDecode(h)
  }
  public var port: Int? { return _url.port?.integerValue }
  public var user: String? { return _url.user }
  public func user(percentEncoded: Bool = true) -> String? {
    guard percentEncoded else { return _url.user.map { URL._percentDecode($0) } }
    return URLComponents(url: self, resolvingAgainstBaseURL: true)?.percentEncodedUser ?? _url.user
  }
  public var password: String? { return _url.password.map { URL._percentDecode($0) } }
  public func password(percentEncoded: Bool = true) -> String? { return percentEncoded ? _url.password : password }
  public var query: String? { return _url.query }
  public func query(percentEncoded: Bool = true) -> String? {
    return percentEncoded ? _url.query : _url.query.map { URL._percentDecode($0) }
  }
  public var fragment: String? { return _url.fragment }
  public func fragment(percentEncoded: Bool = true) -> String? {
    return percentEncoded ? _url.fragment : _url.fragment.map { URL._percentDecode($0) }
  }
  public var isFileURL: Bool { return _url.isFileURL }
  public var hasDirectoryPath: Bool { return _url.hasDirectoryPath }

  /// The path, percent-decoded, without a trailing slash (except "/").
  public var path: String {
    let p = URL._percentDecode(_url.path ?? "")
    if p.count > 1 && p.hasSuffix("/") { return String(p.dropLast()) }
    return p
  }
  /// The path as the URL has it: percent-encoded unless asked otherwise,
  /// and keeping a directory's trailing slash.
  public func path(percentEncoded: Bool = true) -> String {
    let encoded = URLComponents(url: self, resolvingAgainstBaseURL: true)?.percentEncodedPath ?? (_url.path ?? "")
    return percentEncoded ? encoded : URL._percentDecode(encoded)
  }
  /// The path without its base's.
  public var relativePath: String { return _url.relativePath ?? "" }
  /// The last component, decoded (an escaped "/" in it stays part of it).
  public var lastPathComponent: String {
    var p = path(percentEncoded: true)
    if p.isEmpty { return "" }
    if p == "/" { return "/" }
    while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
    if let slash = p.lastIndex(of: "/") { p = String(p[p.index(after: slash)...]) }
    return URL._percentDecode(p)
  }
  public var pathExtension: String {
    let last = lastPathComponent
    guard let dot = last.lastIndex(of: "."), dot != last.startIndex else { return "" }
    return String(last[last.index(after: dot)...])
  }
  public var pathComponents: [String] {
    let p = path
    var parts: [String] = []
    if p.hasPrefix("/") { parts.append("/") }
    for c in p.split(separator: "/") { parts.append(String(c)) }
    return parts
  }

  // ---- deriving -----------------------------------------------------------------------

  /// The parts of its own string. What is made of them keeps the base.
  private var _own: URLComponents? { return URLComponents(url: self, resolvingAgainstBaseURL: false) }
  private func _made(_ c: URLComponents) -> URL { return c.url(relativeTo: baseURL) ?? self }
  /// The URL with another (decoded) path, a directory's with a trailing slash.
  private func _withPath(_ newPath: String, directory: Bool) -> URL {
    if baseURL != nil {
      guard var c = _own else { return self }
      c.path = directory && !newPath.hasSuffix("/") ? newPath + "/" : newPath
      return _made(c)
    }
    if isFileURL { return URL(fileURLWithPath: newPath, isDirectory: directory) }
    guard var c = URLComponents(url: self, resolvingAgainstBaseURL: true) else { return self }
    var p = newPath
    if directory && !p.hasSuffix("/") { p += "/" }
    if !p.isEmpty && !p.hasPrefix("/") && c.host != nil { p = "/" + p }
    c.path = p
    return c.url ?? self
  }
  public func appendingPathComponent(_ component: String) -> URL {
    if component.hasSuffix("/") { return appendingPathComponent(component, isDirectory: true) }
    let made = appendingPathComponent(component, isDirectory: false)
    return isFileURL && URL._isDirectoryOnDisk(made.path) ? appendingPathComponent(component, isDirectory: true) : made
  }
  public func appendingPathComponent(_ component: String, isDirectory: Bool) -> URL {
    var base = relativePath
    if !base.hasSuffix("/") && !(base.isEmpty && baseURL != nil) { base += "/" }
    var c = component
    while c.hasPrefix("/") { c = String(c.dropFirst()) }
    return _withPath(base + c, directory: isDirectory)
  }
  public func appending<S: StringProtocol>(path: S, directoryHint: DirectoryHint = .inferFromPath) -> URL {
    let s = String(path)
    switch directoryHint {
    case .isDirectory: return appendingPathComponent(s, isDirectory: true)
    case .notDirectory: return appendingPathComponent(s, isDirectory: false)
    case .checkFileSystem where isFileURL:
      return appendingPathComponent(s, isDirectory: URL._isDirectoryOnDisk(self.path + "/" + s))
    default: return appendingPathComponent(s, isDirectory: s.hasSuffix("/"))
    }
  }
  /// One component, as it is: a "/" in it is escaped (%2F), not a separator.
  public func appending<S: StringProtocol>(component: S, directoryHint: DirectoryHint = .inferFromPath) -> URL {
    let comp = String(component)
    guard var c = _own else { return self }
    var allowed = CharacterSet.urlPathAllowed
    allowed.remove(charactersIn: "/;")
    let encoded = comp.addingPercentEncoding(withAllowedCharacters: allowed) ?? comp
    var p = c.percentEncodedPath
    if !p.hasSuffix("/") && !(p.isEmpty && baseURL != nil) { p += "/" }
    if p == "/" && baseURL == nil && c.host == nil && !isFileURL && c.scheme == nil { p = "" }
    let directory: Bool
    switch directoryHint {
    case .isDirectory: directory = true
    case .checkFileSystem where isFileURL: directory = URL._isDirectoryOnDisk(self.path + "/" + comp)
    default: directory = false
    }
    c.percentEncodedPath = p + encoded + (directory ? "/" : "")
    return _made(c)
  }
  /// Each component appended in turn (a "/" inside one is part of it).
  public func appending<S: StringProtocol>(components: S..., directoryHint: DirectoryHint = .inferFromPath) -> URL {
    var u = self
    for (i, c) in components.enumerated() {
      u = u.appending(component: c, directoryHint: i == components.count - 1 ? directoryHint : .isDirectory)
    }
    return u
  }
  public mutating func append<S: StringProtocol>(components: S..., directoryHint: DirectoryHint = .inferFromPath) {
    for (i, c) in components.enumerated() {
      self = appending(component: c, directoryHint: i == components.count - 1 ? directoryHint : .isDirectory)
    }
  }
  /// The URL with these items added to its query.
  public func appending(queryItems: [URLQueryItem]) -> URL {
    guard var c = _own else { return self }
    c.queryItems = (c.queryItems ?? []) + queryItems
    return _made(c)
  }
  public mutating func append(queryItems: [URLQueryItem]) { self = appending(queryItems: queryItems) }
  public func appendingPathExtension(_ pathExtension: String) -> URL {
    if pathExtension.isEmpty { return self }
    let p = relativePath
    if p.isEmpty { return self }   // nothing to add it to
    return _withPath(p + "." + pathExtension, directory: hasDirectoryPath && p != "/")
  }
  public func deletingLastPathComponent() -> URL {
    let p = relativePath
    if baseURL != nil && (p.isEmpty || p == ".") { return _withPath("../", directory: true) }
    if baseURL != nil && (p == ".." || p.hasSuffix("/..")) { return _withPath(p + "/../", directory: true) }
    if p.isEmpty && !isFileURL && host != nil { return self }
    guard let slash = p.lastIndex(of: "/") else { return _withPath("./", directory: true) }
    let parent = slash == p.startIndex ? "/" : String(p[..<slash]) + "/"
    return _withPath(parent, directory: true)
  }
  public func deletingPathExtension() -> URL {
    let ext = pathExtension
    if ext.isEmpty { return self }
    return _withPath(String(relativePath.dropLast(ext.count + 1)), directory: hasDirectoryPath)
  }
  public mutating func appendPathComponent(_ component: String) { self = appendingPathComponent(component) }
  public mutating func appendPathComponent(_ component: String, isDirectory: Bool) {
    self = appendingPathComponent(component, isDirectory: isDirectory)
  }
  public mutating func append<S: StringProtocol>(component: S, directoryHint: DirectoryHint = .inferFromPath) {
    self = appending(component: component, directoryHint: directoryHint)
  }
  public mutating func append<S: StringProtocol>(path: S, directoryHint: DirectoryHint = .inferFromPath) {
    self = appending(path: path, directoryHint: directoryHint)
  }
  public mutating func appendPathExtension(_ pathExtension: String) { self = appendingPathExtension(pathExtension) }
  public mutating func deleteLastPathComponent() { self = deletingLastPathComponent() }
  public mutating func deletePathExtension() { self = deletingPathExtension() }

  /// Removes "." and ".." components (a path that ends with one names a
  /// directory); empty components ("//") stay.
  public var standardized: URL { return _standardized(collapsingSlashes: false) }
  /// A file URL's path made standard, "//" collapsed too.
  public var standardizedFileURL: URL { return isFileURL ? _standardized(collapsingSlashes: true) : self }
  private func _standardized(collapsingSlashes: Bool) -> URL {
    if baseURL != nil && !relativePath.hasPrefix("/") { return _url.standardized ?? self }
    var out: [Substring] = []
    var directory = hasDirectoryPath
    let parts = path.split(separator: "/", omittingEmptySubsequences: false).dropFirst()
    for (i, c) in parts.enumerated() {
      let last = i == parts.count - 1
      if c == "." || c == ".." {
        if c == ".." && !out.isEmpty { out.removeLast() }
        if last { directory = true }
        continue
      }
      if c.isEmpty && (collapsingSlashes || last) { continue }
      out.append(c)
    }
    return _withPath("/" + out.joined(separator: "/"), directory: directory)
  }
  public func resolvingSymlinksInPath() -> URL {
    guard isFileURL else { return self }
    return path.withCString { p -> URL in
      guard let resolved = realpath(p, nil) else { return standardized }
      defer { free(resolved) }
      return URL(fileURLWithPath: String(cString: resolved))
    }
  }
  public mutating func resolveSymlinksInPath() { self = resolvingSymlinksInPath() }
  public mutating func standardize() { self = standardized }

  public func withUnsafeFileSystemRepresentation<ResultType>(_ block: (UnsafePointer<Int8>?) throws -> ResultType) rethrows -> ResultType {
    return try path.withCString { try block($0) }
  }

  // Security-scoped resources do not exist outside the macOS sandbox.
  public func startAccessingSecurityScopedResource() -> Bool { return true }
  public func stopAccessingSecurityScopedResource() {}

  // ---- well-known directories --------------------------------------------------------------

  static func _home() -> String {
    if let h = getenv("HOME") { return String(cString: h) }
    return "/Users/" + (getenv("USER").map { String(cString: $0) } ?? "user")
  }
  public static var homeDirectory: URL { return URL(fileURLWithPath: _home(), isDirectory: true) }
  public static var temporaryDirectory: URL {
    let t = getenv("TMPDIR").map { String(cString: $0) } ?? "/tmp/"
    return URL(fileURLWithPath: t, isDirectory: true)
  }
  public static var applicationSupportDirectory: URL {
    return URL(fileURLWithPath: _home() + "/Library/Application Support", isDirectory: true)
  }
  public static var applicationDirectory: URL { return URL(fileURLWithPath: "/Applications", isDirectory: true) }
  public static var cachesDirectory: URL { return URL(fileURLWithPath: _home() + "/Library/Caches", isDirectory: true) }
  public static var documentsDirectory: URL { return URL(fileURLWithPath: _home() + "/Documents", isDirectory: true) }
  public static var libraryDirectory: URL { return URL(fileURLWithPath: _home() + "/Library", isDirectory: true) }
  public static var downloadsDirectory: URL { return URL(fileURLWithPath: _home() + "/Downloads", isDirectory: true) }
  public static var desktopDirectory: URL { return URL(fileURLWithPath: _home() + "/Desktop", isDirectory: true) }
  public static var currentDirectory: URL {
    var buf = [Int8](repeating: 0, count: 4096)
    let p = buf.withUnsafeMutableBufferPointer { getcwd($0.baseAddress, 4096) }
    return URL(fileURLWithPath: p.map { String(cString: $0) } ?? "/", isDirectory: true)
  }

  // ---- equality --------------------------------------------------------------------------------

  public static func == (lhs: URL, rhs: URL) -> Bool {
    return lhs.relativeString == rhs.relativeString && lhs.baseURL == rhs.baseURL
  }
  public func hash(into hasher: inout Hasher) {
    hasher.combine(relativeString)
    hasher.combine(baseURL)
  }

  // ---- helpers -----------------------------------------------------------------------------------

  static func _expandingTilde(_ path: String) -> String {
    return path == "~" || path.hasPrefix("~/") ? _home() + String(path.dropFirst()) : path
  }
  static func _isDirectoryOnDisk(_ path: String) -> Bool {
    var isDir: ObjCBool = false
    return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
  }
  static func _percentDecode(_ s: String) -> String {
    guard s.contains("%") else { return s }
    var bytes: [UInt8] = []
    var it = Array(s.utf8)[...]
    while let b = it.first {
      it = it.dropFirst()
      if b == UInt8(ascii: "%"), it.count >= 2, let v = UInt8(String(decoding: it.prefix(2), as: UTF8.self), radix: 16) {
        bytes.append(v)
        it = it.dropFirst(2)
      } else {
        bytes.append(b)
      }
    }
    return String(decoding: bytes, as: UTF8.self)
  }
  static func _percentEncodeInvalid(_ s: String) -> String {
    var out = ""
    let bytes = Array(s.utf8)
    func hex(_ i: Int) -> Bool {
      guard i < bytes.count else { return false }
      let b = bytes[i]
      return (b >= 0x30 && b <= 0x39) || (b >= 0x41 && b <= 0x46) || (b >= 0x61 && b <= 0x66)
    }
    for (i, b) in bytes.enumerated() {
      // (a "%" that starts no escape is a percent sign, and is encoded too)
      if b < 0x21 || b > 0x7E || b == UInt8(ascii: "\"") || b == UInt8(ascii: "<") || b == UInt8(ascii: ">")
        || b == UInt8(ascii: "\\") || b == UInt8(ascii: "^") || b == UInt8(ascii: "`") || b == UInt8(ascii: "{")
        || b == UInt8(ascii: "|") || b == UInt8(ascii: "}") || (b == UInt8(ascii: "%") && !(hex(i + 1) && hex(i + 2))) {
        let hex = String(b, radix: 16, uppercase: true)
        out += "%" + (hex.count == 1 ? "0" + hex : hex)
      } else {
        out.unicodeScalars.append(Unicode.Scalar(b))
      }
    }
    return out
  }
}

extension String {
  internal func replacingOccurrences_(_ target: String, with replacement: String) -> String {
    var out = ""
    var rest = self[...]
    while let r = rest.range(of: target) {
      out += rest[..<r.lowerBound] + replacement
      rest = rest[r.upperBound...]
    }
    return out + rest
  }
}

extension URL: ReferenceConvertible {
  public typealias ReferenceType = NSURL
  public func _bridgeToObjectiveC() -> NSURL { return _url }
  public static func _forceBridgeFromObjectiveC(_ source: NSURL, result: inout URL?) { result = URL(_nsurl: source) }
  @discardableResult
  public static func _conditionallyBridgeFromObjectiveC(_ source: NSURL, result: inout URL?) -> Bool {
    result = URL(_nsurl: source)
    return true
  }
  public static func _unconditionallyBridgeFromObjectiveC(_ source: NSURL?) -> URL {
    return URL(_nsurl: source ?? NSURL(fileURLWithPath: "/"))
  }
}

extension URL: Codable {
  private enum CodingKeys: String, CodingKey { case base, relative }
  public init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    let relative = try c.decode(String.self, forKey: .relative)
    let base = try c.decodeIfPresent(URL.self, forKey: .base)
    guard let u = URL(string: relative, relativeTo: base) else {
      throw DecodingError.dataCorruptedError(forKey: .relative, in: c, debugDescription: "Invalid URL string.")
    }
    self = u
  }
  public func encode(to encoder: any Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encodeIfPresent(baseURL, forKey: .base)
    try c.encode(relativeString, forKey: .relative)
  }
}

extension URL: CustomStringConvertible, CustomDebugStringConvertible {
  public var description: String {
    guard let base = baseURL else { return relativeString }
    return "\(relativeString) -- \(base)"
  }
  public var debugDescription: String { return description }
}
