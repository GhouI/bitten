// The rest of Combine's operators: the throwing variants (tryMap, tryFilter,
// tryScan...), reductions (reduce, count, min, max, contains, allSatisfy),
// append and prepend, replaceEmpty, retry, timeout, subscribe(on:),
// measureInterval, buffer, multicast and makeConnectable, print, breakpoint,
// assertNoFailure, encode and decode, Record, and `values` as an async
// sequence. Values pass on as Combine documents for each.
import Dispatch

public protocol TopLevelEncoder<Output> {
  associatedtype Output
  func encode<T: Encodable>(_ value: T) throws -> Output
}
public protocol TopLevelDecoder<Input> {
  associatedtype Input
  func decode<T: Decodable>(_ type: T.Type, from: Input) throws -> T
}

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

  /// Logs each event to standard output: "prefix: receive value: (1)".
  public struct Print<Upstream: Publisher>: Publisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Upstream.Failure
    public let prefix: String
    public let upstream: Upstream
    public let stream: TextOutputStream?
    public init(upstream: Upstream, prefix: String, to stream: TextOutputStream? = nil) {
      self.upstream = upstream
      self.prefix = prefix
      self.stream = stream
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
      let lead = prefix.isEmpty ? "" : prefix + ": "
      // the subscription as Combine names it: the publisher ("Just"), or a
      // sequence's elements ("[1, 2, 3]")
      let label = (upstream as? _PrintLabel)?._printLabel ?? {
        let name = String(describing: Upstream.self)
        return String(name.prefix { $0 != "<" })
      }()
      var out = stream
      func log(_ s: String) {
        if out != nil { out!.write(lead + s + "\n") } else { Swift.print(lead + s) }
      }
      upstream
        .handleEvents(receiveSubscription: { _ in log("receive subscription: (\(label))") },
                      receiveOutput: { v in log("receive value: (\(v))") },
                      receiveCompletion: { c in
                        switch c {
                        case .finished: log("receive finished")
                        case .failure(let e): log("receive error: (\(e))")
                        }
                      },
                      receiveCancel: { log("receive cancel") },
                      receiveRequest: { d in log(d == .unlimited ? "request unlimited" : "request max: (\(d.max ?? 0))") })
        .receive(subscriber: subscriber)
    }
  }

  /// Stops in a debugger when a closure says so; here (no debugger to stop
  /// in) values pass through.
  public struct Breakpoint<Upstream: Publisher>: Publisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let receiveSubscription: ((Subscription) -> Bool)?
    public let receiveOutput: ((Upstream.Output) -> Bool)?
    public let receiveCompletion: ((Subscribers.Completion<Failure>) -> Bool)?
    public init(upstream: Upstream, receiveSubscription: ((Subscription) -> Bool)? = nil,
                receiveOutput: ((Upstream.Output) -> Bool)? = nil,
                receiveCompletion: ((Subscribers.Completion<Publishers.Breakpoint<Upstream>.Failure>) -> Bool)? = nil) {
      self.upstream = upstream
      self.receiveSubscription = receiveSubscription
      self.receiveOutput = receiveOutput
      self.receiveCompletion = receiveCompletion
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
      let a = receiveSubscription, b = receiveOutput, c = receiveCompletion
      upstream
        .handleEvents(receiveSubscription: { _ = a?($0) }, receiveOutput: { _ = b?($0) }, receiveCompletion: { _ = c?($0) })
        .receive(subscriber: subscriber)
    }
  }

  public struct AssertNoFailure<Upstream: Publisher>: Publisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Never
    public let upstream: Upstream
    public let prefix: String
    public let file: StaticString
    public let line: UInt
    public init(upstream: Upstream, prefix: String, file: StaticString, line: UInt) {
      self.upstream = upstream
      self.prefix = prefix
      self.file = file
      self.line = line
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Never {
      let lead = prefix, f = file, l = line
      upstream.receive(subscriber: _OperatorSubscription<Output, Upstream.Failure, S>(
        subscriber,
        value: { v, op in op.emit(v) },
        completion: { c, op in
          if case .failure(let e) = c { fatalError("\(lead.isEmpty ? "" : lead + ": ")\(e)", file: f, line: l) }
          op.finish(.finished)
        }))
    }
  }

  // MARK: - coding

  public struct Encode<Upstream: Publisher, Coder: TopLevelEncoder>: Publisher where Upstream.Output: Encodable {
    public typealias Output = Coder.Output
    public typealias Failure = Error
    public let upstream: Upstream
    private let encoder: Coder
    public init(upstream: Upstream, encoder: Coder) {
      self.upstream = upstream
      self.encoder = encoder
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Error {
      let e = encoder
      TryMap(upstream: upstream, transform: { try e.encode($0) }).receive(subscriber: subscriber)
    }
  }

  public struct Decode<Upstream: Publisher, Output: Decodable, Coder: TopLevelDecoder>: Publisher
  where Upstream.Output == Coder.Input {
    public typealias Failure = Error
    public let upstream: Upstream
    private let decoder: Coder
    public init(upstream: Upstream, decoder: Coder) {
      self.upstream = upstream
      self.decoder = decoder
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Error {
      let d = decoder
      TryMap(upstream: upstream, transform: { try d.decode(Output.self, from: $0) }).receive(subscriber: subscriber)
    }
  }

  // MARK: - sequencing and resubscribing

  /// The prefix's values, then the suffix's (subscribed when the prefix
  /// finishes).
  public struct Concatenate<Prefix: Publisher, Suffix: Publisher>: Publisher
  where Prefix.Output == Suffix.Output, Prefix.Failure == Suffix.Failure {
    public typealias Output = Suffix.Output
    public typealias Failure = Suffix.Failure
    public let prefix: Prefix
    public let suffix: Suffix
    public init(prefix: Prefix, suffix: Suffix) {
      self.prefix = prefix
      self.suffix = suffix
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
      let chain = _Chain<Output, Failure, S>(subscriber)
      let second = suffix
      chain.next = { chain.attach(second) }
      subscriber.receive(subscription: chain)
      chain.attach(prefix)
    }
  }

  /// On failure, subscribes to upstream again, up to `retries` times
  /// (nil: always).
  public struct Retry<Upstream: Publisher>: Publisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let retries: Int?
    public init(upstream: Upstream, retries: Int?) {
      self.upstream = upstream
      self.retries = retries
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
      let chain = _Chain<Output, Failure, S>(subscriber)
      let source = upstream
      var left = retries
      chain.onFailure = { _ in
        if let l = left {
          if l <= 0 { return false }
          left = l - 1
        }
        chain.attach(source)
        return true
      }
      subscriber.receive(subscription: chain)
      chain.attach(source)
    }
  }

  public struct Timeout<Upstream: Publisher, Context: Scheduler>: Publisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let interval: Context.SchedulerTimeType.Stride
    public let scheduler: Context
    public let options: Context.SchedulerOptions?
    public let customError: (() -> Upstream.Failure)?
    public init(upstream: Upstream, interval: Context.SchedulerTimeType.Stride, scheduler: Context,
                options: Context.SchedulerOptions?, customError: (() -> Publishers.Timeout<Upstream, Context>.Failure)?) {
      self.upstream = upstream
      self.interval = interval
      self.scheduler = scheduler
      self.options = options
      self.customError = customError
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
      let sched = scheduler, every = interval, opts = options, fail = customError
      let genLock = _CombineLock()
      var generation = 0
      func arm(_ op: _OperatorSubscription<Output, Failure, S>) {
        let mine: Int = genLock.withLock {
          generation += 1
          return generation
        }
        sched.schedule(after: sched.now.advanced(by: every), tolerance: sched.minimumTolerance, options: opts) { [weak op] in
          let current = genLock.withLock { generation }
          guard let op, mine == current, op.isActive else { return }
          op.finish(fail.map { .failure($0()) } ?? .finished)
        }
      }
      let sub = _OperatorSubscription<Output, Failure, S>(
        subscriber,
        value: { v, op in
          arm(op)
          return op.emit(v)
        },
        completion: { c, op in
          genLock.withLock { generation += 1 }
          op.finish(c)
        })
      upstream.receive(subscriber: sub)
      arm(sub)
    }
  }

  /// Subscribes, requests and cancels upstream on the scheduler.
  public struct SubscribeOn<Upstream: Publisher, Context: Scheduler>: Publisher {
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
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
      let source = upstream, sched = scheduler, opts = options
      let inner = _SubscribeOnSubscriber(downstream: subscriber, scheduler: sched, options: opts)
      sched.schedule(options: opts) { source.receive(subscriber: inner) }
    }
  }

  /// The time between values (the first: since subscribing).
  public struct MeasureInterval<Upstream: Publisher, Context: Scheduler>: Publisher {
    public typealias Output = Context.SchedulerTimeType.Stride
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let scheduler: Context
    public init(upstream: Upstream, scheduler: Context) {
      self.upstream = upstream
      self.scheduler = scheduler
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
      let sched = scheduler
      var last = sched.now
      upstream.receive(subscriber: _OperatorSubscription<Upstream.Output, Failure, S>(
        subscriber,
        value: { _, op in
          let now = sched.now
          defer { last = now }
          return op.emit(last.distance(to: now))
        },
        completion: { c, op in op.finish(c) }))
    }
  }

  public enum PrefetchStrategy: Equatable, Hashable, Sendable {
    case keepFull
    case byRequest
  }
  public enum BufferingStrategy<Failure: Error> {
    case dropNewest
    case dropOldest
    case customError(() -> Failure)
  }

  /// Holds values the downstream has not asked for yet, up to `size`.
  public struct Buffer<Upstream: Publisher>: Publisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let size: Int
    public let prefetch: Publishers.PrefetchStrategy
    public let whenFull: Publishers.BufferingStrategy<Upstream.Failure>
    public init(upstream: Upstream, size: Int, prefetch: Publishers.PrefetchStrategy,
                whenFull: Publishers.BufferingStrategy<Publishers.Buffer<Upstream>.Failure>) {
      self.upstream = upstream
      self.size = size
      self.prefetch = prefetch
      self.whenFull = whenFull
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
      let buffer = _BufferSubscription<Output, Failure, S>(subscriber, size: size, whenFull: whenFull,
                                                            prefetchAll: prefetch == .keepFull)
      upstream.receive(subscriber: buffer)
    }
  }

  /// Shares one subscription to upstream through a subject, once connected.
  public final class Multicast<Upstream: Publisher, SubjectType: Subject>: ConnectablePublisher
  where Upstream.Failure == SubjectType.Failure, Upstream.Output == SubjectType.Output {
    public typealias Output = Upstream.Output
    public typealias Failure = Upstream.Failure
    public let upstream: Upstream
    public let createSubject: () -> SubjectType
    private lazy var subject: SubjectType = createSubject()
    public init(upstream: Upstream, createSubject: @escaping () -> SubjectType) {
      self.upstream = upstream
      self.createSubject = createSubject
    }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
      subject.receive(subscriber: subscriber)
    }
    public func connect() -> Cancellable {
      let s = subject
      return upstream.sink(receiveCompletion: { s.send(completion: $0) }, receiveValue: { s.send($0) })
    }
  }

  public struct MakeConnectable<Upstream: Publisher>: ConnectablePublisher {
    public typealias Output = Upstream.Output
    public typealias Failure = Upstream.Failure
    private let inner: Multicast<Upstream, PassthroughSubject<Upstream.Output, Upstream.Failure>>
    public init(upstream: Upstream) { inner = Multicast(upstream: upstream, createSubject: { PassthroughSubject() }) }
    public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
      inner.receive(subscriber: subscriber)
    }
    public func connect() -> Cancellable { return inner.connect() }
  }
}

/// How print names a publisher's subscription when not by its type.
protocol _PrintLabel { var _printLabel: String { get } }
extension Publishers.Sequence: _PrintLabel { var _printLabel: String { return "\(Array(sequence))" } }

// MARK: - subscriptions the operators above share

/// One downstream fed by upstreams in turn (concatenation, retries): the
/// downstream's outstanding demand is asked of each new upstream.
final class _Chain<Output, Failure: Error, Downstream: Subscriber>: Subscription
where Downstream.Input == Output, Downstream.Failure == Failure {
  private var downstream: Downstream?
  private var current: Subscription?
  private var demand: Subscribers.Demand = .none
  /// what to subscribe when an upstream finishes (nil: finish)
  var next: (() -> Void)?
  /// whether to go on after a failure (it subscribes again itself)
  var onFailure: ((Failure) -> Bool)?
  init(_ downstream: Downstream) { self.downstream = downstream }

  func attach<P: Publisher>(_ p: P) where P.Output == Output, P.Failure == Failure {
    guard downstream != nil else { return }
    p.receive(subscriber: _Link(self))
  }
  fileprivate func linked(_ s: Subscription) {
    guard downstream != nil else { return s.cancel() }
    current = s
    if demand > .none { s.request(demand) }
  }
  fileprivate func value(_ v: Output) -> Subscribers.Demand {
    guard let d = downstream else { return .none }
    if demand != .unlimited, demand > .none { demand -= 1 }
    let more = d.receive(v)
    demand += more
    return more
  }
  fileprivate func completed(_ c: Subscribers.Completion<Failure>) {
    current = nil
    switch c {
    case .finished:
      if let n = next { next = nil; return n() }
    case .failure(let e):
      if let retry = onFailure, retry(e) { return }
    }
    let d = downstream
    downstream = nil
    next = nil
    onFailure = nil
    d?.receive(completion: c)
  }
  func request(_ d: Subscribers.Demand) {
    demand += d
    current?.request(d)
  }
  func cancel() {
    downstream = nil
    next = nil
    onFailure = nil
    let c = current
    current = nil
    c?.cancel()
  }

  private final class _Link: Subscriber {
    typealias Input = Output
    let chain: _Chain
    init(_ chain: _Chain) { self.chain = chain }
    func receive(subscription: Subscription) { chain.linked(subscription) }
    func receive(_ input: Output) -> Subscribers.Demand { return chain.value(input) }
    func receive(completion: Subscribers.Completion<Failure>) { chain.completed(completion) }
  }
}

/// SubscribeOn's forwarding subscriber/subscription: schedules request and cancel on the scheduler.
private final class _SubscribeOnSubscription<Context: Scheduler>: Subscription {
  private let lock = _CombineLock()
  private var inner: Subscription?
  let scheduler: Context
  let options: Context.SchedulerOptions?
  init(inner: Subscription, scheduler: Context, options: Context.SchedulerOptions?) {
    self.inner = inner
    self.scheduler = scheduler
    self.options = options
  }
  func request(_ demand: Subscribers.Demand) {
    let sub = lock.withLock { inner }
    guard let sub else { return }
    scheduler.schedule(options: options) { sub.request(demand) }
  }
  func cancel() {
    let sub: Subscription? = lock.withLock {
      let s = inner
      inner = nil
      return s
    }
    guard let sub else { return }
    scheduler.schedule(options: options) { sub.cancel() }
  }
}

private final class _SubscribeOnSubscriber<Downstream: Subscriber, Context: Scheduler>: Subscriber {
  typealias Input = Downstream.Input
  typealias Failure = Downstream.Failure
  let downstream: Downstream
  let scheduler: Context
  let options: Context.SchedulerOptions?
  init(downstream: Downstream, scheduler: Context, options: Context.SchedulerOptions?) {
    self.downstream = downstream
    self.scheduler = scheduler
    self.options = options
  }
  func receive(subscription: Subscription) {
    downstream.receive(subscription: _SubscribeOnSubscription(inner: subscription, scheduler: scheduler, options: options))
  }
  func receive(_ input: Input) -> Subscribers.Demand { return downstream.receive(input) }
  func receive(completion: Subscribers.Completion<Failure>) { downstream.receive(completion: completion) }
}

/// Buffer's subscription: values beyond the downstream's demand wait here.
final class _BufferSubscription<Output, Failure: Error, Downstream: Subscriber>: Subscriber, Subscription
where Downstream.Input == Output, Downstream.Failure == Failure {
  typealias Input = Output
  private let lock = _CombineLock()
  private var downstream: Downstream?
  private var upstream: Subscription?
  private var held: [Output] = []
  private var demand: Subscribers.Demand = .none
  private var ended: Subscribers.Completion<Failure>?
  let size: Int
  let whenFull: Publishers.BufferingStrategy<Failure>
  let prefetchAll: Bool
  init(_ d: Downstream, size: Int, whenFull: Publishers.BufferingStrategy<Failure>, prefetchAll: Bool) {
    downstream = d
    self.size = size
    self.whenFull = whenFull
    self.prefetchAll = prefetchAll
  }
  func receive(subscription: Subscription) {
    let d: Downstream? = lock.withLock {
      guard downstream != nil, upstream == nil else { return nil }
      upstream = subscription
      return downstream
    }
    guard let d else { subscription.cancel(); return }
    d.receive(subscription: self)
    if prefetchAll && size > 0 { subscription.request(.max(size)) }
  }
  private enum ReceiveAction { case emit(Downstream), buffered, drop, fail(Downstream, Subscription?, Failure), none }
  private enum DrainStep { case item(Downstream, Output), finish(Downstream, Subscribers.Completion<Failure>), stop }

  func receive(_ input: Output) -> Subscribers.Demand {
    let action: ReceiveAction = lock.withLock {
      guard let d = downstream else { return .none }
      if demand > .none && held.isEmpty {
        if demand != .unlimited { demand -= 1 }
        return .emit(d)
      }
      if size <= 0 || held.count >= size {
        switch whenFull {
        case .dropNewest: return .drop
        case .dropOldest:
          if size <= 0 { return .drop }
          if !held.isEmpty { held.removeFirst() }
        case .customError(let make):
          let u = upstream
          upstream = nil
          downstream = nil
          held = []
          return .fail(d, u, make())
        }
      }
      held.append(input)
      return .buffered
    }
    switch action {
    case .emit(let d):
      let more = d.receive(input)
      lock.withLock { demand += more }
      return prefetchAll ? .max(1) : .none
    case .buffered, .drop:
      return prefetchAll ? .max(1) : .none
    case .fail(let d, let u, let err):
      u?.cancel()
      d.receive(completion: .failure(err))
      return .none
    case .none:
      return .none
    }
  }
  func receive(completion: Subscribers.Completion<Failure>) {
    lock.withLock { ended = completion }
    drain()
  }
  func request(_ d: Subscribers.Demand) {
    let u: Subscription? = lock.withLock {
      demand += d
      return prefetchAll ? nil : upstream
    }
    u?.request(d)
    drain()
  }
  func cancel() {
    let u: Subscription? = lock.withLock {
      downstream = nil
      let prev = upstream
      upstream = nil
      held = []
      return prev
    }
    u?.cancel()
  }
  private func drain() {
    while true {
      let step: DrainStep = lock.withLock {
        guard let d = downstream else { return .stop }
        if demand > .none && !held.isEmpty {
          if demand != .unlimited { demand -= 1 }
          return .item(d, held.removeFirst())
        }
        if held.isEmpty, let c = ended {
          downstream = nil
          upstream = nil
          return .finish(d, c)
        }
        return .stop
      }
      switch step {
      case .item(let d, let v):
        let more = d.receive(v)
        lock.withLock { demand += more }
      case .finish(let d, let c):
        d.receive(completion: c)
        return
      case .stop:
        return
      }
    }
  }
}

// MARK: - operator methods

extension Publisher {
  public func tryMap<T>(_ transform: @escaping (Output) throws -> T) -> Publishers.TryMap<Self, T> {
    return Publishers.TryMap(upstream: self, transform: transform)
  }
  public func tryFilter(_ isIncluded: @escaping (Output) throws -> Bool) -> Publishers.TryFilter<Self> {
    return Publishers.TryFilter(upstream: self, isIncluded: isIncluded)
  }
  public func tryCompactMap<T>(_ transform: @escaping (Output) throws -> T?) -> Publishers.TryCompactMap<Self, T> {
    return Publishers.TryCompactMap(upstream: self, transform: transform)
  }
  public func tryDrop(while predicate: @escaping (Output) throws -> Bool) -> Publishers.TryDropWhile<Self> {
    return Publishers.TryDropWhile(upstream: self, predicate: predicate)
  }
  public func tryPrefix(while predicate: @escaping (Output) throws -> Bool) -> Publishers.TryPrefixWhile<Self> {
    return Publishers.TryPrefixWhile(upstream: self, predicate: predicate)
  }
  public func tryFirst(where predicate: @escaping (Output) throws -> Bool) -> Publishers.TryFirstWhere<Self> {
    return Publishers.TryFirstWhere(upstream: self, predicate: predicate)
  }
  public func last(where predicate: @escaping (Output) -> Bool) -> Publishers.LastWhere<Self> {
    return Publishers.LastWhere(upstream: self, predicate: predicate)
  }
  public func tryLast(where predicate: @escaping (Output) throws -> Bool) -> Publishers.TryLastWhere<Self> {
    return Publishers.TryLastWhere(upstream: self, predicate: predicate)
  }
  public func tryRemoveDuplicates(by predicate: @escaping (Output, Output) throws -> Bool) -> Publishers.TryRemoveDuplicates<Self> {
    return Publishers.TryRemoveDuplicates(upstream: self, predicate: predicate)
  }
  public func tryScan<T>(_ initialResult: T, _ nextPartialResult: @escaping (T, Output) throws -> T) -> Publishers.TryScan<Self, T> {
    return Publishers.TryScan(upstream: self, initialResult: initialResult, nextPartialResult: nextPartialResult)
  }
  public func reduce<T>(_ initialResult: T, _ nextPartialResult: @escaping (T, Output) -> T) -> Publishers.Reduce<Self, T> {
    return Publishers.Reduce(upstream: self, initial: initialResult, nextPartialResult: nextPartialResult)
  }
  public func tryReduce<T>(_ initialResult: T, _ nextPartialResult: @escaping (T, Output) throws -> T) -> Publishers.TryReduce<Self, T> {
    return Publishers.TryReduce(upstream: self, initial: initialResult, nextPartialResult: nextPartialResult)
  }
  public func count() -> Publishers.Count<Self> { return Publishers.Count(upstream: self) }
  public func min(by areInIncreasingOrder: @escaping (Output, Output) -> Bool) -> Publishers.Comparison<Self> {
    return Publishers.Comparison(upstream: self, areInIncreasingOrder: { a, b in areInIncreasingOrder(b, a) })
  }
  public func max(by areInIncreasingOrder: @escaping (Output, Output) -> Bool) -> Publishers.Comparison<Self> {
    return Publishers.Comparison(upstream: self, areInIncreasingOrder: areInIncreasingOrder)
  }
  public func tryMin(by areInIncreasingOrder: @escaping (Output, Output) throws -> Bool) -> Publishers.TryComparison<Self> {
    return Publishers.TryComparison(upstream: self, areInIncreasingOrder: { a, b in try areInIncreasingOrder(b, a) })
  }
  public func tryMax(by areInIncreasingOrder: @escaping (Output, Output) throws -> Bool) -> Publishers.TryComparison<Self> {
    return Publishers.TryComparison(upstream: self, areInIncreasingOrder: areInIncreasingOrder)
  }
  public func contains(where predicate: @escaping (Output) -> Bool) -> Publishers.ContainsWhere<Self> {
    return Publishers.ContainsWhere(upstream: self, predicate: predicate)
  }
  public func tryContains(where predicate: @escaping (Output) throws -> Bool) -> Publishers.TryContainsWhere<Self> {
    return Publishers.TryContainsWhere(upstream: self, predicate: predicate)
  }
  public func allSatisfy(_ predicate: @escaping (Output) -> Bool) -> Publishers.AllSatisfy<Self> {
    return Publishers.AllSatisfy(upstream: self, predicate: predicate)
  }
  public func tryAllSatisfy(_ predicate: @escaping (Output) throws -> Bool) -> Publishers.TryAllSatisfy<Self> {
    return Publishers.TryAllSatisfy(upstream: self, predicate: predicate)
  }
  public func replaceEmpty(with output: Output) -> Publishers.ReplaceEmpty<Self> {
    return Publishers.ReplaceEmpty(upstream: self, output: output)
  }
  public func print(_ prefix: String = "", to stream: TextOutputStream? = nil) -> Publishers.Print<Self> {
    return Publishers.Print(upstream: self, prefix: prefix, to: stream)
  }
  public func breakpoint(receiveSubscription: ((Subscription) -> Bool)? = nil, receiveOutput: ((Output) -> Bool)? = nil,
                         receiveCompletion: ((Subscribers.Completion<Failure>) -> Bool)? = nil) -> Publishers.Breakpoint<Self> {
    return Publishers.Breakpoint(upstream: self, receiveSubscription: receiveSubscription, receiveOutput: receiveOutput,
                                 receiveCompletion: receiveCompletion)
  }
  public func breakpointOnError() -> Publishers.Breakpoint<Self> {
    return breakpoint(receiveCompletion: { if case .failure = $0 { return true }; return false })
  }
  public func assertNoFailure(_ prefix: String = "", file: StaticString = #file, line: UInt = #line)
    -> Publishers.AssertNoFailure<Self> {
    return Publishers.AssertNoFailure(upstream: self, prefix: prefix, file: file, line: line)
  }
  public func decode<Item: Decodable, Coder: TopLevelDecoder>(type: Item.Type, decoder: Coder)
    -> Publishers.Decode<Self, Item, Coder> where Output == Coder.Input {
    return Publishers.Decode(upstream: self, decoder: decoder)
  }
  public func append<P: Publisher>(_ publisher: P) -> Publishers.Concatenate<Self, P>
  where Output == P.Output, Failure == P.Failure {
    return Publishers.Concatenate(prefix: self, suffix: publisher)
  }
  public func prepend<P: Publisher>(_ publisher: P) -> Publishers.Concatenate<P, Self>
  where Output == P.Output, Failure == P.Failure {
    return Publishers.Concatenate(prefix: publisher, suffix: self)
  }
  public func append(_ elements: Output...) -> Publishers.Concatenate<Self, Publishers.Sequence<[Output], Failure>> {
    return append(Publishers.Sequence(sequence: elements))
  }
  public func prepend(_ elements: Output...) -> Publishers.Concatenate<Publishers.Sequence<[Output], Failure>, Self> {
    return prepend(Publishers.Sequence(sequence: elements))
  }
  public func append<S: Swift.Sequence>(_ elements: S) -> Publishers.Concatenate<Self, Publishers.Sequence<S, Failure>>
  where Output == S.Element {
    return append(Publishers.Sequence(sequence: elements))
  }
  public func prepend<S: Swift.Sequence>(_ elements: S) -> Publishers.Concatenate<Publishers.Sequence<S, Failure>, Self>
  where Output == S.Element {
    return prepend(Publishers.Sequence(sequence: elements))
  }
  public func retry(_ retries: Int) -> Publishers.Retry<Self> { return Publishers.Retry(upstream: self, retries: retries) }
  public func timeout<S: Scheduler>(_ interval: S.SchedulerTimeType.Stride, scheduler: S, options: S.SchedulerOptions? = nil,
                                    customError: (() -> Failure)? = nil) -> Publishers.Timeout<Self, S> {
    return Publishers.Timeout(upstream: self, interval: interval, scheduler: scheduler, options: options,
                              customError: customError)
  }
  public func subscribe<S: Scheduler>(on scheduler: S, options: S.SchedulerOptions? = nil) -> Publishers.SubscribeOn<Self, S> {
    return Publishers.SubscribeOn(upstream: self, scheduler: scheduler, options: options)
  }
  public func measureInterval<S: Scheduler>(using scheduler: S, options: S.SchedulerOptions? = nil)
    -> Publishers.MeasureInterval<Self, S> {
    return Publishers.MeasureInterval(upstream: self, scheduler: scheduler)
  }
  public func buffer(size: Int, prefetch: Publishers.PrefetchStrategy,
                     whenFull: Publishers.BufferingStrategy<Failure>) -> Publishers.Buffer<Self> {
    return Publishers.Buffer(upstream: self, size: size, prefetch: prefetch, whenFull: whenFull)
  }
  public func multicast<S: Subject>(_ createSubject: @escaping () -> S) -> Publishers.Multicast<Self, S>
  where Failure == S.Failure, Output == S.Output {
    return Publishers.Multicast(upstream: self, createSubject: createSubject)
  }
  public func multicast<S: Subject>(subject: S) -> Publishers.Multicast<Self, S> where Failure == S.Failure, Output == S.Output {
    return Publishers.Multicast(upstream: self, createSubject: { subject })
  }
  public func makeConnectable() -> Publishers.MakeConnectable<Self> where Failure == Never {
    return Publishers.MakeConnectable(upstream: self)
  }
  public func subscribe<S: Subject>(_ subject: S) -> AnyCancellable where Output == S.Output, Failure == S.Failure {
    return sink(receiveCompletion: { subject.send(completion: $0) }, receiveValue: { subject.send($0) })
  }
}

extension Publisher {
  /// Three and four at a time: the latest of each, once all have one.
  public func combineLatest<P: Publisher, Q: Publisher>(_ p: P, _ q: Q) -> AnyPublisher<(Output, P.Output, Q.Output), Failure>
  where P.Failure == Failure, Q.Failure == Failure {
    return combineLatest(p).combineLatest(q).map { ($0.0.0, $0.0.1, $0.1) }.eraseToAnyPublisher()
  }
  public func combineLatest<P: Publisher, Q: Publisher, T>(_ p: P, _ q: Q, _ transform: @escaping (Output, P.Output, Q.Output) -> T)
    -> AnyPublisher<T, Failure> where P.Failure == Failure, Q.Failure == Failure {
    return combineLatest(p, q).map { transform($0.0, $0.1, $0.2) }.eraseToAnyPublisher()
  }
  public func combineLatest<P: Publisher, Q: Publisher, R: Publisher>(_ p: P, _ q: Q, _ r: R)
    -> AnyPublisher<(Output, P.Output, Q.Output, R.Output), Failure>
  where P.Failure == Failure, Q.Failure == Failure, R.Failure == Failure {
    return combineLatest(p).combineLatest(q.combineLatest(r)).map { ($0.0.0, $0.0.1, $0.1.0, $0.1.1) }.eraseToAnyPublisher()
  }
  /// Three and four at a time: values paired by position.
  public func zip<P: Publisher, Q: Publisher>(_ p: P, _ q: Q) -> AnyPublisher<(Output, P.Output, Q.Output), Failure>
  where P.Failure == Failure, Q.Failure == Failure {
    return zip(p).zip(q).map { ($0.0.0, $0.0.1, $0.1) }.eraseToAnyPublisher()
  }
  public func zip<P: Publisher, Q: Publisher, T>(_ p: P, _ q: Q, _ transform: @escaping (Output, P.Output, Q.Output) -> T)
    -> AnyPublisher<T, Failure> where P.Failure == Failure, Q.Failure == Failure {
    return zip(p, q).map { transform($0.0, $0.1, $0.2) }.eraseToAnyPublisher()
  }
  public func zip<P: Publisher, Q: Publisher, R: Publisher>(_ p: P, _ q: Q, _ r: R)
    -> AnyPublisher<(Output, P.Output, Q.Output, R.Output), Failure>
  where P.Failure == Failure, Q.Failure == Failure, R.Failure == Failure {
    return zip(p).zip(q.zip(r)).map { ($0.0.0, $0.0.1, $0.1.0, $0.1.1) }.eraseToAnyPublisher()
  }
}

extension Publisher where Output: Encodable {
  public func encode<Coder: TopLevelEncoder>(encoder: Coder) -> Publishers.Encode<Self, Coder> {
    return Publishers.Encode(upstream: self, encoder: encoder)
  }
}

extension Publisher where Output: Equatable {
  public func contains(_ output: Output) -> Publishers.Contains<Self> { return Publishers.Contains(upstream: self, output: output) }
}

extension Publisher where Output: Comparable {
  public func min() -> Publishers.Comparison<Self> { return min(by: <) }
  public func max() -> Publishers.Comparison<Self> { return max(by: <) }
}

extension Publisher {
  public func tryCatch<P: Publisher>(_ handler: @escaping (Failure) throws -> P) -> Publishers.TryCatch<Self, P>
  where Output == P.Output {
    return Publishers.TryCatch(upstream: self, handler: handler)
  }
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
      let h = handler
      upstream
        .mapError { $0 as Error }
        .catch { (e: Error) -> AnyPublisher<Output, Error> in
          do { return try h(e as! Upstream.Failure).mapError { $0 as Error }.eraseToAnyPublisher() } catch {
            return Fail(error: error).eraseToAnyPublisher()
          }
        }
        .receive(subscriber: subscriber)
    }
  }
}

/// A publisher that replays recorded values and a completion.
public struct Record<Output, Failure: Error>: Publisher {
  public struct Recording {
    public private(set) var output: [Output] = []
    public private(set) var completion: Subscribers.Completion<Failure> = .finished
    private var done = false
    public init() {}
    public init(output: [Output], completion: Subscribers.Completion<Failure> = .finished) {
      self.output = output
      self.completion = completion
      done = true
    }
    public mutating func receive(_ input: Output) {
      precondition(!done, "Record received a value after its completion")
      output.append(input)
    }
    public mutating func receive(completion: Subscribers.Completion<Failure>) {
      precondition(!done, "Record received a second completion")
      self.completion = completion
      done = true
    }
  }
  public let recording: Recording
  public init(output: [Output], completion: Subscribers.Completion<Failure>) {
    recording = Recording(output: output, completion: completion)
  }
  public init(recording: Recording) { self.recording = recording }
  public init(record: (inout Recording) -> Void) {
    var r = Recording()
    record(&r)
    recording = r
  }
  public func receive<S: Subscriber>(subscriber: S) where S.Input == Output, S.Failure == Failure {
    let tail: AnyPublisher<Output, Failure>
    switch recording.completion {
    case .finished: tail = Empty<Output, Failure>().eraseToAnyPublisher()
    case .failure(let e): tail = Fail<Output, Failure>(error: e).eraseToAnyPublisher()
    }
    Publishers.Sequence<[Output], Failure>(sequence: recording.output).append(tail).receive(subscriber: subscriber)
  }
}

// MARK: - values as an async sequence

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
