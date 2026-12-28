// `values`: a publisher as an async sequence.

import Dispatch

/// A publisher's values, one at a time, as an AsyncSequence.
public struct AsyncPublisher<P: Publisher>: AsyncSequence where P.Failure == Never {
  public typealias Element = P.Output
  public let publisher: P
  public init(_ publisher: P) { self.publisher = publisher }
  public struct Iterator: AsyncIteratorProtocol {
    let box: _AsyncValues<P.Output, Never>
    public mutating func next() async -> P.Output? { return try? await box.next() }
  }
  public func makeAsyncIterator() -> Iterator { return Iterator(box: _AsyncValues(publisher)) }
}

public struct AsyncThrowingPublisher<P: Publisher>: AsyncSequence {
  public typealias Element = P.Output
  public let publisher: P
  public init(_ publisher: P) { self.publisher = publisher }
  public struct Iterator: AsyncIteratorProtocol {
    let box: _AsyncValues<P.Output, P.Failure>
    public mutating func next() async throws -> P.Output? { return try await box.next() }
  }
  public func makeAsyncIterator() -> Iterator { return Iterator(box: _AsyncValues(publisher)) }
}

/// The subscription behind `values`: asks for one value at a time.
final class _AsyncValues<Output, Failure: Error>: @unchecked Sendable {
  private let lock = _ValuesLock()
  private var subscription: Subscription?
  private var ready: [Result<Output?, Failure>] = []
  private var waiting: CheckedContinuation<Result<Output?, Failure>, Never>?
  private var ended = false

  init<P: Publisher>(_ p: P) where P.Output == Output, P.Failure == Failure {
    p.receive(subscriber: _Sink(self))
  }
  deinit { subscription?.cancel() }

  func cancel() {
    lock.lock()
    ended = true
    let s = subscription
    subscription = nil
    let k = waiting
    waiting = nil
    ready = []
    lock.unlock()
    s?.cancel()
    k?.resume(returning: .success(nil))
  }

  func next() async throws -> Output? {
    if Task.isCancelled {
      cancel()
      return nil
    }
    let r: Result<Output?, Failure> = await withTaskCancellationHandler {
      await withCheckedContinuation { (k: CheckedContinuation<Result<Output?, Failure>, Never>) in
        lock.lock()
        if !ready.isEmpty {
          let r = ready.removeFirst()
          lock.unlock()
          k.resume(returning: r)
        } else if ended {
          lock.unlock()
          k.resume(returning: .success(nil))
        } else {
          waiting = k
          let s = subscription
          lock.unlock()
          s?.request(.max(1))
        }
      }
    } onCancel: {
      self.cancel()
    }
    return try r.get()
  }

  fileprivate func subscribed(_ s: Subscription) {
    lock.lock()
    if ended {
      lock.unlock()
      s.cancel()
      return
    }
    subscription = s
    let ask = waiting != nil
    lock.unlock()
    if ask { s.request(.max(1)) }
  }
  fileprivate func deliver(_ r: Result<Output?, Failure>, end: Bool) {
    lock.lock()
    if end { ended = true }
    if let k = waiting {
      waiting = nil
      lock.unlock()
      k.resume(returning: r)
    } else {
      ready.append(r)
      lock.unlock()
    }
  }

  private final class _Sink: Subscriber {
    typealias Input = Output
    weak var box: _AsyncValues?
    init(_ box: _AsyncValues) { self.box = box }
    func receive(subscription: Subscription) { box?.subscribed(subscription) }
    func receive(_ input: Output) -> Subscribers.Demand {
      box?.deliver(.success(input), end: false)
      return .none
    }
    func receive(completion: Subscribers.Completion<Failure>) {
      switch completion {
      case .finished: box?.deliver(.success(nil), end: true)
      case .failure(let e): box?.deliver(.failure(e), end: true)
      }
    }
  }
}

/// A lock for the async bridge (a dispatch semaphore of one).
final class _ValuesLock {
  private let s = DispatchSemaphore(value: 1)
  func lock() { s.wait() }
  func unlock() { s.signal() }
}

extension Publisher where Failure == Never {
  public var values: AsyncPublisher<Self> { return AsyncPublisher(self) }
}
extension Publisher {
  public var values: AsyncThrowingPublisher<Self> { return AsyncThrowingPublisher(self) }
}
