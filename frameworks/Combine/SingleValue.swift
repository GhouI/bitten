// The publishers of one result: Just, Optional's and Result's. Their operators
// work out the answer at once and give another publisher of one result.

/// One result that waits until it is asked for.
extension Publisher {
  fileprivate func _give<S: Subscriber>(_ value: Output, to subscriber: S) where Output == S.Input, Failure == S.Failure {
    var next: Output? = value
    _PullSubscription<Output, Failure, S>.start(subscriber, label: "\(self)") {
      defer { next = nil }
      return next
    }
  }
}

public struct Just<Output>: Publisher {
  public typealias Failure = Never
  public let output: Output
  public init(_ output: Output) { self.output = output }
  public func receive<S: Subscriber>(subscriber: S) where Output == S.Input, S.Failure == Never {
    _give(output, to: subscriber)
  }
}
extension Just: CustomStringConvertible { public var description: String { return "Just" } }
extension Just: Equatable where Output: Equatable {}

extension Result {
  /// A publisher of the success, or of nothing but the failure.
  public struct Publisher: Combine.Publisher {
    public typealias Output = Success
    public let result: Result<Success, Failure>
    public init(_ result: Result<Success, Failure>) { self.result = result }
    public init(_ output: Success) { result = .success(output) }
    public init(_ failure: Failure) { result = .failure(failure) }
    public func receive<S: Subscriber>(subscriber: S) where Success == S.Input, Failure == S.Failure {
      switch result {
      case .success(let v): _give(v, to: subscriber)
      case .failure(let e):
        subscriber.receive(subscription: Subscriptions.empty)
        subscriber.receive(completion: .failure(e))
      }
    }
  }
  public var publisher: Result<Success, Failure>.Publisher { return Publisher(self) }
}
extension Result.Publisher: CustomStringConvertible { public var description: String { return "Once" } }
extension Result.Publisher: Equatable where Success: Equatable, Failure: Equatable {}

extension Optional {
  /// A publisher of the value, if there is one.
  public struct Publisher: Combine.Publisher {
    public typealias Output = Wrapped
    public typealias Failure = Never
    public let output: Wrapped?
    public init(_ output: Wrapped?) { self.output = output }
    public func receive<S: Subscriber>(subscriber: S) where Wrapped == S.Input, S.Failure == Never {
      if let output { return _give(output, to: subscriber) }
      subscriber.receive(subscription: Subscriptions.empty)
      subscriber.receive(completion: .finished)
    }
  }
  public var publisher: Optional<Wrapped>.Publisher { return Publisher(self) }
}
extension Optional.Publisher: CustomStringConvertible { public var description: String { return "Optional" } }
extension Optional.Publisher: Equatable where Wrapped: Equatable {}

// ---- Just ------------------------------------------------------------------------

extension Just where Output: Comparable {
  public func min() -> Just<Output> { return self }
  public func max() -> Just<Output> { return self }
}
extension Just where Output: Equatable {
  public func contains(_ output: Output) -> Just<Bool> { return Just<Bool>(self.output == output) }
  public func removeDuplicates() -> Just<Output> { return self }
}
extension Just {
  public func allSatisfy(_ predicate: (Output) -> Bool) -> Just<Bool> { return Just<Bool>(predicate(output)) }
  public func tryAllSatisfy(_ predicate: (Output) throws -> Bool) -> Result<Bool, Error>.Publisher {
    return .init(Result { try predicate(output) })
  }
  public func contains(where predicate: (Output) -> Bool) -> Just<Bool> { return Just<Bool>(predicate(output)) }
  public func tryContains(where predicate: (Output) throws -> Bool) -> Result<Bool, Error>.Publisher {
    return .init(Result { try predicate(output) })
  }
  public func collect() -> Just<[Output]> { return Just<[Output]>([output]) }
  public func compactMap<T>(_ transform: (Output) -> T?) -> Optional<T>.Publisher { return .init(transform(output)) }
  public func min(by areInIncreasingOrder: (Output, Output) -> Bool) -> Just<Output> { return self }
  public func max(by areInIncreasingOrder: (Output, Output) -> Bool) -> Just<Output> { return self }
  public func prepend(_ elements: Output...) -> Publishers.Sequence<[Output], Never> { return prepend(elements) }
  public func prepend<S: Swift.Sequence>(_ elements: S) -> Publishers.Sequence<[Output], Never> where Output == S.Element {
    return .init(sequence: elements + [output])
  }
  public func append(_ elements: Output...) -> Publishers.Sequence<[Output], Never> { return append(elements) }
  public func append<S: Swift.Sequence>(_ elements: S) -> Publishers.Sequence<[Output], Never> where Output == S.Element {
    return .init(sequence: [output] + elements)
  }
  public func count() -> Just<Int> { return Just<Int>(1) }
  public func dropFirst(_ count: Int = 1) -> Optional<Output>.Publisher { return .init(count > 0 ? nil : self.output) }
  public func drop(while predicate: (Output) -> Bool) -> Optional<Output>.Publisher { return .init(predicate(output) ? nil : output) }
  public func first() -> Just<Output> { return self }
  public func first(where predicate: (Output) -> Bool) -> Optional<Output>.Publisher { return .init(predicate(output) ? output : nil) }
  public func last() -> Just<Output> { return self }
  public func last(where predicate: (Output) -> Bool) -> Optional<Output>.Publisher { return .init(predicate(output) ? output : nil) }
  public func filter(_ isIncluded: (Output) -> Bool) -> Optional<Output>.Publisher { return .init(isIncluded(output) ? output : nil) }
  public func ignoreOutput() -> Empty<Output, Never> { return Empty() }
  public func map<T>(_ transform: (Output) -> T) -> Just<T> { return Just<T>(transform(output)) }
  public func tryMap<T>(_ transform: (Output) throws -> T) -> Result<T, Error>.Publisher {
    return .init(Result { try transform(output) })
  }
  public func mapError<E: Error>(_ transform: (Never) -> E) -> Result<Output, E>.Publisher { return .init(output) }
  public func output(at index: Int) -> Optional<Output>.Publisher { return .init(index == 0 ? output : nil) }
  public func output<R: RangeExpression>(in range: R) -> Optional<Output>.Publisher where R.Bound == Int {
    return .init(range.contains(0) ? output : nil)
  }
  public func prefix(_ maxLength: Int) -> Optional<Output>.Publisher { return .init(maxLength > 0 ? output : nil) }
  public func prefix(while predicate: (Output) -> Bool) -> Optional<Output>.Publisher { return .init(predicate(output) ? output : nil) }
  public func reduce<T>(_ initialResult: T, _ nextPartialResult: (T, Output) -> T) -> Result<T, Never>.Publisher {
    return .init(nextPartialResult(initialResult, output))
  }
  public func tryReduce<T>(_ initialResult: T, _ nextPartialResult: (T, Output) throws -> T) -> Result<T, Error>.Publisher {
    return .init(Result { try nextPartialResult(initialResult, output) })
  }
  public func removeDuplicates(by predicate: (Output, Output) -> Bool) -> Just<Output> { return self }
  public func tryRemoveDuplicates(by predicate: (Output, Output) throws -> Bool) -> Result<Output, Error>.Publisher {
    return .init(output)
  }
  public func replaceError(with output: Output) -> Just<Output> { return self }
  public func replaceEmpty(with output: Output) -> Just<Output> { return self }
  public func retry(_ times: Int) -> Just<Output> { return self }
  public func scan<T>(_ initialResult: T, _ nextPartialResult: (T, Output) -> T) -> Result<T, Never>.Publisher {
    return .init(nextPartialResult(initialResult, output))
  }
  public func tryScan<T>(_ initialResult: T, _ nextPartialResult: (T, Output) throws -> T) -> Result<T, Error>.Publisher {
    return .init(Result { try nextPartialResult(initialResult, output) })
  }
  public func setFailureType<E: Error>(to failureType: E.Type) -> Result<Output, E>.Publisher { return .init(output) }
}

// ---- Result's publisher -------------------------------------------------------------

extension Result.Publisher where Success: Equatable {
  public func contains(_ output: Success) -> Result<Bool, Failure>.Publisher { return .init(result.map { $0 == output }) }
  public func removeDuplicates() -> Result<Success, Failure>.Publisher { return self }
}
extension Result.Publisher where Success: Comparable {
  public func min() -> Result<Success, Failure>.Publisher { return self }
  public func max() -> Result<Success, Failure>.Publisher { return self }
}
extension Result where Failure: Error {
  /// The success through a closure that may throw.
  fileprivate func _tryMap<T>(_ transform: (Success) throws -> T) -> Result<T, Error> {
    switch self {
    case .success(let v): return Result<T, Error> { try transform(v) }
    case .failure(let e): return .failure(e)
    }
  }
}
extension Result.Publisher {
  public func allSatisfy(_ predicate: (Success) -> Bool) -> Result<Bool, Failure>.Publisher { return .init(result.map(predicate)) }
  public func tryAllSatisfy(_ predicate: (Success) throws -> Bool) -> Result<Bool, Error>.Publisher {
    return .init(result._tryMap(predicate))
  }
  public func contains(where predicate: (Success) -> Bool) -> Result<Bool, Failure>.Publisher { return .init(result.map(predicate)) }
  public func tryContains(where predicate: (Success) throws -> Bool) -> Result<Bool, Error>.Publisher {
    return .init(result._tryMap(predicate))
  }
  public func collect() -> Result<[Success], Failure>.Publisher { return .init(result.map { [$0] }) }
  public func min(by areInIncreasingOrder: (Success, Success) -> Bool) -> Result<Success, Failure>.Publisher { return self }
  public func tryMin(by areInIncreasingOrder: (Success, Success) throws -> Bool) -> Result<Success, Error>.Publisher {
    return .init(result._tryMap { $0 })
  }
  public func max(by areInIncreasingOrder: (Success, Success) -> Bool) -> Result<Success, Failure>.Publisher { return self }
  public func tryMax(by areInIncreasingOrder: (Success, Success) throws -> Bool) -> Result<Success, Error>.Publisher {
    return .init(result._tryMap { $0 })
  }
  public func count() -> Result<Int, Failure>.Publisher { return .init(result.map { _ in 1 }) }
  public func first() -> Result<Success, Failure>.Publisher { return self }
  public func last() -> Result<Success, Failure>.Publisher { return self }
  public func ignoreOutput() -> Empty<Success, Failure> { return Empty() }
  public func map<T>(_ transform: (Success) -> T) -> Result<T, Failure>.Publisher { return .init(result.map(transform)) }
  public func tryMap<T>(_ transform: (Success) throws -> T) -> Result<T, Error>.Publisher { return .init(result._tryMap(transform)) }
  public func mapError<E: Error>(_ transform: (Failure) -> E) -> Result<Success, E>.Publisher { return .init(result.mapError(transform)) }
  public func reduce<T>(_ initialResult: T, _ nextPartialResult: (T, Success) -> T) -> Result<T, Failure>.Publisher {
    return .init(result.map { nextPartialResult(initialResult, $0) })
  }
  public func tryReduce<T>(_ initialResult: T, _ nextPartialResult: (T, Success) throws -> T) -> Result<T, Error>.Publisher {
    return .init(result._tryMap { try nextPartialResult(initialResult, $0) })
  }
  public func removeDuplicates(by predicate: (Success, Success) -> Bool) -> Result<Success, Failure>.Publisher { return self }
  public func tryRemoveDuplicates(by predicate: (Success, Success) throws -> Bool) -> Result<Success, Error>.Publisher {
    return .init(result._tryMap { $0 })
  }
  public func replaceError(with output: Success) -> Result<Success, Never>.Publisher {
    if case .success(let v) = result { return .init(v) }
    return .init(output)
  }
  public func replaceEmpty(with output: Success) -> Result<Success, Failure>.Publisher { return self }
  public func retry(_ times: Int) -> Result<Success, Failure>.Publisher { return self }
  public func scan<T>(_ initialResult: T, _ nextPartialResult: (T, Success) -> T) -> Result<T, Failure>.Publisher {
    return .init(result.map { nextPartialResult(initialResult, $0) })
  }
  public func tryScan<T>(_ initialResult: T, _ nextPartialResult: (T, Success) throws -> T) -> Result<T, Error>.Publisher {
    return .init(result._tryMap { try nextPartialResult(initialResult, $0) })
  }
}
extension Result.Publisher where Failure == Never {
  public func setFailureType<E: Error>(to failureType: E.Type) -> Result<Success, E>.Publisher {
    switch result {
    case .success(let v): return .init(v)
    }
  }
}

// ---- Optional's publisher --------------------------------------------------------------

extension Optional.Publisher where Wrapped: Equatable {
  public func contains(_ output: Wrapped) -> Optional<Bool>.Publisher { return .init(self.output == output) }
  public func removeDuplicates() -> Optional<Wrapped>.Publisher { return self }
}
extension Optional.Publisher where Wrapped: Comparable {
  public func min() -> Optional<Wrapped>.Publisher { return self }
  public func max() -> Optional<Wrapped>.Publisher { return self }
}
extension Optional.Publisher {
  public func allSatisfy(_ predicate: (Wrapped) -> Bool) -> Optional<Bool>.Publisher { return .init(output.map(predicate) ?? true) }
  public func tryAllSatisfy(_ predicate: (Wrapped) throws -> Bool) -> Result<Bool, Error>.Publisher {
    return .init(Result { try output.map(predicate) ?? true })
  }
  public func contains(where predicate: (Wrapped) -> Bool) -> Optional<Bool>.Publisher { return .init(output.map(predicate) ?? false) }
  public func tryContains(where predicate: (Wrapped) throws -> Bool) -> Result<Bool, Error>.Publisher {
    return .init(Result { try output.map(predicate) ?? false })
  }
  public func collect() -> Optional<[Wrapped]>.Publisher { return .init(output.map { [$0] } ?? []) }
  public func compactMap<T>(_ transform: (Wrapped) -> T?) -> Optional<T>.Publisher { return .init(output.flatMap(transform)) }
  public func min(by areInIncreasingOrder: (Wrapped, Wrapped) -> Bool) -> Optional<Wrapped>.Publisher { return self }
  public func max(by areInIncreasingOrder: (Wrapped, Wrapped) -> Bool) -> Optional<Wrapped>.Publisher { return self }
  public func count() -> Optional<Int>.Publisher { return .init(output == nil ? 0 : 1) }
  public func dropFirst(_ count: Int = 1) -> Optional<Wrapped>.Publisher { return .init(count > 0 ? nil : output) }
  public func drop(while predicate: (Wrapped) -> Bool) -> Optional<Wrapped>.Publisher { return filter { !predicate($0) } }
  public func first() -> Optional<Wrapped>.Publisher { return self }
  public func first(where predicate: (Wrapped) -> Bool) -> Optional<Wrapped>.Publisher { return filter(predicate) }
  public func last() -> Optional<Wrapped>.Publisher { return self }
  public func last(where predicate: (Wrapped) -> Bool) -> Optional<Wrapped>.Publisher { return filter(predicate) }
  public func filter(_ isIncluded: (Wrapped) -> Bool) -> Optional<Wrapped>.Publisher {
    return .init(output.flatMap { isIncluded($0) ? $0 : nil })
  }
  public func ignoreOutput() -> Empty<Wrapped, Never> { return Empty() }
  public func map<T>(_ transform: (Wrapped) -> T) -> Optional<T>.Publisher { return .init(output.map(transform)) }
  public func tryMap<T>(_ transform: @escaping (Wrapped) throws -> T) -> Publishers.TryMap<Optional<Wrapped>.Publisher, T> {
    return .init(upstream: self, transform: transform)
  }
  public func output(at index: Int) -> Optional<Wrapped>.Publisher { return .init(index == 0 ? output : nil) }
  public func output<R: RangeExpression>(in range: R) -> Optional<Wrapped>.Publisher where R.Bound == Int {
    return .init(range.contains(0) ? output : nil)
  }
  public func prefix(_ maxLength: Int) -> Optional<Wrapped>.Publisher { return .init(maxLength > 0 ? output : nil) }
  public func prefix(while predicate: (Wrapped) -> Bool) -> Optional<Wrapped>.Publisher { return filter(predicate) }
  public func reduce<T>(_ initialResult: T, _ nextPartialResult: (T, Wrapped) -> T) -> Optional<T>.Publisher {
    return .init(output.map { nextPartialResult(initialResult, $0) } ?? initialResult)
  }
  public func removeDuplicates(by predicate: (Wrapped, Wrapped) -> Bool) -> Optional<Wrapped>.Publisher { return self }
  public func replaceError(with output: Wrapped) -> Optional<Wrapped>.Publisher { return self }
  public func replaceEmpty(with output: Wrapped) -> Just<Wrapped> { return Just(self.output ?? output) }
  public func retry(_ times: Int) -> Optional<Wrapped>.Publisher { return self }
  public func scan<T>(_ initialResult: T, _ nextPartialResult: (T, Wrapped) -> T) -> Optional<T>.Publisher {
    return .init(output.map { nextPartialResult(initialResult, $0) })
  }
}
