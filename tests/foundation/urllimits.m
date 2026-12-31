// How many transfers a program can have under way (server:
// tests/foundation/urlserver.py): open ones leave timers, queues and
// operations running however many there are, a host gets no more
// connections than HTTPMaximumConnectionsPerHost and the rest wait their
// turn, and an invalidated session takes no more tasks.
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)
#define SOON dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC)

static NSString *base;
static NSURL *U(NSString *path) { return [NSURL URLWithString:[base stringByAppendingString:path]]; }
static NSString *text(NSData *d) { return [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding]; }

/* Asks the server, in a session of its own so that no limit is in the way. */
static NSString *ask(NSString *path) {
    __block NSString *out = nil;
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    NSURLSession *s = [NSURLSession sessionWithConfiguration:[NSURLSessionConfiguration ephemeralSessionConfiguration]];
    [[s dataTaskWithURL:U(path) completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
        out = text(d);
        dispatch_semaphore_signal(done);
    }] resume];
    CHECK(dispatch_semaphore_wait(done, SOON) == 0);
    [s finishTasksAndInvalidate];
    return out;
}
static int holding(void) { return ask(@"/held").intValue; }
static int mostHeld(void) { return [[ask(@"/held") componentsSeparatedByString:@" "].lastObject intValue]; }
static void waitForHeld(int n) {
    for (int i = 0; holding() != n; i++) {
        CHECK(i < 400);
        usleep(25000);
    }
}
static NSURLSession *session(NSInteger limit, double whole) {
    NSURLSessionConfiguration *c = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    if (limit) c.HTTPMaximumConnectionsPerHost = limit;
    if (whole) c.timeoutIntervalForResource = whole;
    return [NSURLSession sessionWithConfiguration:c];
}

/* What came of a group of tasks, in the order they ended. */
@interface Outcomes : NSObject
@property NSMutableArray<NSString *> *lines;
@property dispatch_semaphore_t ended;
@end
@implementation Outcomes
- (instancetype)init {
    if ((self = [super init])) {
        _lines = [NSMutableArray array];
        _ended = dispatch_semaphore_create(0);
    }
    return self;
}
- (NSURLSessionDataTask *)task:(NSString *)name in:(NSURLSession *)s path:(NSString *)path {
    return [s dataTaskWithURL:U(path) completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
        @synchronized(self) {
            [self.lines addObject:[NSString stringWithFormat:@"%@ %@", name, e ? @(e.code).stringValue : text(d)]];
        }
        dispatch_semaphore_signal(self.ended);
    }];
}
- (void)wait:(int)n {
    while (n--) CHECK(dispatch_semaphore_wait(self.ended, SOON) == 0);
}
- (NSUInteger)count {
    @synchronized(self) { return self.lines.count; }
}
@end

/* The queues all of a program shares go on: a timer is on time, and more
 * blocks than there are workers all run. */
static void sharedWorkRuns(void) {
    dispatch_semaphore_t ran = dispatch_semaphore_create(0);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 50 * NSEC_PER_MSEC), dispatch_get_global_queue(0, 0),
                   ^{ dispatch_semaphore_signal(ran); });
    CHECK(dispatch_semaphore_wait(ran, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)) == 0);
    for (int i = 0; i < 100; i++) dispatch_async(dispatch_get_global_queue(0, 0), ^{ dispatch_semaphore_signal(ran); });
    for (int i = 0; i < 100; i++)
        CHECK(dispatch_semaphore_wait(ran, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)) == 0);
    [[NSOperationQueue new] addOperationWithBlock:^{ dispatch_semaphore_signal(ran); }];
    CHECK(dispatch_semaphore_wait(ran, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)) == 0);
}

/* Answers after a moment, on a thread of its own. */
@interface SlowAnswer : NSURLProtocol
@end
@implementation SlowAnswer
+ (BOOL)canInitWithRequest:(NSURLRequest *)r { return [r.URL.scheme isEqual:@"slow"]; }
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)r { return r; }
- (void)startLoading {
    [NSThread detachNewThreadWithBlock:^{
        usleep(100000);
        [self.client URLProtocol:self didReceiveResponse:[[NSURLResponse alloc] initWithURL:self.request.URL MIMEType:nil
                                                             expectedContentLength:4 textEncodingName:nil]
              cacheStoragePolicy:NSURLCacheStorageNotAllowed];
        [self.client URLProtocol:self didLoadData:[@"slow" dataUsingEncoding:NSUTF8StringEncoding]];
        [self.client URLProtocolDidFinishLoading:self];
    }];
}
- (void)stopLoading {}
@end

int main(void) {
    NSTask *server = [NSTask new];
    server.executableURL = [NSURL fileURLWithPath:@"/usr/bin/python3"];
    server.arguments = @[@"tests/foundation/urlserver.py"];
    NSPipe *portPipe = [NSPipe pipe], *stdinPipe = [NSPipe pipe];
    server.standardOutput = portPipe;
    server.standardInput = stdinPipe;
    NSError *e = nil;
    if (![server launchAndReturnError:&e]) {
        printf("urllimits skipped (no python3)\n");
        return 0;
    }
    NSMutableString *line = [NSMutableString string];
    while (![line hasSuffix:@"\n"]) {
        NSData *d = [portPipe.fileHandleForReading readDataOfLength:1];
        if (!d.length) break;
        [line appendString:text(d)];
    }
    CHECK(line.intValue > 0);
    base = [NSString stringWithFormat:@"http://127.0.0.1:%d", line.intValue];

    /* a host has six connections unless the program says otherwise, and the
     * other tasks take their turn as those end */
    CHECK([NSURLSessionConfiguration defaultSessionConfiguration].HTTPMaximumConnectionsPerHost == 6);
    for (int limit = 0; limit <= 2; limit += 2) {
        Outcomes *o = [Outcomes new];
        NSURLSession *s = session(limit, 0);
        int most = limit ?: 6;
        ask(@"/held-reset");
        for (int i = 0; i < 10; i++) [[o task:@"a" in:s path:@"/hold"] resume];
        waitForHeld(most);
        usleep(200000);
        CHECK(holding() == most && o.count == 0);
        for (int i = 0; i < 10; i++) {
            ask(@"/release");
            [o wait:1];
        }
        CHECK([o.lines isEqual:[@"a held,a held,a held,a held,a held,a held,a held,a held,a held,a held"
                                   componentsSeparatedByString:@","]]);
        CHECK(mostHeld() == most && holding() == 0);
        [s finishTasksAndInvalidate];
    }

    /* who waits goes by priority, then by who came first; cancelling one that
     * waits ends it at once, and one whose time runs out ends too */
    {
        Outcomes *o = [Outcomes new];
        NSURLSession *s = session(1, 0);
        [[o task:@"holder" in:s path:@"/hold"] resume];
        waitForHeld(1);
        NSURLSessionTask *cancelled = nil;
        for (NSString *name in @[@"first", @"second", @"dropped", @"urgent"]) {
            NSURLSessionTask *t = [o task:name in:s path:@"/hello"];
            if ([name isEqual:@"urgent"]) t.priority = NSURLSessionTaskPriorityHigh;
            if ([name isEqual:@"dropped"]) cancelled = t;
            [t resume];
        }
        usleep(200000);
        CHECK(o.count == 0 && cancelled.state == NSURLSessionTaskStateRunning);
        [cancelled cancel];
        [o wait:1];
        CHECK([o.lines isEqual:@[@"dropped -999"]] && cancelled.state == NSURLSessionTaskStateCompleted);
        ask(@"/release");
        [o wait:4];
        CHECK([o.lines isEqual:(@[@"dropped -999", @"holder held", @"urgent hello world", @"first hello world", @"second hello world"])]);

        Outcomes *late = [Outcomes new];
        NSURLSession *brief = session(1, 1);
        [[late task:@"holder" in:brief path:@"/hold"] resume];
        [[late task:@"late" in:brief path:@"/hello"] resume];
        [late wait:2];
        CHECK([late.lines containsObject:@"holder -1001"] && [late.lines containsObject:@"late -1001"]);

        /* cancelling the session ends those that wait as well */
        Outcomes *all = [Outcomes new];
        [[all task:@"a" in:s path:@"/hold"] resume];
        waitForHeld(1);
        for (int i = 0; i < 30; i++) [[all task:@"a" in:s path:@"/hello"] resume];
        [s invalidateAndCancel];
        [all wait:31];
        for (NSString *l in all.lines) CHECK([l isEqual:@"a -999"]);
        waitForHeld(0);
    }

    /* times too long to count mean no limit */
    for (NSNumber *never in @[@1e8, @1e10, @1e15, @(__DBL_MAX__), @(__builtin_inf())]) {
        NSURLSessionConfiguration *c = [NSURLSessionConfiguration ephemeralSessionConfiguration];
        c.HTTPMaximumConnectionsPerHost = 1;
        c.timeoutIntervalForResource = c.timeoutIntervalForRequest = never.doubleValue;
        c.protocolClasses = @[SlowAnswer.class];
        NSURLSession *s = [NSURLSession sessionWithConfiguration:c];
        Outcomes *o = [Outcomes new];
        [[o task:@"holder" in:s path:@"/hold"] resume];
        waitForHeld(1);
        [[o task:@"next" in:s path:@"/hello"] resume];
        [[o task:@"moved" in:s path:@"/other-host"] resume];
        NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"slow://a/b"]];
        r.timeoutInterval = never.doubleValue;
        [[s dataTaskWithRequest:r completionHandler:^(NSData *d, NSURLResponse *resp, NSError *err) {
            @synchronized(o) { [o.lines addObject:err ? @"protocol failed" : text(d)]; }
            dispatch_semaphore_signal(o.ended);
        }] resume];
        [o wait:1];
        CHECK([o.lines isEqual:@[@"slow"]]);
        usleep(100000);
        CHECK(o.count == 1);
        ask(@"/release");
        [o wait:3];
        CHECK([o.lines isEqual:(@[@"slow", @"holder held", @"next hello world", @"moved hello world"])]);

        NSString *ws = [base stringByReplacingOccurrencesOfString:@"http:" withString:@"ws:"];
        NSMutableURLRequest *open = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:[ws stringByAppendingString:@"/ws"]]];
        open.timeoutInterval = never.doubleValue;
        NSURLSessionWebSocketTask *socket = [s webSocketTaskWithRequest:open];
        [socket receiveMessageWithCompletionHandler:^(NSURLSessionWebSocketMessage *m, NSError *err) {
            if ([m.string isEqual:@"welcome"]) dispatch_semaphore_signal(o.ended);
        }];
        [socket resume];
        [o wait:1];

        NSURLSessionTask *parked = [o task:@"parked" in:s path:@"/hello"];
        parked.earliestBeginDate = [NSDate dateWithTimeIntervalSinceNow:never.doubleValue];
        [parked resume];
        usleep(200000);
        CHECK(o.count == 4 && parked.state == NSURLSessionTaskStateRunning);
    }

    /* a redirect to another host waits for one of that host's connections,
     * having given back its own */
    {
        Outcomes *o = [Outcomes new];
        NSURLSession *s = session(1, 0);
        NSString *here = base;
        base = [base stringByReplacingOccurrencesOfString:@"127.0.0.1" withString:@"localhost"];
        [[o task:@"holder" in:s path:@"/hold"] resume];
        base = here;
        waitForHeld(1);
        NSURLSessionTask *moved = [o task:@"moved" in:s path:@"/other-host"];
        [moved resume];
        [[o task:@"next" in:s path:@"/hello"] resume];
        [o wait:1];
        CHECK([o.lines isEqual:@[@"next hello world"]] && moved.state == NSURLSessionTaskStateRunning);
        NSURLSessionTask *dropped = [o task:@"dropped" in:s path:@"/other-host"];
        [dropped resume];
        [[o task:@"next" in:s path:@"/hello"] resume];
        [o wait:1];
        [dropped cancel];
        [o wait:1];
        CHECK([o.lines.lastObject isEqual:@"dropped -999"]);
        ask(@"/release");
        [o wait:2];
        CHECK([o.lines containsObject:@"holder held"] && [o.lines.lastObject isEqual:@"moved hello world"]);
        [s finishTasksAndInvalidate];
    }

    /* more open transfers than there are shared workers */
    {
        Outcomes *o = [Outcomes new];
        for (int i = 0; i < 100; i++) [[o task:@"a" in:session(0, 0) path:@"/hold"] resume];
        waitForHeld(100);
        sharedWorkRuns();
        ask(@"/release-all");
        [o wait:100];
        for (NSString *l in o.lines) CHECK([l isEqual:@"a held"]);
    }
    /* and WebSockets, each with a message to send, whose server says nothing */
    {
        NSURLSession *s = session(0, 0);
        NSMutableArray *sockets = [NSMutableArray array];
        NSString *ws = [base stringByReplacingOccurrencesOfString:@"http:" withString:@"ws:"];
        dispatch_semaphore_t sent = dispatch_semaphore_create(0), got = dispatch_semaphore_create(0);
        for (int i = 0; i < 80; i++) {
            NSURLSessionWebSocketTask *t = [s webSocketTaskWithURL:
                [NSURL URLWithString:[ws stringByAppendingString:i < 70 ? @"/slow" : @"/ws"]]];
            [t sendMessage:[[NSURLSessionWebSocketMessage alloc] initWithString:@"x"]
                completionHandler:^(NSError *err) { if (!err) dispatch_semaphore_signal(sent); }];
            [t resume];
            if (i >= 70) [t receiveMessageWithCompletionHandler:^(NSURLSessionWebSocketMessage *m, NSError *err) {
                if ([m.string isEqual:@"welcome"]) dispatch_semaphore_signal(got);
            }];
            [sockets addObject:t];
        }
        for (int i = 0; i < 10; i++) CHECK(dispatch_semaphore_wait(sent, SOON) == 0 && dispatch_semaphore_wait(got, SOON) == 0);
        sharedWorkRuns();
        [s invalidateAndCancel];
    }

    /* a session that is over takes no more tasks */
    for (int i = 0; i < 2; i++) {
        NSURLSession *s = session(0, 0);
        if (i) [s invalidateAndCancel];
        else [s finishTasksAndInvalidate];
        NSString *raised = nil;
        @try {
            [s dataTaskWithURL:U(@"/hello") completionHandler:^(NSData *d, NSURLResponse *r, NSError *err) {}];
        } @catch (NSException *x) {
            raised = x.name;
        }
        CHECK([raised isEqual:NSGenericException]);
    }

    [stdinPipe.fileHandleForWriting closeFile];
    printf("urllimits ok\n");
    return 0;
}
