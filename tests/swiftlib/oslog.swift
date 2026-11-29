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
  return bad
}
