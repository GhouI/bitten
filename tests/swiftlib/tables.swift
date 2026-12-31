// Tables: selecting rows, sorting by a column's title, dragging a column's
// edge, rows under rows, menus of rows, and what the builders accept.
import AppKit
import CoreGraphics
import Foundation
import SwiftUI

struct Fruit: Identifiable, Equatable {
  let id: String, count: Int
}
let fruits = [Fruit(id: "cherry", count: 2), Fruit(id: "apple", count: 3), Fruit(id: "banana", count: 1)]
@MainActor final class Model: ObservableObject {
  @Published var one: String?
  @Published var many: Set<String> = []
  @Published var order: [KeyPathComparator<Fruit>] = []
  @Published var extra = false
  @Published var open = false
  @Published var width: CGFloat = 0
}

/// Two columns of 200 points, each of which shows a colour. Titles are 24
/// points high and rows 30.
struct Sorted: View {
  @ObservedObject var model: Model
  var body: some View {
    Table(fruits.sorted(using: model.order), selection: $model.one, sortOrder: $model.order) {
      TableColumn("Name", value: \.id)
      TableColumn("Count", value: \.count) { Text("\($0.count)") }
      if model.extra { TableColumn("More", value: \.count) { _ in Text("more") } }
    }
    .tableStyle(.bordered(alternatesRowBackgrounds: false)).environment(\.defaultMinListRowHeight, 30)
  }
}
struct Many: View {
  @ObservedObject var model: Model
  var body: some View {
    Table(fruits, selection: $model.many) {
      TableColumn("Name") { (f: Fruit) in GeometryReader { g in
        let _ = (model.width != g.size.width ? DispatchQueue.main.async { model.width = g.size.width } : ())
        Color.clear
      } }.width(min: 50, ideal: 100, max: 300)
      TableColumn("Count") { Text("\($0.count)") }.width(60)
    }
    .tableStyle(.bordered).environment(\.defaultMinListRowHeight, 30)
  }
}
/// Rows given one by one, in a loop, from a collection, by choice, and under
/// another.
struct Built: View {
  @ObservedObject var model: Model
  var body: some View {
    Table(of: Fruit.self, selection: $model.one) {
      TableColumn("Name", value: \.id)
    } rows: {
      TableRow(Fruit(id: "first", count: 0)).contextMenu { Button("Own") {} }
      DisclosureTableRow(Fruit(id: "parent", count: 0), isExpanded: $model.open) {
        ForEach(fruits) { TableRow($0) }
      }
      if model.extra { TableRow(Fruit(id: "yes", count: 0)) } else { TableRow(Fruit(id: "no", count: 0)) }
      ForEach(fruits.reversed()) { f in TableRow(Fruit(id: "r-" + f.id, count: 0)) }
    }
    .tableStyle(.bordered).tableColumnHeaders(.hidden).environment(\.defaultMinListRowHeight, 30)
  }
}

@MainActor final class Shown {
  let window: NSWindow, host: NSView
  init<V: View>(_ view: V, _ height: CGFloat = 330) {
    host = NSHostingView(rootView: view)
    window = NSWindow(contentRect: NSMakeRect(100, 100, 400, height), styleMask: [.titled], backing: .buffered, defer: false)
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
  func drag(_ from: CGFloat, _ to: CGFloat, y: CGFloat) async {
    window.sendEvent(event(.leftMouseDown, from, y))
    for i in 1...10 { window.sendEvent(event(.leftMouseDragged, from + (to - from) * CGFloat(i) / 10, y)) }
    window.sendEvent(event(.leftMouseUp, to, y))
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

@MainActor func check() async -> Int {
  var bad = 0
  let m = Model()
  var s = Shown(Sorted(model: m))
  await settle()
  func row(_ n: Int) -> CGFloat { return 24 + 15 + CGFloat(n) * 30 }
  await s.click(row(0))
  if m.one != "cherry" { bad |= 1; print(m.one as Any) }
  let plain = s.pixel(5, Int(row(1)))
  if s.pixel(5, Int(row(0))) == plain { bad |= 2 }
  // By name, then the other way, then by count, which keeps the name second.
  await s.click(12, x: 50)
  if m.order.count != 1 || m.order.first?.order != .forward { bad |= 4; print(m.order.count) }
  if m.one != "cherry" || s.pixel(5, Int(row(2))) == plain { bad |= 8 }
  await s.click(row(0))
  if m.one != "apple" { bad |= 0x10; print(m.one as Any) }
  await s.click(12, x: 50)
  if m.order.first?.order != .reverse { bad |= 0x20 }
  await s.click(12, x: 250)
  if m.order.count != 2 || m.order.first?.keyPath != \Fruit.count || m.order.first?.order != .forward { bad |= 0x40; print(m.order.count) }
  await s.click(row(0))
  if m.one != "banana" { bad |= 0x80; print(m.one as Any) }
  // A third column takes a third of the room.
  m.extra = true
  await settle()
  await s.click(12, x: 370)
  if m.order.first?.keyPath != \Fruit.count || m.order.first?.order != .reverse { bad |= 0x100 }
  s.close()

  s = Shown(Many(model: m))
  await settle()
  // 400 points, less 60 for the second column, but at most 300; 5 each side.
  if m.width != 290 { bad |= 0x200; print(m.width) }
  await s.click(row(0))
  await s.click(row(2), .shift)
  if m.many != ["cherry", "apple", "banana"] { bad |= 0x400; print(m.many) }
  await s.click(row(1), .command)
  if m.many != ["cherry", "banana"] { bad |= 0x800; print(m.many) }
  await s.drag(300, 200, y: 12)
  if m.width != 190 { bad |= 0x1000; print(m.width) }
  await s.drag(200, 10, y: 12)
  if m.width != 40 || m.many != ["cherry", "banana"] { bad |= 0x2000; print(m.width) }
  s.close()

  m.extra = false
  s = Shown(Built(model: m))
  await settle()
  func at(_ n: Int) async -> String? {
    await s.click(15 + CGFloat(n) * 30)
    return m.one
  }
  var seen: [String?] = []
  for n in 0..<6 { seen.append(await at(n)) }
  if seen != ["first", "parent", "no", "r-banana", "r-apple", "r-cherry"] { bad |= 0x4000; print(seen) }
  if s.menu(15) != ["Own"] || !s.menu(45).isEmpty { bad |= 0x8000; print(s.menu(15), s.menu(45)) }
  m.extra = true
  await s.click(45, x: 14)                  // the triangle
  if !m.open { bad |= 0x10000 }
  seen = []
  for n in 1..<6 { seen.append(await at(n)) }
  if seen != ["parent", "cherry", "apple", "banana", "yes"] { bad |= 0x20000; print(seen) }
  s.close()
  return bad
}

@_silgen_name("swl_tables") public func tables(_ done: @escaping @convention(c) (Int) -> Void) {
  MainActor.assumeIsolated {
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.regular)
    Task { @MainActor in done(await check()) }
    NSApp.run()
  }
}
