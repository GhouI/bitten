// What the environment says about text (line spacing, scaling, tracking,
// case, room for lines), named coordinate spaces, brightness, and app
// storage of values that may not be there.
import AppKit
import CoreGraphics
import Foundation
import SwiftUI

@MainActor func size<V: View>(_ v: V) -> CGSize { return NSHostingView(rootView: v).fittingSize }
@MainActor func draw<V: View>(_ v: V, _ width: Int, _ height: Int) -> (Int, Int) -> UInt32 {
  let host = NSHostingView(rootView: v)
  host.frame = NSMakeRect(0, 0, CGFloat(width), CGFloat(height))
  let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
  let c = CGBitmapContextCreate(nil, width, height, 8, 0, CGColorSpaceCreateDeviceRGB(), info)!
  CGContextSetRGBFillColor(c, 1, 1, 1, 1)
  CGContextFillRect(c, CGRect(origin: CGPoint(x: 0, y: 0), size: CGSize(width: CGFloat(width), height: CGFloat(height))))
  CGContextTranslateCTM(c, 0, CGFloat(height))
  CGContextScaleCTM(c, 1, -1)
  NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
  host.draw(host.bounds)
  NSGraphicsContext.current = nil
  return { x, y in CGBitmapContextGetData(c)!.load(fromByteOffset: y * CGBitmapContextGetBytesPerRow(c) + x * 4, as: UInt32.self) & 0xffffff }
}
@MainActor final class Seen {
  static var frames: [String: CGRect] = [:]
  static var spacing: CGFloat = 0, scale: CGFloat = 0, row: CGFloat = 0
}
struct Reads: View {
  @Environment(\.lineSpacing) var spacing
  @Environment(\.minimumScaleFactor) var scale
  @Environment(\.defaultMinListRowHeight) var row
  var body: some View {
    Seen.spacing = spacing
    Seen.scale = scale
    Seen.row = row
    return Color.clear
  }
}
struct Spaces: View {
  var body: some View {
    HStack(spacing: 0) {
      Color.clear.frame(width: 40)
      VStack(spacing: 0) {
        Color.clear.frame(height: 30)
        GeometryReader { g in
          let _ = Seen.frames = ["old": g.frame(in: CoordinateSpace.named("column")), "new": g.frame(in: .named("column")),
                                 "row": g.frame(in: .named(7)), "local": g.frame(in: CoordinateSpace.local), "none": g.frame(in: .named("no"))]
          Color.clear
        }
      }.frame(width: 60).coordinateSpace(name: "column")
    }.frame(width: 100, height: 100).coordinateSpace(.named(7)).padding(10)
  }
}
enum Fruit: String { case apple, pear }
struct Kept: View {
  static let store = UserDefaults(suiteName: "bn-textstyles-\(getpid())")!
  @AppStorage("name", store: Kept.store) var name: String?
  @AppStorage("count", store: Kept.store) var count: Int?
  @AppStorage("part", store: Kept.store) var part: Double?
  @AppStorage("on", store: Kept.store) var on: Bool?
  @AppStorage("bytes", store: Kept.store) var bytes: Data?
  @AppStorage("fruit", store: Kept.store) var fruit: Fruit?
  @AppStorage("link", store: Kept.store) var link: URL?
  var body: some View { Text(name ?? "none") }
}
func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { return CGRectMake(x, y, w, h) }

@_silgen_name("swl_textstyles") public func textStyles() -> Int {
  return MainActor.assumeIsolated {
    _ = NSApplication.shared
    var bad = 0
    let one = size(Text("one")), three = size(Text("one\ntwo\nthree")), long = "A rather long line of text to fit"
    if size(Text("one\ntwo\nthree").lineSpacing(10)).height != three.height + 20 || size(Text("one").lineSpacing(10)) != one { bad |= 1 }
    if size(Text("one").lineLimit(3, reservesSpace: true)).height != three.height || size(Text("one").lineLimit(3)) != one { bad |= 2 }
    if size(Text("one").lineLimit(3...5)).height != three.height || size(Text("one\ntwo\nthree").lineLimit(...1)).height != one.height { bad |= 4 }
    let wide = size(Text("one").tracking(5)).width - one.width
    if wide < 10 || wide > 16 || size(Text("one").tracking(5).tracking(0)) != one { bad |= 8; print(wide) }
    if size(HStack { Text("one") }.tracking(5)).width - one.width != wide { bad |= 0x10 }
    if size(Text("Straße").textCase(.uppercase)) != size(Text("STRASSE")) || size(Text("ONE").textCase(.lowercase)) != one { bad |= 0x20 }
    if size(HStack { Text("a **b** c") }.textCase(.uppercase)) != size(Text("A **B** C")) { bad |= 0x40 }
    // One line in half its room: smaller, or cut where it may not be.
    let full = size(Text(long)), half = (full.width / 2).rounded()
    let cut = size(Text(long).lineLimit(1).frame(width: half)), small = size(Text(long).lineLimit(1).minimumScaleFactor(0.2).frame(width: half))
    let least = size(Text(long).lineLimit(1).minimumScaleFactor(0.8).frame(width: half))
    if cut.height != full.height || small.height > full.height * 0.65 || least.height <= small.height || least.height >= full.height { bad |= 0x80; print(cut, small, least) }
    if size(Text(long).lineLimit(1).minimumScaleFactor(0.2)) != full { bad |= 0x100 }
    let shown = draw(Text(long).lineLimit(1).minimumScaleFactor(0.2), Int(half), 20)
    var last = 0
    for x in 0..<Int(half) { for y in 0..<20 where shown(x, y) & 0xff < 0xa0 { last = x } }
    if last < Int(half) - 12 { bad |= 0x200; print(last, half) }

    _ = draw(Reads().lineSpacing(3).minimumScaleFactor(0.5).environment(\.defaultMinListRowHeight, 7), 10, 10)
    if Seen.spacing != 3 || Seen.scale != 0.5 || Seen.row != 7 { bad |= 0x400 }
    _ = draw(Spaces(), 120, 120)
    let f = Seen.frames
    if f["old"] != rect(0, 30, 60, 70) || f["new"] != f["old"] || f["row"] != rect(40, 30, 60, 70) || f["local"] != rect(0, 0, 60, 70)
      || f["none"] != rect(50, 40, 60, 70) { bad |= 0x800; print(f) }
    let light = draw(HStack(spacing: 0) { Color(.sRGB, red: 1, green: 0, blue: 0).brightness(0.5); Color(.sRGB, red: 1, green: 0, blue: 0).brightness(-1) }, 20, 10)
    let half2 = light(5, 5)
    if half2 >> 16 != 0xff || abs(Int(half2 & 0xff) - 0x80) > 2 || light(15, 5) != 0 { bad |= 0x1000; print(String(half2, radix: 16), light(15, 5)) }

    let k = Kept()
    if k.name != nil || k.count != nil || k.part != nil || k.on != nil || k.bytes != nil || k.fruit != nil || k.link != nil { bad |= 0x2000 }
    k.name = "n"
    k.count = 0
    k.part = 0.5
    k.on = false
    k.bytes = Data([1])
    k.fruit = .pear
    k.link = URL(string: "https://example.com/a")
    if k.name != "n" || k.count != 0 || k.part != 0.5 || k.on != false || k.bytes != Data([1]) || k.fruit != .pear
      || k.link?.absoluteString != "https://example.com/a" || Kept.store.string(forKey: "fruit") != "pear" { bad |= 0x4000 }
    k.name = nil
    k.on = nil
    if k.name != nil || k.on != nil || Kept.store.object(forKey: "on") != nil { bad |= 0x8000 }
    for key in ["count", "part", "bytes", "fruit", "link"] { Kept.store.removeObject(forKey: key) }
    // Programs lay this out themselves.
    if MemoryLayout<AccessibilityFocusState<Bool>>.size != 25 { bad |= 0x10000 }
    return bad
  }
}
