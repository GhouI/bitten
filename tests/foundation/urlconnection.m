// NSURLComponents, NSURLConnection and NSURLDownload, against the local
// server of the URLSession test.
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

static void components(void) {
    NSURLComponents *c = [NSURLComponents componentsWithString:@"https://me:pw@example.com:8080/a%20b?x=1&y=a%26b&z#end"];
    CHECK([c.scheme isEqual:@"https"] && [c.user isEqual:@"me"] && [c.password isEqual:@"pw"] && [c.host isEqual:@"example.com"]);
    CHECK([c.port isEqual:@8080] && [c.path isEqual:@"/a b"] && [c.percentEncodedPath isEqual:@"/a%20b"] && [c.fragment isEqual:@"end"]);
    CHECK(c.queryItems.count == 3 && [c.queryItems[1].value isEqual:@"a&b"] && [c.queryItems[2].name isEqual:@"z"] && !c.queryItems[2].value);
    c.queryItems = @[ [NSURLQueryItem queryItemWithName:@"q" value:@"1&2=3 4"], [NSURLQueryItem queryItemWithName:@"flag" value:nil] ];
    c.path = @"/new path";
    c.user = c.password = c.fragment = nil;
    c.port = nil;
    CHECK([c.string isEqual:@"https://example.com/new%20path?q=1%262%3D3%204&flag"]);
    CHECK([c.URL.host isEqual:@"example.com"] && [[c copy] isEqual:c]);
    c.path = @"relative";
    CHECK(!c.string && !c.URL); /* it needs a slash after a host */
    CHECK(![NSURLComponents componentsWithString:@"http://exa mple.com"] && ![NSURLComponents componentsWithString:@"http://a:port/"]);
    CHECK([[NSURLComponents componentsWithString:@"/a b"].percentEncodedPath isEqual:@"/a%20b"]);
    CHECK([[NSURLComponents componentsWithString:@"http://[::1]:80/"].host isEqual:@"[::1]"]);
    c = [NSURLComponents new];
    CHECK([c.string isEqual:@""] && !c.queryItems);
    c.scheme = @"mailto";
    c.path = @"someone@example.com";
    CHECK([c.string isEqual:@"mailto:someone@example.com"]);
}

@interface Watcher : NSObject <NSURLConnectionDataDelegate, NSURLDownloadDelegate>
@property NSMutableString *events;
@property NSMutableData *received;
@property NSString *folder, *created;
@property NSThread *thread;
@property BOOL over;
@property NSURLConnection *cancels;
@end
@implementation Watcher
- (instancetype)init {
    if ((self = [super init])) {
        _events = [NSMutableString string];
        _received = [NSMutableData data];
        _thread = [NSThread currentThread];
    }
    return self;
}
- (void)note:(NSString *)event {
    CHECK([NSThread currentThread] == _thread);
    if (![_events hasSuffix:event]) [_events appendString:event];
}
- (NSURLRequest *)connection:(NSURLConnection *)c willSendRequest:(NSURLRequest *)r redirectResponse:(NSURLResponse *)response {
    [self note:response ? @"redirect " : @"send "];
    return r;
}
- (void)connection:(NSURLConnection *)c didReceiveResponse:(NSURLResponse *)r {
    [self note:[NSString stringWithFormat:@"%ld ", (long)((NSHTTPURLResponse *)r).statusCode]];
    if (_cancels) { [c cancel]; [self note:@"cancelled "]; }
}
- (void)connection:(NSURLConnection *)c didReceiveData:(NSData *)d { [self note:@"data "]; [_received appendData:d]; }
- (void)connectionDidFinishLoading:(NSURLConnection *)c { [self note:@"end"]; _over = YES; }
- (void)connection:(NSURLConnection *)c didFailWithError:(NSError *)e { [self note:e.domain]; _over = YES; }
- (void)downloadDidBegin:(NSURLDownload *)d { [self note:@"begin "]; }
- (void)download:(NSURLDownload *)d didReceiveResponse:(NSURLResponse *)r { [self note:@"response "]; }
- (void)download:(NSURLDownload *)d decideDestinationWithSuggestedFilename:(NSString *)name {
    [self note:name];
    [d setDestination:[_folder stringByAppendingPathComponent:@"file.bin"] allowOverwrite:NO];
}
- (void)download:(NSURLDownload *)d didCreateDestination:(NSString *)path { _created = path; }
- (void)download:(NSURLDownload *)d didReceiveDataOfLength:(NSUInteger)n { [self note:@" data "]; }
- (void)downloadDidFinish:(NSURLDownload *)d { [self note:@"end"]; _over = YES; }
- (void)download:(NSURLDownload *)d didFailWithError:(NSError *)e { [self note:e.domain]; _over = YES; }
- (void)wait {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:20];
    while (!_over && limit.timeIntervalSinceNow > 0) [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:limit];
    CHECK(_over);
}
@end

int main(void) {
    @autoreleasepool {
        components();
        NSTask *server = [NSTask new];
        server.executableURL = [NSURL fileURLWithPath:@"/usr/bin/python3"];
        server.arguments = @[ @"tests/foundation/urlserver.py" ];
        NSPipe *out = [NSPipe pipe], *in = [NSPipe pipe];
        server.standardOutput = out;
        server.standardInput = in;
        if (![server launchAndReturnError:NULL]) {
            printf("urlconnection: the server's part skipped (no python3)\n");
            return 0;
        }
        NSMutableData *line = [NSMutableData data];
        for (NSData *d; ![[NSString alloc] initWithData:line encoding:NSUTF8StringEncoding].intValue || ((const char *)line.bytes)[line.length - 1] != '\n';) {
            d = [out.fileHandleForReading readDataOfLength:1];
            CHECK(d.length);
            [line appendData:d];
        }
        int port = [[NSString alloc] initWithData:line encoding:NSUTF8StringEncoding].intValue;
        NSURLRequest *(^request)(NSString *) = ^(NSString *path) {
            return [NSURLRequest requestWithURL:[NSURL URLWithString:[NSString stringWithFormat:@"http://127.0.0.1:%d%@", port, path]]];
        };

        Watcher *w = [Watcher new];
        NSURLConnection *c = [NSURLConnection connectionWithRequest:request(@"/redirect") delegate:w];
        [w wait];
        CHECK([w.events isEqual:@"send redirect 200 data end"] && w.received.length == 11 && [c.originalRequest.URL.path isEqual:@"/redirect"]);

        w = [Watcher new]; /* not before it is started */
        c = [[NSURLConnection alloc] initWithRequest:request(@"/big") delegate:w startImmediately:NO];
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        CHECK(!w.events.length);
        [c start];
        [w wait];
        CHECK(w.received.length == 256 * 4096);

        w = [Watcher new];
        w.cancels = c = [[NSURLConnection alloc] initWithRequest:request(@"/big") delegate:w];
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.3]];
        CHECK([w.events isEqual:@"send 200 cancelled "]);

        w = [Watcher new];
        c = [NSURLConnection connectionWithRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:@"http://127.0.0.1:1/"]] delegate:w];
        [w wait];
        CHECK([w.events isEqual:@"send NSURLErrorDomain"]);

        __block NSData *got = nil;
        [NSURLConnection sendAsynchronousRequest:request(@"/hello") queue:[NSOperationQueue mainQueue]
                               completionHandler:^(NSURLResponse *r, NSData *d, NSError *e) { got = d; }];
        for (int i = 0; !got && i < 200; i++) [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        CHECK(got.length == 11);

        char folder[] = "/tmp/bitten-download.XXXXXX";
        CHECK(mkdtemp(folder));
        for (int i = 0; i < 2; i++) { /* the second finds the name taken */
            w = [Watcher new];
            w.folder = @(folder);
            NSURLDownload *d = [[NSURLDownload alloc] initWithRequest:request(@"/big") delegate:w];
            [w wait];
            CHECK(d && [w.events isEqual:@"begin response big data end"]);
            CHECK([w.created.lastPathComponent isEqual:i ? @"file-1.bin" : @"file.bin"]);
            CHECK([NSData dataWithContentsOfFile:w.created].length == 256 * 4096);
        }
        [[NSFileManager defaultManager] removeItemAtPath:@(folder) error:NULL];
        [server terminate];
        printf("urlconnection: ok\n");
    }
    return 0;
}
