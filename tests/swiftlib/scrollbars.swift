// The scroll bars of SwiftUI's scroll views, in both styles: where they are,
// when there are any, and that they and the content move together.
import AppKit
import SwiftUI

/// 100 rows of 10 points, each as red as its number, and all green.
struct Rows: View {
  var count = 100
  var body: some View {
    VStack(spacing: 0) {
      ForEach(0..<count, id: \.self) { i in Color(.sRGB, red: Double(i) / 255, green: 1, blue: 0).frame(height: 10) }
    }
  }
}

func row(_ i: Int) -> UInt32 { return UInt32(i) << 16 | 0xff00 }
@MainActor var window: NSWindow! = nil
@MainActor final class Shown<V: View> {
  let host: NSHostingView<V>
  let width: Int, height: Int
  init(_ view: V, _ width: Int = 100, _ height: Int = 80) {
    self.width = width
    self.height = height
    if window == nil {
      _ = NSApplication.shared
      window = NSWindow(contentRect: NSMakeRect(0, 0, 300, 300), styleMask: .titled, backing: .buffered, defer: false)
      window.makeKeyAndOrderFront(nil)
    }
    host = NSHostingView(rootView: view)
    host.frame = NSMakeRect(20, 20, CGFloat(width), CGFloat(height))
    for v in window.contentView!.subviews { v.removeFromSuperview() }
    window.contentView!.addSubview(host)
    window.display()
  }
  var bars: [NSScroller] {
    var found: [NSScroller] = []
    func look(_ v: NSView) {
      for s in v.subviews where !s.isHidden {
        if let b = s as? NSScroller { found.append(b) }
        look(s)
      }
    }
    look(host)
    return found
  }
  /// The colour at a point from the top left.
  func pixel(_ x: Int, _ y: Int) -> UInt32 {
    let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    let c = CGBitmapContextCreate(nil, width, height, 8, 0, CGColorSpaceCreateDeviceRGB(), info)!
    CGContextSetRGBFillColor(c, 1, 1, 1, 1)
    CGContextFillRect(c, CGRect(origin: CGPoint(x: 0, y: 0), size: CGSize(width: width, height: height)))
    CGContextTranslateCTM(c, 0, CGFloat(height))
    CGContextScaleCTM(c, 1, -1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
    host.draw(host.bounds)
    NSGraphicsContext.current = nil
    return CGBitmapContextGetData(c)!.load(fromByteOffset: y * CGBitmapContextGetBytesPerRow(c) + x * 4, as: UInt32.self) & 0xffffff
  }
  /// The number of the row at the top.
  var top: Int { return Int(pixel(3, 5) >> 16) }
  func event(_ type: NSEvent.EventType, _ v: NSView, _ x: CGFloat, _ y: CGFloat) -> NSEvent {
    return NSEvent.mouseEvent(with: type, location: v.convert(NSMakePoint(x, y), to: nil), modifierFlags: [], timestamp: 0,
                              windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
  }
  /// Presses at one place of a scroller and lets go at another, as the window gets it.
  func drag(_ s: NSScroller, _ from: NSPoint, _ to: NSPoint) {
    NSApp.post(event(.leftMouseDragged, s, to.x, to.y), atStart: false)
    NSApp.post(event(.leftMouseUp, s, to.x, to.y), atStart: false)
    window.sendEvent(event(.leftMouseDown, s, from.x, from.y))
    window.display()
  }
  func key(_ code: UInt16, _ character: Int) {
    let c = String(UnicodeScalar(UInt32(character))!)
    window.makeFirstResponder(host)
    window.sendEvent(NSEvent.keyEvent(with: .keyDown, location: NSPoint(), modifierFlags: [], timestamp: 0,
                                      windowNumber: window.windowNumber, context: nil, characters: c,
                                      charactersIgnoringModifiers: c, isARepeat: false, keyCode: code)!)
    window.display()
  }
}
@MainActor func style(_ setting: String?) { UserDefaults.standard.set(setting, forKey: "AppleShowScrollBars") }

@_silgen_name("swl_bars_overlay") public func overlay() -> Int {
  return MainActor.assumeIsolated {
    var bad = 0
    let s = Shown(ScrollView { Rows() })
    guard s.bars.count == 1, let bar = s.bars.first else { return 1 }
    if bar.scrollerStyle != .overlay || bar.frame != NSMakeRect(84, 0, 16, 80) { bad |= 2 }
    if abs(bar.knobProportion - 0.08) > 0.001 || bar.doubleValue != 0 || s.top != 0 { bad |= 4 }
    if s.pixel(99, 75) != row(7) { bad |= 8 }                    // it takes no room
    if s.pixel(94, 10) == row(1) { bad |= 0x10 }                 // and shows at first
    s.drag(bar, NSMakePoint(8, 5), NSMakePoint(8, 35))            // half way: the knob is 20 of 80 points
    if bar.doubleValue != 0.5 || s.top != 46 { bad |= 0x20 }
    s.drag(bar, NSMakePoint(8, 78), NSMakePoint(8, 78))           // a page
    if s.top != 53 || abs(bar.doubleValue - 530 / 920) > 0.001 { bad |= 0x40 }
    s.key(119, 0xF72B)
    if s.top != 92 || bar.doubleValue != 1 { bad |= 0x80 }
    s.key(116, 0xF72C)
    if s.top != 85 || abs(bar.doubleValue - 850 / 920) > 0.001 { bad |= 0x100 }
    let until = Date(timeIntervalSinceNow: 1.5)
    while until.timeIntervalSinceNow > 0 { RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05)) }
    if s.pixel(94, 76) != row(92) { bad |= 0x200 }               // gone again
    if s.host.hitTest(NSMakePoint(20 + 94, 30)) is NSScroller { bad |= 0x400 }
    return bad
  }
}

@_silgen_name("swl_bars_legacy") public func legacy() -> Int {
  return MainActor.assumeIsolated {
    var bad = 0
    style("Always")
    defer { style(nil) }
    var s = Shown(ScrollView { Rows() })
    guard s.bars.count == 1, let bar = s.bars.first else { return 1 }
    if bar.scrollerStyle != .legacy || bar.frame != NSMakeRect(85, 0, 15, 80) { bad |= 2 }
    if s.pixel(84, 15) != row(1) || s.pixel(86, 40) == row(4) { bad |= 4 }  // the rows end where it begins
    s.drag(bar, NSMakePoint(8, 5), NSMakePoint(8, 200))
    if s.top != 92 || bar.doubleValue != 1 { bad |= 8 }
    // Nothing to scroll, no bar, and all of the room for the content.
    s = Shown(ScrollView { Rows(count: 3) })
    if !s.bars.isEmpty || s.pixel(99, 15) != row(1) { bad |= 0x10 }
    // Just wide enough, until the other bar takes its room.
    let both = Shown(ScrollView([.horizontal, .vertical]) { Rows().frame(width: 95) })
    if both.bars.map({ $0.frame }) != [NSMakeRect(85, 0, 15, 65), NSMakeRect(0, 65, 85, 15)] { bad |= 0x20 }
    return bad
  }
}

@_silgen_name("swl_bars_visibility") public func visibility() -> Int {
  return MainActor.assumeIsolated {
    var bad = 0
    @MainActor func count<V: View>(_ v: V) -> Int { return Shown(v).bars.count }
    let rows = ScrollView { Rows() }, two = ScrollView([.horizontal, .vertical]) { Rows().frame(width: 300) }
    if count(rows.scrollIndicators(.hidden)) != 0 || count(rows.scrollIndicators(.never)) != 0 { bad |= 1 }
    if count(ScrollView(showsIndicators: false) { Rows() }) != 0 || count(rows.scrollIndicators(.visible)) != 1 { bad |= 2 }
    if count(two) != 2 || count(two.scrollIndicators(.hidden, axes: .horizontal)) != 1 { bad |= 4 }
    // What is said of an axis goes no further than the scroll view that has it.
    let inner = ScrollView { ScrollView { Rows() }.frame(height: 200) }
    if count(inner) != 2 || count(inner.scrollIndicators(.never)) != 1 { bad |= 8 }
    let crossed = ScrollView(.horizontal) { ScrollView { Rows() }.frame(width: 300, height: 60) }
    if count(crossed) != 2 || count(crossed.scrollIndicators(.never)) != 0 { bad |= 0x10 }
    // Margins of the bar alone.
    let bar = Shown(rows.contentMargins(.vertical, 10, for: .scrollIndicators))
    if bar.bars.first?.frame != NSMakeRect(84, 10, 16, 60) || bar.top != 0 { bad |= 0x20 }
    style("Always")
    defer { style(nil) }
    // A user with a mouse has only the bars: `hidden` leaves them, `never` does not.
    if count(rows.scrollIndicators(.hidden)) != 1 || count(rows.scrollIndicators(.never)) != 0 { bad |= 0x40 }
    return bad
  }
}

@_silgen_name("swl_bars_containers") public func containers() -> Int {
  return MainActor.assumeIsolated {
    var bad = 0
    for setting in [nil, "Always"] as [String?] {
      style(setting)
      let list = Shown(List { ForEach(0..<50, id: \.self) { Text("Row \($0)") } })
      let bars = list.bars
      if bars.count != 1 || bars[0].frame.maxX != 100 || bars[0].knobProportion > 0.2 { bad |= 1 }
      if let b = bars.first {
        list.drag(b, NSMakePoint(8, 5), NSMakePoint(8, 200))
        if b.doubleValue != 1 { bad |= 2 }
      }
      let form = Shown(Form { ForEach(0..<50, id: \.self) { Text("Row \($0)") } })
      if form.bars.count != 1 { bad |= 4 }
    }
    style(nil)
    return bad
  }
}

final class Model: ObservableObject {
  @Published var shows = true
  @Published var flashes = 0
}
struct Changing: View {
  @ObservedObject var model: Model
  var body: some View {
    if model.shows { ScrollView { Rows() }.scrollIndicatorsFlash(onAppear: false).scrollIndicatorsFlash(trigger: model.flashes) }
    else { Color.white }
  }
}
@_silgen_name("swl_bars_changes") public func changes() -> Int {
  return MainActor.assumeIsolated {
    var bad = 0
    @MainActor func settle() {
      RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
      window.display()
    }
    let model = Model()
    let s = Shown(Changing(model: model))
    guard let bar = s.bars.first else { return 1 }
    if s.pixel(94, 10) != row(1) { bad |= 2 }                    // it was told not to flash
    model.flashes += 1
    settle()
    settle()
    if s.pixel(94, 10) == row(1) { bad |= 4 }
    // The user's setting changes while the view is there.
    style("Always")
    settle()
    if s.bars.first !== bar || bar.scrollerStyle != .legacy || bar.frame.width != 15 { bad |= 8 }
    style(nil)
    settle()
    if bar.scrollerStyle != .overlay || s.pixel(99, 75) != row(7) { bad |= 0x10 }
    model.shows = false
    settle()
    settle()
    if bar.superview != nil { bad |= 0x20 }                       // it goes with its scroll view
    return bad
  }
}
