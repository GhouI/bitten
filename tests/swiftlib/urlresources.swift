// URLResourceValues over NSURL's: typed values, writes that last, a rename that
// the URL follows, temporary values, errors for files that are not there.
import Foundation

@_silgen_name("swl_urlresources_all") public func urlResourcesAll() -> Int {
  var bad = 0
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
  var file = folder.appendingPathComponent("note.txt")
  do {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data("hello".utf8).write(to: file)
    let v = try file.resourceValues(forKeys: [.nameKey, .fileSizeKey, .isDirectoryKey, .fileResourceTypeKey, .typeIdentifierKey, .fileResourceIdentifierKey,
      .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey, .volumeSupportsCaseSensitiveNamesKey, .volumeURLKey, .volumeNameKey,
      .fileSecurityKey, .contentModificationDateKey, .fileIdentifierKey])
    if v.name != "note.txt" || v.fileSize != 5 || v.isDirectory != false || v.fileResourceType != .regular { bad |= 1 }
    if v.typeIdentifier != "public.plain-text" || v.fileResourceIdentifier == nil || v.fileSecurity == nil || v.fileIdentifier == nil { bad |= 2 }
    if (v.volumeAvailableCapacityForImportantUsage ?? 0) <= 0 || v.volumeAvailableCapacity == nil { bad |= 4 }
    if v.volumeSupportsCaseSensitiveNames == nil || v.volume == nil || v.volumeName == nil || v.contentModificationDate == nil { bad |= 8 }
    if v.isHidden != nil || v.ubiquitousItemDownloadingStatus != nil || v.allValues.count != 14 { bad |= 16 } // only what was asked for
    var new = URLResourceValues()
    new.isExcludedFromBackup = true
    new.hasHiddenExtension = true
    new.labelNumber = 2
    new.contentModificationDate = Date(timeIntervalSince1970: 1_700_000_000)
    new.name = "other.txt"
    try file.setResourceValues(new)
    if file.lastPathComponent != "other.txt" { bad |= 32 }
    let set = try file.resourceValues(forKeys: [.isExcludedFromBackupKey, .labelNumberKey, .localizedNameKey, .contentModificationDateKey, .localizedLabelKey])
    if set.isExcludedFromBackup != true || set.labelNumber != 2 || set.localizedLabel != "Green" || set.localizedName != "other" { bad |= 64 }
    if set.contentModificationDate != Date(timeIntervalSince1970: 1_700_000_000) { bad |= 128 }
    let copy = file
    file.setTemporaryResourceValue("mine", forKey: URLResourceKey(rawValue: "org.bitten.key"))
    let key: Set<URLResourceKey> = [URLResourceKey(rawValue: "org.bitten.key")]
    if try file.resourceValues(forKeys: key).allValues.count != 1 || copy.resourceValues(forKeys: key).allValues.count != 0 { bad |= 256 }
    file.removeAllCachedResourceValues()
    if try file.resourceValues(forKeys: key).allValues.count != 0 || !file.checkResourceIsReachable() { bad |= 512 }
    try FileManager.default.removeItem(at: folder)
  } catch { print(error); bad |= 1024 }
  do { _ = try file.resourceValues(forKeys: [.fileSizeKey]); bad |= 2048 } catch { if (error as NSError).code != CocoaError.fileReadNoSuchFile.rawValue { bad |= 4096 } }
  do { _ = try file.checkResourceIsReachable(); bad |= 8192 } catch {}
  return bad
}
