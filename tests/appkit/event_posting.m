// Events posted from several threads at once, as Java's toolkit and Qt post
// them to wake the main thread: each arrives once, a thread's own in the order
// it posted them, whether the program is sent them or asks for them.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

@interface NSEvent (Test)
+ (NSEvent *)otherEventWithType:(NSEventType)type location:(NSPoint)location modifierFlags:(NSEventModifierFlags)flags
                      timestamp:(NSTimeInterval)time windowNumber:(NSInteger)number context:(id)context
                        subtype:(short)subtype data1:(NSInteger)data1 data2:(NSInteger)data2;
@property (readonly) NSInteger data1, data2;
@end

enum { Threads = 4, Each = 5000 };
static int arrived[Threads], bad;

static void take(NSEvent *event) {
    if (event.type != NSEventTypeApplicationDefined || ![NSThread isMainThread]) { bad++; return; }
    NSInteger thread = event.data1;
    if (thread < 0 || thread >= Threads || event.data2 != arrived[thread]) { bad++; return; }
    arrived[thread]++;
}
static int total(void) {
    int n = 0;
    for (int i = 0; i < Threads; i++) n += arrived[i];
    return n;
}

@interface CountingApplication : NSApplication
@end
@implementation CountingApplication
- (void)sendEvent:(NSEvent *)event { take(event); }
@end

static NSEvent *event(NSInteger thread, NSInteger number) {
    return [NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint modifierFlags:0 timestamp:0
                          windowNumber:0 context:nil subtype:0 data1:thread data2:number];
}
static void post_from_threads(void) {
    memset(arrived, 0, sizeof arrived);
    for (int i = 0; i < Threads; i++)
        [NSThread detachNewThreadWithBlock:^{
            for (int k = 0; k < Each; k++)
                @autoreleasepool { [NSApp postEvent:event(i, k) atStart:NO]; }
        }];
}

int main(void) {
    @autoreleasepool {
        [CountingApplication sharedApplication];
        CHECK([NSApp isKindOfClass:[CountingApplication class]]);

        /* sent by the run loop */
        post_from_threads();
        NSDate *end = [NSDate dateWithTimeIntervalSinceNow:30];
        while (total() < Threads * Each && !bad && end.timeIntervalSinceNow > 0)
            @autoreleasepool {
                [[NSRunLoop mainRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
            }
        CHECK(!bad);
        CHECK(total() == Threads * Each);

        /* asked for by the program */
        post_from_threads();
        end = [NSDate dateWithTimeIntervalSinceNow:30];
        while (total() < Threads * Each && !bad && end.timeIntervalSinceNow > 0)
            @autoreleasepool {
                NSEvent *next = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]
                                                      inMode:NSDefaultRunLoopMode dequeue:YES];
                if (next) take(next);
            }
        CHECK(!bad);
        CHECK(total() == Threads * Each);

        /* nothing is left over, and one put at the start goes first */
        CHECK(![NSApp nextEventMatchingMask:NSEventMaskAny untilDate:nil inMode:NSDefaultRunLoopMode dequeue:YES]);
        [NSApp postEvent:event(0, 1) atStart:NO];
        [NSApp postEvent:event(0, 0) atStart:YES];
        for (int i = 0; i < 2; i++)
            CHECK([NSApp nextEventMatchingMask:NSEventMaskAny untilDate:nil inMode:NSDefaultRunLoopMode dequeue:YES].data2 == i);
    }
    printf("event posting ok\n");
    return 0;
}
