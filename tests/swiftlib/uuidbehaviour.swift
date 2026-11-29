// UUID and JSON date differential test: UUID parsing and printing, ordering,
// coding; JSONEncoder/JSONDecoder date strategies and ISO 8601 inputs.
// Expected values from Swift 6.3 with swift-foundation.
import Foundation

struct UubStamp: Codable { let at: Date }

func uubCases() -> [String] {
  var r: [String] = []
  for s in ["E621E1F8-C36C-495A-93FC-0C247A3E6E5F", "e621e1f8-c36c-495a-93fc-0c247a3e6e5f", "E621E1F8C36C495A93FC0C247A3E6E5F",
            "{E621E1F8-C36C-495A-93FC-0C247A3E6E5F}", "E621E1F8-C36C-495A-93FC-0C247A3E6E5", "", "zzzzzzzz-c36c-495a-93fc-0c247a3e6e5f"] {
    let u = UUID(uuidString: s)
    r.append("\(s) -> \(u?.uuidString ?? "nil") \(u.map { "\($0)" } ?? "") \(u.map { String(describing: $0.hashValue != 0) } ?? "")")
  }
  let a = UUID(uuidString: "E621E1F8-C36C-495A-93FC-0C247A3E6E5F")!, b = UUID(uuidString: "e621e1f8-c36c-495a-93fc-0c247a3e6e5f")!
  r.append("\(a == b) \(a < UUID(uuidString: "F621E1F8-C36C-495A-93FC-0C247A3E6E5F")!)")
  let enc = JSONEncoder(); enc.outputFormatting = .sortedKeys
  r.append(String(data: try! enc.encode([a]), encoding: .utf8)!)
  r.append(String(describing: try? JSONDecoder().decode([UUID].self, from: Data("[\"e621e1f8-c36c-495a-93fc-0c247a3e6e5f\"]".utf8))))
  let fresh = UUID()
  r.append("\(fresh.uuidString.count) \(fresh.uuidString == fresh.uuidString.uppercased()) \(Array(fresh.uuidString)[14]) \(fresh != UUID())")
  // date strategies
  let d = Date(timeIntervalSince1970: 1_700_000_000.5)
  let strategies: [(String, JSONEncoder.DateEncodingStrategy, JSONDecoder.DateDecodingStrategy)] = [
    ("default", .deferredToDate, .deferredToDate), ("secs", .secondsSince1970, .secondsSince1970),
    ("ms", .millisecondsSince1970, .millisecondsSince1970), ("iso", .iso8601, .iso8601)]
  for (name, e, dcs) in strategies {
    let en = JSONEncoder(); en.dateEncodingStrategy = e
    let data = try! en.encode(UubStamp(at: d))
    let de = JSONDecoder(); de.dateDecodingStrategy = dcs
    let back = try? de.decode(UubStamp.self, from: data)
    r.append("\(name): \(String(data: data, encoding: .utf8)!) -> \(back.map { "\($0.at.timeIntervalSince1970)" } ?? "nil")")
  }
  let iso = JSONDecoder(); iso.dateDecodingStrategy = .iso8601
  for s in ["2023-11-14T22:13:20Z", "2023-11-14T22:13:20.5Z", "2023-11-14T23:13:20+01:00", "2023-11-14"] {
    r.append("\(s): \(String(describing: (try? iso.decode(UubStamp.self, from: Data("{\"at\":\"\(s)\"}".utf8)))?.at.timeIntervalSince1970))")
  }
  return r
}

let expected_uuidbehaviour: [String] = [
  "E621E1F8-C36C-495A-93FC-0C247A3E6E5F -> E621E1F8-C36C-495A-93FC-0C247A3E6E5F E621E1F8-C36C-495A-93FC-0C247A3E6E5F true",
  "e621e1f8-c36c-495a-93fc-0c247a3e6e5f -> E621E1F8-C36C-495A-93FC-0C247A3E6E5F E621E1F8-C36C-495A-93FC-0C247A3E6E5F true",
  "E621E1F8C36C495A93FC0C247A3E6E5F -> nil  ",
  "{E621E1F8-C36C-495A-93FC-0C247A3E6E5F} -> nil  ",
  "E621E1F8-C36C-495A-93FC-0C247A3E6E5 -> nil  ",
  " -> nil  ",
  "zzzzzzzz-c36c-495a-93fc-0c247a3e6e5f -> nil  ",
  "true true",
  "[\"E621E1F8-C36C-495A-93FC-0C247A3E6E5F\"]",
  "Optional([E621E1F8-C36C-495A-93FC-0C247A3E6E5F])",
  "36 true 4 true",
  "default: {\"at\":721692800.5} -> 1700000000.5",
  "secs: {\"at\":1700000000.5} -> 1700000000.5",
  "ms: {\"at\":1700000000500} -> 1700000000.5",
  "iso: {\"at\":\"2023-11-14T22:13:20Z\"} -> 1700000000.0",
  "2023-11-14T22:13:20Z: Optional(1700000000.0)",
  "2023-11-14T22:13:20.5Z: Optional(1700000000.5)",
  "2023-11-14T23:13:20+01:00: Optional(1700000000.0)",
  "2023-11-14: nil",
]


@_silgen_name("swl_uuidbehaviour_all") public func uuidbehaviourAll() -> Int {
  let got = uubCases()
  if got.count != expected_uuidbehaviour.count {
    print("uuidbehaviour: \(got.count) cases, \(expected_uuidbehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_uuidbehaviour).enumerated() where g != e {
    print("uuidbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
