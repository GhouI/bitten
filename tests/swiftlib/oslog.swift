// The os overlay: OSLog(subsystem:category:) handles, os_log through them,
// Logger over a handle or a subsystem, and signpost IDs. (Logger.info and
// the like are inlined into programs from Apple's overlay.)
import os
import Foundation

@_silgen_name("swl_oslog_all") public func oslogAll() -> Int {
  var bad = 0
  let log = OSLog(subsystem: "org.example.test", category: "general")
  if log === OSLog.default || log === OSLog.disabled { bad |= 1 }
  os_log("plain %d", log: log, type: .info, 5)
  os_log(.error, log: log, "typed %{public}@", "value")
  let other = OSLog(subsystem: "org.example.test", category: "other")
  if other === log { bad |= 2 }
  let fromHandle = Logger(log)
  if fromHandle.logObject !== log { bad |= 4 }
  let bySubsystem = Logger(subsystem: "org.example.test", category: "logger")
  if bySubsystem.logObject === OSLog.default { bad |= 32 }
  if !log.signpostsEnabled && OSSignpostID(log: log) == .invalid { bad |= 8 }
  if OSLog.disabled.isEnabled(type: .fault) { bad |= 16 }
  let known = OSLog(subsystem: "org.example.test", category: .pointsOfInterest)
  if known === OSLog.disabled || OSLog.Category.dynamicTracing.rawValue != "DynamicTracing" { bad |= 64 }
  let poster = OSSignposter(subsystem: "org.example.test", category: .pointsOfInterest)
  let state = poster.beginInterval("work", id: poster.makeSignpostID())
  poster.endInterval("work", state)
  if case .doubleEnd = checkForErrorAndConsumeState(state: state) {} else { bad |= 128 }
  if poster.withIntervalSignpost("more", around: { 5 }) != 5 { bad |= 256 }
  if poster.makeSignpostID(from: known) != poster.makeSignpostID(from: known) || poster.makeSignpostID(from: known) == poster.makeSignpostID(from: log) { bad |= 512 }
  if OSSignposter.disabled.isEnabled || Logger.disabled.isEnabled(type: .fault) || !Logger(log).isEnabled(type: .error) { bad |= 1024 }
  return bad | locks()
}

private func locks() -> Int {
  var bad = 0
  let count = OSAllocatedUnfairLock(initialState: 0)
  let threads = (0..<4).map { _ in
    Thread { for _ in 0..<10_000 { count.withLock { $0 += 1 } }; count.withLock { $0 += 1_000_000 } }
  }
  threads.forEach { $0.start() }
  while count.withLock({ $0 }) < 4_000_000 { usleep(1000) }
  if count.withLock({ $0 }) != 4_040_000 { bad |= 2048 }
  if count.withLockIfAvailable({ $0 }) != 4_040_000 || count.withLock({ _ in count.withLockIfAvailable { $0 } }) != nil { bad |= 4096 }
  let plain = OSAllocatedUnfairLock()
  plain.lock()
  plain.precondition(.owner)
  if plain.lockIfAvailable() { bad |= 8192 }
  plain.unlock()
  plain.precondition(.notOwner)
  if plain.withLock({ 3 }) != 3 || !plain.lockIfAvailable() { bad |= 16384 }
  plain.unlock()
  final class Held { let gone: () -> Void; init(_ gone: @escaping () -> Void) { self.gone = gone }; deinit { gone() } }
  var ended = false
  do { let held = OSAllocatedUnfairLock(uncheckedState: Held { ended = true }); held.withLockUnchecked { _ in } }
  if !ended || MemoryLayout<OSAllocatedUnfairLock<Int>>.size != 8 { bad |= 32768 }
  return bad
}
