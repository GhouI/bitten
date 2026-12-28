// TimelineView and its schedules.

import Dispatch

public protocol TimelineSchedule {
  /// Seconds between updates; nil for none.
  var _interval: Double? { get }
}
public struct PeriodicTimelineSchedule: TimelineSchedule {
  let start: Date, interval: TimeInterval
  public init(from startDate: Date, by interval: TimeInterval) {
    start = startDate
    self.interval = interval
  }
  public var _interval: Double? { return interval }
}
public struct EveryMinuteTimelineSchedule: TimelineSchedule {
  public init() {}
  public var _interval: Double? { return 60 }
}
public struct AnimationTimelineSchedule: TimelineSchedule {
  let minimumInterval: Double?
  let paused: Bool
  public init(minimumInterval: Double? = nil, paused: Bool = false) {
    self.minimumInterval = minimumInterval
    self.paused = paused
  }
  public var _interval: Double? { return paused ? nil : minimumInterval ?? (1.0 / 30) }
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

public struct TimelineView<Schedule: TimelineSchedule, Content> {
  public struct Context {
    public let date: Date
    public enum Cadence: Comparable, Sendable { case live, seconds, minutes }
    public var cadence: Cadence { return .live }
  }
  let schedule: Schedule
  let content: (Context) -> Content
}
extension TimelineView: View where Content: View {
  public typealias Body = Never
  public var body: Never { return fatalError("TimelineView has no body") }
  public init(_ schedule: Schedule, @ViewBuilder content: @escaping (Context) -> Content) {
    self.schedule = schedule
    self.content = content
  }
  nonisolated public static func _makeView(view: _GraphValue<TimelineView>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    // The timer runs while the timeline is in the tree and not paused.
    let context = inputs.base.context, key = inputs.base.path + "#timeline"
    let timer = context.store(key) { _TimelineTimer() }
    // A tick re-evaluates the view whose body holds the timeline (its
    // content is built there), not the whole host.
    let placeID = context.currentPlace?.id ?? -1
    timer.run(interval: v.schedule._interval, invalidate: { [weak context] in context?.invalidate(placeID: placeID) })
    context.lifecycle(key, appear: nil, disappear: { [weak context, weak timer] in
      timer?.stop()
      context?.storage[key] = nil
    })
    return _ViewOutputs(_makeNode(v.content(Context(date: Date())), inputs: inputs.named("timeline")))
  }
}
final class _TimelineTimer {
  var source: DispatchSourceTimer?
  var interval: Double?
  func run(interval: Double?, invalidate: @escaping () -> Void) {
    if source != nil && interval == self.interval { return }
    source?.cancel()
    source = nil
    self.interval = interval
    guard let interval = interval else { return }
    let s = DispatchSource.makeTimerSource(queue: .main)
    s.schedule(deadline: .now() + interval, repeating: interval)
    s.setEventHandler { invalidate() }
    s.resume()
    source = s
  }
  func stop() {
    source?.cancel()
    source = nil
    interval = nil
  }
  deinit { source?.cancel() }
}
