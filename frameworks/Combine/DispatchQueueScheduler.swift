// DispatchQueue as a Combine Scheduler (Apple declares it in Combine):
// times are DispatchTimes, strides nanoseconds.
import Dispatch

extension DispatchQueue: Scheduler {
  public struct SchedulerTimeType: Strideable, Codable, Hashable {
    public var dispatchTime: DispatchTime
    public init(_ time: DispatchTime) { dispatchTime = time }

    public func distance(to other: SchedulerTimeType) -> Stride {
      let a = Int64(bitPattern: dispatchTime.uptimeNanoseconds), b = Int64(bitPattern: other.dispatchTime.uptimeNanoseconds)
      return Stride(.nanoseconds(Int(b &- a)))
    }
    public func advanced(by n: Stride) -> SchedulerTimeType {
      let base = Int64(bitPattern: dispatchTime.uptimeNanoseconds)
      return SchedulerTimeType(DispatchTime(uptimeNanoseconds: UInt64(Swift.max(1, base &+ Int64(n.magnitude)))))
    }
    public static func < (a: SchedulerTimeType, b: SchedulerTimeType) -> Bool { return a.dispatchTime < b.dispatchTime }
    public static func == (a: SchedulerTimeType, b: SchedulerTimeType) -> Bool { return a.dispatchTime == b.dispatchTime }
    public func hash(into h: inout Hasher) { h.combine(dispatchTime.uptimeNanoseconds) }
    public init(from decoder: Decoder) throws {
      self.init(DispatchTime(uptimeNanoseconds: try decoder.singleValueContainer().decode(UInt64.self)))
    }
    public func encode(to encoder: Encoder) throws {
      var c = encoder.singleValueContainer()
      try c.encode(dispatchTime.uptimeNanoseconds)
    }

    /// A span of time in nanoseconds.
    public struct Stride: SchedulerTimeIntervalConvertible, Comparable, SignedNumeric, ExpressibleByFloatLiteral, Hashable,
      Codable {
      public typealias FloatLiteralType = Double
      public typealias IntegerLiteralType = Int
      public typealias Magnitude = Int
      /// nanoseconds
      public var magnitude: Int
      public var timeInterval: DispatchTimeInterval { return .nanoseconds(magnitude) }

      public init(_ timeInterval: DispatchTimeInterval) {
        switch timeInterval {
        case .seconds(let s): magnitude = s.multipliedReportingOverflow(by: 1_000_000_000).overflow ? .max : s * 1_000_000_000
        case .milliseconds(let ms): magnitude = ms.multipliedReportingOverflow(by: 1_000_000).overflow ? .max : ms * 1_000_000
        case .microseconds(let us): magnitude = us.multipliedReportingOverflow(by: 1_000).overflow ? .max : us * 1_000
        case .nanoseconds(let ns): magnitude = ns
        case .never: magnitude = .max
        @unknown default: magnitude = .max
        }
      }
      /// seconds
      public init(floatLiteral value: Double) { magnitude = Int(value * 1_000_000_000) }
      /// seconds
      public init(integerLiteral value: Int) { self.init(.seconds(value)) }
      public init?<T: BinaryInteger>(exactly source: T) {
        guard let v = Int(exactly: source) else { return nil }
        self.init(.seconds(v))
      }

      public static func < (a: Stride, b: Stride) -> Bool { return a.magnitude < b.magnitude }
      public static func + (a: Stride, b: Stride) -> Stride { return Stride(.nanoseconds(a.magnitude &+ b.magnitude)) }
      public static func - (a: Stride, b: Stride) -> Stride { return Stride(.nanoseconds(a.magnitude &- b.magnitude)) }
      public static func * (a: Stride, b: Stride) -> Stride { return Stride(.nanoseconds(a.magnitude &* b.magnitude)) }
      public static func += (a: inout Stride, b: Stride) { a = a + b }
      public static func -= (a: inout Stride, b: Stride) { a = a - b }
      public static func *= (a: inout Stride, b: Stride) { a = a * b }

      public static func seconds(_ s: Int) -> Stride { return Stride(.seconds(s)) }
      public static func seconds(_ s: Double) -> Stride { return Stride(floatLiteral: s) }
      public static func milliseconds(_ ms: Int) -> Stride { return Stride(.milliseconds(ms)) }
      public static func microseconds(_ us: Int) -> Stride { return Stride(.microseconds(us)) }
      public static func nanoseconds(_ ns: Int) -> Stride { return Stride(.nanoseconds(ns)) }

      public init(from decoder: Decoder) throws { magnitude = try decoder.singleValueContainer().decode(Int.self) }
      public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(magnitude)
      }
    }
  }

  public struct SchedulerOptions {
    public var qos: DispatchQoS
    public var flags: DispatchWorkItemFlags
    public var group: DispatchGroup?
    public init(qos: DispatchQoS = .unspecified, flags: DispatchWorkItemFlags = [], group: DispatchGroup? = nil) {
      self.qos = qos
      self.flags = flags
      self.group = group
    }
  }

  public var now: SchedulerTimeType { return SchedulerTimeType(.now()) }
  public var minimumTolerance: SchedulerTimeType.Stride { return .nanoseconds(0) }

  public func schedule(options: SchedulerOptions?, _ action: @escaping () -> Void) {
    async(group: options?.group, qos: options?.qos ?? .unspecified, flags: options?.flags ?? [], execute: action)
  }
  public func schedule(after date: SchedulerTimeType, tolerance: SchedulerTimeType.Stride, options: SchedulerOptions?,
                       _ action: @escaping () -> Void) {
    asyncAfter(deadline: date.dispatchTime, qos: options?.qos ?? .unspecified, flags: options?.flags ?? [], execute: action)
  }
  /// Repeats every interval from `date` until cancelled.
  public func schedule(after date: SchedulerTimeType, interval: SchedulerTimeType.Stride, tolerance: SchedulerTimeType.Stride,
                       options: SchedulerOptions?, _ action: @escaping () -> Void) -> Cancellable {
    let state = _RepeatState()
    func arm(_ at: SchedulerTimeType) {
      asyncAfter(deadline: at.dispatchTime, qos: options?.qos ?? .unspecified, flags: options?.flags ?? []) {
        if state.isCancelled { return }
        action()
        if !state.isCancelled { arm(at.advanced(by: interval)) }
      }
    }
    arm(date)
    return AnyCancellable { state.cancel() }
  }
}

// Combine is built below Foundation, so this lock uses Dispatch.
final class _CombineMutex: @unchecked Sendable {
  private let semaphore = DispatchSemaphore(value: 1)
  func withLock<T>(_ work: () -> T) -> T {
    semaphore.wait()
    defer { semaphore.signal() }
    return work()
  }
}

private final class _RepeatState: @unchecked Sendable {
  private let mutex = _CombineMutex()
  private var cancelled = false
  var isCancelled: Bool { mutex.withLock { cancelled } }
  func cancel() { mutex.withLock { cancelled = true } }
}
