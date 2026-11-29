// URL path building and parts: appending(path:directoryHint:),\nappending(component(s):), appending(queryItems:), URL(filePath:...),\npercent-encoded and decoded paths, hosts, users, queries (expected from\nswift-foundation).
import Foundation

func umbehaviourCases() -> [String] {
  var out: [String] = []
  func s(_ u: URL) -> String { "\(u.absoluteString) [path \(u.path(percentEncoded: false)) | enc \(u.path(percentEncoded: true)) | last \(u.lastPathComponent) | ext \(u.pathExtension) | dir \(u.hasDirectoryPath)]" }
  let base = URL(string: "https://example.com/a/b")!
  out.append(s(base.appending(path: "c d")))
  out.append(s(base.appending(path: "c/d/")))
  out.append(s(base.appending(path: "x", directoryHint: .isDirectory)))
  out.append(s(base.appending(path: "x.txt", directoryHint: .notDirectory)))
  out.append(s(base.appending(path: "/abs")))
  out.append(s(base.appending(path: "é?#")))
  out.append(s(base.appending(component: "a/b c")))
  out.append(s(base.appending(components: "one", "two three")))
  out.append(s(base.appending(queryItems: [URLQueryItem(name: "q", value: "a b&c"), URLQueryItem(name: "flag", value: nil)])))
  let f = URL(filePath: "/tmp/some dir/file.tar.gz")
  out.append(s(f))
  out.append(s(URL(filePath: "/tmp/dir", directoryHint: .isDirectory)))
  out.append(s(URL(filePath: "rel/path", directoryHint: .notDirectory, relativeTo: URL(filePath: "/base/", directoryHint: .isDirectory))))
  out.append(s(f.deletingLastPathComponent()))
  out.append(s(f.deletingPathExtension()))
  out.append(s(f.appendingPathExtension("bak")))
  out.append(s(f.appendingPathComponent("x y", isDirectory: true)))
  out.append(s(URL(filePath: "/a/./b/../c").standardized))
  out.append(s(URL(filePath: "/").appending(path: "a")))
  let h = URL(string: "http://us%20er:p%40ss@ex%61mple.com:8080/p%20q?x=%20#f%20g")!
  out.append("\(h.host(percentEncoded: false) ?? "nil") \(h.host(percentEncoded: true) ?? "nil") \(h.user(percentEncoded: false) ?? "nil") \(h.password(percentEncoded: true) ?? "nil") \(h.query(percentEncoded: false) ?? "nil") \(h.fragment(percentEncoded: false) ?? "nil") \(h.port ?? -1)")
  out.append(h.pathComponents.joined(separator: "|"))
  out.append(URL(filePath: "/x/y/z/").pathComponents.joined(separator: "|"))
  return out
}

let expected_umbehaviour: [String] = [
  "https://example.com/a/b/c%20d [path /a/b/c d | enc /a/b/c%20d | last c d | ext  | dir false]",
  "https://example.com/a/b/c/d/ [path /a/b/c/d/ | enc /a/b/c/d/ | last d | ext  | dir true]",
  "https://example.com/a/b/x/ [path /a/b/x/ | enc /a/b/x/ | last x | ext  | dir true]",
  "https://example.com/a/b/x.txt [path /a/b/x.txt | enc /a/b/x.txt | last x.txt | ext txt | dir false]",
  "https://example.com/a/b/abs [path /a/b/abs | enc /a/b/abs | last abs | ext  | dir false]",
  "https://example.com/a/b/%C3%A9%3F%23 [path /a/b/é?# | enc /a/b/%C3%A9%3F%23 | last é?# | ext  | dir false]",
  "https://example.com/a/b/a%2Fb%20c [path /a/b/a/b c | enc /a/b/a%2Fb%20c | last a/b c | ext  | dir false]",
  "https://example.com/a/b/one/two%20three [path /a/b/one/two three | enc /a/b/one/two%20three | last two three | ext  | dir false]",
  "https://example.com/a/b?q=a%20b%26c&flag [path /a/b | enc /a/b | last b | ext  | dir false]",
  "file:///tmp/some%20dir/file.tar.gz [path /tmp/some dir/file.tar.gz | enc /tmp/some%20dir/file.tar.gz | last file.tar.gz | ext gz | dir false]",
  "file:///tmp/dir/ [path /tmp/dir/ | enc /tmp/dir/ | last dir | ext  | dir true]",
  "file:///base/rel/path [path /base/rel/path | enc /base/rel/path | last path | ext  | dir false]",
  "file:///tmp/some%20dir/ [path /tmp/some dir/ | enc /tmp/some%20dir/ | last some dir | ext  | dir true]",
  "file:///tmp/some%20dir/file.tar [path /tmp/some dir/file.tar | enc /tmp/some%20dir/file.tar | last file.tar | ext tar | dir false]",
  "file:///tmp/some%20dir/file.tar.gz.bak [path /tmp/some dir/file.tar.gz.bak | enc /tmp/some%20dir/file.tar.gz.bak | last file.tar.gz.bak | ext bak | dir false]",
  "file:///tmp/some%20dir/file.tar.gz/x%20y/ [path /tmp/some dir/file.tar.gz/x y/ | enc /tmp/some%20dir/file.tar.gz/x%20y/ | last x y | ext  | dir true]",
  "file:///a/c [path /a/c | enc /a/c | last c | ext  | dir false]",
  "file:///a [path /a | enc /a | last a | ext  | dir false]",
  "example.com ex%61mple.com us er p%40ss x=  f g 8080",
  "/|p q",
  "/|x|y|z",
]


@_silgen_name("swl_umbehaviour_all") public func umbehaviourAll() -> Int {
  let got = umbehaviourCases()
  if got.count != expected_umbehaviour.count {
    print("umbehaviour: \(got.count) cases, \(expected_umbehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_umbehaviour).enumerated() where g != e {
    print("umbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
