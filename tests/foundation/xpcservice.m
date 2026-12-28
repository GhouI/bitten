// An app and the XPC service in its bundle, both this program: the first run
// lays out an app around copies of itself and starts it. Calls with objects,
// structures and reply blocks both ways, synchronous calls, a reply that
// never comes, a crash, and the restart after it.
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)
#define SERVICE @"org.bitten.test.helper"

typedef struct { double rate; int code; } Result;
typedef struct { double a, b, c; } Big;

static BOOL wait_for(BOOL (^cond)(void)) {
    for (int i = 0; i < 1000 && !cond(); i++) usleep(10000);
    return cond();
}

@interface Job : NSObject <NSSecureCoding>
@property (copy) NSString *name;
@property (copy) NSURL *url;
@property int passes;
@end
@implementation Job
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)c {
    [c encodeObject:self.name forKey:@"name"];
    [c encodeObject:self.url forKey:@"url"];
    [c encodeInt:self.passes forKey:@"passes"];
}
- (instancetype)initWithCoder:(NSCoder *)c {
    if ((self = [super init])) {
        self.name = [c decodeObjectOfClass:[NSString class] forKey:@"name"];
        self.url = [c decodeObjectOfClass:[NSURL class] forKey:@"url"];
        self.passes = [c decodeIntForKey:@"passes"];
    }
    return self;
}
@end

@protocol Progress
- (void)progress:(double)p seconds:(int)s info:(NSString *)info;
- (void)ask:(NSString *)question withReply:(void (^)(NSString *answer))reply;
@end

@protocol Helper
- (void)setLevel:(NSInteger)level name:(NSString *)name;
- (void)run:(Job *)job fast:(BOOL)fast withReply:(void (^)(Result))reply;
- (void)describe:(NSString *)s with:(NSDictionary *)d withReply:(void (^)(NSString *text, NSError *error, float half, Big big, NSInteger last))reply;
- (void)pidWithReply:(void (^)(int pid, NSInteger level))reply;
- (void)forget:(void (^)(void))reply;
- (void)raise:(void (^)(void))reply;
- (void)crash;
@end

@interface Service : NSObject <NSXPCListenerDelegate, Helper>
@property (weak) NSXPCConnection *connection;
@property NSInteger level;
@end
static NSInteger shared_level;
@implementation Service
- (BOOL)listener:(NSXPCListener *)l shouldAcceptNewConnection:(NSXPCConnection *)c {
    Service *s = [Service new];
    s.connection = c;
    c.exportedInterface = [NSXPCInterface interfaceWithProtocol:@protocol(Helper)];
    c.exportedObject = s;
    c.remoteObjectInterface = [NSXPCInterface interfaceWithProtocol:@protocol(Progress)];
    [c resume];
    return YES;
}
- (void)setLevel:(NSInteger)level name:(NSString *)name { shared_level = name ? -1 : level; }
- (void)run:(Job *)job fast:(BOOL)fast withReply:(void (^)(Result))reply {
    id<Progress> app = self.connection.remoteObjectProxy;
    for (int i = 1; i <= 50; i++) [app progress:i / 50.0 seconds:i info:i == 50 ? job.url.path : nil];
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        [app ask:job.name withReply:^(NSString *answer) {
            reply((Result){job.passes + 0.5, fast && [answer isEqualToString:@"clip!"] ? 7 : 1});
        }];
    });
}
- (void)describe:(NSString *)s with:(NSDictionary *)d withReply:(void (^)(NSString *, NSError *, float, Big, NSInteger))reply {
    NSError *e = [NSError errorWithDomain:@"Test" code:[d[@"code"] integerValue] userInfo:@{NSLocalizedDescriptionKey : s}];
    reply(NSXPCConnection.currentConnection == self.connection ? [s uppercaseString] : nil, e, 0.5f, (Big){1, 2, 3}, -9);
}
- (void)pidWithReply:(void (^)(int, NSInteger))reply { reply(getpid(), shared_level); }
- (void)forget:(void (^)(void))reply {}
- (void)raise:(void (^)(void))reply { [NSException raise:@"Test" format:@"on purpose"]; }
- (void)crash { _exit(3); }
@end

@interface App : NSObject <Progress>
@property int calls;
@property int last;
@property (copy) NSString *info;
@end
@implementation App
- (void)progress:(double)p seconds:(int)s info:(NSString *)info {
    CHECK(s == self.last + 1 && p == s / 50.0);
    self.last = s;
    self.info = info;
    self.calls++;
}
- (void)ask:(NSString *)question withReply:(void (^)(NSString *))reply { reply([question stringByAppendingString:@"!"]); }
@end

static NSXPCConnection *connect(App *app) {
    NSXPCConnection *c = [[NSXPCConnection alloc] initWithServiceName:SERVICE];
    c.remoteObjectInterface = [NSXPCInterface interfaceWithProtocol:@protocol(Helper)];
    c.exportedInterface = [NSXPCInterface interfaceWithProtocol:@protocol(Progress)];
    c.exportedObject = app;
    [c resume];
    return c;
}

static void run_app(void) {
    App *app = [App new];
    NSXPCConnection *c = connect(app);
    __block int interrupted = 0, invalidated = 0;
    c.interruptionHandler = ^{ interrupted++; };
    c.invalidationHandler = ^{ invalidated++; };
    __block NSInteger failure = 0;
    id<Helper> helper = [c remoteObjectProxyWithErrorHandler:^(NSError *e) { failure = e.code; }];

    [helper setLevel:4 name:nil];
    Job *job = [Job new];
    job.name = @"clip";
    job.url = [NSURL fileURLWithPath:@"/tmp/a b.mp4"];
    job.passes = 2;
    __block Result result = {0, 0};
    __block BOOL done = NO;
    [helper run:job fast:YES withReply:^(Result r) { result = r; done = YES; }];
    CHECK(wait_for(^{ return done; }));
    CHECK(result.rate == 2.5 && result.code == 7);
    CHECK(app.calls == 50 && [app.info isEqualToString:@"/tmp/a b.mp4"]);

    id<Helper> sync = [c synchronousRemoteObjectProxyWithErrorHandler:^(NSError *e) { failure = e.code; }];
    __block NSString *text = nil;
    __block NSError *error = nil;
    [sync describe:@"loud" with:@{@"code" : @12} withReply:^(NSString *t, NSError *e, float half, Big big, NSInteger last) {
        CHECK(half == 0.5f && big.a == 1 && big.c == 3 && last == -9);
        text = t;
        error = e;
    }];
    CHECK([text isEqualToString:@"LOUD"] && error.code == 12 && [error.localizedDescription isEqualToString:@"loud"]);

    // One process per service, whatever the number of connections.
    __block int pid = 0, pid2 = 0;
    [sync pidWithReply:^(int p, NSInteger level) { pid = p; CHECK(level == 4); }];
    NSXPCConnection *c2 = connect(app);
    [[c2 synchronousRemoteObjectProxyWithErrorHandler:^(NSError *e) {}] pidWithReply:^(int p, NSInteger level) { pid2 = p; }];
    CHECK(pid && pid != getpid() && pid == pid2 && c.processIdentifier == pid);
    [c2 invalidate];

    [sync forget:^{ CHECK(!"called"); }];
    CHECK(failure == NSXPCConnectionInterrupted && !interrupted);
    failure = 0;
    [sync raise:^{ CHECK(!"called"); }];
    CHECK(failure == NSXPCConnectionInterrupted && !interrupted);

    failure = 0;
    [helper crash];
    [sync pidWithReply:^(int p, NSInteger level) { CHECK(!"answered by a dead service"); }];
    CHECK(failure == NSXPCConnectionInterrupted);
    CHECK(wait_for(^{ return (BOOL)(interrupted == 1); }));
    CHECK(!invalidated);
    [sync pidWithReply:^(int p, NSInteger level) { pid2 = p; CHECK(level == 0); }];
    CHECK(pid2 && pid2 != pid);

    [c invalidate];
    CHECK(wait_for(^{ return (BOOL)(invalidated == 1); }));
    failure = 0;
    [helper setLevel:1 name:@"late"];
    CHECK(wait_for(^{ return (BOOL)(failure == NSXPCConnectionInvalid); }));
    CHECK(interrupted == 1);
    printf("%d\n", pid2);
}

static void write_bundle(NSString *dir, NSString *program, NSString *identifier, NSString *type) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *macos = [dir stringByAppendingPathComponent:@"Contents/MacOS"];
    CHECK([fm createDirectoryAtPath:macos withIntermediateDirectories:YES attributes:nil error:NULL]);
    CHECK([fm copyItemAtPath:program toPath:[macos stringByAppendingPathComponent:@"main"] error:NULL]);
    NSDictionary *info = @{@"CFBundleIdentifier" : identifier, @"CFBundleExecutable" : @"main", @"CFBundlePackageType" : type};
    CHECK([info writeToFile:[dir stringByAppendingPathComponent:@"Contents/Info.plist"] atomically:YES]);
}

int main(void) {
    @autoreleasepool {
        NSString *me = [NSBundle mainBundle].bundleIdentifier;
        if ([me isEqualToString:SERVICE]) {
            static Service *delegate;
            delegate = [Service new];
            [NSXPCListener serviceListener].delegate = delegate;
            [[NSXPCListener serviceListener] resume];
        }
        if ([me isEqualToString:@"org.bitten.test.app"]) {
            run_app();
            return 0;
        }
        NSString *tmp = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"bitten-xpc-%d", getpid()]];
        NSString *program = [NSBundle mainBundle].executablePath, *app = [tmp stringByAppendingPathComponent:@"Test.app"];
        write_bundle(app, program, @"org.bitten.test.app", @"APPL");
        write_bundle([app stringByAppendingPathComponent:@"Contents/XPCServices/Helper.xpc"], program, SERVICE, @"XPC!");
        NSTask *task = [NSTask new];
        task.executableURL = [NSURL fileURLWithPath:[app stringByAppendingPathComponent:@"Contents/MacOS/main"]];
        NSPipe *out = [NSPipe pipe];
        task.standardOutput = out;
        CHECK([task launchAndReturnError:NULL]);
        NSString *said = [[NSString alloc] initWithData:[out.fileHandleForReading readDataToEndOfFile] encoding:NSUTF8StringEncoding];
        [task waitUntilExit];
        [[NSFileManager defaultManager] removeItemAtPath:tmp error:NULL];
        if (task.terminationStatus) printf("%s", said.UTF8String);
        CHECK(task.terminationStatus == 0);
        // The service went with the app (its pipe end closed, or the read above would not have ended).
        CHECK(said.intValue > 0);
    }
    printf("ok\n");
    return 0;
}
