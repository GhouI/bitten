// URL path differential test: file and web URLs, appending (with directory hints,
// spaces, leading slashes), path extensions, deleting components, standardizing,
// path components, equality. Expected values from Swift 6.3 with swift-foundation.
import Foundation

enum UpbError: Error { case first, second(Int) }
struct UpbLocalized: LocalizedError {
  var errorDescription: String? { return "Something failed" }
  var failureReason: String? { return "Because" }
  var recoverySuggestion: String? { return "Try again" }
}
struct UpbPlain: Error {}
enum UpbCode: Int, Error { case a = 3, b = 7 }

func upbDescribe(_ u: URL) -> String {
  return "abs=\(u.absoluteString) path=\(u.path) pathEnc=\(u.path(percentEncoded: true)) last=\(u.lastPathComponent) ext=\(u.pathExtension) file=\(u.isFileURL) scheme=\(u.scheme ?? "nil") host=\(u.host ?? "nil") comps=\(u.pathComponents)"
}

func upbCases() -> [String] {
  var r: [String] = []
  let bases = [URL(fileURLWithPath: "/tmp/dir"), URL(fileURLWithPath: "/tmp/dir/"), URL(fileURLWithPath: "/tmp/dir", isDirectory: true),
               URL(fileURLWithPath: "/"), URL(string: "https://example.com/a/b")!, URL(string: "https://example.com")!,
               URL(string: "file:///tmp/a%20b/c.txt")!, URL(fileURLWithPath: "/tmp/with space/f.tar.gz")]
  for b in bases {
    r.append(upbDescribe(b))
    r.append(upbDescribe(b.appending(path: "x/y.json")))
    r.append(upbDescribe(b.appending(path: "dir", directoryHint: .isDirectory)))
    r.append(upbDescribe(b.appending(path: "name with space")))
    r.append(upbDescribe(b.appending(path: "/lead")))
    r.append(upbDescribe(b.appendingPathComponent("comp")))
    r.append(upbDescribe(b.appendingPathComponent("sub", isDirectory: true)))
    r.append(upbDescribe(b.appendingPathExtension("bak")))
    r.append(upbDescribe(b.deletingLastPathComponent()))
    r.append(upbDescribe(b.deletingPathExtension()))
  }
  for p in ["/tmp/a/../b/./c", "/tmp//double//slash/", "/a/b/..", "/../x", "/tmp/dir/."] {
    let u = URL(fileURLWithPath: p)
    r.append(upbDescribe(u))
    r.append(upbDescribe(u.standardizedFileURL))
    r.append(upbDescribe(u.standardized))
  }
  r.append(upbDescribe(URL(filePath: "/tmp/x", directoryHint: .isDirectory)))
  r.append(upbDescribe(URL(filePath: "/tmp/x/", directoryHint: .notDirectory)))
  r.append(upbDescribe(URL(filePath: "/tmp/f.txt")))
  r.append("\(URL(fileURLWithPath: "/a/b") == URL(fileURLWithPath: "/a/b")) \(URL(fileURLWithPath: "/a/b") == URL(fileURLWithPath: "/a/b/")) \(URL(string: "https://x.com/a")! == URL(string: "https://x.com/a")!)")
  return r
}

let expected_urlpbehaviour: [String] = [
  "abs=file:///tmp/dir path=/tmp/dir pathEnc=/tmp/dir last=dir ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"dir\"]",
  "abs=file:///tmp/dir/x/y.json path=/tmp/dir/x/y.json pathEnc=/tmp/dir/x/y.json last=y.json ext=json file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"dir\", \"x\", \"y.json\"]",
  "abs=file:///tmp/dir/dir/ path=/tmp/dir/dir pathEnc=/tmp/dir/dir/ last=dir ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"dir\", \"dir\"]",
  "abs=file:///tmp/dir/name%20with%20space path=/tmp/dir/name with space pathEnc=/tmp/dir/name%20with%20space last=name with space ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"dir\", \"name with space\"]",
  "abs=file:///tmp/dir/lead path=/tmp/dir/lead pathEnc=/tmp/dir/lead last=lead ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"dir\", \"lead\"]",
  "abs=file:///tmp/dir/comp path=/tmp/dir/comp pathEnc=/tmp/dir/comp last=comp ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"dir\", \"comp\"]",
  "abs=file:///tmp/dir/sub/ path=/tmp/dir/sub pathEnc=/tmp/dir/sub/ last=sub ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"dir\", \"sub\"]",
  "abs=file:///tmp/dir.bak path=/tmp/dir.bak pathEnc=/tmp/dir.bak last=dir.bak ext=bak file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"dir.bak\"]",
  "abs=file:///tmp/ path=/tmp pathEnc=/tmp/ last=tmp ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\"]",
  "abs=file:///tmp/dir path=/tmp/dir pathEnc=/tmp/dir last=dir ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"dir\"]",
  "abs=file:///tmp/dir/ path=/tmp/dir pathEnc=/tmp/dir/ last=dir ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"dir\"]",
  "abs=file:///tmp/dir/x/y.json path=/tmp/dir/x/y.json pathEnc=/tmp/dir/x/y.json last=y.json ext=json file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"dir\", \"x\", \"y.json\"]",
  "abs=file:///tmp/dir/dir/ path=/tmp/dir/dir pathEnc=/tmp/dir/dir/ last=dir ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"dir\", \"dir\"]",
  "abs=file:///tmp/dir/name%20with%20space path=/tmp/dir/name with space pathEnc=/tmp/dir/name%20with%20space last=name with space ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"dir\", \"name with space\"]",
  "abs=file:///tmp/dir/lead path=/tmp/dir/lead pathEnc=/tmp/dir/lead last=lead ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"dir\", \"lead\"]",
  "abs=file:///tmp/dir/comp path=/tmp/dir/comp pathEnc=/tmp/dir/comp last=comp ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"dir\", \"comp\"]",
  "abs=file:///tmp/dir/sub/ path=/tmp/dir/sub pathEnc=/tmp/dir/sub/ last=sub ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"dir\", \"sub\"]",
  "abs=file:///tmp/dir.bak/ path=/tmp/dir.bak pathEnc=/tmp/dir.bak/ last=dir.bak ext=bak file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"dir.bak\"]",
  "abs=file:///tmp/ path=/tmp pathEnc=/tmp/ last=tmp ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\"]",
  "abs=file:///tmp/dir/ path=/tmp/dir pathEnc=/tmp/dir/ last=dir ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"dir\"]",
  "abs=file:///tmp/dir/ path=/tmp/dir pathEnc=/tmp/dir/ last=dir ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"dir\"]",
  "abs=file:///tmp/dir/x/y.json path=/tmp/dir/x/y.json pathEnc=/tmp/dir/x/y.json last=y.json ext=json file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"dir\", \"x\", \"y.json\"]",
  "abs=file:///tmp/dir/dir/ path=/tmp/dir/dir pathEnc=/tmp/dir/dir/ last=dir ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"dir\", \"dir\"]",
  "abs=file:///tmp/dir/name%20with%20space path=/tmp/dir/name with space pathEnc=/tmp/dir/name%20with%20space last=name with space ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"dir\", \"name with space\"]",
  "abs=file:///tmp/dir/lead path=/tmp/dir/lead pathEnc=/tmp/dir/lead last=lead ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"dir\", \"lead\"]",
  "abs=file:///tmp/dir/comp path=/tmp/dir/comp pathEnc=/tmp/dir/comp last=comp ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"dir\", \"comp\"]",
  "abs=file:///tmp/dir/sub/ path=/tmp/dir/sub pathEnc=/tmp/dir/sub/ last=sub ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"dir\", \"sub\"]",
  "abs=file:///tmp/dir.bak/ path=/tmp/dir.bak pathEnc=/tmp/dir.bak/ last=dir.bak ext=bak file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"dir.bak\"]",
  "abs=file:///tmp/ path=/tmp pathEnc=/tmp/ last=tmp ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\"]",
  "abs=file:///tmp/dir/ path=/tmp/dir pathEnc=/tmp/dir/ last=dir ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"dir\"]",
  "abs=file:/// path=/ pathEnc=/ last=/ ext= file=true scheme=file host=nil comps=[\"/\"]",
  "abs=file:///x/y.json path=/x/y.json pathEnc=/x/y.json last=y.json ext=json file=true scheme=file host=nil comps=[\"/\", \"x\", \"y.json\"]",
  "abs=file:///dir/ path=/dir pathEnc=/dir/ last=dir ext= file=true scheme=file host=nil comps=[\"/\", \"dir\"]",
  "abs=file:///name%20with%20space path=/name with space pathEnc=/name%20with%20space last=name with space ext= file=true scheme=file host=nil comps=[\"/\", \"name with space\"]",
  "abs=file:///lead path=/lead pathEnc=/lead last=lead ext= file=true scheme=file host=nil comps=[\"/\", \"lead\"]",
  "abs=file:///comp path=/comp pathEnc=/comp last=comp ext= file=true scheme=file host=nil comps=[\"/\", \"comp\"]",
  "abs=file:///sub/ path=/sub pathEnc=/sub/ last=sub ext= file=true scheme=file host=nil comps=[\"/\", \"sub\"]",
  "abs=file:///.bak path=/.bak pathEnc=/.bak last=.bak ext= file=true scheme=file host=nil comps=[\"/\", \".bak\"]",
  "abs=file:/// path=/ pathEnc=/ last=/ ext= file=true scheme=file host=nil comps=[\"/\"]",
  "abs=file:/// path=/ pathEnc=/ last=/ ext= file=true scheme=file host=nil comps=[\"/\"]",
  "abs=https://example.com/a/b path=/a/b pathEnc=/a/b last=b ext= file=false scheme=https host=example.com comps=[\"/\", \"a\", \"b\"]",
  "abs=https://example.com/a/b/x/y.json path=/a/b/x/y.json pathEnc=/a/b/x/y.json last=y.json ext=json file=false scheme=https host=example.com comps=[\"/\", \"a\", \"b\", \"x\", \"y.json\"]",
  "abs=https://example.com/a/b/dir/ path=/a/b/dir pathEnc=/a/b/dir/ last=dir ext= file=false scheme=https host=example.com comps=[\"/\", \"a\", \"b\", \"dir\"]",
  "abs=https://example.com/a/b/name%20with%20space path=/a/b/name with space pathEnc=/a/b/name%20with%20space last=name with space ext= file=false scheme=https host=example.com comps=[\"/\", \"a\", \"b\", \"name with space\"]",
  "abs=https://example.com/a/b/lead path=/a/b/lead pathEnc=/a/b/lead last=lead ext= file=false scheme=https host=example.com comps=[\"/\", \"a\", \"b\", \"lead\"]",
  "abs=https://example.com/a/b/comp path=/a/b/comp pathEnc=/a/b/comp last=comp ext= file=false scheme=https host=example.com comps=[\"/\", \"a\", \"b\", \"comp\"]",
  "abs=https://example.com/a/b/sub/ path=/a/b/sub pathEnc=/a/b/sub/ last=sub ext= file=false scheme=https host=example.com comps=[\"/\", \"a\", \"b\", \"sub\"]",
  "abs=https://example.com/a/b.bak path=/a/b.bak pathEnc=/a/b.bak last=b.bak ext=bak file=false scheme=https host=example.com comps=[\"/\", \"a\", \"b.bak\"]",
  "abs=https://example.com/a/ path=/a pathEnc=/a/ last=a ext= file=false scheme=https host=example.com comps=[\"/\", \"a\"]",
  "abs=https://example.com/a/b path=/a/b pathEnc=/a/b last=b ext= file=false scheme=https host=example.com comps=[\"/\", \"a\", \"b\"]",
  "abs=https://example.com path= pathEnc= last= ext= file=false scheme=https host=example.com comps=[]",
  "abs=https://example.com/x/y.json path=/x/y.json pathEnc=/x/y.json last=y.json ext=json file=false scheme=https host=example.com comps=[\"/\", \"x\", \"y.json\"]",
  "abs=https://example.com/dir/ path=/dir pathEnc=/dir/ last=dir ext= file=false scheme=https host=example.com comps=[\"/\", \"dir\"]",
  "abs=https://example.com/name%20with%20space path=/name with space pathEnc=/name%20with%20space last=name with space ext= file=false scheme=https host=example.com comps=[\"/\", \"name with space\"]",
  "abs=https://example.com/lead path=/lead pathEnc=/lead last=lead ext= file=false scheme=https host=example.com comps=[\"/\", \"lead\"]",
  "abs=https://example.com/comp path=/comp pathEnc=/comp last=comp ext= file=false scheme=https host=example.com comps=[\"/\", \"comp\"]",
  "abs=https://example.com/sub/ path=/sub pathEnc=/sub/ last=sub ext= file=false scheme=https host=example.com comps=[\"/\", \"sub\"]",
  "abs=https://example.com path= pathEnc= last= ext= file=false scheme=https host=example.com comps=[]",
  "abs=https://example.com path= pathEnc= last= ext= file=false scheme=https host=example.com comps=[]",
  "abs=https://example.com path= pathEnc= last= ext= file=false scheme=https host=example.com comps=[]",
  "abs=file:///tmp/a%20b/c.txt path=/tmp/a b/c.txt pathEnc=/tmp/a%20b/c.txt last=c.txt ext=txt file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"a b\", \"c.txt\"]",
  "abs=file:///tmp/a%20b/c.txt/x/y.json path=/tmp/a b/c.txt/x/y.json pathEnc=/tmp/a%20b/c.txt/x/y.json last=y.json ext=json file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"a b\", \"c.txt\", \"x\", \"y.json\"]",
  "abs=file:///tmp/a%20b/c.txt/dir/ path=/tmp/a b/c.txt/dir pathEnc=/tmp/a%20b/c.txt/dir/ last=dir ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"a b\", \"c.txt\", \"dir\"]",
  "abs=file:///tmp/a%20b/c.txt/name%20with%20space path=/tmp/a b/c.txt/name with space pathEnc=/tmp/a%20b/c.txt/name%20with%20space last=name with space ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"a b\", \"c.txt\", \"name with space\"]",
  "abs=file:///tmp/a%20b/c.txt/lead path=/tmp/a b/c.txt/lead pathEnc=/tmp/a%20b/c.txt/lead last=lead ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"a b\", \"c.txt\", \"lead\"]",
  "abs=file:///tmp/a%20b/c.txt/comp path=/tmp/a b/c.txt/comp pathEnc=/tmp/a%20b/c.txt/comp last=comp ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"a b\", \"c.txt\", \"comp\"]",
  "abs=file:///tmp/a%20b/c.txt/sub/ path=/tmp/a b/c.txt/sub pathEnc=/tmp/a%20b/c.txt/sub/ last=sub ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"a b\", \"c.txt\", \"sub\"]",
  "abs=file:///tmp/a%20b/c.txt.bak path=/tmp/a b/c.txt.bak pathEnc=/tmp/a%20b/c.txt.bak last=c.txt.bak ext=bak file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"a b\", \"c.txt.bak\"]",
  "abs=file:///tmp/a%20b/ path=/tmp/a b pathEnc=/tmp/a%20b/ last=a b ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"a b\"]",
  "abs=file:///tmp/a%20b/c path=/tmp/a b/c pathEnc=/tmp/a%20b/c last=c ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"a b\", \"c\"]",
  "abs=file:///tmp/with%20space/f.tar.gz path=/tmp/with space/f.tar.gz pathEnc=/tmp/with%20space/f.tar.gz last=f.tar.gz ext=gz file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"with space\", \"f.tar.gz\"]",
  "abs=file:///tmp/with%20space/f.tar.gz/x/y.json path=/tmp/with space/f.tar.gz/x/y.json pathEnc=/tmp/with%20space/f.tar.gz/x/y.json last=y.json ext=json file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"with space\", \"f.tar.gz\", \"x\", \"y.json\"]",
  "abs=file:///tmp/with%20space/f.tar.gz/dir/ path=/tmp/with space/f.tar.gz/dir pathEnc=/tmp/with%20space/f.tar.gz/dir/ last=dir ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"with space\", \"f.tar.gz\", \"dir\"]",
  "abs=file:///tmp/with%20space/f.tar.gz/name%20with%20space path=/tmp/with space/f.tar.gz/name with space pathEnc=/tmp/with%20space/f.tar.gz/name%20with%20space last=name with space ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"with space\", \"f.tar.gz\", \"name with space\"]",
  "abs=file:///tmp/with%20space/f.tar.gz/lead path=/tmp/with space/f.tar.gz/lead pathEnc=/tmp/with%20space/f.tar.gz/lead last=lead ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"with space\", \"f.tar.gz\", \"lead\"]",
  "abs=file:///tmp/with%20space/f.tar.gz/comp path=/tmp/with space/f.tar.gz/comp pathEnc=/tmp/with%20space/f.tar.gz/comp last=comp ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"with space\", \"f.tar.gz\", \"comp\"]",
  "abs=file:///tmp/with%20space/f.tar.gz/sub/ path=/tmp/with space/f.tar.gz/sub pathEnc=/tmp/with%20space/f.tar.gz/sub/ last=sub ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"with space\", \"f.tar.gz\", \"sub\"]",
  "abs=file:///tmp/with%20space/f.tar.gz.bak path=/tmp/with space/f.tar.gz.bak pathEnc=/tmp/with%20space/f.tar.gz.bak last=f.tar.gz.bak ext=bak file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"with space\", \"f.tar.gz.bak\"]",
  "abs=file:///tmp/with%20space/ path=/tmp/with space pathEnc=/tmp/with%20space/ last=with space ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"with space\"]",
  "abs=file:///tmp/with%20space/f.tar path=/tmp/with space/f.tar pathEnc=/tmp/with%20space/f.tar last=f.tar ext=tar file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"with space\", \"f.tar\"]",
  "abs=file:///tmp/a/../b/./c path=/tmp/a/../b/./c pathEnc=/tmp/a/../b/./c last=c ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"a\", \"..\", \"b\", \".\", \"c\"]",
  "abs=file:///tmp/b/c path=/tmp/b/c pathEnc=/tmp/b/c last=c ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"b\", \"c\"]",
  "abs=file:///tmp/b/c path=/tmp/b/c pathEnc=/tmp/b/c last=c ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"b\", \"c\"]",
  "abs=file:///tmp//double//slash/ path=/tmp//double//slash pathEnc=/tmp//double//slash/ last=slash ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"double\", \"slash\"]",
  "abs=file:///tmp/double/slash/ path=/tmp/double/slash pathEnc=/tmp/double/slash/ last=slash ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"double\", \"slash\"]",
  "abs=file:///tmp//double//slash/ path=/tmp//double//slash pathEnc=/tmp//double//slash/ last=slash ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"double\", \"slash\"]",
  "abs=file:///a/b/.. path=/a/b/.. pathEnc=/a/b/.. last=.. ext= file=true scheme=file host=nil comps=[\"/\", \"a\", \"b\", \"..\"]",
  "abs=file:///a/ path=/a pathEnc=/a/ last=a ext= file=true scheme=file host=nil comps=[\"/\", \"a\"]",
  "abs=file:///a/ path=/a pathEnc=/a/ last=a ext= file=true scheme=file host=nil comps=[\"/\", \"a\"]",
  "abs=file:///../x path=/../x pathEnc=/../x last=x ext= file=true scheme=file host=nil comps=[\"/\", \"..\", \"x\"]",
  "abs=file:///x path=/x pathEnc=/x last=x ext= file=true scheme=file host=nil comps=[\"/\", \"x\"]",
  "abs=file:///x path=/x pathEnc=/x last=x ext= file=true scheme=file host=nil comps=[\"/\", \"x\"]",
  "abs=file:///tmp/dir/. path=/tmp/dir/. pathEnc=/tmp/dir/. last=. ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"dir\", \".\"]",
  "abs=file:///tmp/dir/ path=/tmp/dir pathEnc=/tmp/dir/ last=dir ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"dir\"]",
  "abs=file:///tmp/dir/ path=/tmp/dir pathEnc=/tmp/dir/ last=dir ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"dir\"]",
  "abs=file:///tmp/x/ path=/tmp/x pathEnc=/tmp/x/ last=x ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"x\"]",
  "abs=file:///tmp/x path=/tmp/x pathEnc=/tmp/x last=x ext= file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"x\"]",
  "abs=file:///tmp/f.txt path=/tmp/f.txt pathEnc=/tmp/f.txt last=f.txt ext=txt file=true scheme=file host=nil comps=[\"/\", \"tmp\", \"f.txt\"]",
  "true false true",
]


@_silgen_name("swl_urlpbehaviour_all") public func urlpbehaviourAll() -> Int {
  let got = upbCases()
  if got.count != expected_urlpbehaviour.count {
    print("urlpbehaviour: \(got.count) cases, \(expected_urlpbehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_urlpbehaviour).enumerated() where g != e {
    print("urlpbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
