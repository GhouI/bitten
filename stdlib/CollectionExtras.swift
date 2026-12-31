// The ends of sequences and bidirectional collections.

extension Sequence {
  /// The last elements, at most maxLength of them.
  @inlinable public __consuming func suffix(_ maxLength: Int) -> [Element] {
    _precondition(maxLength >= 0, "Can't take a suffix of negative length from a sequence")
    let all = ContiguousArray(self)
    return Array(all[(Swift.max(0, all.count - maxLength))...])
  }
  /// Everything but the last k elements.
  @inlinable public __consuming func dropLast(_ k: Int = 1) -> [Element] {
    _precondition(k >= 0, "Can't drop a negative number of elements from a sequence")
    let all = ContiguousArray(self)
    return Array(all[..<Swift.max(0, all.count - k)])
  }
  @inlinable public func elementsEqual<OtherSequence: Sequence>(
    _ other: OtherSequence, by areEquivalent: (Element, OtherSequence.Element) throws -> Bool
  ) rethrows -> Bool {
    var a = makeIterator(), b = other.makeIterator()
    while true {
      switch (a.next(), b.next()) {
      case (let x?, let y?): if try !areEquivalent(x, y) { return false }
      case (nil, nil): return true
      default: return false
      }
    }
  }
}

extension BidirectionalCollection {
  @inlinable public func last(where predicate: (Element) throws -> Bool) rethrows -> Element? {
    return try lastIndex(where: predicate).map { self[$0] }
  }
  @inlinable public __consuming func dropLast(_ k: Int) -> SubSequence {
    _precondition(k >= 0, "Can't drop a negative number of elements from a collection")
    return self[startIndex..<(index(endIndex, offsetBy: -k, limitedBy: startIndex) ?? startIndex)]
  }
  @inlinable public __consuming func suffix(_ maxLength: Int) -> SubSequence {
    _precondition(maxLength >= 0, "Can't take a suffix of negative length from a collection")
    return self[(index(endIndex, offsetBy: -maxLength, limitedBy: startIndex) ?? startIndex)..<endIndex]
  }
}
