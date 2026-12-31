// Objective-C exceptions raised inside async functions, whose frames mark
// the frame pointer they save.
import Foundation

@_silgen_name("swl_check") func check(_ ok: Bool, _ line: Int)
@_silgen_name("swl_try") func attempt(_ body: @convention(block) () -> Void) -> Int
@_silgen_name("swl_sees_try") func seesTry() -> Int
@_silgen_name("swl_done") func done() -> Never

/// Runs each job at once inside swl_try, and says when a job raised.
final class TryingExecutor: SerialExecutor, @unchecked Sendable {
  let queue = DispatchQueue(label: "trying")
  let raised: @Sendable (Int) -> Void
  init(_ raised: @escaping @Sendable (Int) -> Void) { self.raised = raised }
  func enqueue(_ job: consuming ExecutorJob) {
    let unowned = UnownedJob(job)
    let me = asUnownedSerialExecutor()
    queue.async {
      let result = attempt { unowned.runSynchronously(on: me) }
      if result != 0 { self.raised(result) }
    }
  }
  func asUnownedSerialExecutor() -> UnownedSerialExecutor { UnownedSerialExecutor(ordinary: self) }
}

// One function each, with an ordinary one before and after them. A linker
// gives all five one unwind entry.
nonisolated(unsafe) var sink = 0
@inline(never) func fault() { sink = NSArray().object(at: 3) as! Int }
@inline(never) func plainBefore(_ unused: Int) { fault(); sink += 9 }
@inline(never) nonisolated(nonsending) func first() async { fault(); sink += 1 }
@inline(never) nonisolated(nonsending) func second() async { fault(); sink += 2 }
@inline(never) nonisolated(nonsending) func third() async { fault(); sink += 3 }
@inline(never) func plainAfter(_ unused: Int) { fault(); sink += 8 }

actor Raiser {
  let executor: TryingExecutor
  nonisolated var unownedExecutor: UnownedSerialExecutor { executor.asUnownedSerialExecutor() }
  init(_ executor: TryingExecutor) { self.executor = executor }

  /// Has a frame of its own between the async one and the exception.
  @inline(never) func item(_ list: NSArray, _ index: Int) -> Any { list.object(at: index) }
  @inline(never) func deeper(_ index: Int, _ text: String) async -> String {
    let before = text + "!"
    await Task.yield()
    let found = item([before] as NSArray, index)
    await Task.yield()
    return "\(found)"
  }
  func raise(_ index: Int) async -> String {
    check(seesTry() == 3, #line)
    await Task.yield()
    check(seesTry() == 3, #line)
    return await deeper(index, "text \(index)")
  }
  func neighbours(_ which: Int) async {
    await Task.yield()
    switch which {
    case 0: plainBefore(4)
    case 1: await first()
    case 2: await second()
    case 3: await third()
    default: plainAfter(5)
    }
    check(false, #line)
  }
}

@_cdecl("swl_catch") func catching() {
  Task.detached {
    let fine = TryingExecutor { _ in check(false, #line) }
    check(await Raiser(fine).raise(0) == "text 0!", #line)
    for _ in 0..<20 {
      let result = await withCheckedContinuation { (got: CheckedContinuation<Int, Never>) in
        let raiser = Raiser(TryingExecutor { got.resume(returning: $0) })
        Task.detached { _ = await raiser.raise(5) }
      }
      check(result == 1, #line)
    }
    for which in 0..<5 {
      let result = await withCheckedContinuation { (got: CheckedContinuation<Int, Never>) in
        let raiser = Raiser(TryingExecutor { got.resume(returning: $0) })
        Task.detached { await raiser.neighbours(which) }
      }
      check(result == 1, #line)
    }
    done()
  }
}

@_cdecl("swl_uncaught") func uncaught() {
  Task.detached {
    await Task.yield()
    _ = NSArray().object(at: 5)
    done()
  }
}
