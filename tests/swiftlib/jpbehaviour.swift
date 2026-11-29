// The JSON parser behind JSONDecoder: escapes, surrogate pairs, numbers,\nwhitespace, repeated keys and malformed documents (expected from\nswift-foundation, whose JSON coders macOS 14 and later use).
import Foundation

func jpbehaviourCases() -> [String] {
  var out: [String] = []
  func describe(_ e: Error) -> String {
    guard let d = e as? DecodingError else { return "other" }
    switch d {
    case .dataCorrupted(let c): return "dataCorrupted [\(c.codingPath.map { $0.stringValue }.joined(separator: "/"))] \(c.debugDescription)"
    case .typeMismatch(let t, let c): return "typeMismatch \(t) \(c.debugDescription)"
    case .valueNotFound(let t, let c): return "valueNotFound \(t) \(c.debugDescription)"
    case .keyNotFound(let k, _): return "keyNotFound \(k.stringValue)"
    @unknown default: return "unknown"
    }
  }
  func run<T: Decodable>(_ type: T.Type, _ text: String) {
    do { out.append("ok " + String(reflecting: try JSONDecoder().decode(type, from: Data(text.utf8)))) } catch { out.append(describe(error)) }
  }
  run(String.self, #""a\"b\\c\/d\b\f\n\r\t""#)
  run(String.self, #""é中😀""#)
  run(String.self, #""\ud83d""#)
  run(String.self, #""\ude00""#)
  run(String.self, #""\ud83d\u0041""#)
  run(String.self, #""\ud83dx""#)
  run(String.self, #""\uZZZZ""#)
  run(String.self, "\"tab\there\"")
  run(String.self, #""é😀""#)
  run([Int].self, " [ 1 , 2 ,3 ] \n")
  run([Int].self, "[1,2,]")
  run([Int].self, "[1 2]")
  run([String: Int].self, #"{"a":1,"a":2}"#)
  run([String: Int].self, #"{"a":1,}"#)
  run([String: Int].self, #"{a:1}"#)
  run([Double].self, "[0, -0, 1.5e3, 1E-2, -2.25, 123456789012345678]")
  run([Double].self, "[01]")
  run([Double].self, "[-01]")
  run([Double].self, "[0, -0.5, 0.25]")
  run([Double].self, "[0e1]")
  run([Double].self, "[-]")
  run([Double].self, "[1.]")
  run([Double].self, "[.5]")
  run([Double].self, "[+1]")
  run([Int].self, "[9223372036854775807, -9223372036854775808]")
  run([Int].self, "[9223372036854775808]")
  run([Bool].self, "[true,false]")
  run([Bool].self, "[True]")
  run(Int.self, "")
  run(Int.self, "1 2")
  run([Int].self, "[1]x")
  run(String.self, "\"unterminated")
  run([[[[Int]]]].self, "[[[[1]]]]")
  // (dictionaries print in their hash's order: compared sorted)
  if let d = try? JSONDecoder().decode([String: [String: Int]].self, from: Data(#"{"a":{"b":1},"c":{}}"#.utf8)) {
    out.append(d.keys.sorted().map { "\($0)=\(d[$0]!.count)" }.joined(separator: ","))
  } else {
    out.append("nested dictionaries failed")
  }
  run(Int.self, "  42  ")
  run(String.self, "\u{FEFF}\"bom\"")
  return out
}

let expected_jpbehaviour: [String] = [
  "ok \"a\\\"b\\\\c/d\\u{08}\\u{0C}\\n\\r\\t\"",
  "ok \"é中😀\"",
  "dataCorrupted [] The given data was not valid JSON.",
  "dataCorrupted [] The given data was not valid JSON.",
  "dataCorrupted [] The given data was not valid JSON.",
  "dataCorrupted [] The given data was not valid JSON.",
  "dataCorrupted [] The given data was not valid JSON.",
  "dataCorrupted [] The given data was not valid JSON.",
  "ok \"é😀\"",
  "ok [1, 2, 3]",
  "ok [1, 2]",
  "dataCorrupted [] The given data was not valid JSON.",
  "ok [\"a\": 1]",
  "ok [\"a\": 1]",
  "dataCorrupted [] The given data was not valid JSON.",
  "ok [0.0, -0.0, 1500.0, 0.01, -2.25, 1.2345678901234568e+17]",
  "dataCorrupted [] The given data was not valid JSON.",
  "dataCorrupted [] The given data was not valid JSON.",
  "ok [0.0, -0.5, 0.25]",
  "dataCorrupted [] The given data was not valid JSON.",
  "dataCorrupted [] The given data was not valid JSON.",
  "dataCorrupted [] The given data was not valid JSON.",
  "dataCorrupted [] The given data was not valid JSON.",
  "dataCorrupted [] The given data was not valid JSON.",
  "ok [9223372036854775807, -9223372036854775808]",
  "dataCorrupted [] The given data was not valid JSON.",
  "ok [true, false]",
  "dataCorrupted [] The given data was not valid JSON.",
  "dataCorrupted [] The given data was not valid JSON.",
  "dataCorrupted [] The given data was not valid JSON.",
  "dataCorrupted [] The given data was not valid JSON.",
  "dataCorrupted [] The given data was not valid JSON.",
  "ok [[[[1]]]]",
  "a=1,c=0",
  "ok 42",
  "ok \"bom\"",
]


@_silgen_name("swl_jpbehaviour_all") public func jpbehaviourAll() -> Int {
  let got = jpbehaviourCases()
  if got.count != expected_jpbehaviour.count {
    print("jpbehaviour: \(got.count) cases, \(expected_jpbehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_jpbehaviour).enumerated() where g != e {
    print("jpbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
