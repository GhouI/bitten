/* NSURLSession.
 *
 * A task runs on a thread of its own, once its host has a connection to
 * spare (HTTPMaximumConnectionsPerHost). HTTP, HTTPS, file and FTP transfers
 * go to the host's libcurl (bitten_http_perform, src/frameworks/urlsession);
 * data: URLs are decoded here. Redirects are followed here, one hop at a
 * time, so the delegate can see and change them; cookies are added from
 * and stored to the session's cookie storage. Everything the app sees
 * (completion handlers and delegate calls) runs on the session's delegate
 * queue, in order. WebSocket tasks keep a reader running from the opening
 * handshake until the connection closes, queueing messages for receive. */
#import "NSURLSessionInternal.h"

const int64_t NSURLSessionTransferSizeUnknown = -1LL;
NSString *const NSURLErrorBackgroundTaskCancelledReasonKey = @"NSURLErrorBackgroundTaskCancelledReasonKey";
NSString *const NSURLSessionDownloadTaskResumeData = @"NSURLSessionDownloadTaskResumeData";
NSString *const NSURLErrorNetworkUnavailableReasonKey = @"NSURLErrorNetworkUnavailableReasonKey";

/* The connections a session has to one host, and who waits for one. */
@interface BNWaitingTask : NSObject {
@public
    NSURLSessionTask *task;
    void (^ready)(BOOL);
    dispatch_source_t timer; /* or NULL */
}
@end
@implementation BNWaitingTask
/* Its turn, or not; called once it is on no list. */
- (void)answer:(BOOL)connected {
    if (timer) {
        dispatch_source_cancel(timer);
        dispatch_release(timer);
        timer = NULL;
    }
    ready(connected);
}
@end
@interface BNHostConnections : NSObject {
@public
    NSInteger open;
    BOOL shared;
    NSMutableArray<BNWaitingTask *> *waiting;
}
@end
@implementation BNHostConnections
@end

@implementation NSURLSession {
    NSMutableDictionary<NSString *, BNHostConnections *> *_hosts;
    dispatch_queue_t _starter;
    id<NSURLSessionDelegate> _delegate;
    NSOperationQueue *_queue;
    NSMutableArray<NSURLSessionTask *> *_tasks;
    NSString *_sessionDescription;
    BOOL _invalidating, _invalid;
}
+ (NSURLSession *)sharedSession {
    static NSURLSession *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        s = [NSURLSession sessionWithConfiguration:[NSURLSessionConfiguration defaultSessionConfiguration]];
        s->_usesRegisteredProtocols = YES;
    });
    return s;
}
+ (NSURLSession *)sessionWithConfiguration:(NSURLSessionConfiguration *)c {
    return [self sessionWithConfiguration:c delegate:nil delegateQueue:nil];
}
+ (NSURLSession *)sessionWithConfiguration:(NSURLSessionConfiguration *)c delegate:(id<NSURLSessionDelegate>)d
                             delegateQueue:(NSOperationQueue *)q {
    NSURLSession *s = [self new];
    s->_configuration = [c copy] ?: [NSURLSessionConfiguration defaultSessionConfiguration];
    s->_delegate = d;
    if (!q) {
        q = [NSOperationQueue new];
        q.maxConcurrentOperationCount = 1;
        q.name = @"NSURLSession delegate queue";
    }
    s->_queue = q;
    s->_tasks = [NSMutableArray array];
    s->_hosts = [NSMutableDictionary dictionary];
    s->_starter = dispatch_queue_create("com.apple.NSURLSession-work", DISPATCH_QUEUE_SERIAL);
    return s;
}
- (void)dealloc {
    if (_starter) dispatch_release(_starter);
}
- (NSOperationQueue *)delegateQueue { return _queue; }
- (id<NSURLSessionDelegate>)delegate { return _delegate; }
- (id)_bn_delegate { return _delegate; }
- (NSURLSessionConfiguration *)configuration { return [_configuration copy]; }
- (NSString *)sessionDescription { return _sessionDescription; }
- (void)setSessionDescription:(NSString *)d { _sessionDescription = [d copy]; }
- (void)_bn_onDelegateQueue:(void (^)(void))block { [_queue addOperationWithBlock:block]; }

- (void)_bn_start:(void (^)(void))block { dispatch_async(_starter, block); }
- (void)_bn_connect:(NSURLSessionTask *)task to:(NSString *)host ready:(void (^)(BOOL))ready {
    BOOL now = NO;
    @synchronized(_hosts) {
        /* cancel() sets this before it looks for the task here */
        if (!task->_cancelled) {
            BNHostConnections *h = _hosts[host];
            if (!h) h = _hosts[host] = [BNHostConnections new];
            if (h->shared || h->open < MAX(_configuration.HTTPMaximumConnectionsPerHost, 1)) {
                h->open++;
                now = YES;
            } else {
                BNWaitingTask *w = [BNWaitingTask new];
                w->task = task;
                w->ready = [ready copy];
                if (!h->waiting) h->waiting = [NSMutableArray array];
                [h->waiting addObject:w];
                if (task->_deadline) {
                    __weak NSURLSession *session = self;
                    __weak NSURLSessionTask *late = task;
                    w->timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_global_queue(0, 0));
                    dispatch_source_set_timer(w->timer, dispatch_time(DISPATCH_TIME_NOW,
                                                  (int64_t)(MAX(task->_deadline.timeIntervalSinceNow, 0) * NSEC_PER_SEC)),
                                              DISPATCH_TIME_FOREVER, 0);
                    dispatch_source_set_event_handler(w->timer, ^{
                        NSURLSessionTask *t = late;
                        if (t) [session _bn_stopWaiting:t];
                    });
                    dispatch_resume(w->timer);
                }
                return;
            }
        }
    }
    ready(now);
}
/* Gives free connections to who has the highest priority, then to who came
 * first. Called with _hosts locked; whom it returns is to be answered. */
- (NSArray<BNWaitingTask *> *)_bn_nextAt:(BNHostConnections *)h {
    NSMutableArray *next = [NSMutableArray array];
    while (h->waiting.count && (h->shared || h->open < MAX(_configuration.HTTPMaximumConnectionsPerHost, 1))) {
        BNWaitingTask *best = nil;
        for (BNWaitingTask *w in h->waiting)
            if (!best || w->task->_priority > best->task->_priority) best = w;
        [h->waiting removeObjectIdenticalTo:best];
        h->open++;
        [next addObject:best];
    }
    return next;
}
- (void)_bn_disconnect:(NSString *)host {
    NSArray<BNWaitingTask *> *next;
    @synchronized(_hosts) {
        BNHostConnections *h = _hosts[host];
        h->open--;
        next = [self _bn_nextAt:h];
        if (!h->open && !h->shared) [_hosts removeObjectForKey:host];
    }
    for (BNWaitingTask *w in next) [w answer:YES];
}
- (void)_bn_host:(NSString *)host sharesConnections:(BOOL)shares {
    NSArray<BNWaitingTask *> *next;
    @synchronized(_hosts) {
        BNHostConnections *h = _hosts[host];
        h->shared = shares;
        next = [self _bn_nextAt:h];
    }
    for (BNWaitingTask *w in next) [w answer:YES];
}
- (void)_bn_stopWaiting:(NSURLSessionTask *)task {
    BNWaitingTask *found = nil;
    @synchronized(_hosts) {
        for (BNHostConnections *h in _hosts.objectEnumerator) {
            for (BNWaitingTask *w in h->waiting)
                if (w->task == task) found = w;
            if (found) {
                [h->waiting removeObjectIdenticalTo:found];
                break;
            }
        }
    }
    [found answer:NO];
}

- (id)_bn_add:(NSURLSessionTask *)t {
    BOOL over;
    @synchronized(self) {
        over = _invalidating;
        if (!over) [_tasks addObject:t];
    }
    if (over) [NSException raise:NSGenericException format:@"Task created in a session that has been invalidated"];
    id<NSURLSessionTaskDelegate> d = (id)_delegate;
    if ([d respondsToSelector:@selector(URLSession:didCreateTask:)]) [d URLSession:self didCreateTask:t];
    return t;
}
- (void)_bn_taskFinished:(NSURLSessionTask *)t {
    BOOL done;
    @synchronized(self) {
        [_tasks removeObjectIdenticalTo:t];
        done = _invalidating && !_tasks.count && !_invalid;
        if (done) _invalid = YES;
    }
    if (done) [self _bn_invalidated];
}
- (void)_bn_invalidated {
    id d = _delegate;
    [self _bn_onDelegateQueue:^{
        if ([d respondsToSelector:@selector(URLSession:didBecomeInvalidWithError:)]) [d URLSession:self didBecomeInvalidWithError:nil];
        self->_delegate = nil;
    }];
}
- (void)finishTasksAndInvalidate {
    if (self == [NSURLSession sharedSession]) return;
    BOOL now;
    @synchronized(self) {
        _invalidating = YES;
        now = !_tasks.count && !_invalid;
        if (now) _invalid = YES;
    }
    if (now) [self _bn_invalidated];
}
- (void)invalidateAndCancel {
    if (self == [NSURLSession sharedSession]) return;
    NSArray *tasks;
    @synchronized(self) {
        _invalidating = YES;
        tasks = [_tasks copy];
    }
    for (NSURLSessionTask *t in tasks) [t cancel];
    [self finishTasksAndInvalidate];
}
- (void)resetWithCompletionHandler:(void (^)(void))h {
    [_configuration.HTTPCookieStorage removeCookiesSinceDate:[NSDate distantPast]];
    [_configuration.URLCache removeAllCachedResponses];
    [self _bn_onDelegateQueue:h];
}
- (void)flushWithCompletionHandler:(void (^)(void))h { [self _bn_onDelegateQueue:h]; }
- (void)getTasksWithCompletionHandler:(void (^)(NSArray<NSURLSessionDataTask *> *, NSArray<NSURLSessionUploadTask *> *,
                                                NSArray<NSURLSessionDownloadTask *> *))h {
    NSArray *all;
    @synchronized(self) { all = [_tasks copy]; }
    NSMutableArray *data = [NSMutableArray array], *up = [NSMutableArray array], *down = [NSMutableArray array];
    for (id t in all) {
        if ([t isKindOfClass:[NSURLSessionUploadTask class]]) [up addObject:t];
        else if ([t isKindOfClass:[NSURLSessionDataTask class]]) [data addObject:t];
        else if ([t isKindOfClass:[NSURLSessionDownloadTask class]]) [down addObject:t];
    }
    [self _bn_onDelegateQueue:^{ h(data, up, down); }];
}
- (void)getAllTasksWithCompletionHandler:(void (^)(NSArray<__kindof NSURLSessionTask *> *))h {
    NSArray *all;
    @synchronized(self) { all = [_tasks copy]; }
    [self _bn_onDelegateQueue:^{ h(all); }];
}

- (NSURLRequest *)_bn_request:(NSURLRequest *)r {
    if (r.cachePolicy == NSURLRequestUseProtocolCachePolicy && _configuration.requestCachePolicy != NSURLRequestUseProtocolCachePolicy) {
        NSMutableURLRequest *m = [r mutableCopy];
        m.cachePolicy = _configuration.requestCachePolicy;
        return m;
    }
    return r;
}

- (NSURLSessionDataTask *)dataTaskWithRequest:(NSURLRequest *)r {
    return [self _bn_add:[[NSURLSessionDataTask alloc] initWithBNSession:self request:[self _bn_request:r]]];
}
- (NSURLSessionDataTask *)dataTaskWithURL:(NSURL *)u { return [self dataTaskWithRequest:[NSURLRequest requestWithURL:u]]; }
- (NSURLSessionUploadTask *)uploadTaskWithRequest:(NSURLRequest *)r fromFile:(NSURL *)f {
    NSURLSessionUploadTask *t = [[NSURLSessionUploadTask alloc] initWithBNSession:self request:[self _bn_request:r]];
    t->_uploadFile = f;
    return [self _bn_add:t];
}
- (NSURLSessionUploadTask *)uploadTaskWithRequest:(NSURLRequest *)r fromData:(NSData *)d {
    NSURLSessionUploadTask *t = [[NSURLSessionUploadTask alloc] initWithBNSession:self request:[self _bn_request:r]];
    t->_uploadData = d ? [d copy] : [NSData data];
    return [self _bn_add:t];
}
- (NSURLSessionUploadTask *)uploadTaskWithStreamedRequest:(NSURLRequest *)r {
    NSURLSessionUploadTask *t = [[NSURLSessionUploadTask alloc] initWithBNSession:self request:[self _bn_request:r]];
    t->_uploadStreamed = YES;
    return [self _bn_add:t];
}
- (NSURLSessionDownloadTask *)downloadTaskWithRequest:(NSURLRequest *)r {
    return [self _bn_add:[[NSURLSessionDownloadTask alloc] initWithBNSession:self request:[self _bn_request:r]]];
}
- (NSURLSessionDownloadTask *)downloadTaskWithURL:(NSURL *)u { return [self downloadTaskWithRequest:[NSURLRequest requestWithURL:u]]; }
- (NSURLSessionDownloadTask *)downloadTaskWithResumeData:(NSData *)d {
    NSURL *u = [NSURL URLWithString:@"about:blank"];
    return [self downloadTaskWithURL:u];
}
- (NSURLSessionWebSocketTask *)webSocketTaskWithURL:(NSURL *)u { return [self webSocketTaskWithURL:u protocols:@[]]; }
- (NSURLSessionWebSocketTask *)webSocketTaskWithURL:(NSURL *)u protocols:(NSArray<NSString *> *)p {
    return [self _bn_add:[[NSURLSessionWebSocketTask alloc] initWithBNSession:self request:[NSURLRequest requestWithURL:u]
                                                                    protocols:p]];
}
- (NSURLSessionWebSocketTask *)webSocketTaskWithRequest:(NSURLRequest *)r {
    NSString *p = [r valueForHTTPHeaderField:@"Sec-WebSocket-Protocol"];
    NSMutableURLRequest *m = [r mutableCopy];
    [m setValue:nil forHTTPHeaderField:@"Sec-WebSocket-Protocol"];
    NSMutableArray *protocols = [NSMutableArray array];
    for (NSString *x in [p componentsSeparatedByString:@","] ?: @[]) {
        NSString *t = [x stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if (t.length) [protocols addObject:t];
    }
    return [self _bn_add:[[NSURLSessionWebSocketTask alloc] initWithBNSession:self request:m protocols:protocols]];
}

- (NSURLSessionDataTask *)dataTaskWithRequest:(NSURLRequest *)r completionHandler:(BNDataCompletion)h {
    NSURLSessionDataTask *t = [self dataTaskWithRequest:r];
    t->_dataCompletion = [h copy];
    return t;
}
- (NSURLSessionDataTask *)dataTaskWithURL:(NSURL *)u completionHandler:(BNDataCompletion)h {
    return [self dataTaskWithRequest:[NSURLRequest requestWithURL:u] completionHandler:h];
}
- (NSURLSessionUploadTask *)uploadTaskWithRequest:(NSURLRequest *)r fromFile:(NSURL *)f completionHandler:(BNDataCompletion)h {
    NSURLSessionUploadTask *t = [self uploadTaskWithRequest:r fromFile:f];
    t->_dataCompletion = [h copy];
    return t;
}
- (NSURLSessionUploadTask *)uploadTaskWithRequest:(NSURLRequest *)r fromData:(NSData *)d completionHandler:(BNDataCompletion)h {
    NSURLSessionUploadTask *t = [self uploadTaskWithRequest:r fromData:d ?: [NSData data]];
    t->_dataCompletion = [h copy];
    return t;
}
- (NSURLSessionDownloadTask *)downloadTaskWithRequest:(NSURLRequest *)r completionHandler:(BNDownloadCompletion)h {
    NSURLSessionDownloadTask *t = [self downloadTaskWithRequest:r];
    t->_downloadCompletion = [h copy];
    return t;
}
- (NSURLSessionDownloadTask *)downloadTaskWithURL:(NSURL *)u completionHandler:(BNDownloadCompletion)h {
    return [self downloadTaskWithRequest:[NSURLRequest requestWithURL:u] completionHandler:h];
}
@end
