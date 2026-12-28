// print, breakpoint and assertNoFailure, encode and decode.

extension Publishers {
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
}

/// How print names a publisher's subscription when not by its type.
protocol _PrintLabel { var _printLabel: String { get } }
