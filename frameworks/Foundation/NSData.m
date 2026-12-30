#import "FoundationInternal.h"
#include <dispatch/dispatch.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <sys/mman.h>
#include <sys/stat.h>

static inline CFDataRef CFDT(NSData *d) { return (__bridge CFDataRef)d; }
static inline CFMutableDataRef CFMDT(NSData *d) { return (__bridge CFMutableDataRef)d; }

/* A dispatch data object is an NSData too. Its class keeps the methods of
 * dispatch objects (their retain and release) and takes the others from here. */
const void *bitten_dispatch_data_bytes(dispatch_data_t data);
static NSUInteger dispatch_length(id self, SEL _cmd) { return dispatch_data_get_size((__bridge dispatch_data_t)self); }
static const void *dispatch_bytes(id self, SEL _cmd) { return bitten_dispatch_data_bytes((__bridge dispatch_data_t)self); }
static id same(id self, SEL _cmd, NSZone *zone) { return self; }
__attribute__((constructor)) static void bridge_dispatch_data(void) {
    Class c = objc_getClass("OS_dispatch_data"), data = objc_getClass("NSData"), root = objc_getClass("NSObject");
    if (!c || !data) return;
    for (Class from = class_getSuperclass(c); from && from != root; from = class_getSuperclass(from)) {
        unsigned count;
        Method *all = class_copyMethodList(from, &count);
        for (unsigned i = 0; i < count; i++)
            class_addMethod(c, method_getName(all[i]), method_getImplementation(all[i]), method_getTypeEncoding(all[i]));
        free(all);
    }
    class_addMethod(c, @selector(length), (IMP)dispatch_length, "Q16@0:8");
    class_addMethod(c, @selector(bytes), (IMP)dispatch_bytes, "r^v16@0:8");
    class_addMethod(c, @selector(copyWithZone:), (IMP)same, "@24@0:8^v16");
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    class_setSuperclass(c, data);
#pragma clang diagnostic pop
}

static BOOL wants_mutable(id self) { return [self isKindOfClass:[NSMutableData class]]; }

static id make_data(id self, const void *bytes, NSUInteger length) {
    if (wants_mutable(self)) {
        CFMutableDataRef m = CFDataCreateMutable(NULL, 0);
        if (length) CFDataAppendBytes(m, bytes, (CFIndex)length);
        return (__bridge_transfer id)m;
    }
    return (__bridge_transfer id)CFDataCreate(NULL, bytes, (CFIndex)length);
}

CFDataRef bitten_cf_data_create_no_copy(CFAllocatorRef allocator, const uint8_t *bytes, CFIndex length,
                                        void (*release)(void *, void *, CFIndex), void *context);

static void run_deallocator(void *context, void *bytes, CFIndex length) {
    void (^deallocator)(void *, NSUInteger) = (__bridge_transfer id)context;
    deallocator(bytes, (NSUInteger)length);
}

/* NSMutableData copies the bytes and gives the caller's buffer back at once, so it can grow. */
static id make_no_copy(id self, void *bytes, NSUInteger length, void (^deallocator)(void *, NSUInteger)) {
    if (wants_mutable(self)) {
        id data = make_data(self, bytes, length);
        if (deallocator) deallocator(bytes, length);
        return data;
    }
    if (!deallocator) return (__bridge_transfer id)CFDataCreateWithBytesNoCopy(NULL, bytes, (CFIndex)length, kCFAllocatorNull);
    return (__bridge_transfer id)bitten_cf_data_create_no_copy(NULL, bytes, (CFIndex)length, run_deallocator,
                                                               (__bridge_retained void *)[deallocator copy]);
}

static void (^const free_bytes)(void *, NSUInteger) = ^(void *bytes, NSUInteger length) { free(bytes); };

/* Read a whole file; returns malloc'd bytes or NULL with errno set. */
void *BNReadFile(const char *path, size_t *length) {
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    if (fd < 0) return NULL;
    size_t cap = 65536, len = 0;
    struct stat st;
    if (fstat(fd, &st) == 0 && st.st_size > 0) cap = (size_t)st.st_size + 1;
    char *buf = malloc(cap);
    if (!buf) { close(fd); errno = ENOMEM; return NULL; }
    for (;;) {
        if (len == cap) {
            size_t next = cap * 2;
            char *nb = realloc(buf, next);
            if (!nb) { free(buf); close(fd); errno = ENOMEM; return NULL; }
            buf = nb;
            cap = next;
        }
        ssize_t n = read(fd, buf + len, cap - len);
        if (n < 0) {
            if (errno == EINTR) continue;
            int e = errno;
            free(buf);
            close(fd);
            errno = e;
            return NULL;
        }
        if (n == 0) break;
        len += (size_t)n;
    }
    close(fd);
    *length = len;
    return buf;
}

BOOL BNWriteFile(const char *path, const void *bytes, size_t length, BOOL atomically) {
    char tmp[1120];
    const char *target = path;
    if (atomically) {
        snprintf(tmp, sizeof tmp, "%s.bitten-tmp-%d-%u", path, getpid(), arc4random());
        target = tmp;
    }
    int flags = O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC | (atomically ? O_EXCL : 0);
    int fd = open(target, flags, 0644);
    if (fd < 0) return NO;
    size_t done = 0;
    while (done < length) {
        ssize_t n = write(fd, (const char *)bytes + done, length - done);
        if (n < 0) {
            if (errno == EINTR) continue;
            int e = errno;
            close(fd);
            if (atomically) unlink(target);
            errno = e;
            return NO;
        }
        done += (size_t)n;
    }
    close(fd);
    if (atomically && rename(tmp, path) != 0) {
        int e = errno;
        unlink(tmp);
        errno = e;
        return NO;
    }
    return YES;
}

static const char b64[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

NSData *BNDecodeBase64(NSString *string, BOOL ignoreUnknown, BOOL padded) {
    NSData *text = [string dataUsingEncoding:NSUTF8StringEncoding];
    if (!text) return nil;
    const uint8_t *in = text.bytes;
    size_t n = text.length, len = 0, digits = 0, pad = 0;
    uint8_t *out = malloc(n / 4 * 3 + 4);
    if (!out) return nil;
    uint32_t acc = 0;
    int bits = 0;
    for (size_t i = 0; i < n; i++) {
        uint8_t c = in[i];
        uint32_t v;
        if (c >= 'A' && c <= 'Z') v = c - 'A';
        else if (c >= 'a' && c <= 'z') v = c - 'a' + 26;
        else if (c >= '0' && c <= '9') v = c - '0' + 52;
        else if (c == '+') v = 62;
        else if (c == '/') v = 63;
        else if (c == '=') { pad++; continue; }
        else if (ignoreUnknown) continue;
        else { free(out); return nil; }
        if (pad) { free(out); return nil; }
        digits++;
        acc = (acc << 6) | v;
        bits += 6;
        if (bits >= 8) {
            bits -= 8;
            out[len++] = (uint8_t)(acc >> bits);
        }
    }
    if (padded && (pad > 2 || (digits + pad) % 4)) { free(out); return nil; }
    return [NSData dataWithBytesNoCopy:out length:len freeWhenDone:YES];
}

static id make_base64(id self, NSString *string, BOOL ignoreUnknown) {
    NSData *data = BNDecodeBase64(string, ignoreUnknown, YES);
    return data ? make_data(self, data.bytes, data.length) : nil;
}

@implementation NSData (Foundation)
- (CFTypeID)_cfTypeID { return CFDataGetTypeID(); }
+ (instancetype)data { return [[self alloc] init]; }
+ (instancetype)dataWithBytes:(const void *)bytes length:(NSUInteger)length { return [[self alloc] initWithBytes:bytes length:length]; }
+ (instancetype)dataWithData:(NSData *)data { return [[self alloc] initWithData:data]; }
+ (instancetype)dataWithContentsOfFile:(NSString *)path { return [[self alloc] initWithContentsOfFile:path]; }
- (instancetype)init { return make_data(self, NULL, 0); }
- (instancetype)initWithBytes:(const void *)bytes length:(NSUInteger)length { return make_data(self, bytes, length); }
+ (instancetype)dataWithBytesNoCopy:(void *)bytes length:(NSUInteger)length { return [[self alloc] initWithBytesNoCopy:bytes length:length]; }
+ (instancetype)dataWithBytesNoCopy:(void *)bytes length:(NSUInteger)length freeWhenDone:(BOOL)b {
    return [[self alloc] initWithBytesNoCopy:bytes length:length freeWhenDone:b];
}
- (instancetype)initWithBytesNoCopy:(void *)bytes length:(NSUInteger)length { return make_no_copy(self, bytes, length, free_bytes); }
- (instancetype)initWithBytesNoCopy:(void *)bytes length:(NSUInteger)length freeWhenDone:(BOOL)b {
    return make_no_copy(self, bytes, length, b ? free_bytes : (void (^)(void *, NSUInteger))nil);
}
- (instancetype)initWithBytesNoCopy:(void *)bytes length:(NSUInteger)length deallocator:(void (^)(void *, NSUInteger))deallocator {
    return make_no_copy(self, bytes, length, deallocator);
}
- (instancetype)initWithData:(NSData *)data { return make_data(self, data.bytes, data.length); }
- (instancetype)initWithContentsOfFile:(NSString *)path {
    size_t length = 0;
    void *bytes = path ? BNReadFile(path.fileSystemRepresentation, &length) : NULL;
    if (!bytes) return nil;
    id result = make_data(self, bytes, length);
    free(bytes);
    return result;
}
+ (instancetype)dataWithContentsOfFile:(NSString *)path options:(NSDataReadingOptions)options error:(NSError **)error {
    return [[self alloc] initWithContentsOfFile:path options:options error:error];
}
+ (instancetype)dataWithContentsOfURL:(NSURL *)url { return [[self alloc] initWithContentsOfURL:url]; }
+ (instancetype)dataWithContentsOfURL:(NSURL *)url options:(NSDataReadingOptions)options error:(NSError **)error {
    return [[self alloc] initWithContentsOfURL:url options:options error:error];
}
/* A regular file mapped read-only (NSDataReadingMapped…): its pages are
 * the file's, read as touched, not a malloc'd copy. NULL to read it. */
static void *map_file(const char *path, size_t *length) {
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    if (fd < 0) return NULL;
    struct stat st;
    void *p = NULL;
    if (fstat(fd, &st) == 0 && S_ISREG(st.st_mode) && st.st_size > 0) {
        p = mmap(NULL, (size_t)st.st_size, PROT_READ, MAP_PRIVATE, fd, 0);
        if (p == MAP_FAILED) p = NULL;
        else *length = (size_t)st.st_size;
    }
    close(fd);
    return p;
}
- (instancetype)initWithContentsOfFile:(NSString *)path options:(NSDataReadingOptions)options error:(NSError **)error {
    if (path && (options & (NSDataReadingMappedIfSafe | NSDataReadingMappedAlways)) && !wants_mutable(self)) {
        size_t mlen = 0;
        void *m = map_file(path.fileSystemRepresentation, &mlen);
        if (m) return make_no_copy(self, m, mlen, ^(void *b, NSUInteger n) { munmap(b, n); });
    }
    size_t length = 0;
    void *bytes = path ? BNReadFile(path.fileSystemRepresentation, &length) : NULL;
    if (!bytes) {
        if (!path) errno = ENOENT;
        BNSetPOSIXError(error, path, YES);
        return nil;
    }
    id result = make_data(self, bytes, length);
    free(bytes);
    return result;
}
- (instancetype)initWithContentsOfURL:(NSURL *)url { return [self initWithContentsOfURL:url options:0 error:NULL]; }
- (instancetype)initWithContentsOfURL:(NSURL *)url options:(NSDataReadingOptions)options error:(NSError **)error {
    if (url.isFileURL) return [self initWithContentsOfFile:url.path options:options error:error];
    if (error)
        *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadUnsupportedSchemeError
                                 userInfo:url ? @{NSURLErrorKey : url} : nil];
    return nil;
}
- (instancetype)initWithBase64EncodedString:(NSString *)string options:(NSDataBase64DecodingOptions)options {
    return make_base64(self, string, (options & NSDataBase64DecodingIgnoreUnknownCharacters) != 0);
}
- (instancetype)initWithBase64EncodedData:(NSData *)data options:(NSDataBase64DecodingOptions)options {
    NSString *s = [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding];
    return [self initWithBase64EncodedString:s options:options];
}
+ (id)dataWithContentsOfMappedFile:(NSString *)path { return [self dataWithContentsOfFile:path]; }
- (id)initWithContentsOfMappedFile:(NSString *)path { return [self initWithContentsOfFile:path]; }
- (id)initWithBase64Encoding:(NSString *)string { return make_base64(self, string, YES); }

- (NSUInteger)length { return (NSUInteger)CFDataGetLength(CFDT(self)); }
- (const void *)bytes { return CFDataGetBytePtr(CFDT(self)); }
- (void)getBytes:(void *)buffer length:(NSUInteger)length {
    NSUInteger n = self.length;
    memcpy(buffer, self.bytes, length < n ? length : n);
}
- (void)getBytes:(void *)buffer { [self getBytes:buffer length:self.length]; }
/* The bytes are all in one piece here. */
- (void)enumerateByteRangesUsingBlock:(void (^)(const void *, NSRange, BOOL *))block {
    BOOL stop = NO;
    if (self.length) block(self.bytes, NSMakeRange(0, self.length), &stop);
}
- (void)getBytes:(void *)buffer range:(NSRange)range {
    NSUInteger len = self.length;
    if (range.location > len || range.length > len - range.location)
        BNRaise("NSRangeException", "-[NSData getBytes:range:]: range {%lu, %lu} exceeds data length %lu", range.location, range.length, len);
    if (range.length) memcpy(buffer, (const char *)self.bytes + range.location, range.length);
}
- (NSData *)subdataWithRange:(NSRange)range {
    NSUInteger len = self.length;
    if (range.location > len || range.length > len - range.location)
        BNRaise("NSRangeException", "-[NSData subdataWithRange:]: range {%lu, %lu} exceeds data length %lu", range.location, range.length, len);
    return range.length ? [NSData dataWithBytes:(const char *)self.bytes + range.location length:range.length] : [NSData data];
}
- (NSRange)rangeOfData:(NSData *)needle options:(NSDataSearchOptions)options range:(NSRange)range {
    NSUInteger length = self.length, n = needle.length;
    if (range.location > length || range.length > length - range.location)
        BNRaise("NSRangeException", "-[NSData rangeOfData:options:range:]: range {%lu, %lu} exceeds length %lu",
                (unsigned long)range.location, (unsigned long)range.length, (unsigned long)length);
    if (!n || n > range.length) return NSMakeRange(NSNotFound, 0);
    const char *base = (const char *)self.bytes + range.location, *p = needle.bytes;
    NSUInteger last = range.length - n;
    BOOL backwards = (options & NSDataSearchBackwards) != 0, anchored = (options & NSDataSearchAnchored) != 0;
    for (NSUInteger i = 0; i <= last; i++) {
        NSUInteger at = backwards ? last - i : i;
        if (!memcmp(base + at, p, n)) return NSMakeRange(range.location + at, n);
        if (anchored) break;
    }
    return NSMakeRange(NSNotFound, 0);
}
- (BOOL)isEqualToData:(NSData *)other {
    NSUInteger len = self.length;
    return other && other.length == len && (len == 0 || !memcmp(self.bytes, other.bytes, len));
}
- (BOOL)isEqual:(id)other { return other == self || ([other isKindOfClass:[NSData class]] && [self isEqualToData:other]); }
- (BOOL)writeToFile:(NSString *)path atomically:(BOOL)atomically {
    return path && BNWriteFile(path.fileSystemRepresentation, self.bytes, self.length, atomically);
}
- (BOOL)writeToURL:(NSURL *)url atomically:(BOOL)atomically {
    return url.isFileURL && [self writeToFile:url.path atomically:atomically];
}
- (BOOL)writeToFile:(NSString *)path options:(NSDataWritingOptions)options error:(NSError **)error {
    if ([self writeToFile:path atomically:(options & NSDataWritingAtomic) != 0]) return YES;
    if (!path) errno = ENOENT;
    BNSetPOSIXError(error, path, NO);
    return NO;
}
- (BOOL)writeToURL:(NSURL *)url options:(NSDataWritingOptions)options error:(NSError **)error {
    if (url.isFileURL) return [self writeToFile:url.path options:options error:error];
    if (error)
        *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteUnsupportedSchemeError
                                 userInfo:url ? @{NSURLErrorKey : url} : nil];
    return NO;
}
- (NSData *)base64EncodedDataWithOptions:(NSDataBase64EncodingOptions)options {
    return [[self base64EncodedStringWithOptions:options] dataUsingEncoding:NSASCIIStringEncoding];
}
- (NSString *)base64EncodedStringWithOptions:(NSDataBase64EncodingOptions)options {
    const uint8_t *in = self.bytes;
    NSUInteger n = self.length;
    char *out = malloc((n + 2) / 3 * 4 + 1);
    if (!out) return nil;
    size_t o = 0;
    for (NSUInteger i = 0; i < n; i += 3) {
        uint32_t v = (uint32_t)in[i] << 16 | (i + 1 < n ? (uint32_t)in[i + 1] << 8 : 0) | (i + 2 < n ? in[i + 2] : 0);
        out[o++] = b64[v >> 18];
        out[o++] = b64[(v >> 12) & 63];
        out[o++] = i + 1 < n ? b64[(v >> 6) & 63] : '=';
        out[o++] = i + 2 < n ? b64[v & 63] : '=';
    }
    out[o] = 0;
    NSString *s = [NSString stringWithUTF8String:out];
    free(out);
    return s;
}
- (NSString *)base64Encoding { return [self base64EncodedStringWithOptions:0]; }
- (id)copyWithZone:(NSZone *)zone { return (__bridge_transfer id)CFDataCreateCopy(NULL, CFDT(self)); }
- (id)mutableCopyWithZone:(NSZone *)zone { return (__bridge_transfer id)CFDataCreateMutableCopy(NULL, 0, CFDT(self)); }
- (NSString *)description {
    NSMutableString *s = [NSMutableString stringWithFormat:@"{length = %lu, bytes = 0x", self.length];
    const uint8_t *b = self.bytes;
    NSUInteger n = self.length, shown = n > 24 ? 24 : n;
    for (NSUInteger i = 0; i < shown; i++) [s appendFormat:@"%02x", b[i]];
    [s appendString:n > shown ? @"...}" : @"}"];
    return s;
}
@end

@implementation NSMutableData (Foundation)
+ (instancetype)dataWithCapacity:(NSUInteger)capacity { return [[self alloc] init]; }
+ (instancetype)dataWithLength:(NSUInteger)length { return [[self alloc] initWithLength:length]; }
- (instancetype)initWithCapacity:(NSUInteger)capacity { return (__bridge_transfer id)CFDataCreateMutable(NULL, 0); }
- (instancetype)initWithLength:(NSUInteger)length {
    CFMutableDataRef m = CFDataCreateMutable(NULL, 0);
    CFDataSetLength(m, (CFIndex)length);
    return (__bridge_transfer id)m;
}
- (void *)mutableBytes { return CFDataGetMutableBytePtr(CFMDT(self)); }
- (void)setLength:(NSUInteger)length { CFDataSetLength(CFMDT(self), (CFIndex)length); }
- (void)appendBytes:(const void *)bytes length:(NSUInteger)length { if (length) CFDataAppendBytes(CFMDT(self), bytes, (CFIndex)length); }
- (void)appendData:(NSData *)other { [self appendBytes:other.bytes length:other.length]; }
- (void)increaseLengthBy:(NSUInteger)extra { CFDataIncreaseLength(CFMDT(self), (CFIndex)extra); }
- (void)replaceBytesInRange:(NSRange)range withBytes:(const void *)bytes {
    NSUInteger len = self.length;
    if (range.location > len) BNRaise("NSRangeException", "-[NSMutableData replaceBytesInRange:withBytes:]: location %lu exceeds data length %lu", range.location, len);
    if (range.length > NSUIntegerMax - range.location) BNRaise("NSRangeException", "-[NSMutableData replaceBytesInRange:withBytes:]: range overflow");
    if (range.location + range.length > len) self.length = range.location + range.length;
    if (range.length) memmove((char *)self.mutableBytes + range.location, bytes, range.length);
}
- (void)replaceBytesInRange:(NSRange)range withBytes:(const void *)bytes length:(NSUInteger)length {
    NSUInteger old = self.length;
    if (range.location > old || range.length > old - range.location)
        BNRaise("NSRangeException", "-[NSMutableData replaceBytesInRange:withBytes:length:]: range {%lu, %lu} exceeds data length %lu", range.location, range.length, old);
    if (length > NSUIntegerMax - (old - range.length)) BNRaise("NSRangeException", "-[NSMutableData replaceBytesInRange:withBytes:length:]: too long");
    NSUInteger tail = old - NSMaxRange(range);
    NSData *new = [NSData dataWithBytes:bytes length:length]; /* they may be this data's own */
    if (length > range.length) self.length = old + (length - range.length);
    char *p = (char *)self.mutableBytes + range.location;
    if (tail) memmove(p + length, p + range.length, tail);
    if (length) memcpy(p, new.bytes, length);
    if (length < range.length) self.length = old - (range.length - length);
}
- (void)resetBytesInRange:(NSRange)range {
    if (range.length > NSUIntegerMax - range.location) BNRaise("NSRangeException", "-[NSMutableData resetBytesInRange:]: range overflow");
    if (range.location + range.length > self.length) self.length = range.location + range.length;
    if (range.length) memset((char *)self.mutableBytes + range.location, 0, range.length);
}
- (void)setData:(NSData *)data {
    self.length = 0;
    [self appendData:data];
}
- (id)copyWithZone:(NSZone *)zone { return (__bridge_transfer id)CFDataCreateCopy(NULL, CFDT(self)); }
@end

/* ---- compression ---- */

static NSData *squeezed(NSData *data, NSDataCompressionAlgorithm algorithm, BOOL back, NSError **error) {
    static size_t (*run[2])(uint8_t *, size_t, const uint8_t *, size_t, void *, int);
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *library = dlopen("/usr/lib/libcompression.dylib", RTLD_LAZY);
        if (library) run[0] = dlsym(library, "compression_encode_buffer"), run[1] = dlsym(library, "compression_decode_buffer");
    });
    static const int kinds[] = {0x801, 0x100, 0x306, 0x205}; /* LZFSE, LZ4, LZMA, zlib */
    NSUInteger n = data.length;
    uint8_t *out = NULL;
    size_t got = 0;
    if (run[back] && algorithm >= 0 && algorithm < 4)
        /* What fills the buffer may have been cut short, so try a bigger one. */
        for (size_t room = n + n / 8 + 4096;; room *= 2) {
            free(out);
            if (!(out = malloc(room))) break;
            got = run[back](out, room, data.bytes ?: "", n, NULL, kinds[algorithm]);
            if (got < room && (got || back || room > 2 * n + 65536)) break;
        }
    if (got) return [NSData dataWithBytesNoCopy:out length:got freeWhenDone:YES];
    free(out);
    /* Nothing came out: right if nothing is what went in. */
    if (back && n && [squeezed([NSData data], algorithm, NO, NULL) isEqualToData:data]) return [NSData data];
    if (error)
        *error = [NSError errorWithDomain:NSCocoaErrorDomain code:back ? NSDecompressionFailedError : NSCompressionFailedError userInfo:nil];
    return nil;
}
@implementation NSData (NSDataCompression)
- (instancetype)compressedDataUsingAlgorithm:(NSDataCompressionAlgorithm)algorithm error:(NSError **)error { return (id)squeezed(self, algorithm, NO, error); }
- (instancetype)decompressedDataUsingAlgorithm:(NSDataCompressionAlgorithm)algorithm error:(NSError **)error { return (id)squeezed(self, algorithm, YES, error); }
@end
@implementation NSMutableData (NSMutableDataCompression)
- (BOOL)compressUsingAlgorithm:(NSDataCompressionAlgorithm)algorithm error:(NSError **)error {
    NSData *made = squeezed(self, algorithm, NO, error);
    if (made) [self setData:made];
    return made != nil;
}
- (BOOL)decompressUsingAlgorithm:(NSDataCompressionAlgorithm)algorithm error:(NSError **)error {
    NSData *made = squeezed(self, algorithm, YES, error);
    if (made) [self setData:made];
    return made != nil;
}
@end

const NSDataDeallocator NSDataDeallocatorVM = ^(void *bytes, NSUInteger length) { munmap(bytes, length); };
const NSDataDeallocator NSDataDeallocatorUnmap = ^(void *bytes, NSUInteger length) { munmap(bytes, length); };
const NSDataDeallocator NSDataDeallocatorFree = ^(void *bytes, NSUInteger length) { free(bytes); };
const NSDataDeallocator NSDataDeallocatorNone = ^(void *bytes, NSUInteger length) {};

/* ---- data that may be discarded ---- */

@implementation NSPurgeableData {
    NSMutableData *_bytes;
    NSInteger _users;
    BOOL _discarded;
}
- (instancetype)initWithBytes:(const void *)bytes length:(NSUInteger)length {
    _bytes = [[NSMutableData alloc] initWithBytes:bytes length:length];
    _users = 1;
    return self;
}
- (instancetype)init { return [self initWithBytes:NULL length:0]; }
- (instancetype)initWithData:(NSData *)data { return [self initWithBytes:data.bytes length:data.length]; }
- (instancetype)initWithCapacity:(NSUInteger)capacity { return [self init]; }
- (instancetype)initWithLength:(NSUInteger)length {
    self = [self init];
    _bytes.length = length;
    return self;
}
- (instancetype)initWithBytesNoCopy:(void *)bytes length:(NSUInteger)length deallocator:(void (^)(void *, NSUInteger))deallocator {
    self = [self initWithBytes:bytes length:length];
    if (deallocator) deallocator(bytes, length);
    return self;
}
- (instancetype)initWithBytesNoCopy:(void *)bytes length:(NSUInteger)length freeWhenDone:(BOOL)b {
    return [self initWithBytesNoCopy:bytes length:length deallocator:b ? free_bytes : (void (^)(void *, NSUInteger))nil];
}
- (instancetype)initWithBytesNoCopy:(void *)bytes length:(NSUInteger)length { return [self initWithBytesNoCopy:bytes length:length freeWhenDone:YES]; }
- (instancetype)initWithContentsOfFile:(NSString *)path { return [self initWithContentsOfFile:path options:0 error:NULL]; }
- (instancetype)initWithContentsOfFile:(NSString *)path options:(NSDataReadingOptions)options error:(NSError **)error {
    NSData *read = [NSData dataWithContentsOfFile:path options:options error:error];
    return read ? [self initWithData:read] : nil;
}
- (instancetype)initWithBase64EncodedString:(NSString *)string options:(NSDataBase64DecodingOptions)options {
    NSData *read = [[NSData alloc] initWithBase64EncodedString:string options:options];
    return read ? [self initWithData:read] : nil;
}
- (NSMutableData *)_bn_bytes {
    @synchronized(self) {
        if (_users <= 0) [NSException raise:NSInternalInconsistencyException format:@"NSPurgeableData: its bytes are used outside beginContentAccess and endContentAccess"];
    }
    return _bytes;
}
- (NSUInteger)length { return _bytes.length; }
- (const void *)bytes { return self._bn_bytes.bytes; }
- (void *)mutableBytes { return self._bn_bytes.mutableBytes; }
- (void)setLength:(NSUInteger)length { self._bn_bytes.length = length; }
- (void)appendBytes:(const void *)bytes length:(NSUInteger)length { [self._bn_bytes appendBytes:bytes length:length]; }
- (void)increaseLengthBy:(NSUInteger)extra { [self._bn_bytes increaseLengthBy:extra]; }
- (id)copyWithZone:(NSZone *)zone { return [[NSData alloc] initWithData:self]; }
- (id)mutableCopyWithZone:(NSZone *)zone { return [[NSMutableData alloc] initWithData:self]; }
- (BOOL)beginContentAccess {
    @synchronized(self) {
        if (_discarded) return NO;
        _users++;
        return YES;
    }
}
- (void)endContentAccess {
    @synchronized(self) {
        if (_users <= 0) [NSException raise:NSInternalInconsistencyException format:@"-[NSPurgeableData endContentAccess]: more ends than beginnings"];
        _users--;
    }
}
- (void)discardContentIfPossible {
    @synchronized(self) {
        if (_users > 0 || _discarded) return;
        _discarded = YES;
        _bytes = [NSMutableData data];
    }
}
- (BOOL)isContentDiscarded { @synchronized(self) { return _discarded; } }
@end

/* In use for as long as this stands in for it. */
@interface BNContentAccess : NSProxy {
  @public
    id _content;
}
@end
@implementation BNContentAccess
- (id)forwardingTargetForSelector:(SEL)selector { return _content; }
- (NSMethodSignature *)methodSignatureForSelector:(SEL)selector { return [_content methodSignatureForSelector:selector]; }
- (void)forwardInvocation:(NSInvocation *)call { [call invokeWithTarget:_content]; }
- (BOOL)isEqual:(id)other { return [_content isEqual:other]; }
- (NSUInteger)hash { return [_content hash]; }
- (NSString *)description { return [_content description]; }
- (void)dealloc { [_content endContentAccess]; }
@end
@implementation NSObject (NSDiscardableContentProxy)
- (id)autoContentAccessingProxy {
    if (![self conformsToProtocol:@protocol(NSDiscardableContent)] || ![(id<NSDiscardableContent>)self beginContentAccess]) return nil;
    BNContentAccess *proxy = [BNContentAccess alloc];
    proxy->_content = self;
    return proxy;
}
@end

/* ---- memory by the page ---- */

NSUInteger NSPageSize(void) { return (NSUInteger)getpagesize(); }
NSUInteger NSLogPageSize(void) { return (NSUInteger)__builtin_ctzl(NSPageSize()); }
NSUInteger NSRoundUpToMultipleOfPageSize(NSUInteger bytes) { return (bytes + NSPageSize() - 1) & ~(NSPageSize() - 1); }
NSUInteger NSRoundDownToMultipleOfPageSize(NSUInteger bytes) { return bytes & ~(NSPageSize() - 1); }
void *NSAllocateMemoryPages(NSUInteger bytes) {
    void *p = mmap(NULL, NSRoundUpToMultipleOfPageSize(bytes), PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
    if (p == MAP_FAILED) BNRaise("NSInvalidArgumentException", "NSAllocateMemoryPages(%lu) failed", bytes);
    return p;
}
void NSDeallocateMemoryPages(void *p, NSUInteger bytes) { munmap(p, NSRoundUpToMultipleOfPageSize(bytes)); }
void NSCopyMemoryPages(const void *source, void *destination, NSUInteger bytes) { memmove(destination, source, bytes); }
NSUInteger NSRealMemoryAvailable(void) { return NSProcessInfo.processInfo.physicalMemory; }
