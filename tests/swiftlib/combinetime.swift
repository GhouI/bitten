// Combine on DispatchQueue schedulers: receive(on:) delivers on the queue,
// delay waits, debounce keeps a burst's last value, throttle passes the
// first and then the latest (or first) of each interval, a repeating
// schedule stops when cancelled, and the strides add up (expected results
// are Combine's documented behaviour).
import Combine
import Dispatch
import Foundation

@_silgen_name("swl_combinetime_all") public func combineTimeAll() -> Int {
  var bad = 0
  func check(_ got: String, _ want: String, _ bit: Int) {
    if got != want { print("combinetime \(bit): \(got.debugDescription), want \(want.debugDescription)"); bad |= 1 << bit }
  }
  let q = DispatchQueue(label: "combinetime")
  let producer = DispatchQueue(label: "combinetime.producer")
  let key = DispatchSpecificKey<Int>()
  q.setSpecific(key: key, value: 7)
  let lock = NSLock()
  var log: [String] = []
  func note(_ s: String) { lock.lock(); log.append(s); lock.unlock() }
  func take() -> String { lock.lock(); defer { log = []; lock.unlock() }; return log.joined(separator: " ") }
  func wait(_ seconds: Double) { Thread.sleep(forTimeInterval: seconds) }

  // receive(on:): on the queue
  var c: AnyCancellable? = [1, 2].publisher.receive(on: q).sink { v in note("\(v)@\(DispatchQueue.getSpecific(key: key) ?? 0)") }
  wait(0.2)
  check(take(), "1@7 2@7", 0)

  // delay: not before the interval
  let start = DispatchTime.now()
  var late = false
  c = Just(1).delay(for: .milliseconds(100), scheduler: q).sink { _ in
    late = DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds >= 100_000_000
    note("delayed")
  }
  wait(0.4)
  check("\(take()) \(late)", "delayed true", 1)

  // debounce: a burst's last value
  let subject = PassthroughSubject<Int, Never>()
  c = subject.debounce(for: .milliseconds(80), scheduler: q).sink { note("\($0)") }
  q.async { for i in 1...5 { subject.send(i) } }
  wait(0.4)
  check(take(), "5", 2)

  // throttle: the first, then the latest of the interval
  let t1 = PassthroughSubject<Int, Never>()
  c = t1.throttle(for: .milliseconds(150), scheduler: q, latest: true).sink { note("\($0)") }
  producer.sync { for i in 1...5 { t1.send(i) } }
  wait(0.5)
  check(take(), "1 5", 3)
  // ...or the first of the interval
  let t2 = PassthroughSubject<Int, Never>()
  c = t2.throttle(for: .milliseconds(150), scheduler: q, latest: false).sink { note("\($0)") }
  producer.sync { for i in 1...5 { t2.send(i) } }
  wait(0.5)
  check(take(), "1 2", 4)
  // a value held when upstream finishes goes out before the end
  let t3 = PassthroughSubject<Int, Never>()
  c = t3.throttle(for: .seconds(5), scheduler: q, latest: true).sink(receiveCompletion: { _ in note("done") }, receiveValue: { note("\($0)") })
  producer.sync { t3.send(1); t3.send(2); t3.send(3); t3.send(completion: .finished) }
  wait(0.3)
  check(take(), "1 3 done", 5)

  // a repeating schedule, cancelled
  var ticks = 0
  let repeating = q.schedule(after: q.now.advanced(by: .milliseconds(10)), interval: .milliseconds(30)) { ticks += 1 }
  wait(0.25)
  repeating.cancel()
  let atCancel = q.sync { ticks }
  wait(0.15)
  check("\(atCancel >= 3) \(q.sync { ticks } == atCancel)", "true true", 6)

  // strides
  typealias Stride = DispatchQueue.SchedulerTimeType.Stride
  let a = Stride.milliseconds(1500), b = Stride.seconds(1.5), sum = Stride.seconds(1) + .microseconds(500)
  let t0 = q.now, t9 = t0.advanced(by: .seconds(2))
  check("\(a == b) \(sum.magnitude) \(t0.distance(to: t9).magnitude) \(t0 < t9) \((2 as Stride).magnitude) \((0.25 as Stride).magnitude)",
        "true 1000500000 2000000000 true 2000000000 250000000", 7)
  // A concurrent scheduler must not send a held value or completion
  // while the first downstream callback is still in progress.
  let concurrent = DispatchQueue(label: "combinetime.concurrent", attributes: .concurrent)
  let firstStarted = DispatchSemaphore(value: 0)
  let allowFirstToReturn = DispatchSemaphore(value: 0)
  let finished = DispatchSemaphore(value: 0)
  let t4 = PassthroughSubject<Int, Never>()
  c = t4.throttle(for: .seconds(5), scheduler: concurrent, latest: true).sink(
    receiveCompletion: { _ in note("done"); finished.signal() },
    receiveValue: { value in
      note("start \(value)")
      if value == 1 {
        firstStarted.signal()
        _ = allowFirstToReturn.wait(timeout: .now() + .seconds(3))
      }
      note("end \(value)")
    })
  producer.sync { t4.send(1) }
  let started = firstStarted.wait(timeout: .now() + .seconds(2)) == .success
  producer.sync { for value in 2...1_000 { t4.send(value) }; t4.send(completion: .finished) }
  let early = finished.wait(timeout: .now() + .milliseconds(150)) == .success
  allowFirstToReturn.signal()
  let completed = early || finished.wait(timeout: .now() + .seconds(2)) == .success
  concurrent.sync(flags: .barrier) {}
  check("\(started) \(early) \(completed) \(take())", "true false true start 1 end 1 start 1000 end 1000 done", 8)

  // Repeating work can cancel itself without holding the cancellation lock
  // across user code.
  let selfCancelled = DispatchSemaphore(value: 0)
  var selfCancel: Cancellable?
  var selfTicks = 0
  q.sync {
    selfCancel = q.schedule(after: q.now, interval: .milliseconds(20)) {
      selfTicks += 1
      selfCancel?.cancel()
      selfCancelled.signal()
    }
  }
  let didCancel = selfCancelled.wait(timeout: .now() + .seconds(2)) == .success
  wait(0.1)
  check("\(didCancel) \(q.sync { selfTicks })", "true 1", 9)
  _ = c
  return bad
}
