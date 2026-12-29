/* NSURLProtocol: a program's own way of loading some URLs, and running one
 * for a task. startLoading and stopLoading run on a thread with a run loop
 * that all protocols share, as CFNetwork's do; what the protocol tells its
 * client is queued, and the task's own thread acts on it. */
#import "NSURLSessionInternal.h"

static NSMutableArray<Class> *registered(void) {
    static NSMutableArray *classes;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ classes = [NSMutableArray array]; });
    return classes;
}

@implementation NSURLProtocol {
    NSURLRequest *_request;
    NSCachedURLResponse *_cachedResponse;
    id<NSURLProtocolClient> _client;
    NSURLSessionTask *_task;
}
- (instancetype)initWithRequest:(NSURLRequest *)request cachedResponse:(NSCachedURLResponse *)cachedResponse
                         client:(id<NSURLProtocolClient>)client {
    if ((self = [super init])) {
        _request = [request copy];
        _cachedResponse = cachedResponse;
        _client = client;
    }
    return self;
}
- (instancetype)initWithTask:(NSURLSessionTask *)task cachedResponse:(NSCachedURLResponse *)cachedResponse
                      client:(id<NSURLProtocolClient>)client {
    if ((self = [self initWithRequest:task.currentRequest cachedResponse:cachedResponse client:client])) _task = task;
    return self;
}
- (id<NSURLProtocolClient>)client { return _client; }
- (NSURLRequest *)request { return _request; }
- (NSCachedURLResponse *)cachedResponse { return _cachedResponse; }
- (NSURLSessionTask *)task { return _task; }

+ (BOOL)canInitWithRequest:(NSURLRequest *)request {
    BNRaise("NSInvalidArgumentException", "*** -canInitWithRequest: only defined for abstract class.  Define -[%s canInitWithRequest:]!",
            class_getName(self));
}
+ (BOOL)canInitWithTask:(NSURLSessionTask *)task {
    return task.currentRequest ? [self canInitWithRequest:task.currentRequest] : NO;
}
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request {
    BNRaise("NSInvalidArgumentException",
            "*** -canonicalRequestForRequest: only defined for abstract class.  Define -[%s canonicalRequestForRequest:]!",
            class_getName(self));
}
+ (BOOL)requestIsCacheEquivalent:(NSURLRequest *)a toRequest:(NSURLRequest *)b {
    return [[self canonicalRequestForRequest:a] isEqual:[self canonicalRequestForRequest:b]];
}
- (void)startLoading {
    BNRaise("NSInvalidArgumentException", "*** -startLoading only defined for abstract class.  Define -[%s startLoading]!",
            object_getClassName(self));
}
- (void)stopLoading {
    BNRaise("NSInvalidArgumentException", "*** -stopLoading only defined for abstract class.  Define -[%s stopLoading]!",
            object_getClassName(self));
}

+ (id)propertyForKey:(NSString *)key inRequest:(NSURLRequest *)request { return [request _bn_protocolProperty:key]; }
+ (void)setProperty:(id)value forKey:(NSString *)key inRequest:(NSMutableURLRequest *)request {
    [request _bn_setProtocolProperty:value forKey:key];
}
+ (void)removePropertyForKey:(NSString *)key inRequest:(NSMutableURLRequest *)request {
    [request _bn_setProtocolProperty:nil forKey:key];
}

+ (BOOL)registerClass:(Class)c {
    if (![c isSubclassOfClass:[NSURLProtocol class]]) return NO;
    NSMutableArray *all = registered();
    @synchronized(all) { [all addObject:c]; }
    return YES;
}
+ (void)unregisterClass:(Class)c {
    NSMutableArray *all = registered();
    @synchronized(all) {
        for (NSUInteger i = all.count; i--;)
            if (all[i] == c) {
                [all removeObjectAtIndex:i];
                break;
            }
    }
}
@end

/* The session's own classes in order; for the shared session and
 * NSURLConnection, the registered ones first, the latest before the rest. */
Class BNProtocolClassFor(NSURLSession *session, NSURLSessionTask *task) {
    NSMutableArray<Class> *classes = [NSMutableArray array];
    if (session->_usesRegisteredProtocols) {
        NSMutableArray *all = registered();
        @synchronized(all) { [classes addObjectsFromArray:all.reverseObjectEnumerator.allObjects]; }
    }
    [classes addObjectsFromArray:session->_configuration.protocolClasses ?: @[]];
    for (Class c in classes) {
        if (![c isSubclassOfClass:[NSURLProtocol class]]) continue;
        if ([task isKindOfClass:[NSURLSessionTask class]] ? [c canInitWithTask:task] : [c canInitWithRequest:task.currentRequest]) return c;
    }
    return Nil;
}
BOOL BNRegisteredProtocolHandles(NSURLRequest *request) {
    NSArray<Class> *classes;
    NSMutableArray *all = registered();
    @synchronized(all) { classes = [all copy]; }
    for (Class c in classes)
        if ([c canInitWithRequest:request]) return YES;
    return NO;
}

/* ---- running one ---- */

@interface BNProtocolThread : NSThread
@end
@implementation BNProtocolThread {
@public
    NSRunLoop *_loop;
    dispatch_semaphore_t _ready;
}
- (void)main {
    _loop = [NSRunLoop currentRunLoop];
    [_loop addPort:[NSPort port] forMode:NSDefaultRunLoopMode];
    dispatch_semaphore_signal(_ready);
    while (1) @autoreleasepool { [_loop runMode:NSDefaultRunLoopMode beforeDate:[NSDate distantFuture]]; }
}
@end
static NSRunLoop *protocol_loop(void) {
    static BNProtocolThread *thread;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        thread = [BNProtocolThread new];
        thread.name = @"com.apple.CFNetwork.CustomProtocols";
        thread->_ready = dispatch_semaphore_create(0);
        [thread start];
        dispatch_semaphore_wait(thread->_ready, DISPATCH_TIME_FOREVER);
    });
    return thread->_loop;
}

@implementation BNProtocolEvent
@end

@implementation BNProtocolRun {
    NSURLProtocol *_protocol;
    NSMutableArray<BNProtocolEvent *> *_events;
    dispatch_semaphore_t _available;
    BOOL _stopped;
}
- (instancetype)initWithClass:(Class)c task:(NSURLSessionTask *)task {
    if ((self = [super init])) {
        _events = [NSMutableArray array];
        _available = dispatch_semaphore_create(0);
        _protocol = [c instancesRespondToSelector:@selector(initWithTask:cachedResponse:client:)] &&
                            [c instanceMethodForSelector:@selector(initWithTask:cachedResponse:client:)] !=
                                [NSURLProtocol instanceMethodForSelector:@selector(initWithTask:cachedResponse:client:)]
                        ? [[c alloc] initWithTask:task cachedResponse:nil client:self]
                        : [[c alloc] initWithRequest:[c canonicalRequestForRequest:task.currentRequest] cachedResponse:nil client:self];
    }
    return self;
}
- (void)start {
    NSURLProtocol *p = _protocol;
    [protocol_loop() performBlock:^{ [p startLoading]; }];
}
- (void)stop {
    NSURLProtocol *p = _protocol;
    @synchronized(_events) {
        if (_stopped) return;
        _stopped = YES;
        [_events removeAllObjects];
    }
    /* The protocol holds its client, which is this, until it has stopped. */
    [protocol_loop() performBlock:^{
        [p stopLoading];
        self->_protocol = nil;
    }];
}
- (void)interrupt { dispatch_semaphore_signal(_available); }
- (BNProtocolEvent *)nextWithin:(NSTimeInterval)seconds {
    if (dispatch_semaphore_wait(_available, seconds > 0 ? dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC))
                                                        : DISPATCH_TIME_FOREVER)) {
        BNProtocolEvent *e = [BNProtocolEvent new];
        e->kind = BNProtocolTimedOut;
        return e;
    }
    @synchronized(_events) {
        BNProtocolEvent *e = _events.firstObject;
        if (e) [_events removeObjectAtIndex:0];
        return e;
    }
}
- (void)add:(BNProtocolEventKind)kind object:(id)object response:(NSURLResponse *)response {
    BNProtocolEvent *e = [BNProtocolEvent new];
    e->kind = kind;
    e->object = object;
    e->response = response;
    @synchronized(_events) {
        if (_stopped) return;
        [_events addObject:e];
    }
    dispatch_semaphore_signal(_available);
}

- (void)URLProtocol:(NSURLProtocol *)p wasRedirectedToRequest:(NSURLRequest *)request redirectResponse:(NSURLResponse *)response {
    [self add:BNProtocolRedirected object:[request copy] response:response];
}
- (void)URLProtocol:(NSURLProtocol *)p cachedResponseIsValid:(NSCachedURLResponse *)cached {
    [self add:BNProtocolResponse object:nil response:cached.response];
    [self add:BNProtocolData object:cached.data response:nil];
}
- (void)URLProtocol:(NSURLProtocol *)p didReceiveResponse:(NSURLResponse *)response cacheStoragePolicy:(NSURLCacheStoragePolicy)policy {
    [self add:BNProtocolResponse object:nil response:response];
}
- (void)URLProtocol:(NSURLProtocol *)p didLoadData:(NSData *)data { [self add:BNProtocolData object:[data copy] response:nil]; }
- (void)URLProtocolDidFinishLoading:(NSURLProtocol *)p { [self add:BNProtocolFinished object:nil response:nil]; }
- (void)URLProtocol:(NSURLProtocol *)p didFailWithError:(NSError *)error { [self add:BNProtocolFailed object:error response:nil]; }
- (void)URLProtocol:(NSURLProtocol *)p didReceiveAuthenticationChallenge:(NSURLAuthenticationChallenge *)challenge {
    [self add:BNProtocolChallenged object:challenge response:nil];
}
- (void)URLProtocol:(NSURLProtocol *)p didCancelAuthenticationChallenge:(NSURLAuthenticationChallenge *)challenge {
    @synchronized(_events) {
        for (NSUInteger i = _events.count; i--;)
            if (_events[i]->object == challenge) [_events removeObjectAtIndex:i];
    }
}
/* The delegate's answer goes to the challenge's sender on the protocol's thread. */
- (void)answer:(NSURLAuthenticationChallenge *)challenge disposition:(NSURLSessionAuthChallengeDisposition)disposition
    credential:(NSURLCredential *)credential {
    id<NSURLAuthenticationChallengeSender> sender = challenge.sender;
    [protocol_loop() performBlock:^{
        switch (disposition) {
        case NSURLSessionAuthChallengeUseCredential:
            if (credential) [sender useCredential:credential forAuthenticationChallenge:challenge];
            else [sender continueWithoutCredentialForAuthenticationChallenge:challenge];
            break;
        case NSURLSessionAuthChallengeCancelAuthenticationChallenge: [sender cancelAuthenticationChallenge:challenge]; break;
        case NSURLSessionAuthChallengeRejectProtectionSpace:
            if ([sender respondsToSelector:@selector(rejectProtectionSpaceAndContinueWithChallenge:)]) {
                [sender rejectProtectionSpaceAndContinueWithChallenge:challenge];
                break;
            } /* fall through */
        default:
            if ([sender respondsToSelector:@selector(performDefaultHandlingForAuthenticationChallenge:)])
                [sender performDefaultHandlingForAuthenticationChallenge:challenge];
            else if (challenge.proposedCredential && !challenge.previousFailureCount)
                [sender useCredential:(NSURLCredential *)challenge.proposedCredential forAuthenticationChallenge:challenge];
            else [sender continueWithoutCredentialForAuthenticationChallenge:challenge];
        }
    }];
}
@end
