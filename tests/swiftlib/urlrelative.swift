// Swift's URL relative to another: what it is made of, what is made of it, and
// how it is coded and compared.
import Foundation

@_silgen_name("ur_run") public func urlRelativeRun() -> Int {
  var good = 0, bit = 1
  func check(_ ok: Bool, _ what: String) {
    if ok { good |= bit } else { print("FAIL \(what)") }
    bit <<= 1
  }
  let base = URL(string: "https://example.com/a/b?old")!
  let u = URL(string: "c d/../e.txt?q=1", relativeTo: base)!
  check(u.baseURL == base && u.relativeString == "c%20d/../e.txt?q=1" && u.relativePath == "c d/../e.txt", "\(u)")
  check(u.absoluteString == "https://example.com/a/e.txt?q=1" && u.path == "/a/e.txt" && u.query == "q=1" && u.host == "example.com", u.absoluteString)
  check(u != u.absoluteURL && u.absoluteURL.baseURL == nil && u.absoluteURL == URL(string: "https://example.com/a/e.txt?q=1")!, "compared")
  check(u.description == "c%20d/../e.txt?q=1 -- https://example.com/a/b?old", u.description)
  check(u.standardized.relativeString == "e.txt?q=1" && u.standardized.baseURL == base, u.standardized.description)
  let one = URL(string: "one", relativeTo: base)!
  check(one.appendingPathComponent("two").relativeString == "one/two" && one.appending(path: "x/").absoluteString == "https://example.com/a/one/x/", "appended")
  check(one.appendingPathExtension("txt").deletingPathExtension() == one && one.appending(component: "a/b").relativeString == "one/a%2Fb", "extension")
  check(one.deletingLastPathComponent().deletingLastPathComponent().absoluteString == "https://example.com/", one.deletingLastPathComponent().description)
  check(one.appending(queryItems: [URLQueryItem(name: "k", value: "v")]).relativeString == "one?k=v", "query")
  let back = try? PropertyListDecoder().decode([URL].self, from: PropertyListEncoder().encode([u]))
  check(back == [u] && back?.first?.baseURL == base, "coded")
  check(URL(dataRepresentation: Data("x/y".utf8), relativeTo: base, isAbsolute: true)?.absoluteString == "https://example.com/a/x/y"
    && u.dataRepresentation == Data("c%20d/../e.txt?q=1".utf8), "data")

  let top = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
  try? FileManager.default.createDirectory(at: top.appendingPathComponent("in side"), withIntermediateDirectories: true)
  let inside = URL(fileURLWithPath: "in side", relativeTo: top)
  check(inside.baseURL == top && inside.relativeString == "in%20side/" && inside.path == top.path + "/in side", inside.description)
  check(top.appendingPathComponent("in side").hasDirectoryPath && !top.appendingPathComponent("none").hasDirectoryPath
    && !URL(filePath: "in side", directoryHint: .notDirectory, relativeTo: top).hasDirectoryPath, "directories")
  let wrapper = FileWrapper(directoryWithFileWrappers: ["a.txt": FileWrapper(regularFileWithContents: Data("a".utf8))])
  wrapper.addRegularFile(withContents: Data("b".utf8), preferredFilename: "b.txt")
  try? wrapper.write(to: top.appendingPathComponent("pack"), options: .atomic, originalContentsURL: nil)
  let read = try? FileWrapper(url: top.appendingPathComponent("pack"), options: .immediate)
  check(read?.isDirectory == true && read?.fileWrappers?["b.txt"]?.regularFileContents == Data("b".utf8), "wrapper")
  check((try? FileWrapper(url: top.appendingPathComponent("none"), options: [])) == nil
    && FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "T.g")?.lastPathComponent == "T.g", "group")
  try? FileManager.default.removeItem(at: top)
  return good
}
