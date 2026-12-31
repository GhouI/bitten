// Parts of String that programs reach through inlined code or ask for by
// name: decoding from any encoding, indices moved between strings, a
// scalar's own UTF-16, normalized bytes, and grapheme breaking by hand.

extension String {
  public mutating func append(contentsOf newElements: Substring) { append(newElements._string) }

  /// A string from code units of any encoding; nil when some are broken
  /// and may not be repaired.
  @usableFromInline @inline(never)
  internal static func _fromCodeUnits<Input: Collection, Encoding: Unicode.Encoding>(
    _ input: Input, encoding: Encoding.Type, repair: Bool
  ) -> (String, repairsMade: Bool)? where Input.Element == Encoding.CodeUnit {
    var broken = false
    let width = Encoding.CodeUnit.bitWidth
    if Encoding.self == Unicode.ASCII.self {
      broken = input.contains { $0 >= 0x80 }
      if broken && !repair { return nil }
      if broken {
        return (String(decoding: input.map { $0 >= 0x80 ? UInt16(0xFFFD) : UInt16(truncatingIfNeeded: $0) }, as: Unicode.UTF16.self), true)
      }
    } else if width == 8 {
      var bytes: [UInt8] = []
      bytes.reserveCapacity(input.count)
      for u in input { bytes.append(UInt8(truncatingIfNeeded: u)) }
      let made = bytes.withUnsafeBufferPointer { String._fromUTF8Repairing($0) }
      return made.repairsMade && !repair ? nil : (made.result, repairsMade: made.repairsMade)
    } else if width == 16 {
      var high = false
      for u in input {
        let trail = u >= 0xDC00 && u <= 0xDFFF
        if trail != high { broken = true; break }
        high = u >= 0xD800 && u <= 0xDBFF
      }
      if high { broken = true }
    } else {
      broken = input.contains { ($0 >= 0xD800 && $0 <= 0xDFFF) || $0 > 0x10FFFF }
    }
    if broken && !repair { return nil }
    return (String(decoding: input, as: encoding), repairsMade: broken)
  }
  /// The valid code units as a string, or nil.
  @usableFromInline
  internal static func _validate<Encoding: Unicode.Encoding>(
    _ input: UnsafeBufferPointer<Encoding.CodeUnit>, as encoding: Encoding.Type
  ) -> String? {
    return _fromCodeUnits(input, encoding: encoding, repair: false)?.0
  }
  public init?<Encoding: Unicode.Encoding, S: Sequence>(validating codeUnits: S, as encoding: Encoding.Type)
  where Encoding.CodeUnit == S.Element {
    guard let made = String._fromCodeUnits(Array(codeUnits), encoding: encoding, repair: false) else { return nil }
    self = made.0
  }
  /// UTF-8 its caller has checked.
  @usableFromInline
  internal static func _uncheckedFromUTF8(_ input: UnsafeBufferPointer<UInt8>, asciiPreScanResult: Bool) -> String {
    return String._fromUTF8Repairing(input).result
  }

  /// The start of the character an index is in.
  public func _index(roundingDown i: Index) -> Index {
    let n = _guts.count
    _precondition(i._encodedOffset <= n, "String index is out of bounds")
    return Index(_byteAt: _guts.characterAlign(i._encodedOffset, start: 0, end: n))
  }
  public func _withNFCCodeUnits(_ f: (UInt8) throws -> Void) rethrows {
    var units: [UInt8] = []
    _guts.withFastUTF8 { _withNFC($0) { units = Array($0) } }
    for u in units { try f(u) }
  }
}
extension Substring {
  public func _index(roundingDown i: Index) -> Index {
    _precondition(i._encodedOffset >= _lo && i._encodedOffset <= _hi, "Substring index is out of bounds")
    return Index(_byteAt: _wholeGuts.characterAlign(i._encodedOffset, start: _lo, end: _hi))
  }
  public __consuming func filter(_ isIncluded: (Element) throws -> Bool) rethrows -> String {
    var kept = ""
    for c in self where try isIncluded(c) { kept.append(c) }
    return kept
  }
}

// ---- zero-terminated text in any encoding -----------------------------------------------------

extension String {
  public init<Encoding: Unicode.Encoding>(decodingCString nullTerminatedCodeUnits: UnsafePointer<Encoding.CodeUnit>,
                                          as sourceEncoding: Encoding.Type) {
    var n = 0
    while nullTerminatedCodeUnits[n] != 0 { n += 1 }
    self.init(decoding: UnsafeBufferPointer(start: nullTerminatedCodeUnits, count: n), as: sourceEncoding)
  }
}
extension Substring {
  public init<C: Collection, Encoding: Unicode.Encoding>(decoding codeUnits: C, as sourceEncoding: Encoding.Type)
  where C.Element == Encoding.CodeUnit {
    self.init(String(decoding: codeUnits, as: sourceEncoding))
  }
  public init<Encoding: Unicode.Encoding>(decodingCString nullTerminatedCodeUnits: UnsafePointer<Encoding.CodeUnit>,
                                          as sourceEncoding: Encoding.Type) {
    self.init(String(decodingCString: nullTerminatedCodeUnits, as: sourceEncoding))
  }
}
extension StringProtocol {
  /// The text's code units and a zero, for as long as `body` runs. What
  /// ASCII has no code for becomes its substitute character.
  public func withCString<Result, Encoding: Unicode.Encoding>(
    encodedAs targetEncoding: Encoding.Type, _ body: (UnsafePointer<Encoding.CodeUnit>) throws -> Result
  ) rethrows -> Result {
    var units: [Encoding.CodeUnit] = []
    if Encoding.self == Unicode.ASCII.self {
      for u in unicodeScalars { units.append(u.value < 0x80 ? Encoding.CodeUnit(truncatingIfNeeded: u.value) : 0x1A) }
    } else if Encoding.CodeUnit.bitWidth == 8 {
      for u in utf8 { units.append(Encoding.CodeUnit(truncatingIfNeeded: u)) }
    } else if Encoding.CodeUnit.bitWidth == 16 {
      for u in utf16 { units.append(Encoding.CodeUnit(truncatingIfNeeded: u)) }
    } else {
      for u in unicodeScalars { units.append(Encoding.CodeUnit(truncatingIfNeeded: u.value)) }
    }
    units.append(0)
    return try units.withUnsafeBufferPointer { try body($0.baseAddress!) }
  }
}

// ---- positions of one string in another ------------------------------------------------------

extension String.Index {
  /// The same position, when a character of the target starts there.
  public init?(_ sourcePosition: String.Index, within target: String) {
    self.init(sourcePosition, within: target[...])
  }
  public init?<S: StringProtocol>(_ sourcePosition: String.Index, within target: S) {
    let whole = Substring(target)
    guard sourcePosition >= whole.startIndex, sourcePosition <= whole.endIndex, sourcePosition.transcodedOffset == 0,
          whole._index(roundingDown: sourcePosition)._encodedOffset == sourcePosition._encodedOffset else { return nil }
    self = whole._index(roundingDown: sourcePosition)
  }

  public init?(_ sourcePosition: String.Index, within unicodeScalars: String.UnicodeScalarView) {
    guard let i = sourcePosition.samePosition(in: unicodeScalars) else { return nil }
    self = i
  }
  public init?(_ sourcePosition: String.Index, within utf16: String.UTF16View) {
    guard let i = sourcePosition.samePosition(in: utf16) else { return nil }
    self = i
  }
  public init?(_ sourcePosition: String.Index, within utf8: String.UTF8View) {
    guard let i = sourcePosition.samePosition(in: utf8) else { return nil }
    self = i
  }
}

// ---- a scalar's code units ---------------------------------------------------------------------

extension Unicode.Scalar {
  @frozen public struct UTF16View: Sendable {
    @usableFromInline internal var value: Unicode.Scalar
    @inlinable internal init(value: Unicode.Scalar) { self.value = value }
  }
  @inlinable public var utf16: UTF16View { return UTF16View(value: self) }
}
extension Unicode.Scalar.UTF16View: RandomAccessCollection {
  public typealias Indices = Range<Int>
  @inlinable public var startIndex: Int { return 0 }
  @inlinable public var endIndex: Int { return value.value < 0x10000 ? 1 : 2 }
  @inlinable public subscript(position: Int) -> UInt16 {
    if endIndex == 1 { return UInt16(truncatingIfNeeded: value.value) }
    let v = value.value - 0x10000
    return UInt16(truncatingIfNeeded: position == 0 ? 0xD800 + (v &>> 10) : 0xDC00 + (v & 0x3FF))
  }
}

/// The scalar that starts at a byte of valid UTF-8.
@inlinable
internal func _decodeScalar(_ utf8: UnsafeBufferPointer<UInt8>, startingAt i: Int) -> (Unicode.Scalar, scalarLength: Int) {
  let first = UInt32(utf8[i])
  if first < 0x80 { return (Unicode.Scalar(_value: first), 1) }
  let length = first < 0xE0 ? 2 : first < 0xF0 ? 3 : 4
  var v = first & (0x7F &>> UInt32(truncatingIfNeeded: length))
  for k in 1..<length { v = (v &<< 6) | UInt32(utf8[i + k] & 0x3F) }
  return (Unicode.Scalar(_value: v), length)
}

// ---- grapheme breaking by hand -----------------------------------------------------------------

extension Unicode {
  /// Finds the ends of characters in text that comes a scalar at a time.
  public struct _CharacterRecognizer: Sendable {
    internal var _state: _GraphemeState
    /// As if a line feed had come before: there is a break before anything.
    public init() { _state = _GraphemeState(first: _GraphemeBreak.lf) }
    public init(first: Unicode.Scalar) { _state = _GraphemeState(first: _graphemeProperties(first.value)) }
    /// Whether there is a break between two scalars; nil when that depends
    /// on what comes before them.
    public static func quickBreak(between scalar1: Unicode.Scalar, and scalar2: Unicode.Scalar) -> Bool? {
      let a = _graphemeProperties(scalar1.value), b = _graphemeProperties(scalar2.value)
      if _isCertainBoundary(a, b) { return true }
      if a == _GraphemeBreak.cr && b == _GraphemeBreak.lf { return false }
      return nil
    }
    public mutating func hasBreak(before next: Unicode.Scalar) -> Bool {
      let p = _graphemeProperties(next.value)
      let result = _state.breaks(before: p)
      _state = result ? _GraphemeState(first: p) : _state.noting(p)
      return result
    }
    /// The first scalar at or after `start` with a break before it.
    public mutating func _firstBreak(inUncheckedUnsafeUTF8Buffer buffer: UnsafeBufferPointer<UInt8>, startingAt start: Int = 0) -> Range<Int>? {
      var i = start
      while i < buffer.count {
        let (s, n) = _decodeScalar(buffer, startingAt: i)
        if hasBreak(before: s) { return i..<(i + n) }
        i += n
      }
      return nil
    }
  }
}
extension Unicode._CharacterRecognizer: Equatable {
  public static func == (a: Unicode._CharacterRecognizer, b: Unicode._CharacterRecognizer) -> Bool {
    let x = a._state, y = b._state
    return x.prev == y.prev && x.pictState == y.pictState && x.incbState == y.incbState && x.riCount & 1 == y.riCount & 1
  }
}
extension _GraphemeState {
  internal func noting(_ p: UInt8) -> _GraphemeState {
    var next = self
    next.note(p)
    return next
  }
}

// ---- any two kinds of string ---------------------------------------------------------------------

extension StringProtocol {
  @inlinable public static func == <RHS: StringProtocol>(lhs: Self, rhs: RHS) -> Bool { return lhs._ephemeralString == rhs._ephemeralString }
  @inlinable public static func != <RHS: StringProtocol>(lhs: Self, rhs: RHS) -> Bool { return !(lhs == rhs) }
  @inlinable public static func < <RHS: StringProtocol>(lhs: Self, rhs: RHS) -> Bool { return lhs._ephemeralString < rhs._ephemeralString }
  @inlinable public static func > <RHS: StringProtocol>(lhs: Self, rhs: RHS) -> Bool { return rhs < lhs }
  @inlinable public static func <= <RHS: StringProtocol>(lhs: Self, rhs: RHS) -> Bool { return !(rhs < lhs) }
  @inlinable public static func >= <RHS: StringProtocol>(lhs: Self, rhs: RHS) -> Bool { return !(lhs < rhs) }
  /// The text as a String, for passing on at once.
  public var _ephemeralString: String { return String(self) }
  public func hash(into hasher: inout Hasher) { _ephemeralString.hash(into: &hasher) }
  @inlinable public func hasPrefix<Prefix: StringProtocol>(_ prefix: Prefix) -> Bool { return starts(with: prefix) }
  @inlinable public func hasSuffix<Suffix: StringProtocol>(_ suffix: Suffix) -> Bool { return reversed().starts(with: suffix.reversed()) }

  public func _toUTF16Offset(_ i: Index) -> Int { return utf16.distance(from: utf16.startIndex, to: i) }
  public func _toUTF16Index(_ offset: Int) -> Index { return utf16.index(utf16.startIndex, offsetBy: offset) }
  public func _toUTF16Offsets(_ indices: Range<Index>) -> Range<Int> {
    return _toUTF16Offset(indices.lowerBound)..<_toUTF16Offset(indices.upperBound)
  }
  public func _toUTF16Indices(_ range: Range<Int>) -> Range<Index> {
    return _toUTF16Index(range.lowerBound)..<_toUTF16Index(range.upperBound)
  }
}
