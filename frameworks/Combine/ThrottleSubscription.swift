// Serialize throttle inputs, timer ticks and terminal delivery on the supplied
// scheduler, even when upstream uses another queue or the scheduler is concurrent.
final class _ThrottleSubscription<Downstream: Subscriber, Context: Scheduler>: Subscriber, Subscription {
  typealias Input = Downstream.Input
  typealias Failure = Downstream.Failure
  private enum Event {
    case values(first: Input, trailing: Input?)
    case window
    case completion(Subscribers.Completion<Failure>)
  }

  private let mutex = _CombineMutex()
  private var downstream: Downstream?
  private var upstream: Subscription?
  private var events: [Event] = []
  private var draining = false
  private let scheduler: Context
  private let interval: Context.SchedulerTimeType.Stride
  private let latest: Bool

  // These are touched only by the active drain.
  private var windowOpen = false
  private var held: Input?

  init(_ downstream: Downstream, scheduler: Context, interval: Context.SchedulerTimeType.Stride, latest: Bool) {
    self.downstream = downstream
    self.scheduler = scheduler
    self.interval = interval
    self.latest = latest
  }

  func receive(subscription: Subscription) {
    let subscriber = mutex.withLock { () -> Downstream? in
      guard let downstream, upstream == nil else { return nil }
      upstream = subscription
      return downstream
    }
    if let subscriber { subscriber.receive(subscription: self) }
    else { subscription.cancel() }
  }

  func request(_ demand: Subscribers.Demand) {
    let subscription = mutex.withLock { upstream }
    subscription?.request(demand)
  }

  func cancel() {
    // Keep removed objects alive past the lock so their deinits cannot reenter it.
    let removed = mutex.withLock { () -> (Subscription?, Downstream?, [Event]) in
      let removed = (upstream, downstream, events)
      upstream = nil
      downstream = nil
      events = []
      return removed
    }
    removed.0?.cancel()
    withExtendedLifetime(removed) {}
  }

  func receive(_ input: Input) -> Subscribers.Demand {
    enqueue(.values(first: input, trailing: nil))
    return .none
  }

  func receive(completion: Subscribers.Completion<Failure>) { enqueue(.completion(completion)) }

  private func enqueue(_ event: Event) {
    let (kick, replaced) = mutex.withLock { () -> (Bool, Event?) in
      guard downstream != nil else { return (false, nil) }
      // Between timer or completion events only the first and the selected
      // trailing value can affect delivery. A blocked scheduler need not
      // retain every value from a fast producer.
      if case .values(let value, _) = event,
         case .values(let first, let trailing)? = events.last {
        if latest || trailing == nil {
          let old = events.removeLast()
          events.append(.values(first: first, trailing: value))
          return (false, old)
        }
        return (false, nil)
      }
      events.append(event)
      if draining { return (false, nil) }
      draining = true
      return (true, nil)
    }
    withExtendedLifetime(replaced) {}
    // Schedule outside the mutex: a scheduler may execute inline.
    if kick { scheduler.schedule(options: nil) { self.drain() } }
  }

  private func arm() {
    scheduler.schedule(after: scheduler.now.advanced(by: interval), tolerance: scheduler.minimumTolerance,
                       options: nil) { [weak self] in self?.enqueue(.window) }
  }

  private func emit(_ value: Input) {
    if let subscriber = mutex.withLock({ downstream }) {
      _ = subscriber.receive(value)
    }
  }

  private func accept(_ value: Input) {
    if !windowOpen {
      windowOpen = true
      arm()
      emit(value)
    } else if latest || held == nil {
      held = value
    }
  }

  private func drain() {
    while true {
      let batch = mutex.withLock { () -> [Event] in
        if events.isEmpty { draining = false; return [] }
        let batch = events
        events = []
        return batch
      }
      if batch.isEmpty { return }
      for event in batch {
        guard mutex.withLock({ downstream != nil }) else { held = nil; break }
        switch event {
        case .values(let first, let trailing):
          accept(first)
          if let trailing { accept(trailing) }
        case .window:
          if let value = held {
            held = nil
            arm()
            emit(value)
          } else {
            windowOpen = false
          }
        case .completion(let completion):
          if let value = held { held = nil; emit(value) }
          let removed = mutex.withLock { () -> (Subscription?, Downstream?) in
            let removed = (upstream, downstream)
            upstream = nil
            downstream = nil
            return removed
          }
          removed.1?.receive(completion: completion)
          withExtendedLifetime(removed) {}
        }
      }
    }
  }
}
