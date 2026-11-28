// Concurrency results that don't depend on scheduling (async let, task
// groups, actors, AsyncStream and its operators, task locals,
// cancellation, continuations, errors), against Swift 6.3 on Linux
// (expected strings made by running the same cases there).
actor Counter {
  var value = 0
  func add(_ n: Int) -> Int { value += n; return value }
}
enum Oops: Error { case bad(Int) }
enum Context { @TaskLocal static var name = "none" }

func square(_ n: Int) async -> Int { await Task.yield(); return n * n }

func concurrencyCases() async -> [String] {
  var out: [String] = []
  func add(_ s: String) { out.append(s) }
  async let a = square(3)
  async let b = square(4)
  add("async let \(await a + b)")
  let sum = await withTaskGroup(of: Int.self) { g -> Int in
    for i in 1...10 { g.addTask { await square(i) } }
    var t = 0
    for await v in g { t += v }
    return t
  }
  add("group \(sum)")
  let collected = await withTaskGroup(of: (Int, String).self) { g -> [String] in
    for i in 0..<5 { g.addTask { (i, "item\(i)") } }
    var r: [(Int, String)] = []
    for await p in g { r.append(p) }
    return r.sorted { $0.0 < $1.0 }.map { $0.1 }
  }
  add(collected.joined(separator: ","))
  do {
    _ = try await withThrowingTaskGroup(of: Int.self) { g -> Int in
      g.addTask { throw Oops.bad(7) }
      g.addTask { 1 }
      var t = 0
      for try await v in g { t += v }
      return t
    }
    add("no error")
  } catch { add("thrown \(error)") }
  let counter = Counter()
  await withTaskGroup(of: Void.self) { g in for _ in 0..<100 { g.addTask { _ = await counter.add(1) } } }
  add("actor \(await counter.value)")
  let stream = AsyncStream<Int> { c in for i in 1...6 { c.yield(i) }; c.finish() }
  var items: [Int] = []
  for await v in stream.map({ $0 * 10 }).filter({ $0 % 20 == 0 }).prefix(2) { items.append(v) }
  add("stream \(items)")
  let s2 = AsyncStream<Int> { c in for i in 1...5 { c.yield(i) }; c.finish() }
  add("reduce \(await s2.reduce(0, +))")
  let s3 = AsyncStream<String> { c in ["x", "", "y"].forEach { c.yield($0) }; c.finish() }
  add("first \(String(describing: await s3.first { !$0.isEmpty }))")
  let s4 = AsyncStream<Int?> { c in [1, nil, 3].forEach { c.yield($0) }; c.finish() }
  var compact: [Int] = []
  for await v in s4.compactMap({ $0 }) { compact.append(v) }
  add("compactMap \(compact)")
  let (s5, cont) = AsyncStream<Int>.makeStream()
  Task { for i in 0..<3 { cont.yield(i) }; cont.finish() }
  var made: [Int] = []
  for await v in s5 { made.append(v) }
  add("makeStream \(made)")
  let throwing = AsyncThrowingStream<Int, Error> { c in c.yield(1); c.finish(throwing: Oops.bad(2)) }
  var got: [Int] = []
  do { for try await v in throwing { got.append(v) } } catch { add("throwing stream \(got) \(error)") }
  let r = await Context.$name.withValue("outer") { () async -> String in
    let inner = await Task { Context.name }.value
    let detached = await Task.detached { Context.name }.value
    return "\(Context.name) \(inner) \(detached)"
  }
  add("tasklocal \(r) \(Context.name)")
  let t = Task { () -> String in
    try? await Task.sleep(nanoseconds: 5_000_000_000)
    return Task.isCancelled ? "cancelled" : "finished"
  }
  t.cancel()
  add("cancel \(await t.value)")
  let checked: Bool = await withCheckedContinuation { c in DispatchLikeResume.later { c.resume(returning: true) } }
  add("continuation \(checked)")
  do {
    let v: Int = try await withCheckedThrowingContinuation { c in c.resume(throwing: Oops.bad(9)) }
    add("value \(v)")
  } catch { add("continuation threw \(error)") }
  let results = await withTaskGroup(of: Int.self, returning: [Int].self) { g in
    for i in [3, 1, 2] { g.addTask { i } }
    return await g.reduce(into: []) { $0.append($1) }.sorted()
  }
  add("group reduce \(results)")
  add("detached \(await Task.detached(priority: .low) { 41 + 1 }.value)")
  let unstructured = Task<Int, Error> { throw Oops.bad(3) }
  do { _ = try await unstructured.value } catch { add("task error \(error)") }
  return out
}

enum DispatchLikeResume {
  static func later(_ f: @escaping @Sendable () -> Void) { Task { f() } }
}

let expectedConcurrency: [String] = [
  "async let 25",
  "group 385",
  "item0,item1,item2,item3,item4",
  "thrown bad(7)",
  "actor 100",
  "stream [20, 40]",
  "reduce 15",
  "first Optional(\"x\")",
  "compactMap [1, 3]",
  "makeStream [0, 1, 2]",
  "throwing stream [1] bad(2)",
  "tasklocal outer outer none none",
  "cancel cancelled",
  "continuation true",
  "continuation threw bad(9)",
  "group reduce [1, 2, 3]",
  "detached 42",
  "task error bad(3)",
]

@_silgen_name("swl_concbehaviour_finish") func finish(_ bad: Int)

@_silgen_name("swl_concbehaviour_start")
public func startConcurrencyCases() {
  Task {
    let got = await concurrencyCases()
    var bad = 0
    if got.count != expectedConcurrency.count {
      print("concbehaviour: \(got.count) cases, \(expectedConcurrency.count) expected")
      for (i, g) in got.enumerated() { print(i, g.debugDescription) }
      bad = 1
    } else {
      for (i, (g, e)) in zip(got, expectedConcurrency).enumerated() where g != e {
        print("concbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
        bad += 1
      }
    }
    finish(bad)
  }
}
