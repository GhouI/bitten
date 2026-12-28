// Foundation's additions to String and StringProtocol: encodings, format
// strings, character-set operations, comparison with options, searching and
// replacing. Comparison and search work on Characters in Swift; the
// "localized" variants use the same rules as the plain ones.

extension String {
  public typealias CompareOptions = NSString.CompareOptions

  public struct Encoding: RawRepresentable, Hashable, Sendable, CustomStringConvertible {
    public var rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static func == (lhs: Encoding, rhs: Encoding) -> Bool { return lhs.rawValue == rhs.rawValue }
    public func hash(into hasher: inout Hasher) { hasher.combine(rawValue) }

    public static var ascii: Encoding { return Encoding(rawValue: 1) }
    public static var nextstep: Encoding { return Encoding(rawValue: 2) }
    public static var japaneseEUC: Encoding { return Encoding(rawValue: 3) }
    public static var utf8: Encoding { return Encoding(rawValue: 4) }
    public static var isoLatin1: Encoding { return Encoding(rawValue: 5) }
    public static var symbol: Encoding { return Encoding(rawValue: 6) }
    public static var nonLossyASCII: Encoding { return Encoding(rawValue: 7) }
    public static var shiftJIS: Encoding { return Encoding(rawValue: 8) }
    public static var isoLatin2: Encoding { return Encoding(rawValue: 9) }
    public static var unicode: Encoding { return Encoding(rawValue: 10) }
    public static var windowsCP1251: Encoding { return Encoding(rawValue: 11) }
    public static var windowsCP1252: Encoding { return Encoding(rawValue: 12) }
    public static var windowsCP1253: Encoding { return Encoding(rawValue: 13) }
    public static var windowsCP1254: Encoding { return Encoding(rawValue: 14) }
    public static var windowsCP1250: Encoding { return Encoding(rawValue: 15) }
    public static var iso2022JP: Encoding { return Encoding(rawValue: 21) }
    public static var macOSRoman: Encoding { return Encoding(rawValue: 30) }
    public static var utf16: Encoding { return Encoding(rawValue: 10) }
    public static var utf16BigEndian: Encoding { return Encoding(rawValue: 0x90000100) }
    public static var utf16LittleEndian: Encoding { return Encoding(rawValue: 0x94000100) }
    public static var utf32: Encoding { return Encoding(rawValue: 0x8c000100) }
    public static var utf32BigEndian: Encoding { return Encoding(rawValue: 0x98000100) }
    public static var utf32LittleEndian: Encoding { return Encoding(rawValue: 0x9c000100) }

    public var description: String {
      switch rawValue {
      case 1: return "Western (ASCII)"
      case 4: return "Unicode (UTF-8)"
      case 5: return "Western (ISO Latin 1)"
      case 10: return "Unicode (UTF-16)"
      case 30: return "Western (Mac OS Roman)"
      default: return "String.Encoding(rawValue: \(rawValue))"
      }
    }
  }

  public init?(cString: UnsafePointer<CChar>, encoding enc: Encoding) {
    guard let s = NSString(cString: cString, encoding: enc.rawValue) else { return nil }
    self = s as String
  }

  public static var availableStringEncodings: [Encoding] {
    return [
      .utf8, .utf16, .utf16BigEndian, .utf16LittleEndian,
      .utf32, .utf32BigEndian, .utf32LittleEndian,
      .ascii, .isoLatin1, .isoLatin2, .macOSRoman,
      .windowsCP1250, .windowsCP1251, .windowsCP1252, .windowsCP1253, .windowsCP1254,
      .shiftJIS, .japaneseEUC, .iso2022JP, .nextstep, .nonLossyASCII, .symbol,
    ]
  }

  public static func localizedName(of encoding: Encoding) -> String {
    return encoding.description
  }

  public init(format: __shared String, _ arguments: CVarArg...) {
    self = String(format: format, arguments: arguments)
  }
  public init(format: __shared String, arguments: __shared [CVarArg]) {
    self = withVaList(arguments) { NSString(format: format, arguments: $0) as String }
  }
  /// Floating-point numbers take the locale's decimal separator.
  public init(format: __shared String, locale: __shared Locale?, _ args: CVarArg...) {
    self = String(format: format, locale: locale, arguments: args)
  }
  public init(format: __shared String, locale: __shared Locale?, arguments: __shared [CVarArg]) {
    let ns: NSLocale? = locale.map { NSLocale(localeIdentifier: $0.identifier) }
    self = withVaList(arguments) { NSString(format: format, locale: ns, arguments: $0) as String }
  }
  public static func localizedStringWithFormat(_ format: String, _ arguments: CVarArg...) -> String {
    return String(format: format, locale: Locale.current, arguments: arguments)
  }

  public init(utf16CodeUnits: UnsafePointer<unichar>, count: Int) {
    self = String(decoding: UnsafeBufferPointer(start: utf16CodeUnits, count: count), as: UTF16.self)
  }
}

// MARK: - comparison

internal func _isDigit(_ c: Character) -> Bool {
  guard let a = c.asciiValue else { return false }
  return a >= 48 && a <= 57
}

/// The string without its accents: decomposed, combining marks dropped,
/// recomposed ("café" is "cafe").
internal func _stripDiacritics(_ s: String) -> String {
  var out = ""
  for u in _bitten_normalize(s, form: 1).unicodeScalars where u.properties.generalCategory != .nonspacingMark {
    out.unicodeScalars.append(u)
  }
  return _bitten_normalize(out, form: 0)
}

/// The scalars a string compares and searches by under NSString's options:
/// canonically decomposed (unless .literal), compatibility-decomposed for
/// .widthInsensitive, accents dropped for .diacriticInsensitive, and fully
/// case-folded for .caseInsensitive ("Straße" is "strasse", "ﬁ" is "fi").
internal func _foldedScalars(_ s: Substring, _ options: String.CompareOptions) -> [UInt32] {
  let caseless = options.contains(.caseInsensitive)
  // ASCII needs no normalization: only case.
  if s.utf8.allSatisfy({ $0 < 0x80 }) {
    return s.utf8.map { b in caseless && b >= 0x41 && b <= 0x5A ? UInt32(b) + 32 : UInt32(b) }
  }
  var t = String(s)
  if options.contains(.widthInsensitive) {
    t = _bitten_normalize(t, form: 3)
  } else if !options.contains(.literal) {
    t = _bitten_normalize(t, form: 1)
  }
  var out: [UInt32] = []
  out.reserveCapacity(t.unicodeScalars.count)
  let accentless = options.contains(.diacriticInsensitive)
  for u in t.unicodeScalars {
    if accentless && u.properties.generalCategory == .nonspacingMark { continue }
    if caseless {
      switch u.value {
      case 0xDF, 0x1E9E: out += [0x73, 0x73]                  // ß ẞ
      case 0xFB00: out += [0x66, 0x66]                        // ﬀ
      case 0xFB01: out += [0x66, 0x69]                        // ﬁ
      case 0xFB02: out += [0x66, 0x6C]                        // ﬂ
      case 0xFB03: out += [0x66, 0x66, 0x69]                  // ﬃ
      case 0xFB04: out += [0x66, 0x66, 0x6C]                  // ﬄ
      case 0xFB05, 0xFB06: out += [0x73, 0x74]                // ﬅ ﬆ
      case 0x3C2: out.append(0x3C3)                           // ς
      default:
        for l in u.properties.lowercaseMapping.unicodeScalars { out.append(l.value) }
      }
    } else {
      out.append(u.value)
    }
  }
  return out
}

/// Where a scalar falls in a localized (collation) order, roughly as ICU's
/// root collation has it: spaces, then punctuation, symbols, digits, and
/// letters last.
internal func _collationClass(_ v: UInt32) -> Int {
  guard let u = Unicode.Scalar(v) else { return 4 }
  switch u.properties.generalCategory {
  case .spaceSeparator, .lineSeparator, .paragraphSeparator, .control: return 0
  case .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation, .initialPunctuation,
       .finalPunctuation, .otherPunctuation: return 1
  case .mathSymbol, .currencySymbol, .modifierSymbol, .otherSymbol: return 2
  case .decimalNumber, .letterNumber, .otherNumber: return 3
  default: return 4
  }
}

/// Compares two strings with NSString's options (case, diacritics, width,
/// numeric runs). Localized comparisons order scalars as a collation does.
internal func _foundationCompare(_ lhs: String, _ rhs: String, _ options: String.CompareOptions,
                                 localized: Bool = false) -> ComparisonResult {
  let a = _foldedScalars(lhs[...], options), b = _foldedScalars(rhs[...], options)
  let numeric = options.contains(.numeric)
  func digit(_ v: UInt32) -> Bool { return v >= 0x30 && v <= 0x39 }
  var i = 0, j = 0
  while i < a.count && j < b.count {
    if numeric && digit(a[i]) && digit(b[j]) {
      var ei = i, ej = j
      while ei < a.count && digit(a[ei]) { ei += 1 }
      while ej < b.count && digit(b[ej]) { ej += 1 }
      // Compare digit runs as numbers: strip leading zeros, then by length.
      var si = i, sj = j
      while si < ei - 1 && a[si] == 0x30 { si += 1 }
      while sj < ej - 1 && b[sj] == 0x30 { sj += 1 }
      if ei - si != ej - sj { return ei - si < ej - sj ? .orderedAscending : .orderedDescending }
      var k = 0
      while si + k < ei {
        if a[si + k] != b[sj + k] { return a[si + k] < b[sj + k] ? .orderedAscending : .orderedDescending }
        k += 1
      }
      i = ei
      j = ej
      continue
    }
    let x = a[i], y = b[j]
    if x != y {
      if localized {
        let cx = _collationClass(x), cy = _collationClass(y)
        if cx != cy { return cx < cy ? .orderedAscending : .orderedDescending }
      }
      return x < y ? .orderedAscending : .orderedDescending
    }
    i += 1
    j += 1
  }
  if a.count - i == b.count - j { return .orderedSame }
  return a.count - i < b.count - j ? .orderedAscending : .orderedDescending
}

// MARK: - searching

extension StringProtocol {
  /// Finds `target` in `hay[lo..<hi]` (Character offsets) under the
  /// options (case, diacritics, width, backwards, anchored). Both are
  /// compared as folded scalars; a match starts and ends on characters.
  internal func _foundationFind(_ target: [Character], in hay: [Character], _ options: String.CompareOptions,
                                from lo: Int, to hi: Int) -> Swift.Range<Int>? {
    if target.isEmpty || lo >= hi { return nil }
    let needle = _foldedScalars(String(target)[...], options)
    if needle.isEmpty { return nil }
    // The folded scalars of hay[lo..<hi], and where each character's start.
    var units: [UInt32] = []
    var starts: [Int] = []   // unit offset of each character in lo..<hi, then the end
    for k in lo..<hi {
      starts.append(units.count)
      units += _foldedScalars(String(hay[k])[...], options)
    }
    starts.append(units.count)
    var charAt: [Int: Int] = [:]   // unit offset of a character's start -> its index
    for (n, u) in starts.enumerated() where charAt[u] == nil { charAt[u] = n }
    func match(_ p: Int) -> Swift.Range<Int>? {
      guard p + needle.count <= units.count, let first = charAt[p], let last = charAt[p + needle.count] else { return nil }
      for k in 0..<needle.count where units[p + k] != needle[k] { return nil }
      return (lo + first)..<(lo + last)
    }
    if options.contains(.backwards) {
      if options.contains(.anchored) { return match(units.count - needle.count) }
      var p = units.count - needle.count
      while p >= 0 {
        if let r = match(p) { return r }
        p -= 1
      }
      return nil
    }
    if options.contains(.anchored) { return match(0) }
    var p = 0
    while p + needle.count <= units.count {
      if let r = match(p) { return r }
      p += 1
    }
    return nil
  }

  internal func _characterOffsets(of range: Swift.Range<Index>?) -> (Int, Int) {
    guard let r = range else { return (0, count) }
    return (distance(from: startIndex, to: r.lowerBound), distance(from: startIndex, to: r.upperBound))
  }
  internal func _indexRange(_ r: Swift.Range<Int>) -> Swift.Range<Index> {
    let lo = index(startIndex, offsetBy: r.lowerBound)
    return lo..<index(lo, offsetBy: r.count)
  }

  public func range<T: StringProtocol>(of aString: T, options mask: String.CompareOptions = [],
                                       range searchRange: Swift.Range<Index>? = nil, locale: Locale? = nil) -> Swift.Range<Index>? {
    if mask.contains(.regularExpression) {
      let whole = String(self)
      guard let re = _regex(String(aString), mask) else { return nil }
      let ns = NSRange(searchRange.map { $0.lowerBound..<$0.upperBound } ?? startIndex..<endIndex, in: self)
      var opts: NSRegularExpression.MatchingOptions = []
      if mask.contains(.anchored) { opts.insert(.anchored) }
      guard let m = re.firstMatch(in: whole, options: opts, range: ns), let r = Swift.Range(m.range, in: whole) else {
        return nil
      }
      return index(startIndex, offsetBy: whole.distance(from: whole.startIndex, to: r.lowerBound))
        ..< index(startIndex, offsetBy: whole.distance(from: whole.startIndex, to: r.upperBound))
    }
    let hay = Array(self)
    let (lo, hi) = _characterOffsets(of: searchRange)
    guard let r = _foundationFind(Array(aString), in: hay, mask, from: lo, to: hi) else { return nil }
    return _indexRange(r)
  }

  /// The pattern of a .regularExpression search (case-insensitive when
  /// asked); nil when it doesn't compile.
  internal func _regex(_ pattern: String, _ mask: String.CompareOptions) -> NSRegularExpression? {
    return try? NSRegularExpression(pattern: pattern, options: mask.contains(.caseInsensitive) ? [.caseInsensitive] : [])
  }

  @_disfavoredOverload
  public func contains<T: StringProtocol>(_ other: T) -> Bool {
    return range(of: other, options: [], range: nil, locale: nil) != nil
  }
  public func localizedCaseInsensitiveContains<T: StringProtocol>(_ other: T) -> Bool {
    return range(of: other, options: .caseInsensitive, range: nil, locale: nil) != nil
  }
  public func localizedStandardContains<T: StringProtocol>(_ string: T) -> Bool {
    return range(of: string, options: [.caseInsensitive, .diacriticInsensitive], range: nil, locale: nil) != nil
  }
  public func localizedStandardRange<T: StringProtocol>(of target: T) -> Swift.Range<Index>? {
    return range(of: target, options: [.caseInsensitive, .diacriticInsensitive], range: nil, locale: nil)
  }

  public func compare<T: StringProtocol>(_ aString: T, options mask: String.CompareOptions = [],
                                         range: Swift.Range<Index>? = nil, locale: Locale? = nil) -> ComparisonResult {
    let me = range.map { String(self[$0]) } ?? String(self)
    return _foundationCompare(me, String(aString), mask)
  }
  public func caseInsensitiveCompare<T: StringProtocol>(_ aString: T) -> ComparisonResult {
    return _foundationCompare(String(self), String(aString), .caseInsensitive)
  }
  public func localizedCompare<T: StringProtocol>(_ aString: T) -> ComparisonResult {
    return _foundationCompare(String(self), String(aString), [], localized: true)
  }
  /// (A collation's case-insensitive level ignores width as well as case.)
  public func localizedCaseInsensitiveCompare<T: StringProtocol>(_ aString: T) -> ComparisonResult {
    return _foundationCompare(String(self), String(aString), [.caseInsensitive, .widthInsensitive], localized: true)
  }
  /// As the Finder sorts: digits as numbers, case and accents ignored, and
  /// then, between strings that differ only so, lower case first and
  /// unaccented first (the collation's later levels).
  public func localizedStandardCompare<T: StringProtocol>(_ string: T) -> ComparisonResult {
    let a = String(self), b = String(string)
    let primary = _foundationCompare(a, b, [.caseInsensitive, .diacriticInsensitive, .widthInsensitive, .numeric],
                                     localized: true)
    if primary != .orderedSame { return primary }
    let accents = _foundationCompare(a, b, [.caseInsensitive, .widthInsensitive, .numeric], localized: true)
    if accents != .orderedSame { return accents }
    // lower case before upper case, character by character
    for (x, y) in zip(a, b) where x != y {
      if x.lowercased() == y.lowercased() { return x.isLowercase ? .orderedAscending : .orderedDescending }
    }
    return _foundationCompare(a, b, [.numeric])
  }

  public func folding(options: String.CompareOptions = [], locale: Locale?) -> String {
    var s = String(self)
    if options.contains(.diacriticInsensitive) { s = _stripDiacritics(s) }
    if options.contains(.caseInsensitive) {
      // full case folding ("Straße" is "strasse"), recomposed
      var t = String.UnicodeScalarView()
      for v in _foldedScalars(s[...], [.caseInsensitive, .literal]) { if let u = Unicode.Scalar(v) { t.append(u) } }
      s = _bitten_normalize(String(t), form: 0)
    }
    if options.contains(.widthInsensitive) { s = _bitten_normalize(s, form: 2) }
    return s
  }

  public func replacingOccurrences<Target: StringProtocol, Replacement: StringProtocol>(
    of target: Target, with replacement: Replacement, options: String.CompareOptions = [],
    range searchRange: Swift.Range<Index>? = nil
  ) -> String {
    if options.contains(.regularExpression) {
      // the replacement is a template ($1 is the first group)
      let whole = String(self)
      guard let re = _regex(String(target), options) else { return whole }
      let ns = NSRange(searchRange.map { $0.lowerBound..<$0.upperBound } ?? startIndex..<endIndex, in: self)
      var opts: NSRegularExpression.MatchingOptions = []
      if options.contains(.anchored) { opts.insert(.anchored) }
      return re.stringByReplacingMatches(in: whole, options: opts, range: ns, withTemplate: String(replacement))
    }
    let hay = Array(self)
    let needle = Array(target)
    var (lo, hi) = _characterOffsets(of: searchRange)
    if needle.isEmpty { return String(self) }
    var out = String(hay[0..<lo])
    let opts = options.subtracting(.backwards)
    while let r = _foundationFind(needle, in: hay, opts, from: lo, to: hi) {
      out += String(hay[lo..<r.lowerBound])
      out += String(replacement)
      lo = r.upperBound
      if options.contains(.anchored) { break }
    }
    out += String(hay[lo..<hay.count])
    return out
  }

  public func components<T: StringProtocol>(separatedBy separator: T) -> [String] {
    let hay = Array(self)
    let needle = Array(separator)
    var out: [String] = []
    var start = 0
    while let r = _foundationFind(needle, in: hay, [], from: start, to: hay.count) {
      out.append(String(hay[start..<r.lowerBound]))
      start = r.upperBound
    }
    out.append(String(hay[start..<hay.count]))
    return out
  }

  public func components(separatedBy separator: CharacterSet) -> [String] {
    var out: [String] = []
    var current = String.UnicodeScalarView()
    for s in unicodeScalars {
      if separator.contains(s) {
        out.append(String(current))
        current = String.UnicodeScalarView()
      } else {
        current.append(s)
      }
    }
    out.append(String(current))
    return out
  }

  public func trimmingCharacters(in set: CharacterSet) -> String {
    let scalars = Array(unicodeScalars)
    var lo = 0, hi = scalars.count
    while lo < hi && set.contains(scalars[lo]) { lo += 1 }
    while hi > lo && set.contains(scalars[hi - 1]) { hi -= 1 }
    var view = String.UnicodeScalarView()
    view.append(contentsOf: scalars[lo..<hi])
    return String(view)
  }

  public func rangeOfCharacter(from aSet: CharacterSet, options mask: String.CompareOptions = [],
                               range aRange: Swift.Range<Index>? = nil) -> Swift.Range<Index>? {
    let view = unicodeScalars
    let lo = aRange?.lowerBound ?? view.startIndex
    let hi = aRange?.upperBound ?? view.endIndex
    if mask.contains(.backwards) {
      var i = hi
      while i > lo {
        let p = view.index(before: i)
        if aSet.contains(view[p]) { return p..<i }
        if mask.contains(.anchored) { return nil }
        i = p
      }
      return nil
    }
    var i = lo
    while i < hi {
      let n = view.index(after: i)
      if aSet.contains(view[i]) { return i..<n }
      if mask.contains(.anchored) { return nil }
      i = n
    }
    return nil
  }

  public func addingPercentEncoding(withAllowedCharacters allowedCharacters: CharacterSet) -> String? {
    let hex: [UInt8] = Array("0123456789ABCDEF".utf8)
    var out: [UInt8] = []
    for s in unicodeScalars {
      // only ASCII characters can stay as they are, as in Apple's
      if s.isASCII && allowedCharacters.contains(s) {
        out.append(contentsOf: String(s).utf8)
      } else {
        for b in String(s).utf8 {
          out.append(37)
          out.append(hex[Int(b >> 4)])
          out.append(hex[Int(b & 15)])
        }
      }
    }
    return String(decoding: out, as: UTF8.self)
  }

  public var removingPercentEncoding: String? {
    let bytes = Array(utf8)
    var out: [UInt8] = []
    var i = 0
    func hexValue(_ b: UInt8) -> UInt8? {
      switch b {
      case 48...57: return b - 48
      case 65...70: return b - 55
      case 97...102: return b - 87
      default: return nil
      }
    }
    while i < bytes.count {
      if bytes[i] == 37 {
        guard i + 2 < bytes.count, let h = hexValue(bytes[i + 1]), let l = hexValue(bytes[i + 2]) else { return nil }
        out.append(h << 4 | l)
        i += 3
      } else {
        out.append(bytes[i])
        i += 1
      }
    }
    let s = String(decoding: out, as: UTF8.self)
    return Array(s.utf8) == out ? s : nil // nil when the bytes are not valid UTF-8
  }

  // Unicode normalization forms (NFC, NFD, NFKC, NFKD).
  public var precomposedStringWithCanonicalMapping: String { return _bitten_normalize(String(self), form: 0) }
  public var decomposedStringWithCanonicalMapping: String { return _bitten_normalize(String(self), form: 1) }
  public var precomposedStringWithCompatibilityMapping: String { return _bitten_normalize(String(self), form: 2) }
  public var decomposedStringWithCompatibilityMapping: String { return _bitten_normalize(String(self), form: 3) }

  /// Cut or padded with repeats of `padString` (from `padIndex` of it) to
  /// `newLength` characters.
  public func padding<T: StringProtocol>(toLength newLength: Int, withPad padString: T, startingAt padIndex: Int) -> String {
    let chars = Array(self)
    if newLength <= chars.count { return String(chars[0..<Swift.max(newLength, 0)]) }
    let pad = Array(padString)
    precondition(!pad.isEmpty && padIndex >= 0 && padIndex < pad.count, "invalid pad")
    var out = String(self)
    var k = padIndex
    for _ in chars.count..<newLength {
      out.append(pad[k])
      k = (k + 1) % pad.count
    }
    return out
  }

  /// Each line (without its terminator), until `stop` is set.
  public func enumerateLines(invoking body: @escaping (_ line: String, _ stop: inout Bool) -> Void) {
    var stop = false
    var line = ""
    var pendingCR = false
    for c in self {
      if c == "\r\n" || c == "\n" || c == "\r" || c == "\u{2028}" || c == "\u{2029}" || c == "\u{85}" {
        body(line, &stop)
        if stop { return }
        line = ""
        pendingCR = false
      } else {
        line.append(c)
      }
    }
    _ = pendingCR
    if !line.isEmpty { body(line, &stop) }
  }

  public var capitalized: String {
    var out = ""
    var atWordStart = true
    let separators = CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters)
    for c in self {
      // (an apostrophe is inside a word: "o'neil" -> "O'neil")
      if let first = c.unicodeScalars.first, separators.contains(first), first != "'", first != "\u{2019}" {
        out.append(c)
        atWordStart = true
      } else {
        // a word's first letter in title case ("ǆ" -> "ǅ", not "Ǆ")
        if atWordStart, let first = c.unicodeScalars.first {
          out += first.properties.titlecaseMapping
          for s in c.unicodeScalars.dropFirst() { out += s.properties.lowercaseMapping }
        } else {
          out += c.lowercased()
        }
        atWordStart = false
      }
    }
    return out
  }
  public var localizedCapitalized: String { return capitalized }
  public var localizedLowercase: String { return lowercased(with: Locale.current) }
  public var localizedUppercase: String { return uppercased(with: Locale.current) }

  /// Case mapping with a locale's special rules: Turkish and Azerbaijani
  /// dotted and dotless i; other locales map as the plain functions do.
  public func uppercased(with locale: Locale?) -> String {
    guard String._dottedILocale(locale) else { return uppercased() }
    var out = ""
    for ch in self {
      if ch == "i" { out += "\u{130}" } else { out += String(ch).uppercased() }
    }
    return out
  }
  public func lowercased(with locale: Locale?) -> String {
    guard String._dottedILocale(locale) else { return lowercased() }
    var out = ""
    for ch in self {
      if ch == "I" { out += "\u{131}" } else if ch == "\u{130}" { out += "i" } else { out += String(ch).lowercased() }
    }
    return out
  }
  public func capitalized(with locale: Locale?) -> String {
    guard String._dottedILocale(locale) else { return capitalized }
    var out = ""
    var atWordStart = true
    let separators = CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters)
    for c in self {
      if let first = c.unicodeScalars.first, separators.contains(first) {
        out.append(c)
        atWordStart = true
      } else {
        out += atWordStart ? String(c).uppercased(with: locale) : String(c).lowercased(with: locale)
        atWordStart = false
      }
    }
    return out
  }

  /// The longest common prefix of self and other, compared by character
  /// (case- and diacritic-insensitively when the options say so).
  public func commonPrefix<T: StringProtocol>(with other: T, options: String.CompareOptions = []) -> String {
    var out = ""
    var a = self.makeIterator(), b = other.makeIterator()
    while let x = a.next(), let y = b.next() {
      let same = options.isEmpty ? x == y : String(x).compare(String(y), options: options) == .orderedSame
      guard same else { break }
      out.append(x)
    }
    return out
  }
}

// MARK: - objects as C variadic arguments (%@)

extension NSObject: CVarArg {
  public var _cVarArgEncoding: [Int] {
    // Kept alive by the autorelease pool, as the callee only borrows it.
    return [Int(bitPattern: Unmanaged.passRetained(self).autorelease().toOpaque())]
  }
}
extension String: CVarArg {
  public var _cVarArgEncoding: [Int] { return (self as NSString)._cVarArgEncoding }
}
extension Substring: CVarArg {
  public var _cVarArgEncoding: [Int] { return String(self)._cVarArgEncoding }
}

extension String {
  internal static func _dottedILocale(_ locale: Locale?) -> Bool {
    guard let id = locale?.identifier else { return false }
    let lang = id.split(whereSeparator: { $0 == "_" || $0 == "-" }).first.map(String.init) ?? id
    return lang == "tr" || lang == "az"
  }
}

// MARK: - lines, replacing ranges and transforms

extension StringProtocol where Index == String.Index {
  /// The range of whole lines (each with its terminator) the range touches.
  public func lineRange<R: RangeExpression>(for range: R) -> Range<Index> where R.Bound == Index {
    return _bitten_lineRange(range.relative(to: self), paragraphs: false)
  }
  /// As lineRange(for:), with only paragraph separators ending a line.
  public func paragraphRange<R: RangeExpression>(for range: R) -> Range<Index> where R.Bound == Index {
    return _bitten_lineRange(range.relative(to: self), paragraphs: true)
  }
  internal func _bitten_lineRange(_ r: Range<Index>, paragraphs: Bool) -> Range<Index> {
    func ends(_ c: Character) -> Bool {
      switch c {
      case "\n", "\r", "\r\n", "\u{85}", "\u{2029}": return true
      case "\u{2028}": return !paragraphs
      default: return false
      }
    }
    var start = r.lowerBound
    while start > startIndex {
      let before = index(before: start)
      if ends(self[before]) { break }
      start = before
    }
    var end = r.upperBound
    // a range ending just after a terminator ends that line
    if end > r.lowerBound, ends(self[index(before: end)]) { return start..<end }
    while end < endIndex {
      let c = self[end]
      end = index(after: end)
      if ends(c) { break }
    }
    return start..<end
  }
  public func replacingCharacters<T: StringProtocol, R: RangeExpression>(in range: R, with replacement: T) -> String
    where R.Bound == Index {
    var s = String(self)
    s.replaceSubrange(range.relative(to: self), with: String(replacement))
    return s
  }
}

/// A transform applyingTransform(_:reverse:) knows by name (ICU's).
public struct StringTransform: Equatable, Hashable, RawRepresentable, Sendable {
  public let rawValue: String
  public init(_ rawValue: String) { self.rawValue = rawValue }
  public init(rawValue: String) { self.rawValue = rawValue }
  public static let toLatin = StringTransform("Any-Latin")
  public static let latinToKatakana = StringTransform("Latin-Katakana")
  public static let latinToHiragana = StringTransform("Latin-Hiragana")
  public static let hiraganaToKatakana = StringTransform("Hiragana-Katakana")
  public static let mandarinToLatin = StringTransform("Mandarin-Latin")
  public static let latinToHangul = StringTransform("Latin-Hangul")
  public static let latinToArabic = StringTransform("Latin-Arabic")
  public static let latinToHebrew = StringTransform("Latin-Hebrew")
  public static let latinToThai = StringTransform("Latin-Thai")
  public static let latinToCyrillic = StringTransform("Latin-Cyrillic")
  public static let latinToGreek = StringTransform("Latin-Greek")
  public static let toXMLHex = StringTransform("Any-Hex/XML")
  public static let toUnicodeName = StringTransform("Any-Name")
  public static let fullwidthToHalfwidth = StringTransform("Fullwidth-Halfwidth")
  public static let stripCombiningMarks = StringTransform("NFD; [:Mn:] Remove; NFC")
  public static let stripDiacritics = StringTransform("NFD; [:Nonspacing Mark:] Remove; NFC")
}

extension StringProtocol {
  public func cString(using encoding: String.Encoding) -> [CChar]? {
    guard let data = self.data(using: encoding) else { return nil }
    var out = data.map { CChar(bitPattern: $0) }
    switch encoding {
    case .utf16, .utf16BigEndian, .utf16LittleEndian:
      out.append(0); out.append(0)
    case .utf32, .utf32BigEndian, .utf32LittleEndian:
      out.append(0); out.append(0); out.append(0); out.append(0)
    default:
      out.append(0)
    }
    return out
  }

  /// The string transformed; nil for a transform this Foundation does not
  /// have (as Foundation answers when a transform fails). Marks stripped,
  /// full and half width both ways, Cyrillic to Latin (ICU's scheme).
  public func applyingTransform(_ transform: StringTransform, reverse: Bool) -> String? {
    let s = String(self)
    switch transform {
    case .stripCombiningMarks, .stripDiacritics:
      guard !reverse else { return nil }
      var scalars = String.UnicodeScalarView()
      for u in s.decomposedStringWithCanonicalMapping.unicodeScalars where u.properties.generalCategory != .nonspacingMark {
        scalars.append(u)
      }
      return String(scalars).precomposedStringWithCanonicalMapping
    case .fullwidthToHalfwidth:
      var scalars = String.UnicodeScalarView()
      for u in s.unicodeScalars {
        let v = u.value
        if !reverse {
          if v >= 0xFF01 && v <= 0xFF5E { scalars.append(Unicode.Scalar(v - 0xFEE0)!) }
          else if v == 0x3000 { scalars.append(" ") }
          else { scalars.append(u) }
        } else {
          if v >= 0x21 && v <= 0x7E { scalars.append(Unicode.Scalar(v + 0xFEE0)!) }
          else if v == 0x20 { scalars.append("\u{3000}") }
          else { scalars.append(u) }
        }
      }
      return String(scalars)
    case .toLatin where !reverse:
      return _bitten_cyrillicToLatin(s)
    default:
      return nil
    }
  }
}

/// ICU's Cyrillic-Latin (ISO 9) letters; other characters are left as they are.
internal func _bitten_cyrillicToLatin(_ s: String) -> String {
  let lower: [Character: String] = [
    "а": "a", "б": "b", "в": "v", "г": "g", "д": "d", "е": "e", "ё": "ë", "ж": "ž", "з": "z", "и": "i", "й": "j",
    "к": "k", "л": "l", "м": "m", "н": "n", "о": "o", "п": "p", "р": "r", "с": "s", "т": "t", "у": "u", "ф": "f",
    "х": "h", "ц": "c", "ч": "č", "ш": "š", "щ": "ŝ", "ъ": "ʺ", "ы": "y", "ь": "ʹ", "э": "è", "ю": "û", "я": "â",
    "і": "ì", "ї": "ï", "є": "ê", "ґ": "g̀", "ў": "ŭ",
  ]
  var out = ""
  for c in s {
    if let l = lower[c] { out += l; continue }
    let low = Character(String(c).lowercased())
    if low != c, let l = lower[low] {
      out += l.prefix(1).uppercased() + l.dropFirst()
      continue
    }
    out.append(c)
  }
  return out
}

/// -[NSString precomposedStringWithCanonicalMapping] and its three siblings
/// (NSClassicExtras.m): the caller frees the result.
@_cdecl("_bn_normalize")
public func _bnNormalize(_ s: UnsafePointer<CChar>, _ form: Int32) -> UnsafeMutablePointer<CChar>? {
  return strdup(_bitten_normalize(String(cString: s), form: Int(form)))
}

public func NSLog(_ format: String, _ args: CVarArg...) {
  withVaList(args) { NSLogv(format, $0) }
}
