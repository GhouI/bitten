// Erased sequences and collections of every kind: what the box does for its
// base, slices, indices moved in place and copied, conversions between the
// kinds, against Swift 6.3 on Linux (expected strings made by running the
// same cases there).

/// A forward-only collection.
struct Forward: Collection {
  let n: Int
  var startIndex: Int { return 0 }
  var endIndex: Int { return n }
  subscript(i: Int) -> Int { return i * i }
  func index(after i: Int) -> Int { return i + 1 }
}
struct Countdown: Sequence, IteratorProtocol {
  var n: Int
  mutating func next() -> Int? { if n == 0 { return nil }; n -= 1; return n + 1 }
  var underestimatedCount: Int { return n / 2 }
}
struct Stop: Error {}

func tour<C: Collection>(_ c: C) -> String where C.Element == Int, C.SubSequence == C {
  var out = "\(Array(c)) \(c.count) \(c.underestimatedCount) \(c.first ?? -1) \(c.isEmpty)"
  out += " \(Array(c.dropFirst())) \(Array(c.dropFirst(2))) \(Array(c.dropLast())) \(Array(c.prefix(2))) \(Array(c.suffix(2)))"
  out += " \(Array(c.drop { $0 < 3 })) \(Array(c.prefix { $0 < 3 })) \(c.filter { $0 % 2 == 0 }) \(c.map { $0 + 1 }) \(c.contains(4)) \(c.contains(5))"
  var i = c.startIndex
  let kept = i
  c.formIndex(after: &i)
  c.formIndex(&i, offsetBy: 2)
  let j = i
  let moved = c.formIndex(&i, offsetBy: 50, limitedBy: c.endIndex)
  out += " \(c[kept]) \(c[j]) \(moved) \(i == c.endIndex) \(kept < j) \(c.distance(from: kept, to: j)) \(Array(c[kept..<j]))"
  out += " \(c.index(kept, offsetBy: 9, limitedBy: c.endIndex) == nil) \(c.firstIndex(of: 4).map { c.distance(from: kept, to: $0) } ?? -1)"
  var total = 0
  c.forEach { total += $0 }
  let failed = (try? c.map { v -> Int in if v > 3 { throw Stop() }; return v }) == nil
  return out + " \(total) \(failed) \(c.indices.count)"
}

func erasedCases() -> [String] {
  var out: [String] = []
  func add(_ s: String) { out.append(s) }

  add("sequence \(Array(AnySequence(Countdown(n: 4)))) \(AnySequence(Countdown(n: 9)).underestimatedCount)")
  let s = AnySequence(1...6)
  add("\(Array(s.dropFirst(2))) \(s.dropLast(2)) \(Array(s.prefix(2))) \(s.suffix(2)) \(s.prefix { $0 < 4 }) \(Array(s.drop { $0 < 4 })) \(s.contains(3))")
  add(tour(AnyCollection(Forward(n: 5))))
  add(tour(AnyCollection([1, 2, 3, 4])))
  add(tour(AnyBidirectionalCollection([1, 2, 3, 4])))
  add(tour(AnyRandomAccessCollection([1, 2, 3, 4])))
  add(tour(AnyCollection(Set([4]).union([]).sorted() + [9, 9, 2])))

  let text = AnyBidirectionalCollection("héllo")
  var i = text.endIndex
  text.formIndex(before: &i)
  let last = i
  text.formIndex(before: &i)
  add("\(String(text.reversed())) \(text[last]) \(text[i]) \(text.last!) \(String(text.suffix(3)))")

  let forward = AnyCollection(Forward(n: 3)), array = AnyCollection([7, 8]), both = AnyCollection("ab")
  add("\(AnyBidirectionalCollection(forward) == nil) \(AnyRandomAccessCollection(forward) == nil)")
  add("\(AnyBidirectionalCollection(array) != nil) \(AnyRandomAccessCollection(array)?.last ?? 0)")
  add("\(AnyBidirectionalCollection(both)?.last ?? "-") \(AnyRandomAccessCollection(both) == nil)")
  let r = AnyRandomAccessCollection([1, 2]), b = AnyBidirectionalCollection(r), c = AnyCollection(b)
  add("\(Array(c)) \(r._boxID == b._boxID) \(b._boxID == c._boxID) \(AnyRandomAccessCollection(b) != nil)")

  // a mirror's children, walked by hand as compiled code does
  struct P { var x = 1; var y = "two" }
  var children = Mirror(reflecting: P()).children.makeIterator()
  while let child = children.next() { add("\(child.label ?? "-") \(child.value)") }
  let kids = Mirror(reflecting: [5, 6]).children
  add("\(kids.count) \(AnyRandomAccessCollection(kids)?.count ?? -1) \(kids.map { "\($0.value)" })")
  add("\(AnyIndex(3) == AnyIndex(3)) \(AnyIndex("a") < AnyIndex("b"))")
  return out
}

let expected_erasedbehaviour: [String] = [
  "sequence [4, 3, 2, 1] 4",
  "[3, 4, 5, 6] [1, 2, 3, 4] [1, 2] [5, 6] [1, 2, 3] [4, 5, 6] true",
  "[0, 1, 4, 9, 16] 5 5 0 false [1, 4, 9, 16] [4, 9, 16] [0, 1, 4, 9] [0, 1] [9, 16] [4, 9, 16] [0, 1] [0, 4, 16] [1, 2, 5, 10, 17] true false 0 9 false true true 3 [0, 1, 4] true 2 30 true 5",
  "[1, 2, 3, 4] 4 4 1 false [2, 3, 4] [3, 4] [1, 2, 3] [1, 2] [3, 4] [3, 4] [1, 2] [2, 4] [2, 3, 4, 5] true false 1 4 false true true 3 [1, 2, 3] true 3 10 true 4",
  "[1, 2, 3, 4] 4 4 1 false [2, 3, 4] [3, 4] [1, 2, 3] [1, 2] [3, 4] [3, 4] [1, 2] [2, 4] [2, 3, 4, 5] true false 1 4 false true true 3 [1, 2, 3] true 3 10 true 4",
  "[1, 2, 3, 4] 4 4 1 false [2, 3, 4] [3, 4] [1, 2, 3] [1, 2] [3, 4] [3, 4] [1, 2] [2, 4] [2, 3, 4, 5] true false 1 4 false true true 3 [1, 2, 3] true 3 10 true 4",
  "[4, 9, 9, 2] 4 4 4 false [9, 9, 2] [9, 2] [4, 9, 9] [4, 9] [9, 2] [4, 9, 9, 2] [] [4, 2] [5, 10, 10, 3] true false 4 2 false true true 3 [4, 9, 9] true 0 24 true 4",
  "olléh o l o llo",
  "true true",
  "true 8",
  "b true",
  "[1, 2] true true true",
  "x 1",
  "y two",
  "2 -1 [\"5\", \"6\"]",
  "true true",
]

@_silgen_name("swl_erasedbehaviour_all") public func erasedAll() -> Int {
  let got = erasedCases()
  if got.count != expected_erasedbehaviour.count {
    print("erasedbehaviour: \(got.count) cases, \(expected_erasedbehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_erasedbehaviour).enumerated() where g != e {
    print("erasedbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
