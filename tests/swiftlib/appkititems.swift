// AppKit's Swift additions for items, symbols and the puff of smoke, and
// uniform types as Objective-C sees them.
import AppKit
import Symbols
import UniformTypeIdentifiers

@_silgen_name("swl_items_paths") public func paths() -> Int {
  var bad = 0
  var p = IndexPath(item: 4, section: 2)
  if p.item != 4 || p.section != 2 || p != IndexPath(indexes: [2, 4]) { bad |= 1 }
  p.item = 7
  p.section = 1
  if p != [1, 7] { bad |= 2 }
  let o = p as NSIndexPath
  if o.index(atPosition: 0) != 1 || o.index(atPosition: 1) != 7 { bad |= 4 }
  return bad
}

@_silgen_name("swl_items_views") public func views() -> Int {
  var bad = 0
  _ = NSApplication.shared
  let view = NSImageView(frame: NSMakeRect(0, 0, 20, 20))
  let image = NSImage(size: NSSize(width: 9, height: 9))
  view.setSymbolImage(image, contentTransition: .replace)
  if view.image !== image { bad |= 1 }
  let before = NSApplication.shared.windows.filter { $0.isVisible }.count
  var ended = 0
  NSAnimationEffect(rawValue: 0).show(centeredAt: NSPoint(x: 100, y: 100), size: NSSize(width: 0, height: 0)) { ended += 1 }
  let during = NSApplication.shared.windows.filter { $0.isVisible }
  if during.count != before + 1 || during.last?.frame.origin.x != 68 || ended != 0 { bad |= 2 }
  let limit = Date(timeIntervalSinceNow: 10)
  while ended == 0 && limit.timeIntervalSinceNow > 0 { RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05)) }
  if ended != 1 || NSApplication.shared.windows.filter({ $0.isVisible }).count != before { bad |= 4 }
  return bad
}

@_silgen_name("swl_items_types") public func types() -> Int {
  var bad = 0
  let png = UTType.png as UTTypeReference
  if png.identifier != "public.png" || png != UTTypeReference(filenameExtension: "png") { bad |= 1 }
  if (png as UTType) != .png { bad |= 2 }
  // a type the program declares is the same one on both sides
  let mine = UTType(exportedAs: "com.example.sheet", conformingTo: .json)
  if !(mine as UTTypeReference).conforms(to: UTType.json as UTTypeReference) { bad |= 4 }
  let theirs = UTTypeReference.exportedType(withIdentifier: "com.example.note", conformingTo: UTType.plainText as UTTypeReference)
  if !(theirs as UTType).conforms(to: .text) { bad |= 8 }
  let list = [UTType.png, UTType.pdf] as NSArray
  if (list[1] as? UTTypeReference)?.identifier != "com.adobe.pdf" || (list as? [UTType]) != [.png, .pdf] { bad |= 0x10 }
  return bad
}
