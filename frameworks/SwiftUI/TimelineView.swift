// TimelineView and its schedules.

import Dispatch

public enum TimelineScheduleMode: Hashable, Sendable {
  case normal
  case lowFrequency
}

/// A sequence of dates to update at, in ascending order.
public protocol TimelineSchedule {
  typealias Mode = TimelineScheduleMode
  associatedtype Entries: Sequence where Entries.Element == Date
  func entries(from startDate: Date, mode: TimelineScheduleMode) -> Entries
}

public struct PeriodicTimelineSchedule: TimelineSchedule, Sendable {
  /// Every `interval` for ever, from the last at or before the date asked for.
  public struct Entries: Sequence, IteratorProtocol, Sendable {
    let start: Date, interval: TimeInterval
    var step: Double
    public mutating func next() -> Date? {
      defer { step += 1 }
      return start.addingTimeInterval(step * interval)
    }
    public typealias Element = Date
    public typealias Iterator = Entries
  }
  let start: Date, interval: TimeInterval
  public init(from startDate: Date, by interval: TimeInterval) {
    start = startDate
    self.interval = interval
  }
  public func entries(from startDate: Date, mode: TimelineScheduleMode) -> Entries {
    // (No faster than a display: a schedule without an interval would have
    // nothing but its first date.)
    let every = Swift.max(interval, 1.0 / 120)
    return Entries(start: start, interval: every, step: Swift.max(0, (startDate.timeIntervalSince(start) / every).rounded(.down)))
  }
}

public struct EveryMinuteTimelineSchedule: TimelineSchedule, Sendable {
  public struct Entries: Sequence, IteratorProtocol, Sendable {
    var minute: Double
    public mutating func next() -> Date? {
      defer { minute += 1 }
      return Date(timeIntervalSinceReferenceDate: minute * 60)
    }
    public typealias Element = Date
    public typealias Iterator = Entries
  }
  public init() {}
  public func entries(from startDate: Date, mode: TimelineScheduleMode) -> Entries {
    return Entries(minute: (startDate.timeIntervalSinceReferenceDate / 60).rounded(.down))
  }
}

public struct ExplicitTimelineSchedule<Entries: Sequence>: TimelineSchedule where Entries.Element == Date {
  let dates: Entries
  public init(_ dates: Entries) { self.dates = dates }
  public func entries(from startDate: Date, mode: TimelineScheduleMode) -> Entries { return dates }
}
extension ExplicitTimelineSchedule: Sendable where Entries: Sendable {}

public struct AnimationTimelineSchedule: TimelineSchedule, Sendable {
  public struct Entries: Sequence, IteratorProtocol, Sendable {
    var date: Date?
    let interval: Double?
    public mutating func next() -> Date? {
      defer { date = interval.flatMap { i in date?.addingTimeInterval(i) } }
      return date
    }
    public typealias Element = Date
    public typealias Iterator = Entries
  }
  let minimumInterval: Double?
  let paused: Bool
  public init(minimumInterval: Double? = nil, paused: Bool = false) {
    self.minimumInterval = minimumInterval
    self.paused = paused
  }
  public func entries(from start: Date, mode: TimelineScheduleMode) -> Entries {
    return Entries(date: start, interval: paused ? nil : Swift.max(minimumInterval ?? 1.0 / 30, 1.0 / 120))
  }
}

extension TimelineSchedule where Self == PeriodicTimelineSchedule {
  public static func periodic(from startDate: Date, by interval: TimeInterval) -> PeriodicTimelineSchedule {
    return .init(from: startDate, by: interval)
  }
}
extension TimelineSchedule where Self == EveryMinuteTimelineSchedule { public static var everyMinute: EveryMinuteTimelineSchedule { return .init() } }
extension TimelineSchedule where Self == AnimationTimelineSchedule {
  public static var animation: AnimationTimelineSchedule { return .init() }
  public static func animation(minimumInterval: Double? = nil, paused: Bool = false) -> AnimationTimelineSchedule {
    return .init(minimumInterval: minimumInterval, paused: paused)
  }
}
extension TimelineSchedule {
  public static func explicit<S: Sequence>(_ dates: S) -> ExplicitTimelineSchedule<S> where Self == ExplicitTimelineSchedule<S>, S.Element == Date {
    return .init(dates)
  }
}

public struct TimelineView<Schedule: TimelineSchedule, Content> {
  public struct Context {
    public let date: Date
    public enum Cadence: Comparable, Hashable, Sendable { case live, seconds, minutes }
    public let cadence: Cadence
    /// (For widgets, whose content isn't redrawn at each date.)
    public func invalidateTimelineContent() {}
  }
  let schedule: Schedule
  let content: (Context) -> Content
}
/// What the content of a timeline whose schedule isn't known is given.
public typealias TimelineViewDefaultContext = TimelineView<EveryMinuteTimelineSchedule, Never>.Context

extension TimelineView: View where Content: View {
  public typealias Body = Never
  public var body: Never { return fatalError("TimelineView has no body") }
  @_disfavoredOverload
  public init(_ schedule: Schedule, @ViewBuilder content: @escaping (Context) -> Content) {
    self.schedule = schedule
    self.content = content
  }
  public init(_ schedule: Schedule, @ViewBuilder content: @escaping (TimelineViewDefaultContext) -> Content) {
    self.schedule = schedule
    self.content = { content(TimelineViewDefaultContext(date: $0.date, cadence: .init($0.cadence))) }
  }
  nonisolated public static func _makeView(view: _GraphValue<TimelineView>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    // The timer runs while the timeline is in the tree and has dates to come.
    let context = inputs.base.context, key = inputs.base.path + "#timeline"
    let timer = context.store(key) { _TimelineTimer() }
    // A tick re-evaluates the view whose body holds the timeline (its
    // content is built there), not the whole host.
    let placeID = context.currentPlace?.id ?? -1
    timer.run(v.schedule, invalidate: { [weak context] in context?.invalidate(placeID: placeID) })
    context.lifecycle(key, appear: nil, disappear: { [weak context, weak timer] in
      timer?.stop()
      context?.storage[key] = nil
    })
    let shown = Context(date: timer.date, cadence: timer.isLive ? .live : timer.interval < 60 ? .seconds : .minutes)
    return _ViewOutputs(_makeNode(v.content(shown), inputs: inputs.named("timeline")))
  }
}
extension TimelineView.Context.Cadence {
  init<S, C>(_ other: TimelineView<S, C>.Context.Cadence) {
    switch other {
    case .live: self = .live
    case .seconds: self = .seconds
    case .minutes: self = .minutes
    }
  }
}

/// Walks a schedule's dates: the one shown, and a timer for the next.
final class _TimelineTimer {
  private var schedule: Any?
  private var following: (() -> Date?)?
  private var source: DispatchSourceTimer?
  private(set) var date = Date()
  /// The time between the date shown and the next one.
  private(set) var interval: Double = 0
  var isLive: Bool { return interval < 1 }

  /// Starts on `schedule`, unless it is the one being followed.
  func run<S: TimelineSchedule>(_ schedule: S, invalidate: @escaping () -> Void) {
    if let old = self.schedule as? S, _bn_identicalValues(old, schedule) { return }
    stop()
    self.schedule = schedule
    var dates = schedule.entries(from: Date(), mode: .normal).makeIterator()
    following = { dates.next() }
    date = Date()
    advance(following?(), invalidate)
  }
  /// Shows the last date that has come, from `next` on, and waits for the
  /// one after it.
  private func advance(_ next: Date?, _ invalidate: @escaping () -> Void) {
    let now = Date()
    var next = next
    while let d = next, d <= now {
      date = d
      next = following?()
    }
    interval = 0
    source?.cancel()
    source = nil
    guard let d = next else { return }
    interval = d.timeIntervalSince(date)
    let s = DispatchSource.makeTimerSource(queue: .main)
    // (A date further off than Dispatch counts is waited for in parts.)
    s.schedule(deadline: .now() + Swift.min(d.timeIntervalSince(now), 86400))
    s.setEventHandler { [weak self] in
      guard let self else { return }
      let shown = self.date
      self.advance(d, invalidate)
      if self.date != shown { invalidate() }
    }
    s.resume()
    source = s
  }
  func stop() {
    source?.cancel()
    source = nil
    schedule = nil
    following = nil
  }
  deinit { source?.cancel() }
}
