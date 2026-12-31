// The standard async sequence algorithms: map, filter, compactMap, flatMap,
// prefix, prefix(while:), drop(while:) (each with a throwing form), and
// reduce(into:), min and max.

import Swift

// MARK: - map

public struct AsyncMapSequence<Base: AsyncSequence, Transformed> {
  @usableFromInline let base: Base
  @usableFromInline let transform: (Base.Element) async -> Transformed
  @usableFromInline init(_ base: Base, transform: @escaping (Base.Element) async -> Transformed) {
    self.base = base
    self.transform = transform
  }
}
extension AsyncMapSequence: AsyncSequence {
  public typealias Element = Transformed
  public typealias Failure = Base.Failure
  public struct Iterator: AsyncIteratorProtocol {
    @usableFromInline var baseIterator: Base.AsyncIterator
    @usableFromInline let transform: (Base.Element) async -> Transformed
    @usableFromInline init(_ b: Base.AsyncIterator, transform t: @escaping (Base.Element) async -> Transformed) { baseIterator = b; transform = t }
    @inlinable public mutating func next() async rethrows -> Transformed? {
      guard let e = try await baseIterator.next() else { return nil }
      return await transform(e)
    }
  }
  @inlinable public __consuming func makeAsyncIterator() -> Iterator { return Iterator(base.makeAsyncIterator(), transform: transform) }
}

public struct AsyncThrowingMapSequence<Base: AsyncSequence, Transformed> {
  @usableFromInline let base: Base
  @usableFromInline let transform: (Base.Element) async throws -> Transformed
  @usableFromInline init(_ base: Base, transform: @escaping (Base.Element) async throws -> Transformed) {
    self.base = base
    self.transform = transform
  }
}
extension AsyncThrowingMapSequence: AsyncSequence {
  public typealias Element = Transformed
  public typealias Failure = any Error
  public struct Iterator: AsyncIteratorProtocol {
    @usableFromInline var baseIterator: Base.AsyncIterator
    @usableFromInline let transform: (Base.Element) async throws -> Transformed
    @usableFromInline var finished = false
    @usableFromInline init(_ b: Base.AsyncIterator, transform t: @escaping (Base.Element) async throws -> Transformed) { baseIterator = b; transform = t }
    @inlinable public mutating func next() async throws -> Transformed? {
      guard !finished, let e = try await baseIterator.next() else { return nil }
      do { return try await transform(e) } catch { finished = true; throw error }
    }
  }
  @inlinable public __consuming func makeAsyncIterator() -> Iterator { return Iterator(base.makeAsyncIterator(), transform: transform) }
}

// MARK: - filter

public struct AsyncFilterSequence<Base: AsyncSequence> {
  @usableFromInline let base: Base
  @usableFromInline let isIncluded: (Base.Element) async -> Bool
  @usableFromInline init(_ base: Base, isIncluded: @escaping (Base.Element) async -> Bool) {
    self.base = base
    self.isIncluded = isIncluded
  }
}
extension AsyncFilterSequence: AsyncSequence {
  public typealias Element = Base.Element
  public typealias Failure = Base.Failure
  public struct Iterator: AsyncIteratorProtocol {
    @usableFromInline var baseIterator: Base.AsyncIterator
    @usableFromInline let isIncluded: (Base.Element) async -> Bool
    @usableFromInline init(_ b: Base.AsyncIterator, isIncluded p: @escaping (Base.Element) async -> Bool) { baseIterator = b; isIncluded = p }
    @inlinable public mutating func next() async rethrows -> Base.Element? {
      while let e = try await baseIterator.next() {
        if await isIncluded(e) { return e }
      }
      return nil
    }
  }
  @inlinable public __consuming func makeAsyncIterator() -> Iterator { return Iterator(base.makeAsyncIterator(), isIncluded: isIncluded) }
}

public struct AsyncThrowingFilterSequence<Base: AsyncSequence> {
  @usableFromInline let base: Base
  @usableFromInline let isIncluded: (Base.Element) async throws -> Bool
  @usableFromInline init(_ base: Base, isIncluded: @escaping (Base.Element) async throws -> Bool) {
    self.base = base
    self.isIncluded = isIncluded
  }
}
extension AsyncThrowingFilterSequence: AsyncSequence {
  public typealias Element = Base.Element
  public typealias Failure = any Error
  public struct Iterator: AsyncIteratorProtocol {
    @usableFromInline var baseIterator: Base.AsyncIterator
    @usableFromInline let isIncluded: (Base.Element) async throws -> Bool
    @usableFromInline var finished = false
    @usableFromInline init(_ b: Base.AsyncIterator, isIncluded p: @escaping (Base.Element) async throws -> Bool) { baseIterator = b; isIncluded = p }
    @inlinable public mutating func next() async throws -> Base.Element? {
      guard !finished else { return nil }
      while let e = try await baseIterator.next() {
        do { if try await isIncluded(e) { return e } } catch { finished = true; throw error }
      }
      finished = true
      return nil
    }
  }
  @inlinable public __consuming func makeAsyncIterator() -> Iterator { return Iterator(base.makeAsyncIterator(), isIncluded: isIncluded) }
}

// MARK: - compactMap

public struct AsyncCompactMapSequence<Base: AsyncSequence, ElementOfResult> {
  @usableFromInline let base: Base
  @usableFromInline let transform: (Base.Element) async -> ElementOfResult?
  @usableFromInline init(_ base: Base, transform: @escaping (Base.Element) async -> ElementOfResult?) {
    self.base = base
    self.transform = transform
  }
}
extension AsyncCompactMapSequence: AsyncSequence {
  public typealias Element = ElementOfResult
  public typealias Failure = Base.Failure
  public struct Iterator: AsyncIteratorProtocol {
    @usableFromInline var baseIterator: Base.AsyncIterator
    @usableFromInline let transform: (Base.Element) async -> ElementOfResult?
    @usableFromInline init(_ b: Base.AsyncIterator, transform t: @escaping (Base.Element) async -> ElementOfResult?) { baseIterator = b; transform = t }
    @inlinable public mutating func next() async rethrows -> ElementOfResult? {
      while let e = try await baseIterator.next() {
        if let r = await transform(e) { return r }
      }
      return nil
    }
  }
  @inlinable public __consuming func makeAsyncIterator() -> Iterator { return Iterator(base.makeAsyncIterator(), transform: transform) }
}

public struct AsyncThrowingCompactMapSequence<Base: AsyncSequence, ElementOfResult> {
  @usableFromInline let base: Base
  @usableFromInline let transform: (Base.Element) async throws -> ElementOfResult?
  @usableFromInline init(_ base: Base, transform: @escaping (Base.Element) async throws -> ElementOfResult?) {
    self.base = base
    self.transform = transform
  }
}
extension AsyncThrowingCompactMapSequence: AsyncSequence {
  public typealias Element = ElementOfResult
  public typealias Failure = any Error
  public struct Iterator: AsyncIteratorProtocol {
    @usableFromInline var baseIterator: Base.AsyncIterator
    @usableFromInline let transform: (Base.Element) async throws -> ElementOfResult?
    @usableFromInline var finished = false
    @usableFromInline init(_ b: Base.AsyncIterator, transform t: @escaping (Base.Element) async throws -> ElementOfResult?) { baseIterator = b; transform = t }
    @inlinable public mutating func next() async throws -> ElementOfResult? {
      guard !finished else { return nil }
      while let e = try await baseIterator.next() {
        do { if let r = try await transform(e) { return r } } catch { finished = true; throw error }
      }
      finished = true
      return nil
    }
  }
  @inlinable public __consuming func makeAsyncIterator() -> Iterator { return Iterator(base.makeAsyncIterator(), transform: transform) }
}

// MARK: - flatMap

public struct AsyncFlatMapSequence<Base: AsyncSequence, SegmentOfResult: AsyncSequence> {
  @usableFromInline let base: Base
  @usableFromInline let transform: (Base.Element) async -> SegmentOfResult
  @usableFromInline init(_ base: Base, transform: @escaping (Base.Element) async -> SegmentOfResult) {
    self.base = base
    self.transform = transform
  }
}
extension AsyncFlatMapSequence: AsyncSequence {
  public typealias Element = SegmentOfResult.Element
  public typealias Failure = any Error
  public struct Iterator: AsyncIteratorProtocol {
    @usableFromInline var baseIterator: Base.AsyncIterator
    @usableFromInline let transform: (Base.Element) async -> SegmentOfResult
    @usableFromInline var current: SegmentOfResult.AsyncIterator?
    @usableFromInline init(_ b: Base.AsyncIterator, transform t: @escaping (Base.Element) async -> SegmentOfResult) { baseIterator = b; transform = t }
    @inlinable public mutating func next() async throws -> SegmentOfResult.Element? {
      while true {
        if var it = current {
          if let e = try await it.next() { current = it; return e }
          current = nil
        }
        guard let b = try await baseIterator.next() else { return nil }
        current = await transform(b).makeAsyncIterator()
      }
    }
  }
  @inlinable public __consuming func makeAsyncIterator() -> Iterator { return Iterator(base.makeAsyncIterator(), transform: transform) }
}

public struct AsyncThrowingFlatMapSequence<Base: AsyncSequence, SegmentOfResult: AsyncSequence> {
  @usableFromInline let base: Base
  @usableFromInline let transform: (Base.Element) async throws -> SegmentOfResult
  @usableFromInline init(_ base: Base, transform: @escaping (Base.Element) async throws -> SegmentOfResult) {
    self.base = base
    self.transform = transform
  }
}
extension AsyncThrowingFlatMapSequence: AsyncSequence {
  public typealias Element = SegmentOfResult.Element
  public typealias Failure = any Error
  public struct Iterator: AsyncIteratorProtocol {
    @usableFromInline var baseIterator: Base.AsyncIterator
    @usableFromInline let transform: (Base.Element) async throws -> SegmentOfResult
    @usableFromInline var current: SegmentOfResult.AsyncIterator?
    @usableFromInline var finished = false
    @usableFromInline init(_ b: Base.AsyncIterator, transform t: @escaping (Base.Element) async throws -> SegmentOfResult) { baseIterator = b; transform = t }
    @inlinable public mutating func next() async throws -> SegmentOfResult.Element? {
      guard !finished else { return nil }
      while true {
        if var it = current {
          do {
            if let e = try await it.next() { current = it; return e }
          } catch { finished = true; current = nil; throw error }
          current = nil
        }
        let b: Base.Element?
        do { b = try await baseIterator.next() } catch { finished = true; throw error }
        guard let b else { finished = true; return nil }
        do { current = try await transform(b).makeAsyncIterator() } catch { finished = true; throw error }
      }
    }
  }
  @inlinable public __consuming func makeAsyncIterator() -> Iterator { return Iterator(base.makeAsyncIterator(), transform: transform) }
}

// MARK: - prefix

public struct AsyncPrefixSequence<Base: AsyncSequence> {
  @usableFromInline let base: Base
  @usableFromInline let count: Int
  @usableFromInline init(_ base: Base, count: Int) {
    self.base = base
    self.count = count
  }
}
extension AsyncPrefixSequence: AsyncSequence {
  public typealias Element = Base.Element
  public typealias Failure = Base.Failure
  public struct Iterator: AsyncIteratorProtocol {
    @usableFromInline var baseIterator: Base.AsyncIterator
    @usableFromInline var remaining: Int
    @usableFromInline init(_ b: Base.AsyncIterator, count n: Int) { baseIterator = b; remaining = n }
    @inlinable public mutating func next() async rethrows -> Base.Element? {
      guard remaining > 0 else { return nil }
      remaining -= 1
      return try await baseIterator.next()
    }
  }
  @inlinable public __consuming func makeAsyncIterator() -> Iterator { return Iterator(base.makeAsyncIterator(), count: count) }
}

public struct AsyncPrefixWhileSequence<Base: AsyncSequence> {
  @usableFromInline let base: Base
  @usableFromInline let predicate: (Base.Element) async -> Bool
  @usableFromInline init(_ base: Base, predicate: @escaping (Base.Element) async -> Bool) {
    self.base = base
    self.predicate = predicate
  }
}
extension AsyncPrefixWhileSequence: AsyncSequence {
  public typealias Element = Base.Element
  public typealias Failure = Base.Failure
  public struct Iterator: AsyncIteratorProtocol {
    @usableFromInline var baseIterator: Base.AsyncIterator
    @usableFromInline let predicate: (Base.Element) async -> Bool
    @usableFromInline var done = false
    @usableFromInline init(_ b: Base.AsyncIterator, predicate p: @escaping (Base.Element) async -> Bool) { baseIterator = b; predicate = p }
    @inlinable public mutating func next() async rethrows -> Base.Element? {
      guard !done, let e = try await baseIterator.next() else { return nil }
      if await predicate(e) { return e }
      done = true
      return nil
    }
  }
  @inlinable public __consuming func makeAsyncIterator() -> Iterator { return Iterator(base.makeAsyncIterator(), predicate: predicate) }
}

public struct AsyncThrowingPrefixWhileSequence<Base: AsyncSequence> {
  @usableFromInline let base: Base
  @usableFromInline let predicate: (Base.Element) async throws -> Bool
  @usableFromInline init(_ base: Base, predicate: @escaping (Base.Element) async throws -> Bool) {
    self.base = base
    self.predicate = predicate
  }
}
extension AsyncThrowingPrefixWhileSequence: AsyncSequence {
  public typealias Element = Base.Element
  public typealias Failure = any Error
  public struct Iterator: AsyncIteratorProtocol {
    @usableFromInline var baseIterator: Base.AsyncIterator
    @usableFromInline let predicate: (Base.Element) async throws -> Bool
    @usableFromInline var done = false
    @usableFromInline init(_ b: Base.AsyncIterator, predicate p: @escaping (Base.Element) async throws -> Bool) { baseIterator = b; predicate = p }
    @inlinable public mutating func next() async throws -> Base.Element? {
      guard !done, let e = try await baseIterator.next() else { done = true; return nil }
      do {
        if try await predicate(e) { return e }
      } catch { done = true; throw error }
      done = true
      return nil
    }
  }
  @inlinable public __consuming func makeAsyncIterator() -> Iterator { return Iterator(base.makeAsyncIterator(), predicate: predicate) }
}

// MARK: - drop(while:)

public struct AsyncDropWhileSequence<Base: AsyncSequence> {
  @usableFromInline let base: Base
  @usableFromInline let predicate: (Base.Element) async -> Bool
  @usableFromInline init(_ base: Base, predicate: @escaping (Base.Element) async -> Bool) {
    self.base = base
    self.predicate = predicate
  }
}
extension AsyncDropWhileSequence: AsyncSequence {
  public typealias Element = Base.Element
  public typealias Failure = Base.Failure
  public struct Iterator: AsyncIteratorProtocol {
    @usableFromInline var baseIterator: Base.AsyncIterator
    @usableFromInline let predicate: (Base.Element) async -> Bool
    @usableFromInline var dropping = true
    @usableFromInline init(_ b: Base.AsyncIterator, predicate p: @escaping (Base.Element) async -> Bool) { baseIterator = b; predicate = p }
    @inlinable public mutating func next() async rethrows -> Base.Element? {
      while let e = try await baseIterator.next() {
        if dropping, await predicate(e) { continue }
        dropping = false
        return e
      }
      return nil
    }
  }
  @inlinable public __consuming func makeAsyncIterator() -> Iterator { return Iterator(base.makeAsyncIterator(), predicate: predicate) }
}

public struct AsyncThrowingDropWhileSequence<Base: AsyncSequence> {
  @usableFromInline let base: Base
  @usableFromInline let predicate: (Base.Element) async throws -> Bool
  @usableFromInline init(_ base: Base, predicate: @escaping (Base.Element) async throws -> Bool) {
    self.base = base
    self.predicate = predicate
  }
}
extension AsyncThrowingDropWhileSequence: AsyncSequence {
  public typealias Element = Base.Element
  public typealias Failure = any Error
  public struct Iterator: AsyncIteratorProtocol {
    @usableFromInline var baseIterator: Base.AsyncIterator
    @usableFromInline let predicate: (Base.Element) async throws -> Bool
    @usableFromInline var dropping = true
    @usableFromInline var finished = false
    @usableFromInline init(_ b: Base.AsyncIterator, predicate p: @escaping (Base.Element) async throws -> Bool) { baseIterator = b; predicate = p }
    @inlinable public mutating func next() async throws -> Base.Element? {
      guard !finished else { return nil }
      while let e = try await baseIterator.next() {
        if dropping {
          let drop: Bool
          do { drop = try await predicate(e) } catch { finished = true; throw error }
          if drop { continue }
        }
        dropping = false
        return e
      }
      finished = true
      return nil
    }
  }
  @inlinable public __consuming func makeAsyncIterator() -> Iterator { return Iterator(base.makeAsyncIterator(), predicate: predicate) }
}

// MARK: - the operators

extension AsyncSequence {
  @preconcurrency
  @inlinable public __consuming func map<Transformed>(_ transform: @Sendable @escaping (Element) async -> Transformed)
    -> AsyncMapSequence<Self, Transformed> { return AsyncMapSequence(self, transform: transform) }
  @preconcurrency
  @inlinable public __consuming func map<Transformed>(_ transform: @Sendable @escaping (Element) async throws -> Transformed)
    -> AsyncThrowingMapSequence<Self, Transformed> { return AsyncThrowingMapSequence(self, transform: transform) }
  @preconcurrency
  @inlinable public __consuming func filter(_ isIncluded: @Sendable @escaping (Element) async -> Bool)
    -> AsyncFilterSequence<Self> { return AsyncFilterSequence(self, isIncluded: isIncluded) }
  @preconcurrency
  @inlinable public __consuming func filter(_ isIncluded: @Sendable @escaping (Element) async throws -> Bool)
    -> AsyncThrowingFilterSequence<Self> { return AsyncThrowingFilterSequence(self, isIncluded: isIncluded) }
  @preconcurrency
  @inlinable public __consuming func compactMap<ElementOfResult>(_ transform: @Sendable @escaping (Element) async -> ElementOfResult?)
    -> AsyncCompactMapSequence<Self, ElementOfResult> { return AsyncCompactMapSequence(self, transform: transform) }
  @preconcurrency
  @inlinable public __consuming func compactMap<ElementOfResult>(_ transform: @Sendable @escaping (Element) async throws -> ElementOfResult?)
    -> AsyncThrowingCompactMapSequence<Self, ElementOfResult> { return AsyncThrowingCompactMapSequence(self, transform: transform) }
  @preconcurrency
  @inlinable public __consuming func flatMap<SegmentOfResult: AsyncSequence>(_ transform: @Sendable @escaping (Element) async -> SegmentOfResult)
    -> AsyncFlatMapSequence<Self, SegmentOfResult> { return AsyncFlatMapSequence(self, transform: transform) }
  @preconcurrency
  @inlinable public __consuming func flatMap<SegmentOfResult: AsyncSequence>(_ transform: @Sendable @escaping (Element) async throws -> SegmentOfResult)
    -> AsyncThrowingFlatMapSequence<Self, SegmentOfResult> { return AsyncThrowingFlatMapSequence(self, transform: transform) }
  @inlinable public __consuming func prefix(_ count: Int) -> AsyncPrefixSequence<Self> {
    precondition(count >= 0, "Can't prefix a negative number of elements from an async sequence")
    return AsyncPrefixSequence(self, count: count)
  }
  @preconcurrency
  @inlinable public __consuming func prefix(while predicate: @Sendable @escaping (Element) async -> Bool)
    -> AsyncPrefixWhileSequence<Self> { return AsyncPrefixWhileSequence(self, predicate: predicate) }
  @preconcurrency
  @inlinable public __consuming func prefix(while predicate: @Sendable @escaping (Element) async throws -> Bool)
    -> AsyncThrowingPrefixWhileSequence<Self> { return AsyncThrowingPrefixWhileSequence(self, predicate: predicate) }
  @preconcurrency
  @inlinable public __consuming func drop(while predicate: @Sendable @escaping (Element) async -> Bool)
    -> AsyncDropWhileSequence<Self> { return AsyncDropWhileSequence(self, predicate: predicate) }
  @preconcurrency
  @inlinable public __consuming func drop(while predicate: @Sendable @escaping (Element) async throws -> Bool)
    -> AsyncThrowingDropWhileSequence<Self> { return AsyncThrowingDropWhileSequence(self, predicate: predicate) }

  @inlinable public func reduce<Result>(into initialResult: __owned Result,
                                        _ updateAccumulatingResult: (inout Result, Element) async throws -> Void)
    async rethrows -> Result
  {
    var result = initialResult
    var it = makeAsyncIterator()
    while let e = try await it.next() { try await updateAccumulatingResult(&result, e) }
    return result
  }
  @inlinable public func min(by areInIncreasingOrder: (Element, Element) async throws -> Bool) async rethrows -> Element? {
    var it = makeAsyncIterator()
    guard var best = try await it.next() else { return nil }
    while let e = try await it.next() { if try await areInIncreasingOrder(e, best) { best = e } }
    return best
  }
  @inlinable public func max(by areInIncreasingOrder: (Element, Element) async throws -> Bool) async rethrows -> Element? {
    var it = makeAsyncIterator()
    guard var best = try await it.next() else { return nil }
    while let e = try await it.next() { if try await areInIncreasingOrder(best, e) { best = e } }
    return best
  }
}

extension AsyncSequence where Element: Comparable {
  @inlinable public func min() async rethrows -> Element? { return try await min(by: <) }
  @inlinable public func max() async rethrows -> Element? { return try await max(by: <) }
}

// MARK: - task-local values

/// A value bound for the duration of an operation, seen by the task running
/// it and by the child and unstructured tasks it creates (not detached ones).
@propertyWrapper
public final class TaskLocal<Value: Sendable>: Sendable, CustomStringConvertible {
  @usableFromInline let defaultValue: Value

  public init(wrappedValue defaultValue: Value) {
    self.defaultValue = defaultValue
  }

  @usableFromInline var key: UnsafeRawPointer { return UnsafeRawPointer(Unmanaged.passUnretained(self).toOpaque()) }

  /// The value bound in this task (or an enclosing one), else the default.
  public func get() -> Value {
    guard let raw = _taskLocalValueGet(key: key) else { return defaultValue }
    return raw.assumingMemoryBound(to: Value.self).pointee
  }

  @discardableResult
  public func withValue<R>(_ valueDuringOperation: Value, operation: () async throws -> R,
                           isolation: isolated (any Actor)? = #isolation,
                           file: String = #fileID, line: UInt = #line) async rethrows -> R {
    return try await withValueImpl(valueDuringOperation, operation: operation, isolation: isolation, file: file, line: line)
  }

  @discardableResult
  @usableFromInline
  internal func withValueImpl<R>(_ valueDuringOperation: __owned Value, operation: () async throws -> R,
                                 isolation: isolated (any Actor)?,
                                 file: String = #fileID, line: UInt = #line) async rethrows -> R {
    _taskLocalValuePush(key: key, value: valueDuringOperation)
    defer { _taskLocalValuePop() }
    return try await operation()
  }

  @discardableResult
  public func withValue<R>(_ valueDuringOperation: Value, operation: () throws -> R,
                           file: String = #fileID, line: UInt = #line) rethrows -> R {
    _taskLocalValuePush(key: key, value: valueDuringOperation)
    defer { _taskLocalValuePop() }
    return try operation()
  }

  // From before functions took the isolation of their caller.
  @discardableResult
  @_unsafeInheritExecutor
  @_silgen_name("$ss9TaskLocalC9withValue_9operation4file4lineqd__x_qd__yYaKXESSSutYaKlF")
  public func _unsafeInheritExecutor_withValue<R>(_ valueDuringOperation: Value, operation: () async throws -> R,
                                                  file: String = #fileID, line: UInt = #line) async rethrows -> R {
    _taskLocalValuePush(key: key, value: valueDuringOperation)
    defer { _taskLocalValuePop() }
    return try await operation()
  }
  @discardableResult
  @usableFromInline
  @_unsafeInheritExecutor
  @_silgen_name("$ss9TaskLocalC13withValueImpl_9operation4file4lineqd__xn_qd__yYaKXESSSutYaKlF")
  internal func _unsafeInheritExecutor_withValueImpl<R>(_ valueDuringOperation: __owned Value, operation: () async throws -> R,
                                                        file: String = #fileID, line: UInt = #line) async rethrows -> R {
    _taskLocalValuePush(key: key, value: valueDuringOperation)
    defer { _taskLocalValuePop() }
    return try await operation()
  }

  public var projectedValue: TaskLocal<Value> { return self }
  public var wrappedValue: Value { return get() }
  public var description: String { return "\(Self.self)(defaultValue: \(defaultValue))" }
}

@_silgen_name("swift_task_localValuePush")
internal func _taskLocalValuePush<Value>(key: UnsafeRawPointer, value: __owned Value)
@_silgen_name("swift_task_localValuePop")
internal func _taskLocalValuePop()
@_silgen_name("swift_task_localValueGet")
internal func _taskLocalValueGet(key: UnsafeRawPointer) -> UnsafeMutableRawPointer?
