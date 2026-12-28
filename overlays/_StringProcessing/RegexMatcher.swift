// The backtracking matcher.

internal final class _RMatcher {
  let input: [Character]
  var caps: [Range<Int>?]
  var steps = 0
  var tags: [Int: Int] = [:]

  init(_ input: [Character], captures: Int) {
    self.input = input
    self.caps = Array(repeating: nil, count: captures + 1)
  }

  func isWord(_ i: Int) -> Bool { return i >= 0 && i < input.count && _RClass.word.matches(input[i]) }

  /// Match `n` at `i`, then the continuation `k`.
  func m(_ n: _RNode, _ i: Int, _ ic: Bool, _ k: (Int) -> Bool) -> Bool {
    steps += 1
    switch n {
    case .empty: return k(i)
    case let .char(c):
      guard i < input.count else { return false }
      let hit = ic ? input[i].lowercased() == c.lowercased() : input[i] == c
      return hit && k(i + 1)
    case .any:
      return i < input.count && !input[i].isNewline && k(i + 1)
    case let .set(s):
      return i < input.count && s.matches(input[i], ignoreCase: ic) && k(i + 1)
    case let .sequence(items):
      return seq(items, 0, i, ic, k)
    case let .alternation(branches):
      for b in branches {
        let saved = caps
        if m(b, i, ic, k) { return true }
        caps = saved
      }
      return false
    case let .group(inner, capture):
      guard let index = capture else { return m(inner, i, ic, k) }
      let old = caps[index]
      if m(inner, i, ic, { j in
        let prev = self.caps[index]
        self.caps[index] = i..<j
        if k(j) { return true }
        self.caps[index] = prev
        return false
      }) { return true }
      caps[index] = old
      return false
    case let .quantified(inner, min, max, mode):
      if mode == .possessive {
        var pos = i, count = 0
        while max.map({ count < $0 }) ?? true {
          var end = -1
          if !m(inner, pos, ic, { j in end = j; return true }) || end == pos { break }
          pos = end
          count += 1
        }
        return count >= min && k(pos)
      }
      return rep(inner, min, max, mode == .lazy, 0, i, ic, k)
    case .start: return (i == 0 || input[i - 1].isNewline) && k(i)
    case .end: return (i == input.count || input[i].isNewline) && k(i)
    case .textStart: return i == 0 && k(i)
    case .textEnd: return i == input.count && k(i)
    case .textEndNewline: return (i == input.count || (i == input.count - 1 && input[i].isNewline)) && k(i)
    case let .wordBoundary(negated):
      return ((isWord(i - 1) != isWord(i)) != negated) && k(i)
    case let .caseInsensitive(inner, on): return m(inner, i, on, k)
    case .anyCharacter: return i < input.count && k(i + 1)
    case let .lookahead(inner, negated):
      let saved = caps
      let found = m(inner, i, ic) { _ in true }
      if negated {
        caps = saved
        return !found && k(i)
      }
      if !found { caps = saved; return false }
      if k(i) { return true }
      caps = saved
      return false
    case let .tagged(inner, _): return m(inner, i, ic, k)
    case let .tagBackreference(tag):
      guard let index = tags[tag] else { return false }
      return m(.backreference(index), i, ic, k)
    case let .backreference(index):
      // A group that hasn't matched makes the reference fail.
      guard index < caps.count, let r = caps[index] else { return false }
      let n = r.count
      guard i + n <= input.count else { return false }
      for d in 0..<n {
        let a = input[r.lowerBound + d], b = input[i + d]
        if ic ? a.lowercased() != b.lowercased() : a != b { return false }
      }
      return k(i + n)
    }
  }

  func seq(_ items: [_RNode], _ idx: Int, _ i: Int, _ ic: Bool, _ k: (Int) -> Bool) -> Bool {
    if idx == items.count { return k(i) }
    // A case-insensitivity switch covers the rest of the sequence.
    return m(items[idx], i, ic) { j in self.seq(items, idx + 1, j, ic, k) }
  }

  func rep(_ n: _RNode, _ min: Int, _ max: Int?, _ lazy: Bool, _ count: Int, _ i: Int, _ ic: Bool,
           _ k: (Int) -> Bool) -> Bool {
    let canMore = max.map { count < $0 } ?? true
    func more() -> Bool {
      guard canMore else { return false }
      return m(n, i, ic) { j in
        j == i && count >= min ? false : self.rep(n, min, max, lazy, count + 1, j, ic, k)
      }
    }
    if count < min { return more() }
    if lazy { return k(i) || more() }
    return more() || k(i)
  }

  /// The end of a match of `n` starting at `i`, with the captures set.
  func match(_ n: _RNode, at i: Int, whole: Bool) -> Int? {
    for c in caps.indices { caps[c] = nil }
    var end: Int? = nil
    _ = m(n, i, false) { j in
      if whole && j != self.input.count { return false }
      end = j
      return true
    }
    return end
  }
}
