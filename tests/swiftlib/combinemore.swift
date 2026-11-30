// The rest of Combine's operators: the throwing variants, reductions,
// append/prepend, replaceEmpty, retry, timeout, subscribe(on:), buffer,
// multicast and makeConnectable, print, encode/decode, Record, three-way
// combineLatest and zip, and `values` (expected results are Combine's
// documented behaviour).
import Combine
import Dispatch
import Foundation

struct Oops: Error, Equatable { let n: Int }

func rec<P: Publisher>(_ p: P) -> String {
  var out: [String] = []
  let c = p.sink(receiveCompletion: { c in
    switch c {
    case .finished: out.append("done")
    case .failure(let e): out.append("fail(\(e))")
    }
  }, receiveValue: { out.append("\($0)") })
  _ = c
  return out.joined(separator: " ")
}

final class Lines: TextOutputStream { var text = ""; func write(_ s: String) { text += s } }

@_silgen_name("swl_combinemore_all") public func combineMoreAll() -> Int {
  var bad = 0, bit = 0
  func check(_ got: String, _ want: String) {
    if got != want { print("combinemore \(bit): \(got.debugDescription), want \(want.debugDescription)"); bad += 1 }
    bit += 1
  }
  let p = [3, 1, 2].publisher
  check(rec(p.tryMap { v -> Int in if v == 1 { throw Oops(n: 1) }; return v * 10 }), "30 fail(Oops(n: 1))")
  check(rec(p.tryFilter { $0 > 1 }), "3 2 done")
  check(rec(p.tryFilter { v -> Bool in if v == 2 { throw Oops(n: 2) }; return true }), "3 1 fail(Oops(n: 2))")
  check(rec(["1", "x", "3"].publisher.tryCompactMap { Int($0) }), "1 3 done")
  check(rec(p.tryDrop { $0 > 2 }), "1 2 done")
  check(rec(p.tryPrefix { $0 > 2 }), "3 done")
  check(rec(p.tryFirst { $0 < 3 }) + " | " + rec(p.tryLast { $0 > 1 }) + " | " + rec(p.last(where: { $0 > 1 })), "1 done | 2 done | 2 done")
  check(rec([1, 1, 2, 2, 1].publisher.tryRemoveDuplicates { $0 == $1 }), "1 2 1 done")
  check(rec(p.tryScan(0) { $0 + $1 }), "3 4 6 done")
  check(rec(p.reduce(0, +)) + " | " + rec(p.tryReduce(1) { $0 * $1 }), "6 done | 6 done")
  check(rec(p.count()) + " | " + rec(Empty<Int, Never>().count()), "3 done | 0 done")
  check(rec(p.min()) + " | " + rec(p.max()) + " | " + rec(p.tryMin { $0 < $1 }) + " | " + rec(p.tryMax { $0 < $1 }), "1 done | 3 done | 1 done | 3 done")
  check(rec(p.contains(2)) + " | " + rec(p.contains(9)) + " | " + rec(p.contains { $0 > 2 }) + " | " + rec(p.tryContains { $0 > 5 }), "true done | false done | true done | false done")
  check(rec(p.allSatisfy { $0 > 0 }) + " | " + rec(p.allSatisfy { $0 > 1 }) + " | " + rec(p.tryAllSatisfy { $0 < 9 }), "true done | false done | true done")
  check(rec([1, 2].publisher.append(3, 4).prepend(0)) + " | " + rec(Just(5).append([6, 7]).prepend(Just(4))), "0 1 2 3 4 done | 4 5 6 7 done")
  check(rec(Empty<Int, Never>().replaceEmpty(with: 7)) + " | " + rec(Just(1).replaceEmpty(with: 7)), "7 done | 1 done")
  // retry: fails twice, then gives a value
  var attempts = 0
  let flaky = Deferred { () -> AnyPublisher<String, Oops> in
    attempts += 1
    return attempts < 3 ? Fail(error: Oops(n: attempts)).eraseToAnyPublisher() : Just("ok").setFailureType(to: Oops.self).eraseToAnyPublisher()
  }
  check(rec(flaky.retry(5)) + " \(attempts)", "ok done 3")
  attempts = 0
  check(rec(flaky.retry(1)) + " \(attempts)", "fail(Oops(n: 2)) 2")
  check(rec(Fail<Int, Oops>(error: Oops(n: 9)).tryCatch { _ in Just(1) }) + " | " +
        rec(Fail<Int, Oops>(error: Oops(n: 9)).tryCatch { e -> Just<Int> in throw Oops(n: e.n + 1) }), "1 done | fail(Oops(n: 10))")
  // coding
  struct Point: Codable, Equatable { var x: Int }
  check(rec(Just(Point(x: 3)).encode(encoder: JSONEncoder()).decode(type: Point.self, decoder: JSONDecoder()).map(\.x)), "3 done")
  check(rec(Just(Data("nope".utf8)).decode(type: Point.self, decoder: JSONDecoder()).map(\.x).replaceError(with: -1)), "-1 done")
  // Record
  check(rec(Record<Int, Oops>(output: [1, 2], completion: .failure(Oops(n: 4)))) + " | " +
        rec(Record<Int, Never> { r in r.receive(5); r.receive(completion: .finished) }), "1 2 fail(Oops(n: 4)) | 5 done")
  // three and four at a time
  check(rec(Just(1).combineLatest(Just("a"), Just(true)).map { "\($0.0)\($0.1)\($0.2)" }) + " | " +
        rec([1, 2].publisher.zip([3, 4].publisher, [5, 6].publisher) { $0 + $1 + $2 }), "1atrue done | 9 12 done")
  // buffer passes everything when the downstream asks for it
  check(rec((1...5).publisher.buffer(size: 2, prefetch: .byRequest, whenFull: .dropNewest)), "1 2 3 4 5 done")
  // multicast: both subscribers see the values, once connected
  let source = PassthroughSubject<Int, Never>()
  let shared = source.multicast { PassthroughSubject<Int, Never>() }
  var a: [Int] = [], b: [Int] = []
  let ca = shared.sink { a.append($0) }, cb = shared.sink { b.append($0) }
  source.send(1)
  let link = shared.connect()
  source.send(2); source.send(3)
  check("\(a) \(b)", "[2, 3] [2, 3]")
  link.cancel(); _ = (ca, cb)
  let made = [7, 8].publisher.makeConnectable()
  var m: [Int] = []
  let cm = made.sink { m.append($0) }
  let before = m.count
  let mlink = made.connect()
  check("\(before) \(m)", "0 [7, 8]")
  _ = (cm, mlink)
  // print
  let lines = Lines()
  _ = rec(Just(1).print("p", to: lines))
  check(lines.text, "p: receive subscription: (Just)\np: request unlimited\np: receive value: (1)\np: receive finished\n")
  // timeout on a queue
  let q = DispatchQueue(label: "combinemore")
  let silent = PassthroughSubject<Int, Oops>()
  var timedOut: [String] = []
  let ct = silent.timeout(.milliseconds(50), scheduler: q, customError: { Oops(n: 0) })
    .sink(receiveCompletion: { timedOut.append("\($0)") }, receiveValue: { _ in })
  Thread.sleep(forTimeInterval: 0.3)
  check(q.sync { timedOut.joined() }, "failure(combinemore.Oops(n: 0))")
  _ = ct
  // subscribe(on:)
  var onQueue: [Int] = []
  let cs = [1, 2].publisher.subscribe(on: q).sink { v in onQueue.append(v) }
  Thread.sleep(forTimeInterval: 0.1)
  check("\(q.sync { onQueue })", "[1, 2]")
  _ = cs
  // values, as an async sequence
  let done = DispatchSemaphore(value: 0)
  var collected: [Int] = []
  Task {
    for await v in [4, 5, 6].publisher.values { collected.append(v) }
    do { for try await v in Fail<Int, Oops>(error: Oops(n: 1)).prepend(9).values { collected.append(v) } } catch { collected.append(-1) }
    done.signal()
  }
  _ = done.wait(timeout: .now() + 3)
  check("\(collected)", "[4, 5, 6, 9, -1]")
  return bad
}
