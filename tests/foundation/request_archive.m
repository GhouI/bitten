// NSURLRequest and NSMutableURLRequest archived: keyed (XML and binary,
// secure or not), NSArchiver's stream, and to an XPC service, as an updater
// hands its download to a helper. Every value comes back, the class with it.
#import <Foundation/Foundation.h>
#import <Foundation/NSArchiver.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)
#define SERVICE @"org.bitten.test.downloader"

@interface TaggedRequest : NSMutableURLRequest
@property (copy) NSString *tag;
@end
@implementation TaggedRequest
+ (BOOL)supportsSecureCoding { return YES; } /* it decodes for itself, so it must say so itself */
- (void)encodeWithCoder:(NSCoder *)c {
    [super encodeWithCoder:c];
    [c encodeObject:self.tag forKey:@"URL"];
}
- (instancetype)initWithCoder:(NSCoder *)c {
    if ((self = [super initWithCoder:c])) self.tag = [c decodeObjectOfClass:[NSString class] forKey:@"URL"];
    return self;
}
@end

/* An archive someone damaged: little is there, and that of the wrong kind. */
@interface DamagedRequest : NSMutableURLRequest
@end
@implementation DamagedRequest
- (void)encodeWithCoder:(NSCoder *)c {
    [c encodeObject:self.URL forKey:@"NS.url"];
    [c encodeObject:@5 forKey:@"NS.httpMethod"];
    [c encodeObject:@"soon" forKey:@"NS._timeoutInterval"];
    [c encodeObject:@{@"Accept" : @"*/*", @"Age" : @7} forKey:@"NS._allHTTPHeaderFields"];
    [c encodeObject:@"text" forKey:@"NS.httpBody"];
}
@end

@protocol Downloader
- (void)download:(NSURLRequest *)request withReply:(void (^)(NSURLRequest *request, NSString *seen))reply;
@end
@interface Service : NSObject <NSXPCListenerDelegate, Downloader>
@end
@implementation Service
- (BOOL)listener:(NSXPCListener *)l shouldAcceptNewConnection:(NSXPCConnection *)c {
    c.exportedInterface = [NSXPCInterface interfaceWithProtocol:@protocol(Downloader)];
    c.exportedObject = self;
    [c resume];
    return YES;
}
- (void)download:(NSURLRequest *)r withReply:(void (^)(NSURLRequest *, NSString *))reply {
    reply(r, [NSString stringWithFormat:@"%@ %@ %@ %@", NSStringFromClass([r class]), r.HTTPMethod, r.URL.absoluteString,
                                        [r valueForHTTPHeaderField:@"User-Agent"]]);
}
@end

static NSMutableURLRequest *filled(void) {
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://example.com/appcast.xml?a=1&b=%20"]
                                                     cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:12.345];
    r.mainDocumentURL = [NSURL URLWithString:@"https://example.com/"];
    r.networkServiceType = NSURLNetworkServiceTypeBackground;
    r.attribution = NSURLRequestAttributionUser;
    r.HTTPMethod = @"POST";
    r.HTTPBody = [NSData dataWithBytes:"\0\xff<&>" length:5];
    [r setValue:@"Updater/1.0 \u00e9" forHTTPHeaderField:@"User-Agent"];
    [r setValue:@"application/rss+xml" forHTTPHeaderField:@"Accept"];
    r.allowsCellularAccess = r.allowsExpensiveNetworkAccess = r.allowsConstrainedNetworkAccess = NO;
    r.assumesHTTP3Capable = r.requiresDNSSECValidation = r.HTTPShouldUsePipelining = YES;
    r.HTTPShouldHandleCookies = NO;
    [NSURLProtocol setProperty:@[ @"seen", @7 ] forKey:@"org.bitten.mark" inRequest:r];
    return r;
}

static void same(NSURLRequest *a, NSURLRequest *b) {
    CHECK(b && b != a && [b isEqual:a] && b.hash == a.hash);
    CHECK(b.URL == a.URL || [b.URL isEqual:a.URL]);
    CHECK(b.cachePolicy == a.cachePolicy && b.timeoutInterval == a.timeoutInterval);
    CHECK(b.mainDocumentURL == a.mainDocumentURL || [b.mainDocumentURL isEqual:a.mainDocumentURL]);
    CHECK(b.networkServiceType == a.networkServiceType && b.attribution == a.attribution);
    CHECK([b.HTTPMethod isEqual:a.HTTPMethod]);
    CHECK(b.HTTPBody == a.HTTPBody || [b.HTTPBody isEqual:a.HTTPBody]);
    CHECK(b.allHTTPHeaderFields == a.allHTTPHeaderFields || [b.allHTTPHeaderFields isEqual:a.allHTTPHeaderFields]);
    CHECK(b.allowsCellularAccess == a.allowsCellularAccess);
    CHECK(b.allowsExpensiveNetworkAccess == a.allowsExpensiveNetworkAccess);
    CHECK(b.allowsConstrainedNetworkAccess == a.allowsConstrainedNetworkAccess);
    CHECK(b.assumesHTTP3Capable == a.assumesHTTP3Capable && b.requiresDNSSECValidation == a.requiresDNSSECValidation);
    CHECK(b.HTTPShouldHandleCookies == a.HTTPShouldHandleCookies && b.HTTPShouldUsePipelining == a.HTTPShouldUsePipelining);
    id mark = [NSURLProtocol propertyForKey:@"org.bitten.mark" inRequest:a];
    CHECK(mark == [NSURLProtocol propertyForKey:@"org.bitten.mark" inRequest:b] ||
          [mark isEqual:[NSURLProtocol propertyForKey:@"org.bitten.mark" inRequest:b]]);
}

static id keyed(NSURLRequest *r, BOOL secure, NSPropertyListFormat format) {
    NSKeyedArchiver *a = [[NSKeyedArchiver alloc] initRequiringSecureCoding:secure];
    a.outputFormat = format;
    [a encodeObject:r forKey:NSKeyedArchiveRootObjectKey];
    [a finishEncoding];
    CHECK(a.encodedData.length);
    NSError *error = nil;
    id back = secure ? [NSKeyedUnarchiver unarchivedObjectOfClass:[NSURLRequest class] fromData:a.encodedData error:&error]
                     : [NSKeyedUnarchiver unarchiveObjectWithData:a.encodedData];
    CHECK(!error);
    return back;
}

static void archives(void) {
    CHECK([NSURLRequest conformsToProtocol:@protocol(NSSecureCoding)] && [NSURLRequest supportsSecureCoding]);
    CHECK([NSMutableURLRequest conformsToProtocol:@protocol(NSCoding)] && [NSMutableURLRequest supportsSecureCoding]);

    NSMutableURLRequest *full = filled();
    NSArray<NSURLRequest *> *all = @[
        full, [full copy], [NSURLRequest requestWithURL:[NSURL URLWithString:@"http://example.com"]], [NSMutableURLRequest new],
    ];
    for (NSURLRequest *r in all) {
        Class c = [r isKindOfClass:[NSMutableURLRequest class]] ? [NSMutableURLRequest class] : [NSURLRequest class];
        for (int secure = 0; secure < 2; secure++)
            for (int xml = 0; xml < 2; xml++) {
                id back = keyed(r, secure, xml ? NSPropertyListXMLFormat_v1_0 : NSPropertyListBinaryFormat_v1_0);
                CHECK([back isMemberOfClass:c]);
                same(r, back);
            }
        id back = [NSUnarchiver unarchiveObjectWithData:[NSArchiver archivedDataWithRootObject:r]];
        CHECK([back isMemberOfClass:c]);
        same(r, back);
    }

    /* what comes back can be changed, and is no part of the first */
    NSMutableURLRequest *back = keyed(full, YES, NSPropertyListBinaryFormat_v1_0);
    [back setValue:nil forHTTPHeaderField:@"accept"];
    [back addValue:@"x" forHTTPHeaderField:@"user-agent"];
    [NSURLProtocol removePropertyForKey:@"org.bitten.mark" inRequest:back];
    CHECK(back.allHTTPHeaderFields.count == 1 && [[back valueForHTTPHeaderField:@"User-Agent"] hasSuffix:@",x"]);
    CHECK(full.allHTTPHeaderFields.count == 2 && [NSURLProtocol propertyForKey:@"org.bitten.mark" inRequest:full]);

    /* the same request twice is one object */
    NSArray *pair = [NSKeyedUnarchiver unarchiveObjectWithData:[NSKeyedArchiver archivedDataWithRootObject:@[ full, full ]]];
    CHECK(pair.count == 2 && pair[0] == pair[1]);

    /* a subclass keeps its own values, whatever it calls them */
    TaggedRequest *tagged = [TaggedRequest requestWithURL:full.URL];
    tagged.tag = @"beta";
    TaggedRequest *tb = keyed(tagged, YES, NSPropertyListXMLFormat_v1_0);
    CHECK([tb isMemberOfClass:[TaggedRequest class]] && [tb.tag isEqual:@"beta"]);
    same(tagged, tb);

    NSURLRequest *damaged = keyed([DamagedRequest requestWithURL:full.URL], YES, NSPropertyListBinaryFormat_v1_0);
    CHECK([damaged.URL isEqual:full.URL] && [damaged.HTTPMethod isEqual:@"GET"] && damaged.timeoutInterval == 60);
    CHECK([damaged.allHTTPHeaderFields isEqual:@{@"Accept" : @"*/*"}]);
    CHECK(!damaged.HTTPBody);
    CHECK(damaged.HTTPShouldHandleCookies && damaged.allowsCellularAccess && !damaged.assumesHTTP3Capable);

    /* a property that cannot be archived is not lost in silence */
    [NSURLProtocol setProperty:[NSObject new] forKey:@"org.bitten.object" inRequest:full];
    BOOL raised = NO;
    @try {
        [NSKeyedArchiver archivedDataWithRootObject:full];
    } @catch (NSException *e) {
        raised = [e.name isEqual:NSInvalidArchiveOperationException];
    }
    CHECK(raised);
}

/* ---- an app and its helper ---- */

static int app(void) {
    NSXPCConnection *c = [[NSXPCConnection alloc] initWithServiceName:SERVICE];
    c.remoteObjectInterface = [NSXPCInterface interfaceWithProtocol:@protocol(Downloader)];
    [c resume];
    NSMutableURLRequest *r = filled();
    for (int i = 0; i < 2; i++) {
        NSURLRequest *sent = i ? [r copy] : r;
        __block NSURLRequest *back = nil;
        __block NSString *seen = nil;
        [[c synchronousRemoteObjectProxyWithErrorHandler:^(NSError *e) { printf("error %s\n", e.description.UTF8String); }]
             download:sent withReply:^(NSURLRequest *b, NSString *s) {
            back = b;
            seen = s;
        }];
        NSString *want = [NSString stringWithFormat:@"%@ POST https://example.com/appcast.xml?a=1&b=%%20 Updater/1.0 \u00e9",
                                                    i ? @"NSURLRequest" : @"NSMutableURLRequest"];
        CHECK([seen isEqual:want]);
        same(sent, back);
    }
    [c invalidate];
    printf("request_archive ok\n");
    return 0;
}

static void bundle(NSString *path, NSString *identifier, NSString *program) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *contents = [path stringByAppendingPathComponent:@"Contents"];
    NSString *macos = [contents stringByAppendingPathComponent:@"MacOS"];
    CHECK([fm createDirectoryAtPath:macos withIntermediateDirectories:YES attributes:nil error:NULL]);
    NSDictionary *info = @{@"CFBundleIdentifier" : identifier, @"CFBundleExecutable" : @"program",
                           @"CFBundlePackageType" : [path.pathExtension isEqual:@"xpc"] ? @"XPC!" : @"APPL"};
    CHECK([info writeToFile:[contents stringByAppendingPathComponent:@"Info.plist"] atomically:YES]);
    CHECK([fm copyItemAtPath:program toPath:[macos stringByAppendingPathComponent:@"program"] error:NULL]);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        NSBundle *me = [NSBundle mainBundle];
        if ([me.bundleIdentifier isEqual:SERVICE]) {
            NSXPCListener *listener = [NSXPCListener serviceListener];
            static Service *service;
            listener.delegate = service = [Service new];
            [listener resume];
            return 0;
        }
        if (me.bundleIdentifier) return app();
        archives();
        NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSUUID UUID].UUIDString];
        NSString *program = me.executablePath, *path = [dir stringByAppendingPathComponent:@"T.app"];
        bundle(path, @"org.bitten.test.app", program);
        bundle([path stringByAppendingPathComponent:@"Contents/XPCServices/Downloader.xpc"], SERVICE, program);
        NSTask *t = [NSTask new];
        t.executableURL = [NSURL fileURLWithPath:[path stringByAppendingPathComponent:@"Contents/MacOS/program"]];
        CHECK([t launchAndReturnError:NULL]);
        [t waitUntilExit];
        [[NSFileManager defaultManager] removeItemAtPath:dir error:NULL];
        return t.terminationStatus;
    }
}
