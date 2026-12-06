// Combine's operators beyond map and dropFirst, and the simple publishers
// (Future, Deferred, Empty, Fail, sequences). Each operator subscription is
// an _OperatorSubscription (Combine.swift): it lives as long as its
// downstream, and cancelling it cancels its upstream. Values are delivered
// synchronously on the sender's thread unless a scheduler is involved.

// ---- several upstreams -----------------------------------------------------------------------

/// The downstream's one subscription over several upstream subscriptions
/// (merge, combineLatest, zip, flatMap): cancelling it cancels them all.
final class _MultiSubscription: Subscription {
  private let lock = _CombineLock()
  private var subscriptions: [Subscription] = []
  var onCancel: (() -> Void)? {
    get { return lock.withLock { _onCancel } }
    set { lock.withLock { _onCancel = newValue } }
  }
  private var _onCancel: (() -> Void)?
  var cancelled: Bool { return lock.withLock { _cancelled } }
  private var _cancelled = false
  /// What the operator keeps between values (its state object): owned by
  /// the subscription the downstream holds, let go once over.
  var owner: AnyObject? {
    get { return lock.withLock { _owner } }
    set { lock.withLock { _owner = newValue } }
  }
  private var _owner: AnyObject?
  func add(_ s: Subscription) {
    let ok: Bool = lock.withLock {
      if _cancelled { return false }
      subscriptions.append(s)
      return true
    }
    if !ok { s.cancel() }
  }
  func request(_ demand: Subscribers.Demand) {
    let all = lock.withLock { subscriptions }
    for s in all { s.request(demand) }
  }
  func cancel() {
    let (all, c): ([Subscription], (() -> Void)?) = lock.withLock {
      guard !_cancelled else { return ([], nil) }
      _cancelled = true
      let prev = subscriptions
      subscriptions = []
      let prevC = _onCancel
      _onCancel = nil
      _owner = nil
      return (prev, prevC)
    }
    for s in all { s.cancel() }
    c?()
  }
}

/// A subscriber to one of several upstreams, reporting to closures.
final class _Branch<Input, Failure: Error>: Subscriber {
  let onSubscription: (Subscription) -> Void
  let onValue: (Input) -> Void
  let onCompletion: (Subscribers.Completion<Failure>) -> Void
  init(subscription: @escaping (Subscription) -> Void, value: @escaping (Input) -> Void,
       completion: @escaping (Subscribers.Completion<Failure>) -> Void) {
    onSubscription = subscription
    onValue = value
    onCompletion = completion
  }
  func receive(subscription: Subscription) {
    onSubscription(subscription)
    subscription.request(.unlimited)
  }
  func receive(_ input: Input) -> Subscribers.Demand {
    onValue(input)
    return .none
  }
  func receive(completion: Subscribers.Completion<Failure>) { onCompletion(completion) }
}

/// Merges any number of upstreams: values as they come, finished when all
/// have finished, failed as soon as one fails.
final class _Merger<Output, Failure: Error, Downstream: Subscriber>
where Downstream.Input == Output, Downstream.Failure == Failure {
  private let lock = _CombineLock()
  var downstream: Downstream?
  let multi = _MultiSubscription()
  var remaining: Int
  init(_ downstream: Downstream, count: Int) {
    self.downstream = downstream
    remaining = count
    multi.owner = self
    multi.onCancel = { [weak self] in
      guard let self else { return }
      self.lock.withLock { self.downstream = nil }
    }
  }
  func start<P: Publisher>(_ publishers: [P]) where P.Output == Output, P.Failure == Failure {
    let d = lock.withLock { downstream }
    d?.receive(subscription: multi)
    if publishers.isEmpty { finish(.finished) }
    for p in publishers { add(p) }
  }
  func add<P: Publisher>(_ p: P) where P.Output == Output, P.Failure == Failure {
    p.receive(subscriber: _Branch<Output, Failure>(
      subscription: { [weak self] s in
        guard let self else { return s.cancel() }
        self.multi.add(s)
      },
      value: { [weak self] v in
        guard let self else { return }
        let d = self.lock.withLock { self.downstream }
        _ = d?.receive(v)
      },
      completion: { [weak self] c in
        guard let self else { return }
        if case .failure = c { return self.finish(c) }
        let done: Bool = self.lock.withLock {
          self.remaining -= 1
          return self.remaining == 0
        }
        if done { self.finish(.finished) }
      }))
  }
  func incrementRemaining() -> Bool {
    return lock.withLock {
      guard downstream != nil else { return false }
      remaining += 1
      return true
    }
  }
  func decrementRemaining() {
    let done: Bool = lock.withLock {
      remaining -= 1
      return remaining == 0
    }
    if done { finish(.finished) }
  }
  func finish(_ c: Subscribers.Completion<Failure>) {
    let d: Downstream? = lock.withLock {
      guard let prev = downstream else { return nil }
      downstream = nil
      return prev
    }
    guard let d else { return }
    multi.cancel()
    d.receive(completion: c)
  }
}

// ---- operators on one upstream -------------------------------------------------------------

extension Publishers {
  public struct Filter<Upstream: Publisher>: Publisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let isIncluded: (Upstream.Output) -> Bool
    public init(upstream: Upstream, isIncluded: @escaping (Upstream.Output) -> Bool) {
      self.upstream = upstream
      self.isIncluded = isIncluded
    }
    public func receive<S: Subscriber>(subscriber: S) where Failure == S.Failure, Output == S.Input {
      let p = isIncluded
      upstream.receive(subscriber: _OperatorSubscription<Output, Failure, S>(
        subscriber, value: { v, op in p(v) ? op.emit(v) : .max(1) }, completion: { c, op in op.finish(c) }))
    }
  }

  public struct CompactMap<Upstream: Publisher, Output>: Publisher {
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let transform: (Upstream.Output) -> Output?
    public init(upstream: Upstream, transform: @escaping (Upstream.Output) -> Output?) {
      self.upstream = upstream
      self.transform = transform
    }
    public func receive<S: Subscriber>(subscriber: S) where Output == S.Input, Failure == S.Failure {
      let t = transform
      upstream.receive(subscriber: _OperatorSubscription<Upstream.Output, Failure, S>(
        subscriber, value: { v, op in t(v).map { op.emit($0) } ?? .max(1) }, completion: { c, op in op.finish(c) }))
    }
  }

  public struct RemoveDuplicates<Upstream: Publisher>: Publisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let predicate: (Output, Output) -> Bool
    public init(upstream: Upstream, predicate: @escaping (Output, Output) -> Bool) {
      self.upstream = upstream
      self.predicate = predicate
    }
    public func receive<S: Subscriber>(subscriber: S) where Failure == S.Failure, Output == S.Input {
      let same = predicate
      var last: Output?
      upstream.receive(subscriber: _OperatorSubscription<Output, Failure, S>(
        subscriber,
        value: { v, op in
          if let l = last, same(l, v) { return .max(1) }
          last = v
          return op.emit(v)
        },
        completion: { c, op in op.finish(c) }))
    }
  }

  public struct Scan<Upstream: Publisher, Output>: Publisher {
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let initialResult: Output
    public let nextPartialResult: (Output, Upstream.Output) -> Output
    public init(upstream: Upstream, initialResult: Output, nextPartialResult: @escaping (Output, Upstream.Output) -> Output) {
      self.upstream = upstream
      self.initialResult = initialResult
      self.nextPartialResult = nextPartialResult
    }
    public func receive<S: Subscriber>(subscriber: S) where Output == S.Input, Failure == S.Failure {
      var acc = initialResult
      let next = nextPartialResult
      upstream.receive(subscriber: _OperatorSubscription<Upstream.Output, Failure, S>(
        subscriber,
        value: { v, op in
          acc = next(acc, v)
          return op.emit(acc)
        },
        completion: { c, op in op.finish(c) }))
    }
  }

  public struct DropWhile<Upstream: Publisher>: Publisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let predicate: (Output) -> Bool
    public init(upstream: Upstream, predicate: @escaping (Output) -> Bool) {
      self.upstream = upstream
      self.predicate = predicate
    }
    public func receive<S: Subscriber>(subscriber: S) where Failure == S.Failure, Output == S.Input {
      let p = predicate
      var dropping = true
      upstream.receive(subscriber: _OperatorSubscription<Output, Failure, S>(
        subscriber,
        value: { v, op in
          if dropping && p(v) { return .max(1) }
          dropping = false
          return op.emit(v)
        },
        completion: { c, op in op.finish(c) }))
    }
  }

  /// prefix(_:), prefix(while:), first() and first(where:): values until a
  /// count or a condition is reached, then finished (upstream cancelled).
  public struct Output<Upstream: Publisher>: Publisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let range: CountableRange<Int>
    public init(upstream: Upstream, range: CountableRange<Int>) {
      self.upstream = upstream
      self.range = range
    }
    public func receive<S: Subscriber>(subscriber: S) where Failure == S.Failure, Output == S.Input {
      let r = range
      if r.isEmpty {
        let sub = _MultiSubscription()
        subscriber.receive(subscription: sub)
        if !sub.cancelled { subscriber.receive(completion: .finished) }
        return
      }
      var index = 0
      let op = _OperatorSubscription<Output, Failure, S>(
        subscriber,
        value: { v, op in
          defer { index += 1 }
          if index < r.lowerBound { return .max(1) }
          let more = op.emit(v)
          if index + 1 >= r.upperBound { op.finish(Subscribers.Completion<Failure>.finished) }
          return more
        },
        completion: { c, op in op.finish(c) })
      upstream.receive(subscriber: op)
    }
  }

  public struct PrefixWhile<Upstream: Publisher>: Publisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let predicate: (Output) -> Bool
    public init(upstream: Upstream, predicate: @escaping (Output) -> Bool) {
      self.upstream = upstream
      self.predicate = predicate
    }
    public func receive<S: Subscriber>(subscriber: S) where Failure == S.Failure, Output == S.Input {
      let p = predicate
      upstream.receive(subscriber: _OperatorSubscription<Output, Failure, S>(
        subscriber,
        value: { v, op in
          guard p(v) else {
            op.finish(.finished)
            return .none
          }
          return op.emit(v)
        },
        completion: { c, op in op.finish(c) }))
    }
  }

  public struct FirstWhere<Upstream: Publisher>: Publisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let predicate: (Output) -> Bool
    public init(upstream: Upstream, predicate: @escaping (Output) -> Bool) {
      self.upstream = upstream
      self.predicate = predicate
    }
    public func receive<S: Subscriber>(subscriber: S) where Failure == S.Failure, Output == S.Input {
      let p = predicate
      upstream.receive(subscriber: _OperatorSubscription<Output, Failure, S>(
        subscriber,
        value: { v, op in
          guard p(v) else { return .max(1) }
          _ = op.emit(v)
          op.finish(.finished)
          return .none
        },
        completion: { c, op in op.finish(c) }))
    }
  }

  public struct Last<Upstream: Publisher>: Publisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public init(upstream: Upstream) { self.upstream = upstream }
    public func receive<S: Subscriber>(subscriber: S) where Failure == S.Failure, Output == S.Input {
      var last: Output?
      upstream.receive(subscriber: _OperatorSubscription<Output, Failure, S>(
        subscriber,
        value: { v, _ in
          last = v
          return .max(1)
        },
        completion: { c, op in
          if case .finished = c, let l = last { _ = op.emit(l) }
          op.finish(c)
        }))
    }
  }

  public struct Collect<Upstream: Publisher>: Publisher {
    public typealias Output = [Upstream.Output]
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public init(upstream: Upstream) { self.upstream = upstream }
    public func receive<S: Subscriber>(subscriber: S) where Failure == S.Failure, Output == S.Input {
      var all: [Upstream.Output] = []
      upstream.receive(subscriber: _OperatorSubscription<Upstream.Output, Failure, S>(
        subscriber,
        value: { v, _ in
          all.append(v)
          return .max(1)
        },
        completion: { c, op in
          if case .finished = c { _ = op.emit(all) }
          op.finish(c)
        }))
    }
  }

  public struct CollectByCount<Upstream: Publisher>: Publisher {
    public typealias Output = [Upstream.Output]
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let count: Int
    public init(upstream: Upstream, count: Int) {
      self.upstream = upstream
      self.count = count
    }
    public func receive<S: Subscriber>(subscriber: S) where Failure == S.Failure, Output == S.Input {
      var chunk: [Upstream.Output] = []
      let n = Swift.max(count, 1)
      upstream.receive(subscriber: _OperatorSubscription<Upstream.Output, Failure, S>(
        subscriber,
        value: { v, op in
          chunk.append(v)
          guard chunk.count == n else { return .max(1) }
          let full = chunk
          chunk = []
          return op.emit(full)
        },
        completion: { c, op in
          if case .finished = c, !chunk.isEmpty { _ = op.emit(chunk) }
          op.finish(c)
        }))
    }
  }

  public struct MapError<Upstream: Publisher, Failure: Error>: Publisher {
    public typealias Output = Upstream.Output
    public let upstream: Upstream
    public let transform: (Upstream.Failure) -> Failure
    public init(upstream: Upstream, _ map: @escaping (Upstream.Failure) -> Failure) {
      self.upstream = upstream
      transform = map
    }
    public func receive<S: Subscriber>(subscriber: S) where Failure == S.Failure, Output == S.Input {
      let t = transform
      upstream.receive(subscriber: _OperatorSubscription<Output, Upstream.Failure, S>(
        subscriber, value: { v, op in op.emit(v) },
        completion: { c, op in
          switch c {
          case .finished: op.finish(.finished)
          case .failure(let e): op.finish(.failure(t(e)))
          }
        }))
    }
  }

  public struct ReplaceError<Upstream: Publisher>: Publisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Never
    public let upstream: Upstream
    public let output: Upstream.Output
    public init(upstream: Upstream, output: Output) {
      self.upstream = upstream
      self.output = output
    }
    public func receive<S: Subscriber>(subscriber: S) where Failure == S.Failure, Output == S.Input {
      let replacement = output
      upstream.receive(subscriber: _OperatorSubscription<Output, Upstream.Failure, S>(
        subscriber, value: { v, op in op.emit(v) },
        completion: { c, op in
          if case .failure = c { _ = op.emit(replacement) }
          op.finish(.finished)
        }))
    }
  }

  public struct SetFailureType<Upstream: Publisher, Failure: Error>: Publisher where Upstream.Failure == Never {
    public typealias Output = Upstream.Output
    public let upstream: Upstream
    public init(upstream: Upstream) { self.upstream = upstream }
    public func receive<S: Subscriber>(subscriber: S) where Failure == S.Failure, Output == S.Input {
      upstream.receive(subscriber: _OperatorSubscription<Output, Never, S>(
        subscriber, value: { v, op in op.emit(v) }, completion: { _, op in op.finish(.finished) }))
    }
  }

  public struct HandleEvents<Upstream: Publisher>: Publisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public var receiveSubscription: ((Subscription) -> Void)?
    public var receiveOutput: ((Upstream.Output) -> Void)?
    public var receiveCompletion: ((Subscribers.Completion<Upstream.Failure>) -> Void)?
    public var receiveCancel: (() -> Void)?
    public var receiveRequest: ((Subscribers.Demand) -> Void)?
    public init(upstream: Upstream, receiveSubscription: ((Subscription) -> Void)? = nil,
                receiveOutput: ((Output) -> Void)? = nil,
                receiveCompletion: ((Subscribers.Completion<Failure>) -> Void)? = nil,
                receiveCancel: (() -> Void)? = nil, receiveRequest: ((Subscribers.Demand) -> Void)? = nil) {
      self.upstream = upstream
      self.receiveSubscription = receiveSubscription
      self.receiveOutput = receiveOutput
      self.receiveCompletion = receiveCompletion
      self.receiveCancel = receiveCancel
      self.receiveRequest = receiveRequest
    }
    public func receive<S: Subscriber>(subscriber: S) where Failure == S.Failure, Output == S.Input {
      let out = receiveOutput, done = receiveCompletion
      // a cancel after the completion is not one
      var completed = false
      let op = _OperatorSubscription<Output, Failure, S>(
        subscriber,
        value: { v, op in
          out?(v)
          return op.emit(v)
        },
        completion: { c, op in
          completed = true
          done?(c)
          op.finish(c)
        })
      if let cancelled = receiveCancel { op.onCancel = { if !completed { cancelled() } } }
      op.onRequest = receiveRequest
      receiveSubscription.map { hook in
        upstream.receive(subscriber: _HookedSubscriber(op, onSubscription: hook))
      } ?? upstream.receive(subscriber: op)
    }
  }

  public struct Catch<Upstream: Publisher, NewPublisher: Publisher>: Publisher
  where Upstream.Output == NewPublisher.Output {
    public typealias Output = Upstream.Output
    public typealias Failure = NewPublisher.Failure
    public let upstream: Upstream
    public let handler: (Upstream.Failure) -> NewPublisher
    public init(upstream: Upstream, handler: @escaping (Upstream.Failure) -> NewPublisher) {
      self.upstream = upstream
      self.handler = handler
    }
    public func receive<S: Subscriber>(subscriber: S) where Failure == S.Failure, Output == S.Input {
      let h = handler
      upstream.receive(subscriber: _OperatorSubscription<Output, Upstream.Failure, S>(
        subscriber, value: { v, op in op.emit(v) },
        completion: { c, op in
          switch c {
          case .finished: op.finish(.finished)
          case .failure(let e):
            // the replacement publisher feeds through the same downstream subscription
            guard op.isActive else { return }
            let replacement = h(e)
            replacement.receive(subscriber: _Branch<Output, Failure>(
              subscription: { [weak op] s in
                guard let op, op.replaceUpstream(s) else { return }
              },
              value: { [weak op] v in _ = op?.emit(v) },
              completion: { [weak op] innerC in op?.finish(innerC) }))
          }
        }))
    }
  }

  public struct Delay<Upstream: Publisher, Context: Scheduler>: Publisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let interval: Context.SchedulerTimeType.Stride
    public let tolerance: Context.SchedulerTimeType.Stride
    public let scheduler: Context
    public let options: Context.SchedulerOptions?
    public init(upstream: Upstream, interval: Context.SchedulerTimeType.Stride, tolerance: Context.SchedulerTimeType.Stride,
                scheduler: Context, options: Context.SchedulerOptions? = nil) {
      self.upstream = upstream
      self.interval = interval
      self.tolerance = tolerance
      self.scheduler = scheduler
      self.options = options
    }
    public func receive<S: Subscriber>(subscriber: S) where Failure == S.Failure, Output == S.Input {
      let sched = scheduler, gap = interval, tol = tolerance, opts = options
      upstream.receive(subscriber: _OperatorSubscription<Output, Failure, S>(
        subscriber,
        value: { v, op in
          sched.schedule(after: sched.now.advanced(by: gap), tolerance: tol, options: opts) { [weak op] in op?.emit(v) }
          return .none
        },
        completion: { c, op in
          sched.schedule(after: sched.now.advanced(by: gap), tolerance: tol, options: opts) { op.finish(c) }
        }))
    }
  }

  /// Values once they have been quiet for the interval (the latest wins).
  public struct Debounce<Upstream: Publisher, Context: Scheduler>: Publisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let dueTime: Context.SchedulerTimeType.Stride
    public let scheduler: Context
    public let options: Context.SchedulerOptions?
    public init(upstream: Upstream, dueTime: Context.SchedulerTimeType.Stride, scheduler: Context,
                options: Context.SchedulerOptions?) {
      self.upstream = upstream
      self.dueTime = dueTime
      self.scheduler = scheduler
      self.options = options
    }
    public func receive<S: Subscriber>(subscriber: S) where Failure == S.Failure, Output == S.Input {
      let sched = scheduler, due = dueTime, opts = options
      let genLock = _CombineLock()
      var generation = 0
      upstream.receive(subscriber: _OperatorSubscription<Output, Failure, S>(
        subscriber,
        value: { v, op in
          let mine: Int = genLock.withLock {
            generation += 1
            return generation
          }
          sched.schedule(after: sched.now.advanced(by: due), tolerance: sched.minimumTolerance, options: opts) {
            [weak op] in
            let current = genLock.withLock { generation }
            if mine == current { op?.emit(v) }
          }
          return .none
        },
        completion: { c, op in
          genLock.withLock { generation += 1 }
          sched.schedule(options: opts) { op.finish(c) }
        }))
    }
  }

  /// At most one value per interval: the first value at once, then, at
  /// the end of each interval in which more came, the latest (or the first
  /// of them); a value still held when upstream finishes goes out first.
  public struct Throttle<Upstream: Publisher, Context: Scheduler>: Publisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let interval: Context.SchedulerTimeType.Stride
    public let scheduler: Context
    public let latest: Bool
    public init(upstream: Upstream, interval: Context.SchedulerTimeType.Stride, scheduler: Context, latest: Bool) {
      self.upstream = upstream
      self.interval = interval
      self.scheduler = scheduler
      self.latest = latest
    }
    public func receive<S: Subscriber>(subscriber: S) where Failure == S.Failure, Output == S.Input {
      upstream.receive(subscriber: _ThrottleSubscription(
        subscriber, scheduler: scheduler, interval: interval, latest: latest))
    }
  }

  /// Each upstream value becomes a publisher whose values are merged.
  public struct FlatMap<NewPublisher: Publisher, Upstream: Publisher>: Publisher
  where NewPublisher.Failure == Upstream.Failure {
    public typealias Output = NewPublisher.Output
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let maxPublishers: Subscribers.Demand
    public let transform: (Upstream.Output) -> NewPublisher
    public init(upstream: Upstream, maxPublishers: Subscribers.Demand, transform: @escaping (Upstream.Output) -> NewPublisher) {
      self.upstream = upstream
      self.maxPublishers = maxPublishers
      self.transform = transform
    }
    public func receive<S: Subscriber>(subscriber: S) where Failure == S.Failure, Output == S.Input {
      let merger = _Merger<Output, Failure, S>(subscriber, count: 1)   // the upstream counts as one
      let t = transform
      merger.downstream?.receive(subscription: merger.multi)
      upstream.receive(subscriber: _Branch<Upstream.Output, Failure>(
        subscription: { [weak merger] s in
          guard let merger else { return s.cancel() }
          merger.multi.add(s)
        },
        value: { [weak merger] v in
          guard let merger, merger.incrementRemaining() else { return }
          merger.add(t(v))
        },
        completion: { [weak merger] c in
          guard let merger else { return }
          if case .failure = c { return merger.finish(c) }
          merger.decrementRemaining()
        }))
    }
  }
}

/// switchToLatest's state: the current inner subscription and which one is current.
final class _SwitchState {
  var current: Subscription?
  var generation = 0
  var upstreamDone = false
  var innerDone = true
}

/// A subscriber that tells a hook about its subscription first.
final class _HookedSubscriber<Input, Failure: Error, Downstream: Subscriber>: Subscriber
where Downstream.Input == Input, Downstream.Failure == Failure {
  let inner: _OperatorSubscription<Input, Failure, Downstream>
  let hook: (Subscription) -> Void
  init(_ inner: _OperatorSubscription<Input, Failure, Downstream>, onSubscription: @escaping (Subscription) -> Void) {
    self.inner = inner
    hook = onSubscription
  }
  func receive(subscription: Subscription) {
    hook(subscription)
    inner.receive(subscription: subscription)
  }
  func receive(_ input: Input) -> Subscribers.Demand { return inner.receive(input) }
  func receive(completion: Subscribers.Completion<Failure>) { inner.receive(completion: completion) }
}

// ---- several upstreams ---------------------------------------------------------------------

extension Publishers {
  public struct Merge<A: Publisher, B: Publisher>: Publisher where A.Output == B.Output, A.Failure == B.Failure {
    public typealias Output = A.Output
    public typealias Failure = A.Failure
    public let a: A
    public let b: B
    public init(_ a: A, _ b: B) {
      self.a = a
      self.b = b
    }
    public func receive<S: Subscriber>(subscriber: S) where Failure == S.Failure, Output == S.Input {
      let m = _Merger<Output, Failure, S>(subscriber, count: 2)
      m.downstream?.receive(subscription: m.multi)
      m.add(a)
      m.add(b)
    }
  }

  /// The latest value of each, once both have one; finished when both are.
  public struct CombineLatest<A: Publisher, B: Publisher>: Publisher where A.Failure == B.Failure {
    public typealias Output = (A.Output, B.Output)
    public typealias Failure = A.Failure
    public let a: A
    public let b: B
    public init(_ a: A, _ b: B) {
      self.a = a
      self.b = b
    }
    public func receive<S: Subscriber>(subscriber: S) where Failure == S.Failure, Output == S.Input {
      let state = _PairState<A.Output, B.Output, Failure, S>(subscriber)
      a.receive(subscriber: state.branch(left: true, value: { s, v in
        let pair: (A.Output, B.Output)? = s.lock.withLock {
          s.lastA = v
          return s.lastB.map { (v, $0) }
        }
        if let pair { s.emit(pair) }
      }))
      b.receive(subscriber: state.branch(left: false, value: { s, v in
        let pair: (A.Output, B.Output)? = s.lock.withLock {
          s.lastB = v
          return s.lastA.map { ($0, v) }
        }
        if let pair { s.emit(pair) }
      }))
    }
  }

  /// Pairs in order; finished when either has finished and nothing waits.
  public struct Zip<A: Publisher, B: Publisher>: Publisher where A.Failure == B.Failure {
    public typealias Output = (A.Output, B.Output)
    public typealias Failure = A.Failure
    public let a: A
    public let b: B
    public init(_ a: A, _ b: B) {
      self.a = a
      self.b = b
    }
    public func receive<S: Subscriber>(subscriber: S) where Failure == S.Failure, Output == S.Input {
      let state = _PairState<A.Output, B.Output, Failure, S>(subscriber)
      state.zipping = true
      a.receive(subscriber: state.branch(left: true, value: { s, v in
        s.lock.withLock { s.queueA.append(v) }
        s.drainZip()
      }))
      b.receive(subscriber: state.branch(left: false, value: { s, v in
        s.lock.withLock { s.queueB.append(v) }
        s.drainZip()
      }))
    }
  }
}

final class _PairState<A, B, Failure: Error, Downstream: Subscriber>
where Downstream.Input == (A, B), Downstream.Failure == Failure {
  let lock = _CombineLock()
  var downstream: Downstream?
  let multi = _MultiSubscription()
  var lastA: A?, lastB: B?
  var queueA: [A] = [], queueB: [B] = []
  var finishedA = false, finishedB = false
  var zipping = false
  init(_ downstream: Downstream) {
    self.downstream = downstream
    multi.owner = self
    multi.onCancel = { [weak self] in
      guard let self else { return }
      self.lock.withLock { self.downstream = nil }
    }
    downstream.receive(subscription: multi)
  }
  func emit(_ pair: (A, B)) {
    let d = lock.withLock { downstream }
    _ = d?.receive(pair)
  }
  func drainZip() {
    while true {
      let step: ((A, B)?, Bool) = lock.withLock {
        if !queueA.isEmpty && !queueB.isEmpty {
          return ((queueA.removeFirst(), queueB.removeFirst()), false)
        }
        let done = (finishedA && queueA.isEmpty) || (finishedB && queueB.isEmpty)
        return (nil, done)
      }
      if let pair = step.0 {
        emit(pair)
      } else {
        if step.1 { finish(.finished) }
        return
      }
    }
  }
  func finish(_ c: Subscribers.Completion<Failure>) {
    let d: Downstream? = lock.withLock {
      guard let prev = downstream else { return nil }
      downstream = nil
      return prev
    }
    guard let d else { return }
    multi.cancel()
    d.receive(completion: c)
  }
  func branch<T>(left: Bool, value: @escaping (_PairState, T) -> Void) -> _Branch<T, Failure> {
    return _Branch<T, Failure>(
      subscription: { [weak self] s in
        guard let self else { return s.cancel() }
        self.multi.add(s)
      },
      value: { [weak self] v in
        guard let self else { return }
        let active = self.lock.withLock { self.downstream != nil }
        guard active else { return }
        value(self, v)
      },
      completion: { [weak self] c in
        guard let self else { return }
        if case .failure = c { return self.finish(c) }
        let (isZip, bothDone): (Bool, Bool) = self.lock.withLock {
          if left { self.finishedA = true } else { self.finishedB = true }
          return (self.zipping, self.finishedA && self.finishedB)
        }
        if isZip { self.drainZip() } else if bothDone { self.finish(.finished) }
      })
  }
}

extension Publishers {
  /// Values of the latest publisher received; earlier ones are cancelled.
  public struct SwitchToLatest<P: Publisher, Upstream: Publisher>: Publisher
  where Upstream.Output == P, P.Failure == Upstream.Failure {
    public typealias Output = P.Output
    public typealias Failure = P.Failure
    public let upstream: Upstream
    public init(upstream: Upstream) { self.upstream = upstream }
    public func receive<S: Subscriber>(subscriber: S) where Failure == S.Failure, Output == S.Input {
      let st = _SwitchState()
      let op = _OperatorSubscription<P, Failure, S>(
        subscriber,
        value: { inner, op in
          st.current?.cancel()
          st.current = nil
          st.generation += 1
          st.innerDone = false
          let mine = st.generation
          inner.receive(subscriber: _Branch<P.Output, Failure>(
            subscription: { [weak op] s in
              guard op?.isActive == true, mine == st.generation else { return s.cancel() }
              st.current = s
            },
            value: { [weak op] v in if mine == st.generation { op?.emit(v) } },
            completion: { [weak op] c in
              guard mine == st.generation, let op else { return }
              if case .failure = c { return op.finish(c) }
              st.innerDone = true
              if st.upstreamDone { op.finish(.finished) }
            }))
          return .none
        },
        completion: { c, op in
          if case .failure = c { return op.finish(c) }
          st.upstreamDone = true
          if st.innerDone { op.finish(.finished) }
        })
      op.onCancel = { st.current?.cancel(); st.current = nil }
      upstream.receive(subscriber: op)
    }
  }

  /// One upstream subscription shared by every subscriber.
  public final class Share<Upstream: Publisher>: Publisher, Equatable {
    public typealias Output = Upstream.Output
    public typealias Failure = Upstream.Failure
    public final let upstream: Upstream
    private let lock = _CombineLock()
    private let subject = PassthroughSubject<Output, Failure>()
    private var connection: AnyCancellable?
    private var subscribers = 0
    public init(upstream: Upstream) { self.upstream = upstream }
    public func receive<S: Subscriber>(subscriber: S) where Failure == S.Failure, Output == S.Input {
      let needConnect: Bool = lock.withLock {
        subscribers += 1
        return connection == nil
      }
      subject.handleEvents(receiveCompletion: { [weak self] _ in
                             guard let self else { return }
                             self.lock.withLock { self.connection = nil }
                           },
                           receiveCancel: { [weak self] in
                             guard let self else { return }
                             let toCancel: AnyCancellable? = self.lock.withLock {
                               guard self.subscribers > 0 else { return nil }
                               self.subscribers -= 1
                               if self.subscribers == 0 {
                                 let c = self.connection
                                 self.connection = nil
                                 return c
                               }
                               return nil
                             }
                             toCancel?.cancel()
                           })
        .receive(subscriber: subscriber)
      if needConnect {
        let subject = self.subject
        let conn = upstream.sink(receiveCompletion: { subject.send(completion: $0) }, receiveValue: { subject.send($0) })
        let cancelNow: Bool = lock.withLock {
          if subscribers == 0 || connection != nil { return true }
          connection = conn
          return false
        }
        if cancelNow { conn.cancel() }
      }
    }
    public static func == (lhs: Share, rhs: Share) -> Bool { return lhs === rhs }
  }
}

// ---- operator methods ----------------------------------------------------------------------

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
  public func first() -> Publishers.Output<Self> { return prefix(1) }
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
  public func merge<P: Publisher>(with other: P) -> Publishers.Merge<Self, P> where P.Output == Output, P.Failure == Failure {
    return Publishers.Merge(self, other)
  }
  public func combineLatest<P: Publisher>(_ other: P) -> Publishers.CombineLatest<Self, P> where P.Failure == Failure {
    return Publishers.CombineLatest(self, other)
  }
  public func combineLatest<P: Publisher, T>(_ other: P, _ transform: @escaping (Output, P.Output) -> T)
    -> Publishers.Map<Publishers.CombineLatest<Self, P>, T> where P.Failure == Failure {
    return Publishers.CombineLatest(self, other).map(transform)
  }
  public func zip<P: Publisher>(_ other: P) -> Publishers.Zip<Self, P> where P.Failure == Failure {
    return Publishers.Zip(self, other)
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
  public func ignoreOutput() -> Publishers.Filter<Self> { return filter { _ in false } }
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

// ---- simple publishers ---------------------------------------------------------------------

public struct Empty<Output, Failure: Error>: Publisher, Equatable {
  public let completeImmediately: Bool
  public init(completeImmediately: Bool = true) { self.completeImmediately = completeImmediately }
  public init(completeImmediately: Bool = true, outputType: Output.Type, failureType: Failure.Type) {
    self.completeImmediately = completeImmediately
  }
  public func receive<S: Subscriber>(subscriber: S) where Output == S.Input, Failure == S.Failure {
    subscriber.receive(subscription: _MultiSubscription())
    if completeImmediately { subscriber.receive(completion: .finished) }
  }
  public static func == (lhs: Empty, rhs: Empty) -> Bool { return lhs.completeImmediately == rhs.completeImmediately }
}

public struct Fail<Output, Failure: Error>: Publisher {
  public let error: Failure
  public init(error: Failure) { self.error = error }
  public init(outputType: Output.Type, failure: Failure) { error = failure }
  public func receive<S: Subscriber>(subscriber: S) where Output == S.Input, Failure == S.Failure {
    subscriber.receive(subscription: _MultiSubscription())
    subscriber.receive(completion: .failure(error))
  }
}

public struct Deferred<DeferredPublisher: Publisher>: Publisher {
  public typealias Output = DeferredPublisher.Output
  public typealias Failure = DeferredPublisher.Failure
  public let createPublisher: () -> DeferredPublisher
  public init(createPublisher: @escaping () -> DeferredPublisher) { self.createPublisher = createPublisher }
  public func receive<S: Subscriber>(subscriber: S) where Failure == S.Failure, Output == S.Input {
    createPublisher().receive(subscriber: subscriber)
  }
}

/// Runs its closure at once; its one result goes to every subscriber.
public final class Future<Output, Failure: Error>: Publisher {
  public typealias Promise = (Result<Output, Failure>) -> Void
  private let lock = _CombineLock()
  private var result: Result<Output, Failure>?
  private var waiters: [(Output) -> Void] = []
  private var completers: [(Subscribers.Completion<Failure>) -> Void] = []
  public init(_ attemptToFulfill: @escaping (@escaping Promise) -> Void) {
    // Hold self strongly in the promise until fulfilled so an async Future
    // doesn't deallocate before its promise runs (matching Apple Combine).
    var holder: Future<Output, Failure>? = self
    attemptToFulfill { r in
      guard let me = holder else { return }
      holder = nil
      let (ws, cs): ([(Output) -> Void], [(Subscribers.Completion<Failure>) -> Void]) = me.lock.withLock {
        guard me.result == nil else { return ([], []) }
        me.result = r
        let prevW = me.waiters
        let prevC = me.completers
        me.waiters = []
        me.completers = []
        return (prevW, prevC)
      }
      switch r {
      case .success(let v):
        for w in ws { w(v) }
        for c in cs { c(.finished) }
      case .failure(let e):
        for c in cs { c(.failure(e)) }
      }
    }
  }
  public func receive<S: Subscriber>(subscriber: S) where Output == S.Input, Failure == S.Failure {
    let sub = _MultiSubscription()
    let ready: Result<Output, Failure>? = lock.withLock {
      if let r = result { return r }
      waiters.append { v in if !sub.cancelled { _ = subscriber.receive(v) } }
      completers.append { c in if !sub.cancelled { subscriber.receive(completion: c) } }
      return nil
    }
    subscriber.receive(subscription: sub)
    guard !sub.cancelled, let ready else { return }
    switch ready {
    case .success(let v):
      _ = subscriber.receive(v)
      if !sub.cancelled { subscriber.receive(completion: .finished) }
    case .failure(let e):
      subscriber.receive(completion: .failure(e))
    }
  }
}

extension Publishers {
  public struct Sequence<Elements: Swift.Sequence, Failure: Error>: Publisher {
    public typealias Output = Elements.Element
    public let sequence: Elements
    public init(sequence: Elements) { self.sequence = sequence }
    public func receive<S: Subscriber>(subscriber: S) where Failure == S.Failure, Output == S.Input {
      let sub = _MultiSubscription()
      subscriber.receive(subscription: sub)
      for e in sequence {
        if sub.cancelled { return }
        _ = subscriber.receive(e)
      }
      if !sub.cancelled { subscriber.receive(completion: .finished) }
    }
  }
}
extension Sequence {
  public var publisher: Publishers.Sequence<Self, Never> { return Publishers.Sequence(sequence: self) }
}
