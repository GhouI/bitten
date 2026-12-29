#import "FoundationInternal.h"
#include <dirent.h>
#include <sys/mount.h>
#include <pwd.h>
#include <grp.h>
#include <pwd.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <unistd.h>

NSString *const NSFileExtensionHidden = @"NSFileExtensionHidden";
NSString *const NSFileBusy = @"NSFileBusy";

NSFileAttributeKey const NSFileSize = @"NSFileSize";
NSFileAttributeKey const NSFileType = @"NSFileType";
NSFileAttributeKey const NSFileHFSCreatorCode = @"NSFileHFSCreatorCode";
NSFileAttributeKey const NSFileHFSTypeCode = @"NSFileHFSTypeCode";
NSFileAttributeKey const NSFileModificationDate = @"NSFileModificationDate";
NSFileAttributeKey const NSFileCreationDate = @"NSFileCreationDate";
NSFileAttributeKey const NSFilePosixPermissions = @"NSFilePosixPermissions";
NSFileAttributeKey const NSFileOwnerAccountID = @"NSFileOwnerAccountID";
NSFileAttributeKey const NSFileGroupOwnerAccountID = @"NSFileGroupOwnerAccountID";
NSFileAttributeKey const NSFileOwnerAccountName = @"NSFileOwnerAccountName";
NSFileAttributeKey const NSFileGroupOwnerAccountName = @"NSFileGroupOwnerAccountName";
NSFileAttributeKey const NSFileImmutable = @"NSFileImmutable";
NSFileAttributeKey const NSFileAppendOnly = @"NSFileAppendOnly";
NSFileAttributeKey const NSFileReferenceCount = @"NSFileReferenceCount";
NSFileAttributeKey const NSFileSystemSize = @"NSFileSystemSize";
NSFileAttributeKey const NSFileSystemFreeSize = @"NSFileSystemFreeSize";
NSFileAttributeKey const NSFileSystemNodes = @"NSFileSystemNodes";
NSFileAttributeKey const NSFileSystemFreeNodes = @"NSFileSystemFreeNodes";
NSFileAttributeKey const NSFileSystemNumber = @"NSFileSystemNumber";
NSFileAttributeKey const NSFileSystemFileNumber = @"NSFileSystemFileNumber";
NSString *const NSFileTypeRegular = @"NSFileTypeRegular";
NSString *const NSFileTypeDirectory = @"NSFileTypeDirectory";
NSString *const NSFileTypeSymbolicLink = @"NSFileTypeSymbolicLink";
NSString *const NSFileTypeUnknown = @"NSFileTypeUnknown";
NSString *const NSFileTypeSocket = @"NSFileTypeSocket";
NSString *const NSFileTypeCharacterSpecial = @"NSFileTypeCharacterSpecial";
NSString *const NSFileTypeBlockSpecial = @"NSFileTypeBlockSpecial";

void BNSetPOSIXError(NSError **error, NSString *path, BOOL reading) {
    if (!error) return;
    int e = errno;
    NSInteger code = reading ? (e == ENOENT ? NSFileReadNoSuchFileError : e == EACCES ? NSFileReadNoPermissionError : NSFileReadUnknownError)
                             : (e == ENOENT ? NSFileNoSuchFileError : e == EACCES ? NSFileWriteNoPermissionError
                                : e == EEXIST ? NSFileWriteFileExistsError : NSFileWriteUnknownError);
    NSError *underlying = [NSError errorWithDomain:NSPOSIXErrorDomain code:e userInfo:nil];
    NSMutableDictionary *info = [NSMutableDictionary dictionary];
    info[NSUnderlyingErrorKey] = underlying;
    if (path) info[NSFilePathErrorKey] = path;
    info[NSLocalizedDescriptionKey] = [NSString stringWithFormat:@"The file “%@” couldn’t be %s: %s.",
                                       path.lastPathComponent ?: @"", reading ? "opened" : "saved", strerror(e)];
    *error = [NSError errorWithDomain:NSCocoaErrorDomain code:code userInfo:info];
}

static const char *FS(NSString *path) { return path.fileSystemRepresentation; }

/* Walks a directory tree depth-first without following symbolic links. */
@implementation NSDirectoryEnumerator {
    NSFileManager *_manager;
    NSURL *_rootURL;
    NSString *_root, *_current, *_pendingDir;
    NSMutableArray<NSArray<NSString *> *> *_names;
    NSMutableArray<NSString *> *_dirs;
    NSMutableArray<NSNumber *> *_positions;
    NSDirectoryEnumerationOptions _options;
    BOOL (^_errorHandler)(NSURL *, NSError *);
    NSUInteger _level;
    BOOL _stopped;
}
- (instancetype)_initWithManager:(NSFileManager *)manager path:(NSString *)root URL:(NSURL *)rootURL
                         options:(NSDirectoryEnumerationOptions)options errorHandler:(BOOL (^)(NSURL *, NSError *))handler {
    if (!(self = [super init])) return nil;
    _manager = manager;
    _root = root;
    _rootURL = rootURL;
    _options = options;
    _errorHandler = [handler copy];
    _names = [NSMutableArray array];
    _dirs = [NSMutableArray array];
    _positions = [NSMutableArray array];
    [self _push:@""];
    return self;
}
- (BOOL)_push:(NSString *)relative {
    NSString *full = relative.length ? [_root stringByAppendingPathComponent:relative] : _root;
    NSError *error = nil;
    NSArray *names = [_manager contentsOfDirectoryAtPath:full error:&error];
    if (!names) {
        if (_errorHandler && !_errorHandler([NSURL fileURLWithPath:full], error)) _stopped = YES;
        return NO;
    }
    [_names addObject:[names sortedArrayUsingSelector:@selector(compare:)]];
    [_dirs addObject:relative];
    [_positions addObject:@0];
    return YES;
}
- (id)nextObject {
    if (_pendingDir) {
        NSString *dir = _pendingDir;
        _pendingDir = nil;
        [self _push:dir];
    }
    while (!_stopped && _names.count) {
        NSArray<NSString *> *names = _names.lastObject;
        NSUInteger i = _positions.lastObject.unsignedIntegerValue;
        if (i >= names.count) {
            [_names removeLastObject];
            [_dirs removeLastObject];
            [_positions removeLastObject];
            continue;
        }
        _positions[_positions.count - 1] = @(i + 1);
        NSString *name = names[i];
        if ((_options & NSDirectoryEnumerationSkipsHiddenFiles) && [name hasPrefix:@"."]) continue;
        NSString *relative = [_dirs.lastObject stringByAppendingPathComponent:name];
        struct stat st;
        NSString *full = [_root stringByAppendingPathComponent:relative];
        BOOL dir = lstat(FS(full), &st) == 0 && S_ISDIR(st.st_mode);
        BOOL package = dir && [@[ @"app", @"bundle", @"framework", @"plugin", @"kext", @"xpc", @"appex" ]
                                   containsObject:name.pathExtension.lowercaseString];
        if (dir && !(_options & NSDirectoryEnumerationSkipsSubdirectoryDescendants) &&
            !(package && (_options & NSDirectoryEnumerationSkipsPackageDescendants)))
            _pendingDir = relative;
        _current = relative;
        _level = _names.count;
        if (!_rootURL) return relative;
        return [NSURL fileURLWithPath:full isDirectory:dir];
    }
    return nil;
}
- (void)skipDescendants { _pendingDir = nil; }
- (void)skipDescendents { _pendingDir = nil; }
- (NSUInteger)level { return _level; }
- (BOOL)isEnumeratingDirectoryPostOrder { return NO; }
- (NSDictionary<NSFileAttributeKey, id> *)fileAttributes {
    return _current ? [_manager attributesOfItemAtPath:[_root stringByAppendingPathComponent:_current] error:NULL] : nil;
}
- (NSDictionary<NSFileAttributeKey, id> *)directoryAttributes {
    return [_manager attributesOfItemAtPath:_root error:NULL];
}
@end

@implementation NSFileManager
- (NSString *)pathContentOfSymbolicLinkAtPath:(NSString *)path { return [self destinationOfSymbolicLinkAtPath:path error:NULL]; }
- (NSDictionary *)fileAttributesAtPath:(NSString *)path traverseLink:(BOOL)follow {
    return [self attributesOfItemAtPath:follow ? path.stringByResolvingSymlinksInPath : path error:NULL];
}
/* Puts a new file where an old one is, in one step; the old one is kept
 * beside it when a backup name is given with NSFileManagerItemReplacementWithoutDeletingBackupItem. */
- (BOOL)replaceItemAtURL:(NSURL *)old withItemAtURL:(NSURL *)new backupItemName:(NSString *)backup options:(NSUInteger)options
        resultingItemURL:(NSURL **)result error:(NSError **)error {
    enum { WITHOUT_DELETING_BACKUP = 1 << 1 };
    NSString *to = old.path, *from = new.path;
    if (backup.length && (options & WITHOUT_DELETING_BACKUP) && [self fileExistsAtPath:to]) {
        NSString *aside = [to.stringByDeletingLastPathComponent stringByAppendingPathComponent:backup];
        [self removeItemAtPath:aside error:NULL];
        if (![self copyItemAtPath:to toPath:aside error:error]) return NO;
    }
    if (rename(from.fileSystemRepresentation, to.fileSystemRepresentation)) {
        /* a directory in the way, or another file system */
        if (errno != EXDEV && errno != ENOTEMPTY && errno != EEXIST && errno != EISDIR && errno != ENOTDIR) {
            BNSetPOSIXError(error, from, NO);
            return NO;
        }
        NSString *aside = [to stringByAppendingFormat:@".%@", NSUUID.UUID.UUIDString];
        BOOL had = [self fileExistsAtPath:to];
        if (had && ![self moveItemAtPath:to toPath:aside error:error]) return NO;
        if (![self moveItemAtPath:from toPath:to error:error]) {
            if (had) [self moveItemAtPath:aside toPath:to error:NULL];
            return NO;
        }
        if (had) [self removeItemAtPath:aside error:NULL];
    }
    if (result) *result = old;
    return YES;
}
- (NSDirectoryEnumerator<NSString *> *)enumeratorAtPath:(NSString *)path {
    return path ? [[NSDirectoryEnumerator alloc] _initWithManager:self path:path URL:nil options:0 errorHandler:nil] : nil;
}
- (NSDirectoryEnumerator<NSURL *> *)enumeratorAtURL:(NSURL *)url includingPropertiesForKeys:(NSArray<NSURLResourceKey> *)keys
                                            options:(NSDirectoryEnumerationOptions)mask
                                       errorHandler:(BOOL (^)(NSURL *, NSError *))handler {
    if (!url.isFileURL) return nil;
    return [[NSDirectoryEnumerator alloc] _initWithManager:self path:url.path URL:url options:mask errorHandler:handler];
}
+ (NSFileManager *)defaultManager {
    static NSFileManager *shared;
    @synchronized(self) {
        if (!shared) shared = [NSFileManager new];
    }
    return shared;
}
- (const char *)fileSystemRepresentationWithPath:(NSString *)path {
    return path ? path.fileSystemRepresentation : NULL;
}
- (NSString *)stringWithFileSystemRepresentation:(const char *)path length:(NSUInteger)length {
    return [[NSString alloc] initWithBytes:path length:length encoding:NSUTF8StringEncoding];
}
- (NSString *)currentDirectoryPath {
    char buf[4096];
    return getcwd(buf, sizeof buf) ? [NSString stringWithUTF8String:buf] : nil;
}
- (BOOL)changeCurrentDirectoryPath:(NSString *)path { return path && chdir(FS(path)) == 0; }
- (BOOL)fileExistsAtPath:(NSString *)path { return [self fileExistsAtPath:path isDirectory:NULL]; }
- (BOOL)fileExistsAtPath:(NSString *)path isDirectory:(BOOL *)isDirectory {
    struct stat st;
    if (!path.length || stat(FS(path), &st) != 0) return NO;
    if (isDirectory) *isDirectory = S_ISDIR(st.st_mode);
    return YES;
}
- (BOOL)isReadableFileAtPath:(NSString *)path { return path && access(FS(path), R_OK) == 0; }
- (BOOL)isWritableFileAtPath:(NSString *)path { return path && access(FS(path), W_OK) == 0; }
- (BOOL)isExecutableFileAtPath:(NSString *)path { return path && access(FS(path), X_OK) == 0; }

- (NSArray<NSString *> *)contentsOfDirectoryAtPath:(NSString *)path error:(NSError **)error {
    DIR *dir = path ? opendir(FS(path)) : NULL;
    if (!dir) {
        BNSetPOSIXError(error, path, YES);
        return nil;
    }
    NSMutableArray *names = [NSMutableArray array];
    for (struct dirent *e; (e = readdir(dir));) {
        if (!strcmp(e->d_name, ".") || !strcmp(e->d_name, "..")) continue;
        NSString *name = [NSString stringWithUTF8String:e->d_name];
        if (name) [names addObject:name];
    }
    closedir(dir);
    return names;
}
- (NSArray<NSString *> *)subpathsOfDirectoryAtPath:(NSString *)path error:(NSError **)error {
    NSArray *top = [self contentsOfDirectoryAtPath:path error:error];
    if (!top) return nil;
    NSMutableArray *all = [NSMutableArray array];
    for (NSString *name in [top sortedArrayUsingSelector:@selector(compare:)]) {
        [all addObject:name];
        NSString *full = [path stringByAppendingPathComponent:name];
        struct stat st;
        if (lstat(FS(full), &st) == 0 && S_ISDIR(st.st_mode)) {
            for (NSString *sub in [self subpathsOfDirectoryAtPath:full error:NULL])
                [all addObject:[name stringByAppendingPathComponent:sub]];
        }
    }
    return all;
}
- (BOOL)createDirectoryAtPath:(NSString *)path withIntermediateDirectories:(BOOL)intermediates attributes:(NSDictionary *)attributes error:(NSError **)error {
    uint16_t mode = attributes[NSFilePosixPermissions] ? (uint16_t)[attributes[NSFilePosixPermissions] intValue] : 0755;
    if (!path.length) { errno = ENOENT; BNSetPOSIXError(error, path, NO); return NO; }
    if (intermediates) {
        NSString *parent = path.stringByDeletingLastPathComponent;
        BOOL isDir = NO;
        if (parent.length && ![parent isEqualToString:path] && ![self fileExistsAtPath:parent isDirectory:&isDir]) {
            if (![self createDirectoryAtPath:parent withIntermediateDirectories:YES attributes:attributes error:error]) return NO;
        }
        if ([self fileExistsAtPath:path isDirectory:&isDir] && isDir) return YES;
    }
    if (mkdir(FS(path), mode) != 0) {
        BNSetPOSIXError(error, path, NO);
        return NO;
    }
    return YES;
}
- (BOOL)createFileAtPath:(NSString *)path contents:(NSData *)data attributes:(NSDictionary *)attributes {
    if (!path || !BNWriteFile(FS(path), data.bytes, data.length, YES)) return NO;
    if (attributes[NSFilePosixPermissions]) chmod(FS(path), (uint16_t)[attributes[NSFilePosixPermissions] intValue]);
    return YES;
}
- (NSData *)contentsAtPath:(NSString *)path { return [NSData dataWithContentsOfFile:path]; }
/* Files compare by their bytes, symbolic links by where they point and
 * directories by their entries, recursively. */
- (BOOL)contentsEqualAtPath:(NSString *)path1 andPath:(NSString *)path2 {
    struct stat a, b;
    if (lstat(path1.fileSystemRepresentation, &a) || lstat(path2.fileSystemRepresentation, &b)) return NO;
    if ((a.st_mode & S_IFMT) != (b.st_mode & S_IFMT)) return NO;
    if (a.st_dev == b.st_dev && a.st_ino == b.st_ino) return YES;
    switch (a.st_mode & S_IFMT) {
    case S_IFREG: {
        if (a.st_size != b.st_size) return NO;
        NSData *x = [NSData dataWithContentsOfFile:path1], *y = [NSData dataWithContentsOfFile:path2];
        return x && y && [x isEqualToData:y];
    }
    case S_IFLNK: {
        NSString *x = [self destinationOfSymbolicLinkAtPath:path1 error:NULL];
        NSString *y = [self destinationOfSymbolicLinkAtPath:path2 error:NULL];
        return x && y && [x isEqualToString:y];
    }
    case S_IFDIR: {
        NSArray *x = [[self contentsOfDirectoryAtPath:path1 error:NULL] sortedArrayUsingSelector:@selector(compare:)];
        NSArray *y = [[self contentsOfDirectoryAtPath:path2 error:NULL] sortedArrayUsingSelector:@selector(compare:)];
        if (!x || !y || ![x isEqualToArray:y]) return NO;
        for (NSString *name in x)
            if (![self contentsEqualAtPath:[path1 stringByAppendingPathComponent:name]
                                   andPath:[path2 stringByAppendingPathComponent:name]])
                return NO;
        return YES;
    }
    default: return a.st_rdev == b.st_rdev;
    }
}
- (BOOL)removeItemAtPath:(NSString *)path error:(NSError **)error {
    struct stat st;
    if (!path || lstat(FS(path), &st) != 0) {
        if (!path) errno = ENOENT;
        BNSetPOSIXError(error, path, NO);
        return NO;
    }
    if (S_ISDIR(st.st_mode)) {
        for (NSString *name in [self contentsOfDirectoryAtPath:path error:NULL])
            if (![self removeItemAtPath:[path stringByAppendingPathComponent:name] error:error]) return NO;
        if (rmdir(FS(path)) != 0) { BNSetPOSIXError(error, path, NO); return NO; }
        return YES;
    }
    if (unlink(FS(path)) != 0) { BNSetPOSIXError(error, path, NO); return NO; }
    return YES;
}
- (BOOL)copyItemAtPath:(NSString *)source toPath:(NSString *)destination error:(NSError **)error {
    struct stat st;
    if (!source || !destination || lstat(FS(source), &st) != 0) {
        if (!source || !destination) errno = ENOENT;
        BNSetPOSIXError(error, source, YES);
        return NO;
    }
    if (lstat(FS(destination), &(struct stat){0}) == 0) {
        errno = EEXIST;
        BNSetPOSIXError(error, destination, NO);
        return NO;
    }
    if (S_ISDIR(st.st_mode)) {
        if (mkdir(FS(destination), st.st_mode & 07777) != 0) { BNSetPOSIXError(error, destination, NO); return NO; }
        for (NSString *name in [self contentsOfDirectoryAtPath:source error:NULL])
            if (![self copyItemAtPath:[source stringByAppendingPathComponent:name]
                               toPath:[destination stringByAppendingPathComponent:name] error:error]) return NO;
        return YES;
    }
    if (S_ISLNK(st.st_mode)) {
        char target[4096];
        ssize_t n = readlink(FS(source), target, sizeof target - 1);
        if (n < 0) { BNSetPOSIXError(error, source, YES); return NO; }
        target[n] = 0;
        if (symlink(target, FS(destination)) != 0) { BNSetPOSIXError(error, destination, NO); return NO; }
        return YES;
    }
    size_t length = 0;
    void *bytes = BNReadFile(FS(source), &length);
    if (!bytes) { BNSetPOSIXError(error, source, YES); return NO; }
    BOOL ok = BNWriteFile(FS(destination), bytes, length, NO);
    free(bytes);
    if (!ok) { BNSetPOSIXError(error, destination, NO); return NO; }
    chmod(FS(destination), st.st_mode & 07777);
    return YES;
}
- (BOOL)moveItemAtPath:(NSString *)source toPath:(NSString *)destination error:(NSError **)error {
    if (!source || !destination) { errno = ENOENT; BNSetPOSIXError(error, source, NO); return NO; }
    if (lstat(FS(destination), &(struct stat){0}) == 0) {
        errno = EEXIST;
        BNSetPOSIXError(error, destination, NO);
        return NO;
    }
    if (rename(FS(source), FS(destination)) == 0) return YES;
    /* across file systems: copy, then remove */
    if (![self copyItemAtPath:source toPath:destination error:error]) return NO;
    return [self removeItemAtPath:source error:error];
}
- (BOOL)createSymbolicLinkAtPath:(NSString *)path withDestinationPath:(NSString *)destination error:(NSError **)error {
    if (path && destination && symlink(FS(destination), FS(path)) == 0) return YES;
    BNSetPOSIXError(error, path, NO);
    return NO;
}
- (BOOL)createSymbolicLinkAtURL:(NSURL *)url withDestinationURL:(NSURL *)destURL error:(NSError **)error {
    /* a file URL links to its path; another URL to its text */
    NSString *target = destURL.isFileURL ? destURL.path : destURL.absoluteString;
    return [self createSymbolicLinkAtPath:url.path withDestinationPath:target error:error];
}
- (BOOL)linkItemAtPath:(NSString *)srcPath toPath:(NSString *)dstPath error:(NSError **)error {
    if (srcPath && dstPath && link(FS(srcPath), FS(dstPath)) == 0) return YES;
    BNSetPOSIXError(error, dstPath, NO);
    return NO;
}
- (BOOL)linkItemAtURL:(NSURL *)srcURL toURL:(NSURL *)dstURL error:(NSError **)error {
    return [self linkItemAtPath:srcURL.path toPath:dstURL.path error:error];
}
/* Into ~/.Trash, under a name not taken there ("a 2.txt" after "a.txt"). */
- (BOOL)trashItemAtURL:(NSURL *)url resultingItemURL:(NSURL **)outResultingURL error:(NSError **)error {
    NSString *trash = [NSHomeDirectory() stringByAppendingPathComponent:@".Trash"];
    if (![self createDirectoryAtPath:trash withIntermediateDirectories:YES attributes:nil error:error]) return NO;
    NSString *name = url.path.lastPathComponent, *ext = name.pathExtension, *stem = name.stringByDeletingPathExtension;
    NSString *dest = [trash stringByAppendingPathComponent:name];
    for (int n = 2; [self fileExistsAtPath:dest] || [self destinationOfSymbolicLinkAtPath:dest error:NULL]; n++) {
        NSString *candidate = [NSString stringWithFormat:@"%@ %d", stem, n];
        dest = [trash stringByAppendingPathComponent:ext.length ? [candidate stringByAppendingPathExtension:ext] : candidate];
    }
    if (![self moveItemAtPath:url.path toPath:dest error:error]) return NO;
    if (outResultingURL) *outResultingURL = [NSURL fileURLWithPath:dest];
    return YES;
}
/* Deletable: the directory holding it can be written (and, when sticky,
 * an item there is the user's own); whether the item exists is not asked. */
- (BOOL)isDeletableFileAtPath:(NSString *)path {
    if (!path.length) return NO;
    if ([path.stringByStandardizingPath isEqualToString:@"/"]) return NO;
    NSString *parent = path.stringByDeletingLastPathComponent;
    if (!parent.length) parent = @".";
    struct stat st, pst;
    if (stat(FS(parent), &pst) != 0 || access(FS(parent), W_OK | X_OK) != 0) return NO;
    if ((pst.st_mode & S_ISVTX) && lstat(FS(path), &st) == 0 && st.st_uid != getuid() && pst.st_uid != getuid() && getuid() != 0)
        return NO;
    return YES;
}
/* the path's parts from the root ("/", "tmp") */
- (NSArray<NSString *> *)componentsToDisplayForPath:(NSString *)path {
    if (!path.length) return nil;
    NSMutableArray *parts = [NSMutableArray array];
    for (NSString *c in path.stringByStandardizingPath.pathComponents) [parts addObject:[self displayNameAtPath:c]];
    return parts;
}
- (NSDictionary<NSFileAttributeKey, id> *)attributesOfFileSystemForPath:(NSString *)path error:(NSError **)error {
    struct statfs fs;
    struct stat st;
    if (!path || statfs(FS(path), &fs) != 0 || stat(FS(path), &st) != 0) {
        BNSetPOSIXError(error, path, YES);
        return nil;
    }
    return @{NSFileSystemSize: @((unsigned long long)fs.f_blocks * fs.f_bsize),
             NSFileSystemFreeSize: @((unsigned long long)fs.f_bavail * fs.f_bsize),
             NSFileSystemNodes: @((unsigned long long)fs.f_files), NSFileSystemFreeNodes: @((unsigned long long)fs.f_ffree),
             NSFileSystemNumber: @((unsigned long long)st.st_dev)};
}
- (NSArray<NSString *> *)subpathsAtPath:(NSString *)path { return [self subpathsOfDirectoryAtPath:path error:NULL]; }
- (NSString *)destinationOfSymbolicLinkAtPath:(NSString *)path error:(NSError **)error {
    char target[4096];
    ssize_t n = path ? readlink(FS(path), target, sizeof target - 1) : -1;
    if (n < 0) { BNSetPOSIXError(error, path, YES); return nil; }
    target[n] = 0;
    return [NSString stringWithUTF8String:target];
}
- (NSDictionary<NSFileAttributeKey, id> *)attributesOfItemAtPath:(NSString *)path error:(NSError **)error {
    struct stat st;
    if (!path || lstat(FS(path), &st) != 0) {
        if (!path) errno = ENOENT;
        BNSetPOSIXError(error, path, YES);
        return nil;
    }
    NSString *type = S_ISDIR(st.st_mode) ? NSFileTypeDirectory : S_ISREG(st.st_mode) ? NSFileTypeRegular
                   : S_ISLNK(st.st_mode) ? NSFileTypeSymbolicLink : S_ISSOCK(st.st_mode) ? NSFileTypeSocket
                   : S_ISCHR(st.st_mode) ? NSFileTypeCharacterSpecial : S_ISBLK(st.st_mode) ? NSFileTypeBlockSpecial
                   : NSFileTypeUnknown;
    NSTimeInterval m = (NSTimeInterval)st.st_mtimespec.tv_sec + (NSTimeInterval)st.st_mtimespec.tv_nsec / 1e9;
    NSTimeInterval b = (NSTimeInterval)st.st_birthtimespec.tv_sec + (NSTimeInterval)st.st_birthtimespec.tv_nsec / 1e9;
    struct passwd *owner = getpwuid(st.st_uid);
    struct group *group = getgrgid(st.st_gid);
    NSMutableDictionary *names = [NSMutableDictionary dictionary];
    if (owner) names[NSFileOwnerAccountName] = @(owner->pw_name);
    if (group) names[NSFileGroupOwnerAccountName] = @(group->gr_name);
    [names addEntriesFromDictionary:
           @{NSFileSystemNumber: @((unsigned long long)st.st_dev), NSFileSystemFileNumber: @((unsigned long long)st.st_ino),
             NSFileSize: @((unsigned long long)st.st_size), NSFileType: type,
             NSFileModificationDate: [NSDate dateWithTimeIntervalSince1970:m],
             NSFileCreationDate: [NSDate dateWithTimeIntervalSince1970:b],
             NSFilePosixPermissions: @((unsigned)(st.st_mode & 07777)),
             NSFileReferenceCount: @((unsigned long long)st.st_nlink), NSFileExtensionHidden: @NO,
             NSFileOwnerAccountID: @(st.st_uid), NSFileGroupOwnerAccountID: @(st.st_gid)}];
    return names;
}
/* Permissions, owner and dates; other attributes have no equivalent here. */
- (BOOL)setAttributes:(NSDictionary<NSFileAttributeKey, id> *)attributes ofItemAtPath:(NSString *)path
                error:(NSError **)error {
    const char *p = FS(path);
    if (attributes[NSFilePosixPermissions] && chmod(p, (mode_t)[attributes[NSFilePosixPermissions] unsignedIntValue])) {
        BNSetPOSIXError(error, path, YES);
        return NO;
    }
    if (attributes[NSFileOwnerAccountID] || attributes[NSFileGroupOwnerAccountID]) {
        uid_t u = attributes[NSFileOwnerAccountID] ? [attributes[NSFileOwnerAccountID] unsignedIntValue] : (uid_t)-1;
        gid_t g = attributes[NSFileGroupOwnerAccountID] ? [attributes[NSFileGroupOwnerAccountID] unsignedIntValue] : (gid_t)-1;
        if (lchown(p, u, g)) {
            BNSetPOSIXError(error, path, YES);
            return NO;
        }
    }
    NSDate *m = attributes[NSFileModificationDate];
    if (m) {
        struct timeval tv[2];
        double t = m.timeIntervalSince1970;
        tv[0].tv_sec = tv[1].tv_sec = (time_t)t;
        tv[0].tv_usec = tv[1].tv_usec = (suseconds_t)((t - (double)(time_t)t) * 1e6);
        if (utimes(p, tv)) {
            BNSetPOSIXError(error, path, YES);
            return NO;
        }
    }
    return YES;
}
/* The name to show for a file: its last component, without the extension
 * for applications. */
- (NSString *)displayNameAtPath:(NSString *)path {
    NSString *name = path.lastPathComponent;
    if ([name.pathExtension isEqualToString:@"app"]) return name.stringByDeletingPathExtension;
    return name;
}
- (NSURL *)temporaryDirectory { return [NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES]; }
- (NSURL *)homeDirectoryForCurrentUser { return [NSURL fileURLWithPath:NSHomeDirectory() isDirectory:YES]; }
- (NSArray<NSURL *> *)URLsForDirectory:(NSSearchPathDirectory)directory inDomains:(NSSearchPathDomainMask)domainMask {
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *p in NSSearchPathForDirectoriesInDomains(directory, domainMask, YES))
        [out addObject:[NSURL fileURLWithPath:p isDirectory:YES]];
    return out;
}
- (NSURL *)URLForDirectory:(NSSearchPathDirectory)directory inDomain:(NSSearchPathDomainMask)domain
         appropriateForURL:(NSURL *)url create:(BOOL)shouldCreate error:(NSError **)error {
    NSString *path;
    if (directory == NSItemReplacementDirectory) {
        path = [NSTemporaryDirectory() stringByAppendingPathComponent:
                                           [NSString stringWithFormat:@"TemporaryItems/%@", [NSUUID UUID].UUIDString]];
        shouldCreate = YES;
    } else {
        path = NSSearchPathForDirectoriesInDomains(directory, domain, YES).firstObject;
    }
    if (!path) {
        errno = ENOENT;
        BNSetPOSIXError(error, nil, YES);
        return nil;
    }
    if (shouldCreate && ![self createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:error]) return nil;
    return [NSURL fileURLWithPath:path isDirectory:YES];
}
- (BOOL)createDirectoryAtURL:(NSURL *)url withIntermediateDirectories:(BOOL)intermediates
                  attributes:(NSDictionary *)attributes error:(NSError **)error {
    return [self createDirectoryAtPath:url.path withIntermediateDirectories:intermediates attributes:attributes error:error];
}
- (BOOL)removeItemAtURL:(NSURL *)url error:(NSError **)error { return [self removeItemAtPath:url.path error:error]; }
- (BOOL)copyItemAtURL:(NSURL *)src toURL:(NSURL *)dst error:(NSError **)error {
    return [self copyItemAtPath:src.path toPath:dst.path error:error];
}
- (BOOL)moveItemAtURL:(NSURL *)src toURL:(NSURL *)dst error:(NSError **)error {
    return [self moveItemAtPath:src.path toPath:dst.path error:error];
}
- (NSArray<NSURL *> *)contentsOfDirectoryAtURL:(NSURL *)url includingPropertiesForKeys:(NSArray *)keys
                                       options:(NSDirectoryEnumerationOptions)mask error:(NSError **)error {
    NSArray *names = [self contentsOfDirectoryAtPath:url.path error:error];
    if (!names) return nil;
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *n in names) {
        if ((mask & NSDirectoryEnumerationSkipsHiddenFiles) && [n hasPrefix:@"."]) continue;
        [out addObject:[url URLByAppendingPathComponent:n]];
    }
    return out;
}
- (NSArray<NSURL *> *)mountedVolumeURLsIncludingResourceValuesForKeys:(NSArray<NSURLResourceKey> *)propertyKeys
                                                              options:(NSVolumeEnumerationOptions)options {
    NSMutableArray<NSURL *> *out = [NSMutableArray array];
    CFURLEnumeratorRef e = CFURLEnumeratorCreateForMountedVolumes(
        NULL, (CFURLEnumeratorOptions)options, (__bridge CFArrayRef)propertyKeys);
    if (e) {
        CFURLRef url = NULL;
        while (CFURLEnumeratorGetNextURL(e, &url, NULL) == kCFURLEnumeratorSuccess) {
            if (url) [out addObject:(__bridge NSURL *)url];
        }
        CFRelease(e);
    }
    if (!out.count) [out addObject:[NSURL fileURLWithPath:@"/" isDirectory:YES]];
    return out;
}
- (BOOL)changeFileAttributes:(NSDictionary *)attributes atPath:(NSString *)path {
    return [self setAttributes:attributes ofItemAtPath:path error:NULL];
}
@end

/* The standard directories, rooted at $HOME for the user domain. */
NSArray<NSString *> *NSSearchPathForDirectoriesInDomains(NSSearchPathDirectory directory, NSSearchPathDomainMask mask,
                                                         BOOL expandTilde) {
    NSString *sub = nil;
    switch (directory) {
    case NSApplicationDirectory: sub = @"Applications"; break;
    case NSDemoApplicationDirectory: sub = @"Applications/Demos"; break;
    case NSDeveloperApplicationDirectory: sub = @"Developer/Applications"; break;
    case NSAdminApplicationDirectory: sub = @"Applications/Utilities"; break;
    case NSLibraryDirectory: sub = @"Library"; break;
    case NSDeveloperDirectory: sub = @"Developer"; break;
    case NSDocumentationDirectory: sub = @"Library/Documentation"; break;
    case NSDocumentDirectory: sub = @"Documents"; break;
    case NSAutosavedInformationDirectory: sub = @"Library/Autosave Information"; break;
    case NSDesktopDirectory: sub = @"Desktop"; break;
    case NSCachesDirectory: sub = @"Library/Caches"; break;
    case NSApplicationSupportDirectory: sub = @"Library/Application Support"; break;
    case NSDownloadsDirectory: sub = @"Downloads"; break;
    case NSInputMethodsDirectory: sub = @"Library/Input Methods"; break;
    case NSMoviesDirectory: sub = @"Movies"; break;
    case NSMusicDirectory: sub = @"Music"; break;
    case NSPicturesDirectory: sub = @"Pictures"; break;
    case NSSharedPublicDirectory: sub = @"Public"; break;
    case NSPreferencePanesDirectory: sub = @"Library/PreferencePanes"; break;
    case NSApplicationScriptsDirectory: sub = @"Library/Application Scripts"; break;
    case NSTrashDirectory: sub = @".Trash"; break;
    case NSAllApplicationsDirectory: sub = @"Applications"; break;
    case NSAllLibrariesDirectory: sub = @"Library"; break;
    default: return @[];
    }
    NSMutableArray *out = [NSMutableArray array];
    /* a Linux home keeps its films in Videos, and has no Movies */
    if (directory == NSMoviesDirectory && (mask & NSUserDomainMask)) {
        BOOL dir = NO;
        NSFileManager *fm = [NSFileManager defaultManager];
        if (![fm fileExistsAtPath:[NSHomeDirectory() stringByAppendingPathComponent:sub]] &&
            [fm fileExistsAtPath:[NSHomeDirectory() stringByAppendingPathComponent:@"Videos"] isDirectory:&dir] && dir)
            sub = @"Videos";
    }
    if (mask & NSUserDomainMask)
        [out addObject:expandTilde ? [NSHomeDirectory() stringByAppendingPathComponent:sub]
                                   : [@"~" stringByAppendingPathComponent:sub]];
    if ((mask & NSLocalDomainMask) && directory != NSTrashDirectory) [out addObject:[@"/" stringByAppendingString:sub]];
    if ((mask & NSSystemDomainMask) && [sub hasPrefix:@"Library"]) [out addObject:[@"/System/" stringByAppendingString:sub]];
    return out;
}

@implementation NSString (Files)
/* The inverse of pathComponents: a leading "/" makes the path absolute. */
+ (NSString *)pathWithComponents:(NSArray<NSString *> *)components {
    NSMutableString *out = [NSMutableString string];
    for (NSString *c in components) {
        if ([c isEqualToString:@"/"]) {
            if (!out.length) [out appendString:@"/"];
            continue;
        }
        if (!c.length) continue;
        if (out.length && ![out hasSuffix:@"/"]) [out appendString:@"/"];
        [out appendString:c];
    }
    return out;
}
- (const char *)fileSystemRepresentation { return self.UTF8String; }
- (BOOL)getFileSystemRepresentation:(char *)buffer maxLength:(NSUInteger)max {
    const char *s = self.UTF8String;
    size_t n = s ? strlen(s) : 0;
    if (!buffer || !s || n >= max) return NO;
    memcpy(buffer, s, n + 1);
    return YES;
}
- (BOOL)isAbsolutePath { return [self hasPrefix:@"/"] || [self hasPrefix:@"~"]; }
- (NSArray<NSString *> *)pathComponents {
    NSMutableArray *parts = [NSMutableArray array];
    if ([self hasPrefix:@"/"]) [parts addObject:@"/"];
    for (NSString *p in [self componentsSeparatedByString:@"/"]) if (p.length) [parts addObject:p];
    if (self.length > 1 && [self hasSuffix:@"/"]) [parts addObject:@"/"];
    return parts;
}
- (NSString *)stringByExpandingTildeInPath {
    if (![self hasPrefix:@"~"]) return [self copy];
    NSRange slash = [self rangeOfString:@"/"];
    NSString *user = slash.location == NSNotFound ? [self substringFromIndex:1] : [self substringWithRange:NSMakeRange(1, slash.location - 1)];
    NSString *rest = slash.location == NSNotFound ? @"" : [self substringFromIndex:slash.location];
    NSString *home = user.length ? nil : NSHomeDirectory();
    if (user.length) {
        struct passwd *pw = getpwnam(user.UTF8String);
        if (pw && pw->pw_dir) home = [NSString stringWithUTF8String:pw->pw_dir];
    }
    return home ? [home stringByAppendingString:rest] : [self copy];
}
- (NSString *)stringByStandardizingPath {
    NSString *s = self.stringByExpandingTildeInPath;
    BOOL absolute = [s hasPrefix:@"/"];
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    for (NSString *part in [s componentsSeparatedByString:@"/"]) {
        if (!part.length || [part isEqualToString:@"."]) continue;
        if ([part isEqualToString:@".."]) {
            if (out.count && ![out.lastObject isEqualToString:@".."]) [out removeLastObject];
            else if (!absolute) [out addObject:part];
            continue;
        }
        [out addObject:part];
    }
    NSString *joined = [out componentsJoinedByString:@"/"];
    return absolute ? [@"/" stringByAppendingString:joined] : joined;
}
/* Only absolute paths are resolved; one that leads nowhere is tidied up. */
- (NSString *)stringByResolvingSymlinksInPath {
    NSString *path = self.stringByExpandingTildeInPath;
    char resolved[PATH_MAX];
    if (![path hasPrefix:@"/"] || !realpath(path.fileSystemRepresentation, resolved)) return self.stringByStandardizingPath;
    return @(resolved);
}
+ (instancetype)stringWithContentsOfFile:(NSString *)path encoding:(NSStringEncoding)enc error:(NSError **)error {
    return [[self alloc] initWithContentsOfFile:path encoding:enc error:error];
}
- (instancetype)initWithContentsOfFile:(NSString *)path encoding:(NSStringEncoding)enc error:(NSError **)error {
    size_t length = 0;
    void *bytes = path ? BNReadFile(path.fileSystemRepresentation, &length) : NULL;
    if (!bytes) {
        if (!path) errno = ENOENT;
        BNSetPOSIXError(error, path, YES);
        return nil;
    }
    NSString *s = [self initWithBytes:bytes length:length encoding:enc];
    free(bytes);
    if (!s && error)
        *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadInapplicableStringEncodingError
                                 userInfo:@{NSFilePathErrorKey: path}];
    return s;
}
+ (instancetype)stringWithContentsOfURL:(NSURL *)url encoding:(NSStringEncoding)enc error:(NSError **)error {
    return [[self alloc] initWithContentsOfURL:url encoding:enc error:error];
}
- (instancetype)initWithContentsOfURL:(NSURL *)url encoding:(NSStringEncoding)enc error:(NSError **)error {
    if (url.isFileURL) return [self initWithContentsOfFile:url.path encoding:enc error:error];
    if (error)
        *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadUnsupportedSchemeError
                                 userInfo:url ? @{NSURLErrorKey : url} : nil];
    return nil;
}
- (BOOL)writeToURL:(NSURL *)url atomically:(BOOL)atomically encoding:(NSStringEncoding)enc error:(NSError **)error {
    if (url.isFileURL) return [self writeToFile:url.path atomically:atomically encoding:enc error:error];
    if (error)
        *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteUnsupportedSchemeError
                                 userInfo:url ? @{NSURLErrorKey : url} : nil];
    return NO;
}
- (BOOL)writeToFile:(NSString *)path atomically:(BOOL)atomically encoding:(NSStringEncoding)enc error:(NSError **)error {
    NSData *data = [self dataUsingEncoding:enc];
    if (!data || !path || !BNWriteFile(path.fileSystemRepresentation, data.bytes, data.length, atomically)) {
        if (!data) errno = EINVAL;
        BNSetPOSIXError(error, path, NO);
        return NO;
    }
    return YES;
}
@end
