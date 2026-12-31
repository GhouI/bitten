// Many-input publishers under threads and changing demand, a subscription
// always before an end, sequences described only when asked, races with
// cancel, timers. By the helper that reviewed the change.
import Foundation
import Dispatch
import Combine

var bad = 0
func check(_ ok: Bool, _ what: String) { if !ok { bad += 1 }; if !ok { print("combinethreads:", what) } }
enum E: Error { case one }

/// Records the order of the calls it gets.
final class Rec<I, F: Error>: Subscriber {
  var log: [String] = []
  var sub: Subscription?
  let first: Subscribers.Demand
  var onValue: ((I) -> Subscribers.Demand)?
  init(_ d: Subscribers.Demand = .unlimited) { first = d }
  func receive(subscription s: Subscription) { log.append("sub"); sub = s; if first > .none { s.request(first) } }
  func receive(_ i: I) -> Subscribers.Demand { log.append("\(i)"); return onValue?(i) ?? .none }
  func receive(completion c: Subscribers.Completion<F>) { if case .finished = c { log.append("fin") } else { log.append("fail") } }
}
/// Runs two feeders at once and reports whether the receiver was ever inside itself.
func overlap(_ n: Int, _ build: (PassthroughSubject<Int, Never>, PassthroughSubject<Int, Never>, @escaping () -> Void) -> AnyCancellable) -> (Int, Int) {
  let a = PassthroughSubject<Int, Never>(), b = PassthroughSubject<Int, Never>()
  let l = NSLock(); var inside = 0, over = 0, count = 0
  let c = build(a, b) {
    l.lock(); inside += 1; if inside > 1 { over += 1 }; count += 1; l.unlock()
    var x = 0; for i in 0..<200 { x &+= i }; if x == -1 { print(x) }
    l.lock(); inside -= 1; l.unlock()
  }
  let g = DispatchGroup()
  for s in [a, b] { DispatchQueue.global().async(group: g) { for i in 0..<n { s.send(i) } } }
  g.wait(); c.cancel()
  return (count, over)
}

struct Told: CustomStringConvertible {
  nonisolated(unsafe) static var times = 0
  var description: String { Told.times += 1; return "told" }
}

@_silgen_name("swl_combinethreads_all") public func combineThreadsAll() -> Int {
  // 1. order: subscription always first
  let r1 = Rec<Int, Never>(); [1, 2, 3].publisher.prefix(untilOutputFrom: Just(9)).receive(subscriber: r1)
  check(r1.log == ["sub", "fin"], "prefix(until: Just) \(r1.log)")
  let r2 = Rec<Int, Never>(); [1, 2, 3].publisher.drop(untilOutputFrom: Empty<Int, Never>()).receive(subscriber: r2)
  check(r2.log == ["sub", "fin"], "drop(until: Empty) \(r2.log)")
  let r2b = Rec<Int, E>(); [1, 2].publisher.setFailureType(to: E.self).drop(untilOutputFrom: Fail<Int, E>(error: .one)).receive(subscriber: r2b)
  check(r2b.log == ["sub", "fail"], "drop(until: Fail) \(r2b.log)")
  let cv = CurrentValueSubject<Int, Never>(5)
  let r2c = Rec<Int, Never>(); [1, 2, 3].publisher.prefix(untilOutputFrom: cv).receive(subscriber: r2c)
  check(r2c.log == ["sub", "fin"], "prefix(until: CurrentValueSubject) \(r2c.log)")

  // 2. big arrays
  let big = Array(0..<1_000_000)
  var got = 0
  big.publisher.first().sink { got = $0 + 1 }.cancel()
  check(got == 1, "first() of a million")
  let told = Rec<Told, Never>(); [Told(), Told()].publisher.receive(subscriber: told); told.log = []
  let quiet = Rec<Told, Never>(.none); [Told(), Told()].publisher.receive(subscriber: quiet)
  Told.times = 0
  for _ in 0..<10 { [Told(), Told()].publisher.sink { _ in }.cancel() }
  check(Told.times == 0, "subscribing described the elements \(Told.times) times")
  check("\(quiet.sub!)" == "[told, told]" && Told.times == 2, "a sequence's subscription is \(quiet.sub!)")

  // 3. two threads at once
  let m = overlap(100_000) { a, b, hit in a.merge(with: b).sink { _ in hit() } }
  check(m.0 == 200_000 && m.1 == 0, "merge from two threads: \(m.0) values, \(m.1) overlapping")
  let cl = overlap(100_000) { a, b, hit in a.combineLatest(b).sink { _ in hit() } }
  check(cl.1 == 0, "combineLatest from two threads: \(cl.0) values, \(cl.1) overlapping")
  let z = overlap(100_000) { a, b, hit in a.zip(b).sink { _ in hit() } }
  check(z.0 == 100_000 && z.1 == 0, "zip from two threads: \(z.0) values, \(z.1) overlapping")
  let fm = overlap(100_000) { a, b, hit in [a, b].publisher.flatMap { $0 }.sink { _ in hit() } }
  check(fm.0 == 200_000 && fm.1 == 0, "flatMap from two threads: \(fm.0) values, \(fm.1) overlapping")

  let sw = overlap(100_000) { a, b, hit in
    let outer = PassthroughSubject<PassthroughSubject<Int, Never>, Never>()
    let c = outer.switchToLatest().sink { _ in hit() }
    outer.send(a); outer.send(b)
    return c
  }
  check(sw.0 == 100_000 && sw.1 == 0, "switchToLatest from two threads: \(sw.0) values, \(sw.1) overlapping")
  // one at a time from both sides of a zip, asked from inside the receiver
  do {
    let r = Rec<(Int, Int), Never>(.max(1)); r.onValue = { _ in .max(1) }
    Array(0..<50_000).publisher.zip(Array(0..<60_000).publisher).receive(subscriber: r)
    check(r.log.count == 50_002 && r.log.last == "fin", "zip one at a time: \(r.log.count)")
  }
  // a sink that sends to the other upstream
  do {
    let p = PassthroughSubject<Int, Never>(), q = PassthroughSubject<Int, Never>(); var seen: [Int] = []
    let m = p.merge(with: q).sink { v in seen.append(v); if v < 5 { (v % 2 == 0 ? q : p).send(v + 1) } }
    p.send(0); m.cancel()
    check(seen == [0, 1, 2, 3, 4, 5], "send to the other upstream inside a merge's sink \(seen)"); seen = []
    let l = p.combineLatest(q).sink { a, b in seen.append(a * 10 + b); if b < 3 { q.send(b + 1) } }
    p.send(1); q.send(0); l.cancel()
    check(seen == [10, 11, 12, 13], "send inside a combineLatest's sink \(seen)"); seen = []
    let z = p.zip(q).sink { a, b in seen.append(a * 10 + b); if a < 3 { p.send(a + 1); q.send(b + 1) } }
    p.send(1); q.send(0); z.cancel()
    check(seen == [10, 21, 32], "send inside a zip's sink \(seen)")
  }
  // two merges in a row, asked and fed from two threads: no thread waits for the other
  do {
    let a = PassthroughSubject<Int, Never>(), b = PassthroughSubject<Int, Never>()
    let r = Rec<Int, Never>(.max(1)); let n = _Count(); r.onValue = { _ in n.add(); return .max(1) }
    a.merge(with: b).merge(with: b.map { -$0 }.merge(with: a.map { -$0 })).receive(subscriber: r)
    let g = DispatchGroup()
    for s in [a, b] { DispatchQueue.global().async(group: g) { for i in 0..<20_000 { s.send(i) } } }
    DispatchQueue.global().async(group: g) { for _ in 0..<20_000 { r.sub?.request(.max(1)) } }
    check(g.wait(timeout: .now() + 60) == .success && n.value > 0, "chained merges asked from another thread")
  }

  // 4. demand grows to unlimited in the middle of a merge
  for start in 1...3 {
    let r = Rec<Int, Never>(.max(start))
    var n = 0
    r.onValue = { _ in n += 1; if n == start { r.sub?.request(.unlimited) }; return .none }
    Array(0..<6).publisher.merge(with: Array(10..<16).publisher).receive(subscriber: r)
    let v = r.log.compactMap { Int($0) }
    let x = v.filter { $0 < 10 }, y = v.filter { $0 >= 10 }
    check(x == Array(0..<6) && y == Array(10..<16) && r.log.last == "fin", "merge, unlimited after \(start): \(v)")
  }
  for start in 1...3 {
    let r = Rec<Int, Never>(.none)
    var n = 0
    r.onValue = { _ in n += 1; if n == start { r.sub?.request(.unlimited) }; return .none }
    Array(0..<6).publisher.merge(with: Array(10..<16).publisher).receive(subscriber: r)
    r.sub?.request(.max(start))
    let v = r.log.compactMap { Int($0) }
    check(v.filter { $0 < 10 } == Array(0..<6) && v.filter { $0 >= 10 } == Array(10..<16) && r.log.last == "fin", "late merge, unlimited after \(start): \(v)")
  }
  // one at a time gives everything, once
  do {
    let r = Rec<Int, Never>(.max(1)); r.onValue = { _ in .max(1) }
    Publishers.MergeMany((0..<20).map { k in Array(k * 100 ..< k * 100 + 50).publisher }).receive(subscriber: r)
    let v = r.log.compactMap { Int($0) }
    check(v.count == 1000 && Set(v).count == 1000 && r.log.last == "fin", "MergeMany one at a time: \(v.count)")
  }
  // flatMap keeps to maxPublishers
  do {
    var open = 0, most = 0, n = 0
    let c = (0..<200).publisher.flatMap(maxPublishers: .max(3)) { i in
      Just(i).delay(for: .milliseconds(1), scheduler: DispatchQueue.main).handleEvents(receiveSubscription: { _ in open += 1; most = max(most, open) }, receiveCompletion: { _ in open -= 1 })
    }.sink(receiveCompletion: { _ in n += 10_000 }, receiveValue: { _ in n += 1 })
    let end = Date().addingTimeInterval(8); while n < 10_000 && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    check(n == 10_200 && most == 3, "flatMap max 3: \(n), at most \(most)"); c.cancel()
  }
  // 5. deep: a million values one at a time must not grow the stack
  do {
    var s = 0; let r = Rec2(); Array(0..<300_000).publisher.map { $0 + 1 }.filter { $0 % 2 == 0 }.receive(subscriber: r); s = r.n
    check(s == 150_000, "one at a time through map and filter: \(s)")
  }
  // a subject sending from inside its own sink
  do {
    let p = PassthroughSubject<Int, Never>(); var seen: [Int] = []
    let c = p.sink { v in seen.append(v); if v < 5 { p.send(v + 1) } }; p.send(0)
    check(seen == [0, 1, 2, 3, 4, 5], "send inside sink \(seen)"); c.cancel()
  }
  // 6. everything is let go
  do {
    weak var w: Obj?; var set = Set<AnyCancellable>()
    do { let o = Obj(); w = o; let p = PassthroughSubject<Int, Never>(), q = PassthroughSubject<Int, Never>()
      p.merge(with: q).combineLatest(q).zip(p).flatMap { _ in Just(1) }.sink { [o] _ in _ = o }.store(in: &set); p.send(1); q.send(2); p.send(3) }
    check(w != nil, "kept while stored"); set.removeAll(); check(w == nil, "let go after cancel")
  }
  // 7. timers: stop on cancel and on finish; collect by time
  do {
    var ticks = 0; let q = DispatchQueue(label: "t")
    let t = q.schedule(after: q.now, interval: .milliseconds(5), tolerance: .milliseconds(1), options: nil) { ticks += 1 }
    Thread.sleep(forTimeInterval: 0.3); t.cancel(); q.sync {}; let at = ticks; Thread.sleep(forTimeInterval: 0.1)
    check(at > 5 && at < 70 && ticks == at, "repeating schedule: \(at) ticks, then \(ticks - at)")
    let p = PassthroughSubject<Int, Never>(); var groups: [[Int]] = [], ended = false
    let c = p.collect(.byTimeOrCount(q, .milliseconds(50), 4)).sink(receiveCompletion: { _ in ended = true }, receiveValue: { groups.append($0) })
    for i in 0..<10 { p.send(i) }; Thread.sleep(forTimeInterval: 0.12); p.send(99); p.send(completion: .finished)
    check(groups == [[0, 1, 2, 3], [4, 5, 6, 7], [8, 9], [99]] && ended, "collect by time or count \(groups)"); c.cancel()
  }
  // 8. cancel races
  do {
    for _ in 0..<3000 {
      let a = PassthroughSubject<Int, Never>(), b = CurrentValueSubject<Int, Never>(0)
      let c = a.merge(with: b).combineLatest(b).zip(a.prefix(untilOutputFrom: b.dropFirst(3))).sink { _ in }
      let g = DispatchGroup()
      DispatchQueue.global().async(group: g) { for i in 0..<20 { a.send(i) } }
      DispatchQueue.global().async(group: g) { for i in 0..<20 { b.send(i) }; b.send(completion: .finished) }
      DispatchQueue.global().async(group: g) { c.cancel() }
      g.wait()
    }
    check(true, "3000 cancel races")
  }
  // 9. erased types
  do {
    let any = [1, 2, 3].publisher.eraseToAnyPublisher()
    check(MemoryLayout<AnyPublisher<Int, Never>>.size == 8, "AnyPublisher is one pointer")
    var v: [Int] = []; _ = any.eraseToAnyPublisher().sink { v.append($0) }; check(v == [1, 2, 3], "erased twice \(v)")
    let s = AnySubscriber<Int, Never>(receiveSubscription: { $0.request(.unlimited) }, receiveValue: { v.append($0); return .none }); any.receive(subscriber: s)
    check(v == [1, 2, 3, 1, 2, 3], "AnySubscriber of closures")
  }
  // 10. ends of sequences
  check(Array([1, 2, 3, 4].dropLast(9)) == [] && Array([1, 2, 3, 4].suffix(2)) == [3, 4] && Array(AnySequence([1, 2, 3]).dropFirst(2)) == [3]
        && AnySequence([1, 2, 3]).suffix(5) == [1, 2, 3] && [1, 2, 3, 4].last { $0 < 3 } == 2 && "héllo".suffix(4) == "éllo", "sequence ends")
  return bad
}
final class Obj {}
final class _Count { var value = 0; func add() { value += 1 } }
final class Rec2: Subscriber { typealias Input = Int; typealias Failure = Never; var n = 0
  func receive(subscription: Subscription) { subscription.request(.max(1)) }
  func receive(_ input: Int) -> Subscribers.Demand { n += 1; return .max(1) }
  func receive(completion: Subscribers.Completion<Never>) {} }
