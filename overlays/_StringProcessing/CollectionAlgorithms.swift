// Searching, splitting, trimming and replacing in collections, without a regex.

// Searching for and replacing a run of elements: "abcabc".ranges(of: "bc").

extension Collection where Element: Equatable {
  /// Where `other` occurs, first to last, without overlapping.
  public func ranges<C: Collection>(of other: C) -> [Range<Index>] where C.Element == Element {
    var out: [Range<Index>] = []
    var from = startIndex
    while let r = self[from...]._firstRange(of: other) {
      out.append(r)
      from = r.isEmpty ? (r.upperBound == endIndex ? endIndex : index(after: r.upperBound)) : r.upperBound
      if r.isEmpty && r.upperBound == endIndex { break }
    }
    return out
  }
  public func firstRange<C: Collection>(of other: C) -> Range<Index>? where C.Element == Element {
    return _firstRange(of: other)
  }
  internal func _firstRange<C: Collection>(of other: C) -> Range<Index>? where C.Element == Element {
    if other.isEmpty { return startIndex..<startIndex }
    var i = startIndex
    while i != endIndex {
      var a = i, b = other.startIndex
      while a != endIndex && b != other.endIndex && self[a] == other[b] {
        formIndex(after: &a)
        other.formIndex(after: &b)
      }
      if b == other.endIndex { return i..<a }
      if a == endIndex { return nil }
      formIndex(after: &i)
    }
    return nil
  }
  public func contains<C: Collection>(_ other: C) -> Bool where C.Element == Element {
    return _firstRange(of: other) != nil
  }
  /// Without a leading run equal to `prefix` (unchanged when it doesn't start so).
  public func trimmingPrefix<Prefix: Sequence>(_ prefix: Prefix) -> SubSequence where Prefix.Element == Element {
    var i = startIndex
    for e in prefix {
      guard i != endIndex, self[i] == e else { return self[...] }
      formIndex(after: &i)
    }
    return self[i...]
  }
}

extension Collection {
  public func trimmingPrefix(while predicate: (Element) throws -> Bool) rethrows -> SubSequence {
    var i = startIndex
    while i != endIndex, try predicate(self[i]) { formIndex(after: &i) }
    return self[i...]
  }
}

extension RangeReplaceableCollection where Element: Equatable {
  /// With each occurrence of `other` replaced (at most `maxReplacements`).
  public func replacing<C: Collection, Replacement: Collection>(
    _ other: C, with replacement: Replacement, maxReplacements: Int = .max
  ) -> Self where C.Element == Element, Replacement.Element == Element {
    var out = Self()
    var start = startIndex
    var done = 0
    for r in ranges(of: other) where done < maxReplacements && !r.isEmpty {
      out.append(contentsOf: self[start..<r.lowerBound])
      out.append(contentsOf: replacement)
      start = r.upperBound
      done += 1
    }
    out.append(contentsOf: self[start..<endIndex])
    return out
  }
  public mutating func replace<C: Collection, Replacement: Collection>(
    _ other: C, with replacement: Replacement, maxReplacements: Int = .max
  ) where C.Element == Element, Replacement.Element == Element {
    self = replacing(other, with: replacement, maxReplacements: maxReplacements)
  }
  public mutating func trimPrefix<Prefix: Sequence>(_ prefix: Prefix) where Prefix.Element == Element {
    let rest = trimmingPrefix(prefix)
    self = Self(rest)
  }
}

extension RangeReplaceableCollection {
  public mutating func trimPrefix(while predicate: (Element) throws -> Bool) rethrows {
    let rest = try trimmingPrefix(while: predicate)
    self = Self(rest)
  }
}

extension BidirectionalCollection where SubSequence == Substring {
  /// Without a leading match of the regex.
  @_disfavoredOverload
  public func trimmingPrefix<R: RegexComponent>(_ regex: R) -> SubSequence {
    guard let m = try? regex.regex.prefixMatch(in: self[...]) else { return self[...] }
    return self[m.range.upperBound...]
  }
}
