// Combine's type erasure and many-input publishers: AnyPublisher is one
// pointer to a box that programs may subclass, AnySubscriber forwards,
// demand reaches every kind of upstream, merge of many, combineLatest and
// zip of three and four, map over key paths, prefix/drop until another
// publisher speaks, collect by time, Result and Optional publishers, and
// DispatchQueue as a Scheduler (expected results are Combine's documented
// behaviour).
import Combine
import Dispatch
import Foundation

struct Nope: Error, Equatable { let n: Int }
struct Point: Equatable { var x: Int, y: Int, z: Int }

private func rec<P: Publisher>(_ p: P) -> String {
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

/// Asks for a given number of values at first, and more only when told.
final class Asking<Input, Failure: Error>: Subscriber {
  var got: [String] = []
  var subscription: Subscription?
  let first: Subscribers.Demand
  init(_ first: Subscribers.Demand) { self.first = first }
  func receive(subscription s: Subscription) { subscription = s; if first > .none { s.request(first) } }
  func receive(_ input: Input) -> Subscribers.Demand { got.append("\(input)"); return .none }
  func receive(completion: Subscribers.Completion<Failure>) { got.append("end") }
  var text: String { return got.joined(separator: " ") }
}

@_silgen_name("swl_combineerasure_all") public func combineErasureAll() -> Int {
  var bad = 0, n = 0
  func check(_ got: String, _ want: String, line: Int = #line) {
    n += 1
    if got != want { print("combineerasure line \(line): \(got.debugDescription), want \(want.debugDescription)"); bad += 1 }
  }

  // AnyPublisher: one pointer, erased once
  check("\(MemoryLayout<AnyPublisher<Int, Never>>.size) \(MemoryLayout<AnyPublisher<String, Nope>>.stride)", "8 8")
  check("\(MemoryLayout<AnyPublisher<Int, Never>?>.size)", "8")
  let erased = [1, 2, 3].publisher.eraseToAnyPublisher()
  check(rec(erased), "1 2 3 done")
  check(rec(AnyPublisher(erased)), "1 2 3 done")
  check(unsafeBitCast(erased, to: UnsafeRawPointer.self) == unsafeBitCast(erased.eraseToAnyPublisher(), to: UnsafeRawPointer.self) ? "same" : "new", "same")
  check("\(erased)", "AnyPublisher")
  check(rec(Fail<Int, Nope>(error: Nope(n: 3)).eraseToAnyPublisher()), "fail(Nope(n: 3))")

  // AnySubscriber: closures, a subject, another subscriber
  var seen: [String] = []
  [1, 2, 3].publisher.subscribe(AnySubscriber<Int, Never>(
    receiveSubscription: { $0.request(.max(1)) },
    receiveValue: { seen.append("\($0)"); return $0 == 1 ? .max(1) : .none },
    receiveCompletion: { _ in seen.append("end") }))
  check(seen.joined(separator: " "), "1 2")
  let subject = PassthroughSubject<Int, Never>()
  var fromSubject: [Int] = []
  var keep = Set<AnyCancellable>()
  subject.sink { fromSubject.append($0) }.store(in: &keep)
  [7, 8].publisher.subscribe(AnySubscriber(subject))
  check("\(fromSubject)", "[7, 8]")
  let asking = Asking<Int, Never>(.max(2))
  (1...5).publisher.subscribe(AnySubscriber(asking))
  check(asking.text, "1 2")
  asking.subscription?.request(.max(1))
  check(asking.text, "1 2 3")
  asking.subscription?.request(.unlimited)
  check(asking.text, "1 2 3 4 5 end")

  // demand through a subject and through merges
  let hub = PassthroughSubject<Int, Never>()
  let two = Asking<Int, Never>(.max(2)), all = Asking<Int, Never>(.unlimited)
  hub.subscribe(two); hub.subscribe(all)
  for i in 1...4 { hub.send(i) }
  hub.send(completion: .finished)
  check("\(two.text) | \(all.text)", "1 2 end | 1 2 3 4 end")
  let current = CurrentValueSubject<Int, Never>(1)
  let late = Asking<Int, Never>(.none)
  current.subscribe(late)
  current.send(2); current.send(3)
  check(late.text, "")
  late.subscription?.request(.max(1))
  check(late.text, "3")
  let merged = Asking<Int, Never>(.max(3))
  [1, 2].publisher.merge(with: [3, 4].publisher).subscribe(merged)
  check("\(merged.got.count)", "3")
  merged.subscription?.request(.max(5))
  check("\(merged.got.sorted().joined(separator: " "))", "1 2 3 4 end")

  // merges
  let subjects = (0..<4).map { _ in PassthroughSubject<Int, Never>() }
  var many: [String] = []
  Publishers.MergeMany(subjects).sink(receiveCompletion: { _ in many.append("done") }, receiveValue: { many.append("\($0)") }).store(in: &keep)
  subjects[3].send(1); subjects[0].send(2); subjects[2].send(3)
  for s in subjects.dropLast() { s.send(completion: .finished) }
  subjects[3].send(4)
  subjects[3].send(completion: .finished)
  check(many.joined(separator: " "), "1 2 3 4 done")
  check(rec(Just(1).merge(with: Just(2))), "1 2 done")
  check(rec(Just(1).merge(with: [2].publisher, Optional(3).publisher)), "1 2 3 done")
  check(rec(Publishers.MergeMany([Just(1)]).merge(with: Publishers.MergeMany([Just(2)]))), "1 2 done")
  check(rec(Publishers.MergeMany([Just<Int>]())), "done")

  // combineLatest and zip of three and four
  let a = CurrentValueSubject<Int, Never>(1), b = CurrentValueSubject<String, Never>("a")
  let c = CurrentValueSubject<Bool, Never>(true), d = PassthroughSubject<Int, Never>()
  var three: [String] = [], four: [String] = [], zips: [String] = []
  a.combineLatest(b, c).sink { three.append("\($0.0)\($0.1)\($0.2 ? "t" : "f")") }.store(in: &keep)
  a.combineLatest(b, c, d) { "\($0)\($1)\($2 ? "t" : "f")\($3)" }.sink { four.append($0) }.store(in: &keep)
  Publishers.Zip4(a, b, c, d).sink { zips.append("\($0.0)\($0.1)\($0.2 ? "t" : "f")\($0.3)") }.store(in: &keep)
  a.send(2); c.send(false); d.send(9); b.send("b"); d.send(8)
  check(three.joined(separator: " "), "1at 2at 2af 2bf")
  check(four.joined(separator: " "), "2af9 2bf9 2bf8")
  check(zips.joined(separator: " "), "1at9 2bf8")
  check(rec(Publishers.CombineLatest3(Just(1), Empty<Int, Never>(), Just(3)).map { $0.0 }), "done")

  // key paths
  let points = [Point(x: 1, y: 2, z: 3), Point(x: 4, y: 5, z: 6)].publisher.eraseToAnyPublisher()
  check(rec(points.map(\.x)), "1 4 done")
  check(rec(points.map(\.x, \.y).map { $0.0 * 10 + $0.1 }), "12 45 done")
  check(rec(points.map(\.x, \.y, \.z).map { $0.0 * 100 + $0.1 * 10 + $0.2 }), "123 456 done")

  // until another publisher speaks
  let values = PassthroughSubject<Int, Never>(), signal = PassthroughSubject<Void, Never>()
  var before: [String] = [], after: [String] = []
  values.prefix(untilOutputFrom: signal).sink(receiveCompletion: { _ in before.append("done") }, receiveValue: { before.append("\($0)") }).store(in: &keep)
  values.drop(untilOutputFrom: signal).sink { after.append("\($0)") }.store(in: &keep)
  values.send(1); values.send(2); signal.send(); values.send(3); values.send(4)
  check("\(before.joined(separator: " ")) | \(after.joined(separator: " "))", "1 2 done | 3 4")

  // publishers that cannot fail, with ones that can, and the other way round
  let wrong = Just(1).flatMap { _ in Fail<Int, Nope>(error: Nope(n: 1)) }
  check(rec(wrong), "fail(Nope(n: 1))")
  let failing = [1, 2].publisher.setFailureType(to: Nope.self)
  check(rec(failing.flatMap { Just($0 * 2) }), "2 4 done")
  check(rec([Just(1), Just(2)].publisher.switchToLatest()), "1 2 done")
  check(rec([1, 2].publisher.map { Just($0).eraseToAnyPublisher() }.switchToLatest()), "1 2 done")

  // Result, Optional and Just
  check(rec(Result<Int, Nope>.success(5).publisher), "5 done")
  check(rec(Result<Int, Nope>.failure(Nope(n: 2)).publisher), "fail(Nope(n: 2))")
  check(rec(Just(3).setFailureType(to: Nope.self)), "3 done")
  check(rec(Just(3).tryMap { _ -> Int in throw Nope(n: 4) }), "fail(Nope(n: 4))")
  check(rec(Optional<Int>.none.publisher), "done")
  check(rec(Optional(3).publisher.map { $0 + 1 }), "4 done")
  check(rec((1...3).publisher.append(4).prepend(0)), "0 1 2 3 4 done")
  check(rec((1...4).publisher.output(in: 1...2)), "2 3 done")

  // attempts after a failure keep the demand still open
  var tries = 0
  let flaky = Deferred { () -> AnyPublisher<Int, Nope> in
    tries += 1
    return tries < 3 ? [tries].publisher.setFailureType(to: Nope.self).append(Fail(error: Nope(n: tries))).eraseToAnyPublisher()
      : Just(30).setFailureType(to: Nope.self).eraseToAnyPublisher()
  }
  check(rec(flaky.retry(2)), "1 2 30 done")
  let caught = Asking<Int, Never>(.max(3))
  [1, 2].publisher.setFailureType(to: Nope.self).append(Fail(error: Nope(n: 0))).catch { _ in [8, 9].publisher }.subscribe(caught)
  check(caught.text, "1 2 8")

  // DispatchQueue as a Scheduler
  typealias Time = DispatchQueue.SchedulerTimeType
  let now = DispatchTime.now()
  let later = Time(now).advanced(by: .milliseconds(1500))
  check("\(Time(now).distance(to: later).magnitude)", "1500000000")
  check("\(Time(now) < later) \((Time.Stride.seconds(1) + .milliseconds(500)).timeInterval == .nanoseconds(1_500_000_000))", "true true")
  let queue = DispatchQueue(label: "combineerasure")
  let options = DispatchQueue.SchedulerOptions(qos: .userInitiated, flags: [.barrier], group: DispatchGroup())
  options.group?.enter()
  let ran = DispatchSemaphore(value: 0)
  queue.schedule(options: options) { ran.signal() }
  options.group?.leave()
  check(ran.wait(timeout: .now() + 5) == .success ? "ran" : "never", "ran")
  check(options.group?.wait(timeout: .now() + 5) == .success ? "left" : "held", "left")
  var ticks = 0
  let repeating = queue.schedule(after: queue.now, interval: .milliseconds(20)) { ticks += 1; ran.signal() }
  for _ in 0..<3 { _ = ran.wait(timeout: .now() + 5) }
  repeating.cancel()
  let atCancel = queue.sync { ticks }
  Thread.sleep(forTimeInterval: 0.1)
  check("\(atCancel >= 3) \(queue.sync { ticks } == atCancel)", "true true")

  // collect by time, and by time or count
  let lock = NSLock()
  var groups: [[Int]] = []
  let flow = PassthroughSubject<Int, Never>()
  flow.collect(.byTimeOrCount(queue, .milliseconds(60), 3)).sink { g in lock.lock(); groups.append(g); lock.unlock() }.store(in: &keep)
  queue.sync { for i in 1...4 { flow.send(i) } }
  Thread.sleep(forTimeInterval: 0.3)
  lock.lock(); check("\(groups)", "[[1, 2, 3], [4]]"); lock.unlock()
  keep.removeAll()

  if n < 50 { print("combineerasure: only \(n) checks"); bad += 1 }
  return bad
}
