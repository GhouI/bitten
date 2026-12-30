#import "UTTypeDeclarations.h"
#import "FoundationInternal.h"
#include <ctype.h>
#include <errno.h>
#include <limits.h>
#include <sys/param.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/xattr.h>
#include <unistd.h>

extern uint32_t dyld_get_program_sdk_version(void);

NSString *const NSURLFileScheme = @"file";

/* Components of a parsed URL (strong references: the pieces are fresh
 * substrings that nothing else keeps alive). */
@interface BNURLParts : NSObject {
  @public
    NSString *scheme, *host, *path, *query, *fragment, *user, *password;
    NSInteger port;
}
@end
@implementation BNURLParts
@end

static NSString *percent_decode(NSString *s) {
    const char *in = s.UTF8String;
    if (!in || !strchr(in, '%')) return s;
    size_t n = strlen(in), o = 0;
    char *out = malloc(n + 1);
    for (size_t i = 0; i < n; i++) {
        if (in[i] == '%' && i + 2 < n + 0 && in[i + 1] && in[i + 2]) {
            char hex[3] = {in[i + 1], in[i + 2], 0};
            char *end;
            long v = strtol(hex, &end, 16);
            if (end == hex + 2) {
                out[o++] = (char)v;
                i += 2;
                continue;
            }
        }
        out[o++] = in[i];
    }
    out[o] = 0;
    NSString *r = [NSString stringWithUTF8String:out];
    free(out);
    return r ?: s;
}

static NSString *percent_encode_path(NSString *path) {
    const unsigned char *in = (const unsigned char *)path.UTF8String;
    NSMutableString *out = [NSMutableString string];
    for (; in && *in; in++) {
        unsigned char c = *in;
        if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || strchr("-._~/!$&'()*+,;=:@", c))
            [out appendFormat:@"%c", c];
        else
            [out appendFormat:@"%%%02X", c];
    }
    return out;
}

/* Split an absolute URL string into its components. */
static BNURLParts *parse(NSString *url) {
    BNURLParts *p = [BNURLParts new];
    p->port = -1;
    NSString *rest = url;
    NSRange hash = [rest rangeOfString:@"#"];
    if (hash.location != NSNotFound) {
        p->fragment = [rest substringFromIndex:hash.location + 1];
        rest = [rest substringToIndex:hash.location];
    }
    NSRange q = [rest rangeOfString:@"?"];
    if (q.location != NSNotFound) {
        p->query = [rest substringFromIndex:q.location + 1];
        rest = [rest substringToIndex:q.location];
    }
    NSRange colon = [rest rangeOfString:@":"];
    NSRange slash = [rest rangeOfString:@"/"];
    if (colon.location != NSNotFound && colon.location > 0 && (slash.location == NSNotFound || colon.location < slash.location)) {
        p->scheme = [rest substringToIndex:colon.location]; /* as written, like Apple's */
        rest = [rest substringFromIndex:colon.location + 1];
    }
    if ([rest hasPrefix:@"//"]) {
        rest = [rest substringFromIndex:2];
        NSRange end = [rest rangeOfString:@"/"];
        NSString *authority = end.location == NSNotFound ? rest : [rest substringToIndex:end.location];
        rest = end.location == NSNotFound ? @"" : [rest substringFromIndex:end.location];
        NSRange at = [authority rangeOfString:@"@" options:NSBackwardsSearch];
        if (at.location != NSNotFound) {
            NSString *info = [authority substringToIndex:at.location];
            NSRange c = [info rangeOfString:@":"];
            p->user = c.location == NSNotFound ? info : [info substringToIndex:c.location];
            if (c.location != NSNotFound) p->password = [info substringFromIndex:c.location + 1];
            authority = [authority substringFromIndex:at.location + 1];
        }
        NSRange port = [authority rangeOfString:@":" options:NSBackwardsSearch];
        if (port.location != NSNotFound && ![authority hasSuffix:@"]"]) {
            p->port = [authority substringFromIndex:port.location + 1].integerValue;
            authority = [authority substringToIndex:port.location];
        }
        /* an IPv6 literal's host is the address without its brackets */
        if ([authority hasPrefix:@"["] && [authority hasSuffix:@"]"])
            authority = [authority substringWithRange:NSMakeRange(1, authority.length - 2)];
        if (authority.length) p->host = authority;
    }
    p->path = percent_decode(rest);
    return p;
}

/* RFC 3986, 5.2.4. A path with no root keeps the ".." it cannot resolve. */
static NSString *remove_dot_segments(NSString *path) {
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    NSArray<NSString *> *parts = [path componentsSeparatedByString:@"/"];
    BOOL rooted = [path hasPrefix:@"/"];
    for (NSUInteger i = 0; i < parts.count; i++) {
        NSString *p = parts[i];
        BOOL last = i + 1 == parts.count, up = [p isEqualToString:@".."];
        if (up && !rooted && (!out.count || [out.lastObject isEqualToString:@".."])) up = NO;
        if (up) {
            if (out.count > rooted) [out removeLastObject];
        } else if (![p isEqualToString:@"."]) {
            [out addObject:p];
            continue;
        }
        if (last) [out addObject:@""];
    }
    NSString *joined = [out componentsJoinedByString:@"/"];
    return rooted && ![joined hasPrefix:@"/"] ? [@"/" stringByAppendingString:joined] : joined;
}

static BOOL has_scheme(NSString *s) {
    NSUInteger n = s.length;
    for (NSUInteger i = 0; i < n; i++) {
        unichar c = [s characterAtIndex:i];
        if (c == ':') return i > 0;
        if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (i && ((c >= '0' && c <= '9') || c == '+' || c == '-' || c == '.')))) return NO;
    }
    return NO;
}

static NSURL *make(NSString *string, NSURL *base) {
    return (__bridge_transfer id)CFURLCreateWithString(NULL, (__bridge CFStringRef)string, (__bridge CFURLRef)base);
}

/* A URL's own string, which its base completes, cut before and after its path. */
struct pieces { NSString *head, *path, *tail; };
static struct pieces pieces_of(NSURL *url) {
    NSString *s = url.relativeString;
    NSUInteger from = has_scheme(s) ? NSMaxRange([s rangeOfString:@":"]) : 0;
    NSRange tail = [s rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"?#"]];
    NSUInteger end = tail.location == NSNotFound ? s.length : tail.location;
    if (end - from >= 2 && [[s substringWithRange:NSMakeRange(from, 2)] isEqualToString:@"//"]) {
        NSRange slash = [s rangeOfString:@"/" options:0 range:NSMakeRange(from + 2, end - from - 2)];
        from = slash.location == NSNotFound ? end : slash.location;
    }
    return (struct pieces){[s substringToIndex:from], [s substringWithRange:NSMakeRange(from, end - from)], [s substringFromIndex:end]};
}
static BOOL is_directory_path(NSURL *url) { return [pieces_of(url).path hasSuffix:@"/"]; }
/* In a path with neither scheme nor root before it, a ":" would end a scheme. */
static NSString *encoded(NSString *path, BOOL alone) {
    NSString *e = percent_encode_path(path);
    return alone ? [e stringByReplacingOccurrencesOfString:@":" withString:@"%3A"] : e;
}
static NSURL *with_encoded_path(NSURL *url, NSString *path) {
    struct pieces p = pieces_of(url);
    return make([NSString stringWithFormat:@"%@%@%@", p.head, path, p.tail], url.baseURL);
}
static NSURL *with_path(NSURL *url, NSString *path) {
    return with_encoded_path(url, encoded(path, !pieces_of(url).head.length && ![path hasPrefix:@"/"]));
}
static BOOL directory_at(NSString *path) {
    struct stat st;
    return path.length && stat(path.fileSystemRepresentation, &st) == 0 && S_ISDIR(st.st_mode);
}
/* A relative path is kept as it is, with the directory it starts from as the base. */
enum { LOOK = -1 }; /* the disk tells whether it is a directory */
static NSURL *file_url(NSString *path, int directory, NSURL *base) {
    BOOL rooted = [path hasPrefix:@"/"];
    if (rooted) base = nil;
    else if (!base) base = file_url([NSFileManager defaultManager].currentDirectoryPath ?: @"/", YES, nil);
    if (!path.length) path = @"./";
    if (directory == LOOK && ![path hasSuffix:@"/"])
        directory = directory_at(rooted ? path : base.isFileURL ? [base.path stringByAppendingPathComponent:path] : nil);
    NSString *s = encoded(path, !rooted);
    if (rooted) s = [@"file://" stringByAppendingString:s];
    if (directory && ![s hasSuffix:@"/"]) s = [s stringByAppendingString:@"/"];
    return make(s, base);
}
/* Programs built with macOS 14's SDK or later get characters no URL may hold
 * percent-encoded; for older ones they make the string invalid. */
static BOOL encodes_invalid(void) { return dyld_get_program_sdk_version() >= 0x000e0000; }
/* The string as a URL may hold it; nil when it is invalid. */
static NSString *checked(NSString *string, BOOL encode) {
    const char *u = string.UTF8String;
    NSMutableString *out = nil;
    for (const char *c = u; c && *c; c++) {
        unsigned char b = *c;
        if (!encode) {
            if (b <= ' ') return nil;
            continue;
        }
        BOOL invalid = b <= ' ' || b > '~' || strchr("\"<>\\^`{|}", b) || (b == '%' && !(isxdigit((unsigned char)c[1]) && isxdigit((unsigned char)c[2])));
        if (invalid && !out) out = [[NSMutableString alloc] initWithBytes:u length:c - u encoding:NSASCIIStringEncoding];
        if (out) [out appendFormat:invalid ? @"%%%02X" : @"%c", b];
    }
    return out ?: string;
}

@implementation NSURL (Foundation)
+ (instancetype)URLWithString:(NSString *)string relativeToURL:(NSURL *)base {
    return [[self alloc] initWithString:string relativeToURL:base];
}
- (instancetype)initWithString:(NSString *)string relativeToURL:(NSURL *)base {
    if (!base) return [self initWithString:string];
    NSString *s = checked(string, encodes_invalid());
    return s ? (id)make(s, base) : nil;
}
/* "https", "example.com", "/index.html"; "file", nil, "/tmp/a". */
- (instancetype)initWithScheme:(NSString *)scheme host:(NSString *)host path:(NSString *)path {
    return (id)make([NSString stringWithFormat:@"%@://%@%@", scheme, host ?: @"", percent_encode_path(path)], nil);
}
+ (NSURL *)URLWithDataRepresentation:(NSData *)data relativeToURL:(NSURL *)base {
    return [[self alloc] initWithDataRepresentation:data relativeToURL:base];
}
+ (NSURL *)absoluteURLWithDataRepresentation:(NSData *)data relativeToURL:(NSURL *)base {
    return [[self alloc] initAbsoluteURLWithDataRepresentation:data relativeToURL:base];
}
- (instancetype)initWithDataRepresentation:(NSData *)data relativeToURL:(NSURL *)base {
    NSString *s = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding];
    return s ? (id)make(s, base) : nil;
}
- (instancetype)initAbsoluteURLWithDataRepresentation:(NSData *)data relativeToURL:(NSURL *)base {
    return (id)[self initWithDataRepresentation:data relativeToURL:base].absoluteURL;
}
- (NSData *)dataRepresentation { return [self.relativeString dataUsingEncoding:NSUTF8StringEncoding]; }
+ (NSURL *)fileURLWithPath:(NSString *)path relativeToURL:(NSURL *)base {
    return [[self alloc] initFileURLWithPath:path relativeToURL:base];
}
+ (NSURL *)fileURLWithPath:(NSString *)path isDirectory:(BOOL)isDirectory relativeToURL:(NSURL *)base {
    return [[self alloc] initFileURLWithPath:path isDirectory:isDirectory relativeToURL:base];
}
- (instancetype)initFileURLWithPath:(NSString *)path relativeToURL:(NSURL *)base {
    if (!path) BNRaise("NSInvalidArgumentException", "-[NSURL initFileURLWithPath:relativeToURL:]: nil string parameter");
    return (id)file_url(path, LOOK, base);
}
- (instancetype)initFileURLWithPath:(NSString *)path isDirectory:(BOOL)isDirectory relativeToURL:(NSURL *)base {
    if (!path) BNRaise("NSInvalidArgumentException", "-[NSURL initFileURLWithPath:isDirectory:relativeToURL:]: nil string parameter");
    return (id)file_url(path, isDirectory, base);
}
- (instancetype)initFileURLWithPath:(NSString *)path isDirectory:(BOOL)isDirectory {
    if (!path) BNRaise("NSInvalidArgumentException", "-[NSURL initFileURLWithPath:isDirectory:]: nil string parameter");
    return (id)file_url(path, isDirectory, nil);
}
+ (instancetype)fileURLWithFileSystemRepresentation:(const char *)path isDirectory:(BOOL)isDir relativeToURL:(NSURL *)base {
    return [[self alloc] initFileURLWithFileSystemRepresentation:path isDirectory:isDir relativeToURL:base];
}
- (instancetype)initFileURLWithFileSystemRepresentation:(const char *)path isDirectory:(BOOL)isDir relativeToURL:(NSURL *)base {
    NSString *p = path ? [NSString stringWithUTF8String:path] : nil;
    return p ? (id)file_url(p, isDir, base) : nil;
}
- (const char *)fileSystemRepresentation {
    if (!self.isFileURL) return NULL;
    NSString *__autoreleasing path = self.path;
    return path.fileSystemRepresentation;
}
- (BOOL)getFileSystemRepresentation:(char *)buffer maxLength:(NSUInteger)max {
    NSString *path = self.isFileURL ? self.path : nil;
    const char *p = path.fileSystemRepresentation;
    if (!p || !buffer || strlen(p) + 1 > max) return NO;
    memcpy(buffer, p, strlen(p) + 1);
    return YES;
}
- (NSURL *)URLByAppendingPathComponent:(NSString *)component isDirectory:(BOOL)isDirectory {
    struct pieces p = pieces_of(self);
    BOOL joined = [p.path hasSuffix:@"/"] || [component hasPrefix:@"/"] || !(p.head.length || p.path.length);
    NSString *path = [NSString stringWithFormat:@"%@%@%@", p.path, joined ? @"" : @"/", encoded(component, !(p.head.length || p.path.length))];
    if (isDirectory && ![path hasSuffix:@"/"]) path = [path stringByAppendingString:@"/"];
    return with_encoded_path(self, path);
}
/* The disk tells whether a file URL now names a directory. */
- (NSURL *)URLByAppendingPathComponent:(NSString *)component {
    NSURL *url = [self URLByAppendingPathComponent:component isDirectory:NO];
    return url.isFileURL && !is_directory_path(url) && directory_at(url.path) ? [self URLByAppendingPathComponent:component isDirectory:YES] : url;
}
- (NSURL *)URLByAppendingPathExtension:(NSString *)extension {
    NSString *p = self.relativePath;
    if (!p.length || [p isEqualToString:@"/"]) return self;
    return with_path(self, [[p stringByAppendingPathExtension:extension] stringByAppendingString:is_directory_path(self) ? @"/" : @""]);
}
- (NSURL *)URLByDeletingPathExtension {
    NSString *p = self.relativePath;
    if (!p.length || !p.pathExtension.length) return self;
    return with_path(self, [p.stringByDeletingPathExtension stringByAppendingString:is_directory_path(self) ? @"/" : @""]);
}
- (NSURL *)standardizedURL {
    struct pieces p = pieces_of(self);
    if (has_scheme(p.head) && ![p.head containsString:@"//"] && ![p.path hasPrefix:@"/"]) return nil; /* mailto:somebody */
    return with_encoded_path(self, remove_dot_segments(p.path));
}
- (NSURL *)URLByStandardizingPath {
    if (!self.isFileURL) return self;
    NSString *dir = [self.absoluteString hasSuffix:@"/"] && self.path.length > 1 ? @"/" : @"";
    return with_path(self.absoluteURL, [self.path.stringByStandardizingPath stringByAppendingString:dir]);
}
- (NSURL *)URLByResolvingSymlinksInPath {
    if (!self.isFileURL) return self;
    char resolved[MAXPATHLEN];
    if (!realpath(self.path.fileSystemRepresentation, resolved)) return self.URLByStandardizingPath;
    NSString *p = [NSString stringWithUTF8String:resolved];
    if ([p hasPrefix:@"/private/"] && ![self.path hasPrefix:@"/private/"]) p = [p substringFromIndex:8];
    NSString *dir = [self.absoluteString hasSuffix:@"/"] && p.length > 1 ? @"/" : @"";
    return with_path(self.absoluteURL, [p stringByAppendingString:dir]);
}
+ (instancetype)URLWithString:(NSString *)string { return [[self alloc] initWithString:string]; }
+ (instancetype)URLWithString:(NSString *)string encodingInvalidCharacters:(BOOL)encode {
    return [[self alloc] initWithString:string encodingInvalidCharacters:encode];
}
+ (instancetype)fileURLWithPath:(NSString *)path { return [[self alloc] initFileURLWithPath:path]; }
+ (instancetype)fileURLWithPath:(NSString *)path isDirectory:(BOOL)isDirectory {
    return [[self alloc] initFileURLWithPath:path isDirectory:isDirectory];
}
- (instancetype)initWithString:(NSString *)string { return [self initWithString:string encodingInvalidCharacters:encodes_invalid()]; }
- (instancetype)initWithString:(NSString *)string encodingInvalidCharacters:(BOOL)encode {
    NSString *s = string.length ? checked(string, encode) : nil;
    return s ? (id)make(s, nil) : nil;
}
- (instancetype)initFileURLWithPath:(NSString *)path {
    if (!path) BNRaise("NSInvalidArgumentException", "-[NSURL initFileURLWithPath:]: nil string parameter");
    return (id)file_url(path, LOOK, nil);
}
- (NSURL *)baseURL { return (__bridge NSURL *)CFURLGetBaseURL((__bridge CFURLRef)self); }
- (NSURL *)absoluteURL { return self.baseURL ? (__bridge_transfer NSURL *)CFURLCopyAbsoluteURL((__bridge CFURLRef)self) : self; }
- (NSString *)absoluteString { return self.absoluteURL.relativeString; }
- (NSString *)relativeString { return (__bridge NSString *)CFURLGetString((__bridge CFURLRef)self); }
/* Everything after the scheme; only the path of a URL that names no host. */
- (NSString *)resourceSpecifier {
    NSString *s = self.relativeString;
    if (!has_scheme(s)) return s;
    s = [s substringFromIndex:NSMaxRange([s rangeOfString:@":"])];
    return [s hasPrefix:@"///"] ? [s substringFromIndex:2] : s;
}
/* Always nil since macOS 10.15: ";..." belongs to the path. */
- (NSString *)parameterString { return nil; }
- (NSString *)scheme { return parse(self.absoluteString)->scheme; }
- (NSString *)host { return parse(self.absoluteString)->host; }
- (NSNumber *)port { BNURLParts *p = parse(self.absoluteString); return p->port >= 0 ? @(p->port) : nil; }
- (NSString *)query { return parse(self.relativeString)->query; }
- (NSString *)fragment { return parse(self.relativeString)->fragment; }
static NSString *path_in(NSString *string) {
    NSString *path = parse(string)->path;
    while (path.length > 1 && [path hasSuffix:@"/"]) path = [path substringToIndex:path.length - 1];
    return path;
}
- (NSString *)path { return path_in(self.absoluteString); }
- (NSString *)relativePath { return path_in(self.relativeString); }
- (NSString *)user { NSString *u = parse(self.absoluteString)->user; return u ? percent_decode(u) : nil; }
- (NSString *)password { return parse(self.absoluteString)->password; }
- (BOOL)isFileURL { return [self.scheme caseInsensitiveCompare:@"file"] == NSOrderedSame; }
- (BOOL)checkResourceIsReachableAndReturnError:(NSError **)error {
    if (self.isFileURL && access(self.path.fileSystemRepresentation, F_OK) == 0) return YES;
    if (error) {
        NSInteger code = self.isFileURL ? NSFileReadNoSuchFileError : NSFileReadUnsupportedSchemeError;
        *error = [NSError errorWithDomain:NSCocoaErrorDomain code:code
                                 userInfo:@{NSURLErrorKey : self, NSFilePathErrorKey : self.path ?: @""}];
    }
    return NO;
}
/* Bookmarks: the file's absolute URL; resolving it needs the file to exist. */
static NSString *const kBookmarkPrefix = @"bitten-bookmark:";
- (NSData *)bookmarkDataWithOptions:(NSURLBookmarkCreationOptions)options includingResourceValuesForKeys:(NSArray *)keys
                      relativeToURL:(NSURL *)relativeURL error:(NSError **)error {
    if (![self checkResourceIsReachableAndReturnError:error]) return nil;
    return [[kBookmarkPrefix stringByAppendingString:self.absoluteString] dataUsingEncoding:NSUTF8StringEncoding];
}
- (instancetype)initByResolvingBookmarkData:(NSData *)data options:(NSURLBookmarkResolutionOptions)options relativeToURL:(NSURL *)relativeURL
                        bookmarkDataIsStale:(BOOL *)isStale error:(NSError **)error {
    NSString *s = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
    if (isStale) *isStale = NO;
    if (![s hasPrefix:kBookmarkPrefix]) {
        if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadNoSuchFileError userInfo:nil];
        return nil;
    }
    self = [self initWithString:[s substringFromIndex:kBookmarkPrefix.length]];
    return self && [self checkResourceIsReachableAndReturnError:error] ? self : nil;
}
+ (instancetype)URLByResolvingBookmarkData:(NSData *)data options:(NSURLBookmarkResolutionOptions)options relativeToURL:(NSURL *)relativeURL
                       bookmarkDataIsStale:(BOOL *)isStale error:(NSError **)error {
    return [[self alloc] initByResolvingBookmarkData:data options:options relativeToURL:relativeURL
                                 bookmarkDataIsStale:isStale error:error];
}
/* A bookmark holds where its file is and no values of it, so they are read there. */
+ (NSDictionary<NSString *, id> *)resourceValuesForKeys:(NSArray<NSString *> *)keys fromBookmarkData:(NSData *)data {
    NSURL *url = [self URLByResolvingBookmarkData:data options:NSURLBookmarkResolutionWithoutUI relativeToURL:nil bookmarkDataIsStale:NULL error:NULL];
    return [url resourceValuesForKeys:keys error:NULL];
}
/* Bookmark files hold a bookmark's data. Finder's own are unknown here, and a
 * symbolic link counts as one. */
+ (BOOL)writeBookmarkData:(NSData *)data toURL:(NSURL *)url options:(NSUInteger)options error:(NSError **)error {
    return [data writeToURL:url options:NSDataWritingAtomic error:error];
}
+ (NSData *)bookmarkDataWithContentsOfURL:(NSURL *)url error:(NSError **)error {
    if (![url checkResourceIsReachableAndReturnError:error]) return nil;
    struct stat st;
    if (lstat(url.path.fileSystemRepresentation, &st) == 0 && S_ISLNK(st.st_mode))
        return [url.URLByResolvingSymlinksInPath bookmarkDataWithOptions:0 includingResourceValuesForKeys:nil
                                                           relativeToURL:nil error:error];
    NSData *data = S_ISREG(st.st_mode) && st.st_size < 65536 ? [NSData dataWithContentsOfURL:url options:0 error:NULL] : nil;
    NSData *prefix = [kBookmarkPrefix dataUsingEncoding:NSUTF8StringEncoding];
    if (data.length > prefix.length && !memcmp(data.bytes, prefix.bytes, prefix.length)) return data;
    if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadCorruptFileError userInfo:@{NSURLErrorKey : url}];
    return nil;
}
+ (instancetype)URLByResolvingAliasFileAtURL:(NSURL *)url options:(NSURLBookmarkResolutionOptions)options error:(NSError **)error {
    if (![url checkResourceIsReachableAndReturnError:error]) return nil;
    url = url.URLByResolvingSymlinksInPath;
    NSData *data = [self bookmarkDataWithContentsOfURL:url error:NULL];
    return data ? [self URLByResolvingBookmarkData:data options:options relativeToURL:nil bookmarkDataIsStale:NULL error:error] : url;
}
- (BOOL)startAccessingSecurityScopedResource { return YES; }
- (void)stopAccessingSecurityScopedResource {}
- (BOOL)checkPromisedItemIsReachableAndReturnError:(NSError **)error {
    return [self checkResourceIsReachableAndReturnError:error];
}
- (NSString *)lastPathComponent { return self.path.lastPathComponent; }
- (NSString *)pathExtension { return self.path.pathExtension; }
- (NSArray<NSString *> *)pathComponents { return self.path.pathComponents; }
- (NSURL *)URLByDeletingLastPathComponent {
    struct pieces p = pieces_of(self);
    NSString *path = p.path;
    while ([path hasSuffix:@"/"] || [path isEqualToString:@"."] || [path hasSuffix:@"/."]) path = [path substringToIndex:path.length - 1];
    if (!path.length && (p.head.length || [p.path hasPrefix:@"/"])) return self; /* at the root */
    NSRange slash = [path rangeOfString:@"/" options:NSBackwardsSearch];
    NSString *last = slash.location == NSNotFound ? path : [path substringFromIndex:slash.location + 1];
    if (!path.length) path = @"../";
    else if ([last isEqualToString:@".."]) path = [path stringByAppendingString:@"/../"];
    else path = slash.location == NSNotFound ? @"./" : [path substringToIndex:slash.location + 1];
    return make([p.head stringByAppendingString:path], self.baseURL);
}
- (id)copyWithZone:(NSZone *)zone { return self; }
- (NSString *)description {
    return self.baseURL ? [NSString stringWithFormat:@"%@ -- %@", self.relativeString, self.baseURL] : self.relativeString;
}
+ (NSURL *)fileURLWithPathComponents:(NSArray<NSString *> *)parts {
    return parts.count ? [NSURL fileURLWithPath:[NSString pathWithComponents:parts]] : nil;
}
- (BOOL)hasDirectoryPath { return CFURLHasDirectoryPath((__bridge CFURLRef)self); }
/* File-reference URLs (file:///.file/id=...) are never made here. */
- (BOOL)isFileReferenceURL { return NO; }
- (NSURL *)filePathURL { return self.isFileURL ? self : nil; }
- (NSURL *)fileReferenceURL { return self.isFileURL && [self checkResourceIsReachableAndReturnError:NULL] ? self : nil; }
@end


/* ---- CoreFoundation's names for bookmarks and settable values ---- */
static void hand_over(NSError *e, CFErrorRef *error) {
    if (error) *error = (__bridge_retained CFErrorRef)e;
}
CFDataRef CFURLCreateBookmarkData(CFAllocatorRef allocator, CFURLRef url, CFOptionFlags options, CFArrayRef keys,
                                  CFURLRef relative, CFErrorRef *error) {
    NSError *e = nil;
    NSData *data = [(__bridge NSURL *)url bookmarkDataWithOptions:options includingResourceValuesForKeys:(__bridge NSArray *)keys
                                                    relativeToURL:(__bridge NSURL *)relative error:&e];
    hand_over(e, error);
    return (__bridge_retained CFDataRef)data;
}
CFDataRef CFURLCreateBookmarkDataFromFile(CFAllocatorRef allocator, CFURLRef file, CFErrorRef *error) {
    NSError *e = nil;
    NSData *data = [NSURL bookmarkDataWithContentsOfURL:(__bridge NSURL *)file error:&e];
    hand_over(e, error);
    return (__bridge_retained CFDataRef)data;
}
CFURLRef CFURLCreateByResolvingBookmarkData(CFAllocatorRef allocator, CFDataRef data, CFOptionFlags options,
                                            CFURLRef relative, CFArrayRef keys, Boolean *stale, CFErrorRef *error) {
    NSError *e = nil;
    BOOL changed = NO;
    NSURL *url = [NSURL URLByResolvingBookmarkData:(__bridge NSData *)data options:options relativeToURL:(__bridge NSURL *)relative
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
