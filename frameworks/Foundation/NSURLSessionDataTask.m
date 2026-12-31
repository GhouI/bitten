/* Data, upload and download tasks: HTTP transfers with their redirects, and
 * data: URLs. */
#import "NSURLSessionInternal.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* ---- data: URLs ---- */

/* A Location against the URL it came from. */
static NSURL *resolve_url(NSString *loc, NSURL *base) {
    if (!loc.length) return nil;
    NSRange colon = [loc rangeOfString:@":"], slash = [loc rangeOfString:@"/"];
    if (colon.location != NSNotFound && (slash.location == NSNotFound || colon.location < slash.location))
        return [NSURL URLWithString:loc];
    NSString *origin = [NSString stringWithFormat:@"%@://%@%@", base.scheme, base.host ?: @"",
                                                  base.port ? [NSString stringWithFormat:@":%@", base.port] : @""];
    if ([loc hasPrefix:@"//"]) return [NSURL URLWithString:[NSString stringWithFormat:@"%@:%@", base.scheme, loc]];
    if ([loc hasPrefix:@"/"]) return [NSURL URLWithString:[origin stringByAppendingString:loc]];
    NSString *path = base.path.length ? base.path : @"/";
    NSString *dir = [path hasSuffix:@"/"] ? path : [path stringByDeletingLastPathComponent];
    if (![dir hasSuffix:@"/"]) dir = [dir stringByAppendingString:@"/"];
    NSMutableArray *parts = [NSMutableArray array];
    for (NSString *p in [[dir stringByAppendingString:loc] componentsSeparatedByString:@"/"]) {
        if ([p isEqual:@".."]) {
            if (parts.count > 1) [parts removeLastObject];
        } else if (![p isEqual:@"."]) {
            [parts addObject:p];
        }
    }
    return [NSURL URLWithString:[origin stringByAppendingString:[parts componentsJoinedByString:@"/"]]];
}

static int hexval(int c) {
    return c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : c >= 'A' && c <= 'F' ? c - 'A' + 10 : -1;
}
static NSData *percent_decode(NSString *s) {
    const char *u = s.UTF8String;
    size_t n = strlen(u);
    NSMutableData *d = [NSMutableData dataWithCapacity:n];
    for (size_t i = 0; i < n; i++) {
        unsigned char c = (unsigned char)u[i];
        if (c == '%' && i + 2 < n + 1 && hexval(u[i + 1]) >= 0 && hexval(u[i + 2]) >= 0) {
            c = (unsigned char)(hexval(u[i + 1]) << 4 | hexval(u[i + 2]));
            i += 2;
        }
        [d appendBytes:&c length:1];
    }
    return d;
}
/* data:[<type>][;charset=x][;base64],<data> */
static BOOL data_url(NSURL *url, NSData **body, NSURLResponse **resp) {
    NSString *s = url.absoluteString;
    NSRange comma = [s rangeOfString:@","];
    if (![s.lowercaseString hasPrefix:@"data:"] || comma.location == NSNotFound) return NO;
    NSString *meta = [s substringWithRange:NSMakeRange(5, comma.location - 5)];
    NSString *payload = [s substringFromIndex:comma.location + 1];
    NSArray *parts = [meta componentsSeparatedByString:@";"];
    NSString *mime = [parts[0] length] ? [parts[0] lowercaseString] : @"text/plain";
    NSString *charset = [parts[0] length] ? nil : @"US-ASCII";
    BOOL b64 = NO;
    for (NSUInteger i = 1; i < parts.count; i++) {
        if ([[parts[i] lowercaseString] isEqual:@"base64"]) b64 = YES;
        else if ([[parts[i] lowercaseString] hasPrefix:@"charset="]) charset = [parts[i] substringFromIndex:8];
    }
    NSData *raw = percent_decode(payload);
    if (b64) {
        NSString *t = [[NSString alloc] initWithData:raw encoding:NSUTF8StringEncoding];
        raw = BNDecodeBase64(t, YES, NO);
        if (!raw) return NO;
    }
    *body = raw;
    *resp = [[NSURLResponse alloc] initWithURL:url MIMEType:mime expectedContentLength:(NSInteger)raw.length
                              textEncodingName:charset];
    return YES;
}

/* ---- HTTP transfers ---- */

@interface BNTransfer : NSObject {
@public
    __unsafe_unretained NSURLSessionTask *task;
    NSURLSession *session;
    NSHTTPURLResponse *httpResponse;
    NSURLResponse *response;
    BOOL redirecting, deliveredResponse, toFile, collect, cancelled;
    FILE *file;
    int64_t written, lastReported;
    NSInputStream *bodyStream;
    int64_t streamed;     /* bytes read from it */
    BOOL streamFailed;
}
@end
@implementation BNTransfer
@end

static NSDictionary *parse_headers(const char *h, size_t n) {
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    NSString *all = [[NSString alloc] initWithBytes:h length:n encoding:NSUTF8StringEncoding]
                        ?: [[NSString alloc] initWithBytes:h length:n encoding:NSISOLatin1StringEncoding];
    for (NSString *line in [all componentsSeparatedByString:@"\r\n"]) {
        NSRange colon = [line rangeOfString:@":"];
        if (colon.location == NSNotFound || colon.location == 0) continue;
        NSString *k = [line substringToIndex:colon.location];
        NSString *v = [[line substringFromIndex:colon.location + 1]
            stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        NSString *existing = BNHeaderKey(out, k);
        if (existing) {
            NSString *sep = [k caseInsensitiveCompare:@"Set-Cookie"] == NSOrderedSame ? @"\n" : @", ";
            out[existing] = [NSString stringWithFormat:@"%@%@%@", out[existing], sep, v];
        } else {
            out[k] = v;
        }
    }
    return out;
}

/* A final response has come: tells the task, and asks its delegate about it. */
static int accept_response(BNTransfer *x, NSURLResponse *resp) {
    NSURLSessionTask *task = x->task;
    x->redirecting = NO;
    x->response = resp;
    @synchronized(task) { task->_response = resp; }
    task->_expectedReceive = resp.expectedContentLength;
    task->_progress.totalUnitCount = resp.expectedContentLength;
    x->deliveredResponse = YES;
    if (task->_streamResponse) {
        task->_streamResponse(resp);
        return task->_cancelled ? 1 : 0;
    }
    /* A data task's delegate decides whether to go on. */
    if (!x->collect && !x->toFile && [task isKindOfClass:[NSURLSessionDataTask class]]) {
        id d = [task _bn_delegateFor:@selector(URLSession:dataTask:didReceiveResponse:completionHandler:)];
        if (d) {
            __block NSURLSessionResponseDisposition disposition = NSURLSessionResponseAllow;
            NSURLSession *s = x->session;
            BOOL goOn = [task _bn_ask:^(dispatch_block_t answered) {
                [d URLSession:s dataTask:(NSURLSessionDataTask *)task didReceiveResponse:resp
                    completionHandler:^(NSURLSessionResponseDisposition r) {
                        disposition = r;
                        answered();
                    }];
            }];
            if (!goOn || disposition == NSURLSessionResponseCancel) {
                x->cancelled = YES;
                return 1;
            }
        }
    }
    return task->_cancelled ? 1 : 0;
}

static int on_response(void *ctx, int version, long status, const char *headers, size_t len) {
    BNTransfer *x = (__bridge BNTransfer *)ctx;
    NSURLSessionTask *task = x->task;
    NSURL *url = task->_currentRequest.URL;
    NSString *scheme = url.scheme.lowercaseString;
    NSURLResponse *resp;
    if ([scheme isEqual:@"http"] || [scheme isEqual:@"https"]) {
        NSDictionary *h = parse_headers(headers, len);
        x->httpResponse = [[NSHTTPURLResponse alloc] initWithURL:url statusCode:status HTTPVersion:@"HTTP/1.1" headerFields:h];
        resp = x->httpResponse;
        if (task->_connectedTo) [x->session _bn_host:task->_connectedTo sharesConnections:version >= 20];
        BOOL redirect = (status == 301 || status == 302 || status == 303 || status == 307 || status == 308) &&
                        BNHeaderValue(h, @"Location");
        if (redirect) {
            x->redirecting = YES;
            return 0;
        }
    } else if ([scheme isEqual:@"data"]) {
        @synchronized(task) { resp = task->_response; }
    } else {
        NSString *path = url.path;
        BOOL dir = NO;
        long long size = -1;
        if (url.isFileURL && [[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&dir] && !dir) {
            NSDictionary *a = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL];
            size = [a[NSFileSize] longLongValue];
        }
        resp = [[NSURLResponse alloc] initWithURL:url MIMEType:BNMIMETypeForExtension(url.pathExtension)
                            expectedContentLength:(NSInteger)size textEncodingName:nil];
    }
    return accept_response(x, resp);
}

static int on_data(void *ctx, const void *bytes, size_t n) {
    BNTransfer *x = (__bridge BNTransfer *)ctx;
    NSURLSessionTask *task = x->task;
    if (task->_cancelled) return 1;
    if (x->redirecting) return 0; /* a redirect's body is dropped */
    task->_received += (int64_t)n;
    task->_progress.completedUnitCount = task->_received;
    if (x->toFile) {
        if (fwrite(bytes, 1, n, x->file) != n) return 1;
        x->written += (int64_t)n;
        id d = [task _bn_delegateFor:@selector(URLSession:downloadTask:didWriteData:totalBytesWritten:totalBytesExpectedToWrite:)];
        if (d) {
            int64_t total = x->written, expected = task->_expectedReceive, chunk = x->written - x->lastReported;
            x->lastReported = x->written;
            NSURLSession *s = x->session;
            [s _bn_onDelegateQueue:^{
                [d URLSession:s downloadTask:(NSURLSessionDownloadTask *)task didWriteData:chunk totalBytesWritten:total
                    totalBytesExpectedToWrite:expected];
            }];
        }
    } else if (task->_streamData) {
        if (n) task->_streamData([NSData dataWithBytes:bytes length:n]);
        return task->_cancelled ? 1 : 0;
    } else if (x->collect) {
        [task->_collected appendBytes:bytes length:n];
    } else {
        id d = [task _bn_delegateFor:@selector(URLSession:dataTask:didReceiveData:)];
        if (d) {
            NSData *chunk = [NSData dataWithBytes:bytes length:n];
            NSURLSession *s = x->session;
            [s _bn_onDelegateQueue:^{ [d URLSession:s dataTask:(NSURLSessionDataTask *)task didReceiveData:chunk]; }];
        }
    }
    return 0;
}

static NSString *temporary_path(void) {
    return [NSTemporaryDirectory() stringByAppendingPathComponent:
                                       [NSString stringWithFormat:@"CFNetworkDownload_%@.tmp", [NSUUID UUID].UUIDString]];
}

static int64_t on_body(void *ctx, void *bytes, size_t n) {
    BNTransfer *x = (__bridge BNTransfer *)ctx;
    if (x->task->_cancelled) return -1;
    NSInteger got = [x->bodyStream read:bytes maxLength:n];
    if (got < 0) x->streamFailed = YES;
    else x->streamed += got;
    return got;
}

static int on_progress(void *ctx, int64_t dt, int64_t dn, int64_t ut, int64_t un) {
    BNTransfer *x = (__bridge BNTransfer *)ctx;
    NSURLSessionTask *task = x->task;
    if (task->_cancelled) return 1;
    if (ut <= 0 && x->bodyStream) {
        /* of a length nobody knows: what libcurl counts includes the chunks' own lines */
        ut = NSURLSessionTransferSizeUnknown;
        un = MIN(un, x->streamed);
    }
    if (ut && un != task->_sent) {
        int64_t delta = un - task->_sent;
        task->_sent = un;
        task->_expectedSend = ut;
        id d = [task _bn_delegateFor:@selector(URLSession:task:didSendBodyData:totalBytesSent:totalBytesExpectedToSend:)];
        if (d) {
            NSURLSession *s = x->session;
            [s _bn_onDelegateQueue:^{
                [d URLSession:s task:task didSendBodyData:delta totalBytesSent:un totalBytesExpectedToSend:ut];
            }];
        }
    }
    return 0;
}

@interface NSURLSessionTask (BNTransfer)
- (void)_bn_beginTransfer;
- (void)_bn_transfer;
@end

NSString *BNDefaultUserAgent(void) {
    static NSString *ua;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSDictionary *info = [NSBundle mainBundle].infoDictionary;
        NSString *name = info[@"CFBundleName"] ?: info[@"CFBundleExecutable"] ?: [NSProcessInfo processInfo].processName;
        NSString *version = info[@"CFBundleVersion"] ?: @"1";
        ua = [NSString stringWithFormat:@"%@/%@ CFNetwork/1490.0.4 Darwin/23.2.0",
                                        [name stringByReplacingOccurrencesOfString:@" " withString:@"%20"], version];
    });
    return ua;
}

@implementation NSURLSessionDataTask
- (void)_bn_streamResponse:(void (^)(NSURLResponse *))response
                      data:(void (^)(NSData *))data
                    finish:(void (^)(NSURLResponse *, NSError *))finish
                    cancel:(void (^)(void))cancel {
    _streamResponse = [response copy];
    _streamData = [data copy];
    _streamFinish = [finish copy];
    _streamCancel = [cancel copy];
}
- (void)_bn_begin { [self _bn_beginTransfer]; }
- (void)_bn_run { [self _bn_transfer]; }
@end

/* Both kinds of task, neither of which is the other's subclass. */
@implementation NSURLSessionTask (BNTransfer)
/* Whether to go on to another request, which the delegate may change. */
- (BOOL)_bn_redirect:(NSHTTPURLResponse *)response to:(NSURLRequest *)next {
    NSURLSession *s = _sessionWhileRunning;
    NSURLRequest *chosen = next;
    id d = _dataCompletion || _downloadCompletion ? nil
                                                  : [self _bn_delegateFor:@selector(URLSession:task:willPerformHTTPRedirection:newRequest:completionHandler:)];
    if (d) {
        __block NSURLRequest *answer = nil;
        BOOL goOn = [self _bn_ask:^(dispatch_block_t answered) {
            [d URLSession:s task:self willPerformHTTPRedirection:response newRequest:next
                completionHandler:^(NSURLRequest *q) {
                    answer = q;
                    answered();
                }];
        }];
        if (!goOn) return YES; /* the transfer ends there as cancelled */
        chosen = answer;
    }
    if (!chosen) {
        /* the redirect response is the answer */
        @synchronized(self) { _response = response; }
        return NO;
    }
    _metrics->_redirects++;
    _currentRequest = [chosen copy];
    _protocol = BNProtocolClassFor(s, self);
    _received = _sent = 0;
    if (_collected) [_collected setLength:0];
    return YES;
}
/* What a program's own protocol says, taken as a transfer's callbacks would
 * be; the request it redirects to, if it does. */
- (NSURLRequest *)_bn_loadWith:(Class)c transfer:(BNTransfer *)x error:(NSError **)error {
    NSURL *url = _currentRequest.URL;
    BNProtocolRun *run = [[BNProtocolRun alloc] initWithClass:c task:self];
    @synchronized(self) { _protocolRun = run; }
    [run start];
    NSURLRequest *redirect = nil;
    NSError *failed = nil; /* outlives the loop's pools, as *error would not */
    for (BOOL done = NO; !done;) @autoreleasepool {
        BNProtocolEvent *e = _cancelled ? nil : [run nextWithin:_currentRequest.timeoutInterval];
        if (_cancelled || x->cancelled) {
            failed = BNURLError(NSURLErrorCancelled, url, nil);
            break;
        }
        if (!e) continue;
        switch (e->kind) {
        case BNProtocolResponse:
            if ([e->response isKindOfClass:[NSHTTPURLResponse class]]) x->httpResponse = (NSHTTPURLResponse *)e->response;
            accept_response(x, e->response);
            break;
        case BNProtocolData: on_data((__bridge void *)x, [e->object bytes], [e->object length]); break;
        case BNProtocolRedirected:
            x->httpResponse = (NSHTTPURLResponse *)e->response;
            redirect = e->object;
            done = YES;
            break;
        case BNProtocolChallenged: {
            NSURLAuthenticationChallenge *challenge = e->object;
            NSURLSession *s = x->session;
            id d = [self _bn_delegateFor:@selector(URLSession:task:didReceiveChallenge:completionHandler:)];
            if (!d) {
                [run answer:challenge disposition:NSURLSessionAuthChallengePerformDefaultHandling credential:nil];
                break;
            }
            [s _bn_onDelegateQueue:^{
                [d URLSession:s task:self didReceiveChallenge:challenge
                    completionHandler:^(NSURLSessionAuthChallengeDisposition disposition, NSURLCredential *credential) {
                        [run answer:challenge disposition:disposition credential:credential];
                    }];
            }];
            break;
        }
        case BNProtocolFinished: done = YES; break;
        case BNProtocolFailed:
            failed = e->object ?: BNURLError(NSURLErrorUnknown, url, nil);
            done = YES;
            break;
        case BNProtocolTimedOut:
            failed = BNURLError(NSURLErrorTimedOut, url, nil);
            done = YES;
            break;
        }
    }
    @synchronized(self) { _protocolRun = nil; }
    [run stop];
    *error = failed;
    return redirect;
}
/* The host the current request needs a connection to; nil when it needs none
 * or the program loads it itself. */
- (NSString *)_bn_host {
    NSURL *url = _currentRequest.URL;
    NSString *scheme = url.scheme.lowercaseString;
    if (_protocol || !url.host.length || !([scheme isEqual:@"http"] || [scheme isEqual:@"https"])) return nil;
    return [NSString stringWithFormat:@"%@://%@:%@", scheme, url.host.lowercaseString,
                                      url.port ?: ([scheme isEqual:@"http"] ? @80 : @443)];
}
/* Takes a thread only once there is a connection for it. */
- (void)_bn_beginTransfer {
    NSURLSession *s = _sessionWhileRunning;
    double whole = s->_configuration.timeoutIntervalForResource;
    if (whole > 0 && whole < BNNever) _deadline = [NSDate dateWithTimeIntervalSinceNow:whole];
    _protocol = BNProtocolClassFor(s, self);
    NSString *host = [self _bn_host];
    if (!host) {
        [self _bn_runOnOwnThread];
        return;
    }
    [s _bn_connect:self to:host ready:^(BOOL connected) {
        if (connected) {
            self->_connectedTo = host;
            [self _bn_runOnOwnThread];
        } else {
            /* not on the thread that cancelled it, which may hold locks */
            dispatch_async(dispatch_get_global_queue(0, 0), ^{
                [self _bn_finishWithData:nil location:nil
                                   error:BNURLError(self->_cancelled ? NSURLErrorCancelled : NSURLErrorTimedOut,
                                                    self->_currentRequest.URL, nil)];
            });
        }
    }];
}
/* After a redirect, a connection to the host it leads to. NO when the task
 * was cancelled or its time ran out before there was one. */
- (BOOL)_bn_moveConnection {
    NSString *host = [self _bn_host];
    if (host == _connectedTo || [host isEqual:_connectedTo]) return YES;
    NSURLSession *s = _sessionWhileRunning;
    [self _bn_giveBackConnection];
    if (!host) return YES;
    dispatch_semaphore_t answered = dispatch_semaphore_create(0);
    __block BOOL got = NO;
    [s _bn_connect:self to:host ready:^(BOOL connected) {
        got = connected;
        dispatch_semaphore_signal(answered);
    }];
    dispatch_semaphore_wait(answered, DISPATCH_TIME_FOREVER); /* always answered: see _bn_stopWaiting: */
    dispatch_release(answered);
    if (got) _connectedTo = host;
    return got;
}
/* The transfer, hop by hop. */
- (void)_bn_transfer {
    NSURLSession *s = _sessionWhileRunning;
    NSURLSessionConfiguration *cfg = s->_configuration;
    BOOL download = [self isKindOfClass:[NSURLSessionDownloadTask class]];
    _metrics = [NSURLSessionTaskMetrics new];
    _metrics->_transactions = [NSMutableArray array];
    NSDate *taskStart = [NSDate date];
    NSString *tmpPath = nil;
    NSError *error = nil;
    BOOL streamUsed = NO;
    for (int hop = 0;; hop++) {
        if (_cancelled) {
            error = BNURLError(NSURLErrorCancelled, _currentRequest.URL, nil);
            break;
        }
        if (hop > 16) {
            error = BNURLError(NSURLErrorHTTPTooManyRedirects, _currentRequest.URL, nil);
            break;
        }
        NSURLRequest *req = _currentRequest;
        NSURL *url = req.URL;
        if (!url || !url.scheme.length) {
            error = BNURLError(url ? NSURLErrorUnsupportedURL : NSURLErrorBadURL, url, nil);
            break;
        }
        if (![self _bn_moveConnection]) {
            error = BNURLError(_cancelled ? NSURLErrorCancelled : NSURLErrorTimedOut, url, nil);
            break;
        }
        if (_protocol) {
            BNTransfer *x = [BNTransfer new];
            x->task = self;
            x->session = s;
            x->collect = _dataCompletion != nil;
            x->toFile = download;
            if (x->collect && !_collected) _collected = [NSMutableData data];
            if (download) {
                if (!tmpPath) tmpPath = temporary_path();
                x->file = fopen(tmpPath.fileSystemRepresentation, "wb");
                if (!x->file) {
                    error = BNURLError(NSURLErrorCannotCreateFile, url, nil);
                    break;
                }
            }
            NSURLRequest *next = [self _bn_loadWith:_protocol transfer:x error:&error];
            if (x->file) fclose(x->file);
            if (!next || ![self _bn_redirect:x->httpResponse to:next]) break;
            continue;
        }
        /* data: URLs, here */
        NSData *inline_body;
        NSURLResponse *inline_resp;
        if ([url.scheme.lowercaseString isEqual:@"data"]) {
            if (!data_url(url, &inline_body, &inline_resp)) {
                error = BNURLError(NSURLErrorBadURL, url, nil);
                break;
            }
            @synchronized(self) { _response = inline_resp; }
            BNTransfer *x = [BNTransfer new];
            x->task = self;
            x->session = s;
            x->collect = _dataCompletion != nil;
            x->toFile = download;
            if (download) {
                tmpPath = temporary_path();
                x->file = fopen(tmpPath.fileSystemRepresentation, "wb");
            }
            if (x->collect) _collected = [NSMutableData data];
            const char *noHeaders = "";
            x->redirecting = NO;
            /* deliver as a transfer would */
            on_response((__bridge void *)x, 0, 0, noHeaders, 0);
            if (!x->cancelled && !_cancelled) on_data((__bridge void *)x, inline_body.bytes, inline_body.length);
            if (x->file) fclose(x->file);
            if (x->cancelled || _cancelled) error = BNURLError(NSURLErrorCancelled, url, nil);
            break;
        }

        /* headers: the request's, the session's, cookies, a user agent */
        NSMutableDictionary *h = [NSMutableDictionary dictionaryWithDictionary:req.allHTTPHeaderFields ?: @{}];
        for (NSString *k in cfg.HTTPAdditionalHeaders)
            if (!BNHeaderKey(h, k)) h[k] = [cfg.HTTPAdditionalHeaders[k] description];
        if (!BNHeaderKey(h, @"User-Agent")) h[@"User-Agent"] = BNDefaultUserAgent();
        if (!BNHeaderKey(h, @"Accept")) h[@"Accept"] = @"*/*";
        if (!BNHeaderKey(h, @"Accept-Language")) h[@"Accept-Language"] = @"en-US,en;q=0.9";
        NSData *body = _uploadData ?: req.HTTPBody;
        /* a streamed body is read once: to send it again, or when the
         * request came without one, the delegate gives another */
        NSInputStream *stream = _uploadData || _uploadFile || streamUsed ? nil : req.HTTPBodyStream;
        if (!stream && !body && !_uploadFile && (_uploadStreamed || (streamUsed && req.HTTPBodyStream))) {
            id d = [self _bn_delegateFor:@selector(URLSession:task:needNewBodyStream:)];
            if (d) {
                __block NSInputStream *given = nil;
                BOOL goOn = [self _bn_ask:^(dispatch_block_t answered) {
                    [d URLSession:s task:self needNewBodyStream:^(NSInputStream *next) {
                        given = next;
                        answered();
                    }];
                }];
                if (!goOn) {
                    error = BNURLError(NSURLErrorCancelled, url, nil);
                    break;
                }
                stream = given;
            }
            if (!stream) {
                error = BNURLError(NSURLErrorRequestBodyStreamExhausted, url, nil);
                break;
            }
        }
        int64_t streamLength = -1;
        if (stream) {
            streamUsed = YES;
            NSString *lengthKey = BNHeaderKey(h, @"Content-Length");
            if (lengthKey) {
                streamLength = [h[lengthKey] longLongValue];
                [h removeObjectForKey:lengthKey];
            }
            if (stream.streamStatus == NSStreamStatusNotOpen) [stream open];
        }
        if (body && !BNHeaderKey(h, @"Content-Type") && [req.HTTPMethod isEqual:@"POST"])
            h[@"Content-Type"] = @"application/x-www-form-urlencoded";
        if (cfg.HTTPShouldSetCookies && req.HTTPShouldHandleCookies && cfg.HTTPCookieStorage && !BNHeaderKey(h, @"Cookie")) {
            NSDictionary *c = [NSHTTPCookie requestHeaderFieldsWithCookies:[cfg.HTTPCookieStorage cookiesForURL:url]];
            [h addEntriesFromDictionary:c];
        }
        /* the request below points into these */
        __attribute__((objc_precise_lifetime)) NSMutableArray *lines = [NSMutableArray array];
        __attribute__((objc_precise_lifetime)) NSString *address = url.absoluteString, *uploadPath = _uploadFile.path;
        for (NSString *k in h) [lines addObject:[NSString stringWithFormat:@"%@: %@", k, h[k]]];
        const char **hv = malloc(sizeof(char *) * (lines.count + 1));
        for (NSUInteger i = 0; i < lines.count; i++) hv[i] = [lines[i] UTF8String];

        bn_http_request r = {0};
        r.method = req.HTTPMethod.UTF8String;
        r.url = address.UTF8String;
        r.headers = hv;
        r.nheaders = (int)lines.count;
        r.body = body.bytes;
        r.body_len = body.length;
        r.body_file = uploadPath.fileSystemRepresentation;
        r.body_stream = stream != nil;
        r.body_stream_len = streamLength;
        r.timeout = req.timeoutInterval > 0 ? MIN(req.timeoutInterval, cfg.timeoutIntervalForRequest) : cfg.timeoutIntervalForRequest;
        r.resource_timeout = _deadline ? MAX(_deadline.timeIntervalSinceNow, 0.001) : 0;
        r.decode = 1;
        r.tls_min = cfg.TLSMinimumSupportedProtocolVersion;
        r.tls_max = cfg.TLSMaximumSupportedProtocolVersion;
        if (body.length || _uploadFile) {
            _expectedSend = _uploadFile ? [[[NSFileManager defaultManager] attributesOfItemAtPath:uploadPath error:NULL][NSFileSize] longLongValue]
                                        : (int64_t)body.length;
        }

        BNTransfer *x = [BNTransfer new];
        x->task = self;
        x->session = s;
        x->collect = _dataCompletion != nil;
        x->bodyStream = stream;
        x->toFile = download;
        if (x->collect && !_collected) _collected = [NSMutableData data];
        if (download) {
            if (!tmpPath) tmpPath = temporary_path();
            x->file = fopen(tmpPath.fileSystemRepresentation, "wb");
            if (!x->file) {
                free(hv);
                error = BNURLError(NSURLErrorCannotCreateFile, url, nil);
                break;
            }
        }
        bn_http_callbacks cb = {(__bridge void *)x, on_response, on_data, on_body, on_progress};
        bn_http_result res;
        NSDate *hopStart = [NSDate date];
        int rc = bitten_http_perform(&r, &cb, &res);
        free(hv);
        [stream close];
        if (x->file) fclose(x->file);
        [_metrics->_transactions addObject:BNTransactionMetrics(req, x->httpResponse ?: x->response, hopStart, &res)];
        if (rc < 0) {
            error = BNURLError(NSURLErrorNotConnectedToInternet, url, @(res.message));
            break;
        }
        /* cookies from every response, redirects included */
        if (x->httpResponse && cfg.HTTPShouldSetCookies && req.HTTPShouldHandleCookies && cfg.HTTPCookieStorage) {
            for (NSHTTPCookie *c in [NSHTTPCookie cookiesWithResponseHeaderFields:x->httpResponse.allHeaderFields forURL:url])
                [cfg.HTTPCookieStorage setCookie:c];
        }
        if (x->cancelled || _cancelled || res.cancelled) {
            error = BNURLError(NSURLErrorCancelled, url, nil);
            break;
        }
        if (x->streamFailed) {
            error = stream.streamError ?: BNURLError(NSURLErrorUnknown, url, @"the body stream could not be read");
            break;
        }
        if (res.error) {
            error = BNURLError(res.error, url, @(res.message));
            break;
        }
        if (!x->redirecting) break;

        /* a redirect: the next request, which the delegate may change */
        NSHTTPURLResponse *redirectResponse = x->httpResponse;
        NSString *location = BNHeaderValue(redirectResponse.allHeaderFields, @"Location");
        NSURL *next = resolve_url(location, url);
        if (!next && res.redirect_url[0]) next = [NSURL URLWithString:@(res.redirect_url)];
        if (!next) {
            error = BNURLError(NSURLErrorRedirectToNonExistentLocation, url, nil);
            break;
        }
        NSMutableURLRequest *nr = [req mutableCopy];
        nr.URL = next;
        NSInteger st = redirectResponse.statusCode;
        if (st == 303 || ((st == 301 || st == 302) && [req.HTTPMethod isEqual:@"POST"])) {
            nr.HTTPMethod = [req.HTTPMethod isEqual:@"HEAD"] ? @"HEAD" : @"GET";
            nr.HTTPBody = nil;
            [nr setValue:nil forHTTPHeaderField:@"Content-Type"];
            [nr setValue:nil forHTTPHeaderField:@"Content-Length"];
            _uploadData = nil;
            _uploadFile = nil;
            _uploadStreamed = NO;
        }
        if (![next.host isEqual:url.host]) [nr setValue:nil forHTTPHeaderField:@"Authorization"];
        [nr setValue:nil forHTTPHeaderField:@"Cookie"];
        if (![self _bn_redirect:redirectResponse to:nr]) break;
    }
    if (error && tmpPath) {
        [[NSFileManager defaultManager] removeItemAtPath:tmpPath error:NULL];
        tmpPath = nil;
    }
    (void)taskStart;
    [self _bn_finishWithData:_collected location:tmpPath ? [NSURL fileURLWithPath:tmpPath] : nil error:error];
}
@end

@implementation NSURLSessionUploadTask
@end

@implementation NSURLSessionDownloadTask
- (void)_bn_begin { [self _bn_beginTransfer]; }
- (void)_bn_run { [self _bn_transfer]; }
- (void)cancelByProducingResumeData:(void (^)(NSData *))completionHandler {
    [self cancel];
    if (completionHandler) {
        NSURLSession *s = _sessionWhileRunning ?: _session;
        [s _bn_onDelegateQueue:^{ completionHandler(nil); }];
    }
}
@end
