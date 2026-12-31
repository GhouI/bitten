// ContiguousBytes, DataProtocol and the types that conform to them.

public protocol ContiguousBytes {
  func withUnsafeBytes<R>(_ body: (UnsafeRawBufferPointer) throws -> R) rethrows -> R
}

public protocol DataProtocol: RandomAccessCollection where Element == UInt8, SubSequence: DataProtocol {
  associatedtype Regions: BidirectionalCollection
    where Regions.Element: DataProtocol & ContiguousBytes, Regions.Element.SubSequence: ContiguousBytes
  var regions: Regions { get }
  func firstRange<D: DataProtocol, R: RangeExpression>(of: D, in: R) -> Range<Index>? where R.Bound == Index
  func lastRange<D: DataProtocol, R: RangeExpression>(of: D, in: R) -> Range<Index>? where R.Bound == Index
  @discardableResult func copyBytes(to: UnsafeMutableRawBufferPointer) -> Int
  @discardableResult func copyBytes<DestinationType>(to: UnsafeMutableBufferPointer<DestinationType>) -> Int
  @discardableResult func copyBytes(to: UnsafeMutableRawBufferPointer, count: Int) -> Int
  @discardableResult func copyBytes<DestinationType>(to: UnsafeMutableBufferPointer<DestinationType>, count: Int) -> Int
  @discardableResult func copyBytes<R: RangeExpression>(to: UnsafeMutableRawBufferPointer, from: R) -> Int where R.Bound == Index
  @discardableResult func copyBytes<DestinationType, R: RangeExpression>(to: UnsafeMutableBufferPointer<DestinationType>, from: R) -> Int
    where R.Bound == Index
}

public protocol MutableDataProtocol: DataProtocol, MutableCollection, RangeReplaceableCollection {
  mutating func resetBytes<R: RangeExpression>(in range: R) where R.Bound == Index
}

extension DataProtocol {
  public func firstRange<D: DataProtocol>(of data: D) -> Range<Index>? {
    return firstRange(of: data, in: startIndex..<endIndex)
  }
  public func lastRange<D: DataProtocol>(of data: D) -> Range<Index>? {
    return lastRange(of: data, in: startIndex..<endIndex)
  }

  @discardableResult
  public func copyBytes(to ptr: UnsafeMutableRawBufferPointer) -> Int { return copyBytes(to: ptr, from: startIndex..<endIndex) }
  @discardableResult
  public func copyBytes<D>(to ptr: UnsafeMutableBufferPointer<D>) -> Int { return copyBytes(to: ptr, from: startIndex..<endIndex) }
  @discardableResult
  public func copyBytes(to ptr: UnsafeMutableRawBufferPointer, count: Int) -> Int {
    return copyBytes(to: ptr, from: startIndex..<index(startIndex, offsetBy: count))
  }
  @discardableResult
  public func copyBytes<D>(to ptr: UnsafeMutableBufferPointer<D>, count: Int) -> Int {
    return copyBytes(to: ptr, from: startIndex..<index(startIndex, offsetBy: count))
  }
  @discardableResult
  public func copyBytes<R: RangeExpression>(to ptr: UnsafeMutableRawBufferPointer, from range: R) -> Int where R.Bound == Index {
    precondition(ptr.baseAddress != nil || ptr.count == 0)
    let r = range.relative(to: self)
    var written = 0
    var i = r.lowerBound
    while i != r.upperBound && written < ptr.count {
      ptr[written] = self[i]
      written += 1
      i = index(after: i)
    }
    return written
  }
  @discardableResult
  public func copyBytes<D, R: RangeExpression>(to ptr: UnsafeMutableBufferPointer<D>, from range: R) -> Int where R.Bound == Index {
    return copyBytes(to: UnsafeMutableRawBufferPointer(start: ptr.baseAddress, count: ptr.count * MemoryLayout<D>.stride), from: range)
  }

  internal func _matches<D: DataProtocol>(_ data: D, at i: Index) -> Bool {
    var a = i
    var b = data.startIndex
    while b != data.endIndex {
      if a == endIndex || self[a] != data[b] { return false }
      a = index(after: a)
      b = data.index(after: b)
    }
    return true
  }

  public func firstRange<D: DataProtocol, R: RangeExpression>(of data: D, in range: R) -> Range<Index>? where R.Bound == Index {
    let r = range.relative(to: self)
    let n = data.count
    if n == 0 || distance(from: r.lowerBound, to: r.upperBound) < n { return nil }
    var i = r.lowerBound
    let last = index(r.upperBound, offsetBy: -n)
    while true {
      if _matches(data, at: i) { return i..<index(i, offsetBy: n) }
      if i == last { return nil }
      i = index(after: i)
    }
  }
  public func lastRange<D: DataProtocol, R: RangeExpression>(of data: D, in range: R) -> Range<Index>? where R.Bound == Index {
    let r = range.relative(to: self)
    let n = data.count
    if n == 0 || distance(from: r.lowerBound, to: r.upperBound) < n { return nil }
    var i = index(r.upperBound, offsetBy: -n)
    while true {
      if _matches(data, at: i) { return i..<index(i, offsetBy: n) }
      if i == r.lowerBound { return nil }
      i = index(before: i)
    }
  }
}

extension DataProtocol where Self: ContiguousBytes {
  public func copyBytes<D, R: RangeExpression>(to ptr: UnsafeMutableBufferPointer<D>, from range: R) where R.Bound == Index {
    _ = copyBytes(to: UnsafeMutableRawBufferPointer(start: ptr.baseAddress, count: ptr.count * MemoryLayout<D>.stride), from: range)
  }
}

extension MutableDataProtocol {
  public mutating func resetBytes<R: RangeExpression>(in range: R) where R.Bound == Index {
    let r = range.relative(to: self)
    var i = r.lowerBound
    while i != r.upperBound {
      self[i] = 0
      i = index(after: i)
    }
  }
}

// Conformances of the standard library's buffers.
extension UnsafeRawBufferPointer: DataProtocol {
  public var regions: CollectionOfOne<UnsafeRawBufferPointer> { return CollectionOfOne(self) }
}
extension UnsafeRawBufferPointer: ContiguousBytes {
  public func withUnsafeBytes<R>(_ body: (UnsafeRawBufferPointer) throws -> R) rethrows -> R { return try body(self) }
}
extension UnsafeMutableRawBufferPointer: ContiguousBytes {
  public func withUnsafeBytes<R>(_ body: (UnsafeRawBufferPointer) throws -> R) rethrows -> R {
    return try body(UnsafeRawBufferPointer(self))
  }
}
extension UnsafeBufferPointer: ContiguousBytes where Element == UInt8 {
  public func withUnsafeBytes<R>(_ body: (UnsafeRawBufferPointer) throws -> R) rethrows -> R { return try body(UnsafeRawBufferPointer(self)) }
}
extension UnsafeMutableBufferPointer: ContiguousBytes where Element == UInt8 {
  public func withUnsafeBytes<R>(_ body: (UnsafeRawBufferPointer) throws -> R) rethrows -> R { return try body(UnsafeRawBufferPointer(self)) }
}
extension CollectionOfOne: ContiguousBytes where Element == UInt8 {
  public func withUnsafeBytes<R>(_ body: (UnsafeRawBufferPointer) throws -> R) rethrows -> R {
    var byte = self[startIndex]
    return try Swift.withUnsafeBytes(of: &byte, body)
  }
}
extension EmptyCollection: ContiguousBytes where Element == UInt8 {
  public func withUnsafeBytes<R>(_ body: (UnsafeRawBufferPointer) throws -> R) rethrows -> R {
    return try body(UnsafeRawBufferPointer(start: nil, count: 0))
  }
}
extension UnsafeBufferPointer: DataProtocol where Element == UInt8 {
  public var regions: CollectionOfOne<UnsafeBufferPointer<UInt8>> { return CollectionOfOne(self) }
}
extension CollectionOfOne: DataProtocol where Element == UInt8 {
  public var regions: CollectionOfOne<Data> { return CollectionOfOne<Data>(Data([self[startIndex]])) }
}
extension EmptyCollection: DataProtocol where Element == UInt8 {
  public var regions: EmptyCollection<Data> { return EmptyCollection<Data>() }
}
extension Array: ContiguousBytes where Element == UInt8 {}
extension ArraySlice: ContiguousBytes where Element == UInt8 {}
extension ContiguousArray: ContiguousBytes where Element == UInt8 {}
extension Array: DataProtocol where Element == UInt8 {
  public var regions: CollectionOfOne<Array<UInt8>> { return CollectionOfOne(self) }
}
extension ArraySlice: DataProtocol where Element == UInt8 {
  public var regions: CollectionOfOne<ArraySlice<UInt8>> { return CollectionOfOne(self) }
}
extension ContiguousArray: DataProtocol where Element == UInt8 {
  public var regions: CollectionOfOne<ContiguousArray<UInt8>> { return CollectionOfOne(self) }
}
extension Array: MutableDataProtocol where Element == UInt8 {}
extension ContiguousArray: MutableDataProtocol where Element == UInt8 {}
extension Slice: ContiguousBytes where Base: ContiguousBytes {
  public func withUnsafeBytes<R>(_ body: (UnsafeRawBufferPointer) throws -> R) rethrows -> R {
    let offset = base.distance(from: base.startIndex, to: startIndex)
    let n = base.distance(from: startIndex, to: endIndex)
    return try base.withUnsafeBytes { try body(UnsafeRawBufferPointer(rebasing: $0[offset..<(offset + n)])) }
  }
}
extension Slice: DataProtocol where Base: DataProtocol {
  public typealias Regions = [Base.Regions.Element.SubSequence]
  public var regions: [Base.Regions.Element.SubSequence] {
    // The parts of each region of the base that fall inside this slice.
    var out: [Base.Regions.Element.SubSequence] = []
    var offset = 0
    let lo = base.distance(from: base.startIndex, to: startIndex)
    let hi = base.distance(from: base.startIndex, to: endIndex)
    for region in base.regions {
      let n = region.count
      let a = Swift.max(lo, offset), b = Swift.min(hi, offset + n)
      if a < b {
        let s = region.index(region.startIndex, offsetBy: a - offset)
        let e = region.index(region.startIndex, offsetBy: b - offset)
        out.append(region[s..<e])
      }
      offset += n
    }
    return out
  }
}
