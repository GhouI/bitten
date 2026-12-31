// Lists: selecting rows with the mouse and the keys, menus about them,
// moving, deleting, swiping and dropping, and scrolling to a view.
import AppKit
import CoreGraphics
import Foundation
import SwiftUI
import UniformTypeIdentifiers

struct Fruit: Identifiable, Equatable {
  let id: String
}
@MainActor final class Model: ObservableObject {
  @Published var one: String?
  @Published var many: Set<Int> = []
  @Published var tab = 1
  @Published var fruits = ["apple", "banana", "cherry", "damson"].map { Fruit(id: $0) }
  @Published var open = true
  var log: [String] = []
  var prominent: Set<String> = []
  var proxy: ScrollViewProxy?
  func take() -> [String] {
    defer { log = [] }
    return log
  }
  var names: String { return fruits.map { String($0.id.first!) }.joined() }
}

/// Every row is 30 points high and starts at the top.
extension View {
  func rows() -> some View { return listStyle(.plain).environment(\.defaultMinListRowHeight, 30) }
}
struct Name: View {
  let text: String
  let model: Model
  @Environment(\.backgroundProminence) var prominence
  var body: some View {
    if prominence == .increased { model.prominent.insert(text) } else { model.prominent.remove(text) }
    return Text(text)
  }
}

struct One: View {
  @ObservedObject var model: Model
  var body: some View {
    List(model.fruits, selection: $model.one) { Name(text: $0.id, model: model) }.rows()
  }
}
struct Many: View {
  @ObservedObject var model: Model
  var body: some View {
    List(0..<10, id: \.self, selection: $model.many) { Text("Row \($0)") }.rows()
      .contextMenu(forSelectionType: Int.self) { rows in
        if !rows.isEmpty { Button("About \(rows.sorted())") {} }
      } primaryAction: { model.log.append("open \($0.sorted())") }
      .onDeleteCommand { model.log.append("delete \(model.many.sorted())") }
  }
}
/// Tags in sections, a link whose value is a tag, and a button.
struct Tagged: View {
  @ObservedObject var model: Model
  var body: some View {
    List(selection: $model.tab) {
      Section("First") {
        Text("One").tag(1)
        NavigationLink(value: 2) { Text("Two") }
        Button("Press") { model.log.append("pressed") }.buttonStyle(.plain)
      }
      Section(isExpanded: $model.open) {
        Text("Three").tag(3)
        Text("Off").tag("not an Int")
      } header: { Text("Second") }
    }
    .rows().environment(\.defaultMinListHeaderHeight, 30)
  }
}
struct Editing: View {
  @ObservedObject var model: Model
  var body: some View {
    List(selection: $model.one) {
      Text("Fixed")
      ForEach(model.fruits) { f in Text(f.id).deleteDisabled(f.id == "banana").moveDisabled(f.id == "damson") }
        .onMove { model.log.append("move \(Array($0)) \($1)"); model.fruits.move(fromOffsets: $0, toOffset: $1) }
        .onDelete { model.log.append("delete \(Array($0))"); model.fruits.remove(atOffsets: $0) }
        .onInsert(of: [UTType.plainText]) { i, items in model.log.append("insert \(i) \(items.count)") }
    }.rows()
  }
}
struct Swiping: View {
  @ObservedObject var model: Model
  var body: some View {
    List {
      Text("Mail").frame(maxWidth: .infinity, alignment: .leading)
        .swipeActions(edge: .leading) { Button("Read") { model.log.append("read") } }
        .swipeActions(allowsFullSwipe: false) {
          Button("Bin", role: .destructive) { model.log.append("bin") }
          Button("Flag") { model.log.append("flag") }
        }
    }.rows()
  }
}
struct Dropping: View {
  @ObservedObject var model: Model
  var body: some View {
    VStack(spacing: 0) {
      Color.red.frame(height: 30).onDrag { NSItemProvider(object: "text" as NSString) }
      Editing(model: model)
    }
  }
}
struct Scrolling: View {
  let model: Model
  var body: some View {
    ScrollViewReader { proxy in
      let _ = (model.proxy = proxy)
      ScrollView {
        VStack(spacing: 0) {
          ForEach(0..<100, id: \.self) { i in Color(.sRGB, red: Double(i) / 255, green: 1, blue: 0).frame(height: 10) }
          Color.blue.frame(height: 10).id("end")
        }
      }
    }
  }
}

final class Wheel: NSEvent {
  let point: NSPoint, dx: CGFloat
  init(_ point: NSPoint, _ dx: CGFloat) {
    self.point = point
    self.dx = dx
    super.init()
  }
  required init?(coder: NSCoder) { fatalError() }
  override var locationInWindow: NSPoint { return point }
  override var scrollingDeltaX: CGFloat { return dx }
  override var scrollingDeltaY: CGFloat { return 0 }
}
@MainActor final class Shown {
  let window: NSWindow, host: NSView
  init<V: View>(_ view: V, _ height: CGFloat = 330) {
    host = NSHostingView(rootView: view)
    window = NSWindow(contentRect: NSMakeRect(100, 100, 200, height), styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    window.makeKeyAndOrderFront(nil)
    window.makeFirstResponder(host)
  }
  func event(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat, _ mods: NSEvent.ModifierFlags = [], _ clicks: Int = 1) -> NSEvent {
    return NSEvent.mouseEvent(with: type, location: NSMakePoint(x, host.bounds.height - y), modifierFlags: mods, timestamp: 0,
                              windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
  }
  func click(_ y: CGFloat, x: CGFloat = 150, _ mods: NSEvent.ModifierFlags = [], clicks: Int = 1) async {
    window.sendEvent(event(.leftMouseDown, x, y, mods, clicks))
    window.sendEvent(event(.leftMouseUp, x, y, mods, clicks))
    await settle()
  }
  func key(_ code: UInt16, _ s: String, _ mods: NSEvent.ModifierFlags = []) async {
    window.sendEvent(NSEvent.keyEvent(with: .keyDown, location: NSMakePoint(0, 0), modifierFlags: mods, timestamp: 0, windowNumber: window.windowNumber,
                                      context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: code)!)
    await settle()
  }
  func drag(_ from: CGFloat, _ to: CGFloat) async {
    window.sendEvent(event(.leftMouseDown, 150, from))
    for i in 1...10 { window.sendEvent(event(.leftMouseDragged, 150, from + (to - from) * CGFloat(i) / 10)) }
    window.sendEvent(event(.leftMouseUp, 150, to))
    await settle()
  }
  func swipe(_ dx: CGFloat, _ y: CGFloat) async {
    host.scrollWheel(with: Wheel(NSMakePoint(100, host.bounds.height - y), dx))
    await settle()
  }
  func menu(_ y: CGFloat) -> [String] { return host.menu(for: event(.rightMouseDown, 150, y))?.items.map { $0.title } ?? [] }
  func pixel(_ x: Int, _ y: Int) -> UInt32 {
    let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    let w = Int(host.bounds.width), h = Int(host.bounds.height)
    let c = CGBitmapContextCreate(nil, w, h, 8, 0, CGColorSpaceCreateDeviceRGB(), info)!
    CGContextTranslateCTM(c, 0, CGFloat(h))
    CGContextScaleCTM(c, 1, -1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
    host.draw(host.bounds)
    NSGraphicsContext.current = nil
    return CGBitmapContextGetData(c)!.load(fromByteOffset: y * CGBitmapContextGetBytesPerRow(c) + x * 4, as: UInt32.self) & 0xffffff
  }
  func close() {
    window.contentView = NSView()
    window.close()
  }
}
func settle() async { try? await Task.sleep(nanoseconds: 60_000_000) }
let up = "\u{F700}", down = "\u{F701}"

@MainActor func selecting() async -> Int {
  var bad = 0
  let m = Model()
  var s = Shown(One(model: m))
  await settle()
  await s.click(45)
  if m.one != "banana" || m.prominent != ["banana"] { bad |= 1; print(m.one as Any, m.prominent) }
  if s.pixel(150, 45) == s.pixel(150, 15) || s.pixel(150, 15) != 0xffffff { bad |= 2 }
  await s.key(125, down)
  if m.one != "cherry" || m.prominent != ["cherry"] { bad |= 4; print(m.one as Any, m.prominent) }
  await s.key(126, up)
  await s.key(126, up)
  await s.key(126, up)
  if m.one != "apple" { bad |= 8 }
  await s.click(45, .command)
  if m.one != "banana" { bad |= 0x10 }
  await s.click(45, .command)
  if m.one != nil { bad |= 0x20 }
  await s.click(75)
  await s.click(300)                        // below the rows
  if m.one != nil { bad |= 0x40 }
  s.close()

  s = Shown(Many(model: m))
  await settle()
  await s.click(45)
  await s.click(135, .shift)
  if m.many != [1, 2, 3, 4] { bad |= 0x80; print(m.many) }
  await s.click(75, .command)
  await s.click(255, .command)
  if m.many != [1, 3, 4, 8] { bad |= 0x100; print(m.many) }
  if s.menu(45) != ["About [1, 3, 4, 8]"] || s.menu(15) != ["About [0]"] || !s.menu(320).isEmpty { bad |= 0x200; print(s.menu(45), s.menu(15), s.menu(320)) }
  await s.click(15)
  await s.click(15, clicks: 2)
  await s.key(125, down, .shift)
  await s.key(125, down, .shift)
  if m.many != [0, 1, 2] { bad |= 0x400; print(m.many) }
  await s.key(36, "\r")
  await s.key(51, "\u{7f}")
  _ = NSApp.sendAction(NSSelectorFromString("delete:"), to: s.host, from: nil)
  let did = m.take()
  if did != ["open [0]", "open [0, 1, 2]", "delete [0, 1, 2]", "delete [0, 1, 2]"] { bad |= 0x800; print(did) }
  _ = NSApp.sendAction(NSSelectorFromString("selectAll:"), to: s.host, from: nil)
  if m.many.count != 10 { bad |= 0x1000 }
  s.close()

  // Header, One, Two, the button, header, Three, Off.
  s = Shown(Tagged(model: m))
  await settle()
  await s.click(75)
  if m.tab != 2 { bad |= 0x2000; print(m.tab) }
  await s.click(105, x: 20)
  await s.click(15)
  await s.click(195)
  if m.tab != 2 || m.take() != ["pressed"] { bad |= 0x4000; print(m.tab) }
  await s.click(165)
  if m.tab != 3 { bad |= 0x8000; print(m.tab) }
  await s.click(300)                        // a selection that cannot be empty
  if m.tab != 3 { bad |= 0x10000 }
  await s.click(135)
  if m.open { bad |= 0x20000 }
  await s.click(165)
  if m.tab != 3 { bad |= 0x40000 }
  s.close()
  return bad
}

@MainActor func editing() async -> Int {
  var bad = 0
  let m = Model()
  var s = Shown(Editing(model: m))
  let canDelete = { s.host.responds(to: NSSelectorFromString("delete:")) }
  await settle()
  await s.drag(45, 122)                     // apple between cherry and damson
  if m.names != "bcad" || m.take() != ["move [0] 3"] { bad |= 0x80000; print(m.names) }
  await s.drag(105, 5)                      // to the top, which is not the fixed row's
  if m.names != "abcd" || m.take() != ["move [2] 0"] { bad |= 0x100000; print(m.names) }
  await s.drag(135, 45)                     // damson stays
  await s.drag(15, 100)                     // and so does what is not the ForEach's
  await s.drag(45, 58)                      // and what is dropped where it was
  if m.names != "abcd" || !m.take().isEmpty { bad |= 0x200000; print(m.names) }
  if canDelete() { bad |= 0x400000 }
  await s.click(75)
  if m.one != "banana" || canDelete() { bad |= 0x800000 }
  await s.click(105)
  if !canDelete() { bad |= 0x1000000 }
  _ = NSApp.sendAction(NSSelectorFromString("delete:"), to: s.host, from: nil)
  await settle()
  if m.names != "abd" || m.take() != ["delete [2]"] { bad |= 0x2000000; print(m.names) }
  await s.swipe(-50, 45)
  await s.click(45, x: 180)
  if m.names != "bd" || m.take() != ["delete [0]"] { bad |= 0x4000000; print(m.names) }
  s.close()

  s = Shown(Swiping(model: m))
  await settle()
  await s.swipe(-60, 15)
  await s.click(15, x: 185)                 // from the edge, in the order given
  await s.swipe(-120, 15)
  await s.click(15, x: 100)
  await s.swipe(-300, 15)                   // no full swipe that way
  await s.swipe(250, 15)                    // closes
  await s.swipe(150, 15)
  let did = m.take()
  if did != ["bin", "flag", "read"] { bad |= 0x8000000; print(did) }
  s.close()

  m.fruits = ["x", "y"].map { Fruit(id: $0) }
  s = Shown(Dropping(model: m))
  await settle()
  await s.drag(15, 82)                      // the fixed row is at 30, x at 60
  await s.drag(15, 125)
  m.fruits = []
  await settle()
  await s.drag(15, 200)
  let dropped = m.take()
  if dropped != ["insert 1 1", "insert 2 1", "insert 0 1"] { bad |= 0x10000000; print(dropped) }
  s.close()
  return bad
}

@MainActor func scrolling() async -> Int {
  var bad = 0
  let m = Model()
  var s = Shown(Scrolling(model: m), 100)
  await settle()
  func top() -> UInt32 { return s.pixel(3, 5) >> 16 }
  m.proxy?.scrollTo(50, anchor: .top)
  await settle()
  if top() != 50 { bad |= 0x20000000; print(top()) }
  m.proxy?.scrollTo(55)                     // in sight already
  await settle()
  if top() != 50 { bad |= 0x40000000 }
  m.proxy?.scrollTo(62)
  await settle()
  if top() != 53 { bad |= 0x80000000; print(top()) }
  m.proxy?.scrollTo(20, anchor: .center)
  await settle()
  m.proxy?.scrollTo("none")
  await settle()
  if top() != 15 && top() != 16 { bad |= 0x100000000; print(top()) }
  m.proxy?.scrollTo("end", anchor: .bottom)
  await settle()
  if s.pixel(3, 95) & 0xff != 0xff { bad |= 0x200000000 }
  s.close()
  // The arrow keys keep the row they choose in sight.
  m.many = [0]
  s = Shown(Many(model: m), 90)
  await settle()
  for _ in 0..<5 { await s.key(125, down) }
  await s.click(75)
  if m.many != [5] { bad |= 0x400000000; print(m.many) }
  s.close()
  return bad
}

@_silgen_name("swl_lists") public func lists(_ finish: @escaping @convention(c) (Int) -> Void) {
  MainActor.assumeIsolated {
    _ = NSApplication.shared
    Task { @MainActor in
      var bad = await selecting()
      bad |= await editing()
      bad |= await scrolling()
      finish(bad)
    }
    NSApp.run()
  }
}
