// Concurrency: Duration and clocks, AsyncThrowingStream and buffering
// policies, termination, cancellation and its handlers, task groups (order,
// throwing, cancelled, discarding), continuations, priorities and async let,
// against Swift 6.3 on Linux (expected strings made by running the same cases
// there).
import Dispatch

struct Boom: Error, Equatable { let code: Int }
actor Counter { var n = 0; func bump() -> Int { n += 1; return n } }
final class Flag: @unchecked Sendable { var set = false }

func conc2Cases() async -> [String] {
  var out: [String] = []
  func add(_ s: String) { out.append(s) }
  // Duration arithmetic and descriptions
  let d1: Duration = .seconds(2) + .milliseconds(500)
  add("\(d1) \(d1.components.seconds) \(d1.components.attoseconds) \(d1 * 2) \(d1 / 5) \(d1 / .milliseconds(250)) \(Duration.zero) \(Duration.seconds(1.5)) \(Duration.microseconds(-3))")
  add("\(Duration.seconds(1) < .milliseconds(1001)) \(Duration.nanoseconds(1) == .microseconds(0.001)) \(Duration.seconds(3) - .seconds(5)) \(Duration(secondsComponent: 1, attosecondsComponent: 5))")
  // clocks
  let clock = ContinuousClock()
  let start = clock.now
  try? await Task.sleep(for: .milliseconds(20))
  let elapsed = clock.now - start
  add("continuous \(elapsed >= .milliseconds(20)) \(elapsed < .seconds(2)) \(clock.minimumResolution <= .milliseconds(1)) \(start < start.advanced(by: .nanoseconds(1))) \(start.duration(to: start.advanced(by: .seconds(1))))")
  let measured = await SuspendingClock().measure { try? await Task.sleep(for: .milliseconds(10)) }
  add("suspending \(measured >= .milliseconds(10)) \(measured < .seconds(2))")
  try? await Task.sleep(until: .now + .milliseconds(5), clock: .continuous)
  add("sleep until done")
  // AsyncThrowingStream
  let ts = AsyncThrowingStream<Int, Error> { c in c.yield(1); c.yield(2); c.finish(throwing: Boom(code: 7)) }
  var got: [Int] = []; var caught = "none"
  do { for try await v in ts { got.append(v) } } catch let b as Boom { caught = "boom \(b.code)" } catch { caught = "other" }
  add("throwing stream \(got) \(caught)")
  let (stream, cont) = AsyncThrowingStream<String, Error>.makeStream(bufferingPolicy: .bufferingNewest(2))
  cont.yield("a"); cont.yield("b"); cont.yield("c"); cont.finish()
  var newest: [String] = []
  do { for try await s in stream { newest.append(s) } } catch {}
  add("buffering newest \(newest)")
  let (s2, c2) = AsyncStream<Int>.makeStream(bufferingPolicy: .bufferingOldest(2))
  let r1 = c2.yield(1), r2 = c2.yield(2), r3 = c2.yield(3); c2.finish()
  let r4 = c2.yield(4)
  var oldest: [Int] = []; for await v in s2 { oldest.append(v) }
  func yr<T>(_ r: AsyncStream<T>.Continuation.YieldResult) -> String { switch r { case .enqueued(let n): return "enq\(n)"; case .dropped(let v): return "drop\(v)"; case .terminated: return "term"; @unknown default: return "?" } }
  add("buffering oldest \(oldest) \(yr(r1)) \(yr(r2)) \(yr(r3)) \(yr(r4))")
  var terminated = "no"
  let s3 = AsyncStream<Int> { c in c.onTermination = { t in if case .finished = t { terminated = "finished" } else { terminated = "cancelled" } }; c.yield(5); c.finish() }
  for await _ in s3 {}
  add("onTermination \(terminated)")
  // cancellation
  let flag = Flag()
  let t = Task { () -> String in
    do { try await Task.sleep(for: .seconds(10)); return "slept" } catch is CancellationError { flag.set = true; return "cancelled \(Task.isCancelled)" } catch { return "other" }
  }
  t.cancel()
  add("cancel \(await t.value) \(flag.set) \(t.isCancelled)")
  let handled = await Task { () -> String in
    await withTaskCancellationHandler { () -> String in
      withUnsafeCurrentTask { $0?.cancel() }
      return "op \(Task.isCancelled)"
    } onCancel: { flag.set = false }
  }.value
  add("cancellation handler \(handled) \(flag.set)")
  let checked: String = await Task { do { try Task.checkCancellation(); return "ok" } catch { return "threw" } }.value
  add("checkCancellation \(checked)")
  // task groups
  let order = await withTaskGroup(of: Int.self, returning: [Int].self) { g in
    for i in [30, 10, 20] { g.addTask { try? await Task.sleep(for: .milliseconds(i)); return i } }
    var seen: [Int] = []
    while let v = await g.next() { seen.append(v) }
    return seen
  }
  add("group order \(order)")
  let partial = await withThrowingTaskGroup(of: Int.self, returning: String.self) { g in
    g.addTask { 1 }
    g.addTask { throw Boom(code: 2) }
    var total = 0
    do { for try await v in g { total += v } } catch let b as Boom { return "threw \(b.code) after \(total <= 1)" } catch { return "other" }
    return "no throw \(total)"
  }
  add("throwing group \(partial)")
  let cancelledGroup = await withTaskGroup(of: Bool.self, returning: [Bool].self) { g in
    g.cancelAll()
    let added = g.addTaskUnlessCancelled { true }
    var r: [Bool] = [added]
    for await v in g { r.append(v) }
    r.append(g.isCancelled)
    return r
  }
  add("group cancelled \(cancelledGroup)")
  let counter = Counter()
  await withDiscardingTaskGroup { g in for _ in 0..<50 { g.addTask { _ = await counter.bump() } } }
  add("discarding \(await counter.n)")
  let empty = await withTaskGroup(of: Int.self) { g in await g.next() }
  add("empty group \(empty as Any) \(await withTaskGroup(of: Int.self) { g in g.isEmpty })")
  // continuations
  let v1 = await withCheckedContinuation { (c: CheckedContinuation<Int, Never>) in DispatchQueue.global().async { c.resume(returning: 11) } }
  let v2: Result<Int, Error> = await { do { return .success(try await withCheckedThrowingContinuation { (c: CheckedContinuation<Int, Error>) in c.resume(throwing: Boom(code: 3)) }) } catch { return .failure(error) } }()
  let v3 = await withUnsafeContinuation { (c: UnsafeContinuation<String, Never>) in c.resume(returning: "u") }
  let v4 = await withCheckedContinuation { (c: CheckedContinuation<Int, Never>) in c.resume(with: .success(4)) }
  add("continuations \(v1) \((try? v2.get()) as Any) \(v3) \(v4)")
  // priorities and task info
  let prio = await Task(priority: .high) { Task.currentPriority >= .medium }.value
  add("priority \(prio) \(TaskPriority.high > .low) \(TaskPriority.userInitiated == .high) \(TaskPriority.utility == .low) \(TaskPriority.medium.rawValue) \(TaskPriority.background.rawValue)")
  let det = await Task.detached { Task.isCancelled }.value
  add("detached \(det) \(Task<Int, Never>.self == Task<Int, Never>.self)")
  // async let and sequences of async work
  async let a = Task { 1 }.value
  async let b = Task { 2 }.value
  let (x, y) = await (a, b)
  add("async let \(x + y)")
  // yield and isCancelled outside tasks
  await Task.yield()
  add("main yield done \(Task.isCancelled)")
  return out
}

let expected_conc2behaviour: [String] = [
  "2.5 seconds 2 500000000000000000 5.0 seconds 0.5 seconds 10.0 0.0 seconds 1.5 seconds -3e-06 seconds",
  "true true -2.0 seconds 1.0 seconds",
  "continuous true true true true 1.0 seconds",
  "suspending true true",
  "sleep until done",
  "throwing stream [1, 2] boom 7",
  "buffering newest [\"b\", \"c\"]",
  "buffering oldest [1, 2] enq1 enq0 drop3 term",
  "onTermination finished",
  "cancel cancelled true true true",
  "cancellation handler op true false",
  "checkCancellation ok",
  "group order [10, 20, 30]",
  "throwing group threw 2 after true",
  "group cancelled [false, true]",
  "discarding 50",
  "empty group nil true",
  "continuations 11 nil u 4",
  "priority true true true true 21 9",
  "detached false true",
  "async let 3",
  "main yield done false",
]


func conc2behaviourCompare(_ got: [String]) -> Int {
  if got.count != expected_conc2behaviour.count {
    print("conc2behaviour: \(got.count) cases, \(expected_conc2behaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_conc2behaviour).enumerated() where g != e {
    print("conc2behaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}

@_silgen_name("swl_conc2behaviour_finish") func conc2behaviourFinish(_ bad: Int)

@_silgen_name("swl_conc2behaviour_start")
public func conc2behaviourStart() {
  Task { conc2behaviourFinish(conc2behaviourCompare(await conc2Cases())) }
}
