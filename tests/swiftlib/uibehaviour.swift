// URL(string:) with characters a URL cannot hold: percent-encoded by\ndefault as on macOS 14 and later, refused with\nencodingInvalidCharacters: false (expected from swift-foundation).
import Foundation

func uibehaviourCases() -> [String] {
  var out: [String] = []
  func show(_ u: URL?) -> String {
    guard let u = u else { return "nil" }
    return "\(u.absoluteString) | host \(u.host ?? "nil") path \(u.path) query \(u.query ?? "nil") fragment \(u.fragment ?? "nil")"
  }
  for s in ["http://example.com/a b", "http://example.com/a%20b", "https://example.com/é/ü?q=ä b#frag ment",
            "http://exa mple.com/", "file:///tmp/a b.txt", "a b/c", "http://example.com/[x]", "http://example.com/?a=1&b=<x>",
            "http://example.com/%zz", "http://example.com/%", "ssh://user@host:22/path", "http://[::1]:8080/x",
            "mailto:someone@example.com", "http://example.com/\u{1F600}", "", " ", "http://example.com/a\tb",
            "http://example.com:99999/", "http://user:pa ss@example.com/"] {
    out.append("\(s.debugDescription) -> \(show(URL(string: s)))")
    out.append("  no-encode -> \(show(URL(string: s, encodingInvalidCharacters: false)))")
  }
  return out
}

let expected_uibehaviour: [String] = [
  "\"http://example.com/a b\" -> http://example.com/a%20b | host example.com path /a b query nil fragment nil",
  "  no-encode -> nil",
  "\"http://example.com/a%20b\" -> http://example.com/a%20b | host example.com path /a b query nil fragment nil",
  "  no-encode -> http://example.com/a%20b | host example.com path /a b query nil fragment nil",
  "\"https://example.com/é/ü?q=ä b#frag ment\" -> https://example.com/%C3%A9/%C3%BC?q=%C3%A4%20b#frag%20ment | host example.com path /é/ü query q=%C3%A4%20b fragment frag%20ment",
  "  no-encode -> nil",
  "\"http://exa mple.com/\" -> nil",
  "  no-encode -> nil",
  "\"file:///tmp/a b.txt\" -> file:///tmp/a%20b.txt | host nil path /tmp/a b.txt query nil fragment nil",
  "  no-encode -> nil",
  "\"a b/c\" -> a%20b/c | host nil path a b/c query nil fragment nil",
  "  no-encode -> nil",
  "\"http://example.com/[x]\" -> http://example.com/%5Bx%5D | host example.com path /[x] query nil fragment nil",
  "  no-encode -> nil",
  "\"http://example.com/?a=1&b=<x>\" -> http://example.com/?a=1&b=%3Cx%3E | host example.com path / query a=1&b=%3Cx%3E fragment nil",
  "  no-encode -> nil",
  "\"http://example.com/%zz\" -> http://example.com/%25zz | host example.com path /%zz query nil fragment nil",
  "  no-encode -> nil",
  "\"http://example.com/%\" -> http://example.com/%25 | host example.com path /% query nil fragment nil",
  "  no-encode -> nil",
  "\"ssh://user@host:22/path\" -> ssh://user@host:22/path | host host path /path query nil fragment nil",
  "  no-encode -> ssh://user@host:22/path | host host path /path query nil fragment nil",
  "\"http://[::1]:8080/x\" -> http://[::1]:8080/x | host ::1 path /x query nil fragment nil",
  "  no-encode -> http://[::1]:8080/x | host ::1 path /x query nil fragment nil",
  "\"mailto:someone@example.com\" -> mailto:someone@example.com | host nil path someone@example.com query nil fragment nil",
  "  no-encode -> mailto:someone@example.com | host nil path someone@example.com query nil fragment nil",
  "\"http://example.com/😀\" -> http://example.com/%F0%9F%98%80 | host example.com path /😀 query nil fragment nil",
  "  no-encode -> nil",
  "\"\" -> nil",
  "  no-encode -> nil",
  "\" \" -> %20 | host nil path   query nil fragment nil",
  "  no-encode -> nil",
  "\"http://example.com/a\\tb\" -> http://example.com/a%09b | host example.com path /a\tb query nil fragment nil",
  "  no-encode -> nil",
  "\"http://example.com:99999/\" -> http://example.com:99999/ | host example.com path / query nil fragment nil",
  "  no-encode -> http://example.com:99999/ | host example.com path / query nil fragment nil",
  "\"http://user:pa ss@example.com/\" -> http://user:pa%20ss@example.com/ | host example.com path / query nil fragment nil",
  "  no-encode -> nil",
]


@_silgen_name("swl_uibehaviour_all") public func uibehaviourAll() -> Int {
  let got = uibehaviourCases()
  if got.count != expected_uibehaviour.count {
    print("uibehaviour: \(got.count) cases, \(expected_uibehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_uibehaviour).enumerated() where g != e {
    print("uibehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
