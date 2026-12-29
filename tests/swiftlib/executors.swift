// Actors on custom serial executors: the runtime reaches the executor's
// Swift enqueue through _Concurrency's exported helper, and the actor's
// jobs run there, one at a time.
import Dispatch
@_silgen_name("swl_check") func check(_ ok: Bool, _ line: Int)
@_silgen_name("swl_done") func done() -> Never

final class QueueExecutor: SerialExecutor, @unchecked Sendable {
  let queue = DispatchQueue(label: "test.executor")
  var enqueued = 0  // only touched on `queue` or after the work is done
  func enqueue(_ job: consuming ExecutorJob) {
    let unowned = UnownedJob(job)
    let me = asUnownedSerialExecutor()
    queue.async {
      self.enqueued += 1
      unowned.runSynchronously(on: me)
    }
  }
  func asUnownedSerialExecutor() -> UnownedSerialExecutor { UnownedSerialExecutor(ordinary: self) }
}

/// Counts the jobs it is given, each run on its own queue.
final class QueueTaskExecutor: TaskExecutor, @unchecked Sendable {
  let queue = DispatchQueue(label: "test.taskexecutor")
  var enqueued = 0  // only touched on `queue`
  func enqueue(_ job: consuming ExecutorJob) {
    let unowned = UnownedJob(job)
    queue.async {
      self.enqueued += 1
      unowned.runSynchronously(on: self.asUnownedTaskExecutor())
    }
  }
  var count: Int { return queue.sync { enqueued } }
}
@MainActor func onMain() -> Int { return 1 }

/// A named task that prefers an executor starts there, comes back there
/// from an actor, and takes its children along; an unnamed one without does not.
func preferences() async {
  let ex = QueueTaskExecutor()
  let named = Task(name: "worker", executorPreference: ex) { () async -> Int in
    check(Task.name == "worker", #line)
    let hop = await onMain()
    async let child = hop + 1
    let two = await child
    return Task.name == "worker" ? two : 0
  }
  check(await named.value == 2, #line)
  // started, back from the main actor, and the child
  let after = ex.count
  check(after >= 3, #line)
  let plain = Task(name: nil, executorPreference: nil) { () async -> Bool in
    let hop = await onMain()
    return hop == 1 && Task.name == nil
  }
  check(await plain.value, #line)
  check(ex.count == after, #line)
}

actor Counter {
  let executor: QueueExecutor
  init(_ e: QueueExecutor) { executor = e }
  nonisolated var unownedExecutor: UnownedSerialExecutor { executor.asUnownedSerialExecutor() }
  var n = 0
  var busy = false
  func bump() -> Int {
    check(!busy, #line)  // serial: never two at once
    busy = true
    n += 1
    busy = false
    return n
  }
}

@_silgen_name("swl_executors_start") public func start() {
  Task.detached {
    await preferences()
    let ex = QueueExecutor()
    let c = Counter(ex)
    await withTaskGroup(of: Int.self) { g in
      for _ in 0..<200 { g.addTask { await c.bump() } }
      var seen = Set<Int>()
      for await v in g { seen.insert(v) }
      check(seen == Set(1...200), #line)
    }
    check(await c.n == 200, #line)
    let count = ex.queue.sync { ex.enqueued }
    check(count >= 200, #line)
    done()
  }
}
