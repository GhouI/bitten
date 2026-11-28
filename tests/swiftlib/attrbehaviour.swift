// AttributedString (custom attribute scopes, runs, mutation, merging and
// transforming attributes, character views, descriptions) and
// NSAttributedString basics, against swift-foundation on Linux (expected
// strings made by running the same cases there).
import Foundation

enum Highlight: AttributedStringKey { typealias Value = Int; static let name = "highlight" }
enum Note: AttributedStringKey { typealias Value = String; static let name = "note" }
extension AttributeScopes { struct TestAttributes: AttributeScope { let highlight: Highlight; let note: Note; let foundation: FoundationAttributes } ; var test: TestAttributes.Type { TestAttributes.self } }
extension AttributeDynamicLookup { subscript<T: AttributedStringKey>(dynamicMember keyPath: KeyPath<AttributeScopes.TestAttributes, T>) -> T { self[T.self] } }

func runsText(_ a: AttributedString) -> String {
  a.runs.map { r in "[\(String(a[r.range].characters))|\(r.highlight.map(String.init) ?? "-")|\(r.note ?? "-")|\(r.link?.absoluteString ?? "-")]" }.joined()
}

func attributedCases() -> [String] {
  var out: [String] = []
  func add(_ s: String) { out.append(s) }
  var a = AttributedString("Hello brave new world")
  add("\(a.characters.count) \(a.runs.count) \(String(a.characters)) \(a.unicodeScalars.count)")
  let r = a.range(of: "brave")!
  a[r].highlight = 1
  a[a.range(of: "world")!].link = URL(string: "https://x.org")
  add(runsText(a))
  a[a.range(of: "new world")!].note = "n"
  add(runsText(a) + " \(a.runs.count)")
  // merging and setting containers
  var c = AttributeContainer(); c.highlight = 7; c.note = "c"
  var b = AttributedString("abc", attributes: c)
  b.append(AttributedString("def"))
  b += AttributedString("!")
  add(runsText(b))
  b.mergeAttributes(AttributeContainer().highlight(9))
  add(runsText(b))
  b.setAttributes(AttributeContainer().note("only"))
  add(runsText(b))
  var d = AttributedString("x-y-z")
  d.replaceSubrange(d.range(of: "-")!, with: AttributedString("+", attributes: AttributeContainer().highlight(2)))
  d.insert(AttributedString(">"), at: d.startIndex)
  d.removeSubrange(d.range(of: "z")!)
  add(runsText(d) + " \(String(d.characters))")
  // characters view mutation
  var e = AttributedString("caps", attributes: AttributeContainer().note("k"))
  e.characters.append(contentsOf: "!!")
  e.characters.replaceSubrange(e.characters.startIndex..<e.characters.index(after: e.characters.startIndex), with: "C")
  add(runsText(e))
  // runs filtered by attribute
  var f = AttributedString("aaabbbccc")
  f[f.index(f.startIndex, offsetByCharacters: 3)..<f.index(f.startIndex, offsetByCharacters: 6)].highlight = 5
  add("\(f.runs[\.highlight].map { "\($0.0 ?? -1):\(String(f[$0.1].characters))" })")
  add("\(f.runs.count) \(f.runs.first!.highlight as Any) \(f.runs.last!.range.lowerBound == f.index(f.startIndex, offsetByCharacters: 6))")
  // equality, hashing, substring
  let g1 = AttributedString("same", attributes: AttributeContainer().highlight(1)), g2 = AttributedString("same", attributes: AttributeContainer().highlight(1)), g3 = AttributedString("same")
  add("\(g1 == g2) \(g1 == g3) \(g1.hashValue == g2.hashValue) \(AttributedString(g1[g1.range(of: "am")!]) == AttributedString("am", attributes: AttributeContainer().highlight(1)))")
  // transforming attributes
  var t = AttributedString("one two", attributes: AttributeContainer().highlight(3))
  t = t.transformingAttributes(\.highlight) { $0.value = ($0.value ?? 0) * 10 }
  add(runsText(t))
  t[t.range(of: "two")!].highlight = nil
  add(runsText(t))
  let replaced = t.replacingAttributes(AttributeContainer().highlight(30), with: AttributeContainer().note("was30"))
  add(runsText(replaced))
  // ranges and indices
  let s = AttributedString("αβγ😀δ")
  add("\(s.characters.count) \(s.unicodeScalars.count) \(String(s[s.index(s.startIndex, offsetByCharacters: 3)...].characters)) \(s.range(of: "γ😀") != nil)")
  // description
  var desc = AttributedString("ab")
  desc[desc.range(of: "b")!].highlight = 4
  add(String(describing: desc).replacingOccurrences(of: "\n", with: "/"))
  add(String(describing: AttributeContainer().highlight(1).note("z")).replacingOccurrences(of: "\n", with: "/"))
  // NSAttributedString bridging basics
  let ns = NSAttributedString(string: "plain")
  add("\(ns.string) \(ns.length)")
  let mns = NSMutableAttributedString(string: "abc")
  mns.addAttribute(NSAttributedString.Key("link"), value: URL(string: "https://q.r")!, range: NSRange(location: 1, length: 1))
  var effective = NSRange()
  let v = mns.attribute(NSAttributedString.Key("link"), at: 1, effectiveRange: &effective)
  add("\(v as? URL as Any) \(effective.location) \(effective.length) \(mns.attribute(NSAttributedString.Key("link"), at: 0, effectiveRange: nil) as Any)")
  mns.replaceCharacters(in: NSRange(location: 0, length: 1), with: "XY")
  mns.append(NSAttributedString(string: "!"))
  add("\(mns.string) \(mns.length)")
  var spans: [String] = []
  mns.enumerateAttribute(NSAttributedString.Key("link"), in: NSRange(location: 0, length: mns.length)) { val, range, _ in spans.append("\(range.location),\(range.length):\(val != nil)") }
  add(spans.joined(separator: " "))
  return out
}

let expected_attrbehaviour: [String] = [
  "21 1 Hello brave new world 21",
  "[Hello |-|-|-][brave|1|-|-][ new |-|-|-][world|-|-|https://x.org]",
  "[Hello |-|-|-][brave|1|-|-][ |-|-|-][new |-|n|-][world|-|n|https://x.org] 5",
  "[abc|7|c|-][def!|-|-|-]",
  "[abc|9|c|-][def!|9|-|-]",
  "[abcdef!|-|only|-]",
  "[>x|-|-|-][+|2|-|-][y-|-|-|-] >x+y-",
  "[Caps!!|-|k|-]",
  "[\"-1:aaa\", \"5:bbb\", \"-1:ccc\"]",
  "3 nil true",
  "true false true true",
  "[one two|30|-|-]",
  "[one |30|-|-][two|-|-|-]",
  "[one |-|was30|-][two|-|-|-]",
  "5 5 😀δ true",
  "a {/}/b {/\thighlight = 4/}",
  "{/\thighlight = 1/\tnote = z/}",
  "plain 5",
  "Optional(https://q.r) 1 1 nil",
  "XYbc! 5",
  "0,2:false 2,1:true 3,2:false",
]

@_silgen_name("swl_attrbehaviour_all") public func attrbehaviourAll() -> Int {
  let got = attributedCases()
  if got.count != expected_attrbehaviour.count {
    print("attrbehaviour: \(got.count) cases, \(expected_attrbehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_attrbehaviour).enumerated() where g != e {
    print("attrbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
