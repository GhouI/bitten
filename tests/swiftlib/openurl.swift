// Links an app is asked to open: which window gets one, by the conditions of
// views and scenes; hosting views and controllers made from archives; the
// accessibility focus when nothing has it.
import AppKit
import Foundation
import SwiftUI

@MainActor final class Seen {
  static var log: [String] = []
  static var made = 0
  static var activities: [NSUserActivity] = []
  /// What the views of the windows with these numbers say they handle.
  static var set: [Int: (Set<String>, Set<String>) -> Void] = [:]
  static var advertise: [Int: (Bool) -> Void] = [:]
}

struct Numbered: View {
  let name: String
  @State private var number = 0
  @State private var prefers: Set<String> = []
  @State private var allows: Set<String> = []
  @State private var active = false
  @AccessibilityFocusState private var spoken: Bool
  @AccessibilityFocusState private var spokenItem: Int?
  init(_ name: String) { self.name = name }
  var body: some View {
    VStack {
      Text("\(name) \(spoken ? "spoken" : "quiet")").accessibilityFocused($spoken)
      if prefers.isEmpty { Text("none") } else { Text("some").accessibilityFocused($spokenItem, equals: 1) }
    }
    .onAppear {
      Seen.made += 1
      number = Seen.made
      let number = Seen.made
      spoken = true
      if spoken || spokenItem != nil { Seen.log.append("focused") }
      Seen.set[number] = { prefers = $0; allows = $1 }
      Seen.advertise[number] = { active = $0 }
      Seen.log.append("\(name) \(number)")
    }
    .handlesExternalEvents(preferring: prefers, allowing: allows)
    .onOpenURL { Seen.log.append("\(name) \(number) <- \($0.absoluteString)") }
    .onContinueUserActivity("a.b") { _ in Seen.log.append("activity") }
    .userActivity("a.b", isActive: active) {
      $0.title = name
      Seen.activities.append($0)
    }
  }
}

struct LinkApp: App {
  var body: some Scene {
    WindowGroup("Main") { Numbered("Main") }
    WindowGroup("Photo", id: "photo") { Numbered("Photo") }.handlesExternalEvents(matching: ["photo="])
    WindowGroup("Never", id: "never") { Numbered("Never") }.handlesExternalEvents(matching: ["", "nothing like it"])
  }
}

final class ArchivedView: NSHostingView<Text> {
  init?(archive: NSCoder) { super.init(coder: archive, rootView: Text("archived")) }
  required init(rootView: Text) { super.init(rootView: rootView) }
}
final class ArchivedController: NSHostingController<Text> {
  var loaded = false
  init?(archive: NSCoder) { super.init(coder: archive, rootView: Text("archived")) }
  override func viewDidLoad() {
    super.viewDidLoad()
    loaded = true
  }
}

@MainActor func titles() -> [String] { return NSApp.windows.filter { $0.isVisible && !($0 is NSPanel) }.map { $0.title }.sorted() }
@MainActor func taken() -> [String] {
  defer { Seen.log = [] }
  return Seen.log
}

@MainActor func check(launched: Bool) async -> Int {
  func settle() async { try? await Task.sleep(nanoseconds: 200_000_000) }
  func send(_ links: String...) async {
    _ = NSApp.perform(NSSelectorFromString("_bn_openURLs:"), with: links.map { NSURL(string: $0)! } as NSArray)
    await settle()
  }
  var bad = 0
  func expect(_ bit: Int, _ log: [String], _ windows: [String]) {
    let seen = taken(), open = titles()
    if seen != log || open != windows {
      bad |= bit
      print(seen, open)
    }
  }
  await settle()
  if launched {
    // Only the window for the link is open.
    let log = taken()
    if titles() != ["Photo"] || log.last?.hasSuffix(" <- demo://photo=1") != true || log.last?.hasPrefix("Photo") != true {
      bad |= 1
      print(titles(), log)
    }
    return bad
  }
  let first = Seen.made
  expect(1, ["Main \(first)"], ["Main"])
  // A scene that names it, and one that names nothing, open a new window.
  await send("demo://PHOTO=3")
  let photo = Seen.made
  expect(2, ["Photo \(photo)", "Photo \(photo) <- demo://PHOTO=3"], ["Main", "Photo"])
  await send("demo://other")
  let second = Seen.made
  expect(4, ["Main \(second)", "Main \(second) <- demo://other"], ["Main", "Main", "Photo"])
  // An open one that allows it gets it, but first one that prefers it.
  Seen.set[photo]?([], ["*"])
  await send("demo://photo=4")
  expect(8, ["Photo \(photo) <- demo://photo=4"], ["Main", "Main", "Photo"])
  Seen.set[first]?(["ÖTHER"], [])
  await send("demo://other/2", "demo://x")
  expect(0x10, ["Main \(first) <- demo://other/2", "Photo \(photo) <- demo://x"], ["Main", "Main", "Photo"])

  Seen.advertise[first]?(true)
  await settle()
  if Seen.activities.last?.activityType != "a.b" || Seen.activities.last?.title != "Main" { bad |= 0x20 }

  let archiver = NSKeyedArchiver(requiringSecureCoding: false)
  archiver.encode("{{10, 20}, {300, 40}}" as NSString, forKey: "NSFrame")
  archiver.encode("Named" as NSString, forKey: "NSTitle")
  archiver.finishEncoding()
  if let archive = try? NSKeyedUnarchiver(forReadingFrom: archiver.encodedData) {
    archive.requiresSecureCoding = false
    let view = ArchivedView(archive: archive), controller = ArchivedController(archive: archive)
    if view?.frame.origin.y != 20 || view?.frame.size.width != 300 || view?.isFlipped != true || view.map({ $0.fittingSize.width > 10 }) != true { bad |= 0x40 }
    if controller?.view is NSHostingView<Text> == false || controller?.loaded != true || controller?.title != "Named" { bad |= 0x80 }
  } else {
    bad |= 0x100
  }
  return bad
}

@_silgen_name("swl_openurl") public func openurl(_ launched: Int32, _ finish: @escaping @convention(c) (Int) -> Void) {
  if launched != 0 { setenv("BITTEN_LAUNCH_URLS", "demo://photo=1", 1) }
  MainActor.assumeIsolated {
    Task { @MainActor in
      let bad = await check(launched: launched != 0)
      if bad == 0 && launched == 0 { print("openurl ok") }
      finish(bad)
    }
    LinkApp.main()
  }
}
