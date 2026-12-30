#import "FoundationInternal.h"
#include <dirent.h>
#include <dlfcn.h>
#include <errno.h>
#include <limits.h>
#include <objc/message.h>
#include <sys/mount.h>
#include <pwd.h>
#include <grp.h>
#include <pwd.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/xattr.h>
#include <unistd.h>

NSFileAttributeKey const NSFileExtensionHidden = @"NSFileExtensionHidden";
NSFileAttributeKey const NSFileBusy = @"NSFileBusy";
/* Every protection is written and read as asked, and none is applied: a Mac,
 * too, leaves a file's contents to the encryption of its disk. */
NSFileAttributeKey const NSFileProtectionKey = @"NSFileProtectionKey";
NSString *const NSFileProtectionNone = @"NSFileProtectionNone";
NSString *const NSFileProtectionComplete = @"NSFileProtectionComplete";
NSString *const NSFileProtectionCompleteUnlessOpen = @"NSFileProtectionCompleteUnlessOpen";
NSString *const NSFileProtectionCompleteUntilFirstUserAuthentication = @"NSFileProtectionCompleteUntilFirstUserAuthentication";
NSString *const NSFileProtectionCompleteWhenUserInactive = @"NSFileProtectionCompleteWhenUserInactive";
NSNotificationName const NSUbiquityIdentityDidChangeNotification = @"NSUbiquityIdentityDidChangeNotification";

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
static void keep_dates(NSString *copy, const struct stat *st) {
    struct timeval tv[2] = {{st->st_atimespec.tv_sec, (suseconds_t)(st->st_atimespec.tv_nsec / 1000)},
                            {st->st_mtimespec.tv_sec, (suseconds_t)(st->st_mtimespec.tv_nsec / 1000)}};
    utimes(FS(copy), tv);
}
/* A file's type and creator, four characters each, begin its Finder information. */
static BOOL finder_info(NSString *path, uint8_t info[32]) {
    memset(info, 0, 32);
    return getxattr(FS(path), "com.apple.FinderInfo", info, 32, 0, XATTR_NOFOLLOW) > 0;
}
static OSType four(const uint8_t *b) { return (OSType)b[0] << 24 | (OSType)b[1] << 16 | (OSType)b[2] << 8 | b[3]; }
NSString *NSFileTypeForHFSTypeCode(OSType code) {
    char text[4] = {(char)(code >> 24), (char)(code >> 16), (char)(code >> 8), (char)code};
    if (!code) return @"''";
    return [NSString stringWithFormat:@"'%@'", [[NSString alloc] initWithBytes:text length:4 encoding:NSMacOSRomanStringEncoding]];
}
OSType NSHFSTypeCodeFromFileType(NSString *type) {
    NSData *d = [type dataUsingEncoding:NSMacOSRomanStringEncoding];
    const uint8_t *b = d.bytes;
    return d.length == 6 && b[0] == '\'' && b[5] == '\'' ? four(b + 1) : 0;
}
NSString *NSHFSTypeOfFile(NSString *path) {
    uint8_t info[32];
    struct stat st;
    if (!path || stat(FS(path), &st)) return nil;
    finder_info(path, info);
    return NSFileTypeForHFSTypeCode(four(info));
}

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

@implementation NSFileManager {
    __unsafe_unretained id<NSFileManagerDelegate> _delegate;
}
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
/* What a delegate is asked before each item, and after each error. */
enum operation { REMOVING, COPYING, MOVING, LINKING };
- (id<NSFileManagerDelegate>)delegate { return _delegate; }
- (void)setDelegate:(id<NSFileManagerDelegate>)delegate { _delegate = delegate; }
- (BOOL)_bn_may:(enum operation)op from:(NSString *)from to:(NSString *)to {
    id d = _delegate;
    if (!d || !from) return YES;
    const struct { SEL url, path; } asks[] = {
        {@selector(fileManager:shouldRemoveItemAtURL:), @selector(fileManager:shouldRemoveItemAtPath:)},
        {@selector(fileManager:shouldCopyItemAtURL:toURL:), @selector(fileManager:shouldCopyItemAtPath:toPath:)},
        {@selector(fileManager:shouldMoveItemAtURL:toURL:), @selector(fileManager:shouldMoveItemAtPath:toPath:)},
        {@selector(fileManager:shouldLinkItemAtURL:toURL:), @selector(fileManager:shouldLinkItemAtPath:toPath:)}};
    BOOL urls = [d respondsToSelector:asks[op].url];
    if (!urls && ![d respondsToSelector:asks[op].path]) return YES;
    SEL ask = urls ? asks[op].url : asks[op].path;
    id a = urls ? [NSURL fileURLWithPath:from] : from, b = !to ? nil : urls ? [NSURL fileURLWithPath:to] : to;
    if (op == REMOVING) return ((BOOL (*)(id, SEL, id, id))objc_msgSend)(d, ask, self, a);
    return ((BOOL (*)(id, SEL, id, id, id))objc_msgSend)(d, ask, self, a, b);
}
- (BOOL)_bn_goOn:(NSError *)e after:(enum operation)op from:(NSString *)from to:(NSString *)to {
    id d = _delegate;
    if (!d || !from) return NO;
    const struct { SEL url, path; } asks[] = {
        {@selector(fileManager:shouldProceedAfterError:removingItemAtURL:), @selector(fileManager:shouldProceedAfterError:removingItemAtPath:)},
        {@selector(fileManager:shouldProceedAfterError:copyingItemAtURL:toURL:), @selector(fileManager:shouldProceedAfterError:copyingItemAtPath:toPath:)},
        {@selector(fileManager:shouldProceedAfterError:movingItemAtURL:toURL:), @selector(fileManager:shouldProceedAfterError:movingItemAtPath:toPath:)},
        {@selector(fileManager:shouldProceedAfterError:linkingItemAtURL:toURL:), @selector(fileManager:shouldProceedAfterError:linkingItemAtPath:toPath:)}};
    BOOL urls = [d respondsToSelector:asks[op].url];
    if (!urls && ![d respondsToSelector:asks[op].path]) return NO;
    SEL ask = urls ? asks[op].url : asks[op].path;
    id a = urls ? [NSURL fileURLWithPath:from] : from, b = !to ? nil : urls ? [NSURL fileURLWithPath:to] : to;
    if (op == REMOVING) return ((BOOL (*)(id, SEL, id, id, id))objc_msgSend)(d, ask, self, e, a);
    return ((BOOL (*)(id, SEL, id, id, id, id))objc_msgSend)(d, ask, self, e, a, b);
}
/* An item inside a directory is asked about, and its error told, on its own:
 * a stop there stops the whole. */
enum outcome { FAILED, DONE, STOPPED };
- (enum outcome)_bn_do:(enum operation)op from:(NSString *)from to:(NSString *)to error:(NSError **)error {
    if (![self _bn_may:op from:from to:to]) return DONE;
    NSError *e = nil;
    enum outcome out = op == REMOVING ? [self _bn_remove:from error:&e] : op == COPYING ? [self _bn_copy:from to:to error:&e]
                     : op == MOVING ? [self _bn_move:from to:to error:&e] : [self _bn_link:from to:to error:&e];
    if (out == DONE || (out == FAILED && [self _bn_goOn:e after:op from:from to:to])) return DONE;
    if (error) *error = e;
    return STOPPED;
}
- (BOOL)removeItemAtPath:(NSString *)path error:(NSError **)error { return [self _bn_do:REMOVING from:path to:nil error:error] == DONE; }
- (BOOL)copyItemAtPath:(NSString *)source toPath:(NSString *)destination error:(NSError **)error {
    return [self _bn_do:COPYING from:source to:destination error:error] == DONE;
}
- (BOOL)moveItemAtPath:(NSString *)source toPath:(NSString *)destination error:(NSError **)error {
    return [self _bn_do:MOVING from:source to:destination error:error] == DONE;
}
- (BOOL)linkItemAtPath:(NSString *)source toPath:(NSString *)destination error:(NSError **)error {
    return [self _bn_do:LINKING from:source to:destination error:error] == DONE;
}
- (enum outcome)_bn_remove:(NSString *)path error:(NSError **)error {
    struct stat st;
    if (!path || lstat(FS(path), &st) != 0) {
        if (!path) errno = ENOENT;
        BNSetPOSIXError(error, path, NO);
        return FAILED;
    }
    if (S_ISDIR(st.st_mode)) {
        for (NSString *name in [self contentsOfDirectoryAtPath:path error:NULL])
            if ([self _bn_do:REMOVING from:[path stringByAppendingPathComponent:name] to:nil error:error] != DONE) return STOPPED;
        if (rmdir(FS(path)) != 0) { BNSetPOSIXError(error, path, NO); return FAILED; }
        return DONE;
    }
    if (unlink(FS(path)) != 0) { BNSetPOSIXError(error, path, NO); return FAILED; }
    return DONE;
}
- (enum outcome)_bn_copy:(NSString *)source to:(NSString *)destination error:(NSError **)error {
    struct stat st;
    if (!source || !destination || lstat(FS(source), &st) != 0) {
        if (!source || !destination) errno = ENOENT;
        BNSetPOSIXError(error, source, YES);
        return FAILED;
    }
    if (lstat(FS(destination), &(struct stat){0}) == 0) {
        errno = EEXIST;
        BNSetPOSIXError(error, destination, NO);
        return FAILED;
    }
    if (S_ISDIR(st.st_mode)) {
        if (mkdir(FS(destination), st.st_mode & 07777) != 0) { BNSetPOSIXError(error, destination, NO); return FAILED; }
        for (NSString *name in [self contentsOfDirectoryAtPath:source error:NULL])
            if ([self _bn_do:COPYING from:[source stringByAppendingPathComponent:name]
                          to:[destination stringByAppendingPathComponent:name] error:error] != DONE) return STOPPED;
        keep_dates(destination, &st);
        return DONE;
    }
    if (S_ISLNK(st.st_mode)) {
        char target[4096];
        ssize_t n = readlink(FS(source), target, sizeof target - 1);
        if (n < 0) { BNSetPOSIXError(error, source, YES); return FAILED; }
        target[n] = 0;
        if (symlink(target, FS(destination)) != 0) { BNSetPOSIXError(error, destination, NO); return FAILED; }
        return DONE;
    }
    size_t length = 0;
    void *bytes = BNReadFile(FS(source), &length);
    if (!bytes) { BNSetPOSIXError(error, source, YES); return FAILED; }
    BOOL ok = BNWriteFile(FS(destination), bytes, length, NO);
    free(bytes);
    if (!ok) { BNSetPOSIXError(error, destination, NO); return FAILED; }
    chmod(FS(destination), st.st_mode & 07777);
    keep_dates(destination, &st);
    return DONE;
}
- (enum outcome)_bn_move:(NSString *)source to:(NSString *)destination error:(NSError **)error {
    if (!source || !destination) { errno = ENOENT; BNSetPOSIXError(error, source, NO); return FAILED; }
    if (lstat(FS(destination), &(struct stat){0}) == 0) {
        errno = EEXIST;
        BNSetPOSIXError(error, destination, NO);
        return FAILED;
    }
    if (rename(FS(source), FS(destination)) == 0) return DONE;
    /* across file systems: copy, then remove */
    enum outcome copied = [self _bn_copy:source to:destination error:error];
    return copied == DONE ? [self _bn_remove:source error:error] : copied;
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
/* A directory is made anew, and the files in it linked. */
- (enum outcome)_bn_link:(NSString *)source to:(NSString *)destination error:(NSError **)error {
    struct stat st;
    if (!source || !destination) errno = ENOENT;
    else if (lstat(FS(source), &st) == 0 && S_ISDIR(st.st_mode)) {
        if (mkdir(FS(destination), st.st_mode & 07777) == 0) {
            for (NSString *name in [self contentsOfDirectoryAtPath:source error:NULL])
                if ([self _bn_do:LINKING from:[source stringByAppendingPathComponent:name]
                              to:[destination stringByAppendingPathComponent:name] error:error] != DONE) return STOPPED;
            return DONE;
        }
    } else if (link(FS(source), FS(destination)) == 0) return DONE;
    BNSetPOSIXError(error, destination, NO);
    return FAILED;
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
    uint8_t info[32];
    finder_info(path, info);
    names[NSFileHFSTypeCode] = @(four(info));
    names[NSFileHFSCreatorCode] = @(four(info + 4));
    return names;
}
/* Permissions, owner, date of change, type and creator; others have no equivalent here. */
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
    NSNumber *type = attributes[NSFileHFSTypeCode], *creator = attributes[NSFileHFSCreatorCode];
    if (type || creator) {
        uint8_t info[32];
        finder_info(path, info);
        for (int i = 0; i < 4; i++) {
            if (type) info[i] = (uint8_t)(type.unsignedIntValue >> (24 - 8 * i));
            if (creator) info[4 + i] = (uint8_t)(creator.unsignedIntValue >> (24 - 8 * i));
        }
        static const uint8_t none[32];
        int failed = memcmp(info, none, 32) ? setxattr(p, "com.apple.FinderInfo", info, 32, 0, 0) : (removexattr(p, "com.apple.FinderInfo", 0), 0);
        if (failed) {
            BNSetPOSIXError(error, path, NO);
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
- (NSURL *)homeDirectoryForUser:(NSString *)name {
    NSString *home = NSHomeDirectoryForUser(name);
    return home.length ? [NSURL fileURLWithPath:home isDirectory:YES] : nil;
}
/* A program that is entitled to the group finds its directory made; any other
 * is told where it would be, as on a Mac. */
extern void *SecTaskCreateFromSelf(CFAllocatorRef);
extern CFTypeRef SecTaskCopyValueForEntitlement(void *, CFStringRef, CFErrorRef *);
- (NSURL *)containerURLForSecurityApplicationGroupIdentifier:(NSString *)group {
    if (!group.length) return nil;
    NSString *groups = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Group Containers"];
    NSURL *url = [[NSURL fileURLWithPath:groups isDirectory:YES] URLByAppendingPathComponent:group isDirectory:YES];
    void *me = SecTaskCreateFromSelf(NULL);
    id mine = (__bridge_transfer id)SecTaskCopyValueForEntitlement(me, CFSTR("com.apple.security.application-groups"), NULL);
    CFRelease(me);
    if ([mine isKindOfClass:[NSArray class]] && [mine containsObject:group])
        for (NSString *name in @[ @"Library/Application Support", @"Library/Caches", @"Library/Preferences" ])
            [self createDirectoryAtURL:[url URLByAppendingPathComponent:name isDirectory:YES] withIntermediateDirectories:YES attributes:nil error:NULL];
    return url;
}
- (BOOL)getRelationship:(NSURLRelationship *)relationship ofDirectoryAtURL:(NSURL *)directory toItemAtURL:(NSURL *)item error:(NSError **)error {
    char a[PATH_MAX], b[PATH_MAX];
    for (int i = 0; i < 2; i++) {
        NSURL *url = i ? item : directory;
        if (url.isFileURL && realpath(FS(url.path), i ? b : a)) continue;
        if (!url.isFileURL) errno = EINVAL;
        BNSetPOSIXError(error, url.path, YES);
        return NO;
    }
    size_t n = strcmp(a, "/") ? strlen(a) : 0;
    NSURLRelationship found = !strcmp(a, b) ? NSURLRelationshipSame : !strncmp(a, b, n) && b[n] == '/' ? NSURLRelationshipContains : NSURLRelationshipOther;
    if (relationship) *relationship = found;
    return YES;
}
/* With no domain given, any in which the item could be. */
- (BOOL)getRelationship:(NSURLRelationship *)relationship ofDirectory:(NSSearchPathDirectory)directory inDomain:(NSSearchPathDomainMask)domain
            toItemAtURL:(NSURL *)item error:(NSError **)error {
    if (![item checkResourceIsReachableAndReturnError:error]) return NO;
    NSURLRelationship found = NSURLRelationshipOther;
    for (NSURL *url in [self URLsForDirectory:directory inDomains:domain ?: NSUserDomainMask | NSLocalDomainMask | NSSystemDomainMask])
        if ([self getRelationship:&found ofDirectoryAtURL:url toItemAtURL:item error:NULL] && found != NSURLRelationshipOther) break;
    if (relationship) *relationship = found;
    return YES;
}

/* Nobody is signed in to iCloud here: there is no identity and no container,
 * no item is kept in it, and what needs one says that it is not available. */
- (id)ubiquityIdentityToken { return nil; }
- (NSURL *)URLForUbiquityContainerIdentifier:(NSString *)identifier { return nil; }
- (BOOL)isUbiquitousItemAtURL:(NSURL *)url { return NO; }
static BOOL no_cloud(NSURL *url, NSError **error) {
    if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSUbiquitousFileUnavailableError userInfo:url ? @{NSURLErrorKey : url} : nil];
    return NO;
}
- (BOOL)setUbiquitous:(BOOL)flag itemAtURL:(NSURL *)url destinationURL:(NSURL *)destination error:(NSError **)error { return no_cloud(url, error); }
- (BOOL)startDownloadingUbiquitousItemAtURL:(NSURL *)url error:(NSError **)error { return no_cloud(url, error); }
- (BOOL)evictUbiquitousItemAtURL:(NSURL *)url error:(NSError **)error { return no_cloud(url, error); }
- (NSURL *)URLForPublishingUbiquitousItemAtURL:(NSURL *)url expirationDate:(NSDate **)date error:(NSError **)error {
    no_cloud(url, error);
    return nil;
}
/* No file provider runs here, so an item has none of their services. */
- (void)getFileProviderServicesForItemAtURL:(NSURL *)url completionHandler:(void (^)(NSDictionary *, NSError *))handler {
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        NSError *error = nil;
        BOOL there = [url checkResourceIsReachableAndReturnError:&error];
        handler(there ? @{} : nil, error);
    });
}

/* Through DiskArbitration, which this program may not have loaded. */
static NSError *unmount_error(NSURL *url, int32_t status) {
    BOOL busy = (uint32_t)status == 0xF8DA0002 || status == (0xC000 | EBUSY);
    return [NSError errorWithDomain:NSCocoaErrorDomain code:busy ? NSFileManagerUnmountBusyError : NSFileManagerUnmountUnknownError userInfo:@{NSURLErrorKey : url}];
}
typedef void (^unmounted)(void *disk, int32_t status);
static int32_t (*dissenter_status)(void *);
static void disk_done(void *disk, void *dissenter, void *context) {
    unmounted next = (__bridge_transfer unmounted)context;
    next(disk, dissenter ? dissenter_status(dissenter) : 0);
}
- (void)unmountVolumeAtURL:(NSURL *)url options:(NSFileManagerUnmountOptions)options completionHandler:(void (^)(NSError *))handler {
    void *da = dlopen("/System/Library/Frameworks/DiskArbitration.framework/DiskArbitration", RTLD_LAZY);
    void *(*session_create)(CFAllocatorRef) = dlsym(da, "DASessionCreate");
    void (*set_queue)(void *, dispatch_queue_t) = dlsym(da, "DASessionSetDispatchQueue");
    void *(*disk_at)(CFAllocatorRef, void *, CFURLRef) = dlsym(da, "DADiskCreateFromVolumePath");
    void *(*whole_disk)(void *) = dlsym(da, "DADiskCopyWholeDisk");
    void (*unmount)(void *, uint32_t, void (*)(void *, void *, void *), void *) = dlsym(da, "DADiskUnmount");
    void (*eject)(void *, uint32_t, void (*)(void *, void *, void *), void *) = dlsym(da, "DADiskEject");
    dissenter_status = dlsym(da, "DADissenterGetStatus");
    void *session = session_create ? session_create(NULL) : NULL;
    void *disk = session && url.isFileURL ? disk_at(NULL, session, (__bridge CFURLRef)url) : NULL;
    if (!disk) {
        if (session) CFRelease(session);
        dispatch_async(dispatch_get_global_queue(0, 0), ^{ handler(unmount_error(url, 0)); });
        return;
    }
    set_queue(session, dispatch_get_global_queue(0, 0));
    BOOL all = (options & NSFileManagerUnmountAllPartitionsAndEjectDisk) != 0;
    void *whole = all ? whole_disk(disk) : NULL;
    if (whole) {
        CFRelease(disk);
        disk = whole;
    }
    void (^finish)(int32_t) = ^(int32_t status) {
        handler(status ? unmount_error(url, status) : nil);
        CFRelease(disk);
        CFRelease(session);
    };
    unmount(disk, all ? 1 /* the whole disk */ : 0, disk_done, (__bridge_retained void *)[^(void *d, int32_t status) {
        if (status || !all) finish(status);
        else eject(disk, 0, disk_done, (__bridge_retained void *)[^(void *e, int32_t ejected) { finish(ejected); } copy]);
    } copy]);
}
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
