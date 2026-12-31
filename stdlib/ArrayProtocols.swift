// What the array types and their buffers share, for code generic over them:
// the standard library's own algorithms, as programs have them inlined.

@usableFromInline
internal protocol _ArrayBufferProtocol: MutableCollection, RandomAccessCollection where Indices == Range<Int> {
  init()
  init(_buffer: _ContiguousArrayBuffer<Element>, shiftedToStartIndex: Int)
  init(copying buffer: Self)
  @discardableResult
  __consuming func _copyContents(subRange bounds: Range<Int>, initializing target: UnsafeMutablePointer<Element>)
    -> UnsafeMutablePointer<Element>
  mutating func requestUniqueMutableBackingBuffer(minimumCapacity: Int) -> _ContiguousArrayBuffer<Element>?
  mutating func isMutableAndUniquelyReferenced() -> Bool
  func requestNativeBuffer() -> _ContiguousArrayBuffer<Element>?
  mutating func replaceSubrange<C>(_ subrange: Range<Int>, with newCount: Int, elementsOf newValues: __owned C)
    where C: Collection, C.Element == Element
  subscript(bounds: Range<Int>) -> _SliceBuffer<Element> { get }
  func withUnsafeBufferPointer<R>(_ body: (UnsafeBufferPointer<Element>) throws -> R) rethrows -> R
  mutating func withUnsafeMutableBufferPointer<R>(_ body: (UnsafeMutableBufferPointer<Element>) throws -> R) rethrows -> R
  override var count: Int { get set }
  var capacity: Int { get }
  var owner: AnyObject { get }
  var firstElementAddress: UnsafeMutablePointer<Element> { get }
  var firstElementAddressIfContiguous: UnsafeMutablePointer<Element>? { get }
  var subscriptBaseAddress: UnsafeMutablePointer<Element> { get }
  var identity: UnsafeRawPointer { get }
}

extension _ArrayBufferProtocol {
  @inlinable internal var subscriptBaseAddress: UnsafeMutablePointer<Element> { return firstElementAddress }

  /// Unique native storage of this one's elements, with room for some more.
  @inlinable
  internal func _nativeCopy(minimumCapacity: Int) -> _ContiguousArrayBuffer<Element> {
    let new = _ContiguousArrayBuffer<Element>(_uninitializedCount: count, minimumCapacity: minimumCapacity)
    _copyContents(subRange: startIndex..<endIndex, initializing: new.firstElementAddress)
    return new
  }
  @inline(never) @inlinable
  internal init(copying buffer: Self) {
    self.init(_buffer: buffer._nativeCopy(minimumCapacity: buffer.count), shiftedToStartIndex: buffer.startIndex)
  }
  /// Leaves the buffer unique, native and at least this large.
  @inline(never) @inlinable
  internal mutating func _outlinedMakeUniqueBuffer(bufferCount: Int) {
    if requestUniqueMutableBackingBuffer(minimumCapacity: bufferCount) != nil { return }
    let capacity = _growArrayCapacity(oldCapacity: self.capacity, minimumCapacity: bufferCount, growForAppend: true)
    self = Self(_buffer: _nativeCopy(minimumCapacity: capacity), shiftedToStartIndex: startIndex)
  }
  @inlinable
  internal mutating func replaceSubrange<C>(_ subrange: Range<Int>, with newCount: Int, elementsOf newValues: __owned C)
  where C: Collection, C.Element == Element {
    let elements = subscriptBaseAddress
    let hole = elements + subrange.lowerBound
    let removed = subrange.upperBound - subrange.lowerBound, tail = endIndex - subrange.upperBound
    hole.deinitialize(count: removed)
    if newCount != removed {
      (hole + newCount).moveInitialize(from: elements + subrange.upperBound, count: tail)
      count += newCount - removed
    }
    var i = newValues.startIndex
    for n in 0..<newCount {
      (hole + n).initialize(to: newValues[i])
      newValues.formIndex(after: &i)
    }
    _precondition(i == newValues.endIndex, "invalid Collection: count differed in successive traversals")
  }
}

extension _ArrayBuffer: _ArrayBufferProtocol {
  @usableFromInline internal typealias Index = Int
  @usableFromInline internal typealias Indices = Range<Int>
  @usableFromInline internal typealias SubSequence = _SliceBuffer<Element>
  @usableFromInline internal typealias Iterator = IndexingIterator<_ArrayBuffer<Element>>
  @inlinable internal subscript(bounds: Range<Int>) -> _SliceBuffer<Element> {
    get {
      _typeCheck(bounds)
      if _fastPath(_isNative) { return _native[bounds] }
      return unsafeBitCast(_nonNative[bounds], to: _SliceBuffer<Element>.self)
    }
    set { _writeBackMutableSlice(&self, bounds: bounds, slice: newValue) }
  }
  @inlinable
  internal mutating func requestUniqueMutableBackingBuffer(minimumCapacity: Int) -> NativeBuffer? {
    return isUniquelyReferenced() && capacity >= minimumCapacity ? _nativeTypeChecked : nil
  }
  @inlinable
  internal mutating func withUnsafeMutableBufferPointer<R>(_ body: (UnsafeMutableBufferPointer<Element>) throws -> R) rethrows -> R {
    defer { _fixLifetime(self) }
    return try body(UnsafeMutableBufferPointer(start: firstElementAddress, count: count))
  }
}

extension _ContiguousArrayBuffer: _ArrayBufferProtocol {
  @usableFromInline internal typealias Index = Int
  @usableFromInline internal typealias Indices = Range<Int>
  @usableFromInline internal typealias SubSequence = _SliceBuffer<Element>
  @usableFromInline internal typealias Iterator = IndexingIterator<_ContiguousArrayBuffer<Element>>
  @inlinable internal init(_buffer buffer: _ContiguousArrayBuffer<Element>, shiftedToStartIndex: Int) {
    _precondition(shiftedToStartIndex == 0, "shiftedToStartIndex must be 0")
    self = buffer
  }
  @inlinable internal subscript(bounds: Range<Int>) -> _SliceBuffer<Element> {
    get {
      return _SliceBuffer(owner: _storage, subscriptBaseAddress: firstElementAddress, indices: bounds, hasNativeBuffer: true)
    }
    set { _writeBackMutableSlice(&self, bounds: bounds, slice: newValue) }
  }
  @inlinable
  internal mutating func requestUniqueMutableBackingBuffer(minimumCapacity: Int) -> _ContiguousArrayBuffer<Element>? {
    return isUniquelyReferenced() && capacity >= minimumCapacity ? self : nil
  }
}

extension _SliceBuffer: _ArrayBufferProtocol {
  @usableFromInline internal typealias Index = Int
  @usableFromInline internal typealias Indices = Range<Int>
  @usableFromInline internal typealias SubSequence = _SliceBuffer<Element>
  @usableFromInline internal typealias Iterator = IndexingIterator<_SliceBuffer<Element>>
  @inlinable internal subscript(bounds: Range<Int>) -> _SliceBuffer<Element> {
    get { return _SliceBuffer(owner: owner, subscriptBaseAddress: subscriptBaseAddress, indices: bounds, hasNativeBuffer: _hasNativeBuffer) }
    set { _writeBackMutableSlice(&self, bounds: bounds, slice: newValue) }
  }
  @inlinable internal mutating func isMutableAndUniquelyReferenced() -> Bool { return _hasNativeBuffer && isUniquelyReferenced() }
  @inlinable internal func requestNativeBuffer() -> NativeBuffer? {
    if !_hasNativeBuffer { return nil }
    let native = nativeBuffer
    return native.firstElementAddress == firstElementAddress && native.count == count ? native : nil
  }
  @inlinable
  internal mutating func requestUniqueMutableBackingBuffer(minimumCapacity: Int) -> NativeBuffer? {
    return _ownsWholeNativeStorage() && nativeBuffer.capacity >= minimumCapacity ? nativeBuffer : nil
  }
  @inlinable
  internal mutating func withUnsafeMutableBufferPointer<R>(_ body: (UnsafeMutableBufferPointer<Element>) throws -> R) rethrows -> R {
    defer { _fixLifetime(self) }
    return try body(UnsafeMutableBufferPointer(start: firstElementAddress, count: count))
  }
}

@usableFromInline
internal protocol _ArrayProtocol: RangeReplaceableCollection, ExpressibleByArrayLiteral where Indices == Range<Int> {
  var capacity: Int { get }
  var _owner: AnyObject? { get }
  var _baseAddressIfContiguous: UnsafeMutablePointer<Element>? { get }
  override mutating func reserveCapacity(_ minimumCapacity: Int)
  override mutating func insert(_ newElement: __owned Element, at i: Int)
  @discardableResult
  override mutating func remove(at index: Int) -> Element
  associatedtype _Buffer: _ArrayBufferProtocol where _Buffer.Element == Element
  init(_ buffer: _Buffer)
  var _buffer: _Buffer { get }
}
extension _ArrayProtocol {
  @inlinable
  public __consuming func filter(_ isIncluded: (Element) throws -> Bool) rethrows -> [Element] {
    var kept = ContiguousArray<Element>()
    for e in self where try isIncluded(e) { kept.append(e) }
    return Array(kept)
  }
}
extension Array: _ArrayProtocol {
  @inlinable internal init(_ buffer: _Buffer) { self.init(_buffer: buffer) }
}
extension ContiguousArray: _ArrayProtocol {
  @inlinable internal var _owner: AnyObject? { return _buffer.owner }
  @inlinable internal var _baseAddressIfContiguous: UnsafeMutablePointer<Element>? { return _buffer.firstElementAddressIfContiguous }
  @inlinable internal init(_ buffer: _Buffer) { self.init(_buffer: buffer) }
}
extension ArraySlice: _ArrayProtocol {
  @inlinable internal var _owner: AnyObject? { return _buffer.owner }
  @inlinable internal var _baseAddressIfContiguous: UnsafeMutablePointer<Element>? { return _buffer.firstElementAddressIfContiguous }
  @inlinable internal init(_ buffer: _Buffer) { self.init(_buffer: buffer) }
}

/// Sets the elements of a range to a slice's, which must be as many.
@inlinable
internal func _writeBackMutableSlice<C, Slice_>(_ self_: inout C, bounds: Range<C.Index>, slice: Slice_)
where C: MutableCollection, Slice_: Collection, C.Element == Slice_.Element, C.Index == Slice_.Index {
  var i = bounds.lowerBound, j = slice.startIndex
  while i != bounds.upperBound, j != slice.endIndex {
    self_[i] = slice[j]
    self_.formIndex(after: &i)
    slice.formIndex(after: &j)
  }
  _precondition(i == bounds.upperBound,
                "Cannot replace a slice of a MutableCollection with a slice of a smaller size")
  _precondition(j == slice.endIndex,
                "Cannot replace a slice of a MutableCollection with a slice of a larger size")
}
