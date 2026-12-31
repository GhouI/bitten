// URLComponents and URLQueryItem: a URL string taken apart per RFC 3986
// (scheme, user, password, host, port, path, query, fragment), with
// percent-encoded and decoded views of each part.

public struct URLQueryItem: Hashable, Equatable, Sendable, CustomStringConvertible {
  public var name: String
  public var value: String?
  public init(name: __shared String, value: __shared String?) {
    self.name = name
    self.value = value
  }
  public var description: String { return value.map { "\(name)=\($0)" } ?? name }
}

public struct URLComponents: Hashable, Equatable, Sendable, CustomStringConvertible {
  // Parts as they appear in the URL (percent-encoded).
  internal var _scheme: String?
  internal var _user: String?
  internal var _password: String?
  internal var _host: String?
  internal var _port: Int?
  internal var _path: String = ""
  internal var _query: String?
  internal var _fragment: String?

  public init() {}

  /// As on macOS 14 and later, characters a URL cannot hold are
  /// percent-encoded rather than making the string invalid.
  public init?(string: __shared String) {
    self.init(string: string, encodingInvalidCharacters: true)
  }
  public init?(string: __shared String, encodingInvalidCharacters: Bool) {
    if let parsed = URLComponents._parse(string) {
      self = parsed
    } else if encodingInvalidCharacters, let parsed = URLComponents._parse(URL._percentEncodeInvalid(string)),
              !(parsed._host?.contains("%") ?? false) || URLComponents._parse(string, strict: false)?._host == parsed._host {
      // (a host is not encoded: "exa mple.com" is no URL at all)
      self = parsed
    } else {
      return nil
    }
  }
  public init?(url: __shared URL, resolvingAgainstBaseURL resolve: Bool) {
    self.init(string: resolve ? url.absoluteString : url.relativeString)
  }

  /// Splits a URL string; nil when it is not a valid URL reference.
  internal static func _parse(_ s: String, strict: Bool = true) -> URLComponents? {
    var c = URLComponents()
    var rest = Substring(s)
    // Reject characters that may not appear unencoded (non-ASCII, and a
    // "%" that does not start an escape, included).
    if strict {
      let bytes = Array(s.utf8)
      func hex(_ i: Int) -> Bool {
        guard i < bytes.count else { return false }
        let b = bytes[i]
        return (b >= 0x30 && b <= 0x39) || (b >= 0x41 && b <= 0x46) || (b >= 0x61 && b <= 0x66)
      }
      for (i, b) in bytes.enumerated() {
        if b <= 0x20 || b >= 0x7F || b == 0x22 || b == 0x3C || b == 0x3E || b == 0x5C || b == 0x5E
          || b == 0x60 || b == 0x7B || b == 0x7C || b == 0x7D { return nil }
        if b == 0x25 && !(hex(i + 1) && hex(i + 2)) { return nil }
      }
    }
    if let hash = rest.firstIndex(of: "#") {
      c._fragment = String(rest[rest.index(after: hash)...])
      rest = rest[..<hash]
    }
    if let q = rest.firstIndex(of: "?") {
      c._query = String(rest[rest.index(after: q)...])
      rest = rest[..<q]
    }
    // scheme: ALPHA *( ALPHA / DIGIT / "+" / "-" / "." ) ":"
    if let colon = rest.firstIndex(of: ":") {
      let candidate = rest[..<colon]
      if let first = candidate.first, first.isLetter,
         candidate.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "+" || $0 == "-" || $0 == "." }) {
        c._scheme = String(candidate)
        rest = rest[rest.index(after: colon)...]
      }
    }
    if rest.hasPrefix("//") {
      rest = rest.dropFirst(2)
      let end = rest.firstIndex(of: "/") ?? rest.endIndex
      var authority = rest[..<end]
      rest = rest[end...]
      if let at = authority.lastIndex(of: "@") {
        let userinfo = authority[..<at]
        authority = authority[authority.index(after: at)...]
        if let colon = userinfo.firstIndex(of: ":") {
          c._user = String(userinfo[..<colon])
          c._password = String(userinfo[userinfo.index(after: colon)...])
        } else {
          c._user = String(userinfo)
        }
      }
      // host, possibly a bracketed IPv6 literal, then :port
      var hostPart = authority
      if authority.hasPrefix("["), let close = authority.firstIndex(of: "]") {
        hostPart = authority[...close]
        let after = authority[authority.index(after: close)...]
        if after.hasPrefix(":") {
          let portText = after.dropFirst()
          if !portText.isEmpty {
            guard let p = Int(portText), p >= 0 else { return nil }
            c._port = p
          }
        }
      } else if let colon = authority.lastIndex(of: ":") {
        hostPart = authority[..<colon]
        let portText = authority[authority.index(after: colon)...]
        if !portText.isEmpty {
          guard let p = Int(portText), p >= 0 else { return nil }
          c._port = p
        }
      }
      c._host = String(hostPart)
    }
    c._path = String(rest)
    return c
  }

  // MARK: decoded parts

  public var scheme: String? {
    get { return _scheme }
    set { _scheme = newValue }
  }
  public var user: String? {
    get { return _user?.removingPercentEncoding }
    set { _user = newValue?.addingPercentEncoding(withAllowedCharacters: .urlUserAllowed) }
  }
  public var password: String? {
    get { return _password?.removingPercentEncoding }
    set { _password = newValue?.addingPercentEncoding(withAllowedCharacters: .urlPasswordAllowed) }
  }
  public var host: String? {
    get { return _host?.removingPercentEncoding }
    set {
      // An IP literal keeps its brackets and colons; elsewhere a colon
      // would read as a port, and is encoded (which makes the URL invalid).
      guard let h = newValue else { _host = nil; return }
      if h.hasPrefix("[") && h.hasSuffix("]") { _host = h; return }
      _host = h.addingPercentEncoding(withAllowedCharacters: URLComponents._hostAllowed) ?? h
    }
  }
  internal static let _hostAllowed = CharacterSet.urlHostAllowed.subtracting(CharacterSet(charactersIn: ":[]"))
  public var port: Int? {
    get { return _port }
    set { _port = newValue }
  }
  public var path: String {
    get { return _path.removingPercentEncoding ?? _path }
    set { _path = newValue.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? newValue }
  }
  public var query: String? {
    get { return _query?.removingPercentEncoding }
    set { _query = newValue?.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) }
  }
  public var fragment: String? {
    get { return _fragment?.removingPercentEncoding }
    set { _fragment = newValue?.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) }
  }

  // MARK: percent-encoded parts

  public var percentEncodedUser: String? {
    get { return _user }
    set { _user = newValue }
  }
  public var percentEncodedPassword: String? {
    get { return _password }
    set { _password = newValue }
  }
  public var percentEncodedHost: String? {
    get { return _host }
    set { _host = newValue }
  }
  public var encodedHost: String? {
    get { return _host }
    set { _host = newValue }
  }
  public var percentEncodedPath: String {
    get { return _path }
    set { _path = newValue }
  }
  public var percentEncodedQuery: String? {
    get { return _query }
    set { _query = newValue }
  }
  public var percentEncodedFragment: String? {
    get { return _fragment }
    set { _fragment = newValue }
  }

  // MARK: query items

  /// Characters a query item's name or value must encode (on top of the
  /// query's own rules): the item separators.
  internal static let _queryItemAllowed = CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&="))

  public var queryItems: [URLQueryItem]? {
    get {
      guard let q = _query else { return nil }
      if q.isEmpty { return [] }
      return q.split(separator: "&", omittingEmptySubsequences: false).map { pair in
        if let eq = pair.firstIndex(of: "=") {
          let name = String(pair[..<eq]), value = String(pair[pair.index(after: eq)...])
          return URLQueryItem(name: name.removingPercentEncoding ?? name, value: value.removingPercentEncoding ?? value)
        }
        let name = String(pair)
        return URLQueryItem(name: name.removingPercentEncoding ?? name, value: nil)
      }
    }
    set {
      guard let items = newValue else { _query = nil; return }
      _query = items.map { item -> String in
        let n = item.name.addingPercentEncoding(withAllowedCharacters: URLComponents._queryItemAllowed) ?? item.name
        guard let v = item.value else { return n }
        return n + "=" + (v.addingPercentEncoding(withAllowedCharacters: URLComponents._queryItemAllowed) ?? v)
      }.joined(separator: "&")
    }
  }
  public var percentEncodedQueryItems: [URLQueryItem]? {
    get {
      guard let q = _query else { return nil }
      return q.split(separator: "&").map { pair in
        if let eq = pair.firstIndex(of: "=") {
          return URLQueryItem(name: String(pair[..<eq]), value: String(pair[pair.index(after: eq)...]))
        }
        return URLQueryItem(name: String(pair), value: nil)
      }
    }
    set { _query = newValue?.map { item in item.value.map { "\(item.name)=\($0)" } ?? item.name }.joined(separator: "&") }
  }

  // MARK: assembling

  public var string: String? {
    var out = ""
    if let s = _scheme { out += s + ":" }
    if _host != nil || _user != nil || _password != nil || _port != nil {
      out += "//"
      if let u = _user {
        out += u
        if let p = _password { out += ":" + p }
        out += "@"
      }
      // A registered name may not hold escapes (an IP literal's zone may).
      if let h = _host, h.contains("%"), !h.hasPrefix("[") { return nil }
      out += _host ?? ""
      if let p = _port { out += ":\(p)" }
      // A path after an authority must start with "/".
      if !_path.isEmpty && !_path.hasPrefix("/") { return nil }
    } else if _path.hasPrefix("//") {
      // without one, a path starting "//" would read as an authority
      return nil
    }
    out += _path
    if let q = _query { out += "?" + q }
    if let f = _fragment { out += "#" + f }
    return out
  }
  // Where each part is in `string`.
  private enum _Part: Int { case scheme, user, password, host, port, path, query, fragment }
  private func _range(_ part: _Part) -> Range<String.Index>? {
    guard let whole = string else { return nil }
    let authority = _host != nil || _user != nil || _password != nil || _port != nil
    // each part with the punctuation before it, in order
    var parts: [(_Part, String, String?)] = [(.scheme, "", _scheme)]
    if _scheme != nil { parts.append((.scheme, ":", nil)) }
    if authority {
      parts.append((.scheme, "//", nil))
      if let u = _user {
        parts.append((.user, "", u))
        if let p = _password { parts.append((.password, ":", p)) }
        parts.append((.scheme, "@", nil))
      }
      parts.append((.host, "", _host))
      if let p = _port { parts.append((.port, ":", "\(p)")) }
    }
    parts.append((.path, "", _path))
    if let q = _query { parts.append((.query, "?", q)) }
    if let f = _fragment { parts.append((.fragment, "#", f)) }
    var at = whole.startIndex
    for (kind, before, text) in parts {
      at = whole.utf8.index(at, offsetBy: before.utf8.count)
      guard let text else { continue }
      let end = whole.utf8.index(at, offsetBy: text.utf8.count)
      if kind == part { return at..<end }
      at = end
    }
    return nil
  }
  public var rangeOfScheme: Range<String.Index>? { return _range(.scheme) }
  public var rangeOfUser: Range<String.Index>? { return _range(.user) }
  public var rangeOfPassword: Range<String.Index>? { return _range(.password) }
  public var rangeOfHost: Range<String.Index>? { return _range(.host) }
  public var rangeOfPort: Range<String.Index>? { return _range(.port) }
  public var rangeOfPath: Range<String.Index>? { return _range(.path) }
  public var rangeOfQuery: Range<String.Index>? { return _range(.query) }
  public var rangeOfFragment: Range<String.Index>? { return _range(.fragment) }

  public var url: URL? {
    guard let s = string else { return nil }
    // No parts at all is the empty URL reference, which URL(string:) refuses.
    if s.isEmpty, let empty = CFURLCreateWithString(nil, "" as CFString, nil) { return URL(_nsurl: empty as NSURL) }
    return URL(string: s)
  }
  public func url(relativeTo base: URL?) -> URL? {
    guard let s = string else { return nil }
    return URL(string: s, relativeTo: base)
  }

  public var description: String { return string ?? "" }
}

// MARK: - bridging

extension URLQueryItem: _ObjectiveCBridgeable {
  public typealias _ObjectiveCType = NSURLQueryItem
  public func _bridgeToObjectiveC() -> NSURLQueryItem { return NSURLQueryItem(name: name, value: value) }
  public static func _forceBridgeFromObjectiveC(_ source: NSURLQueryItem, result: inout URLQueryItem?) {
    result = URLQueryItem(name: source.name, value: source.value)
  }
  @discardableResult
  public static func _conditionallyBridgeFromObjectiveC(_ source: NSURLQueryItem, result: inout URLQueryItem?) -> Bool {
    result = URLQueryItem(name: source.name, value: source.value)
    return true
  }
  public static func _unconditionallyBridgeFromObjectiveC(_ source: NSURLQueryItem?) -> URLQueryItem {
    return source.map { URLQueryItem(name: $0.name, value: $0.value) } ?? URLQueryItem(name: "", value: nil)
  }
}

extension URLComponents: _ObjectiveCBridgeable {
  public typealias _ObjectiveCType = NSURLComponents
  public func _bridgeToObjectiveC() -> NSURLComponents {
    let c = NSURLComponents()
    c.scheme = _scheme
    c.percentEncodedUser = _user
    c.percentEncodedPassword = _password
    c.percentEncodedHost = _host
    c.port = _port.map { NSNumber(value: $0) }
    c.percentEncodedPath = _path
    c.percentEncodedQuery = _query
    c.percentEncodedFragment = _fragment
    return c
  }
  internal init(_bridged c: NSURLComponents) {
    _scheme = c.scheme
    _user = c.percentEncodedUser
    _password = c.percentEncodedPassword
    _host = c.percentEncodedHost
    _port = c.port?.intValue
    _path = c.percentEncodedPath ?? ""
    _query = c.percentEncodedQuery
    _fragment = c.percentEncodedFragment
  }
  public static func _forceBridgeFromObjectiveC(_ source: NSURLComponents, result: inout URLComponents?) {
    result = URLComponents(_bridged: source)
  }
  @discardableResult
  public static func _conditionallyBridgeFromObjectiveC(_ source: NSURLComponents, result: inout URLComponents?) -> Bool {
    result = URLComponents(_bridged: source)
    return true
  }
  public static func _unconditionallyBridgeFromObjectiveC(_ source: NSURLComponents?) -> URLComponents {
    return source.map { URLComponents(_bridged: $0) } ?? URLComponents()
  }
}
