// The methods of Publisher that make the operators.

extension Publisher {
  public func filter(_ isIncluded: @escaping (Output) -> Bool) -> Publishers.Filter<Self> {
    return Publishers.Filter(upstream: self, isIncluded: isIncluded)
  }
  public func compactMap<T>(_ transform: @escaping (Output) -> T?) -> Publishers.CompactMap<Self, T> {
    return Publishers.CompactMap(upstream: self, transform: transform)
  }
  public func removeDuplicates(by predicate: @escaping (Output, Output) -> Bool) -> Publishers.RemoveDuplicates<Self> {
    return Publishers.RemoveDuplicates(upstream: self, predicate: predicate)
  }
  public func scan<T>(_ initialResult: T, _ nextPartialResult: @escaping (T, Output) -> T) -> Publishers.Scan<Self, T> {
    return Publishers.Scan(upstream: self, initialResult: initialResult, nextPartialResult: nextPartialResult)
  }
  public func drop(while predicate: @escaping (Output) -> Bool) -> Publishers.DropWhile<Self> {
    return Publishers.DropWhile(upstream: self, predicate: predicate)
  }
  public func prefix(_ maxLength: Int) -> Publishers.Output<Self> {
    return Publishers.Output(upstream: self, range: 0..<Swift.max(maxLength, 0))
  }
  public func output(at index: Int) -> Publishers.Output<Self> {
    return Publishers.Output(upstream: self, range: index..<(index + 1))
  }
  public func output<R: RangeExpression>(in range: R) -> Publishers.Output<Self> where R.Bound == Int {
    let r = range.relative(to: 0..<Int.max)
    return Publishers.Output(upstream: self, range: r.lowerBound..<r.upperBound)
  }
  public func prefix(while predicate: @escaping (Output) -> Bool) -> Publishers.PrefixWhile<Self> {
    return Publishers.PrefixWhile(upstream: self, predicate: predicate)
  }
  public func first(where predicate: @escaping (Output) -> Bool) -> Publishers.FirstWhere<Self> {
    return Publishers.FirstWhere(upstream: self, predicate: predicate)
  }
  public func last() -> Publishers.Last<Self> { return Publishers.Last(upstream: self) }
  public func collect() -> Publishers.Collect<Self> { return Publishers.Collect(upstream: self) }
  public func collect(_ count: Int) -> Publishers.CollectByCount<Self> {
    return Publishers.CollectByCount(upstream: self, count: count)
  }
  public func mapError<E: Error>(_ transform: @escaping (Failure) -> E) -> Publishers.MapError<Self, E> {
    return Publishers.MapError(upstream: self, transform)
  }
  public func replaceError(with output: Output) -> Publishers.ReplaceError<Self> {
    return Publishers.ReplaceError(upstream: self, output: output)
  }
  public func `catch`<P: Publisher>(_ handler: @escaping (Failure) -> P) -> Publishers.Catch<Self, P>
  where Output == P.Output {
    return Publishers.Catch(upstream: self, handler: handler)
  }
  public func handleEvents(receiveSubscription: ((Subscription) -> Void)? = nil, receiveOutput: ((Output) -> Void)? = nil,
                           receiveCompletion: ((Subscribers.Completion<Failure>) -> Void)? = nil,
                           receiveCancel: (() -> Void)? = nil,
                           receiveRequest: ((Subscribers.Demand) -> Void)? = nil) -> Publishers.HandleEvents<Self> {
    return Publishers.HandleEvents(upstream: self, receiveSubscription: receiveSubscription, receiveOutput: receiveOutput,
                                   receiveCompletion: receiveCompletion, receiveCancel: receiveCancel,
                                   receiveRequest: receiveRequest)
  }
  public func flatMap<T, P: Publisher>(maxPublishers: Subscribers.Demand = .unlimited, _ transform: @escaping (Output) -> P)
    -> Publishers.FlatMap<P, Self> where T == P.Output, Failure == P.Failure {
    return Publishers.FlatMap(upstream: self, maxPublishers: maxPublishers, transform: transform)
  }
  public func delay<S: Scheduler>(for interval: S.SchedulerTimeType.Stride, tolerance: S.SchedulerTimeType.Stride? = nil,
                                  scheduler: S, options: S.SchedulerOptions? = nil) -> Publishers.Delay<Self, S> {
    return Publishers.Delay(upstream: self, interval: interval, tolerance: tolerance ?? scheduler.minimumTolerance,
                            scheduler: scheduler, options: options)
  }
  public func debounce<S: Scheduler>(for dueTime: S.SchedulerTimeType.Stride, scheduler: S,
                                     options: S.SchedulerOptions? = nil) -> Publishers.Debounce<Self, S> {
    return Publishers.Debounce(upstream: self, dueTime: dueTime, scheduler: scheduler, options: options)
  }
  public func throttle<S: Scheduler>(for interval: S.SchedulerTimeType.Stride, scheduler: S,
                                     latest: Bool) -> Publishers.Throttle<Self, S> {
    return Publishers.Throttle(upstream: self, interval: interval, scheduler: scheduler, latest: latest)
  }
  public func share() -> Publishers.Share<Self> { return Publishers.Share(upstream: self) }
}

extension Publisher where Output: Equatable {
  public func removeDuplicates() -> Publishers.RemoveDuplicates<Self> { return removeDuplicates(by: ==) }
}
extension Publisher where Failure == Never {
  public func setFailureType<E: Error>(to failureType: E.Type) -> Publishers.SetFailureType<Self, E> {
    return Publishers.SetFailureType(upstream: self)
  }
}
extension Publisher {
  public func replaceNil<T>(with output: T) -> Publishers.Map<Self, T> where Output == T? {
    return map { $0 ?? output }
  }
}
extension Publisher where Output: Publisher, Output.Failure == Failure {
  public func switchToLatest() -> Publishers.SwitchToLatest<Output, Self> { return Publishers.SwitchToLatest(upstream: self) }
}

extension Publisher {
  public func tryMap<T>(_ transform: @escaping (Output) throws -> T) -> Publishers.TryMap<Self, T> {
    return Publishers.TryMap(upstream: self, transform: transform)
  }
  public func tryFilter(_ isIncluded: @escaping (Output) throws -> Bool) -> Publishers.TryFilter<Self> {
    return Publishers.TryFilter(upstream: self, isIncluded: isIncluded)
  }
  public func tryCompactMap<T>(_ transform: @escaping (Output) throws -> T?) -> Publishers.TryCompactMap<Self, T> {
    return Publishers.TryCompactMap(upstream: self, transform: transform)
  }
  public func tryDrop(while predicate: @escaping (Output) throws -> Bool) -> Publishers.TryDropWhile<Self> {
    return Publishers.TryDropWhile(upstream: self, predicate: predicate)
  }
  public func tryPrefix(while predicate: @escaping (Output) throws -> Bool) -> Publishers.TryPrefixWhile<Self> {
    return Publishers.TryPrefixWhile(upstream: self, predicate: predicate)
  }
  public func tryFirst(where predicate: @escaping (Output) throws -> Bool) -> Publishers.TryFirstWhere<Self> {
    return Publishers.TryFirstWhere(upstream: self, predicate: predicate)
  }
  public func last(where predicate: @escaping (Output) -> Bool) -> Publishers.LastWhere<Self> {
    return Publishers.LastWhere(upstream: self, predicate: predicate)
  }
  public func tryLast(where predicate: @escaping (Output) throws -> Bool) -> Publishers.TryLastWhere<Self> {
    return Publishers.TryLastWhere(upstream: self, predicate: predicate)
  }
  public func tryRemoveDuplicates(by predicate: @escaping (Output, Output) throws -> Bool) -> Publishers.TryRemoveDuplicates<Self> {
    return Publishers.TryRemoveDuplicates(upstream: self, predicate: predicate)
  }
  public func tryScan<T>(_ initialResult: T, _ nextPartialResult: @escaping (T, Output) throws -> T) -> Publishers.TryScan<Self, T> {
    return Publishers.TryScan(upstream: self, initialResult: initialResult, nextPartialResult: nextPartialResult)
  }
  public func reduce<T>(_ initialResult: T, _ nextPartialResult: @escaping (T, Output) -> T) -> Publishers.Reduce<Self, T> {
    return Publishers.Reduce(upstream: self, initial: initialResult, nextPartialResult: nextPartialResult)
  }
  public func tryReduce<T>(_ initialResult: T, _ nextPartialResult: @escaping (T, Output) throws -> T) -> Publishers.TryReduce<Self, T> {
    return Publishers.TryReduce(upstream: self, initial: initialResult, nextPartialResult: nextPartialResult)
  }
  public func count() -> Publishers.Count<Self> { return Publishers.Count(upstream: self) }
  public func min(by areInIncreasingOrder: @escaping (Output, Output) -> Bool) -> Publishers.Comparison<Self> {
    return Publishers.Comparison(upstream: self, areInIncreasingOrder: { a, b in areInIncreasingOrder(b, a) })
  }
  public func max(by areInIncreasingOrder: @escaping (Output, Output) -> Bool) -> Publishers.Comparison<Self> {
    return Publishers.Comparison(upstream: self, areInIncreasingOrder: areInIncreasingOrder)
  }
  public func tryMin(by areInIncreasingOrder: @escaping (Output, Output) throws -> Bool) -> Publishers.TryComparison<Self> {
    return Publishers.TryComparison(upstream: self, areInIncreasingOrder: { a, b in try areInIncreasingOrder(b, a) })
  }
  public func tryMax(by areInIncreasingOrder: @escaping (Output, Output) throws -> Bool) -> Publishers.TryComparison<Self> {
    return Publishers.TryComparison(upstream: self, areInIncreasingOrder: areInIncreasingOrder)
  }
  public func contains(where predicate: @escaping (Output) -> Bool) -> Publishers.ContainsWhere<Self> {
    return Publishers.ContainsWhere(upstream: self, predicate: predicate)
  }
  public func tryContains(where predicate: @escaping (Output) throws -> Bool) -> Publishers.TryContainsWhere<Self> {
    return Publishers.TryContainsWhere(upstream: self, predicate: predicate)
  }
  public func allSatisfy(_ predicate: @escaping (Output) -> Bool) -> Publishers.AllSatisfy<Self> {
    return Publishers.AllSatisfy(upstream: self, predicate: predicate)
  }
  public func tryAllSatisfy(_ predicate: @escaping (Output) throws -> Bool) -> Publishers.TryAllSatisfy<Self> {
    return Publishers.TryAllSatisfy(upstream: self, predicate: predicate)
  }
  public func replaceEmpty(with output: Output) -> Publishers.ReplaceEmpty<Self> {
    return Publishers.ReplaceEmpty(upstream: self, output: output)
  }
  public func print(_ prefix: String = "", to stream: TextOutputStream? = nil) -> Publishers.Print<Self> {
    return Publishers.Print(upstream: self, prefix: prefix, to: stream)
  }
  public func breakpoint(receiveSubscription: ((Subscription) -> Bool)? = nil, receiveOutput: ((Output) -> Bool)? = nil,
                         receiveCompletion: ((Subscribers.Completion<Failure>) -> Bool)? = nil) -> Publishers.Breakpoint<Self> {
    return Publishers.Breakpoint(upstream: self, receiveSubscription: receiveSubscription, receiveOutput: receiveOutput,
                                 receiveCompletion: receiveCompletion)
  }
  public func breakpointOnError() -> Publishers.Breakpoint<Self> {
    return breakpoint(receiveCompletion: { if case .failure = $0 { return true }; return false })
  }
  public func assertNoFailure(_ prefix: String = "", file: StaticString = #file, line: UInt = #line)
    -> Publishers.AssertNoFailure<Self> {
    return Publishers.AssertNoFailure(upstream: self, prefix: prefix, file: file, line: line)
  }
  public func decode<Item: Decodable, Coder: TopLevelDecoder>(type: Item.Type, decoder: Coder)
    -> Publishers.Decode<Self, Item, Coder> where Output == Coder.Input {
    return Publishers.Decode(upstream: self, decoder: decoder)
  }
  public func append<P: Publisher>(_ publisher: P) -> Publishers.Concatenate<Self, P>
  where Output == P.Output, Failure == P.Failure {
    return Publishers.Concatenate(prefix: self, suffix: publisher)
  }
  public func prepend<P: Publisher>(_ publisher: P) -> Publishers.Concatenate<P, Self>
  where Output == P.Output, Failure == P.Failure {
    return Publishers.Concatenate(prefix: publisher, suffix: self)
  }
  public func append(_ elements: Output...) -> Publishers.Concatenate<Self, Publishers.Sequence<[Output], Failure>> {
    return append(Publishers.Sequence(sequence: elements))
  }
  public func prepend(_ elements: Output...) -> Publishers.Concatenate<Publishers.Sequence<[Output], Failure>, Self> {
    return prepend(Publishers.Sequence(sequence: elements))
  }
  public func append<S: Swift.Sequence>(_ elements: S) -> Publishers.Concatenate<Self, Publishers.Sequence<S, Failure>>
  where Output == S.Element {
    return append(Publishers.Sequence(sequence: elements))
  }
  public func prepend<S: Swift.Sequence>(_ elements: S) -> Publishers.Concatenate<Publishers.Sequence<S, Failure>, Self>
  where Output == S.Element {
    return prepend(Publishers.Sequence(sequence: elements))
  }
  public func retry(_ retries: Int) -> Publishers.Retry<Self> { return Publishers.Retry(upstream: self, retries: retries) }
  public func timeout<S: Scheduler>(_ interval: S.SchedulerTimeType.Stride, scheduler: S, options: S.SchedulerOptions? = nil,
                                    customError: (() -> Failure)? = nil) -> Publishers.Timeout<Self, S> {
    return Publishers.Timeout(upstream: self, interval: interval, scheduler: scheduler, options: options,
                              customError: customError)
  }
  public func subscribe<S: Scheduler>(on scheduler: S, options: S.SchedulerOptions? = nil) -> Publishers.SubscribeOn<Self, S> {
    return Publishers.SubscribeOn(upstream: self, scheduler: scheduler, options: options)
  }
  public func measureInterval<S: Scheduler>(using scheduler: S, options: S.SchedulerOptions? = nil)
    -> Publishers.MeasureInterval<Self, S> {
    return Publishers.MeasureInterval(upstream: self, scheduler: scheduler)
  }
  public func buffer(size: Int, prefetch: Publishers.PrefetchStrategy,
                     whenFull: Publishers.BufferingStrategy<Failure>) -> Publishers.Buffer<Self> {
    return Publishers.Buffer(upstream: self, size: size, prefetch: prefetch, whenFull: whenFull)
  }
  public func multicast<S: Subject>(_ createSubject: @escaping () -> S) -> Publishers.Multicast<Self, S>
  where Failure == S.Failure, Output == S.Output {
    return Publishers.Multicast(upstream: self, createSubject: createSubject)
  }
  public func multicast<S: Subject>(subject: S) -> Publishers.Multicast<Self, S> where Failure == S.Failure, Output == S.Output {
    return Publishers.Multicast(upstream: self, createSubject: { subject })
  }
  public func makeConnectable() -> Publishers.MakeConnectable<Self> where Failure == Never {
    return Publishers.MakeConnectable(upstream: self)
  }
  public func subscribe<S: Subject>(_ subject: S) -> AnyCancellable where Output == S.Output, Failure == S.Failure {
    return sink(receiveCompletion: { subject.send(completion: $0) }, receiveValue: { subject.send($0) })
  }
}

extension Publisher where Output: Encodable {
  public func encode<Coder: TopLevelEncoder>(encoder: Coder) -> Publishers.Encode<Self, Coder> {
    return Publishers.Encode(upstream: self, encoder: encoder)
  }
}

extension Publisher where Output: Equatable {
  public func contains(_ output: Output) -> Publishers.Contains<Self> { return Publishers.Contains(upstream: self, output: output) }
}

extension Publisher where Output: Comparable {
  public func min() -> Publishers.Comparison<Self> { return min(by: <) }
  public func max() -> Publishers.Comparison<Self> { return max(by: <) }
}

extension Publisher {
  public func tryCatch<P: Publisher>(_ handler: @escaping (Failure) throws -> P) -> Publishers.TryCatch<Self, P>
  where Output == P.Output {
    return Publishers.TryCatch(upstream: self, handler: handler)
  }
}
