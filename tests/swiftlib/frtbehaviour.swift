// Foundation runtime services: NotificationCenter, OperationQueue and
// operations, Timer and RunLoop, locks, conditions and threads, ProcessInfo,
// against swift-foundation on Linux (expected strings made by running the same
// cases there).
import Foundation

final class Sink: @unchecked Sendable {
  var got: [String] = []
  func note(_ n: Notification) { got.append("\(n.name.rawValue):\(n.userInfo?["k"] as? Int ?? -1)") }
}
final class Collect: @unchecked Sendable { var items: [String] = []; let lock = NSLock(); func add(_ s: String) { lock.lock(); items.append(s); lock.unlock() } }

func foundationRuntimeCases() -> [String] {
  var out: [String] = []
  func add(_ s: String) { out.append(s) }
  // NotificationCenter
  let nc = NotificationCenter()
  let name = Notification.Name("test.note"), other = Notification.Name("test.other")
  let sink = Sink()
  let sinkToken = nc.addObserver(forName: name, object: nil, queue: nil) { sink.note($0) }
  let sender = NSObject(), stranger = NSObject()
  var blockGot: [String] = []
  let token = nc.addObserver(forName: name, object: sender, queue: nil) { n in blockGot.append("block \(n.userInfo?["k"] as? Int ?? -1)") }
  var anyGot = 0
  let anyToken = nc.addObserver(forName: nil, object: nil, queue: nil) { _ in anyGot += 1 }
  nc.post(name: name, object: sender, userInfo: ["k": 1])
  nc.post(name: name, object: stranger, userInfo: ["k": 2])
  nc.post(name: other, object: sender)
  nc.post(Notification(name: name, object: nil, userInfo: ["k": 3]))
  nc.removeObserver(token)
  nc.post(name: name, object: sender, userInfo: ["k": 4])
  nc.removeObserver(sinkToken, name: name, object: nil)
  nc.post(name: name, object: nil, userInfo: ["k": 5])
  nc.removeObserver(anyToken)
  nc.post(name: name, object: nil)
  add("notes \(sink.got) \(blockGot) \(anyGot)")
  let n1 = Notification(name: name, object: nil, userInfo: ["a": 1])
  add("notification \(n1.name.rawValue) \(n1.object == nil) \(n1.userInfo?.count ?? -1) \(Notification.Name("x") == Notification.Name(rawValue: "x"))")
  // OperationQueue
  let oq = OperationQueue()
  oq.maxConcurrentOperationCount = 1
  let col = Collect()
  let a = BlockOperation { col.add("a") }
  let b = BlockOperation { col.add("b") }
  let c = BlockOperation { col.add("c") }
  c.addDependency(a); a.addDependency(b)
  var completed = false
  c.completionBlock = { completed = true }
  oq.addOperations([c, a, b], waitUntilFinished: true)
  let cancelled = BlockOperation { col.add("never") }
  cancelled.cancel()
  oq.addOperation(cancelled)
  oq.addOperation { col.add("closure") }
  oq.addBarrierBlock { col.add("barrier") }
  oq.waitUntilAllOperationsAreFinished()
  Thread.sleep(forTimeInterval: 0.05)
  add("operations \(col.items) \(completed) \(a.isFinished) \(cancelled.isCancelled) \(cancelled.isFinished) \(c.dependencies.count) \(oq.operationCount) \(oq.maxConcurrentOperationCount)")
  let multi = BlockOperation()
  for i in 0..<3 { multi.addExecutionBlock { col.add("m\(i)") } }
  multi.start()
  add("multi \(col.items.filter { $0.hasPrefix("m") }.sorted()) \(multi.executionBlocks.count) \(multi.isFinished)")
  class Custom: Operation, @unchecked Sendable { var log: [String] = []; override func main() { log.append("main \(isCancelled)") } }
  let cu = Custom(); cu.start()
  add("custom \(cu.log) \(cu.isFinished) \(cu.isExecuting) \(cu.isReady) \(cu.queuePriority == .normal)")
  // Timer and RunLoop
  var ticks = 0
  let t = Timer(timeInterval: 0.01, repeats: true) { tm in ticks += 1; if ticks == 3 { tm.invalidate() } }
  RunLoop.current.add(t, forMode: .default)
  let end = Date().addingTimeInterval(2)
  while t.isValid && Date() < end { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
  var once = 0
  let t2 = Timer.scheduledTimer(withTimeInterval: 0.01, repeats: false) { _ in once += 1 }
  RunLoop.current.run(until: Date().addingTimeInterval(0.1))
  add("timers \(ticks) \(t.isValid) \(once) \(t2.isValid) \(t2.timeInterval) \(t.timeInterval)")
  var performed = false
  RunLoop.current.perform { performed = true }
  RunLoop.current.run(until: Date().addingTimeInterval(0.02))
  add("perform \(performed) \(RunLoop.Mode.default.rawValue) \(RunLoop.Mode.common.rawValue)")
  // locks and threads
  let lock = NSLock(); let rec = NSRecursiveLock(); let cond = NSCondition()
  lock.lock(); let tried = lock.try(); lock.unlock()
  rec.lock(); rec.lock(); rec.unlock(); rec.unlock()
  var ready = false
  let th = Thread { cond.lock(); ready = true; cond.signal(); cond.unlock() }
  th.name = "worker"
  cond.lock(); th.start(); while !ready { cond.wait() }; cond.unlock()
  add("locks \(tried) \(lock.try()) \(ready) \(Thread.isMainThread)")
  lock.unlock()
  let col2 = Collect()
  let group = DispatchGroup()
  for i in 0..<4 { group.enter(); Thread.detachNewThread { col2.add("t\(i)"); group.leave() } }
  group.wait()
  add("threads \(col2.items.sorted())")
  let cl = NSConditionLock(condition: 0)
  DispatchQueue.global().async { cl.lock(whenCondition: 0); cl.unlock(withCondition: 1) }
  let got = cl.lock(whenCondition: 1, before: Date().addingTimeInterval(5)); if got { cl.unlock() }
  add("conditionlock \(got) \(cl.condition)")
  // ProcessInfo
  let pi = ProcessInfo.processInfo
  add("process \(pi.processIdentifier > 0) \(pi.processorCount > 0) \(pi.activeProcessorCount > 0) \(pi.physicalMemory > 0) \(pi.systemUptime > 0) \(pi.globallyUniqueString.count > 10) \(pi.environment["PATH"] != nil) \(!pi.processName.isEmpty)")
  return out
}

let expected_frtbehaviour: [String] = [
  "notes [\"test.note:1\", \"test.note:2\", \"test.note:3\", \"test.note:4\"] [\"block 1\"] 6",
  "notification test.note true 1 true",
  "operations [\"b\", \"a\", \"c\", \"closure\", \"barrier\"] true true true true 1 0 1",
  "multi [\"m0\", \"m1\", \"m2\"] 3 true",
  "custom [\"main false\"] true false true true",
  "timers 3 false 1 false 0.0 0.01",
  "perform true kCFRunLoopDefaultMode kCFRunLoopCommonModes",
  "locks false true true true",
  "threads [\"t0\", \"t1\", \"t2\", \"t3\"]",
  "conditionlock true 1",
  "process true true true true true true true true",
]

@_silgen_name("swl_frtbehaviour_all") public func frtbehaviourAll() -> Int {
  let got = foundationRuntimeCases()
  if got.count != expected_frtbehaviour.count {
    print("frtbehaviour: \(got.count) cases, \(expected_frtbehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_frtbehaviour).enumerated() where g != e {
    print("frtbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
