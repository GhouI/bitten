// JSONEncoder output: escapes, pretty and sorted output, nested and super\nencoders, values that encode nothing, numbers (expected from\nswift-foundation; keys sorted, since its unsorted order is a hash's).
import Foundation

struct JWInner: Codable { var a: Int; var b: String? }
struct JWOuter: Codable {
  var name: String
  var list: [JWInner]
  var map: [String: Double]
  var flag: Bool
  var nothing: String?
}
/// Writes through nested containers and a super encoder.
struct JWNested: Encodable {
  enum K: String, CodingKey { case head, body, tail }
  func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: K.self)
    var n = c.nestedContainer(keyedBy: K.self, forKey: .head)
    try n.encode(1, forKey: .head)
    var u = c.nestedUnkeyedContainer(forKey: .body)
    try u.encode("x")
    var uu = u.nestedUnkeyedContainer()
    try uu.encode(2.5)
    try uu.encodeNil()
    let s = c.superEncoder(forKey: .tail)
    var sc = s.singleValueContainer()
    try sc.encode([3, 4])
  }
}
/// Encodes nothing at all.
struct JWEmpty: Encodable { func encode(to encoder: Encoder) throws {} }
/// A single value holding a nested struct.
struct JWWrap: Encodable {
  let inner: JWInner
  func encode(to encoder: Encoder) throws { var c = encoder.singleValueContainer(); try c.encode(inner) }
}

func jwbehaviourCases() -> [String] {
  var out: [String] = []
  func put<T: Encodable>(_ v: T, _ f: JSONEncoder.OutputFormatting = []) {
    let e = JSONEncoder()
    e.outputFormatting = f
    do { out.append(String(decoding: try e.encode(v), as: UTF8.self)) } catch { out.append("error") }
  }
  let o = JWOuter(name: "a \"q\" \\ / é \u{1}\t\n\r\u{8}\u{c}\u{1f}", list: [JWInner(a: 1, b: nil), JWInner(a: -2, b: "z")],
                  map: ["k": 1.5], flag: true, nothing: nil)
  put(o, [.sortedKeys])
  put(o, [.prettyPrinted, .sortedKeys])
  put(o, [.withoutEscapingSlashes, .sortedKeys])
  put(JWNested(), [.sortedKeys])
  put(JWNested(), [.prettyPrinted, .sortedKeys])
  put(JWEmpty())
  put([JWEmpty(), JWEmpty()])
  put(JWWrap(inner: JWInner(a: 5, b: "w")), [.sortedKeys])
  put([[Int]]())
  put([String: Int]())
  put(["": [[1], []]], [.prettyPrinted])
  put([String: [Int]](), [.prettyPrinted])
  put([[String: Int](), [:]], [.prettyPrinted])
  put(["x": JWEmpty()], [.prettyPrinted])
  put("plain")
  put(Float(0.1))
  put([Double.pi, 1e21, -0.0, 100])
  put(["b": 1, "a": 2, "c": 3], [.sortedKeys])
  put(["😀": "\u{7f}\u{80}"])
  return out
}

let expected_jwbehaviour: [String] = [
  "{\"flag\":true,\"list\":[{\"a\":1},{\"a\":-2,\"b\":\"z\"}],\"map\":{\"k\":1.5},\"name\":\"a \\\"q\\\" \\\\ \\/ é \\u0001\\t\\n\\r\\b\\f\\u001f\"}",
  "{\n  \"flag\" : true,\n  \"list\" : [\n    {\n      \"a\" : 1\n    },\n    {\n      \"a\" : -2,\n      \"b\" : \"z\"\n    }\n  ],\n  \"map\" : {\n    \"k\" : 1.5\n  },\n  \"name\" : \"a \\\"q\\\" \\\\ \\/ é \\u0001\\t\\n\\r\\b\\f\\u001f\"\n}",
  "{\"flag\":true,\"list\":[{\"a\":1},{\"a\":-2,\"b\":\"z\"}],\"map\":{\"k\":1.5},\"name\":\"a \\\"q\\\" \\\\ / é \\u0001\\t\\n\\r\\b\\f\\u001f\"}",
  "{\"body\":[\"x\",[2.5,null]],\"head\":{\"head\":1},\"tail\":[3,4]}",
  "{\n  \"body\" : [\n    \"x\",\n    [\n      2.5,\n      null\n    ]\n  ],\n  \"head\" : {\n    \"head\" : 1\n  },\n  \"tail\" : [\n    3,\n    4\n  ]\n}",
  "error",
  "[{},{}]",
  "{\"a\":5,\"b\":\"w\"}",
  "[]",
  "{}",
  "{\n  \"\" : [\n    [\n      1\n    ],\n    [\n\n    ]\n  ]\n}",
  "{\n\n}",
  "[\n  {\n\n  },\n  {\n\n  }\n]",
  "{\n  \"x\" : {\n\n  }\n}",
  "\"plain\"",
  "0.1",
  "[3.141592653589793,1e+21,-0,100]",
  "{\"a\":2,\"b\":1,\"c\":3}",
  "{\"😀\":\"\u{7F}\"}",
]


@_silgen_name("swl_jwbehaviour_all") public func jwbehaviourAll() -> Int {
  let got = jwbehaviourCases()
  if got.count != expected_jwbehaviour.count {
    print("jwbehaviour: \(got.count) cases, \(expected_jwbehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_jwbehaviour).enumerated() where g != e {
    print("jwbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
