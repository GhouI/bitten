// Async byte sequences read as Unicode scalars, characters and lines (URL.lines,\nFileHandle.bytes), against the stdlib's UTF-8 decoding and the documented\nline breaks (Linux has no such sequences of its own); escaping in debug\ndescriptions (non-ASCII scalars, C1 controls too, print as themselves).
import Foundation

struct ByteSource: AsyncSequence {
  typealias Element = UInt8
  let bytes: [UInt8]
  struct AsyncIterator: AsyncIteratorProtocol {
    var bytes: [UInt8]; var at = 0
    mutating func next() async -> UInt8? {
      guard at < bytes.count else { return nil }
      defer { at += 1 }
      return bytes[at]
    }
  }
  func makeAsyncIterator() -> AsyncIterator { return AsyncIterator(bytes: bytes) }
}

// Linux has no async byte sequences: there the expected values come from
// the stdlib's own decoding (String(decoding:)) and a plain line split at
// the breaks the sequences document.
#if os(Linux)
func referenceLines(_ s: String) -> [String] {
  var lines: [String] = [], line = String.UnicodeScalarView(), afterCR = false, any = false
  for c in s.unicodeScalars {
    if afterCR { afterCR = false; if c == "\n" { continue } }
    switch c {
    case "\n", "\u{85}", "\u{2028}", "\u{2029}": lines.append(String(line)); line = .init(); any = false
    case "\r": lines.append(String(line)); line = .init(); any = false; afterCR = true
    default: line.append(c); any = true
    }
  }
  if any { lines.append(String(line)) }
  return lines
}
func linesOf(_ b: [UInt8]) async -> [String] { referenceLines(String(decoding: b, as: UTF8.self)) }
func charsOf(_ b: [UInt8]) async -> [String] { String(decoding: b, as: UTF8.self).map { String($0) } }
func scalarsOf(_ b: [UInt8]) async -> [UInt32] { String(decoding: b, as: UTF8.self).unicodeScalars.map(\.value) }
func urlLines(_ u: URL) async -> [String] { referenceLines(String(decoding: (try? Data(contentsOf: u)) ?? Data(), as: UTF8.self)) }
func urlByteCount(_ u: URL) async -> Int { (try? Data(contentsOf: u))?.count ?? -1 }
func handleLines(_ h: FileHandle) async -> [String] { referenceLines(String(decoding: h.readDataToEndOfFile(), as: UTF8.self)) }
#else
func linesOf(_ b: [UInt8]) async -> [String] {
  var out: [String] = []
  do { for try await l in ByteSource(bytes: b).lines { out.append(l) } } catch { out.append("error") }
  return out
}
func charsOf(_ b: [UInt8]) async -> [String] {
  var out: [String] = []
  do { for try await c in ByteSource(bytes: b).characters { out.append(String(c)) } } catch { out.append("error") }
  return out
}
func scalarsOf(_ b: [UInt8]) async -> [UInt32] {
  var out: [UInt32] = []
  do { for try await s in ByteSource(bytes: b).unicodeScalars { out.append(s.value) } } catch { out.append(0) }
  return out
}
func urlLines(_ u: URL) async -> [String] {
  var out: [String] = []
  do { for try await l in u.lines { out.append(l) } } catch { out.append("error") }
  return out
}
func urlByteCount(_ u: URL) async -> Int {
  var n = 0
  do { for try await _ in u.resourceBytes { n += 1 } } catch { return -1 }
  return n
}
func handleLines(_ h: FileHandle) async -> [String] {
  var out: [String] = []
  do { for try await l in h.bytes.lines { out.append(l) } } catch { out.append("error") }
  return out
}
#endif

func asyncbytesCases() async -> [String] {
  var out: [String] = []
  let texts: [[UInt8]] = ["a\nb", "a\r\nb\r\n", "\n\n", "x\ry\r\r\nz", "é\u{2028}f\u{85}g\u{2029}", "", "abc\n", "trailing", "\r", "\n",
                          "e\u{301}x🇺🇸\r\nq", "👩‍👩‍👧 ok\n\n\nend", "\r\n\r\n", "한국어\u{1100}\u{1161}"].map { Array($0.utf8) }
    + [[0xff, 0x41, 0xc3], [0xe2, 0x82], [0xc3, 0x41, 0x0a, 0xf0, 0x9f, 0x98, 0x80], [0xc0, 0xaf, 0x0d], [0xed, 0xa0, 0x80, 0x0a, 0x7a],
       [0xf4, 0x90, 0x80, 0x80], [0xf0, 0x9f, 0x98], [0x80, 0x80, 0x0a]]
  for t in texts {
    out.append("\(t): lines \(await linesOf(t)) chars \(await charsOf(t)) scalars \(await scalarsOf(t))")
  }
  out.append("escaped \("\u{7F}\u{80}\u{85}\u{9F}\u{A0}\u{2028}".debugDescription) \(Unicode.Scalar(0x85).escaped(asASCII: false)) \(Unicode.Scalar(0x85).escaped(asASCII: true))")
  let file = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("asyncbytes-\(getpid()).txt")
  try? Data("one\ntwo\r\nthree\u{2029}four\n".utf8).write(to: file)
  out.append("url lines \(await urlLines(file)) bytes \(await urlByteCount(file))")
  if let h = try? FileHandle(forReadingFrom: file) {
    _ = h.readData(ofLength: 4)
    out.append("handle lines \(await handleLines(h))")
  }
  try? FileManager.default.removeItem(at: file)
  return out
}

let expected_asyncbytes: [String] = [
  "[97, 10, 98]: lines [\"a\", \"b\"] chars [\"a\", \"\\n\", \"b\"] scalars [97, 10, 98]",
  "[97, 13, 10, 98, 13, 10]: lines [\"a\", \"b\"] chars [\"a\", \"\\r\\n\", \"b\", \"\\r\\n\"] scalars [97, 13, 10, 98, 13, 10]",
  "[10, 10]: lines [\"\", \"\"] chars [\"\\n\", \"\\n\"] scalars [10, 10]",
  "[120, 13, 121, 13, 13, 10, 122]: lines [\"x\", \"y\", \"\", \"z\"] chars [\"x\", \"\\r\", \"y\", \"\\r\", \"\\r\\n\", \"z\"] scalars [120, 13, 121, 13, 13, 10, 122]",
  "[195, 169, 226, 128, 168, 102, 194, 133, 103, 226, 128, 169]: lines [\"é\", \"f\", \"g\"] chars [\"é\", \" \", \"f\", \"\", \"g\", \" \"] scalars [233, 8232, 102, 133, 103, 8233]",
  "[]: lines [] chars [] scalars []",
  "[97, 98, 99, 10]: lines [\"abc\"] chars [\"a\", \"b\", \"c\", \"\\n\"] scalars [97, 98, 99, 10]",
  "[116, 114, 97, 105, 108, 105, 110, 103]: lines [\"trailing\"] chars [\"t\", \"r\", \"a\", \"i\", \"l\", \"i\", \"n\", \"g\"] scalars [116, 114, 97, 105, 108, 105, 110, 103]",
  "[13]: lines [\"\"] chars [\"\\r\"] scalars [13]",
  "[10]: lines [\"\"] chars [\"\\n\"] scalars [10]",
  "[101, 204, 129, 120, 240, 159, 135, 186, 240, 159, 135, 184, 13, 10, 113]: lines [\"éx🇺🇸\", \"q\"] chars [\"é\", \"x\", \"🇺🇸\", \"\\r\\n\", \"q\"] scalars [101, 769, 120, 127482, 127480, 13, 10, 113]",
  "[240, 159, 145, 169, 226, 128, 141, 240, 159, 145, 169, 226, 128, 141, 240, 159, 145, 167, 32, 111, 107, 10, 10, 10, 101, 110, 100]: lines [\"👩‍👩‍👧 ok\", \"\", \"\", \"end\"] chars [\"👩‍👩‍👧\", \" \", \"o\", \"k\", \"\\n\", \"\\n\", \"\\n\", \"e\", \"n\", \"d\"] scalars [128105, 8205, 128105, 8205, 128103, 32, 111, 107, 10, 10, 10, 101, 110, 100]",
  "[13, 10, 13, 10]: lines [\"\", \"\"] chars [\"\\r\\n\", \"\\r\\n\"] scalars [13, 10, 13, 10]",
  "[237, 149, 156, 234, 181, 173, 236, 150, 180, 225, 132, 128, 225, 133, 161]: lines [\"한국어가\"] chars [\"한\", \"국\", \"어\", \"가\"] scalars [54620, 44397, 50612, 4352, 4449]",
  "[255, 65, 195]: lines [\"�A�\"] chars [\"�\", \"A\", \"�\"] scalars [65533, 65, 65533]",
  "[226, 130]: lines [\"�\"] chars [\"�\"] scalars [65533]",
  "[195, 65, 10, 240, 159, 152, 128]: lines [\"�A\", \"😀\"] chars [\"�\", \"A\", \"\\n\", \"😀\"] scalars [65533, 65, 10, 128512]",
  "[192, 175, 13]: lines [\"��\"] chars [\"�\", \"�\", \"\\r\"] scalars [65533, 65533, 13]",
  "[237, 160, 128, 10, 122]: lines [\"���\", \"z\"] chars [\"�\", \"�\", \"�\", \"\\n\", \"z\"] scalars [65533, 65533, 65533, 10, 122]",
  "[244, 144, 128, 128]: lines [\"����\"] chars [\"�\", \"�\", \"�\", \"�\"] scalars [65533, 65533, 65533, 65533]",
  "[240, 159, 152]: lines [\"�\"] chars [\"�\"] scalars [65533]",
  "[128, 128, 10]: lines [\"��\"] chars [\"�\", \"�\", \"\\n\"] scalars [65533, 65533, 10]",
  "escaped \"\\u{7F}  \"  \\u{0085}",
  "url lines [\"one\", \"two\", \"three\", \"four\"] bytes 22",
  "handle lines [\"two\", \"three\", \"four\"]",
]


func asyncbytesCompare(_ got: [String]) -> Int {
  if got.count != expected_asyncbytes.count {
    print("asyncbytes: \(got.count) cases, \(expected_asyncbytes.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_asyncbytes).enumerated() where g != e {
    print("asyncbytes case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}

@_silgen_name("swl_asyncbytes_finish") func asyncbytesFinish(_ bad: Int)

@_silgen_name("swl_asyncbytes_start")
public func asyncbytesStart() {
  Task { asyncbytesFinish(asyncbytesCompare(await asyncbytesCases())) }
}
