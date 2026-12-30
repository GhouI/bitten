// Messages to a chosen thread, as operations and from timers; memory zones; and
// a program's own collections given to CoreFoundation.
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); failures++; } } while (0)
#define SAME(a, ...) do { id a_ = (a), b_ = (__VA_ARGS__); if (a_ != b_ && ![a_ isEqual:b_]) { \
    printf("FAIL %s:%d: %s is %s\n", __FILE__, __LINE__, #a, [a_ description].UTF8String); failures++; } } while (0)
#define RAISES(expected, ...) do { NSString *got = nil; @try { (void)(__VA_ARGS__); } @catch (NSException *e) { got = e.name; } SAME(got, expected); } while (0)

@interface Worker : NSObject
@property (strong) NSThread *ran;
@property int count;
@property BOOL stop;
@end
@implementation Worker
- (void)loop {
    NSTimer *keep = [NSTimer scheduledTimerWithTimeInterval:1000 repeats:YES block:^(NSTimer *t) {}];
    while (!_stop) [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    [keep invalidate];
}
- (void)quick {}
- (void)note:(id)thing { self.ran = [NSThread currentThread], self.count++; }
- (void)finish { self.stop = YES; }
- (id)answer:(id)x { return [x stringByAppendingString:@"!"]; }
- (int)number { return 42; }
- (void)raise { [NSException raise:@"Mine" format:@"no"]; }
@end

/* The least a program's own collections have to have. */
@interface Three : NSArray
@end
@implementation Three
- (NSUInteger)count { return 3; }
- (id)objectAtIndex:(NSUInteger)i { return @(i * 10); }
@end
@interface Pair : NSDictionary
@end
@implementation Pair
- (NSUInteger)count { return 1; }
- (id)objectForKey:(id)key { return [key isEqual:@"k"] ? @"v" : nil; }
- (NSEnumerator *)keyEnumerator { return @[ @"k" ].objectEnumerator; }
@end

int main(void) {
    @autoreleasepool {
        Worker *w = [Worker new];
        NSThread *t = [[NSThread alloc] initWithTarget:w selector:@selector(loop) object:nil];
        [w performSelector:@selector(note:) onThread:t withObject:nil waitUntilDone:NO]; /* before it has begun */
        [t start];
        [w performSelector:@selector(note:) onThread:t withObject:nil waitUntilDone:YES];
        CHECK(w.count == 2 && w.ran == t);
        [w performSelector:@selector(note:) onThread:[NSThread currentThread] withObject:nil waitUntilDone:YES];
        CHECK(w.count == 3 && w.ran == [NSThread currentThread]);
        [w performSelector:@selector(finish) onThread:t withObject:nil waitUntilDone:YES];
        while (!t.isFinished) [NSThread sleepForTimeInterval:0.01];
        RAISES(NSDestinationInvalidException, [w performSelector:@selector(note:) onThread:t withObject:nil waitUntilDone:YES]);

        NSOperationQueue *q = [NSOperationQueue new];
        NSInvocationOperation *a = [[NSInvocationOperation alloc] initWithTarget:w selector:@selector(answer:) object:@"yes"],
                              *n = [[NSInvocationOperation alloc] initWithTarget:w selector:@selector(number) object:nil],
                              *v = [[NSInvocationOperation alloc] initWithTarget:w selector:@selector(quick) object:nil],
                              *r = [[NSInvocationOperation alloc] initWithTarget:w selector:@selector(raise) object:nil],
                              *c = [[NSInvocationOperation alloc] initWithTarget:w selector:@selector(number) object:nil];
        CHECK(!a.result);
        [c cancel];
        [q addOperations:@[ a, n, v, r, c ] waitUntilFinished:YES];
        SAME(a.result, @"yes!");
        SAME(n.result, @42);
        RAISES(NSInvocationOperationVoidResultException, v.result);
        RAISES(@"Mine", r.result);
        RAISES(NSInvocationOperationCancelledException, c.result);

        NSInvocation *call = [NSInvocation invocationWithMethodSignature:[w methodSignatureForSelector:@selector(note:)]];
        call.target = w, call.selector = @selector(note:);
        [NSTimer scheduledTimerWithTimeInterval:0.01 invocation:call repeats:NO];
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
        CHECK(w.count == 4);

        NSZone *z = NSCreateZone(NSPageSize(), 1, YES);
        NSSetZoneName(z, @"mine");
        SAME(NSZoneName(z), @"mine");
        char *p = NSZoneCalloc(z, 4, 4);
        CHECK(!p[15] && NSZoneFromPointer(p) && !NSZoneFromPointer(NULL));
        p = NSZoneRealloc(z, strcpy(p, "kept"), 5000);
        CHECK(!strcmp(p, "kept"));
        NSZoneFree(z, p);
        CHECK(NSFoundationVersionNumber > 1000);
        int five = 5, back = 0;
        [[[NSValue alloc] initWithBytes:&five objCType:@encode(int)] getValue:&back];
        CHECK(back == 5);

        NSArray *three = [Three alloc];
        CFArrayRef list = (__bridge CFArrayRef)three;
        CHECK(CFArrayGetCount(list) == 3 && CFArrayGetFirstIndexOfValue(list, CFRangeMake(0, 3), (__bridge void *)@20) == 2);
        SAME([three copy], @[ @0, @10, @20 ]);
        SAME([NSSet setWithArray:three], [NSSet setWithArray:@[ @0, @10, @20 ]]);
        SAME(@{@"k" : @"v"}, (__bridge_transfer id)CFDictionaryCreateCopy(NULL, (__bridge CFDictionaryRef)[Pair alloc]));
        NSCountedSet *counted = [[NSCountedSet alloc] initWithArray:@[ @1, @1 ]];
        CFSetAddValue((__bridge CFMutableSetRef)counted, (__bridge void *)@2);
        CHECK(CFSetGetCount((__bridge CFSetRef)counted) == 2 && [counted countForObject:@2] == 1);
    }
    if (!failures) puts("perform on thread ok");
    return failures != 0;
}
