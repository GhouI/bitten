// Regression tests for Observation and SwiftUI incremental engine fixes.
import AppKit
import Combine
import Dispatch
import Foundation
import Observation
import SwiftUI

@Observable final class BoxModel: @unchecked Sendable {
  var a = 0
  var b = 0
  var disabled = false
}

@Observable final class InnerModel: @unchecked Sendable {
  var value = 1
}

private final class Counter: @unchecked Sendable {
  var n = 0
}

private final class PublishedSource: ObservableObject {
  @Published var count = 0
}

@MainActor
private func render(_ v: NSView, _ w: Int, _ h: Int) -> (Int, Int) -> UInt32 {
  let space = CGColorSpaceCreateDeviceRGB()
  let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
  let ctx = CGBitmapContextCreate(nil, w, h, 8, 0, space, info)!
  CGContextSetRGBFillColor(ctx, 1, 1, 1, 1)
  CGContextFillRect(ctx, CGRect(origin: CGPoint(x: 0, y: 0), size: CGSize(width: CGFloat(w), height: CGFloat(h))))
  CGContextTranslateCTM(ctx, 0, CGFloat(h))
  CGContextScaleCTM(ctx, 1, -1)
  v.frame = NSMakeRect(0, 0, CGFloat(w), CGFloat(h))
  NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
  v.draw(v.bounds)
  NSGraphicsContext.current = nil
  let data = CGBitmapContextGetData(ctx)!.assumingMemoryBound(to: UInt8.self)
  let stride = CGBitmapContextGetBytesPerRow(ctx)
  return { x, y in
    withExtendedLifetime(ctx) {}
    let p = data + y * stride + x * 4
    return UInt32(p[2]) << 16 | UInt32(p[1]) << 8 | UInt32(p[0])
  }
}

private func pure(_ r: Double, _ g: Double, _ b: Double) -> Color {
  return Color(.sRGB, red: r, green: g, blue: b)
}

private func pumpMain() {
  RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
}

// MARK: - 1. Observation lock reentrancy & Observations cancellation

private func testObservationReentrancy() -> Int {
  var bad = 0

  // 1a. Dropping an @Observable whose waiting onChange captures another @Observable
  // must not deadlock on Observation's non-reentrant os_unfair_lock.
  weak var weakInner: InnerModel?
  do {
    let outer = BoxModel()
    let inner = InnerModel()
    weakInner = inner
    _ = withObservationTracking({ outer.a }, onChange: {
      _ = inner.value
    })
  }
  if weakInner != nil { bad |= 1 }

  // 1b. Cancelling a tracking token whose onChange captures an @Observable
  // must also release outside the lock without deadlocking.
  weak var weakInner2: InnerModel?
  do {
    let outer = BoxModel()
    let token: AnyObject?
    do {
      let inner2 = InnerModel()
      weakInner2 = inner2
      (_, token) = _bitten_withObservationTracking({ outer.a }, onChange: {
        _ = inner2.value
      })
    }
    if let token { _bitten_cancelObservationTracking(token) }
  }
  if weakInner2 != nil { bad |= 2 }

  // 1c. Observations: firesOnDidSet observes post-mutation value, and task
  // cancellation takes precedence over a pre-fired signal.
  let sem = DispatchSemaphore(value: 0)
  let asyncBad = Counter()
  Task {
    let m = BoxModel()
    let obs = Observations { m.a }
    var it = obs.makeAsyncIterator()
    let first = await it.next()
    if first != 0 { asyncBad.n |= 4 }
    m.a = 10
    m.a = 42
    let second = await it.next()
    if second != 42 { asyncBad.n |= 8 }

    // Mutate before cancelling, then cancel and call next(): must return nil.
    let m2 = BoxModel()
    let obs2 = Observations { m2.a }
    let t = Task { () -> [Int] in
      var vals: [Int] = []
      var it2 = obs2.makeAsyncIterator()
      if let v = await it2.next() { vals.append(v) }
      // Yield so the caller can mutate and cancel before our next wait.
      try? await Task.sleep(nanoseconds: 30_000_000)
      if let v = await it2.next() { vals.append(v) }
      return vals
    }
    try? await Task.sleep(nanoseconds: 10_000_000)
    m2.a = 99
    t.cancel()
    let got = await t.value
    if got != [0] { asyncBad.n |= 16 }

    sem.signal()
  }
  if sem.wait(timeout: .now() + .seconds(5)) != .success { return bad | 32 }
  return bad | asyncBad.n
}

// MARK: - 2. Incremental engine: sibling isolation, env interning, GeometryReader lifecycle

private struct ChildA: View {
  let model: BoxModel
  let evals: Counter
  var body: some View {
    evals.n += 1
    return pure(model.a > 0 ? 1 : 0, 0, 0).frame(width: 20, height: 20)
  }
}

private struct ChildB: View {
  let model: BoxModel
  let evals: Counter
  let appears: Counter
  let disappears: Counter
  @Environment(\.font) var font
  var body: some View {
    evals.n += 1
    _ = font
    return pure(0, model.b > 0 ? 1 : 0, 0)
      .frame(width: 20, height: 20)
      .onAppear { appears.n += 1 }
      .onDisappear { disappears.n += 1 }
  }
}

private struct SiblingRoot: View {
  let model: BoxModel
  let evalA: Counter
  let evalB: Counter
  let appearB: Counter
  let disappearB: Counter
  var body: some View {
    VStack {
      ChildA(model: model, evals: evalA)
      ChildB(model: model, evals: evalB, appears: appearB, disappears: disappearB)
        .font(.system(size: 13))
        .foregroundStyle(Color.red)
    }
  }
}

private struct EnabledLeaf: View {
  @Environment(\.isEnabled) var isEnabled
  var body: some View {
    pure(isEnabled ? 1 : 0, 0, isEnabled ? 0 : 1).frame(width: 40, height: 40)
  }
}

private struct TransformEnvRoot: View {
  let model: BoxModel
  var body: some View {
    EnabledLeaf()
      .transformEnvironment(\.isEnabled) { $0 = !model.disabled }
  }
}

private struct GeoRoot: View {
  let model: BoxModel
  var body: some View {
    GeometryReader { proxy in
      pure(proxy.size.width > 50 ? 1 : 0, 0, 1).frame(width: proxy.size.width, height: proxy.size.height)
    }
  }
}

private struct OnReceiveRoot: View {
  let source: PublishedSource
  let model: BoxModel
  let hits: Counter
  var body: some View {
    let _ = model.a
    return pure(1, 0, 0)
      .frame(width: 20, height: 20)
      .onReceive(source.$count.dropFirst()) { _ in hits.n += 1 }
  }
}

@MainActor
private func testSwiftUI() -> Int {
  var bad = 0
  let red: UInt32 = 0xff0000
  let blue: UInt32 = 0x0000ff

  // 2a. Sibling isolation + environment canonicalization:
  // mutating model.a re-evaluates ChildA but must NOT re-evaluate ChildB
  // or fire spurious disappear/appear on ChildB.
  do {
    let m = BoxModel()
    let evalA = Counter(), evalB = Counter(), appearB = Counter(), disappearB = Counter()
    let host = NSHostingView(rootView: SiblingRoot(model: m, evalA: evalA, evalB: evalB, appearB: appearB, disappearB: disappearB))
    _ = render(host, 60, 60)
    pumpMain()
    if evalA.n != 1 || evalB.n != 1 || appearB.n != 1 || disappearB.n != 0 {
      print("sibling initial: A=\(evalA.n) B=\(evalB.n) app=\(appearB.n) dis=\(disappearB.n)")
      bad |= 1
    }
    m.a = 1
    pumpMain()
    _ = render(host, 60, 60)
    pumpMain()
    if evalA.n < 2 || evalB.n != 1 || appearB.n != 1 || disappearB.n != 0 {
      print("sibling after a=1: A=\(evalA.n) B=\(evalB.n) app=\(appearB.n) dis=\(disappearB.n)")
      bad |= 2
    }
  }

  // 2b. transformEnvironment with single-object @Observable capture must NOT
  // return stale interned EnvironmentValues when model.disabled flips.
  do {
    let m = BoxModel()
    let host = NSHostingView(rootView: TransformEnvRoot(model: m))
    let p1 = render(host, 40, 40)
    if p1(20, 20) != red {
      print("transformEnv initial: \(String(p1(20, 20), radix: 16))")
      bad |= 4
    }
    m.disabled = true
    pumpMain()
    let p2 = render(host, 40, 40)
    if p2(20, 20) != blue {
      print("transformEnv after disable: \(String(p2(20, 20), radix: 16))")
      bad |= 8
    }
  }

  // 2c. GeometryReader must not create a retain cycle keeping NSHostingView alive.
  do {
    weak var weakHost: NSView?
    let m = BoxModel()
    do {
      let host = NSHostingView(rootView: GeoRoot(model: m))
      weakHost = host
      _ = render(host, 80, 80)
      pumpMain()
    }
    if weakHost != nil {
      print("GeometryReader leaked NSHostingView")
      bad |= 16
    }
  }

  // 2d. LocalizedStringKey.format with %lld (Int interpolation) must not leave stray "ld".
  do {
    let n = 42
    let h1 = NSHostingView(rootView: Text("\(n) items").frame(width: 140, height: 24, alignment: .leading))
    let h2 = NSHostingView(rootView: Text(verbatim: "42 items").frame(width: 140, height: 24, alignment: .leading))
    let p1 = render(h1, 140, 24)
    let p2 = render(h2, 140, 24)
    var match = true
    for y in 0..<24 {
      for x in 0..<140 where p1(x, y) != p2(x, y) { match = false }
    }
    if !match {
      print("LocalizedStringKey %lld format mismatch")
      bad |= 32
    }
  }

  // 2e. SubscriptionView (onReceive) with closure/operator publisher must not
  // tear down and re-subscribe on unrelated rebuilds.
  do {
    let src = PublishedSource()
    let m = BoxModel()
    let hits = Counter()
    let host = NSHostingView(rootView: OnReceiveRoot(source: src, model: m, hits: hits))
    _ = render(host, 40, 40)
    pumpMain()
    if hits.n != 0 { bad |= 64 }
    m.a = 1
    pumpMain()
    _ = render(host, 40, 40)
    pumpMain()
    if hits.n != 0 {
      print("onReceive spuriously fired on rebuild: \(hits.n)")
      bad |= 64
    }
    src.count = 5
    if hits.n != 1 {
      print("onReceive missed real publish: \(hits.n)")
      bad |= 128
    }
  }

  // 2f. Chained DragGesture onChanged and onEnded preserve all handlers.
  do {
    let c1 = Counter(), c2 = Counter(), e1 = Counter(), e2 = Counter()
    let view = pure(1, 0, 0).frame(width: 40, height: 40).gesture(
      DragGesture()
        .onChanged { _ in c1.n += 1 }
        .onChanged { _ in c2.n += 1 }
        .onEnded { _ in e1.n += 1 }
        .onEnded { _ in e2.n += 1 }
    )
    let host = NSHostingView(rootView: view)
    _ = render(host, 40, 40)
    func mev(_ t: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) -> NSEvent {
      return NSEvent.mouseEvent(with: t, location: NSMakePoint(x, y), modifierFlags: [], timestamp: 0, windowNumber: 0,
                                context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }
    host.mouseDown(with: mev(.leftMouseDown, 10, 10))
    host.mouseDragged(with: mev(.leftMouseDragged, 25, 25))
    host.mouseUp(with: mev(.leftMouseUp, 30, 30))
    if c1.n != 1 || c2.n != 1 || e1.n != 1 || e2.n != 1 {
      print("DragGesture chaining: c=(\(c1.n),\(c2.n)) e=(\(e1.n),\(e2.n))")
      bad |= 256
    }
  }

  // 2g. onContinuousHover inside .offset reports coordinates in the view's own space.
  do {
    final class PtBox: @unchecked Sendable { var pt: CGPoint? }
    let box = PtBox()
    let view = pure(0, 1, 0).frame(width: 20, height: 20)
      .onContinuousHover { phase in
        if case .active(let p) = phase { box.pt = p }
      }
      .offset(x: 20, y: 10)
      .frame(width: 80, height: 80, alignment: .topLeading)
    let host = NSHostingView(rootView: view)
    _ = render(host, 80, 80)
    // Untransformed view is at (0,0 20x20); offset(20, 10) puts it at (20,10 20x20).
    // Moving mouse to flipped view point (25, 14) must hit the view with local point (5, 4).
    let winPt = host.convert(NSMakePoint(25, 14), to: nil)
    let mv = NSEvent.mouseEvent(with: .mouseMoved, location: winPt, modifierFlags: [], timestamp: 0,
                                windowNumber: 0, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!
    host.mouseMoved(with: mv)
    if let p = box.pt {
      if Swift.abs(p.x - 5) > 0.5 || Swift.abs(p.y - 4) > 0.5 {
        print("hover offset coords: got (\(p.x), \(p.y)), want (5, 4)")
        bad |= 512
      }
    } else {
      print("hover offset missed completely")
      bad |= 512
    }
  }

  return bad
}

@_silgen_name("swl_swiftuireg_all")
public func swiftUIRegAll() -> Int {
  let obs = testObservationReentrancy()
  let ui = MainActor.assumeIsolated { testSwiftUI() }
  if obs != 0 || ui != 0 {
    print("swiftuireg failed: obs=\(obs) ui=\(ui)")
    return (obs << 16) | ui
  }
  return 0
}
