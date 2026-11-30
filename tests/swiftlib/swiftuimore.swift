// SwiftUI views made of other views: NavigationStack (root, pushed value
// with its registered destination, presented destination), DisclosureGroup
// open and shut, ViewThatFits choosing by width, TextEditor's lines, a
// SecureField's bullets, and that the rest build and draw (Gauge, Link,
// DatePicker, ColorPicker, ShareLink, Table rows, searchable).
import AppKit
import SwiftUI

@MainActor
func draw<V: View>(_ view: V, _ w: Int, _ h: Int) -> (Int, Int) -> UInt32 {
  let space = CGColorSpaceCreateDeviceRGB()
  let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
  let ctx = CGBitmapContextCreate(nil, w, h, 8, 0, space, info)!
  CGContextSetRGBFillColor(ctx, 1, 1, 1, 1)
  CGContextFillRect(ctx, CGRect(origin: CGPoint(x: 0, y: 0), size: CGSize(width: CGFloat(w), height: CGFloat(h))))
  CGContextTranslateCTM(ctx, 0, CGFloat(h))
  CGContextScaleCTM(ctx, 1, -1)
  let v = NSHostingView(rootView: view)
  v.frame = NSMakeRect(0, 0, CGFloat(w), CGFloat(h))
  NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
  v.draw(v.bounds)
  NSGraphicsContext.current = nil
  let data = CGBitmapContextGetData(ctx)!.assumingMemoryBound(to: UInt8.self)
  let stride = CGBitmapContextGetBytesPerRow(ctx)
  return { x, y in
    withExtendedLifetime(ctx) {}
    let p = data + y * stride + x * 4
    return UInt32(p[2]) << 16 | UInt32(p[1]) << 8 | UInt32(p[0])
  }
}

let red: UInt32 = 0xff0000, blue: UInt32 = 0x0000ff, green: UInt32 = 0x00ff00, white: UInt32 = 0xffffff
func pure(_ r: Double, _ g: Double, _ b: Double) -> Color { return Color(.sRGB, red: r, green: g, blue: b) }

struct Stacked: View {
  @State var path: [Int]
  var body: some View {
    NavigationStack(path: $path) {
      pure(1, 0, 0).navigationDestination(for: Int.self) { _ in pure(0, 0, 1) }
    }
  }
}
struct Presented: View {
  @State var shown = true
  var body: some View {
    pure(1, 0, 0).navigationDestination(isPresented: $shown) { pure(0, 1, 0) }
  }
}
struct Item: Identifiable { let id: Int; let name: String }

@_silgen_name("swl_swiftuimore_all") public func swiftUIMoreAll() -> Int {
  return MainActor.assumeIsolated {
    var bad = 0
    // the root alone, then a pushed value's destination below the back button
    let root = draw(Stacked(path: []), 100, 100)
    if root(50, 50) != red { print("root: \(String(root(50, 50), radix: 16))"); bad |= 1 }
    let pushed = draw(Stacked(path: [7]), 100, 100)
    if pushed(50, 60) != blue { print("pushed: \(String(pushed(50, 60), radix: 16))"); bad |= 2 }
    let presented = draw(Presented(), 100, 100)
    if presented(50, 60) != green { print("presented: \(String(presented(50, 60), radix: 16))"); bad |= 4 }

    // a disclosure group shows its content only when open
    func group(_ open: Bool) -> some View {
      DisclosureGroup(isExpanded: .constant(open)) { pure(0, 1, 0).frame(width: 40, height: 20) } label: { Text("g") }
        .frame(width: 100, height: 100, alignment: .topLeading)
    }
    let open = draw(group(true), 100, 100), shut = draw(group(false), 100, 100)
    let openGreen = (0..<100).contains { y in (0..<100).contains { x in open(x, y) == green } }
    let shutGreen = (0..<100).contains { y in (0..<100).contains { x in shut(x, y) == green } }
    if !openGreen || shutGreen { print("disclosure: \(openGreen) \(shutGreen)"); bad |= 8 }

    // ViewThatFits: the wide one when it fits, else the narrow one
    let fits = ViewThatFits(in: .horizontal) {
      pure(1, 0, 0).frame(width: 200, height: 10)
      pure(0, 0, 1).frame(width: 50, height: 10)
    }
    let narrow = draw(fits, 100, 20), wide = draw(fits, 300, 20)
    let narrowBlue = (0..<100).contains { narrow($0, 10) == blue }, narrowRed = (0..<100).contains { narrow($0, 10) == red }
    let wideRed = (0..<300).contains { wide($0, 10) == red }, wideBlue = (0..<300).contains { wide($0, 10) == blue }
    if !narrowBlue || narrowRed || !wideRed || wideBlue { print("fits: \(narrowBlue) \(narrowRed) \(wideRed) \(wideBlue)"); bad |= 16 }

    // a text editor draws its second line below the first
    let editor = draw(TextEditor(text: .constant("W\nW\nW")).frame(width: 100, height: 100), 100, 100)
    func inked(_ y0: Int, _ y1: Int) -> Bool {
      return (y0..<y1).contains { y in (8..<40).contains { x in let c = editor(x, y); return c != white && (c & 0xff) < 0x80 } }
    }
    if !inked(4, 18) || !inked(20, 34) || !inked(36, 50) { print("editor lines: \(inked(4, 18)) \(inked(20, 34)) \(inked(36, 50))"); bad |= 32 }

    // a secure field shows bullets: dots, not the letters' strokes
    let secure = draw(SecureField("p", text: .constant("WWWW")).frame(width: 100), 100, 30)
    let plain = draw(TextField("p", text: .constant("WWWW")).frame(width: 100), 100, 30)
    var differs = false
    for y in 0..<30 { for x in 0..<100 where secure(x, y) != plain(x, y) { differs = true } }
    if !differs { print("secure: same as plain"); bad |= 64 }

    // the rest build and draw
    let items = [Item(id: 1, name: "a"), Item(id: 2, name: "b")]
    let rest = VStack {
      Gauge(value: 0.4) { Text("g") }
      Link("l", destination: URL(string: "https://example.com")!)
      DatePicker("d", selection: .constant(Date(timeIntervalSince1970: 0)), displayedComponents: .date)
      ColorPicker("c", selection: .constant(Color.red))
      ShareLink(item: "x")
      Table(of: Item.self) { TableColumn("n") { Text($0.name) } } rows: { for i in items { TableRow(i) } }
      NavigationView { NavigationLink("n") { Text("d") } }
      Text("s").searchable(text: .constant("")).redacted(reason: .placeholder)
    }
    _ = draw(rest, 300, 400)
    return bad
  }
}
