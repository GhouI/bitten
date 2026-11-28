// Data, URL, URLComponents, percent encoding, UUID, String(format:) and the
// Foundation String APIs, against swift-foundation on Linux (expected strings
// made by running the same cases there).
import Foundation

func dataURLCases() -> [String] {
  var out: [String] = []
  func add(_ s: String) { out.append(s) }
  // Data
  var d = Data([1, 2, 3, 4, 5])
  add("\(d) \(d.count) \(d.first!) \(d.last!) \(Array(d.prefix(2))) \(Array(d.suffix(2))) \(Array(d[1..<3])) \(d[1..<3].startIndex)")
  d.append(6); d.append(contentsOf: [7, 8]); d.insert(0, at: 0); d.removeFirst(); d.replaceSubrange(d.startIndex..<d.startIndex + 2, with: Data([9]))
  add("\(Array(d)) \(d.firstIndex(of: 5)!) \(d.range(of: Data([5, 6]))!) \(d.range(of: Data([42])) as Any)")
  add("\(d.base64EncodedString()) \(Data(base64Encoded: "AQID")!.map { $0 }) \(Data(base64Encoded: "AQI") as Any) \(Data(base64Encoded: "AQI=")!.count)")
  add("\(Data(count: 3).map { $0 }) \(Data(repeating: 7, count: 2).map { $0 }) \(Data("héllo".utf8).count) \(String(data: Data("héllo".utf8), encoding: .utf8)!) \(String(data: Data([0xff, 0xfe]), encoding: .utf8) as Any)")
  let long = Data((0..<100).map { UInt8($0) })
  add("\(long.base64EncodedString(options: .lineLength64Characters).count) \(long.base64EncodedString(options: [.lineLength64Characters, .endLineWithLineFeed]).split(separator: "\n").count) \(long.hashValue == Data(long).hashValue)")
  add("\(Data([1, 2]) == Data([1, 2])) \(Data([0x41, 0x42]).withUnsafeBytes { $0.load(as: UInt16.self) }) \(Data([1, 2, 3]).reversed().map { $0 }) \(Data(Data([5, 6]).dropFirst()).map { $0 })")
  var md = Data([1, 2, 3]); md.withUnsafeMutableBytes { (b: UnsafeMutableRawBufferPointer) in b[0] = 42 }; md.resetBytes(in: 1..<2); md.count = 5
  add("\(Array(md)) \(md.subdata(in: 1..<3).map { $0 }) \(Data(md.reversed()).map { $0 })")
  add("\(String(decoding: Data("a\u{0}b".utf8), as: UTF8.self).count) \("abc".data(using: .utf16)!.count) \("abc".data(using: .ascii)!.count) \("é".data(using: .ascii) as Any)")
  add("\("é".data(using: .isoLatin1)!.map { $0 }) \(String(data: Data([0xe9]), encoding: .isoLatin1)!) \("ab".data(using: .utf16LittleEndian)!.map { $0 }) \("ab".data(using: .utf16BigEndian)!.map { $0 }) \(String(data: Data([0, 0x41]), encoding: .utf16BigEndian)!)")
  // URL
  let u = URL(string: "https://user:pw@example.com:8080/a/b/c.txt?x=1&y=two#frag")!
  add("\(u.scheme!) \(u.host!) \(u.port!) \(u.user!) \(u.password!) \(u.path) \(u.query!) \(u.fragment!) \(u.lastPathComponent) \(u.pathExtension) \(u.pathComponents)")
  add("\(u.deletingLastPathComponent()) \(u.appendingPathComponent("d")) \(u.deletingPathExtension().lastPathComponent) \(u.appendingPathExtension("gz").lastPathComponent) \(u.baseURL as Any) \(u.absoluteString == u.description)")
  let f = URL(fileURLWithPath: "/tmp/dir/file.tar.gz")
  add("\(f) \(f.path) \(f.isFileURL) \(f.pathExtension) \(f.deletingPathExtension().path) \(f.standardized.path) \(URL(fileURLWithPath: "/a/./b/../c").standardized.path) \(f.hasDirectoryPath)")
  add("\(URL(fileURLWithPath: "/tmp/x/", isDirectory: true)) \(URL(fileURLWithPath: "/tmp/x", isDirectory: true).appendingPathComponent("y").path) \(URL(string: "rel/path", relativeTo: URL(string: "https://h.com/a/b"))!.absoluteString)")
  add("\(URL(string: "https://h.com/a b?q=é")!.absoluteString) \(URL(string: "") as Any) \(URL(string: "mailto:x@y.z")!.scheme!) \(URL(string: "mailto:x@y.z")!.path) \(URL(string: "https://h.com")!.path.isEmpty)")
  add("\(URL(string: "https://h.com/a%20b")!.path) \(URL(string: "https://h.com/a%20b")!.lastPathComponent) \(URL(string: "HTTPS://H.com/")!.scheme!) \(URL(string: "http://[::1]:80/")!.host as Any)")
  add("\(URL(string: "https://h.com/a/b/")!.appending(path: "c/d")) \(URL(string: "https://h.com/a")!.appending(queryItems: [URLQueryItem(name: "k", value: "v w")])) \(URL(filePath: "/x/y").appending(component: "z w").path)")
  // URLComponents
  var c = URLComponents()
  c.scheme = "https"; c.host = "example.org"; c.path = "/search path"; c.queryItems = [URLQueryItem(name: "q", value: "a b&c"), URLQueryItem(name: "e", value: nil), URLQueryItem(name: "u", value: "ü+/")]
  add("\(c.string!) \(c.url!.absoluteString) \(c.percentEncodedQuery!) \(c.percentEncodedPath)")
  let pc = URLComponents(string: "http://h.com/p?a=1&b=x%20y&a=2&c#f")!
  add("\(pc.queryItems!.map { "\($0.name)=\($0.value ?? "nil")" }) \(pc.host!) \(pc.fragment!) \(pc.port as Any) \(pc.path) \(pc.query!)")
  var pc2 = pc; pc2.queryItems = nil; pc2.fragment = nil; pc2.port = 81
  add("\(pc2.string!) \(URLComponents(string: "not a url with spaces") as Any) \(URLComponents(url: u, resolvingAgainstBaseURL: false)!.user!)")
  var pe = URLComponents(); pe.percentEncodedQueryItems = [URLQueryItem(name: "a", value: "%20")]; add("\(pe.string!) \(pe.queryItems!.first!.value!)")
  // percent encoding
  let raw = "a b/c?d=e&f#g~h+ü"
  for (name, set) in [("query", CharacterSet.urlQueryAllowed), ("path", .urlPathAllowed), ("host", .urlHostAllowed), ("fragment", .urlFragmentAllowed), ("user", .urlUserAllowed), ("alnum", .alphanumerics)] {
    add("\(name) \(raw.addingPercentEncoding(withAllowedCharacters: set)!)")
  }
  add("\("a%20b%zz".removingPercentEncoding as Any) \("%E2%9C%93".removingPercentEncoding!) \("100%".removingPercentEncoding as Any)")
  // UUID
  let id = UUID(uuidString: "e621e1f8-c36c-495a-93fc-0c247a3e6e5f")!
  add("\(id) \(id.uuidString) \(UUID(uuidString: "bad") as Any) \(id == UUID(uuidString: "E621E1F8-C36C-495A-93FC-0C247A3E6E5F")) \(id.uuid.0) \(UUID().uuidString.count)")
  add("\(UUID(uuid: (1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16))) \(id < UUID(uuidString: "F621E1F8-C36C-495A-93FC-0C247A3E6E5F")!)")
  // String Foundation APIs
  let s = "  Hello, World! \n"
  add("\(s.trimmingCharacters(in: .whitespacesAndNewlines)) \(s.components(separatedBy: ",")) \(s.components(separatedBy: CharacterSet.punctuationCharacters).count) \("a,b;c".components(separatedBy: CharacterSet(charactersIn: ",;")))")
  add("\("hello".capitalized) \("HELLO world".lowercased()) \("straße".uppercased()) \("hello world".capitalized(with: nil)) \("i".uppercased(with: Locale(identifier: "tr")))")
  add("\(String(format: "%d|%5d|%-5d|%05d|%x|%X|%o|%u", 42, 42, 42, 42, 255, 255, 8, 7)) \(String(format: "%.2f|%8.3f|%e|%g|%g", 3.14159, 2.5, 12345.678, 0.0001, 1e20))")
  add("\(String(format: "%@ and %@", "a", "b")) \(String(format: "%2$@ %1$@", "x", "y")) \(String(format: "%c%c", 72, 105)) \(String(format: "%%|%5.1f%%", 99.5)) \(String(format: "%ld %lld %lu", 1, Int64(2), UInt(3)))")
  add("\(String(format: "%08.3f|%+d|% d|%#x|%#o", 3.14159, 5, 5, 255, 8))")
  add("\("abc".padding(toLength: 6, withPad: "-", startingAt: 0)) \("abcdef".padding(toLength: 3, withPad: "-", startingAt: 0)) \("a-b-c".replacingOccurrences(of: "-", with: "+")) \("Hello".range(of: "l")!.lowerBound.utf16Offset(in: "Hello")) \("Hello".range(of: "L", options: .caseInsensitive) != nil)")
  add("\("hello world".range(of: "o", options: .backwards)!.lowerBound.utf16Offset(in: "hello world")) \("abc".commonPrefix(with: "abd")) \("file10" < "file9") \("file10".compare("file9", options: .numeric).rawValue) \("a".caseInsensitiveCompare("A").rawValue)")
  add("\("éa".decomposedStringWithCanonicalMapping.unicodeScalars.count) \("e\u{301}".precomposedStringWithCanonicalMapping.unicodeScalars.count) \("ﬁ".precomposedStringWithCompatibilityMapping) \("Ünïcödé".folding(options: .diacriticInsensitive, locale: nil))")
  add("\("one two  three".split(separator: " ")) \("line1\nline2\r\nline3".components(separatedBy: .newlines)) \("abc".contains("B")) \("abc".localizedCaseInsensitiveContains("B")) \("A1b2".rangeOfCharacter(from: .decimalDigits)!.lowerBound.utf16Offset(in: "A1b2"))")
  add("\("tab\there".replacingOccurrences(of: "\\s", with: "_", options: .regularExpression)) \("aaa".replacingOccurrences(of: "a", with: "b", range: "aaa".index(after: "aaa".startIndex)..<"aaa".endIndex)) \(("12.5" as NSString).doubleValue) \(("42abc" as NSString).integerValue) \((" 7" as NSString).intValue) \(("yes" as NSString).boolValue) \(("x" as NSString).boolValue) \(("1e3" as NSString).floatValue) \(("-9x" as NSString).longLongValue)")
  return out
}

let expected_databehaviour: [String] = [
  "5 bytes 5 1 5 [1, 2] [4, 5] [2, 3] 1",
  "[9, 3, 4, 5, 6, 7, 8] 4 4..<6 nil",
  "CQMEBQYHCA== [1, 2, 3] nil 2",
  "[0, 0, 0] [7, 7] 6 héllo nil",
  "138 3 true",
  "true 16961 [3, 2, 1] [6]",
  "[42, 0, 3, 0, 0] [0, 3] [0, 0, 3, 0, 42]",
  "3 8 3 nil",
  "[233] é [97, 0, 98, 0] [0, 97, 0, 98] A",
  "https example.com 8080 user pw /a/b/c.txt x=1&y=two frag c.txt txt [\"/\", \"a\", \"b\", \"c.txt\"]",
  "https://user:pw@example.com:8080/a/b/?x=1&y=two#frag https://user:pw@example.com:8080/a/b/c.txt/d?x=1&y=two#frag c c.txt.gz nil true",
  "file:///tmp/dir/file.tar.gz /tmp/dir/file.tar.gz true gz /tmp/dir/file.tar /tmp/dir/file.tar.gz /a/c false",
  "file:///tmp/x/ /tmp/x/y https://h.com/a/rel/path",
  "https://h.com/a%20b?q=%C3%A9 nil mailto x@y.z true",
  "/a b a b HTTPS Optional(\"::1\")",
  "https://h.com/a/b/c/d https://h.com/a?k=v%20w /x/y/z w",
  "https://example.org/search%20path?q=a%20b%26c&e&u=%C3%BC+/ https://example.org/search%20path?q=a%20b%26c&e&u=%C3%BC+/ q=a%20b%26c&e&u=%C3%BC+/ /search%20path",
  "[\"a=1\", \"b=x y\", \"a=2\", \"c=nil\"] h.com f nil /p a=1&b=x y&a=2&c",
  "http://h.com:81/p Optional(not%20a%20url%20with%20spaces) user",
  "?a=%20  ",
  "query a%20b/c?d=e&f%23g~h+%C3%BC",
  "path a%20b/c%3Fd=e&f%23g~h+%C3%BC",
  "host a%20b%2Fc%3Fd=e&f%23g~h+%C3%BC",
  "fragment a%20b/c?d=e&f%23g~h+%C3%BC",
  "user a%20b%2Fc%3Fd=e&f%23g~h+%C3%BC",
  "alnum a%20b%2Fc%3Fd%3De%26f%23g%7Eh%2B%C3%BC",
  "nil ✓ nil",
  "E621E1F8-C36C-495A-93FC-0C247A3E6E5F E621E1F8-C36C-495A-93FC-0C247A3E6E5F nil true 230 36",
  "01020304-0506-0708-090A-0B0C0D0E0F10 true",
  "Hello, World! [\"  Hello\", \" World! \\n\"] 3 [\"a\", \"b\", \"c\"]",
  "Hello hello world STRASSE Hello World İ",
  "42|   42|42   |00042|ff|FF|10|7 3.14|   2.500|1.234568e+04|0.0001|1e+20",
  "a and b y x Hi %| 99.5% 1 2 3",
  "0003.142|+5| 5|0xff|010",
  "abc--- abc a+b+c 2 true",
  "7 ab true 1 0",
  "3 1 fi Unicode",
  "[\"one\", \"two\", \"three\"] [\"line1\", \"line2\", \"\", \"line3\"] false true 1",
  "tab_here abb 12.5 42 7 true false 1000.0 -9",
]

@_silgen_name("swl_databehaviour_all") public func databehaviourAll() -> Int {
  let got = dataURLCases()
  if got.count != expected_databehaviour.count {
    print("databehaviour: \(got.count) cases, \(expected_databehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_databehaviour).enumerated() where g != e {
    print("databehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
