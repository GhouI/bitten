// NSNotificationQueue: when queued notifications are posted, and coalescing.
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

static NSNotification *note(NSString *name, id object) { return [NSNotification notificationWithName:name object:object]; }
static void turn(NSRunLoopMode mode) { [NSRunLoop.currentRunLoop runMode:mode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]]; }

static void queue_on_this_thread(void) {
    NSNotificationCenter *center = [NSNotificationCenter new];
    NSNotificationQueue *queue = [[NSNotificationQueue alloc] initWithNotificationCenter:center];
    NSMutableArray *seen = [NSMutableArray array];
    [center addObserverForName:nil object:nil queue:nil usingBlock:^(NSNotification *n) { [seen addObject:n.name]; }];

    [queue enqueueNotification:note(@"idle", nil) postingStyle:NSPostWhenIdle];
    [queue enqueueNotification:note(@"soon", nil) postingStyle:NSPostASAP];
    [queue enqueueNotification:note(@"now", nil) postingStyle:NSPostNow];
    CHECK([seen isEqual:@[ @"now" ]]);
    turn(NSDefaultRunLoopMode);
    CHECK([seen isEqual:(@[ @"now", @"soon", @"idle" ])]);
    turn(NSDefaultRunLoopMode);
    CHECK(seen.count == 3);
    [seen removeAllObjects];

    for (int i = 0; i < 3; i++) [queue enqueueNotification:note(@"same", @"a") postingStyle:NSPostASAP];
    [queue enqueueNotification:note(@"same", @"b") postingStyle:NSPostASAP];
    for (int i = 0; i < 2; i++)
        [queue enqueueNotification:note(@"each", nil) postingStyle:NSPostASAP coalesceMask:NSNotificationNoCoalescing forModes:nil];
    [queue enqueueNotification:note(@"dropped", nil) postingStyle:NSPostWhenIdle];
    [queue dequeueNotificationsMatching:note(@"dropped", nil) coalesceMask:NSNotificationCoalescingOnName];
    turn(NSDefaultRunLoopMode);
    CHECK([seen isEqual:(@[ @"same", @"same", @"each", @"each" ])]);
    [seen removeAllObjects];

    [queue enqueueNotification:note(@"modal", nil) postingStyle:NSPostASAP coalesceMask:0 forModes:@[ @"BNTestMode" ]];
    turn(NSDefaultRunLoopMode);
    CHECK(!seen.count);
    [NSTimer scheduledTimerWithTimeInterval:0.01 repeats:NO block:^(NSTimer *t) {}];
    [NSRunLoop.currentRunLoop addTimer:[NSTimer timerWithTimeInterval:0.01 repeats:NO block:^(NSTimer *t) {}] forMode:@"BNTestMode"];
    turn(@"BNTestMode");
    CHECK([seen isEqual:@[ @"modal" ]]);
    [seen removeAllObjects];

    CFRunLoopAddCommonMode(CFRunLoopGetCurrent(), (__bridge CFStringRef)@"BNCommonMode");
    [queue enqueueNotification:note(@"common", nil) postingStyle:NSPostASAP coalesceMask:0 forModes:@[ NSRunLoopCommonModes ]];
    turn(@"BNTestMode");
    CHECK(!seen.count);
    turn(@"BNCommonMode");
    CHECK([seen isEqual:@[ @"common" ]]);
}

int main(void) {
    @autoreleasepool {
        queue_on_this_thread();
        CHECK(NSNotificationQueue.defaultQueue == NSNotificationQueue.defaultQueue);
        __block NSNotificationQueue *other = nil;
        __block int posted = 0;
        __block BOOL right = YES;
        __block NSThread *worker = nil;
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        id token = [NSNotificationCenter.defaultCenter addObserverForName:@"thread" object:nil queue:nil
                                                               usingBlock:^(NSNotification *n) {
            posted++;
            right = right && NSThread.currentThread == worker;
        }];
        [[[NSThread alloc] initWithBlock:^{
            worker = NSThread.currentThread;
            other = NSNotificationQueue.defaultQueue;
            [other enqueueNotification:note(@"thread", nil) postingStyle:NSPostWhenIdle];
            [other enqueueNotification:note(@"thread", nil) postingStyle:NSPostWhenIdle];
            usleep(20000);
            right = posted == 0;
            turn(NSDefaultRunLoopMode);
            dispatch_semaphore_signal(done);
        }] start];
        CHECK(dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 5000000000)) == 0);
        CHECK(posted == 1 && right && other != NSNotificationQueue.defaultQueue);
        [NSNotificationCenter.defaultCenter removeObserver:token];
    }
    puts("notificationqueue ok");
    return 0;
}
