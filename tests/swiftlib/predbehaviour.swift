// Predicates built by #Predicate (comparison, logic, arithmetic, division,
// optionals, ranges, collections with closures, casts, dictionaries, thrown
// errors, two inputs) evaluated over values; expected from the native
// toolchain.
import Foundation
#if canImport(FoundationEssentials)
import FoundationEssentials
#endif

struct PItem: Sendable { var name: String; var age: Int; var tags: [String]; var nick: String?; var score: Double; var meta: [String: Int]; var any: any Sendable }

func predbehaviourCases() -> [String] {
  var out: [String] = []
  let items = [
    PItem(name: "alice", age: 31, tags: ["a", "admin"], nick: "al", score: 4.5, meta: ["x": 1], any: 3),
    PItem(name: "bob", age: 17, tags: [], nick: nil, score: 2.0, meta: [:], any: "s"),
    PItem(name: "carol", age: 45, tags: ["staff", "a"], nick: "", score: 9.25, meta: ["x": 5, "y": 2], any: 2.5),
  ]
  func run(_ label: String, _ p: Predicate<PItem>) {
    let r = items.map { item -> String in
      do { return try p.evaluate(item) ? "T" : "F" } catch { return "E" }
    }
    out.append("\(label): \(r.joined())")
  }
  run("compare", #Predicate<PItem> { $0.age > 18 && $0.name != "carol" })
  run("or not", #Predicate<PItem> { $0.age < 20 || !($0.score >= 5) })
  run("arith", #Predicate<PItem> { ($0.age + 5) * 2 - 1 > 70 })
  run("division", #Predicate<PItem> { $0.age / 10 == 3 || $0.age % 2 == 1 })
  run("float division", #Predicate<PItem> { $0.score / 2 > 2 })
  run("unary minus", #Predicate<PItem> { -$0.age < -20 })
  run("contains", #Predicate<PItem> { $0.tags.contains("a") })
  run("contains where", #Predicate<PItem> { item in item.tags.contains { $0.count > 3 } })
  run("all satisfy", #Predicate<PItem> { item in item.tags.allSatisfy { $0.count < 5 } })
  run("filter count", #Predicate<PItem> { item in item.tags.filter { $0 != "a" }.count == 1 })
  run("starts", #Predicate<PItem> { $0.name.starts(with: "ca") })
  run("nil coalesce", #Predicate<PItem> { ($0.nick ?? "none") == "none" })
  run("if let", #Predicate<PItem> { item in if let n = item.nick { n.isEmpty } else { false } })
  run("flatMap", #Predicate<PItem> { item in item.nick.flatMap { $0.count > 1 } ?? false })
  run("force unwrap", #Predicate<PItem> { $0.nick!.count == 2 })
  run("closed range", #Predicate<PItem> { (18...40).contains($0.age) })
  run("range", #Predicate<PItem> { (0..<18).contains($0.age) })
  run("ternary", #Predicate<PItem> { ($0.age > 30 ? $0.score : 0.0) > 5 })
  run("dictionary", #Predicate<PItem> { $0.meta["x"] == 5 })
  run("dictionary default", #Predicate<PItem> { $0.meta["y", default: 0] == 0 })
  run("index", #Predicate<PItem> { $0.tags.count > 1 && $0.tags[1] == "a" })
  run("index throws", #Predicate<PItem> { $0.tags[1] == "a" })
  run("cast", #Predicate<PItem> { ($0.any as? Int) == 3 })
  run("type check", #Predicate<PItem> { $0.any is String })
  run("max", #Predicate<PItem> { $0.tags.max() == "admin" })
  run("min", #Predicate<PItem> { $0.tags.min() == "a" })
  run("is empty", #Predicate<PItem> { $0.tags.isEmpty })
  run("true", Predicate<PItem>.true)
  run("false", Predicate<PItem>.false)
  let adult = #Predicate<PItem> { $0.age >= 18 }, named = #Predicate<PItem> { $0.name.count > 3 }
  // two inputs
  let pair = #Predicate<Int, String> { n, s in s.count == n && n % 2 == 1 }
  out.append("pair: \(try! pair.evaluate(3, "abc")) \(try! pair.evaluate(2, "ab")) \(try! pair.evaluate(3, "ab"))")
  // filtering a sequence with a predicate
  out.append("filter: \(try! items.filter(adult).map(\.name))")
  _ = named
  return out
}

let expected_predbehaviour: [String] = [
  "compare: TFF",
  "or not: TTF",
  "arith: TFT",
  "division: TTT",
  "float division: TFT",
  "unary minus: TFT",
  "contains: TFT",
  "contains where: TFT",
  "all satisfy: FTF",
  "filter count: TFT",
  "starts: FFT",
  "nil coalesce: FTF",
  "if let: FFT",
  "flatMap: TFF",
  "force unwrap: TEF",
  "closed range: TFF",
  "range: FTF",
  "ternary: FFT",
  "dictionary: FFT",
  "dictionary default: TTF",
  "index: FFT",
  "index throws: FET",
  "cast: TFF",
  "type check: FTF",
  "max: TFF",
  "min: TFT",
  "is empty: FTF",
  "true: TTT",
  "false: FFF",
  "pair: true false false",
  "filter: [\"alice\", \"carol\"]",
]


@_silgen_name("swl_predbehaviour_all") public func predbehaviourAll() -> Int {
  let got = predbehaviourCases()
  if got.count != expected_predbehaviour.count {
    print("predbehaviour: \(got.count) cases, \(expected_predbehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_predbehaviour).enumerated() where g != e {
    print("predbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
