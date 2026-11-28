// Combine's operators and their subscriptions: values, completions and
// cancellation through map, filter, compactMap, removeDuplicates, scan,
// prefix/first/last, collect, merge, combineLatest, zip, flatMap,
// switchToLatest, catch, replaceError, mapError, Future, Deferred, Empty,
// Fail and sequences; and that a cancelled or dropped chain lets go of its
// upstream (expected results are Combine's documented behaviour).
import Combine
import Foundation

struct Boom: Error, Equatable { let code: Int }

func record<P: Publisher>(_ p: P) -> String {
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

@_silgen_name("swl_combinebehaviour_all") public func combineAll() -> Int {
  var bad = 0
  func check(_ got: String, _ want: String, _ bit: Int) {
    if got != want { print("combine \(bit): \(got.debugDescription), want \(want.debugDescription)"); bad |= 1 << bit }
  }
  check(record([1, 2, 3, 4].publisher.map { $0 * 10 }.filter { $0 > 10 }), "20 30 40 done", 0)
  check(record(["1", "x", "3"].publisher.compactMap { Int($0) }), "1 3 done", 1)
  check(record([1, 1, 2, 2, 1].publisher.removeDuplicates()), "1 2 1 done", 2)
  check(record([1, 2, 3].publisher.scan(0, +)), "1 3 6 done", 3)
  check(record((1...10).publisher.prefix(3)), "1 2 3 done", 4)
  check(record((1...10).publisher.first(where: { $0 > 4 })), "5 done", 5)
  check(record([3, 4, 5].publisher.last()), "5 done", 6)
  check(record([1, 2, 3].publisher.collect()), "[1, 2, 3] done", 7)
  check(record([1, 2, 3, 4, 5].publisher.collect(2)), "[1, 2] [3, 4] [5] done", 8)
  check(record([1, 2, 3, 4].publisher.dropFirst(2)), "3 4 done", 9)
  check(record([1, 2, 5, 1].publisher.drop(while: { $0 < 3 })), "5 1 done", 10)
  check(record([1, 2, 5, 1].publisher.prefix(while: { $0 < 3 })), "1 2 done", 11)
  check(record(Fail<Int, Boom>(error: Boom(code: 1)).replaceError(with: 7)), "7 done", 12)
  check(record(Fail<Int, Boom>(error: Boom(code: 1)).catch { _ in Just(9) }), "9 done", 13)
  check(record(Fail<Int, Boom>(error: Boom(code: 2)).mapError { Boom(code: $0.code * 10) }), "fail(Boom(code: 20))", 14)
  check(record(Empty<Int, Never>()), "done", 15)
  check(record(Deferred { Just(42) }), "42 done", 16)
  check(record(Future<Int, Never> { promise in promise(.success(5)) }), "5 done", 17)
  check(record(Just(1).merge(with: Just(2))), "1 2 done", 18)

  // subjects with merge, combineLatest and zip
  let a = PassthroughSubject<Int, Never>(), b = PassthroughSubject<String, Never>()
  var latest: [String] = []
  let c1 = a.combineLatest(b).sink { latest.append("\($0.0)\($0.1)") }
  a.send(1); b.send("x"); a.send(2); b.send("y")
  check(latest.joined(separator: " "), "1x 2x 2y", 19)
  var zipped: [String] = []
  let c2 = a.zip(b).sink { zipped.append("\($0.0)\($0.1)") }
  a.send(3); a.send(4); b.send("p"); b.send("q"); b.send("r")
  check(zipped.joined(separator: " "), "3p 4q", 20)
  _ = (c1, c2)

  // flatMap and switchToLatest
  var flat: [Int] = []
  let c3 = [1, 2].publisher.flatMap { n in [n, n * 100].publisher }.sink { flat.append($0) }
  check(flat.map(String.init).joined(separator: " "), "1 100 2 200", 21)
  let outer = PassthroughSubject<PassthroughSubject<Int, Never>, Never>()
  let i1 = PassthroughSubject<Int, Never>(), i2 = PassthroughSubject<Int, Never>()
  var switched: [Int] = []
  let c4 = outer.switchToLatest().sink { switched.append($0) }
  outer.send(i1); i1.send(1); outer.send(i2); i1.send(2); i2.send(3)
  check(switched.map(String.init).joined(separator: " "), "1 3", 22)
  _ = (c3, c4)

  // cancelling the downstream cancels the upstream; dropping the
  // cancellable does too, and the chain lets go of what it held
  var cancelled = 0
  let subject = PassthroughSubject<Int, Never>()
  var got: [Int] = []
  var c5: AnyCancellable? = subject.handleEvents(receiveCancel: { cancelled += 1 }).map { $0 + 1 }.sink { got.append($0) }
  subject.send(1)
  c5?.cancel()
  subject.send(2)
  check("\(got) \(cancelled)", "[2] 1", 23)
  final class Probe { static var deinits = 0; deinit { Probe.deinits += 1 } }
  do {
    let probe = Probe()
    var c6: AnyCancellable? = subject.map { [probe] v in (v, probe) }.sink { _ in }
    _ = c6
    c6 = nil
  }
  check("\(Probe.deinits)", "1", 24)
  c5 = nil

  // @Published and ObservableObject
  final class Model: ObservableObject { @Published var count = 0 }
  var counts: [Int] = []
  var changes = 0
  let model = Model()
  let c7 = model.$count.sink { counts.append($0) }
  let c8 = model.objectWillChange.sink { changes += 1 }
  model.count = 1
  model.count = 2
  check("\(counts) \(changes)", "[0, 1, 2] 2", 25)
  _ = (c7, c8)
  return bad
}
