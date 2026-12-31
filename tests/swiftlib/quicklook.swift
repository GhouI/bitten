// Quick Look's panel: opened and closed by a SwiftUI binding, moved through
// its items, handed to whoever in the responder chain takes it, and the view
// that shows one item inside a program's own window.
import AppKit
import Foundation
import QuickLookUI
import SwiftUI
import _QuickLook_SwiftUI

final class Model: ObservableObject {
  @Published var one: URL?
  @Published var chosen: URL?
  var files: [URL] = []
}
struct Previews: View {
  @ObservedObject var model: Model
  var body: some View {
    Color.white.frame(width: 100, height: 100).quickLookPreview($model.one)
    Color.white.frame(width: 100, height: 100).quickLookPreview($model.chosen, in: model.files)
  }
}

@MainActor final class Taker: NSView, @preconcurrency QLPreviewPanelDataSource {
  var items: [NSURL] = [], log: [String] = []
  override var acceptsFirstResponder: Bool { return true }
  override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { return !items.isEmpty }
  override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
    log.append("begin")
    panel.dataSource = self
  }
  override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
    log.append("end")
    panel.dataSource = nil
  }
  func numberOfPreviewItems(in panel: QLPreviewPanel) -> Int { return items.count }
  func previewPanel(_ panel: QLPreviewPanel, previewItemAt index: Int) -> QLPreviewItem? { return items[index] }
}

@MainActor private func wait(_ done: () -> Bool) -> Bool {
  for _ in 0..<500 where !done() { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01)) }
  return done()
}
@MainActor private func press(_ key: Int, _ panel: NSPanel) {
  let text = String(UnicodeScalar(UInt32(key))!)
  panel.sendEvent(NSEvent.keyEvent(with: .keyDown, location: NSMakePoint(0, 0), modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil,
                                   characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: 0)!)
}

@_silgen_name("swl_quicklook")
@MainActor func quicklook() -> Int {
  var bad = 0
  _ = NSApplication.shared
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent("bn-quicklook-\(getpid())")
  try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: folder) }
  let files = ["a.txt", "b.txt", "c.txt"].map { folder.appendingPathComponent($0) }
  for f in files { try! "in \(f.lastPathComponent)".write(to: f, atomically: true, encoding: .utf8) }

  let model = Model()
  model.files = files
  let window = NSWindow(contentRect: NSMakeRect(0, 0, 200, 200), styleMask: [.titled], backing: .buffered, defer: false)
  window.contentView = NSHostingView(rootView: Previews(model: model))
  window.makeKeyAndOrderFront(nil)
  if QLPreviewPanel.sharedPreviewPanelExists() { bad |= 1 }
  model.one = files[1]
  if !wait({ QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared()?.title == "b.txt" }) { return bad | 2 }
  let panel = QLPreviewPanel.shared()!
  func text() -> String? { return ((panel.contentView as? NSScrollView)?.documentView as? NSTextView)?.string }
  if !panel.isVisible || !wait({ text() == "in b.txt" }) { bad |= 4 }
  // closing the panel empties the binding, and emptying the binding closes it
  press(0x20, panel)
  if panel.isVisible || !wait({ model.one == nil }) { bad |= 8 }
  model.one = files[0]
  if !wait({ panel.isVisible && panel.title == "a.txt" }) { bad |= 16 }
  model.one = nil
  if !wait({ !panel.isVisible }) { bad |= 32 }

  // among several, the arrows choose
  model.chosen = files[2]
  if !wait({ panel.isVisible && panel.title == "c.txt" && panel.currentPreviewItemIndex == 2 }) { bad |= 64 }
  press(NSRightArrowFunctionKey, panel)
  if !wait({ model.chosen == files[0] && panel.title == "a.txt" }) { bad |= 128 }
  model.chosen = files[1]
  if !wait({ panel.title == "b.txt" }) || !panel.isVisible { bad |= 256 }
  press(0x1b, panel)
  if !wait({ model.chosen == nil }) || panel.isVisible { bad |= 512 }

  // the panel asks along the responder chain who takes it
  let taker = Taker(frame: NSMakeRect(0, 0, 100, 100))
  let other = NSWindow(contentRect: NSMakeRect(0, 0, 200, 200), styleMask: [.titled], backing: .buffered, defer: false)
  other.contentView?.addSubview(taker)
  other.makeKeyAndOrderFront(nil)
  other.makeFirstResponder(taker)
  panel.makeKeyAndOrderFront(nil)
  if panel.currentController != nil || !taker.log.isEmpty { bad |= 1024 }
  taker.items = files.map { $0 as NSURL }
  panel.updateController()
  if panel.currentController as? NSView !== taker || taker.log != ["begin"] || panel.title != "a.txt" { bad |= 2048 }
  panel.orderOut(nil)
  if taker.log != ["begin", "end"] || panel.currentController != nil { bad |= 4096 }

  let view = QLPreviewView(frame: NSMakeRect(0, 0, 100, 100), style: .compact)!
  other.contentView?.addSubview(view)
  view.previewItem = files[2] as NSURL
  if !wait({ ((view.subviews.first as? NSScrollView)?.documentView as? NSTextView)?.string == "in c.txt" }) { bad |= 8192 }
  other.isReleasedWhenClosed = false
  other.close()
  if view.previewItem != nil || !view.subviews.isEmpty { bad |= 16384 }
  return bad
}
