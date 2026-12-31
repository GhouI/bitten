// Operators that end in one value (reduce, count, min, max, contains,
// allSatisfy), and replaceEmpty.

extension Publishers {
  public struct Reduce<Upstream: Publisher, Output>: Publisher {
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let initial: Output
    public let nextPartialResult: (Output, Upstream.Output) -> Output
    public init(upstream: Upstream, initial: Output, nextPartialResult: @escaping (Output, Upstream.Output) -> Output) {
      self.upstream = upstream
      self.initial = initial
      self.nextPartialResult = nextPartialResult
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
      let next = nextPartialResult
      var acc = initial
      upstream.receive(subscriber: _OperatorSubscription<Upstream.Output, Failure, S>(
        subscriber,
        value: { v, _ in acc = next(acc, v); return .max(1) },
        completion: { c, op in
          if case .finished = c { _ = op.emit(acc) }
          op.finish(c)
        }))
    }
  }

  public struct TryReduce<Upstream: Publisher, Output>: Publisher {
    public typealias Failure = Error
    public let upstream: Upstream
    public let initial: Output
    public let nextPartialResult: (Output, Upstream.Output) throws -> Output
    public init(upstream: Upstream, initial: Output, nextPartialResult: @escaping (Output, Upstream.Output) throws -> Output) {
      self.upstream = upstream
      self.initial = initial
      self.nextPartialResult = nextPartialResult
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Error {
      let next = nextPartialResult
      var acc = initial
      upstream.receive(subscriber: _OperatorSubscription<Upstream.Output, Upstream.Failure, S>(
        subscriber,
        value: { v, op in
          do { acc = try next(acc, v) } catch { op.finish(.failure(error)) }
          return .max(1)
        },
        completion: { c, op in
          if case .finished = c { _ = op.emit(acc) }
          op.finish(c._erased)
        }))
    }
  }

  public struct Count<Upstream: Publisher>: Publisher {
    public typealias Output = Int
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public init(upstream: Upstream) { self.upstream = upstream }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Int, S.Failure == Failure {
      var n = 0
      upstream.receive(subscriber: _OperatorSubscription<Upstream.Output, Failure, S>(
        subscriber,
        value: { _, _ in n += 1; return .max(1) },
        completion: { c, op in
          if case .finished = c { _ = op.emit(n) }
          op.finish(c)
        }))
    }
  }

  /// min and max: the value no other comes before (by the ordering).
  public struct Comparison<Upstream: Publisher>: Publisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let areInIncreasingOrder: (Upstream.Output, Upstream.Output) -> Bool
    public init(upstream: Upstream, areInIncreasingOrder: @escaping (Upstream.Output, Upstream.Output) -> Bool) {
      self.upstream = upstream
      self.areInIncreasingOrder = areInIncreasingOrder
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
      let before = areInIncreasingOrder
      var best: Output? = nil
      upstream.receive(subscriber: _OperatorSubscription<Output, Failure, S>(
        subscriber,
        value: { v, _ in
          if let b = best { if before(b, v) { best = v } } else { best = v }
          return .max(1)
        },
        completion: { c, op in
          if case .finished = c, let b = best { _ = op.emit(b) }
          op.finish(c)
        }))
    }
  }

  public struct TryComparison<Upstream: Publisher>: Publisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Error
    public let upstream: Upstream
    public let areInIncreasingOrder: (Upstream.Output, Upstream.Output) throws -> Bool
    public init(upstream: Upstream, areInIncreasingOrder: @escaping (Upstream.Output, Upstream.Output) throws -> Bool) {
      self.upstream = upstream
      self.areInIncreasingOrder = areInIncreasingOrder
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Error {
      let before = areInIncreasingOrder
      var best: Output? = nil
      upstream.receive(subscriber: _OperatorSubscription<Output, Upstream.Failure, S>(
        subscriber,
        value: { v, op in
          do {
            if let b = best { if try before(b, v) { best = v } } else { best = v }
          } catch { op.finish(.failure(error)) }
          return .max(1)
        },
        completion: { c, op in
          if case .finished = c, let b = best { _ = op.emit(b) }
          op.finish(c._erased)
        }))
    }
  }

  public struct ContainsWhere<Upstream: Publisher>: Publisher {
    public typealias Output = Bool
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let predicate: (Upstream.Output) -> Bool
    public init(upstream: Upstream, predicate: @escaping (Upstream.Output) -> Bool) {
      self.upstream = upstream
      self.predicate = predicate
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Bool, S.Failure == Failure {
      let p = predicate
      upstream.receive(subscriber: _OperatorSubscription<Upstream.Output, Failure, S>(
        subscriber,
        value: { v, op in
          guard p(v) else { return .max(1) }
          _ = op.emit(true)
          op.finish(.finished)
          return .none
        },
        completion: { c, op in
          if case .finished = c { _ = op.emit(false) }
          op.finish(c)
        }))
    }
  }

  public struct Contains<Upstream: Publisher>: Publisher where Upstream.Output: Equatable {
    public typealias Output = Bool
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let output: Upstream.Output
    public init(upstream: Upstream, output: Upstream.Output) {
      self.upstream = upstream
      self.output = output
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Bool, S.Failure == Failure {
      let wanted = output
      ContainsWhere(upstream: upstream, predicate: { $0 == wanted }).receive(subscriber: subscriber)
    }
  }

  public struct TryContainsWhere<Upstream: Publisher>: Publisher {
    public typealias Output = Bool
    public typealias Failure = Error
    public let upstream: Upstream
    public let predicate: (Upstream.Output) throws -> Bool
    public init(upstream: Upstream, predicate: @escaping (Upstream.Output) throws -> Bool) {
      self.upstream = upstream
      self.predicate = predicate
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Bool, S.Failure == Error {
      let p = predicate
      upstream.receive(subscriber: _OperatorSubscription<Upstream.Output, Upstream.Failure, S>(
        subscriber,
        value: { v, op in
          do {
            guard try p(v) else { return .max(1) }
            _ = op.emit(true)
            op.finish(.finished)
          } catch { op.finish(.failure(error)) }
          return .none
        },
        completion: { c, op in
          if case .finished = c { _ = op.emit(false) }
          op.finish(c._erased)
        }))
    }
  }

  public struct AllSatisfy<Upstream: Publisher>: Publisher {
    public typealias Output = Bool
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let predicate: (Upstream.Output) -> Bool
    public init(upstream: Upstream, predicate: @escaping (Upstream.Output) -> Bool) {
      self.upstream = upstream
      self.predicate = predicate
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Bool, S.Failure == Failure {
      let p = predicate
      upstream.receive(subscriber: _OperatorSubscription<Upstream.Output, Failure, S>(
        subscriber,
        value: { v, op in
          if p(v) { return .max(1) }
          _ = op.emit(false)
          op.finish(.finished)
          return .none
        },
        completion: { c, op in
          if case .finished = c { _ = op.emit(true) }
          op.finish(c)
        }))
    }
  }

  public struct TryAllSatisfy<Upstream: Publisher>: Publisher {
    public typealias Output = Bool
    public typealias Failure = Error
    public let upstream: Upstream
    public let predicate: (Upstream.Output) throws -> Bool
    public init(upstream: Upstream, predicate: @escaping (Upstream.Output) throws -> Bool) {
      self.upstream = upstream
      self.predicate = predicate
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Bool, S.Failure == Error {
      let p = predicate
      upstream.receive(subscriber: _OperatorSubscription<Upstream.Output, Upstream.Failure, S>(
        subscriber,
        value: { v, op in
          do {
            if try p(v) { return .max(1) }
            _ = op.emit(false)
            op.finish(.finished)
          } catch { op.finish(.failure(error)) }
          return .none
        },
        completion: { c, op in
          if case .finished = c { _ = op.emit(true) }
          op.finish(c._erased)
        }))
    }
  }

  public struct ReplaceEmpty<Upstream: Publisher>: Publisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let output: Upstream.Output
    public init(upstream: Upstream, output: Output) {
      self.upstream = upstream
      self.output = output
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
      let fallback = output
      var any = false
      upstream.receive(subscriber: _OperatorSubscription<Output, Failure, S>(
        subscriber,
        value: { v, op in any = true; return op.emit(v) },
        completion: { c, op in
          if case .finished = c, !any { _ = op.emit(fallback) }
          op.finish(c)
        }))
    }
  }

  // MARK: - passing through, with side effects
}

// Equal when their parts are.
extension Publishers.Count: Equatable where Upstream: Equatable {}
extension Publishers.Contains: Equatable where Upstream: Equatable {}
extension Publishers.ReplaceEmpty: Equatable where Upstream: Equatable, Upstream.Output: Equatable {}
