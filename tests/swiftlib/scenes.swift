// Scenes: which windows open by themselves, the menus scenes add, values
// presented by window groups, scene phases, state in the App, an observable
// delegate, menu bar extras, and quitting with the main window.
import AppKit
import Combine
import Foundation
import SwiftUI

final class Delegate: NSObject, NSApplicationDelegate, ObservableObject {
  @Published var name = "first"
}
@MainActor final class Seen {
  static var contents: [String: String] = [:]
  static var phases: [String] = []
  static var changes: [String] = []
  static var open: OpenWindowAction?
  static var toggles = 0
}

struct Main: View {
  let count: Int
  @EnvironmentObject private var delegate: Delegate
  @Environment(\.openWindow) private var openWindow
  @Environment(\.scenePhase) private var phase
  var body: some View {
    Seen.contents["main"] = "\(count) \(delegate.name)"
    Seen.open = openWindow
    Seen.phases.append("\(phase)")
    return Text("Main \(count)")
  }
}
struct Note: View {
  @Binding var id: Int?
  var body: some View {
    Seen.contents["note\(id ?? -1)"] = "shown"
    return Text("Note")
  }
}

/// A scene made of scenes, with state of its own.
struct Extras: Scene {
  @State private var on = true
  var body: some Scene {
    MenuBarExtra("Extra", isInserted: $on) {
      Toggle("Loud", isOn: .constant(true))
      Button("Off") { on = false }.disabled(Seen.toggles == 0)
    }
    Settings { Text("Settings") }
  }
}

struct SceneApp: App {
  @NSApplicationDelegateAdaptor private var delegate: Delegate
  @State private var count = 1
  var body: some Scene {
    Window("Library", id: "library") { Main(count: count) }
      .commands { CommandMenu("Count") { Button("Add") { count += 1 } } }
      .onChange(of: count) { old, new in Seen.changes.append("\(old)-\(new)") }
    WindowGroup("Note", id: "note", for: Int.self) { Note(id: $0) }
    WindowGroup("Hidden", id: "hidden") { Text("Hidden") }.commandsRemoved()
    Extras()
  }
}

@MainActor func titles() -> [String] { return NSApp.windows.filter { $0.isVisible && !($0 is NSPanel) }.map { $0.title }.sorted() }
@MainActor func item(_ path: String...) -> NSMenuItem? {
  var menu = NSApp.mainMenu, found: NSMenuItem?
  for name in path {
    found = menu?.items.first { $0.title == name }
    menu = found?.submenu
  }
  return found
}
@MainActor func choose(_ item: NSMenuItem?) { if let i = item, let a = i.action { NSApp.sendAction(a, to: i.target, from: i) } }

/// Each step runs once the one before has settled.
@MainActor func check() async -> Int {
  func settle() async { try? await Task.sleep(nanoseconds: 150_000_000) }
  var bad = 0
  await settle()
  if titles() != ["Library"] { bad |= 1; print("windows", titles()) }
  if Seen.contents["main"] != "1 first" { bad |= 2; print(Seen.contents) }
  if item("Window", "Library") == nil || item("File", "New Note Window") == nil { bad |= 4 }

  choose(item("Count", "Add"))
  await settle()
  if Seen.contents["main"] != "2 first" || Seen.changes != ["1-2"] { bad |= 8; print(Seen.contents, Seen.changes) }
  (NSApp.delegate as? Delegate)?.name = "second"
  await settle()
  if Seen.contents["main"] != "2 second" { bad |= 0x10; print(Seen.contents) }

  Seen.open?(id: "note", value: 7)
  Seen.open?(value: 8)
  Seen.open?(id: "note", value: 7)
  Seen.open?(id: "library")
  await settle()
  if titles() != ["Library", "Note", "Note"] || Seen.contents["note7"] == nil || Seen.contents["note8"] == nil { bad |= 0x20; print(titles(), Seen.contents) }

  // The extra's menu shows the state there is when it opens.
  let extra = _statusMenus().first
  extra?.delegate?.menuNeedsUpdate?(extra!)
  if extra?.items.map({ $0.title }) != ["Loud", "Off"] || extra?.items[0].state != 1 { bad |= 0x40; print(extra?.items.map { $0.title } ?? []) }
  extra?.update()
  if extra?.items.last?.isEnabled != false { bad |= 0x80 }
  Seen.toggles = 1
  choose(extra?.items.last)
  await settle()
  if !_statusMenus().isEmpty { bad |= 0x100 }
  if item("SceneApp") == nil, NSApp.mainMenu?.items.first?.submenu?.items.contains(where: { $0.title == "Settings…" }) != true { bad |= 0x200 }

  for w in NSApp.windows where w.title == "Note" { w.close() }
  await settle()
  if titles() != ["Library"] { bad |= 0x400; print(titles()) }
  return bad
}
@MainActor func _statusMenus() -> [NSMenu] {
  let items = NSStatusBar.system.value(forKey: "_items") as? [NSStatusItem] ?? []
  return items.compactMap { $0.menu }
}

@_silgen_name("swl_scenes") public func scenes(_ finish: @escaping @convention(c) (Int) -> Void) {
  MainActor.assumeIsolated {
    Task { @MainActor in
      let bad = await check()
      finish(bad)
      // The app's main scene is a single window: closing it ends the app.
      for w in NSApp.windows where w.title == "Library" { w.close() }
      try? await Task.sleep(nanoseconds: 2_000_000_000)
      print("still running")
      exit(3)
    }
    SceneApp.main()
  }
}
