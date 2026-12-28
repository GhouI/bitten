// Swift's Regex: regex literals and Regex(_:) parsed into a tree and run by
// a backtracking matcher over Characters (grapheme clusters, as Swift's
// default semantics). The syntax: literals and escapes, ., character
// classes with ranges and negation, \d \w \s \h \v \b \B (and capitals),
// anchors ^ $ \A \z \Z, groups (capturing, (?:), named (?<n>)), (?i) and
// (?-i), alternation, greedy, lazy (?) and possessive (+) quantifiers *,
// +, ?, {n}, {n,}, {n,m}.
//
// A regex's Output is decided by the compiler (Substring, or a tuple of the
// whole match and each capture, a capture under ?, * or | being optional).
// Matches build it from the tuple type's own elements: Substrings, values
// captured components make (a number format style's Double), or optionals
// of either, each at the offset the type gives it.

public protocol RegexComponent<RegexOutput> {
  associatedtype RegexOutput
  var regex: Regex<RegexOutput> { get }
}

/// The parsed pattern every Regex shares, whatever its Output type.
internal final class _RProgram: @unchecked Sendable {
  let root: _RNode
  let captures: Int
  /// For regexes whose Output is a value made from the match (a parsed
  /// number...): nil rejects the match.
  let transform: ((Substring) -> Any?)?
  /// Captures whose value is made from their text (a capture of a regex
  /// component with an Output of its own, such as a parsed number), by
  /// capture number.
  let captureTransforms: [Int: (Substring) -> Any?]
  /// The capture number of each Reference's group, by its tag.
  lazy var tagIndices: [Int: Int] = {
    var out: [Int: Int] = [:]
    func walk(_ n: _RNode) {
      switch n {
      case let .tagged(inner, tag):
        if case let .group(_, capture?) = inner { out[tag] = capture }
        walk(inner)
      case let .sequence(items), let .alternation(items): items.forEach(walk)
      case let .group(inner, _), let .quantified(inner, _, _, _), let .caseInsensitive(inner, _), let .lookahead(inner, _):
        walk(inner)
      default: break
      }
    }
    walk(root)
    return out
  }()
  init(_ root: _RNode, captures: Int, transform: ((Substring) -> Any?)? = nil,
       captureTransforms: [Int: (Substring) -> Any?] = [:]) {
    self.root = root
    self.captures = captures
    self.transform = transform
    self.captureTransforms = captureTransforms
  }
  /// The capture transforms with their numbers moved up by `by`.
  func transforms(movedBy by: Int) -> [Int: (Substring) -> Any?] {
    var out: [Int: (Substring) -> Any?] = [:]
    for (k, v) in captureTransforms { out[k + by] = v }
    return out
  }
}
internal func _merged(_ a: [Int: (Substring) -> Any?], _ b: [Int: (Substring) -> Any?]) -> [Int: (Substring) -> Any?] {
  return a.merging(b) { x, _ in x }
}

public struct Regex<Output>: RegexComponent, @unchecked Sendable {
  internal let _program: _RProgram

  internal init(_program: _RProgram) { self._program = _program }

  /// What regex literals compile to: the literal's source text, its
  /// delimiters (/.../, #/.../#, ##/.../##) included.
  public init(_regexString literal: String, version: Int) {
    let pattern = Self._stripDelimiters(literal)
    do {
      var p = _RParser(pattern)
      let root = try p.parse()
      _program = _RProgram(root, captures: p.captureCount)
    } catch {
      fatalError("Regex: \(error) in /\(pattern)/")
    }
  }
  public init(_regexString pattern: String) { self.init(_regexString: pattern, version: 1) }

  /// A regex whose match becomes a value (Foundation's format styles as
  /// regex components): the pattern finds the text, `transform` makes the
  /// Output or rejects the match.
  public init(_bittenPattern pattern: String, transform: @escaping (Substring) -> Output?) {
    var p = _RParser(pattern)
    let root = (try? p.parse()) ?? .empty
    _program = _RProgram(root, captures: p.captureCount, transform: { transform($0) })
  }

  internal static func _stripDelimiters(_ literal: String) -> String {
    var s = Substring(literal)
    var hashes = 0
    while s.first == "#" { s.removeFirst(); hashes += 1 }
    guard s.first == "/" else { return literal }
    s.removeFirst()
    var trailing = 0
    while trailing < hashes, s.last == "#" { s.removeLast(); trailing += 1 }
    guard trailing == hashes, s.last == "/" else { return literal }
    s.removeLast()
    return String(s)
  }

  internal init(_parsing pattern: String) throws {
    var p = _RParser(pattern)
    let root = try p.parse()
    _program = _RProgram(root, captures: p.captureCount)
  }
  /// A pattern known at run time, with the Output the caller expects.
  public init(_ pattern: String, as: Output.Type) throws { try self.init(_parsing: pattern) }

  public var regex: Regex<Output> { return self }

  @dynamicMemberLookup
  public struct Match {
    public let range: Range<String.Index>
    public let output: Output
    internal let _input: Substring
    internal let _captures: [Range<String.Index>?]
    internal var _tags: [Int: Int] = [:]
    internal var _values: [Int: Any] = [:]

    /// A RegexBuilder Reference's value (its capture's text or the value
    /// its transform made).
    public func _bittenReferenced(_ tag: Int) -> Any? {
      guard let n = _tags[tag], n - 1 < _captures.count, let r = _captures[n - 1] else { return nil }
      return _values[n] ?? _input[r]
    }

    public subscript<T>(dynamicMember keyPath: KeyPath<Output, T>) -> T { return output[keyPath: keyPath] }
    /// `match.0` whatever the Output (Swift's trick: a key path into a
    /// tuple of the output).
    @_disfavoredOverload
    public subscript(dynamicMember keyPath: KeyPath<(Output, _doNotUse: ()), Output>) -> Output { return output }
    /// The whole match's text.
    public var _matchedText: Substring { return _input[range] }
  }

  public func wholeMatch(in s: Substring) throws -> Match? { return _search(s, whole: true, from: 0, anywhere: false) }
  public func wholeMatch(in s: String) throws -> Match? { return try wholeMatch(in: s[...]) }
  public func firstMatch(in s: Substring) throws -> Match? { return _search(s, whole: false, from: 0, anywhere: true) }
  public func firstMatch(in s: String) throws -> Match? { return try firstMatch(in: s[...]) }
  public func prefixMatch(in s: Substring) throws -> Match? { return _search(s, whole: false, from: 0, anywhere: false) }
  public func prefixMatch(in s: String) throws -> Match? { return try prefixMatch(in: s[...]) }

  public func ignoresCase(_ on: Bool = true) -> Regex<Output> {
    return Regex(_program: _RProgram(.caseInsensitive(_program.root, on), captures: _program.captures,
                                     transform: _program.transform, captureTransforms: _program.captureTransforms))
  }

  internal func _search(_ s: Substring, whole: Bool, from: Int, anywhere: Bool) -> Match? {
    let chars = Array(s)
    var indices: [String.Index] = []
    indices.reserveCapacity(chars.count + 1)
    var idx = s.startIndex
    for _ in chars {
      indices.append(idx)
      idx = s.index(after: idx)
    }
    indices.append(s.endIndex)
    let matcher = _RMatcher(chars, captures: _program.captures)
    matcher.tags = _program.tagIndices
    var start = from
    while start <= chars.count {
      if let end = matcher.match(_program.root, at: start, whole: whole) {
        let caps = matcher.caps.dropFirst().map { r in r.map { indices[$0.lowerBound]..<indices[$0.upperBound] } }
        let range = indices[start]..<indices[end]
        if let transform = _program.transform {
          if let value = transform(s[range]) as? Output {
            return Match(range: range, output: value, _input: s, _captures: caps)
          }
        } else {
          // Captures that make a value: a capture whose transform finds no
          // value (text a number style can't parse) fails the match.
          var values: [Int: Any] = [:]
          var ok = true
          for (n, t) in _program.captureTransforms where n - 1 < caps.count {
            guard let r = caps[n - 1] else { continue }
            if let v = t(s[r]) { values[n] = v } else { ok = false; break }
          }
          if ok {
            var m = Match(range: range, output: Self._output(s, range, caps, values), _input: s, _captures: caps)
            m._tags = _program.tagIndices
            m._values = values
            return m
          }
        }
      }
      if !anywhere { break }
      start += 1
    }
    return nil
  }

  internal func _all(_ s: Substring) -> [Match] {
    var out: [Match] = []
    var from = 0
    let count = s.count
    while from <= count, let m = _search(s, whole: false, from: from, anywhere: true) {
      out.append(m)
      let lower = s.distance(from: s.startIndex, to: m.range.lowerBound)
      let upper = s.distance(from: s.startIndex, to: m.range.upperBound)
      from = upper > lower ? upper : upper + 1
    }
    return out
  }

  /// The Output value: Substring, or a tuple of the match and its captures
  /// (each written as its element's type: a Substring, a value a capture
  /// made, or an optional of either).
  internal static func _output(_ s: Substring, _ range: Range<String.Index>, _ caps: [Range<String.Index>?],
                               _ values: [Int: Any] = [:]) -> Output {
    if Output.self == Substring.self { return unsafeBitCast(s[range], to: Output.self) }
    if Output.self == AnyRegexOutput.self {
      let any = AnyRegexOutput(_elements: [s[range]] + caps.map { r in r.map { s[$0] } })
      return unsafeBitCast(any, to: Output.self)
    }
    let raw = UnsafeMutableRawPointer.allocate(byteCount: Swift.max(MemoryLayout<Output>.size, 1),
                                               alignment: MemoryLayout<Output>.alignment)
    defer { raw.deallocate() }
    let count = _rx_fieldCount(raw, Output.self)
    for n in 0..<count {
      var name: UnsafePointer<CChar>? = nil
      var type: Any.Type? = nil
      guard let at = _rx_field(raw, Output.self, n, &name, &type), let elementType = type else { continue }
      let value: Any? = n == 0 ? s[range]
        : (values[n] ?? (n - 1 < caps.count ? caps[n - 1].map { s[$0] as Any } : nil))
      _rx_write(elementType, value, UnsafeMutableRawPointer(mutating: at), s[s.startIndex..<s.startIndex])
    }
    return raw.assumingMemoryBound(to: Output.self).move()
  }

}

/// The Output of a regex made at run time: the match and each capture.
public struct AnyRegexOutput: RandomAccessCollection, @unchecked Sendable {
  public struct Element {
    public let substring: Substring?
    public var range: Range<String.Index>? { return substring.map { $0.startIndex..<$0.endIndex } }
  }
  internal let _elements: [Substring?]
  internal init(_elements: [Substring?]) { self._elements = _elements }
  public var startIndex: Int { return 0 }
  public var endIndex: Int { return _elements.count }
  public subscript(index: Int) -> Element { return Element(substring: _elements[index]) }
}

extension Regex where Output == AnyRegexOutput {
  public init(_ pattern: String) throws { try self.init(_parsing: pattern) }
}

extension Substring {
  internal func trimmingSpaces() -> String {
    var s = self[...]
    while s.first == " " { s.removeFirst() }
    while s.last == " " { s.removeLast() }
    return String(s)
  }
}

extension Regex.Match: @unchecked Sendable {}

// Strings and characters are regexes that match themselves.
extension String: RegexComponent {
  public var regex: Regex<Substring> { return Regex(_program: _RProgram(_literal(self), captures: 0)) }
}
extension Substring: RegexComponent {
  public var regex: Regex<Substring> { return Regex(_program: _RProgram(_literal(String(self)), captures: 0)) }
}
extension Character: RegexComponent {
  public var regex: Regex<Substring> { return Regex(_program: _RProgram(.char(self), captures: 0)) }
}
internal func _literal(_ s: String) -> _RNode {
  let items = s.map { _RNode.char($0) }
  return items.count == 1 ? items[0] : .sequence(items)
}

/// Character classes for RegexBuilder (One(.digit), .whitespace...).
public struct CharacterClass: RegexComponent, Sendable {
  internal let _set: _RSet
  internal init(_ set: _RSet) { _set = set }
  internal init(_ k: _RClass) {
    var s = _RSet()
    s.classes = [k]
    _set = s
  }
  public var regex: Regex<Substring> { return Regex(_program: _RProgram(.set(_set), captures: 0)) }
  public var inverted: CharacterClass {
    var s = _set
    s.negated.toggle()
    return CharacterClass(s)
  }
  public static var any: CharacterClass { return CharacterClass(.any) }
  public static var anyNonNewline: CharacterClass { return CharacterClass(.notVerticalSpace) }
  public static var digit: CharacterClass { return CharacterClass(.digit) }
  public static var word: CharacterClass { return CharacterClass(.word) }
  public static var whitespace: CharacterClass { return CharacterClass(.space) }
  public static var horizontalWhitespace: CharacterClass { return CharacterClass(.horizontalSpace) }
  public static var verticalWhitespace: CharacterClass { return CharacterClass(.verticalSpace) }
  public static var newlineSequence: CharacterClass { return CharacterClass(.newline) }
  public static func anyOf<S: Sequence>(_ s: S) -> CharacterClass where S.Element == Character {
    var set = _RSet()
    set.chars = Array(s)
    return CharacterClass(set)
  }
  public static func noneOf<S: Sequence>(_ s: S) -> CharacterClass where S.Element == Character {
    return anyOf(s).inverted
  }
}
extension RegexComponent where Self == CharacterClass {
  public static var any: CharacterClass { return .init(.any) }
  public static var digit: CharacterClass { return .init(.digit) }
  public static var word: CharacterClass { return .init(.word) }
  public static var whitespace: CharacterClass { return .init(.space) }
  public static var horizontalWhitespace: CharacterClass { return .init(.horizontalSpace) }
  public static var verticalWhitespace: CharacterClass { return .init(.verticalSpace) }
  public static func anyOf<S: Sequence>(_ s: S) -> CharacterClass where S.Element == Character {
    return CharacterClass.anyOf(s)
  }
}

// ---- RegexBuilder's hooks -----------------------------------------------------------

/// What RegexBuilder's inlined code asks to combine components.
public struct _RegexFactory {
  public init() {}
  public func capture<W, R: RegexComponent>(_ r: R) -> Regex<W> {
    let p = r.regex._program
    // The new group is number 1; the component's own groups follow it. A
    // component that makes its own value (a number format style) makes the
    // capture's value.
    var transforms = p.transforms(movedBy: 1)
    if let t = p.transform { transforms[1] = t }
    return Regex(_program: _RProgram(.group(_renumber(p.root, by: 1), capture: 1), captures: p.captures + 1,
                                     captureTransforms: transforms))
  }
  public func accumulate<W, R0: RegexComponent, R1: RegexComponent>(_ a: R0, _ b: R1) -> Regex<W> {
    let pa = a.regex._program, pb = b.regex._program
    return Regex(_program: _RProgram(.sequence([pa.root, _renumber(pb.root, by: pa.captures)]),
                                     captures: pa.captures + pb.captures,
                                     captureTransforms: _merged(pa.captureTransforms, pb.transforms(movedBy: pa.captures))))
  }
  public func oneOrMore<W, R: RegexComponent>(_ r: R, _ lazy: Bool = false) -> Regex<W> {
    let p = r.regex._program
    return Regex(_program: _RProgram(.quantified(p.root, min: 1, max: nil, mode: lazy ? .lazy : .greedy), captures: p.captures, captureTransforms: p.captureTransforms))
  }
  public func zeroOrMore<W, R: RegexComponent>(_ r: R, _ lazy: Bool = false) -> Regex<W> {
    let p = r.regex._program
    return Regex(_program: _RProgram(.quantified(p.root, min: 0, max: nil, mode: lazy ? .lazy : .greedy), captures: p.captures, captureTransforms: p.captureTransforms))
  }
  public func optionally<W, R: RegexComponent>(_ r: R) -> Regex<W> {
    let p = r.regex._program
    return Regex(_program: _RProgram(.quantified(p.root, min: 0, max: 1, mode: .greedy), captures: p.captures, captureTransforms: p.captureTransforms))
  }
  public func repeating<W, R: RegexComponent>(_ r: R, min: Int, max: Int?) -> Regex<W> {
    let p = r.regex._program
    return Regex(_program: _RProgram(.quantified(p.root, min: min, max: max, mode: .greedy), captures: p.captures, captureTransforms: p.captureTransforms))
  }
  /// Repetition with a behaviour: 0 eager, 1 reluctant, 2 possessive.
  public func repeating<W, R: RegexComponent>(_ r: R, min: Int, max: Int?, behavior: Int) -> Regex<W> {
    let p = r.regex._program
    let mode: _RQuant = behavior == 1 ? .lazy : behavior == 2 ? .possessive : .greedy
    return Regex(_program: _RProgram(.quantified(p.root, min: min, max: max, mode: mode), captures: p.captures, captureTransforms: p.captureTransforms))
  }
  public func lookahead<W, R: RegexComponent>(_ r: R, negated: Bool) -> Regex<W> {
    let p = r.regex._program
    return Regex(_program: _RProgram(.lookahead(p.root, negated: negated), captures: p.captures, captureTransforms: p.captureTransforms))
  }
  /// An anchor: 0 start of subject, 1 end of subject, 2 end before a final
  /// newline, 3 start of line, 4 end of line, 5 word boundary, 6 not one,
  /// 7 text segment boundary (between any two characters).
  public func anchor(_ kind: Int) -> Regex<Substring> {
    let node: _RNode
    switch kind {
    case 0: node = .textStart
    case 1: node = .textEnd
    case 2: node = .textEndNewline
    case 3: node = .start
    case 4: node = .end
    case 5: node = .wordBoundary(negated: false)
    case 6: node = .wordBoundary(negated: true)
    default: node = .empty
    }
    return Regex(_program: _RProgram(node, captures: 0))
  }
  /// A capture whose value is made from its text (nil fails the match).
  public func capture<W, R: RegexComponent>(_ r: R, transform: @escaping (Substring) -> Any?) -> Regex<W> {
    let p = r.regex._program
    var transforms = p.transforms(movedBy: 1)
    transforms[1] = transform
    return Regex(_program: _RProgram(.group(_renumber(p.root, by: 1), capture: 1), captures: p.captures + 1,
                                     captureTransforms: transforms))
  }
  /// The regex with its first group found again by `tag` (a Reference).
  public func tagged<W, R: RegexComponent>(_ r: R, tag: Int) -> Regex<W> {
    let p = r.regex._program
    guard case .group = p.root else { return Regex(_program: p) }
    return Regex(_program: _RProgram(.tagged(p.root, tag: tag), captures: p.captures, captureTransforms: p.captureTransforms))
  }
  /// The text a Reference's capture matched, matched again.
  public func referenced(tag: Int) -> Regex<Substring> {
    return Regex(_program: _RProgram(.tagBackreference(tag), captures: 0))
  }
  /// Any number of alternatives at once (ChoiceOf).
  public func choice<W>(_ alternatives: [Regex<Substring>]) -> Regex<W> {
    var nodes: [_RNode] = []
    var total = 0
    var transforms: [Int: (Substring) -> Any?] = [:]
    for a in alternatives {
      let p = a._program
      nodes.append(_renumber(p.root, by: total))
      transforms = _merged(transforms, p.transforms(movedBy: total))
      total += p.captures
    }
    return Regex(_program: _RProgram(.alternation(nodes), captures: total, captureTransforms: transforms))
  }
  public func orderedChoice<W, R0: RegexComponent, R1: RegexComponent>(_ a: R0, _ b: R1) -> Regex<W> {
    let pa = a.regex._program, pb = b.regex._program
    return Regex(_program: _RProgram(.alternation([pa.root, _renumber(pb.root, by: pa.captures)]),
                                     captures: pa.captures + pb.captures,
                                     captureTransforms: _merged(pa.captureTransforms, pb.transforms(movedBy: pa.captures))))
  }
}

/// A tree with its capture numbers moved up by `by`.
internal func _renumber(_ n: _RNode, by: Int) -> _RNode {
  if by == 0 { return n }
  switch n {
  case let .sequence(items): return .sequence(items.map { _renumber($0, by: by) })
  case let .alternation(items): return .alternation(items.map { _renumber($0, by: by) })
  case let .group(inner, capture): return .group(_renumber(inner, by: by), capture: capture.map { $0 + by })
  case let .quantified(inner, min, max, mode): return .quantified(_renumber(inner, by: by), min: min, max: max, mode: mode)
  case let .caseInsensitive(inner, on): return .caseInsensitive(_renumber(inner, by: by), on)
  case let .lookahead(inner, negated): return .lookahead(_renumber(inner, by: by), negated: negated)
  case let .backreference(index): return .backreference(index + by)
  case let .tagged(inner, tag): return .tagged(_renumber(inner, by: by), tag: tag)
  default: return n
  }
}

// ---- collections -----------------------------------------------------------------------

extension BidirectionalCollection where SubSequence == Substring {
  @_disfavoredOverload
  public func contains<R: RegexComponent>(_ regex: R) -> Bool {
    return (try? regex.regex.firstMatch(in: self[...])) != nil
  }
  public func matches<Output, R: RegexComponent>(of regex: R) -> [Regex<Output>.Match] where R.RegexOutput == Output {
    return regex.regex._all(self[...])
  }
  public func firstMatch<Output, R: RegexComponent>(of regex: R) -> Regex<Output>.Match? where R.RegexOutput == Output {
    return try? regex.regex.firstMatch(in: self[...])
  }
  public func wholeMatch<Output, R: RegexComponent>(of regex: R) -> Regex<Output>.Match? where R.RegexOutput == Output {
    return try? regex.regex.wholeMatch(in: self[...])
  }
  public func prefixMatch<Output, R: RegexComponent>(of regex: R) -> Regex<Output>.Match? where R.RegexOutput == Output {
    return try? regex.regex.prefixMatch(in: self[...])
  }
  @_disfavoredOverload
  public func starts<R: RegexComponent>(with regex: R) -> Bool {
    return (try? regex.regex.prefixMatch(in: self[...])) != nil
  }
  @_disfavoredOverload
  public func ranges<R: RegexComponent>(of regex: R) -> [Range<Index>] {
    return regex.regex._all(self[...]).map { $0.range }
  }
  @_disfavoredOverload
  public func firstRange<R: RegexComponent>(of regex: R) -> Range<Index>? {
    return (try? regex.regex.firstMatch(in: self[...]))?.range
  }
  // Disfavoured, as in Swift: `split(separator: "\n")` is the Character
  // split, not a regex search.
  @_disfavoredOverload
  public func split<R: RegexComponent>(separator: R, maxSplits: Int = .max,
                                       omittingEmptySubsequences: Bool = true) -> [SubSequence] {
    // A literal separator is looked for as text, without building a regex.
    if let lit = separator as? String {
      if !lit.isEmpty { return _splitLiteral(lit[...], maxSplits, omittingEmptySubsequences) }
    } else if let lit = separator as? Substring {
      if !lit.isEmpty { return _splitLiteral(lit, maxSplits, omittingEmptySubsequences) }
    } else if let c = separator as? Character {
      return _splitLiteral(String(c)[...], maxSplits, omittingEmptySubsequences)
    }
    var out: [SubSequence] = []
    var start = startIndex
    for m in regex(separator)._all(self[...]) where out.count < maxSplits {
      if m.range.isEmpty { continue }
      let piece = self[start..<m.range.lowerBound]
      if !(omittingEmptySubsequences && piece.isEmpty) { out.append(piece) }
      start = m.range.upperBound
    }
    let last = self[start..<endIndex]
    if !(omittingEmptySubsequences && last.isEmpty) { out.append(last) }
    return out
  }
  internal func regex<R: RegexComponent>(_ r: R) -> Regex<R.RegexOutput> { return r.regex }
  /// Splits at each occurrence of `lit` (by characters, as a regex of the
  /// literal matches), at most `maxSplits` times.
  internal func _splitLiteral(_ lit: Substring, _ maxSplits: Int, _ omitEmpty: Bool) -> [SubSequence] {
    var out: [SubSequence] = []
    var splits = 0
    var start = startIndex, i = startIndex
    let first = lit.first!
    let single = lit.count == 1
    while i < endIndex && splits < maxSplits {
      if self[i] == first {
        var j = index(after: i)
        var matched = true
        if !single {
          var k = lit.index(after: lit.startIndex)
          while k < lit.endIndex {
            if j == endIndex || self[j] != lit[k] { matched = false; break }
            formIndex(after: &j)
            lit.formIndex(after: &k)
          }
        }
        if matched {
          let piece = self[start..<i]
          if !(omitEmpty && piece.isEmpty) { out.append(piece) }
          splits += 1
          start = j
          i = j
          continue
        }
      }
      formIndex(after: &i)
    }
    let last = self[start..<endIndex]
    if !(omitEmpty && last.isEmpty) { out.append(last) }
    return out
  }
}

extension RangeReplaceableCollection where SubSequence == Substring, Self: BidirectionalCollection {
  @_disfavoredOverload
  public func replacing<R: RegexComponent, Replacement: Collection>(_ regex: R, with replacement: Replacement)
    -> Self where Replacement.Element == Element
  {
    var out = Self()
    var start = startIndex
    for m in regex.regex._all(self[...]) {
      out.append(contentsOf: self[start..<m.range.lowerBound])
      out.append(contentsOf: replacement)
      start = m.range.upperBound
    }
    out.append(contentsOf: self[start..<endIndex])
    return out
  }
  @_disfavoredOverload
  public mutating func replace<R: RegexComponent, Replacement: Collection>(_ regex: R, with replacement: Replacement)
    where Replacement.Element == Element
  {
    self = replacing(regex, with: replacement)
  }
}
