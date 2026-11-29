// Foundation's String helpers: capitalization (plain and localized), lines\nand line ranges, replacing a range, transforms, common prefixes,\ncomparison options, standard and localized search, regular-expression\nreplacement, folding and padding (expected from swift-foundation).
import Foundation

func sxbehaviourCases() -> [String] {
  var out: [String] = []
  let samples = ["hello world", "ÉCOLE élève", "straße", "İstanbul", "x-ray o'neil mcdonald", "ﬁne", "", "a\r\nb\nc\rd\u{2028}e"]
  for s in samples {
    out.append("\(s.debugDescription): cap \(s.capitalized.debugDescription) lcap \(s.localizedCapitalized.debugDescription) up \(s.uppercased().debugDescription) low \(s.lowercased(with: Locale(identifier: "en_US")).debugDescription)")
  }
  // lineRange / paragraphRange / enumerateLines
  let text = "one\ntwo\r\nthree\rfour"
  for off in [0, 4, 6, 9] {
    let i = text.index(text.startIndex, offsetBy: off)
    let r = text.lineRange(for: i..<i)
    out.append("line at \(off): \(String(text[r]).debugDescription)")
  }
  var lines: [String] = []
  text.enumerateLines { l, _ in lines.append(l) }
  out.append("lines \(lines)")
  // replacingCharacters(in:with:)
  let r = "hello".range(of: "ll")!
  out.append("replace \("hello".replacingCharacters(in: r, with: "LL"))")
  // transforms
  out.append("latin \("Привет".applyingTransform(.toLatin, reverse: false) ?? "nil")")
  out.append("strip \("Crème Brûlée".applyingTransform(.stripDiacritics, reverse: false) ?? "nil")")
  out.append("fullwidth \("ABC".applyingTransform(.fullwidthToHalfwidth, reverse: true) ?? "nil")")
  // common prefix, compare options
  out.append("prefix \("interstellar".commonPrefix(with: "internet")) \("Apple".commonPrefix(with: "apricot", options: .caseInsensitive))")
  out.append("compare \("a10".compare("a9", options: .numeric).rawValue) \("résumé".compare("resume", options: .diacriticInsensitive).rawValue) \("A".compare("a", options: .caseInsensitive).rawValue)")
  out.append("standard \(["file10", "File2", "file1", "fiLe20"].sorted { $0.localizedStandardCompare($1) == .orderedAscending })")
  out.append("contains \("Hello World".localizedStandardContains("world")) \("Résumé".localizedStandardContains("resume"))")
  out.append("range \(("Hello World".range(of: "WORLD", options: [.caseInsensitive, .backwards]).map { "Hello World".distance(from: "Hello World".startIndex, to: $0.lowerBound) }) ?? -1)")
  out.append("anchored \("abcabc".range(of: "abc", options: [.anchored, .backwards]).map { "abcabc".distance(from: "abcabc".startIndex, to: $0.lowerBound) } ?? -1)")
  out.append("regex \("a1b22c333".replacingOccurrences(of: "[0-9]+", with: "#", options: .regularExpression))")
  out.append("folding \("Ångström Straße".folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil))")
  out.append("padding \("abc".padding(toLength: 7, withPad: "xy", startingAt: 1)) \("abcdef".padding(toLength: 3, withPad: " ", startingAt: 0))")
  return out
}

let expected_sxbehaviour: [String] = [
  "\"hello world\": cap \"Hello World\" lcap \"Hello World\" up \"HELLO WORLD\" low \"hello world\"",
  "\"ÉCOLE élève\": cap \"École Élève\" lcap \"École Élève\" up \"ÉCOLE ÉLÈVE\" low \"école élève\"",
  "\"straße\": cap \"Straße\" lcap \"Straße\" up \"STRASSE\" low \"straße\"",
  "\"İstanbul\": cap \"İstanbul\" lcap \"İstanbul\" up \"İSTANBUL\" low \"i̇stanbul\"",
  "\"x-ray o\\\'neil mcdonald\": cap \"X-Ray O\\\'neil Mcdonald\" lcap \"X-Ray O\\\'neil Mcdonald\" up \"X-RAY O\\\'NEIL MCDONALD\" low \"x-ray o\\\'neil mcdonald\"",
  "\"ﬁne\": cap \"Fine\" lcap \"Fine\" up \"FINE\" low \"ﬁne\"",
  "\"\": cap \"\" lcap \"\" up \"\" low \"\"",
  "\"a\\r\\nb\\nc\\rd e\": cap \"A\\r\\nB\\nC\\rD E\" lcap \"A\\r\\nB\\nC\\rD E\" up \"A\\r\\nB\\nC\\rD E\" low \"a\\r\\nb\\nc\\rd e\"",
  "line at 0: \"one\\n\"",
  "line at 4: \"two\\r\\n\"",
  "line at 6: \"two\\r\\n\"",
  "line at 9: \"three\\r\"",
  "lines [\"one\", \"two\", \"three\", \"four\"]",
  "replace heLLo",
  "latin Privet",
  "strip Creme Brulee",
  "fullwidth ＡＢＣ",
  "prefix inter Ap",
  "compare 1 0 0",
  "standard [\"file1\", \"File2\", \"file10\", \"fiLe20\"]",
  "contains true true",
  "range 6",
  "anchored 3",
  "regex a#b#c#",
  "folding angstrom strasse",
  "padding abcyxyx abc",
]


@_silgen_name("swl_sxbehaviour_all") public func sxbehaviourAll() -> Int {
  let got = sxbehaviourCases()
  if got.count != expected_sxbehaviour.count {
    print("sxbehaviour: \(got.count) cases, \(expected_sxbehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_sxbehaviour).enumerated() where g != e {
    print("sxbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
