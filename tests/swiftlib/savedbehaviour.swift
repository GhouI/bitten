// Saved units, measurements and property lists: what is written down must read
// back as it was. Archives of every kind of unit, conversions of fuel use
// (whose units are reciprocals), nil in property lists, and property lists cut
// off before their end. (Expected lines from real Swift.)
import Foundation

private struct Optionals: Codable, Equatable {
  var one: Int?
  var list: [Int?]
  var map: [String: Int?]
  var deep: [[String?]]
}
/// Writes nil and reads it by hand, in each kind of container.
private struct ByHand: Codable {
  var seen: [String] = []
  enum Keys: String, CodingKey { case a, b, gone, items }
  init() {}
  func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: Keys.self)
    try c.encodeNil(forKey: .a)
    try c.encode(4, forKey: .b)
    var u = c.nestedUnkeyedContainer(forKey: .items)
    try u.encodeNil()
    try u.encode("x")
    try u.encodeNil()
  }
  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: Keys.self)
    for k in [Keys.a, .b, .gone] {
      do { seen.append("\(k.rawValue) \(c.contains(k)) \(try c.decodeNil(forKey: k))") } catch DecodingError.keyNotFound { seen.append("\(k.rawValue) not found") }
      if let v = try? c.decodeIfPresent(Int.self, forKey: k) { seen.append("= \(v)") }
    }
    do { seen.append("int \(try c.decode(Int.self, forKey: .a))") } catch { seen.append(kind(error)) }
    do { seen.append("string \(try c.decode(String.self, forKey: .a))") } catch { seen.append(kind(error)) }
    do { _ = try c.nestedUnkeyedContainer(forKey: .a); seen.append("array") } catch { seen.append(kind(error)) }
    do { _ = try c.nestedContainer(keyedBy: Keys.self, forKey: .a); seen.append("dictionary") } catch { seen.append(kind(error)) }
    var u = try c.nestedUnkeyedContainer(forKey: .items)
    seen.append("nil \(try u.decodeNil()) at \(u.currentIndex)")
    seen.append("nil \(try u.decodeNil()) at \(u.currentIndex)")
    seen.append("then \(try u.decode(String.self)) at \(u.currentIndex)")
    do { seen.append("string \(try u.decode(String.self))") } catch { seen.append("\(kind(error)) at \(u.currentIndex)") }
    seen.append("nil \(try u.decodeNil()) at \(u.currentIndex) end \(u.isAtEnd)")
    do { seen.append("nil \(try u.decodeNil())") } catch { seen.append(kind(error)) }
  }
}
private func kind(_ e: Error) -> String {
  switch e {
  case DecodingError.typeMismatch(let t, _): return "mismatch \(t)"
  case DecodingError.valueNotFound(let t, _): return "no value \(t)"
  case DecodingError.keyNotFound: return "no key"
  case DecodingError.dataCorrupted: return "corrupted"
  case EncodingError.invalidValue: return "invalid"
  default: return "other"
  }
}

private func value(_ m: NSMeasurement, in unit: Dimension) -> Double {
#if os(Linux)
  return m.converting(to: unit).value
#else
  return m.converting(to: unit).doubleValue
#endif
}

func savedCases() -> [String] {
  var out: [String] = []
  // units and measurements in secure archives
  let units: [Dimension] = [UnitLength.miles, UnitTemperature.celsius, UnitTemperature.fahrenheit, UnitMass.stones, UnitInformationStorage.gibibytes,
                            UnitVolume.gallons, UnitDuration.minutes]
  for secure in [true, false] {
    for u in units {
      do {
        let d = try NSKeyedArchiver.archivedData(withRootObject: u, requiringSecureCoding: secure)
        let back = try NSKeyedUnarchiver.unarchivedObject(ofClass: Dimension.self, from: d)
        out.append("\(secure) \(back?.symbol ?? "nil") \(back == u) \(back?.converter.baseUnitValue(fromValue: 2) ?? -1)")
      } catch { out.append("\(secure) \(u.symbol) failed") }
    }
  }
  do {
    let d = try NSKeyedArchiver.archivedData(withRootObject: NSMeasurement(doubleValue: 4, unit: UnitLength.miles), requiringSecureCoding: true)
    let m = try NSKeyedUnarchiver.unarchivedObject(ofClass: NSMeasurement.self, from: d)
    out.append("measurement \(m?.doubleValue ?? -1) \(m?.unit.symbol ?? "nil") \(m.map { value($0, in: UnitLength.meters) } ?? -1)")
  } catch { out.append("measurement failed") }
  // fuel use
  typealias Fuel = UnitFuelEfficiency
  func r(_ d: Double) -> Double { return (d * 1e6).rounded() / 1e6 }
  out.append("linear \(Fuel.milesPerGallon.converter is UnitConverterLinear) \(UnitLength.miles.converter is UnitConverterLinear)")
  for from in [Fuel.milesPerGallon, .milesPerImperialGallon, .litersPer100Kilometers] {
    let m = Measurement(value: 30, unit: from), n = NSMeasurement(doubleValue: 30, unit: from)
    for to in [Fuel.milesPerGallon, .milesPerImperialGallon, .litersPer100Kilometers] {
      out.append("\(r(m.converted(to: to).value)) \(r(value(n, in: to))) \(n.canBeConverted(to: to))")
    }
  }
  let miles = NSMeasurement(doubleValue: 2, unit: UnitLength.miles)
  out.append("\(value(miles, in: UnitLength.meters)) \(r(value(miles, in: UnitLength.feet)))")
  // nil in property lists
  let v = Optionals(one: nil, list: [1, nil, 3], map: ["x": nil, "y": 2], deep: [[nil], [], ["s", nil]])
  for format in [PropertyListSerialization.PropertyListFormat.xml, .binary] {
    let e = PropertyListEncoder()
    e.outputFormat = format
    func round<T: Codable>(_ value: T) -> String {
      do {
        let d = try e.encode(value)
        if format == .xml { out.append(String(decoding: d, as: UTF8.self).components(separatedBy: "\n").dropFirst(2).map { $0.trimmingCharacters(in: .whitespaces) }.joined()) }
        do { return "\(try PropertyListDecoder().decode(T.self, from: d))" } catch { return "back: \(kind(error))" }
      } catch { return kind(error) }
    }
    out.append("same \((try? PropertyListDecoder().decode(Optionals.self, from: e.encode(v))) == v)")
    _ = round(v)
    out.append(round([nil, 1.5] as [Double?]))
    out.append(round(["k": nil] as [String: Int?]))
    out.append(round([[nil], [1]] as [[Int?]]))
    out.append(round([Date?.none, Date(timeIntervalSince1970: 0)]))
    out.append(round(Int?.none))
    out.append(round(Optional<[Int?]>.none))
    if let d = try? e.encode(ByHand()), let h = try? PropertyListDecoder().decode(ByHand.self, from: d) { out += h.seen } else { out.append("by hand failed") }
  }
  // cut off before the end
  let whole = "<?xml version=\"1.0\"?>\n<plist version=\"1.0\"><dict><key>a</key><array><true/><string>s</string><integer>4</integer></array></dict></plist>"
  var accepted: [Int] = []
  for n in 0...whole.utf8.count {
    if (try? PropertyListDecoder().decode([String: [AnyItem]].self, from: Data(whole.utf8.prefix(n)))) != nil { accepted.append(whole.utf8.count - n) }
  }
  out.append("accepted without the last \(accepted)")
  for text in ["<plist><array><true></true></array></plist>", "<plist><array><true></array></plist>", "<plist><array/></plist> ", "<plist><array/>",
               "<plist><array/></plist", "<plist><array/></plist >", "<plist><array/></dict>"] {
    out.append("\(text) \((try? PropertyListDecoder().decode([Bool].self, from: Data(text.utf8))) != nil)")
  }
  return out
}
private struct AnyItem: Decodable { init(from decoder: Decoder) throws {} }

let expected_saved: [String] = [
  "true mi true 3218.68",
  "true °C true 275.15",
  "true °F true 256.4833333333354",
  "true st true 0.314946",
  "true GiB true 17179869184.0",
  "true gal true 7.57082",
  "true m true 120.0",
  "false mi true 3218.68",
  "false °C true 275.15",
  "false °F true 256.4833333333354",
  "false st true 0.314946",
  "false GiB true 17179869184.0",
  "false gal true 7.57082",
  "false m true 120.0",
  "measurement 4.0 mi 6437.36",
  "linear false true",
  "30.0 30.0 true",
  "36.028442 36.028442 true",
  "7.8405 7.8405 true",
  "24.980264 24.980264 true",
  "30.0 30.0 true",
  "9.416033 9.416033 true",
  "7056.45 7056.45 true",
  "8474.43 8474.43 true",
  "30.0 30.0 true",
  "3218.68 10559.973753",
  "same true",
  "<plist version=\"1.0\"><dict><key>deep</key><array><array><string>$null</string></array><array/><array><string>s</string><string>$null</string></array></array><key>list</key><array><integer>1</integer><string>$null</string><integer>3</integer></array><key>map</key><dict><key>x</key><string>$null</string><key>y</key><integer>2</integer></dict></dict></plist>",
  "<plist version=\"1.0\"><array><string>$null</string><real>1.5</real></array></plist>",
  "[nil, Optional(1.5)]",
  "<plist version=\"1.0\"><dict><key>k</key><string>$null</string></dict></plist>",
  "[\"k\": nil]",
  "<plist version=\"1.0\"><array><array><string>$null</string></array><array><integer>1</integer></array></array></plist>",
  "[[nil], [Optional(1)]]",
  "<plist version=\"1.0\"><array><string>$null</string><date>1970-01-01T00:00:00Z</date></array></plist>",
  "[nil, Optional(1970-01-01 00:00:00 +0000)]",
  "invalid",
  "invalid",
  "a true true",
  "b true false",
  "= 4",
  "gone not found",
  "no value Int",
  "no value String",
  "no value Array<Any>",
  "no value Dictionary<String, Any>",
  "nil true at 1",
  "nil false at 1",
  "then x at 2",
  "no value String at 2",
  "nil true at 3 end true",
  "no value Never",
  "same true",
  "[nil, Optional(1.5)]",
  "[\"k\": nil]",
  "[[nil], [Optional(1)]]",
  "[nil, Optional(1970-01-01 00:00:00 +0000)]",
  "invalid",
  "invalid",
  "a true true",
  "b true false",
  "= 4",
  "gone not found",
  "no value Int",
  "no value String",
  "no value Array<Any>",
  "no value Dictionary<String, Any>",
  "nil true at 1",
  "nil false at 1",
  "then x at 2",
  "no value String at 2",
  "nil true at 3 end true",
  "no value Never",
  "accepted without the last [0]",
  "<plist><array><true></true></array></plist> true",
  "<plist><array><true></array></plist> false",
  "<plist><array/></plist>  true",
  "<plist><array/> false",
  "<plist><array/></plist false",
  "<plist><array/></plist > true",
  "<plist><array/></dict> false",
]

@_silgen_name("swl_savedbehaviour_all") public func savedbehaviour_all() -> Int {
  let got = savedCases()
  var bad = got.count == expected_saved.count ? 0 : 1
  for (i, (g, e)) in zip(got, expected_saved).enumerated() where g != e {
    print("\(i): got \(g)\n  expected \(e)")
    bad += 1
  }
  if got.count != expected_saved.count { print("\(got.count) lines, not \(expected_saved.count)") }
  return bad
}
/// Stops the program: a reciprocal converter cannot be written down.
@_silgen_name("swl_savedbehaviour_fuel") public func savedbehaviour_fuel() {
  let d = try? JSONEncoder().encode(Measurement(value: 30, unit: UnitFuelEfficiency.milesPerGallon))
  print("written: \(d.map { String(decoding: $0, as: UTF8.self) } ?? "nothing")")
}
