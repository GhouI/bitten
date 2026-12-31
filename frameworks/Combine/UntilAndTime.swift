// map through key paths, first, ignoreOutput, prefix and drop until another
// publisher speaks, collecting by time, and the overloads for publishers that
// never fail.

extension Publishers {
  public struct MapKeyPath<Upstream: Publisher, Output>: Publisher {
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let keyPath: KeyPath<Upstream.Output, Output>
    public func receive<S: Subscriber>(subscriber: S) where Output == S.Input, S.Failure == Upstream.Failure {
      let k0 = keyPath
      upstream.receive(subscriber: _OperatorSubscription<Upstream.Output, Failure, S>(
        subscriber, value: { v, op in op.emit(v[keyPath: k0]) }, completion: { c, op in op.finish(c) }))
    }
  }
  public struct MapKeyPath2<Upstream: Publisher, Output0, Output1>: Publisher {
    public typealias Output = (Output0, Output1)
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let keyPath0: KeyPath<Upstream.Output, Output0>
    public let keyPath1: KeyPath<Upstream.Output, Output1>
    public func receive<S: Subscriber>(subscriber: S) where S.Input == (Output0, Output1), S.Failure == Upstream.Failure {
      let k0 = keyPath0, k1 = keyPath1
      upstream.receive(subscriber: _OperatorSubscription<Upstream.Output, Failure, S>(
        subscriber, value: { v, op in op.emit((v[keyPath: k0], v[keyPath: k1])) }, completion: { c, op in op.finish(c) }))
    }
  }
  public struct MapKeyPath3<Upstream: Publisher, Output0, Output1, Output2>: Publisher {
    public typealias Output = (Output0, Output1, Output2)
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let keyPath0: KeyPath<Upstream.Output, Output0>
    public let keyPath1: KeyPath<Upstream.Output, Output1>
    public let keyPath2: KeyPath<Upstream.Output, Output2>
    public func receive<S: Subscriber>(subscriber: S) where S.Input == (Output0, Output1, Output2), S.Failure == Upstream.Failure {
      let k0 = keyPath0, k1 = keyPath1, k2 = keyPath2
      upstream.receive(subscriber: _OperatorSubscription<Upstream.Output, Failure, S>(
        subscriber, value: { v, op in op.emit((v[keyPath: k0], v[keyPath: k1], v[keyPath: k2])) }, completion: { c, op in op.finish(c) }))
    }
  }

  /// The first value, then finished.
  public struct First<Upstream: Publisher>: Publisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public init(upstream: Upstream) { self.upstream = upstream }
    public func receive<S: Subscriber>(subscriber: S) where Failure == S.Failure, Output == S.Input {
      upstream.receive(subscriber: _OperatorSubscription<Output, Failure, S>(
        subscriber,
        value: { v, op in
          op.emit(v)
          op.finish(.finished)
          return .none
        },
        completion: { c, op in op.finish(c) }))
    }
  }

  /// Only the completion.
  public struct IgnoreOutput<Upstream: Publisher>: Publisher {
    public typealias Output = Never
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public init(upstream: Upstream) { self.upstream = upstream }
    public func receive<S: Subscriber>(subscriber: S) where Failure == S.Failure, S.Input == Never {
      upstream.receive(subscriber: _OperatorSubscription<Upstream.Output, Failure, S>(
        subscriber, wantsAll: true, value: { _, _ in .none }, completion: { c, op in op.finish(c) }))
    }
  }

  /// Values until `other` gives one; then finished.
  public struct PrefixUntilOutput<Upstream: Publisher, Other: Publisher>: Publisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let other: Other
    public init(upstream: Upstream, other: Other) {
      self.upstream = upstream
      self.other = other
    }
    public func receive<S: Subscriber>(subscriber: S) where Failure == S.Failure, Output == S.Input {
      let op = _OperatorSubscription<Output, Failure, S>(
        subscriber, value: { v, op in op.emit(v) }, completion: { c, op in op.finish(c) })
      let signal = _Signal<Other>(until: { [weak op] in op?.finish(.finished) }, ended: {})
      op.onCancel = { signal.cancel() }
      other.receive(subscriber: signal)
      upstream.receive(subscriber: op)
    }
  }

  /// Values once `other` has given one. Finished at once if `other` finishes
  /// without.
  public struct DropUntilOutput<Upstream: Publisher, Other: Publisher>: Publisher where Upstream.Failure == Other.Failure {
    public typealias Output = Upstream.Output
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let other: Other
    public init(upstream: Upstream, other: Other) {
      self.upstream = upstream
      self.other = other
    }
    public func receive<S: Subscriber>(subscriber: S) where Output == S.Input, Other.Failure == S.Failure {
      let open = _Cell(false)
      let op = _OperatorSubscription<Output, Failure, S>(
        subscriber, value: { v, op in open.value ? op.emit(v) : .max(1) }, completion: { c, op in op.finish(c) })
      let signal = _Signal<Other>(until: { open.value = true },
                                  ended: { [weak op] in if !open.value { op?.finish(.finished) } },
                                  failed: { [weak op] e in op?.finish(.failure(e)) })
      op.onCancel = { signal.cancel() }
      other.receive(subscriber: signal)
      upstream.receive(subscriber: op)
    }
  }

  public enum TimeGroupingStrategy<Context: Scheduler> {
    /// What came in each span of time.
    case byTime(Context, Context.SchedulerTimeType.Stride)
    /// The same, given early when it reaches the count.
    case byTimeOrCount(Context, Context.SchedulerTimeType.Stride, Int)
  }
  public struct CollectByTime<Upstream: Publisher, Context: Scheduler>: Publisher {
    public typealias Output = [Upstream.Output]
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let strategy: Publishers.TimeGroupingStrategy<Context>
    public let options: Context.SchedulerOptions?
    public init(upstream: Upstream, strategy: Publishers.TimeGroupingStrategy<Context>, options: Context.SchedulerOptions?) {
      self.upstream = upstream
      self.strategy = strategy
      self.options = options
    }
    public func receive<S: Subscriber>(subscriber: S) where Failure == S.Failure, S.Input == [Upstream.Output] {
      let scheduler: Context, span: Context.SchedulerTimeType.Stride, most: Int
      switch strategy {
      case .byTime(let s, let t): (scheduler, span, most) = (s, t, .max)
      case .byTimeOrCount(let s, let t, let n): (scheduler, span, most) = (s, t, Swift.max(n, 1))
      }
      let lock = _CombineLock()
      var group: [Upstream.Output] = []
      func take() -> [Upstream.Output] {
        return lock.withLock {
          defer { group = [] }
          return group
        }
      }
      let timer = _Cell<Cancellable?>(nil)
      let op = _OperatorSubscription<Upstream.Output, Failure, S>(
        subscriber, wantsAll: true,
        value: { v, op in
          let full: [Upstream.Output]? = lock.withLock {
            group.append(v)
            guard group.count >= most else { return nil }
            defer { group = [] }
            return group
          }
          if let full { op.emit(full) }
          return .none
        },
        completion: { c, op in
          let rest = take()
          if case .finished = c, !rest.isEmpty { op.emit(rest) }
          op.finish(c)
        })
      op.onCancel = {
        timer.value?.cancel()
        timer.value = nil
      }
      upstream.receive(subscriber: op)
      guard op.isActive else { return }
      timer.value = scheduler.schedule(after: scheduler.now.advanced(by: span), interval: span,
                                       tolerance: scheduler.minimumTolerance, options: options) { [weak op] in
        guard let op else { return }
        let all = take()
        if !all.isEmpty { op.emit(all) }
      }
      if !op.isActive { timer.value?.cancel() }
    }
  }
}

/// Waits for one value of another publisher.
private final class _Signal<Other: Publisher>: Subscriber {
  typealias Input = Other.Output
  typealias Failure = Other.Failure
  private let lock = _CombineLock()
  private var subscription: Subscription?
  private var over = false
  private let until: () -> Void, ended: () -> Void, failed: ((Failure) -> Void)?
  init(until: @escaping () -> Void, ended: @escaping () -> Void, failed: ((Failure) -> Void)? = nil) {
    self.until = until
    self.ended = ended
    self.failed = failed
  }
  func receive(subscription s: Subscription) {
    let ok: Bool = lock.withLock {
      guard !over, subscription == nil else { return false }
      subscription = s
      return true
    }
    if ok { s.request(.max(1)) } else { s.cancel() }
  }
  func receive(_ input: Input) -> Subscribers.Demand {
    if !lock.withLock({ over }) {
      cancel()
      until()
    }
    return .none
  }
  func receive(completion: Subscribers.Completion<Failure>) {
    let first: Bool = lock.withLock {
      defer { over = true }
      subscription = nil
      return !over
    }
    guard first else { return }
    if case .failure(let e) = completion, let failed { failed(e) } else { ended() }
  }
  func cancel() {
    let s: Subscription? = lock.withLock {
      over = true
      let s = subscription
      subscription = nil
      return s
    }
    s?.cancel()
  }
}

extension Publisher {
  public func map<T>(_ keyPath: KeyPath<Output, T>) -> Publishers.MapKeyPath<Self, T> {
    return Publishers.MapKeyPath(upstream: self, keyPath: keyPath)
  }
  public func map<T0, T1>(_ keyPath0: KeyPath<Output, T0>, _ keyPath1: KeyPath<Output, T1>) -> Publishers.MapKeyPath2<Self, T0, T1> {
    return Publishers.MapKeyPath2(upstream: self, keyPath0: keyPath0, keyPath1: keyPath1)
  }
  public func map<T0, T1, T2>(_ keyPath0: KeyPath<Output, T0>, _ keyPath1: KeyPath<Output, T1>, _ keyPath2: KeyPath<Output, T2>)
    -> Publishers.MapKeyPath3<Self, T0, T1, T2> {
    return Publishers.MapKeyPath3(upstream: self, keyPath0: keyPath0, keyPath1: keyPath1, keyPath2: keyPath2)
  }
  public func first() -> Publishers.First<Self> { return Publishers.First(upstream: self) }
  public func ignoreOutput() -> Publishers.IgnoreOutput<Self> { return Publishers.IgnoreOutput(upstream: self) }
  public func prefix<P: Publisher>(untilOutputFrom publisher: P) -> Publishers.PrefixUntilOutput<Self, P> {
    return Publishers.PrefixUntilOutput(upstream: self, other: publisher)
  }
  public func drop<P: Publisher>(untilOutputFrom publisher: P) -> Publishers.DropUntilOutput<Self, P> where Failure == P.Failure {
    return Publishers.DropUntilOutput(upstream: self, other: publisher)
  }
  public func collect<S: Scheduler>(_ strategy: Publishers.TimeGroupingStrategy<S>, options: S.SchedulerOptions? = nil)
    -> Publishers.CollectByTime<Self, S> {
    return Publishers.CollectByTime(upstream: self, strategy: strategy, options: options)
  }
  public func subscribe<S: Subscriber>(_ subscriber: S) where Failure == S.Failure, Output == S.Input {
    receive(subscriber: subscriber)
  }

  // flatMap where one side can't fail
  public func flatMap<P: Publisher>(maxPublishers: Subscribers.Demand = .unlimited, _ transform: @escaping (Output) -> P)
    -> Publishers.FlatMap<Publishers.SetFailureType<P, Failure>, Self> where P.Failure == Never {
    return flatMap(maxPublishers: maxPublishers) { transform($0).setFailureType(to: Failure.self) }
  }
}
extension Publisher where Failure == Never {
  public func flatMap<P: Publisher>(maxPublishers: Subscribers.Demand = .unlimited, _ transform: @escaping (Output) -> P)
    -> Publishers.FlatMap<P, Publishers.SetFailureType<Self, P.Failure>> {
    return Publishers.FlatMap(upstream: setFailureType(to: P.Failure.self), maxPublishers: maxPublishers, transform: transform)
  }
  public func flatMap<P: Publisher>(maxPublishers: Subscribers.Demand = .unlimited, _ transform: @escaping (Output) -> P)
    -> Publishers.FlatMap<P, Self> where P.Failure == Never {
    return Publishers.FlatMap(upstream: self, maxPublishers: maxPublishers, transform: transform)
  }
}
extension Publisher where Output: Publisher, Output.Failure == Never {
  public func switchToLatest()
    -> Publishers.SwitchToLatest<Publishers.SetFailureType<Output, Failure>, Publishers.Map<Self, Publishers.SetFailureType<Output, Failure>>> {
    return Publishers.SwitchToLatest(upstream: map { (p: Output) in p.setFailureType(to: Failure.self) })
  }
}
extension Publisher where Failure == Never, Output: Publisher {
  public func switchToLatest() -> Publishers.SwitchToLatest<Output, Publishers.SetFailureType<Self, Output.Failure>> {
    return Publishers.SwitchToLatest(upstream: setFailureType(to: Output.Failure.self))
  }
}
extension Publisher where Failure == Never, Output: Publisher, Output.Failure == Never {
  public func switchToLatest() -> Publishers.SwitchToLatest<Output, Self> { return Publishers.SwitchToLatest(upstream: self) }
}

// ---- operators on operators, folded into one ---------------------------------------

extension Publishers.Map {
  public func map<T>(_ transform: @escaping (Output) -> T) -> Publishers.Map<Upstream, T> {
    let first = self.transform
    return .init(upstream: upstream) { transform(first($0)) }
  }
  public func tryMap<T>(_ transform: @escaping (Output) throws -> T) -> Publishers.TryMap<Upstream, T> {
    let first = self.transform
    return .init(upstream: upstream) { try transform(first($0)) }
  }
}
extension Publishers.TryMap {
  public func map<T>(_ transform: @escaping (Output) -> T) -> Publishers.TryMap<Upstream, T> {
    let first = self.transform
    return .init(upstream: upstream) { transform(try first($0)) }
  }
  public func tryMap<T>(_ transform: @escaping (Output) throws -> T) -> Publishers.TryMap<Upstream, T> {
    let first = self.transform
    return .init(upstream: upstream) { try transform(try first($0)) }
  }
}
extension Publishers.CompactMap {
  public func compactMap<T>(_ transform: @escaping (Output) -> T?) -> Publishers.CompactMap<Upstream, T> {
    let first = self.transform
    return .init(upstream: upstream) { first($0).flatMap(transform) }
  }
  public func map<T>(_ transform: @escaping (Output) -> T) -> Publishers.CompactMap<Upstream, T> {
    let first = self.transform
    return .init(upstream: upstream) { first($0).map(transform) }
  }
}
extension Publishers.TryCompactMap {
  public func compactMap<T>(_ transform: @escaping (Output) throws -> T?) -> Publishers.TryCompactMap<Upstream, T> {
    let first = self.transform
    return .init(upstream: upstream) { try first($0).flatMap(transform) }
  }
}
extension Publishers.Filter {
  public func filter(_ isIncluded: @escaping (Publishers.Filter<Upstream>.Output) -> Bool) -> Publishers.Filter<Upstream> {
    let first = self.isIncluded
    return .init(upstream: upstream) { first($0) && isIncluded($0) }
  }
  public func tryFilter(_ isIncluded: @escaping (Publishers.Filter<Upstream>.Output) throws -> Bool) -> Publishers.TryFilter<Upstream> {
    let first = self.isIncluded
    return .init(upstream: upstream) { try first($0) && isIncluded($0) }
  }
}
extension Publishers.TryFilter {
  public func filter(_ isIncluded: @escaping (Publishers.TryFilter<Upstream>.Output) -> Bool) -> Publishers.TryFilter<Upstream> {
    let first = self.isIncluded
    return .init(upstream: upstream) { try first($0) && isIncluded($0) }
  }
  public func tryFilter(_ isIncluded: @escaping (Publishers.TryFilter<Upstream>.Output) throws -> Bool) -> Publishers.TryFilter<Upstream> {
    let first = self.isIncluded
    return .init(upstream: upstream) { try first($0) && isIncluded($0) }
  }
}

// ---- small things on the protocols --------------------------------------------------

extension Subscriber where Input == Void {
  public func receive() -> Subscribers.Demand { return receive(()) }
}
extension Cancellable {
  /// Kept in the collection, and cancelled when it goes from there.
  public func store<C: RangeReplaceableCollection>(in collection: inout C) where C.Element == AnyCancellable {
    collection.append(AnyCancellable(self))
  }
  public func store(in set: inout Set<AnyCancellable>) { set.insert(AnyCancellable(self)) }
}

// Equal when their parts are.
extension Publishers.First: Equatable where Upstream: Equatable {}
extension Publishers.IgnoreOutput: Equatable where Upstream: Equatable {}
extension Publishers.PrefixUntilOutput: Equatable where Upstream: Equatable, Other: Equatable {}
extension Publishers.DropUntilOutput: Equatable where Upstream: Equatable, Other: Equatable {}
