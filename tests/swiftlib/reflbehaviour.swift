// Reflection (Mirror's children, display styles and superclass mirrors),
// key paths (description, appending, writing, erasure, equality), type
// names, and dynamic casts to classes, protocols, collections and
// metatypes, against Swift 6.3 on Linux (expected strings made by running
// the same cases there).
protocol Named { var name: String { get } }
protocol Shape { func area() -> Double }
struct Square: Shape, Named, Equatable { var side: Double; var name: String { "square" }; func area() -> Double { side * side } }
struct Pair<A, B> { var first: A; var second: B }
class Animal { var legs = 4; let kind: String; init(kind: String) { self.kind = kind } }
final class Dog: Animal { var good = true; init() { super.init(kind: "dog") } }
enum Token { case word(String), number(Int, unit: String), end }
struct Holder { var token: Token; var maybe: Int?; var list: [String]; var nested: Pair<Int, String> }
struct WithLazy { lazy var computed: Int = 5; var plain = 1 }

func describeMirror(_ v: Any) -> String {
  let m = Mirror(reflecting: v)
  let style = m.displayStyle.map { "\($0)" } ?? "nil"
  let kids = m.children.map { "\($0.label ?? "_")=\(String(describing: $0.value))" }.joined(separator: ",")
  let sup = m.superclassMirror.map { " super(\(String(describing: $0.subjectType)): \($0.children.map { $0.label ?? "_" }))" } ?? ""
  return "\(m.subjectType) \(style) [\(kids)]\(sup)"
}

func reflectionCases() -> [String] {
  var out: [String] = []
  func add(_ s: String) { out.append(s) }
  add(describeMirror(Square(side: 2)))
  add(describeMirror(Pair(first: 1, second: "x")))
  add(describeMirror(Dog()))
  add(describeMirror(Token.number(3, unit: "kg")))
  add(describeMirror(Token.end))
  add(describeMirror((1, label: "two")))
  add(describeMirror(Optional(5)))
  add(describeMirror(Optional<Int>.none))
  add(describeMirror([10, 20]))
  add(describeMirror(["k": 1]))
  add(describeMirror(Set([7])))
  add(describeMirror(Holder(token: .word("w"), maybe: nil, list: ["a"], nested: Pair(first: 1, second: "s"))))
  add(describeMirror(WithLazy()))
  add(describeMirror("str"))
  add(describeMirror(42))
  // key paths
  let kp = \Holder.nested.first
  add("\(kp)")
  let kp2: KeyPath<Holder, Int> = (\Holder.nested).appending(path: \Pair<Int, String>.first)
  var h = Holder(token: .end, maybe: 1, list: ["z"], nested: Pair(first: 5, second: "q"))
  add("kp value \(h[keyPath: kp2]) \(h[keyPath: \Holder.list.count]) \(h[keyPath: \Holder.list[0]])")
  h[keyPath: \Holder.nested.first] = 9
  h[keyPath: \Holder.maybe] = nil
  add("written \(h.nested.first) \(String(describing: h.maybe))")
  let any: AnyKeyPath = \Holder.list
  add("any \(type(of: any)) \(any is WritableKeyPath<Holder, [String]>) \(any is KeyPath<Holder, Int>)")
  let partial: PartialKeyPath<Holder> = \Holder.nested.second
  add("partial \(String(describing: h[keyPath: partial]))")
  add("optional chain \(String(describing: h[keyPath: \Holder.maybe?.description]))")
  add("equal \(\Holder.list == \Holder.list) \(\Holder.list == \Holder.token)")
  // type names and casts
  add("\(type(of: Pair(first: 1, second: [2]))) \(Pair<Int, String>.self) \([Int: [String]].self) \((Int, String).self) \(Int?.self)")
  add("\(String(reflecting: Pair<Int, String>.self)) \(String(describing: Animal.self)) \(Dog.self is Animal.Type)")
  let shapes: [Any] = [Square(side: 3), Dog(), 5, "s", Optional<Int>.some(4) as Any, [1, 2]]
  add(shapes.map { v in
    if let s = v as? Shape { return "shape \(s.area())" }
    if let a = v as? Animal { return "animal \(a.kind)" }
    if let i = v as? Int { return "int \(i)" }
    if let arr = v as? [Int] { return "ints \(arr.count)" }
    return "other \(type(of: v))"
  }.joined(separator: ","))
  let named: Any = Square(side: 1)
  add("protocol casts \(named is Named) \(named is Shape) \((named as? Named)?.name ?? "-") \(named is any Equatable)")
  let doubles: Any = [1.5, 2.5]
  add("collection cast \((doubles as? [Double])?.count ?? -1) \((doubles as? [Int])?.count ?? -1) \((doubles as? [Any])?.count ?? -1)")
  let dict: Any = ["a": 1]
  add("dict cast \((dict as? [String: Int])?["a"] ?? -1) \((dict as? [String: Any])?.count ?? -1) \((dict as? [String: String]) == nil)")
  let existential: any Shape = Square(side: 4)
  add("existential \(type(of: existential)) \(existential.area())")
  let meta: Any.Type = Dog.self
  add("metatype \(meta) \(meta == Dog.self) \((meta as? Animal.Type) != nil)")
  return out
}

let expectedReflection: [String] = [
  "Square struct [side=2.0]",
  "Pair<Int, String> struct [first=1,second=x]",
  "Dog class [good=true] super(Animal: [\"legs\", \"kind\"])",
  "Token enum [number=(3, unit: \"kg\")]",
  "Token enum []",
  "(Int, label: String) tuple [.0=1,label=two]",
  "Optional<Int> optional [some=5]",
  "Optional<Int> optional []",
  "Array<Int> collection [_=10,_=20]",
  "Dictionary<String, Int> dictionary [_=(key: \"k\", value: 1)]",
  "Set<Int> set [_=7]",
  "Holder struct [token=word(\"w\"),maybe=nil,list=[\"a\"],nested=Pair<Int, String>(first: 1, second: \"s\")]",
  "WithLazy struct [$__lazy_storage_$_computed=nil,plain=1]",
  "String nil []",
  "Int nil []",
  "\\Holder.nested.first",
  "kp value 5 1 z",
  "written 9 nil",
  "any WritableKeyPath<Holder, Array<String>> true false",
  "partial q",
  "optional chain nil",
  "equal true false",
  "Pair<Int, Array<Int>> Pair<Int, String> Dictionary<Int, Array<String>> (Int, String) Optional<Int>",
  "reflbehaviour.Pair<Swift.Int, Swift.String> Animal true",
  "shape 9.0,animal dog,int 5,other String,int 4,ints 2",
  "protocol casts true true square true",
  "collection cast 2 -1 2",
  "dict cast 1 1 true",
  "existential Square 16.0",
  "metatype Dog true true",
]

@_silgen_name("swl_reflbehaviour_all") public func reflectionAll() -> Int {
  let got = reflectionCases()
  if got.count != expectedReflection.count {
    print("reflbehaviour: \(got.count) cases, \(expectedReflection.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expectedReflection).enumerated() where g != e {
    print("reflbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
