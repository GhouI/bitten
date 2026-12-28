// Record: a publisher that plays back values.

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
