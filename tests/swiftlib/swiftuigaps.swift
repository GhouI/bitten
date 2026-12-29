// SwiftUI's environment objects (found, watched, bound), the foreground colour
// as an environment value, named tasks and tasks that start again with their
// id, labelled progress views, formatted values in string keys, the static
// makers of ForEach and Section, and split views with dividers to drag.
import AppKit
import Combine
import SwiftUI

typealias Pixels = (Int, Int) -> UInt32

@MainActor
func draw(_ v: NSView, _ w: Int, _ h: Int) -> Pixels {
  let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
  let ctx = CGBitmapContextCreate(nil, w, h, 8, 0, CGColorSpaceCreateDeviceRGB(), info)!
  CGContextSetRGBFillColor(ctx, 1, 1, 1, 1)
  CGContextFillRect(ctx, CGRect(origin: CGPoint(x: 0, y: 0), size: CGSize(width: CGFloat(w), height: CGFloat(h))))
  CGContextTranslateCTM(ctx, 0, CGFloat(h))
  CGContextScaleCTM(ctx, 1, -1)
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
@MainActor func draw<V: View>(_ view: V, _ w: Int, _ h: Int) -> Pixels { return draw(NSHostingView(rootView: view), w, h) }
/// Lets the main queue's work, and tasks, run.
@MainActor func settle() { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.15)) }

let red: UInt32 = 0xff0000, blue: UInt32 = 0x0000ff, green: UInt32 = 0x00ff00, white: UInt32 = 0xffffff
func pure(_ r: Double, _ g: Double, _ b: Double) -> Color { return Color(.sRGB, red: r, green: g, blue: b) }

final class Model: ObservableObject { @Published var on = false }
struct Reader: View {
  @EnvironmentObject var model: Model
  static var binding: Binding<Bool>?
  var body: some View {
    Reader.binding = $model.on
    return model.on ? pure(1, 0, 0) : pure(0, 0, 1)
  }
}

struct Coloured: View {
  @Environment(\.foregroundColor) var colour
  var body: some View { (colour ?? pure(0, 1, 0)) }
}

struct Tasks: View {
  let id: Int
  static var names: [String] = []
  static var ids: [Int] = []
  var body: some View {
    pure(1, 0, 0)
      .modifier(_TaskModifier2(name: "loader", executorPreference: nil, priority: .userInitiated,
                               action: { @MainActor in Tasks.names.append(Task.name ?? "none") }))
      .modifier(_TaskValueModifier2(id: id, name: "by id", executorPreference: nil, priority: .userInitiated,
                                    action: { @MainActor [id] in Tasks.ids.append(id) }))
  }
}

@MainActor func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat, in v: NSView) -> NSEvent {
  return NSEvent.mouseEvent(with: type, location: v.convert(NSMakePoint(x, y), to: nil), modifierFlags: [], timestamp: 0,
                            windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
}
/// Where the first pane, red, ends.
func edge(_ px: Pixels, _ n: Int, vertical: Bool) -> Int {
  return (0..<n).first { (vertical ? px(50, $0) : px($0, 50)) != red } ?? n
}

@_silgen_name("swl_swiftuigaps_all") public func swiftUIGapsAll() -> Int {
  return MainActor.assumeIsolated {
    var bad = 0
    // an environment object: read, changed through its binding, and the view follows
    let model = Model()
    let host = NSHostingView(rootView: Reader().environmentObject(model))
    if draw(host, 20, 20)(10, 10) != blue { print("environment object not read"); bad |= 1 }
    Reader.binding?.wrappedValue = true
    settle()
    if !model.on || draw(host, 20, 20)(10, 10) != red { print("environment object not followed"); bad |= 2 }

    // the foreground colour: none, a colour, and a style that is not one
    if draw(Coloured(), 20, 20)(10, 10) != green { print("a foreground colour from nowhere"); bad |= 4 }
    if draw(Coloured().foregroundColor(pure(0, 0, 1)), 20, 20)(10, 10) != blue { print("no foreground colour"); bad |= 8 }
    var values = EnvironmentValues()
    values.foregroundColor = pure(1, 0, 0)
    if values.foregroundColor != pure(1, 0, 0) { bad |= 16 }
    values.foregroundColor = nil
    if values.foregroundColor != nil { bad |= 16 }

    // tasks: one for the view, one for each id
    let window = NSWindow(contentRect: NSMakeRect(0, 0, 40, 40), styleMask: [.titled], backing: .buffered, defer: false)
    let tasks = NSHostingView(rootView: Tasks(id: 1))
    window.contentView = tasks
    window.orderFront(nil)
    _ = draw(tasks, 40, 40)
    settle()
    tasks.rootView = Tasks(id: 2)
    _ = draw(tasks, 40, 40)
    settle()
    if Tasks.names != ["loader"] || Tasks.ids != [1, 2] { print("tasks: \(Tasks.names) \(Tasks.ids)"); bad |= 32 }
    window.orderOut(nil)

    // a progress view's label is drawn as well, below the spinner
    func inked(_ px: Pixels) -> (rows: Int, columns: Int) {
      return ((0..<60).filter { y in (0..<120).contains { px($0, y) != white } }.count,
              (0..<120).filter { x in (0..<60).contains { px(x, $0) != white } }.count)
    }
    let bare = inked(draw(ProgressView(), 120, 60)), labelled = inked(draw(ProgressView("Loading"), 120, 60))
    if bare.rows == 0 || labelled.rows <= bare.rows || labelled.columns <= bare.columns { print("progress: \(bare) \(labelled)"); bad |= 64 }

    // a formatted object in a string key draws as the text it makes
    let formatter = NumberFormatter()
    formatter.minimumFractionDigits = 2
    formatter.maximumFractionDigits = 2
    let key: LocalizedStringKey = "\(NSNumber(value: 1.5), formatter: formatter) and \(NSNumber(value: 3))"
    let a = draw(Text(key), 100, 20), b = draw(Text(verbatim: "1.50 and 3"), 100, 20)
    var ink = false
    for y in 0..<20 { for x in 0..<100 {
      if a(x, y) != b(x, y) { bad |= 128 }
      if a(x, y) != white { ink = true }
    } }
    if bad & 128 != 0 || !ink { print("formatted key"); bad |= 128 }

    // the makers
    let each = ForEach.create([pure(1, 0, 0), pure(0, 0, 1)], id: \.self, content: { $0.frame(width: 20, height: 10) })
    let rows = draw(VStack(spacing: 0) { each }, 20, 20)
    if rows(10, 5) != red || rows(10, 15) != blue { print("ForEach.create"); bad |= 256 }
    let open = Section.create(isExpanded: .constant(true), content: pure(1, 0, 0).frame(width: 20, height: 20), header: EmptyView(), footer: EmptyView())
    let shut = Section.create(isExpanded: .constant(false), content: pure(1, 0, 0).frame(width: 20, height: 20), header: EmptyView(), footer: EmptyView())
    if draw(open, 20, 20)(10, 10) != red || draw(shut, 20, 20)(10, 10) != white { print("Section.create"); bad |= 512 }

    // split views: the last pane takes what is over; a divider dragged moves
    // the edge, as far as the panes' own limits
    @MainActor func panes() -> TupleView<(some View, some View)> {
      return TupleView((pure(1, 0, 0).frame(minWidth: 20, idealWidth: 30, maxWidth: .infinity, minHeight: 20, idealHeight: 30, maxHeight: .infinity),
                        pure(0, 0, 1).frame(minWidth: 40, idealWidth: 40, maxWidth: .infinity, minHeight: 40, idealHeight: 40, maxHeight: .infinity)))
    }
    @MainActor func drag(_ split: NSView, vertical: Bool, from: CGFloat, to: CGFloat) -> Int {
      func event(_ type: NSEvent.EventType, _ at: CGFloat) -> NSEvent { return vertical ? mouse(type, 50, at, in: split) : mouse(type, at, 50, in: split) }
      split.mouseDown(with: event(.leftMouseDown, from))
      split.mouseDragged(with: event(.leftMouseDragged, to))
      split.mouseUp(with: event(.leftMouseUp, to))
      settle()
      return edge(draw(split, 100, 100), 100, vertical: vertical)
    }
    for (vertical, split) in [(false, NSHostingView(rootView: AnyView(HSplitView { panes() }))),
                              (true, NSHostingView(rootView: AnyView(VSplitView { panes() })))] {
      let px = draw(split, 100, 100)
      let first = edge(px, 100, vertical: vertical)
      let beyond = vertical ? px(50, 90) : px(90, 50)
      let moved = drag(split, vertical: vertical, from: 30, to: 50)
      let stopped = drag(split, vertical: vertical, from: 50, to: 95)
      let least = drag(split, vertical: vertical, from: CGFloat(stopped), to: 2)
      if first != 30 || beyond != blue || moved != 50 || stopped != 59 || least != 20 {
        print("split \(vertical ? "down" : "across"): \(first) \(moved) \(stopped) \(least)")
        bad |= vertical ? 2048 : 1024
      }
    }
    return bad
  }
}
