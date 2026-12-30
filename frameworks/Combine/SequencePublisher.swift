// A sequence as a publisher. Its operators work on the sequence itself, at once.

extension Publishers {
  public struct Sequence<Elements: Swift.Sequence, Failure: Error>: Publisher {
    public typealias Output = Elements.Element
    public let sequence: Elements
    public init(sequence: Elements) { self.sequence = sequence }
    public func receive<S: Subscriber>(subscriber: S) where Failure == S.Failure, Output == S.Input {
      var iterator = sequence.makeIterator()
      _PullSubscription<Output, Failure, S>.start(subscriber, label: "\(sequence)") { iterator.next() }
    }
  }
}
extension Publishers.Sequence: Equatable where Elements: Equatable {}
extension Sequence {
  public var publisher: Publishers.Sequence<Self, Never> { return Publishers.Sequence(sequence: self) }
}

extension Publishers.Sequence {
  public func allSatisfy(_ predicate: (Output) -> Bool) -> Result<Bool, Failure>.Publisher {
    return .init(sequence.allSatisfy(predicate))
  }
  public func tryAllSatisfy(_ predicate: (Output) throws -> Bool) -> Result<Bool, Error>.Publisher {
    return .init(Result { try sequence.allSatisfy(predicate) })
  }
  public func collect() -> Result<[Output], Failure>.Publisher { return .init(Array(sequence)) }
  public func compactMap<T>(_ transform: (Output) -> T?) -> Publishers.Sequence<[T], Failure> {
    return .init(sequence: sequence.compactMap(transform))
  }
  public func contains(where predicate: (Output) -> Bool) -> Result<Bool, Failure>.Publisher {
    return .init(sequence.contains(where: predicate))
  }
  public func tryContains(where predicate: (Output) throws -> Bool) -> Result<Bool, Error>.Publisher {
    return .init(Result { try sequence.contains(where: predicate) })
  }
  public func drop(while predicate: (Output) -> Bool) -> Publishers.Sequence<DropWhileSequence<Elements>, Failure> {
    return .init(sequence: sequence.drop(while: predicate))
  }
  public func dropFirst(_ count: Int = 1) -> Publishers.Sequence<DropFirstSequence<Elements>, Failure> {
    return .init(sequence: sequence.dropFirst(count))
  }
  public func filter(_ isIncluded: (Output) -> Bool) -> Publishers.Sequence<[Output], Failure> {
    return .init(sequence: sequence.filter(isIncluded))
  }
  public func ignoreOutput() -> Empty<Output, Failure> { return Empty() }
  public func map<T>(_ transform: (Output) -> T) -> Publishers.Sequence<[T], Failure> {
    return .init(sequence: sequence.map(transform))
  }
  public func prefix(_ maxLength: Int) -> Publishers.Sequence<PrefixSequence<Elements>, Failure> {
    return .init(sequence: sequence.prefix(maxLength))
  }
  public func prefix(while predicate: (Output) -> Bool) -> Publishers.Sequence<[Output], Failure> {
    return .init(sequence: sequence.prefix(while: predicate))
  }
  public func reduce<T>(_ initialResult: T, _ nextPartialResult: (T, Output) -> T) -> Result<T, Failure>.Publisher {
    return .init(sequence.reduce(initialResult, nextPartialResult))
  }
  public func tryReduce<T>(_ initialResult: T, _ nextPartialResult: (T, Output) throws -> T) -> Result<T, Error>.Publisher {
    return .init(Result { try sequence.reduce(initialResult, nextPartialResult) })
  }
  public func replaceNil<T>(with output: T) -> Publishers.Sequence<[T], Failure> where Elements.Element == T? {
    return .init(sequence: sequence.map { $0 ?? output })
  }
  public func scan<T>(_ initialResult: T, _ nextPartialResult: (T, Output) -> T) -> Publishers.Sequence<[T], Failure> {
    var sum = initialResult
    return .init(sequence: sequence.map {
      sum = nextPartialResult(sum, $0)
      return sum
    })
  }
  public func setFailureType<E: Error>(to error: E.Type) -> Publishers.Sequence<Elements, E> { return .init(sequence: sequence) }
}
extension Publishers.Sequence where Elements.Element: Equatable {
  public func removeDuplicates() -> Publishers.Sequence<[Output], Failure> {
    var kept: [Output] = []
    for v in sequence where kept.last != v { kept.append(v) }
    return .init(sequence: kept)
  }
  public func contains(_ output: Output) -> Result<Bool, Failure>.Publisher { return .init(sequence.contains(output)) }
}
extension Publishers.Sequence where Failure == Never {
  public func min(by areInIncreasingOrder: (Output, Output) -> Bool) -> Optional<Output>.Publisher {
    return .init(sequence.min(by: areInIncreasingOrder))
  }
  public func max(by areInIncreasingOrder: (Output, Output) -> Bool) -> Optional<Output>.Publisher {
    return .init(sequence.max(by: areInIncreasingOrder))
  }
  public func first(where predicate: (Output) -> Bool) -> Optional<Output>.Publisher { return .init(sequence.first(where: predicate)) }
}
extension Publishers.Sequence where Failure == Never, Elements.Element: Comparable {
  public func min() -> Optional<Output>.Publisher { return .init(sequence.min()) }
  public func max() -> Optional<Output>.Publisher { return .init(sequence.max()) }
}
extension Publishers.Sequence where Elements: Collection, Failure == Never {
  public func first() -> Optional<Output>.Publisher { return .init(sequence.first) }
  public func output(at index: Elements.Index) -> Optional<Output>.Publisher {
    return .init(sequence.indices.contains(index) ? sequence[index] : nil)
  }
}
extension Publishers.Sequence where Elements: Collection {
  public func count() -> Result<Int, Failure>.Publisher { return .init(sequence.count) }
  public func output(in range: Range<Elements.Index>) -> Publishers.Sequence<[Output], Failure> {
    return .init(sequence: Array(sequence[range]))
  }
}
extension Publishers.Sequence where Elements: BidirectionalCollection, Failure == Never {
  public func last() -> Optional<Output>.Publisher { return .init(sequence.last) }
  public func last(where predicate: (Output) -> Bool) -> Optional<Output>.Publisher { return .init(sequence.last(where: predicate)) }
}
extension Publishers.Sequence where Elements: RandomAccessCollection, Failure == Never {
  public func count() -> Just<Int> { return Just(sequence.count) }
}
extension Publishers.Sequence where Elements: RandomAccessCollection {
  public func count() -> Result<Int, Failure>.Publisher { return .init(sequence.count) }
}
extension Publishers.Sequence where Elements: RangeReplaceableCollection {
  public func prepend(_ elements: Output...) -> Publishers.Sequence<Elements, Failure> { return prepend(elements) }
  public func prepend<S: Swift.Sequence>(_ elements: S) -> Publishers.Sequence<Elements, Failure> where Output == S.Element {
    return .init(sequence: elements + sequence)
  }
  public func prepend(_ publisher: Publishers.Sequence<Elements, Failure>) -> Publishers.Sequence<Elements, Failure> {
    return .init(sequence: publisher.sequence + sequence)
  }
  public func append(_ elements: Output...) -> Publishers.Sequence<Elements, Failure> { return append(elements) }
  public func append<S: Swift.Sequence>(_ elements: S) -> Publishers.Sequence<Elements, Failure> where Output == S.Element {
    return .init(sequence: sequence + elements)
  }
  public func append(_ publisher: Publishers.Sequence<Elements, Failure>) -> Publishers.Sequence<Elements, Failure> {
    return .init(sequence: sequence + publisher.sequence)
  }
}
