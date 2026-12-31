// Toolbar content in SwiftUI windows: what the window's toolbar gets and in
// which order, how it follows the views' state, the search field, the
// sidebar's button, and the row of buttons in a sheet.
import AppKit
import Foundation
import SwiftUI

final class Model: ObservableObject {
  @Published var count = 0
  @Published var search = "old"
  @Published var isEditing = false
  @Published var hidesBar = false
  @Published var hasBar = true
  @Published var removesToggle = false
  @Published var sheet = false
  var log: [String] = []
}

struct Extras: ToolbarContent {
  @ObservedObject var model: Model
  var body: some ToolbarContent {
    if model.isEditing {
      ToolbarItem(placement: .navigation) { Button("Done") { model.isEditing = false } }
    } else {
      ToolbarItem(placement: .navigation) { Button { model.log.append("back") } label: { Label("Back", systemImage: "chevron.left") } }
    }
    ToolbarItem { Button("Never") {} }.hidden(true)
  }
}
struct Bars: View {
  @ObservedObject var model: Model
  var body: some View {
    if model.hasBar {
      Text("Content").frame(maxWidth: .infinity, maxHeight: .infinity)
        .searchable(text: $model.search, prompt: Text("Find"))
        .toolbar {
          ToolbarItemGroup {
            Button { model.log.append("add") } label: { Label("Add", systemImage: "plus") }
            Button { model.log.append("remove") } label: { Label("Remove", systemImage: "trash") }
          }
          ToolbarItem(placement: .primaryAction) { Button("\(model.count) new") { model.count += 1 } }
          ToolbarItem(placement: .principal) { Text("Middle") }
          Extras(model: model)
        }
        .toolbar(model.hidesBar ? .hidden : .automatic, for: .windowToolbar)
        .sheet(isPresented: $model.sheet) { InSheet(model: model) }
    } else {
      Text("Bare")
    }
  }
}
struct InSheet: View {
  let model: Model
  @Environment(\.dismiss) var dismiss
  var body: some View {
    Text("Sheet").frame(width: 300, height: 100).toolbar {
      ToolbarItem(placement: .confirmationAction) { Button("Save") { model.log.append("save"); dismiss() } }
      ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
      ToolbarItem(placement: .destructiveAction) { Button("Discard") { model.log.append("discard") } }
    }
  }
}
struct Sided: View {
  @ObservedObject var model: Model
  var body: some View {
    NavigationSplitView { Text("Side").toolbar(removing: model.removesToggle ? .sidebarToggle : nil) } detail: { Text("Detail") }
  }
}
struct Stacked: View {
  var body: some View { Button {} label: { Image(systemName: "star"); Text("Star") } }
}

@MainActor func show<V: View>(_ view: V, _ width: CGFloat, _ height: CGFloat) -> NSWindow {
  let w = NSWindow(contentRect: NSMakeRect(100, 100, width, height), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
  w.isReleasedWhenClosed = false
  w.contentView = NSHostingView(rootView: view)
  w.makeKeyAndOrderFront(nil)
  return w
}
@MainActor func click(_ x: CGFloat, _ y: CGFloat, in view: NSView, _ w: NSWindow) {
  let p = view.convert(NSMakePoint(x, y), to: nil)
  for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
    w.sendEvent(NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil,
                                   eventNumber: 0, clickCount: 1, pressure: 1)!)
  }
}
@MainActor func settle() async {
  try? await Task.sleep(nanoseconds: 150_000_000)
  for w in NSApp.windows { w.displayIfNeeded() }
}
/// The toolbar's items by their names, "_" for flexible space.
@MainActor func names(_ w: NSWindow) -> [String] {
  return (w.toolbar?.items ?? []).map { $0.itemIdentifier == NSToolbarFlexibleSpaceItemIdentifier ? "_" : $0.label }
}

@MainActor func run() async -> Int {
  var bad = 0
  let model = Model()
  let w = show(Bars(model: model), 700, 300)
  await settle()
  if names(w) != ["Back", "_", "Middle", "_", "0 new", "Add", ""] { bad |= 1; print(names(w)) }
  guard let bar = w.toolbar, bar.isVisible, let views = Optional(bar.items.map { $0.view }), views.count == 7 else { return bad | 2 }
  // from edge to edge, the middle in the middle
  if let back = views[0], let middle = views[2], let search = views[6] {
    let x = back.convert(back.bounds, to: nil), m = middle.convert(middle.bounds, to: nil), s = search.convert(search.bounds, to: nil)
    if x.origin.x > 20 || s.origin.x + s.size.width < 680 || m.origin.x < x.origin.x + x.size.width { bad |= 4; print(x, m, s) }
    if s.size.width < 190 { bad |= 8 }
    click(back.bounds.width / 2, back.bounds.height / 2, in: back, w)
  } else { bad |= 16 }
  if let group = views[5] {
    click(8, group.bounds.height / 2, in: group, w)
    click(group.bounds.width - 8, group.bounds.height / 2, in: group, w)
  }
  if model.log != ["back", "add", "remove"] { bad |= 32; print(model.log) }
  // the content follows the state in the same views
  if let new = views[4] { click(new.bounds.width / 2, new.bounds.height / 2, in: new, w) }
  await settle()
  if model.count != 1 || names(w)[4] != "1 new" || bar.items[4].view !== views[4] { bad |= 64; print(names(w)) }
  // for what there is no room for: the group's buttons in a menu
  let form = bar.items[5].menuFormRepresentation
  if form?.submenu?.items.map({ $0.title }) != ["Add", "Remove"] || bar.items[0].menuFormRepresentation?.title != "Back" { bad |= 128 }
  model.isEditing = true
  await settle()
  if names(w) != ["Done", "_", "Middle", "_", "1 new", "Add", ""] { bad |= 256; print(names(w)) }
  model.hidesBar = true
  await settle()
  if bar.isVisible { bad |= 512 }
  model.hidesBar = false
  await settle()
  if !bar.isVisible || w.toolbar !== bar { bad |= 1024 }

  model.log = []
  model.sheet = true
  await settle()
  if let sheet = w.attachedSheet, let view = sheet.contentView {
    if sheet.toolbar != nil || view.bounds.height < 130 { bad |= 2048; print(view.bounds) }
    let y = view.bounds.height - 22
    click(45, y, in: view, sheet)
    if model.log != ["discard"] { bad |= 4096; print(model.log) }
    click(view.bounds.width - 40, y, in: view, sheet)
    await settle()
    if model.log != ["discard", "save"] || model.sheet { bad |= 8192; print(model.log, model.sheet) }
  } else { bad |= 16384 }
  model.hasBar = false
  await settle()
  if w.toolbar != nil { bad |= 32768 }
  w.close()

  let side = show(Sided(model: model), 500, 300)
  await settle()
  if names(side) != ["Toggle Sidebar"] { bad |= 65536; print(names(side)) }
  model.removesToggle = true
  await settle()
  if side.toolbar != nil { bad |= 131072 }
  side.close()

  // a hosting view that is no window's content leaves the toolbar alone
  let plain = show(Text("x"), 300, 200)
  model.hasBar = true
  plain.contentView = NSView(frame: NSMakeRect(0, 0, 300, 200))
  let inner = NSHostingView(rootView: Bars(model: model))
  inner.frame = NSMakeRect(0, 0, 300, 200)
  plain.contentView?.addSubview(inner)
  await settle()
  if plain.toolbar != nil || inner.sceneBridgingOptions != [] { bad |= 262144 }
  inner.sceneBridgingOptions = [.toolbars]
  await settle()
  if plain.toolbar == nil { bad |= 524288 }
  plain.close()

  let star = NSHostingView(rootView: Stacked()).fittingContentSize
  if star.width < star.height * 1.8 { bad |= 1048576; print(star) }
  return bad
}

@_silgen_name("swl_toolbars") public func toolbars(_ finish: @escaping @convention(c) (Int) -> Void) {
  MainActor.assumeIsolated {
    _ = NSApplication.shared
    Task { @MainActor in finish(await run()) }
    NSApp.run()
  }
}
