// URL resource values, as URL.resourceValues(forKeys:) returns them: a typed
// view of what NSURL knows of a file and its volume.

public struct URLResourceValues {
  internal var _values: [URLResourceKey: Any] = [:]
  internal var _keysToSet: Set<URLResourceKey> = []

  public init() {}
  internal init(_values: [URLResourceKey: Any]) { self._values = _values }

  public var allValues: [URLResourceKey: Any] { return _values }

  internal func _get<T>(_ key: URLResourceKey) -> T? { return _values[key] as? T }
  internal func _number<T>(_ key: URLResourceKey, _ value: (NSNumber) -> T) -> T? { return (_values[key] as? NSNumber).map(value) }
  internal mutating func _set(_ key: URLResourceKey, _ value: Any?) {
    _keysToSet.insert(key)
    _values[key] = value
  }

  public var name: String? {
    get { return _get(.nameKey) }
    set { _set(.nameKey, newValue) }
  }
  public var isHidden: Bool? {
    get { return _number(.isHiddenKey) { $0.boolValue } }
    set { _set(.isHiddenKey, newValue) }
  }
  public var hasHiddenExtension: Bool? {
    get { return _number(.hasHiddenExtensionKey) { $0.boolValue } }
    set { _set(.hasHiddenExtensionKey, newValue) }
  }
  public var isUserImmutable: Bool? {
    get { return _number(.isUserImmutableKey) { $0.boolValue } }
    set { _set(.isUserImmutableKey, newValue) }
  }
  public var isSystemImmutable: Bool? {
    get { return _number(.isSystemImmutableKey) { $0.boolValue } }
    set { _set(.isSystemImmutableKey, newValue) }
  }
  public var labelNumber: Int? {
    get { return _number(.labelNumberKey) { $0.intValue } }
    set { _set(.labelNumberKey, newValue) }
  }
  public var creationDate: Date? {
    get { return _get(.creationDateKey) }
    set { _set(.creationDateKey, newValue) }
  }
  public var contentAccessDate: Date? {
    get { return _get(.contentAccessDateKey) }
    set { _set(.contentAccessDateKey, newValue) }
  }
  public var contentModificationDate: Date? {
    get { return _get(.contentModificationDateKey) }
    set { _set(.contentModificationDateKey, newValue) }
  }
  public var isExcludedFromBackup: Bool? {
    get { return _number(.isExcludedFromBackupKey) { $0.boolValue } }
    set { _set(.isExcludedFromBackupKey, newValue) }
  }
  public var ubiquitousItemIsExcludedFromSync: Bool? {
    get { return _number(.ubiquitousItemIsExcludedFromSyncKey) { $0.boolValue } }
    set { _set(.ubiquitousItemIsExcludedFromSyncKey, newValue) }
  }
  public var quarantineProperties: [String: Any]? {
    get { return _get(.quarantinePropertiesKey) }
    set { _set(.quarantinePropertiesKey, newValue) }
  }
  public var parentDirectory: URL? { return _get(.parentDirectoryURLKey) }
  public var volume: URL? { return _get(.volumeURLKey) }
  public var localizedName: String? { return _get(.localizedNameKey) }
  public var path: String? { return _get(.pathKey) }
  public var canonicalPath: String? { return _get(.canonicalPathKey) }
  public var isRegularFile: Bool? { return _number(.isRegularFileKey) { $0.boolValue } }
  public var isDirectory: Bool? { return _number(.isDirectoryKey) { $0.boolValue } }
  public var isSymbolicLink: Bool? { return _number(.isSymbolicLinkKey) { $0.boolValue } }
  public var isVolume: Bool? { return _number(.isVolumeKey) { $0.boolValue } }
  public var isPackage: Bool? { return _number(.isPackageKey) { $0.boolValue } }
  public var isApplication: Bool? { return _number(.isApplicationKey) { $0.boolValue } }
  public var applicationIsScriptable: Bool? { return _number(.applicationIsScriptableKey) { $0.boolValue } }
  public var isAliasFile: Bool? { return _number(.isAliasFileKey) { $0.boolValue } }
  public var isReadable: Bool? { return _number(.isReadableKey) { $0.boolValue } }
  public var isWritable: Bool? { return _number(.isWritableKey) { $0.boolValue } }
  public var isExecutable: Bool? { return _number(.isExecutableKey) { $0.boolValue } }
  public var isMountTrigger: Bool? { return _number(.isMountTriggerKey) { $0.boolValue } }
  public var isPurgeable: Bool? { return _number(.isPurgeableKey) { $0.boolValue } }
  public var isSparse: Bool? { return _number(.isSparseKey) { $0.boolValue } }
  public var mayHaveExtendedAttributes: Bool? { return _number(.mayHaveExtendedAttributesKey) { $0.boolValue } }
  public var mayShareFileContent: Bool? { return _number(.mayShareFileContentKey) { $0.boolValue } }
  public var attributeModificationDate: Date? { return _get(.attributeModificationDateKey) }
  public var addedToDirectoryDate: Date? { return _get(.addedToDirectoryDateKey) }
  public var fileSize: Int? { return _number(.fileSizeKey) { $0.intValue } }
  public var fileAllocatedSize: Int? { return _number(.fileAllocatedSizeKey) { $0.intValue } }
  public var totalFileSize: Int? { return _number(.totalFileSizeKey) { $0.intValue } }
  public var totalFileAllocatedSize: Int? { return _number(.totalFileAllocatedSizeKey) { $0.intValue } }
  public var linkCount: Int? { return _number(.linkCountKey) { $0.intValue } }
  public var directoryEntryCount: Int? { return _number(.directoryEntryCountKey) { $0.intValue } }
  public var documentIdentifier: Int? { return _number(.documentIdentifierKey) { $0.intValue } }
  public var fileContentIdentifier: Int64? { return _number(.fileContentIdentifierKey) { $0.int64Value } }
  public var fileIdentifier: UInt64? { return _number(.fileIdentifierKey) { $0.uint64Value } }
  public var preferredIOBlockSize: Int? { return _number(.preferredIOBlockSizeKey) { $0.intValue } }
  public var typeIdentifier: String? { return _get(.typeIdentifierKey) }
  public var localizedTypeDescription: String? { return _get(.localizedTypeDescriptionKey) }
  public var localizedLabel: String? { return _get(.localizedLabelKey) }
  public var tagNames: [String]? { return _get(.tagNamesKey) }
  public var effectiveIcon: Any? { return _values[.effectiveIconKey] }
  public var customIcon: Any? { return _values[.customIconKey] }
  public var labelColor: Any? { return _values[.labelColorKey] }
  public var fileResourceType: URLFileResourceType? { return (_get(.fileResourceTypeKey) as String?).map { URLFileResourceType(rawValue: $0) } }
  public var fileProtection: URLFileProtection? { return (_get(.fileProtectionKey) as String?).map { URLFileProtection(rawValue: $0) } }
  public var fileSecurity: NSFileSecurity? { return _get(.fileSecurityKey) }
  public var fileResourceIdentifier: (any NSCopying & NSSecureCoding & NSObjectProtocol)? { return _get(.fileResourceIdentifierKey) }
  public var volumeIdentifier: (any NSCopying & NSSecureCoding & NSObjectProtocol)? { return _get(.volumeIdentifierKey) }
  public var generationIdentifier: (any NSCopying & NSSecureCoding & NSObjectProtocol)? { return _get(.generationIdentifierKey) }
  public var volumeLocalizedFormatDescription: String? { return _get(.volumeLocalizedFormatDescriptionKey) }
  public var volumeName: String? { return _get(.volumeNameKey) }
  public var volumeLocalizedName: String? { return _get(.volumeLocalizedNameKey) }
  public var volumeUUIDString: String? { return _get(.volumeUUIDStringKey) }
  public var volumeTypeName: String? { return _get(.volumeTypeNameKey) }
  public var volumeMountFromLocation: String? { return _get(.volumeMountFromLocationKey) }
  public var volumeTotalCapacity: Int? { return _number(.volumeTotalCapacityKey) { $0.intValue } }
  public var volumeAvailableCapacity: Int? { return _number(.volumeAvailableCapacityKey) { $0.intValue } }
  public var volumeAvailableCapacityForImportantUsage: Int64? { return _number(.volumeAvailableCapacityForImportantUsageKey) { $0.int64Value } }
  public var volumeAvailableCapacityForOpportunisticUsage: Int64? { return _number(.volumeAvailableCapacityForOpportunisticUsageKey) { $0.int64Value } }
  public var volumeResourceCount: Int? { return _number(.volumeResourceCountKey) { $0.intValue } }
  public var volumeMaximumFileSize: Int? { return _number(.volumeMaximumFileSizeKey) { $0.intValue } }
  public var volumeSubtype: Int? { return _number(.volumeSubtypeKey) { $0.intValue } }
  public var volumeCreationDate: Date? { return _get(.volumeCreationDateKey) }
  public var volumeURLForRemounting: URL? { return _get(.volumeURLForRemountingKey) }
  public var volumeIsAutomounted: Bool? { return _number(.volumeIsAutomountedKey) { $0.boolValue } }
  public var volumeIsBrowsable: Bool? { return _number(.volumeIsBrowsableKey) { $0.boolValue } }
  public var volumeIsEjectable: Bool? { return _number(.volumeIsEjectableKey) { $0.boolValue } }
  public var volumeIsEncrypted: Bool? { return _number(.volumeIsEncryptedKey) { $0.boolValue } }
  public var volumeIsInternal: Bool? { return _number(.volumeIsInternalKey) { $0.boolValue } }
  public var volumeIsJournaling: Bool? { return _number(.volumeIsJournalingKey) { $0.boolValue } }
  public var volumeIsLocal: Bool? { return _number(.volumeIsLocalKey) { $0.boolValue } }
  public var volumeIsReadOnly: Bool? { return _number(.volumeIsReadOnlyKey) { $0.boolValue } }
  public var volumeIsRemovable: Bool? { return _number(.volumeIsRemovableKey) { $0.boolValue } }
  public var volumeIsRootFileSystem: Bool? { return _number(.volumeIsRootFileSystemKey) { $0.boolValue } }
  public var volumeSupportsAccessPermissions: Bool? { return _number(.volumeSupportsAccessPermissionsKey) { $0.boolValue } }
  public var volumeSupportsAdvisoryFileLocking: Bool? { return _number(.volumeSupportsAdvisoryFileLockingKey) { $0.boolValue } }
  public var volumeSupportsCasePreservedNames: Bool? { return _number(.volumeSupportsCasePreservedNamesKey) { $0.boolValue } }
  public var volumeSupportsCompression: Bool? { return _number(.volumeSupportsCompressionKey) { $0.boolValue } }
  public var volumeSupportsExclusiveRenaming: Bool? { return _number(.volumeSupportsExclusiveRenamingKey) { $0.boolValue } }
  public var volumeSupportsExtendedSecurity: Bool? { return _number(.volumeSupportsExtendedSecurityKey) { $0.boolValue } }
  public var volumeSupportsFileCloning: Bool? { return _number(.volumeSupportsFileCloningKey) { $0.boolValue } }
  public var volumeSupportsFileProtection: Bool? { return _number(.volumeSupportsFileProtectionKey) { $0.boolValue } }
  public var volumeSupportsHardLinks: Bool? { return _number(.volumeSupportsHardLinksKey) { $0.boolValue } }
  public var volumeSupportsImmutableFiles: Bool? { return _number(.volumeSupportsImmutableFilesKey) { $0.boolValue } }
  public var volumeSupportsJournaling: Bool? { return _number(.volumeSupportsJournalingKey) { $0.boolValue } }
  public var volumeSupportsPersistentIDs: Bool? { return _number(.volumeSupportsPersistentIDsKey) { $0.boolValue } }
  public var volumeSupportsRenaming: Bool? { return _number(.volumeSupportsRenamingKey) { $0.boolValue } }
  public var volumeSupportsRootDirectoryDates: Bool? { return _number(.volumeSupportsRootDirectoryDatesKey) { $0.boolValue } }
  public var volumeSupportsSparseFiles: Bool? { return _number(.volumeSupportsSparseFilesKey) { $0.boolValue } }
  public var volumeSupportsSwapRenaming: Bool? { return _number(.volumeSupportsSwapRenamingKey) { $0.boolValue } }
  public var volumeSupportsSymbolicLinks: Bool? { return _number(.volumeSupportsSymbolicLinksKey) { $0.boolValue } }
  public var volumeSupportsVolumeSizes: Bool? { return _number(.volumeSupportsVolumeSizesKey) { $0.boolValue } }
  public var volumeSupportsZeroRuns: Bool? { return _number(.volumeSupportsZeroRunsKey) { $0.boolValue } }
  public var volumeSupportsCaseSensitiveNames: Bool? { return _number(.volumeSupportsCaseSensitiveNamesKey) { $0.boolValue } }
  public var isUbiquitousItem: Bool? { return _number(.isUbiquitousItemKey) { $0.boolValue } }
  public var ubiquitousItemContainerDisplayName: String? { return _get(.ubiquitousItemContainerDisplayNameKey) }
  public var ubiquitousItemDownloadRequested: Bool? { return _number(.ubiquitousItemDownloadRequestedKey) { $0.boolValue } }
  public var ubiquitousItemDownloadingError: NSError? { return _get(.ubiquitousItemDownloadingErrorKey) }
  public var ubiquitousItemDownloadingStatus: URLUbiquitousItemDownloadingStatus? { return (_get(.ubiquitousItemDownloadingStatusKey) as String?).map { URLUbiquitousItemDownloadingStatus(rawValue: $0) } }
  public var ubiquitousItemHasUnresolvedConflicts: Bool? { return _number(.ubiquitousItemHasUnresolvedConflictsKey) { $0.boolValue } }
  public var ubiquitousItemIsDownloading: Bool? { return _number(.ubiquitousItemIsDownloadingKey) { $0.boolValue } }
  public var ubiquitousItemIsShared: Bool? { return _number(.ubiquitousItemIsSharedKey) { $0.boolValue } }
  public var ubiquitousItemIsUploaded: Bool? { return _number(.ubiquitousItemIsUploadedKey) { $0.boolValue } }
  public var ubiquitousItemIsUploading: Bool? { return _number(.ubiquitousItemIsUploadingKey) { $0.boolValue } }
  public var ubiquitousItemUploadingError: NSError? { return _get(.ubiquitousItemUploadingErrorKey) }
  public var ubiquitousSharedItemCurrentUserPermissions: URLUbiquitousSharedItemPermissions? { return (_get(.ubiquitousSharedItemCurrentUserPermissionsKey) as String?).map { URLUbiquitousSharedItemPermissions(rawValue: $0) } }
  public var ubiquitousSharedItemCurrentUserRole: URLUbiquitousSharedItemRole? { return (_get(.ubiquitousSharedItemCurrentUserRoleKey) as String?).map { URLUbiquitousSharedItemRole(rawValue: $0) } }
  public var ubiquitousSharedItemMostRecentEditorNameComponents: PersonNameComponents? { return _get(.ubiquitousSharedItemMostRecentEditorNameComponentsKey) }
  public var ubiquitousSharedItemOwnerNameComponents: PersonNameComponents? { return _get(.ubiquitousSharedItemOwnerNameComponentsKey) }
}

extension URL {
  public func resourceValues(forKeys keys: Set<URLResourceKey>) throws -> URLResourceValues {
    return URLResourceValues(_values: try URL._swiftValues(_url.resourceValues(forKeys: keys.map { $0.rawValue })))
  }
  public func promisedItemResourceValues(forKeys keys: Set<URLResourceKey>) throws -> URLResourceValues {
    return URLResourceValues(_values: try URL._swiftValues(_url.promisedItemResourceValues(forKeys: keys.map { $0.rawValue })))
  }
  internal static func _swiftValues(_ values: [String: Any]) -> [URLResourceKey: Any] {
    var result: [URLResourceKey: Any] = [:]
    for (key, value) in values { result[URLResourceKey(rawValue: key)] = value }
    return result
  }
  public mutating func setResourceValues(_ values: URLResourceValues) throws {
    var new: [String: Any] = [:]
    for key in values._keysToSet { new[key.rawValue] = values._values[key] ?? NSNull() }
    try _url.setResourceValues(new)
    // a renamed file has another URL
    if let name = values._keysToSet.contains(.nameKey) ? values.name : nil {
      self = deletingLastPathComponent().appendingPathComponent(name, isDirectory: hasDirectoryPath)
    }
  }
  public mutating func setTemporaryResourceValue(_ value: Any, forKey key: URLResourceKey) {
    if let own = NSURL(string: _url.absoluteString ?? "") { self = URL(_nsurl: own) } // other copies keep theirs
    _url.setTemporaryResourceValue(value, forKey: key.rawValue)
  }
  public mutating func removeAllCachedResourceValues() { _url.removeAllCachedResourceValues() }
  public mutating func removeCachedResourceValue(forKey key: URLResourceKey) { _url.removeCachedResourceValue(forKey: key.rawValue) }
  public func checkResourceIsReachable() throws -> Bool {
    var error: NSError?
    if _url.checkResourceIsReachableAndReturnError(&error) { return true }
    throw error!
  }
  public func checkPromisedItemIsReachable() throws -> Bool {
    var error: NSError?
    if _url.checkPromisedItemIsReachableAndReturnError(&error) { return true }
    throw error!
  }
}
