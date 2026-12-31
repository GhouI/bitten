/* What every NSURLSession task has: its state, starting and cancelling, the
 * metrics and errors it reports, and delivering its outcome. */
#import "NSURLSessionInternal.h"
#include <pthread.h>

const float NSURLSessionTaskPriorityDefault = 0.5f, NSURLSessionTaskPriorityLow = 0.25f,
            NSURLSessionTaskPriorityHigh = 0.75f;

/* ---- metrics ---- */

@implementation NSURLSessionTaskTransactionMetrics
- (NSURLRequest *)request { return _request; }
- (NSURLResponse *)response { return _response; }
- (NSDate *)fetchStartDate { return _fetchStart; }
- (NSDate *)domainLookupStartDate { return _lookupStart; }
- (NSDate *)domainLookupEndDate { return _lookupEnd; }
- (NSDate *)connectStartDate { return _connectStart; }
- (NSDate *)secureConnectionStartDate { return _tlsStart; }
- (NSDate *)secureConnectionEndDate { return _tlsEnd; }
- (NSDate *)connectEndDate { return _connectEnd; }
- (NSDate *)requestStartDate { return _requestStart; }
- (NSDate *)requestEndDate { return _requestEnd; }
- (NSDate *)responseStartDate { return _responseStart; }
- (NSDate *)responseEndDate { return _responseEnd; }
- (NSString *)networkProtocolName { return _protocolName; }
- (BOOL)isProxyConnection { return NO; }
- (BOOL)isReusedConnection { return NO; }
- (NSURLSessionTaskMetricsResourceFetchType)resourceFetchType {
    return _protocolName ? NSURLSessionTaskMetricsResourceFetchTypeNetworkLoad : NSURLSessionTaskMetricsResourceFetchTypeLocalCache;
}
- (int64_t)countOfRequestHeaderBytesSent { return _headerSent; }
- (int64_t)countOfRequestBodyBytesSent { return _bodySent; }
- (int64_t)countOfRequestBodyBytesBeforeEncoding { return _bodySent; }
- (int64_t)countOfResponseHeaderBytesReceived { return _headerReceived; }
- (int64_t)countOfResponseBodyBytesReceived { return _bodyReceived; }
- (int64_t)countOfResponseBodyBytesAfterDecoding { return _bodyReceived; }
- (NSString *)localAddress { return _localAddress; }
- (NSNumber *)localPort { return _localPort; }
- (NSString *)remoteAddress { return _remoteAddress; }
- (NSNumber *)remotePort { return _remotePort; }
- (NSNumber *)negotiatedTLSProtocolVersion { return _tlsVersion; }
- (NSNumber *)negotiatedTLSCipherSuite { return _tlsCipher; }
- (BOOL)isCellular { return NO; }
- (BOOL)isExpensive { return NO; }
- (BOOL)isConstrained { return NO; }
- (BOOL)isMultipath { return NO; }
- (NSURLSessionTaskMetricsDomainResolutionProtocol)domainResolutionProtocol {
    return NSURLSessionTaskMetricsDomainResolutionProtocolUDP;
}
@end

@implementation NSURLSessionTaskMetrics
- (NSArray<NSURLSessionTaskTransactionMetrics *> *)transactionMetrics { return [_transactions copy] ?: @[]; }
- (NSUInteger)redirectCount { return _redirects; }
@end

NSURLSessionTaskTransactionMetrics *BNTransactionMetrics(NSURLRequest *req, NSURLResponse *resp, NSDate *start,
                                                       const bn_http_result *r) {
    NSURLSessionTaskTransactionMetrics *m = [NSURLSessionTaskTransactionMetrics new];
    m->_request = req;
    m->_response = resp;
    m->_fetchStart = start;
    m->_lookupStart = start;
    m->_lookupEnd = [start dateByAddingTimeInterval:r->t_lookup];
    m->_connectStart = m->_lookupEnd;
    if (r->tls_version) {
        m->_tlsStart = [start dateByAddingTimeInterval:r->t_connect];
        m->_tlsEnd = [start dateByAddingTimeInterval:r->t_tls];
    }
    m->_connectEnd = [start dateByAddingTimeInterval:r->tls_version ? r->t_tls : r->t_connect];
    m->_requestStart = [start dateByAddingTimeInterval:r->t_request];
    m->_requestEnd = m->_requestStart;
    m->_responseStart = [start dateByAddingTimeInterval:r->t_first_byte];
    m->_responseEnd = [start dateByAddingTimeInterval:r->t_total];
    switch (r->http_version) {
    case 10: m->_protocolName = @"http/1.0"; break;
    case 11: m->_protocolName = @"http/1.1"; break;
    case 20: m->_protocolName = @"h2"; break;
    case 30: m->_protocolName = @"h3"; break;
    }
    if (r->local_ip[0]) m->_localAddress = @(r->local_ip);
    if (r->remote_ip[0]) m->_remoteAddress = @(r->remote_ip);
    if (r->local_port) m->_localPort = @(r->local_port);
    if (r->remote_port) m->_remotePort = @(r->remote_port);
    if (r->tls_version) m->_tlsVersion = @(r->tls_version);
    if (r->tls_cipher) m->_tlsCipher = @(r->tls_cipher);
    m->_headerSent = r->request_bytes;
    m->_bodySent = r->upload_bytes;
    m->_headerReceived = r->header_bytes;
    m->_bodyReceived = r->download_bytes;
    return m;
}

/* ---- errors ---- */

NSError *BNURLError(NSInteger code, NSURL *url, NSString *detail) {
    NSString *msg;
    switch (code) {
    case NSURLErrorCancelled: msg = @"cancelled"; break;
    case NSURLErrorTimedOut: msg = @"The request timed out."; break;
    case NSURLErrorCannotFindHost: msg = @"A server with the specified hostname could not be found."; break;
    case NSURLErrorCannotConnectToHost: msg = @"Could not connect to the server."; break;
    case NSURLErrorNetworkConnectionLost: msg = @"The network connection was lost."; break;
    case NSURLErrorNotConnectedToInternet: msg = @"The Internet connection appears to be offline."; break;
    case NSURLErrorBadURL: msg = @"bad URL"; break;
    case NSURLErrorUnsupportedURL: msg = @"unsupported URL"; break;
    case NSURLErrorSecureConnectionFailed: msg = @"An SSL error has occurred and a secure connection to the server cannot be made."; break;
    case NSURLErrorServerCertificateUntrusted: msg = @"The certificate for this server is invalid."; break;
    case NSURLErrorHTTPTooManyRedirects: msg = @"too many HTTP redirects"; break;
    case NSURLErrorBadServerResponse: msg = @"The server returned a bad response."; break;
    case NSURLErrorFileDoesNotExist: msg = @"The requested URL was not found on this server."; break;
    case NSURLErrorCannotDecodeContentData: msg = @"cannot decode content data"; break;
    default: msg = @"An unknown error occurred."; break;
    }
    NSMutableDictionary *info = [NSMutableDictionary dictionaryWithObject:msg forKey:NSLocalizedDescriptionKey];
    if (url) {
        info[NSURLErrorFailingURLErrorKey] = url;
        info[NSURLErrorFailingURLStringErrorKey] = url.absoluteString ?: @"";
    }
    if (detail.length) info[@"_bn_detail"] = detail;
    return [NSError errorWithDomain:NSURLErrorDomain code:code userInfo:info];
}

/* ---- tasks ---- */

static NSUInteger nextTaskID = 1;

static void *own_thread(void *arg) {
    void (^block)(void) = (__bridge_transfer void (^)(void))arg;
    pthread_setname_np("com.apple.CFNetwork.transfer");
    @autoreleasepool { block(); }
    return NULL;
}
int BNOnOwnThread(void (^block)(void)) {
    pthread_attr_t attr;
    pthread_attr_init(&attr);
    pthread_attr_setdetachstate(&attr, PTHREAD_CREATE_DETACHED);
    pthread_t thread;
    void *arg = (__bridge_retained void *)[block copy];
    int rc = pthread_create(&thread, &attr, own_thread, arg);
    pthread_attr_destroy(&attr);
    if (rc) CFRelease(arg);
    return rc;
}

@implementation NSURLSessionTask
- (instancetype)initWithBNSession:(NSURLSession *)s request:(NSURLRequest *)r {
    if ((self = [super init])) {
        /* a program may let go of the session before it starts the task */
        _session = _sessionWhileRunning = s;
        @synchronized([NSURLSessionTask class]) { _identifier = nextTaskID++; }
        _originalRequest = [r copy];
        _currentRequest = _originalRequest;
        _state = NSURLSessionTaskStateSuspended;
        _priority = NSURLSessionTaskPriorityDefault;
        _progress = [NSProgress progressWithTotalUnitCount:-1];
        _expectedReceive = NSURLSessionTransferSizeUnknown;
        _expectedSend = NSURLSessionTransferSizeUnknown;
    }
    return self;
}
- (id)copyWithZone:(NSZone *)zone { return self; }
- (NSUInteger)taskIdentifier { return _identifier; }
- (NSURLRequest *)originalRequest { return _originalRequest; }
- (NSURLRequest *)currentRequest { return _currentRequest; }
- (NSURLResponse *)response {
    @synchronized(self) { return _response; }
}
- (id<NSURLSessionTaskDelegate>)delegate { return _delegate; }
- (void)setDelegate:(id<NSURLSessionTaskDelegate>)d { _delegate = d; }
- (NSProgress *)progress { return _progress; }
- (NSDate *)earliestBeginDate { return _earliestBeginDate; }
- (void)setEarliestBeginDate:(NSDate *)d { _earliestBeginDate = [d copy]; }
- (int64_t)countOfBytesClientExpectsToSend { return _clientSend; }
- (void)setCountOfBytesClientExpectsToSend:(int64_t)n { _clientSend = n; }
- (int64_t)countOfBytesClientExpectsToReceive { return _clientReceive; }
- (void)setCountOfBytesClientExpectsToReceive:(int64_t)n { _clientReceive = n; }
- (int64_t)countOfBytesSent { return _sent; }
- (int64_t)countOfBytesReceived { return _received; }
- (int64_t)countOfBytesExpectedToSend { return _expectedSend; }
- (int64_t)countOfBytesExpectedToReceive { return _expectedReceive; }
- (NSString *)taskDescription { return _taskDescription; }
- (void)setTaskDescription:(NSString *)d { _taskDescription = [d copy]; }
- (NSURLSessionTaskState)state {
    @synchronized(self) { return _state; }
}
- (NSError *)error { return _error; }
- (float)priority { return _priority; }
- (void)setPriority:(float)p { _priority = p; }
- (BOOL)prefersIncrementalDelivery { return _incremental; }
- (void)setPrefersIncrementalDelivery:(BOOL)b { _incremental = b; }

- (void)resume {
    double delay;
    @synchronized(self) {
        if (_state != NSURLSessionTaskStateSuspended) return;
        _state = NSURLSessionTaskStateRunning;
        if (_started) return;
        _started = YES;
        delay = _earliestBeginDate ? _earliestBeginDate.timeIntervalSinceNow : 0;
        _awaitingDate = delay > 0;
    }
    if (delay > 0) {
        __weak NSURLSessionTask *waiting = self; /* its session keeps it; once cancelled, nothing need */
        dispatch_after(BNTimeAfter(delay), dispatch_get_global_queue(0, 0), ^{ [waiting _bn_dateCame]; });
    } else {
        [self _bn_go];
    }
}
- (void)_bn_dateCame {
    @synchronized(self) {
        if (!_awaitingDate) return; /* cancelled */
        _awaitingDate = NO;
    }
    [self _bn_go];
}
- (void)_bn_go {
    [_sessionWhileRunning _bn_start:^{ [self _bn_begin]; }];
}
/* Suspending pauses nothing already under way; it only delays a start. */
- (void)suspend {
    @synchronized(self) {
        if (_state == NSURLSessionTaskStateRunning && !_started) _state = NSURLSessionTaskStateSuspended;
    }
}
- (void)cancel {
    BOOL notStarted;
    void (^streamCancel)(void);
    @synchronized(self) {
        if (_state == NSURLSessionTaskStateCompleted || _state == NSURLSessionTaskStateCanceling) return;
        _cancelled = 1;
        notStarted = !_started || _awaitingDate;
        _awaitingDate = NO;
        _state = NSURLSessionTaskStateCanceling;
        streamCancel = _streamCancel;
        if (notStarted) _started = YES;
    }
    if (streamCancel) streamCancel();
    BNProtocolRun *run;
    NSCondition *asking;
    @synchronized(self) {
        run = _protocolRun;
        asking = _asking;
    }
    [run interrupt];
    [_sessionWhileRunning _bn_stopWaiting:self];
    [asking lock];
    [asking broadcast];
    [asking unlock];
    [_progress cancel];
    if (notStarted)
        dispatch_async(dispatch_get_global_queue(0, 0), ^{
            [self _bn_finishWithData:nil location:nil error:BNURLError(NSURLErrorCancelled, self->_currentRequest.URL, nil)];
        });
}
- (void)_bn_begin { [self _bn_runOnOwnThread]; }
- (void)_bn_runOnOwnThread {
    int rc = BNOnOwnThread(^{ [self _bn_run]; });
    if (rc) [self _bn_finishWithData:nil location:nil error:[NSError errorWithDomain:NSPOSIXErrorDomain code:rc userInfo:nil]];
}
- (void)_bn_run {}

/* The delegate to ask: the task's own, else the session's. */
- (id)_bn_delegateFor:(SEL)sel {
    if ([_delegate respondsToSelector:sel]) return _delegate;
    id d = [_sessionWhileRunning _bn_delegate];
    return [d respondsToSelector:sel] ? d : nil;
}
- (BOOL)_bn_ask:(void (^)(dispatch_block_t))question {
    NSURLSession *s = _sessionWhileRunning;
    NSCondition *asking = [NSCondition new];
    __block BOOL done = NO;
    @synchronized(self) { _asking = asking; }
    dispatch_block_t answered = ^{
        [asking lock];
        done = YES;
        [asking broadcast];
        [asking unlock];
    };
    [s _bn_onDelegateQueue:^{ question(answered); }];
    [asking lock];
    while (!done && !_cancelled) [asking wait];
    [asking unlock];
    @synchronized(self) { _asking = nil; }
    return !_cancelled;
}

- (void)_bn_giveBackConnection {
    NSString *host = _connectedTo;
    _connectedTo = nil;
    if (host) [_sessionWhileRunning _bn_disconnect:host];
}
/* Called on a worker thread with the outcome; delivers everything on the
 * delegate queue, then marks the task completed. */
- (void)_bn_finishWithData:(NSData *)data location:(NSURL *)location error:(NSError *)error {
    [self _bn_giveBackConnection];
    NSURLSession *s = _sessionWhileRunning;
    NSURLResponse *resp = self.response;
    void (^streamFinish)(NSURLResponse *, NSError *);
    @synchronized(self) {
        if (_streamFinish && _cancelled) error = BNURLError(NSURLErrorCancelled, _currentRequest.URL, nil);
        streamFinish = _streamFinish;
        _streamFinish = nil;
        _streamCancel = nil;
        _streamResponse = nil;
        _streamData = nil;
        _error = error;
        if (_state != NSURLSessionTaskStateCompleted) _state = NSURLSessionTaskStateCompleted;
    }
    if (streamFinish) streamFinish(resp, error);
    if (!error) {
        _progress.totalUnitCount = MAX(_received, 1);
        _progress.completedUnitCount = MAX(_received, 1);
    }
    [s _bn_onDelegateQueue:^{
        if (self->_dataCompletion) {
            self->_dataCompletion(error ? nil : (data ?: [NSData data]), resp, error);
            self->_dataCompletion = nil;
        } else if (self->_downloadCompletion) {
            self->_downloadCompletion(error ? nil : location, resp, error);
            self->_downloadCompletion = nil;
            if (location) [[NSFileManager defaultManager] removeItemAtPath:location.path error:NULL];
        } else {
            if (location && !error) {
                id d = [self _bn_delegateFor:@selector(URLSession:downloadTask:didFinishDownloadingToURL:)];
                [d URLSession:s downloadTask:(NSURLSessionDownloadTask *)self didFinishDownloadingToURL:location];
                [[NSFileManager defaultManager] removeItemAtPath:location.path error:NULL];
            }
            if (self->_metrics) {
                id d = [self _bn_delegateFor:@selector(URLSession:task:didFinishCollectingMetrics:)];
                [d URLSession:s task:self didFinishCollectingMetrics:self->_metrics];
            }
            id d = [self _bn_delegateFor:@selector(URLSession:task:didCompleteWithError:)];
            [d URLSession:s task:self didCompleteWithError:error];
        }
        [s _bn_taskFinished:self];
        self->_sessionWhileRunning = nil;
    }];
}
@end
