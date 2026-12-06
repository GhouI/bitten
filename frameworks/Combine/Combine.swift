// Combine: publishers, subscribers and the observable-object machinery
// SwiftUI is built on. Declarations follow Apple's documented API (their
// mangled names are what programs bind to); the implementation is ours and
// synchronous: values are delivered on the sender's thread unless a
// scheduler is involved.

// ---- core protocols ----------------------------------------------------------

public protocol Cancellable {
  func cancel()
}

public protocol Publisher<Output, Failure> {
  associatedtype Output
  associatedtype Failure: Error
  func receive<S: Subscriber>(subscriber: S) where Self.Failure == S.Failure, Self.Output == S.Input
}

public protocol Subscriber<Input, Failure>: CustomCombineIdentifierConvertible {
  associatedtype Input
  associatedtype Failure: Error
  func receive(subscription: Subscription)
  func receive(_ input: Self.Input) -> Subscribers.Demand
  func receive(completion: Subscribers.Completion<Self.Failure>)
}

public protocol Subscription: Cancellable, CustomCombineIdentifierConvertible {
  func request(_ demand: Subscribers.Demand)
}

public protocol CustomCombineIdentifierConvertible {
  var combineIdentifier: CombineIdentifier { get }
}
extension CustomCombineIdentifierConvertible where Self: AnyObject {
  public var combineIdentifier: CombineIdentifier { return CombineIdentifier(self) }
}

@_silgen_name("os_unfair_lock_lock") internal func _bn_lock(_ l: UnsafeMutablePointer<UInt32>)
@_silgen_name("os_unfair_lock_unlock") internal func _bn_unlock(_ l: UnsafeMutablePointer<UInt32>)

internal final class _CombineLock {
  private let raw: UnsafeMutablePointer<UInt32>
  init() {
    raw = UnsafeMutablePointer<UInt32>.allocate(capacity: 1)
    raw.initialize(to: 0)
  }
  deinit { raw.deallocate() }
  @inline(__always) func lock() { _bn_lock(raw) }
  @inline(__always) func unlock() { _bn_unlock(raw) }
  @inline(__always) func withLock<R>(_ body: () throws -> R) rethrows -> R {
    lock()
    defer { unlock() }
    return try body()
  }
}

public struct CombineIdentifier: Hashable, CustomStringConvertible {
  private let value: UInt64
  nonisolated(unsafe) private static var next: UInt64 = 0
  nonisolated(unsafe) private static let nextLock = _CombineLock()
  public init() {
    value = CombineIdentifier.nextLock.withLock {
      CombineIdentifier.next &+= 1
      return CombineIdentifier.next
    }
  }
  public init(_ obj: AnyObject) { value = UInt64(UInt(bitPattern: ObjectIdentifier(obj).hashValue)) }
  public var description: String { return "0x\(String(value, radix: 16))" }
}

public protocol ConnectablePublisher<Output, Failure>: Publisher {
  func connect() -> Cancellable
}

public protocol Subject<Output, Failure>: AnyObject, Publisher {
  func send(_ value: Self.Output)
  func send(completion: Subscribers.Completion<Self.Failure>)
  func send(subscription: Subscription)
}
extension Subject where Output == Void {
  public func send() { send(()) }
}

// ---- Subscribers ---------------------------------------------------------------------

public enum Subscribers {}

extension Subscribers {
  @frozen public enum Completion<Failure: Error> {
    case finished
    case failure(Failure)
  }

  /// How many more values a subscriber wants.
  @frozen public struct Demand: Equatable, Comparable, Hashable, CustomStringConvertible {
    @usableFromInline internal let rawValue: UInt
    @inlinable internal init(rawValue: UInt) { self.rawValue = min(UInt(Int.max) + 1, rawValue) }
    public static let unlimited = Demand(rawValue: UInt(Int.max) + 1)
    public static let none = Demand(rawValue: 0)
    @inlinable public static func max(_ value: Int) -> Demand { return Demand(rawValue: UInt(value)) }
    public var max: Int? { return self == .unlimited ? nil : Int(rawValue) }
    public var description: String { return self == .unlimited ? "unlimited" : "max(\(rawValue))" }
    public static func + (lhs: Demand, rhs: Demand) -> Demand {
      if lhs == .unlimited || rhs == .unlimited { return .unlimited }
      return Demand(rawValue: lhs.rawValue + rhs.rawValue)
    }
    public static func += (lhs: inout Demand, rhs: Demand) { lhs = lhs + rhs }
    public static func - (lhs: Demand, rhs: Demand) -> Demand {
      if lhs == .unlimited { return .unlimited }
      if rhs == .unlimited { return .none }
      return lhs.rawValue >= rhs.rawValue ? Demand(rawValue: lhs.rawValue - rhs.rawValue) : .none
    }
    public static func -= (lhs: inout Demand, rhs: Demand) { lhs = lhs - rhs }
    public static func < (lhs: Demand, rhs: Demand) -> Bool { return lhs.rawValue < rhs.rawValue }
    // with plain counts (unlimited stays unlimited)
    public static func + (lhs: Demand, rhs: Int) -> Demand { return rhs < 0 ? lhs - .max(-rhs) : lhs + .max(rhs) }
    public static func - (lhs: Demand, rhs: Int) -> Demand { return rhs < 0 ? lhs + .max(-rhs) : lhs - .max(rhs) }
    public static func * (lhs: Demand, rhs: Int) -> Demand {
      if lhs == .unlimited { return .unlimited }
      let (v, o) = Int(lhs.rawValue).multipliedReportingOverflow(by: Swift.max(rhs, 0))
      return o ? .unlimited : .max(v)
    }
    public static func += (lhs: inout Demand, rhs: Int) { lhs = lhs + rhs }
    public static func -= (lhs: inout Demand, rhs: Int) { lhs = lhs - rhs }
    public static func *= (lhs: inout Demand, rhs: Int) { lhs = lhs * rhs }
    public static func == (lhs: Demand, rhs: Int) -> Bool { return lhs != .unlimited && Int(lhs.rawValue) == rhs }
    public static func != (lhs: Demand, rhs: Int) -> Bool { return !(lhs == rhs) }
    public static func < (lhs: Demand, rhs: Int) -> Bool { return lhs != .unlimited && Int(lhs.rawValue) < rhs }
    public static func > (lhs: Demand, rhs: Int) -> Bool { return lhs == .unlimited || Int(lhs.rawValue) > rhs }
    public static func <= (lhs: Demand, rhs: Int) -> Bool { return !(lhs > rhs) }
    public static func >= (lhs: Demand, rhs: Int) -> Bool { return !(lhs < rhs) }
    public static func == (lhs: Int, rhs: Demand) -> Bool { return rhs == lhs }
    public static func < (lhs: Int, rhs: Demand) -> Bool { return rhs > lhs }
    public static func > (lhs: Int, rhs: Demand) -> Bool { return rhs < lhs }
  }

  /// The subscriber behind `sink`.
  public final class Sink<Input, Failure: Error>: Subscriber, Cancellable {
    public let receiveValue: (Input) -> Void
    public let receiveCompletion: (Subscribers.Completion<Failure>) -> Void
    private let lock = _CombineLock()
    private var subscription: Subscription?
    private var cancelled = false
    public init(receiveCompletion: @escaping (Subscribers.Completion<Failure>) -> Void,
                receiveValue: @escaping (Input) -> Void) {
      self.receiveCompletion = receiveCompletion
      self.receiveValue = receiveValue
    }
    public func receive(subscription: Subscription) {
      let accept: Bool = lock.withLock {
        if cancelled || self.subscription != nil { return false }
        self.subscription = subscription
        return true
      }
      if accept {
        subscription.request(.unlimited)
      } else {
        subscription.cancel()
      }
    }
    public func receive(_ value: Input) -> Subscribers.Demand {
      receiveValue(value)
      return .none
    }
    public func receive(completion: Subscribers.Completion<Failure>) {
      let shouldDeliver: Bool = lock.withLock {
        if cancelled { return false }
        cancelled = true
        subscription = nil
        return true
      }
      if shouldDeliver { receiveCompletion(completion) }
    }
    public func cancel() {
      let sub: Subscription? = lock.withLock {
        cancelled = true
        let s = subscription
        subscription = nil
        return s
      }
      sub?.cancel()
    }
  }
}

// ---- AnyCancellable -------------------------------------------------------------------

public final class AnyCancellable: Cancellable, Hashable {
  private let lock = _CombineLock()
  private var cancelBlock: (() -> Void)?
  public init(_ cancel: @escaping () -> Void) { cancelBlock = cancel }
  public init<C: Cancellable>(_ canceller: C) { cancelBlock = { canceller.cancel() } }
  deinit { cancel() }
  public func cancel() {
    let block: (() -> Void)? = lock.withLock {
      let b = cancelBlock
      cancelBlock = nil
      return b
    }
    block?()
  }
  public func store<C: RangeReplaceableCollection>(in collection: inout C) where C.Element == AnyCancellable {
    collection.append(self)
  }
  public func store(in set: inout Set<AnyCancellable>) { set.insert(self) }
  public static func == (lhs: AnyCancellable, rhs: AnyCancellable) -> Bool { return lhs === rhs }
  public func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}

// ---- a subject used by the concrete publishers below ----------------------------------

/// Fans values out to its current subscribers. Subscribers get unlimited
/// demand semantics: Combine's demand is honoured only by `Sink`-style
/// subscribers here, which ask for unlimited.
final class _Broadcast<Output, Failure: Error> {
  private final class Conduit: Subscription {
    weak var owner: _Broadcast?
    let send: (Output) -> Void
    let complete: (Subscribers.Completion<Failure>) -> Void
    var cancelled = false
    init(owner: _Broadcast, send: @escaping (Output) -> Void,
         complete: @escaping (Subscribers.Completion<Failure>) -> Void) {
      self.owner = owner
      self.send = send
      self.complete = complete
    }
    func request(_ demand: Subscribers.Demand) {}
    func cancel() { owner?.remove(self) }
  }
  private let lock = _CombineLock()
  private var conduits: [Conduit] = []
  private var completion: Subscribers.Completion<Failure>?

  func subscribe<S: Subscriber>(_ subscriber: S) where S.Input == Output, S.Failure == Failure {
    let c = Conduit(owner: self, send: { _ = subscriber.receive($0) },
                    complete: { subscriber.receive(completion: $0) })
    let done: Subscribers.Completion<Failure>? = lock.withLock {
      if let d = completion { return d }
      conduits.append(c)
      return nil
    }
    if let done {
      subscriber.receive(subscription: c)
      subscriber.receive(completion: done)
      return
    }
    subscriber.receive(subscription: c)
  }
  func subscribe<S: Subscriber>(_ subscriber: S, initial: () -> Output) where S.Input == Output, S.Failure == Failure {
    let c = Conduit(owner: self, send: { _ = subscriber.receive($0) },
                    complete: { subscriber.receive(completion: $0) })
    let (done, value): (Subscribers.Completion<Failure>?, Output?) = lock.withLock {
      if let d = completion { return (d, nil) }
      conduits.append(c)
      return (nil, initial())
    }
    if let done {
      subscriber.receive(subscription: c)
      subscriber.receive(completion: done)
      return
    }
    subscriber.receive(subscription: c)
    let active = lock.withLock { !c.cancelled && completion == nil }
    if active, let v = value { _ = subscriber.receive(v) }
  }
  func send(_ value: Output) {
    let snapshot: [Conduit] = lock.withLock {
      guard completion == nil else { return [] }
      return conduits
    }
    for c in snapshot { c.send(value) }
  }
  func send(completion: Subscribers.Completion<Failure>) {
    let all: [Conduit] = lock.withLock {
      guard self.completion == nil else { return [] }
      self.completion = completion
      let prev = conduits
      conduits = []
      return prev
    }
    for c in all { c.complete(completion) }
  }
  private func remove(_ c: Conduit) {
    lock.withLock {
      c.cancelled = true
      conduits.removeAll { $0 === c }
    }
  }
}

// ---- subjects --------------------------------------------------------------------------

public final class PassthroughSubject<Output, Failure: Error>: Subject {
  private let hub = _Broadcast<Output, Failure>()
  public init() {}
  public func send(_ input: Output) { hub.send(input) }
  public func send(completion: Subscribers.Completion<Failure>) { hub.send(completion: completion) }
  public func send(subscription: Subscription) { subscription.request(.unlimited) }
  public func receive<S: Subscriber>(subscriber: S) where Output == S.Input, Failure == S.Failure {
    hub.subscribe(subscriber)
  }
}

public final class CurrentValueSubject<Output, Failure: Error>: Subject {
  private let hub = _Broadcast<Output, Failure>()
  private let valueLock = _CombineLock()
  private var _value: Output
  public var value: Output {
    get { return valueLock.withLock { _value } }
    set {
      valueLock.withLock { _value = newValue }
      hub.send(newValue)
    }
  }
  public init(_ value: Output) { self._value = value }
  public func send(_ input: Output) { value = input }
  public func send(completion: Subscribers.Completion<Failure>) { hub.send(completion: completion) }
  public func send(subscription: Subscription) { subscription.request(.unlimited) }
  public func receive<S: Subscriber>(subscriber: S) where Output == S.Input, Failure == S.Failure {
    hub.subscribe(subscriber, initial: { self.value })
  }
}

// ---- sink and assign -------------------------------------------------------------------

extension Publisher {
  public func sink(receiveCompletion: @escaping (Subscribers.Completion<Self.Failure>) -> Void,
                   receiveValue: @escaping (Self.Output) -> Void) -> AnyCancellable {
    let s = Subscribers.Sink<Output, Failure>(receiveCompletion: receiveCompletion, receiveValue: receiveValue)
    receive(subscriber: s)
    return AnyCancellable(s)
  }
}
extension Publisher where Self.Failure == Never {
  public func sink(receiveValue: @escaping (Self.Output) -> Void) -> AnyCancellable {
    return sink(receiveCompletion: { _ in }, receiveValue: receiveValue)
  }
  public func assign<Root>(to keyPath: ReferenceWritableKeyPath<Root, Self.Output>, on object: Root) -> AnyCancellable {
    return sink { object[keyPath: keyPath] = $0 }
  }
  /// Republishes into a `@Published` property's publisher; lives as long as
  /// the property.
  public func assign(to published: inout Published<Self.Output>.Publisher) {
    let target = published.subject
    let c = sink { [weak target] v in target?.setFromAssign(v) }
    published.subject.retain(c)
  }
}

// ---- type erasure ------------------------------------------------------------------------

@frozen public struct AnyPublisher<Output, Failure: Error>: Publisher, CustomStringConvertible {
  @usableFromInline internal let box: (AnySubscriberBox<Output, Failure>) -> Void
  public init<P: Publisher>(_ publisher: P) where Output == P.Output, Failure == P.Failure {
    box = { publisher.receive(subscriber: $0) }
  }
  public var description: String { return "AnyPublisher" }
  public func receive<S: Subscriber>(subscriber: S) where Output == S.Input, Failure == S.Failure {
    box(AnySubscriberBox(subscriber))
  }
}
public final class AnySubscriberBox<Input, Failure: Error>: Subscriber {
  private let onSubscription: (Subscription) -> Void
  private let onValue: (Input) -> Subscribers.Demand
  private let onCompletion: (Subscribers.Completion<Failure>) -> Void
  init<S: Subscriber>(_ s: S) where S.Input == Input, S.Failure == Failure {
    onSubscription = { s.receive(subscription: $0) }
    onValue = { s.receive($0) }
    onCompletion = { s.receive(completion: $0) }
  }
  public func receive(subscription: Subscription) { onSubscription(subscription) }
  public func receive(_ input: Input) -> Subscribers.Demand { return onValue(input) }
  public func receive(completion: Subscribers.Completion<Failure>) { onCompletion(completion) }
}
extension Publisher {
  public func eraseToAnyPublisher() -> AnyPublisher<Self.Output, Self.Failure> { return AnyPublisher(self) }
}

// ---- simple publishers ----------------------------------------------------------------------

public struct Just<Output>: Publisher {
  public typealias Failure = Never
  public let output: Output
  public init(_ output: Output) { self.output = output }
  public func receive<S: Subscriber>(subscriber: S) where Output == S.Input, S.Failure == Never {
    let subject = CurrentValueSubject<Output, Never>(output)
    subject.receive(subscriber: subscriber)
    subject.send(completion: .finished)
  }
}

public enum Publishers {}

/// One subscription through an operator: the upstream publisher's
/// subscriber and the downstream subscriber's subscription. Demand goes
/// up, values and completion come down through the operator's closures;
/// cancelling it cancels upstream, and once finished or cancelled it lets
/// go of both ends (no subscription outlives its subscriber).
final class _OperatorSubscription<Input, UpstreamFailure: Error, Downstream: Subscriber>: Subscriber, Subscription {
  typealias Failure = UpstreamFailure
  private let lock = _CombineLock()
  private var _downstream: Downstream?
  private var _upstream: Subscription?
  var downstream: Downstream? { return lock.withLock { _downstream } }
  /// What a value does: emits (returning the downstream's extra demand),
  /// or not (returning the demand to ask upstream for in its place).
  let onValue: (Input, _OperatorSubscription) -> Subscribers.Demand
  let onCompletion: (Subscribers.Completion<UpstreamFailure>, _OperatorSubscription) -> Void
  /// Called when the downstream cancels (inner subscriptions to cancel too).
  var onCancel: (() -> Void)? {
    get { return lock.withLock { _onCancel } }
    set { lock.withLock { _onCancel = newValue } }
  }
  private var _onCancel: (() -> Void)?
  /// Called with each demand the downstream asks for.
  var onRequest: ((Subscribers.Demand) -> Void)?
  init(_ downstream: Downstream,
       value: @escaping (Input, _OperatorSubscription) -> Subscribers.Demand,
       completion: @escaping (Subscribers.Completion<UpstreamFailure>, _OperatorSubscription) -> Void) {
    self._downstream = downstream
    onValue = value
    onCompletion = completion
  }
  var isActive: Bool { return lock.withLock { _downstream != nil } }

  // as the upstream's subscriber
  func receive(subscription: Subscription) {
    let d: Downstream? = lock.withLock {
      guard _downstream != nil, _upstream == nil else { return nil }
      _upstream = subscription
      return _downstream
    }
    guard let d else {
      subscription.cancel()
      return
    }
    d.receive(subscription: self)
  }
  func receive(_ input: Input) -> Subscribers.Demand {
    guard isActive else { return .none }
    return onValue(input, self)
  }
  func receive(completion: Subscribers.Completion<UpstreamFailure>) {
    let active: Bool = lock.withLock {
      guard _downstream != nil else { return false }
      _upstream = nil
      return true
    }
    guard active else { return }
    onCompletion(completion, self)
  }

  /// Replaces the active upstream subscription (used by `Catch`) while keeping
  /// the same downstream subscription alive.
  func replaceUpstream(_ subscription: Subscription) -> Bool {
    let accepted: Bool = lock.withLock {
      guard _downstream != nil else { return false }
      _upstream = subscription
      return true
    }
    if !accepted { subscription.cancel() }
    return accepted
  }

  // as the downstream's subscription
  func request(_ demand: Subscribers.Demand) {
    onRequest?(demand)
    let u = lock.withLock { _upstream }
    u?.request(demand)
  }
  func cancel() {
    let (u, c): (Subscription?, (() -> Void)?) = lock.withLock {
      let prevU = _upstream
      let prevC = _onCancel
      _upstream = nil
      _downstream = nil
      _onCancel = nil
      return (prevU, prevC)
    }
    u?.cancel()
    c?()
  }

  // for the operators
  @discardableResult
  func emit(_ value: Downstream.Input) -> Subscribers.Demand {
    let d = lock.withLock { _downstream }
    return d?.receive(value) ?? .none
  }
  /// Ends the downstream: upstream (if still going) is cancelled.
  func finish(_ completion: Subscribers.Completion<Downstream.Failure>) {
    let (d, u, c): (Downstream?, Subscription?, (() -> Void)?) = lock.withLock {
      guard let prevD = _downstream else { return (nil, nil, nil) }
      let prevU = _upstream
      let prevC = _onCancel
      _upstream = nil
      _downstream = nil
      _onCancel = nil
      return (prevD, prevU, prevC)
    }
    guard let d else { return }
    u?.cancel()
    c?()
    d.receive(completion: completion)
  }
}

extension Publishers {
  public struct Map<Upstream: Publisher, Output>: Publisher {
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let transform: (Upstream.Output) -> Output
    public init(upstream: Upstream, transform: @escaping (Upstream.Output) -> Output) {
      self.upstream = upstream
      self.transform = transform
    }
    public func receive<S: Subscriber>(subscriber: S) where Output == S.Input, S.Failure == Upstream.Failure {
      let t = transform
      upstream.receive(subscriber: _OperatorSubscription<Upstream.Output, Failure, S>(
        subscriber, value: { v, op in op.emit(t(v)) }, completion: { c, op in op.finish(c) }))
    }
  }

  public struct Drop<Upstream: Publisher>: Publisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let count: Int
    public init(upstream: Upstream, count: Int) {
      self.upstream = upstream
      self.count = count
    }
    public func receive<S: Subscriber>(subscriber: S) where Upstream.Failure == S.Failure, Upstream.Output == S.Input {
      var remaining = count
      upstream.receive(subscriber: _OperatorSubscription<Output, Failure, S>(
        subscriber,
        value: { v, op in
          if remaining > 0 {
            remaining -= 1
            return .max(1)
          }
          return op.emit(v)
        },
        completion: { c, op in op.finish(c) }))
    }
  }

  public struct ReceiveOn<Upstream: Publisher, Context: Scheduler>: Publisher {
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
    public func receive<S: Subscriber>(subscriber: S) where Upstream.Failure == S.Failure, Upstream.Output == S.Input {
      let sched = scheduler
      let opts = options
      upstream.receive(subscriber: _OperatorSubscription<Output, Failure, S>(
        subscriber,
        value: { v, op in
          sched.schedule(options: opts) { [weak op] in op?.emit(v) }
          return .none
        },
        completion: { c, op in sched.schedule(options: opts) { op.finish(c) } }))
    }
  }

  public struct MergeMany<Upstream: Publisher>: Publisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Upstream.Failure
    public let publishers: [Upstream]
    public init(_ upstream: Upstream...) { publishers = upstream }
    public init<S: Swift.Sequence>(_ upstream: S) where Upstream == S.Element { publishers = Array(upstream) }
    public func receive<S: Subscriber>(subscriber: S) where Upstream.Failure == S.Failure, Upstream.Output == S.Input {
      _Merger<Output, Failure, S>(subscriber, count: publishers.count).start(publishers)
    }
  }

  public class Autoconnect<Upstream: ConnectablePublisher>: Publisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Upstream.Failure
    public final let upstream: Upstream
    private let lock = _CombineLock()
    private var connection: Cancellable?
    private var activeSubscribers = 0
    public init(upstream: Upstream) { self.upstream = upstream }
    public func receive<S: Subscriber>(subscriber: S) where Upstream.Failure == S.Failure, Upstream.Output == S.Input {
      let needConnect: Bool = lock.withLock {
        activeSubscribers += 1
        return connection == nil
      }
      upstream.receive(subscriber: _AutoconnectSubscriber(downstream: subscriber, owner: self))
      if needConnect {
        let conn = upstream.connect()
        let cancelNow: Bool = lock.withLock {
          if activeSubscribers == 0 { return true }
          if connection == nil { connection = conn; return false }
          return true
        }
        if cancelNow { conn.cancel() }
      }
    }
    fileprivate func disconnect() {
      let conn: Cancellable? = lock.withLock {
        guard activeSubscribers > 0 else { return nil }
        activeSubscribers -= 1
        if activeSubscribers == 0 {
          let c = connection
          connection = nil
          return c
        }
        return nil
      }
      conn?.cancel()
    }
  }
}

private final class _AutoconnectSubscription<Upstream: ConnectablePublisher>: Subscription {
  private let lock = _CombineLock()
  let inner: Subscription
  var owner: Publishers.Autoconnect<Upstream>?
  init(inner: Subscription, owner: Publishers.Autoconnect<Upstream>) {
    self.inner = inner
    self.owner = owner
  }
  func request(_ demand: Subscribers.Demand) { inner.request(demand) }
  func cancel() {
    let o: Publishers.Autoconnect<Upstream>? = lock.withLock {
      let prev = owner
      owner = nil
      return prev
    }
    inner.cancel()
    o?.disconnect()
  }
}

private struct _AutoconnectSubscriber<Upstream: ConnectablePublisher, Downstream: Subscriber>: Subscriber
where Downstream.Input == Upstream.Output, Downstream.Failure == Upstream.Failure {
  typealias Input = Upstream.Output
  typealias Failure = Upstream.Failure
  let downstream: Downstream
  let owner: Publishers.Autoconnect<Upstream>
  let combineIdentifier = CombineIdentifier()
  func receive(subscription: Subscription) {
    downstream.receive(subscription: _AutoconnectSubscription(inner: subscription, owner: owner))
  }
  func receive(_ input: Input) -> Subscribers.Demand { return downstream.receive(input) }
  func receive(completion: Subscribers.Completion<Failure>) { downstream.receive(completion: completion) }
}

extension Publisher {
  public func map<T>(_ transform: @escaping (Self.Output) -> T) -> Publishers.Map<Self, T> {
    return Publishers.Map(upstream: self, transform: transform)
  }
  public func dropFirst(_ count: Int = 1) -> Publishers.Drop<Self> {
    return Publishers.Drop(upstream: self, count: count)
  }
  public func receive<S: Scheduler>(on scheduler: S, options: S.SchedulerOptions? = nil) -> Publishers.ReceiveOn<Self, S> {
    return Publishers.ReceiveOn(upstream: self, scheduler: scheduler, options: options)
  }
}
extension ConnectablePublisher where Self.Failure == Never {
  public func autoconnect() -> Publishers.Autoconnect<Self> { return Publishers.Autoconnect(upstream: self) }
}
extension ConnectablePublisher {
  public func autoconnect() -> Publishers.Autoconnect<Self> { return Publishers.Autoconnect(upstream: self) }
}

// ---- schedulers ------------------------------------------------------------------------------

public protocol SchedulerTimeIntervalConvertible {
  static func seconds(_ s: Int) -> Self
  static func seconds(_ s: Double) -> Self
  static func milliseconds(_ ms: Int) -> Self
  static func microseconds(_ us: Int) -> Self
  static func nanoseconds(_ ns: Int) -> Self
}

public protocol Scheduler<SchedulerTimeType> {
  associatedtype SchedulerTimeType: Strideable where SchedulerTimeType.Stride: SchedulerTimeIntervalConvertible
  associatedtype SchedulerOptions
  var now: SchedulerTimeType { get }
  var minimumTolerance: SchedulerTimeType.Stride { get }
  func schedule(options: SchedulerOptions?, _ action: @escaping () -> Void)
  func schedule(after date: SchedulerTimeType, tolerance: SchedulerTimeType.Stride, options: SchedulerOptions?,
                _ action: @escaping () -> Void)
  func schedule(after date: SchedulerTimeType, interval: SchedulerTimeType.Stride, tolerance: SchedulerTimeType.Stride,
                options: SchedulerOptions?, _ action: @escaping () -> Void) -> Cancellable
}

extension Scheduler {
  public func schedule(after date: SchedulerTimeType, _ action: @escaping () -> Void) {
    schedule(after: date, tolerance: minimumTolerance, action)
  }
  public func schedule(_ action: @escaping () -> Void) { schedule(options: nil, action) }
  public func schedule(after date: SchedulerTimeType, tolerance: SchedulerTimeType.Stride, _ action: @escaping () -> Void) {
    schedule(after: date, tolerance: tolerance, options: nil, action)
  }
  public func schedule(after date: SchedulerTimeType, interval: SchedulerTimeType.Stride,
                       tolerance: SchedulerTimeType.Stride, _ action: @escaping () -> Void) -> Cancellable {
    return schedule(after: date, interval: interval, tolerance: tolerance, options: nil, action)
  }
  public func schedule(after date: SchedulerTimeType, interval: SchedulerTimeType.Stride,
                       _ action: @escaping () -> Void) -> Cancellable {
    return schedule(after: date, interval: interval, tolerance: minimumTolerance, action)
  }
}

/// Runs actions immediately on the calling thread.
public struct ImmediateScheduler: Scheduler {
  public struct SchedulerTimeType: Strideable {
    public struct Stride: SchedulerTimeIntervalConvertible, Comparable, SignedNumeric, ExpressibleByIntegerLiteral {
      public var magnitude: Int
      public init(_ value: Int) { magnitude = value }
      public init(integerLiteral value: Int) { magnitude = value }
      public init?<T: BinaryInteger>(exactly source: T) {
        guard let v = Int(exactly: source) else { return nil }
        magnitude = v
      }
      public static func seconds(_ s: Int) -> Stride { return Stride(0) }
      public static func seconds(_ s: Double) -> Stride { return Stride(0) }
      public static func milliseconds(_ ms: Int) -> Stride { return Stride(0) }
      public static func microseconds(_ us: Int) -> Stride { return Stride(0) }
      public static func nanoseconds(_ ns: Int) -> Stride { return Stride(0) }
      public static func < (l: Stride, r: Stride) -> Bool { return l.magnitude < r.magnitude }
      public static func + (l: Stride, r: Stride) -> Stride { return Stride(l.magnitude + r.magnitude) }
      public static func - (l: Stride, r: Stride) -> Stride { return Stride(l.magnitude - r.magnitude) }
      public static func * (l: Stride, r: Stride) -> Stride { return Stride(l.magnitude * r.magnitude) }
      public static func += (l: inout Stride, r: Stride) { l = l + r }
      public static func -= (l: inout Stride, r: Stride) { l = l - r }
      public static func *= (l: inout Stride, r: Stride) { l = l * r }
    }
    public static func < (l: SchedulerTimeType, r: SchedulerTimeType) -> Bool { return false }
    public func distance(to other: SchedulerTimeType) -> Stride { return Stride(0) }
    public func advanced(by n: Stride) -> SchedulerTimeType { return self }
  }
  public typealias SchedulerOptions = Never
  public static let shared = ImmediateScheduler()
  public var now: SchedulerTimeType { return SchedulerTimeType() }
  public var minimumTolerance: SchedulerTimeType.Stride { return 0 }
  public func schedule(options: Never?, _ action: @escaping () -> Void) { action() }
  public func schedule(after date: SchedulerTimeType, tolerance: SchedulerTimeType.Stride, options: Never?,
                       _ action: @escaping () -> Void) { action() }
  public func schedule(after date: SchedulerTimeType, interval: SchedulerTimeType.Stride,
                       tolerance: SchedulerTimeType.Stride, options: Never?,
                       _ action: @escaping () -> Void) -> Cancellable {
    action()
    return AnyCancellable {}
  }
}

// ---- ObservableObject and Published ------------------------------------------------------------

public final class ObservableObjectPublisher: Publisher {
  public typealias Output = Void
  public typealias Failure = Never
  private let hub = _Broadcast<Void, Never>()
  public init() {}
  public func receive<S: Subscriber>(subscriber: S) where S.Input == Void, S.Failure == Never {
    hub.subscribe(subscriber)
  }
  public func send() { hub.send(()) }
}

public protocol ObservableObject: AnyObject {
  associatedtype ObjectWillChangePublisher: Publisher = ObservableObjectPublisher
  where Self.ObjectWillChangePublisher.Failure == Never
  var objectWillChange: Self.ObjectWillChangePublisher { get }
}

/// Each observable object's default publisher, created on first use and
/// kept as an associated object of the object (Apple keeps it in the
/// object's @Published storage): it goes with the object, and a new object
/// at the same address starts with a new one.
@_silgen_name("objc_getAssociatedObject")
private func _bn_getAssociatedObject(_ object: AnyObject, _ key: UnsafeRawPointer) -> Unmanaged<AnyObject>?
@_silgen_name("objc_setAssociatedObject")
private func _bn_setAssociatedObject(_ object: AnyObject, _ key: UnsafeRawPointer, _ value: AnyObject?, _ policy: UInt)
private let _objectWillChangeKey = UnsafeMutableRawPointer.allocate(byteCount: 1, alignment: 1)
private let _objectWillChangeLock: UnsafeMutablePointer<UInt32> = {
  let l = UnsafeMutablePointer<UInt32>.allocate(capacity: 1)
  l.initialize(to: 0)
  return l
}()

extension ObservableObject where Self.ObjectWillChangePublisher == ObservableObjectPublisher {
  public var objectWillChange: ObservableObjectPublisher {
    _bn_lock(_objectWillChangeLock)
    defer { _bn_unlock(_objectWillChangeLock) }
    if let p = _bn_getAssociatedObject(self, _objectWillChangeKey)?.takeUnretainedValue() as? ObservableObjectPublisher {
      return p
    }
    let p = ObservableObjectPublisher()
    _bn_setAssociatedObject(self, _objectWillChangeKey, p, 1 /* OBJC_ASSOCIATION_RETAIN_NONATOMIC */)
    return p
  }
}

@propertyWrapper
public struct Published<Value> {
  /// The value lives in a box shared by the publisher, so that the
  /// enclosing-instance accessors can update both.
  final class Box {
    private let lock = _CombineLock()
    private var _value: Value
    var value: Value {
      get { return lock.withLock { _value } }
      set {
        lock.withLock { _value = newValue }
        hub.send(newValue)
      }
    }
    let hub = _Broadcast<Value, Never>()
    private var retained: [AnyCancellable] = []
    private var willChange: (() -> Void)?
    init(_ value: Value) { self._value = value }
    func retain(_ c: AnyCancellable) { lock.withLock { retained.append(c) } }
    func bindWillChange<EnclosingSelf: AnyObject>(_ object: EnclosingSelf) {
      guard let observable = object as? any ObservableObject else { return }
      lock.withLock {
        if willChange == nil {
          willChange = { [weak observable] in
            if let o = observable { _sendWillChange(o) }
          }
        }
      }
    }
    func setFromAssign(_ newValue: Value) {
      let notify = lock.withLock { willChange }
      notify?()
      value = newValue
    }
  }
  var box: Box

  public init(wrappedValue: Value) { box = Box(wrappedValue) }
  public init(initialValue: Value) { box = Box(initialValue) }

  @available(*, unavailable, message: "@Published is only available on properties of classes")
  public var wrappedValue: Value {
    get { fatalError() }
    set { fatalError() }
  }

  public struct Publisher: Combine.Publisher {
    public typealias Output = Value
    public typealias Failure = Never
    let subject: Box
    init(_ box: Box) { subject = box }
    public func receive<S: Subscriber>(subscriber: S) where Value == S.Input, S.Failure == Never {
      subject.hub.subscribe(subscriber, initial: { self.subject.value })
    }
  }

  public var projectedValue: Publisher {
    mutating get { return Publisher(box) }
    set { box = newValue.subject }
  }

  public static subscript<EnclosingSelf: AnyObject>(
    _enclosingInstance object: EnclosingSelf,
    projected projectedKeyPath: ReferenceWritableKeyPath<EnclosingSelf, Publisher>,
    storage storageKeyPath: ReferenceWritableKeyPath<EnclosingSelf, Published<Value>>
  ) -> Publisher {
    get {
      let b = object[keyPath: storageKeyPath].box
      b.bindWillChange(object)
      return Publisher(b)
    }
    set {
      newValue.subject.bindWillChange(object)
      object[keyPath: storageKeyPath].box = newValue.subject
    }
  }

  public static subscript<EnclosingSelf: AnyObject>(
    _enclosingInstance object: EnclosingSelf,
    wrapped wrappedKeyPath: ReferenceWritableKeyPath<EnclosingSelf, Value>,
    storage storageKeyPath: ReferenceWritableKeyPath<EnclosingSelf, Published<Value>>
  ) -> Value {
    get {
      let b = object[keyPath: storageKeyPath].box
      b.bindWillChange(object)
      return b.value
    }
    set {
      if _debugPublished {
        var line = "bitten: published: \(wrappedKeyPath) set\n"
        line.withUTF8 { _ = _bn_write(2, $0.baseAddress, $0.count) }
      }
      let b = object[keyPath: storageKeyPath].box
      b.bindWillChange(object)
      if let observable = object as? any ObservableObject { _sendWillChange(observable) }
      b.value = newValue
    }
  }
}

/// BITTEN_OBSERVATION_DEBUG also logs each @Published write (they fire
/// objectWillChange, which hosts observe like Observation's changes).
@_silgen_name("getenv") private func _bn_getenv(_ name: UnsafePointer<CChar>) -> UnsafeMutablePointer<CChar>?
@_silgen_name("write") private func _bn_write(_ fd: Int32, _ p: UnsafePointer<UInt8>?, _ n: Int) -> Int
private let _debugPublished = _bn_getenv("BITTEN_OBSERVATION_DEBUG") != nil

private func _sendWillChange<T: ObservableObject>(_ object: T) {
  if let p = object.objectWillChange as? ObservableObjectPublisher { p.send() }
}
