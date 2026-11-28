// FileManager (directories, attributes, copy, move, remove, enumeration,
// symbolic links, permissions), URL resource values, reading and writing
// strings and data, FileHandle, and Process, in /tmp/bitten-fm-diff,
// against the Linux toolchain's Foundation (expected strings made by
// running the same cases there).
import Foundation

func fileCases() -> [String] {
  var out: [String] = []
  func add(_ s: String) { out.append(s) }
  let fm = FileManager.default
  let root = "/tmp/bitten-fm-diff"
  try? fm.removeItem(atPath: root)
  do {
    try fm.createDirectory(atPath: root + "/a/b", withIntermediateDirectories: true)
    add("created \(fm.fileExists(atPath: root + "/a/b"))")
    do { try fm.createDirectory(atPath: root + "/x/y", withIntermediateDirectories: false); add("no error") }
    catch { add("intermediate error \((error as NSError).code)") }
    try "hello\nworld".write(toFile: root + "/a/t.txt", atomically: true, encoding: .utf8)
    try Data([1, 2, 3]).write(to: URL(fileURLWithPath: root + "/a/b/d.bin"))
    add("read \(try String(contentsOfFile: root + "/a/t.txt", encoding: .utf8).debugDescription)")
    add("data \(Array(try Data(contentsOf: URL(fileURLWithPath: root + "/a/b/d.bin"))))")
    var isDir: ObjCBool = false
    add("exists \(fm.fileExists(atPath: root + "/a", isDirectory: &isDir)) \(isDir.boolValue)")
    add("contents \(try fm.contentsOfDirectory(atPath: root + "/a").sorted())")
    let attrs = try fm.attributesOfItem(atPath: root + "/a/t.txt")
    add("size \(attrs[.size] as! NSNumber) type \(attrs[.type] as! FileAttributeType == .typeRegular)")
    let dattrs = try fm.attributesOfItem(atPath: root + "/a")
    add("dir type \(dattrs[.type] as! FileAttributeType == .typeDirectory)")
    try fm.copyItem(atPath: root + "/a/t.txt", toPath: root + "/a/copy.txt")
    try fm.moveItem(atPath: root + "/a/copy.txt", toPath: root + "/a/b/moved.txt")
    add("after copy/move \(try fm.contentsOfDirectory(atPath: root + "/a").sorted()) \(try fm.contentsOfDirectory(atPath: root + "/a/b").sorted())")
    do { try fm.copyItem(atPath: root + "/a/t.txt", toPath: root + "/a/b/moved.txt"); add("overwrote") }
    catch { add("copy exists error \((error as NSError).code)") }
    do { _ = try String(contentsOfFile: root + "/missing", encoding: .utf8); add("read missing") }
    catch { add("missing error \((error as NSError).code) \((error as NSError).domain)") }
    var walked: [String] = []
    if let e = fm.enumerator(atPath: root) { while let p = e.nextObject() as? String { walked.append(p) } }
    add("enumerated \(walked.sorted())")
    add("subpaths \(try fm.subpathsOfDirectory(atPath: root + "/a").sorted())")
    let url = URL(fileURLWithPath: root + "/a/t.txt")
    let rv = try url.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey, .nameKey, .isRegularFileKey])
    add("resources \(rv.fileSize!) \(rv.isDirectory!) \(rv.name!) \(rv.isRegularFile!)")
    let dirURL = URL(fileURLWithPath: root + "/a", isDirectory: true)
    let listed = try fm.contentsOfDirectory(at: dirURL, includingPropertiesForKeys: nil).map { $0.lastPathComponent }.sorted()
    add("urls \(listed) \(dirURL.hasDirectoryPath) \(dirURL.appendingPathComponent("t.txt").path)")
    try fm.createSymbolicLink(atPath: root + "/link", withDestinationPath: root + "/a/t.txt")
    add("symlink \(try fm.destinationOfSymbolicLink(atPath: root + "/link")) \(try String(contentsOfFile: root + "/link", encoding: .utf8).count)")
    add("resolved \(URL(fileURLWithPath: root + "/link").resolvingSymlinksInPath().lastPathComponent)")
    // FileHandle
    let fh = try FileHandle(forUpdating: URL(fileURLWithPath: root + "/a/t.txt"))
    let first = try fh.read(upToCount: 5)
    add("handle read \(String(decoding: first ?? Data(), as: UTF8.self))")
    try fh.seek(toOffset: 0)
    try fh.seekToEnd()
    try fh.write(contentsOf: Data("!".utf8))
    add("handle offset \(try fh.offset())")
    try fh.close()
    add("appended \(try String(contentsOfFile: root + "/a/t.txt", encoding: .utf8).debugDescription)")
    try "x".write(toFile: root + "/a/t.txt", atomically: false, encoding: .utf8)
    add("rewritten \(try String(contentsOfFile: root + "/a/t.txt", encoding: .utf8))")
    add("utf16 \(try "é".data(using: .utf16BigEndian)!.map { $0 }) \(String(data: Data([0, 0x41]), encoding: .utf16BigEndian)!)")
    // permissions and removal
    try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: root + "/a/t.txt")
    add("perms \(String((try fm.attributesOfItem(atPath: root + "/a/t.txt")[.posixPermissions] as! NSNumber).intValue, radix: 8))")
    add("writable \(fm.isWritableFile(atPath: root + "/a/t.txt")) readable \(fm.isReadableFile(atPath: root + "/nope"))")
    try fm.removeItem(atPath: root + "/a")
    add("removed \(fm.fileExists(atPath: root + "/a")) \(try fm.contentsOfDirectory(atPath: root).sorted())")
    // a process
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/echo")
    p.arguments = ["one", "two"]
    let pipe = Pipe()
    p.standardOutput = pipe
    try p.run()
    p.waitUntilExit()
    let printed = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    add("process \(p.terminationStatus) \(printed.debugDescription) \(p.terminationReason == .exit)")
    let fail = Process()
    fail.executableURL = URL(fileURLWithPath: "/bin/sh")
    fail.arguments = ["-c", "exit 3"]
    try fail.run(); fail.waitUntilExit()
    add("exit status \(fail.terminationStatus)")
  } catch {
    add("unexpected error \(error)")
  }
  try? fm.removeItem(atPath: root)
  add("cleaned \(fm.fileExists(atPath: root))")
  return out
}

let expectedFiles: [String] = [
  "created true",
  "intermediate error 4",
  "read \"hello\\nworld\"",
  "data [1, 2, 3]",
  "exists true true",
  "contents [\"b\", \"t.txt\"]",
  "size 11 type true",
  "dir type true",
  "after copy/move [\"b\", \"t.txt\"] [\"d.bin\", \"moved.txt\"]",
  "copy exists error 516",
  "missing error 260 NSCocoaErrorDomain",
  "enumerated [\"a\", \"a/b\", \"a/b/d.bin\", \"a/b/moved.txt\", \"a/t.txt\"]",
  "subpaths [\"b\", \"b/d.bin\", \"b/moved.txt\", \"t.txt\"]",
  "resources 11 false t.txt true",
  "urls [\"b\", \"t.txt\"] true /tmp/bitten-fm-diff/a/t.txt",
  "symlink /tmp/bitten-fm-diff/a/t.txt 11",
  "resolved t.txt",
  "handle read hello",
  "handle offset 12",
  "appended \"hello\\nworld!\"",
  "rewritten x",
  "utf16 [0, 233] A",
  "perms 600",
  "writable true readable false",
  "removed false [\"link\"]",
  "process 0 \"one two\\n\" true",
  "exit status 3",
  "cleaned false",
]

@_silgen_name("swl_filebehaviour_all") public func filesAll() -> Int {
  let got = fileCases()
  if got.count != expectedFiles.count {
    print("filebehaviour: \(got.count) cases, \(expectedFiles.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expectedFiles).enumerated() where g != e {
    print("filebehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
