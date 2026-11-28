// Arrays, slices, dictionaries, sets, lazy sequences, zip, strings as
// collections and the descriptions of nested collections, against Swift 6.3 on
// Linux (expected strings made by running the same cases there).
struct P: Hashable, Comparable { var a: Int; var b: String; static func < (l: P, r: P) -> Bool { (l.a, l.b) < (r.a, r.b) } }

func collectionCases() -> [String] {
  var out: [String] = []
  func add(_ s: String) { out.append(s) }
  let xs = [5, 3, 8, 1, 9, 2, 8]
  add("\(xs.sorted()) \(xs.sorted(by: >)) \(xs.min()!) \(xs.max()!) \(xs.firstIndex(of: 8)!) \(xs.lastIndex(of: 8)!) \(xs.firstIndex { $0 > 5 }!)")
  add("\(xs.prefix(3)) \(xs.suffix(2)) \(xs.dropFirst(2)) \(xs.dropLast(3)) \(xs.prefix(while: { $0 > 2 })) \(xs.drop(while: { $0 > 2 }))")
  add("\(xs.split(separator: 8)) \(xs.split(separator: 8, omittingEmptySubsequences: false)) \(xs.split(maxSplits: 1) { $0 < 3 })")
  add("\(xs.reversed()) \(Array(xs.reversed())) \(xs.enumerated().map { "\($0.offset):\($0.element)" }) \(xs.indices)")
  add("\(xs.reduce(0, +)) \(xs.reduce(into: [:]) { $0[$1, default: 0] += 1 }.sorted { $0.key < $1.key }) \(xs.contains(9)) \(xs.allSatisfy { $0 > 0 })")
  add("\(xs.filter { $0 % 2 == 0 }) \(xs.map { $0 * 2 }) \(xs.compactMap { $0 > 4 ? String($0) : nil }) \([[1, 2], [3]].flatMap { $0 }) \([[1], [2, 3]].joined().map { $0 })")
  add("\(xs.elementsEqual([5, 3, 8, 1, 9, 2, 8])) \(xs.starts(with: [5, 3])) \([1, 2].lexicographicallyPrecedes([1, 3])) \(xs.count(where: { $0 > 4 }))")
  var m = xs
  m.sort(); m.reverse(); m.swapAt(0, 1)
  add("\(m)")
  m.removeAll { $0 == 8 }
  m.insert(7, at: 2); m.insert(contentsOf: [0, 0], at: 0); m.append(contentsOf: [4]); m.replaceSubrange(1..<3, with: [6])
  add("\(m) \(m.removeFirst()) \(m.removeLast()) \(m.popLast() as Any) \(m)")
  m.removeSubrange(0..<1); m.removeFirst(1); m.removeLast(1)
  add("\(m) \(m.partition { $0 > 3 }) \(m.count)")
  var r = [1, 2, 3, 4, 5, 6]
  let p = r.partition { $0 % 2 == 0 }
  add("\(p) \(r[..<p].sorted()) \(r[p...].sorted())")
  var s = [Int](); s.reserveCapacity(10); add("\(s.capacity >= 10) \(s.isEmpty) \(Array(repeating: "x", count: 3)) \(Array(1...3) + [4]) \([1, 2] == [1, 2])")
  add("\(Array("héllo")) \(Array("héllo".utf8)) \(String(Array("abc").reversed())) \(["b", "a", "C"].sorted()) \(["b", "a", "C"].sorted { $0.lowercased() < $1.lowercased() })")
  add("\([P(a: 2, b: "x"), P(a: 1, b: "z"), P(a: 1, b: "y")].sorted().map { "\($0.a)\($0.b)" }) \([3, 1, 2].min(by: >)!) \([(1, "a"), (0, "b")].min { $0.0 < $1.0 }!.1)")
  // slices and indices
  let sl = xs[2..<5]
  add("\(sl) \(sl.startIndex) \(sl.endIndex) \(sl.first!) \(Array(sl)) \(sl.firstIndex(of: 9)!) \(xs[...2]) \(xs[4...])")
  add("\(xs.index(xs.startIndex, offsetBy: 3)) \(xs.index(0, offsetBy: 10, limitedBy: 7) as Any) \(xs.distance(from: 1, to: 5)) \(xs.randomElement() != nil)")
  // dictionary
  var d: [String: Int] = ["one": 1, "two": 2, "three": 3]
  add("\(d.count) \(d["two"]!) \(d["four"] as Any) \(d["four", default: 4]) \(d.keys.sorted()) \(d.values.sorted()) \(d.sorted { $0.value < $1.value }.map { $0.key })")
  d["four"] = 4; d["one"] = nil; d.updateValue(22, forKey: "two"); d.merge(["five": 5, "two": 0]) { a, _ in a }
  add("\(d.sorted { $0.key < $1.key }) \(d.removeValue(forKey: "three") as Any) \(d.removeValue(forKey: "zz") as Any)")
  add("\(d.mapValues { $0 * 10 }.sorted { $0.key < $1.key }) \(d.filter { $0.value > 4 }.sorted { $0.key < $1.key }) \(d.compactMapValues { $0 > 4 ? "\($0)" : nil }.sorted { $0.key < $1.key })")
  add("\(Dictionary(uniqueKeysWithValues: [(1, "a"), (2, "b")]).sorted { $0.key < $1.key }) \(Dictionary([(1, 1), (1, 2)], uniquingKeysWith: +)) \(Dictionary(grouping: ["ant", "bee", "ape"], by: { $0.first! }).sorted { $0.key < $1.key })")
  add("\(d.merging(["z": 26]) { $1 }.count) \(d.contains { $0.key == "four" }) \(d.first { $0.value == 4 }!.key) \(d.keys.contains("five")) \([String: Int]().isEmpty) \(d == d)")
  var dd: [Int: [Int]] = [:]; dd[1, default: []].append(5); dd[1, default: []].append(6); add("\(dd)")
  // set
  let a: Set = [1, 2, 3, 4], b: Set = [3, 4, 5]
  add("\(a.union(b).sorted()) \(a.intersection(b).sorted()) \(a.subtracting(b).sorted()) \(a.symmetricDifference(b).sorted()) \(a.isSuperset(of: [1, 2])) \(a.isDisjoint(with: [9])) \(a.isStrictSubset(of: a))")
  var c = a; c.insert(9); c.remove(1); c.formUnion([10]); c.subtract([2]); c.formIntersection(Set(0...9))
  add("\(c.sorted()) \(c.insert(3).inserted) \(c.insert(42).inserted) \(c.contains(42)) \(c.update(with: 42) as Any) \(c.count) \(Set([1, 1, 2]).count)")
  add("\(a.filter { $0 > 2 }.sorted()) \(a.map { $0 % 2 }.sorted()) \(a.min()!) \(a.sorted(by: >)) \(Set("hello").sorted())")
  // lazy, zip, sequences
  add("\(Array(xs.lazy.filter { $0 > 3 }.map { $0 * 10 }.prefix(2))) \(Array(zip([1, 2, 3], ["a", "b"])).map { "\($0)\($1)" }) \(Array(sequence(first: 1) { $0 < 50 ? $0 * 3 : nil })) \(Array(repeatElement(7, count: 2)))")
  var st = 0
  add("\(Array(sequence(state: 0) { (n: inout Int) -> Int? in n += 1; return n <= 3 ? n * n : nil })) \(Array(AnySequence([1, 2]))) \(AnyCollection([3, 4]).count) \([1, 2, 3].lazy.reversed().map { $0 }) \(st)")
  st += 1
  add("\(Array([1, 2, 3, 4, 5].lazy.compactMap { $0 % 2 == 1 ? $0 : nil })) \(Array([[1, 2], [3]].lazy.joined())) \(Array(xs.lazy.drop(while: { $0 > 2 }))) \(xs.lazy.first { $0 > 7 }!)")
  // strings as collections
  let str = "Hello, World"
  add("\(str.split(separator: ",")) \(str.firstIndex(of: "o")!.utf16Offset(in: str)) \(str.filter { $0.isUppercase }) \(str.map { $0.isLetter ? 1 : 0 }.reduce(0, +)) \(String(str.reversed())) \(str.sorted().prefix(3))")
  add("\(str.contains("World")) \(str.lowercased().hasPrefix("hello")) \(str.prefix(5)) \(str.dropFirst(7)) \(str.last!) \(str.count) \(str.indices.count)")
  // ContiguousArray, ArraySlice, removeAll keepingCapacity, CollectionOfOne, EmptyCollection
  var ca = ContiguousArray([3, 2, 1]); ca.sort()
  add("\(ca) \(ArraySlice([1, 2, 3])[1...]) \(Array(CollectionOfOne(5))) \(Array(EmptyCollection<Int>())) \(ca.withUnsafeBufferPointer { $0.reduce(0, +) })")
  var arr2 = [1, 2, 3]; arr2.withUnsafeMutableBufferPointer { for i in $0.indices { $0[i] *= 2 } }; arr2.removeAll(keepingCapacity: true)
  add("\(arr2) \(arr2.capacity >= 3) \([1, 2, 3].withContiguousStorageIfAvailable { $0.count } as Any) \([Int](unsafeUninitializedCapacity: 3) { b, n in for i in 0..<3 { b[i] = i * i }; n = 3 })")
  // description of nested collections and optionals
  add("\([Optional(1), nil]) \([[String: Int]]()) \([1: [2]]) \(["a": nil] as [String: Int?]) \([(1, "x")]) \([Set<Int>()]) \([1.5, 2])")
  add(String(describing: [Optional("a")]) + " " + String(reflecting: ["k": "v"]) + " " + String(reflecting: [1...3]) + " " + String(reflecting: ArraySlice([1])) + " " + String(reflecting: (1..<3).reversed()))
  return out
}

let expected_collbehaviour: [String] = [
  "[1, 2, 3, 5, 8, 8, 9] [9, 8, 8, 5, 3, 2, 1] 1 9 2 6 2",
  "[5, 3, 8] [2, 8] [8, 1, 9, 2, 8] [5, 3, 8, 1] [5, 3, 8] [1, 9, 2, 8]",
  "[ArraySlice([5, 3]), ArraySlice([1, 9, 2])] [ArraySlice([5, 3]), ArraySlice([1, 9, 2]), ArraySlice([])] [ArraySlice([5, 3, 8]), ArraySlice([9, 2, 8])]",
  "ReversedCollection<Array<Int>>(_base: [5, 3, 8, 1, 9, 2, 8]) [8, 2, 9, 1, 8, 3, 5] [\"0:5\", \"1:3\", \"2:8\", \"3:1\", \"4:9\", \"5:2\", \"6:8\"] 0..<7",
  "36 [(key: 1, value: 1), (key: 2, value: 1), (key: 3, value: 1), (key: 5, value: 1), (key: 8, value: 2), (key: 9, value: 1)] true true",
  "[8, 2, 8] [10, 6, 16, 2, 18, 4, 16] [\"5\", \"8\", \"9\", \"8\"] [1, 2, 3] [1, 2, 3]",
  "true true true 4",
  "[8, 9, 8, 5, 3, 2, 1]",
  "[0, 6, 5, 7, 3, 2, 1, 4] 0 4 Optional(1) [6, 5, 7, 3, 2]",
  "[7, 3] 1 2",
  "3 [1, 3, 5] [2, 4, 6]",
  "true true [\"x\", \"x\", \"x\"] [1, 2, 3, 4] true",
  "[\"h\", \"é\", \"l\", \"l\", \"o\"] [104, 195, 169, 108, 108, 111] cba [\"C\", \"a\", \"b\"] [\"a\", \"b\", \"C\"]",
  "[\"1y\", \"1z\", \"2x\"] 3 b",
  "[8, 1, 9] 2 5 8 [8, 1, 9] 4 [5, 3, 8] [9, 2, 8]",
  "3 nil 4 true",
  "3 2 nil 4 [\"one\", \"three\", \"two\"] [1, 2, 3] [\"one\", \"two\", \"three\"]",
  "[(key: \"five\", value: 5), (key: \"four\", value: 4), (key: \"three\", value: 3), (key: \"two\", value: 22)] Optional(3) nil",
  "[(key: \"five\", value: 50), (key: \"four\", value: 40), (key: \"two\", value: 220)] [(key: \"five\", value: 5), (key: \"two\", value: 22)] [(key: \"five\", value: \"5\"), (key: \"two\", value: \"22\")]",
  "[(key: 1, value: \"a\"), (key: 2, value: \"b\")] [1: 3] [(key: \"a\", value: [\"ant\", \"ape\"]), (key: \"b\", value: [\"bee\"])]",
  "4 true four true true true",
  "[1: [5, 6]]",
  "[1, 2, 3, 4, 5] [3, 4] [1, 2] [1, 2, 5] true true false",
  "[3, 4, 9] false true true Optional(42) 4 2",
  "[3, 4] [0, 0, 1, 1] 1 [4, 3, 2, 1] [\"e\", \"h\", \"l\", \"o\"]",
  "[50, 80] [\"1a\", \"2b\"] [1, 3, 9, 27, 81] [7, 7]",
  "[1, 4, 9] [1, 2] 2 LazyMapSequence<ReversedCollection<LazySequence<Array<Int>>>, Int>(_base: Swift.ReversedCollection<Swift.LazySequence<Swift.Array<Swift.Int>>>(_base: Swift.LazySequence<Swift.Array<Swift.Int>>(_base: [1, 2, 3])), _transform: (Function)) 0",
  "[1, 3, 5] [1, 2, 3] [1, 9, 2, 8] 8",
  "[\"Hello\", \" World\"] 4 HW 10 dlroW ,olleH [\" \", \",\", \"H\"]",
  "true true Hello World d 12 12",
  "[1, 2, 3] [2, 3] [5] [] 6",
  "[] true Optional(3) [0, 1, 4]",
  "[Optional(1), nil] [] [1: [2]] [\"a\": nil] [(1, \"x\")] [Set([])] [1.5, 2.0]",
  "[Optional(\"a\")] [\"k\": \"v\"] [ClosedRange(1...3)] ArraySlice([1]) Swift.ReversedCollection<Swift.Range<Swift.Int>>(_base: Range(1..<3))",
]

@_silgen_name("swl_collbehaviour_all") public func collbehaviourAll() -> Int {
  let got = collectionCases()
  if got.count != expected_collbehaviour.count {
    print("collbehaviour: \(got.count) cases, \(expected_collbehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_collbehaviour).enumerated() where g != e {
    print("collbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
