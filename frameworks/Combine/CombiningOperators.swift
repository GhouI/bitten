// Operators over several upstreams: merge, combineLatest, zip, switchToLatest
// and share.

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
