// AttributedString(markdown:): inline syntax (strong, emphasis, code,
// strikethrough, links, autolinks, images, escapes, intraword underscores)
// in the inline-only modes, whitespace kept or collapsed; and the full
// syntax's blocks (headers, paragraphs, lists, quotes, code blocks) as
// presentation intents, their text run together (expected results are
// Foundation's documented behaviour).
import Foundation

func runs(_ s: AttributedString) -> String {
  return s.runs.map { r -> String in
    var tags: [String] = []
    if let i = r.inlinePresentationIntent {
      if i.contains(.stronglyEmphasized) { tags.append("strong") }
      if i.contains(.emphasized) { tags.append("em") }
      if i.contains(.code) { tags.append("code") }
      if i.contains(.strikethrough) { tags.append("strike") }
      if i.contains(.softBreak) { tags.append("soft") }
      if i.contains(.lineBreak) { tags.append("break") }
    }
    if let l = r.link { tags.append("link=\(l.absoluteString)") }
    if let u = r.imageURL { tags.append("image=\(u.absoluteString)") }
    if let p = r.presentationIntent { tags.append(p.components.map { "\($0.kind)#\($0.identity)" }.joined(separator: "<")) }
    return "\(String(s[r.range].characters))" + (tags.isEmpty ? "" : "[\(tags.joined(separator: ","))]")
  }.joined(separator: "|")
}

@_silgen_name("swl_markdown_all") public func markdownAll() -> Int {
  var bad = 0, n = 0
  func check(_ got: String, _ want: String) {
    if got != want { print("markdown \(n): \(got.debugDescription)\n       want \(want.debugDescription)"); bad += 1 }
    n += 1
  }
  let keep = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
  let collapse = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnly)
  func k(_ s: String) -> String { return runs(try! AttributedString(markdown: s, options: keep)) }
  check(k("**b** _i_ `c` ~~s~~"), "b[strong]| |i[em]| |c[code]| |s[strike]")
  check(k("***both*** and __strong__"), "both[strong,em]| and |strong[strong]")
  check(k("a **b _c_ d** e"), "a |b [strong]|c[strong,em]| d[strong]| e")
  check(k("[link](https://example.com/x) and <https://a.b>"), "link[link=https://example.com/x]| and |https://a.b[link=https://a.b]")
  check(k("![alt](https://e.com/i.png)"), "alt[image=https://e.com/i.png]")
  check(k("\\*not\\* emphasis"), "*not* emphasis")
  check(k("snake_case_name and `**raw**`"), "snake_case_name and |**raw**[code]")
  check(k("line\n\nkept"), "line\n\nkept")
  check(runs(try! AttributedString(markdown: "a\n\n  b   *c*", options: collapse)), "a b |c[em]")
  check(k("2 * 3 * 4"), "2 * 3 * 4")
  check(k("**[bold link](https://x.y)**"), "bold link[strong,link=https://x.y]")
  // full syntax: blocks with intents, their text run together
  check(runs(try! AttributedString(markdown: "# Title\n\nSome **text**.")),
        "Title[header 1#1]|Some [paragraph#2]|text[strong,paragraph#2]|.[paragraph#2]")
  check(runs(try! AttributedString(markdown: "- one\n- two")),
        "one[paragraph#3<listItem 1#2<unorderedList#1]|two[paragraph#5<listItem 2#4<unorderedList#1]")
  check(runs(try! AttributedString(markdown: "1. first\n2. second")),
        "first[paragraph#3<listItem 1#2<orderedList#1]|second[paragraph#5<listItem 2#4<orderedList#1]")
  check(runs(try! AttributedString(markdown: "> quoted")), "quoted[paragraph#2<blockQuote#1]")
  check(runs(try! AttributedString(markdown: "```swift\nlet x = 1\n```")), "let x = 1\n[codeBlock 'swift'#1]")
  check(runs(try! AttributedString(markdown: "soft\nbreak  \nhard")),
        "soft[paragraph#1]| [soft,paragraph#1]|break[paragraph#1]|\n[break,paragraph#1]|hard[paragraph#1]")
  check(String(try! AttributedString(markdown: "one\n\ntwo").characters), "onetwo")
  // a base URL resolves relative links
  let based = try! AttributedString(markdown: "[r](docs/a.html)", options: keep, baseURL: URL(string: "https://e.com/root/"))
  check(based.runs.first?.link?.absoluteString ?? "nil", "https://e.com/root/docs/a.html")
  check("\(try! AttributedString(markdown: Data("*d*".utf8)).runs.count)", "1")
  return bad
}
