// NSURLProtocol under NSURLSession and NSURLConnection, NSURLConnection's
// delegate, NSURLDownload, NSURLComponents, and NSUserNotification.
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

static NSString *text(NSData *d) { return [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding]; }
static NSURL *U(NSString *s) { return [NSURL URLWithString:s]; }
static void spin(BOOL (^until)(void)) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:20];
    while (!until()) {
        CHECK(end.timeIntervalSinceNow > 0);
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    }
}

// test://hello answers, test://moved redirects there, test://bad fails,
// test://secret asks for a password, test://never says nothing.
static int stops;
@interface TestProtocol : NSURLProtocol <NSURLAuthenticationChallengeSender>
@end
@implementation TestProtocol
+ (BOOL)canInitWithRequest:(NSURLRequest *)r { return [r.URL.scheme isEqual:@"test"]; }
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)r { return r; }
- (void)answer:(NSString *)s {
    NSURLResponse *r = [[NSURLResponse alloc] initWithURL:self.request.URL MIMEType:@"text/plain" expectedContentLength:-1
                                         textEncodingName:@"utf-8"];
    [self.client URLProtocol:self didReceiveResponse:r cacheStoragePolicy:NSURLCacheStorageNotAllowed];
    for (NSString *part in [s componentsSeparatedByString:@"|"])
        [self.client URLProtocol:self didLoadData:[part dataUsingEncoding:NSUTF8StringEncoding]];
    [self.client URLProtocolDidFinishLoading:self];
}
- (void)startLoading {
    NSString *host = self.request.URL.host;
    if ([host isEqual:@"hello"]) {
        // the loading thread has a run loop that works
        [[NSRunLoop currentRunLoop] performBlock:^{
            [self answer:[NSString stringWithFormat:@"hel|lo %@", [NSURLProtocol propertyForKey:@"who" inRequest:self.request] ?: @"you"]];
        }];
    } else if ([host isEqual:@"moved"]) {
        NSHTTPURLResponse *r = [[NSHTTPURLResponse alloc] initWithURL:self.request.URL statusCode:302 HTTPVersion:@"HTTP/1.1"
                                                         headerFields:@{@"Location" : @"test://hello"}];
        [self.client URLProtocol:self wasRedirectedToRequest:[NSURLRequest requestWithURL:U(@"test://hello")] redirectResponse:r];
    } else if ([host isEqual:@"bad"]) {
        [self.client URLProtocol:self didFailWithError:[NSError errorWithDomain:@"Test" code:7 userInfo:nil]];
    } else if ([host isEqual:@"secret"]) {
        NSURLProtectionSpace *space = [[NSURLProtectionSpace alloc] initWithHost:@"secret" port:0 protocol:@"test" realm:@"r"
                                                            authenticationMethod:NSURLAuthenticationMethodHTTPBasic];
        [self.client URLProtocol:self
            didReceiveAuthenticationChallenge:[[NSURLAuthenticationChallenge alloc] initWithProtectionSpace:space proposedCredential:nil
                                                                                       previousFailureCount:0 failureResponse:nil
                                                                                                      error:nil sender:self]];
    }
}
- (void)stopLoading { stops++; }
- (void)useCredential:(NSURLCredential *)c forAuthenticationChallenge:(NSURLAuthenticationChallenge *)x {
    [self answer:[NSString stringWithFormat:@"%@:%@", c.user, c.password]];
}
- (void)continueWithoutCredentialForAuthenticationChallenge:(NSURLAuthenticationChallenge *)x { [self answer:@"none"]; }
- (void)cancelAuthenticationChallenge:(NSURLAuthenticationChallenge *)x {
    [self.client URLProtocol:self didFailWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorUserCancelledAuthentication
                                                                   userInfo:nil]];
}
@end

static NSString *fetch(NSURLSession *s, NSURLRequest *r, NSError **error) {
    __block NSString *out = nil;
    __block NSError *failed = nil;
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    [[s dataTaskWithRequest:r completionHandler:^(NSData *d, NSURLResponse *resp, NSError *e) {
        out = d ? text(d) : nil;
        failed = e;
        dispatch_semaphore_signal(done);
    }] resume];
    CHECK(dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC)) == 0);
    if (error) *error = failed;
    return out;
}

@interface Watcher : NSObject <NSURLConnectionDataDelegate, NSURLDownloadDelegate, NSUserNotificationCenterDelegate>
@property NSMutableString *log;
@property NSMutableData *data;
@property BOOL done, refuse;
@property NSString *destination, *created;
@property NSError *error;
@end
@implementation Watcher
- (instancetype)init {
    if ((self = [super init])) {
        _log = [NSMutableString string];
        _data = [NSMutableData data];
    }
    return self;
}
- (NSURLRequest *)connection:(NSURLConnection *)c willSendRequest:(NSURLRequest *)r redirectResponse:(NSURLResponse *)response {
    CHECK([NSThread isMainThread]);
    [_log appendString:response ? @"redirect " : @"send "];
    return response && _refuse ? nil : r;
}
- (void)connection:(NSURLConnection *)c didReceiveResponse:(NSURLResponse *)r { [_log appendString:@"response "]; }
- (void)connection:(NSURLConnection *)c didReceiveData:(NSData *)d { [_data appendData:d]; }
- (void)connection:(NSURLConnection *)c willSendRequestForAuthenticationChallenge:(NSURLAuthenticationChallenge *)x {
    CHECK([x.protectionSpace.realm isEqual:@"r"]);
    [x.sender useCredential:[NSURLCredential credentialWithUser:@"me" password:@"pw" persistence:NSURLCredentialPersistenceNone]
        forAuthenticationChallenge:x];
}
- (void)connectionDidFinishLoading:(NSURLConnection *)c {
    CHECK([NSThread isMainThread]);
    [_log appendString:@"finish"];
    self.done = YES;
}
- (void)connection:(NSURLConnection *)c didFailWithError:(NSError *)e {
    self.error = e;
    self.done = YES;
}
- (void)downloadDidBegin:(NSURLDownload *)d { [_log appendString:@"begin "]; }
- (void)download:(NSURLDownload *)d decideDestinationWithSuggestedFilename:(NSString *)name {
    [_log appendFormat:@"%@ ", name];
    [d setDestination:_destination allowOverwrite:NO];
}
- (void)download:(NSURLDownload *)d didCreateDestination:(NSString *)path { self.created = path; }
- (void)downloadDidFinish:(NSURLDownload *)d { self.done = YES; }
- (void)download:(NSURLDownload *)d didFailWithError:(NSError *)e {
    self.error = e;
    self.done = YES;
}
- (void)userNotificationCenter:(NSUserNotificationCenter *)center didDeliverNotification:(NSUserNotification *)n {
    [_log appendFormat:@"%@ ", n.identifier];
}
@end

static void sessions(void) {
    NSError *e;
    NSURLRequest *hello = [NSURLRequest requestWithURL:U(@"test://hello")];
    CHECK(!fetch([NSURLSession sharedSession], hello, &e) && [e.domain isEqual:NSURLErrorDomain]);
    CHECK([NSURLProtocol registerClass:[TestProtocol class]] && ![NSURLProtocol registerClass:[NSObject class]]);
    CHECK([fetch([NSURLSession sharedSession], hello, &e) isEqual:@"hello you"] && !e);
    // a session of one's own knows only the classes its configuration names
    NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    CHECK(!fetch([NSURLSession sessionWithConfiguration:cfg], hello, &e) && e);
    cfg.protocolClasses = @[ [TestProtocol class] ];
    NSURLSession *own = [NSURLSession sessionWithConfiguration:cfg];

    NSMutableURLRequest *named = [hello mutableCopy];
    [NSURLProtocol setProperty:@"Ann" forKey:@"who" inRequest:named];
    CHECK([fetch(own, named, &e) isEqual:@"hello Ann"]);
    [NSURLProtocol removePropertyForKey:@"who" inRequest:named];
    CHECK([fetch(own, named, &e) isEqual:@"hello you"]);
    CHECK([fetch(own, [NSURLRequest requestWithURL:U(@"test://moved")], &e) isEqual:@"hello you"]);
    CHECK(!fetch(own, [NSURLRequest requestWithURL:U(@"test://bad")], &e) && [e.domain isEqual:@"Test"] && e.code == 7);
    CHECK([fetch(own, [NSURLRequest requestWithURL:U(@"test://secret")], &e) isEqual:@"none"]);
    CHECK(!fetch(own, [NSURLRequest requestWithURL:U(@"test://never") cachePolicy:0 timeoutInterval:0.3], &e) &&
          e.code == NSURLErrorTimedOut);

    // cancelling stops the protocol
    int before = stops;
    __block NSInteger code = 0;
    NSURLSessionDataTask *t = [own dataTaskWithURL:U(@"test://never")
                                 completionHandler:^(NSData *d, NSURLResponse *r, NSError *error) { code = error.code; }];
    [t resume];
    usleep(100000);
    [t cancel];
    spin(^{ return (BOOL)(code != 0 && stops > before); });
    CHECK(code == NSURLErrorCancelled);
}

static void connections(void) {
    CHECK([NSURLConnection canHandleRequest:[NSURLRequest requestWithURL:U(@"test://hello")]]);
    CHECK(![NSURLConnection canHandleRequest:[NSURLRequest requestWithURL:U(@"nothing://x")]]);

    Watcher *w = [Watcher new];
    NSURLConnection *c = [NSURLConnection connectionWithRequest:[NSURLRequest requestWithURL:U(@"test://moved")] delegate:w];
    CHECK(!w.done);
    spin(^{ return w.done; });
    CHECK([w.log isEqual:@"send redirect response finish"] && [text(w.data) isEqual:@"hello you"]);
    CHECK([c.originalRequest.URL.host isEqual:@"moved"] && [c.currentRequest.URL.host isEqual:@"hello"]);

    // refusing a redirect: its response is the answer
    w = [Watcher new];
    w.refuse = YES;
    c = [NSURLConnection connectionWithRequest:[NSURLRequest requestWithURL:U(@"test://moved")] delegate:w];
    spin(^{ return w.done; });
    CHECK([w.log isEqual:@"send redirect response finish"] && !w.data.length);

    w = [Watcher new];
    c = [[NSURLConnection alloc] initWithRequest:[NSURLRequest requestWithURL:U(@"test://secret")] delegate:w startImmediately:NO];
    [c scheduleInRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    [c start];
    spin(^{ return w.done; });
    CHECK([text(w.data) isEqual:@"me:pw"]);

    w = [Watcher new];
    c = [NSURLConnection connectionWithRequest:[NSURLRequest requestWithURL:U(@"test://bad")] delegate:w];
    spin(^{ return w.done; });
    CHECK(w.error.code == 7 && ![w.log hasSuffix:@"finish"]);

    // nothing is said after a cancel
    w = [Watcher new];
    c = [NSURLConnection connectionWithRequest:[NSURLRequest requestWithURL:U(@"test://hello")] delegate:w];
    [c cancel];
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
    CHECK(!w.done && !w.log.length);

    __block NSString *got = nil;
    [NSURLConnection sendAsynchronousRequest:[NSURLRequest requestWithURL:U(@"data:,abc")] queue:[NSOperationQueue mainQueue]
                           completionHandler:^(NSURLResponse *r, NSData *d, NSError *error) { got = text(d); }];
    spin(^{ return (BOOL)(got != nil); });
    CHECK([got isEqual:@"abc"]);
}

static void downloads(void) {
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSUUID UUID].UUIDString];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    NSString *taken = [dir stringByAppendingPathComponent:@"a.txt"];
    [@"old" writeToFile:taken atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    Watcher *w = [Watcher new];
    w.destination = taken;
    NSURLDownload *d = [[NSURLDownload alloc] initWithRequest:[NSURLRequest requestWithURL:U(@"test://hello")] delegate:w];
    spin(^{ return w.done; });
    CHECK(d && !w.error && [w.log isEqual:@"begin hello "]);
    CHECK([w.created isEqual:[dir stringByAppendingPathComponent:@"a-1.txt"]]);
    CHECK([[NSString stringWithContentsOfFile:w.created encoding:NSUTF8StringEncoding error:NULL] isEqual:@"hello you"]);
    CHECK([[NSString stringWithContentsOfFile:taken encoding:NSUTF8StringEncoding error:NULL] isEqual:@"old"]);

    w = [Watcher new];
    w.destination = [dir stringByAppendingPathComponent:@"missing/b.txt"];
    d = [[NSURLDownload alloc] initWithRequest:[NSURLRequest requestWithURL:U(@"test://hello")] delegate:w];
    spin(^{ return w.done; });
    CHECK(w.error.code == NSURLErrorCannotCreateFile);
    [[NSFileManager defaultManager] removeItemAtPath:dir error:NULL];

    // a session's download task goes through a protocol too, redirects and all
    __block NSString *got = nil;
    [[[NSURLSession sharedSession] downloadTaskWithURL:U(@"test://moved") completionHandler:^(NSURL *file, NSURLResponse *r, NSError *error) {
        NSString *s = [NSString stringWithContentsOfFile:file.path encoding:NSUTF8StringEncoding error:NULL];
        got = s ?: @"";
    }] resume];
    spin(^{ return (BOOL)(got != nil); });
    CHECK([got isEqual:@"hello you"]);
}

static void components(void) {
    NSURLComponents *c = [NSURLComponents componentsWithString:@"https://me:p%40w@example.com:8080/a%20b/c?x=1&y=%26&z#top"];
    CHECK([c.scheme isEqual:@"https"] && [c.user isEqual:@"me"] && [c.password isEqual:@"p@w"] && [c.host isEqual:@"example.com"]);
    CHECK(c.port.intValue == 8080 && [c.path isEqual:@"/a b/c"] && [c.percentEncodedPath isEqual:@"/a%20b/c"] && [c.fragment isEqual:@"top"]);
    CHECK(c.queryItems.count == 3 && [c.queryItems[1].value isEqual:@"&"] && !c.queryItems[2].value);
    CHECK([[c.string substringWithRange:c.rangeOfHost] isEqual:@"example.com"] && [[c.string substringWithRange:c.rangeOfPort] isEqual:@"8080"]);
    CHECK([c.string isEqual:@"https://me:p%40w@example.com:8080/a%20b/c?x=1&y=%26&z#top"] && [[c copy] isEqual:c]);

    c = [NSURLComponents new];
    CHECK([c.string isEqual:@""] && c.rangeOfScheme.location == NSNotFound);
    c.scheme = @"http";
    c.host = @"h";
    c.path = @"/q?";
    c.queryItems = @[ [NSURLQueryItem queryItemWithName:@"a b" value:@"1&2=3"], [NSURLQueryItem queryItemWithName:@"n" value:nil] ];
    CHECK([c.URL.absoluteString isEqual:@"http://h/q%3F?a%20b=1%262%3D3&n"]);
    c.path = @"relative";
    CHECK(!c.string && !c.URL);
    c = [NSURLComponents componentsWithString:@"http://[::1]:90/"];
    CHECK([c.host isEqual:@"[::1]"] && c.port.intValue == 90);
    CHECK([[NSURLComponents componentsWithString:@"/a b"].percentEncodedPath isEqual:@"/a%20b"]);
    CHECK(![NSURLComponents componentsWithString:@"/a b" encodingInvalidCharacters:NO] && ![NSURLComponents componentsWithString:@"http://a b/"]);
    BOOL raised = NO;
    @try { c.scheme = @"1x"; } @catch (NSException *x) { raised = [x.name isEqual:NSInvalidArgumentException]; }
    CHECK(raised);
    @try { [c valueForKey:@"nothing"]; } @catch (NSException *x) { raised = [x.name isEqual:NSUndefinedKeyException]; }
    CHECK(raised);
}

static void notifications(void) {
    NSUserNotificationCenter *center = NSUserNotificationCenter.defaultUserNotificationCenter;
    Watcher *w = [Watcher new];
    center.delegate = w;
    NSUserNotification *n = [NSUserNotification new];
    n.identifier = @"one";
    n.title = @"Title";
    n.additionalActions = @[ [NSUserNotificationAction actionWithIdentifier:@"later" title:@"Later"] ];
    CHECK([n.additionalActions[0].identifier isEqual:@"later"] && [n.additionalActions[0].title isEqual:@"Later"]);
    [center deliverNotification:n];
    n.identifier = @"two";
    n.deliveryDate = [NSDate dateWithTimeIntervalSinceNow:0.2];
    [center scheduleNotification:n];
    n.identifier = @"three";
    [center scheduleNotification:n];
    [center removeScheduledNotification:n];
    CHECK(center.scheduledNotifications.count == 1);
    spin(^{ return (BOOL)(center.deliveredNotifications.count == 2); });
    spin(^{ return [w.log isEqual:@"one two "]; });
    CHECK(center.deliveredNotifications[0].actualDeliveryDate && !center.scheduledNotifications.count);
    [center removeDeliveredNotification:center.deliveredNotifications[0]];
    CHECK(center.deliveredNotifications.count == 1);
    [center removeAllDeliveredNotifications];
    CHECK(!center.deliveredNotifications.count);
    center.delegate = nil;
}

int main(void) {
    @autoreleasepool {
        sessions();
        connections();
        downloads();
        components();
        notifications();
        printf("urlprotocol ok\n");
    }
    return 0;
}
