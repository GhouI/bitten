// Codable through JSONEncoder/JSONDecoder (key, date, data and float strategies,
// nested, unkeyed and super containers, error paths) and the property list
// coders, against Swift 6.3 and swift-foundation on Linux (expected strings
// made by running the same cases there).
import Foundation

struct Point: Codable, Equatable { var x: Double; var y: Double }
struct Person: Codable { var firstName: String; var age: Int?; var tags: [String]; var homeURL: URL? }
enum Kind: String, Codable { case alpha, betaGamma = "beta_gamma" }
enum Shape: Codable { case circle(radius: Double), rect(Double, Double), empty }
struct Custom: Codable {
  var a: Int; var b: String
  enum CodingKeys: String, CodingKey { case a = "A", b }
  init(a: Int, b: String) { self.a = a; self.b = b }
  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    a = try c.decodeIfPresent(Int.self, forKey: .a) ?? -1
    b = try c.decode(String.self, forKey: .b)
  }
}
struct Nested: Codable {
  var id: Int; var inner: [String: Int]
  enum CodingKeys: String, CodingKey { case id, meta }
  enum MetaKeys: String, CodingKey { case inner }
  init(id: Int, inner: [String: Int]) { self.id = id; self.inner = inner }
  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decode(Int.self, forKey: .id)
    let m = try c.nestedContainer(keyedBy: MetaKeys.self, forKey: .meta)
    inner = try m.decode([String: Int].self, forKey: .inner)
  }
  func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(id, forKey: .id)
    var m = c.nestedContainer(keyedBy: MetaKeys.self, forKey: .meta)
    try m.encode(inner, forKey: .inner)
  }
}
class Base: Codable { var base = 1 }
final class Derived: Base {
  var extra = "x"
  enum K: String, CodingKey { case extra }
  override init() { super.init() }
  required init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: K.self)
    extra = try c.decode(String.self, forKey: .extra)
    try super.init(from: c.superDecoder())
  }
  override func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: K.self)
    try c.encode(extra, forKey: .extra)
    try super.encode(to: c.superEncoder())
  }
}
struct Dates: Codable { var when: Date }
struct Blob: Codable { var data: Data }
struct Floats: Codable { var v: Double }
struct Unkeyed: Codable {
  var values: [Int]
  init(values: [Int]) { self.values = values }
  init(from decoder: Decoder) throws {
    var c = try decoder.unkeyedContainer()
    var vs: [Int] = []
    while !c.isAtEnd { vs.append(try c.decode(Int.self)) }
    values = vs
  }
  func encode(to encoder: Encoder) throws {
    var c = encoder.unkeyedContainer()
    for v in values { try c.encode(v) }
    try c.encodeNil()
  }
}
struct Single: Codable {
  var raw: String
  init(raw: String) { self.raw = raw }
  init(from decoder: Decoder) throws { raw = try decoder.singleValueContainer().decode(String.self) }
  func encode(to encoder: Encoder) throws { var c = encoder.singleValueContainer(); try c.encode(raw) }
}

func enc<T: Encodable>(_ v: T, _ f: (JSONEncoder) -> Void = { _ in }) -> String {
  let e = JSONEncoder()
  e.outputFormatting = [.sortedKeys]
  f(e)
  do { return String(decoding: try e.encode(v), as: UTF8.self) } catch let EncodingError.invalidValue(v, c) { return "error invalidValue \(v) at \(c.codingPath.map { $0.stringValue })" } catch { return "error other" }
}
func dec<T: Decodable>(_ t: T.Type, _ s: String, _ f: (JSONDecoder) -> Void = { _ in }) -> String {
  let d = JSONDecoder()
  f(d)
  do { return "\(try d.decode(t, from: Data(s.utf8)))" } catch { return "error " + describeError(error) }
}
func describeError(_ e: Error) -> String {
  guard let de = e as? DecodingError else { return "other" }
  func path(_ c: DecodingError.Context) -> String { c.codingPath.map { $0.intValue.map { "[\($0)]" } ?? $0.stringValue }.joined(separator: ".") }
  switch de {
  case .keyNotFound(let k, let c): return "keyNotFound \(k.stringValue) at \(path(c))"
  case .typeMismatch(let t, let c): return "typeMismatch \(t) at \(path(c))"
  case .valueNotFound(let t, let c): return "valueNotFound \(t) at \(path(c))"
  case .dataCorrupted(let c): return "dataCorrupted at \(path(c))"
  @unknown default: return "unknown"
  }
}

func codableCases() -> [String] {
  var out: [String] = []
  let p = Person(firstName: "Ann", age: nil, tags: ["a", "b"], homeURL: URL(string: "https://x.org/a?b=1"))
  out.append(enc(p))
  out.append(enc(p) { $0.keyEncodingStrategy = .convertToSnakeCase })
  out.append(enc(p) { $0.outputFormatting = [.sortedKeys, .prettyPrinted] })
  out.append(enc(p) { $0.outputFormatting = [.sortedKeys, .withoutEscapingSlashes] })
  out.append(enc([Kind.alpha, .betaGamma]))
  out.append(enc([Shape.circle(radius: 2), .rect(1, 2), .empty]))
  out.append(dec([Shape].self, #"[{"circle":{"radius":3}},{"rect":{"_0":4,"_1":5}},{"empty":{}}]"#))
  out.append(enc(Custom(a: 1, b: "q")))
  out.append(dec(Custom.self, #"{"b":"z"}"#))
  out.append(enc(Nested(id: 7, inner: ["k": 1, "a": 2])))
  out.append(dec(Nested.self, #"{"id":7,"meta":{"inner":{"z":9}}}"#).replacingOccurrences(of: "codable.", with: ""))
  out.append(enc(Derived()))
  if let d = try? JSONDecoder().decode(Derived.self, from: Data(#"{"extra":"y","super":{"base":5}}"#.utf8)) { out.append("derived \(d.extra) \(d.base)") } else { out.append("derived failed") }
  let date = Date(timeIntervalSince1970: 1_000_000_000.5)
  out.append(enc(Dates(when: date)))
  out.append(enc(Dates(when: date)) { $0.dateEncodingStrategy = .secondsSince1970 })
  out.append(enc(Dates(when: date)) { $0.dateEncodingStrategy = .millisecondsSince1970 })
  out.append(enc(Dates(when: Date(timeIntervalSince1970: 1_000_000_000))) { $0.dateEncodingStrategy = .iso8601 })
  out.append(enc(Dates(when: date)) { $0.dateEncodingStrategy = .custom { d, e in var c = e.singleValueContainer(); try c.encode("T\(Int(d.timeIntervalSince1970))") } })
  out.append(dec(Dates.self, #"{"when":"2001-09-09T01:46:40Z"}"#) { $0.dateDecodingStrategy = .iso8601 })
  out.append(dec(Dates.self, #"{"when":1000000000}"#) { $0.dateDecodingStrategy = .secondsSince1970 })
  out.append(dec(Dates.self, #"{"when":"bad"}"#) { $0.dateDecodingStrategy = .iso8601 })
  out.append(enc(Blob(data: Data([0, 1, 2, 250]))))
  out.append(enc(Blob(data: Data([0, 1, 2, 250]))) { $0.dataEncodingStrategy = .custom { d, e in var c = e.unkeyedContainer(); for b in d { try c.encode(b) } } })
  out.append(dec(Blob.self, #"{"data":"AAEC+g=="}"#))
  out.append(dec(Blob.self, #"{"data":"%%"}"#))
  out.append(enc(Floats(v: .infinity)))
  out.append(enc(Floats(v: .nan)) { $0.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan") })
  out.append(dec(Floats.self, #"{"v":"-inf"}"#) { $0.nonConformingFloatDecodingStrategy = .convertFromString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan") })
  out.append(enc([0.1, 1e20, 1e-7, 3.0, -0.0, 123456789.125]))
  out.append(enc([Float(0.1), 1.5]))
  out.append(enc(Unkeyed(values: [3, 1])))
  out.append(dec(Unkeyed.self, "[5,6,7]"))
  out.append(enc(Single(raw: "s\"q\n\u{1}é/")))
  out.append(enc(["b": 1, "a": 2, "B": 3]))
  out.append(enc([1: "one", 2: "two"]))
  out.append(enc(["x": [Point(x: 1, y: 2)]]))
  out.append(enc(Optional<Int>.none))
  out.append(enc("top"))
  out.append(enc([Int8.min, 0]) + " " + enc([UInt64.max]))
  out.append(dec(Person.self, #"{"first_name":"Bo","tags":[],"age":3}"#) { $0.keyDecodingStrategy = .convertFromSnakeCase })
  out.append(dec(Person.self, #"{"firstName":"Bo"}"#))
  out.append(dec(Person.self, #"{"firstName":"Bo","tags":[1]}"#))
  out.append(dec(Person.self, #"{"firstName":null,"tags":[]}"#))
  out.append(dec(Point.self, #"{"x":1,"y":"2"}"#))
  out.append(dec(Point.self, #"{"x":1,"y":2.5e1,"z":0}"#))
  out.append(dec(Int.self, "3.0"))
  out.append(dec(Int.self, "3.5"))
  out.append(dec(UInt8.self, "300"))
  out.append(dec(Double.self, "12"))
  out.append(dec(Bool.self, "1"))
  out.append(dec([String].self, #"["aé😀", "\/"]"#))
  out.append(dec([String: Int].self, #"{"a":1,}"#))
  out.append(dec([Int].self, "[1,2"))
  out.append(dec(Kind.self, #""beta_gamma""#) + " " + dec(Kind.self, #""nope""#))
  out.append(dec(Int.self, "  42  "))
  out.append(dec([Int?].self, "[1,null,3]"))
  out.append(dec(Decimal.self, "1.25") + " " + enc(Decimal(string: "3.10")!))
  out.append(enc(URL(string: "file:///tmp/a b")!) + " " + dec(URL.self, #""https://a.b/c""#))
  out.append(enc(UUID(uuidString: "E621E1F8-C36C-495A-93FC-0C247A3E6E5F")!))
  out.append(enc(Set([3])))
  // property lists
  let pe = PropertyListEncoder()
  pe.outputFormat = .xml
  if let x = try? pe.encode(Point(x: 1.5, y: -2)) { out.append(String(decoding: x, as: UTF8.self)) } else { out.append("plist failed") }
  pe.outputFormat = .binary
  if let b = try? pe.encode(["k": [1, 2]]), let back = try? PropertyListDecoder().decode([String: [Int]].self, from: b) { out.append("binary \(back) \(b.prefix(8).map { String($0) }.joined(separator: ","))") } else { out.append("binary failed") }
  var fmt = PropertyListSerialization.PropertyListFormat.openStep
  if let x = try? pe.encode(Point(x: 1, y: 2)), let back = try? PropertyListDecoder().decode(Point.self, from: x, format: &fmt) { out.append("format \(fmt == .binary) \(back)") } else { out.append("format failed") }
  return out
}

let expected_codbehaviour: [String] = [
  "{\"firstName\":\"Ann\",\"homeURL\":\"https:\\/\\/x.org\\/a?b=1\",\"tags\":[\"a\",\"b\"]}",
  "{\"first_name\":\"Ann\",\"home_url\":\"https:\\/\\/x.org\\/a?b=1\",\"tags\":[\"a\",\"b\"]}",
  "{\n  \"firstName\" : \"Ann\",\n  \"homeURL\" : \"https:\\/\\/x.org\\/a?b=1\",\n  \"tags\" : [\n    \"a\",\n    \"b\"\n  ]\n}",
  "{\"firstName\":\"Ann\",\"homeURL\":\"https://x.org/a?b=1\",\"tags\":[\"a\",\"b\"]}",
  "[\"alpha\",\"beta_gamma\"]",
  "[{\"circle\":{\"radius\":2}},{\"rect\":{\"_0\":1,\"_1\":2}},{\"empty\":{}}]",
  "[codbehaviour.Shape.circle(radius: 3.0), codbehaviour.Shape.rect(4.0, 5.0), codbehaviour.Shape.empty]",
  "{\"A\":1,\"b\":\"q\"}",
  "Custom(a: -1, b: \"z\")",
  "{\"id\":7,\"meta\":{\"inner\":{\"a\":2,\"k\":1}}}",
  "Nested(id: 7, inner: [\"z\": 9])",
  "{\"extra\":\"x\",\"super\":{\"base\":1}}",
  "derived y 5",
  "{\"when\":21692800.5}",
  "{\"when\":1000000000.5}",
  "{\"when\":1000000000500}",
  "{\"when\":\"2001-09-09T01:46:40Z\"}",
  "{\"when\":\"T1000000000\"}",
  "Dates(when: 2001-09-09 01:46:40 +0000)",
  "Dates(when: 2001-09-09 01:46:40 +0000)",
  "error dataCorrupted at ",
  "{\"data\":\"AAEC+g==\"}",
  "{\"data\":[0,1,2,250]}",
  "Blob(data: 4 bytes)",
  "error dataCorrupted at data",
  "error invalidValue inf at [\"v\"]",
  "{\"v\":\"nan\"}",
  "Floats(v: -inf)",
  "[0.1,1e+20,1e-07,3,-0,123456789.125]",
  "[0.1,1.5]",
  "[3,1,null]",
  "Unkeyed(values: [5, 6, 7])",
  "\"s\\\"q\\n\\u0001é\\/\"",
  "{\"B\":3,\"a\":2,\"b\":1}",
  "{\"1\":\"one\",\"2\":\"two\"}",
  "{\"x\":[{\"x\":1,\"y\":2}]}",
  "null",
  "\"top\"",
  "[-128,0] [18446744073709551615]",
  "Person(firstName: \"Bo\", age: Optional(3), tags: [], homeURL: nil)",
  "error keyNotFound tags at ",
  "error typeMismatch String at tags.[0]",
  "error valueNotFound String at firstName",
  "error typeMismatch Double at y",
  "Point(x: 1.0, y: 25.0)",
  "3",
  "error dataCorrupted at ",
  "error dataCorrupted at ",
  "12.0",
  "error typeMismatch Bool at ",
  "[\"aé😀\", \"/\"]",
  "[\"a\": 1]",
  "error dataCorrupted at ",
  "betaGamma error dataCorrupted at ",
  "42",
  "[Optional(1), nil, Optional(3)]",
  "1.25 3.1",
  "\"file:\\/\\/\\/tmp\\/a%20b\" https://a.b/c",
  "\"E621E1F8-C36C-495A-93FC-0C247A3E6E5F\"",
  "[3]",
  "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n<plist version=\"1.0\">\n<dict>\n\t<key>x</key>\n\t<real>1.5</real>\n\t<key>y</key>\n\t<real>-2</real>\n</dict>\n</plist>\n",
  "binary [\"k\": [1, 2]] 98,112,108,105,115,116,48,48",
  "format true Point(x: 1.0, y: 2.0)",
]

@_silgen_name("swl_codbehaviour_all") public func codbehaviourAll() -> Int {
  let got = codableCases()
  if got.count != expected_codbehaviour.count {
    print("codbehaviour: \(got.count) cases, \(expected_codbehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_codbehaviour).enumerated() where g != e {
    print("codbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
