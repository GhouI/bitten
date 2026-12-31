// App extensions: a host asks which there are and is told none, and an
// extension declares its configuration and scenes.
import AppKit
import AppIntents
import ExtensionFoundation
import ExtensionKit
import SwiftUI

struct Panel: AppExtension {
  @MainActor var configuration: AppExtensionSceneConfiguration {
    return AppExtensionSceneConfiguration(scenes, configuration: ConnectionHandler { _ in false })
  }
  @MainActor @AppExtensionSceneBuilder var scenes: some AppExtensionScene {
    PrimitiveAppExtensionScene(id: "one") { Text("One") } onConnection: { _ in true }
    PrimitiveAppExtensionScene(id: "two") { Text("Two") } onConnection: { _ in true }
  }
}
struct Intents: AppIntentsExtension {}

@MainActor func checks() async -> Int {
  var bad = 0
  do {
    var found = try AppExtensionIdentity.matching(appExtensionPointIDs: "com.example.panel").makeAsyncIterator()
    if await found.next()?.isEmpty != true { bad |= 1 }
  } catch { bad |= 2 }
  var counts = AppExtensionIdentity.availabilityUpdates.makeAsyncIterator()
  if await counts.next()?.totalCount != 0 { bad |= 4 }
  let panel = Panel()
  if panel.configuration.accept(connection: NSXPCConnection()) { bad |= 8 }
  if Intents().configuration.accept(connection: NSXPCConnection()) { bad |= 0x10 }
  let scenes = panel.scenes
  if scenes._makeScene(with: "one") == nil || scenes._makeScene(with: "two") == nil || scenes._makeScene(with: "three") != nil { bad |= 0x20 }
  let host = EXHostViewController()
  host.placeholderView = NSView(frame: NSMakeRect(0, 0, 10, 10))
  if host.view.subviews != [host.placeholderView] || host.configuration != nil { bad |= 0x40 }
  if let monitor = try? await AppExtensionPoint.Monitor(appExtensionPoint: AppExtensionPoint(identifier: "com.example.panel")) {
    if !monitor.identities.isEmpty { bad |= 0x80 }
  } else { bad |= 0x100 }
  return bad
}

@_silgen_name("swl_extensions") public func extensions(_ done: @escaping @convention(c) (Int) -> Void) {
  MainActor.assumeIsolated {
    _ = NSApplication.shared
    Task { @MainActor in done(await checks()) }
    NSApp.run()
  }
}
