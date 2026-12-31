/* A file's metadata as Spotlight tells it, MDItemRef and NSMetadataItem being
 * one object. There is no index here: what the file system knows is answered
 * from it, what a bundle says from its Info.plist, and what was written about
 * a file (where it was downloaded from, say) from the file's own extended
 * attributes, where macOS keeps that too. What only an importer finds inside a
 * file is not known, as on a volume without an index. */
#import "FoundationInternal.h"
#include <sys/stat.h>

ssize_t getxattr(const char *, const char *, void *, size_t, uint32_t, int), listxattr(const char *, char *, size_t, int);
int setxattr(const char *, const char *, const void *, size_t, uint32_t, int), removexattr(const char *, const char *, int);

#define NAMES(X) \
    X(AttributeChangeDate) X(Audiences) X(Authors) X(AuthorAddresses) X(AuthorEmailAddresses) X(City) X(Comment) X(ContactKeywords) \
    X(ContentCreationDate) X(ContentModificationDate) X(ContentType) X(ContentTypeTree) X(Contributors) X(Copyright) X(Country) X(Coverage) \
    X(Creator) X(DateAdded) X(Description) X(DueDate) X(DurationSeconds) X(EmailAddresses) X(EncodingApplications) X(FinderComment) X(Fonts) \
    X(Headline) X(Identifier) X(InstantMessageAddresses) X(Instructions) X(Keywords) X(Kind) X(Languages) X(LastUsedDate) X(NumberOfPages) \
    X(Organizations) X(PageHeight) X(PageWidth) X(PhoneNumbers) X(Projects) X(Publishers) X(Recipients) X(RecipientAddresses) \
    X(RecipientEmailAddresses) X(Rights) X(SecurityMethod) X(StarRating) X(StateOrProvince) X(Subject) X(TextContent) X(Theme) X(Title) \
    X(URL) X(Version) X(WhereFroms) X(CFBundleIdentifier) X(UserTags) \
    X(DisplayName) X(FSContentChangeDate) X(FSCreationDate) X(FSInvisible) X(FSIsExtensionHidden) X(FSLabel) X(FSName) X(FSNodeCount) \
    X(FSOwnerGroupID) X(FSOwnerUserID) X(FSSize) X(Path) X(FSHasCustomIcon) X(FSIsStationery) X(FSExists) X(FSIsReadable) X(FSIsWriteable) \
    X(FSCreatorCode) X(FSTypeCode) X(SupportFileType) X(PixelHeight) X(PixelWidth) X(PixelCount) X(ColorSpace) X(BitsPerSample) \
    X(Orientation) X(ResolutionHeightDPI) X(ResolutionWidthDPI) X(AcquisitionMake) X(AcquisitionModel) X(Codecs) X(MediaTypes) \
    X(TotalBitRate) X(AudioBitRate) X(VideoBitRate) X(Album) X(AudioChannelCount) X(AudioSampleRate) X(AudioTrackNumber) X(Composer) \
    X(MusicalGenre) X(RecordingDate) X(RecordingYear)
#define NAME(n) NSString *const kMDItem##n = @"kMDItem" #n;
NAMES(NAME)
#undef NAME

static NSString *const written = @"com.apple.metadata:";

@interface NSMetadataItem ()
- (NSString *)_bn_path;
- (BOOL)_bn_write:(id)value for:(NSString *)name;
@end

@implementation NSMetadataItem {
    NSString *_path;
}
- (instancetype)initWithURL:(NSURL *)url {
    self = [super init];
    _path = [url.path copy];
    struct stat st;
    return _path && !lstat(_path.fileSystemRepresentation, &st) ? self : nil;
}
- (NSString *)_bn_path { return _path; }
- (BOOL)isEqual:(id)other { return [other isKindOfClass:[NSMetadataItem class]] && [_path isEqual:[other _bn_path]]; }
- (NSUInteger)hash { return _path.hash; }

static id written_value(const char *path, const char *name) {
    ssize_t length = getxattr(path, name, NULL, 0, 0, 0);
    if (length <= 0) return nil;
    NSMutableData *data = [NSMutableData dataWithLength:(NSUInteger)length];
    if (getxattr(path, name, data.mutableBytes, data.length, 0, 0) != length) return nil;
    return [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:NULL];
}
/* the Finder's tags are kept under a name of their own */
static NSString *written_name(NSString *name) { return [written stringByAppendingString:[name isEqual:kMDItemUserTags] ? @"_kMDItemUserTags" : name]; }
- (NSDictionary *)_bn_written {
    NSMutableDictionary *found = [NSMutableDictionary dictionary];
    const char *path = _path.fileSystemRepresentation;
    ssize_t size = listxattr(path, NULL, 0, 0);
    NSMutableData *names = [NSMutableData dataWithLength:size > 0 ? (NSUInteger)size : 0];
    if (size > 0) size = listxattr(path, names.mutableBytes, names.length, 0);
    for (const char *n = names.bytes, *end = n + (size > 0 ? size : 0); n < end; n += strlen(n) + 1) {
        NSString *name = @(n);
        if (![name hasPrefix:written]) continue;
        id value = written_value(path, n);
        name = [name substringFromIndex:written.length];
        if (value) found[[name isEqual:@"_kMDItemUserTags"] ? kMDItemUserTags : name] = value;
    }
    return found;
}
- (BOOL)_bn_write:(id)value for:(NSString *)name {
    const char *path = _path.fileSystemRepresentation;
    NSString *key = written_name(name);
    if (!value) return !removexattr(path, key.UTF8String, 0);
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:value format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
    return data && !setxattr(path, key.UTF8String, data.bytes, data.length, 0, 0);
}
/* What the file system tells of a file, by the resource value that has it. */
static NSDictionary<NSString *, NSURLResourceKey> *resources(void) {
    static NSDictionary *all;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        all = @{kMDItemDisplayName : NSURLLocalizedNameKey, kMDItemFSCreationDate : NSURLCreationDateKey, kMDItemContentCreationDate : NSURLCreationDateKey,
                kMDItemFSContentChangeDate : NSURLContentModificationDateKey, kMDItemContentModificationDate : NSURLContentModificationDateKey,
                kMDItemAttributeChangeDate : NSURLAttributeModificationDateKey, kMDItemDateAdded : NSURLAddedToDirectoryDateKey,
                kMDItemLastUsedDate : NSURLContentAccessDateKey, kMDItemFSInvisible : NSURLIsHiddenKey,
                kMDItemFSIsExtensionHidden : NSURLHasHiddenExtensionKey, kMDItemFSLabel : NSURLLabelNumberKey, kMDItemFSSize : NSURLFileSizeKey,
                kMDItemKind : NSURLLocalizedTypeDescriptionKey, kMDItemContentType : NSURLTypeIdentifierKey};
    });
    return all;
}
extern CFDictionaryRef UTTypeCopyDeclaration(CFStringRef type);
static void add_type(NSMutableOrderedSet *tree, NSString *type) {
    if (!type || [tree containsObject:type]) return;
    [tree addObject:type];
    id parents = ((__bridge_transfer NSDictionary *)UTTypeCopyDeclaration((__bridge CFStringRef)type))[@"UTTypeConformsTo"];
    for (NSString *parent in [parents isKindOfClass:[NSString class]] ? @[ parents ] : parents) add_type(tree, parent);
}
/* One attribute, without reading the others: a query asks this of every file. */
- (id)_bn_value:(NSString *)name {
    if ([name isEqual:kMDItemPath]) return _path;
    if ([name isEqual:kMDItemFSName]) return _path.lastPathComponent;
    if ([name isEqual:NSMetadataItemURLKey]) return [NSURL fileURLWithPath:_path];
    id value = nil;
    NSURLResourceKey resource = resources()[name];
    if (resource) {
        [[NSURL fileURLWithPath:_path] getResourceValue:&value forKey:resource error:NULL];
        return value;
    }
    if ([name isEqual:kMDItemContentTypeTree]) {
        NSMutableOrderedSet *tree = [NSMutableOrderedSet orderedSet];
        add_type(tree, [self _bn_value:kMDItemContentType]);
        return tree.count ? tree.array : nil;
    }
    struct stat st;
    BOOL bundle = [name isEqual:kMDItemCFBundleIdentifier] || [name isEqual:kMDItemVersion];
    if ((bundle && !_path.pathExtension.length) || lstat(_path.fileSystemRepresentation, &st)) return nil;
    if ([name isEqual:kMDItemFSOwnerUserID]) return @(st.st_uid);
    if ([name isEqual:kMDItemFSOwnerGroupID]) return @(st.st_gid);
    if (!S_ISDIR(st.st_mode)) return nil;
    if ([name isEqual:kMDItemFSNodeCount]) return @([[NSFileManager defaultManager] contentsOfDirectoryAtPath:_path error:NULL].count);
    return bundle ? [[NSBundle bundleWithPath:_path] objectForInfoDictionaryKey:[name isEqual:kMDItemVersion] ? @"CFBundleShortVersionString" : @"CFBundleIdentifier"] : nil;
}
- (NSDictionary *)_bn_known {
    NSMutableDictionary *all = [NSMutableDictionary dictionary];
    for (NSString *name in [resources().allKeys arrayByAddingObjectsFromArray:@[
             kMDItemPath, kMDItemFSName, kMDItemContentTypeTree, kMDItemFSOwnerUserID, kMDItemFSOwnerGroupID, kMDItemFSNodeCount,
             kMDItemCFBundleIdentifier, kMDItemVersion
         ]])
        all[name] = [self _bn_value:name];
    [all addEntriesFromDictionary:[self _bn_written]];
    return all;
}
- (id)valueForAttribute:(NSString *)key {
    return key ? written_value(_path.fileSystemRepresentation, written_name(key).UTF8String) ?: [self _bn_value:key] : nil;
}
/* what a query's predicate and sort descriptors ask with */
- (id)valueForKey:(NSString *)key { return [self valueForAttribute:key]; }
- (NSDictionary<NSString *, id> *)valuesForAttributes:(NSArray<NSString *> *)keys {
    NSDictionary *all = [self _bn_known];
    NSMutableDictionary *some = [NSMutableDictionary dictionary];
    for (NSString *key in keys)
        some[key] = all[key] ?: [self _bn_value:key];
    return some;
}
- (NSArray<NSString *> *)attributes { return [self _bn_known].allKeys; }
@end

/* ---- MDItem ---- */

#define KEEP(object) ((__bridge_retained CFTypeRef)(object))
#define ITEM(item) ((__bridge NSMetadataItem *)(item))
CFTypeRef MDItemCreateWithURL(CFAllocatorRef allocator, CFURLRef url) {
    return url ? KEEP([[NSMetadataItem alloc] initWithURL:(__bridge NSURL *)url]) : NULL;
}
CFTypeRef MDItemCreate(CFAllocatorRef allocator, CFStringRef path) {
    return path ? KEEP([[NSMetadataItem alloc] initWithURL:[NSURL fileURLWithPath:(__bridge NSString *)path]]) : NULL;
}
CFArrayRef MDItemsCreateWithURLs(CFAllocatorRef allocator, CFArrayRef urls) {
    NSMutableArray *items = [NSMutableArray array];
    for (NSURL *url in (__bridge NSArray *)urls) [items addObject:[[NSMetadataItem alloc] initWithURL:url] ?: [NSNull null]];
    return urls ? KEEP(items) : NULL;
}
CFTypeRef MDItemCopyAttribute(CFTypeRef item, CFStringRef name) {
    return item ? KEEP([ITEM(item) valueForAttribute:(__bridge NSString *)name]) : NULL;
}
CFDictionaryRef MDItemCopyAttributes(CFTypeRef item, CFArrayRef names) {
    return item && names ? KEEP([ITEM(item) valuesForAttributes:(__bridge NSArray *)names]) : NULL;
}
CFArrayRef MDItemsCopyAttributes(CFArrayRef items, CFArrayRef names) {
    NSMutableArray *rows = [NSMutableArray array];
    for (NSMetadataItem *item in (__bridge NSArray *)items) {
        NSMutableArray *row = [NSMutableArray array];
        NSDictionary *values = [item isKindOfClass:[NSMetadataItem class]] ? [item valuesForAttributes:(__bridge NSArray *)names] : nil;
        for (NSString *name in (__bridge NSArray *)names) [row addObject:values[name] ?: [NSNull null]];
        [rows addObject:row];
    }
    return items && names ? KEEP(rows) : NULL;
}
CFDictionaryRef MDItemCopyAttributeList(CFTypeRef item, ...) {
    NSMutableArray *names = [NSMutableArray array];
    va_list list;
    va_start(list, item);
    for (CFStringRef name; (name = va_arg(list, CFStringRef));) [names addObject:(__bridge NSString *)name];
    va_end(list);
    return MDItemCopyAttributes(item, (__bridge CFArrayRef)names);
}
CFArrayRef MDItemCopyAttributeNames(CFTypeRef item) { return item ? KEEP(ITEM(item).attributes) : NULL; }
/* Not in Apple's headers; browsers look it up to say where a download is from. */
Boolean MDItemSetAttribute(CFTypeRef item, CFStringRef name, CFTypeRef value) {
    return item && name && [ITEM(item) _bn_write:(__bridge id)value for:(__bridge NSString *)name];
}
