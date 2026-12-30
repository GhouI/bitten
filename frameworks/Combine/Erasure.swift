// AnyPublisher and AnySubscriber. Programs hold both by their layout, which
// is part of the ABI: one box object in an AnyPublisher, and code compiled
// into the program makes those boxes itself.

/// The box in an AnyPublisher, whatever the publisher inside it.
@_fixed_layout
@usableFromInline
internal class PublisherBoxBase<Output, Failure: Error>: Publisher {
  @inlinable
  internal init() {}
  @usableFromInline
  internal func receive<S: Subscriber>(subscriber: S) where Failure == S.Failure, Output == S.Input {
    fatalError("PublisherBoxBase is abstract")
  }
}

@_fixed_layout
@usableFromInline
internal final class PublisherBox<PublisherType: Publisher>: PublisherBoxBase<PublisherType.Output, PublisherType.Failure> {
  @usableFromInline
  internal final let base: PublisherType
  @inlinable
  internal init(base: PublisherType) {
    self.base = base
    super.init()
  }
  override final func receive<S: Subscriber>(subscriber: S)
  where PublisherType.Failure == S.Failure, PublisherType.Output == S.Input {
    base.receive(subscriber: subscriber)
  }
}

@frozen
public struct AnyPublisher<Output, Failure: Error>: CustomStringConvertible, CustomPlaygroundDisplayConvertible {
  @usableFromInline
  internal let box: PublisherBoxBase<Output, Failure>
  /// An AnyPublisher of an AnyPublisher is the same one.
  @inlinable
  public init<P: Publisher>(_ publisher: P) where Output == P.Output, Failure == P.Failure {
    if let erased = publisher as? AnyPublisher<Output, Failure> {
      box = erased.box
    } else {
      box = PublisherBox(base: publisher)
    }
  }
  public var description: String { return "AnyPublisher" }
  public var playgroundDescription: Any { return description }
}
extension AnyPublisher: Publisher {
  @inlinable
  public func receive<S: Subscriber>(subscriber: S) where Output == S.Input, Failure == S.Failure {
    box.receive(subscriber: subscriber)
  }
}
extension Publisher {
  @inlinable
  public func eraseToAnyPublisher() -> AnyPublisher<Self.Output, Self.Failure> { return AnyPublisher(self) }
}

// ---- subscribers ---------------------------------------------------------------

@usableFromInline
internal class AnySubscriberBase<Input, Failure: Error>: Subscriber {
  @usableFromInline
  internal init() {}
  @usableFromInline
  internal func receive(subscription: Subscription) { fatalError("AnySubscriberBase is abstract") }
  @usableFromInline
  internal func receive(_ input: Input) -> Subscribers.Demand { fatalError("AnySubscriberBase is abstract") }
  @usableFromInline
  internal func receive(completion: Subscribers.Completion<Failure>) { fatalError("AnySubscriberBase is abstract") }
}

@usableFromInline
internal final class AnySubscriberBox<Base: Subscriber>: AnySubscriberBase<Base.Input, Base.Failure> {
  private let base: Base
  @usableFromInline
  internal init(_ base: Base) {
    self.base = base
    super.init()
  }
  override func receive(subscription: Subscription) { base.receive(subscription: subscription) }
  override func receive(_ input: Base.Input) -> Subscribers.Demand { return base.receive(input) }
  override func receive(completion: Subscribers.Completion<Base.Failure>) { base.receive(completion: completion) }
}

@usableFromInline
internal final class ClosureBasedAnySubscriber<Input, Failure: Error>: AnySubscriberBase<Input, Failure> {
  private let onSubscription: (Subscription) -> Void
  private let onValue: (Input) -> Subscribers.Demand
  private let onCompletion: (Subscribers.Completion<Failure>) -> Void
  @usableFromInline
  internal init(_ onSubscription: @escaping (Subscription) -> Void, _ onValue: @escaping (Input) -> Subscribers.Demand,
                _ onCompletion: @escaping (Subscribers.Completion<Failure>) -> Void) {
    self.onSubscription = onSubscription
    self.onValue = onValue
    self.onCompletion = onCompletion
    super.init()
  }
  override func receive(subscription: Subscription) { onSubscription(subscription) }
  override func receive(_ input: Input) -> Subscribers.Demand { return onValue(input) }
  override func receive(completion: Subscribers.Completion<Failure>) { onCompletion(completion) }
}

/// A subscriber that passes what it gets to a subject.
internal final class _SubjectSubscriber<S: Subject>: AnySubscriberBase<S.Output, S.Failure> {
  private let lock = _CombineLock()
  private var subject: S?
  init(_ subject: S) {
    self.subject = subject
    super.init()
  }
  override func receive(subscription: Subscription) {
    let s = lock.withLock { subject }
    if let s { s.send(subscription: subscription) } else { subscription.cancel() }
  }
  override func receive(_ input: S.Output) -> Subscribers.Demand {
    let s = lock.withLock { subject }
    s?.send(input)
    return .none
  }
  override func receive(completion: Subscribers.Completion<S.Failure>) {
    let s: S? = lock.withLock {
      let s = subject
      subject = nil
      return s
    }
    s?.send(completion: completion)
  }
}

@frozen
public struct AnySubscriber<Input, Failure: Error>: Subscriber, CustomStringConvertible, CustomReflectable,
  CustomPlaygroundDisplayConvertible {
  @usableFromInline
  internal let box: AnySubscriberBase<Input, Failure>
  @usableFromInline
  internal let descriptionThunk: () -> String
  @usableFromInline
  internal let customMirrorThunk: () -> Mirror
  @usableFromInline
  internal let playgroundDescriptionThunk: () -> Any
  public let combineIdentifier: CombineIdentifier

  public var description: String { return descriptionThunk() }
  public var customMirror: Mirror { return customMirrorThunk() }
  public var playgroundDescription: Any { return playgroundDescriptionThunk() }

  @inlinable
  public init<S: Subscriber>(_ s: S) where Input == S.Input, Failure == S.Failure {
    if let erased = s as? AnySubscriber<Input, Failure> {
      self = erased
      return
    }
    combineIdentifier = s.combineIdentifier
    box = AnySubscriberBox(s)
    descriptionThunk = { (s as? CustomStringConvertible)?.description ?? String(describing: type(of: s)) }
    customMirrorThunk = { (s as? CustomReflectable)?.customMirror ?? Mirror(s, children: EmptyCollection()) }
    playgroundDescriptionThunk = { (s as? CustomPlaygroundDisplayConvertible)?.playgroundDescription ?? String(describing: s) }
  }
  public init<S: Subject>(_ s: S) where Input == S.Output, Failure == S.Failure {
    let box = _SubjectSubscriber(s)
    self.box = box
    combineIdentifier = box.combineIdentifier
    descriptionThunk = { "Subject" }
    customMirrorThunk = { Mirror(s, children: EmptyCollection()) }
    playgroundDescriptionThunk = { "Subject" }
  }
  @inlinable
  public init(receiveSubscription: ((Subscription) -> Void)? = nil,
              receiveValue: ((Input) -> Subscribers.Demand)? = nil,
              receiveCompletion: ((Subscribers.Completion<Failure>) -> Void)? = nil) {
    box = ClosureBasedAnySubscriber(receiveSubscription ?? { _ in }, receiveValue ?? { _ in .none },
                                    receiveCompletion ?? { _ in })
    combineIdentifier = CombineIdentifier()
    descriptionThunk = { "Anonymous AnySubscriber" }
    customMirrorThunk = { Mirror(reflecting: "Anonymous AnySubscriber") }
    playgroundDescriptionThunk = { "Anonymous AnySubscriber" }
  }
  @inlinable
  public func receive(subscription: Subscription) { box.receive(subscription: subscription) }
  @inlinable
  public func receive(_ value: Input) -> Subscribers.Demand { return box.receive(value) }
  @inlinable
  public func receive(completion: Subscribers.Completion<Failure>) { box.receive(completion: completion) }
}
