// Operators on one upstream. Each operator subscription is an
// _OperatorSubscription (Combine.swift): it lives as long as its downstream,
// and cancelling it cancels its upstream. Values are delivered synchronously
// on the sender's thread unless a scheduler is involved.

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
