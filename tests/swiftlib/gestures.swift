// Gestures by the mouse: how many clicks, long presses, several gestures
// around one point, and state that lasts as long as a gesture.
import AppKit
import SwiftUI

@MainActor final class Log {
  var items: [String] = []
  func add(_ s: String) { items.append(s) }
  func take() -> String {
    defer { items = [] }
    return items.joined(separator: " ")
  }
}
func n(_ v: CGFloat) -> String { return String(Int(v.rounded())) }

struct Taps: View {
  let log: Log
  var body: some View {
    VStack(spacing: 0) {
      Color.red.frame(height: 40).onTapGesture(count: 2) { log.add("double") }
      Color.green.frame(height: 40).onTapGesture(count: 2) { log.add("double") }.simultaneousGesture(TapGesture().onEnded { log.add("single") })
      Color.blue.frame(height: 40).gesture(TapGesture(count: 2).onEnded { log.add("double") }.exclusively(before: TapGesture().onEnded { log.add("single") }))
      Color.red.frame(height: 40).padding(.leading, 20).gesture(SpatialTapGesture().onEnded { log.add(n($0.location.x) + "," + n($0.location.y)) })
      Color.green.frame(height: 40).onTapGesture { log.add("inner") }.onTapGesture { log.add("outer") }
      Color.blue.frame(height: 40).onTapGesture { log.add("inner") }.highPriorityGesture(TapGesture().onEnded { log.add("outer") })
      Button("Press") { log.add("button") }.frame(height: 40).simultaneousGesture(TapGesture().onEnded { log.add("beside") })
      Color.red.frame(height: 40).gesture(TapGesture().onEnded { log.add("masked") }, including: .subviews)
    }.frame(maxHeight: .infinity, alignment: .top)
  }
}
struct Presses: View {
  let log: Log
  @GestureState private var moved = CGSize(width: 0, height: 0)
  @GestureState(resetTransaction: Transaction()) private var held = false
  var body: some View {
    let _ = log.add("moved=" + n(moved.width) + " held=" + String(held))
    VStack(spacing: 0) {
      Color.red.frame(height: 40).onLongPressGesture(minimumDuration: 0.2, perform: { log.add("long") }, onPressingChanged: { log.add($0 ? "down" : "up") })
      Color.green.frame(height: 40).gesture(DragGesture(minimumDistance: 5)
        .updating($moved) { v, s, _ in s = v.translation }
        .onChanged { log.add("c" + n($0.translation.width)) }
        .onEnded { log.add("e" + n($0.translation.width) + "@" + n($0.startLocation.y)) })
      Color.blue.frame(height: 40).gesture(LongPressGesture(minimumDuration: 0.2).updating($held) { v, s, _ in s = v }
        .sequenced(before: DragGesture(minimumDistance: 0)).onEnded { v in
          if case .second(true, let d?) = v { log.add("dragged" + n(d.translation.width)) } else { log.add("other") }
        })
      Color.red.frame(height: 40).onTapGesture { log.add("tap") }.gesture(DragGesture().onEnded { _ in log.add("drag") })
      Color.green.frame(height: 40).gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("all")).modifiers(.option).onEnded { log.add(n($0.location.y)) })
    }.frame(maxHeight: .infinity, alignment: .top).coordinateSpace(name: "all")
  }
}

@MainActor final class Shown {
  let window: NSWindow, host: NSView
  init<V: View>(_ view: V) {
    host = NSHostingView(rootView: view)
    window = NSWindow(contentRect: NSMakeRect(100, 100, 200, 330), styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    window.makeKeyAndOrderFront(nil)
  }
  func send(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat, _ clicks: Int = 1, _ mods: NSEvent.ModifierFlags = []) {
    window.sendEvent(NSEvent.mouseEvent(with: type, location: NSMakePoint(x, host.bounds.height - y), modifierFlags: mods, timestamp: 0,
                                        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!)
  }
  func click(_ row: Int, _ clicks: Int = 1) {
    send(.leftMouseDown, 100, CGFloat(row * 40 + 20), clicks)
    send(.leftMouseUp, 100, CGFloat(row * 40 + 20), clicks)
  }
  func drag(_ row: Int, by dx: CGFloat, _ mods: NSEvent.ModifierFlags = []) {
    let y = CGFloat(row * 40 + 20)
    send(.leftMouseDown, 100, y, 1, mods)
    for i in 1...2 { send(.leftMouseDragged, 100 + dx * CGFloat(i) / 2, y, 1, mods) }
    send(.leftMouseUp, 100 + dx, y, 1, mods)
  }
  func close() {
    window.contentView = NSView()
    window.close()
  }
}
func pause(_ ms: UInt64) async { try? await Task.sleep(nanoseconds: ms * 1_000_000) }

@MainActor func taps() async -> Int {
  var bad = 0
  let log = Log(), s = Shown(Taps(log: log))
  await pause(60)
  func expect(_ bit: Int, _ want: String) {
    let got = log.take()
    if got != want { bad |= bit; print("taps", bit, "got:", got, "want:", want) }
  }
  s.click(0)
  await pause(500)
  expect(1, "")
  s.click(0); s.click(0, 2)
  expect(2, "double")
  // Two slow clicks are not a double click.
  s.click(0)
  await pause(500)
  s.click(0)
  await pause(500)
  expect(4, "")
  s.click(1); s.click(1, 2)
  expect(8, "single double single")
  // The single click waits until it can no longer become a double one.
  s.click(2)
  expect(0x10, "")
  await pause(500)
  expect(0x20, "single")
  s.click(2); s.click(2, 2)
  await pause(500)
  expect(0x40, "double")
  s.click(3)
  expect(0x80, "100,20")
  s.click(4)
  expect(0x100, "inner")
  s.click(5)
  expect(0x200, "outer")
  s.click(6)
  expect(0x400, "button beside")
  s.click(7)
  expect(0x800, "")
  s.close()
  return bad
}
@MainActor func presses() async -> Int {
  var bad = 0
  let log = Log(), s = Shown(Presses(log: log))
  await pause(60)
  func expect(_ bit: Int, _ want: String) {
    let got = log.take()
    if got != want { bad |= bit; print("presses", bit, "got:", got, "want:", want) }
  }
  _ = log.take()
  s.send(.leftMouseDown, 100, 20)
  expect(1, "down")
  await pause(300)
  expect(2, "long up")
  s.send(.leftMouseUp, 100, 20)
  s.click(0)
  expect(4, "down up")
  s.send(.leftMouseDown, 100, 60)
  s.send(.leftMouseDragged, 103, 60)
  expect(8, "")
  s.send(.leftMouseDragged, 110, 60)
  await pause(60)
  expect(0x10, "c10 moved=10 held=false")
  s.send(.leftMouseUp, 110, 60)
  await pause(60)
  expect(0x20, "e10@20 moved=0 held=false")
  s.send(.leftMouseDown, 100, 100)
  await pause(60)
  expect(0x40, "moved=0 held=true")
  await pause(250)
  expect(0x80, "moved=0 held=false")
  s.send(.leftMouseDragged, 130, 100)
  s.send(.leftMouseUp, 130, 100)
  expect(0x100, "dragged30")
  s.click(3)
  expect(0x200, "tap")
  s.drag(3, by: 40)
  expect(0x400, "drag")
  s.drag(4, by: 10)
  expect(0x800, "")
  s.drag(4, by: 10, .option)
  expect(0x1000, "180")
  s.close()
  return bad
}

@_silgen_name("swl_gestures") public func gestures(_ done: @escaping @convention(c) (Int) -> Void) {
  MainActor.assumeIsolated {
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.regular)
    Task { @MainActor in done(await taps() | (await presses()) << 16) }
    NSApp.run()
  }
}
