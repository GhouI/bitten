/* Bookmarks (an NSURL's file as data that outlives the program) and the
 * resource values that can be set. A bookmark here is "book", the file's
 * device and inode, and its path: it is stale once another file has taken
 * the path, and does not follow a file that is moved. */
#import "FoundationInternal.h"
#include <errno.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/time.h>

struct bookmark {
    char magic[8];
    uint64_t device, inode;
    char path[];
};
static const char kMagic[8] = "bookBN1";

static NSData *bookmark_of(NSURL *url, NSError **error) {
    struct stat st;
    NSString *path = url.path;
    if (!url.isFileURL || stat(path.fileSystemRepresentation, &st)) {
        if (!url.isFileURL) errno = EINVAL;
        BNSetPOSIXError(error, path, YES);
        return nil;
    }
    struct bookmark head = {.device = (uint64_t)st.st_dev, .inode = st.st_ino};
    memcpy(head.magic, kMagic, sizeof kMagic);
    NSMutableData *data = [NSMutableData dataWithBytes:&head length:sizeof head];
    [data appendData:[path dataUsingEncoding:NSUTF8StringEncoding]];
    return data;
}
static NSString *resolve(NSData *data, BOOL *stale, NSError **error) {
    const struct bookmark *b = data.bytes;
    if (data.length <= sizeof *b || memcmp(b->magic, kMagic, sizeof kMagic)) {
        if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadCorruptFileError userInfo:nil];
        return nil;
    }
    NSString *path = [[NSString alloc] initWithBytes:b->path length:data.length - sizeof *b encoding:NSUTF8StringEncoding];
    struct stat st;
    if (stat(path.fileSystemRepresentation, &st)) {
        BNSetPOSIXError(error, path, YES);
        return nil;
    }
    if (stale) *stale = (uint64_t)st.st_dev != b->device || st.st_ino != b->inode;
    return path;
}

@implementation NSURL (NSURLBookmarks)
- (NSData *)bookmarkDataWithOptions:(NSUInteger)options includingResourceValuesForKeys:(NSArray<NSString *> *)keys
                      relativeToURL:(NSURL *)relativeURL error:(NSError **)error {
    return bookmark_of(self, error);
}
- (instancetype)initByResolvingBookmarkData:(NSData *)data options:(NSUInteger)options relativeToURL:(NSURL *)relativeURL
                        bookmarkDataIsStale:(BOOL *)stale error:(NSError **)error {
    NSString *path = resolve(data, stale, error);
    return path ? [self initFileURLWithPath:path] : nil;
}
+ (instancetype)URLByResolvingBookmarkData:(NSData *)data options:(NSUInteger)options relativeToURL:(NSURL *)relativeURL
                       bookmarkDataIsStale:(BOOL *)stale error:(NSError **)error {
    return [[self alloc] initByResolvingBookmarkData:data options:options relativeToURL:relativeURL
                                 bookmarkDataIsStale:stale error:error];
}
/* An alias file is a symbolic link here, or a file that holds a bookmark. */
+ (NSData *)bookmarkDataWithContentsOfURL:(NSURL *)url error:(NSError **)error {
    struct stat st;
    if (url.isFileURL && !lstat(url.path.fileSystemRepresentation, &st) && S_ISLNK(st.st_mode))
        return bookmark_of(url.URLByResolvingSymlinksInPath, error);
    NSData *data = [NSData dataWithContentsOfURL:url options:0 error:error];
    return data && resolve(data, NULL, error) ? data : nil;
}
+ (BOOL)writeBookmarkData:(NSData *)data toURL:(NSURL *)url options:(NSUInteger)options error:(NSError **)error {
    return [data writeToURL:url options:NSDataWritingAtomic error:error];
}
+ (instancetype)URLByResolvingAliasFileAtURL:(NSURL *)url options:(NSUInteger)options error:(NSError **)error {
    NSData *data = [self bookmarkDataWithContentsOfURL:url error:NULL];
    return data ? [self URLByResolvingBookmarkData:data options:options relativeToURL:nil bookmarkDataIsStale:NULL error:error]
                : url;
}

/* Two dates have a place in a Linux file system. The other values (backup
 * exclusion, quarantine, hidden) are accepted and not recorded. */
- (BOOL)setResourceValue:(id)value forKey:(NSString *)key error:(NSError **)error {
    return [self setResourceValues:value ? @{key : value} : @{} error:error];
}
- (BOOL)setResourceValues:(NSDictionary<NSString *, id> *)values error:(NSError **)error {
    struct stat st;
    NSString *path = self.path;
    if (!self.isFileURL || stat(path.fileSystemRepresentation, &st)) {
        if (!self.isFileURL) errno = EINVAL;
        BNSetPOSIXError(error, path, NO);
        return NO;
    }
    NSDate *read = values[NSURLContentAccessDateKey], *written = values[NSURLContentModificationDateKey];
    if (!read && !written) return YES;
    struct timeval times[2] = {{st.st_atimespec.tv_sec, (int)(st.st_atimespec.tv_nsec / 1000)},
                               {st.st_mtimespec.tv_sec, (int)(st.st_mtimespec.tv_nsec / 1000)}};
    for (int i = 0; i < 2; i++) {
        NSDate *date = i ? written : read;
        if (!date) continue;
        double t = date.timeIntervalSince1970, whole = __builtin_floor(t);
        times[i].tv_sec = (time_t)whole;
        times[i].tv_usec = (int)((t - whole) * 1e6);
    }
    if (!utimes(path.fileSystemRepresentation, times)) return YES;
    BNSetPOSIXError(error, path, NO);
    return NO;
}
@end

/* ---- CoreFoundation's names for the same ---- */
static void hand_over(NSError *e, CFErrorRef *error) {
    if (error) *error = (__bridge_retained CFErrorRef)e;
}
CFDataRef CFURLCreateBookmarkData(CFAllocatorRef allocator, CFURLRef url, CFOptionFlags options, CFArrayRef keys,
                                  CFURLRef relative, CFErrorRef *error) {
    NSError *e = nil;
    NSData *data = bookmark_of((__bridge NSURL *)url, &e);
    hand_over(e, error);
    return (__bridge_retained CFDataRef)data;
}
CFDataRef CFURLCreateBookmarkDataFromFile(CFAllocatorRef allocator, CFURLRef file, CFErrorRef *error) {
    NSError *e = nil;
    NSData *data = [NSURL bookmarkDataWithContentsOfURL:(__bridge NSURL *)file error:&e];
    hand_over(data ? nil : e, error);
    return (__bridge_retained CFDataRef)data;
}
CFURLRef CFURLCreateByResolvingBookmarkData(CFAllocatorRef allocator, CFDataRef data, CFOptionFlags options,
                                            CFURLRef relative, CFArrayRef keys, Boolean *stale, CFErrorRef *error) {
    NSError *e = nil;
    BOOL changed = NO;
    NSURL *url = [NSURL URLByResolvingBookmarkData:(__bridge NSData *)data options:options relativeToURL:nil
                               bookmarkDataIsStale:&changed error:&e];
    if (stale) *stale = changed;
    hand_over(e, error);
    return (__bridge_retained CFURLRef)url;
}
Boolean CFURLSetResourcePropertyForKey(CFURLRef url, CFStringRef key, CFTypeRef value, CFErrorRef *error) {
    NSError *e = nil;
    BOOL ok = [(__bridge NSURL *)url setResourceValue:(__bridge id)value forKey:(__bridge NSString *)key error:&e];
    hand_over(e, error);
    return ok;
}
