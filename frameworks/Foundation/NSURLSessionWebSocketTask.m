/* WebSocket tasks and their messages. */
#import "NSURLSessionInternal.h"
#include <stdlib.h>

@implementation NSURLSessionWebSocketMessage {
    NSURLSessionWebSocketMessageType _type;
    NSData *_data;
    NSString *_string;
}
- (instancetype)initWithData:(NSData *)d {
    if ((self = [super init])) {
        _type = NSURLSessionWebSocketMessageTypeData;
        _data = [d copy];
    }
    return self;
}
- (instancetype)initWithString:(NSString *)s {
    if ((self = [super init])) {
        _type = NSURLSessionWebSocketMessageTypeString;
        _string = [s copy];
    }
    return self;
}
- (NSURLSessionWebSocketMessageType)type { return _type; }
- (NSData *)data { return _data; }
- (NSString *)string { return _string; }
@end

typedef void (^BNWSReceive)(NSURLSessionWebSocketMessage *, NSError *);

@implementation NSURLSessionWebSocketTask {
    bn_ws *_ws;
    NSArray<NSString *> *_protocols;
    NSMutableArray<dispatch_block_t> *_outbox; /* sends not yet made */
    NSCondition *_writes;
    BOOL _writing; /* a thread is making them */
    NSMutableArray<NSURLSessionWebSocketMessage *> *_inbox;
    NSMutableArray<BNWSReceive> *_waiting;
    NSMutableArray *_pongs;
    NSError *_failure;
    NSInteger _maxSize;
    NSURLSessionWebSocketCloseCode _closeCode;
    NSData *_closeReason;
    BOOL _open, _closed;
}
- (instancetype)initWithBNSession:(NSURLSession *)s request:(NSURLRequest *)r protocols:(NSArray *)protocols {
    if ((self = [super initWithBNSession:s request:r])) {
        _protocols = [protocols copy];
        _outbox = [NSMutableArray array];
        _writes = [NSCondition new];
        _inbox = [NSMutableArray array];
        _waiting = [NSMutableArray array];
        _pongs = [NSMutableArray array];
        _maxSize = 1 << 20;
    }
    return self;
}
- (NSInteger)maximumMessageSize { return _maxSize; }
- (void)setMaximumMessageSize:(NSInteger)n { _maxSize = n; }
- (NSURLSessionWebSocketCloseCode)closeCode { return _closeCode; }
- (NSData *)closeReason { return _closeReason; }

/* Connects, then reads until the connection ends. */
- (void)_bn_run {
    NSURLSession *s = _sessionWhileRunning;
    NSURLSessionConfiguration *cfg = s->_configuration;
    NSURLRequest *req = _currentRequest;
    /* the request below points into these */
    __attribute__((objc_precise_lifetime)) NSMutableArray *lines = [NSMutableArray array];
    __attribute__((objc_precise_lifetime)) NSString *address = req.URL.absoluteString;
    NSDictionary *h = req.allHTTPHeaderFields;
    for (NSString *k in h) [lines addObject:[NSString stringWithFormat:@"%@: %@", k, h[k]]];
    if (!BNHeaderKey(h, @"User-Agent")) [lines addObject:[@"User-Agent: " stringByAppendingString:BNDefaultUserAgent()]];
    if (cfg.HTTPShouldSetCookies && cfg.HTTPCookieStorage && req.URL) {
        NSDictionary *c = [NSHTTPCookie requestHeaderFieldsWithCookies:[cfg.HTTPCookieStorage cookiesForURL:req.URL]];
        for (NSString *k in c) [lines addObject:[NSString stringWithFormat:@"%@: %@", k, c[k]]];
    }
    const char **hv = malloc(sizeof(char *) * (lines.count + 1));
    for (NSUInteger i = 0; i < lines.count; i++) hv[i] = [lines[i] UTF8String];
    bn_http_request r = {0};
    r.url = address.UTF8String;
    r.headers = hv;
    r.nheaders = (int)lines.count;
    r.timeout = req.timeoutInterval > 0 ? req.timeoutInterval : cfg.timeoutIntervalForRequest;
    r.tls_min = cfg.TLSMinimumSupportedProtocolVersion;
    r.tls_max = cfg.TLSMaximumSupportedProtocolVersion;
    bn_http_result res = {0};
    char *protocol = NULL;
    __attribute__((objc_precise_lifetime)) NSString *joined = [_protocols componentsJoinedByString:@", "];
    NSDate *start = [NSDate date];
    bn_ws *ws = _cancelled ? NULL : bitten_ws_open(&r, joined.length ? joined.UTF8String : NULL, &res, &protocol);
    free(hv);
    if (!ws) {
        NSError *e = BNURLError(_cancelled ? NSURLErrorCancelled : (res.error ?: NSURLErrorCannotConnectToHost), req.URL,
                               @(res.message));
        if (res.status) {
            NSHTTPURLResponse *resp = [[NSHTTPURLResponse alloc] initWithURL:req.URL statusCode:res.status
                                                                 HTTPVersion:@"HTTP/1.1" headerFields:@{}];
            @synchronized(self) { _response = resp; }
        }
        [self _bn_fail:e];
        [self _bn_finishWithData:nil location:nil error:e];
        return;
    }
    _ws = ws;
    NSHTTPURLResponse *resp = [[NSHTTPURLResponse alloc] initWithURL:req.URL statusCode:101 HTTPVersion:@"HTTP/1.1"
                                                        headerFields:@{@"Upgrade" : @"websocket", @"Connection" : @"Upgrade"}];
    @synchronized(self) { _response = resp; }
    _metrics = [NSURLSessionTaskMetrics new];
    _metrics->_transactions = [NSMutableArray arrayWithObject:BNTransactionMetrics(req, resp, start, &res)];
    NSString *proto = protocol ? @(protocol) : nil;
    free(protocol);
    @synchronized(self) { _open = YES; }
    [self _bn_writeOn];
    id d = [self _bn_delegateFor:@selector(URLSession:webSocketTask:didOpenWithProtocol:)];
    if (d) [s _bn_onDelegateQueue:^{ [d URLSession:s webSocketTask:self didOpenWithProtocol:proto]; }];

    /* the reader */
    NSError *end = nil;
    BOOL serverClosed = NO;
    while (!_cancelled) {
        void *data = NULL;
        size_t len = 0;
        int code = 0;
        int op = bitten_ws_receive(ws, 0.25, &data, &len, &code);
        if (op == 0) continue;
        if (op < 0) {
            end = BNURLError(NSURLErrorNetworkConnectionLost, req.URL, nil);
            break;
        }
        _received += (int64_t)len;
        if (op == BN_WS_TEXT || op == BN_WS_BINARY) {
            if ((NSInteger)len > _maxSize) {
                free(data);
                unsigned char reason[2] = {1009 >> 8, 1009 & 255};
                bitten_ws_send(ws, BN_WS_CLOSE, reason, 2);
                end = [NSError errorWithDomain:NSPOSIXErrorDomain code:40 userInfo:@{NSLocalizedDescriptionKey : @"Message too long"}];
                break;
            }
            NSURLSessionWebSocketMessage *m =
                op == BN_WS_TEXT
                    ? [[NSURLSessionWebSocketMessage alloc] initWithString:[[NSString alloc] initWithBytes:data length:len
                                                                                                  encoding:NSUTF8StringEncoding] ?: @""]
                    : [[NSURLSessionWebSocketMessage alloc] initWithData:[NSData dataWithBytes:data length:len]];
            free(data);
            [self _bn_deliver:m];
        } else if (op == BN_WS_PONG) {
            free(data);
            void (^pong)(NSError *) = nil;
            @synchronized(self) {
                if (_pongs.count) {
                    pong = _pongs[0];
                    [_pongs removeObjectAtIndex:0];
                }
            }
            if (pong) [s _bn_onDelegateQueue:^{ pong(nil); }];
        } else if (op == BN_WS_CLOSE) {
            _closeCode = (NSURLSessionWebSocketCloseCode)code;
            _closeReason = len ? [NSData dataWithBytes:data length:len] : nil;
            free(data);
            serverClosed = YES;
            break;
        }
    }
    @synchronized(self) { _closed = YES; }
    if (serverClosed) {
        id cd = [self _bn_delegateFor:@selector(URLSession:webSocketTask:didCloseWithCode:reason:)];
        NSURLSessionWebSocketCloseCode cc = _closeCode;
        NSData *why = _closeReason;
        if (cd) [s _bn_onDelegateQueue:^{ [cd URLSession:s webSocketTask:self didCloseWithCode:cc reason:why]; }];
    }
    NSError *pending = end ?: [NSError errorWithDomain:NSPOSIXErrorDomain code:57
                                              userInfo:@{NSLocalizedDescriptionKey : @"Socket is not connected"}];
    [self _bn_fail:pending];
    [_writes lock];
    if (_writing) bitten_ws_stop(ws);
    while (_writing) [_writes wait];
    @synchronized(self) { _ws = NULL; }
    [_writes unlock];
    bitten_ws_free(ws);
    NSError *completion = end;
    if (_cancelled && _closeCode == NSURLSessionWebSocketCloseCodeInvalid)
        completion = BNURLError(NSURLErrorCancelled, req.URL, nil);
    [self _bn_finishWithData:nil location:nil error:completion];
}

- (void)_bn_deliver:(NSURLSessionWebSocketMessage *)m {
    BNWSReceive handler = nil;
    @synchronized(self) {
        if (_waiting.count) {
            handler = _waiting[0];
            [_waiting removeObjectAtIndex:0];
        } else {
            [_inbox addObject:m];
        }
    }
    if (handler) [_sessionWhileRunning _bn_onDelegateQueue:^{ handler(m, nil); }];
}
/* Everything still waiting gets the error. */
- (void)_bn_fail:(NSError *)e {
    NSArray *waiting, *pongs;
    @synchronized(self) {
        _failure = e;
        waiting = [_waiting copy];
        pongs = [_pongs copy];
        [_waiting removeAllObjects];
        [_pongs removeAllObjects];
    }
    NSURLSession *s = _sessionWhileRunning ?: _session;
    for (BNWSReceive h in waiting) [s _bn_onDelegateQueue:^{ h(nil, e); }];
    for (void (^p)(NSError *) in pongs) [s _bn_onDelegateQueue:^{ p(e); }];
    [self _bn_writeOn];
}

- (void)receiveMessageWithCompletionHandler:(void (^)(NSURLSessionWebSocketMessage *, NSError *))handler {
    NSURLSessionWebSocketMessage *m = nil;
    NSError *e = nil;
    @synchronized(self) {
        if (_inbox.count) {
            m = _inbox[0];
            [_inbox removeObjectAtIndex:0];
        } else if (_failure || _closed) {
            e = _failure;
        } else {
            [_waiting addObject:[handler copy]];
            return;
        }
    }
    NSURLSession *s = _sessionWhileRunning ?: _session;
    [s _bn_onDelegateQueue:^{ handler(m, e); }];
}

/* Makes the sends there are, once the handshake is over, on a thread that
 * lasts as long as there are any: the other side may keep one waiting. */
- (void)_bn_writeOn {
    @synchronized(self) {
        if (!_open && !_failure) return;
    }
    [_writes lock];
    BOOL start = !_writing && _outbox.count;
    if (start) _writing = YES;
    [_writes unlock];
    if (!start) return;
    dispatch_block_t work = ^{
        for (;;) @autoreleasepool {
            dispatch_block_t next = nil;
            [self->_writes lock];
            if (self->_outbox.count) {
                next = self->_outbox[0];
                [self->_outbox removeObjectAtIndex:0];
            } else {
                self->_writing = NO;
                [self->_writes broadcast];
            }
            [self->_writes unlock];
            if (!next) return;
            next();
        }
    };
    if (BNOnOwnThread(work)) dispatch_async(dispatch_get_global_queue(0, 0), work);
}
/* Sends wait for the handshake, then go out in order. */
- (void)_bn_write:(int)opcode data:(NSData *)data completion:(void (^)(NSError *))completion {
    NSURLSession *s = _sessionWhileRunning ?: _session;
    dispatch_block_t send = ^{
        NSError *e = nil;
        @synchronized(self) {
            if (self->_failure) e = self->_failure;
            else if (self->_closed || !self->_ws) e = [NSError errorWithDomain:NSPOSIXErrorDomain code:57 userInfo:nil];
        }
        if (!e) {
            int rc = bitten_ws_send(self->_ws, opcode, data.bytes, data.length);
            if (rc) e = BNURLError(rc, self->_currentRequest.URL, nil);
            else self->_sent += (int64_t)data.length;
        }
        if (completion) [s _bn_onDelegateQueue:^{ completion(e); }];
    };
    [_writes lock];
    [_outbox addObject:[send copy]];
    [_writes unlock];
    [self _bn_writeOn];
}
- (void)sendMessage:(NSURLSessionWebSocketMessage *)message completionHandler:(void (^)(NSError *))completionHandler {
    if (message.type == NSURLSessionWebSocketMessageTypeString)
        [self _bn_write:BN_WS_TEXT data:[message.string dataUsingEncoding:NSUTF8StringEncoding] completion:completionHandler];
    else
        [self _bn_write:BN_WS_BINARY data:message.data ?: [NSData data] completion:completionHandler];
}
- (void)sendPingWithPongReceiveHandler:(void (^)(NSError *))pongReceiveHandler {
    @synchronized(self) {
        if (pongReceiveHandler) [_pongs addObject:[pongReceiveHandler copy]];
    }
    [self _bn_write:BN_WS_PING data:[NSData data] completion:^(NSError *e) {
        if (e && pongReceiveHandler) {
            BOOL mine;
            @synchronized(self) {
                mine = [self->_pongs containsObject:pongReceiveHandler];
                [self->_pongs removeObject:pongReceiveHandler];
            }
            if (mine) pongReceiveHandler(e);
        }
    }];
}
- (void)cancelWithCloseCode:(NSURLSessionWebSocketCloseCode)code reason:(NSData *)reason {
    _closeCode = code;
    _closeReason = [reason copy];
    NSMutableData *payload = [NSMutableData data];
    if (code != NSURLSessionWebSocketCloseCodeInvalid) {
        unsigned char c[2] = {(unsigned char)(code >> 8), (unsigned char)(code & 255)};
        [payload appendBytes:c length:2];
        if (reason) [payload appendData:reason];
    }
    [self _bn_write:BN_WS_CLOSE data:payload completion:^(NSError *e) { [self cancel]; }];
}
- (void)cancel {
    @synchronized(self) {
        if (_state == NSURLSessionTaskStateCompleted) return;
    }
    BOOL started;
    @synchronized(self) { started = _started; }
    if (started) {
        _cancelled = 1;
        @synchronized(self) { _state = NSURLSessionTaskStateCanceling; }
        return;
    }
    [self _bn_fail:BNURLError(NSURLErrorCancelled, _currentRequest.URL, nil)];
    [super cancel];
}
@end
