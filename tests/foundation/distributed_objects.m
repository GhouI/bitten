/* Distributed objects between two processes: this program starts itself as
 * the server and talks to it. */
#import <Foundation/Foundation.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

typedef struct { int kind; double at[3]; } Mark;

@protocol Client
- (int)twice:(int)n;
- (oneway void)progress:(in bycopy NSString *)what;
@end
@protocol Counter
- (int)next;
@end
@protocol Server <NSObject>
- (double)add:(int)a to:(double)b;
- (Mark)scale:(Mark)m by:(double)f;
- (bycopy NSArray *)reverse:(in bycopy NSArray *)a;
- (BOOL)split:(in bycopy NSString *)s head:(out bycopy NSString **)head left:(inout int *)left;
- (char *)shout:(const char *)s;
- (oneway void)note:(in bycopy NSData *)data;
- (NSUInteger)notedBytes;
- (id<Counter>)counter;
- (BOOL)isYours:(in byref id)object;
- (unsigned long)connect:(in byref id<Client>)client;
- (id)same:(id)object;
- (void)refuse:(in bycopy NSString *)why;
- (void)nap:(double)seconds;
- (oneway void)quit;
@end

@interface Counter : NSObject <Counter> { int _n; }
@end
@implementation Counter
- (int)next { return ++_n; }
@end

@interface Service : NSObject <Server, NSConnectionDelegate> {
    NSUInteger _bytes;
    Counter *_counter;
    BOOL _quit;
    int _accepted;
}
@end
@implementation Service
- (double)add:(int)a to:(double)b { return a + b; }
- (Mark)scale:(Mark)m by:(double)f {
    for (int i = 0; i < 3; i++) m.at[i] *= f;
    m.kind++;
    return m;
}
- (NSArray *)reverse:(NSArray *)a { return a.reverseObjectEnumerator.allObjects; }
- (BOOL)split:(NSString *)s head:(NSString **)head left:(int *)left {
    *head = [s substringToIndex:1];
    *left = (int)s.length - 1 + *left;
    return YES;
}
- (char *)shout:(const char *)s {
    static char loud[32];
    snprintf(loud, sizeof loud, "%s!", s);
    return loud;
}
- (void)note:(NSData *)data { _bytes += data.length; }
- (NSUInteger)notedBytes { return _bytes; }
- (id)counter { return _counter ?: (_counter = [Counter new]); }
- (BOOL)isYours:(id)object { return object == _counter; }
- (unsigned long)connect:(id<Client>)client {
    [(NSDistantObject *)client setProtocolForProxy:@protocol(Client)];
    [client progress:@"half"];
    return (unsigned long)[client twice:21] + (unsigned long)_accepted * 100;
}
- (id)same:(id)object { return object; }
- (void)refuse:(NSString *)why { [NSException raise:@"Refusal" format:@"%@", why]; }
- (void)nap:(double)seconds { usleep((unsigned)(seconds * 1e6)); }
- (void)hidden {}
- (void)quit { _quit = YES; }
- (BOOL)quitting { return _quit; }
- (BOOL)connection:(NSConnection *)server shouldMakeNewConnection:(NSConnection *)c {
    _accepted++;
    return c != server;
}
@end

@interface Me : NSObject <Client>
@property int asked, deaths;
@property (copy) NSString *heard;
@end
@implementation Me
- (int)twice:(int)n {
    self.asked++;
    return 2 * n;
}
- (void)progress:(NSString *)what { self.heard = what; }
- (void)died:(NSNotification *)n { self.deaths++; }
@end

static NSString *raised(void (^block)(void)) {
    @try {
        block();
    } @catch (NSException *e) {
        return [NSString stringWithFormat:@"%@: %@", e.name, e.reason];
    }
    return nil;
}

static int serve(NSString *name) {
    Service *service = [Service new];
    NSConnection *c = [[NSConnection alloc] initWithReceivePort:[NSPort port] sendPort:nil];
    c.rootObject = [NSProtocolChecker protocolCheckerWithTarget:service protocol:@protocol(Server)];
    c.delegate = service;
    if (![c registerName:name]) return 9;
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:50]; /* should the client die */
    while (!service.quitting && limit.timeIntervalSinceNow > 0) CFRunLoopRunInMode(kCFRunLoopDefaultMode, 1, true);
    [c invalidate];
    return 7;
}

static NSTask *start(NSString *name) {
    return [NSTask launchedTaskWithLaunchPath:[NSProcessInfo processInfo].arguments[0] arguments:@[@"serve", name]];
}
static NSConnection *find(NSString *name) {
    NSConnection *c;
    for (int i = 0; i < 500 && !(c = [NSConnection connectionWithRegisteredName:name host:nil]); i++) usleep(10000);
    return c;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc == 3 && !strcmp(argv[1], "serve")) return serve(@(argv[2]));
        NSString *name = [NSString stringWithFormat:@"/tmp/some app-connection %d", getpid()];
        CHECK(![NSConnection connectionWithRegisteredName:name host:nil]);
        NSTask *task = start(name);
        NSConnection *c = find(name);
        CHECK(c.valid && find(name) == c);
        Me *me = [Me new];
        [[NSNotificationCenter defaultCenter] addObserver:me selector:@selector(died:)
                                                     name:NSConnectionDidDieNotification object:c];

        /* Names have one owner. */
        CHECK(![[NSConnection new] registerName:name]);

        id<Server> server = (id)c.rootProxy;
        CHECK(server && c.rootProxy == (id)server && [(id)server isProxy]);
        /* Without a protocol the other side is asked about its methods. */
        CHECK([server add:2 to:0.5] == 2.5);
        [(NSDistantObject *)server setProtocolForProxy:@protocol(Server)];
        CHECK([server respondsToSelector:@selector(notedBytes)] && ![server respondsToSelector:NSSelectorFromString(@"hidden")]);
        CHECK([(id)server conformsToProtocol:@protocol(Server)]);

        Mark m = [server scale:(Mark){1, {1, 2, 3}} by:2];
        CHECK(m.kind == 2 && m.at[0] == 2 && m.at[2] == 6);
        CHECK(!strcmp([server shout:"quiet"], "quiet!"));

        NSArray *sent = @[@1, @2.5, @YES, @"h\u00e9llo \U0001F600", [NSData dataWithBytes:"\0a" length:2], [NSNull null],
                          @{@"k" : @[@"v"]}, [NSDate dateWithTimeIntervalSinceReferenceDate:12.25], @(-7), @(UINT64_MAX),
                          [NSSet setWithObject:@"s"], [NSURL URLWithString:@"http://example.org/a"],
                          [NSValue valueWithRange:NSMakeRange(3, 4)]];
        NSArray *back = [server reverse:sent];
        CHECK([back.reverseObjectEnumerator.allObjects isEqualToArray:sent] && ![(id)back isProxy]);

        NSString *head = nil;
        int left = 10;
        CHECK([server split:@"word" head:&head left:&left] && [head isEqualToString:@"w"] && left == 13);
        CHECK([server split:@"word" head:&head left:&left] && left == 16);

        /* One-way messages arrive in order, however long they are. */
        for (int i = 0; i < 40; i++) [server note:[NSMutableData dataWithLength:300000]];
        CHECK([server notedBytes] == 40 * 300000);

        /* An object that stays where it is, and comes home as itself. */
        @autoreleasepool {
            id<Counter> counter = [server counter];
            CHECK([(id)counter isProxy] && [counter next] == 1 && [counter next] == 2);
            CHECK([server counter] == counter && [server isYours:counter] && ![server isYours:me]);
        }
        CHECK([[server counter] next] == 3);
        CHECK([server same:me] == me && [server same:nil] == nil);

        /* The server calls back while we wait for it. */
        CHECK([server connect:me] == 142);
        CHECK(me.asked == 1 && [me.heard isEqualToString:@"half"]);

        /* What the method raises is raised here; so are failures. */
        CHECK([raised(^{ [server refuse:@"no"]; }) isEqualToString:@"Refusal: no"]);
        CHECK([raised(^{ [(id)server performSelector:NSSelectorFromString(@"hidden")]; }) length]);
        CHECK([server add:1 to:1] == 2);
        c.replyTimeout = 0.05;
        CHECK([raised(^{ [server nap:0.3]; }) hasPrefix:@"NSPortTimeoutException"] && c.valid);
        c.replyTimeout = 1000;
        CHECK([server add:1 to:3] == 4); /* the late reply confuses nothing */

        /* From another thread. */
        __block double sum = 0;
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        [NSThread detachNewThreadWithBlock:^{
            for (int i = 0; i < 50; i++) sum = [server add:i to:sum];
            dispatch_semaphore_signal(done);
        }];
        for (int i = 0; i < 50; i++) CHECK([server add:i to:1] == i + 1);
        dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
        CHECK(sum == 1225);

        /* The end of the server is told once, from the run loop. */
        [server quit];
        [task waitUntilExit];
        CHECK(task.terminationStatus == 7);
        for (int i = 0; i < 200 && !me.deaths; i++) CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, true);
        CHECK(me.deaths == 1 && !c.valid);
        CHECK([raised(^{ [server add:1 to:1]; }) hasPrefix:@"NSInvalidSendPortException"]);
        CHECK(![NSConnection connectionWithRegisteredName:name host:nil]);

        /* A killed server's name is free again. */
        task = start(name);
        c = find(name);
        CHECK(c.valid && [(id<Server>)c.rootProxy add:1 to:1] == 2);
        id<Server> doomed = (id)c.rootProxy;
        pid_t pid = task.processIdentifier;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 50 * NSEC_PER_MSEC), dispatch_get_global_queue(0, 0), ^{ kill(pid, SIGKILL); });
        CHECK([raised(^{ [doomed nap:5]; }) hasPrefix:@"NSInvalidReceivePortException"]);
        [task waitUntilExit];
        CHECK(![NSConnection connectionWithRegisteredName:name host:nil]);
        NSConnection *mine = [NSConnection new];
        CHECK([mine registerName:name] && [mine registerName:name]);

        /* Both ends in one process, and requests held back by mode. */
        Service *local = [Service new];
        mine.rootObject = local;
        [mine removeRequestMode:NSDefaultRunLoopMode];
        [mine addRequestMode:@"Private"];
        __block BOOL answered = NO;
        [NSThread detachNewThreadWithBlock:^{
            id<Server> s = (id)[NSConnection rootProxyForConnectionWithRegisteredName:name host:nil];
            answered = [s add:1 to:2] == 3;
        }];
        for (int i = 0; i < 5; i++) CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.02, false);
        CHECK(!answered);
        for (int i = 0; i < 200 && !answered; i++) CFRunLoopRunInMode((CFStringRef)@"Private", 0.02, true);
        CHECK(answered);
        CHECK([mine registerName:nil] && ![NSConnection connectionWithRegisteredName:name host:nil]);
    }
    puts("distributed_objects ok");
    return 0;
}
