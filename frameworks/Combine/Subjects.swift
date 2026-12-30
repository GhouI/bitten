// The subjects, and the hub behind them and behind @Published.

/// Fans values out to its current subscribers. Each subscription counts its
/// own demand: a value that comes when a subscriber asked for none passes it
/// by, except that a hub with a current value gives that value on the next
/// request.
final class _Broadcast<Output, Failure: Error> {
  private final class Conduit: Subscription {
    private let lock = _CombineLock()
    private var owner: _Broadcast?
    private var send: ((Output) -> Subscribers.Demand)?
    private var complete: ((Subscribers.Completion<Failure>) -> Void)?
    private var demand: Subscribers.Demand
    /// Whether the current value has yet to be given.
    private var owes: Bool
    init(owner: _Broadcast, demand: Subscribers.Demand, owes: Bool, send: @escaping (Output) -> Subscribers.Demand,
         complete: @escaping (Subscribers.Completion<Failure>) -> Void) {
      self.owner = owner
      self.demand = demand
      self.owes = owes
      self.send = send
      self.complete = complete
    }
    func offer(_ value: Output) {
      let s: ((Output) -> Subscribers.Demand)? = lock.withLock {
        guard let s = send else { return nil }
        guard demand > .none else {
          owes = true
          return nil
        }
        demand -= 1
        owes = false
        return s
      }
      guard let s else { return }
      let more = s(value)
      if more > .none { request(more) }
    }
    func finish(_ completion: Subscribers.Completion<Failure>) {
      let c = lock.withLock { complete }
      release()
      c?(completion)
    }
    func request(_ more: Subscribers.Demand) {
      let (hub, wants): (_Broadcast?, Bool) = lock.withLock {
        demand += more
        return (owner, owes && demand > .none)
      }
      if wants, let hub, let current = hub.current { offer(current()) }
    }
    func cancel() {
      let hub = lock.withLock { owner }
      release()
      hub?.remove(self)
    }
    private func release() {
      // what is let go goes after the lock: its deinit may come back here
      let gone = lock.withLock { () -> (Any?, Any?, Any?) in
        let all = (send, complete, owner)
        send = nil
        complete = nil
        owner = nil
        return all
      }
      withExtendedLifetime(gone) {}
    }
  }
  private let lock = _CombineLock()
  private var conduits: [Conduit] = []
  private var completion: Subscribers.Completion<Failure>?
  private var upstreams: [Subscription] = []
  /// Reads the current value, for the hubs that have one.
  var current: (() -> Output)?
  /// ObservableObjectPublisher tells everyone, asked or not.
  let countsDemand: Bool
  init(countsDemand: Bool = true) { self.countsDemand = countsDemand }
  deinit { for s in upstreams { s.cancel() } }

  func subscribe<S: Subscriber>(_ subscriber: S) where S.Input == Output, S.Failure == Failure {
    let c = Conduit(owner: self, demand: countsDemand ? .none : .unlimited, owes: current != nil,
                    send: { subscriber.receive($0) }, complete: { subscriber.receive(completion: $0) })
    let done: Subscribers.Completion<Failure>? = lock.withLock {
      if let d = completion { return d }
      conduits.append(c)
      return nil
    }
    if let done {
      subscriber.receive(subscription: Subscriptions.empty)
      subscriber.receive(completion: done)
      return
    }
    subscriber.receive(subscription: c)
  }
  func send(_ value: Output) {
    let all: [Conduit] = lock.withLock { completion == nil ? conduits : [] }
    for c in all { c.offer(value) }
  }
  func send(completion: Subscribers.Completion<Failure>) {
    let (all, up): ([Conduit], [Subscription]) = lock.withLock {
      guard self.completion == nil else { return ([], []) }
      self.completion = completion
      let gone = (conduits, upstreams)
      conduits = []
      upstreams = []
      return gone
    }
    for c in all { c.finish(completion) }
    withExtendedLifetime(up) {}
  }
  /// A subject that subscribes to a publisher wants everything from it.
  func send(subscription: Subscription) {
    lock.withLock { upstreams.append(subscription) }
    subscription.request(.unlimited)
  }
  private func remove(_ c: Conduit) { lock.withLock { conduits.removeAll { $0 === c } } }
}

public final class PassthroughSubject<Output, Failure: Error>: Subject {
  private let hub = _Broadcast<Output, Failure>()
  public init() {}
  public func send(_ input: Output) { hub.send(input) }
  public func send(completion: Subscribers.Completion<Failure>) { hub.send(completion: completion) }
  public func send(subscription: Subscription) { hub.send(subscription: subscription) }
  public func receive<S: Subscriber>(subscriber: S) where Output == S.Input, Failure == S.Failure {
    hub.subscribe(subscriber)
  }
}

public final class CurrentValueSubject<Output, Failure: Error>: Subject {
  private let hub = _Broadcast<Output, Failure>()
  private let cell: _Cell<Output>
  public var value: Output {
    get { return cell.value }
    set {
      cell.value = newValue
      hub.send(newValue)
    }
  }
  public init(_ value: Output) {
    let cell = _Cell(value)
    self.cell = cell
    hub.current = { cell.value }
  }
  public func send(_ input: Output) { value = input }
  public func send(completion: Subscribers.Completion<Failure>) { hub.send(completion: completion) }
  public func send(subscription: Subscription) { hub.send(subscription: subscription) }
  public func receive<S: Subscriber>(subscriber: S) where Output == S.Input, Failure == S.Failure {
    hub.subscribe(subscriber)
  }
}

/// A value behind a lock. The old value goes after the lock is released.
final class _Cell<Value> {
  private let lock = _CombineLock()
  private var _value: Value
  init(_ value: Value) { _value = value }
  var value: Value {
    get { return lock.withLock { _value } }
    set {
      let old: Value = lock.withLock {
        let old = _value
        _value = newValue
        return old
      }
      withExtendedLifetime(old) {}
    }
  }
}

public enum Subscriptions {}
extension Subscriptions {
  private struct Empty: Subscription, CustomStringConvertible {
    let combineIdentifier = CombineIdentifier()
    func request(_ demand: Subscribers.Demand) {}
    func cancel() {}
    var description: String { return "Empty" }
  }
  private static let shared = Empty()
  /// The subscription of a publisher that has nothing to give.
  public static var empty: Subscription { return shared }
}

/// Gives values one at a time as they are asked for, then the completion,
/// which comes right after the last value.
final class _PullSubscription<Output, Failure: Error, Downstream: Subscriber>: Subscription, CustomStringConvertible
where Downstream.Input == Output, Downstream.Failure == Failure {
  private let lock = _CombineLock()
  private var downstream: Downstream?
  private var pull: (() -> Output?)?
  private var pending: Output?
  private var demand: Subscribers.Demand = .none
  private var running = false
  private let completion: Subscribers.Completion<Failure>
  private let label: () -> String
  var description: String { return label() }

  private init(_ downstream: Downstream, first: Output, pull: @escaping () -> Output?, completion: Subscribers.Completion<Failure>,
               label: @escaping () -> String) {
    self.downstream = downstream
    self.pull = pull
    pending = first
    self.completion = completion
    self.label = label
  }
  static func start(_ downstream: Downstream, label: @autoclosure @escaping () -> String, completion: Subscribers.Completion<Failure> = .finished,
                    _ pull: @escaping () -> Output?) {
    guard let first = pull() else {
      downstream.receive(subscription: Subscriptions.empty)
      downstream.receive(completion: completion)
      return
    }
    downstream.receive(subscription: _PullSubscription(downstream, first: first, pull: pull, completion: completion, label: label))
  }

  func request(_ more: Subscribers.Demand) {
    let go: Bool = lock.withLock {
      demand += more
      if running { return false }
      running = true
      return true
    }
    guard go else { return }
    while true {
      let step: (Downstream, Output, () -> Output?)? = lock.withLock {
        guard demand > .none, let d = downstream, let p = pull, let v = pending else {
          running = false
          return nil
        }
        demand -= 1
        return (d, v, p)
      }
      guard let (d, v, p) = step else { return }
      let next = p()
      lock.withLock { pending = next }
      let extra = d.receive(v)
      if next == nil {
        let last: Downstream? = lock.withLock {
          let last = downstream
          downstream = nil
          pull = nil
          return last
        }
        last?.receive(completion: completion)
        return
      }
      lock.withLock { demand += extra }
    }
  }
  func cancel() {
    let gone = lock.withLock { () -> (Any?, Any?, Any?) in
      let all: (Any?, Any?, Any?) = (downstream, pull, pending)
      downstream = nil
      pull = nil
      pending = nil
      return all
    }
    withExtendedLifetime(gone) {}
  }
}
