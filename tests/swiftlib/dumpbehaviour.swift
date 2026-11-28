// dump(_:): the mirror-driven listing of values (structs, classes with
// shared references and superclasses, enums, collections, tuples, optionals,
// metatypes, custom descriptions) and its name, indent, maxDepth and maxItems
// options, against Swift 6.3 on Linux (expected strings made by running the same
// cases there).
struct Point { var x: Int; var y: Double }
struct Line { var from: Point; var to: Point; var label: String? }
class Node { var value: Int; var next: Node?; init(_ v: Int, _ n: Node? = nil) { value = v; next = n } }
final class Leaf: Node { var tag = "leaf" }
enum Shape { case circle(r: Double), square(Int), none }
enum Plain { case a, b }
struct Described: CustomStringConvertible { var n = 3; var description: String { "described(\(n))" } }
struct Debugged: CustomDebugStringConvertible { var n = 4; var debugDescription: String { "debugged(\(n))" } }

func dumpCases() -> [String] {
  var out: [String] = []
  func d<T>(_ v: T, name: String? = nil, indent: Int = 0, maxDepth: Int = .max, maxItems: Int = .max) {
    var s = ""
    dump(v, to: &s, name: name, indent: indent, maxDepth: maxDepth, maxItems: maxItems)
    out.append(s)
  }
  d(42); d("text"); d(3.5); d(true); d(Optional(7)); d(Optional<Int>.none)
  d(Point(x: 1, y: 2)); d(Line(from: Point(x: 0, y: 0), to: Point(x: 3, y: 4), label: "diag"))
  d([1, 2, 3]); d(["a": 1]); d(Set([5])); d((1, "two", 3.0)); d((a: 1, b: [2]))
  d([Point(x: 1, y: 1)], name: "points"); d([[1], [2, 3]], indent: 2)
  let shared = Node(1)
  d([shared, shared]); d(Node(1, Node(2))); d(Leaf(9))
  d(Shape.circle(r: 2)); d(Shape.square(3)); d(Shape.none); d(Plain.b)
  d(Described()); d(Debugged()); d([Described()])
  d(Int.self); d([Int.self, Int.self])
  d(Line(from: Point(x: 0, y: 0), to: Point(x: 1, y: 1), label: nil), maxDepth: 1)
  d(Array(0..<10), maxItems: 4); d(Point(x: 5, y: 6), maxItems: 2); d([1, 2], maxItems: 1)
  d([String: [Int]]()); d([Int]()); d(())
  return out
}

let expected_dumpbehaviour: [String] = [
  "- 42\n",
  "- \"text\"\n",
  "- 3.5\n",
  "- true\n",
  "▿ Optional(7)\n  - some: 7\n",
  "- nil\n",
  "▿ dumpbehaviour.Point\n  - x: 1\n  - y: 2.0\n",
  "▿ dumpbehaviour.Line\n  ▿ from: dumpbehaviour.Point\n    - x: 0\n    - y: 0.0\n  ▿ to: dumpbehaviour.Point\n    - x: 3\n    - y: 4.0\n  ▿ label: Optional(\"diag\")\n    - some: \"diag\"\n",
  "▿ 3 elements\n  - 1\n  - 2\n  - 3\n",
  "▿ 1 key/value pair\n  ▿ (2 elements)\n    - key: \"a\"\n    - value: 1\n",
  "▿ 1 member\n  - 5\n",
  "▿ (3 elements)\n  - .0: 1\n  - .1: \"two\"\n  - .2: 3.0\n",
  "▿ (2 elements)\n  - a: 1\n  ▿ b: 1 element\n    - 2\n",
  "▿ points: 1 element\n  ▿ dumpbehaviour.Point\n    - x: 1\n    - y: 1.0\n",
  "  ▿ 2 elements\n    ▿ 1 element\n      - 1\n    ▿ 2 elements\n      - 2\n      - 3\n",
  "▿ 2 elements\n  ▿ dumpbehaviour.Node #0\n    - value: 1\n    - next: nil\n  ▿ dumpbehaviour.Node #0\n",
  "▿ dumpbehaviour.Node #0\n  - value: 1\n  ▿ next: Optional(dumpbehaviour.Node)\n    ▿ some: dumpbehaviour.Node #1\n      - value: 2\n      - next: nil\n",
  "▿ dumpbehaviour.Leaf #0\n  ▿ super: dumpbehaviour.Node\n    - value: 9\n    - next: nil\n  - tag: \"leaf\"\n",
  "▿ dumpbehaviour.Shape.circle\n  ▿ circle: (1 element)\n    - r: 2.0\n",
  "▿ dumpbehaviour.Shape.square\n  - square: 3\n",
  "- dumpbehaviour.Shape.none\n",
  "- dumpbehaviour.Plain.b\n",
  "▿ described(3)\n  - n: 3\n",
  "▿ debugged(4)\n  - n: 4\n",
  "▿ 1 element\n  ▿ described(3)\n    - n: 3\n",
  "- Swift.Int #0\n",
  "▿ 2 elements\n  - Swift.Int #0\n  - Swift.Int #0\n",
  "▿ dumpbehaviour.Line\n  ▹ from: dumpbehaviour.Point\n  ▹ to: dumpbehaviour.Point\n  - label: nil\n",
  "▿ 10 elements\n  - 0\n  - 1\n  - 2\n    (7 more children)\n",
  "▿ dumpbehaviour.Point\n  - x: 5\n    (1 more child)\n",
  "▿ 2 elements\n    (2 children)\n",
  "- 0 key/value pairs\n",
  "- 0 elements\n",
  "- (0 elements)\n",
]


@_silgen_name("swl_dumpbehaviour_all") public func dumpbehaviourAll() -> Int {
  let got = dumpCases()
  if got.count != expected_dumpbehaviour.count {
    print("dumpbehaviour: \(got.count) cases, \(expected_dumpbehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_dumpbehaviour).enumerated() where g != e {
    print("dumpbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
