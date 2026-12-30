// The operators whose closures throw (tryMap, tryFilter, tryScan...): their
// failure is any Error.

extension Subscribers.Completion {
  /// The completion with its failure, if any, as any Error.
  internal var _erased: Subscribers.Completion<Error> {
    switch self {
    case .finished: return .finished
    case .failure(let e): return .failure(e)
    }
  }
}

extension Publishers {
  // MARK: - throwing variants (their failure is any Error)

  public struct TryMap<Upstream: Publisher, Output>: Publisher {
    public typealias Failure = Error
    public let upstream: Upstream
    public let transform: (Upstream.Output) throws -> Output
    public init(upstream: Upstream, transform: @escaping (Upstream.Output) throws -> Output) {
      self.upstream = upstream
      self.transform = transform
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Error {
      let t = transform
      upstream.receive(subscriber: _OperatorSubscription<Upstream.Output, Upstream.Failure, S>(
        subscriber,
        value: { v, op in
          do { return op.emit(try t(v)) } catch { op.finish(.failure(error)); return .none }
        },
        completion: { c, op in op.finish(c._erased) }))
    }
  }

  public struct TryFilter<Upstream: Publisher>: Publisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Error
    public let upstream: Upstream
    public let isIncluded: (Upstream.Output) throws -> Bool
    public init(upstream: Upstream, isIncluded: @escaping (Upstream.Output) throws -> Bool) {
      self.upstream = upstream
      self.isIncluded = isIncluded
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Error {
      let p = isIncluded
      upstream.receive(subscriber: _OperatorSubscription<Output, Upstream.Failure, S>(
        subscriber,
        value: { v, op in
          do { return try p(v) ? op.emit(v) : .max(1) } catch { op.finish(.failure(error)); return .none }
        },
        completion: { c, op in op.finish(c._erased) }))
    }
  }

  public struct TryCompactMap<Upstream: Publisher, Output>: Publisher {
    public typealias Failure = Error
    public let upstream: Upstream
    public let transform: (Upstream.Output) throws -> Output?
    public init(upstream: Upstream, transform: @escaping (Upstream.Output) throws -> Output?) {
      self.upstream = upstream
      self.transform = transform
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Error {
      let t = transform
      upstream.receive(subscriber: _OperatorSubscription<Upstream.Output, Upstream.Failure, S>(
        subscriber,
        value: { v, op in
          do { return try t(v).map { op.emit($0) } ?? .max(1) } catch { op.finish(.failure(error)); return .none }
        },
        completion: { c, op in op.finish(c._erased) }))
    }
  }

  public struct TryDropWhile<Upstream: Publisher>: Publisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Error
    public let upstream: Upstream
    public let predicate: (Upstream.Output) throws -> Bool
    public init(upstream: Upstream, predicate: @escaping (Upstream.Output) throws -> Bool) {
      self.upstream = upstream
      self.predicate = predicate
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Error {
      let p = predicate
      var dropping = true
      upstream.receive(subscriber: _OperatorSubscription<Output, Upstream.Failure, S>(
        subscriber,
        value: { v, op in
          if dropping {
            do { dropping = try p(v) } catch { op.finish(.failure(error)); return .none }
            if dropping { return .max(1) }
          }
          return op.emit(v)
        },
        completion: { c, op in op.finish(c._erased) }))
    }
  }

  public struct TryPrefixWhile<Upstream: Publisher>: Publisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Error
    public let upstream: Upstream
    public let predicate: (Upstream.Output) throws -> Bool
    public init(upstream: Upstream, predicate: @escaping (Upstream.Output) throws -> Bool) {
      self.upstream = upstream
      self.predicate = predicate
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Error {
      let p = predicate
      upstream.receive(subscriber: _OperatorSubscription<Output, Upstream.Failure, S>(
        subscriber,
        value: { v, op in
          do {
            if try p(v) { return op.emit(v) }
            op.finish(.finished)
          } catch { op.finish(.failure(error)) }
          return .none
        },
        completion: { c, op in op.finish(c._erased) }))
    }
  }

  public struct TryFirstWhere<Upstream: Publisher>: Publisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Error
    public let upstream: Upstream
    public let predicate: (Upstream.Output) throws -> Bool
    public init(upstream: Upstream, predicate: @escaping (Upstream.Output) throws -> Bool) {
      self.upstream = upstream
      self.predicate = predicate
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Error {
      let p = predicate
      upstream.receive(subscriber: _OperatorSubscription<Output, Upstream.Failure, S>(
        subscriber,
        value: { v, op in
          do {
            guard try p(v) else { return .max(1) }
            _ = op.emit(v)
            op.finish(.finished)
          } catch { op.finish(.failure(error)) }
          return .none
        },
        completion: { c, op in op.finish(c._erased) }))
    }
  }

  public struct TryLastWhere<Upstream: Publisher>: Publisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Error
    public let upstream: Upstream
    public let predicate: (Upstream.Output) throws -> Bool
    public init(upstream: Upstream, predicate: @escaping (Upstream.Output) throws -> Bool) {
      self.upstream = upstream
      self.predicate = predicate
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Error {
      let p = predicate
      var last: Output? = nil
      upstream.receive(subscriber: _OperatorSubscription<Output, Upstream.Failure, S>(
        subscriber,
        value: { v, op in
          do { if try p(v) { last = v } } catch { op.finish(.failure(error)) }
          return .max(1)
        },
        completion: { c, op in
          if case .finished = c, let v = last { _ = op.emit(v) }
          op.finish(c._erased)
        }))
    }
  }

  public struct LastWhere<Upstream: Publisher>: Publisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let predicate: (Upstream.Output) -> Bool
    public init(upstream: Upstream, predicate: @escaping (Upstream.Output) -> Bool) {
      self.upstream = upstream
      self.predicate = predicate
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
      let p = predicate
      var last: Output? = nil
      upstream.receive(subscriber: _OperatorSubscription<Output, Failure, S>(
        subscriber,
        value: { v, _ in
          if p(v) { last = v }
          return .max(1)
        },
        completion: { c, op in
          if case .finished = c, let v = last { _ = op.emit(v) }
          op.finish(c)
        }))
    }
  }

  public struct TryRemoveDuplicates<Upstream: Publisher>: Publisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Error
    public let upstream: Upstream
    public let predicate: (Upstream.Output, Upstream.Output) throws -> Bool
    public init(upstream: Upstream, predicate: @escaping (Upstream.Output, Upstream.Output) throws -> Bool) {
      self.upstream = upstream
      self.predicate = predicate
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Error {
      let p = predicate
      var previous: Output? = nil
      upstream.receive(subscriber: _OperatorSubscription<Output, Upstream.Failure, S>(
        subscriber,
        value: { v, op in
          do {
            if let prev = previous, try p(prev, v) { previous = v; return .max(1) }
          } catch { op.finish(.failure(error)); return .none }
          previous = v
          return op.emit(v)
        },
        completion: { c, op in op.finish(c._erased) }))
    }
  }

  public struct TryScan<Upstream: Publisher, Output>: Publisher {
    public typealias Failure = Error
    public let upstream: Upstream
    public let initialResult: Output
    public let nextPartialResult: (Output, Upstream.Output) throws -> Output
    public init(upstream: Upstream, initialResult: Output, nextPartialResult: @escaping (Output, Upstream.Output) throws -> Output) {
      self.upstream = upstream
      self.initialResult = initialResult
      self.nextPartialResult = nextPartialResult
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Error {
      let next = nextPartialResult
      var acc = initialResult
      upstream.receive(subscriber: _OperatorSubscription<Upstream.Output, Upstream.Failure, S>(
        subscriber,
        value: { v, op in
          do { acc = try next(acc, v) } catch { op.finish(.failure(error)); return .none }
          return op.emit(acc)
        },
        completion: { c, op in op.finish(c._erased) }))
    }
  }

  // MARK: - reductions: one value when upstream finishes (or sooner)
}

extension Publishers {
  /// On failure, the values of the publisher the handler gives (or the
  /// error it throws).
  public struct TryCatch<Upstream: Publisher, NewPublisher: Publisher>: Publisher where Upstream.Output == NewPublisher.Output {
    public typealias Output = Upstream.Output
    public typealias Failure = Error
    public let upstream: Upstream
    public let handler: (Upstream.Failure) throws -> NewPublisher
    public init(upstream: Upstream, handler: @escaping (Upstream.Failure) throws -> NewPublisher) {
      self.upstream = upstream
      self.handler = handler
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Error {
      let chain = _Chain<Output, Error, S>(subscriber)
      let h = handler
      subscriber.receive(subscription: chain)
      chain.attach(upstream) { c in
        switch c {
        case .finished: chain.finish(.finished)
        case .failure(let e):
          do { chain.attach(try h(e)) { chain.finish($0._erased) } } catch { chain.finish(.failure(error)) }
        }
      }
    }
  }
}
