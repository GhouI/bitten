// Styles a program writes for its controls: what each is given, the style
// next out inside a style, and a button's while it is pressed. Text fields
// without a box, over several lines, and for values.
import AppKit
import CoreGraphics
import Foundation
import SwiftUI

let red = Color(.sRGB, red: 1, green: 0, blue: 0), green = Color(.sRGB, red: 0, green: 1, blue: 0), blue = Color(.sRGB, red: 0, green: 0, blue: 1)
@MainActor final class Model: ObservableObject {
  @Published var on = false
  @Published var open = false
  @Published var text = ""
  @Published var number = 5
  @Published var maybe: Double? = 2.5
  @Published var price = 7
  var log: [String] = []
  func take() -> [String] {
    defer { log = [] }
    return log
  }
}

/// Each part of a control is a coloured block of 20 by 20 points.
struct Block: View {
  let color: Color
  var body: some View { color.frame(width: 20, height: 20) }
}
struct TitleFirst: LabelStyle {
  func makeBody(configuration: Configuration) -> some View { HStack(spacing: 0) { configuration.title; configuration.icon } }
}
struct Bar: ProgressViewStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: 0) {
      configuration.label
      configuration.currentValueLabel
      blue.frame(width: 100 * (configuration.fractionCompleted ?? 1), height: 20)
    }
  }
}
struct Reversed: LabeledContentStyle {
  func makeBody(configuration: Configuration) -> some View { HStack(spacing: 0) { configuration.content; configuration.label } }
}
struct Boxed: GroupBoxStyle {
  func makeBody(configuration: Configuration) -> some View { HStack(spacing: 0) { configuration.content; configuration.label } }
}
struct Lamp: ToggleStyle {
  func makeBody(configuration: Configuration) -> some View {
    Button { configuration.isOn.toggle() } label: {
      HStack(spacing: 0) { configuration.label; Block(color: configuration.isOn ? green : red) }
    }.buttonStyle(.plain)
  }
}
/// Adds to the style next out.
struct Marked: ToggleStyle {
  func makeBody(configuration: Configuration) -> some View { HStack(spacing: 0) { Block(color: blue); Toggle(configuration) } }
}
struct Fold: DisclosureGroupStyle {
  func makeBody(configuration: Configuration) -> some View {
    VStack(spacing: 0) {
      Button { configuration.isExpanded.toggle() } label: { configuration.label }.buttonStyle(.plain)
      if configuration.isExpanded { configuration.content }
    }
  }
}
struct Pressable: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View { configuration.isPressed ? green : red }
}
struct Padded: TextFieldStyle {
  func _body(configuration: TextField<_Label>) -> some View { configuration.textFieldStyle(.plain).padding(10).background(green) }
}

struct Parts: View {
  @ObservedObject var model: Model
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Label { Block(color: red) } icon: { Block(color: green) }.labelStyle(TitleFirst())
      ProgressView(value: 1, total: 4) { Block(color: red) } currentValueLabel: { Block(color: green) }.progressViewStyle(Bar())
      LabeledContent { Block(color: red) } label: { Block(color: green) }.labeledContentStyle(Reversed())
      GroupBox { Block(color: red) } label: { Block(color: green) }.groupBoxStyle(Boxed())
      Toggle(isOn: $model.on) { Block(color: red) }.toggleStyle(Marked()).toggleStyle(Lamp())
      DisclosureGroup(isExpanded: $model.open) { Block(color: green) } label: { Block(color: blue) }.disclosureGroupStyle(Fold())
    }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }
}
/// Fields 30 points apart, and a button.
struct Fields: View {
  @ObservedObject var model: Model
  var body: some View {
    VStack(spacing: 0) {
      TextField("", text: $model.text).textFieldStyle(.plain).frame(height: 30)
      TextField("", text: $model.text, onEditingChanged: { model.log.append("editing \($0)") }, onCommit: { model.log.append("commit") }).frame(height: 30)
      TextField("Number", value: $model.number, format: .number).frame(height: 30)
      TextField("Maybe", value: $model.maybe, format: .number).frame(height: 30)
      TextField("Price", value: $model.price, formatter: NumberFormatter()).frame(height: 30)
      Button("") {}.buttonStyle(Pressable()).frame(height: 30)
      TextField("", text: $model.text, axis: .vertical).textFieldStyle(Padded())
    }.frame(maxHeight: .infinity, alignment: .top).background(Color.white)
  }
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

@MainActor func parts() async -> Int {
  var bad = 0
  let m = Model(), s = Shown(Parts(model: m))
  await settle()
  func row(_ n: Int, _ count: Int) -> [UInt32] { return (0..<count).map { s.pixel($0 * 20 + 10, n * 20 + 10) } }
  let r: UInt32 = 0xff0000, g: UInt32 = 0x00ff00, b: UInt32 = 0x0000ff
  if row(0, 2) != [r, g] { bad |= 1; print(row(0, 2)) }
  if row(1, 4) != [r, g, b, s.pixel(150, 30)] { bad |= 2; print(row(1, 4)) }
  if row(2, 2) != [r, g] { bad |= 4 }
  if row(3, 2) != [r, g] { bad |= 8 }
  if row(4, 3) != [b, r, r] { bad |= 0x10; print(row(4, 3)) }
  await s.click(90, x: 50)
  if !m.on || row(4, 3) != [b, r, g] { bad |= 0x20; print(m.on, row(4, 3)) }
  if row(5, 1) != [b] || row(6, 1) == [g] { bad |= 0x40 }
  await s.click(110, x: 10)
  if !m.open || row(6, 1) != [g] { bad |= 0x80; print(m.open, row(6, 1)) }
  s.close()
  return bad
}

@MainActor func fields() async -> Int {
  var bad = 0
  let m = Model(), s = Shown(Fields(model: m))
  await settle()
  func type(_ text: String) async { for c in text { await s.key(0, String(c)) } }
  // (Only the second has a box, whose edge is its frame's.)
  if (8..<22).contains(where: { s.pixel(0, $0) != 0xffffff }) || (38..<52).allSatisfy({ s.pixel(0, $0) == 0xffffff }) { bad |= 0x100 }
  if s.pixel(100, 185) != 0x00ff00 || s.pixel(100, 220) != 0xffffff { bad |= 0x200; print(String(s.pixel(100, 220), radix: 16)) }

  await s.click(45)
  await type("hi")
  await s.key(36, "\r")
  if m.text != "hi" || m.take() != ["editing true", "commit"] { bad |= 0x400; print(m.text) }
  // A value changes when editing ends, by Return or by going elsewhere.
  await s.click(75)
  if m.take() != ["editing false"] { bad |= 0x800 }
  await type("7")
  if m.number != 5 { bad |= 0x1000; print(m.number) }
  await s.key(36, "\r")
  if m.number != 57 { bad |= 0x2000; print(m.number) }
  await type("x")
  await s.click(105)
  if m.number != 57 { bad |= 0x4000; print(m.number) }
  for _ in 0..<3 { await s.key(51, "\u{7f}") }
  await s.click(135)
  if m.maybe != nil { bad |= 0x8000; print(m.maybe as Any) }
  await type("1")
  await s.key(36, "\r")
  if m.price != 71 { bad |= 0x10000; print(m.price) }

  // The button's style while the mouse is down on it.
  if s.pixel(5, 165) != 0xff0000 { bad |= 0x20000 }
  s.window.sendEvent(s.event(.leftMouseDown, 100, 165))
  await settle()
  if s.pixel(5, 165) != 0x00ff00 { bad |= 0x40000 }
  s.window.sendEvent(s.event(.leftMouseUp, 100, 165))
  await settle()
  if s.pixel(5, 165) != 0xff0000 { bad |= 0x80000 }

  // Several lines: by width, and by Option-Return.
  m.text = String(repeating: "word ", count: 12)
  await settle()
  if s.pixel(100, 225) != 0x00ff00 { bad |= 0x100000; print(String(s.pixel(100, 225), radix: 16)) }
  m.text = "a"
  await settle()
  if s.pixel(100, 225) != 0xffffff { bad |= 0x200000 }
  await s.click(195)
  await s.key(36, "\r", .option)
  await type("b")
  if m.text != "a\nb" { bad |= 0x400000; print(m.text) }
  s.close()
  return bad
}

@_silgen_name("swl_controlstyles") public func controlStyles(_ done: @escaping @convention(c) (Int) -> Void) {
  MainActor.assumeIsolated {
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.regular)
    Task { @MainActor in done(await parts() | (await fields())) }
    NSApp.run()
  }
}
