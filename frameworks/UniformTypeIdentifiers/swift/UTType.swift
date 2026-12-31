// UniformTypeIdentifiers' Swift API (libswiftUniformTypeIdentifiers): UTType
// over a table of the system's declared types. The table holds each type's
// identifier, the types it conforms to, its filename extensions and MIME
// types; a filename extension or MIME type the table does not know gives a
// dynamic type ("dyn." + the tag) conforming to the type asked for, as
// Apple's does.
@_exported import UniformTypeIdentifiers
import Foundation

public struct UTType: Hashable, Sendable, Codable, CustomStringConvertible, CustomDebugStringConvertible {
  public let identifier: String

  internal init(_id identifier: String) { self.identifier = identifier }

  /// A declared type with this identifier, or nil.
  public init?(_ identifier: String) {
    let e = _UTTable.entry(identifier)
    guard e != nil || identifier.lowercased().hasPrefix("dyn.") else { return nil }
    self.identifier = e?.id ?? identifier
  }

  public init?(filenameExtension: String) {
    self.init(filenameExtension: filenameExtension, conformingTo: .data)
  }
  public init?(filenameExtension: String, conformingTo supertype: UTType) {
    let ext = filenameExtension.lowercased()
    guard !ext.isEmpty else { return nil }
    if let e = _UTTable.byExtension[ext]?.first(where: { UTType(_id: $0.id).conforms(to: supertype) }) {
      self.identifier = e.id
    } else {
      self.identifier = _UTTable.dynamicID("ext", ext, supertype)
    }
  }
  public init?(mimeType: String) {
    self.init(mimeType: mimeType, conformingTo: .data)
  }
  public init?(mimeType: String, conformingTo supertype: UTType) {
    let mime = mimeType.lowercased()
    guard !mime.isEmpty else { return nil }
    if let e = _UTTable.byMIME[mime]?.first(where: { UTType(_id: $0.id).conforms(to: supertype) }) {
      self.identifier = e.id
    } else {
      self.identifier = _UTTable.dynamicID("mime", mime, supertype)
    }
  }
  /// The type with this tag of the class given ("public.filename-extension",
  /// "public.mime-type"), or a dynamic one.
  public init?(tag: String, tagClass: UTTagClass, conformingTo supertype: UTType?) {
    switch tagClass {
    case .filenameExtension: self.init(filenameExtension: tag, conformingTo: supertype ?? .data)
    case .mimeType: self.init(mimeType: tag, conformingTo: supertype ?? .data)
    default: return nil
    }
  }
  /// A type the program declares in its Info.plist; here, the identifier
  /// as given (declarations are not read).
  public init(exportedAs identifier: String, conformingTo parentType: UTType? = nil) {
    self.identifier = identifier
    _UTTable.declare(identifier, parentType ?? .data)
  }
  public init(importedAs identifier: String, conformingTo parentType: UTType? = nil) {
    self.identifier = identifier
    _UTTable.declare(identifier, parentType ?? .data)
  }

  // ---- what a type is ----

  public var preferredFilenameExtension: String? { return _UTTable.entry(identifier)?.exts.first ?? _UTTable.dynamicTag(identifier, "ext") }
  public var preferredMIMEType: String? { return _UTTable.entry(identifier)?.mimes.first ?? _UTTable.dynamicTag(identifier, "mime") }
  public var localizedDescription: String? { return _UTTable.entry(identifier)?.name }
  public var isDeclared: Bool { return _UTTable.entry(identifier) != nil }
  public var isDynamic: Bool { return identifier.hasPrefix("dyn.") }
  public var isPublic: Bool { return identifier.hasPrefix("public.") }
  public var version: Int? { return nil }
  public var referenceURL: URL? { return nil }

  /// Every type this one conforms to, directly or not (not itself).
  public var supertypes: Set<UTType> {
    var out = Set<UTType>()
    var todo = _UTTable.parents(identifier)
    while let id = todo.popLast() {
      if out.insert(UTType(_id: id)).inserted { todo += _UTTable.parents(id) }
    }
    return out
  }
  public func conforms(to type: UTType) -> Bool {
    return self == type || supertypes.contains(type)
  }
  public func isSupertype(of type: UTType) -> Bool { return type != self && type.conforms(to: self) }
  public func isSubtype(of type: UTType) -> Bool { return type != self && conforms(to: type) }

  public var description: String { return identifier }
  public var debugDescription: String { return identifier }

  public static func == (a: UTType, b: UTType) -> Bool {
    return a.identifier.lowercased() == b.identifier.lowercased()
  }
  public func hash(into h: inout Hasher) { h.combine(identifier.lowercased()) }

  public init(from decoder: Decoder) throws {
    identifier = try decoder.singleValueContainer().decode(String.self)
  }
  public func encode(to encoder: Encoder) throws {
    var c = encoder.singleValueContainer()
    try c.encode(identifier)
  }

  /// The declared types with this tag ("public.filename-extension" or
  /// "public.mime-type") conforming to a type.
  public static func types(tag: String, tagClass: UTTagClass, conformingTo supertype: UTType?) -> [UTType] {
    let t = tag.lowercased()
    let list = tagClass == .filenameExtension ? _UTTable.byExtension[t] : _UTTable.byMIME[t]
    return (list ?? []).map { UTType(_id: $0.id) }.filter { supertype == nil || $0.conforms(to: supertype!) }
  }
  public var tags: [UTTagClass: [String]] {
    guard let e = _UTTable.entry(identifier) else { return [:] }
    var out: [UTTagClass: [String]] = [:]
    if !e.exts.isEmpty { out[.filenameExtension] = e.exts }
    if !e.mimes.isEmpty { out[.mimeType] = e.mimes }
    return out
  }
}

extension UTType: _ObjectiveCBridgeable {
  /// Types the program declared are declared on the other side too.
  public func _bridgeToObjectiveC() -> UTTypeReference {
    if let known = UTTypeReference(identifier) { return known }
    let parent = _UTTable.parents(identifier).first.map { UTType(_id: $0)._bridgeToObjectiveC() }
    return UTTypeReference.exportedType(withIdentifier: identifier, conformingTo: parent)
  }
  public static func _forceBridgeFromObjectiveC(_ x: UTTypeReference, result: inout UTType?) { result = _unconditionallyBridgeFromObjectiveC(x) }
  public static func _conditionallyBridgeFromObjectiveC(_ x: UTTypeReference, result: inout UTType?) -> Bool {
    result = _unconditionallyBridgeFromObjectiveC(x)
    return true
  }
  public static func _unconditionallyBridgeFromObjectiveC(_ source: UTTypeReference?) -> UTType {
    let id = source!.identifier
    if let known = UTType(id) { return known }
    /* the nearest of its supertypes: the one with the most above it */
    let parent = source!.supertypes.max { $0.supertypes.count < $1.supertypes.count }
    return UTType(exportedAs: id, conformingTo: parent.map { _unconditionallyBridgeFromObjectiveC($0) })
  }
}

public struct UTTagClass: RawRepresentable, Hashable, Sendable {
  public var rawValue: String
  public init(rawValue: String) { self.rawValue = rawValue }
  public static var filenameExtension: UTTagClass { return UTTagClass(rawValue: "public.filename-extension") }
  public static var mimeType: UTTagClass { return UTTagClass(rawValue: "public.mime-type") }
}

// ---- the table ----

internal final class _UTEntry: @unchecked Sendable {
  let id: String, parents: [String], exts: [String], mimes: [String], name: String
  init(_ id: String, _ parents: [String], _ exts: [String], _ mimes: [String], _ name: String) {
    self.id = id; self.parents = parents; self.exts = exts; self.mimes = mimes; self.name = name
  }
}

internal enum _UTTable {
  static let entries: [_UTEntry] = [
    _UTEntry("public.item", [], [], [], "item"),
    _UTEntry("public.content", [], [], [], "content"),
    _UTEntry("public.composite-content", ["public.content"], [], [], "composite content"),
    _UTEntry("public.data", ["public.item"], [], ["application/octet-stream"], "data"),
    _UTEntry("public.directory", ["public.item"], [], [], "directory"),
    _UTEntry("public.folder", ["public.directory"], [], [], "folder"),
    _UTEntry("public.volume", ["public.folder"], [], [], "volume"),
    _UTEntry("com.apple.package", ["public.directory"], [], [], "package"),
    _UTEntry("com.apple.bundle", ["public.directory"], ["bundle"], [], "bundle"),
    _UTEntry("com.apple.plugin", ["com.apple.bundle", "com.apple.package"], ["plugin"], [], "plug-in"),
    _UTEntry("public.symlink", ["public.item", "com.apple.resolvable"], [], [], "symbolic link"),
    _UTEntry("com.apple.alias-file", ["public.data", "com.apple.resolvable"], [], [], "alias"),
    _UTEntry("public.url", ["public.data"], [], [], "URL"),
    _UTEntry("public.file-url", ["public.url"], [], [], "file URL"),
    _UTEntry("com.apple.internet-location", ["public.data"], ["inetloc"], [], "Internet location"),
    _UTEntry("com.microsoft.internet-shortcut", ["public.url", "public.data"], ["url"], [], "Internet shortcut"),
    _UTEntry("com.apple.web-internet-location", ["public.data"], ["webloc"], [], "Web internet location"),
    // executables and applications
    _UTEntry("public.executable", ["public.item"], [], [], "executable"),
    _UTEntry("public.unix-executable", ["public.data", "public.executable"], [], [], "Unix executable"),
    _UTEntry("com.microsoft.windows-executable", ["public.data", "public.executable"], ["exe"], ["application/x-msdownload"], "Windows executable"),
    _UTEntry("com.apple.application", ["public.executable"], [], [], "application"),
    _UTEntry("com.apple.application-bundle", ["com.apple.application", "com.apple.bundle", "com.apple.package"], ["app"], [], "application"),
    _UTEntry("com.apple.application-and-system-extension", ["com.apple.bundle"], ["appex"], [], "application extension"),
    _UTEntry("com.apple.framework", ["com.apple.bundle"], ["framework"], [], "framework"),
    // text and code
    _UTEntry("public.text", ["public.data", "public.content"], [], ["text/*"], "text"),
    _UTEntry("public.plain-text", ["public.text"], ["txt", "text"], ["text/plain"], "plain text"),
    _UTEntry("public.utf8-plain-text", ["public.plain-text"], [], [], "Unicode text"),
    _UTEntry("public.utf16-plain-text", ["public.plain-text"], [], [], "UTF-16 text"),
    _UTEntry("public.rtf", ["public.text"], ["rtf"], ["text/rtf"], "rich text"),
    _UTEntry("public.html", ["public.text"], ["html", "htm"], ["text/html"], "HTML"),
    _UTEntry("public.xml", ["public.text"], ["xml"], ["application/xml", "text/xml"], "XML"),
    _UTEntry("public.json", ["public.text"], ["json"], ["application/json"], "JSON"),
    _UTEntry("public.yaml", ["public.text"], ["yaml", "yml"], ["application/x-yaml"], "YAML"),
    _UTEntry("public.comma-separated-values-text", ["public.delimited-values-text"], ["csv"], ["text/csv"], "comma-separated values"),
    _UTEntry("public.tab-separated-values-text", ["public.delimited-values-text"], ["tsv"], ["text/tab-separated-values"], "tab-separated values"),
    _UTEntry("public.log", ["public.plain-text"], ["log"], [], "log"),
    _UTEntry("net.daringfireball.markdown", ["public.plain-text"], ["md", "markdown"], ["text/markdown"], "Markdown"),
    _UTEntry("public.source-code", ["public.plain-text"], [], [], "source code"),
    _UTEntry("public.script", ["public.source-code"], [], [], "script"),
    _UTEntry("public.shell-script", ["public.script"], ["sh", "command"], ["application/x-sh"], "shell script"),
    _UTEntry("public.zsh-script", ["public.shell-script"], ["zsh"], [], "Zsh script"),
    _UTEntry("public.bash-script", ["public.shell-script"], ["bash"], [], "Bash script"),
    _UTEntry("public.python-script", ["public.shell-script"], ["py"], ["text/x-python-script"], "Python script"),
    _UTEntry("public.ruby-script", ["public.shell-script"], ["rb"], ["text/ruby-script"], "Ruby script"),
    _UTEntry("public.perl-script", ["public.shell-script"], ["pl", "pm"], ["text/x-perl-script"], "Perl script"),
    _UTEntry("com.netscape.javascript-source", ["public.script"], ["js", "mjs"], ["text/javascript"], "JavaScript"),
    _UTEntry("com.apple.applescript.text", ["public.script"], ["applescript"], [], "AppleScript"),
    _UTEntry("com.apple.applescript.script", ["public.data", "public.script"], ["scpt"], [], "compiled AppleScript"),
    _UTEntry("com.apple.applescript.script-bundle", ["com.apple.bundle", "com.apple.package", "public.script"], ["scptd"], [], "AppleScript bundle"),
    _UTEntry("public.swift-source", ["public.source-code"], ["swift"], [], "Swift source"),
    _UTEntry("public.c-source", ["public.source-code"], ["c"], [], "C source"),
    _UTEntry("public.c-header", ["public.source-code"], ["h"], [], "C header"),
    _UTEntry("public.c-plus-plus-source", ["public.source-code"], ["cpp", "cc", "cxx"], [], "C++ source"),
    _UTEntry("public.objective-c-source", ["public.source-code"], ["m"], [], "Objective-C source"),
    _UTEntry("com.apple.property-list", ["public.data"], ["plist"], [], "property list"),
    _UTEntry("com.apple.xml-property-list", ["public.xml", "com.apple.property-list"], [], [], "XML property list"),
    // images
    _UTEntry("public.image", ["public.data", "public.content"], [], ["image/*"], "image"),
    _UTEntry("public.png", ["public.image"], ["png"], ["image/png"], "PNG image"),
    _UTEntry("public.jpeg", ["public.image"], ["jpeg", "jpg"], ["image/jpeg"], "JPEG image"),
    _UTEntry("public.tiff", ["public.image"], ["tiff", "tif"], ["image/tiff"], "TIFF image"),
    _UTEntry("com.compuserve.gif", ["public.image"], ["gif"], ["image/gif"], "GIF image"),
    _UTEntry("public.heic", ["public.heif"], ["heic"], ["image/heic"], "HEIC image"),
    _UTEntry("org.webmproject.webp", ["public.image"], ["webp"], ["image/webp"], "WebP image"),
    _UTEntry("com.microsoft.bmp", ["public.image"], ["bmp"], ["image/bmp"], "BMP image"),
    _UTEntry("com.microsoft.ico", ["public.image"], ["ico"], ["image/vnd.microsoft.icon"], "Windows icon"),
    _UTEntry("com.apple.icns", ["public.image"], ["icns"], [], "Apple icon"),
    _UTEntry("public.svg-image", ["public.image", "public.xml"], ["svg"], ["image/svg+xml"], "SVG image"),
    _UTEntry("com.adobe.pdf", ["public.data", "public.composite-content"], ["pdf"], ["application/pdf"], "PDF document"),
    // audio and video
    _UTEntry("public.audiovisual-content", ["public.data", "public.content"], [], [], "audiovisual content"),
    _UTEntry("public.audio", ["public.audiovisual-content"], [], ["audio/*"], "audio"),
    _UTEntry("public.mp3", ["public.audio"], ["mp3"], ["audio/mpeg"], "MP3 audio"),
    _UTEntry("com.microsoft.waveform-audio", ["public.audio"], ["wav"], ["audio/wav"], "WAVE audio"),
    _UTEntry("public.aiff-audio", ["public.audio"], ["aiff", "aif"], ["audio/aiff", "audio/x-aiff"], "AIFF audio"),
    _UTEntry("public.aifc-audio", ["public.aiff-audio"], ["aifc"], [], "AIFF-C audio"),
    _UTEntry("com.apple.coreaudio-format", ["public.audio"], ["caf"], ["audio/x-caf"], "CAF audio"),
    _UTEntry("public.movie", ["public.audiovisual-content"], [], ["video/*"], "movie"),
    _UTEntry("public.mpeg-4", ["public.movie"], ["mp4"], ["video/mp4"], "MPEG-4 movie"),
    _UTEntry("com.apple.quicktime-movie", ["public.movie"], ["mov"], ["video/quicktime"], "QuickTime movie"),
    // archives, disk images, fonts
    _UTEntry("public.archive", ["public.data"], [], [], "archive"),
    _UTEntry("public.zip-archive", ["public.archive"], ["zip"], ["application/zip"], "ZIP archive"),
    _UTEntry("org.gnu.gnu-zip-archive", ["public.archive"], ["gz", "gzip"], ["application/gzip"], "gzip archive"),
    _UTEntry("public.tar-archive", ["public.archive"], ["tar"], ["application/x-tar"], "tar archive"),
    _UTEntry("public.bzip2-archive", ["public.archive"], ["bz2"], ["application/x-bzip2"], "bzip2 archive"),
    _UTEntry("public.disk-image", ["public.archive"], [], [], "disk image"),
    _UTEntry("com.apple.disk-image-udif", ["public.disk-image"], ["dmg"], [], "disk image"),
    _UTEntry("public.font", ["public.data", "public.content"], [], [], "font"),
    _UTEntry("public.truetype-ttf-font", ["public.font"], ["ttf"], ["font/ttf"], "TrueType font"),
    _UTEntry("public.opentype-font", ["public.font"], ["otf"], ["font/otf"], "OpenType font"),
    _UTEntry("public.database", ["public.data"], [], [], "database"),
    _UTEntry("public.calendar-event", ["public.data"], ["ics"], ["text/calendar"], "calendar event"),
    _UTEntry("public.vcard", ["public.text"], ["vcf"], ["text/vcard"], "vCard"),
    _UTEntry("com.apple.resolvable", [], [], [], "resolvable"),
    _UTEntry("public.mount-point", ["public.item", "com.apple.resolvable"], [], [], "mount point"),
    _UTEntry("com.apple.bookmark", ["public.data", "com.apple.resolvable"], [], [], "URL bookmark"),
    _UTEntry("public.utf16-external-plain-text", ["public.plain-text"], [], [], "UTF-16 text"),
    _UTEntry("public.delimited-values-text", ["public.text"], [], [], "delimited values"),
    _UTEntry("public.utf8-tab-separated-values-text", ["public.tab-separated-values-text", "public.utf8-plain-text"], [], [], "tab-separated values"),
    _UTEntry("public.css", ["public.text"], ["css"], ["text/css"], "CSS"),
    _UTEntry("public.assembly-source", ["public.source-code"], ["s"], [], "assembly language source"),
    _UTEntry("public.objective-c-plus-plus-source", ["public.source-code"], ["mm"], [], "Objective-C++ source"),
    _UTEntry("public.c-plus-plus-header", ["public.source-code"], ["hpp", "hh", "hxx"], [], "C++ header"),
    _UTEntry("public.php-script", ["public.shell-script"], ["php"], ["text/php"], "PHP script"),
    _UTEntry("public.make-source", ["public.script"], ["mk"], [], "makefile"),
    _UTEntry("com.apple.binary-property-list", ["com.apple.property-list"], [], [], "binary property list"),
    _UTEntry("com.apple.rtfd", ["com.apple.package", "public.composite-content"], ["rtfd"], [], "rich text with attachments"),
    _UTEntry("com.apple.flat-rtfd", ["public.data", "public.composite-content"], [], [], "flattened rich text with attachments"),
    _UTEntry("com.apple.webarchive", ["public.data", "public.composite-content"], ["webarchive"], ["application/x-webarchive"], "web archive"),
    _UTEntry("public.camera-raw-image", ["public.image"], [], [], "raw image"),
    _UTEntry("com.apple.live-photo", ["public.image"], [], [], "Live Photo"),
    _UTEntry("public.heif", ["public.image"], ["heif"], ["image/heif"], "HEIF image"),
    _UTEntry("public.heics", ["public.heif"], ["heics"], ["image/heic-sequence"], "HEIC image sequence"),
    _UTEntry("com.ilm.openexr-image", ["public.image"], ["exr"], ["image/x-exr"], "OpenEXR image"),
    _UTEntry("com.adobe.raw-image", ["public.camera-raw-image"], ["dng"], ["image/x-adobe-dng"], "DNG image"),
    _UTEntry("public.jpeg-xl", ["public.image"], ["jxl"], ["image/jxl"], "JPEG XL image"),
    _UTEntry("public.3d-content", ["public.content"], [], [], "3D content"),
    _UTEntry("com.pixar.universal-scene-description", ["public.data", "public.3d-content"], ["usd", "usda", "usdc"], [], "Universal Scene Description"),
    _UTEntry("com.pixar.universal-scene-description-mobile", ["public.data", "public.3d-content"], ["usdz"], ["model/vnd.usdz+zip"], "Universal Scene Description package"),
    _UTEntry("com.apple.reality", ["public.data", "public.3d-content"], ["reality"], ["model/vnd.reality"], "Reality file"),
    _UTEntry("com.apple.scenekit.scene", ["public.3d-content"], ["scn"], [], "SceneKit scene"),
    _UTEntry("com.apple.arobject", ["public.data"], ["arobject"], [], "AR reference object"),
    _UTEntry("public.video", ["public.movie"], [], [], "video"),
    _UTEntry("public.mpeg", ["public.movie"], ["mpg", "mpeg"], ["video/mpeg"], "MPEG movie"),
    _UTEntry("public.mpeg-2-video", ["public.video"], ["m2v"], ["video/mpeg2"], "MPEG-2 video"),
    _UTEntry("public.mpeg-2-transport-stream", ["public.movie"], ["ts"], ["video/mp2t"], "MPEG-2 transport stream"),
    _UTEntry("public.mpeg-4-audio", ["public.mpeg-4", "public.audio"], [], ["audio/mp4"], "MPEG-4 audio"),
    _UTEntry("com.apple.m4a-audio", ["public.mpeg-4-audio"], ["m4a"], ["audio/x-m4a"], "Apple MPEG-4 audio"),
    _UTEntry("com.apple.protected-mpeg-4-audio", ["public.audio"], ["m4p"], ["audio/x-m4p"], "protected MPEG-4 audio"),
    _UTEntry("com.apple.protected-mpeg-4-video", ["public.movie"], ["m4v"], ["video/x-m4v"], "protected MPEG-4 video"),
    _UTEntry("public.avi", ["public.movie"], ["avi"], ["video/avi", "video/x-msvideo"], "AVI movie"),
    _UTEntry("public.midi-audio", ["public.audio"], ["mid", "midi"], ["audio/midi"], "MIDI audio"),
    _UTEntry("public.playlist", [], [], [], "playlist"),
    _UTEntry("public.m3u-playlist", ["public.text", "public.playlist"], ["m3u", "m3u8"], ["audio/mpegurl"], "M3U playlist"),
    _UTEntry("com.apple.metadata-importer", ["com.apple.plugin"], ["mdimporter"], [], "Spotlight importer"),
    _UTEntry("com.apple.quicklook-generator", ["com.apple.plugin"], ["qlgenerator"], [], "Quick Look generator"),
    _UTEntry("com.apple.xpc-service", ["com.apple.bundle", "com.apple.package"], ["xpc"], [], "XPC service"),
    _UTEntry("com.apple.systempreference.prefpane", ["com.apple.package", "com.apple.bundle"], ["prefPane"], [], "System Preferences pane"),
    _UTEntry("com.apple.archive", ["public.archive", "public.data"], ["aar"], [], "Apple Archive"),
    _UTEntry("public.spreadsheet", ["public.content"], [], [], "spreadsheet"),
    _UTEntry("public.presentation", ["public.composite-content"], [], [], "presentation"),
    _UTEntry("public.message", [], [], [], "message"),
    _UTEntry("public.contact", [], [], [], "contact"),
    _UTEntry("public.to-do-item", [], [], [], "to-do item"),
    _UTEntry("public.email-message", ["public.message"], [], [], "email message"),
    _UTEntry("public.bookmark", [], [], [], "bookmark"),
    _UTEntry("com.rsa.pkcs-12", ["public.data"], ["p12", "pfx"], ["application/x-pkcs12"], "PKCS #12 data"),
    _UTEntry("public.x509-certificate", ["public.data"], ["cer", "crt", "der"], ["application/x-x509-ca-cert"], "X.509 certificate"),
    _UTEntry("org.idpf.epub-container", ["public.data", "public.composite-content"], ["epub"], ["application/epub+zip"], "EPUB"),
    _UTEntry("com.apple.haptics.ahap", ["public.data"], ["ahap"], [], "haptic pattern"),
    _UTEntry("public.geojson", ["public.json"], ["geojson"], ["application/geo+json"], "GeoJSON"),
    _UTEntry("com.apple.linkpresentation.metadata", ["public.data"], [], [], "link metadata"),
  ]

  // Types the program's Info.plist declares, as Foundation reads them
  // (UTTypeDeclarations.m), and those it declares at run time.
  static let fromInfo: [_UTEntry] = {
    let reader = NSSelectorFromString("_bnDeclaredTypes")
    guard let cls = NSClassFromString("UTType") as? NSObject.Type, cls.responds(to: reader),
          let rows = cls.perform(reader)?.takeUnretainedValue() as? [[String]] else { return [] }
    let words = { (s: String) in s.split(separator: " ").map(String.init) }
    var seen = Set(entries.map { $0.id.lowercased() })
    return rows.filter { seen.insert($0[0].lowercased()).inserted }
      .map { _UTEntry($0[0], words($0[1]), words($0[2]), words($0[3]), $0[4]) }
  }()
  nonisolated(unsafe) static var declared: [String: _UTEntry] = {
    var d: [String: _UTEntry] = [:]
    for e in fromInfo { d[e.id.lowercased()] = e }
    return d
  }()
  static let lock = NSRecursiveLock()

  static let byID: [String: _UTEntry] = {
    var d: [String: _UTEntry] = [:]
    for e in entries { d[e.id.lowercased()] = e }
    return d
  }()
  static let byExtension: [String: [_UTEntry]] = {
    var d: [String: [_UTEntry]] = [:]
    for e in entries + fromInfo { for x in e.exts { d[x.lowercased(), default: []].append(e) } }
    return d
  }()
  static let byMIME: [String: [_UTEntry]] = {
    var d: [String: [_UTEntry]] = [:]
    for e in entries + fromInfo { for m in e.mimes where !m.hasSuffix("/*") { d[m, default: []].append(e) } }
    return d
  }()

  static func entry(_ id: String) -> _UTEntry? {
    let key = id.lowercased()
    if let e = byID[key] { return e }
    lock.lock()
    defer { lock.unlock() }
    return declared[key]
  }
  static func declare(_ id: String, _ parent: UTType) {
    let key = id.lowercased()
    if byID[key] != nil { return }
    lock.lock()
    if declared[key] == nil { declared[key] = _UTEntry(id, [parent.identifier], [], [], id) }
    lock.unlock()
  }

  /// Dynamic identifiers carry their tag and supertype in the name:
  /// "dyn." + class + "." + supertype + "." + tag (Apple encodes them; the
  /// shape only matters to this table).
  static func dynamicID(_ tagClass: String, _ tag: String, _ supertype: UTType) -> String {
    return "dyn.\(tagClass).\(supertype.identifier).\(tag)"
  }
  static func dynamicTag(_ id: String, _ tagClass: String) -> String? {
    guard id.hasPrefix("dyn.\(tagClass).") else { return nil }
    return id.split(separator: ".").last.map(String.init)
  }
  static func parents(_ id: String) -> [String] {
    if let e = entry(id) { return e.parents }
    if id.hasPrefix("dyn.") {
      // dyn.<class>.<supertype id>.<tag>: the supertype is everything between.
      var parts = id.split(separator: ".").map(String.init)
      guard parts.count >= 4 else { return ["public.data"] }
      parts.removeFirst(2)
      parts.removeLast()
      return [parts.joined(separator: ".")]
    }
    return []
  }
}

// ---- the system's types ----

extension UTType {
  public static var item: UTType { return UTType(_id: "public.item") }
  public static var content: UTType { return UTType(_id: "public.content") }
  public static var compositeContent: UTType { return UTType(_id: "public.composite-content") }
  public static var data: UTType { return UTType(_id: "public.data") }
  public static var directory: UTType { return UTType(_id: "public.directory") }
  public static var folder: UTType { return UTType(_id: "public.folder") }
  public static var volume: UTType { return UTType(_id: "public.volume") }
  public static var package: UTType { return UTType(_id: "com.apple.package") }
  public static var bundle: UTType { return UTType(_id: "com.apple.bundle") }
  public static var pluginBundle: UTType { return UTType(_id: "com.apple.plugin") }
  public static var symbolicLink: UTType { return UTType(_id: "public.symlink") }
  public static var aliasFile: UTType { return UTType(_id: "com.apple.alias-file") }
  public static var url: UTType { return UTType(_id: "public.url") }
  public static var fileURL: UTType { return UTType(_id: "public.file-url") }
  public static var internetLocation: UTType { return UTType(_id: "com.apple.internet-location") }
  public static var internetShortcut: UTType { return UTType(_id: "com.microsoft.internet-shortcut") }
  public static var executable: UTType { return UTType(_id: "public.executable") }
  public static var unixExecutable: UTType { return UTType(_id: "public.unix-executable") }
  public static var exe: UTType { return UTType(_id: "com.microsoft.windows-executable") }
  public static var application: UTType { return UTType(_id: "com.apple.application") }
  public static var applicationBundle: UTType { return UTType(_id: "com.apple.application-bundle") }
  public static var applicationExtension: UTType { return UTType(_id: "com.apple.application-and-system-extension") }
  public static var framework: UTType { return UTType(_id: "com.apple.framework") }
  public static var text: UTType { return UTType(_id: "public.text") }
  public static var plainText: UTType { return UTType(_id: "public.plain-text") }
  public static var utf8PlainText: UTType { return UTType(_id: "public.utf8-plain-text") }
  public static var utf16PlainText: UTType { return UTType(_id: "public.utf16-plain-text") }
  public static var rtf: UTType { return UTType(_id: "public.rtf") }
  public static var html: UTType { return UTType(_id: "public.html") }
  public static var xml: UTType { return UTType(_id: "public.xml") }
  public static var json: UTType { return UTType(_id: "public.json") }
  public static var yaml: UTType { return UTType(_id: "public.yaml") }
  public static var commaSeparatedText: UTType { return UTType(_id: "public.comma-separated-values-text") }
  public static var tabSeparatedText: UTType { return UTType(_id: "public.tab-separated-values-text") }
  public static var log: UTType { return UTType(_id: "public.log") }
  public static var sourceCode: UTType { return UTType(_id: "public.source-code") }
  public static var script: UTType { return UTType(_id: "public.script") }
  public static var shellScript: UTType { return UTType(_id: "public.shell-script") }
  public static var pythonScript: UTType { return UTType(_id: "public.python-script") }
  public static var rubyScript: UTType { return UTType(_id: "public.ruby-script") }
  public static var perlScript: UTType { return UTType(_id: "public.perl-script") }
  public static var javaScript: UTType { return UTType(_id: "com.netscape.javascript-source") }
  public static var appleScript: UTType { return UTType(_id: "com.apple.applescript.text") }
  public static var osaScript: UTType { return UTType(_id: "com.apple.applescript.script") }
  public static var osaScriptBundle: UTType { return UTType(_id: "com.apple.applescript.script-bundle") }
  public static var swiftSource: UTType { return UTType(_id: "public.swift-source") }
  public static var cSource: UTType { return UTType(_id: "public.c-source") }
  public static var cHeader: UTType { return UTType(_id: "public.c-header") }
  public static var cPlusPlusSource: UTType { return UTType(_id: "public.c-plus-plus-source") }
  public static var objectiveCSource: UTType { return UTType(_id: "public.objective-c-source") }
  public static var propertyList: UTType { return UTType(_id: "com.apple.property-list") }
  public static var xmlPropertyList: UTType { return UTType(_id: "com.apple.xml-property-list") }
  public static var image: UTType { return UTType(_id: "public.image") }
  public static var png: UTType { return UTType(_id: "public.png") }
  public static var jpeg: UTType { return UTType(_id: "public.jpeg") }
  public static var tiff: UTType { return UTType(_id: "public.tiff") }
  public static var gif: UTType { return UTType(_id: "com.compuserve.gif") }
  public static var heic: UTType { return UTType(_id: "public.heic") }
  public static var webP: UTType { return UTType(_id: "org.webmproject.webp") }
  public static var bmp: UTType { return UTType(_id: "com.microsoft.bmp") }
  public static var ico: UTType { return UTType(_id: "com.microsoft.ico") }
  public static var icns: UTType { return UTType(_id: "com.apple.icns") }
  public static var svg: UTType { return UTType(_id: "public.svg-image") }
  public static var pdf: UTType { return UTType(_id: "com.adobe.pdf") }
  public static var audiovisualContent: UTType { return UTType(_id: "public.audiovisual-content") }
  public static var audio: UTType { return UTType(_id: "public.audio") }
  public static var mp3: UTType { return UTType(_id: "public.mp3") }
  public static var wav: UTType { return UTType(_id: "com.microsoft.waveform-audio") }
  public static var aiff: UTType { return UTType(_id: "public.aiff-audio") }
  public static var movie: UTType { return UTType(_id: "public.movie") }
  public static var mpeg4Movie: UTType { return UTType(_id: "public.mpeg-4") }
  public static var quickTimeMovie: UTType { return UTType(_id: "com.apple.quicktime-movie") }
  public static var archive: UTType { return UTType(_id: "public.archive") }
  public static var zip: UTType { return UTType(_id: "public.zip-archive") }
  public static var gzip: UTType { return UTType(_id: "org.gnu.gnu-zip-archive") }
  public static var diskImage: UTType { return UTType(_id: "public.disk-image") }
  public static var font: UTType { return UTType(_id: "public.font") }
  public static var database: UTType { return UTType(_id: "public.database") }
  public static var calendarEvent: UTType { return UTType(_id: "public.calendar-event") }
  public static var vCard: UTType { return UTType(_id: "public.vcard") }
  public static var resolvable: UTType { return UTType(_id: "com.apple.resolvable") }
  public static var mountPoint: UTType { return UTType(_id: "public.mount-point") }
  public static var urlBookmarkData: UTType { return UTType(_id: "com.apple.bookmark") }
  public static var utf16ExternalPlainText: UTType { return UTType(_id: "public.utf16-external-plain-text") }
  public static var delimitedText: UTType { return UTType(_id: "public.delimited-values-text") }
  public static var utf8TabSeparatedText: UTType { return UTType(_id: "public.utf8-tab-separated-values-text") }
  public static var css: UTType { return UTType(_id: "public.css") }
  public static var assemblyLanguageSource: UTType { return UTType(_id: "public.assembly-source") }
  public static var objectiveCPlusPlusSource: UTType { return UTType(_id: "public.objective-c-plus-plus-source") }
  public static var cPlusPlusHeader: UTType { return UTType(_id: "public.c-plus-plus-header") }
  public static var phpScript: UTType { return UTType(_id: "public.php-script") }
  public static var makefile: UTType { return UTType(_id: "public.make-source") }
  public static var binaryPropertyList: UTType { return UTType(_id: "com.apple.binary-property-list") }
  public static var rtfd: UTType { return UTType(_id: "com.apple.rtfd") }
  public static var flatRTFD: UTType { return UTType(_id: "com.apple.flat-rtfd") }
  public static var webArchive: UTType { return UTType(_id: "com.apple.webarchive") }
  public static var rawImage: UTType { return UTType(_id: "public.camera-raw-image") }
  public static var livePhoto: UTType { return UTType(_id: "com.apple.live-photo") }
  public static var heif: UTType { return UTType(_id: "public.heif") }
  public static var heics: UTType { return UTType(_id: "public.heics") }
  public static var exr: UTType { return UTType(_id: "com.ilm.openexr-image") }
  public static var dng: UTType { return UTType(_id: "com.adobe.raw-image") }
  public static var jpegxl: UTType { return UTType(_id: "public.jpeg-xl") }
  public static var threeDContent: UTType { return UTType(_id: "public.3d-content") }
  public static var usd: UTType { return UTType(_id: "com.pixar.universal-scene-description") }
  public static var usdz: UTType { return UTType(_id: "com.pixar.universal-scene-description-mobile") }
  public static var realityFile: UTType { return UTType(_id: "com.apple.reality") }
  public static var sceneKitScene: UTType { return UTType(_id: "com.apple.scenekit.scene") }
  public static var arReferenceObject: UTType { return UTType(_id: "com.apple.arobject") }
  public static var video: UTType { return UTType(_id: "public.video") }
  public static var mpeg: UTType { return UTType(_id: "public.mpeg") }
  public static var mpeg2Video: UTType { return UTType(_id: "public.mpeg-2-video") }
  public static var mpeg2TransportStream: UTType { return UTType(_id: "public.mpeg-2-transport-stream") }
  public static var mpeg4Audio: UTType { return UTType(_id: "public.mpeg-4-audio") }
  public static var appleProtectedMPEG4Audio: UTType { return UTType(_id: "com.apple.protected-mpeg-4-audio") }
  public static var appleProtectedMPEG4Video: UTType { return UTType(_id: "com.apple.protected-mpeg-4-video") }
  public static var avi: UTType { return UTType(_id: "public.avi") }
  public static var midi: UTType { return UTType(_id: "public.midi-audio") }
  public static var playlist: UTType { return UTType(_id: "public.playlist") }
  public static var m3uPlaylist: UTType { return UTType(_id: "public.m3u-playlist") }
  public static var spotlightImporter: UTType { return UTType(_id: "com.apple.metadata-importer") }
  public static var quickLookGenerator: UTType { return UTType(_id: "com.apple.quicklook-generator") }
  public static var xpcService: UTType { return UTType(_id: "com.apple.xpc-service") }
  public static var systemPreferencesPane: UTType { return UTType(_id: "com.apple.systempreference.prefpane") }
  public static var appleArchive: UTType { return UTType(_id: "com.apple.archive") }
  public static var spreadsheet: UTType { return UTType(_id: "public.spreadsheet") }
  public static var presentation: UTType { return UTType(_id: "public.presentation") }
  public static var message: UTType { return UTType(_id: "public.message") }
  public static var contact: UTType { return UTType(_id: "public.contact") }
  public static var toDoItem: UTType { return UTType(_id: "public.to-do-item") }
  public static var emailMessage: UTType { return UTType(_id: "public.email-message") }
  public static var bookmark: UTType { return UTType(_id: "public.bookmark") }
  public static var pkcs12: UTType { return UTType(_id: "com.rsa.pkcs-12") }
  public static var x509Certificate: UTType { return UTType(_id: "public.x509-certificate") }
  public static var epub: UTType { return UTType(_id: "org.idpf.epub-container") }
  public static var ahap: UTType { return UTType(_id: "com.apple.haptics.ahap") }
  public static var geoJSON: UTType { return UTType(_id: "public.geojson") }
  public static var linkPresentationMetadata: UTType { return UTType(_id: "com.apple.linkpresentation.metadata") }
  public static var markdown: UTType { return UTType(_id: "net.daringfireball.markdown") }
  public static var bz2: UTType { return UTType(_id: "public.bzip2-archive") }
  public static var tarArchive: UTType { return UTType(_id: "public.tar-archive") }
}

// ---- Foundation ----

extension URLResourceValues {
  /// The file's type: the type identifier Foundation fetched, else what the
  /// directory flags and the filename extension say.
  public var contentType: UTType? {
    if let id = allValues[.typeIdentifierKey] as? String, let t = UTType(id) { return t }
    if (allValues[.isDirectoryKey] as? Bool) == true {
      if (allValues[.isPackageKey] as? Bool) == true {
        if let path = allValues[.pathKey] as? String, path.hasSuffix(".app") { return .applicationBundle }
        return .package
      }
      return .folder
    }
    if (allValues[.isSymbolicLinkKey] as? Bool) == true { return .symbolicLink }
    if let name = (allValues[.nameKey] as? String) ?? (allValues[.pathKey] as? String),
       let dot = name.lastIndex(of: "."), dot != name.startIndex {
      return UTType(filenameExtension: String(name[name.index(after: dot)...]))
    }
    if (allValues[.isRegularFileKey] as? Bool) == true { return .data }
    return nil
  }
}

extension URL {
  /// A file URL for a name with the type's preferred extension.
  public func appendingPathComponent(_ partialName: String, conformingTo contentType: UTType) -> URL {
    guard let ext = contentType.preferredFilenameExtension else { return appendingPathComponent(partialName) }
    return appendingPathComponent(partialName).appendingPathExtension(ext)
  }
}

// ---- item providers ----

extension NSItemProvider {
  /// A file of the given type: a copy (removed when the handler returns,
  /// as on macOS), or the file itself when opening in place is allowed.
  public func loadFileRepresentation(for contentType: UTType, openInPlace: Bool = false,
                                     completionHandler: @escaping @Sendable (URL?, Bool, Error?) -> Void) -> Progress {
    let progress: Progress?
    if openInPlace {
      progress = loadInPlaceFileRepresentation(forTypeIdentifier: contentType.identifier) { url, inPlace, error in
        completionHandler(url, inPlace, error)
      }
    } else {
      progress = loadFileRepresentation(forTypeIdentifier: contentType.identifier) { url, error in
        completionHandler(url, false, error)
      }
    }
    return progress ?? Progress(totalUnitCount: 1)
  }

  /// The registered type identifiers as types.
  public var registeredContentTypes: [UTType] {
    return registeredTypeIdentifiers.compactMap { UTType($0) }
  }
}
