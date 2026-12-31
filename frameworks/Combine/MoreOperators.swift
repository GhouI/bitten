// append and prepend, retry, timeout, subscribe(on:), measureInterval, buffer,
// multicast and makeConnectable, and the subscriptions they share.

extension Publishers {
  /// The prefix's values, then the suffix's (subscribed when the prefix
  /// finishes).
  public struct Concatenate<Prefix: Publisher, Suffix: Publisher>: Publisher
  where Prefix.Output == Suffix.Output, Prefix.Failure == Suffix.Failure {
    public typealias Output = Suffix.Output
    public typealias Failure = Suffix.Failure
    public let prefix: Prefix
    public let suffix: Suffix
    public init(prefix: Prefix, suffix: Suffix) {
      self.prefix = prefix
      self.suffix = suffix
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
      let chain = _Chain<Output, Failure, S>(subscriber)
      let second = suffix
      subscriber.receive(subscription: chain)
      chain.attach(prefix) { c in
        if case .failure = c { return chain.finish(c) }
        chain.attach(second) { chain.finish($0) }
      }
    }
  }

  /// On failure, subscribes to upstream again, up to `retries` times
  /// (nil: always).
  public struct Retry<Upstream: Publisher>: Publisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let retries: Int?
    public init(upstream: Upstream, retries: Int?) {
      self.upstream = upstream
      self.retries = retries
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
      let chain = _Chain<Output, Failure, S>(subscriber)
      let source = upstream
      var left = retries
      func attempt() {
        chain.attach(source) { c in
          guard case .failure = c, left.map({ $0 > 0 }) ?? true else { return chain.finish(c) }
          left = left.map { $0 - 1 }
          attempt()
        }
      }
      subscriber.receive(subscription: chain)
      attempt()
    }
  }

  public struct Timeout<Upstream: Publisher, Context: Scheduler>: Publisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let interval: Context.SchedulerTimeType.Stride
    public let scheduler: Context
    public let options: Context.SchedulerOptions?
    public let customError: (() -> Upstream.Failure)?
    public init(upstream: Upstream, interval: Context.SchedulerTimeType.Stride, scheduler: Context,
                options: Context.SchedulerOptions?, customError: (() -> Publishers.Timeout<Upstream, Context>.Failure)?) {
      self.upstream = upstream
      self.interval = interval
      self.scheduler = scheduler
      self.options = options
      self.customError = customError
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
      let sched = scheduler, every = interval, opts = options, fail = customError
      let genLock = _CombineLock()
      var generation = 0
      func arm(_ op: _OperatorSubscription<Output, Failure, S>) {
        let mine: Int = genLock.withLock {
          generation += 1
          return generation
        }
        sched.schedule(after: sched.now.advanced(by: every), tolerance: sched.minimumTolerance, options: opts) { [weak op] in
          let current = genLock.withLock { generation }
          guard let op, mine == current, op.isActive else { return }
          op.finish(fail.map { .failure($0()) } ?? .finished)
        }
      }
      let sub = _OperatorSubscription<Output, Failure, S>(
        subscriber,
        value: { v, op in
          arm(op)
          return op.emit(v)
        },
        completion: { c, op in
          genLock.withLock { generation += 1 }
          op.finish(c)
        })
      upstream.receive(subscriber: sub)
      arm(sub)
    }
  }

  /// Subscribes, requests and cancels upstream on the scheduler.
  public struct SubscribeOn<Upstream: Publisher, Context: Scheduler>: Publisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let scheduler: Context
    public let options: Context.SchedulerOptions?
    public init(upstream: Upstream, scheduler: Context, options: Context.SchedulerOptions?) {
      self.upstream = upstream
      self.scheduler = scheduler
      self.options = options
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
      let source = upstream, sched = scheduler, opts = options
      let inner = _SubscribeOnSubscriber(downstream: subscriber, scheduler: sched, options: opts)
      sched.schedule(options: opts) { source.receive(subscriber: inner) }
    }
  }

  /// The time between values (the first: since subscribing).
  public struct MeasureInterval<Upstream: Publisher, Context: Scheduler>: Publisher {
    public typealias Output = Context.SchedulerTimeType.Stride
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let scheduler: Context
    public init(upstream: Upstream, scheduler: Context) {
      self.upstream = upstream
      self.scheduler = scheduler
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
      let sched = scheduler
      var last = sched.now
      upstream.receive(subscriber: _OperatorSubscription<Upstream.Output, Failure, S>(
        subscriber,
        value: { _, op in
          let now = sched.now
          defer { last = now }
          return op.emit(last.distance(to: now))
        },
        completion: { c, op in op.finish(c) }))
    }
  }

  public enum PrefetchStrategy: Equatable, Hashable, Sendable {
    case keepFull
    case byRequest
  }
  public enum BufferingStrategy<Failure: Error> {
    case dropNewest
    case dropOldest
    case customError(() -> Failure)
  }

  /// Holds values the downstream has not asked for yet, up to `size`.
  public struct Buffer<Upstream: Publisher>: Publisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let size: Int
    public let prefetch: Publishers.PrefetchStrategy
    public let whenFull: Publishers.BufferingStrategy<Upstream.Failure>
    public init(upstream: Upstream, size: Int, prefetch: Publishers.PrefetchStrategy,
                whenFull: Publishers.BufferingStrategy<Publishers.Buffer<Upstream>.Failure>) {
      self.upstream = upstream
      self.size = size
      self.prefetch = prefetch
      self.whenFull = whenFull
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
      let buffer = _BufferSubscription<Output, Failure, S>(subscriber, size: size, whenFull: whenFull,
                                                            prefetchAll: prefetch == .keepFull)
      upstream.receive(subscriber: buffer)
    }
  }

  /// Shares one subscription to upstream through a subject, once connected.
  public final class Multicast<Upstream: Publisher, SubjectType: Subject>: ConnectablePublisher
  where Upstream.Failure == SubjectType.Failure, Upstream.Output == SubjectType.Output {
    public typealias Output = Upstream.Output
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let createSubject: () -> SubjectType
    private let lock = _CombineLock()
    private var made: SubjectType?
    private var subject: SubjectType {
      if let s = lock.withLock({ made }) { return s }
      let new = createSubject()
      return lock.withLock {
        if made == nil { made = new }
        return made!
      }
    }
    public init(upstream: Upstream, createSubject: @escaping () -> SubjectType) {
      self.upstream = upstream
      self.createSubject = createSubject
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
      subject.receive(subscriber: subscriber)
    }
    public func connect() -> Cancellable {
      let s = subject
      return upstream.sink(receiveCompletion: { s.send(completion: $0) }, receiveValue: { s.send($0) })
    }
  }

  public struct MakeConnectable<Upstream: Publisher>: ConnectablePublisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Upstream.Failure
    private let inner: Multicast<Upstream, PassthroughSubject<Upstream.Output, Upstream.Failure>>
    public init(upstream: Upstream) { inner = Multicast(upstream: upstream, createSubject: { PassthroughSubject() }) }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
      inner.receive(subscriber: subscriber)
    }
    public func connect() -> Cancellable { return inner.connect() }
  }
}

extension Publishers.Sequence: _PrintLabel { var _printLabel: String { return "\(Array(sequence))" } }

// MARK: - subscriptions the operators above share

/// One downstream fed by upstreams in turn (concatenation, retries, catch):
/// what the downstream still wants is asked of each new upstream.
final class _Chain<Output, Failure: Error, Downstream: Subscriber>: Subscription
where Downstream.Input == Output, Downstream.Failure == Failure {
  private let lock = _CombineLock()
  private var downstream: Downstream?
  private var current: Subscription?
  private var demand: Subscribers.Demand = .none
  init(_ downstream: Downstream) { self.downstream = downstream }

  /// Subscribes to an upstream; its completion says what comes next.
  func attach<P: Publisher>(_ p: P, completed: @escaping (Subscribers.Completion<P.Failure>) -> Void) where P.Output == Output {
    if lock.withLock({ downstream != nil }) { p.receive(subscriber: Link<P.Failure>(self, completed)) }
  }
  func finish(_ c: Subscribers.Completion<Failure>) {
    let d: Downstream? = lock.withLock {
      let d = downstream
      downstream = nil
      return d
    }
    d?.receive(completion: c)
  }
  func request(_ more: Subscribers.Demand) {
    let s: Subscription? = lock.withLock {
      demand += more
      return current
    }
    s?.request(more)
  }
  func cancel() {
    let (d, s): (Downstream?, Subscription?) = lock.withLock {
      let gone = (downstream, current)
      downstream = nil
      current = nil
      return gone
    }
    s?.cancel()
    withExtendedLifetime(d) {}
  }

  private final class Link<UpstreamFailure: Error>: Subscriber {
    typealias Input = Output
    typealias Failure = UpstreamFailure
    let chain: _Chain
    let completed: (Subscribers.Completion<UpstreamFailure>) -> Void
    init(_ chain: _Chain, _ completed: @escaping (Subscribers.Completion<UpstreamFailure>) -> Void) {
      self.chain = chain
      self.completed = completed
    }
    func receive(subscription s: Subscription) {
      let ask: Subscribers.Demand? = chain.lock.withLock {
        guard chain.downstream != nil else { return nil }
        chain.current = s
        return chain.demand
      }
      guard let ask else { return s.cancel() }
      if ask > .none { s.request(ask) }
    }
    func receive(_ input: Output) -> Subscribers.Demand {
      let d: Downstream? = chain.lock.withLock {
        chain.demand -= 1
        return chain.downstream
      }
      guard let d else { return .none }
      let more = d.receive(input)
      chain.lock.withLock { chain.demand += more }
      return more
    }
    func receive(completion: Subscribers.Completion<UpstreamFailure>) {
      let active: Bool = chain.lock.withLock {
        chain.current = nil
        return chain.downstream != nil
      }
      if active { completed(completion) }
    }
  }
}

/// SubscribeOn's forwarding subscriber/subscription: schedules request and cancel on the scheduler.
private final class _SubscribeOnSubscription<Context: Scheduler>: Subscription {
  private let lock = _CombineLock()
  private var inner: Subscription?
  let scheduler: Context
  let options: Context.SchedulerOptions?
  init(inner: Subscription, scheduler: Context, options: Context.SchedulerOptions?) {
    self.inner = inner
    self.scheduler = scheduler
    self.options = options
  }
  func request(_ demand: Subscribers.Demand) {
    let sub = lock.withLock { inner }
    guard let sub else { return }
    scheduler.schedule(options: options) { sub.request(demand) }
  }
  func cancel() {
    let sub: Subscription? = lock.withLock {
      let s = inner
      inner = nil
      return s
    }
    guard let sub else { return }
    scheduler.schedule(options: options) { sub.cancel() }
  }
}

private final class _SubscribeOnSubscriber<Downstream: Subscriber, Context: Scheduler>: Subscriber {
  typealias Input = Downstream.Input
  typealias Failure = Downstream.Failure
  let downstream: Downstream
  let scheduler: Context
  let options: Context.SchedulerOptions?
  init(downstream: Downstream, scheduler: Context, options: Context.SchedulerOptions?) {
    self.downstream = downstream
    self.scheduler = scheduler
    self.options = options
  }
  func receive(subscription: Subscription) {
    downstream.receive(subscription: _SubscribeOnSubscription(inner: subscription, scheduler: scheduler, options: options))
  }
  func receive(_ input: Input) -> Subscribers.Demand { return downstream.receive(input) }
  func receive(completion: Subscribers.Completion<Failure>) { downstream.receive(completion: completion) }
}

/// Buffer's subscription: values beyond the downstream's demand wait here.
final class _BufferSubscription<Output, Failure: Error, Downstream: Subscriber>: Subscriber, Subscription
where Downstream.Input == Output, Downstream.Failure == Failure {
  typealias Input = Output
  private let lock = _CombineLock()
  private var downstream: Downstream?
  private var upstream: Subscription?
  private var held: [Output] = []
  private var demand: Subscribers.Demand = .none
  private var ended: Subscribers.Completion<Failure>?
  let size: Int
  let whenFull: Publishers.BufferingStrategy<Failure>
  let prefetchAll: Bool
  init(_ d: Downstream, size: Int, whenFull: Publishers.BufferingStrategy<Failure>, prefetchAll: Bool) {
    downstream = d
    self.size = size
    self.whenFull = whenFull
    self.prefetchAll = prefetchAll
  }
  func receive(subscription: Subscription) {
    let d: Downstream? = lock.withLock {
      guard downstream != nil, upstream == nil else { return nil }
      upstream = subscription
      return downstream
    }
    guard let d else { subscription.cancel(); return }
    d.receive(subscription: self)
    if prefetchAll && size > 0 { subscription.request(.max(size)) }
  }
  private enum ReceiveAction { case emit(Downstream), buffered, drop, fail(Downstream, Subscription?, Failure), none }
  private enum DrainStep { case item(Downstream, Output), finish(Downstream, Subscribers.Completion<Failure>), stop }

  func receive(_ input: Output) -> Subscribers.Demand {
    let action: ReceiveAction = lock.withLock {
      guard let d = downstream else { return .none }
      if demand > .none && held.isEmpty {
        if demand != .unlimited { demand -= 1 }
        return .emit(d)
      }
      if size <= 0 || held.count >= size {
        switch whenFull {
        case .dropNewest: return .drop
        case .dropOldest:
          if size <= 0 { return .drop }
          if !held.isEmpty { held.removeFirst() }
        case .customError(let make):
          let u = upstream
          upstream = nil
          downstream = nil
          held = []
          return .fail(d, u, make())
        }
      }
      held.append(input)
      return .buffered
    }
    switch action {
    case .emit(let d):
      let more = d.receive(input)
      lock.withLock { demand += more }
      return prefetchAll ? .max(1) : .none
    case .buffered, .drop:
      return prefetchAll ? .max(1) : .none
    case .fail(let d, let u, let err):
      u?.cancel()
      d.receive(completion: .failure(err))
      return .none
    case .none:
      return .none
    }
  }
  func receive(completion: Subscribers.Completion<Failure>) {
    lock.withLock { ended = completion }
    drain()
  }
  func request(_ d: Subscribers.Demand) {
    let u: Subscription? = lock.withLock {
      demand += d
      return prefetchAll ? nil : upstream
    }
    u?.request(d)
    drain()
  }
  func cancel() {
    let u: Subscription? = lock.withLock {
      downstream = nil
      let prev = upstream
      upstream = nil
      held = []
      return prev
    }
    u?.cancel()
  }
  private func drain() {
    while true {
      let step: DrainStep = lock.withLock {
        guard let d = downstream else { return .stop }
        if demand > .none && !held.isEmpty {
          if demand != .unlimited { demand -= 1 }
          return .item(d, held.removeFirst())
        }
        if held.isEmpty, let c = ended {
          downstream = nil
          upstream = nil
          return .finish(d, c)
        }
        return .stop
      }
      switch step {
      case .item(let d, let v):
        let more = d.receive(v)
        lock.withLock { demand += more }
      case .finish(let d, let c):
        d.receive(completion: c)
        return
      case .stop:
        return
      }
    }
  }
}

// Equal when their parts are.
extension Publishers.Retry: Equatable where Upstream: Equatable {}
extension Publishers.Concatenate: Equatable where Prefix: Equatable, Suffix: Equatable {}
