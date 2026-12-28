// A regex as a tree, and the parser that makes one from a pattern.

internal indirect enum _RNode {
  case empty
  case char(Character)
  case any                                   // .
  case set(_RSet)
  case sequence([_RNode])
  case alternation([_RNode])
  case group(_RNode, capture: Int?)          // capture index from 1
  case quantified(_RNode, min: Int, max: Int?, mode: _RQuant)
  case start, end, textStart, textEnd, textEndNewline
  case wordBoundary(negated: Bool)
  case caseInsensitive(_RNode, Bool)
  case anyCharacter                          // \X, or . with (?s)
  case lookahead(_RNode, negated: Bool)
  case backreference(Int)
  /// A RegexBuilder Reference's capture (the group inside it): matched as
  /// the group, found again by its tag.
  case tagged(_RNode, tag: Int)
  /// A Reference used as a component: the text its capture matched.
  case tagBackreference(Int)
}

internal enum _RQuant { case greedy, lazy, possessive }

internal struct _RSet {
  var negated = false
  var chars: [Character] = []
  var ranges: [(Character, Character)] = []
  var classes: [_RClass] = []
  /// [a-c&&b-d]: sets every match must also be in.
  var intersect: [_RSet] = []

  func matches(_ c: Character, ignoreCase: Bool) -> Bool {
    func plain(_ c: Character) -> Bool {
      if chars.contains(c) { return true }
      for (lo, hi) in ranges where lo <= c && c <= hi { return true }
      for k in classes where k.matches(c) { return true }
      return false
    }
    var hit = plain(c)
    if !hit && ignoreCase {
      let lower = Character(c.lowercased()), upper = Character(c.uppercased())
      hit = plain(lower) || plain(upper)
    }
    if hit { for other in intersect where !other.matches(c, ignoreCase: ignoreCase) { hit = false; break } }
    return hit != negated
  }
}

internal enum _RClass {
  case digit, word, space, horizontalSpace, verticalSpace, newline
  case notDigit, notWord, notSpace, notHorizontalSpace, notVerticalSpace
  case any
  case property(String, negated: Bool)        // \p{Lu}, \P{L}

  func matches(_ c: Character) -> Bool {
    switch self {
    case .digit: return c.isNumber
    case .word: return c.isLetter || c.isNumber || c == "_" || c.isConnectorPunctuation
    case .space: return c.isWhitespace
    case .horizontalSpace: return c.isWhitespace && !c.isNewline
    case .verticalSpace, .newline: return c.isNewline
    case .notDigit: return !c.isNumber
    case .notWord: return !_RClass.word.matches(c)
    case .notSpace: return !c.isWhitespace
    case .notHorizontalSpace: return !_RClass.horizontalSpace.matches(c)
    case .notVerticalSpace: return !c.isNewline
    case .any: return true
    case let .property(name, negated): return _RClass.hasProperty(c, name) != negated
    }
  }

  /// A Unicode general category (short or long name) or binary property of
  /// the character's first scalar.
  static func hasProperty(_ c: Character, _ rawName: String) -> Bool {
    guard let u = c.unicodeScalars.first else { return false }
    let p = u.properties
    let name = String(rawName.filter { $0 != "_" && $0 != " " && $0 != "-" }).lowercased()
    let cat = p.generalCategory
    switch name {
    case "l", "letter": return [.uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter].contains(cat)
    case "lu", "uppercaseletter": return cat == .uppercaseLetter
    case "ll", "lowercaseletter": return cat == .lowercaseLetter
    case "lt", "titlecaseletter": return cat == .titlecaseLetter
    case "lm", "modifierletter": return cat == .modifierLetter
    case "lo", "otherletter": return cat == .otherLetter
    case "m", "mark", "combiningmark": return [.nonspacingMark, .spacingMark, .enclosingMark].contains(cat)
    case "mn", "nonspacingmark": return cat == .nonspacingMark
    case "n", "number": return [.decimalNumber, .letterNumber, .otherNumber].contains(cat)
    case "nd", "decimalnumber", "digit": return cat == .decimalNumber
    case "nl", "letternumber": return cat == .letterNumber
    case "no", "othernumber": return cat == .otherNumber
    case "p", "punctuation", "punct":
      return [.connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation, .initialPunctuation,
              .finalPunctuation, .otherPunctuation].contains(cat)
    case "pd", "dashpunctuation": return cat == .dashPunctuation
    case "ps", "openpunctuation": return cat == .openPunctuation
    case "pe", "closepunctuation": return cat == .closePunctuation
    case "po", "otherpunctuation": return cat == .otherPunctuation
    case "s", "symbol": return [.mathSymbol, .currencySymbol, .modifierSymbol, .otherSymbol].contains(cat)
    case "sm", "mathsymbol": return cat == .mathSymbol
    case "sc", "currencysymbol": return cat == .currencySymbol
    case "so", "othersymbol": return cat == .otherSymbol
    case "z", "separator": return [.spaceSeparator, .lineSeparator, .paragraphSeparator].contains(cat)
    case "zs", "spaceseparator": return cat == .spaceSeparator
    case "c", "other": return [.control, .format, .surrogate, .privateUse, .unassigned].contains(cat)
    case "cc", "control", "cntrl": return cat == .control
    case "cf", "format": return cat == .format
    case "alphabetic", "alpha": return p.isAlphabetic
    case "whitespace", "space": return p.isWhitespace
    case "uppercase", "upper": return p.isUppercase
    case "lowercase", "lower": return p.isLowercase
    case "emoji": return p.isEmoji
    case "any": return true
    case "ascii": return u.isASCII
    case "xdigit", "hexdigit", "asciihexdigit": return c.isHexDigit
    case "alnum": return p.isAlphabetic || cat == .decimalNumber
    default: return false
    }
  }
}

extension Character {
  internal var isConnectorPunctuation: Bool {
    return unicodeScalars.first.map { $0.properties.generalCategory == .connectorPunctuation } ?? false
  }
  internal var isNewline: Bool {
    switch self {
    case "\n", "\r", "\r\n", "\u{0B}", "\u{0C}", "\u{85}", "\u{2028}", "\u{2029}": return true
    default: return false
    }
  }
}

// ---- parsing -----------------------------------------------------------------

public struct _RegexParseError: Error, CustomStringConvertible {
  public let description: String
}

internal struct _RParser {
  var chars: [Character]
  var i = 0
  var captureCount = 0
  var names: [String: Int] = [:]
  /// The scoped options: (?s) dot matches newlines, (?m) ^ and $ at line
  /// breaks, (?x) whitespace and # comments ignored.
  var dotAll = false, multiline = false, extended = false

  init(_ pattern: String) { chars = Array(pattern) }

  var atEnd: Bool { return i >= chars.count }
  func peek(_ k: Int = 0) -> Character? { return i + k < chars.count ? chars[i + k] : nil }
  mutating func next() -> Character { defer { i += 1 }; return chars[i] }
  mutating func eat(_ c: Character) -> Bool {
    if peek() == c { i += 1; return true }
    return false
  }

  mutating func parse() throws -> _RNode {
    let n = try alternation()
    if !atEnd { throw _RegexParseError(description: "unbalanced ')' at \(i)") }
    return n
  }

  mutating func alternation() throws -> _RNode {
    var branches = [try sequence()]
    while eat("|") { branches.append(try sequence()) }
    return branches.count == 1 ? branches[0] : .alternation(branches)
  }

  /// Option letters after "(?" up to ")" or ":": (on, off, closer), or nil
  /// when this isn't an option group.
  func optionGroup() -> (on: String, off: String, closer: Character, length: Int)? {
    var k = 2, on = "", off = "", minus = false
    while let c = peek(k) {
      if c == ")" || c == ":" { return (on.isEmpty && off.isEmpty && !minus) ? nil : (on, off, c, k + 1) }
      if c == "-" { if minus { return nil }; minus = true }
      else if "imsxwnU".contains(c) { if minus { off.append(c) } else { on.append(c) } }
      else { return nil }
      k += 1
    }
    return nil
  }
  mutating func applyOptions(_ on: String, _ off: String) {
    if on.contains("s") { dotAll = true }
    if off.contains("s") { dotAll = false }
    if on.contains("m") { multiline = true }
    if off.contains("m") { multiline = false }
    if on.contains("x") { extended = true }
    if off.contains("x") { extended = false }
  }
  mutating func skipExtended() {
    while extended, let c = peek() {
      if c == " " || c == "\t" || c == "\n" || c == "\r" { i += 1; continue }
      if c == "#" { while let d = peek(), d != "\n" { _ = d; i += 1 }; continue }
      break
    }
  }

  mutating func sequence() throws -> _RNode {
    var items: [_RNode] = []
    skipExtended()
    while let c = peek(), c != "|", c != ")" {
      // (?ismx-ismx) applies to the rest of the sequence.
      if c == "(", peek(1) == "?", let opt = optionGroup(), opt.closer == ")" {
        i += opt.length
        let saved = (dotAll, multiline, extended)
        applyOptions(opt.on, opt.off)
        var rest = try sequence()
        if opt.on.contains("i") { rest = .caseInsensitive(rest, true) } else if opt.off.contains("i") { rest = .caseInsensitive(rest, false) }
        (dotAll, multiline, extended) = saved
        items.append(rest)
        break
      }
      var atom = try self.atom()
      skipExtended()
      atom = try quantifier(atom)
      items.append(atom)
      skipExtended()
    }
    return items.count == 1 ? items[0] : .sequence(items)
  }

  mutating func quantifier(_ atom: _RNode) throws -> _RNode {
    var min = 0, max: Int? = nil
    guard let c = peek() else { return atom }
    switch c {
    case "*": i += 1
    case "+": i += 1; min = 1
    case "?": i += 1; max = 1
    case "{":
      let save = i
      i += 1
      var lo = "", hi = ""
      while let d = peek(), d.isWholeNumber { lo.append(next()) }
      var sawComma = false
      if eat(",") {
        sawComma = true
        while let d = peek(), d.isWholeNumber { hi.append(next()) }
      }
      guard eat("}"), let l = Int(lo) else { i = save; return atom }
      min = l
      max = sawComma ? Int(hi) : l
    default: return atom
    }
    var mode = _RQuant.greedy
    if eat("?") { mode = .lazy } else if eat("+") { mode = .possessive }
    return .quantified(atom, min: min, max: max, mode: mode)
  }

  mutating func atom() throws -> _RNode {
    let c = next()
    switch c {
    case ".": return dotAll ? .anyCharacter : .any
    case "^": return multiline ? .start : .textStart
    case "$": return multiline ? .end : .textEndNewline
    case "[": return .set(try set())
    case "(":
      if peek() == "?", let opt = optionGroup(), opt.closer == ":" {
        // (?i:...) scoped options
        i += opt.length - 1
        let saved = (dotAll, multiline, extended)
        applyOptions(opt.on, opt.off)
        var inner = try alternation()
        (dotAll, multiline, extended) = saved
        guard eat(")") else { throw _RegexParseError(description: "missing ')'") }
        if opt.on.contains("i") { inner = .caseInsensitive(inner, true) } else if opt.off.contains("i") { inner = .caseInsensitive(inner, false) }
        return .group(inner, capture: nil)
      }
      if eat("?") {
        if eat(":") {
          let inner = try alternation()
          guard eat(")") else { throw _RegexParseError(description: "missing ')'") }
          return .group(inner, capture: nil)
        }
        if eat("=") || peek() == "!" {
          let negated = eat("!")
          let inner = try alternation()
          guard eat(")") else { throw _RegexParseError(description: "missing ')'") }
          return .lookahead(inner, negated: negated)
        }
        if eat(">") {   // atomic group: no backtracking into it
          let inner = try alternation()
          guard eat(")") else { throw _RegexParseError(description: "missing ')'") }
          return .quantified(inner, min: 1, max: 1, mode: .possessive)
        }
        if peek() == "<", peek(1) == "=" || peek(1) == "!" {
          throw _RegexParseError(description: "lookbehind is not supported")
        }
        if peek() == "<" || peek() == "P" || peek() == "'" {
          if peek() == "P" { i += 1 }
          let close: Character = next() == "'" ? "'" : ">"
          var name = ""
          while let d = peek(), d != close { name.append(next()) }
          guard eat(close) else { throw _RegexParseError(description: "bad group name") }
          captureCount += 1
          let index = captureCount
          names[name] = index
          let inner = try alternation()
          guard eat(")") else { throw _RegexParseError(description: "missing ')'") }
          return .group(inner, capture: index)
        }
        throw _RegexParseError(description: "unsupported group at \(i)")
      }
      captureCount += 1
      let index = captureCount
      let inner = try alternation()
      guard eat(")") else { throw _RegexParseError(description: "missing ')'") }
      return .group(inner, capture: index)
    case "\\": return try escape(inSet: false).node
    default: return .char(c)
    }
  }

  /// An escape: a node, or (in a set) a character or class.
  mutating func escape(inSet: Bool) throws -> (node: _RNode, char: Character?, cls: _RClass?) {
    guard !atEnd else { throw _RegexParseError(description: "trailing backslash") }
    let c = next()
    func cls(_ k: _RClass) -> (_RNode, Character?, _RClass?) {
      var s = _RSet()
      s.classes = [k]
      return (.set(s), nil, k)
    }
    func lit(_ ch: Character) -> (_RNode, Character?, _RClass?) { return (.char(ch), ch, nil) }
    switch c {
    case "d": return cls(.digit)
    case "D": return cls(.notDigit)
    case "w": return cls(.word)
    case "W": return cls(.notWord)
    case "s": return cls(.space)
    case "S": return cls(.notSpace)
    case "h": return cls(.horizontalSpace)
    case "H": return cls(.notHorizontalSpace)
    case "v": return cls(.verticalSpace)
    case "V": return cls(.notVerticalSpace)
    case "R": return cls(.newline)
    case "N": return cls(.notVerticalSpace)
    case "n": return lit("\n")
    case "t": return lit("\t")
    case "r": return lit("\r")
    case "f": return lit("\u{0C}")
    case "e": return lit("\u{1B}")
    case "0": return lit("\0")
    case "p", "P":
      var name = ""
      if eat("{") {
        while let d = peek(), d != "}" { name.append(next()) }
        _ = eat("}")
      } else if !atEnd {
        name = String(next())
      }
      if let eq = name.firstIndex(of: "=") { name = String(name[name.index(after: eq)...]) }
      return cls(.property(name, negated: c == "P"))
    case "X": return (.anyCharacter, nil, nil)
    case "k" where !inSet:
      let close: Character = eat("<") ? ">" : eat("{") ? "}" : eat("'") ? "'" : ">"
      var name = ""
      while let d = peek(), d != close { name.append(next()) }
      _ = eat(close)
      guard let index = names[name] ?? Int(name) else { throw _RegexParseError(description: "unknown group \(name)") }
      return (.backreference(index), nil, nil)
    case "1"..."9" where !inSet:
      var digits = String(c)
      while let d = peek(), d.isWholeNumber, Int(digits + String(d))! <= captureCount { digits.append(next()) }
      return (.backreference(Int(digits)!), nil, nil)
    case "Q":
      var text: [_RNode] = []
      while !atEnd {
        if peek() == "\\", peek(1) == "E" { i += 2; break }
        text.append(.char(next()))
      }
      return (text.count == 1 ? text[0] : .sequence(text), nil, nil)
    case "b": return inSet ? lit("\u{08}") : (.wordBoundary(negated: false), nil, nil)
    case "B": return (.wordBoundary(negated: true), nil, nil)
    case "A": return (.textStart, nil, nil)
    case "z": return (.textEnd, nil, nil)
    case "Z": return (.textEndNewline, nil, nil)
    case "u", "x":
      var hex = ""
      if eat("{") {
        while let d = peek(), d != "}" { hex.append(next()) }
        _ = eat("}")
      } else {
        for _ in 0..<(c == "u" ? 4 : 2) where peek()?.isHexDigit == true { hex.append(next()) }
      }
      guard let v = UInt32(hex, radix: 16), let s = Unicode.Scalar(v) else {
        throw _RegexParseError(description: "bad \\\(c) escape")
      }
      return lit(Character(s))
    default: return lit(c)
    }
  }

  mutating func set() throws -> _RSet {
    var s = _RSet()
    if eat("^") { s.negated = true }
    var first = true
    while let c = peek(), c != "]" || first {
      first = false
      if c == "&", peek(1) == "&" {
        // [a-c&&b-d]: the rest is a set the members must also be in
        i += 2
        var rest = _RSet()
        if peek() == "[" {
          i += 1
          rest = try set()
          while peek() != "]" && !atEnd { i += 1 }
        } else {
          let save = chars
          var sub = _RParser(String(chars[i...]))
          sub.names = names
          var inner = ""
          var depth = 0
          while let d = peek(), d != "]" || depth > 0 { if d == "[" { depth += 1 }; if d == "]" { depth -= 1 }; inner.append(next()) }
          _ = save
          sub = _RParser("[" + inner + "]")
          _ = sub.next()
          rest = try sub.set()
        }
        s.intersect.append(rest)
        continue
      }
      var lo: Character
      if c == "\\" {
        i += 1
        let e = try escape(inSet: true)
        if let k = e.cls { s.classes.append(k); continue }
        lo = e.char ?? "\\"
      } else if c == "[", peek(1) == ":" {
        // POSIX classes: [:alpha:] and friends.
        i += 2
        var name = ""
        while let d = peek(), d != ":" { name.append(next()) }
        i += 2
        switch name {
        case "digit": s.classes.append(.digit)
        case "space": s.classes.append(.space)
        case "word", "alnum": s.classes.append(.word)
        case "alpha": s.ranges += [("a", "z"), ("A", "Z")]
        case "upper": s.ranges.append(("A", "Z"))
        case "lower": s.ranges.append(("a", "z"))
        default: break
        }
        continue
      } else {
        lo = next()
      }
      if peek() == "-", let hiChar = peek(1), hiChar != "]" {
        i += 1
        var hi = next()
        if hi == "\\" { hi = try escape(inSet: true).char ?? hi }
        s.ranges.append((lo, hi))
      } else {
        s.chars.append(lo)
      }
    }
    guard eat("]") else { throw _RegexParseError(description: "missing ']'") }
    return s
  }
}
