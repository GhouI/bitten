// Concurrency: discarding groups and their errors, handlers for a raised
// priority, tasks that start at once, isolation asked of executors written
// in Swift, streams' continuations, against Swift 6.3 on Linux (expected
// strings made by running the same cases there).
import Dispatch
#if canImport(Glibc)
import Glibc
#else
import Darwin
#endif

struct Boom: Error, Equatable { let code: Int }
actor Log {
  var lines: [String] = []
  func add(_ s: String) { lines.append(s) }
}
/// Work gets here from any thread; tests read it after the task has ended.
final class Box<T>: @unchecked Sendable {
  private let queue = DispatchQueue(label: "box")
  private var stored: T
  init(_ v: T) { stored = v }
  func change<R>(_ body: (inout T) -> R) -> R { return queue.sync { body(&stored) } }
  var value: T { return queue.sync { stored } }
}

/// Runs jobs on a queue, and can tell whether it is on it.
final class QueueExecutor: SerialExecutor {
  static let key = DispatchSpecificKey<Int>()
  let queue = DispatchQueue(label: "executor")
  let asked = Box(0)
  let knows: Bool
  init(knows: Bool) {
    self.knows = knows
    queue.setSpecific(key: Self.key, value: 1)
  }
  func enqueue(_ job: UnownedJob) {
    let me = asUnownedSerialExecutor()
    queue.async { job.runSynchronously(on: me) }
  }
  func asUnownedSerialExecutor() -> UnownedSerialExecutor { return UnownedSerialExecutor(ordinary: self) }
  var here: Bool { return DispatchQueue.getSpecific(key: Self.key) == 1 }
  func checkIsolated() {
    asked.change { $0 += 1 }
    precondition(here, "not on the queue")
  }
  func isIsolatingCurrentContext() -> Bool? { return knows ? here : nil }
}
actor OnQueue {
  let executor: QueueExecutor
  var n = 41
  nonisolated var unownedExecutor: UnownedSerialExecutor { return executor.asUnownedSerialExecutor() }
  init(_ e: QueueExecutor) { executor = e }
  func bump() -> Int { n += 1; return n }
  nonisolated func bumpFromTheQueue() -> Int { return assumeIsolated { me in me.n += 1; return me.n } }
}

func ranks() -> String { return "\(Task.currentPriority.rawValue)/\(Task.basePriority!.rawValue)" }

/// The ranks of a task, and of a detached one, made here; not awaited, which
/// would raise them.
func started() async -> String {
  let seen = Box("")
  let gate = AsyncStream<Void>.makeStream()
  Task {
    let own = ranks()
    seen.change { $0 = "task \(own)" }
    Task.detached {
      let own = ranks()
      seen.change { $0 += " detached \(own)" }
      gate.continuation.finish()
    }
  }
  for await _ in gate.stream {}
  return seen.value
}

func conc3Cases() async -> [String] {
  var out: [String] = []
  func add(_ s: String) { out.append(s) }

  // a discarding group whose child throws
  do {
    let ended = Box(0)
    do {
      let r = try await withThrowingDiscardingTaskGroup(returning: String.self) { g in
        for _ in 0..<5 { g.addTask { do { try await Task.sleep(for: .seconds(30)) } catch { ended.change { $0 += 1 }; throw error } } }
        g.addTask { throw Boom(code: 1) }
        return "body done"
      }
      add("throwing discarding returned \(r)")
    } catch { add("throwing discarding \(error) \(ended.value)") }
  }
  // the body's error is the one thrown, and is still whole afterwards
  for _ in 0..<3 {
    do {
      try await withThrowingDiscardingTaskGroup { g in
        g.addTask { try await Task.sleep(for: .milliseconds(5)) }
        throw Boom(code: 2)
      }
    } catch { add("body threw \(error) \(error as? Boom == Boom(code: 2))") }
  }
  do {
    try await withThrowingDiscardingTaskGroup { g in
      throw Boom(code: 3)
    }
  } catch { add("empty body threw \(error)") }
  let quiet = try? await withThrowingDiscardingTaskGroup(returning: Int.self) { g in
    for _ in 0..<100 { g.addTask { await Task.yield() } }
    return 6
  }
  add("throwing discarding ok \(quiet as Any)")
  // waiting for children costs no processor time
  let before = clock()
  await withDiscardingTaskGroup { g in g.addTask { try? await Task.sleep(for: .milliseconds(400)) } }
  add("discarding waits quietly \(Double(clock() - before) / Double(CLOCKS_PER_SEC) < 0.2)")

  // results, and everything waited for
  let results = await withThrowingTaskGroup(of: Int.self, returning: [String].self) { g in
    g.addTask { 1 }
    var seen: [String] = []
    while let r = await g.nextResult() { seen.append(((try? r.get()).map { "\($0)" }) ?? "failed") }
    g.addTask { throw Boom(code: 4) }
    while let r = await g.nextResult() { seen.append(((try? r.get()).map { "\($0)" }) ?? "failed") }
    return seen
  }
  add("nextResult \(results)")

  // a raised priority
  let raised = Box<[String]>([])
  let gate = AsyncStream<Void>.makeStream()
  let low = Task(priority: .low) {
    await withTaskPriorityEscalationHandler {
      for await _ in gate.stream {}
      return Task.currentPriority == .high
    } onPriorityEscalated: { old, new in raised.change { $0.append("\(old.rawValue)>\(new.rawValue)") } }
  }
  try? await Task.sleep(for: .milliseconds(30))
  low.escalatePriority(to: .high)
  low.escalatePriority(to: .medium)
  gate.continuation.finish()
  add("escalated \(await low.value) \(raised.value)")

  // a child runs at its parent's priority, whatever it asked for itself
  for p in [TaskPriority.background, .medium, .high] {
    let seen = Box("")
    let gate = AsyncStream<Void>.makeStream()
    // nobody awaits this one, which would raise it
    Task.detached(priority: p) {
      var s = "self \(ranks())"
      for q in [nil, .low, .high] as [TaskPriority?] {
        s += await withTaskGroup(of: String.self) { g in
          g.addTask(priority: q) { ranks() }
          return " \(q?.rawValue ?? 0): \(await g.next()!)"
        }
      }
      async let mine = ranks()
      s += " let: \(await mine)"
      seen.change { $0 = s }
      gate.continuation.finish()
    }
    for await _ in gate.stream {}
    add("children of \(p.rawValue) \(seen.value)")
  }
  // unstructured tasks take what their creator was made with, detached ones the default
  let raise = Box("")
  let raising = AsyncStream<Void>.makeStream()
  let lifted = Task.detached(priority: .low) {
    while Task.currentPriority != .high { try? await Task.sleep(for: .milliseconds(1)) }
    let made = await started()
    async let mine = ranks()
    let own = ranks(), child = await mine
    raise.change { $0 = "self \(own) \(made) let: \(child)" }
    raising.continuation.finish()
  }
  lifted.escalatePriority(to: .high)
  for await _ in raising.stream {}
  add("made by a raised task \(raise.value)")
  for (p, q) in [(TaskPriority.low, TaskPriority.high), (.high, .low)] {
    let seen = Box("")
    let gate = AsyncStream<Void>.makeStream()
    Task.detached(priority: p) {
      await withTaskGroup(of: Void.self) { g in
        g.addTask(priority: q) {
          let made = await started()
          let child = await withTaskGroup(of: String.self) { g in
            g.addTask { ranks() }
            return await g.next()!
          }
          let own = ranks()
          seen.change { $0 = "self \(own) \(made) child \(child)" }
        }
      }
      gate.continuation.finish()
    }
    for await _ in gate.stream {}
    add("made by a child asking \(q.rawValue) of \(p.rawValue) \(seen.value)")
  }
  // a raise reaches what the raised task waits for, and what that waits for
  let hold = AsyncStream<Void>.makeStream()
  let last = Task.detached(priority: .background) { () -> String in
    for await _ in hold.stream {}
    return ranks()
  }
  let mid = Task.detached(priority: .background) { "\(await last.value) \(ranks())" }
  let first = Task.detached(priority: .background) { "\(await mid.value) \(ranks())" }
  try? await Task.sleep(for: .milliseconds(50))
  first.escalatePriority(to: .high)
  hold.continuation.finish()
  add("waited for by a raised task \(await first.value)")
  // a raise while children are being made reaches every one of them
  var behind = 0
  for i in 0..<3000 {
    let gate = AsyncStream<Void>.makeStream()
    let began = Box(false)
    let parent = Task.detached(priority: .low) { () -> Int in
      await withTaskGroup(of: Bool.self) { g in
        began.change { $0 = true }
        for _ in 0..<8 {
          g.addTask {
            for await _ in gate.stream {}
            return Task.currentPriority >= .high
          }
        }
        var n = 0
        for await raised in g where !raised { n += 1 }
        return n
      }
    }
    while !began.value {}
    for _ in 0..<(i % 200) { _ = began.value }
    parent.escalatePriority(to: .high)
    gate.continuation.finish()
    behind += await parent.value
  }
  add("children behind their parent \(behind)")

  // tasks that begin before the call returns
  let order = Box<[String]>([])
  let now = Task.immediate {
    order.change { $0.append("task") }
    try? await Task.sleep(for: .milliseconds(5))
    order.change { $0.append("later") }
  }
  order.change { $0.append("caller") }
  await now.value
  add("immediate \(order.value)")
  order.change { $0 = [] }
  await withTaskGroup(of: Void.self) { g in
    g.addImmediateTask { order.change { $0.append("child") } }
    order.change { $0.append("body") }
  }
  add("immediate child \(order.value)")

  // executors are asked
  for knows in [true, false] {
    let e = QueueExecutor(knows: knows)
    let a = OnQueue(e)
    let n = await a.bump()
    let m = await withCheckedContinuation { c in e.queue.async { c.resume(returning: a.bumpFromTheQueue()) } }
    add("assumed on the queue \(n) \(m) \(e.asked.value > 0)")
  }

  // cancellation handlers racing the end of what they watch
  let fired = Box(0)
  for _ in 0..<2000 {
    let words = [1, 2, 3]
    let t = Task {
      await withTaskCancellationHandler { await Task.yield() } onCancel: { fired.change { $0 += words.count } }
    }
    t.cancel()
    await t.value
  }
  add("handlers \(fired.value % 3)")

  // continuations
  let (s1, c1) = AsyncStream<Int>.makeStream()
  let (_, c2) = AsyncStream<Int>.makeStream()
  add("stream continuations \(c1 == c1) \(c1 == c2) \(Set([c1, c1, c2]).count)")
  c1.yield(with: .success(5)); c1.finish()
  for await v in s1 { add("yielded \(v)") }
  let (t1, d1) = AsyncThrowingStream<Int, Error>.makeStream()
  d1.yield(with: .success(6)); d1.yield(with: .failure(Boom(code: 7)))
  do { for try await v in t1 { add("threw later \(v)") } } catch { add("stream threw \(error)") }
  let unfolded = Box(0)
  let u = AsyncStream(unfolding: { unfolded.change { $0 += 1; return $0 < 4 ? $0 : nil } }, onCancel: nil)
  var sum = 0; for await v in u { sum += v }
  add("unfolding \(sum)")

  // task locals
  add("locals \(Where.$name.withValue("sync") { Where.name }) \(await Where.$name.withValue("async") { await Where.asked() }) \(Where.name)")
  let inherited = await Where.$name.withValue("outer") { await withTaskGroup(of: String.self) { g in g.addTask { Where.name }; return await g.next()! } }
  add("locals in a child \(inherited)")

  // sequences
  let mapped = AsyncStream<Int> { c in for i in 1...6 { c.yield(i) }; c.finish() }
  var kept: [Int] = []
  for await v in mapped.filter({ $0 % 2 == 0 }).map({ $0 * 10 }).dropFirst().prefix(2) { kept.append(v) }
  add("sequences \(kept)")
  return out
}
enum Where {
  @TaskLocal static var name = "default"
  static func asked() async -> String { await Task.yield(); return name }
}

let expected_conc3behaviour: [String] = [
  "throwing discarding Boom(code: 1) 5",
  "body threw Boom(code: 2) true",
  "body threw Boom(code: 2) true",
  "body threw Boom(code: 2) true",
  "empty body threw Boom(code: 3)",
  "throwing discarding ok Optional(6)",
  "discarding waits quietly true",
  "nextResult [\"1\", \"failed\"]",
  "escalated true [\"17>25\"]",
  "children of 9 self 9/9 0: 9/9 17: 9/17 25: 9/25 let: 9/9",
  "children of 21 self 21/21 0: 21/21 17: 21/17 25: 21/25 let: 21/21",
  "children of 25 self 25/25 0: 25/25 17: 25/17 25: 25/25 let: 25/25",
  "made by a raised task self 25/17 task 17/17 detached 21/21 let: 25/17",
  "made by a child asking 25 of 17 self 17/25 task 25/25 detached 21/21 child 17/25",
  "made by a child asking 17 of 25 self 25/17 task 17/17 detached 21/21 child 25/17",
  "waited for by a raised task 25/9 25/9 25/9",
  "children behind their parent 0",
  "immediate [\"task\", \"caller\", \"later\"]",
  "immediate child [\"child\", \"body\"]",
  "assumed on the queue 42 43 false",
  "assumed on the queue 42 43 true",
  "handlers 0",
  "stream continuations true false 2",
  "yielded 5",
  "threw later 6",
  "stream threw Boom(code: 7)",
  "unfolding 6",
  "locals sync async default",
  "locals in a child outer",
  "sequences [40, 60]",
]

func conc3behaviourCompare(_ got: [String]) -> Int {
  if got.count != expected_conc3behaviour.count {
    print("conc3behaviour: \(got.count) cases, \(expected_conc3behaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_conc3behaviour).enumerated() where g != e {
    print("conc3behaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}

@_silgen_name("swl_conc3behaviour_finish") func conc3behaviourFinish(_ bad: Int)

@_silgen_name("swl_conc3behaviour_start")
public func conc3behaviourStart() {
  // not at the main thread's priority, which awaiting would pass on
  Task.detached(priority: .high) { conc3behaviourFinish(conc3behaviourCompare(await conc3Cases())) }
}
