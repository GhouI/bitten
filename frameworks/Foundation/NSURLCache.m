/* NSURLCache and the responses it keeps, in memory. */
#import "FoundationInternal.h"

@implementation NSCachedURLResponse {
    NSURLResponse *_response;
    NSData *_data;
    NSDictionary *_userInfo;
    NSUInteger _policy;
}
- (instancetype)initWithResponse:(NSURLResponse *)r data:(NSData *)d {
    return [self initWithResponse:r data:d userInfo:nil storagePolicy:NSURLCacheStorageAllowed];
}
- (instancetype)initWithResponse:(NSURLResponse *)r data:(NSData *)d userInfo:(NSDictionary *)userInfo storagePolicy:(NSUInteger)policy {
    if ((self = [super init])) {
        _response = r;
        _data = [d copy];
        _userInfo = [userInfo copy];
        _policy = policy;
    }
    return self;
}
- (NSDictionary *)userInfo { return _userInfo; }
- (NSUInteger)storagePolicy { return _policy; }
- (NSURLResponse *)response { return _response; }
- (NSData *)data { return _data; }
@end

/* An in-memory cache; nothing is written to disk. Sessions do not read
 * from it on their own. */
@implementation NSURLCache {
    NSMutableDictionary<NSString *, NSCachedURLResponse *> *_entries;
    NSUInteger _usage;
}
@synthesize memoryCapacity = _memoryCapacity, diskCapacity = _diskCapacity;
static NSURLCache *sharedCache;
+ (NSURLCache *)sharedURLCache {
    @synchronized(self) {
        if (!sharedCache) sharedCache = [[NSURLCache alloc] initWithMemoryCapacity:4 << 20 diskCapacity:20 << 20 directoryURL:nil];
        return sharedCache;
    }
}
+ (void)setSharedURLCache:(NSURLCache *)c {
    @synchronized(self) { sharedCache = c; }
}
- (instancetype)initWithMemoryCapacity:(NSUInteger)m diskCapacity:(NSUInteger)d diskPath:(NSString *)p {
    return [self initWithMemoryCapacity:m diskCapacity:d directoryURL:nil];
}
- (instancetype)initWithMemoryCapacity:(NSUInteger)m diskCapacity:(NSUInteger)d directoryURL:(NSURL *)u {
    if ((self = [super init])) {
        _memoryCapacity = m;
        _diskCapacity = d;
        _entries = [NSMutableDictionary dictionary];
    }
    return self;
}
- (NSCachedURLResponse *)cachedResponseForRequest:(NSURLRequest *)r {
    @synchronized(self) { return r.URL ? _entries[r.URL.absoluteString] : nil; }
}
- (void)storeCachedResponse:(NSCachedURLResponse *)c forRequest:(NSURLRequest *)r {
    if (!r.URL || c.data.length > _memoryCapacity / 20) return;
    @synchronized(self) {
        NSCachedURLResponse *old = _entries[r.URL.absoluteString];
        _usage -= old.data.length;
        while (_usage + c.data.length > _memoryCapacity && _entries.count) {
            NSString *k = _entries.allKeys[0];
            _usage -= _entries[k].data.length;
            [_entries removeObjectForKey:k];
        }
        _entries[r.URL.absoluteString] = c;
        _usage += c.data.length;
    }
}
- (void)removeCachedResponseForRequest:(NSURLRequest *)r {
    @synchronized(self) {
        NSCachedURLResponse *old = r.URL ? _entries[r.URL.absoluteString] : nil;
        if (old) {
            _usage -= old.data.length;
            [_entries removeObjectForKey:r.URL.absoluteString];
        }
    }
}
- (void)removeAllCachedResponses {
    @synchronized(self) {
        [_entries removeAllObjects];
        _usage = 0;
    }
}
- (NSUInteger)currentMemoryUsage { return _usage; }
- (NSUInteger)currentDiskUsage { return 0; }
@end
