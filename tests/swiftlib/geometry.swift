// Points, sizes and rectangles written down and hashed, inside a generic type
// too; paths dashed, stroked and flattened; a colour's components.
import CoreGraphics
import Foundation

struct Bridge<Value: Codable & Hashable>: Codable { var value: Value }

@_silgen_name("swl_geometry") public func geometryTest() -> Int {
  var bad = 0
  func check(_ ok: Bool, _ what: String) { if !ok { bad += 1; print("geometry: \(what)") } }
  func written<T: Encodable>(_ v: T) -> String { return String(decoding: (try? JSONEncoder().encode(v)) ?? Data(), as: UTF8.self) }
  let r = CGRect(x: 1, y: 2, width: 3, height: 4.5)
  check(written(r) == "[[1,2],[3,4.5]]", written(r))
  check(written(CGVector(dx: 1, dy: -1)) == "[1,-1]", "vector")
  check(written(CGAffineTransform(a: 1, b: 2, c: 3, d: 4, tx: 5, ty: 6)) == "[1,2,3,4,5,6]", "transform")
  check(written(Bridge(value: CGSize(width: 3, height: 4))) == #"{"value":[3,4]}"#, "size in a generic type")
  check((try? JSONDecoder().decode(CGRect.self, from: Data("[[1,2],[3,4.5]]".utf8))) == r, "rectangle read")
  check((try? JSONDecoder().decode(Bridge<CGPoint>.self, from: Data(#"{"value":[7,8]}"#.utf8)))?.value == CGPoint(x: 7, y: 8), "point read")
  check((try? JSONDecoder().decode(CGPoint.self, from: Data("[7]".utf8))) == nil, "half a point")
  check(Set([r, r.offsetBy(dx: 0, dy: 0), .zero]).count == 2, "hash")

  let line = CGPathCreateMutable()
  line.addLines(between: [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0)])
  var starts = 0
  let dashes = line.copy(dashingWithPhase: 0, lengths: [2, 1])
  CGPathApplyWithBlock(dashes) { if $0.pointee.type == .moveToPoint { starts += 1 } }
  check(starts == 4, "dashes \(starts)")
  let thick = line.copy(strokingWithWidth: 4, lineCap: .butt, lineJoin: .miter, miterLimit: 10)
  check(thick.contains(CGPoint(x: 5, y: 1.9)) && !thick.contains(CGPoint(x: 5, y: 2.1)), "stroke")
  let ring = CGPathCreateMutable()
  ring.addRects([CGRect(x: 0, y: 0, width: 10, height: 10), CGRect(x: 2, y: 2, width: 6, height: 6)])
  check(ring.contains(CGPoint(x: 5, y: 5)) && !ring.contains(CGPoint(x: 5, y: 5), using: .evenOdd), "fill rules")
  let round = CGPathCreateMutable()
  round.addEllipse(in: CGRect(x: 0, y: 0, width: 100, height: 100))
  var curves = 0, lines = 0
  CGPathApplyWithBlock(round.flattened(threshold: 0.5)) {
    if $0.pointee.type == .addCurveToPoint { curves += 1 } else if $0.pointee.type == .addLineToPoint { lines += 1 }
  }
  check(curves == 0 && lines > 8, "flattened \(curves) \(lines)")
  check(CGColorCreateGenericRGB(1, 0.5, 0, 1).components == [1, 0.5, 0, 1], "components")
  return bad
}
