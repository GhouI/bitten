// Gradients of each kind in shapes, strokes and as views, the styles named
// for what they fill, and which way a divider lies.
import AppKit
import SwiftUI

@MainActor private func render<V: View>(_ v: V, _ w: Int, _ h: Int) -> (Int, Int) -> (Int, Int, Int) {
  let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
  let ctx = CGBitmapContextCreate(nil, w, h, 8, 0, CGColorSpaceCreateDeviceRGB(), info)!
  CGContextSetRGBFillColor(ctx, 1, 1, 1, 1)
  CGContextFillRect(ctx, CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h)))
  CGContextTranslateCTM(ctx, 0, CGFloat(h))
  CGContextScaleCTM(ctx, 1, -1)
  let host = NSHostingView(rootView: v)
  host.frame = NSMakeRect(0, 0, CGFloat(w), CGFloat(h))
  NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
  host.draw(host.bounds)
  NSGraphicsContext.current = nil
  let data = CGBitmapContextGetData(ctx)!.assumingMemoryBound(to: UInt8.self), stride = CGBitmapContextGetBytesPerRow(ctx)
  return { x, y in
    withExtendedLifetime(ctx) {}
    let p = data + y * stride + x * 4
    return (Int(p[2]), Int(p[1]), Int(p[0]))
  }
}
private let red = Color(.sRGB, red: 1, green: 0, blue: 0), blue = Color(.sRGB, red: 0, green: 0, blue: 1)
private func near(_ a: (Int, Int, Int), _ r: Int, _ g: Int, _ b: Int, _ d: Int = 12) -> Bool {
  return abs(a.0 - r) <= d && abs(a.1 - g) <= d && abs(a.2 - b) <= d
}

@MainActor private func run() -> Int {
  var bad = 0
  func check(_ ok: Bool, _ bit: Int, _ what: Any) { if !ok { bad |= 1 << bit; print(bit, what) } }
  let two = Gradient(colors: [red, blue])

  var at = render(Rectangle().fill(LinearGradient(gradient: two, startPoint: .leading, endPoint: .trailing)), 100, 20)
  check(near(at(1, 10), 252, 0, 3) && near(at(50, 10), 127, 0, 128) && near(at(98, 10), 3, 0, 252), 0, (at(1, 10), at(50, 10), at(98, 10)))
  // stops, the ends beyond them, and a view of its own
  at = render(LinearGradient(stops: [.init(color: red, location: 0.25), .init(color: blue, location: 0.75)], startPoint: .top, endPoint: .bottom), 20, 100)
  check(near(at(10, 10), 255, 0, 0) && near(at(10, 50), 127, 0, 128) && near(at(10, 90), 0, 0, 255), 1, (at(10, 10), at(10, 50), at(10, 90)))
  // from the shape's frame, not the window's, and only inside the shape
  at = render(Circle().fill(.linearGradient(colors: [red, blue], startPoint: .leading, endPoint: .trailing)).frame(width: 40, height: 40), 100, 40)
  check(near(at(32, 20), 242, 0, 13, 20) && near(at(67, 20), 13, 0, 242, 20) && near(at(31, 1), 255, 255, 255) && near(at(20, 20), 255, 255, 255), 2,
        (at(32, 20), at(67, 20), at(31, 1)))
  at = render(RadialGradient(gradient: two, center: .center, startRadius: 10, endRadius: 40), 100, 100)
  check(near(at(50, 50), 255, 0, 0) && near(at(75, 50), 127, 0, 128) && near(at(50, 25), 127, 0, 128) && near(at(2, 50), 0, 0, 255), 3,
        (at(50, 50), at(75, 50), at(50, 25), at(2, 50)))
  at = render(EllipticalGradient(colors: [red, blue]), 100, 40)
  check(near(at(50, 20), 255, 0, 0, 16) && near(at(75, 20), 127, 0, 128) && near(at(50, 10), 127, 0, 128, 16) && near(at(1, 1), 0, 0, 255), 4,
        (at(50, 20), at(75, 20), at(50, 10), at(1, 1)))
  // angles go clockwise from the trailing side
  at = render(AngularGradient(gradient: two, center: .center), 100, 100)
  check(near(at(95, 53), 255, 0, 0, 16) && near(at(50, 95), 191, 0, 64) && near(at(5, 50), 127, 0, 128) && near(at(50, 5), 64, 0, 191), 5,
        (at(95, 53), at(50, 95), at(5, 50), at(50, 5)))
  at = render(AngularGradient(colors: [red, blue], center: .center, startAngle: .degrees(90), endAngle: .degrees(270)), 100, 100)
  check(near(at(53, 95), 255, 0, 0, 16) && near(at(5, 50), 127, 0, 128) && near(at(95, 55), 255, 0, 0) && near(at(95, 45), 0, 0, 255), 6,
        (at(53, 95), at(5, 50), at(95, 55), at(95, 45)))
  // strokes, opacity, backgrounds, and a colour's own gradient
  at = render(Rectangle().stroke(LinearGradient(gradient: two, startPoint: .leading, endPoint: .trailing), lineWidth: 10), 100, 40)
  check(near(at(3, 20), 247, 0, 8, 16) && near(at(50, 3), 127, 0, 128) && near(at(50, 20), 255, 255, 255), 7, (at(3, 20), at(50, 3), at(50, 20)))
  at = render(Rectangle().fill(LinearGradient(colors: [red, red], startPoint: .top, endPoint: .bottom).opacity(0.5)), 20, 20)
  check(near(at(10, 10), 255, 127, 127), 8, at(10, 10))
  at = render(Color.clear.frame(width: 100, height: 20).background(LinearGradient(gradient: two, startPoint: .leading, endPoint: .trailing)), 100, 20)
  check(near(at(98, 10), 3, 0, 252), 9, at(98, 10))
  at = render(Rectangle().fill(blue.gradient), 20, 100)
  check(at(10, 2).0 > 20 && near(at(10, 98), 0, 0, 255), 10, (at(10, 2), at(10, 98)))
  if blue.gradient != blue.gradient || blue.gradient == red.gradient { bad |= 1 << 11 }

  // each a little darker than white, a fill's levels ever less so
  func level<S: ShapeStyle>(_ s: S) -> Int { return render(Rectangle().fill(s), 10, 10)(5, 5).0 }
  let fills = [level(.fill), level(.fill.secondary), level(.fill.tertiary), 255]
  check(fills == fills.sorted() && Set(fills).count == 4 && fills[0] > 200, 12, fills)
  check(level(.separator) < 250 && level(.placeholder) < level(.separator) && level(.windowBackground) < 250, 13, (level(.separator), level(.placeholder)))
  check(render(Rectangle().fill(.link), 10, 10)(5, 5).2 > 200, 14, 0)

  // a divider stands in a horizontal stack and lies in a vertical one, also
  // when modified; a stack within the stack has its own
  at = render(HStack(spacing: 0) { Color.white; Divider().padding(.vertical, 5); VStack(spacing: 0) { Color.white; Divider(); Color.white } }, 101, 41)
  check(at(50, 20).0 < 240 && at(50, 7).0 < 240 && at(50, 2).0 > 250 && at(20, 20).0 > 250 && at(80, 20).0 < 240 && at(80, 10).0 > 250, 15,
        (at(50, 20), at(50, 7), at(50, 2), at(20, 20), at(80, 20), at(80, 10)))
  return bad
}
@_silgen_name("swl_shapestyles") public func shapestyles() -> Int { return MainActor.assumeIsolated { run() } }
