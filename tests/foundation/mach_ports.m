// Mach ports as objects: messages of data and ports through a run loop, in
// this process and between two, names, and a port whose receiver is gone.
#import <Foundation/Foundation.h>
#include <stdio.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); failures++; } } while (0)
#define SAME(a, ...) do { id a_ = (a), b_ = (__VA_ARGS__); if (a_ != b_ && ![a_ isEqual:b_]) { \
    printf("FAIL %s:%d: %s is %s\n", __FILE__, __LINE__, #a, [a_ description].UTF8String); failures++; } } while (0)
#define RAISES(expected, ...) do { NSString *got = nil; @try { (void)(__VA_ARGS__); } @catch (NSException *e) { got = e.name; } SAME(got, expected); } while (0)

#import <Foundation/NSConnection.h>
#include <signal.h>
#include <spawn.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;

@interface Reader : NSObject <NSMachPortDelegate>
@property NSPortMessage *got;
@property int count;
@end
@implementation Reader
- (void)handlePortMessage:(NSPortMessage *)m { self.got = m; self.count++; }
@end
@interface RawReader : NSObject <NSMachPortDelegate>
@property int32_t seen;
@end
@implementation RawReader
- (void)handleMachMessage:(void *)m { self.seen = ((int32_t *)m)[5]; }
@end
static BOOL until(BOOL (^done)(void)) {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:10];
    while (!done() && limit.timeIntervalSinceNow > 0)
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    return done();
}
static NSDate *soon(void) { return [NSDate dateWithTimeIntervalSinceNow:5]; }

/* The other process: finds the name, sends its own port, answers what comes. */
static int child(NSString *name) {
    NSPort *server = [[NSMachBootstrapServer sharedInstance] portForName:name];
    if (!server) return 10;
    NSPort *mine = [NSMachPort port];
    Reader *reader = [Reader new];
    mine.delegate = reader;
    [[NSRunLoop currentRunLoop] addPort:mine forMode:NSDefaultRunLoopMode];
    NSPortMessage *hello = [[NSPortMessage alloc] initWithSendPort:server receivePort:mine
                                                        components:@[ [@"hello" dataUsingEncoding:NSUTF8StringEncoding] ]];
    hello.msgid = 7;
    if (![hello sendBeforeDate:soon()]) return 11;
    if (!until(^{ return (BOOL)(reader.got != nil); })) return 12;
    return reader.got.msgid == 8 && [reader.got.components[0] length] == 100000 ? 0 : 13;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc > 1) return child(@(argv[1]));
        NSRunLoop *loop = [NSRunLoop currentRunLoop];
        NSMachPort *port = (NSMachPort *)[NSPort port], *other = (NSMachPort *)[NSMachPort port];
        CHECK([port isKindOfClass:[NSMachPort class]] && port.machPort != 0 && port.machPort != other.machPort);
        CHECK([NSMachPort portWithMachPort:port.machPort] == port);
        Reader *reader = [Reader new];
        port.delegate = reader;
        [port scheduleInRunLoop:loop forMode:NSDefaultRunLoopMode];
        NSData *data = [@"data" dataUsingEncoding:NSUTF8StringEncoding];
        CHECK([port sendBeforeDate:soon() msgid:42 components:[@[ data, other, [NSData data] ] mutableCopy] from:other reserved:0]);
        CHECK([port sendBeforeDate:soon() msgid:43 components:nil from:nil reserved:0]);
        CHECK(until(^{ return (BOOL)(reader.count == 2); }));
        CHECK(reader.got.msgid == 43 && reader.got.sendPort == nil && reader.got.components.count == 0);
        reader.count = 0;
        [port sendBeforeDate:soon() msgid:42 components:[@[ data, other, [NSData data] ] mutableCopy] from:other reserved:0];
        CHECK(until(^{ return (BOOL)(reader.count == 1); }));
        CHECK(reader.got.msgid == 42 && reader.got.receivePort == port && reader.got.sendPort == other);
        SAME(reader.got.components, @[ data, other, [NSData data] ]);
        RawReader *raw = [RawReader new];
        port.delegate = raw;
        [port sendBeforeDate:soon() msgid:9 components:nil from:nil reserved:0];
        CHECK(until(^{ return (BOOL)(raw.seen == 9); }));
        // no longer in a loop, nothing is read
        port.delegate = reader;
        [port removeFromRunLoop:loop forMode:NSDefaultRunLoopMode];
        reader.count = 0;
        [port sendBeforeDate:soon() msgid:1 components:nil from:nil reserved:0];
        [loop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
        CHECK(reader.count == 0);
        [loop addPort:port forMode:NSDefaultRunLoopMode];
        CHECK(until(^{ return (BOOL)(reader.count == 1); }));
        RAISES(NSInvalidArgumentException, [port sendBeforeDate:soon() components:[@[ @"text" ] mutableCopy] from:nil reserved:0]);
        __block int gone = 0;
        [[NSNotificationCenter defaultCenter] addObserverForName:NSPortDidBecomeInvalidNotification object:port queue:nil
                                                      usingBlock:^(NSNotification *n) { gone++; }];
        [port invalidate];
        CHECK(gone == 1 && !port.isValid);
        RAISES(NSInvalidSendPortException, [port sendBeforeDate:soon() components:nil from:nil reserved:0]);

        // names, and another process
        NSMachBootstrapServer *names = [NSMachBootstrapServer sharedInstance];
        NSString *name = [NSString stringWithFormat:@"test.mach-ports.%d", getpid()];
        SAME([names portForName:name], nil);
        NSPort *service = [names servicePortWithName:name];
        CHECK(service != nil);
        reader = [Reader new];
        service.delegate = reader;
        [loop addPort:service forMode:NSDefaultRunLoopMode];
        pid_t pid = 0;
        CHECK(posix_spawn(&pid, argv[0], NULL, NULL, (char *[]){argv[0], (char *)name.UTF8String, NULL}, environ) == 0);
        CHECK(until(^{ return (BOOL)(reader.got != nil); }));
        SAME(reader.got.components, @[ [@"hello" dataUsingEncoding:NSUTF8StringEncoding] ]);
        CHECK(reader.got.msgid == 7);
        NSPort *client = reader.got.sendPort;
        __block BOOL left = NO;
        [[NSNotificationCenter defaultCenter] addObserverForName:NSPortDidBecomeInvalidNotification object:client queue:nil
                                                      usingBlock:^(NSNotification *n) { left = YES; }];
        CHECK([client sendBeforeDate:soon() msgid:8 components:[@[ [NSMutableData dataWithLength:100000] ] mutableCopy] from:nil reserved:0]);
        int status = -1;
        waitpid(pid, &status, 0);
        CHECK(WIFEXITED(status) && WEXITSTATUS(status) == 0);
        CHECK(until(^{ return left; })); // its port went with it
        CHECK(!client.isValid);
        CHECK(![names removePortForName:name]);
        if (!failures) printf("mach_ports ok\n");
    }
    return failures != 0;
}
