/* NSFileWrapper: a file, directory or symbolic link as an object. What it holds
 * is read when it is first asked for, or at once if so asked. Writing makes the
 * whole of it beside its place and then moves it there. */
#import "FoundationInternal.h"
#include <errno.h>
#include <sys/stat.h>
#include <unistd.h>

enum kind { REGULAR, DIRECTORY, LINK };
static NSString *const kSerialVersion = @"BNFileWrapper";

@implementation NSFileWrapper {
    enum kind _kind;
    NSString *_filename, *_preferredFilename;
    NSDictionary<NSString *, id> *_attributes; /* nil until read or set */
    NSURL *_unread;                            /* where to read what is still unread */
    NSFileWrapperReadingOptions _options;
    NSData *_contents;
    NSURL *_destination;
    NSMutableDictionary<NSString *, NSFileWrapper *> *_children;
    NSHashTable<NSFileWrapper *> *_parents;
}
+ (BOOL)supportsSecureCoding { return YES; }

/* ---- making and reading ---- */
- (instancetype)initWithURL:(NSURL *)url options:(NSFileWrapperReadingOptions)options error:(NSError **)error {
    if (!(self = [super init])) return nil;
    return [self readFromURL:url options:options error:error] ? self : nil;
}
- (instancetype)initRegularFileWithContents:(NSData *)contents {
    if (!(self = [super init])) return nil;
    _kind = REGULAR;
    _contents = [contents copy] ?: [NSData data];
    return self;
}
- (instancetype)initSymbolicLinkWithDestinationURL:(NSURL *)url {
    if (!(self = [super init])) return nil;
    _kind = LINK;
    _destination = [url copy];
    return self;
}
- (instancetype)initDirectoryWithFileWrappers:(NSDictionary<NSString *, NSFileWrapper *> *)children {
    if (!(self = [super init])) return nil;
    _kind = DIRECTORY;
    _children = [NSMutableDictionary dictionary];
    for (NSString *name in children) {
        NSFileWrapper *child = children[name];
        if (!child.preferredFilename.length) child.preferredFilename = name;
        [self _bn_keep:child as:name];
    }
    return self;
}
- (instancetype)init { return [self initDirectoryWithFileWrappers:@{}]; }

- (void)_bn_keep:(NSFileWrapper *)child as:(NSString *)name {
    _children[name] = child;
    if (!child->_parents) child->_parents = [NSHashTable weakObjectsHashTable];
    [child->_parents addObject:self];
}
- (void)_bn_drop:(NSString *)name {
    NSFileWrapper *child = _children[name];
    [_children removeObjectForKey:name];
    if (![_children.allValues containsObject:child]) [child->_parents removeObject:self];
}
- (BOOL)readFromURL:(NSURL *)url options:(NSFileWrapperReadingOptions)options error:(NSError **)error {
    if (!url.isFileURL) {
        if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadUnsupportedSchemeError userInfo:url ? @{NSURLErrorKey : url} : nil];
        return NO;
    }
    NSDictionary *attributes = [[NSFileManager defaultManager] attributesOfItemAtPath:url.path error:error];
    if (!attributes) return NO;
    NSString *type = attributes[NSFileType];
    enum kind kind;
    if ([type isEqualToString:NSFileTypeRegular]) kind = REGULAR;
    else if ([type isEqualToString:NSFileTypeDirectory]) kind = DIRECTORY;
    else if ([type isEqualToString:NSFileTypeSymbolicLink]) kind = LINK;
    else { /* a device, a socket */
        if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadUnknownError userInfo:@{NSURLErrorKey : url, NSFilePathErrorKey : url.path}];
        return NO;
    }
    if (kind != DIRECTORY)
        for (NSString *name in _children.allKeys) [self _bn_drop:name];
    _kind = kind;
    _attributes = attributes;
    _filename = url.lastPathComponent;
    if (!_preferredFilename) _preferredFilename = _filename;
    _unread = url.absoluteURL;
    _options = options;
    _contents = nil;
    _destination = nil;
    return !(options & NSFileWrapperReadingImmediate) || [self _bn_readNow:error];
}
/* Children stay who they were; new files gain wrappers and those gone lose theirs. */
- (BOOL)_bn_readNow:(NSError **)error {
    if (!_unread) return YES;
    NSURL *url = _unread;
    if (_kind == REGULAR) {
        _contents = [NSData dataWithContentsOfURL:url options:0 error:error];
        if (!_contents) return NO;
    } else if (_kind == LINK) {
        NSString *to = [[NSFileManager defaultManager] destinationOfSymbolicLinkAtPath:url.path error:error];
        if (!to) return NO;
        _destination = [NSURL fileURLWithPath:to isDirectory:NO relativeToURL:[url URLByDeletingLastPathComponent]];
    } else {
        NSArray<NSString *> *names = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:url.path error:error];
        if (!names) return NO;
        NSMutableDictionary *known = [NSMutableDictionary dictionary], *found = [NSMutableDictionary dictionary];
        for (NSFileWrapper *child in _children.allValues)
            if (child.filename) known[child.filename] = child;
        for (NSString *name in names) {
            NSURL *at = [url URLByAppendingPathComponent:name isDirectory:NO];
            NSFileWrapper *child = known[name];
            if (child ? ![child matchesContentsOfURL:at] && ![child readFromURL:at options:_options error:error]
                      : !(child = [[[self class] alloc] initWithURL:at options:_options error:error])) return NO;
            found[name] = child;
        }
        for (NSString *name in _children.allKeys) [self _bn_drop:name];
        if (!_children) _children = [NSMutableDictionary dictionary];
        for (NSString *name in found) [self _bn_keep:found[name] as:name];
    }
    _unread = nil;
    return YES;
}
- (BOOL)matchesContentsOfURL:(NSURL *)url {
    NSDictionary *now = url.isFileURL ? [[NSFileManager defaultManager] attributesOfItemAtPath:url.path error:NULL] : nil;
    NSString *type = _kind == DIRECTORY ? NSFileTypeDirectory : _kind == LINK ? NSFileTypeSymbolicLink : NSFileTypeRegular;
    if (![now[NSFileType] isEqual:type]) return NO;
    if (_kind == REGULAR)
        return [_attributes[NSFileModificationDate] isEqual:now[NSFileModificationDate]] && [_attributes[NSFilePosixPermissions] isEqual:now[NSFilePosixPermissions]];
    if (_kind == LINK)
        return [[[NSFileManager defaultManager] destinationOfSymbolicLinkAtPath:url.path error:NULL] isEqualToString:self.symbolicLinkDestinationURL.relativePath];
    if (_unread) return NO; /* what it holds is not known yet */
    NSArray<NSString *> *names = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:url.path error:NULL];
    if (!names || names.count != _children.count) return NO;
    for (NSFileWrapper *child in _children.allValues)
        if (!child.filename || ![names containsObject:child.filename] ||
            ![child matchesContentsOfURL:[url URLByAppendingPathComponent:child.filename isDirectory:NO]]) return NO;
    return YES;
}

/* ---- what it is and holds ---- */
- (BOOL)isDirectory { return _kind == DIRECTORY; }
- (BOOL)isRegularFile { return _kind == REGULAR; }
- (BOOL)isSymbolicLink { return _kind == LINK; }
- (NSString *)filename { return _filename; }
- (void)setFilename:(NSString *)name { _filename = [name copy]; }
- (NSString *)preferredFilename { return _preferredFilename; }
- (void)setPreferredFilename:(NSString *)name {
    if (!name.length) BNRaise("NSInvalidArgumentException", "-[NSFileWrapper setPreferredFilename:]: an empty name");
    if ([name isEqualToString:_preferredFilename]) return;
    NSArray<NSFileWrapper *> *parents = _parents.allObjects;
    for (NSFileWrapper *parent in parents) [parent removeFileWrapper:self];
    _preferredFilename = [name copy];
    for (NSFileWrapper *parent in parents) [parent addFileWrapper:self];
}
/* A new one is open to all, as far as the user's own mask allows when it is written. */
- (NSDictionary *)fileAttributes {
    if (_attributes) return _attributes;
    return @{NSFileType : _kind == DIRECTORY ? NSFileTypeDirectory : _kind == LINK ? NSFileTypeSymbolicLink : NSFileTypeRegular,
             NSFilePosixPermissions : _kind == REGULAR ? @0666 : @0777};
}
- (void)setFileAttributes:(NSDictionary *)attributes { _attributes = [attributes copy]; }

#define NEED(what, kind) \
    if (_kind != kind) BNRaise("NSInternalInconsistencyException", "-[NSFileWrapper %s]: this file wrapper is not a " what, sel_getName(_cmd))
- (NSData *)regularFileContents {
    NEED("regular file", REGULAR);
    [self _bn_readNow:NULL];
    return _contents;
}
- (NSURL *)symbolicLinkDestinationURL {
    NEED("symbolic link", LINK);
    [self _bn_readNow:NULL];
    return _destination;
}
- (NSDictionary *)fileWrappers {
    NEED("directory", DIRECTORY);
    return [self _bn_readNow:NULL] ? [_children copy] : nil;
}
- (NSString *)keyForFileWrapper:(NSFileWrapper *)child {
    NEED("directory", DIRECTORY);
    [self _bn_readNow:NULL];
    for (NSString *name in _children)
        if (_children[name] == child) return name;
    return nil;
}
/* A name in use gets a number: "picture.png", "picture 2.png". Most Mac disks
 * take "A" and "a" for one name. */
- (NSString *)addFileWrapper:(NSFileWrapper *)child {
    NEED("directory", DIRECTORY);
    NSString *wanted = child.preferredFilename, *name = wanted;
    if (!wanted.length) BNRaise("NSInvalidArgumentException", "-[NSFileWrapper addFileWrapper:]: the child has no preferred filename");
    [self _bn_readNow:NULL];
    if (!_children) _children = [NSMutableDictionary dictionary];
    NSMutableSet *used = [NSMutableSet set];
    for (NSString *key in _children) [used addObject:key.lowercaseString];
    for (int i = 2; [used containsObject:name.lowercaseString]; i++) {
        NSString *extension = wanted.pathExtension;
        name = [NSString stringWithFormat:@"%@ %d", wanted.stringByDeletingPathExtension, i];
        if (extension.length) name = [name stringByAppendingPathExtension:extension];
    }
    [self _bn_keep:child as:name];
    return name;
}
- (NSString *)addRegularFileWithContents:(NSData *)data preferredFilename:(NSString *)name {
    NEED("directory", DIRECTORY);
    if (!name.length) BNRaise("NSInvalidArgumentException", "-[NSFileWrapper addRegularFileWithContents:preferredFilename:]: an empty name");
    NSFileWrapper *child = [[[self class] alloc] initRegularFileWithContents:data];
    child.preferredFilename = name;
    return [self addFileWrapper:child];
}
- (void)removeFileWrapper:(NSFileWrapper *)child {
    NEED("directory", DIRECTORY);
    [self _bn_readNow:NULL];
    for (NSString *name in _children.allKeys)
        if (_children[name] == child) [self _bn_drop:name];
}

/* ---- writing ---- */
/* An unchanged file is linked to where it was instead of written again. */
- (BOOL)_bn_unchangedAt:(NSURL *)original {
    return original && _kind == REGULAR && _attributes[NSFileSize] && [_attributes[NSFileSize] isEqual:@(_contents.length)] && [self matchesContentsOfURL:original];
}
- (BOOL)_bn_make:(NSString *)path original:(NSURL *)original error:(NSError **)error {
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![self _bn_readNow:error]) return NO;
    if (_kind == LINK) return [fm createSymbolicLinkAtPath:path withDestinationPath:_destination.relativePath error:error];
    if ([self _bn_unchangedAt:original] && link(original.path.fileSystemRepresentation, path.fileSystemRepresentation) == 0) return YES;
    if (_kind == REGULAR) {
        if (![_contents writeToFile:path options:0 error:error]) return NO;
    } else {
        if (![fm createDirectoryAtPath:path withIntermediateDirectories:NO attributes:nil error:error]) return NO;
        for (NSString *name in _children) {
            NSFileWrapper *child = _children[name];
            NSURL *was = child.filename ? [original URLByAppendingPathComponent:child.filename isDirectory:NO] : nil;
            if (![child _bn_make:[path stringByAppendingPathComponent:name] original:was error:error]) return NO;
        }
    }
    NSMutableDictionary *keep = [NSMutableDictionary dictionary];
    for (NSString *key in @[ NSFilePosixPermissions, NSFileModificationDate, NSFileCreationDate, NSFileExtensionHidden, NSFileHFSTypeCode, NSFileHFSCreatorCode ])
        if (_attributes[key]) keep[key] = _attributes[key];
    if (keep.count) [fm setAttributes:keep ofItemAtPath:path error:NULL];
    return YES;
}
- (void)_bn_nowNamed:(NSString *)name at:(NSURL *)url {
    _filename = [name copy];
    _attributes = [[NSFileManager defaultManager] attributesOfItemAtPath:url.path error:NULL] ?: _attributes;
    for (NSString *key in _children) [_children[key] _bn_nowNamed:key at:[url URLByAppendingPathComponent:key isDirectory:NO]];
}
- (BOOL)writeToURL:(NSURL *)url options:(NSFileWrapperWritingOptions)options originalContentsURL:(NSURL *)original error:(NSError **)error {
    if (!url.isFileURL) {
        if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteUnsupportedSchemeError userInfo:url ? @{NSURLErrorKey : url} : nil];
        return NO;
    }
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *path = url.path, *dir = path.stringByDeletingLastPathComponent;
    NSString *stem = [dir stringByAppendingPathComponent:[NSString stringWithFormat:@".%@.%@", path.lastPathComponent, [NSUUID UUID].UUIDString]];
    NSString *made = [stem stringByAppendingString:@".new"], *old = [stem stringByAppendingString:@".old"];
    if (![self _bn_make:made original:original error:error]) {
        [fm removeItemAtPath:made error:NULL];
        return NO;
    }
    BOOL moved = rename(path.fileSystemRepresentation, old.fileSystemRepresentation) == 0;
    if ((!moved && errno != ENOENT) || rename(made.fileSystemRepresentation, path.fileSystemRepresentation) != 0) {
        BNSetPOSIXError(error, path, NO);
        if (moved) rename(old.fileSystemRepresentation, path.fileSystemRepresentation);
        [fm removeItemAtPath:made error:NULL];
        return NO;
    }
    if (moved) [fm removeItemAtPath:old error:NULL];
    if (options & NSFileWrapperWritingWithNameUpdating) [self _bn_nowNamed:url.lastPathComponent at:url];
    return YES;
}

/* ---- as data ---- */
/* The Mac's own form of this is not documented: what is written here is read
 * here, and other data is refused. */
- (NSDictionary *)_bn_list {
    if (![self _bn_readNow:NULL]) return nil;
    NSMutableDictionary *list = [NSMutableDictionary dictionaryWithDictionary:@{@"kind" : @(_kind)}];
    if (_preferredFilename) list[@"preferred"] = _preferredFilename;
    if (_filename) list[@"name"] = _filename;
    if (_attributes[NSFilePosixPermissions]) list[@"mode"] = _attributes[NSFilePosixPermissions];
    if (_attributes[NSFileModificationDate]) list[@"modified"] = _attributes[NSFileModificationDate];
    if (_kind == REGULAR) list[@"contents"] = _contents;
    else if (_kind == LINK) list[@"destination"] = _destination.relativePath;
    else {
        NSMutableDictionary *children = [NSMutableDictionary dictionary];
        for (NSString *name in _children)
            if (!(children[name] = [_children[name] _bn_list])) return nil;
        list[@"children"] = children;
    }
    return list;
}
static id item(NSDictionary *list, NSString *key, Class class) { return [list[key] isKindOfClass:class] ? list[key] : nil; }
- (instancetype)_initWithBNList:(NSDictionary *)list {
    if (![list isKindOfClass:[NSDictionary class]]) return nil;
    NSNumber *kind = item(list, @"kind", [NSNumber class]), *mode = item(list, @"mode", [NSNumber class]);
    NSDate *modified = item(list, @"modified", [NSDate class]);
    id held = nil;
    if (!kind) return nil;
    if (kind.intValue == REGULAR) {
        if (!(held = item(list, @"contents", [NSData class]))) return nil;
        self = [self initRegularFileWithContents:held];
    } else if (kind.intValue == LINK) {
        if (!(held = item(list, @"destination", [NSString class]))) return nil;
        self = [self initSymbolicLinkWithDestinationURL:[NSURL fileURLWithPath:held isDirectory:NO]];
    } else if (kind.intValue == DIRECTORY) {
        NSDictionary *children = item(list, @"children", [NSDictionary class]);
        if (!children) return nil;
        NSMutableDictionary *made = [NSMutableDictionary dictionary];
        for (id name in children) {
            /* a name that leads out of the directory is no name */
            if (![name isKindOfClass:[NSString class]] || ![name length] || [name containsString:@"/"] || [name isEqual:@".."] || [name isEqual:@"."]) return nil;
            if (!(made[name] = [[[self class] alloc] _initWithBNList:children[name]])) return nil;
        }
        self = [self initDirectoryWithFileWrappers:made];
    } else {
        return nil;
    }
    if (!self) return nil;
    _preferredFilename = item(list, @"preferred", [NSString class]) ?: _preferredFilename;
    _filename = item(list, @"name", [NSString class]);
    if (mode || modified) {
        NSMutableDictionary *attributes = [self.fileAttributes mutableCopy];
        if (mode) attributes[NSFilePosixPermissions] = mode;
        if (modified) attributes[NSFileModificationDate] = modified;
        _attributes = attributes;
    }
    return self;
}
- (NSData *)serializedRepresentation {
    NSDictionary *list = [self _bn_list];
    return list ? [NSPropertyListSerialization dataWithPropertyList:@{kSerialVersion : list} format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL] : nil;
}
- (instancetype)initWithSerializedRepresentation:(NSData *)data {
    NSDictionary *list = data ? [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:NULL] : nil;
    return [self _initWithBNList:[list isKindOfClass:[NSDictionary class]] ? list[kSerialVersion] : nil];
}
- (void)encodeWithCoder:(NSCoder *)coder { [coder encodeObject:self.serializedRepresentation forKey:@"BNSerialized"]; }
- (instancetype)initWithCoder:(NSCoder *)coder {
    return [self initWithSerializedRepresentation:[coder decodeObjectOfClass:[NSData class] forKey:@"BNSerialized"]];
}
- (NSString *)description {
    static const char *const kinds[] = {"regular file", "directory", "symbolic link"};
    return [NSString stringWithFormat:@"<%@ %p: %s \"%@\">", [self class], self, kinds[_kind], _filename ?: _preferredFilename ?: @""];
}

/* ---- by path ---- */
- (id)initWithPath:(NSString *)path { return [self initWithURL:[NSURL fileURLWithPath:path] options:0 error:NULL]; }
- (id)initSymbolicLinkWithDestination:(NSString *)path { return [self initSymbolicLinkWithDestinationURL:[NSURL fileURLWithPath:path isDirectory:NO]]; }
- (BOOL)needsToBeUpdatedFromPath:(NSString *)path { return ![self matchesContentsOfURL:[NSURL fileURLWithPath:path]]; }
- (BOOL)updateFromPath:(NSString *)path { return [self readFromURL:[NSURL fileURLWithPath:path] options:NSFileWrapperReadingImmediate error:NULL]; }
- (BOOL)writeToFile:(NSString *)path atomically:(BOOL)atomically updateFilenames:(BOOL)update {
    return [self writeToURL:[NSURL fileURLWithPath:path] options:(atomically ? NSFileWrapperWritingAtomic : 0) | (update ? NSFileWrapperWritingWithNameUpdating : 0)
        originalContentsURL:nil error:NULL];
}
- (NSString *)addFileWithPath:(NSString *)path {
    NEED("directory", DIRECTORY);
    NSFileWrapper *child = [[[self class] alloc] initWithPath:path];
    return child ? [self addFileWrapper:child] : nil;
}
- (NSString *)addSymbolicLinkWithDestination:(NSString *)path preferredFilename:(NSString *)name {
    NEED("directory", DIRECTORY);
    NSFileWrapper *child = [[[self class] alloc] initSymbolicLinkWithDestination:path];
    child.preferredFilename = name;
    return [self addFileWrapper:child];
}
- (NSString *)symbolicLinkDestination { return self.symbolicLinkDestinationURL.relativePath; }
@end
