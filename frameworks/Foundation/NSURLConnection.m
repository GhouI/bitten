/* NSURLConnection and NSURLDownload, over NSURLSession. A connection tells
 * its delegate on the run loop it was started on, or on a queue. */
#import "NSURLSessionInternal.h"

/* What a delegate answers a challenge through. */
@interface BNConnectionChallenge : NSObject <NSURLAuthenticationChallengeSender> {
@public
    void (^_answer)(NSURLSessionAuthChallengeDisposition, NSURLCredential *);
}
@end

@interface NSURLConnection () <NSURLSessionDataDelegate>
@end
@implementation NSURLConnection {
    id _delegate;                 /* kept while the connection loads */
    NSURLRequest *_original;
    NSURLSession *_session;
    NSURLSessionDataTask *_task;
    NSMutableArray *_places;      /* pairs of a run loop and a mode */
    NSOperationQueue *_queue;
    BOOL _over;
}
+ (NSData *)sendSynchronousRequest:(NSURLRequest *)request returningResponse:(NSURLResponse **)response error:(NSError **)error {
    __block NSData *outData = nil;
    __block NSURLResponse *outResp = nil;
    __block NSError *outErr = nil;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    [[[NSURLSession sharedSession] dataTaskWithRequest:request completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
        outData = d;
        outResp = r;
        outErr = e;
        dispatch_semaphore_signal(sem);
    }] resume];
    dispatch_semaphore_wait(sem, DISPATCH_TIME_FOREVER);
    if (response) *response = outResp;
    if (error) *error = outErr;
    return outData;
}
+ (void)sendAsynchronousRequest:(NSURLRequest *)request queue:(NSOperationQueue *)queue
              completionHandler:(void (^)(NSURLResponse *, NSData *, NSError *))handler {
    [[[NSURLSession sharedSession] dataTaskWithRequest:request completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
        [queue addOperationWithBlock:^{ handler(r, e ? nil : d, e); }];
    }] resume];
}
+ (NSURLConnection *)connectionWithRequest:(NSURLRequest *)request delegate:(id)delegate {
    return [[self alloc] initWithRequest:request delegate:delegate];
}
+ (BOOL)canHandleRequest:(NSURLRequest *)request {
    return [@[ @"http", @"https", @"file", @"data" ] containsObject:request.URL.scheme.lowercaseString ?: @""] ||
           BNRegisteredProtocolHandles(request);
}
- (instancetype)initWithRequest:(NSURLRequest *)request delegate:(id)delegate {
    return [self initWithRequest:request delegate:delegate startImmediately:YES];
}
- (instancetype)initWithRequest:(NSURLRequest *)request delegate:(id)delegate startImmediately:(BOOL)startImmediately {
    if ((self = [super init])) {
        _original = [request copy];
        _delegate = delegate;
        _places = [NSMutableArray array];
        if (startImmediately) [self start];
    }
    return self;
}
- (NSURLRequest *)originalRequest { return _original; }
- (NSURLRequest *)currentRequest { return _task.currentRequest ?: _original; }
- (void)scheduleInRunLoop:(NSRunLoop *)runLoop forMode:(NSRunLoopMode)mode {
    @synchronized(self) { [_places addObject:@[ runLoop, mode ]]; }
}
- (void)unscheduleFromRunLoop:(NSRunLoop *)runLoop forMode:(NSRunLoopMode)mode {
    @synchronized(self) {
        for (NSArray *place in [_places copy])
            if (place[0] == runLoop && [place[1] isEqualToString:mode]) [_places removeObjectIdenticalTo:place];
    }
}
- (void)setDelegateQueue:(NSOperationQueue *)queue { _queue = queue; }

/* Runs a block where the delegate is told, unless the connection was
 * cancelled by then: the block is given whether it was. */
- (void)_bn_tell:(void (^)(BOOL cancelled))block {
    void (^told)(void) = ^{ block(self->_over); };
    if (_queue) {
        [_queue addOperationWithBlock:told];
        return;
    }
    NSArray *places;
    @synchronized(self) { places = [_places copy]; }
    __block BOOL done = NO; /* scheduled in several modes, it runs in the first there is */
    NSMutableDictionary *modes = [NSMutableDictionary dictionary];
    for (NSArray *place in places) {
        if (place[0] != places[0][0]) continue; /* all on one loop, in order */
        modes[place[1]] = @YES;
    }
    if (!places.count) return;
    CFRunLoopRef loop = (__bridge CFRunLoopRef)places[0][0];
    CFRunLoopPerformBlock(loop, (__bridge CFTypeRef)modes.allKeys, ^{
        if (done) return;
        done = YES;
        told();
    });
    CFRunLoopWakeUp(loop);
}
- (void)start {
    if (_task || _over) return;
    if (!_queue && !_places.count) [self scheduleInRunLoop:[NSRunLoop currentRunLoop] forMode:NSDefaultRunLoopMode];
    NSOperationQueue *serial = [NSOperationQueue new];
    serial.maxConcurrentOperationCount = 1;
    _session = [NSURLSession sessionWithConfiguration:[NSURLSessionConfiguration defaultSessionConfiguration]
                                             delegate:self delegateQueue:serial];
    _session->_usesRegisteredProtocols = YES;
    if (![_delegate respondsToSelector:@selector(connection:willSendRequest:redirectResponse:)]) {
        [self _bn_send:_original];
        return;
    }
    [self _bn_tell:^(BOOL cancelled) {
        if (cancelled) return;
        NSURLRequest *request = [self->_delegate connection:self willSendRequest:self->_original redirectResponse:nil];
        if (request) [self _bn_send:request];
        else [self cancel];
    }];
}
- (void)_bn_send:(NSURLRequest *)request {
    _task = [_session dataTaskWithRequest:request];
    [_task resume];
}
- (void)_bn_end {
    _over = YES;
    [_session finishTasksAndInvalidate]; /* which drops this object, the session's delegate */
    _delegate = nil;
}
- (void)cancel {
    if (_over) return;
    [_task cancel];
    [self _bn_end];
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response
        newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest *))handler {
    [self _bn_tell:^(BOOL cancelled) {
        if (cancelled || ![self->_delegate respondsToSelector:@selector(connection:willSendRequest:redirectResponse:)]) {
            handler(cancelled ? nil : request);
            return;
        }
        NSURLRequest *next = [self->_delegate connection:self willSendRequest:request redirectResponse:response];
        /* refused, the redirect is the answer */
        if (!next && !self->_over && [self->_delegate respondsToSelector:@selector(connection:didReceiveResponse:)])
            [self->_delegate connection:self didReceiveResponse:response];
        handler(self->_over ? nil : next);
    }];
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didReceiveChallenge:(NSURLAuthenticationChallenge *)challenge
    completionHandler:(void (^)(NSURLSessionAuthChallengeDisposition, NSURLCredential *))handler {
    [self _bn_tell:^(BOOL cancelled) {
        if (cancelled || ![self->_delegate respondsToSelector:@selector(connection:willSendRequestForAuthenticationChallenge:)]) {
            handler(cancelled ? NSURLSessionAuthChallengeCancelAuthenticationChallenge : NSURLSessionAuthChallengePerformDefaultHandling, nil);
            return;
        }
        BNConnectionChallenge *sender = [BNConnectionChallenge new];
        sender->_answer = [handler copy];
        [self->_delegate connection:self willSendRequestForAuthenticationChallenge:
            [[NSURLAuthenticationChallenge alloc] initWithAuthenticationChallenge:challenge sender:sender]];
    }];
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveResponse:(NSURLResponse *)response
    completionHandler:(void (^)(NSURLSessionResponseDisposition))handler {
    [self _bn_tell:^(BOOL cancelled) {
        if (!cancelled && [self->_delegate respondsToSelector:@selector(connection:didReceiveResponse:)])
            [self->_delegate connection:self didReceiveResponse:response];
        handler(self->_over ? NSURLSessionResponseCancel : NSURLSessionResponseAllow);
    }];
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data {
    [self _bn_tell:^(BOOL cancelled) {
        if (!cancelled && [self->_delegate respondsToSelector:@selector(connection:didReceiveData:)])
            [self->_delegate connection:self didReceiveData:data];
    }];
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didSendBodyData:(int64_t)bytes totalBytesSent:(int64_t)sent
    totalBytesExpectedToSend:(int64_t)expected {
    [self _bn_tell:^(BOOL cancelled) {
        SEL selector = @selector(connection:didSendBodyData:totalBytesWritten:totalBytesExpectedToWrite:);
        if (!cancelled && [self->_delegate respondsToSelector:selector])
            [self->_delegate connection:self didSendBodyData:(NSInteger)bytes totalBytesWritten:(NSInteger)sent
              totalBytesExpectedToWrite:(NSInteger)expected];
    }];
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    [self _bn_tell:^(BOOL cancelled) {
        if (cancelled) return;
        id delegate = self->_delegate;
        [self _bn_end];
        if (error && [delegate respondsToSelector:@selector(connection:didFailWithError:)]) [delegate connection:self didFailWithError:error];
        if (!error && [delegate respondsToSelector:@selector(connectionDidFinishLoading:)]) [delegate connectionDidFinishLoading:self];
    }];
}
@end

@implementation BNConnectionChallenge
- (void)answer:(NSURLSessionAuthChallengeDisposition)disposition with:(NSURLCredential *)credential {
    void (^answer)(NSURLSessionAuthChallengeDisposition, NSURLCredential *);
    @synchronized(self) {
        answer = _answer;
        _answer = nil;
    }
    if (answer) answer(disposition, credential);
}
- (void)useCredential:(NSURLCredential *)credential forAuthenticationChallenge:(NSURLAuthenticationChallenge *)challenge {
    [self answer:NSURLSessionAuthChallengeUseCredential with:credential];
}
- (void)continueWithoutCredentialForAuthenticationChallenge:(NSURLAuthenticationChallenge *)challenge {
    [self answer:NSURLSessionAuthChallengeUseCredential with:nil];
}
- (void)cancelAuthenticationChallenge:(NSURLAuthenticationChallenge *)challenge {
    [self answer:NSURLSessionAuthChallengeCancelAuthenticationChallenge with:nil];
}
- (void)performDefaultHandlingForAuthenticationChallenge:(NSURLAuthenticationChallenge *)challenge {
    [self answer:NSURLSessionAuthChallengePerformDefaultHandling with:nil];
}
- (void)rejectProtectionSpaceAndContinueWithChallenge:(NSURLAuthenticationChallenge *)challenge {
    [self answer:NSURLSessionAuthChallengeRejectProtectionSpace with:nil];
}
@end

/* A connection whose bytes go to a file that the delegate names. */
@interface NSURLDownload () <NSURLConnectionDataDelegate>
@end
@implementation NSURLDownload {
    id _delegate;
    NSURLRequest *_request;
    NSURLConnection *_connection;
    NSString *_destination;
    BOOL _overwrite, _created;
    NSFileHandle *_file;
}
- (instancetype)initWithRequest:(NSURLRequest *)request delegate:(id)delegate {
    if ((self = [super init])) {
        _request = [request copy];
        _delegate = delegate;
        _deletesFileUponFailure = YES;
        _connection = [[NSURLConnection alloc] initWithRequest:request delegate:self startImmediately:YES];
        CFRunLoopRef loop = CFRunLoopGetCurrent();
        CFRunLoopPerformBlock(loop, kCFRunLoopDefaultMode, ^{
            if (self->_connection && [self->_delegate respondsToSelector:@selector(downloadDidBegin:)]) [self->_delegate downloadDidBegin:self];
        });
        CFRunLoopWakeUp(loop);
    }
    return self;
}
- (NSURLRequest *)request { return _request; }
- (NSData *)resumeData { return nil; } /* a download cannot be taken up again */
- (void)setDestination:(NSString *)path allowOverwrite:(BOOL)allowOverwrite {
    if (_created) return;
    _destination = [path copy];
    _overwrite = allowOverwrite;
}
- (void)_bn_end:(BOOL)failed {
    [_file closeFile];
    _file = nil;
    if (failed && _created && _deletesFileUponFailure) unlink(_destination.fileSystemRepresentation);
    _connection = nil;
    _delegate = nil;
}
- (void)cancel {
    if (!_connection) return;
    [_connection cancel];
    [self _bn_end:YES];
}
- (void)_bn_fail:(NSError *)error {
    id delegate = _delegate;
    [_connection cancel];
    [self _bn_end:YES];
    if ([delegate respondsToSelector:@selector(download:didFailWithError:)]) [delegate download:self didFailWithError:error];
}
/* A name that is taken gets a number, unless the delegate allows it. */
- (BOOL)_bn_create {
    NSFileManager *files = [NSFileManager defaultManager];
    NSString *stem = _destination.stringByDeletingPathExtension, *extension = _destination.pathExtension;
    for (int i = 1; !_overwrite && [files fileExistsAtPath:_destination]; i++) {
        NSString *next = [NSString stringWithFormat:@"%@-%d", stem, i];
        _destination = extension.length ? [next stringByAppendingPathExtension:extension] : next;
    }
    _created = [files createFileAtPath:_destination contents:nil attributes:nil];
    _file = _created ? [NSFileHandle fileHandleForWritingAtPath:_destination] : nil;
    if (!_file) {
        [self _bn_fail:BNURLError(NSURLErrorCannotCreateFile, _request.URL, nil)];
        return NO;
    }
    if ([_delegate respondsToSelector:@selector(download:didCreateDestination:)]) [_delegate download:self didCreateDestination:_destination];
    return _file != nil;
}
- (NSURLRequest *)connection:(NSURLConnection *)connection willSendRequest:(NSURLRequest *)request redirectResponse:(NSURLResponse *)response {
    if (![_delegate respondsToSelector:@selector(download:willSendRequest:redirectResponse:)]) return request;
    return [_delegate download:self willSendRequest:request redirectResponse:response];
}
- (void)connection:(NSURLConnection *)connection didReceiveResponse:(NSURLResponse *)response {
    if ([_delegate respondsToSelector:@selector(download:didReceiveResponse:)]) [_delegate download:self didReceiveResponse:response];
    if (!_connection || _created) return;
    NSString *name = response.suggestedFilename ?: @"Unknown";
    if (!_destination && [_delegate respondsToSelector:@selector(download:decideDestinationWithSuggestedFilename:)])
        [_delegate download:self decideDestinationWithSuggestedFilename:name];
    if (!_connection) return;
    if (!_destination) { /* the delegate named none: the user's downloads folder */
        NSString *folder = NSSearchPathForDirectoriesInDomains(NSDownloadsDirectory, NSUserDomainMask, YES).firstObject;
        _destination = [folder stringByAppendingPathComponent:name];
    }
    [self _bn_create];
}
- (void)connection:(NSURLConnection *)connection didReceiveData:(NSData *)data {
    if (!_file) return;
    if (![_file writeData:data error:NULL]) {
        [self _bn_fail:BNURLError(NSURLErrorCannotWriteToFile, _request.URL, nil)];
        return;
    }
    if ([_delegate respondsToSelector:@selector(download:didReceiveDataOfLength:)]) [_delegate download:self didReceiveDataOfLength:data.length];
}
- (void)connectionDidFinishLoading:(NSURLConnection *)connection {
    id delegate = _delegate;
    [self _bn_end:NO];
    if ([delegate respondsToSelector:@selector(downloadDidFinish:)]) [delegate downloadDidFinish:self];
}
- (void)connection:(NSURLConnection *)connection didFailWithError:(NSError *)error { [self _bn_fail:error]; }
@end
