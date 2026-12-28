// Smaller Foundation API: string byte lengths and appended formats,
// NSLocalizedString, URL bookmarks, and the system's change notifications.

extension StringProtocol {
  /// The bytes the text takes in an encoding, without a byte order mark
  /// (0 when it cannot be encoded).
  public func lengthOfBytes(using encoding: String.Encoding) -> Int {
    switch encoding {
    case .utf8: return utf8.count
    case .utf16, .utf16BigEndian, .utf16LittleEndian, .unicode: return utf16.count * 2
    case .utf32, .utf32BigEndian, .utf32LittleEndian: return unicodeScalars.count * 4
    default: return String(self).data(using: encoding)?.count ?? 0
    }
  }
  /// At most this many bytes in the encoding, whatever the text holds.
  public func maximumLengthOfBytes(using encoding: String.Encoding) -> Int {
    let units = utf16.count
    switch encoding {
    case .utf8: return units * 3
    case .utf16, .utf16BigEndian, .utf16LittleEndian, .unicode: return units * 2
    case .utf32, .utf32BigEndian, .utf32LittleEndian: return units * 4
    default: return units * 4
    }
  }
  public func appendingFormat<T: StringProtocol>(_ format: T, _ arguments: CVarArg...) -> String {
    return String(self) + String(format: String(format), arguments: arguments)
  }
}

/// The text for a key in the bundle's strings (the key, or `value`, when
/// none is there).
public func NSLocalizedString(_ key: String, tableName: String? = nil, bundle: Bundle = Bundle.main, value: String = "",
                              comment: String) -> String {
  return bundle.localizedString(forKey: key, value: value, table: tableName)
}

extension URL {
  public typealias BookmarkCreationOptions = NSURL.BookmarkCreationOptions
  public typealias BookmarkResolutionOptions = NSURL.BookmarkResolutionOptions

  /// A bookmark here is the file's absolute path with the file's identity
  /// (device and inode) when it exists: resolving finds the path again, and
  /// reports the bookmark stale when the file there is not the same one.
  public func bookmarkData(options: BookmarkCreationOptions = [], includingResourceValuesForKeys keys: Set<URLResourceKey>? = nil,
                           relativeTo relativeURL: URL? = nil) throws -> Data {
    guard isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }
    let path = standardizedFileURL.path
    guard FileManager.default.fileExists(atPath: path) else { throw CocoaError(.fileReadNoSuchFile) }
    var text = URL._bookmarkMagic + path
    if let id = URL._fileIdentity(path) { text += "\n" + id }
    return Data(text.utf8)
  }
  public init(resolvingBookmarkData data: __shared Data, options: BookmarkResolutionOptions = [], relativeTo relativeURL: __shared URL? = nil,
              bookmarkDataIsStale: inout Bool) throws {
    let text = String(decoding: data, as: UTF8.self)
    guard text.hasPrefix(URL._bookmarkMagic) else { throw CocoaError(.fileReadCorruptFile) }
    let lines = text.dropFirst(URL._bookmarkMagic.count).split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
    let path = String(lines[0])
    guard FileManager.default.fileExists(atPath: path) else { throw CocoaError(.fileReadNoSuchFile) }
    bookmarkDataIsStale = lines.count > 1 && URL._fileIdentity(path) != String(lines[1])
    self.init(fileURLWithPath: path)
  }
  public init(resolvingAliasFileAt url: __shared URL, options: BookmarkResolutionOptions = []) throws {
    self.init(_nsurl: try NSURL(resolvingAliasFileAt: url, options: options))
  }
  /// The values as they are now: a bookmark here keeps none of its own.
  public static func resourceValues(forKeys keys: Set<URLResourceKey>, fromBookmarkData data: Data) -> URLResourceValues? {
    var stale = false
    guard let url = try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &stale) else { return nil }
    return try? url.resourceValues(forKeys: keys)
  }
  public static func bookmarkData(withContentsOf url: URL) throws -> Data { return try Data(contentsOf: url) }
  public static func writeBookmarkData(_ data: Data, to url: URL) throws { try data.write(to: url) }

  internal static let _bookmarkMagic = "bitten-bookmark\n"
  internal static func _fileIdentity(_ path: String) -> String? {
    guard let a = try? FileManager.default.attributesOfItem(atPath: path),
          let device = a[.systemNumber], let inode = a[.systemFileNumber] else { return nil }
    return "\(device):\(inode)"
  }
}

extension Notification.Name {
  public static let NSCalendarDayChanged = Notification.Name("NSCalendarDayChangedNotification")
  public static let NSSystemClockDidChange = Notification.Name("NSSystemClockDidChangeNotification")
  public static let NSSystemTimeZoneDidChange = Notification.Name("kCFTimeZoneSystemTimeZoneDidChangeNotification")
  public static let NSCurrentLocaleDidChange = Notification.Name("kCFLocaleCurrentLocaleDidChangeNotification")
}

extension NSKeyedUnarchiver {
  public static func unarchivedObject<DecodedObjectType>(
    ofClass cls: DecodedObjectType.Type,
    from data: Data
  ) throws -> DecodedObjectType? where DecodedObjectType: NSObject, DecodedObjectType: NSCoding {
    let obj = try self.unarchivedObject(ofClasses: [cls], from: data)
    return obj as? DecodedObjectType
  }

  public static func unarchivedObject(
    ofClasses classes: [AnyClass],
    from data: Data
  ) throws -> Any? {
    let set = NSSet(array: classes)
    return try self.unarchivedObject(ofClasses: (set as? Set<AnyHashable>), from: data)
  }

  public static func unarchivedArrayOfObjects<DecodedObjectType>(
    ofClass cls: DecodedObjectType.Type,
    from data: Data
  ) throws -> [DecodedObjectType]? where DecodedObjectType: NSObject, DecodedObjectType: NSCoding {
    let obj = try self.unarchivedObject(ofClasses: [NSArray.self, cls], from: data)
    return obj as? [DecodedObjectType]
  }
}
