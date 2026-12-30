/* What NSURL knows of files and the volumes they are on: the values of the
 * URL resource keys, read from the file system each time. */
#import "UTTypeDeclarations.h"
#import "FoundationInternal.h"
#include <errno.h>
#include <limits.h>
#include <objc/runtime.h>
#include <sys/mount.h>
#include <sys/param.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/xattr.h>
#include <unistd.h>

/* Each key's value is its name. CoreFoundation has the first of these itself. */
#define KEYS(X) \
    X(Name) X(LocalizedName) X(IsRegularFile) X(IsDirectory) X(IsSymbolicLink) X(IsVolume) X(IsPackage) X(IsAliasFile) \
    X(IsApplication) X(HasHiddenExtension) X(TagNames) X(VolumeIdentifier) X(VolumeIsRemovable) X(IsHidden) X(IsReadable) \
    X(IsWritable) X(IsExecutable) X(CreationDate) X(ContentAccessDate) X(ContentModificationDate) X(AttributeModificationDate) \
    X(FileSize) X(FileAllocatedSize) X(TotalFileSize) X(TotalFileAllocatedSize) X(ContentType) X(IsExcludedFromBackup) X(Path) \
    X(ParentDirectoryURL) X(FileResourceType) X(TypeIdentifier) X(LinkCount) X(FileSecurity) X(QuarantineProperties) \
    X(VolumeLocalizedName) X(VolumeName) X(VolumeIsLocal) X(VolumeIsEjectable) X(VolumeIsReadOnly) X(VolumeAvailableCapacity) \
    X(VolumeAvailableCapacityForImportantUsage) X(VolumeTotalCapacity) X(VolumeURL) X(VolumeSupportsCaseSensitiveNames) \
    X(IsUbiquitousItem) X(FileProtection) X(AddedToDirectoryDate) X(ApplicationIsScriptable) X(CanonicalPath) X(CustomIcon) \
    X(DirectoryEntryCount) X(DocumentIdentifier) X(EffectiveIcon) X(FileContentIdentifier) X(FileIdentifier) \
    X(FileResourceIdentifier) X(GenerationIdentifier) X(IsMountTrigger) X(IsPurgeable) X(IsSparse) X(IsSystemImmutable) \
    X(IsUserImmutable) X(KeysOfUnsetValues) X(LabelColor) X(LabelNumber) X(LocalizedLabel) X(LocalizedTypeDescription) \
    X(MayHaveExtendedAttributes) X(MayShareFileContent) X(PreferredIOBlockSize) X(VolumeAvailableCapacityForOpportunisticUsage) \
    X(VolumeCreationDate) X(VolumeIsAutomounted) X(VolumeIsBrowsable) X(VolumeIsEncrypted) X(VolumeIsInternal) X(VolumeIsJournaling) \
    X(VolumeIsRootFileSystem) X(VolumeLocalizedFormatDescription) X(VolumeMaximumFileSize) X(VolumeMountFromLocation) \
    X(VolumeResourceCount) X(VolumeSubtype) X(VolumeSupportsAccessPermissions) X(VolumeSupportsAdvisoryFileLocking) \
    X(VolumeSupportsCasePreservedNames) X(VolumeSupportsCompression) X(VolumeSupportsExclusiveRenaming) \
    X(VolumeSupportsExtendedSecurity) X(VolumeSupportsFileCloning) X(VolumeSupportsFileProtection) X(VolumeSupportsHardLinks) \
    X(VolumeSupportsImmutableFiles) X(VolumeSupportsJournaling) X(VolumeSupportsPersistentIDs) X(VolumeSupportsRenaming) \
    X(VolumeSupportsRootDirectoryDates) X(VolumeSupportsSparseFiles) X(VolumeSupportsSwapRenaming) X(VolumeSupportsSymbolicLinks) \
    X(VolumeSupportsVolumeSizes) X(VolumeSupportsZeroRuns) X(VolumeTypeName) X(VolumeURLForRemounting) X(VolumeUUIDString) \
    X(UbiquitousItemDownloadingError) X(UbiquitousItemDownloadingStatus) X(UbiquitousItemHasUnresolvedConflicts) \
    X(UbiquitousItemIsDownloading) X(UbiquitousItemIsExcludedFromSync) X(UbiquitousItemIsUploaded) X(UbiquitousItemIsUploading) \
    X(UbiquitousItemUploadingError)
#define MORE_KEYS(X) \
    X(UbiquitousItemContainerDisplayName) X(UbiquitousItemDownloadRequested) X(UbiquitousItemIsShared) \
    X(UbiquitousSharedItemCurrentUserPermissions) X(UbiquitousSharedItemCurrentUserRole) \
    X(UbiquitousSharedItemMostRecentEditorNameComponents) X(UbiquitousSharedItemOwnerNameComponents)
#define DEFINE(name) NSURLResourceKey const NSURL##name##Key = @"NSURL" #name "Key";
KEYS(DEFINE)
MORE_KEYS(DEFINE)
#define DEFINE_CF(name) const CFStringRef kCFURL##name##Key = CFSTR("NSURL" #name "Key");
MORE_KEYS(DEFINE_CF)
#define NUMBER(name) k##name,
enum { kUnknown, KEYS(NUMBER) MORE_KEYS(NUMBER) };

NSURLFileResourceType const NSURLFileResourceTypeNamedPipe = @"NSURLFileResourceTypeNamedPipe";
NSURLFileResourceType const NSURLFileResourceTypeCharacterSpecial = @"NSURLFileResourceTypeCharacterSpecial";
NSURLFileResourceType const NSURLFileResourceTypeDirectory = @"NSURLFileResourceTypeDirectory";
NSURLFileResourceType const NSURLFileResourceTypeBlockSpecial = @"NSURLFileResourceTypeBlockSpecial";
NSURLFileResourceType const NSURLFileResourceTypeRegular = @"NSURLFileResourceTypeRegular";
NSURLFileResourceType const NSURLFileResourceTypeSymbolicLink = @"NSURLFileResourceTypeSymbolicLink";
NSURLFileResourceType const NSURLFileResourceTypeSocket = @"NSURLFileResourceTypeSocket";
NSURLFileResourceType const NSURLFileResourceTypeUnknown = @"NSURLFileResourceTypeUnknown";
NSURLFileProtectionType const NSURLFileProtectionNone = @"NSURLFileProtectionNone";
NSURLFileProtectionType const NSURLFileProtectionComplete = @"NSURLFileProtectionComplete";
NSURLFileProtectionType const NSURLFileProtectionCompleteUnlessOpen = @"NSURLFileProtectionCompleteUnlessOpen";
NSURLFileProtectionType const NSURLFileProtectionCompleteUntilFirstUserAuthentication = @"NSURLFileProtectionCompleteUntilFirstUserAuthentication";
NSURLUbiquitousItemDownloadingStatus const NSURLUbiquitousItemDownloadingStatusNotDownloaded = @"NSURLUbiquitousItemDownloadingStatusNotDownloaded";
NSURLUbiquitousItemDownloadingStatus const NSURLUbiquitousItemDownloadingStatusDownloaded = @"NSURLUbiquitousItemDownloadingStatusDownloaded";
NSURLUbiquitousItemDownloadingStatus const NSURLUbiquitousItemDownloadingStatusCurrent = @"NSURLUbiquitousItemDownloadingStatusCurrent";
NSURLUbiquitousSharedItemRole const NSURLUbiquitousSharedItemRoleOwner = @"NSURLUbiquitousSharedItemRoleOwner";
NSURLUbiquitousSharedItemRole const NSURLUbiquitousSharedItemRoleParticipant = @"NSURLUbiquitousSharedItemRoleParticipant";
NSURLUbiquitousSharedItemPermissions const NSURLUbiquitousSharedItemPermissionsReadOnly = @"NSURLUbiquitousSharedItemPermissionsReadOnly";
NSURLUbiquitousSharedItemPermissions const NSURLUbiquitousSharedItemPermissionsReadWrite = @"NSURLUbiquitousSharedItemPermissionsReadWrite";

static int key_number(NSString *key) {
    static NSDictionary<NSString *, NSNumber *> *numbers;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
#define ENTRY(name) @"NSURL" #name "Key" : @(k##name),
        numbers = @{KEYS(ENTRY) MORE_KEYS(ENTRY)};
    });
    return numbers[key].intValue;
}

static NSString *file_type(mode_t m) {
    if (S_ISDIR(m)) return NSURLFileResourceTypeDirectory;
    if (S_ISREG(m)) return NSURLFileResourceTypeRegular;
    if (S_ISLNK(m)) return NSURLFileResourceTypeSymbolicLink;
    if (S_ISFIFO(m)) return NSURLFileResourceTypeNamedPipe;
    if (S_ISCHR(m)) return NSURLFileResourceTypeCharacterSpecial;
    if (S_ISBLK(m)) return NSURLFileResourceTypeBlockSpecial;
    if (S_ISSOCK(m)) return NSURLFileResourceTypeSocket;
    return NSURLFileResourceTypeUnknown;
}

/* Finder's tags: a property list of names in an extended attribute, each with
 * its colour's number on a line of its own. */
static const char *const kTags = "com.apple.metadata:_kMDItemUserTags";
static NSArray<NSString *> *tags_of(NSString *path) {
    ssize_t n = getxattr(path.fileSystemRepresentation, kTags, NULL, 0, 0, 0);
    NSMutableData *data = n > 0 ? [NSMutableData dataWithLength:(NSUInteger)n] : nil;
    if (!data || getxattr(path.fileSystemRepresentation, kTags, data.mutableBytes, data.length, 0, 0) != n) return nil;
    NSArray *stored = [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:NULL];
    if (![stored isKindOfClass:[NSArray class]]) return nil;
    NSMutableArray *names = [NSMutableArray array];
    for (NSString *tag in stored) [names addObject:[tag componentsSeparatedByString:@"\n"].firstObject];
    return names;
}
static BOOL set_tags(NSString *path, NSArray<NSString *> *names) {
    if (![names isKindOfClass:[NSArray class]] || !names.count)
        return removexattr(path.fileSystemRepresentation, kTags, 0) == 0 || errno == ENOATTR;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:names format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
    return data && setxattr(path.fileSystemRepresentation, kTags, data.bytes, data.length, 0, 0) == 0;
}
Boolean CFFileSecurityGetOwner(const void *security, uid_t *owner), CFFileSecurityGetGroup(const void *security, gid_t *group);
Boolean CFFileSecurityGetMode(const void *security, mode_t *mode);
static BOOL set_security(NSString *path, const void *security) {
    uid_t owner = (uid_t)-1;
    gid_t group = (gid_t)-1;
    mode_t mode;
    BOOL owned = CFFileSecurityGetOwner(security, &owner), grouped = CFFileSecurityGetGroup(security, &group);
    if ((owned || grouped) && lchown(path.fileSystemRepresentation, owner, group)) return NO;
    return !CFFileSecurityGetMode(security, &mode) || chmod(path.fileSystemRepresentation, mode & 07777) == 0;
}

/* Finder's own attribute of a file: 32 bytes, with flags in the ninth and tenth. */
static const char *const kFinderInfo = "com.apple.FinderInfo";
enum { FINDER_EXTENSION_HIDDEN = 0x0010, FINDER_INVISIBLE = 0x4000, FINDER_LABEL = 0x000e };
static unsigned finder_flags(NSString *path) {
    unsigned char info[32] = {0};
    if (getxattr(path.fileSystemRepresentation, kFinderInfo, info, sizeof info, 0, 0) < 10) return 0;
    return (unsigned)info[8] << 8 | info[9];
}
static BOOL set_finder_flags(NSString *path, unsigned mask, unsigned flags) {
    const char *file = path.fileSystemRepresentation;
    unsigned char info[32] = {0}, empty[32] = {0};
    getxattr(file, kFinderInfo, info, sizeof info, 0, 0);
    unsigned now = (unsigned)info[8] << 8 | info[9], then = (now & ~mask) | (flags & mask);
    if (now == then) return YES;
    info[8] = then >> 8;
    info[9] = then & 0xff;
    if (!memcmp(info, empty, sizeof info)) return removexattr(file, kFinderInfo, 0) == 0;
    return setxattr(file, kFinderInfo, info, sizeof info, 0, 0) == 0;
}

/* Where a downloaded file came from: flags; the time, in hexadecimal seconds;
 * the program that fetched it; an identifier. */
static const char *const kQuarantine = "com.apple.quarantine";
static NSDictionary *quarantine_of(NSString *path) {
    char text[1024];
    ssize_t n = getxattr(path.fileSystemRepresentation, kQuarantine, text, sizeof text - 1, 0, 0);
    if (n <= 0) return nil;
    text[n] = 0;
    NSArray<NSString *> *parts = [[NSString stringWithUTF8String:text] componentsSeparatedByString:@";"];
    NSMutableDictionary *properties = [NSMutableDictionary dictionary];
    if (parts.count > 1) properties[@"LSQuarantineTimeStamp"] = [NSDate dateWithTimeIntervalSince1970:strtoull(parts[1].UTF8String, NULL, 16)];
    if (parts.count > 2 && parts[2].length) properties[@"LSQuarantineAgentName"] = [parts[2] stringByReplacingOccurrencesOfString:@"\\x20" withString:@" "];
    if (parts.count > 3 && parts[3].length) properties[@"LSQuarantineEventIdentifier"] = parts[3];
    return properties;
}
static BOOL set_quarantine(NSString *path, NSDictionary *properties) {
    if (![properties isKindOfClass:[NSDictionary class]]) return removexattr(path.fileSystemRepresentation, kQuarantine, 0) == 0 || errno == ENOATTR;
    NSDate *time = properties[@"LSQuarantineTimeStamp"] ?: [NSDate date];
    NSString *agent = properties[@"LSQuarantineAgentName"] ?: [NSProcessInfo processInfo].processName;
    NSString *text = [NSString stringWithFormat:@"0081;%08llx;%@;%@", (unsigned long long)time.timeIntervalSince1970,
                                                [agent stringByReplacingOccurrencesOfString:@" " withString:@"\\x20"],
                                                properties[@"LSQuarantineEventIdentifier"] ?: [NSUUID UUID].UUIDString];
    return setxattr(path.fileSystemRepresentation, kQuarantine, text.UTF8String, strlen(text.UTF8String), 0, 0) == 0;
}

extern int CSBackupSetItemExcluded(CFURLRef item, Boolean exclude, Boolean byPath);
extern Boolean CSBackupIsItemExcluded(CFURLRef item, Boolean *byPath);

/* From getattrlist(2). */
struct attrlist { uint16_t bitmapcount, reserved; uint32_t commonattr, volattr, dirattr, fileattr, forkattr; };
enum { ATTR_BIT_MAP_COUNT = 5 };
#define ATTR_VOL_INFO 0x80000000u
#define ATTR_VOL_CAPABILITIES 0x00020000u
enum { VOL_CAPABILITIES_FORMAT, VOL_CAPABILITIES_INTERFACES };
typedef struct { uint32_t capabilities[4], valid[4]; } vol_capabilities_attr_t;
enum { VOL_CAP_FMT_PERSISTENTOBJECTIDS = 1, VOL_CAP_FMT_SYMBOLICLINKS = 2, VOL_CAP_FMT_HARDLINKS = 4, VOL_CAP_FMT_JOURNAL = 8,
       VOL_CAP_FMT_JOURNAL_ACTIVE = 0x10, VOL_CAP_FMT_NO_ROOT_TIMES = 0x20, VOL_CAP_FMT_SPARSE_FILES = 0x40, VOL_CAP_FMT_ZERO_RUNS = 0x80,
       VOL_CAP_FMT_CASE_PRESERVING = 0x200, VOL_CAP_FMT_2TB_FILESIZE = 0x800, VOL_CAP_FMT_NO_VOLUME_SIZES = 0x8000,
       VOL_CAP_FMT_DECMPFS_COMPRESSION = 0x10000 };
enum { VOL_CAP_INT_VOL_RENAME = 0x80, VOL_CAP_INT_ADVLOCK = 0x100, VOL_CAP_INT_EXTENDED_SECURITY = 0x400, VOL_CAP_INT_CLONE = 0x10000,
       VOL_CAP_INT_RENAME_SWAP = 0x40000, VOL_CAP_INT_RENAME_EXCL = 0x80000 };
int getattrlist(const char *path, void *list, void *reply, size_t size, unsigned int options);

/* What a volume's format keeps and which calls work on it (getattrlist(2)). */
static BOOL capabilities(NSURL *url, uint32_t *format, uint32_t *calls) {
    struct attrlist wanted = {.bitmapcount = ATTR_BIT_MAP_COUNT, .volattr = ATTR_VOL_INFO | ATTR_VOL_CAPABILITIES};
    struct { uint32_t length; vol_capabilities_attr_t can; } __attribute__((packed)) reply;
    NSURL *volume = [url resourceValuesForKeys:@[ NSURLVolumeURLKey ] error:NULL][NSURLVolumeURLKey]; /* asked of its root only */
    if (!volume || getattrlist(volume.fileSystemRepresentation, &wanted, &reply, sizeof reply, 0)) return NO;
    *format = reply.can.capabilities[VOL_CAPABILITIES_FORMAT] & reply.can.valid[VOL_CAPABILITIES_FORMAT];
    *calls = reply.can.capabilities[VOL_CAPABILITIES_INTERFACES] & reply.can.valid[VOL_CAPABILITIES_INTERFACES];
    return YES;
}
static id volume_supports(NSURL *url, int key) {
    uint32_t format, calls;
    if (!capabilities(url, &format, &calls)) return nil;
    switch (key) {
    case kVolumeSupportsPersistentIDs: return @((format & VOL_CAP_FMT_PERSISTENTOBJECTIDS) != 0);
    case kVolumeSupportsSymbolicLinks: return @((format & VOL_CAP_FMT_SYMBOLICLINKS) != 0);
    case kVolumeSupportsHardLinks: return @((format & VOL_CAP_FMT_HARDLINKS) != 0);
    case kVolumeSupportsJournaling: return @((format & VOL_CAP_FMT_JOURNAL) != 0);
    case kVolumeIsJournaling: return @((format & VOL_CAP_FMT_JOURNAL_ACTIVE) != 0);
    case kVolumeSupportsSparseFiles: return @((format & VOL_CAP_FMT_SPARSE_FILES) != 0);
    case kVolumeSupportsZeroRuns: return @((format & VOL_CAP_FMT_ZERO_RUNS) != 0);
    case kVolumeSupportsCasePreservedNames: return @((format & VOL_CAP_FMT_CASE_PRESERVING) != 0);
    case kVolumeSupportsRootDirectoryDates: return @((format & VOL_CAP_FMT_NO_ROOT_TIMES) == 0);
    case kVolumeSupportsVolumeSizes: return @((format & VOL_CAP_FMT_NO_VOLUME_SIZES) == 0);
    case kVolumeSupportsCompression: return @((format & VOL_CAP_FMT_DECMPFS_COMPRESSION) != 0);
    case kVolumeSupportsRenaming: return @((calls & VOL_CAP_INT_VOL_RENAME) != 0);
    case kVolumeSupportsAdvisoryFileLocking: return @((calls & VOL_CAP_INT_ADVLOCK) != 0);
    case kVolumeSupportsExtendedSecurity: return @((calls & VOL_CAP_INT_EXTENDED_SECURITY) != 0);
    case kVolumeSupportsFileCloning: return @((calls & VOL_CAP_INT_CLONE) != 0);
    case kVolumeSupportsSwapRenaming: return @((calls & VOL_CAP_INT_RENAME_SWAP) != 0);
    case kVolumeSupportsExclusiveRenaming: return @((calls & VOL_CAP_INT_RENAME_EXCL) != 0);
    /* a volume with persistent links also keeps owners and modes */
    case kVolumeSupportsAccessPermissions: return @((format & VOL_CAP_FMT_SYMBOLICLINKS) != 0);
    case kVolumeMaximumFileSize: return @(format & VOL_CAP_FMT_2TB_FILESIZE ? LLONG_MAX : (long long)UINT32_MAX);
    default: return @NO; /* flags such as "locked" (chflags(2)) and data protection are refused */
    }
}

static NSString *without_extension(NSString *name) {
    NSString *shorter = name.stringByDeletingPathExtension;
    return shorter.length ? shorter : name;
}
static id type_of(NSString *path) {
    return [NSClassFromString(@"UTType") performSelector:@selector(typeWithIdentifier:) withObject:bn_type_of_file(path)];
}
static NSDate *date(struct timespec t) { return [NSDate dateWithTimeIntervalSince1970:t.tv_sec + t.tv_nsec / 1e9]; }
static NSData *identity(const struct stat *st, BOOL generation) {
    struct { int64_t device, file, changed, nanoseconds, size; } id = {st->st_dev, (int64_t)st->st_ino, 0, 0, 0};
    if (generation) id.changed = st->st_mtimespec.tv_sec, id.nanoseconds = st->st_mtimespec.tv_nsec, id.size = st->st_size;
    return [NSData dataWithBytes:&id length:generation ? sizeof id : 2 * sizeof(int64_t)];
}

/* NSNull stands for a temporary value of nil. */
static char temporary_values;

@implementation NSURL (NSURLResourceValues)
- (id)_bn_valueOfKey:(NSString *)key number:(int)number path:(NSString *)path status:(const struct stat *)st link:(const struct stat *)lst {
    const char *file = path.fileSystemRepresentation;
    NSString *name = path.lastPathComponent, *extension = path.pathExtension.lowercaseString;
    BOOL directory = S_ISDIR(st->st_mode);
    struct statfs fs;
    switch (number) {
    case kName: return name;
    case kLocalizedName: return finder_flags(path) & FINDER_EXTENSION_HIDDEN ? without_extension(name) : name;
    case kPath: return path;
    case kCanonicalPath: {
        char resolved[PATH_MAX];
        return realpath(file, resolved) ? [NSString stringWithUTF8String:resolved] : nil;
    }
    case kIsDirectory: return @(directory);
    case kIsRegularFile: return @(S_ISREG(st->st_mode));
    case kIsSymbolicLink: case kIsAliasFile: return @(S_ISLNK(lst->st_mode));
    case kIsPackage: return @(directory && [@[ @"app", @"bundle", @"framework", @"plugin", @"kext", @"xpc", @"appex" ] containsObject:extension]);
    case kIsApplication: return @(directory && [extension isEqualToString:@"app"]);
    case kApplicationIsScriptable: {
        if (!directory || ![extension isEqualToString:@"app"]) return nil;
        NSDictionary *info = [NSBundle bundleWithPath:path].infoDictionary;
        return @([info[@"NSAppleScriptEnabled"] boolValue] || info[@"OSAScriptingDefinition"]);
    }
    case kIsHidden: return @([name hasPrefix:@"."] || finder_flags(path) & FINDER_INVISIBLE);
    case kHasHiddenExtension: return @((finder_flags(path) & FINDER_EXTENSION_HIDDEN) != 0);
    case kLabelNumber: return @((finder_flags(path) & FINDER_LABEL) >> 1);
    case kLocalizedLabel: {
        unsigned label = (finder_flags(path) & FINDER_LABEL) >> 1;
        return label ? @[ @"Gray", @"Green", @"Purple", @"Blue", @"Yellow", @"Red", @"Orange" ][label - 1] : nil;
    }
    case kLabelColor: {
        unsigned label = (finder_flags(path) & FINDER_LABEL) >> 1;
        NSString *colour = label ? @[ @"grayColor", @"greenColor", @"purpleColor", @"blueColor", @"yellowColor", @"redColor", @"orangeColor" ][label - 1] : nil;
        return colour ? [NSClassFromString(@"NSColor") performSelector:NSSelectorFromString(colour)] : nil;
    }
    case kEffectiveIcon: {
        id workspace = [NSClassFromString(@"NSWorkspace") performSelector:NSSelectorFromString(@"sharedWorkspace")];
        return [workspace performSelector:NSSelectorFromString(@"iconForFile:") withObject:path];
    }
    case kIsReadable: return @(access(file, R_OK) == 0);
    case kIsWritable: return @(access(file, W_OK) == 0);
    case kIsExecutable: return @(access(file, X_OK) == 0);
    case kIsUserImmutable: return @((st->st_flags & (UF_IMMUTABLE | UF_APPEND)) != 0);
    case kIsSystemImmutable: return @((st->st_flags & (SF_IMMUTABLE | SF_APPEND)) != 0);
    case kFileSize: case kTotalFileSize: return directory ? nil : @((unsigned long long)st->st_size);
    case kFileAllocatedSize: case kTotalFileAllocatedSize: return directory ? nil : @((unsigned long long)st->st_blocks * 512);
    case kIsSparse: return @(S_ISREG(st->st_mode) && st->st_blocks * 512 < st->st_size);
    case kIsPurgeable: case kIsMountTrigger: case kIsUbiquitousItem: return @NO;
    case kMayHaveExtendedAttributes: return @(listxattr(file, NULL, 0, 0) != 0);
    case kMayShareFileContent: return S_ISREG(st->st_mode) ? volume_supports(self, kVolumeSupportsFileCloning) : @NO;
    case kPreferredIOBlockSize: return @((long)st->st_blksize);
    case kDirectoryEntryCount: return directory ? @([[NSFileManager defaultManager] contentsOfDirectoryAtPath:path error:NULL].count) : nil;
    case kFileIdentifier: return @((unsigned long long)lst->st_ino);
    case kFileResourceIdentifier: return identity(lst, NO);
    case kGenerationIdentifier: return directory ? nil : identity(st, YES);
    case kContentModificationDate: return date(st->st_mtimespec);
    case kAttributeModificationDate: return date(st->st_ctimespec);
    case kContentAccessDate: return date(st->st_atimespec);
    case kCreationDate: return date(st->st_birthtimespec);
    case kLinkCount: return @((unsigned long)st->st_nlink);
    case kFileResourceType: return file_type(lst->st_mode);
    case kParentDirectoryURL: return self.URLByDeletingLastPathComponent;
    case kIsExcludedFromBackup: return @((BOOL)CSBackupIsItemExcluded((__bridge CFURLRef)self, NULL));
    case kQuarantineProperties: return quarantine_of(path);
    case kTagNames: return tags_of(path);
    case kTypeIdentifier: return bn_type_of_file(path);
    case kContentType: return type_of(path);
    case kLocalizedTypeDescription: return [type_of(path) valueForKey:@"localizedDescription"];
    case kVolumeIdentifier: return [NSData dataWithBytes:&st->st_dev length:sizeof st->st_dev];
    case kVolumeAvailableCapacityForImportantUsage: case kVolumeAvailableCapacityForOpportunisticUsage:
        return [self resourceValuesForKeys:@[ NSURLVolumeAvailableCapacityKey ] error:NULL][NSURLVolumeAvailableCapacityKey];
    case kVolumeCreationDate: {
        NSURL *volume = [self resourceValuesForKeys:@[ NSURLVolumeURLKey ] error:NULL][NSURLVolumeURLKey];
        struct stat root;
        return volume && !stat(volume.fileSystemRepresentation, &root) && root.st_birthtimespec.tv_sec ? date(root.st_birthtimespec) : nil;
    }
    case kVolumeIsRootFileSystem:
        return @([[self resourceValuesForKeys:@[ NSURLVolumeURLKey ] error:NULL][NSURLVolumeURLKey] isEqual:[NSURL fileURLWithPath:@"/" isDirectory:YES]]);
    case kVolumeTypeName: return statfs(file, &fs) ? nil : [NSString stringWithUTF8String:fs.f_fstypename];
    case kVolumeLocalizedFormatDescription: return statfs(file, &fs) ? nil : [NSString stringWithUTF8String:fs.f_fstypename].uppercaseString;
    case kVolumeSubtype: return statfs(file, &fs) ? nil : @(fs.f_fssubtype);
    case kVolumeMountFromLocation: return statfs(file, &fs) ? nil : [NSString stringWithUTF8String:fs.f_mntfromname];
    case kVolumeResourceCount: return statfs(file, &fs) ? nil : @(fs.f_files - fs.f_ffree);
    case kVolumeIsAutomounted: return statfs(file, &fs) ? nil : @((fs.f_flags & MNT_AUTOMOUNTED) != 0);
    case kVolumeIsBrowsable: return statfs(file, &fs) ? nil : @((fs.f_flags & MNT_DONTBROWSE) == 0);
    case kVolumeMaximumFileSize: case kVolumeIsJournaling:
    case kVolumeSupportsAccessPermissions: case kVolumeSupportsAdvisoryFileLocking: case kVolumeSupportsCasePreservedNames: case kVolumeSupportsCompression:
    case kVolumeSupportsExclusiveRenaming: case kVolumeSupportsExtendedSecurity: case kVolumeSupportsFileCloning: case kVolumeSupportsFileProtection:
    case kVolumeSupportsHardLinks: case kVolumeSupportsImmutableFiles: case kVolumeSupportsJournaling: case kVolumeSupportsPersistentIDs:
    case kVolumeSupportsRenaming: case kVolumeSupportsRootDirectoryDates: case kVolumeSupportsSparseFiles: case kVolumeSupportsSwapRenaming:
    case kVolumeSupportsSymbolicLinks: case kVolumeSupportsVolumeSizes: case kVolumeSupportsZeroRuns:
        return volume_supports(self, number);
    case kIsVolume: case kVolumeLocalizedName: case kVolumeName: case kVolumeIsLocal: case kVolumeIsEjectable: case kVolumeIsReadOnly:
    case kVolumeIsRemovable: case kVolumeIsInternal: case kFileSecurity: case kVolumeURL: case kVolumeTotalCapacity: case kVolumeAvailableCapacity:
    case kVolumeSupportsCaseSensitiveNames: {
        CFTypeRef value = NULL;
        CFURLCopyResourcePropertyForKey((__bridge CFURLRef)self, (__bridge CFStringRef)key, &value, NULL);
        return (__bridge_transfer id)value;
    }
    /* No value: what only iCloud has, and what no volume here keeps (when a
     * file was added to its folder, document and content identifiers, a
     * volume's UUID, encryption and address, icons of a file's own). */
    default: return nil;
    }
}
- (NSDictionary<NSString *, id> *)resourceValuesForKeys:(NSArray<NSString *> *)keys error:(NSError **)error {
    if (!self.isFileURL) {
        if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadUnsupportedSchemeError userInfo:@{NSURLErrorKey : self}];
        return nil;
    }
    NSString *path = self.path;
    struct stat st, lst;
    if (lstat(path.fileSystemRepresentation, &lst) != 0) {
        BNSetPOSIXError(error, path, YES);
        return nil;
    }
    if (stat(path.fileSystemRepresentation, &st) != 0) st = lst;
    NSDictionary *temporary = objc_getAssociatedObject(self, &temporary_values);
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    for (NSString *key in keys) {
        id value = temporary[key] ?: [self _bn_valueOfKey:key number:key_number(key) path:path status:&st link:&lst];
        if (value && value != [NSNull null]) out[key] = value;
    }
    return out;
}
- (BOOL)getResourceValue:(id *)value forKey:(NSString *)key error:(NSError **)error {
    NSDictionary *values = [self resourceValuesForKeys:@[ key ] error:error];
    if (value) *value = values[key];
    return values != nil;
}

- (BOOL)_bn_setValue:(id)value ofKey:(NSString *)key path:(NSString *)path {
    BOOL yes = [value respondsToSelector:@selector(boolValue)] && [value boolValue];
    switch (key_number(key)) {
    case kName: {
        if (![value isKindOfClass:[NSString class]]) return YES;
        NSString *renamed = [path.stringByDeletingLastPathComponent stringByAppendingPathComponent:value];
        return renamex_np(path.fileSystemRepresentation, renamed.fileSystemRepresentation, RENAME_EXCL) == 0;
    }
    case kIsHidden: return set_finder_flags(path, FINDER_INVISIBLE, yes ? FINDER_INVISIBLE : 0);
    case kHasHiddenExtension: return set_finder_flags(path, FINDER_EXTENSION_HIDDEN, yes ? FINDER_EXTENSION_HIDDEN : 0);
    case kLabelNumber: return set_finder_flags(path, FINDER_LABEL, ([value respondsToSelector:@selector(unsignedIntValue)] ? [value unsignedIntValue] : 0) << 1);
    case kIsUserImmutable: return chflags(path.fileSystemRepresentation, yes ? UF_IMMUTABLE : 0) == 0;
    case kIsSystemImmutable: return chflags(path.fileSystemRepresentation, yes ? SF_IMMUTABLE : 0) == 0;
    case kIsExcludedFromBackup: {
        int status = CSBackupSetItemExcluded((__bridge CFURLRef)self, yes, NO);
        if (status > 100000) errno = status - 100000; /* kPOSIXErrorBase */
        return status == 0;
    }
    case kQuarantineProperties: return set_quarantine(path, value);
    case kTagNames: return set_tags(path, value);
    case kFileSecurity: return value == [NSNull null] || set_security(path, (__bridge const void *)value);
    case kContentAccessDate: case kContentModificationDate: {
        struct stat st;
        if (![value isKindOfClass:[NSDate class]]) return YES;
        if (stat(path.fileSystemRepresentation, &st)) return NO;
        struct timeval times[2] = {{st.st_atimespec.tv_sec, (int)(st.st_atimespec.tv_nsec / 1000)},
                                   {st.st_mtimespec.tv_sec, (int)(st.st_mtimespec.tv_nsec / 1000)}};
        double t = [value timeIntervalSince1970], whole = __builtin_floor(t);
        times[key_number(key) == kContentModificationDate] = (struct timeval){(time_t)whole, (int)((t - whole) * 1e6)};
        return utimes(path.fileSystemRepresentation, times) == 0;
    }
    /* Setting what can only be read, or what the volume does not keep (a
     * file's creation date), is ignored and no error. */
    default: return YES;
    }
}
- (BOOL)setResourceValue:(id)value forKey:(NSURLResourceKey)key error:(NSError **)error {
    return [self setResourceValues:@{key : value ?: [NSNull null]} error:error];
}
- (BOOL)setResourceValues:(NSDictionary<NSURLResourceKey, id> *)keyedValues error:(NSError **)error {
    if (error) *error = nil;
    if (!keyedValues.count) return YES;
    if (![self checkResourceIsReachableAndReturnError:error]) return NO;
    NSString *path = self.path;
    /* Renaming comes last: the other values are set by the old name. */
    NSMutableArray<NSString *> *left = [keyedValues.allKeys mutableCopy];
    if ([left containsObject:NSURLNameKey]) {
        [left removeObject:NSURLNameKey];
        [left addObject:NSURLNameKey];
    }
    while (left.count) {
        if (![self _bn_setValue:keyedValues[left[0]] ofKey:left[0] path:path]) {
            NSError *__autoreleasing cause = nil;
            BNSetPOSIXError(&cause, path, NO);
            NSMutableDictionary *info = [cause.userInfo mutableCopy];
            info[NSURLKeysOfUnsetValuesKey] = left;
            if (error) *error = [NSError errorWithDomain:cause.domain code:cause.code userInfo:info];
            return NO;
        }
        [left removeObjectAtIndex:0];
    }
    return YES;
}

/* Values are read each time, so only temporary ones are there to remove. */
- (void)setTemporaryResourceValue:(id)value forKey:(NSURLResourceKey)key {
    @synchronized(self) {
        NSMutableDictionary *values = [objc_getAssociatedObject(self, &temporary_values) mutableCopy] ?: [NSMutableDictionary dictionary];
        values[key] = value ?: [NSNull null];
        objc_setAssociatedObject(self, &temporary_values, values, OBJC_ASSOCIATION_RETAIN);
    }
}
- (void)removeCachedResourceValueForKey:(NSURLResourceKey)key {
    @synchronized(self) {
        NSMutableDictionary *values = [objc_getAssociatedObject(self, &temporary_values) mutableCopy];
        [values removeObjectForKey:key];
        objc_setAssociatedObject(self, &temporary_values, values, OBJC_ASSOCIATION_RETAIN);
    }
}
- (void)removeAllCachedResourceValues { objc_setAssociatedObject(self, &temporary_values, nil, OBJC_ASSOCIATION_RETAIN); }

/* No file provider promises files here: an item is there or it is not. */
- (BOOL)getPromisedItemResourceValue:(id *)value forKey:(NSURLResourceKey)key error:(NSError **)error {
    return [self getResourceValue:value forKey:key error:error];
}
- (NSDictionary<NSURLResourceKey, id> *)promisedItemResourceValuesForKeys:(NSArray<NSURLResourceKey> *)keys error:(NSError **)error {
    return [self resourceValuesForKeys:keys error:error];
}
@end
void CFURLClearResourcePropertyCache(CFURLRef url) { [(__bridge NSURL *)url removeAllCachedResourceValues]; }
void CFURLClearResourcePropertyCacheForKey(CFURLRef url, CFStringRef key) {
    [(__bridge NSURL *)url removeCachedResourceValueForKey:(__bridge NSString *)key];
}
void CFURLSetTemporaryResourcePropertyForKey(CFURLRef url, CFStringRef key, CFTypeRef value) {
    [(__bridge NSURL *)url setTemporaryResourceValue:(__bridge id)value forKey:(__bridge NSString *)key];
}

