/* NSNetService and NSNetServiceBrowser. There is no multicast DNS responder
 * to talk to, so publishing, resolving and searching tell the delegate that
 * they failed. TXT records are only data, and are real. */
#import "FoundationInternal.h"

NSString *const NSNetServicesErrorCode = @"NSNetServicesErrorCode";
NSErrorDomain const NSNetServicesErrorDomain = @"NSNetServicesErrorDomain";

static NSDictionary *failure(NSNetServicesError code) {
    return @{NSNetServicesErrorCode : @(code), NSNetServicesErrorDomain : @10 /* kCFStreamErrorDomainNetServices */};
}

/* Delegates hear on the run loop of the thread that asked, on a later turn. */
static void later(void (^tell)(void)) {
    [NSRunLoop.currentRunLoop performInModes:@[ NSRunLoopCommonModes ] block:tell];
}

@implementation NSNetService {
    NSString *_domain, *_type, *_name;
    NSInteger _port;
    NSData *_record;
}
- (instancetype)initWithDomain:(NSString *)domain type:(NSString *)type name:(NSString *)name port:(int)port {
    if (!domain || !type || !name) return nil;
    if ((self = [super init])) {
        _domain = [domain copy];
        _type = [type copy];
        _name = [name copy];
        _port = port;
    }
    return self;
}
- (instancetype)initWithDomain:(NSString *)domain type:(NSString *)type name:(NSString *)name {
    return [self initWithDomain:domain type:type name:name port:-1];
}
- (NSString *)domain { return _domain; }
- (NSString *)type { return _type; }
- (NSString *)name { return _name; }
- (NSInteger)port { return _port; }
- (NSString *)hostName { return nil; }
- (NSArray *)addresses { return nil; }
- (void)scheduleInRunLoop:(NSRunLoop *)loop forMode:(NSRunLoopMode)mode {}
- (void)removeFromRunLoop:(NSRunLoop *)loop forMode:(NSRunLoopMode)mode {}
- (void)publish { [self publishWithOptions:0]; }
- (void)publishWithOptions:(NSNetServiceOptions)options {
    NSNetServicesError code = _port < 0 ? NSNetServicesBadArgumentError : NSNetServicesUnknownError;
    later(^{
        if ([self.delegate respondsToSelector:@selector(netService:didNotPublish:)])
            [self.delegate netService:self didNotPublish:failure(code)];
    });
}
- (void)resolve { [self resolveWithTimeout:5]; }
- (void)resolveWithTimeout:(NSTimeInterval)timeout {
    later(^{
        if ([self.delegate respondsToSelector:@selector(netService:didNotResolve:)])
            [self.delegate netService:self didNotResolve:failure(NSNetServicesUnknownError)];
    });
}
- (void)stop {
    later(^{
        if ([self.delegate respondsToSelector:@selector(netServiceDidStop:)]) [self.delegate netServiceDidStop:self];
    });
}
- (void)startMonitoring {}
- (void)stopMonitoring {}
- (NSData *)TXTRecordData { return _record; }
- (BOOL)setTXTRecordData:(NSData *)data {
    _record = [data copy];
    return YES;
}

/* RFC 6763: each entry a length byte and then key=value, or a key alone. */
+ (NSDictionary *)dictionaryFromTXTRecordData:(NSData *)data {
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    const uint8_t *bytes = data.bytes;
    for (NSUInteger at = 0; at < data.length;) {
        NSUInteger length = bytes[at++];
        if (length > data.length - at) break;
        const uint8_t *entry = bytes + at, *equals = length ? memchr(entry, '=', length) : NULL;
        NSUInteger named = equals ? (NSUInteger)(equals - entry) : length;
        NSString *key = [[NSString alloc] initWithBytes:entry length:named encoding:NSUTF8StringEncoding];
        if (named && key && !out[key])
            out[key] = equals ? [NSData dataWithBytes:equals + 1 length:length - named - 1] : (id)NSNull.null;
        at += length;
    }
    return out;
}
+ (NSData *)dataFromTXTRecordDictionary:(NSDictionary *)dictionary {
    NSMutableData *out = [NSMutableData data];
    for (NSString *key in [dictionary.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        id value = dictionary[key];
        NSMutableData *entry = [[key dataUsingEncoding:NSUTF8StringEncoding] mutableCopy];
        if (value != NSNull.null) {
            [entry appendBytes:"=" length:1];
            [entry appendData:[value isKindOfClass:NSString.class] ? [value dataUsingEncoding:NSUTF8StringEncoding] : value];
        }
        if (entry.length > 255) [NSException raise:NSInvalidArgumentException format:@"The TXT record entry for %@ is too long", key];
        uint8_t length = (uint8_t)entry.length;
        [out appendBytes:&length length:1];
        [out appendData:entry];
    }
    return out;
}
- (NSString *)description {
    return [NSString stringWithFormat:@"<%@ %p> %@ %@ %@ %ld", self.class, self, _domain, _type, _name, (long)_port];
}
@end

@implementation NSNetServiceBrowser
- (void)scheduleInRunLoop:(NSRunLoop *)loop forMode:(NSRunLoopMode)mode {}
- (void)removeFromRunLoop:(NSRunLoop *)loop forMode:(NSRunLoopMode)mode {}
- (void)_bn_search {
    later(^{
        if ([self.delegate respondsToSelector:@selector(netServiceBrowser:didNotSearch:)])
            [self.delegate netServiceBrowser:self didNotSearch:failure(NSNetServicesUnknownError)];
    });
}
- (void)searchForBrowsableDomains { [self _bn_search]; }
- (void)searchForRegistrationDomains { [self _bn_search]; }
- (void)searchForServicesOfType:(NSString *)type inDomain:(NSString *)domain { [self _bn_search]; }
- (void)stop {}
@end
