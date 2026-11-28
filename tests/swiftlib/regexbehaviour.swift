// Regex (pattern syntax: classes, anchors, quantifiers, lookahead,
// backreferences, named captures, Unicode properties, options; and
// RegexBuilder) against Swift 6.3's _StringProcessing on Linux (expected
// strings made by running the same cases there).
import _StringProcessing
import RegexBuilder

func regexCases() -> [String] {
  var out: [String] = []
  let cases: [(String, String)] = [
    (#"\d+"#, "a1 b22 c333"), (#"[a-z]+\d"#, "ab1 cd2 E3"), (#"^\w+"#, "hello world"), (#"\w+$"#, "hello world"),
    (#"colou?r"#, "color colour colr"), (#"a{2,3}"#, "a aa aaa aaaa"), (#"a{2,}?"#, "aaaa"), (#"<.+?>"#, "<a><b>"),
    (#"<.+>"#, "<a><b>"), (#"(\w)\1"#, "hello book"), (#"(?<y>\d{4})-(?<m>\d{2})"#, "on 2024-03 and 1999-12"),
    (#"(?i)HELLO"#, "say hello"), (#"\bcat\b"#, "cat concat cat."), (#"\Bcat"#, "cat concat"), (#"foo(?=bar)"#, "foobar foobaz"),
    (#"foo(?!bar)"#, "foobar foobaz"), (#"(?<=\$)\d+"#, "cost $42 or 7"), (#"(?<!\$)\b\d+"#, "cost $42 or 7"),
    (#"[^aeiou\s]+"#, "programming is fun"), (#"\s+"#, "a  b\t\nc"), (#"."#, "a\nb"), (#"(?s)a.b"#, "a\nb"),
    (#"(?m)^\w"#, "one\ntwo\nthree"), (#"x*"#, "abc"), (#"(a|ab)(c|bcd)"#, "abcd"), (#"[\p{L}]+"#, "héllo wörld 123"),
    (#"\p{Lu}"#, "Hello World"), (#"[[:digit:]]+"#, "x12y345"), (#"\u{1F600}|\d"#, "a😀1"), (#"(?:ab)+"#, "ababab ab"),
    (#"a++b"#, "aaab"), (#"(a)|(b)"#, "ab"), (#"\Qa.b\E"#, "a.b axb"), (#"[a-c&&b-d]"#, "abcd"), (#"\h+"#, "a \t b"),
    (#"é"#, "e\u{301} é"), (#"\X"#, "e\u{301}👍🏽"), (#"(?x) a \s b  # comment"#, "a b"), (#"\d(?:\.\d+)?"#, "1.25 3 4.5"),
  ]
  for (pattern, input) in cases {
    do {
      let re = try Regex(pattern)
      let ms = input.matches(of: re).map { m -> String in
        let caps = (1..<m.output.count).map { i in m.output[i].substring.map { String($0) } ?? "nil" }
        return caps.isEmpty ? String(m.0) : "\(m.0)\(caps)"
      }
      out.append("\(pattern) => \(ms)")
    } catch {
      out.append("\(pattern) => error")
    }
  }
  // case insensitive and anchors via options
  let insensitive = try! Regex("abc").ignoresCase()
  out.append("ignoresCase \("xABCy".contains(insensitive))")
  out.append("wholeMatch \(("2024".wholeMatch(of: try! Regex(#"\d+"#)) != nil)) \(("2024x".wholeMatch(of: try! Regex(#"\d+"#)) != nil))")
  out.append("prefixMatch \(String(describing: "abc123".prefixMatch(of: try! Regex(#"[a-z]+"#)).map { String($0.0) }))")
  out.append("replacing \("a1b22".replacing(try! Regex(#"\d+"#), with: "#"))")
  out.append("split \("a1b22c".split(separator: try! Regex(#"\d+"#)).map(String.init))")
  out.append("firstRange \(String(describing: "hello".firstRange(of: try! Regex("l+")).map { "hello".distance(from: "hello".startIndex, to: $0.lowerBound) }))")
  // builder
  let builder = Regex {
    Capture { OneOrMore(.word) }
    "@"
    Capture { OneOrMore(.word) }
    Optionally { "."; OneOrMore(.word) }
  }
  if let m = "mail me: bob@example.com".firstMatch(of: builder) { out.append("builder \(m.1) \(m.2) \(m.0)") }
  let numbers = Regex { Capture { OneOrMore(.digit) } transform: { Int($0)! } }
  out.append("transform \("x12y34".matches(of: numbers).map { $0.1 * 2 })")
  let choice = Regex { ChoiceOf { "cat"; "dog" }; ZeroOrMore(.whitespace); Repeat(.digit, count: 2) }
  out.append("choice \("dog 42 cat7 cat 99".matches(of: choice).map { String($0.0) })")
  let ref = Reference(Substring.self)
  let named = Regex { "key="; Capture(as: ref) { OneOrMore(.word) } }
  if let m = "key=value;".firstMatch(of: named) { out.append("reference \(m[ref])") }
  let anchored = Regex { Anchor.startOfSubject; OneOrMore(.digit); Anchor.endOfSubject }
  out.append("anchors \("123".contains(anchored)) \("12a".contains(anchored))")
  let lazy = Regex { "<"; OneOrMore(.any, .reluctant); ">" }
  out.append("reluctant \("<a><b>".matches(of: lazy).map { String($0.0) })")
  let cc = Regex { OneOrMore(CharacterClass.anyOf("aeiou")) }
  out.append("anyOf \("beautiful".matches(of: cc).map { String($0.0) })")
  let neg = Regex { OneOrMore(CharacterClass.digit.inverted) }
  out.append("inverted \("ab12cd".matches(of: neg).map { String($0.0) })")
  let lookahead = Regex { OneOrMore(.digit); Lookahead { "px" } }
  out.append("lookahead \("10px 20em 30px".matches(of: lookahead).map { String($0.0) })")
  return out
}

let expectedRegex: [String] = [
  "\\d+ => [\"1\", \"22\", \"333\"]",
  "[a-z]+\\d => [\"ab1\", \"cd2\"]",
  "^\\w+ => [\"hello\"]",
  "\\w+$ => [\"world\"]",
  "colou?r => [\"color\", \"colour\"]",
  "a{2,3} => [\"aa\", \"aaa\", \"aaa\"]",
  "a{2,}? => [\"aa\", \"aa\"]",
  "<.+?> => [\"<a>\", \"<b>\"]",
  "<.+> => [\"<a><b>\"]",
  "(\\w)\\1 => [\"ll[\\\"l\\\"]\", \"oo[\\\"o\\\"]\"]",
  "(?<y>\\d{4})-(?<m>\\d{2}) => [\"2024-03[\\\"2024\\\", \\\"03\\\"]\", \"1999-12[\\\"1999\\\", \\\"12\\\"]\"]",
  "(?i)HELLO => [\"hello\"]",
  "\\bcat\\b => [\"cat\", \"cat\"]",
  "\\Bcat => [\"cat\"]",
  "foo(?=bar) => [\"foo\"]",
  "foo(?!bar) => [\"foo\"]",
  "(?<=\\$)\\d+ => error",
  "(?<!\\$)\\b\\d+ => error",
  "[^aeiou\\s]+ => [\"pr\", \"gr\", \"mm\", \"ng\", \"s\", \"f\", \"n\"]",
  "\\s+ => [\"  \", \"\\t\\n\"]",
  ". => [\"a\", \"b\"]",
  "(?s)a.b => [\"a\\nb\"]",
  "(?m)^\\w => [\"o\", \"t\", \"t\"]",
  "x* => [\"\", \"\", \"\", \"\"]",
  "(a|ab)(c|bcd) => [\"abcd[\\\"a\\\", \\\"bcd\\\"]\"]",
  "[\\p{L}]+ => [\"héllo\", \"wörld\"]",
  "\\p{Lu} => [\"H\", \"W\"]",
  "[[:digit:]]+ => [\"12\", \"345\"]",
  "\\u{1F600}|\\d => [\"😀\", \"1\"]",
  "(?:ab)+ => [\"ababab\", \"ab\"]",
  "a++b => [\"aaab\"]",
  "(a)|(b) => [\"a[\\\"a\\\", \\\"nil\\\"]\", \"b[\\\"nil\\\", \\\"b\\\"]\"]",
  "\\Qa.b\\E => [\"a.b\"]",
  "[a-c&&b-d] => [\"b\", \"c\"]",
  "\\h+ => [\" \\t \"]",
  "é => [\"é\", \"é\"]",
  "\\X => [\"é\", \"👍🏽\"]",
  "(?x) a \\s b  # comment => [\"a b\"]",
  "\\d(?:\\.\\d+)? => [\"1.25\", \"3\", \"4.5\"]",
  "ignoresCase true",
  "wholeMatch true false",
  "prefixMatch Optional(\"abc\")",
  "replacing a#b#",
  "split [\"a\", \"b\", \"c\"]",
  "firstRange Optional(2)",
  "builder bob example bob@example.com",
  "transform [24, 68]",
  "choice [\"dog 42\", \"cat 99\"]",
  "reference value",
  "anchors true false",
  "reluctant [\"<a>\", \"<b>\"]",
  "anyOf [\"eau\", \"i\", \"u\"]",
  "inverted [\"ab\", \"cd\"]",
  "lookahead [\"10\", \"30\"]",
]

@_silgen_name("swl_regexbehaviour_all") public func regexAll() -> Int {
  let got = regexCases()
  if got.count != expectedRegex.count {
    print("regexbehaviour: \(got.count) cases, \(expectedRegex.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expectedRegex).enumerated() where g != e {
    print("regexbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
