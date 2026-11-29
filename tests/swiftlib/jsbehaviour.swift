// JSONEncoder and JSONDecoder strategies: dates (ISO 8601 strictness\nincluded), data, key conversion and custom keys, non-conforming floats,\nURLs, and how coding errors describe themselves (expected from\nswift-foundation, whose JSON coders macOS 14 and later use, and Swift 6.2).
import Foundation

struct JSDated: Codable { var when: Date; var blob: Data; var someLongName: Int; var url: URL? }
struct JSFloats: Codable { var a: Double; var b: Float }
struct JSSnake: Codable { var userID: Int; var htmlTitle: String; var _private: Int; var already_snake: Int; var aB: Int }

func jsbehaviourCases() -> [String] {
  var out: [String] = []
  func enc<T: Encodable>(_ v: T, _ setup: (JSONEncoder) -> Void) {
    let e = JSONEncoder(); e.outputFormatting = [.sortedKeys]; setup(e)
    do { out.append(String(decoding: try e.encode(v), as: UTF8.self)) } catch { out.append("error \(type(of: error))") }
  }
  func dec<T: Decodable>(_ t: T.Type, _ text: String, _ setup: (JSONDecoder) -> Void, _ show: (T) -> String) {
    let d = JSONDecoder(); setup(d)
    do { out.append(show(try d.decode(t, from: Data(text.utf8)))) } catch {
      if case DecodingError.dataCorrupted(let c) = error { out.append("dataCorrupted [\(c.codingPath.map { $0.stringValue }.joined(separator: "/"))] \(c.debugDescription)") }
      else if case DecodingError.keyNotFound(let k, _) = error { out.append("keyNotFound \(k.stringValue)") }
      else { out.append("error \(error)") }
    }
  }
  let v = JSDated(when: Date(timeIntervalSince1970: 1_700_000_000.5), blob: Data([0, 1, 2, 250, 255]), someLongName: 3, url: URL(string: "https://example.com/a?b=c"))
  enc(v) { _ in }
  enc(v) { $0.dateEncodingStrategy = .secondsSince1970 }
  enc(v) { $0.dateEncodingStrategy = .millisecondsSince1970 }
  enc(v) { $0.dateEncodingStrategy = .iso8601; $0.dataEncodingStrategy = .deferredToData }
  enc(v) { $0.dateEncodingStrategy = .custom { d, e in var c = e.singleValueContainer(); try c.encode("T\(Int(d.timeIntervalSince1970))") } }
  enc(v) { $0.dataEncodingStrategy = .custom { d, e in var c = e.unkeyedContainer(); try c.encode(d.count) } }
  enc(v) { $0.keyEncodingStrategy = .convertToSnakeCase }
  enc(v) { $0.keyEncodingStrategy = .custom { path in AnyKeyX(path.last!.stringValue.uppercased()) } }
  enc(JSSnake(userID: 1, htmlTitle: "t", _private: 2, already_snake: 3, aB: 4)) { $0.keyEncodingStrategy = .convertToSnakeCase }
  enc(JSFloats(a: .infinity, b: .nan)) { _ in }
  enc(JSFloats(a: -.infinity, b: .nan)) { $0.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "+inf", negativeInfinity: "-inf", nan: "nan") }
  enc(JSFloats(a: 0.1, b: 0.1)) { _ in }
  enc(Date(timeIntervalSince1970: 0)) { $0.dateEncodingStrategy = .iso8601 }
  let iso = #"{"when":"2023-11-14T22:13:20Z","blob":"AAEC+v8=","someLongName":3}"#
  dec(JSDated.self, iso, { $0.dateDecodingStrategy = .iso8601 }) { "\($0.when.timeIntervalSince1970) \(Array($0.blob)) \($0.someLongName) \($0.url.map { $0.absoluteString } ?? "nil")" }
  dec(JSDated.self, #"{"when":"2023-11-14T22:13:20.5Z","blob":"AAEC+v8=","someLongName":3}"#, { $0.dateDecodingStrategy = .iso8601 }) { "\($0.when.timeIntervalSince1970)" }
  dec(JSDated.self, #"{"when":"2023-11-14 22:13:20","blob":"AAEC+v8=","someLongName":3}"#, { $0.dateDecodingStrategy = .iso8601 }) { "\($0.when.timeIntervalSince1970)" }
  dec(JSDated.self, #"{"when":1700000000,"blob":"!!","someLongName":3}"#, { $0.dateDecodingStrategy = .secondsSince1970 }) { "\($0.when.timeIntervalSince1970)" }
  dec(JSDated.self, #"{"when":1700000000500,"blob":[1,2],"some_long_name":3}"#, { $0.dateDecodingStrategy = .millisecondsSince1970; $0.dataDecodingStrategy = .deferredToData; $0.keyDecodingStrategy = .convertFromSnakeCase }) { "\($0.when.timeIntervalSince1970) \(Array($0.blob)) \($0.someLongName)" }
  dec(JSSnake.self, #"{"user_id":1,"html_title":"t","_private":2,"already_snake":3,"a_b":4}"#, { $0.keyDecodingStrategy = .convertFromSnakeCase }) { "\($0.userID) \($0.htmlTitle) \($0._private) \($0.already_snake) \($0.aB)" }
  dec(JSFloats.self, #"{"a":"+inf","b":"nan"}"#, { $0.nonConformingFloatDecodingStrategy = .convertFromString(positiveInfinity: "+inf", negativeInfinity: "-inf", nan: "nan") }) { "\($0.a) \($0.b)" }
  dec(JSFloats.self, #"{"a":"+inf","b":1}"#, { _ in }) { "\($0.a) \($0.b)" }
  dec(JSDated.self, #"{"when":"x","blob":"AAEC","someLongName":3,"url":"https://a.b/c"}"#, { $0.dateDecodingStrategy = .custom { d in let s = try d.singleValueContainer().decode(String.self); return Date(timeIntervalSince1970: Double(s.count)) } }) { "\($0.when.timeIntervalSince1970) \($0.url!.absoluteString)" }
  dec(JSDated.self, #"{"when":0,"blob":"AAEC","someLongName":3,"url":"not a url with spaces"}"#, { _ in }) { "\($0.url.map { $0.absoluteString } ?? "nil")" }
  struct W: Decodable { var d: Date }
  let isoDecoder = JSONDecoder(); isoDecoder.dateDecodingStrategy = .iso8601
  for t in ["2023-11-14T22:13:20Z", "2023-11-14t22:13:20z", "2023-11-14T22:13:20", "2023-11-14 22:13:20Z",
            "2023-11-14T22:13:20+01:00", "2023-11-14T22:13:20+0100", "2023-11-14T22:13:20,5Z", "2023-11-14T22:13Z",
            "20231114T221320Z", "2023-11-14", "2023-11-14T22:13:20-00:30", "2023-02-30T00:00:00Z", "2023-11-14T25:00:00Z"] {
    let w = try? isoDecoder.decode(W.self, from: Data("{\"d\":\"\(t)\"}".utf8))
    out.append("\(t) \(w.map { "\($0.d.timeIntervalSince1970)" } ?? "rejected")")
  }
  // how the errors describe themselves (Swift 6.2)
  struct JSKey: CodingKey { var stringValue: String; var intValue: Int?
    init(_ s: String) { stringValue = s }; init(i: Int) { stringValue = "Index \(i)"; intValue = i }
    init?(stringValue: String) { self.init(stringValue) }; init?(intValue: Int) { self.init(i: intValue) } }
  struct JSUnderlying: Error {}
  let p: [any CodingKey] = [JSKey("a"), JSKey(i: 2), JSKey("b c")]
  let errors: [Error] = [
    DecodingError.typeMismatch(Int.self, .init(codingPath: p, debugDescription: "desc")),
    DecodingError.typeMismatch(Int.self, .init(codingPath: [], debugDescription: "")),
    DecodingError.valueNotFound(String.self, .init(codingPath: p, debugDescription: "desc", underlyingError: JSUnderlying())),
    DecodingError.keyNotFound(JSKey("k"), .init(codingPath: p, debugDescription: "desc")),
    DecodingError.dataCorrupted(.init(codingPath: [JSKey(i: 0)], debugDescription: "")),
    EncodingError.invalidValue(1.5, .init(codingPath: p, debugDescription: "desc")),
    EncodingError.invalidValue("s", .init(codingPath: [], debugDescription: "", underlyingError: JSUnderlying())),
  ]
  for e in errors { out.append("\(e)") }
  return out
}
struct AnyKeyX: CodingKey { var stringValue: String; var intValue: Int? { nil }; init(_ s: String) { stringValue = s }; init?(stringValue: String) { self.stringValue = stringValue }; init?(intValue: Int) { nil } }

let expected_jsbehaviour: [String] = [
  "{\"blob\":\"AAEC+v8=\",\"someLongName\":3,\"url\":\"https:\\/\\/example.com\\/a?b=c\",\"when\":721692800.5}",
  "{\"blob\":\"AAEC+v8=\",\"someLongName\":3,\"url\":\"https:\\/\\/example.com\\/a?b=c\",\"when\":1700000000.5}",
  "{\"blob\":\"AAEC+v8=\",\"someLongName\":3,\"url\":\"https:\\/\\/example.com\\/a?b=c\",\"when\":1700000000500}",
  "{\"blob\":[0,1,2,250,255],\"someLongName\":3,\"url\":\"https:\\/\\/example.com\\/a?b=c\",\"when\":\"2023-11-14T22:13:20Z\"}",
  "{\"blob\":\"AAEC+v8=\",\"someLongName\":3,\"url\":\"https:\\/\\/example.com\\/a?b=c\",\"when\":\"T1700000000\"}",
  "{\"blob\":[5],\"someLongName\":3,\"url\":\"https:\\/\\/example.com\\/a?b=c\",\"when\":721692800.5}",
  "{\"blob\":\"AAEC+v8=\",\"some_long_name\":3,\"url\":\"https:\\/\\/example.com\\/a?b=c\",\"when\":721692800.5}",
  "{\"BLOB\":\"AAEC+v8=\",\"SOMELONGNAME\":3,\"URL\":\"https:\\/\\/example.com\\/a?b=c\",\"WHEN\":721692800.5}",
  "{\"_private\":2,\"a_b\":4,\"already_snake\":3,\"html_title\":\"t\",\"user_id\":1}",
  "error EncodingError",
  "{\"a\":\"-inf\",\"b\":\"nan\"}",
  "{\"a\":0.1,\"b\":0.1}",
  "\"1970-01-01T00:00:00Z\"",
  "1700000000.0 [0, 1, 2, 250, 255] 3 nil",
  "1700000000.5",
  "dataCorrupted [] Expected date string to be ISO8601-formatted.",
  "dataCorrupted [blob] Encountered Data is not valid Base64.",
  "1700000000.5 [1, 2] 3",
  "keyNotFound userID",
  "inf nan",
  "error DecodingError.typeMismatch: expected value of type Double. Path: a. Debug description: Expected to decode Double but found a string instead.",
  "1.0 https://a.b/c",
  "not%20a%20url%20with%20spaces",
  "2023-11-14T22:13:20Z 1700000000.0",
  "2023-11-14t22:13:20z rejected",
  "2023-11-14T22:13:20 rejected",
  "2023-11-14 22:13:20Z rejected",
  "2023-11-14T22:13:20+01:00 1699996400.0",
  "2023-11-14T22:13:20+0100 1699996400.0",
  "2023-11-14T22:13:20,5Z rejected",
  "2023-11-14T22:13Z rejected",
  "20231114T221320Z rejected",
  "2023-11-14 rejected",
  "2023-11-14T22:13:20-00:30 1700001800.0",
  "2023-02-30T00:00:00Z 1677715200.0",
  "2023-11-14T25:00:00Z 1700010000.0",
  "DecodingError.typeMismatch: expected value of type Int. Path: a[2].b c. Debug description: desc",
  "DecodingError.typeMismatch: expected value of type Int",
  "DecodingError.valueNotFound: Expected value of type String but found null instead. Path: a[2].b c. Debug description: desc. Underlying error: JSUnderlying()",
  "DecodingError.keyNotFound: Key \'k\' not found in keyed decoding container. Path: a[2].b c. Debug description: desc",
  "DecodingError.dataCorrupted: Data was corrupted. Path: [0]",
  "EncodingError.invalidValue: 1.5 (Double). Path: a[2].b c. Debug description: desc",
  "EncodingError.invalidValue: \"s\" (String). Underlying error: JSUnderlying()",
]


@_silgen_name("swl_jsbehaviour_all") public func jsbehaviourAll() -> Int {
  let got = jsbehaviourCases()
  if got.count != expected_jsbehaviour.count {
    print("jsbehaviour: \(got.count) cases, \(expected_jsbehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_jsbehaviour).enumerated() where g != e {
    print("jsbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
