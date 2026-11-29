// String search and comparison differential test: trimming, contains (plain,
// case-insensitive, standard), compare with options, localized standard sorting,
// range(of:options:range:), replacingOccurrences, components, folding.
// Expected values from Swift 6.3 with swift-foundation. Left out: U+200B
// (whitespace on Linux only) and contains("") (which overload a test picks
// differs; the target app calls Foundation's).
import Foundation

func ssbOrder(_ r: ComparisonResult) -> String {
  switch r { case .orderedAscending: return "<"; case .orderedSame: return "="; case .orderedDescending: return ">" }
}
func ssbRange(_ s: String, _ r: Range<String.Index>?) -> String {
  guard let r = r else { return "nil" }
  return "\(s.distance(from: s.startIndex, to: r.lowerBound))+\(s.distance(from: r.lowerBound, to: r.upperBound))"
}

func ssbCases() -> [String] {
  var r: [String] = []
  // trimming
  for s in ["  hi  ", "\n\t x \r\n", "", "   ", "\u{00A0}nbsp\u{00A0}", "--a-b--", "\u{2003}em\u{3000}"] {
    r.append(s.trimmingCharacters(in: .whitespaces).debugDescription)
    r.append(s.trimmingCharacters(in: .whitespacesAndNewlines).debugDescription)
    r.append(s.trimmingCharacters(in: CharacterSet(charactersIn: "-")).debugDescription)
  }
  r.append("12abc34".trimmingCharacters(in: .decimalDigits))
  r.append("!?hello.,".trimmingCharacters(in: .punctuationCharacters))
  r.append("ABCdefGHI".trimmingCharacters(in: .uppercaseLetters))
  // contains and case-insensitive contains
  let hay = "Straße Café ÉCOLE file10.txt"
  for n in ["strasse", "STRASSE", "cafe", "Café", "école", "ecole", "File", "xyz", "e\u{301}"] {
    r.append("\(n): \(hay.contains(n)) \(hay.localizedCaseInsensitiveContains(n)) \(hay.localizedStandardContains(n))")
  }
  // compare
  let pairs = [("file2", "file10"), ("File2", "file10"), ("a", "B"), ("abc", "ABC"), ("é", "e"), ("résumé", "resume"),
               ("item 9", "item 10"), ("", "a"), ("a", "a"), ("Zebra", "apple"), ("x1y2", "x1y10"), ("ａ", "a"), ("10", "9"), ("1.5", "1.10")]
  for (a, b) in pairs {
    let opts: [(String, String.CompareOptions)] = [("lit", []), ("ci", .caseInsensitive), ("num", .numeric), ("di", .diacriticInsensitive),
                                                   ("wi", .widthInsensitive), ("ci+num", [.caseInsensitive, .numeric])]
    var line = "\(a)|\(b): std=\(ssbOrder(a.localizedStandardCompare(b))) cic=\(ssbOrder(a.caseInsensitiveCompare(b))) lcic=\(ssbOrder(a.localizedCaseInsensitiveCompare(b)))"
    for (name, o) in opts { line += " \(name)=\(ssbOrder(a.compare(b, options: o)))" }
    r.append(line)
  }
  let names = ["file10", "File2", "file1", "file 3", "Ábc", "abc", "_x", "10", "9", "a-b", "a b", "ab"]
  r.append(names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.joined(separator: ","))
  r.append(names.sorted { $0.caseInsensitiveCompare($1) == .orderedAscending }.joined(separator: ","))
  // range(of:options:range:)
  let text = "Hello hello HELLO héllo"
  for (n, o) in [("hello", String.CompareOptions()), ("hello", .caseInsensitive), ("hello", .backwards), ("hello", [.caseInsensitive, .backwards]),
                 ("Hello", .anchored), ("hello", .anchored), ("HELLO", [.anchored, .backwards]), ("hello", .diacriticInsensitive),
                 ("hello", [.caseInsensitive, .diacriticInsensitive, .backwards]), ("l+", .regularExpression), ("[A-Z]{5}", .regularExpression), ("", [])] {
    r.append("\(n) \(o.rawValue): \(ssbRange(text, text.range(of: n, options: o)))")
  }
  let mid = text.index(text.startIndex, offsetBy: 3)..<text.index(text.startIndex, offsetBy: 15)
  r.append(ssbRange(text, text.range(of: "hello", options: .caseInsensitive, range: mid)))
  r.append(ssbRange(text, text.range(of: "llo", options: [], range: mid)))
  r.append(ssbRange(text, text.rangeOfCharacter(from: .uppercaseLetters, options: .backwards)))
  // replacingOccurrences
  r.append(text.replacingOccurrences(of: "hello", with: "bye"))
  r.append(text.replacingOccurrences(of: "hello", with: "bye", options: .caseInsensitive))
  r.append(text.replacingOccurrences(of: "hello", with: "bye", options: [.caseInsensitive, .anchored]))
  r.append(text.replacingOccurrences(of: "hello", with: "bye", options: [.caseInsensitive, .diacriticInsensitive]))
  r.append(text.replacingOccurrences(of: "h(.)llo", with: "[$1]", options: .regularExpression))
  r.append(text.replacingOccurrences(of: "hello", with: "", options: .caseInsensitive, range: mid))
  r.append("a.b.c".replacingOccurrences(of: ".", with: "\\"))
  r.append("aaa".replacingOccurrences(of: "aa", with: "b"))
  r.append("".replacingOccurrences(of: "a", with: "b"))
  r.append("abc".replacingOccurrences(of: "", with: "x"))
  // components
  r.append("a,b,,c".components(separatedBy: ",").debugDescription)
  r.append("a, b;c  d".components(separatedBy: CharacterSet(charactersIn: ",; ")).debugDescription)
  r.append("line1\nline2\r\nline3".components(separatedBy: .newlines).debugDescription)
  r.append("::a::b::".components(separatedBy: "::").debugDescription)
  // folding
  for (s, o) in [("Résumé", String.CompareOptions.caseInsensitive), ("Résumé", .diacriticInsensitive), ("ＡＢＣ", .widthInsensitive),
                 ("Straße", .caseInsensitive), ("ﬁ", [.caseInsensitive, .diacriticInsensitive])] {
    r.append(s.folding(options: o, locale: nil))
  }
  r.append("100%25 done".removingPercentEncoding ?? "nil")
  r.append("bad%zz".removingPercentEncoding ?? "nil")
  return r
}

let expected_strbehaviour: [String] = [
  "\"hi\"",
  "\"hi\"",
  "\"  hi  \"",
  "\"\\n\\t x \\r\\n\"",
  "\"x\"",
  "\"\\n\\t x \\r\\n\"",
  "\"\"",
  "\"\"",
  "\"\"",
  "\"\"",
  "\"\"",
  "\"   \"",
  "\"nbsp\"",
  "\"nbsp\"",
  "\" nbsp \"",
  "\"--a-b--\"",
  "\"--a-b--\"",
  "\"a-b\"",
  "\"em\"",
  "\"em\"",
  "\" em　\"",
  "abc",
  "hello",
  "def",
  "strasse: false true true",
  "STRASSE: false true true",
  "cafe: false false true",
  "Café: true true true",
  "école: false true true",
  "ecole: false false true",
  "File: false true true",
  "xyz: false false false",
  "é: true true true",
  "file2|file10: std=< cic=> lcic=> lit=> ci=> num=< di=> wi=> ci+num=<",
  "File2|file10: std=< cic=> lcic=> lit=< ci=> num=< di=< wi=< ci+num=<",
  "a|B: std=< cic=< lcic=< lit=> ci=< num=> di=> wi=> ci+num=<",
  "abc|ABC: std=< cic== lcic== lit=> ci== num=> di=> wi=> ci+num==",
  "é|e: std=> cic=> lcic=> lit=> ci=> num=> di== wi=> ci+num=>",
  "résumé|resume: std=> cic=> lcic=> lit=> ci=> num=> di== wi=> ci+num=>",
  "item 9|item 10: std=< cic=> lcic=> lit=> ci=> num=< di=> wi=> ci+num=<",
  "|a: std=< cic=< lcic=< lit=< ci=< num=< di=< wi=< ci+num=<",
  "a|a: std== cic== lcic== lit== ci== num== di== wi== ci+num==",
  "Zebra|apple: std=> cic=> lcic=> lit=< ci=> num=< di=< wi=< ci+num=>",
  "x1y2|x1y10: std=< cic=> lcic=> lit=> ci=> num=< di=> wi=> ci+num=<",
  "ａ|a: std=> cic=> lcic== lit=> ci=> num=> di=> wi== ci+num=>",
  "10|9: std=> cic=< lcic=< lit=< ci=< num=> di=< wi=< ci+num=>",
  "1.5|1.10: std=< cic=> lcic=> lit=> ci=> num=< di=> wi=> ci+num=<",
  "_x,9,10,a b,a-b,ab,abc,Ábc,file 3,file1,File2,file10",
  "10,9,_x,a b,a-b,ab,abc,Ábc,file 3,file1,file10,File2",
  "hello 0: 6+5",
  "hello 1: 0+5",
  "hello 4: 6+5",
  "hello 5: 12+5",
  "Hello 8: 0+5",
  "hello 8: nil",
  "HELLO 12: nil",
  "hello 128: 6+5",
  "hello 133: 18+5",
  "l+ 1024: 2+2",
  "[A-Z]{5} 1024: 12+5",
  " 0: nil",
  "6+5",
  "8+3",
  "16+1",
  "Hello bye HELLO héllo",
  "bye bye bye héllo",
  "bye hello HELLO héllo",
  "bye bye bye bye",
  "Hello [e] HELLO [é]",
  "Hello  HELLO héllo",
  "a\\b\\c",
  "ba",
  "",
  "abc",
  "[\"a\", \"b\", \"\", \"c\"]",
  "[\"a\", \"\", \"b\", \"c\", \"\", \"d\"]",
  "[\"line1\", \"line2\", \"\", \"line3\"]",
  "[\"\", \"a\", \"b\", \"\"]",
  "résumé",
  "Resume",
  "ABC",
  "strasse",
  "fi",
  "100% done",
  "nil",
]


@_silgen_name("swl_strbehaviour_all") public func strbehaviourAll() -> Int {
  let got = ssbCases()
  if got.count != expected_strbehaviour.count {
    print("strbehaviour: \(got.count) cases, \(expected_strbehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_strbehaviour).enumerated() where g != e {
    print("strbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
