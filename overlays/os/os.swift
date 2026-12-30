// The Swift overlay of os (libswiftos): Logger, OSSignposter and the log
// type constants. Programs inline the log calls themselves (they build the
// argument buffer and call _os_log_impl); what they bind to here are the
// handle types and constants.

@_exported import os

extension os_log_type_t {
  public static let `default` = OS_LOG_TYPE_DEFAULT
  public static let info = OS_LOG_TYPE_INFO
  public static let debug = OS_LOG_TYPE_DEBUG
  public static let error = OS_LOG_TYPE_ERROR
  public static let fault = OS_LOG_TYPE_FAULT
}

extension os_signpost_type_t {
  public static let event = OS_SIGNPOST_EVENT
  public static let begin = OS_SIGNPOST_INTERVAL_BEGIN
  public static let end = OS_SIGNPOST_INTERVAL_END
}

extension OSLog {
  public static let `default`: OSLog = _bitten_os_log_default()
  public static let disabled: OSLog = _bitten_os_log_disabled()
  public var signpostsEnabled: Bool { return os_signpost_enabled(self) }
  public func isEnabled(type: os_log_type_t) -> Bool { return os_log_type_enabled(self, type) }
  /// A handle from os_log_create (imported as a factory initializer).
  @nonobjc public convenience init(subsystem: String, category: String) {
    self.init(__subsystem: subsystem, category: category)
  }
  @nonobjc public convenience init(subsystem: String, category: Category) {
    self.init(__subsystem: subsystem, category: category.rawValue)
  }
  /// Categories that Instruments knows.
  public struct Category: Sendable {
    public let rawValue: String
    public static let pointsOfInterest = Category(rawValue: "PointsOfInterest")
    public static let dynamicTracing = Category(rawValue: "DynamicTracing")
    public static let dynamicStackTracing = Category(rawValue: "DynamicStackTracing")
  }
}

public struct Logger: @unchecked Sendable {
  public let logObject: OSLog
  public init(subsystem: String, category: String) {
    logObject = subsystem.withCString { s in category.withCString { c in os_log_create(s, c) } }
  }
  public init(_ logObj: OSLog) { logObject = logObj }
  public init() { logObject = OSLog.default }
  public static let disabled = Logger(OSLog.disabled)
  public func isEnabled(type: os_log_type_t) -> Bool { return logObject.isEnabled(type: type) }
}

// ---- signposts ------------------------------------------------------------------

public struct OSSignpostID: Comparable, Hashable, Sendable {
  public let rawValue: UInt64
  public init(_ value: UInt64) { rawValue = value }
  public init(log: OSLog) { rawValue = os_signpost_id_generate(log) }
  /// The same ID for the same object, while the process lives.
  public init(log: OSLog, object: AnyObject) { rawValue = UInt64(UInt(bitPattern: ObjectIdentifier(object))) }
  public static let exclusive = OSSignpostID(0xEEEE_B0B5_B2B2_EEEE)
  public static let invalid = OSSignpostID(~0)
  public static let null = OSSignpostID(0)
  public static func < (a: OSSignpostID, b: OSSignpostID) -> Bool { return a.rawValue < b.rawValue }
}

public enum OSSignpostError: Error, Sendable {
  case doubleEnd
  /// The interval was open: no error (the check returns a value, not an
  /// optional).
  case none
}

public final class OSSignpostIntervalState: Codable, @unchecked Sendable {
  public let signpostID: OSSignpostID
  var isOpen: Bool
  public init(id: OSSignpostID, isOpen: Bool) {
    signpostID = id
    self.isOpen = isOpen
  }
  enum CodingKeys: String, CodingKey { case id, open }
  public init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    signpostID = OSSignpostID(try c.decode(UInt64.self, forKey: .id))
    isOpen = try c.decode(Bool.self, forKey: .open)
  }
  public func encode(to encoder: any Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(signpostID.rawValue, forKey: .id)
    try c.encode(isOpen, forKey: .open)
  }
}

/// Ends an interval: reports a second end of the same interval.
public func checkForErrorAndConsumeState(state: OSSignpostIntervalState) -> OSSignpostError {
  if !state.isOpen { return .doubleEnd }
  state.isOpen = false
  return .none
}

public struct OSSignposter: @unchecked Sendable {
  public let logHandle: OSLog
  public init(subsystem: String, category: String) {
    logHandle = subsystem.withCString { s in category.withCString { c in os_log_create(s, c) } }
  }
  public init(subsystem: String, category: OSLog.Category) { self.init(subsystem: subsystem, category: category.rawValue) }
  public init(logger: Logger) { logHandle = logger.logObject }
  public init(logHandle: OSLog) { self.logHandle = logHandle }
  public init() { logHandle = OSLog.disabled }
  public var isEnabled: Bool { return os_signpost_enabled(logHandle) }
  public static let disabled = OSSignposter(logHandle: OSLog.disabled)
  public func makeSignpostID() -> OSSignpostID { return OSSignpostID(log: logHandle) }
  public func makeSignpostID(from object: AnyObject) -> OSSignpostID { return OSSignpostID(log: logHandle, object: object) }

  /// Nothing records signposts here (isEnabled is false, as on a Mac without
  /// Instruments): an interval keeps its state, and is written nowhere.
  public func beginInterval(_ name: StaticString, id: OSSignpostID = .exclusive) -> OSSignpostIntervalState {
    return OSSignpostIntervalState(id: id, isOpen: true)
  }
  public func beginAnimationInterval(_ name: StaticString, id: OSSignpostID = .exclusive) -> OSSignpostIntervalState {
    return beginInterval(name, id: id)
  }
  public func endInterval(_ name: StaticString, _ state: OSSignpostIntervalState) { _ = checkForErrorAndConsumeState(state: state) }
  public func emitEvent(_ name: StaticString, id: OSSignpostID = .exclusive) {}
  public func withIntervalSignpost<T>(_ name: StaticString, id: OSSignpostID = .exclusive, around task: () throws -> T) rethrows -> T {
    let state = beginInterval(name, id: id)
    defer { endInterval(name, state) }
    return try task()
  }
}

// ---- locks ----------------------------------------------------------------------

public struct OSAllocatedUnfairLockFlags: OptionSet, Sendable {
  public let rawValue: UInt32
  public init(rawValue: UInt32) { self.rawValue = rawValue }
  /// Spin while the owner runs: how to wait, not what is protected.
  public static let adaptiveSpin = OSAllocatedUnfairLockFlags(rawValue: 0x0004_0000)
}

/// An unfair lock that has its own memory, beside the state it protects.
@frozen public struct OSAllocatedUnfairLock<State>: @unchecked Sendable {
  @usableFromInline internal let _storage: ManagedBuffer<State, os_unfair_lock>

  @frozen public enum Ownership: Hashable, Sendable { case owner, notOwner }

  public init(uncheckedState initialState: State) {
    _storage = _LockStorage<State>.create(minimumCapacity: 1) { buffer in
      buffer.withUnsafeMutablePointerToElements { $0.initialize(to: os_unfair_lock()) }
      return initialState
    }
  }
  public init(initialState: State) where State: Sendable { self.init(uncheckedState: initialState) }

  internal var _lock: UnsafeMutablePointer<os_unfair_lock> { return _storage.withUnsafeMutablePointerToElements { $0 } }

  public func withLockUnchecked<R>(_ body: (inout State) throws -> R) rethrows -> R {
    os_unfair_lock_lock(_lock)
    defer { os_unfair_lock_unlock(_lock) }
    return try _storage.withUnsafeMutablePointerToHeader { try body(&$0.pointee) }
  }
  public func withLockUnchecked<R>(flags: OSAllocatedUnfairLockFlags, _ body: (inout State) throws -> R) rethrows -> R {
    return try withLockUnchecked(body)
  }
  public func withLock<R: Sendable>(_ body: @Sendable (inout State) throws -> R) rethrows -> R { return try withLockUnchecked(body) }
  public func withLock<R: Sendable>(flags: OSAllocatedUnfairLockFlags, _ body: @Sendable (inout State) throws -> R) rethrows -> R {
    return try withLockUnchecked(body)
  }
  public func withLockIfAvailableUnchecked<R>(_ body: (inout State) throws -> R) rethrows -> R? {
    guard os_unfair_lock_trylock(_lock) else { return nil }
    defer { os_unfair_lock_unlock(_lock) }
    return try _storage.withUnsafeMutablePointerToHeader { try body(&$0.pointee) }
  }
  public func withLockIfAvailable<R: Sendable>(_ body: @Sendable (inout State) throws -> R) rethrows -> R? {
    return try withLockIfAvailableUnchecked(body)
  }
  /// Ends the process when the lock is not as stated.
  public func precondition(_ condition: Ownership) {
    switch condition {
    case .owner: os_unfair_lock_assert_owner(_lock)
    case .notOwner: os_unfair_lock_assert_not_owner(_lock)
    }
  }
}

extension OSAllocatedUnfairLock where State == () {
  public init() { self.init(uncheckedState: ()) }
  public func lock() { os_unfair_lock_lock(_lock) }
  public func lock(flags: OSAllocatedUnfairLockFlags) { lock() }
  public func unlock() { os_unfair_lock_unlock(_lock) }
  public func lockIfAvailable() -> Bool { return os_unfair_lock_trylock(_lock) }
  public func withLockUnchecked<R>(_ body: () throws -> R) rethrows -> R {
    lock()
    defer { unlock() }
    return try body()
  }
  public func withLockUnchecked<R>(flags: OSAllocatedUnfairLockFlags, _ body: () throws -> R) rethrows -> R { return try withLockUnchecked(body) }
  public func withLock<R: Sendable>(_ body: @Sendable () throws -> R) rethrows -> R { return try withLockUnchecked(body) }
  public func withLock<R: Sendable>(flags: OSAllocatedUnfairLockFlags, _ body: @Sendable () throws -> R) rethrows -> R {
    return try withLockUnchecked(body)
  }
  public func withLockIfAvailableUnchecked<R>(_ body: () throws -> R) rethrows -> R? {
    guard lockIfAvailable() else { return nil }
    defer { unlock() }
    return try body()
  }
  public func withLockIfAvailable<R: Sendable>(_ body: @Sendable () throws -> R) rethrows -> R? { return try withLockIfAvailableUnchecked(body) }
}

internal final class _LockStorage<State>: ManagedBuffer<State, os_unfair_lock> {}

/// The classic varargs interface. Arguments are not formatted here (the
/// format would need the Objective-C %@ machinery); the format alone is
/// logged.
public func os_log(_ type: os_log_type_t, dso: UnsafeRawPointer = #dsohandle, log: OSLog = OSLog.default,
                   _ message: StaticString, _ args: CVarArg...) {
  guard os_log_type_enabled(log, type) else { return }
  let fmt = UnsafeRawPointer(message.utf8Start).assumingMemoryBound(to: CChar.self)
  var header: (UInt8, UInt8) = (0, 0)
  withUnsafeMutableBytes(of: &header) { h in
    _os_log_impl(UnsafeMutableRawPointer(mutating: dso), log, type, fmt,
                 h.baseAddress!.assumingMemoryBound(to: UInt8.self), 2)
  }
}

/// The classic varargs interface with the message first (as Apple's overlay
/// has both); like the other, the format alone is logged.
public func os_log(_ message: StaticString, dso: UnsafeRawPointer? = #dsohandle, log: OSLog = OSLog.default,
                   type: os_log_type_t = .default, _ args: CVarArg...) {
  guard os_log_type_enabled(log, type) else { return }
  let fmt = UnsafeRawPointer(message.utf8Start).assumingMemoryBound(to: CChar.self)
  var header: (UInt8, UInt8) = (0, 0)
  withUnsafeMutableBytes(of: &header) { h in
    _os_log_impl(UnsafeMutableRawPointer(mutating: dso ?? UnsafeRawPointer(bitPattern: 1)!), log, type, fmt,
                 h.baseAddress!.assumingMemoryBound(to: UInt8.self), 2)
  }
}
