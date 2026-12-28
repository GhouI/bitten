// DateInterval.

public struct DateInterval: Hashable, Comparable, Codable, Sendable {
  public var start: Date
  public var duration: TimeInterval
  public var end: Date {
    get { return start.addingTimeInterval(duration) }
    set { duration = newValue.timeIntervalSince(start) }
  }
  public init() {
    start = Date()
    duration = 0
  }
  public init(start: Date, end: Date) {
    precondition(end >= start, "end must not precede start")
    self.start = start
    duration = end.timeIntervalSince(start)
  }
  public init(start: Date, duration: TimeInterval) {
    self.start = start
    self.duration = duration
  }
  public func contains(_ date: Date) -> Bool { return date >= start && date <= end }
  public func intersects(_ other: DateInterval) -> Bool { return start <= other.end && other.start <= end }
  public func intersection(with other: DateInterval) -> DateInterval? {
    guard intersects(other) else { return nil }
    return DateInterval(start: max(start, other.start), end: min(end, other.end))
  }
  public static func < (a: DateInterval, b: DateInterval) -> Bool {
    return a.start < b.start || (a.start == b.start && a.duration < b.duration)
  }
}
