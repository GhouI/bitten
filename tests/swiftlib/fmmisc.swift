// FileManager's subpaths, hard and symbolic links, deletability, display\ncomponents and file system attributes; string byte lengths and appended\nformats; NSLocalizedString; OS version checks; registered defaults;\nNSNumber's sized values.
import Foundation

func fmmiscCases() -> [String] {
  var out: [String] = []
  let fm = FileManager.default
  let root = NSTemporaryDirectory() + "fmmisc-\(getpid())"
  try? fm.removeItem(atPath: root)
  try? fm.createDirectory(atPath: root + "/d/e", withIntermediateDirectories: true)
  fm.createFile(atPath: root + "/a.txt", contents: Data("hello".utf8))
  fm.createFile(atPath: root + "/d/b.txt", contents: Data("x".utf8))
  fm.createFile(atPath: root + "/d/e/c", contents: Data())
  out.append("subpaths \(fm.subpaths(atPath: root)?.sorted() ?? []) missing \(fm.subpaths(atPath: root + "/none") == nil)")
  do {
    try fm.linkItem(atPath: root + "/a.txt", toPath: root + "/hard.txt")
    out.append("hard link \(String(decoding: fm.contents(atPath: root + "/hard.txt") ?? Data(), as: UTF8.self))")
    let a = try fm.attributesOfItem(atPath: root + "/a.txt"), h = try fm.attributesOfItem(atPath: root + "/hard.txt")
    out.append("same inode \((a[.systemFileNumber] as? NSNumber) == (h[.systemFileNumber] as? NSNumber)) same device \((a[.systemNumber] as? NSNumber) == (h[.systemNumber] as? NSNumber))")
  } catch { out.append("hard link error \((error as NSError).code)") }
  do { try fm.linkItem(atPath: root + "/a.txt", toPath: root + "/hard.txt") } catch { out.append("link again \((error as NSError).domain) \((error as NSError).code)") }
  do {
    try fm.linkItem(at: URL(fileURLWithPath: root + "/d/b.txt"), to: URL(fileURLWithPath: root + "/hard2.txt"))
    out.append("url link \(fm.fileExists(atPath: root + "/hard2.txt"))")
  } catch { out.append("url link error") }
  do {
    try fm.createSymbolicLink(at: URL(fileURLWithPath: root + "/sym"), withDestinationURL: URL(fileURLWithPath: root + "/d"))
    out.append("symlink -> \((try? fm.destinationOfSymbolicLink(atPath: root + "/sym")).map { $0.replacingOccurrences(of: root, with: "ROOT") } ?? "nil")")
    out.append("through symlink \(fm.fileExists(atPath: root + "/sym/b.txt"))")
  } catch { out.append("symlink error") }
  out.append("deletable \(fm.isDeletableFile(atPath: root + "/a.txt")) \(fm.isDeletableFile(atPath: root + "/none")) \(fm.isDeletableFile(atPath: "/"))")
  out.append("components \(fm.componentsToDisplay(forPath: "/tmp") ?? []) \(fm.componentsToDisplay(forPath: root + "/none") == nil)")
  if let fs = try? fm.attributesOfFileSystem(forPath: root) {
    let size = (fs[.systemSize] as? NSNumber)?.int64Value ?? 0, free = (fs[.systemFreeSize] as? NSNumber)?.int64Value ?? -1
    out.append("file system keys \(fs.keys.map(\.rawValue).sorted()) size>0 \(size > 0) free<=size \(free <= size)")
  }
  do { _ = try fm.attributesOfFileSystem(forPath: root + "/none") } catch { out.append("file system missing \((error as NSError).code)") }
  out.append("bytes \("ab".lengthOfBytes(using: .utf16)) \("é".lengthOfBytes(using: .utf8)) \("é".lengthOfBytes(using: .ascii)) \("abc".lengthOfBytes(using: .utf32))")
  out.append("max \("ab".maximumLengthOfBytes(using: .utf8)) \("ab".maximumLengthOfBytes(using: .utf16))")
  out.append("format \("x".appendingFormat("%d-%@", 3, "y")) \("".appendingFormat("%.1f", 2.25))")
  out.append("localized \(NSLocalizedString("some key", comment: "c")) \(NSLocalizedString("k2", value: "fallback", comment: ""))")
  out.append("os at least \(ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: 1, minorVersion: 0, patchVersion: 0))) "
             + "\(ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: 999, minorVersion: 0, patchVersion: 0)))")
  let d = UserDefaults(suiteName: "fmmisc.test")!
  d.register(defaults: ["reg": 7])
  out.append("registered \(d.integer(forKey: "reg"))")
  out.append("names \(Notification.Name.NSCalendarDayChanged.rawValue) \(Notification.Name.NSSystemTimeZoneDidChange.rawValue)")
  for n in [NSNumber(value: 300), NSNumber(value: -1), NSNumber(value: 3.75), NSNumber(value: UInt64(Int64.max)), NSNumber(value: true)] {
    out.append("number \(n.int8Value) \(n.uint8Value) \(n.int16Value) \(n.uint16Value) \(n.int32Value) \(n.uint32Value) \(n.int64Value) \(n.uint64Value) \(n.intValue) \(n.uintValue) \(n.floatValue) \(n.boolValue)")
  }
  try? fm.removeItem(atPath: root)
  return out
}

let expected_fmmisc: [String] = [
  "subpaths [\"a.txt\", \"d\", \"d/b.txt\", \"d/e\", \"d/e/c\"] missing true",
  "hard link hello",
  "same inode true same device true",
  "link again NSCocoaErrorDomain 516",
  "url link true",
  "symlink -> ROOT/d",
  "through symlink true",
  "deletable true true false",
  "components [\"/\", \"tmp\"] false",
  "file system keys [\"NSFileSystemFreeNodes\", \"NSFileSystemFreeSize\", \"NSFileSystemNodes\", \"NSFileSystemNumber\", \"NSFileSystemSize\"] size>0 true free<=size true",
  "file system missing 260",
  "bytes 4 2 0 12",
  "max 6 4",
  "format x3-y 2.2",
  "localized some key fallback",
  "os at least true false",
  "registered 7",
  "names NSCalendarDayChangedNotification kCFTimeZoneSystemTimeZoneDidChangeNotification",
  "number 44 44 300 300 300 300 300 300 300 300 300.0 true",
  "number -1 255 -1 65535 -1 4294967295 -1 18446744073709551615 -1 18446744073709551615 -1.0 true",
  "number 3 3 3 3 3 3 3 3 3 3 3.75 true",
  "number -1 255 -1 65535 -1 4294967295 9223372036854775807 9223372036854775807 9223372036854775807 9223372036854775807 9.223372e+18 true",
  "number 1 1 1 1 1 1 1 1 1 1 1.0 true",
]


@_silgen_name("swl_fmmisc_all") public func fmmiscAll() -> Int {
  let got = fmmiscCases()
  if got.count != expected_fmmisc.count {
    print("fmmisc: \(got.count) cases, \(expected_fmmisc.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_fmmisc).enumerated() where g != e {
    print("fmmisc case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
