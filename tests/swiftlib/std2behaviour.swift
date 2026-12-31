// The standard library's further reaches: 128-bit integers, exact Duration
// arithmetic, closed ranges as collections, differences between collections,
// variadic argument lists, Codable's wide and range forms, collections made
// of others, strings from any encoding and between views, against Swift 6.3
// on Linux (expected strings made by running the same cases there).
import Foundation

struct Everything: Codable, Equatable {
  var r: Range<Int>, c: ClosedRange<String>, t: PartialRangeUpTo<Int>, u: PartialRangeThrough<Int>, f: PartialRangeFrom<Double>
  static func == (a: Everything, b: Everything) -> Bool { return a.r == b.r && a.c == b.c && a.t.upperBound == b.t.upperBound }
}
struct Name: RawRepresentable, Hashable, Codable, CodingKeyRepresentable { var rawValue: String }

func words(_ format: String, _ args: CVarArg...) -> String {
  return withVaList(args) { list in
    var buffer = [CChar](repeating: 0, count: 600)
    vsnprintf(&buffer, 600, format, list)
    return String(cString: buffer)
  }
}

func std2Cases() -> [String] {
  var out: [String] = []
  func add(_ s: String) { out.append(s) }

  // 128 bits
  let big = Int128("170141183460469231731687303715884105727")!, one: Int128 = 1
  add("\(Int128.max) \(Int128.min) \(UInt128.max) \(big == .max) \(Int128("170141183460469231731687303715884105728") as Any)")
  add("\(Int128(Int64.max) * Int128(Int64.max)) \(Int128.min / 7) \(Int128.min % 7) \(-one &<< 100) \((-one << 100) >> 90)")
  add("\(big.addingReportingOverflow(1)) \(big.multipliedReportingOverflow(by: 2)) \(Int128.min.multipliedReportingOverflow(by: -1)) \(UInt128.max.multipliedReportingOverflow(by: 3).overflow)")
  add("\(big.leadingZeroBitCount) \(one.leadingZeroBitCount) \((one << 77).trailingZeroBitCount) \(UInt128.max.nonzeroBitCount) \((one << 70).byteSwapped) \(Array((-one << 64).words)) \(Int128.bitWidth) \(MemoryLayout<Int128>.alignment)")
  add("\(Int(exactly: one << 64) as Any) \(Int(exactly: -one << 63) as Any) \(Int(truncatingIfNeeded: (one << 64) + 5)) \(UInt8(clamping: big)) \(Int128(exactly: 1e30) as Any) \(Double(Int128.min)) \(Int128(-7.9))")
  add("\(Int128(5) == 5 as Int) \((one << 64) > Int.max) \((-one << 64) < Int.min) \(UInt128.max > -1 as Int) \(UInt64.max == (UInt128(1) << 64) - 1) \(Set([one, 1, 2]).count)")
  add("\(String(UInt128.max, radix: 36)) \(String(Int128.min, radix: 16)) \(Int128("-ff", radix: 16) as Any) \(UInt128(7).multipliedFullWidth(by: .max)) \(UInt128(9).quotientAndRemainder(dividingBy: 4))")
  let few: [Int128] = [3, -1, 2], powers: [Int128] = (0..<4).map { n in one << (32 * n) }
  add("\(few.sorted()) \(powers)")

  // durations
  let day = Duration.seconds(86_400), tick = Duration(secondsComponent: 0, attosecondsComponent: 1)
  add("\((day * 1000 + tick).components) \(((day + tick) / 3).components) \((day * 1_000_000 + tick - day * 1_000_000).components) \((Duration.seconds(1) / 3).components) \((Duration.seconds(-1) / 3).components)")
  add("\((.seconds(3) * 0.5 as Duration).components) \((Duration.seconds(5) / 2.0).components) \(Duration.seconds(10) / .seconds(4)) \((Duration.milliseconds(1) * Int8(7)).components) \((Duration.seconds(9007199254740993) * 3).components)")

  // closed ranges
  let r = 3...7
  add("\(r.count) \(r.first as Any) \(r.last as Any) \(Array(r.reversed())) \(r[r.index(r.startIndex, offsetBy: 2)]) \(r.index(r.startIndex, offsetBy: 9, limitedBy: r.endIndex) as Any) \(r.distance(from: r.startIndex, to: r.endIndex))")
  add("\(Array(r.dropFirst(2))) \(Array(r.suffix(2))) \(Array(r.prefix(while: { $0 < 5 }))) \(r.firstIndex(of: 5) as Any) \(r.firstIndex(of: 50) as Any) \(Array(r.indices.map { r[$0] }))")
  add("\((UInt8.min...UInt8.max).count) \((UInt8(250)...255).map { $0 }) \((Int.max...Int.max).map { $0 }) \(Array((Int8(126)...127).reversed())) \((1...0 + 1).isEmpty) \(ClosedRange(1..<4)) \(Range(1...4))")
  add("\(r.contains(7)) \(r.contains(8)) \(r.overlaps(7...9)) \(r.clamped(to: 5...20)) \(Set([1...2, 1...2, 1...3]).count) \(r.shuffled().sorted() == Array(r)) \(r.contains(r.randomElement()!)) \(stride(from: 0, through: 10, by: 5).map { $0 })")
  var it = r.makeIterator(); _ = it.next(); add("\(it.next() as Any) \(Array(it)) \(r.lazy.map { $0 * 2 }.last as Any) \(zip(r, r.dropFirst()).map { $0 * $1 })")

  // differences
  let a = Array("kitten"), b = Array("sitting")
  let d = b.difference(from: a)
  add("\(d.count) \(d.insertions.count) \(d.removals.count) \(String(a.applying(d)!)) \(String(b.applying(d.inverse())!))")
  add(d.map { c in switch c { case .insert(let o, let e, let w): return "+\(o)\(e)\(w.map(String.init) ?? "")"; case .remove(let o, let e, let w): return "-\(o)\(e)\(w.map(String.init) ?? "")" } }.joined(separator: " "))
  let moved = ["a", "b", "c", "d"].difference(from: ["d", "a", "b", "c"]).inferringMoves()
  add(moved.map { c in switch c { case .insert(let o, let e, let w): return "+\(o)\(e)\(w as Any)"; case .remove(let o, let e, let w): return "-\(o)\(e)\(w as Any)" } }.joined(separator: " "))
  add("\([1, 2].applying([3, 4, 5].difference(from: [3, 4, 5, 6])) as Any) \([1, 2, 3].difference(from: [1, 2, 3]).isEmpty) \([10, 20].difference(from: [1, 2], by: { $0 % 9 == $1 % 9 }).count) \(CollectionDifference<Int>([.insert(offset: 0, element: 1, associatedWith: nil), .insert(offset: 0, element: 2, associatedWith: nil)]) == nil)")
  var total = 0
  for n in 0..<200 {
    let x = (0..<(n % 17)).map { ($0 * 7 + n) % 5 }, y = (0..<(n % 13)).map { ($0 * 3 + n) % 5 }
    let e = y.difference(from: x); total += e.count
    if x.applying(e) != y { add("difference \(n) does not apply") }
  }
  add("differences \(total)")

  // variadic arguments: more than the registers hold, and mixed
  add(words("%d %d %d %d %d %d %d %d %d", 1, 2, 3, 4, 5, 6, 7, 8, 9))
  add(words("%.1f %.1f %.1f %.1f %.1f %.1f %.1f %.1f %.1f %.1f", 0.5, 1.5, 2.5, 3.5, 4.5, 5.5, 6.5, 7.5, 8.5, 9.5))
  add(words("%d %.2f %d %.2f %d %.2f %d %.2f %d %.2f %d %.2f %d %.2f %d %.2f %d %.2f", 1, 1.25, 2, 2.25, 3, 3.25, 4, 4.25, 5, 5.25, 6, 6.25, 7, 7.25, 8, 8.25, 9, 9.25))
  add(words("%hhd %hu %u %lld %llu %x %d", Int8(-3), UInt16(65535), UInt32.max, Int64.min, UInt64.max, 255, true))
  add(String(format: "%@ %5.2f|%-6d|%06d %@", "é" as NSString, 3.14159, 42, 42, "b" as NSString))
  add(words("%d", 5) + words("none"))

  // Codable
  let enc = JSONEncoder(); enc.outputFormatting = .sortedKeys
  func json<T: Encodable>(_ v: T) -> String { do { return String(decoding: try enc.encode(v), as: UTF8.self) } catch { return "failed" } }
  let e = Everything(r: 1..<5, c: "a"..."f", t: ..<9, u: ...8, f: 2.5...)
  add(json(e) + " \((try! JSONDecoder().decode(Everything.self, from: enc.encode(e))) == e)")
  add("\((try? JSONDecoder().decode(Range<Int>.self, from: Data("[5,1]".utf8))) as Any) \(json([Name(rawValue: "k"): 1])) \(json([UInt8(1): 2])) \(json(ContiguousArray([1, 2])))")
  add("\((try? JSONDecoder().decode([Name: Int].self, from: Data(#"{"q":4}"#.utf8)))?.map { "\($0.key.rawValue)\($0.value)" } as Any)")

  // collections made of others
  let j = [[1, 2], [], [3], [4, 5]].joined()
  add("\(j.count) \(j.last as Any) \(Array(j.reversed())) \(j[j.index(j.startIndex, offsetBy: 3)]) \(j.firstIndex(of: 3).map { j.distance(from: j.startIndex, to: $0) } as Any) \(Array(j.dropLast(2)))")
  add("\(Array([1, 2, 3].lazy.flatMap { [$0, $0] }.map { $0 + 1 })) \(Array([1, 2, 3, 4].lazy.filter { $0 > 1 }.filter { $0 < 4 })) \([[Int]]().joined().isEmpty)")
  let any = AnySequence([1, 2, 3, 4, 5])
  add("\(Array(any.dropFirst(2))) \(any.dropLast(2)) \(Array(any.prefix(2))) \(any.suffix(2)) \(any.contains(4)) \(Array(any.drop(while: { $0 < 3 }))) \(any.prefix(while: { $0 < 3 }))")
  var slice = [1, 2, 3, 4, 5][...]; let first = slice.removeFirst(); slice.removeFirst(2); let last = slice.removeLast()
  var i = 0; let ok = [1, 2, 3].formIndex(&i, offsetBy: 5, limitedBy: 3)
  add("\(first) \(slice) \(last) \(slice.startIndex) \(ok) \(i) \(min(3, 1, 2, 0)) \(max(3, 9, 2, 4, 5))")
  var m = [5, 4, 3, 2, 1]; m[1..<4].sort(); m[...].swapAt(0, 4); m.replaceSubrange(1...2, with: [7, 7, 7]); m[3...] = [0]; add("\(m)")
  var ar = ContiguousArray([1, 2, 3, 4]); ar[1...2].reverse(); ar.insert(contentsOf: [8, 8], at: 1); ar.removeSubrange(3..<5); add("\(ar) \(ar.filter { $0 == 8 })")

  // strings
  let bad: [UInt8] = [0x61, 0xFF, 0x62]
  add("\(String(validating: bad, as: UTF8.self) as Any) \(String(validating: [0x61, 0x62] as [UInt8], as: UTF8.self) as Any) \(String(validating: [0x61, 0xD83D, 0xDE00] as [UInt16], as: UTF16.self) as Any) \(String(validating: [0xD83D, 0x61] as [UInt16], as: UTF16.self) as Any) \(String(validating: [0x1F600] as [UInt32], as: UTF32.self) as Any)")
  let s = "e\u{301}😀x", u16 = s.utf16
  add("\(u16.indices.map { String.Index($0, within: s) != nil }) \(s.utf8.indices.filter { String.Index($0, within: s.unicodeScalars) != nil }.count) \(Array(("😀" as Unicode.Scalar).utf16)) \(("a" as Unicode.Scalar).utf16.count)")
  var t = "ab"; t.append(contentsOf: "xcdx".dropFirst().dropLast()); t.unicodeScalars.append(contentsOf: "é".unicodeScalars); add(t + " \(t.count)")
  add("\("abc"[...] == "abc") \("abc" < "abd"[...]) \("abc".dropLast().hasPrefix("a"[...])) \("héllo".dropFirst().hasSuffix("lo"[...])) \("a,b".dropFirst().filter { $0 != "," })")
  let merged = Dictionary([("a", 1), ("b", 2), ("a", 3)], uniquingKeysWith: +)
  add("\(merged["a"]!) \(merged.merging(["b": 5]) { $0 * $1 }["b"]!) \([1, 2, 3].enumerated().reversed().map { "\($0.offset)\($0.element)" })")
  return out
}

let expected_std2behaviour: [String] = [
  "170141183460469231731687303715884105727 -170141183460469231731687303715884105728 340282366920938463463374607431768211455 true nil",
  "85070591730234615847396907784232501249 -24305883351495604533098186245126300818 -2 -1267650600228229401496703205376 -1024",
  "(partialValue: -170141183460469231731687303715884105728, overflow: true) (partialValue: -2, overflow: true) (partialValue: -170141183460469231731687303715884105728, overflow: true) true",
  "1 127 77 128 4611686018427387904 [0, 18446744073709551615] 128 16",
  "nil Optional(-9223372036854775808) 5 255 Optional(1000000000000000019884624838656) -1.7014118346046923e+38 -7",
  "true true true true true 2",
  "f5lxx1zz5pnorynqglhzmsp33 -80000000000000000000000000000000 Optional(-255) (high: 6, low: 340282366920938463463374607431768211449) (quotient: 2, remainder: 1)",
  "[-1, 2, 3] [1, 4294967296, 18446744073709551616, 79228162514264337593543950336]",
  "(seconds: 86400000, attoseconds: 1) (seconds: 28800, attoseconds: 0) (seconds: 0, attoseconds: 1) (seconds: 0, attoseconds: 333333333333333333) (seconds: 0, attoseconds: -333333333333333333)",
  "(seconds: 1, attoseconds: 500000000000000000) (seconds: 2, attoseconds: 500000000000000000) 2.5 (seconds: 0, attoseconds: 7000000000000000) (seconds: 27021597764222979, attoseconds: 0)",
  "5 Optional(3) Optional(7) [7, 6, 5, 4, 3] 5 nil 5",
  "[5, 6, 7] [6, 7] [3, 4] Optional((extension in Swift):Swift.ClosedRange<Swift.Int>.Index.inRange(5)) nil [3, 4, 5, 6, 7]",
  "256 [250, 251, 252, 253, 254, 255] [9223372036854775807] [127, 126] false 1...3 1..<5",
  "true false true 5...7 2 true true [0, 5, 10]",
  "Optional(4) [5, 6, 7] Optional(14) [12, 20, 30, 42]",
  "5 3 2 sitting kitten",
  "-4e -0k +0s +4i +6g",
  "-0dOptional(3) +3dOptional(0)",
  "nil true 0 true",
  "differences 1742",
  "1 2 3 4 5 6 7 8 9",
  "0.5 1.5 2.5 3.5 4.5 5.5 6.5 7.5 8.5 9.5",
  "1 1.25 2 2.25 3 3.25 4 4.25 5 5.25 6 6.25 7 7.25 8 8.25 9 9.25",
  "-3 65535 4294967295 -9223372036854775808 18446744073709551615 ff 1",
  "é  3.14|42    |000042 b",
  "5none",
  "{\"c\":[\"a\",\"f\"],\"f\":[2.5],\"r\":[1,5],\"t\":[9],\"u\":[8]} true",
  "nil {\"k\":1} [1,2] [1,2]",
  "Optional([\"q4\"])",
  "5 Optional(5) [5, 4, 3, 2, 1] 4 Optional(2) [1, 2, 3]",
  "[2, 2, 3, 3, 4, 4] [2, 3] true",
  "[3, 4, 5] [1, 2, 3] [1, 2] [4, 5] true [3, 4, 5] [1, 2]",
  "1 [4] 5 3 false 3 0 9",
  "[1, 7, 7, 0]",
  "[1, 8, 8, 4] [8, 8]",
  "nil Optional(\"ab\") Optional(\"a😀\") nil Optional(\"😀\")",
  "[true, false, true, false, true] 4 [55357, 56832] 1",
  "abcdé 5",
  "true true true true b",
  "4 10 [\"23\", \"12\", \"01\"]",
]

@_silgen_name("swl_std2behaviour_all") public func stdlibAll() -> Int {
  let got = std2Cases()
  if got.count != expected_std2behaviour.count {
    print("std2behaviour: \(got.count) cases, \(expected_std2behaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_std2behaviour).enumerated() where g != e {
    print("std2behaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
