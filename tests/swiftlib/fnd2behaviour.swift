// Foundation's errors, durations as units, attributed strings written down,
// dates in JSON, enumeration of text, numbers read back and data slices,
// against Swift 6.3 on Linux (expected strings made by running the same cases
// there). Linux cannot write attributed strings down or enumerate words;
// those lines follow swift-foundation's source and Unicode's word rules.
import Foundation

enum Plain: Error { case one, two, three }
enum Coded: Int, Error, CustomNSError { case low = 7, high = 4000; static var errorDomain: String { return "test.coded" } }
struct Told: Error, CustomNSError, LocalizedError {
  var errorCode: Int { return 12 }
  var errorUserInfo: [String: Any] { return ["reason": "none"] }
  var errorDescription: String? { return "it was told" }
}
struct Dated: Codable { var at: Date }
#if !os(Linux)
struct Scoped: Codable { @CodableConfiguration(from: \.foundation) var text = AttributedString() }
#endif

func fnd2Cases() -> [String] {
  var out: [String] = []
  func add(_ name: String, _ value: Any) { out.append("\(name): \(value)") }
  let en = Locale(identifier: "en_US")
  let sorted = JSONEncoder()
  sorted.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
  func json<T: Encodable>(_ v: T) -> String { return (try? sorted.encode(v)).map { String(decoding: $0, as: UTF8.self) } ?? "no" }

  // errors
  for e in [Plain.one, .three] as [Error] { add("plain", (e as NSError).code) }
  add("coded", (Coded.high as NSError).code)
  add("coded domain", (Coded.low as NSError).domain)
  add("told", (Told() as NSError).code)
  add("told info", (Told() as NSError).userInfo["reason"] ?? "-")
  let missing = CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: "/a/b"])
  add("cocoa", "\(missing.isFileError) \(missing.isCoderError) \(missing.isValidationError) \(missing.filePath ?? "-") \(missing.errorCode)")

  add("cocoa info", CocoaError(.coderInvalidValue, userInfo: ["why": 5]).userInfo["why"] ?? "-")
  add("url info", (URLError(.timedOut, userInfo: ["why": 6]) as NSError).userInfo["why"] ?? "-")

  // durations as units
  let long = Duration.seconds(93_784.567)
  func units(_ name: String, _ d: Duration, _ s: Duration.UnitsFormatStyle) { add(name, d.formatted(s.locale(en))) }
  units("units", long, .units())
  units("units days", long, .units(allowed: [.days, .hours, .minutes, .seconds], width: .wide))
  units("units narrow", long, .units(allowed: [.hours, .minutes], width: .narrow))
  units("units condensed", long, .units(allowed: [.hours, .minutes], width: .condensedAbbreviated))
  units("units two", long, .units(allowed: [.days, .hours, .minutes, .seconds], maximumUnitCount: 2))
  units("units fraction", long, .units(allowed: [.minutes, .seconds], fractionalPart: .show(length: 2)))
  units("units fraction up", long, .units(allowed: [.seconds], fractionalPart: .show(length: 1, rounded: .up)))
  units("units zeros shown", .seconds(3600), .units(zeroValueUnits: .show(length: 2)))
  units("units zeros hidden", .seconds(3605), .units(zeroValueUnits: .hide))
  units("units nothing", .zero, .units(allowed: [.minutes, .seconds]))
  units("units padded", .seconds(65), .units(allowed: [.minutes, .seconds], valueLength: 3))
  units("units limits", .seconds(65), .units(allowed: [.minutes, .seconds], valueLengthLimits: 2...))
  units("units small", .milliseconds(1234), .units(allowed: [.seconds, .milliseconds, .microseconds]))
  units("units minus", .seconds(-75), .units(allowed: [.minutes, .seconds]))

  // attributed strings, written down (Linux has no coding of them)
  var words = AttributedString("plain")
  var link = AttributedString(" link")
  link.link = URL(string: "https://example.com/a")
  link.languageIdentifier = "it"
  link.dateField = .minute
  link.numberSymbol = .percent
  #if !os(Linux)
  add("coded plain", json(Scoped(text: words)))
  words += link
  add("coded runs", json(Scoped(text: words)))
  if let back = try? JSONDecoder().decode(Scoped.self, from: Data(json(Scoped(text: words)).utf8)) { add("read back", back.text == words) }
  var many = AttributedString()
  for i in 0..<12 {
    var piece = AttributedString("\(i),")
    piece.languageIdentifier = i % 2 == 0 ? "en" : "fr"
    many += piece
  }
  add("coded table", json(Scoped(text: many)))
  add("table back", (try? JSONDecoder().decode(Scoped.self, from: Data(json(Scoped(text: many)).utf8)))?.text == many)
  for bad in ["[]", #"["a",{},"",{}]"#, #"{"runs":["a",3],"attributeTable":[{}]}"#] {
    do { _ = try JSONDecoder().decode(Scoped.self, from: Data(("{\"text\":" + bad + "}").utf8)); add("bad", "taken") }
    catch DecodingError.dataCorrupted(let c) { add("bad", c.debugDescription) } catch { add("bad", "other") }
  }
  #else
  words += link
  #endif
  let changed = words.transformingAttributes(\.link) { t in t.replace(with: \.languageIdentifier, value: "de") }
  for run in changed.runs { add("transformed", "\(run.languageIdentifier ?? "-") \(run.link?.absoluteString ?? "-") \(String(changed[run.range].characters))") }
  for (value, range) in words.runs[\.link] { add("link run", "\(value?.absoluteString ?? "-") \(String(words[range].characters))") }

  // dates
  let when = Date(timeIntervalSinceReferenceDate: 700_000_000.25)
  add("iso", when.ISO8601Format())
  add("iso parts", when.ISO8601Format(.iso8601.year().month().day()))
  let f = DateFormatter()
  f.locale = Locale(identifier: "en_US_POSIX")
  f.timeZone = TimeZone(secondsFromGMT: 0)
  f.dateFormat = "yyyy/MM/dd HH:mm:ss"
  let e = JSONEncoder()
  e.outputFormatting = .withoutEscapingSlashes
  e.dateEncodingStrategy = .formatted(f)
  let written = (try? e.encode(Dated(at: when))) ?? Data()
  add("json date", String(decoding: written, as: UTF8.self))
  let d = JSONDecoder()
  d.dateDecodingStrategy = .formatted(f)
  add("json date back", (try? d.decode(Dated.self, from: written))?.at.timeIntervalSinceReferenceDate ?? -1)
  do { _ = try d.decode(Dated.self, from: Data(#"{"at":"soon"}"#.utf8)); add("json date bad", "taken") } catch DecodingError.dataCorrupted(let c) {
    add("json date bad", "\(c.codingPath.map { $0.stringValue }) \(c.debugDescription)")
  } catch { add("json date bad", "other") }
  var cal = Calendar(identifier: .gregorian)
  cal.timeZone = TimeZone(secondsFromGMT: 0)!
  let gap = cal.dateComponents([.month, .day], from: DateComponents(year: 2024, month: 1, day: 31), to: DateComponents(year: 2024, month: 3, day: 1))
  add("between", "\(gap.month ?? -1) \(gap.day ?? -1)")
  var start = Date(), length: TimeInterval = 0
  add("interval", "\(cal.dateInterval(of: .month, start: &start, interval: &length, for: when)) \(start.timeIntervalSinceReferenceDate) \(length)")

  // text
  let text = "One two. Three\r\nfour e\u{301}!\n\nlast"
  func pieces(_ name: String, _ o: String.EnumerationOptions, stopAt: Int = 99) {
    var got: [String] = []
    text.enumerateSubstrings(in: text.startIndex..., options: o) { s, inner, outer, stop in
      got.append("\(s ?? "nil")|\(inner.lowerBound.utf16Offset(in: text))-\(inner.upperBound.utf16Offset(in: text))|\(outer.upperBound.utf16Offset(in: text))")
      if got.count == stopAt { stop = true }
    }
    add(name, got)
  }
  pieces("lines", .byLines)
  pieces("paragraphs", .byParagraphs)
  #if !os(Linux)
  pieces("words", .byWords)
  pieces("words stopped", .byWords, stopAt: 2)
  #endif
  pieces("lines backwards", [.byLines, .reverse])
  pieces("no text", [.byLines, .substringNotRequired])
  pieces("characters", .byComposedCharacterSequences, stopAt: 3)
  var a = text.startIndex, b = a, c = a
  let at = text.index(text.startIndex, offsetBy: 11)
  text.getLineStart(&a, end: &b, contentsEnd: &c, for: at..<at)
  add("line", [a, b, c].map { $0.utf16Offset(in: text) })
  add("convertible", "\(text.canBeConverted(to: .ascii)) \("abc".canBeConverted(to: .ascii)) \("\u{e9}".canBeConverted(to: .isoLatin1))")
  add("bytes of", "\(String(utf8String: [104, 105, 0, 33]) ?? "-") \(String(utf8String: [104, -1, 0]) ?? "-")")

  // numbers
  add("parsed", (try? Double("1,234.5", format: .number.locale(en))) ?? -1)
  add("parsed percent", (try? Double("12%", format: .percent.locale(en))) ?? -1)
  add("parsed whole", (try? Int("-9,876", format: .number.locale(en))) ?? -1)
  add("integer", 1_234_567.formatted(.number.locale(en)))
  for id in ["en_IN", "hi_IN", "de_CH"] {
    let l = Locale(identifier: id)
    add("grouped", [123, 1234, 123_456, 1_234_567, -12_345_678].map { $0.formatted(.number.locale(l)) } + [(1_234_567.5 as Double).formatted(.number.locale(l))])
  }

  // numbers read as macOS reads them
  func read(_ id: String, _ texts: [String]) {
    let l = Locale(identifier: id)
    for t in texts {
      let all: [String] = [
        (try? Double(t, format: .number.locale(l))).map { "\($0)" } ?? "no", (try? Double(t, format: .number.locale(l), lenient: false)).map { "\($0)" } ?? "no",
        (try? Double(t, format: .percent.locale(l))).map { "\($0)" } ?? "no", (try? Double(t, format: .percent.locale(l), lenient: false)).map { "\($0)" } ?? "no",
        (try? Int(t, format: .number.locale(l))).map { "\($0)" } ?? "no", (try? Int(t, format: .percent.locale(l))).map { "\($0)" } ?? "no",
        (try? Double(t, format: .currency(code: "USD").locale(l))).map { "\($0)" } ?? "no", (try? Int(t, format: .currency(code: "USD").locale(l))).map { "\($0)" } ?? "no",
      ]
      add("read \(id) [\(t)]", all.joined(separator: " "))
    }
  }
  read("en_US", ["12%", "12", " 12 %", "-3.5%", "1,200%", "3.7", "-3.7", "1e3", "1,2,3", "+5", "12abc", "1 234", "", "1.2.3", "9007199254740993",
                 "1,23", "1,2345", "12,34,567", "1234,567", "1,234,567.5", ",5", ".5", "5.", "5,", "-", "- 5", "\u{2212}5", "1e", "1E-2", "5 %x",
                 "5%x", "(5)", "5-", "1 2", "a5", "\u{663}", "--5", "$1,234.50", "-$3.00", "$ 5", "USD 5", "5 USD", "99999999999999999999"])
  read("de_DE", ["1.234,5", "1,5", "1.5", "1.234", "12%", "1'234", "1.234,50\u{A0}$"])
  read("fr_FR", ["1 234,5", "1\u{202F}234,5", "1.5"])
  read("en_IN", ["12,34,567", "1,234,567", "1,234"])
  read("ar_EG", ["\u{661}\u{662}\u{66B}\u{665}", "12.5"])
  for f in [{ _ = try Double("x", format: .number.locale(en)) }, { _ = try Int8("300", format: .number.locale(en)) }] as [() throws -> Void] {
    do { try f() } catch { add("number error", "\((error as NSError).code) \((error as NSError).userInfo["NSDebugDescription"] ?? "-")") }
  }

  // an item that cannot be read stays the next one
  struct Picky: Decodable {
    var said: String
    init(from d: Decoder) throws {
      var c = try d.unkeyedContainer()
      let a = try? c.decode(Int.self), i = c.currentIndex, n = try? c.nestedUnkeyedContainer(), j = c.currentIndex, s = try? c.decode(String.self)
      let k = try? c.decode([String: Int].self)
      said = "\(a as Any) \(i) \(n == nil) \(j) \(s as Any) \(k as Any) \(c.currentIndex)"
    }
  }
  add("picky json", (try? JSONDecoder().decode(Picky.self, from: Data(#"["a",{"k":1}]"#.utf8)))?.said ?? "-")
  add("picky list", (try? PropertyListDecoder().decode(Picky.self, from: PropertyListSerialization.data(fromPropertyList: ["a", ["k": 1]] as [Any], format: .xml, options: 0)))?.said ?? "-")

  // data, whose slices keep their indices
  var data = Data(0..<40)
  data.append(contentsOf: [200, 201] as [UInt8])
  var slice = data[10..<20]
  slice.append(contentsOf: [1, 2, 3] as [UInt8])
  add("slice", "\(slice.startIndex) \(slice.endIndex) \(Array(slice)) \(data.count)")
  slice[11] = 99
  add("slice set", "\(slice[11]) \(data[11])")
  slice.replaceSubrange(12..<18, with: [7])
  add("slice replaced", "\(slice.startIndex) \(Array(slice))")
  data.append(contentsOf: data[0..<2])
  add("own slice", Array(data.suffix(4)))
  add("found", "\(data.range(of: Data([5, 6, 7]))!) \(data.range(of: Data([5, 6]), options: .backwards)!) \(data.range(of: Data([0]), options: .anchored)!)")
  add("base64", data[3..<9].base64EncodedString())
  return out
}

let fnd2Expected: [String] = [
  "plain: 0",
  "plain: 2",
  "coded: 4000",
  "coded domain: test.coded",
  "told: 12",
  "told info: none",
  "cocoa: true false false /a/b 4",
  "cocoa info: 5",
  "url info: 6",
  "units: 26 hr, 3 min, 5 sec",
  "units days: 1 day, 2 hours, 3 minutes, 5 seconds",
  "units narrow: 26h 3m",
  "units condensed: 26 hr 3 min",
  "units two: 1 day, 2 hr",
  "units fraction: 1,563 min, 4.57 sec",
  "units fraction up: 93,784.6 sec",
  "units zeros shown: 01 hr, 00 min, 00 sec",
  "units zeros hidden: 1 hr, 5 sec",
  "units nothing: 0 sec",
  "units padded: 001 min, 005 sec",
  "units limits: 01 min, 05 sec",
  "units small: 1 sec, 234 ms",
  "units minus: -1 min, 15 sec",
  "coded plain: {\"text\":\"plain\"}",
  "coded runs: {\"text\":[\"plain\",{},\" link\",{\"Foundation.DateFormatField\":\"m\",\"Foundation.NumberFormatSymbol\":4,\"NSLanguage\":\"it\",\"NSLink\":{\"relative\":\"https://example.com/a\"}}]}",
  "read back: true",
  "coded table: {\"text\":{\"attributeTable\":[{\"NSLanguage\":\"en\"},{\"NSLanguage\":\"fr\"}],\"runs\":[\"0,\",0,\"1,\",1,\"2,\",0,\"3,\",1,\"4,\",0,\"5,\",1,\"6,\",0,\"7,\",1,\"8,\",0,\"9,\",1,\"10,\",0,\"11,\",1]}}",
  "table back: true",
  "bad: Runs container must not be empty",
  "bad: When multiple runs are present, runs with empty substrings are not allowed",
  "bad: Attribute table index 3 is not within the bounds of the attribute table [0...0]",
  "transformed: de - plain",
  "transformed: de -  link",
  "link run: - plain",
  "link run: https://example.com/a  link",
  "iso: 2023-03-08T20:26:40Z",
  "iso parts: 2023-03-08",
  "json date: {\"at\":\"2023/03/08 20:26:40\"}",
  "json date back: 700000000.0",
  "json date bad: [\"at\"] Date string does not match format expected by formatter.",
  "between: 1 1",
  "interval: true 699321600.0 2678400.0",
  "lines: [\"One two. Three|0-14|16\", \"four é!|16-24|25\", \"|25-25|26\", \"last|26-30|30\"]",
  "paragraphs: [\"One two. Three|0-14|16\", \"four é!|16-24|25\", \"|25-25|26\", \"last|26-30|30\"]",
  "words: [\"One|0-3|4\", \"two|4-7|9\", \"Three|9-14|16\", \"four|16-20|21\", \"é|21-23|26\", \"last|26-30|30\"]",
  "words stopped: [\"One|0-3|4\", \"two|4-7|9\"]",
  "lines backwards: [\"last|26-30|30\", \"|25-25|26\", \"four é!|16-24|25\", \"One two. Three|0-14|16\"]",
  "no text: [\"nil|0-14|16\", \"nil|16-24|25\", \"nil|25-25|26\", \"nil|26-30|30\"]",
  "characters: [\"O|0-1|1\", \"n|1-2|2\", \"e|2-3|3\"]",
  "line: [0, 16, 14]",
  "convertible: false true true",
  "bytes of: hi -",
  "parsed: 1234.5",
  "parsed percent: 0.12",
  "parsed whole: -9876",
  "integer: 1,234,567",
  "grouped: [\"123\", \"1,234\", \"1,23,456\", \"12,34,567\", \"-1,23,45,678\", \"12,34,567.5\"]",
  "grouped: [\"123\", \"1,234\", \"1,23,456\", \"12,34,567\", \"-1,23,45,678\", \"12,34,567.5\"]",
  "grouped: [\"123\", \"1’234\", \"123’456\", \"1’234’567\", \"-12’345’678\", \"1’234’567.5\"]",
  "read en_US [12%]: 12.0 12.0 0.12 0.12 12 12 12.0 12",
  "read en_US [12]: 12.0 12.0 0.12 no 12 12 12.0 12",
  "read en_US [ 12 %]: 12.0 12.0 0.12 no 12 12 12.0 12",
  "read en_US [-3.5%]: -3.5 -3.5 -0.035 -0.035 -3 -3 -3.5 -3",
  "read en_US [1,200%]: 1200.0 1200.0 12.0 12.0 1200 1200 1200.0 1200",
  "read en_US [3.7]: 3.7 3.7 0.037 no 3 3 3.7 3",
  "read en_US [-3.7]: -3.7 -3.7 -0.037 no -3 -3 -3.7 -3",
  "read en_US [1e3]: 1000.0 1000.0 10.0 no 1000 1000 1000.0 1000",
  "read en_US [1,2,3]: 1.0 no 0.01 no 1 1 1.0 1",
  "read en_US [+5]: 5.0 no 0.05 no 5 5 5.0 5",
  "read en_US [12abc]: 12.0 12.0 0.12 no 12 12 12.0 12",
  "read en_US [1 234]: 1234.0 1234.0 12.34 no 1234 1234 1234.0 1234",
  "read en_US []: no no no no no no no no",
  "read en_US [1.2.3]: 1.2 1.2 0.012 no 1 1 1.2 1",
  "read en_US [9007199254740993]: 9007199254740992.0 9007199254740992.0 90071992547409.94 no 9007199254740993 9007199254740993 9007199254740992.0 9007199254740993",
  "read en_US [1,23]: 123.0 no 1.23 no 123 123 123.0 123",
  "read en_US [1,2345]: 12345.0 no 123.45 no 12345 12345 12345.0 12345",
  "read en_US [12,34,567]: 1234567.0 no 12345.67 no 1234567 1234567 1234567.0 1234567",
  "read en_US [1234,567]: 1234567.0 no 12345.67 no 1234567 1234567 1234567.0 1234567",
  "read en_US [1,234,567.5]: 1234567.5 1234567.5 12345.675 no 1234567 1234567 1234567.5 1234567",
  "read en_US [,5]: 5.0 no 0.05 no 5 5 5.0 5",
  "read en_US [.5]: 0.5 0.5 0.005 no 0 0 0.5 0",
  "read en_US [5.]: 5.0 5.0 0.05 no 5 5 5.0 5",
  "read en_US [5,]: 5.0 5.0 0.05 no 5 5 5.0 5",
  "read en_US [-]: no no no no no no no no",
  "read en_US [- 5]: -5.0 no -0.05 no -5 -5 -5.0 -5",
  "read en_US [−5]: -5.0 -5.0 -0.05 no -5 -5 -5.0 -5",
  "read en_US [1e]: 1.0 1.0 0.01 no 1 1 1.0 1",
  "read en_US [1E-2]: 0.01 0.01 0.0001 no 0 0 0.01 0",
  "read en_US [5 %x]: 5.0 5.0 0.05 no 5 5 5.0 5",
  "read en_US [5%x]: 5.0 5.0 0.05 0.05 5 5 5.0 5",
  "read en_US [(5)]: no no no no no no no no",
  "read en_US [5-]: 5.0 5.0 0.05 no 5 5 5.0 5",
  "read en_US [1 2]: 1.0 no 0.01 no 1 1 1.0 1",
  "read en_US [a5]: no no no no no no no no",
  "read en_US [٣]: 3.0 3.0 0.03 no 3 3 3.0 3",
  "read en_US [--5]: -5.0 no -0.05 no -5 -5 -5.0 -5",
  "read en_US [$1,234.50]: no no no no no no 1234.5 1234",
  "read en_US [-$3.00]: no no no no no no -3.0 -3",
  "read en_US [$ 5]: no no no no no no 5.0 5",
  "read en_US [USD 5]: no no no no no no 5.0 5",
  "read en_US [5 USD]: 5.0 5.0 0.05 no 5 5 5.0 5",
  "read en_US [99999999999999999999]: 1e+20 1e+20 1e+18 no no no 1e+20 no",
  "read de_DE [1.234,5]: 1234.5 1234.5 12.345 no 1234 1234 1234.5 1234",
  "read de_DE [1,5]: 1.5 1.5 0.015 no 1 1 1.5 1",
  "read de_DE [1.5]: 1.0 no 0.01 no 1 1 1.0 1",
  "read de_DE [1.234]: 1234.0 1234.0 12.34 no 1234 1234 1234.0 1234",
  "read de_DE [12%]: 12.0 12.0 0.12 no 12 12 12.0 12",
  "read de_DE [1'234]: 1234.0 1234.0 12.34 no 1234 1234 1234.0 1234",
  "read de_DE [1.234,50 $]: 1234.5 1234.5 12.345 no 1234 1234 1234.5 1234",
  "read fr_FR [1 234,5]: 1234.5 1234.5 12.345 no 1234 1234 1234.5 1234",
  "read fr_FR [1 234,5]: 1234.5 1234.5 12.345 no 1234 1234 1234.5 1234",
  "read fr_FR [1.5]: 1.0 no 0.01 no 1 1 1.0 1",
  "read en_IN [12,34,567]: 1234567.0 1234567.0 12345.67 no 1234567 1234567 1234567.0 1234567",
  "read en_IN [1,234,567]: 1234567.0 no 12345.67 no 1234567 1234567 1234567.0 1234567",
  "read en_IN [1,234]: 1234.0 1234.0 12.34 no 1234 1234 1234.0 1234",
  "read ar_EG [١٢٫٥]: 12.5 12.5 0.125 no 12 12 12.5 12",
  "read ar_EG [12.5]: 12.0 no 0.12 no 12 12 12.0 12",
  "number error: 2048 Cannot parse x. String should adhere to the specified format, such as 3.14",
  "number error: 2048 Cannot parse 300. The number does not fall within the valid bounds of the specified output type",
  "picky json: nil 0 true 0 Optional(\"a\") Optional([\"k\": 1]) 2",
  "picky list: nil 0 true 0 Optional(\"a\") Optional([\"k\": 1]) 2",
  "slice: 10 23 [10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 1, 2, 3] 42",
  "slice set: 99 11",
  "slice replaced: 10 [10, 99, 7, 18, 19, 1, 2, 3]",
  "own slice: [200, 201, 0, 1]",
  "found: 5..<8 5..<7 0..<1",
  "base64: AwQFBgcI",
]

@_silgen_name("swl_fnd2behaviour_all")
public func swl_fnd2behaviour_all() -> Int {
  let got = fnd2Cases()
  var bad = 0
  for i in 0..<max(got.count, fnd2Expected.count) {
    let g = i < got.count ? got[i] : "nothing", e = i < fnd2Expected.count ? fnd2Expected[i] : "nothing"
    if g != e { bad += 1; print("got  \(g)\nwant \(e)") }
  }
  return bad
}
