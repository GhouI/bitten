// What people do in SwiftUI windows: split views and their sidebar, window
// titles, tabs, dragging and dropping, alerts and popovers about an item, and
// the panels that open and save files.
import AppKit
import Foundation
import SwiftUI
import UniformTypeIdentifiers

@MainActor final class Log {
  static var lines: [String] = []
  static var shown: Set<String> = []
  static func take() -> [String] {
    defer { lines = [] }
    return lines
  }
}
struct Mark: View {
  let name: String
  var body: some View {
    Log.shown.insert(name)
    return Color.blue.frame(maxWidth: .infinity, maxHeight: .infinity)
      .onAppear { Log.lines.append("+\(name)") }.onDisappear { Log.lines.append("-\(name)") }
  }
}

final class Model: ObservableObject {
  @Published var columns = NavigationSplitViewVisibility.all
  @Published var tab = "one"
  @Published var targeted = false
  @Published var alert: Item?
  @Published var popover: Item?
  @Published var bare = false
  @Published var dialog = false
  @Published var exporting = false
  @Published var importing = false
  @Published var moving = false
  var results: [String] = []
}
struct Item: Identifiable {
  let id: Int
}

struct Columns: View {
  @ObservedObject var model: Model
  var body: some View {
    NavigationSplitView(columnVisibility: $model.columns) {
      Mark(name: "sidebar").navigationSplitViewColumnWidth(min: 100, ideal: 120, max: 200).navigationTitle("Sidebar")
    } content: {
      Mark(name: "content").navigationSplitViewColumnWidth(150)
    } detail: {
      GeometryReader { g in
        Mark(name: "detail").onAppear { Log.lines.append("detail \(Int(g.size.width))") }
          .onChange(of: g.size.width) { _, w in Log.lines.append("detail \(Int(w))") }
      }
      .navigationTitle("Detail").navigationSubtitle("\(model.tab)")
    }
    .navigationSplitViewStyle(.balanced)
  }
}

struct Tabs: View {
  @ObservedObject var model: Model
  var body: some View {
    TabView(selection: $model.tab) {
      Mark(name: "first").tabItem { Label("First", systemImage: "star") }.tag("one")
      Mark(name: "second").tabItem { Text("Second") }.tag("two")
      ForEach(3..<5) { i in Mark(name: "tab\(i)").tabItem { Text("Tab \(i)") }.tag("t\(i)") }
    }
  }
}
struct PlainTabs: View {
  var body: some View {
    TabView {
      Mark(name: "plain0").tabItem { Text("A") }
      Mark(name: "plain1").tabItem { Text("B") }
    }
  }
}

struct Taker: DropDelegate {
  let model: Model
  func validateDrop(info: DropInfo) -> Bool { return info.hasItemsConforming(to: [.plainText]) }
  func dropEntered(info: DropInfo) { Log.lines.append("entered \(Int(info.location.x)),\(Int(info.location.y))") }
  func dropUpdated(info: DropInfo) -> DropProposal? { return DropProposal(operation: .move) }
  func dropExited(info: DropInfo) { Log.lines.append("exited") }
  func performDrop(info: DropInfo) -> Bool {
    let model = model
    for p in info.itemProviders(for: [.plainText]) {
      _ = p.loadObject(ofClass: NSString.self) { s, _ in
        DispatchQueue.main.async { model.results.append("dropped \(s as? String ?? "nothing")") }
      }
    }
    return true
  }
}
/// Four squares: two to drag from, two to drop on.
struct Dragging: View {
  @ObservedObject var model: Model
  var body: some View {
    HStack(spacing: 0) {
      Color.red.frame(width: 50, height: 50).onDrag { NSItemProvider(object: "hello" as NSString) }
      Color.green.frame(width: 50, height: 50).onDrop(of: [.text], delegate: Taker(model: model))
      Color.yellow.frame(width: 50, height: 50).onDrop(of: [.fileURL], isTargeted: $model.targeted) { providers in
        for p in providers {
          p.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { data, _ in
            let url = (data as? Data).flatMap { URL(dataRepresentation: $0, relativeTo: nil) }
            DispatchQueue.main.async { model.results.append("file \(url?.lastPathComponent ?? "none") \(p.hasItemConformingToTypeIdentifier("public.plain-text"))") }
          }
        }
        return true
      }
      Color.orange.frame(width: 50, height: 50).onDrag {
        NSItemProvider(object: URL(fileURLWithPath: "/tmp/bn note.txt") as NSURL)
      }
    }
  }
}

struct Asking: View {
  @ObservedObject var model: Model
  var body: some View {
    Text("Asking").frame(width: 400, height: 300)
      .alert(item: $model.alert) { item in
        Alert(title: Text("Delete \(item.id)?"), message: Text("For good"),
              primaryButton: .default(Text("Delete")) { Log.lines.append("deleted \(item.id)") }, secondaryButton: .cancel())
      }
      .alert("Bare", isPresented: $model.bare) {}
      .confirmationDialog("Erase?", isPresented: $model.dialog) { Button("Erase", role: .destructive) { Log.lines.append("erased") } }
      .popover(item: $model.popover, arrowEdge: .bottom) { item in Text("Popover \(item.id)").onAppear { Log.lines.append("popover \(item.id)") } }
      .fileExporter(isPresented: $model.exporting, document: Note(text: "written"), contentType: .plainText, defaultFilename: "note") {
        Log.lines.append("exported \((try? $0.get().lastPathComponent) ?? "failed")")
      }
      .fileImporter(isPresented: $model.importing, allowedContentTypes: [.folder], allowsMultipleSelection: false) {
        Log.lines.append("imported \((try? $0.get().map { $0.lastPathComponent }) ?? [])")
      } onCancellation: {
        Log.lines.append("cancelled")
      }
  }
}
struct Note: FileDocument {
  static let readableContentTypes = [UTType.plainText]
  let text: String
  init(text: String) { self.text = text }
  init(configuration: ReadConfiguration) throws { text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self) }
  func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { return FileWrapper(regularFileWithContents: Data(text.utf8)) }
}

@MainActor func show<V: View>(_ view: V, _ width: CGFloat, _ height: CGFloat) -> (NSWindow, NSHostingView<V>) {
  let host = NSHostingView(rootView: view)
  host.sceneBridgingOptions = [.title]
  let w = NSWindow(contentRect: NSMakeRect(100, 100, width, height), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
  w.title = "Own"
  w.isReleasedWhenClosed = false
  w.contentView = host
  w.makeKeyAndOrderFront(nil)
  return (w, host)
}
@MainActor func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat, _ w: NSWindow) {
  let h = w.contentView!.bounds.height
  w.sendEvent(NSEvent.mouseEvent(with: type, location: NSMakePoint(x, h - y), modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber,
                                 context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
}
@MainActor func drag(_ x0: CGFloat, _ x1: CGFloat, _ y: CGFloat, _ w: NSWindow) {
  mouse(.leftMouseDown, x0, y, w)
  for i in 1...10 { mouse(.leftMouseDragged, x0 + (x1 - x0) * CGFloat(i) / 10, y, w) }
  mouse(.leftMouseUp, x1, y, w)
}
func settle(_ ms: UInt64 = 150) async { try? await Task.sleep(nanoseconds: ms * 1_000_000) }

@MainActor func columns() async -> Int {
  var bad = 0
  let model = Model()
  let (w, host) = show(Columns(model: model), 800, 300)
  await settle()
  if w.title != "Detail" || w.subtitle != "one" { bad |= 1; print(w.title, w.subtitle) }
  if !Log.take().contains("detail 528") { bad |= 2 }
  drag(120, 170, 150, w)
  await settle()
  let moved = Log.take()
  if moved.last != "detail 478" { bad |= 4; print(moved) }
  if !host.responds(to: NSSelectorFromString("toggleSidebar:")) || !NSApp.sendAction(NSSelectorFromString("toggleSidebar:"), to: nil, from: nil) { bad |= 8 }
  await settle()
  var got = Log.take()
  if model.columns != .doubleColumn || !got.contains("-sidebar") || !got.contains("detail 649") { bad |= 0x10; print(got, model.columns) }
  model.columns = .detailOnly
  model.tab = "two"
  await settle()
  got = Log.take()
  if !got.contains("-content") || !got.contains("detail 800") || w.subtitle != "two" { bad |= 0x20; print(got) }
  w.contentView = NSView()
  w.close()
  return bad
}
@MainActor func tabs() async -> Int {
  var bad = 0
  let model = Model()
  Log.shown = []
  let (w, host) = show(Tabs(model: model), 500, 300)
  await settle()
  if Log.shown != ["first"] { bad |= 0x40; print(Log.shown) }
  if host.responds(to: NSSelectorFromString("toggleSidebar:")) || w.title != "Own" { bad |= 0x80 }
  // the four tabs are centred over the content
  _ = Log.take()
  mouse(.leftMouseDown, 250, 14, w)
  mouse(.leftMouseUp, 250, 14, w)
  await settle()
  if model.tab == "one" || Log.take().sorted() != ["+\(model.tab == "two" ? "second" : "tab3")", "-first"] { bad |= 0x100; print(model.tab) }
  model.tab = "t4"
  await settle()
  if !Log.shown.contains("tab4") { bad |= 0x200 }
  w.close()
  Log.shown = []
  let (p, _) = show(PlainTabs(), 300, 200)
  await settle()
  mouse(.leftMouseDown, 165, 14, p)
  mouse(.leftMouseUp, 165, 14, p)
  await settle()
  if Log.shown != ["plain0", "plain1"] { bad |= 0x400; print(Log.shown) }
  p.close()
  _ = Log.take()
  return bad
}
@MainActor func dragging() async -> Int {
  var bad = 0
  let model = Model()
  let (w, _) = show(Dragging(model: model), 200, 50)
  await settle()
  drag(25, 75, 25, w)
  await settle()
  var got = Log.take()
  if got.count != 1 || !got[0].hasPrefix("entered") || model.results != ["dropped hello"] { bad |= 0x800; print(got, model.results) }
  // out of the one, to the other, which takes no text
  model.results = []
  drag(25, 125, 25, w)
  await settle()
  got = Log.take()
  if got.count != 2 || got.last != "exited" || !model.results.isEmpty || model.targeted { bad |= 0x1000; print(got, model.results) }
  mouse(.leftMouseDown, 175, 25, w)
  for x in [170, 160, 140, 125] as [CGFloat] { mouse(.leftMouseDragged, x, 25, w) }
  await settle()
  if !model.targeted { bad |= 0x2000 }
  mouse(.leftMouseUp, 125, 25, w)
  await settle()
  if model.targeted || model.results != ["file bn note.txt true"] { bad |= 0x4000; print(model.results) }
  // what is dragged is no click, and a click no drag
  mouse(.leftMouseDown, 25, 25, w)
  mouse(.leftMouseUp, 25, 25, w)
  if NSPasteboard(name: .drag).string(forType: .string) == "hello" { bad |= 0x8000 }
  w.close()
  _ = Log.take()
  return bad
}
@MainActor func asking() async -> Int {
  var bad = 0
  let model = Model()
  let (w, host) = show(Asking(model: model), 400, 300)
  await settle()
  model.alert = Item(id: 5)
  await settle()
  // Return is the first button that does not cancel, Escape the one that does.
  func key(_ s: String, _ code: UInt16) {
    _ = host.performKeyEquivalent(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber,
                                                         context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: code)!)
  }
  key("\r", 36)
  await settle()
  let deleted = Log.take()
  if model.alert != nil || deleted != ["deleted 5"] { bad |= 0x10000; print(model.alert as Any, deleted) }
  model.alert = Item(id: 6)
  await settle()
  key("\u{1b}", 53)
  await settle()
  let kept = Log.take()
  if model.alert != nil || !kept.isEmpty { bad |= 0x20000; print(model.alert as Any, kept) }
  // An alert that names no button has one; a dialog can be left with Escape.
  model.bare = true
  await settle()
  key("\r", 36)
  await settle()
  if model.bare { bad |= 0x2000000 }
  model.dialog = true
  await settle()
  key("\r", 36)
  await settle()
  if !model.dialog { bad |= 0x4000000 }
  key("\u{1b}", 53)
  await settle()
  if model.dialog || !Log.take().isEmpty { bad |= 0x8000000 }
  model.popover = Item(id: 7)
  await settle()
  let popped = Log.take()
  if popped != ["popover 7"] { bad |= 0x40000; print(popped) }
  model.popover = nil

  let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("bn-actions-\(getpid())")
  try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: dir) }
  model.exporting = true
  await settle()
  if let panel = w.attachedSheet as? NSSavePanel {
    if panel.nameFieldStringValue != "note" && panel.nameFieldStringValue != "note.txt" { bad |= 0x80000; print(panel.nameFieldStringValue) }
    panel.directoryURL = dir
    panel.nameFieldStringValue = "out.txt"
    panel.ok(nil)
  } else { bad |= 0x100000 }
  await settle()
  if model.exporting || Log.take() != ["exported out.txt"] || (try? String(contentsOf: dir.appendingPathComponent("out.txt"), encoding: .utf8)) != "written" { bad |= 0x200000 }
  for cancel in [false, true] {
    model.importing = true
    await settle()
    guard let panel = w.attachedSheet as? NSOpenPanel else { bad |= 0x400000; break }
    if !panel.canChooseDirectories || panel.canChooseFiles { bad |= 0x800000 }
    panel.directoryURL = dir
    if cancel { panel.cancel(nil) } else { panel.ok(nil) }
    await settle()
    if model.importing || Log.take() != [cancel ? "cancelled" : "imported [\"\(dir.lastPathComponent)\"]"] { bad |= 0x1000000 }
  }
  w.close()
  return bad
}

@_silgen_name("swl_swiftuiactions") public func actions(_ finish: @escaping @convention(c) (Int) -> Void) {
  MainActor.assumeIsolated {
    _ = NSApplication.shared
    Task { @MainActor in
      var bad = await columns()
      bad |= await tabs()
      bad |= await dragging()
      bad |= await asking()
      finish(bad)
    }
    NSApp.run()
  }
}
