// SortComparator types: String.StandardComparator, String.Comparator,
// ComparableComparator and KeyPathComparator (with optionals, chains and a
// comparator of its own); expected from the native toolchain.
import Foundation

struct CmpItem { var name: String; var size: Int?; var rank: Double }

func cmpbehaviourCases() -> [String] {
  var out: [String] = []
  // (ASCII only: without options, macOS compares decomposed characters, so "ä" sorts
  // before "b", where swift-foundation on Linux puts it after "z")
  let words = ["b", "A", "a10", "a2", "B", "a", "Z", "z", "file10", "file2", "File1", "", "e", "a01", "-x"]
  out.append("lexical: \(words.sorted(using: String.StandardComparator.lexical))")
  out.append("lexical reverse: \(words.sorted(using: String.StandardComparator(.lexical, order: .reverse)))")
  out.append("comparator numeric: \(words.sorted(using: String.Comparator(options: [.numeric])))")
  out.append("comparable: \([3, 1, 2, -5, 9].sorted(using: ComparableComparator<Int>())) \([3, 1, 2].sorted(using: ComparableComparator<Int>(order: .reverse)))")
  let items = [CmpItem(name: "b", size: 2, rank: 1.5), CmpItem(name: "a", size: nil, rank: 0.5), CmpItem(name: "c", size: 1, rank: 1.5),
               CmpItem(name: "A", size: 2, rank: -1)]
  out.append("keypath: \(items.sorted(using: KeyPathComparator(\CmpItem.rank)).map(\.name))")
  out.append("keypath optional: \(items.sorted(using: KeyPathComparator(\CmpItem.size)).map(\.name)) \(items.sorted(using: KeyPathComparator(\CmpItem.size, order: .reverse)).map(\.name))")
  out.append("keypath chain: \(items.sorted(using: [KeyPathComparator(\CmpItem.rank, order: .reverse), KeyPathComparator(\CmpItem.name)]).map(\.name))")
  out.append("keypath comparator: \(items.sorted(using: KeyPathComparator(\CmpItem.name, comparator: String.Comparator(options: [.numeric]))).map(\.name))")
  var mutable = items
  mutable.sort(using: KeyPathComparator(\CmpItem.name, comparator: String.StandardComparator.lexical, order: .reverse))
  out.append("sort in place: \(mutable.map(\.name))")
  out.append("compare: \(String.StandardComparator.lexical.compare("a", "B").rawValue) \(ComparableComparator<Int>().compare(2, 2).rawValue)")
  return out
}

let expected_cmpbehaviour: [String] = [
  "lexical: [\"\", \"-x\", \"A\", \"B\", \"File1\", \"Z\", \"a\", \"a01\", \"a10\", \"a2\", \"b\", \"e\", \"file10\", \"file2\", \"z\"]",
  "lexical reverse: [\"z\", \"file2\", \"file10\", \"e\", \"b\", \"a2\", \"a10\", \"a01\", \"a\", \"Z\", \"File1\", \"B\", \"A\", \"-x\", \"\"]",
  "comparator numeric: [\"\", \"-x\", \"A\", \"B\", \"File1\", \"Z\", \"a\", \"a01\", \"a2\", \"a10\", \"b\", \"e\", \"file2\", \"file10\", \"z\"]",
  "comparable: [-5, 1, 2, 3, 9] [3, 2, 1]",
  "keypath: [\"A\", \"a\", \"b\", \"c\"]",
  "keypath optional: [\"a\", \"c\", \"b\", \"A\"] [\"b\", \"A\", \"c\", \"a\"]",
  "keypath chain: [\"b\", \"c\", \"a\", \"A\"]",
  "keypath comparator: [\"A\", \"a\", \"b\", \"c\"]",
  "sort in place: [\"c\", \"b\", \"a\", \"A\"]",
  "compare: 1 0",
]


@_silgen_name("swl_cmpbehaviour_all") public func cmpbehaviourAll() -> Int {
  let got = cmpbehaviourCases()
  if got.count != expected_cmpbehaviour.count {
    print("cmpbehaviour: \(got.count) cases, \(expected_cmpbehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_cmpbehaviour).enumerated() where g != e {
    print("cmpbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
