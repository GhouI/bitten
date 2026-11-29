// IndexSet (sets, ranges, shifting, set algebra, Codable) and CharacterSet\n(the standard sets, custom sets, trimming, splitting, percent encoding),\nexpected from swift-corelibs-foundation on Linux (its IndexSet coding\nmatches Apple's overlay).
import Foundation

func isbehaviourCases() -> [String] {
  var out: [String] = []
  func show(_ s: IndexSet) -> String { "\(Array(s)) ranges \(s.rangeView.map { "\($0.lowerBound)..<\($0.upperBound)" }) count \(s.count)" }
  var s = IndexSet()
  out.append(show(s) + " \(s.isEmpty) \(s.first.map(String.init) ?? "nil")")
  s.insert(5); s.insert(3); s.insert(4); s.insert(10); s.insert(integersIn: 20..<25)
  out.append(show(s))
  out.append("\(s.contains(4)) \(s.contains(6)) \(s.contains(integersIn: 20..<23)) \(s.contains(integersIn: 9..<11)) \(s.intersects(integersIn: 8..<11))")
  out.append("\(s.first!) \(s.last!) \(s.integerGreaterThan(5) ?? -1) \(s.integerLessThan(3) ?? -1) \(s.integerGreaterThanOrEqualTo(10) ?? -1) \(s.integerLessThanOrEqualTo(19) ?? -1)")
  s.remove(4); s.remove(integersIn: 21..<23)
  out.append(show(s))
  let t = IndexSet([1, 3, 5, 7, 21])
  out.append("union " + show(s.union(t)))
  out.append("intersection " + show(s.intersection(t)))
  out.append("symmetric " + show(s.symmetricDifference(t)))
  out.append("subtracting " + show(s.subtracting(t)))
  var u = s; u.shift(startingAt: 10, by: 3); out.append("shift up " + show(u))
  u.shift(startingAt: 4, by: -2); out.append("shift down " + show(u))
  out.append("filtered " + show(s.filteredIndexSet { $0 % 2 == 0 }))
  out.append("count in \(s.count(in: 0..<11)) \(s.count(in: 4..<23))")
  out.append("subset \(IndexSet([3, 5]).isSubset(of: s)) \(s.isSuperset(of: [3, 5, 6])) \(s.isStrictSubset(of: s)) \(s == IndexSet(s))")
  out.append("description \(s) \(IndexSet()) \(IndexSet(integer: 7))")
  var r = IndexSet(integersIn: 0..<5); r.formUnion(IndexSet(integersIn: 5..<8)); out.append("merge " + show(r))
  r.update(with: 100); out.append("update " + show(r))
  let sortedEncoder = JSONEncoder(); sortedEncoder.outputFormatting = .sortedKeys
  if let d = try? sortedEncoder.encode(s), let back = try? JSONDecoder().decode(IndexSet.self, from: d) {
    out.append("codable \(String(decoding: d, as: UTF8.self)) \(back == s)")
  }
  out.append("decoded \((try? JSONDecoder().decode(IndexSet.self, from: Data(#"{"indexes":[{"location":2,"length":3},{"length":1,"location":9}]}"#.utf8))).map { Array($0) } ?? [])")
  // CharacterSet
  func has(_ cs: CharacterSet, _ text: String) -> String { text.unicodeScalars.map { cs.contains($0) ? "1" : "0" }.joined() }
  let probe = "aZ09 _-\t\n.,!é中😀\u{00A0}\u{2028}\u{0301}"
  for (name, cs) in [("letters", CharacterSet.letters), ("alphanumerics", .alphanumerics), ("decimalDigits", .decimalDigits),
                     ("whitespaces", .whitespaces), ("whitespacesAndNewlines", .whitespacesAndNewlines), ("newlines", .newlines),
                     ("punctuation", .punctuationCharacters), ("symbols", .symbols), ("uppercase", .uppercaseLetters),
                     ("lowercase", .lowercaseLetters), ("controls", .controlCharacters), ("nonBase", .nonBaseCharacters),
                     ("urlQueryAllowed", .urlQueryAllowed), ("urlPathAllowed", .urlPathAllowed), ("urlHostAllowed", .urlHostAllowed),
                     ("urlFragmentAllowed", .urlFragmentAllowed), ("urlUserAllowed", .urlUserAllowed)] as [(String, CharacterSet)] {
    out.append("\(name) \(has(cs, probe))")
  }
  var custom = CharacterSet(charactersIn: "abc")
  custom.insert(charactersIn: "x-z")
  custom.formUnion(CharacterSet(charactersIn: "0"...":"))
  out.append("custom \(has(custom, "abcdxyz-09:;"))")
  out.append("inverted \(has(custom.inverted, "abq0;"))")
  out.append("subtract \(has(CharacterSet.letters.subtracting(.lowercaseLetters), "aBé"))")
  out.append("isSuperset \(CharacterSet.alphanumerics.isSuperset(of: .decimalDigits)) \(CharacterSet.letters.isSuperset(of: .decimalDigits))")
  out.append("trim [\("  \thi there\n ".trimmingCharacters(in: .whitespacesAndNewlines))] [\("--a-b--".trimmingCharacters(in: CharacterSet(charactersIn: "-")))]")
  out.append("split \("a,b;;c".components(separatedBy: CharacterSet(charactersIn: ",;")))")
  out.append("range \("hello world".rangeOfCharacter(from: .whitespaces).map { "\("hello world".distance(from: "hello world".startIndex, to: $0.lowerBound))" } ?? "nil")")
  out.append("percent \("a b/c?d=é&f#g".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "nil") \("a b/c".addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "nil")")
  return out
}

let expected_isbehaviour: [String] = [
  "[] ranges [] count 0 true nil",
  "[3, 4, 5, 10, 20, 21, 22, 23, 24] ranges [\"3..<6\", \"10..<11\", \"20..<25\"] count 9",
  "true false true false true",
  "3 24 10 -1 10 10",
  "[3, 5, 10, 20, 23, 24] ranges [\"3..<4\", \"5..<6\", \"10..<11\", \"20..<21\", \"23..<25\"] count 6",
  "union [1, 3, 5, 7, 10, 20, 21, 23, 24] ranges [\"1..<2\", \"3..<4\", \"5..<6\", \"7..<8\", \"10..<11\", \"20..<22\", \"23..<25\"] count 9",
  "intersection [3, 5] ranges [\"3..<4\", \"5..<6\"] count 2",
  "symmetric [1, 7, 10, 20, 21, 23, 24] ranges [\"1..<2\", \"7..<8\", \"10..<11\", \"20..<22\", \"23..<25\"] count 7",
  "subtracting [10, 20, 23, 24] ranges [\"10..<11\", \"20..<21\", \"23..<25\"] count 4",
  "shift up [3, 5, 13, 23, 26, 27] ranges [\"3..<4\", \"5..<6\", \"13..<14\", \"23..<24\", \"26..<28\"] count 6",
  "shift down [3, 11, 21, 24, 25] ranges [\"3..<4\", \"11..<12\", \"21..<22\", \"24..<26\"] count 5",
  "filtered [10, 20, 24] ranges [\"10..<11\", \"20..<21\", \"24..<25\"] count 3",
  "count in 3 3",
  "subset true false false true",
  "description 6 indexes 0 indexes 1 indexes",
  "merge [0, 1, 2, 3, 4, 5, 6, 7] ranges [\"0..<8\"] count 8",
  "update [0, 1, 2, 3, 4, 5, 6, 7, 100] ranges [\"0..<8\", \"100..<101\"] count 9",
  "codable {\"indexes\":[{\"length\":1,\"location\":3},{\"length\":1,\"location\":5},{\"length\":1,\"location\":10},{\"length\":1,\"location\":20},{\"length\":2,\"location\":23}]} true",
  "decoded [2, 3, 4, 9]",
  "letters 110000000000110001",
  "alphanumerics 111100000000110001",
  "decimalDigits 001100000000000000",
  "whitespaces 000010010000000100",
  "whitespacesAndNewlines 000010011000000110",
  "newlines 000000001000000010",
  "punctuation 000001100111000000",
  "symbols 000000000000001000",
  "uppercase 010000000000000000",
  "lowercase 100000000000100000",
  "controls 000000011000000000",
  "nonBase 000000000000000001",
  "urlQueryAllowed 111101100111000000",
  "urlPathAllowed 111101100111000000",
  "urlHostAllowed 111101100111000000",
  "urlFragmentAllowed 111101100111000000",
  "urlUserAllowed 111101100111000000",
  "custom 111010111110",
  "inverted 00101",
  "subtract 010",
  "isSuperset true false",
  "trim [hi there] [a-b]",
  "split [\"a\", \"b\", \"\", \"c\"]",
  "range 5",
  "percent a%20b/c?d=%C3%A9&f%23g a%20b%2Fc",
]


@_silgen_name("swl_isbehaviour_all") public func isbehaviourAll() -> Int {
  let got = isbehaviourCases()
  if got.count != expected_isbehaviour.count {
    print("isbehaviour: \(got.count) cases, \(expected_isbehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_isbehaviour).enumerated() where g != e {
    print("isbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
