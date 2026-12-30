// Operators over several upstreams: merge, combineLatest, zip, flatMap,
// switchToLatest, and what they share.

/// Merges upstreams, whose number may grow (flatMap adds them). With
/// unlimited demand values pass straight through; otherwise each upstream is
/// asked for one value at a time, which waits here until it is wanted.
final class _MergeCore<Output, Failure: Error, Downstream: Subscriber>: Subscription
where Downstream.Input == Output, Downstream.Failure == Failure {
  private let lock = _CombineLock()
  private var downstream: Downstream?
  private var children: [Int: Subscription] = [:]
  private var waiting: [(Int, Output)] = []
  private var demand: Subscribers.Demand = .none
  private var draining = false
  private var active: Int
  private var nextID = 0
  /// Called when the downstream cancels or it is all over (flatMap's outer
  /// subscription), and when one upstream has finished.
  private var onEnd: (() -> Void)?
  private var onChildEnd: (() -> Void)?

  init(_ downstream: Downstream, count: Int) {
    self.downstream = downstream
    active = count
  }
  /// False when it is over already.
  func whenOver(_ end: @escaping () -> Void, childEnded: (() -> Void)?) -> Bool {
    return lock.withLock {
      guard downstream != nil else { return false }
      onEnd = end
      onChildEnd = childEnded
      return true
    }
  }
  /// Counts one more upstream; false when it is all over.
  func expectOneMore() -> Bool {
    return lock.withLock {
      guard downstream != nil else { return false }
      active += 1
      return true
    }
  }
  func attach<P: Publisher>(_ p: P) where P.Output == Output, P.Failure == Failure {
    let id: Int? = lock.withLock {
      guard downstream != nil else { return nil }
      nextID += 1
      return nextID
    }
    guard let id else { return }
    p.receive(subscriber: Child(self, id))
  }

  private final class Child: Subscriber {
    typealias Input = Output
    let core: _MergeCore
    let id: Int
    init(_ core: _MergeCore, _ id: Int) {
      self.core = core
      self.id = id
    }
    func receive(subscription: Subscription) { core.subscribed(subscription, id) }
    func receive(_ input: Output) -> Subscribers.Demand { return core.value(input, id) }
    func receive(completion: Subscribers.Completion<Failure>) { core.ended(completion, id) }
  }

  private func subscribed(_ s: Subscription, _ id: Int) {
    let ask: Subscribers.Demand? = lock.withLock {
      guard downstream != nil, children[id] == nil else { return nil }
      children[id] = s
      return demand == .unlimited ? .unlimited : .max(1)
    }
    if let ask { s.request(ask) } else { s.cancel() }
  }
  private func value(_ v: Output, _ id: Int) -> Subscribers.Demand {
    let (d, all): (Downstream?, Bool) = lock.withLock {
      guard let d = downstream else { return (nil, true) }
      if demand == .unlimited { return (d, true) }
      if demand > .none && waiting.isEmpty && !draining {
        demand -= 1
        return (d, false)
      }
      waiting.append((id, v))
      return (nil, true)
    }
    guard let d else { return .none }
    let more = d.receive(v)
    if all { return .none }
    if more > .none { request(more) }
    return .max(1)
  }
  func request(_ more: Subscribers.Demand) {
    let (everything, go): ([Subscription], Bool) = lock.withLock {
      guard downstream != nil, more > .none else { return ([], false) }
      let was = demand
      demand += more
      let grown = demand == .unlimited && was != .unlimited ? Array(children.values) : []
      if draining || waiting.isEmpty { return (grown, false) }
      draining = true
      return (grown, true)
    }
    if go { drain() }
    for s in everything { s.request(.unlimited) }
  }
  private func drain() {
    while true {
      let step: (Downstream, Output, Subscription?)? = lock.withLock {
        guard let d = downstream, demand > .none, !waiting.isEmpty else {
          draining = false
          return nil
        }
        demand -= 1
        let (id, v) = waiting.removeFirst()
        return (d, v, demand == .unlimited ? nil : children[id])
      }
      guard let (d, v, source) = step else { break }
      let more = d.receive(v)
      let grown: [Subscription] = lock.withLock {
        let was = demand
        demand += more
        return demand == .unlimited && was != .unlimited ? Array(children.values) : []
      }
      if grown.isEmpty { source?.request(.max(1)) } else { for s in grown { s.request(.unlimited) } }
    }
    finishIfDone()
  }
  private func ended(_ c: Subscribers.Completion<Failure>, _ id: Int) {
    if case .failure = c { return finish(c) }
    let hook: (() -> Void)? = lock.withLock {
      children[id] = nil
      active -= 1
      return onChildEnd
    }
    hook?()
    finishIfDone()
  }
  /// The upstream that gives upstreams is done (flatMap).
  func sourceEnded(_ c: Subscribers.Completion<Failure>) {
    if case .failure = c { return finish(c) }
    lock.withLock { active -= 1 }
    finishIfDone()
  }
  func finishIfDone() {
    let done = lock.withLock { active == 0 && waiting.isEmpty && !draining }
    if done { finish(.finished) }
  }
  private func end() -> (Downstream?, [Subscription], (() -> Void)?) {
    return lock.withLock {
      let gone = (downstream, Array(children.values), onEnd)
      downstream = nil
      children = [:]
      waiting = []
      onEnd = nil
      onChildEnd = nil
      return gone
    }
  }
  private func finish(_ c: Subscribers.Completion<Failure>) {
    let (d, all, hook) = end()
    guard let d else { return }
    for s in all { s.cancel() }
    hook?()
    d.receive(completion: c)
  }
  func cancel() {
    let (_, all, hook) = end()
    for s in all { s.cancel() }
    hook?()
  }
}

/// One upstream's latest value, or its values in line.
final class _Slot<Value> {
  var latest: Value?
  var line: [Value] = []
}

/// combineLatest and zip over any number of upstreams. `take` makes the next
/// output from the slots, under the lock, or gives nil when one is missing.
final class _JoinCore<Output, Failure: Error, Downstream: Subscriber>: Subscription
where Downstream.Input == Output, Downstream.Failure == Failure {
  private let lock = _CombineLock()
  private var downstream: Downstream?
  private var sources: [Subscription?]
  private var finished: [Bool]
  private var demand: Subscribers.Demand = .none
  private var emitting = false
  /// For zip: whether a slot has nothing in line.
  private var isEmpty: [() -> Bool] = []
  private let zips: Bool
  private var take: (() -> Output?)?

  init(_ downstream: Downstream, count: Int, zips: Bool, take: @escaping () -> Output?) {
    self.downstream = downstream
    sources = Array(repeating: nil, count: count)
    finished = Array(repeating: false, count: count)
    self.zips = zips
    self.take = take
  }
  func attach<P: Publisher>(_ p: P, _ slot: _Slot<P.Output>) where P.Failure == Failure {
    let index: Int = lock.withLock {
      isEmpty.append { slot.line.isEmpty }
      return isEmpty.count - 1
    }
    p.receive(subscriber: _Side(
      subscription: { self.subscribed($0, index) },
      value: { v in
        var v: P.Output? = v
        let old: P.Output? = self.lock.withLock {
          defer { v = nil }
          if self.zips {
            slot.line.append(v!)
            return nil
          }
          let old = slot.latest
          slot.latest = v
          return old
        }
        withExtendedLifetime(old) {}
        self.emit()
      },
      completion: { self.ended($0, index) }))
  }
  private func subscribed(_ s: Subscription, _ index: Int) {
    let ask: Subscribers.Demand? = lock.withLock {
      guard downstream != nil, sources[index] == nil else { return nil }
      sources[index] = s
      return demand
    }
    guard let ask else { return s.cancel() }
    if ask > .none { s.request(ask) }
  }
  func request(_ more: Subscribers.Demand) {
    let all: [Subscription?] = lock.withLock {
      guard downstream != nil, more > .none else { return [] }
      demand += more
      return sources
    }
    for s in all { s?.request(more) }
    if zips { emit() }
  }
  private func emit() {
    while true {
      let step: (Downstream, Output)? = lock.withLock {
        guard let d = downstream, demand > .none, let v = take?() else { return nil }
        demand -= 1
        return (d, v)
      }
      guard let (d, v) = step else { break }
      let more = d.receive(v)
      if more > .none { request(more) }
      if !zips { return }
    }
    if zips { finishIfDry() }
  }
  /// A zip is over once a finished upstream has nothing left in line.
  private func finishIfDry() {
    let dry = lock.withLock { zip(finished, isEmpty).contains { $0 && $1() } }
    if dry { finish(.finished) }
  }
  private func ended(_ c: Subscribers.Completion<Failure>, _ index: Int) {
    if case .failure = c { return finish(c) }
    let all: Bool = lock.withLock {
      finished[index] = true
      sources[index] = nil
      return !finished.contains(false)
    }
    if all && !zips { finish(.finished) } else if zips { finishIfDry() }
  }
  private func end() -> (Downstream?, [Subscription?], Any?) {
    return lock.withLock {
      let gone: (Downstream?, [Subscription?], Any?) = (downstream, sources, take)
      downstream = nil
      sources = sources.map { _ in nil }
      take = nil
      return gone
    }
  }
  private func finish(_ c: Subscribers.Completion<Failure>) {
    let (d, all, kept) = end()
    guard let d else { return }
    for s in all { s?.cancel() }
    d.receive(completion: c)
    withExtendedLifetime(kept) {}
  }
  func cancel() {
    let (_, all, kept) = end()
    for s in all { s?.cancel() }
    withExtendedLifetime(kept) {}
  }
}

/// A subscriber made of closures.
final class _Side<Input, Failure: Error>: Subscriber {
  let onSubscription: (Subscription) -> Void
  let onValue: (Input) -> Void
  let onCompletion: (Subscribers.Completion<Failure>) -> Void
  init(subscription: @escaping (Subscription) -> Void, value: @escaping (Input) -> Void,
       completion: @escaping (Subscribers.Completion<Failure>) -> Void) {
    onSubscription = subscription
    onValue = value
    onCompletion = completion
  }
  func receive(subscription: Subscription) { onSubscription(subscription) }
  func receive(_ input: Input) -> Subscribers.Demand {
    onValue(input)
    return .none
  }
  func receive(completion: Subscribers.Completion<Failure>) { onCompletion(completion) }
}

extension Publishers {
  /// Each upstream value becomes a publisher whose values are merged; at
  /// most `maxPublishers` of them at a time.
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
      let core = _MergeCore<Output, Failure, S>(subscriber, count: 1)   // the upstream counts as one
      let t = transform, most = maxPublishers
      subscriber.receive(subscription: core)
      upstream.receive(subscriber: _Side<Upstream.Output, Failure>(
        subscription: { s in
          // (an inner publisher that ended makes room for another)
          let goes = core.whenOver({ s.cancel() }, childEnded: most == .unlimited ? nil : { s.request(.max(1)) })
          if goes { s.request(most) } else { s.cancel() }
        },
        value: { v in if core.expectOneMore() { core.attach(t(v)) } },
        completion: { core.sourceEnded($0) }))
    }
  }

  /// Values of the latest publisher received; earlier ones are cancelled.
  public struct SwitchToLatest<P: Publisher, Upstream: Publisher>: Publisher
  where P == Upstream.Output, P.Failure == Upstream.Failure {
    public typealias Output = P.Output
    public typealias Failure = P.Failure
    public let upstream: Upstream
    public init(upstream: Upstream) { self.upstream = upstream }
    public func receive<S: Subscriber>(subscriber: S) where Failure == S.Failure, Output == S.Input {
      let core = _SwitchCore<Output, Failure, S>(subscriber)
      subscriber.receive(subscription: core)
      upstream.receive(subscriber: _Side<P, Failure>(
        subscription: { core.outer($0) }, value: { core.change(to: $0) }, completion: { core.outerEnded($0) }))
    }
  }
}

final class _SwitchCore<Output, Failure: Error, Downstream: Subscriber>: Subscription
where Downstream.Input == Output, Downstream.Failure == Failure {
  private let lock = _CombineLock()
  private var downstream: Downstream?
  private var outerSubscription: Subscription?
  private var inner: Subscription?
  private var generation = 0
  private var outerDone = false, innerDone = true
  private var demand: Subscribers.Demand = .none
  init(_ downstream: Downstream) { self.downstream = downstream }

  func outer(_ s: Subscription) {
    let ok: Bool = lock.withLock {
      guard downstream != nil, outerSubscription == nil else { return false }
      outerSubscription = s
      return true
    }
    if ok { s.request(.unlimited) } else { s.cancel() }
  }
  func change<P: Publisher>(to p: P) where P.Output == Output, P.Failure == Failure {
    let (mine, old): (Int?, Subscription?) = lock.withLock {
      guard downstream != nil else { return (nil, nil) }
      generation += 1
      innerDone = false
      let old = inner
      inner = nil
      return (generation, old)
    }
    old?.cancel()
    guard let mine else { return }
    p.receive(subscriber: Inner(self, mine))
  }
  private final class Inner: Subscriber {
    typealias Input = Output
    let core: _SwitchCore
    let generation: Int
    init(_ core: _SwitchCore, _ generation: Int) {
      self.core = core
      self.generation = generation
    }
    func receive(subscription s: Subscription) {
      let ask: Subscribers.Demand? = core.lock.withLock {
        guard core.downstream != nil, core.generation == generation, core.inner == nil else { return nil }
        core.inner = s
        return core.demand
      }
      guard let ask else { return s.cancel() }
      if ask > .none { s.request(ask) }
    }
    func receive(_ v: Output) -> Subscribers.Demand {
      let d: Downstream? = core.lock.withLock {
        guard core.generation == generation else { return nil }
        core.demand -= 1
        return core.downstream
      }
      guard let d else { return .none }
      let more = d.receive(v)
      core.lock.withLock { core.demand += more }
      return more
    }
    func receive(completion c: Subscribers.Completion<Failure>) {
      let (current, over): (Bool, Bool) = core.lock.withLock {
        guard core.generation == generation else { return (false, false) }
        core.inner = nil
        core.innerDone = true
        return (true, core.outerDone)
      }
      guard current else { return }
      if case .failure = c { core.finish(c) } else if over { core.finish(c) }
    }
  }
  func outerEnded(_ c: Subscribers.Completion<Failure>) {
    let over: Bool = lock.withLock {
      outerDone = true
      outerSubscription = nil
      return innerDone
    }
    if case .failure = c { finish(c) } else if over { finish(c) }
  }
  private func end() -> (Downstream?, Subscription?, Subscription?) {
    return lock.withLock {
      let gone = (downstream, outerSubscription, inner)
      downstream = nil
      outerSubscription = nil
      inner = nil
      return gone
    }
  }
  private func finish(_ c: Subscribers.Completion<Failure>) {
    let (d, a, b) = end()
    a?.cancel()
    b?.cancel()
    d?.receive(completion: c)
  }
  func request(_ more: Subscribers.Demand) {
    let s: Subscription? = lock.withLock {
      demand += more
      return inner
    }
    s?.request(more)
  }
  func cancel() {
    let (_, a, b) = end()
    a?.cancel()
    b?.cancel()
  }
}

extension Publishers {
  /// One upstream subscription shared by every subscriber.
  public final class Share<Upstream: Publisher>: Publisher, Equatable {
    public typealias Output = Upstream.Output
    public typealias Failure = Upstream.Failure
    public final let upstream: Upstream
    private typealias Inner = Autoconnect<Multicast<Upstream, PassthroughSubject<Upstream.Output, Upstream.Failure>>>
    private let inner: Inner
    public init(upstream: Upstream) {
      self.upstream = upstream
      inner = upstream.multicast { PassthroughSubject<Output, Failure>() }.autoconnect()
    }
    public func receive<S: Subscriber>(subscriber: S) where Failure == S.Failure, Output == S.Input {
      inner.receive(subscriber: subscriber)
    }
    public static func == (lhs: Share, rhs: Share) -> Bool { return lhs === rhs }
  }
}
