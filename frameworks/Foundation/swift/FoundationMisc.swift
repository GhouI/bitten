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

extension FileManager {
  /// Everything below a folder, one file at a time. The handler is asked
  /// about each file that cannot be read; false ends the walk.
  public func enumerator(at url: URL, includingPropertiesForKeys keys: [URLResourceKey]?, options mask: FileManager.DirectoryEnumerationOptions = [],
                         errorHandler handler: ((URL, Error) -> Bool)? = nil) -> FileManager.DirectoryEnumerator? {
    guard let handler else { return __enumerator(at: url, includingPropertiesForKeys: keys, options: mask, errorHandler: nil) }
    return withoutActuallyEscaping(handler) { _ in
      __enumerator(at: url, includingPropertiesForKeys: keys, options: mask) { handler($0, $1) }
    }
  }
}

extension NSString {
  public convenience init(format: __shared NSString, _ args: CVarArg...) {
    self.init(format: format as String, arguments: getVaList(args))
  }
  @nonobjc public convenience init(string aString: __shared NSString) { self.init(string: aString as String) }
  public func appendingFormat(_ format: NSString, _ args: CVarArg...) -> NSString {
    return withVaList(args) { appending(NSString(format: format as String, arguments: $0) as String) as NSString }
  }
}
extension NSMutableString {
  public func appendFormat(_ format: NSString, _ args: CVarArg...) {
    withVaList(args) { append(NSString(format: format as String, arguments: $0) as String) }
  }
}

extension Progress {
  public var estimatedTimeRemaining: TimeInterval? {
    get { return __estimatedTimeRemaining?.doubleValue }
    set { __estimatedTimeRemaining = newValue.map { NSNumber(value: $0) } }
  }
  public var throughput: Int? {
    get { return __throughput?.intValue }
    set { __throughput = newValue.map { NSNumber(value: $0) } }
  }
  public var fileTotalCount: Int? {
    get { return __fileTotalCount?.intValue }
    set { __fileTotalCount = newValue.map { NSNumber(value: $0) } }
  }
  public var fileCompletedCount: Int? {
    get { return __fileCompletedCount?.intValue }
    set { __fileCompletedCount = newValue.map { NSNumber(value: $0) } }
  }
}

extension URLCache {
  public convenience init(memoryCapacity: Int, diskCapacity: Int, directory: URL? = nil) {
    self.init(__memoryCapacity: memoryCapacity, diskCapacity: diskCapacity, directoryURL: directory)
  }
}

extension NSExpression {
  public convenience init(format expressionFormat: __shared String, _ args: CVarArg...) {
    self.init(format: expressionFormat, arguments: getVaList(args))
  }
  public convenience init<Root, Value>(forKeyPath keyPath: KeyPath<Root, Value>) {
    guard let path = keyPath._kvcKeyPathString else { fatalError("Could not extract a String from KeyPath \(keyPath)") }
    self.init(forKeyPath: path)
  }
}

extension NSCoder {
  public func decodeArrayOfObjects<DecodedObjectType: NSObject & NSSecureCoding>(ofClass cls: DecodedObjectType.Type,
                                                                                 forKey key: String) -> [DecodedObjectType]? {
    return decodeObject(of: [NSArray.self, cls], forKey: key) as? [DecodedObjectType]
  }
}

// Codable values in an archive are stored as the property list they encode
// to.
extension NSKeyedArchiver {
  public func encodeEncodable<T: Encodable>(_ value: T, forKey key: String) throws {
    let data = try PropertyListEncoder().encode([value])
    let list = try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [Any]
    encode(list?.first, forKey: key)
  }
}
extension NSKeyedUnarchiver {
  public func decodeTopLevelDecodable<T: Decodable>(_ type: T.Type, forKey key: String) throws -> T? {
    let kinds: [AnyClass] = [NSArray.self, NSDictionary.self, NSString.self, NSNumber.self, NSData.self, NSDate.self]
    guard let value = decodeObject(of: kinds, forKey: key) else { return nil }
    let data = try PropertyListSerialization.data(fromPropertyList: [value], format: .binary, options: 0)
    return try PropertyListDecoder().decode([T].self, from: data).first
  }
  public func decodeDecodable<T: Decodable>(_ type: T.Type, forKey key: String) -> T? {
    do { return try decodeTopLevelDecodable(type, forKey: key) } catch {
      failWithError(error)
      return nil
    }
  }
  public static func unarchiveTopLevelObjectWithData(_ data: Data) throws -> Any? { return try __unarchiveTopLevelObject(with: data) }
}

extension NSItemProvider {
  public func canLoadObject<T: _ObjectiveCBridgeable>(ofClass: T.Type) -> Bool where T._ObjectiveCType: NSItemProviderReading {
    return canLoadObject(ofClass: T._ObjectiveCType.self)
  }
  public func loadObject<T: _ObjectiveCBridgeable>(ofClass: T.Type, completionHandler: @escaping (T?, Error?) -> Void) -> Progress
    where T._ObjectiveCType: NSItemProviderReading {
    return loadObject(ofClass: T._ObjectiveCType.self) { object, error in
      guard let object = object as? T._ObjectiveCType else { return completionHandler(nil, error) }
      var value: T?
      T._forceBridgeFromObjectiveC(object, result: &value)
      completionHandler(value, error)
    }
  }
}

extension Bundle {
  public func localizedString(forKey key: String, value: String?, table tableName: String?,
                              localizations: [Locale.Language]) -> String {
    return __localizedString(forKey: key, value: value, table: tableName, localizations: localizations.map { language in
      [language.languageCode?.identifier, language.script?.identifier, language.region?.identifier].compactMap { $0 }.joined(separator: "-")
    })
  }
}

extension UndoManager {
  public func _setActionNameLocalizedStringResource(_ resource: LocalizedStringResource?) {
    setActionName(resource.map { String(localized: $0) } ?? "")
  }
}
