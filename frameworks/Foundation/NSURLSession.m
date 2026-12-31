/* NSURLSession.
 *
 * A task runs on a background queue. HTTP, HTTPS, file and FTP transfers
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

@implementation NSURLSession {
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
    return s;
}
- (NSOperationQueue *)delegateQueue { return _queue; }
- (id<NSURLSessionDelegate>)delegate { return _delegate; }
- (id)_bn_delegate { return _delegate; }
- (NSURLSessionConfiguration *)configuration { return [_configuration copy]; }
- (NSString *)sessionDescription { return _sessionDescription; }
- (void)setSessionDescription:(NSString *)d { _sessionDescription = [d copy]; }
- (void)_bn_onDelegateQueue:(void (^)(void))block { [_queue addOperationWithBlock:block]; }

- (id)_bn_add:(NSURLSessionTask *)t {
    @synchronized(self) {
        if (_invalidating) {
            t->_state = NSURLSessionTaskStateCompleted;
            t->_sessionWhileRunning = nil;
            return t;
        }
        [_tasks addObject:t];
    }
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
