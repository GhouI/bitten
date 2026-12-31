// Differences between ordered collections: the shortest list of removals
// and insertions that turns one into the other, and applying one.

public struct CollectionDifference<ChangeElement> {
  @frozen
  public enum Change {
    case insert(offset: Int, element: ChangeElement, associatedWith: Int?)
    case remove(offset: Int, element: ChangeElement, associatedWith: Int?)

    internal var _parts: (removal: Bool, offset: Int, element: ChangeElement, associated: Int?) {
      switch self {
      case .insert(let o, let e, let a): return (false, o, e, a)
      case .remove(let o, let e, let a): return (true, o, e, a)
      }
    }
  }
  /// Ordered by offset.
  public let insertions: [Change]
  public let removals: [Change]

  /// nil when the changes cannot belong to one difference: an offset
  /// below zero or used twice, or a move that is not named from both ends.
  public init?<Changes: Collection>(_ changes: Changes) where Changes.Element == Change {
    guard Self._areConsistent(changes) else { return nil }
    self.init(_checked: changes)
  }

  internal init<Changes: Collection>(_checked changes: Changes) where Changes.Element == Change {
    var gone: [Change] = [], new: [Change] = []
    for c in changes { if c._parts.removal { gone.append(c) } else { new.append(c) } }
    gone.sort { $0._parts.offset < $1._parts.offset }
    new.sort { $0._parts.offset < $1._parts.offset }
    removals = gone
    insertions = new
  }

  internal static func _areConsistent<Changes: Collection>(_ changes: Changes) -> Bool where Changes.Element == Change {
    var removed: [Int: Int?] = [:], inserted: [Int: Int?] = [:]
    for c in changes {
      let p = c._parts
      if p.offset < 0 || (p.associated ?? 0) < 0 { return false }
      let was = p.removal ? removed.updateValue(p.associated, forKey: p.offset) : inserted.updateValue(p.associated, forKey: p.offset)
      if was != nil { return false }
    }
    for (offset, to) in removed { if let to { guard let back = inserted[to], back == offset else { return false } } }
    for (offset, from) in inserted { if let from { guard let back = removed[from], back == offset else { return false } } }
    return true
  }

  /// The difference that undoes this one.
  public func inverse() -> CollectionDifference<ChangeElement> {
    return CollectionDifference(_checked: map { c -> Change in
      let p = c._parts
      return p.removal ? .insert(offset: p.offset, element: p.element, associatedWith: p.associated)
        : .remove(offset: p.offset, element: p.element, associatedWith: p.associated)
    })
  }
}

// In the order they can be applied one by one: removals from the back,
// then insertions from the front.
extension CollectionDifference: Collection {
  public typealias Element = Change
  @frozen
  public struct Index {
    @usableFromInline internal let _offset: Int
    internal init(_offset: Int) { self._offset = _offset }
  }
  public var startIndex: Index { return Index(_offset: 0) }
  public var endIndex: Index { return Index(_offset: removals.count + insertions.count) }
  public func index(after i: Index) -> Index { return Index(_offset: i._offset + 1) }
  public func index(before i: Index) -> Index { return Index(_offset: i._offset - 1) }
  public func formIndex(_ i: inout Index, offsetBy n: Int) { i = Index(_offset: i._offset + n) }
  public func distance(from start: Index, to end: Index) -> Int { return end._offset - start._offset }
  public subscript(position: Index) -> Change {
    let i = position._offset, n = removals.count
    return i < n ? removals[n - 1 - i] : insertions[i - n]
  }
}
extension CollectionDifference.Index: Equatable {
  @inlinable public static func == (a: CollectionDifference.Index, b: CollectionDifference.Index) -> Bool { return a._offset == b._offset }
}
extension CollectionDifference.Index: Comparable {
  @inlinable public static func < (a: CollectionDifference.Index, b: CollectionDifference.Index) -> Bool { return a._offset < b._offset }
}
extension CollectionDifference.Index: Hashable {
  @inlinable public func hash(into hasher: inout Hasher) { hasher.combine(_offset) }
}
extension CollectionDifference.Change: Equatable where ChangeElement: Equatable {}
extension CollectionDifference: Equatable where ChangeElement: Equatable {}
extension CollectionDifference.Change: Hashable where ChangeElement: Hashable {}
extension CollectionDifference: Hashable where ChangeElement: Hashable {}
extension CollectionDifference: Sendable where ChangeElement: Sendable {}
extension CollectionDifference.Change: Sendable where ChangeElement: Sendable {}
extension CollectionDifference.Index: Sendable where ChangeElement: Sendable {}

extension CollectionDifference where ChangeElement: Hashable {
  /// Pairs a removal with an insertion of the same element when each is
  /// the only one of its element.
  public func inferringMoves() -> CollectionDifference<ChangeElement> {
    func only(_ changes: [Change]) -> [ChangeElement: Int] {
      var at: [ChangeElement: Int] = [:], seen: Set<ChangeElement> = []
      for c in changes {
        let p = c._parts
        if seen.insert(p.element).inserted { at[p.element] = p.offset } else { at[p.element] = nil }
      }
      return at
    }
    let from = only(removals), to = only(insertions)
    return CollectionDifference(_checked: map { c -> Change in
      let p = c._parts
      guard let a = from[p.element], let b = to[p.element] else { return c }
      return p.removal ? .remove(offset: p.offset, element: p.element, associatedWith: b)
        : .insert(offset: p.offset, element: p.element, associatedWith: a)
    })
  }
}

extension CollectionDifference.Change: Codable where ChangeElement: Codable {
  private enum Key: String, CodingKey { case offset, element, associatedOffset, isRemove }
  public init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: Key.self)
    let offset = try c.decode(Int.self, forKey: .offset)
    let element = try c.decode(ChangeElement.self, forKey: .element)
    let other = try c.decode(Int?.self, forKey: .associatedOffset)
    self = try c.decode(Bool.self, forKey: .isRemove) ? .remove(offset: offset, element: element, associatedWith: other)
      : .insert(offset: offset, element: element, associatedWith: other)
  }
  public func encode(to encoder: any Encoder) throws {
    let p = _parts
    var c = encoder.container(keyedBy: Key.self)
    try c.encode(p.removal, forKey: .isRemove)
    try c.encode(p.offset, forKey: .offset)
    try c.encode(p.element, forKey: .element)
    try c.encode(p.associated, forKey: .associatedOffset)
  }
}
extension CollectionDifference: Codable where ChangeElement: Codable {
  private enum Key: String, CodingKey { case insertions, removals }
  public init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: Key.self)
    let gone = try c.decode([Change].self, forKey: .removals), new = try c.decode([Change].self, forKey: .insertions)
    guard gone.allSatisfy({ $0._parts.removal }), new.allSatisfy({ !$0._parts.removal }), Self._areConsistent(gone + new) else {
      throw DecodingError.dataCorrupted(DecodingError.Context(
        codingPath: decoder.codingPath, debugDescription: "Cannot decode an invalid collection difference"))
    }
    self.init(_checked: gone + new)
  }
  public func encode(to encoder: any Encoder) throws {
    var c = encoder.container(keyedBy: Key.self)
    try c.encode(insertions, forKey: .insertions)
    try c.encode(removals, forKey: .removals)
  }
}

// ---- making and applying one -------------------------------------------------------------

extension BidirectionalCollection {
  /// The fewest changes that make this collection out of `other`
  /// (Myers' greedy algorithm over the edit graph).
  public func difference<C: BidirectionalCollection>(
    from other: C, by areEquivalent: (C.Element, Element) -> Bool
  ) -> CollectionDifference<Element> where C.Element == Element {
    let old = Array(other), new = Array(self)
    // What both start and end with needs no search.
    var head = 0, oldEnd = old.count, newEnd = new.count
    while head < oldEnd, head < newEnd, areEquivalent(old[head], new[head]) { head += 1 }
    while oldEnd > head, newEnd > head, areEquivalent(old[oldEnd - 1], new[newEnd - 1]) { oldEnd -= 1; newEnd -= 1 }
    let n = oldEnd - head, m = newEnd - head
    var changes: [CollectionDifference<Element>.Change] = []
    if n == 0 || m == 0 {
      for i in head..<oldEnd { changes.append(.remove(offset: i, element: old[i], associatedWith: nil)) }
      for i in head..<newEnd { changes.append(.insert(offset: i, element: new[i], associatedWith: nil)) }
      return CollectionDifference(_checked: changes)
    }

    // reach[k + d + 1]: how far into old the furthest path with d changes
    // on diagonal k (x - y) gets; one row is kept for each d.
    var rows: [[Int]] = []
    var last = [0, 0, 0]
    var found = false
    var d = 0
    while !found {
      var row = [Int](repeating: 0, count: 2 * d + 3)
      var k = -d
      while k <= d {
        // From the row before, whose diagonal j is at j + (d - 1) + 1.
        var x: Int
        if d == 0 { x = 0 }
        else if k == -d || (k != d && last[k - 1 + d] < last[k + 1 + d]) { x = last[k + 1 + d] }
        else { x = last[k - 1 + d] + 1 }
        var y = x - k
        while x < n, y < m, x >= 0, y >= 0, areEquivalent(old[head + x], new[head + y]) { x += 1; y += 1 }
        row[k + d + 1] = x
        if x >= n && y >= m { found = true; break }
        k += 2
      }
      rows.append(row)
      last = row
      d += 1
    }
    var x = n, y = m
    d -= 1
    while d > 0 {
      let before = rows[d - 1], k = x - y
      let down = k == -d || (k != d && before[k - 1 + d] < before[k + 1 + d])
      let was = down ? k + 1 : k - 1
      let fromX = before[was + d], fromY = fromX - was
      if down { changes.append(.insert(offset: head + fromY, element: new[head + fromY], associatedWith: nil)) }
      else { changes.append(.remove(offset: head + fromX, element: old[head + fromX], associatedWith: nil)) }
      (x, y) = (fromX, fromY)
      d -= 1
    }
    return CollectionDifference(_checked: changes)
  }
}
extension BidirectionalCollection where Element: Equatable {
  public func difference<C: BidirectionalCollection>(from other: C) -> CollectionDifference<Element> where C.Element == Element {
    return difference(from: other, by: ==)
  }
}

extension RangeReplaceableCollection {
  /// This collection with the changes made, or nil when they don't fit it.
  public func applying(_ difference: CollectionDifference<Element>) -> Self? {
    var result = Self()
    var i = startIndex
    var taken = 0, made = 0
    var gone = difference.removals[...], new = difference.insertions[...]
    while true {
      if let c = gone.first, c._parts.offset == taken {
        if i == endIndex { return nil }
        formIndex(after: &i)
        taken += 1
        gone = gone.dropFirst()
      } else if let c = new.first, c._parts.offset == made {
        result.append(c._parts.element)
        made += 1
        new = new.dropFirst()
      } else if i != endIndex {
        result.append(self[i])
        formIndex(after: &i)
        taken += 1
        made += 1
      } else {
        return gone.isEmpty && new.isEmpty ? result : nil
      }
    }
  }
}
