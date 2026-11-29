// URLComponents differential test: parsing (schemes, user info, IPv6 hosts and
// zones, ports, percent-encoding, query items, relative references), building
// from parts, percent-encoded setters, and components of resolved URLs (URL
// keeps no base here, so a relative URL's own components are left out).
// Expected values from Swift 6.3 with swift-foundation (as macOS 15 and later).
import Foundation

func ucbDescribe(_ c: URLComponents?) -> String {
  guard let c = c else { return "nil" }
  return [
    "scheme=\(c.scheme ?? "nil")", "user=\(c.user ?? "nil")", "password=\(c.password ?? "nil")",
    "host=\(c.host ?? "nil")", "port=\(c.port.map(String.init) ?? "nil")", "path=\(c.path)",
    "query=\(c.query ?? "nil")", "fragment=\(c.fragment ?? "nil")",
    "pHost=\(c.percentEncodedHost ?? "nil")", "pPath=\(c.percentEncodedPath)", "pQuery=\(c.percentEncodedQuery ?? "nil")",
    "items=\(c.queryItems.map { $0.map { "\($0.name)=\($0.value ?? "nil")" }.joined(separator: "&") } ?? "nil")",
    "string=\(c.string ?? "nil")", "url=\(c.url?.absoluteString ?? "nil")",
  ].joined(separator: " ")
}

func ucbCases() -> [String] {
  var r: [String] = []
  for s in ["ssh://alice@example.com:2222/home/alice", "app://open?session=abc%20def&tab=2#frag",
            "https://user:p%40ss@[::1]:8443/a%2Fb/c?q=a+b&x=%26#top", "http://example.com", "http://example.com/",
            "file:///tmp/a%20b.txt", "mailto:someone@example.com", "relative/path?x=1", "/abs/path", "?only=query",
            "#fragonly", "https://exa mple.com", "http://host:notaport/", "http://[fe80::1%25en0]/", "", "ssh://host",
            "custom-scheme+x.y://h/p", "HTTP://Example.COM/Path", "http://h/p;params?q", "http://h/%zz",
            "unix:///run/user/0/app/server.sock", "http://h/?a=1&a=2&b&=c&d=", "http://h/é?ü=ö"] {
    r.append(s + " => " + ucbDescribe(URLComponents(string: s)))
  }
  // Building
  var c = URLComponents()
  r.append(ucbDescribe(c))
  c.scheme = "ssh"; c.host = "server.local"; c.user = "bob smith"; c.port = 22; c.path = "/home/bob dir"
  r.append(ucbDescribe(c))
  c.queryItems = [URLQueryItem(name: "a b", value: "c&d=e"), URLQueryItem(name: "plus", value: "1+1"), URLQueryItem(name: "empty", value: nil), URLQueryItem(name: "slash", value: "x/y?z")]
  r.append(ucbDescribe(c))
  c.fragment = "sec tion"
  r.append(ucbDescribe(c))
  c.percentEncodedPath = "/a%20b/c"
  c.percentEncodedUser = "u%40x"
  r.append(ucbDescribe(c))
  c.host = "fe80::1"
  r.append(ucbDescribe(c))
  c.queryItems = []
  r.append(ucbDescribe(c))
  c.queryItems = nil
  c.port = nil
  r.append(ucbDescribe(c))
  var d = URLComponents()
  d.path = "relative path"
  r.append(ucbDescribe(d))
  d.path = "//double"
  r.append(ucbDescribe(d))
  var e = URLComponents()
  e.scheme = "app"; e.host = "open"; e.queryItems = [URLQueryItem(name: "session", value: "id:1/2")]
  r.append(ucbDescribe(e))
  // From URLs
  for s in ["https://example.com/a/b?c=d", "ssh://u@h:1/p"] {
    let u = URL(string: s)!
    r.append(ucbDescribe(URLComponents(url: u, resolvingAgainstBaseURL: false)))
  }
  let base = URL(string: "https://example.com/dir/file?x=1")!
  let rel = URL(string: "../other?y=2#f", relativeTo: base)!
  r.append(ucbDescribe(URLComponents(url: rel, resolvingAgainstBaseURL: true)))
  // Setting invalid values
  var f = URLComponents(string: "http://h/p")!
  f.percentEncodedQuery = "a=%20b"
  r.append(ucbDescribe(f))
  f.query = "x y=1&z"
  r.append(ucbDescribe(f))
  return r
}

let expected_urlcbehaviour: [String] = [
  "ssh://alice@example.com:2222/home/alice => scheme=ssh user=alice password=nil host=example.com port=2222 path=/home/alice query=nil fragment=nil pHost=example.com pPath=/home/alice pQuery=nil items=nil string=ssh://alice@example.com:2222/home/alice url=ssh://alice@example.com:2222/home/alice",
  "app://open?session=abc%20def&tab=2#frag => scheme=app user=nil password=nil host=open port=nil path= query=session=abc def&tab=2 fragment=frag pHost=open pPath= pQuery=session=abc%20def&tab=2 items=session=abc def&tab=2 string=app://open?session=abc%20def&tab=2#frag url=app://open?session=abc%20def&tab=2#frag",
  "https://user:p%40ss@[::1]:8443/a%2Fb/c?q=a+b&x=%26#top => scheme=https user=user password=p@ss host=[::1] port=8443 path=/a/b/c query=q=a+b&x=& fragment=top pHost=[::1] pPath=/a%2Fb/c pQuery=q=a+b&x=%26 items=q=a+b&x=& string=https://user:p%40ss@[::1]:8443/a%2Fb/c?q=a+b&x=%26#top url=https://user:p%40ss@[::1]:8443/a%2Fb/c?q=a+b&x=%26#top",
  "http://example.com => scheme=http user=nil password=nil host=example.com port=nil path= query=nil fragment=nil pHost=example.com pPath= pQuery=nil items=nil string=http://example.com url=http://example.com",
  "http://example.com/ => scheme=http user=nil password=nil host=example.com port=nil path=/ query=nil fragment=nil pHost=example.com pPath=/ pQuery=nil items=nil string=http://example.com/ url=http://example.com/",
  "file:///tmp/a%20b.txt => scheme=file user=nil password=nil host= port=nil path=/tmp/a b.txt query=nil fragment=nil pHost= pPath=/tmp/a%20b.txt pQuery=nil items=nil string=file:///tmp/a%20b.txt url=file:///tmp/a%20b.txt",
  "mailto:someone@example.com => scheme=mailto user=nil password=nil host=nil port=nil path=someone@example.com query=nil fragment=nil pHost=nil pPath=someone@example.com pQuery=nil items=nil string=mailto:someone@example.com url=mailto:someone@example.com",
  "relative/path?x=1 => scheme=nil user=nil password=nil host=nil port=nil path=relative/path query=x=1 fragment=nil pHost=nil pPath=relative/path pQuery=x=1 items=x=1 string=relative/path?x=1 url=relative/path?x=1",
  "/abs/path => scheme=nil user=nil password=nil host=nil port=nil path=/abs/path query=nil fragment=nil pHost=nil pPath=/abs/path pQuery=nil items=nil string=/abs/path url=/abs/path",
  "?only=query => scheme=nil user=nil password=nil host=nil port=nil path= query=only=query fragment=nil pHost=nil pPath= pQuery=only=query items=only=query string=?only=query url=?only=query",
  "#fragonly => scheme=nil user=nil password=nil host=nil port=nil path= query=nil fragment=fragonly pHost=nil pPath= pQuery=nil items=nil string=#fragonly url=#fragonly",
  "https://exa mple.com => nil",
  "http://host:notaport/ => nil",
  "http://[fe80::1%25en0]/ => scheme=http user=nil password=nil host=[fe80::1%en0] port=nil path=/ query=nil fragment=nil pHost=[fe80::1%25en0] pPath=/ pQuery=nil items=nil string=http://[fe80::1%25en0]/ url=http://[fe80::1%25en0]/",
  " => scheme=nil user=nil password=nil host=nil port=nil path= query=nil fragment=nil pHost=nil pPath= pQuery=nil items=nil string= url=",
  "ssh://host => scheme=ssh user=nil password=nil host=host port=nil path= query=nil fragment=nil pHost=host pPath= pQuery=nil items=nil string=ssh://host url=ssh://host",
  "custom-scheme+x.y://h/p => scheme=custom-scheme+x.y user=nil password=nil host=h port=nil path=/p query=nil fragment=nil pHost=h pPath=/p pQuery=nil items=nil string=custom-scheme+x.y://h/p url=custom-scheme+x.y://h/p",
  "HTTP://Example.COM/Path => scheme=HTTP user=nil password=nil host=Example.COM port=nil path=/Path query=nil fragment=nil pHost=Example.COM pPath=/Path pQuery=nil items=nil string=HTTP://Example.COM/Path url=HTTP://Example.COM/Path",
  "http://h/p;params?q => scheme=http user=nil password=nil host=h port=nil path=/p;params query=q fragment=nil pHost=h pPath=/p;params pQuery=q items=q=nil string=http://h/p;params?q url=http://h/p;params?q",
  "http://h/%zz => scheme=http user=nil password=nil host=h port=nil path=/%zz query=nil fragment=nil pHost=h pPath=/%25zz pQuery=nil items=nil string=http://h/%25zz url=http://h/%25zz",
  "unix:///run/user/0/app/server.sock => scheme=unix user=nil password=nil host= port=nil path=/run/user/0/app/server.sock query=nil fragment=nil pHost= pPath=/run/user/0/app/server.sock pQuery=nil items=nil string=unix:///run/user/0/app/server.sock url=unix:///run/user/0/app/server.sock",
  "http://h/?a=1&a=2&b&=c&d= => scheme=http user=nil password=nil host=h port=nil path=/ query=a=1&a=2&b&=c&d= fragment=nil pHost=h pPath=/ pQuery=a=1&a=2&b&=c&d= items=a=1&a=2&b=nil&=c&d= string=http://h/?a=1&a=2&b&=c&d= url=http://h/?a=1&a=2&b&=c&d=",
  "http://h/é?ü=ö => scheme=http user=nil password=nil host=h port=nil path=/é query=ü=ö fragment=nil pHost=h pPath=/%C3%A9 pQuery=%C3%BC=%C3%B6 items=ü=ö string=http://h/%C3%A9?%C3%BC=%C3%B6 url=http://h/%C3%A9?%C3%BC=%C3%B6",
  "scheme=nil user=nil password=nil host=nil port=nil path= query=nil fragment=nil pHost=nil pPath= pQuery=nil items=nil string= url=",
  "scheme=ssh user=bob smith password=nil host=server.local port=22 path=/home/bob dir query=nil fragment=nil pHost=server.local pPath=/home/bob%20dir pQuery=nil items=nil string=ssh://bob%20smith@server.local:22/home/bob%20dir url=ssh://bob%20smith@server.local:22/home/bob%20dir",
  "scheme=ssh user=bob smith password=nil host=server.local port=22 path=/home/bob dir query=a b=c&d=e&plus=1+1&empty&slash=x/y?z fragment=nil pHost=server.local pPath=/home/bob%20dir pQuery=a%20b=c%26d%3De&plus=1+1&empty&slash=x/y?z items=a b=c&d=e&plus=1+1&empty=nil&slash=x/y?z string=ssh://bob%20smith@server.local:22/home/bob%20dir?a%20b=c%26d%3De&plus=1+1&empty&slash=x/y?z url=ssh://bob%20smith@server.local:22/home/bob%20dir?a%20b=c%26d%3De&plus=1+1&empty&slash=x/y?z",
  "scheme=ssh user=bob smith password=nil host=server.local port=22 path=/home/bob dir query=a b=c&d=e&plus=1+1&empty&slash=x/y?z fragment=sec tion pHost=server.local pPath=/home/bob%20dir pQuery=a%20b=c%26d%3De&plus=1+1&empty&slash=x/y?z items=a b=c&d=e&plus=1+1&empty=nil&slash=x/y?z string=ssh://bob%20smith@server.local:22/home/bob%20dir?a%20b=c%26d%3De&plus=1+1&empty&slash=x/y?z#sec%20tion url=ssh://bob%20smith@server.local:22/home/bob%20dir?a%20b=c%26d%3De&plus=1+1&empty&slash=x/y?z#sec%20tion",
  "scheme=ssh user=u@x password=nil host=server.local port=22 path=/a b/c query=a b=c&d=e&plus=1+1&empty&slash=x/y?z fragment=sec tion pHost=server.local pPath=/a%20b/c pQuery=a%20b=c%26d%3De&plus=1+1&empty&slash=x/y?z items=a b=c&d=e&plus=1+1&empty=nil&slash=x/y?z string=ssh://u%40x@server.local:22/a%20b/c?a%20b=c%26d%3De&plus=1+1&empty&slash=x/y?z#sec%20tion url=ssh://u%40x@server.local:22/a%20b/c?a%20b=c%26d%3De&plus=1+1&empty&slash=x/y?z#sec%20tion",
  "scheme=ssh user=u@x password=nil host=fe80::1 port=22 path=/a b/c query=a b=c&d=e&plus=1+1&empty&slash=x/y?z fragment=sec tion pHost=fe80%3A%3A1 pPath=/a%20b/c pQuery=a%20b=c%26d%3De&plus=1+1&empty&slash=x/y?z items=a b=c&d=e&plus=1+1&empty=nil&slash=x/y?z string=nil url=nil",
  "scheme=ssh user=u@x password=nil host=fe80::1 port=22 path=/a b/c query= fragment=sec tion pHost=fe80%3A%3A1 pPath=/a%20b/c pQuery= items= string=nil url=nil",
  "scheme=ssh user=u@x password=nil host=fe80::1 port=nil path=/a b/c query=nil fragment=sec tion pHost=fe80%3A%3A1 pPath=/a%20b/c pQuery=nil items=nil string=nil url=nil",
  "scheme=nil user=nil password=nil host=nil port=nil path=relative path query=nil fragment=nil pHost=nil pPath=relative%20path pQuery=nil items=nil string=relative%20path url=relative%20path",
  "scheme=nil user=nil password=nil host=nil port=nil path=//double query=nil fragment=nil pHost=nil pPath=//double pQuery=nil items=nil string=nil url=nil",
  "scheme=app user=nil password=nil host=open port=nil path= query=session=id:1/2 fragment=nil pHost=open pPath= pQuery=session=id:1/2 items=session=id:1/2 string=app://open?session=id:1/2 url=app://open?session=id:1/2",
  "scheme=https user=nil password=nil host=example.com port=nil path=/a/b query=c=d fragment=nil pHost=example.com pPath=/a/b pQuery=c=d items=c=d string=https://example.com/a/b?c=d url=https://example.com/a/b?c=d",
  "scheme=ssh user=u password=nil host=h port=1 path=/p query=nil fragment=nil pHost=h pPath=/p pQuery=nil items=nil string=ssh://u@h:1/p url=ssh://u@h:1/p",
  "scheme=https user=nil password=nil host=example.com port=nil path=/other query=y=2 fragment=f pHost=example.com pPath=/other pQuery=y=2 items=y=2 string=https://example.com/other?y=2#f url=https://example.com/other?y=2#f",
  "scheme=http user=nil password=nil host=h port=nil path=/p query=a= b fragment=nil pHost=h pPath=/p pQuery=a=%20b items=a= b string=http://h/p?a=%20b url=http://h/p?a=%20b",
  "scheme=http user=nil password=nil host=h port=nil path=/p query=x y=1&z fragment=nil pHost=h pPath=/p pQuery=x%20y=1&z items=x y=1&z=nil string=http://h/p?x%20y=1&z url=http://h/p?x%20y=1&z",
]


@_silgen_name("swl_urlcbehaviour_all") public func urlcbehaviourAll() -> Int {
  let got = ucbCases()
  if got.count != expected_urlcbehaviour.count {
    print("urlcbehaviour: \(got.count) cases, \(expected_urlcbehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_urlcbehaviour).enumerated() where g != e {
    print("urlcbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
