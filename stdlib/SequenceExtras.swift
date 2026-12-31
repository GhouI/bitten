// Sequence and Collection algorithms beyond the core: prefix and drop
// while a predicate holds, prefix tests, lexicographic order, counting,
// unfolding sequences, type-erased sequences, and comparison of tuples.
// The structs are @frozen with Apple's stored properties, since programs
// inline their iteration.

// MARK: - prefix(while:) and drop(while:)

extension Sequence {
  @inlinable
  public __consuming func prefix(while predicate: (Element) throws -> Bool) rethrows -> [Element] {
    var result: [Element] = []
    for e in self {
      guard try predicate(e) else { break }
      result.append(e)
    }
    return result
  }
  @inlinable
  public __consuming func drop(while predicate: (Element) throws -> Bool) rethrows -> DropWhileSequence<Self> {
    return try DropWhileSequence(self, predicate: predicate)
  }
  @inlinable
  public func starts<PossiblePrefix: Sequence>(
    with possiblePrefix: PossiblePrefix, by areEquivalent: (Element, PossiblePrefix.Element) throws -> Bool
  ) rethrows -> Bool {
    var it = makeIterator()
    for p in possiblePrefix {
      guard let e = it.next(), try areEquivalent(e, p) else { return false }
    }
    return true
  }
  @inlinable
  public func lexicographicallyPrecedes<OtherSequence: Sequence>(
    _ other: OtherSequence, by areInIncreasingOrder: (Element, Element) throws -> Bool
  ) rethrows -> Bool where OtherSequence.Element == Element {
    var a = makeIterator(), b = other.makeIterator()
    while true {
      guard let x = a.next() else { return b.next() != nil }
      guard let y = b.next() else { return false }
      if try areInIncreasingOrder(x, y) { return true }
      if try areInIncreasingOrder(y, x) { return false }
    }
  }
  @inlinable
  public func count(where predicate: (Element) throws -> Bool) rethrows -> Int {
    var n = 0
    for e in self where try predicate(e) { n += 1 }
    return n
  }
}

extension Sequence where Element: Equatable {
  @inlinable
  public func starts<PossiblePrefix: Sequence>(with possiblePrefix: PossiblePrefix) -> Bool
  where PossiblePrefix.Element == Element {
    return starts(with: possiblePrefix, by: ==)
  }
}

extension Sequence where Element: Comparable {
  @inlinable
  public func lexicographicallyPrecedes<OtherSequence: Sequence>(_ other: OtherSequence) -> Bool
  where OtherSequence.Element == Element {
    return lexicographicallyPrecedes(other, by: <)
  }
}

extension Collection {
  @inlinable
  public __consuming func prefix(while predicate: (Element) throws -> Bool) rethrows -> SubSequence {
    var end = startIndex
    while end != endIndex, try predicate(self[end]) { formIndex(after: &end) }
    return self[startIndex..<end]
  }
  @inlinable
  public __consuming func drop(while predicate: (Element) throws -> Bool) rethrows -> SubSequence {
    var start = startIndex
    while start != endIndex, try predicate(self[start]) { formIndex(after: &start) }
    return self[start..<endIndex]
  }
}

@frozen
public struct DropWhileSequence<Base: Sequence> {
  public typealias Element = Base.Element
  @usableFromInline internal var _iterator: Base.Iterator
  @usableFromInline internal var _nextElement: Element?
  @inlinable
  internal init(iterator: Base.Iterator, predicate: (Element) throws -> Bool) rethrows {
    _iterator = iterator
    _nextElement = _iterator.next()
    while let x = _nextElement, try predicate(x) { _nextElement = _iterator.next() }
  }
  @inlinable
  internal init(_ base: Base, predicate: (Element) throws -> Bool) rethrows {
    try self.init(iterator: base.makeIterator(), predicate: predicate)
  }
}
extension DropWhileSequence {
  @frozen
  public struct Iterator {
    @usableFromInline internal var _iterator: Base.Iterator
    @usableFromInline internal var _nextElement: Element?
    @inlinable internal init(_ iterator: Base.Iterator, nextElement: Element?) {
      _iterator = iterator
      _nextElement = nextElement
    }
  }
}
extension DropWhileSequence.Iterator: IteratorProtocol {
  public typealias Element = Base.Element
  @inlinable public mutating func next() -> Element? {
    guard let next = _nextElement else { return nil }
    _nextElement = _iterator.next()
    return next
  }
}
extension DropWhileSequence: Sequence {
  @inlinable public func makeIterator() -> Iterator { return Iterator(_iterator, nextElement: _nextElement) }
}

// MARK: - lazy prefix(while:) and drop(while:)

@frozen
public struct LazyPrefixWhileSequence<Base: Sequence> {
  public typealias Element = Base.Element
  @usableFromInline internal var _base: Base
  @usableFromInline internal let _predicate: (Element) -> Bool
  @inlinable internal init(_base: Base, predicate: @escaping (Element) -> Bool) {
    self._base = _base
    self._predicate = predicate
  }
}
extension LazyPrefixWhileSequence {
  @frozen
  public struct Iterator {
    @usableFromInline internal var _predicateHasFailed = false
    @usableFromInline internal var _base: Base.Iterator
    @usableFromInline internal let _predicate: (Element) -> Bool
    @inlinable internal init(_base: Base.Iterator, predicate: @escaping (Element) -> Bool) {
      self._base = _base
      self._predicate = predicate
    }
  }
}
extension LazyPrefixWhileSequence.Iterator: IteratorProtocol, Sequence {
  public typealias Element = Base.Element
  @inlinable public mutating func next() -> Base.Element? {
    if !_predicateHasFailed, let next = _base.next() {
      if _predicate(next) { return next }
      _predicateHasFailed = true
    }
    return nil
  }
}
extension LazyPrefixWhileSequence: LazySequenceProtocol {
  public typealias Elements = LazyPrefixWhileSequence
  @inlinable public __consuming func makeIterator() -> Iterator {
    return Iterator(_base: _base.makeIterator(), predicate: _predicate)
  }
}

@frozen
public struct LazyDropWhileSequence<Base: Sequence> {
  public typealias Element = Base.Element
  @usableFromInline internal var _base: Base
  @usableFromInline internal let _predicate: (Element) -> Bool
  @inlinable internal init(_base: Base, predicate: @escaping (Element) -> Bool) {
    self._base = _base
    self._predicate = predicate
  }
}
extension LazyDropWhileSequence {
  @frozen
  public struct Iterator {
    @usableFromInline internal var _predicateHasFailed = false
    @usableFromInline internal var _base: Base.Iterator
    @usableFromInline internal let _predicate: (Element) -> Bool
    @inlinable internal init(_base: Base.Iterator, predicate: @escaping (Element) -> Bool) {
      self._base = _base
      self._predicate = predicate
    }
  }
}
extension LazyDropWhileSequence.Iterator: IteratorProtocol, Sequence {
  public typealias Element = Base.Element
  @inlinable public mutating func next() -> Base.Element? {
    if _predicateHasFailed { return _base.next() }
    while let next = _base.next() {
      if !_predicate(next) {
        _predicateHasFailed = true
        return next
      }
    }
    return nil
  }
}
extension LazyDropWhileSequence: LazySequenceProtocol {
  public typealias Elements = LazyDropWhileSequence
  @inlinable public __consuming func makeIterator() -> Iterator {
    return Iterator(_base: _base.makeIterator(), predicate: _predicate)
  }
}

extension LazySequenceProtocol {
  @inlinable
  public __consuming func prefix(while predicate: @escaping (Elements.Element) -> Bool) -> LazyPrefixWhileSequence<Elements> {
    return LazyPrefixWhileSequence(_base: elements, predicate: predicate)
  }
  @inlinable
  public __consuming func drop(while predicate: @escaping (Elements.Element) -> Bool) -> LazyDropWhileSequence<Elements> {
    return LazyDropWhileSequence(_base: elements, predicate: predicate)
  }
}

// MARK: - sequence(first:next:) and sequence(state:next:)

@frozen
public struct UnfoldSequence<Element, State>: Sequence, IteratorProtocol {
  @usableFromInline internal var _state: State
  @usableFromInline internal let _next: (inout State) -> Element?
  @usableFromInline internal var _done = false
  @inlinable internal init(_state: State, _next: @escaping (inout State) -> Element?) {
    self._state = _state
    self._next = _next
  }
  @inlinable public mutating func next() -> Element? {
    guard !_done else { return nil }
    if let elt = _next(&_state) { return elt }
    _done = true
    return nil
  }
}
public typealias UnfoldFirstSequence<T> = UnfoldSequence<T, (T?, Bool)>

@inlinable
public func sequence<T>(first: T, next: @escaping (T) -> T?) -> UnfoldFirstSequence<T> {
  return sequence(state: (first, true), next: { (state: inout (T?, Bool)) -> T? in
    switch state {
    case (let value, true):
      state.1 = false
      return value
    case (let value?, _):
      let nextValue = next(value)
      state.0 = nextValue
      return nextValue
    case (nil, _):
      return nil
    }
  })
}

@inlinable
public func sequence<T, State>(state: State, next: @escaping (inout State) -> T?) -> UnfoldSequence<T, State> {
  return UnfoldSequence(_state: state, _next: next)
}

// MARK: - AnySequence

@frozen
public struct AnySequence<Element> {
  @usableFromInline internal let _box: _AnySequenceBox<Element>
  @inlinable public init<I: IteratorProtocol>(_ makeUnderlyingIterator: @escaping () -> I) where I.Element == Element {
    self.init(_ClosureBasedSequence(makeUnderlyingIterator))
  }
  @inlinable public init<S: Sequence>(_ base: S) where S.Element == Element { self._box = _SequenceBox(_base: base) }
  @inlinable internal init(_box: _AnySequenceBox<Element>) { self._box = _box }
}
extension AnySequence: Sequence {
  public typealias Iterator = AnyIterator<Element>
  @inlinable public __consuming func makeIterator() -> Iterator { return _box._makeIterator() }
  @inlinable public var underestimatedCount: Int { return _box._underestimatedCount }
  @inlinable public func map<T>(_ transform: (Element) throws -> T) rethrows -> [T] { return try _box._map(transform) }
  @inlinable public func filter(_ isIncluded: (Element) throws -> Bool) rethrows -> [Element] { return try _box._filter(isIncluded) }
  @inlinable public func forEach(_ body: (Element) throws -> Void) rethrows { return try _box._forEach(body) }
}

@usableFromInline
@frozen
internal struct _ClosureBasedSequence<Iterator: IteratorProtocol>: Sequence {
  @usableFromInline internal var _makeUnderlyingIterator: () -> Iterator
  @inlinable internal init(_ makeUnderlyingIterator: @escaping () -> Iterator) { self._makeUnderlyingIterator = makeUnderlyingIterator }
  @inlinable internal func makeIterator() -> Iterator { return _makeUnderlyingIterator() }
}

/// The erased sequence's operations; _SequenceBox implements them over a
/// concrete one, which may have better ways than the general.
@_fixed_layout
@usableFromInline
internal class _AnySequenceBox<Element> {
  @inlinable internal init() {}
  @inlinable deinit {}
  @inlinable internal func _makeIterator() -> AnyIterator<Element> { Builtin.unreachable() }
  @inlinable internal var _underestimatedCount: Int { Builtin.unreachable() }
  @inlinable internal func _map<T>(_ transform: (Element) throws -> T) rethrows -> [T] { Builtin.unreachable() }
  @inlinable internal func _filter(_ isIncluded: (Element) throws -> Bool) rethrows -> [Element] { Builtin.unreachable() }
  @inlinable internal func _forEach(_ body: (Element) throws -> Void) rethrows { Builtin.unreachable() }
  @inlinable internal func __customContainsEquatableElement(_ element: Element) -> Bool? { Builtin.unreachable() }
  @inlinable internal func __copyToContiguousArray() -> ContiguousArray<Element> { Builtin.unreachable() }
  @inlinable internal func _dropFirst(_ n: Int) -> _AnySequenceBox<Element> { Builtin.unreachable() }
  @inlinable internal func _drop(while predicate: (Element) throws -> Bool) rethrows -> _AnySequenceBox<Element> { Builtin.unreachable() }
  @inlinable internal func _dropLast(_ n: Int) -> [Element] { Builtin.unreachable() }
  @inlinable internal func _prefix(_ maxLength: Int) -> _AnySequenceBox<Element> { Builtin.unreachable() }
  @inlinable internal func _prefix(while predicate: (Element) throws -> Bool) rethrows -> [Element] { Builtin.unreachable() }
  @inlinable internal func _suffix(_ maxLength: Int) -> [Element] { Builtin.unreachable() }
}

@_fixed_layout
@usableFromInline
internal final class _SequenceBox<S: Sequence>: _AnySequenceBox<S.Element> {
  @usableFromInline internal var _base: S
  @inlinable internal init(_base: S) { self._base = _base }
  @inlinable deinit {}
  @inlinable internal override func _makeIterator() -> AnyIterator<S.Element> { return AnyIterator(_base.makeIterator()) }
  @inlinable internal override var _underestimatedCount: Int { return _base.underestimatedCount }
  @inlinable internal override func _map<T>(_ transform: (S.Element) throws -> T) rethrows -> [T] { return try _base.map(transform) }
  @inlinable internal override func _filter(_ isIncluded: (S.Element) throws -> Bool) rethrows -> [S.Element] { return try _base.filter(isIncluded) }
  @inlinable internal override func _forEach(_ body: (S.Element) throws -> Void) rethrows { return try _base.forEach(body) }
  @inlinable internal override func __customContainsEquatableElement(_ element: S.Element) -> Bool? {
    return _base._customContainsEquatableElement(element)
  }
  @inlinable internal override func __copyToContiguousArray() -> ContiguousArray<S.Element> { return _base._copyToContiguousArray() }
  @inlinable internal override func _dropFirst(_ n: Int) -> _AnySequenceBox<S.Element> { return _SequenceBox<DropFirstSequence<S>>(_base: _base.dropFirst(n)) }
  @inlinable internal override func _drop(while predicate: (S.Element) throws -> Bool) rethrows -> _AnySequenceBox<S.Element> {
    return _SequenceBox<DropWhileSequence<S>>(_base: try _base.drop(while: predicate))
  }
  @inlinable internal override func _dropLast(_ n: Int) -> [S.Element] { return _base.dropLast(n) }
  @inlinable internal override func _prefix(_ maxLength: Int) -> _AnySequenceBox<S.Element> { return _SequenceBox<PrefixSequence<S>>(_base: _base.prefix(maxLength)) }
  @inlinable internal override func _prefix(while predicate: (S.Element) throws -> Bool) rethrows -> [S.Element] { return try _base.prefix(while: predicate) }
  @inlinable internal override func _suffix(_ maxLength: Int) -> [S.Element] { return _base.suffix(maxLength) }
}

// MARK: - tuple comparison (arities 2 through 6, as Apple's library has)

@inlinable public func == <A: Equatable, B: Equatable>(lhs: (A, B), rhs: (A, B)) -> Bool {
  return lhs.0 == rhs.0 && lhs.1 == rhs.1
}
@inlinable public func != <A: Equatable, B: Equatable>(lhs: (A, B), rhs: (A, B)) -> Bool { return !(lhs == rhs) }
@inlinable public func < <A: Comparable, B: Comparable>(lhs: (A, B), rhs: (A, B)) -> Bool {
  if lhs.0 != rhs.0 { return lhs.0 < rhs.0 }
  return lhs.1 < rhs.1
}
@inlinable public func <= <A: Comparable, B: Comparable>(lhs: (A, B), rhs: (A, B)) -> Bool {
  if lhs.0 != rhs.0 { return lhs.0 < rhs.0 }
  return lhs.1 <= rhs.1
}
@inlinable public func > <A: Comparable, B: Comparable>(lhs: (A, B), rhs: (A, B)) -> Bool { return rhs < lhs }
@inlinable public func >= <A: Comparable, B: Comparable>(lhs: (A, B), rhs: (A, B)) -> Bool { return rhs <= lhs }

@inlinable public func == <A: Equatable, B: Equatable, C: Equatable>(lhs: (A, B, C), rhs: (A, B, C)) -> Bool {
  return lhs.0 == rhs.0 && (lhs.1, lhs.2) == (rhs.1, rhs.2)
}
@inlinable public func != <A: Equatable, B: Equatable, C: Equatable>(lhs: (A, B, C), rhs: (A, B, C)) -> Bool { return !(lhs == rhs) }
@inlinable public func < <A: Comparable, B: Comparable, C: Comparable>(lhs: (A, B, C), rhs: (A, B, C)) -> Bool {
  if lhs.0 != rhs.0 { return lhs.0 < rhs.0 }
  return (lhs.1, lhs.2) < (rhs.1, rhs.2)
}
@inlinable public func <= <A: Comparable, B: Comparable, C: Comparable>(lhs: (A, B, C), rhs: (A, B, C)) -> Bool {
  if lhs.0 != rhs.0 { return lhs.0 < rhs.0 }
  return (lhs.1, lhs.2) <= (rhs.1, rhs.2)
}
@inlinable public func > <A: Comparable, B: Comparable, C: Comparable>(lhs: (A, B, C), rhs: (A, B, C)) -> Bool { return rhs < lhs }
@inlinable public func >= <A: Comparable, B: Comparable, C: Comparable>(lhs: (A, B, C), rhs: (A, B, C)) -> Bool { return rhs <= lhs }

@inlinable public func == <A: Equatable, B: Equatable, C: Equatable, D: Equatable>(lhs: (A, B, C, D), rhs: (A, B, C, D)) -> Bool {
  return lhs.0 == rhs.0 && (lhs.1, lhs.2, lhs.3) == (rhs.1, rhs.2, rhs.3)
}
@inlinable public func != <A: Equatable, B: Equatable, C: Equatable, D: Equatable>(lhs: (A, B, C, D), rhs: (A, B, C, D)) -> Bool { return !(lhs == rhs) }
@inlinable public func < <A: Comparable, B: Comparable, C: Comparable, D: Comparable>(lhs: (A, B, C, D), rhs: (A, B, C, D)) -> Bool {
  if lhs.0 != rhs.0 { return lhs.0 < rhs.0 }
  return (lhs.1, lhs.2, lhs.3) < (rhs.1, rhs.2, rhs.3)
}
@inlinable public func <= <A: Comparable, B: Comparable, C: Comparable, D: Comparable>(lhs: (A, B, C, D), rhs: (A, B, C, D)) -> Bool {
  if lhs.0 != rhs.0 { return lhs.0 < rhs.0 }
  return (lhs.1, lhs.2, lhs.3) <= (rhs.1, rhs.2, rhs.3)
}
@inlinable public func > <A: Comparable, B: Comparable, C: Comparable, D: Comparable>(lhs: (A, B, C, D), rhs: (A, B, C, D)) -> Bool { return rhs < lhs }
@inlinable public func >= <A: Comparable, B: Comparable, C: Comparable, D: Comparable>(lhs: (A, B, C, D), rhs: (A, B, C, D)) -> Bool { return rhs <= lhs }

@inlinable public func == <A: Equatable, B: Equatable, C: Equatable, D: Equatable, E: Equatable>(lhs: (A, B, C, D, E), rhs: (A, B, C, D, E)) -> Bool {
  return lhs.0 == rhs.0 && (lhs.1, lhs.2, lhs.3, lhs.4) == (rhs.1, rhs.2, rhs.3, rhs.4)
}
@inlinable public func != <A: Equatable, B: Equatable, C: Equatable, D: Equatable, E: Equatable>(lhs: (A, B, C, D, E), rhs: (A, B, C, D, E)) -> Bool { return !(lhs == rhs) }
@inlinable public func < <A: Comparable, B: Comparable, C: Comparable, D: Comparable, E: Comparable>(lhs: (A, B, C, D, E), rhs: (A, B, C, D, E)) -> Bool {
  if lhs.0 != rhs.0 { return lhs.0 < rhs.0 }
  return (lhs.1, lhs.2, lhs.3, lhs.4) < (rhs.1, rhs.2, rhs.3, rhs.4)
}
@inlinable public func <= <A: Comparable, B: Comparable, C: Comparable, D: Comparable, E: Comparable>(lhs: (A, B, C, D, E), rhs: (A, B, C, D, E)) -> Bool {
  if lhs.0 != rhs.0 { return lhs.0 < rhs.0 }
  return (lhs.1, lhs.2, lhs.3, lhs.4) <= (rhs.1, rhs.2, rhs.3, rhs.4)
}
@inlinable public func > <A: Comparable, B: Comparable, C: Comparable, D: Comparable, E: Comparable>(lhs: (A, B, C, D, E), rhs: (A, B, C, D, E)) -> Bool { return rhs < lhs }
@inlinable public func >= <A: Comparable, B: Comparable, C: Comparable, D: Comparable, E: Comparable>(lhs: (A, B, C, D, E), rhs: (A, B, C, D, E)) -> Bool { return rhs <= lhs }

@inlinable public func == <A: Equatable, B: Equatable, C: Equatable, D: Equatable, E: Equatable, F: Equatable>(lhs: (A, B, C, D, E, F), rhs: (A, B, C, D, E, F)) -> Bool {
  return lhs.0 == rhs.0 && (lhs.1, lhs.2, lhs.3, lhs.4, lhs.5) == (rhs.1, rhs.2, rhs.3, rhs.4, rhs.5)
}
@inlinable public func != <A: Equatable, B: Equatable, C: Equatable, D: Equatable, E: Equatable, F: Equatable>(lhs: (A, B, C, D, E, F), rhs: (A, B, C, D, E, F)) -> Bool { return !(lhs == rhs) }
@inlinable public func < <A: Comparable, B: Comparable, C: Comparable, D: Comparable, E: Comparable, F: Comparable>(lhs: (A, B, C, D, E, F), rhs: (A, B, C, D, E, F)) -> Bool {
  if lhs.0 != rhs.0 { return lhs.0 < rhs.0 }
  return (lhs.1, lhs.2, lhs.3, lhs.4, lhs.5) < (rhs.1, rhs.2, rhs.3, rhs.4, rhs.5)
}
@inlinable public func <= <A: Comparable, B: Comparable, C: Comparable, D: Comparable, E: Comparable, F: Comparable>(lhs: (A, B, C, D, E, F), rhs: (A, B, C, D, E, F)) -> Bool {
  if lhs.0 != rhs.0 { return lhs.0 < rhs.0 }
  return (lhs.1, lhs.2, lhs.3, lhs.4, lhs.5) <= (rhs.1, rhs.2, rhs.3, rhs.4, rhs.5)
}
@inlinable public func > <A: Comparable, B: Comparable, C: Comparable, D: Comparable, E: Comparable, F: Comparable>(lhs: (A, B, C, D, E, F), rhs: (A, B, C, D, E, F)) -> Bool { return rhs < lhs }
@inlinable public func >= <A: Comparable, B: Comparable, C: Comparable, D: Comparable, E: Comparable, F: Comparable>(lhs: (A, B, C, D, E, F), rhs: (A, B, C, D, E, F)) -> Bool { return rhs <= lhs }

// Empty tuples compare equal.
@inlinable public func == (lhs: (), rhs: ()) -> Bool { return true }
@inlinable public func != (lhs: (), rhs: ()) -> Bool { return false }
@inlinable public func < (lhs: (), rhs: ()) -> Bool { return false }
@inlinable public func <= (lhs: (), rhs: ()) -> Bool { return true }
@inlinable public func > (lhs: (), rhs: ()) -> Bool { return false }
@inlinable public func >= (lhs: (), rhs: ()) -> Bool { return true }
