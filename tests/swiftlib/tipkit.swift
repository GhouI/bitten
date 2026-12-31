// TipKit: when a tip is available, what ends it, what is kept for the next
// start, and the view that shows it. Rules are written as #Rule expands.
import AppKit
import CoreGraphics
import Foundation
import SwiftUI
import TipKit

struct Plain: Tip {
  var id: String { "plain" }
  var title: Text { Text("Title") }
  var message: Text? { Text("A message under it") }
  var actions: [Action] { Action(id: "go", title: "Go") { pressed.append("handler") } }
}
nonisolated(unsafe) var pressed: [String] = [], styled: [String] = []

struct Ruled: Tip {
  static let ready = Tips.Parameter(Ruled.self, "ready", false)
  static let opened = Tips.Event(id: "opened")
  var title: Text { Text("Ruled") }
  @Tips.RuleBuilder var rules: [Rule] {
    Tips.Rule(Self.ready) { PredicateExpressions.Equal(lhs: $0, rhs: PredicateExpressions.Value(true)) }
    Tips.Rule(Self.opened) {
      PredicateExpressions.Comparison(lhs: PredicateExpressions.KeyPath(root: $0, keyPath: \.donations.count),
                                      rhs: PredicateExpressions.Value(2), op: .greaterThanOrEqual)
    }
  }
}
struct Once: Tip {
  var title: Text { Text("Once") }
  var options: [any TipOption] { MaxDisplayCount(1) }
}
struct First: Tip { var title: Text { Text("First") } }
struct Second: Tip { var title: Text { Text("Second") } }

@MainActor func turn(_ seconds: Double = 0.05) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }

@MainActor func run(_ folder: URL) -> Int {
  var bad = 0
  func check(_ bit: Int, _ ok: Bool) { if !ok { bad |= 1 << bit } }
  let configuration: [Tips.ConfigurationOption] = [.displayFrequency(.immediate), .datastoreLocation(.url(folder))]

  check(0, Plain().status == .pending)
  do { try Tips.configure(configuration) } catch { check(1, false) }
  do { try Tips.configure(configuration); check(2, false) } catch { check(2, error as? TipKitError == .tipsDatastoreAlreadyConfigured) }
  check(3, Plain().status == .available && Plain().shouldDisplay)

  // Both rules have to hold.
  check(4, Ruled().status == .pending)
  Ruled.ready.wrappedValue = true
  check(5, Ruled().status == .pending)
  Ruled.opened.sendDonation()
  Ruled.opened.sendDonation()
  turn(0.3)
  check(6, Ruled.opened.donations.count == 2 && Ruled().status == .available)

  // Shown in its place; its action tells the program; closed, it takes no room and stays away.
  let window = NSWindow(contentRect: NSMakeRect(0, 0, 400, 300), styleMask: [.titled], backing: .buffered, defer: false)
  let host = NSHostingView(rootView: TipView(Plain()))
  window.contentView = host
  window.makeKeyAndOrderFront(nil)
  turn()
  let shown = host.fittingSize
  check(7, shown.width > 60 && shown.height > 40)
  let own = NSHostingView(rootView: TipView(Plain()) { pressed.append($0.id) }.tipViewStyle(Own()))
  _ = own.fittingSize
  check(8, styled == ["go"] && Array(pressed.prefix(2)) == ["handler", "go"])
  Plain().invalidate(reason: .tipClosed)
  turn()
  check(9, Plain().status == .invalidated(.tipClosed) && host.fittingSize.height < 1)

  // Displayed as often as it may be.
  let once = NSHostingView(rootView: AnyView(TipView(Once())))
  window.contentView = once
  turn()
  check(10, Once().status == .available)
  once.rootView = AnyView(EmptyView())
  turn()
  check(11, Once().status == .invalidated(.displayCountExceeded))

  // In order, the second waits for the first to be over.
  let group = TipGroup(.ordered) {
    First()
    Second()
  }
  check(12, group.currentTip is First)
  First().invalidate(reason: .actionPerformed)
  check(13, group.currentTip is Second)

  Tips.hideAllTipsForTesting()
  check(14, !Second().shouldDisplay)
  Tips.showTipsForTesting([First.self])
  check(15, First().shouldDisplay && !Second().shouldDisplay)
  return bad
}
struct Own: TipViewStyle {
  func makeBody(configuration: Configuration) -> some View {
    styled = configuration.actions.map { $0.id }
    configuration.actions[0].handler()
    return Color.clear
  }
}

/// The next start of the program.
@MainActor func again(_ folder: URL) -> Int {
  var bad = 0
  do { try Tips.configure([.datastoreLocation(.url(folder))]) } catch { bad |= 1 }
  if Plain().status != .invalidated(.tipClosed) || Once().status != .invalidated(.displayCountExceeded) { bad |= 2 }
  if !Ruled.ready.wrappedValue || Ruled.opened.donations.count != 2 || Ruled().status != .available { bad |= 4 }
  do { try Tips.resetDatastore() } catch { bad |= 8 }
  if Plain().status != .available || Ruled().status != .pending { bad |= 16 }
  return bad
}

@_silgen_name("swl_tipkit") public func tipkit(_ folder: UnsafePointer<CChar>, _ second: Bool) -> Int {
  let url = URL(fileURLWithPath: String(cString: folder), isDirectory: true)
  return MainActor.assumeIsolated {
    _ = NSApplication.shared
    return second ? again(url) : run(url)
  }
}
