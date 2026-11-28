// NSRegularExpression: matching with options, capture and named groups,
// lookaround, Unicode, replacement templates, escaping, counting and
// enumeration, and String's .regularExpression searches, against
// swift-foundation (ICU) on Linux (expected strings made by running the same
// cases there).
import Foundation

func nsRegexCases() -> [String] {
  var out: [String] = []
  func add(_ s: String) { out.append(s) }
  func ranges(_ s: String, _ m: NSTextCheckingResult) -> String {
    (0..<m.numberOfRanges).map { i in
      let r = m.range(at: i)
      return r.location == NSNotFound ? "-" : "\(r.location),\(r.length):\((s as NSString).substring(with: r))"
    }.joined(separator: " ")
  }
  func all(_ p: String, _ s: String, _ o: NSRegularExpression.Options = []) -> String {
    do {
      let re = try NSRegularExpression(pattern: p, options: o)
      let ms = re.matches(in: s, range: NSRange(location: 0, length: (s as NSString).length))
      return "\(ms.count) " + ms.map { "[\(ranges(s, $0))]" }.joined()
    } catch { return "error \((error as NSError).code)" }
  }
  add(all("a+", "caaab aa a"))
  add(all("(\\d+)-(\\d+)", "10-20, 3-4"))
  add(all("(a)|(b)", "ab"))
  add(all("^\\w+$", "one\ntwo", .anchorsMatchLines))
  add(all("^\\w+$", "one\ntwo"))
  add(all("ABC", "abc AbC", .caseInsensitive))
  add(all("a.c", "a\nc abc", .dotMatchesLineSeparators))
  add(all("a b # comment\n c", "abc", .allowCommentsAndWhitespace))
  add(all("a.b", "a.b axb", .ignoreMetacharacters))
  add(all("(?<year>\\d{4})-(?<mon>\\d\\d)", "2024-05 1999-12"))
  add(all("\\bcat\\b", "cat concat cat."))
  add(all("x*", "axxb"))
  add(all("(?i)straße", "STRASSE straße"))
  add(all("[\\p{L}]+", "héllo 世界 123"))
  add(all("é", "e\u{301} é"))
  add(all("😀+", "a😀😀b"))
  add(all("(", "x"))
  add(all("a{2,}?", "aaaa"))
  add(all("(?=foo)f", "foobar fob"))
  add(all("(?<!x)y", "xy ay"))
  add(all("(a)(b)?(c)", "ac abc"))
  add(all("\\d", "٣4"))
  // named groups and rangeWithName
  if let re = try? NSRegularExpression(pattern: "(?<key>\\w+)=(?<val>\\w*)"), let m = re.firstMatch(in: "a=1 b=", range: NSRange(location: 0, length: 6)) {
    add("named \(m.range(withName: "key")) \(m.range(withName: "val")) \(re.numberOfCaptureGroups) \(re.pattern) \(re.options.rawValue)")
  }
  // replacement and templates
  let re = try! NSRegularExpression(pattern: "(\\w+)@(\\w+)")
  let s = "x@y and foo@bar"
  add(re.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: "$2 at $1 [\\$0=$0]"))
  add(re.stringByReplacingMatches(in: s, options: .anchored, range: NSRange(location: 0, length: 3), withTemplate: "<$0>"))
  let ms = NSMutableString(string: "aaa bbb aaa")
  let n = try! NSRegularExpression(pattern: "a+").replaceMatches(in: ms, range: NSRange(location: 0, length: ms.length), withTemplate: "[$0]")
  add("replaced \(n) \(ms)")
  add("\(NSRegularExpression.escapedPattern(for: "a.b*c")) \(NSRegularExpression.escapedTemplate(for: "$1\\x"))")
  // counting, first match, range of first match, enumerate with flags
  let re2 = try! NSRegularExpression(pattern: "o")
  let t = "foo boo"
  add("count \(re2.numberOfMatches(in: t, range: NSRange(location: 0, length: 7))) first \(re2.rangeOfFirstMatch(in: t, range: NSRange(location: 3, length: 4))) none \(re2.rangeOfFirstMatch(in: "xyz", range: NSRange(location: 0, length: 3)).location == NSNotFound)")
  var seen: [String] = []
  re2.enumerateMatches(in: t, options: [], range: NSRange(location: 0, length: 7)) { m, flags, stop in
    seen.append("\(m!.range.location)")
    if seen.count == 3 { stop.pointee = true }
  }
  add("enumerate \(seen)")
  add(all("o", "foo", []) + " anchored " + "\((try! NSRegularExpression(pattern: "f")).matches(in: "ffo", options: .anchored, range: NSRange(location: 1, length: 2)).count)")
  // String APIs with .regularExpression
  let text = "Order 66 shipped on 2024-01-05"
  add("\(text.range(of: "\\d{4}-\\d\\d-\\d\\d", options: .regularExpression).map { String(text[$0]) } ?? "-") \(text.replacingOccurrences(of: "\\d", with: "#", options: .regularExpression)) \(text.range(of: "^order", options: [.regularExpression, .caseInsensitive]) != nil)")
  add(text.replacingOccurrences(of: "(\\w+) (\\d+)", with: "$2 $1", options: .regularExpression))
  return out
}

let expected_nsrebehaviour: [String] = [
  "3 [1,3:aaa][6,2:aa][9,1:a]",
  "2 [0,5:10-20 0,2:10 3,2:20][7,3:3-4 7,1:3 9,1:4]",
  "2 [0,1:a 0,1:a -][1,1:b - 1,1:b]",
  "2 [0,3:one][4,3:two]",
  "0 ",
  "2 [0,3:abc][4,3:AbC]",
  "2 [0,3:a\nc][4,3:abc]",
  "1 [0,3:abc]",
  "1 [0,3:a.b]",
  "2 [0,7:2024-05 0,4:2024 5,2:05][8,7:1999-12 8,4:1999 13,2:12]",
  "2 [0,3:cat][11,3:cat]",
  "4 [0,0:][1,2:xx][3,0:][4,0:]",
  "2 [0,7:STRASSE][8,6:straße]",
  "2 [0,5:héllo][6,2:世界]",
  "1 [3,1:é]",
  "1 [1,4:😀😀]",
  "error 2048",
  "2 [0,2:aa][2,2:aa]",
  "1 [0,1:f]",
  "1 [4,1:y]",
  "2 [0,2:ac 0,1:a - 1,1:c][3,3:abc 3,1:a 4,1:b 5,1:c]",
  "2 [0,1:٣][1,1:4]",
  "named {0, 1} {2, 1} 2 (?<key>\\w+)=(?<val>\\w*) 0",
  "y at x [$0=x@y] and bar at foo [$0=foo@bar]",
  "<x@y> and foo@bar",
  "replaced 2 [aaa] bbb [aaa]",
  "a\\.b\\*c \\$1\\\\x",
  "count 4 first {5, 1} none true",
  "enumerate [\"1\", \"2\", \"5\"]",
  "2 [1,1:o][2,1:o] anchored 1",
  "2024-01-05 Order ## shipped on ####-##-## true",
  "66 Order shipped 2024 on-01-05",
]


@_silgen_name("swl_nsrebehaviour_all") public func nsrebehaviourAll() -> Int {
  let got = nsRegexCases()
  if got.count != expected_nsrebehaviour.count {
    print("nsrebehaviour: \(got.count) cases, \(expected_nsrebehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_nsrebehaviour).enumerated() where g != e {
    print("nsrebehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
