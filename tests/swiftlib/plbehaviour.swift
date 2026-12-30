// PropertyListEncoder and PropertyListDecoder: XML output, binary and XML\nround trips, top-level values, and decoding errors (expected from\nswift-foundation, which macOS 14 and later use).
import Foundation

struct PLInner: Codable, Equatable { var n: Int; var s: String? }
struct PLOuter: Codable, Equatable {
  var name: String; var count: Int; var ratio: Double; var flag: Bool; var when: Date; var blob: Data
  var list: [PLInner]; var map: [String: Int]; var nothing: Int?; var u8: UInt8; var f: Float
}

func plbehaviourCases() -> [String] {
  var out: [String] = []
  let v = PLOuter(name: "a <&> \"q\" é", count: -3, ratio: 0.1, flag: true, when: Date(timeIntervalSince1970: 1_700_000_000.25),
                  blob: Data([0, 1, 2, 250]), list: [PLInner(n: 1, s: nil), PLInner(n: 2, s: "x")], map: ["k": 1],
                  nothing: nil, u8: 200, f: 1.5)
  let xml = PropertyListEncoder(); xml.outputFormat = .xml
  if let d = try? xml.encode(v) { out.append(String(decoding: d, as: UTF8.self)) } else { out.append("xml failed") }
  let bin = PropertyListEncoder(); bin.outputFormat = .binary
  if let d = try? bin.encode(v) {
    out.append("binary \(d.prefix(8).map { String($0) }.joined(separator: " "))")
    var format = PropertyListSerialization.PropertyListFormat.xml
    let back = try? PropertyListDecoder().decode(PLOuter.self, from: d, format: &format)
    out.append("binary round trip \(back == v) \(format == .binary)")
  } else { out.append("binary failed") }
  if let d = try? xml.encode(v) {
    var format = PropertyListSerialization.PropertyListFormat.binary
    let back = try? PropertyListDecoder().decode(PLOuter.self, from: d, format: &format)
    out.append("xml round trip \(back == v) \(format == .xml)")
  }
  // top-level values and failures
  struct PLDeep: Encodable { var a: [[[[[[[[[[Data]]]]]]]]]]; var r: [Double]; var f: Float; var e: [Int]; var m: [String: Int]; var k: [String: String] }
  if let d = try? xml.encode(PLDeep(a: [[[[[[[[[[Data(repeating: 200, count: 80)]]]]]]]]]], r: [0.1, 1e20, 1e-7, 3, -0.0, 123456.789],
                                   f: 0.1, e: [], m: [:], k: ["<&>\"'": "<&>\"'"])) {
    out.append(String(decoding: d, as: UTF8.self))
  }
  for value in [AnyEnc(1), AnyEnc("s"), AnyEnc(true), AnyEnc(Date(timeIntervalSince1970: 0)), AnyEnc(Data([1])), AnyEnc([1, 2]), AnyEnc(["a": true])] {
    if let d = try? xml.encode(value) { out.append(String(decoding: d, as: UTF8.self)) } else { out.append("top-level failed") }
  }
  func dec<T: Decodable>(_ t: T.Type, _ text: String, binary: Bool = false) {
    var data = Data(text.utf8)
    if binary, let obj = try? PropertyListSerialization.propertyList(from: data, format: nil),
       let b = try? PropertyListSerialization.data(fromPropertyList: obj, format: .binary, options: 0) { data = b }
    do { out.append("ok \(String(reflecting: try PropertyListDecoder().decode(t, from: data)))") } catch {
      switch error {
      case DecodingError.typeMismatch(let t, let c): out.append("typeMismatch \(t) [\(c.codingPath.map { $0.stringValue }.joined(separator: "/"))] \(c.debugDescription)")
      case DecodingError.valueNotFound(let t, let c): out.append("valueNotFound \(t) [\(c.codingPath.map { $0.stringValue }.joined(separator: "/"))] \(c.debugDescription)")
      case DecodingError.keyNotFound(let k, let c): out.append("keyNotFound \(k.stringValue) [\(c.codingPath.map { $0.stringValue }.joined(separator: "/"))] \(c.debugDescription)")
      case DecodingError.dataCorrupted(let c): out.append("dataCorrupted [\(c.codingPath.map { $0.stringValue }.joined(separator: "/"))] \(c.debugDescription)")
      default: out.append("other")
      }
    }
  }
  let head = #"<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0">"#
  dec(PLInner.self, head + "<dict><key>n</key><integer>4</integer></dict></plist>")
  dec(PLInner.self, head + "<dict><key>n</key><string>4</string></dict></plist>")
  dec(PLInner.self, head + "<dict><key>s</key><string>x</string></dict></plist>")
  dec([Int].self, head + "<array><integer>1</integer><real>2.5</real></array></plist>")
  dec([Double].self, head + "<array><integer>1</integer><real>2.5</real></array></plist>")
  dec(Int.self, head + "<string>x</string></plist>")
  dec(Int.self, "not a plist")
  dec(Bool.self, head + "<true/></plist>")
  // (an XML document names the line of a too-large integer; binary ones are compared)
  dec(UInt8.self, head + "<integer>300</integer></plist>", binary: true)
  dec(Int.self, head + "<real>2.5</real></plist>", binary: true)
  dec(Int.self, head + "<real>2.0</real></plist>")
  dec(Float.self, head + "<real>1e300</real></plist>", binary: true)
  dec(Float.self, head + "<real>1e300</real></plist>")
  dec(Double.self, head + "<integer>3</integer></plist>")
  dec(Bool.self, head + "<integer>1</integer></plist>")
  dec(String.self, head + "<real>1.5</real></plist>")
  dec(Int.self, head + "<date>2020-01-01T00:00:00Z</date></plist>")
  dec(Int.self, head + "<data>AA==</data></plist>")
  let largest = "<plist version=\"1.0\"><array><integer>18446744073709551615</integer></array></plist>"
  for binary in [false, true] {
    dec([UInt64].self, largest, binary: binary)
    dec([Int64].self, largest, binary: binary)
  }
  for format in [PropertyListSerialization.PropertyListFormat.xml, .binary] {
    let coder = PropertyListEncoder(); coder.outputFormat = format
    out.append("largest \((try? PropertyListDecoder().decode([UInt64].self, from: coder.encode([UInt64.max]))) == [UInt64.max])")
  }
  return out
}
struct AnyEnc: Encodable { let f: (Encoder) throws -> Void; init<T: Encodable>(_ v: T) { f = v.encode }; func encode(to encoder: Encoder) throws { try f(encoder) } }

let expected_plbehaviour: [String] = [
  "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n<plist version=\"1.0\">\n<dict>\n\t<key>blob</key>\n\t<data>\n\tAAEC+g==\n\t</data>\n\t<key>count</key>\n\t<integer>-3</integer>\n\t<key>f</key>\n\t<real>1.5</real>\n\t<key>flag</key>\n\t<true/>\n\t<key>list</key>\n\t<array>\n\t\t<dict>\n\t\t\t<key>n</key>\n\t\t\t<integer>1</integer>\n\t\t</dict>\n\t\t<dict>\n\t\t\t<key>n</key>\n\t\t\t<integer>2</integer>\n\t\t\t<key>s</key>\n\t\t\t<string>x</string>\n\t\t</dict>\n\t</array>\n\t<key>map</key>\n\t<dict>\n\t\t<key>k</key>\n\t\t<integer>1</integer>\n\t</dict>\n\t<key>name</key>\n\t<string>a &lt;&amp;&gt; \"q\" é</string>\n\t<key>ratio</key>\n\t<real>0.1</real>\n\t<key>u8</key>\n\t<integer>200</integer>\n\t<key>when</key>\n\t<date>2023-11-14T22:13:20Z</date>\n</dict>\n</plist>\n",
  "binary 98 112 108 105 115 116 48 48",
  "binary round trip true true",
  "xml round trip false true",
  "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n<plist version=\"1.0\">\n<dict>\n\t<key>a</key>\n\t<array>\n\t\t<array>\n\t\t\t<array>\n\t\t\t\t<array>\n\t\t\t\t\t<array>\n\t\t\t\t\t\t<array>\n\t\t\t\t\t\t\t<array>\n\t\t\t\t\t\t\t\t<array>\n\t\t\t\t\t\t\t\t\t<array>\n\t\t\t\t\t\t\t\t\t\t<array>\n\t\t\t\t\t\t\t\t\t\t\t<data>\n\t\t\t\t\t\t\t\tyMjIyMjIyMjI\n\t\t\t\t\t\t\t\tyMjIyMjIyMjI\n\t\t\t\t\t\t\t\tyMjIyMjIyMjI\n\t\t\t\t\t\t\t\tyMjIyMjIyMjI\n\t\t\t\t\t\t\t\tyMjIyMjIyMjI\n\t\t\t\t\t\t\t\tyMjIyMjIyMjI\n\t\t\t\t\t\t\t\tyMjIyMjIyMjI\n\t\t\t\t\t\t\t\tyMjIyMjIyMjI\n\t\t\t\t\t\t\t\tyMjIyMjIyMg=\n\t\t\t\t\t\t\t\t\t\t\t</data>\n\t\t\t\t\t\t\t\t\t\t</array>\n\t\t\t\t\t\t\t\t\t</array>\n\t\t\t\t\t\t\t\t</array>\n\t\t\t\t\t\t\t</array>\n\t\t\t\t\t\t</array>\n\t\t\t\t\t</array>\n\t\t\t\t</array>\n\t\t\t</array>\n\t\t</array>\n\t</array>\n\t<key>e</key>\n\t<array/>\n\t<key>f</key>\n\t<real>0.10000000149011612</real>\n\t<key>k</key>\n\t<dict>\n\t\t<key>&lt;&amp;&gt;\"\'</key>\n\t\t<string>&lt;&amp;&gt;\"\'</string>\n\t</dict>\n\t<key>m</key>\n\t<dict/>\n\t<key>r</key>\n\t<array>\n\t\t<real>0.1</real>\n\t\t<real>1e+20</real>\n\t\t<real>1e-07</real>\n\t\t<real>3</real>\n\t\t<real>-0</real>\n\t\t<real>123456.789</real>\n\t</array>\n</dict>\n</plist>\n",
  "top-level failed",
  "top-level failed",
  "top-level failed",
  "top-level failed",
  "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n<plist version=\"1.0\">\n<array>\n\t<integer>1</integer>\n</array>\n</plist>\n",
  "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n<plist version=\"1.0\">\n<array>\n\t<integer>1</integer>\n\t<integer>2</integer>\n</array>\n</plist>\n",
  "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n<plist version=\"1.0\">\n<dict>\n\t<key>a</key>\n\t<true/>\n</dict>\n</plist>\n",
  "ok plbehaviour.PLInner(n: 4, s: nil)",
  "typeMismatch Int [n] Expected to decode Int but found a string instead.",
  "keyNotFound n [] No value associated with key CodingKeys(stringValue: \"n\", intValue: nil) (\"n\").",
  "dataCorrupted [Index 1] Parsed property list number <2.5> does not fit in Int.",
  "ok [1.0, 2.5]",
  "typeMismatch Int [] Expected to decode Int but found a string instead.",
  "dataCorrupted [] The given data was not a valid property list.",
  "ok true",
  "dataCorrupted [] Parsed property list number <300> does not fit in UInt8.",
  "dataCorrupted [] Property list number <2.5> does not fit in Int.",
  "ok 2",
  "dataCorrupted [] Property list number <1e+300> does not fit in Float.",
  "ok inf",
  "ok 3.0",
  "typeMismatch Bool [] Expected to decode Bool but found an integer instead.",
  "typeMismatch String [] Expected to decode String but found a real number instead.",
  "typeMismatch Int [] Expected to decode Int but found a date instead.",
  "typeMismatch Int [] Expected to decode Int but found a data value instead.",
  "ok [18446744073709551615]",
  "dataCorrupted [Index 0] Parsed property list number <18446744073709551615> does not fit in Int64.",
  "ok [18446744073709551615]",
  "dataCorrupted [Index 0] Parsed property list number <18446744073709551615> does not fit in Int64.",
  "largest true",
  "largest true",
]


@_silgen_name("swl_plbehaviour_all") public func plbehaviourAll() -> Int {
  let got = plbehaviourCases()
  if got.count != expected_plbehaviour.count {
    print("plbehaviour: \(got.count) cases, \(expected_plbehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_plbehaviour).enumerated() where g != e {
    print("plbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
