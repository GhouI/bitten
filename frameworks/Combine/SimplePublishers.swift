// Empty, Fail, Deferred, Future and sequences.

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
