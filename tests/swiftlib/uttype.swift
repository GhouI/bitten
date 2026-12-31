// UniformTypeIdentifiers: declared types, conformance, tags, dynamic types,
// Codable, and URLResourceValues.contentType.
import Foundation
import UniformTypeIdentifiers

@_silgen_name("swl_ut_types") public func types() -> Int {
  var bad = 0
  if UTType.png.identifier != "public.png" || UTType("public.PNG") != .png { bad |= 1 }
  if !UTType.png.conforms(to: .image) || !UTType.png.conforms(to: .data) || !UTType.png.conforms(to: .item) { bad |= 2 }
  if UTType.png.conforms(to: .text) || !UTType.image.isSupertype(of: .jpeg) || !UTType.jpeg.isSubtype(of: .image) { bad |= 4 }
  if UTType.applicationBundle.conforms(to: .application) == false || !UTType.applicationBundle.conforms(to: .directory) { bad |= 8 }
  if UTType(filenameExtension: "JPG") != .jpeg || UTType(mimeType: "application/json") != .json { bad |= 0x10 }
  if UTType.jpeg.preferredFilenameExtension != "jpeg" || UTType.json.preferredMIMEType != "application/json" { bad |= 0x20 }
  if UTType("com.example.nothing") != nil { bad |= 0x40 }
  if !UTType.pythonScript.conforms(to: .script) || !UTType.osaScript.conforms(to: .script) { bad |= 0x80 }
  if UTType.unixExecutable.conforms(to: .executable) == false || !UTType.exe.conforms(to: .executable) { bad |= 0x100 }
  // An unknown extension: a dynamic type under the type asked for.
  guard let dyn = UTType(filenameExtension: "frobz", conformingTo: .text) else { return bad | 0x200 }
  if !dyn.isDynamic || dyn.isDeclared || !dyn.conforms(to: .text) || dyn.conforms(to: .image) { bad |= 0x400 }
  if dyn.preferredFilenameExtension != "frobz" { bad |= 0x800 }
  if UTType(filenameExtension: "png", conformingTo: .text)?.isDynamic != true { bad |= 0x1000 }
  if UTType.png.tags[.filenameExtension] != ["png"] { bad |= 0x2000 }
  let mine = UTType(exportedAs: "com.example.thing", conformingTo: .json)
  if !mine.conforms(to: .text) || UTType("com.example.thing") == nil { bad |= 0x4000 }
  // the rest of the documented types
  if !UTType.heic.conforms(to: .heif) || !UTType.heics.conforms(to: .image) || UTType(filenameExtension: "heif") != .heif { bad |= 0x8000 }
  if !UTType.commaSeparatedText.conforms(to: .delimitedText) || !UTType.mpeg4Audio.conforms(to: .audio) { bad |= 0x10000 }
  if UTType(filenameExtension: "m4a")?.conforms(to: .mpeg4Audio) != true || UTType(mimeType: "image/jxl") != .jpegxl { bad |= 0x20000 }
  if UTType(filenameExtension: "prefpane", conformingTo: .bundle) != .systemPreferencesPane { bad |= 0x40000 }
  if UTType(tag: "PDF", tagClass: .filenameExtension, conformingTo: nil) != .pdf { bad |= 0x80000 }
  if UTType(tag: "text/css", tagClass: .mimeType, conformingTo: .text) != .css { bad |= 0x100000 }
  if UTType(tag: "x", tagClass: UTTagClass(rawValue: "com.example.tag"), conformingTo: nil) != nil { bad |= 0x200000 }
  return bad
}

@_silgen_name("swl_ut_foundation") public func foundation() -> Int {
  var bad = 0
  let data = try? JSONEncoder().encode([UTType.pdf])
  if let d = data, String(decoding: d, as: UTF8.self) != "[\"com.adobe.pdf\"]" { bad |= 1 }
  if let d = data, (try? JSONDecoder().decode([UTType].self, from: d)) != [.pdf] { bad |= 2 }
  let dir = URL(fileURLWithPath: "/tmp")
  if let t = (try? dir.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .pathKey]))?.contentType {
    if t != .folder { bad |= 4 }
  } else { bad |= 8 }
  let file = URL(fileURLWithPath: "/etc/hostname.json")
  var v = URLResourceValues()
  v.name = file.lastPathComponent
  if v.contentType != .json { bad |= 0x10 }
  if dir.appendingPathComponent("notes", conformingTo: .plainText).lastPathComponent != "notes.txt" { bad |= 0x20 }
  // An item provider's file, by type.
  let path = "/tmp/bitten-uttype-\(getpid()).txt"
  FileManager.default.createFile(atPath: path, contents: Data("hi".utf8), attributes: [:])
  if let provider = NSItemProvider(contentsOf: URL(fileURLWithPath: path)) {
    final class Box: @unchecked Sendable { var url: URL?; var done = false }
    let box = Box()
    let progress = provider.loadFileRepresentation(for: .plainText, openInPlace: true) { url, _, _ in
      box.url = url
      box.done = true
    }
    for _ in 0..<100 where !box.done { RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.01)) }
    if !box.done || box.url == nil { bad |= 0x40 }
    _ = progress.fractionCompleted
  } else { bad |= 0x80 }
  if UTType("com.apple.internet-location") != .internetLocation { bad |= 0x100 }
  let object = UTType.png as AnyObject
  if String(describing: type(of: object)) != "UTType" || (object as? UTType) != .png { bad |= 0x200 }
  return bad
}
