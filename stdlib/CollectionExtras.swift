// The ends of sequences and bidirectional collections, and smaller things
// the protocols and types offer beside their core.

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

extension AnySequence {
  @inlinable public __consuming func dropFirst(_ n: Int = 1) -> AnySequence<Element> { return AnySequence(_box: _box._dropFirst(n)) }
  @inlinable public __consuming func dropLast(_ n: Int = 1) -> [Element] { return _box._dropLast(n) }
  @inlinable public __consuming func prefix(_ maxLength: Int = 0) -> AnySequence<Element> { return AnySequence(_box: _box._prefix(maxLength)) }
  @inlinable public __consuming func suffix(_ maxLength: Int) -> [Element] { return _box._suffix(maxLength) }
  @inlinable public __consuming func _copyToContiguousArray() -> ContiguousArray<Element> { return _box.__copyToContiguousArray() }
}

/// An iterator is its own sequence.
extension Sequence where Self.Iterator == Self {
  @inlinable public __consuming func makeIterator() -> Self { return self }
}

extension Collection {
  /// Moves an index, unless the limit is in the way: then it is the limit.
  @inlinable public func formIndex(_ i: inout Index, offsetBy distance: Int, limitedBy limit: Index) -> Bool {
    if let moved = index(i, offsetBy: distance, limitedBy: limit) {
      i = moved
      return true
    }
    i = limit
    return false
  }
}

// A collection that is its own slice drops its ends by slicing.
extension Collection where SubSequence == Self {
  @inlinable @discardableResult public mutating func removeFirst() -> Element {
    _precondition(!isEmpty, "Can't remove items from an empty collection")
    let element = first!
    self = self[index(after: startIndex)..<endIndex]
    return element
  }
  @inlinable public mutating func removeFirst(_ k: Int) {
    if k == 0 { return }
    _precondition(k >= 0, "Number of elements to remove should be non-negative")
    guard let i = index(startIndex, offsetBy: k, limitedBy: endIndex) else {
      _preconditionFailure("Can't remove more items from a collection than it contains")
    }
    self = self[i..<endIndex]
  }
}
extension RangeReplaceableCollection where Self: BidirectionalCollection, SubSequence == Self {
  @inlinable @discardableResult public mutating func removeLast() -> Element {
    _precondition(!isEmpty, "Can't remove last element from an empty collection")
    if let result = _customRemoveLast() { return result }
    return remove(at: index(before: endIndex))
  }
  @inlinable public mutating func removeLast(_ k: Int) {
    if k == 0 { return }
    _precondition(k >= 0, "Number of elements to remove should be non-negative")
    if _customRemoveLast(k) { return }
    let end = endIndex
    guard let start = index(end, offsetBy: -k, limitedBy: startIndex) else {
      _preconditionFailure("Can't remove more items from a collection than it contains")
    }
    removeSubrange(start..<end)
  }
}
extension RangeReplaceableCollection {
  @inlinable public mutating func replaceSubrange<C: Collection, R: RangeExpression>(_ subrange: R, with newElements: __owned C)
  where C.Element == Element, R.Bound == Index {
    replaceSubrange(subrange.relative(to: self), with: newElements)
  }
}
extension MutableCollection {
  @inlinable public subscript(x: (UnboundedRange_) -> ()) -> SubSequence {
    get { return self[startIndex...] }
    set { self[startIndex...] = newValue }
  }
}

// ---- numbered elements of a collection ---------------------------------------------------

extension EnumeratedSequence: Collection where Base: Collection {
  public typealias Element = (offset: Int, element: Base.Element)
  @frozen public struct Index {
    public let base: Base.Index
    /// The offset, or 0 for a start and the count for an end not worked
    /// out: an end is recognized by its base index alone.
    @usableFromInline internal let _offset: Int
    @inlinable internal init(base: Base.Index, offset: Int) {
      self.base = base
      _offset = offset
    }
  }
  @inlinable public var startIndex: Index { return Index(base: _base.startIndex, offset: 0) }
  @inlinable public var endIndex: Index { return Index(base: _base.endIndex, offset: 0) }
  @inlinable public var count: Int { return _base.count }
  @inlinable public var isEmpty: Bool { return _base.isEmpty }
  @inlinable internal func _offset(of i: Index) -> Int { return i.base == _base.endIndex ? _base.count : i._offset }
  @inlinable public func distance(from start: Index, to end: Index) -> Int {
    return start.base == _base.endIndex || end.base == _base.endIndex ? _base.distance(from: start.base, to: end.base)
      : end._offset - start._offset
  }
  @inlinable public func index(after i: Index) -> Index { return Index(base: _base.index(after: i.base), offset: i._offset + 1) }
  @inlinable public func index(_ i: Index, offsetBy distance: Int) -> Index {
    return Index(base: _base.index(i.base, offsetBy: distance), offset: _offset(of: i) + distance)
  }
  @inlinable public func index(_ i: Index, offsetBy distance: Int, limitedBy limit: Index) -> Index? {
    return _base.index(i.base, offsetBy: distance, limitedBy: limit.base).map { Index(base: $0, offset: _offset(of: i) + distance) }
  }
  @inlinable public subscript(i: Index) -> Element { return (offset: i._offset, element: _base[i.base]) }
}
extension EnumeratedSequence.Index: Comparable where Base: Collection {
  @inlinable public static func == (a: EnumeratedSequence.Index, b: EnumeratedSequence.Index) -> Bool { return a.base == b.base }
  @inlinable public static func < (a: EnumeratedSequence.Index, b: EnumeratedSequence.Index) -> Bool { return a.base < b.base }
}
extension EnumeratedSequence: BidirectionalCollection where Base: BidirectionalCollection {
  @inlinable public func index(before i: Index) -> Index { return Index(base: _base.index(before: i.base), offset: _offset(of: i) - 1) }
}
extension EnumeratedSequence: RandomAccessCollection where Base: RandomAccessCollection {}

// ---- joined collections as collections -----------------------------------------------------

public typealias FlattenCollection<T: Collection> = FlattenSequence<T> where T.Element: Collection

extension FlattenSequence where Base: Collection, Base.Element: Collection {
  /// A place in the outer collection and one in the element there, which
  /// is never that element's end; the end has none.
  @frozen public struct Index {
    @usableFromInline internal let _outer: Base.Index
    @usableFromInline internal let _inner: Base.Element.Index?
    @inlinable internal init(_ outer: Base.Index, _ inner: Base.Element.Index?) {
      _outer = outer
      _inner = inner
    }
  }
}
extension FlattenSequence.Index: Equatable where Base: Collection, Base.Element: Collection {
  @inlinable public static func == (a: FlattenSequence<Base>.Index, b: FlattenSequence<Base>.Index) -> Bool {
    return a._outer == b._outer && a._inner == b._inner
  }
}
extension FlattenSequence.Index: Comparable where Base: Collection, Base.Element: Collection {
  @inlinable public static func < (a: FlattenSequence<Base>.Index, b: FlattenSequence<Base>.Index) -> Bool {
    if a._outer != b._outer { return a._outer < b._outer }
    guard let x = a._inner, let y = b._inner else { return false }
    return x < y
  }
}
extension FlattenSequence.Index: Hashable
where Base: Collection, Base.Element: Collection, Base.Index: Hashable, Base.Element.Index: Hashable {
  @inlinable public func hash(into hasher: inout Hasher) {
    hasher.combine(_outer)
    hasher.combine(_inner)
  }
}
extension FlattenSequence: Collection where Base: Collection, Base.Element: Collection {
  /// The first element at or after an outer place.
  @inlinable internal func _first(from outer: Base.Index) -> Index {
    var outer = outer
    while outer != _base.endIndex {
      let inner = _base[outer]
      if !inner.isEmpty { return Index(outer, inner.startIndex) }
      _base.formIndex(after: &outer)
    }
    return endIndex
  }
  @inlinable public var startIndex: Index { return _first(from: _base.startIndex) }
  @inlinable public var endIndex: Index { return Index(_base.endIndex, nil) }
  @inlinable public func index(after i: Index) -> Index {
    let inner = _base[i._outer]
    let next = inner.index(after: i._inner!)
    return next == inner.endIndex ? _first(from: _base.index(after: i._outer)) : Index(i._outer, next)
  }
  @inlinable public func formIndex(after i: inout Index) { i = index(after: i) }
  @inlinable public subscript(position: Index) -> Base.Element.Element { return _base[position._outer][position._inner!] }
  @inlinable public subscript(bounds: Range<Index>) -> Slice<FlattenSequence<Base>> { return Slice(base: self, bounds: bounds) }
}
extension FlattenSequence: BidirectionalCollection where Base: BidirectionalCollection, Base.Element: BidirectionalCollection {
  @inlinable public func index(before i: Index) -> Index {
    var outer = i._outer
    if let inner = i._inner, inner != _base[outer].startIndex { return Index(outer, _base[outer].index(before: inner)) }
    while true {
      _base.formIndex(before: &outer)
      let inner = _base[outer]
      if !inner.isEmpty { return Index(outer, inner.index(before: inner.endIndex)) }
    }
  }
  @inlinable public func formIndex(before i: inout Index) { i = index(before: i) }
}

// ---- lazy ones -------------------------------------------------------------------------------

extension LazySequenceProtocol {
  @inlinable public func flatMap<SegmentOfResult: Sequence>(_ transform: @escaping (Elements.Element) -> SegmentOfResult)
    -> LazySequence<FlattenSequence<LazyMapSequence<Elements, SegmentOfResult>>> {
    return map(transform).joined().lazy
  }
}
extension LazyFilterSequence {
  @inlinable public func filter(_ isIncluded: @escaping (Element) -> Bool) -> LazyFilterSequence<Base> {
    let first = _predicate
    return LazyFilterSequence(_base: _base, { first($0) && isIncluded($0) })
  }
}
extension Slice: LazySequenceProtocol where Base: LazySequenceProtocol {}

// ---- values --------------------------------------------------------------------------------

@inlinable public func min<T: Comparable>(_ x: T, _ y: T, _ z: T, _ rest: T...) -> T {
  var least = min(min(x, y), z)
  for v in rest where v < least { least = v }
  return least
}
@inlinable public func max<T: Comparable>(_ x: T, _ y: T, _ z: T, _ rest: T...) -> T {
  var most = max(max(x, y), z)
  for v in rest where v >= most { most = v }
  return most
}
extension Bool: CVarArg { public var _cVarArgEncoding: [Int] { return [self ? 1 : 0] } }
extension Int {
  @inlinable public init(bitPattern pointer: OpaquePointer?) { self.init(bitPattern: UnsafeRawPointer(pointer)) }
}
extension UInt {
  @inlinable public init(bitPattern pointer: OpaquePointer?) { self.init(bitPattern: UnsafeRawPointer(pointer)) }
}
extension Set: ExpressibleByArrayLiteral {
  /// Later copies of an element are dropped.
  @inlinable public init(arrayLiteral elements: Element...) {
    self.init(minimumCapacity: elements.count)
    for e in elements where !contains(e) { insert(e) }
  }
}
extension Array {
  @inlinable internal init(_unsafeUninitializedCapacity capacity: Int,
                           initializingWith initializer: (inout UnsafeMutableBufferPointer<Element>, inout Int) throws -> Void) rethrows {
    try self.init(unsafeUninitializedCapacity: capacity, initializingWith: initializer)
  }
}
extension Dictionary.Keys: CustomStringConvertible, CustomDebugStringConvertible {
  public var description: String { return _makeCollectionDescription(for: self) }
  public var debugDescription: String { return _makeCollectionDescription(for: self, withTypeName: "Dictionary.Keys") }
}
extension Dictionary.Values: CustomStringConvertible, CustomDebugStringConvertible {
  public var description: String { return _makeCollectionDescription(for: self) }
  public var debugDescription: String { return _makeCollectionDescription(for: self, withTypeName: "Dictionary.Values") }
}
/// An address as 0x and all of its digits.
internal func _describe(_ p: Builtin.RawPointer) -> String {
  let digits = String(UInt(Builtin.ptrtoint_Word(p)), radix: 16)
  return "0x" + String(repeating: "0", count: 16 - digits.utf8.count) + digits
}
extension _Pointer {
  public var debugDescription: String { return _describe(_rawValue) }
  public var customMirror: Mirror {
    return Mirror(self, children: ["pointerValue": UInt64(UInt(Builtin.ptrtoint_Word(_rawValue)))])
  }
}
extension OpaquePointer: CustomDebugStringConvertible {
  public var debugDescription: String { return _describe(_rawValue) }
}
extension ObjectIdentifier: CustomDebugStringConvertible {
  public var debugDescription: String { return "ObjectIdentifier(\(_describe(_value)))" }
}
extension UnsafeBufferPointer: CustomDebugStringConvertible {
  public var debugDescription: String {
    return "UnsafeBufferPointer(start: \(_position.map(String.init(describing:)) ?? "nil"), count: \(count))"
  }
}
extension UnsafeMutableBufferPointer: CustomDebugStringConvertible {
  public var debugDescription: String {
    return "UnsafeMutableBufferPointer(start: \(_position.map(String.init(describing:)) ?? "nil"), count: \(count))"
  }
}
extension UnsafeRawBufferPointer: CustomDebugStringConvertible {
  public var debugDescription: String {
    return "UnsafeRawBufferPointer(start: \(_position.map(String.init(describing:)) ?? "nil"), count: \(count))"
  }
}
extension UnsafeMutableRawBufferPointer: CustomDebugStringConvertible {
  public var debugDescription: String {
    return "UnsafeMutableRawBufferPointer(start: \(_position.map(String.init(describing:)) ?? "nil"), count: \(count))"
  }
}
extension Double {
  @inlinable public init?<S: StringProtocol>(_ text: S) { self.init(String(text)) }
}
extension Float {
  @inlinable public init?<S: StringProtocol>(_ text: S) { self.init(String(text)) }
}

/// An offset or address moved up to a multiple of a power of two.
@inlinable internal func _roundUp(_ offset: UInt, toAlignment alignment: Int) -> UInt {
  _precondition(alignment > 0 && alignment & (alignment - 1) == 0, "Alignment must be a power of two")
  let mask = UInt(bitPattern: alignment) &- 1
  return (offset &+ mask) & ~mask
}
@inlinable internal func _roundUp(_ offset: Int, toAlignment alignment: Int) -> Int {
  _precondition(offset >= 0, "Offset must not be negative")
  return Int(_roundUp(UInt(bitPattern: offset), toAlignment: alignment))
}

/// Literals an editor shows as a colour, a picture or a file.
public protocol _ExpressibleByColorLiteral {
  init(_colorLiteralRed red: Float, green: Float, blue: Float, alpha: Float)
}
public protocol _ExpressibleByImageLiteral { init(imageLiteralResourceName path: String) }
public protocol _ExpressibleByFileReferenceLiteral { init(fileReferenceLiteralResourceName path: String) }

// ---- memory ---------------------------------------------------------------------------------

extension UnsafeMutablePointer {
  @available(*, deprecated, renamed: "update(repeating:count:)")
  public func assign(repeating value: Pointee, count: Int) { update(repeating: value, count: count) }
  @available(*, deprecated, renamed: "update(from:count:)")
  public func assign(from source: UnsafePointer<Pointee>, count: Int) { update(from: source, count: count) }
}
extension UnsafeMutableBufferPointer {
  @available(*, deprecated, renamed: "update(repeating:)")
  public func assign(repeating value: Element) { baseAddress?.update(repeating: value, count: count) }
}
extension UnsafeRawBufferPointer {
  @inlinable public init<T>(_ buffer: UnsafeMutableBufferPointer<T>) {
    self.init(start: UnsafeRawPointer(buffer.baseAddress), count: buffer.count * MemoryLayout<T>.stride)
  }
}
extension UnsafeMutableRawBufferPointer {
  @inlinable public func copyMemory(from source: UnsafeRawBufferPointer) {
    _precondition(source.count <= count, "UnsafeMutableRawBufferPointer.copyMemory source has too many elements")
    if let to = baseAddress, let from = source.baseAddress { to.copyMemory(from: from, byteCount: source.count) }
  }
  @inlinable public func copyBytes<C: Collection>(from source: C) where C.Element == UInt8 {
    var i = source.startIndex
    _precondition(source.count <= count, "UnsafeMutableRawBufferPointer.copyBytes source has too many elements")
    for n in 0..<source.count {
      baseAddress!.storeBytes(of: source[i], toByteOffset: n, as: UInt8.self)
      source.formIndex(after: &i)
    }
  }
  @discardableResult
  public func initializeMemory<T>(as type: T.Type, repeating value: T) -> UnsafeMutableBufferPointer<T> {
    guard let base = baseAddress else { return UnsafeMutableBufferPointer(start: nil, count: 0) }
    let n = count / MemoryLayout<T>.stride
    return UnsafeMutableBufferPointer(start: base.initializeMemory(as: type, repeating: value, count: n), count: n)
  }
}
