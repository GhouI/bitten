// Regression tests for stdlib, Combine, _Concurrency, and Foundation fixes.
import Combine
import Dispatch
import Foundation

private enum RegErr: Error, Equatable { case boom, recover }

private final class AssignTarget: ObservableObject {
  @Published var value: Int = 0
}

private final class CountSub: Subscriber {
  typealias Input = Int
  typealias Failure = RegErr
  var subCount = 0
  var values: [Int] = []
  var completed = 0
  var sub: Subscription?
  func receive(subscription: Subscription) {
    subCount += 1
    sub = subscription
    subscription.request(.unlimited)
  }
  func receive(_ input: Int) -> Subscribers.Demand {
    values.append(input)
    return .none
  }
  func receive(completion: Subscribers.Completion<RegErr>) {
    completed += 1
  }
}

private func testStdlib() -> Int {
  var bad = 0

  // 1. Array / ContiguousArray / ArraySlice equality with NaN and distinct slices of same storage.
  let nanArr: [Double] = [Double.nan]
  if nanArr == nanArr { bad |= 1 }
  let nanContig: ContiguousArray<Double> = [Double.nan]
  if nanContig == nanContig { bad |= 2 }
  let base = [1, 2, 3, 4]
  if base[0..<2] == base[2..<4] { bad |= 4 }
  if !(base[0..<2] == [1, 2][...]) { bad |= 8 }

  // 2. Array.replaceSubrange mutates uniquely-referenced storage in place when capacity suffices.
  var unique = [1, 2, 3, 4]
  unique.reserveCapacity(16)
  let beforeAddr = unique.withUnsafeBufferPointer { $0.baseAddress }
  unique.replaceSubrange(1..<3, with: [20, 30, 40])
  let afterAddr = unique.withUnsafeBufferPointer { $0.baseAddress }
  if beforeAddr != afterAddr || unique != [1, 20, 30, 40, 4] { bad |= 16 }

  // 3. String CRLF character alignment & ASCII distance/case fast paths.
  let crlf = "a\r\nb"
  if crlf.count != 3 { bad |= 32 }
  let lfUTF8 = crlf.utf8.index(crlf.startIndex, offsetBy: 2) // points at '\n' inside '\r\n'
  if crlf[lfUTF8] != "\r\n" { bad |= 64 }
  let smallCase = "AbC123".lowercased()
  let largeCase = "Hello_World_0123456789_XYZ".lowercased()
  if smallCase != "abc123" || largeCase != "hello_world_0123456789_xyz" { bad |= 128 }
  if "abc".uppercased() != "ABC" || "hello_world_0123456789_xyz".uppercased() != "HELLO_WORLD_0123456789_XYZ" { bad |= 256 }

  // 4. Data edge cases: empty subdata, repeating, anchored empty range, atomic+withoutOverwriting.
  let emptySub = Data().subdata(in: 0..<0)
  if !emptySub.isEmpty { bad |= 512 }
  let repSmall = Data(repeating: 0xAB, count: 5)
  let repLarge = Data(repeating: 0xCD, count: 100)
  if repSmall.count != 5 || repSmall.contains(where: { $0 != 0xAB }) { bad |= 1024 }
  if repLarge.count != 100 || repLarge.contains(where: { $0 != 0xCD }) { bad |= 2048 }
  if Data([1, 2, 3]).range(of: Data(), options: .anchored) != nil { bad |= 4096 }

  let tmpURL = URL(fileURLWithPath: "/tmp/bitten-reg-\(getpid()).dat")
  try? FileManager.default.removeItem(at: tmpURL)
  do {
    try Data([1, 2, 3]).write(to: tmpURL, options: [.atomic, .withoutOverwriting])
    var threw = false
    do {
      try Data([9, 9]).write(to: tmpURL, options: [.atomic, .withoutOverwriting])
    } catch {
      threw = true
    }
    let readBack = try Data(contentsOf: tmpURL)
    if !threw || readBack != Data([1, 2, 3]) { bad |= 8192 }
  } catch {
    bad |= 8192
  }
  try? FileManager.default.removeItem(at: tmpURL)

  return bad
}

private func testCombine() -> Int {
  var bad = 0

  // 1. Catch keeps a single downstream subscription and cancels replacement.
  let up = PassthroughSubject<Int, RegErr>()
  let rep = PassthroughSubject<Int, RegErr>()
  var repCancelled = false
  let sub = CountSub()
  up.catch { _ in rep.handleEvents(receiveCancel: { repCancelled = true }) }.receive(subscriber: sub)
  up.send(1)
  up.send(completion: .failure(.boom))
  rep.send(2)
  sub.sub?.cancel()
  rep.send(3)
  if sub.subCount != 1 || sub.values != [1, 2] || !repCancelled { bad |= 1 }

  // 2. Output.prefix(0) emits nothing even on a synchronous sequence publisher.
  var pref0: [Int] = []
  var pref0Done = false
  let c0 = [1, 2, 3].publisher.prefix(0).sink(receiveCompletion: { _ in pref0Done = true }, receiveValue: { pref0.append($0) })
  _ = c0
  if !pref0.isEmpty || !pref0Done { bad |= 2 }

  // 3. CurrentValueSubject completed before subscribe delivers no initial value.
  let cvs = CurrentValueSubject<Int, Never>(99)
  cvs.send(completion: .finished)
  var cvsVals: [Int] = []
  var cvsDone = false
  let c1 = cvs.sink(receiveCompletion: { _ in cvsDone = true }, receiveValue: { cvsVals.append($0) })
  _ = c1
  if !cvsVals.isEmpty || !cvsDone { bad |= 4 }

  // 4. Future stays alive until its async promise fulfills.
  let sem = DispatchSemaphore(value: 0)
  var gotFuture: Int?
  let c2: AnyCancellable = Future<Int, Never> { promise in
    DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(10)) {
      promise(.success(77))
    }
  }.sink { v in
    gotFuture = v
    sem.signal()
  }
  _ = sem.wait(timeout: .now() + .seconds(2))
  _ = c2
  if gotFuture != 77 { bad |= 8 }

  // 5. assign(to: &$published) fires objectWillChange and does not retain-cycle.
  weak var weakTarget: AssignTarget?
  var willChanges = 0
  let src = PassthroughSubject<Int, Never>()
  do {
    let target = AssignTarget()
    weakTarget = target
    let watch = target.objectWillChange.sink { willChanges += 1 }
    src.assign(to: &target.$value)
    src.send(42)
    if target.value != 42 || willChanges == 0 { bad |= 16 }
    watch.cancel()
  }
  if weakTarget != nil { bad |= 32 }

  return bad
}

private func testFoundation() -> Int {
  var bad = 0

  // 1. NSOperationQueue dependency scheduling & barrier ordering.
  let q = OperationQueue()
  q.maxConcurrentOperationCount = 4
  var log: [Int] = []
  let lock = NSLock()
  func record(_ x: Int) { lock.lock(); log.append(x); lock.unlock() }
  let a = BlockOperation { record(1) }
  let b = BlockOperation { record(2) }
  b.addDependency(a)
  q.addOperations([b, a], waitUntilFinished: true)
  if log != [1, 2] { bad |= 1 }

  log = []
  q.addOperation { Thread.sleep(forTimeInterval: 0.02); record(10) }
  q.addBarrierBlock { record(20) }
  q.addOperation { record(30) }
  q.waitUntilAllOperationsAreFinished()
  if log != [10, 20, 30] { bad |= 2 }

  // 2. NotificationCenter honors delivery queue.
  let nq = OperationQueue()
  nq.maxConcurrentOperationCount = 1
  let nc = NotificationCenter()
  var onTargetQueue = false
  let tok = nc.addObserver(forName: Notification.Name("reg.note"), object: nil, queue: nq) { _ in
    onTargetQueue = (OperationQueue.current === nq)
  }
  nc.post(name: Notification.Name("reg.note"), object: nil)
  nc.removeObserver(tok)
  if !onTargetQueue { bad |= 4 }

  // 3. Percent-decoding preserves embedded NUL (%00).
  let nulStr = ("a%00b" as NSString).removingPercentEncoding
  if nulStr == nil || (nulStr! as NSString).length != 3 { bad |= 8 }

  // 4. URL Codable decodes relative URLs with a base (via PropertyListDecoder, which uses URL.init(from:)).
  let plistXML = """
  <?xml version="1.0" encoding="UTF-8"?>
  <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
  <plist version="1.0">
  <dict>
    <key>relative</key><string>sub/page</string>
    <key>base</key><dict><key>relative</key><string>https://example.com/root/</string></dict>
  </dict>
  </plist>
  """
  if let decoded = try? PropertyListDecoder().decode(URL.self, from: Data(plistXML.utf8)) {
    if decoded.absoluteString != "https://example.com/root/sub/page" { bad |= 16 }
  } else {
    bad |= 16
  }

  // 5. NSKeyedArchiver binary round-trip with NSMutableString + numbers.
  let arch = NSKeyedArchiver(requiringSecureCoding: false)
  arch.outputFormat = .binary
  let ms = NSMutableString(string: "hello")
  arch.encode(ms, forKey: "s")
  arch.encode(12345, forKey: "n")
  arch.finishEncoding()
  if let unarch = try? NSKeyedUnarchiver(forReadingFrom: arch.encodedData) {
    unarch.requiresSecureCoding = false
    let decodedStr = unarch.decodeObject(forKey: "s")
    let decodedNum = unarch.decodeInteger(forKey: "n")
    if (decodedStr as? String) != "hello" || decodedNum != 12345 { bad |= 32 }
  } else {
    bad |= 32
  }

  // 6. StringProtocol.cString(using:), String.availableStringEncodings & ==, Decimal pow, URL(for:in:).
  if let cs = "hi".cString(using: .utf8) {
    if cs != [104, 105, 0] { bad |= 64 }
  } else {
    bad |= 64
  }
  if !String.availableStringEncodings.contains(.utf8) { bad |= 128 }
  if Foundation.pow(Decimal(2), 10) != Decimal(1024) { bad |= 256 }
  if (try? URL(for: .cachesDirectory, in: .userDomainMask, create: false)) == nil { bad |= 512 }

  // 7. Measurement<UnitTemperature> + MeasurementFormatter, NSNumber integer bridging, NSArray fast enumeration.
  let tempC = Measurement(value: 100.0, unit: UnitTemperature.celsius)
  let tempF = tempC.converted(to: .fahrenheit)
  if abs(tempF.value - 212.0) > 0.01 { bad |= 1024 }
  let mf = MeasurementFormatter()
  if mf.string(from: tempC).isEmpty { bad |= 2048 }
  let numAny: Any = NSNumber(value: 42 as UInt32)
  if (numAny as? UInt32) != 42 { bad |= 4096 }
  let nsArr: NSArray = ["one", "two", "three"]
  var seen = 0
  for _ in nsArr { seen += 1 }
  if seen != 3 { bad |= 8192 }

  return bad
}

private final class _RegBox<T>: @unchecked Sendable {
  var value: T
  init(_ value: T) { self.value = value }
}

private func testConcurrency() -> Int {
  let sem = DispatchSemaphore(value: 0)
  let bad = _RegBox(0)
  Task {
    // 1. AsyncThrowingStream passes thrown error to onTermination (including when set after finish).
    let termErr = _RegBox<Error?>(nil)
    let (stream, cont) = AsyncThrowingStream<Int, Error>.makeStream()
    cont.finish(throwing: RegErr.boom)
    cont.onTermination = { t in
      if case .finished(let e) = t { termErr.value = e }
    }
    _ = stream
    if (termErr.value as? RegErr) != .boom { bad.value |= 1 }

    // 2. AsyncStream(unfolding:onCancel:) runs onCancel on task cancellation.
    let cancelFired = _RegBox(false)
    let u = AsyncStream<Int>(unfolding: {
      try? await Task.sleep(nanoseconds: 500_000_000)
      return 1
    }, onCancel: {
      cancelFired.value = true
    })
    let t = Task {
      for await _ in u {}
    }
    try? await Task.sleep(nanoseconds: 20_000_000)
    t.cancel()
    _ = await t.value
    if !cancelFired.value { bad.value |= 2 }

    // 3. Combine publisher.values cancels cleanly when task is cancelled.
    let subj = PassthroughSubject<Int, Never>()
    let subCancelled = _RegBox(false)
    let vt = Task {
      for await _ in subj.handleEvents(receiveCancel: { subCancelled.value = true }).values {}
    }
    try? await Task.sleep(nanoseconds: 20_000_000)
    vt.cancel()
    _ = await vt.value
    if !subCancelled.value { bad.value |= 4 }

    sem.signal()
  }
  if sem.wait(timeout: .now() + .seconds(5)) != .success { return 999 }
  return bad.value
}

@_silgen_name("swl_regressions_all")
public func regressionsAll() -> Int {
  let a = testStdlib()
  let b = testCombine()
  let c = testFoundation()
  let d = testConcurrency()
  if a != 0 || b != 0 || c != 0 || d != 0 {
    print("regressions failed: stdlib=\(a) combine=\(b) foundation=\(c) concurrency=\(d)")
    return 1
  }
  return 0
}
