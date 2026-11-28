// Language features against Swift 6.3 on Linux: protocols with associated
// types, opaque and existential types, property wrappers, result builders,
// enums, typed throws, Result, parameter packs, dynamic member lookup and
// calls, noncopyable types, class hierarchies, optionals and patterns
// (expected strings made by running the same cases there).
import Foundation
protocol Shape { var area: Double { get }; static var kind: String { get } }
extension Shape { var summary: String { "\(Self.kind) \(area)" } }
struct Sq: Shape { var s: Double; var area: Double { s * s }; static var kind: String { "square" } }
struct Ci: Shape { var r: Double; var area: Double { 3 * r * r }; static var kind: String { "circle" } }
protocol Container { associatedtype Item; var items: [Item] { get }; mutating func add(_ i: Item) }
struct Stack<T>: Container { var items: [T] = []; mutating func add(_ i: T) { items.append(i) } }
extension Container where Item: Numeric { var total: Item { items.reduce(0, +) } }
func makeShape(_ big: Bool) -> some Shape { Sq(s: big ? 10 : 1) }
func describeAll(_ xs: [any Shape]) -> String { xs.map(\.summary).joined(separator: ", ") }

@propertyWrapper struct Clamped<V: Comparable> {
  var value: V; let range: ClosedRange<V>
  init(wrappedValue: V, _ range: ClosedRange<V>) { self.range = range; value = min(max(wrappedValue, range.lowerBound), range.upperBound) }
  var wrappedValue: V { get { value } set { value = min(max(newValue, range.lowerBound), range.upperBound) } }
  var projectedValue: String { "\(value) in \(range)" }
}
struct Settings { @Clamped(0...10) var volume = 15; @Clamped(1...3) var level = 2 }

@resultBuilder enum ListBuilder {
  static func buildBlock(_ parts: [String]...) -> [String] { parts.flatMap { $0 } }
  static func buildExpression(_ s: String) -> [String] { [s] }
  static func buildOptional(_ p: [String]?) -> [String] { p ?? [] }
  static func buildEither(first: [String]) -> [String] { first }
  static func buildEither(second: [String]) -> [String] { second }
  static func buildArray(_ ps: [[String]]) -> [String] { ps.flatMap { $0 } }
}
@ListBuilder func build(_ n: Int, _ flag: Bool) -> [String] {
  "start"
  if flag { "flag" }
  if n > 1 { "many" } else { "few" }
  for i in 0..<n { "item\(i)" }
}

enum Planet: Int, CaseIterable, Comparable { case mercury = 1, venus, earth; static func < (a: Planet, b: Planet) -> Bool { a.rawValue < b.rawValue } }
enum Op: Equatable, Hashable { case push(Int), pop, add(lhs: Int, rhs: Int) }
indirect enum Tree { case leaf(Int), node(Tree, Tree); var sum: Int { switch self { case .leaf(let v): v; case .node(let l, let r): l.sum + r.sum } } }
enum Fail: Error, Equatable { case bad(Int), worse }
struct Detailed: LocalizedError { var errorDescription: String? { "detailed!" } }

func typed() throws(Fail) -> Int { throw .bad(3) }
func packs<each T>(_ v: repeat each T) -> String { var parts: [String] = []; for x in repeat each v { parts.append("\(x)") }; return parts.joined(separator: "|") }
func zipPacks<each A, each B>(_ a: repeat each A, with b: repeat each B) -> [String] where (repeat (each A, each B)): Any { var r: [String] = []; repeat r.append(String(describing: each a) + "-" + String(describing: each b)); return r }
struct Tagged<each T> { var values: (repeat each T) }

@dynamicMemberLookup struct Wrapper<T> { var base: T; subscript<V>(dynamicMember kp: KeyPath<T, V>) -> V { base[keyPath: kp] } }
@dynamicMemberLookup struct Dict { var d: [String: Int]; subscript(dynamicMember k: String) -> Int { d[k, default: -1] } }
@dynamicCallable struct Summer { func dynamicallyCall(withArguments a: [Int]) -> Int { a.reduce(0, +) }; func dynamicallyCall(withKeywordArguments kv: KeyValuePairs<String, Int>) -> String { kv.map { "\($0.key)=\($0.value)" }.joined(separator: ",") } }

struct Point: CustomStringConvertible, Hashable, Codable { var x = 0, y = 0; var description: String { "(\(x), \(y))" } }
extension DefaultStringInterpolation { mutating func appendInterpolation(hex v: Int) { appendLiteral(String(v, radix: 16)) } }
struct Unique: ~Copyable { var id: Int; consuming func finish() -> Int { id * 2 } }
final class Counter { var n = 0; lazy var label: String = { "counter \(n)" }(); deinit { } }
actor Account { var balance = 0; func deposit(_ x: Int) -> Int { balance += x; return balance } }
class Base { func who() -> String { "base" }; class func make() -> Base { Base() }; required init() {} }
class Derived: Base { override func who() -> String { "derived+" + super.who() }; override class func make() -> Base { Derived() } }

func languageCases() -> [String] {
  var out: [String] = []
  func add(_ s: String) { out.append(s) }
  let shapes: [any Shape] = [Sq(s: 2), Ci(r: 1)]
  add("\(describeAll(shapes)) \(makeShape(true).area) \(type(of: makeShape(false))) \(shapes.map { type(of: $0).kind })")
  var st = Stack<Int>(); st.add(3); st.add(4); var ss = Stack<String>(); ss.add("a")
  add("\(st.total) \(st.items) \(ss.items) \(type(of: st)) \(Stack<Double>.Item.self)")
  var cfg = Settings(); cfg.level = 99
  add("\(cfg.volume) \(cfg.level) \(cfg.$volume) \(cfg.$level)")
  add("\(build(3, true)) \(build(1, false))")
  add("\(Planet.allCases) \(Planet(rawValue: 2) as Any) \(Planet(rawValue: 9) as Any) \(Planet.earth > .venus) \(Planet.allCases.max()!) \(Planet.venus.rawValue)")
  let ops: [Op] = [.push(1), .pop, .add(lhs: 1, rhs: 2)]
  add("\(ops) \(ops.contains(.pop)) \(Set(ops).count) \(ops[2] == .add(lhs: 1, rhs: 2)) \(String(reflecting: ops[0]))")
  add("\(Tree.node(.leaf(1), .node(.leaf(2), .leaf(3))).sum)")
  do { _ = try typed() } catch { add("typed \(error) \(error == .bad(3)) \(type(of: error))") }
  do { throw Detailed() } catch { add("\(error.localizedDescription) \((error as? LocalizedError)?.errorDescription ?? "-")") }
  do { throw Fail.worse } catch let e as Fail { add("caught \(e)") } catch { add("other") }
  let r1: Result<Int, Fail> = .success(2), r2: Result<Int, Fail> = .failure(.worse)
  add("\(r1.map { $0 * 2 }) \(r2.mapError { _ in Fail.bad(0) }) \((try? r1.get()) as Any) \((try? r2.get()) as Any) \(r1.flatMap { _ in r2 })")
  add("\(Result { try typed() }) \(Result<Int, Error>(catching: { 5 }))")
  add("\(packs(1, "two", 3.0, true)) \(packs()) \(zipPacks(1, 2, with: "a", "b")) \(Tagged(values: (1, "x")).values)")
  let w = Wrapper(base: Point(x: 3, y: 4))
  add("\(w.x) \(w.y) \(Dict(d: ["a": 1]).a) \(Dict(d: [:]).zz) \(Summer()(1, 2, 3)) \(Summer()(a: 1, b: 2))")
  add("\(Point(x: 1, y: 2)) \(hex: 255) \("\(1)\("nested \(2)")") \([Point()].description) \(Optional(Point()) as Any)")
  let u = Unique(id: 21); add("\(u.finish())")
  let c = Counter(); c.n = 5; add("\(c.label) \({ c.n = 9; return c.label }())")
  add("\(Derived().who()) \(type(of: Derived.make())) \((Derived.make() as Base).who()) \(Base.make().who())")
  // optionals and pattern matching
  let opt: Int? = 4, none: Int? = nil
  add("\(opt.map { $0 + 1 } as Any) \(none.map { $0 + 1 } as Any) \(opt.flatMap { $0 > 3 ? "big" : nil } as Any) \(none ?? 7) \(opt! + 1) \(opt == 4) \(none == nil) \(Optional(Optional(1)) as Any)")
  switch (opt, none) { case (let a?, nil): add("case a=\(a)"); default: add("default") }
  for case let v? in [1, nil, 3] { add("some \(v)") }
  if case .add(let l, rhs: let r) = ops[2], l < r { add("add \(l) \(r)") }
  let tuple = (name: "x", n: 2); let (nm, num) = tuple
  add("\(tuple) \(nm) \(num) \(tuple.name) \(tuple == ("x", 2))")
  switch 15 { case ..<10: add("small"); case 10...20 where true: add("mid"); default: add("big") }
  // closures and capture
  var counter = 0; let inc = { counter += 1 }; inc(); inc()
  func makeAdder(_ n: Int) -> (Int) -> Int { { $0 + n } }
  add("\(counter) \(makeAdder(3)(4)) \([3, 1, 2].sorted(by: <)) \([1, 2].map(String.init)) \(["a"].map(\.count))")
  // generics with constraints, where clauses, conditional conformance
  func largest<T: Comparable>(_ xs: T...) -> T? { xs.max() }
  func pairs<K: Hashable & Comparable, V>(_ d: [K: V]) -> [(K, V)] { d.sorted { $0.key < $1.key }.map { ($0.key, $0.value) } }
  add("\(largest(3, 9, 2) as Any) \(largest("b", "a") as Any) \(largest() as Int?) \(pairs([2: "b", 1: "a"]).map { "\($0.0)\($0.1)" })")
  add("\([[1, 2], [3]] == [[1, 2], [3]]) \([Point(x: 1)].contains(Point(x: 1))) \([1: [2]] == [1: [2]]) \(Optional([1]) == [1])")
  // any/some existentials with associated types
  let anyC: any Container = Stack<Int>(items: [1, 2])
  func count(_ c: some Container) -> Int { c.items.count }
  add("\(count(st)) \(anyC.items.count) \((anyC as? Stack<Int>)?.total as Any) \(anyC is Stack<String>)")
  // actors
  let acct = Account()
  add("\(type(of: acct)) \(acct is any Actor)")
  // integer literals, string escapes, multiline, raw strings
  add("\(0b1010) \(0o17) \(0xFF) \(1_000_000) \(1e3) \(0x1p-2) \("tab\tq\"uote\u{1F600}") \(#"raw \n "q""#) \("""
    multi
      line
    """)")
  return out
}

let expected_langbehaviour: [String] = [
  "square 4.0, circle 3.0 100.0 Sq [\"square\", \"circle\"]",
  "7 [3, 4] [\"a\"] Stack<Int> Double",
  "10 3 10 in 0...10 3 in 1...3",
  "[\"start\", \"flag\", \"many\", \"item0\", \"item1\", \"item2\"] [\"start\", \"few\", \"item0\"]",
  "[langbehaviour.Planet.mercury, langbehaviour.Planet.venus, langbehaviour.Planet.earth] Optional(langbehaviour.Planet.venus) nil true earth 2",
  "[langbehaviour.Op.push(1), langbehaviour.Op.pop, langbehaviour.Op.add(lhs: 1, rhs: 2)] true 3 true langbehaviour.Op.push(1)",
  "6",
  "typed bad(3) true Fail",
  "detailed! detailed!",
  "caught worse",
  "success(4) failure(langbehaviour.Fail.bad(0)) Optional(2) nil failure(langbehaviour.Fail.worse)",
  "failure(langbehaviour.Fail.bad(3)) success(5)",
  "1|two|3.0|true  [\"1-a\", \"2-b\"] (1, \"x\")",
  "3 4 1 -1 6 a=1,b=2",
  "(1, 2) ff 1nested 2 [(0, 0)] Optional((0, 0))",
  "42",
  "counter 5 counter 5",
  "derived+base Derived derived+base base",
  "Optional(5) nil Optional(\"big\") 7 5 true true Optional(Optional(1))",
  "case a=4",
  "some 1",
  "some 3",
  "add 1 2",
  "(name: \"x\", n: 2) x 2 x true",
  "mid",
  "2 7 [1, 2, 3] [\"1\", \"2\"] [1]",
  "Optional(9) Optional(\"b\") nil [\"1a\", \"2b\"]",
  "true true true true",
  "2 2 Optional(3) false",
  "Account true",
  "10 15 255 1000000 1000.0 0.25 tab\tq\"uote😀 raw \\n \"q\" multi\n  line",
]

@_silgen_name("swl_langbehaviour_all") public func langbehaviourAll() -> Int {
  let got = languageCases()
  if got.count != expected_langbehaviour.count {
    print("langbehaviour: \(got.count) cases, \(expected_langbehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_langbehaviour).enumerated() where g != e {
    print("langbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
