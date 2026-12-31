// URLSession against a local server (tests/foundation/urlserver.py): data
// tasks, headers, redirects (followed, refused, too many), cookies, POST
// and PUT bodies, uploads from files, streamed bodies and their progress, compressed bodies, downloads, delegates, cancelling,
// errors, timeouts, data: and file: URLs, metrics, and WebSockets.
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

static NSString *base;
static NSURL *U(NSString *path) { return [NSURL URLWithString:[base stringByAppendingString:path]]; }

typedef struct {
    NSData *data;
    NSHTTPURLResponse *response;
    NSError *error;
} Result;

static Result fetch(NSURLSession *s, NSURLRequest *r) {
    __block Result out = {nil, nil, nil};
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    [[s dataTaskWithRequest:r completionHandler:^(NSData *d, NSURLResponse *resp, NSError *e) {
        out.data = d;
        out.response = (NSHTTPURLResponse *)resp;
        out.error = e;
        dispatch_semaphore_signal(done);
    }] resume];
    CHECK(dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC)) == 0);
    return out;
}
static NSString *text(NSData *d) { return [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding]; }

@interface Watcher : NSObject <NSURLSessionDataDelegate, NSURLSessionDownloadDelegate, NSURLSessionWebSocketDelegate>
@property NSMutableData *received;
@property NSURLResponse *response;
@property NSError *completedError;
@property BOOL completed, refuseRedirect, sawMetrics;
@property NSString *downloaded, *openedProtocol;
@property NSInteger closeCode;
@property int redirects, streamsGiven;
@property NSInputStream *nextStream;
@property BOOL silent; /* never answers what it is asked */
@property dispatch_semaphore_t asked;
@property int64_t sent, expectedToSend;
@property BOOL sentWrongly;
@property dispatch_semaphore_t done;
@end
@implementation Watcher
- (instancetype)init {
    if ((self = [super init])) {
        _received = [NSMutableData data];
        _done = dispatch_semaphore_create(0);
        _asked = dispatch_semaphore_create(0);
    }
    return self;
}
- (void)URLSession:(NSURLSession *)s dataTask:(NSURLSessionDataTask *)t didReceiveResponse:(NSURLResponse *)r
    completionHandler:(void (^)(NSURLSessionResponseDisposition))h {
    self.response = r;
    dispatch_semaphore_signal(self.asked);
    if (self.silent) return;
    h(NSURLSessionResponseAllow);
}
- (void)URLSession:(NSURLSession *)s dataTask:(NSURLSessionDataTask *)t didReceiveData:(NSData *)d { [self.received appendData:d]; }
- (void)URLSession:(NSURLSession *)s task:(NSURLSessionTask *)t willPerformHTTPRedirection:(NSHTTPURLResponse *)r
        newRequest:(NSURLRequest *)req completionHandler:(void (^)(NSURLRequest *))h {
    self.redirects++;
    dispatch_semaphore_signal(self.asked);
    if (self.silent) return;
    h(self.refuseRedirect ? nil : req);
}
- (void)URLSession:(NSURLSession *)s task:(NSURLSessionTask *)t needNewBodyStream:(void (^)(NSInputStream *))h {
    self.streamsGiven++;
    dispatch_semaphore_signal(self.asked);
    if (self.silent) return;
    h(self.nextStream);
}
- (void)URLSession:(NSURLSession *)s task:(NSURLSessionTask *)t didSendBodyData:(int64_t)n totalBytesSent:(int64_t)total
    totalBytesExpectedToSend:(int64_t)expected {
    if (n <= 0 || self.sent + n != total) self.sentWrongly = YES;
    self.sent = total;
    self.expectedToSend = expected;
}
- (void)URLSession:(NSURLSession *)s task:(NSURLSessionTask *)t didFinishCollectingMetrics:(NSURLSessionTaskMetrics *)m {
    self.sawMetrics = m.transactionMetrics.count > 0 && m.transactionMetrics.lastObject.remotePort != nil;
}
- (void)URLSession:(NSURLSession *)s downloadTask:(NSURLSessionDownloadTask *)t didFinishDownloadingToURL:(NSURL *)location {
    self.downloaded = [NSString stringWithContentsOfFile:location.path encoding:NSUTF8StringEncoding error:NULL];
}
- (void)URLSession:(NSURLSession *)s webSocketTask:(NSURLSessionWebSocketTask *)t didOpenWithProtocol:(NSString *)p {
    self.openedProtocol = p ?: @"";
}
- (void)URLSession:(NSURLSession *)s webSocketTask:(NSURLSessionWebSocketTask *)t
    didCloseWithCode:(NSURLSessionWebSocketCloseCode)code reason:(NSData *)reason {
    self.closeCode = code;
}
- (void)URLSession:(NSURLSession *)s task:(NSURLSessionTask *)t didCompleteWithError:(NSError *)e {
    self.completedError = e;
    self.completed = YES;
    dispatch_semaphore_signal(self.done);
}
- (void)wait { CHECK(dispatch_semaphore_wait(self.done, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC)) == 0); }
@end

static NSURLSessionWebSocketMessage *receive(NSURLSessionWebSocketTask *t, NSError **err) {
    __block NSURLSessionWebSocketMessage *m = nil;
    __block NSError *e = nil;
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    [t receiveMessageWithCompletionHandler:^(NSURLSessionWebSocketMessage *msg, NSError *error) {
        m = msg;
        e = error;
        dispatch_semaphore_signal(done);
    }];
    CHECK(dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC)) == 0);
    if (err) *err = e;
    return m;
}

int main(void) {
    /* the server */
    NSTask *server = [NSTask new];
    server.executableURL = [NSURL fileURLWithPath:@"/usr/bin/python3"];
    server.arguments = @[@"tests/foundation/urlserver.py"];
    NSPipe *portPipe = [NSPipe pipe], *stdinPipe = [NSPipe pipe];
    server.standardOutput = portPipe;
    server.standardInput = stdinPipe;
    NSError *e = nil;
    if (![server launchAndReturnError:&e]) {
        printf("urlsession skipped (no python3)\n");
        return 0;
    }
    NSMutableString *line = [NSMutableString string];
    while (![line hasSuffix:@"\n"]) {
        NSData *d = [portPipe.fileHandleForReading readDataOfLength:1];
        if (!d.length) break;
        [line appendString:text(d)];
    }
    int port = line.intValue;
    CHECK(port > 0);
    base = [NSString stringWithFormat:@"http://127.0.0.1:%d", port];
    NSURLSession *s = [NSURLSession sharedSession];

    /* a plain GET */
    Result r = fetch(s, [NSURLRequest requestWithURL:U(@"/hello")]);
    CHECK(!r.error && [text(r.data) isEqual:@"hello world"]);
    CHECK(r.response.statusCode == 200 && [r.response.MIMEType isEqual:@"text/plain"] &&
          [r.response.textEncodingName isEqual:@"utf-8"] && r.response.expectedContentLength == 11);
    CHECK([[r.response valueForHTTPHeaderField:@"x-test"] isEqual:@"yes"]);
    CHECK([r.response.suggestedFilename isEqual:@"hello"]);
    CHECK([[NSHTTPURLResponse localizedStringForStatusCode:404] isEqual:@"not found"]);

    /* status codes are not errors */
    r = fetch(s, [NSURLRequest requestWithURL:U(@"/missing")]);
    CHECK(!r.error && r.response.statusCode == 404 && [text(r.data) isEqual:@"nope"]);

    /* redirects: followed (absolute and relative), and too many */
    r = fetch(s, [NSURLRequest requestWithURL:U(@"/redirect")]);
    CHECK(!r.error && [text(r.data) isEqual:@"hello world"] && [r.response.URL.path isEqual:@"/hello"]);
    r = fetch(s, [NSURLRequest requestWithURL:U(@"/relative/redirect")]);
    CHECK(!r.error && [text(r.data) isEqual:@"hello world"]);
    r = fetch(s, [NSURLRequest requestWithURL:U(@"/loop")]);
    CHECK(r.error.code == NSURLErrorHTTPTooManyRedirects && [r.error.domain isEqual:NSURLErrorDomain]);

    /* POST bodies, the content type defaulting, other methods */
    NSMutableURLRequest *post = [NSMutableURLRequest requestWithURL:U(@"/echo")];
    post.HTTPMethod = @"POST";
    post.HTTPBody = [@"a=1&b=2" dataUsingEncoding:NSUTF8StringEncoding];
    r = fetch(s, post);
    CHECK([text(r.data) isEqual:@"a=1&b=2"] &&
          [[r.response valueForHTTPHeaderField:@"Content-Type"] isEqual:@"application/x-www-form-urlencoded"]);
    [post setValue:@"application/json" forHTTPHeaderField:@"content-type"];
    CHECK([[post valueForHTTPHeaderField:@"Content-Type"] isEqual:@"application/json"]);
    r = fetch(s, post);
    CHECK([[r.response valueForHTTPHeaderField:@"Content-Type"] isEqual:@"application/json"]);
    NSMutableURLRequest *put = [NSMutableURLRequest requestWithURL:U(@"/anything")];
    put.HTTPMethod = @"PUT";
    __block NSData *putData = nil;
    dispatch_semaphore_t putDone = dispatch_semaphore_create(0);
    [[s uploadTaskWithRequest:put fromData:[@"xyz" dataUsingEncoding:NSUTF8StringEncoding]
            completionHandler:^(NSData *d, NSURLResponse *resp, NSError *err) {
                putData = d;
                dispatch_semaphore_signal(putDone);
            }] resume];
    dispatch_semaphore_wait(putDone, DISPATCH_TIME_FOREVER);
    CHECK([text(putData) isEqual:@"put:xyz"]);
    NSMutableURLRequest *head = [NSMutableURLRequest requestWithURL:U(@"/hello")];
    head.HTTPMethod = @"HEAD";
    r = fetch(s, head);
    CHECK(r.response.statusCode == 200 && r.data.length == 0);
    /* 303 after POST becomes a GET (and /method is a 404 here) */
    NSMutableURLRequest *see = [NSMutableURLRequest requestWithURL:U(@"/seeother")];
    see.HTTPMethod = @"POST";
    see.HTTPBody = [@"x" dataUsingEncoding:NSUTF8StringEncoding];
    r = fetch(s, see);
    CHECK(r.response.statusCode == 404 && [r.response.URL.path isEqual:@"/method"]);

    /* compressed bodies are decoded; a user agent is sent */
    r = fetch(s, [NSURLRequest requestWithURL:U(@"/gzip")]);
    CHECK(r.data.length == 1000 && ((const char *)r.data.bytes)[999] == 'z');
    r = fetch(s, [NSURLRequest requestWithURL:U(@"/agent")]);
    CHECK([text(r.data) containsString:@"CFNetwork/"]);

    /* cookies, through an ephemeral session's own storage */
    NSURLSession *eph = [NSURLSession sessionWithConfiguration:[NSURLSessionConfiguration ephemeralSessionConfiguration]];
    fetch(eph, [NSURLRequest requestWithURL:U(@"/setcookie")]);
    CHECK([eph.configuration.HTTPCookieStorage cookiesForURL:U(@"/")].count == 2);
    r = fetch(eph, [NSURLRequest requestWithURL:U(@"/cookies")]);
    CHECK([text(r.data) containsString:@"flavor=oat"] && [text(r.data) containsString:@"other=1"]);
    r = fetch(s, [NSURLRequest requestWithURL:U(@"/cookies")]);
    CHECK(![text(r.data) containsString:@"flavor"]);

    /* errors: nothing listening, a bad scheme */
    r = fetch(s, [NSURLRequest requestWithURL:[NSURL URLWithString:@"http://127.0.0.1:1/"]]);
    CHECK(r.error.code == NSURLErrorCannotConnectToHost && !r.data);
    CHECK([r.error.userInfo[NSURLErrorFailingURLStringErrorKey] isEqual:@"http://127.0.0.1:1/"]);

    /* a proxy's answer is not the server's */
    setenv("https_proxy", base.UTF8String, 1);
    r = fetch(s, [NSURLRequest requestWithURL:[NSURL URLWithString:@"https://nowhere.invalid/"]]);
    unsetenv("https_proxy");
    CHECK(!r.response && [r.error.domain isEqual:NSURLErrorDomain] && r.error.code != NSURLErrorCannotFindHost);

    /* a timeout */
    NSMutableURLRequest *slow = [NSMutableURLRequest requestWithURL:U(@"/slow")];
    slow.timeoutInterval = 1;
    r = fetch(s, slow);
    CHECK(r.error.code == NSURLErrorTimedOut);

    /* data: and file: URLs */
    r = fetch(s, [NSURLRequest requestWithURL:[NSURL URLWithString:@"data:text/plain;base64,aGk="]]);
    CHECK([text(r.data) isEqual:@"hi"] && [((NSURLResponse *)r.response).MIMEType isEqual:@"text/plain"]);
    r = fetch(s, [NSURLRequest requestWithURL:[NSURL URLWithString:@"data:,a%20b"]]);
    CHECK([text(r.data) isEqual:@"a b"]);
    NSString *file = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"bitten-url-%d.json", getpid()]];
    [@"{}" writeToFile:file atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    r = fetch(s, [NSURLRequest requestWithURL:[NSURL fileURLWithPath:file]]);
    CHECK([text(r.data) isEqual:@"{}"] && [((NSURLResponse *)r.response).MIMEType isEqual:@"application/json"] &&
          ![r.response isKindOfClass:[NSHTTPURLResponse class]]);
    [[NSFileManager defaultManager] removeItemAtPath:file error:NULL];

    /* a session the program lets go of before it starts the task */
    __block NSString *late = nil;
    dispatch_semaphore_t lateDone = dispatch_semaphore_create(0);
    NSURLSessionDataTask *lone;
    @autoreleasepool {
        lone = [[NSURLSession sessionWithConfiguration:[NSURLSessionConfiguration ephemeralSessionConfiguration]]
              dataTaskWithURL:U(@"/hello") completionHandler:^(NSData *d, NSURLResponse *resp, NSError *err) {
                  late = text(d);
                  dispatch_semaphore_signal(lateDone);
              }];
    }
    [lone resume];
    CHECK(dispatch_semaphore_wait(lateDone, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC)) == 0);
    CHECK([late isEqual:@"hello world"]);

    /* a streamed body: in chunks, or whole when its length is known; a
     * redirect that repeats it asks for another stream */
    NSData *bytes = [@"from a stream" dataUsingEncoding:NSUTF8StringEncoding];
    NSMutableURLRequest *streamed = [NSMutableURLRequest requestWithURL:U(@"/how")];
    streamed.HTTPMethod = @"POST";
    streamed.HTTPBody = bytes;
    streamed.HTTPBodyStream = [NSInputStream inputStreamWithData:bytes];
    CHECK(!streamed.HTTPBody && streamed.HTTPBodyStream);
    r = fetch(s, streamed);
    CHECK(!r.error && [text(r.data) isEqual:@"chunked:from a stream"]);
    streamed.HTTPBodyStream = [NSInputStream inputStreamWithData:bytes];
    [streamed setValue:@"13" forHTTPHeaderField:@"Content-Length"];
    r = fetch(s, streamed);
    CHECK(!r.error && [text(r.data) isEqual:@"length 13:from a stream"]);
    [streamed setValue:nil forHTTPHeaderField:@"Content-Length"];
    streamed.URL = U(@"/again");
    streamed.HTTPBodyStream = [NSInputStream inputStreamWithData:bytes];
    r = fetch(s, streamed);
    CHECK(r.error.code == NSURLErrorRequestBodyStreamExhausted && [r.error.domain isEqual:NSURLErrorDomain]);
    for (int given = 0; given < 2; given++) {
        Watcher *feeder = [Watcher new];
        NSURLSession *fs = [NSURLSession sessionWithConfiguration:[NSURLSessionConfiguration ephemeralSessionConfiguration]
                                                         delegate:feeder delegateQueue:nil];
        feeder.nextStream = given ? [NSInputStream inputStreamWithData:bytes] : nil;
        streamed.URL = U(@"/how");
        streamed.HTTPBodyStream = nil;
        [[fs uploadTaskWithStreamedRequest:streamed] resume];
        [feeder wait];
        CHECK(feeder.streamsGiven == 1);
        if (given) CHECK(!feeder.completedError && [text(feeder.received) isEqual:@"chunked:from a stream"]);
        else CHECK(feeder.completedError.code == NSURLErrorRequestBodyStreamExhausted);
        /* what was sent is told, of a length nobody knows */
        CHECK(feeder.sent == (given ? 13 : 0) && !feeder.sentWrongly);
        if (given) CHECK(feeder.expectedToSend == NSURLSessionTransferSizeUnknown);
        [fs finishTasksAndInvalidate];
    }
    for (int known = 0; known < 2; known++) {
        Watcher *feeder = [Watcher new];
        NSURLSession *fs = [NSURLSession sessionWithConfiguration:[NSURLSessionConfiguration ephemeralSessionConfiguration]
                                                         delegate:feeder delegateQueue:nil];
        NSMutableData *much = [NSMutableData dataWithLength:3000000];
        NSMutableURLRequest *q = [NSMutableURLRequest requestWithURL:U(@"/how")];
        q.HTTPMethod = @"POST";
        q.HTTPBodyStream = [NSInputStream inputStreamWithData:much];
        if (known) [q setValue:@"3000000" forHTTPHeaderField:@"Content-Length"];
        NSURLSessionTask *t = [fs dataTaskWithRequest:q];
        [t resume];
        [feeder wait];
        CHECK(!feeder.completedError && feeder.received.length == 3000000 + (known ? 15 : 8));
        CHECK(feeder.sent == 3000000 && !feeder.sentWrongly && t.countOfBytesSent == 3000000);
        CHECK(feeder.expectedToSend == (known ? 3000000 : NSURLSessionTransferSizeUnknown));
        CHECK(t.countOfBytesExpectedToSend == feeder.expectedToSend);
        [fs finishTasksAndInvalidate];
    }

    /* a stream that cannot be read fails with its own error, not as cancelled */
    streamed.HTTPBodyStream = [NSInputStream inputStreamWithFileAtPath:@"/nowhere/at/all"];
    r = fetch(s, streamed);
    CHECK([r.error.domain isEqual:NSPOSIXErrorDomain] && r.error.code == 2 && !r.data);
    streamed.HTTPBodyStream = [NSInputStream inputStreamWithFileAtPath:@"/"];
    r = fetch(s, streamed);
    CHECK([r.error.domain isEqual:NSPOSIXErrorDomain] && r.error.code == 21);

    /* uploads from a file, one of them sent again by a redirect */
    NSString *bodyFile = [NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat:@"bitten upload of a file with a long name, %d \u00e9\u65e5.bin", getpid()]];
    NSURL *bodyURL = [NSURL fileURLWithPath:bodyFile];
    for (int i = 0; i < 3; i++) {
        NSMutableData *content = [NSMutableData dataWithLength:(NSUInteger[]){5, 0, 2000000}[i]];
        memset(content.mutableBytes, 'f', content.length);
        CHECK([content writeToURL:bodyURL atomically:NO]);
        for (NSString *path in @[@"/how", @"/again"]) {
            NSMutableURLRequest *q = [NSMutableURLRequest requestWithURL:U(path)];
            q.HTTPMethod = @"POST";
            __block NSData *answer = nil;
            __block NSError *failure = nil;
            dispatch_semaphore_t up = dispatch_semaphore_create(0);
            [[s uploadTaskWithRequest:q fromFile:bodyURL completionHandler:^(NSData *d, NSURLResponse *resp, NSError *err) {
                answer = d;
                failure = err;
                dispatch_semaphore_signal(up);
            }] resume];
            CHECK(dispatch_semaphore_wait(up, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC)) == 0);
            NSMutableData *expected = [[[NSString stringWithFormat:@"length %lu:", (unsigned long)content.length]
                dataUsingEncoding:NSUTF8StringEncoding] mutableCopy];
            [expected appendData:content];
            CHECK(!failure && [answer isEqual:expected]);
        }
    }
    [[NSFileManager defaultManager] removeItemAtPath:bodyFile error:NULL];
    __block NSError *noFile = nil;
    dispatch_semaphore_t noFileDone = dispatch_semaphore_create(0);
    [[s uploadTaskWithRequest:streamed fromFile:bodyURL completionHandler:^(NSData *d, NSURLResponse *resp, NSError *err) {
        noFile = err;
        dispatch_semaphore_signal(noFileDone);
    }] resume];
    CHECK(dispatch_semaphore_wait(noFileDone, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC)) == 0);
    CHECK(noFile.code == NSURLErrorFileDoesNotExist && [noFile.domain isEqual:NSURLErrorDomain]);

    /* delegates: response, data in pieces, metrics, refusing a redirect */
    Watcher *w = [Watcher new];
    NSURLSession *ds = [NSURLSession sessionWithConfiguration:[NSURLSessionConfiguration defaultSessionConfiguration]
                                                     delegate:w delegateQueue:nil];
    NSURLSessionDataTask *dt = [ds dataTaskWithURL:U(@"/big")];
    CHECK(dt.state == NSURLSessionTaskStateSuspended && dt.taskIdentifier > 0);
    [dt resume];
    [w wait];
    CHECK(!w.completedError && w.received.length == 256 * 4096 && dt.state == NSURLSessionTaskStateCompleted);
    CHECK(((const unsigned char *)w.received.bytes)[257] == 1 && w.sawMetrics && dt.countOfBytesReceived == 256 * 4096);
    w.refuseRedirect = YES;
    w.received = [NSMutableData data];
    [[ds dataTaskWithURL:U(@"/redirect")] resume];
    [w wait];
    CHECK(w.redirects == 1 && [text(w.received) isEqual:@""]);

    /* downloads */
    [[ds downloadTaskWithURL:U(@"/hello")] resume];
    [w wait];
    CHECK([w.downloaded isEqual:@"hello world"]);
    __block NSString *dl = nil;
    dispatch_semaphore_t dlDone = dispatch_semaphore_create(0);
    [[s downloadTaskWithURL:U(@"/hello") completionHandler:^(NSURL *loc, NSURLResponse *resp, NSError *err) {
        dl = [NSString stringWithContentsOfFile:loc.path encoding:NSUTF8StringEncoding error:NULL];
        dispatch_semaphore_signal(dlDone);
    }] resume];
    dispatch_semaphore_wait(dlDone, DISPATCH_TIME_FOREVER);
    CHECK([dl isEqual:@"hello world"]);
    /* and redirected ones */
    w.refuseRedirect = NO;
    w.downloaded = nil;
    [[ds downloadTaskWithURL:U(@"/redirect")] resume];
    [w wait];
    CHECK(w.redirects == 2 && !w.completedError && [w.downloaded isEqual:@"hello world"]);
    dl = nil;
    [[s downloadTaskWithURL:U(@"/relative/redirect") completionHandler:^(NSURL *loc, NSURLResponse *resp, NSError *err) {
        dl = [NSString stringWithContentsOfFile:loc.path encoding:NSUTF8StringEncoding error:NULL];
        dispatch_semaphore_signal(dlDone);
    }] resume];
    dispatch_semaphore_wait(dlDone, DISPATCH_TIME_FOREVER);
    CHECK([dl isEqual:@"hello world"]);

    /* cancelling, before and during */
    NSURLSessionDataTask *never = [ds dataTaskWithURL:U(@"/hello")];
    [never cancel];
    [w wait];
    CHECK(w.completedError.code == NSURLErrorCancelled);
    NSURLSessionDataTask *during = [ds dataTaskWithURL:U(@"/slow")];
    [during resume];
    usleep(200000);
    [during cancel];
    [w wait];
    CHECK(w.completedError.code == NSURLErrorCancelled);

    /* and while the delegate has yet to answer: about a stream, a response
     * and a redirect */
    for (int question = 0; question < 3; question++) {
        Watcher *quiet = [Watcher new];
        quiet.silent = YES;
        NSURLSession *qs = [NSURLSession sessionWithConfiguration:[NSURLSessionConfiguration ephemeralSessionConfiguration]
                                                         delegate:quiet delegateQueue:nil];
        streamed.URL = U(@"/how");
        streamed.HTTPBodyStream = nil;
        NSURLSessionTask *t = question == 0   ? [qs uploadTaskWithStreamedRequest:streamed]
                              : question == 1 ? [qs dataTaskWithURL:U(@"/hello")]
                                              : [qs dataTaskWithURL:U(@"/redirect")];
        [t resume];
        CHECK(dispatch_semaphore_wait(quiet.asked, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC)) == 0);
        CHECK(!quiet.completed && t.state == NSURLSessionTaskStateRunning);
        [t cancel];
        [quiet wait];
        CHECK(quiet.completedError.code == NSURLErrorCancelled && t.state == NSURLSessionTaskStateCompleted);
        [qs finishTasksAndInvalidate];
    }

    /* WebSockets: open, the server's greeting, echo (fragmented text and
     * binary), ping, and a close from the server */
    NSString *wsBase = [base stringByReplacingOccurrencesOfString:@"http:" withString:@"ws:"];
    NSURLSessionWebSocketTask *ws = [ds webSocketTaskWithURL:[NSURL URLWithString:[wsBase stringByAppendingString:@"/ws"]]
                                                   protocols:@[@"chat", @"other"]];
    [ws resume];
    NSError *we = nil;
    NSURLSessionWebSocketMessage *m = receive(ws, &we);
    CHECK(m && m.type == NSURLSessionWebSocketMessageTypeString && [m.string isEqual:@"welcome"]);
    CHECK([w.openedProtocol isEqual:@"chat"] && ((NSHTTPURLResponse *)ws.response).statusCode == 101);
    __block NSError *sendErr = (id)@"unset";
    dispatch_semaphore_t sent = dispatch_semaphore_create(0);
    [ws sendMessage:[[NSURLSessionWebSocketMessage alloc] initWithString:@"echo me"] completionHandler:^(NSError *err) {
        sendErr = err;
        dispatch_semaphore_signal(sent);
    }];
    dispatch_semaphore_wait(sent, DISPATCH_TIME_FOREVER);
    CHECK(sendErr == nil);
    m = receive(ws, &we);
    CHECK([m.string isEqual:@"echo me"]);
    [ws sendMessage:[[NSURLSessionWebSocketMessage alloc] initWithData:[NSData dataWithBytes:"\x01\x02" length:2]]
        completionHandler:^(NSError *err) {}];
    m = receive(ws, &we);
    CHECK(m.type == NSURLSessionWebSocketMessageTypeData && m.data.length == 2 && ((const char *)m.data.bytes)[1] == 2);
    __block int pongs = 0;
    dispatch_semaphore_t ponged = dispatch_semaphore_create(0);
    [ws sendPingWithPongReceiveHandler:^(NSError *err) {
        if (!err) pongs++;
        dispatch_semaphore_signal(ponged);
    }];
    CHECK(dispatch_semaphore_wait(ponged, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC)) == 0 && pongs == 1);
    [ws sendMessage:[[NSURLSessionWebSocketMessage alloc] initWithString:@"close please"] completionHandler:^(NSError *err) {}];
    [w wait];
    CHECK(w.closeCode == 4000 && [text(ws.closeReason) isEqual:@"bye"]);
    m = receive(ws, &we);
    CHECK(!m && we);

    /* WebSocket to nothing */
    NSURLSessionWebSocketTask *nows = [ds webSocketTaskWithURL:[NSURL URLWithString:@"ws://127.0.0.1:1/"]];
    [nows resume];
    [w wait];
    CHECK(w.completedError.code == NSURLErrorCannotConnectToHost);

    /* invalidation */
    [ds finishTasksAndInvalidate];
    [stdinPipe.fileHandleForWriting closeFile];
    [server waitUntilExit];
    printf("urlsession ok\n");
    return 0;
}
