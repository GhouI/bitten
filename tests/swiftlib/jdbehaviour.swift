// JSONDecoder errors: kinds, descriptions and coding paths (index keys\nincluded), and decoding by trying one type after another (expected from\nswift-foundation, whose JSON coders macOS 14 and later use).
import Foundation

struct JDInner: Decodable { var a: Int; var b: String }
struct JDOuter: Decodable { var items: [JDInner]; var map: [String: [Int]] }
/// Tries one type after another, as programs decoding any JSON do.
enum JDAny: Decodable, Equatable {
  case null, bool(Bool), int(Int), double(Double), string(String), array([JDAny]), object([String: JDAny])
  init(from decoder: Decoder) throws {
    let c = try decoder.singleValueContainer()
    if c.decodeNil() { self = .null }
    else if let b = try? c.decode(Bool.self) { self = .bool(b) }
    else if let i = try? c.decode(Int.self) { self = .int(i) }
    else if let d = try? c.decode(Double.self) { self = .double(d) }
    else if let s = try? c.decode(String.self) { self = .string(s) }
    else if let a = try? c.decode([JDAny].self) { self = .array(a) }
    else { self = .object(try c.decode([String: JDAny].self)) }
  }
}

struct JDBool: Decodable { var a: Bool }
struct JDFloat: Decodable { var a: Float }
struct JDKeyedNull: Decodable {
  enum C: CodingKey { case a }
  init(from d: Decoder) throws { let c = try d.container(keyedBy: C.self); _ = try c.nestedContainer(keyedBy: C.self, forKey: .a) }
}
struct JDUnkeyedNull: Decodable {
  enum C: CodingKey { case a }
  init(from d: Decoder) throws { let c = try d.container(keyedBy: C.self); _ = try c.nestedUnkeyedContainer(forKey: .a) }
}

func jdbehaviourCases() -> [String] {
  var out: [String] = []
  func describe(_ e: Error) -> String {
    guard let d = e as? DecodingError else { return "other" }
    func ctx(_ c: DecodingError.Context) -> String {
      let path = c.codingPath.map { k in k.intValue.map { "\(k.stringValue)#\($0)" } ?? k.stringValue }.joined(separator: "/")
      return "[\(path)] \(c.debugDescription)"
    }
    switch d {
    // (Decimal is the C struct NSDecimal on macOS, as here; on Linux a Swift struct)
    case .typeMismatch(let t, let c): return "typeMismatch \("\(t)".replacingOccurrences(of: "NSDecimal", with: "Decimal")) \(ctx(c))"
    case .valueNotFound(let t, let c): return "valueNotFound \(t) \(ctx(c))"
    case .keyNotFound(let k, let c): return "keyNotFound \(k.stringValue) \(ctx(c))"
    case .dataCorrupted(let c): return "dataCorrupted \(ctx(c))"
    @unknown default: return "unknown"
    }
  }
  func run<T: Decodable>(_ type: T.Type, _ text: String) {
    do { _ = try JSONDecoder().decode(type, from: Data(text.utf8)); out.append("ok") } catch { out.append(describe(error)) }
  }
  run(Int.self, #""x""#)
  run(Bool.self, "null")
  run(String.self, "3")
  run(Double.self, "true")
  run([Int].self, #"{"a":1}"#)
  run([String: Int].self, "[1]")
  run(JDOuter.self, #"{"items":[{"a":1,"b":"x"},{"a":"no","b":"y"}],"map":{}}"#)
  run(JDOuter.self, #"{"items":[{"a":1}],"map":{}}"#)
  run(JDOuter.self, #"{"items":[],"map":{"k":[1,null]}}"#)
  run(JDOuter.self, #"{"items":[],"map":{"k":[1,2.5]}}"#)
  run([[Int]].self, "[[1],[2,[3]]]")
  run(UInt8.self, "300")
  run(Int.self, "1.5")
  run(Int.self, "2.0")
  run(Int.self, "null")
  run([Int].self, "null")
  run([String: Int].self, "null")
  run(JDBool.self, #"{"a":null}"#)
  run([Bool].self, "[null]")
  run(JDKeyedNull.self, #"{"a":null}"#)
  run(JDUnkeyedNull.self, #"{"a":null}"#)
  run(JDKeyedNull.self, #"{"a":3}"#)
  run(Double.self, "1e400")
  run(Float.self, "1e39")
  run(JDFloat.self, #"{"a":"x"}"#)
  run(JDFloat.self, #"{"a":1.5}"#)
  run(Int8.self, "-129")
  run(UInt.self, "-1")
  run(Int.self, "1e3")
  run(String.self, "true")
  run(Decimal.self, #""x""#)
  run(Decimal.self, "12.5")
  let any = try? JSONDecoder().decode(JDAny.self, from: Data(#"{"a":[1,2.5,"s",null,true,{"b":{}}]}"#.utf8))
  out.append(any == .object(["a": .array([.int(1), .double(2.5), .string("s"), .null, .bool(true), .object(["b": .object([:])])])]) ? "any ok" : "any bad")
  return out
}

let expected_jdbehaviour: [String] = [
  "typeMismatch Int [] Expected to decode Int but found a string instead.",
  "typeMismatch Bool [] Expected to decode Bool but found null instead.",
  "typeMismatch String [] Expected to decode String but found number instead.",
  "typeMismatch Double [] Expected to decode Double but found bool instead.",
  "typeMismatch Array<Any> [] Expected to decode Array<Any> but found a dictionary instead.",
  "typeMismatch Dictionary<String, Any> [] Expected to decode Dictionary<String, Any> but found an array instead.",
  "typeMismatch Int [items/Index 1#1/a] Expected to decode Int but found a string instead.",
  "keyNotFound b [items/Index 0#0] No value associated with key CodingKeys(stringValue: \"b\", intValue: nil) (\"b\").",
  "valueNotFound Int [map/k/Index 1#1] Cannot get value of type Int -- found null value instead",
  "dataCorrupted [] The given data was not valid JSON.",
  "typeMismatch Int [Index 1#1/Index 1#1] Expected to decode Int but found an array instead.",
  "dataCorrupted [] The given data was not valid JSON.",
  "dataCorrupted [] The given data was not valid JSON.",
  "ok",
  "valueNotFound Int [] Cannot get value of type Int -- found null value instead",
  "valueNotFound Array<Any> [] Cannot get unkeyed decoding container -- found null value instead",
  "valueNotFound Dictionary<String, Any> [] Cannot get keyed decoding container -- found null value instead",
  "typeMismatch Bool [a] Expected to decode Bool but found null instead.",
  "typeMismatch Bool [Index 0#0] Expected to decode Bool but found null instead.",
  "valueNotFound Dictionary<String, Any> [a] Cannot get keyed decoding container -- found null value instead",
  "valueNotFound Array<Any> [a] Cannot get unkeyed decoding container -- found null value instead",
  "typeMismatch Dictionary<String, Any> [a] Expected to decode Dictionary<String, Any> but found number instead.",
  "dataCorrupted [] The given data was not valid JSON.",
  "dataCorrupted [] The given data was not valid JSON.",
  "typeMismatch Float [a] Expected to decode Float but found a string instead.",
  "ok",
  "dataCorrupted [] The given data was not valid JSON.",
  "dataCorrupted [] The given data was not valid JSON.",
  "ok",
  "typeMismatch String [] Expected to decode String but found bool instead.",
  "typeMismatch Decimal [] ",
  "ok",
  "any ok",
]


@_silgen_name("swl_jdbehaviour_all") public func jdbehaviourAll() -> Int {
  let got = jdbehaviourCases()
  if got.count != expected_jdbehaviour.count {
    print("jdbehaviour: \(got.count) cases, \(expected_jdbehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_jdbehaviour).enumerated() where g != e {
    print("jdbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
