// Dispatch: serial and concurrent queues, barriers, groups, semaphores,
// work items, asyncAfter, time arithmetic, QoS, DispatchData, queue-specific
// values, target queues and suspension, timer and data sources, against
// swift-corelibs-libdispatch on Linux (expected strings made by running the same
// cases there).
import Dispatch
import Foundation

final class Box: @unchecked Sendable { var items: [Int] = []; let lock = NSLock(); func add(_ i: Int) { lock.lock(); items.append(i); lock.unlock() } }

func dispatchCases() -> [String] {
  var out: [String] = []
  func add(_ s: String) { out.append(s) }
  // serial queue ordering, sync and async
  let q = DispatchQueue(label: "test.serial")
  let box = Box()
  for i in 0..<5 { q.async { box.add(i) } }
  q.sync { box.add(99) }
  add("serial \(box.items) \(q.label) \(q.qos == .unspecified)")
  // concurrent queue with barrier
  let cq = DispatchQueue(label: "test.conc", attributes: .concurrent)
  let cbox = Box()
  for i in 0..<20 { cq.async { cbox.add(i) } }
  cq.async(flags: .barrier) { cbox.add(-1) }
  cq.sync(flags: .barrier) {}
  add("concurrent \(cbox.items.count) \(cbox.items.last!) \(cbox.items.dropLast().sorted() == Array(0..<20))")
  // groups
  let g = DispatchGroup()
  let gbox = Box()
  for i in 0..<10 { cq.async(group: g) { gbox.add(i) } }
  g.enter(); cq.async { gbox.add(100); g.leave() }
  let r = g.wait(timeout: .now() + 5)
  add("group \(r == .success) \(gbox.items.count) \(gbox.items.sorted().last!)")
  let g2 = DispatchGroup(); g2.enter()
  add("group timeout \(g2.wait(timeout: .now() + 0.05) == .timedOut)")
  g2.leave()
  let sem0 = DispatchSemaphore(value: 0)
  var notified = false
  g2.notify(queue: q) { notified = true; sem0.signal() }
  _ = sem0.wait(timeout: .now() + 5)
  add("notify \(notified)")
  // semaphores
  let sem = DispatchSemaphore(value: 2)
  let a = sem.wait(timeout: .now()), b = sem.wait(timeout: .now()), c = sem.wait(timeout: .now() + 0.02)
  add("semaphore \(a == .success) \(b == .success) \(c == .timedOut) \(sem.signal()) \(sem.signal())")
  // sync returning values, throwing, concurrentPerform
  let v = q.sync { 6 * 7 }
  struct E: Error {}
  let thrown: Bool = { do { try q.sync { throw E() } ; return false } catch { return true } }()
  let pbox = Box()
  DispatchQueue.concurrentPerform(iterations: 50) { pbox.add($0) }
  add("sync \(v) \(thrown) \(pbox.items.sorted() == Array(0..<50))")
  // work items
  var ran = 0
  let item = DispatchWorkItem { ran += 1 }
  q.async(execute: item); item.wait()
  let cancelled = DispatchWorkItem { ran += 100 }
  cancelled.cancel(); q.async(execute: cancelled); q.sync {}
  let flagged = DispatchWorkItem(flags: .barrier) { ran += 10 }
  var notifiedItem = false
  flagged.notify(queue: q) { notifiedItem = true }
  cq.async(execute: flagged); flagged.wait(); q.sync {}
  add("workitem \(ran) \(cancelled.isCancelled) \(item.isCancelled) \(notifiedItem)")
  // asyncAfter ordering
  let abox = Box(); let asem = DispatchSemaphore(value: 0)
  // (100 ms apart: each takes its own "now", and a loaded machine can
  // stall between the calls)
  q.asyncAfter(deadline: .now() + 0.3) { abox.add(2); asem.signal() }
  q.asyncAfter(deadline: .now() + 0.1) { abox.add(1); asem.signal() }
  q.asyncAfter(wallDeadline: .now() + 0.2) { abox.add(3); asem.signal() }
  for _ in 0..<3 { _ = asem.wait(timeout: .now() + 5) }
  add("asyncAfter \(abox.items)")
  // time arithmetic
  let t0 = DispatchTime(uptimeNanoseconds: 1_000_000_000)
  let t1 = t0 + .milliseconds(250), t2 = t0 + 1.5, t3 = t1 - .microseconds(1)
  add("time \(t1.uptimeNanoseconds) \(t2.uptimeNanoseconds) \(t3.uptimeNanoseconds) \(t1 > t0) \(DispatchTime.distantFuture.uptimeNanoseconds == UInt64.max) \(DispatchTime(uptimeNanoseconds: 0) == .now() ? "now" : "not")")
  add("intervals \(DispatchTimeInterval.seconds(2) == .milliseconds(2000)) \(DispatchTimeInterval.never) \(DispatchTimeInterval.nanoseconds(5)) \(DispatchTimeInterval.seconds(1))")
  let wt = DispatchWallTime(timespec: timespec(tv_sec: 10, tv_nsec: 0))
  add("walltime \((wt + .seconds(5)) > wt) \(DispatchWallTime.distantFuture > wt)")
  // QoS
  add("qos \(DispatchQoS.userInitiated.qosClass) \(DispatchQoS.background.relativePriority) \(DispatchQoS(qosClass: .utility, relativePriority: -2).relativePriority) \(DispatchQoS.default == DispatchQoS(qosClass: .default, relativePriority: 0))")
  // DispatchData
  var dd = DispatchData.empty
  [1, 2, 3].withUnsafeBytes { dd.append($0) }
  let second: [UInt8] = [4, 5]
  second.withUnsafeBytes { dd.append(DispatchData(bytes: $0)) }
  add("data \(dd.count) \(Array(dd)) \(dd[3]) \(Array(dd.subdata(in: 1..<4))) \(dd.regions.count >= 1) \(Array(dd.prefix(2)))")
  var copied = [UInt8](repeating: 0, count: 3)
  copied.withUnsafeMutableBytes { dd.copyBytes(to: $0, from: 2..<5) }
  add("data copy \(copied)")
  // specific keys
  let key = DispatchSpecificKey<String>()
  q.setSpecific(key: key, value: "serial")
  add("specific \(q.getSpecific(key: key) as Any) \(q.sync { DispatchQueue.getSpecific(key: key) } as Any) \(DispatchQueue.getSpecific(key: key) as Any) \(cq.getSpecific(key: key) as Any)")
  // target queues and suspension
  let target = DispatchQueue(label: "target")
  let child = DispatchQueue(label: "child", target: target)
  let sbox = Box()
  child.suspend()
  child.async { sbox.add(1) }
  target.sync {}
  let before = sbox.items.count
  child.resume(); child.sync {}
  add("suspend \(before) \(sbox.items)")
  // sources: timer
  let tbox = Box(); let tsem = DispatchSemaphore(value: 0)
  let timer = DispatchSource.makeTimerSource(queue: q)
  var fires = 0
  timer.schedule(deadline: .now(), repeating: .milliseconds(10))
  timer.setEventHandler { fires += 1; tbox.add(fires); if fires == 3 { timer.cancel(); tsem.signal() } }
  var cancelledHandler = false
  let csem = DispatchSemaphore(value: 0)
  timer.setCancelHandler { cancelledHandler = true; csem.signal() }
  timer.resume()
  _ = tsem.wait(timeout: .now() + 5); _ = csem.wait(timeout: .now() + 5); q.sync {}
  add("timer \(tbox.items) \(timer.isCancelled) \(cancelledHandler)")
  // user data source
  let dsrc = DispatchSource.makeUserDataAddSource(queue: q)
  let dsem = DispatchSemaphore(value: 0)
  var total: UInt = 0
  dsrc.setEventHandler { total += dsrc.data; if total >= 6 { dsem.signal() } }
  dsrc.activate()
  dsrc.add(data: 1); dsrc.add(data: 2); dsrc.add(data: 3)
  _ = dsem.wait(timeout: .now() + 5)
  dsrc.cancel()
  add("useradd \(total)")
  // dispatchPrecondition and main queue label
  dispatchPrecondition(condition: .notOnQueue(q))
  q.sync { dispatchPrecondition(condition: .onQueue(q)) }
  add("main \(DispatchQueue.main.label) \(DispatchQueue.global().label) \(DispatchQueue.global(qos: .utility).label)")
  return out
}

let expected_dispbehaviour: [String] = [
  "serial [0, 1, 2, 3, 4, 99] test.serial true",
  "concurrent 21 -1 true",
  "group true 11 100",
  "group timeout true",
  "notify true",
  "semaphore true true true 0 0",
  "sync 42 true true",
  "workitem 11 true false true",
  "asyncAfter [1, 3, 2]",
  "time 1250000000 2500000000 1249999000 true true not",
  "intervals true never nanoseconds(5) seconds(1)",
  "walltime true true",
  "qos userInitiated 0 -2 true",
  "data 26 [1, 0, 0, 0, 0, 0, 0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 0, 4, 5] 0 [0, 0, 0] true [1, 0]",
  "data copy [0, 0, 0]",
  "specific Optional(\"serial\") Optional(\"serial\") nil nil",
  "suspend 0 [1]",
  "timer [1, 2, 3] true true",
  "useradd 6",
  "main com.apple.main-thread com.apple.root.default-qos com.apple.root.utility-qos",
]

@_silgen_name("swl_dispbehaviour_all") public func dispbehaviourAll() -> Int {
  let got = dispatchCases()
  if got.count != expected_dispbehaviour.count {
    print("dispbehaviour: \(got.count) cases, \(expected_dispbehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_dispbehaviour).enumerated() where g != e {
    print("dispbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
