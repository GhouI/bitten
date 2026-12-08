#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %d: %s\n", __LINE__, #c); exit(1); } } while (0)

static void increment(void *info) { ++*(int *)info; }
static void timer_fire(CFRunLoopTimerRef timer, void *info) { increment(info); }

int main(void) {
    @autoreleasepool {
        NSRunLoop *loop = [NSRunLoop mainRunLoop];
        CFRunLoopRef cfloop = CFRunLoopGetMain();
        CFRunLoopMode custom = (__bridge CFRunLoopMode)@"AudioEditingMode";
        __block int observers = 0;
        int sources = 0, timers = 0;
        CFRunLoopObserverRef obs = CFRunLoopObserverCreateWithHandler(NULL, kCFRunLoopBeforeSources,
            YES, 0, ^(CFRunLoopObserverRef observer, CFRunLoopActivity activity) { observers++; });
        CFRunLoopAddObserver(cfloop, obs, kCFRunLoopCommonModes);
        CFRunLoopSourceContext sourceContext = {.info=&sources, .perform=increment};
        CFRunLoopSourceRef src = CFRunLoopSourceCreate(NULL, 0, &sourceContext);
        CFRunLoopAddSource(cfloop, src, kCFRunLoopCommonModes);
        CFRunLoopSourceSignal(src);
        CFRunLoopTimerContext timerContext = {.info=&timers};
        CFRunLoopTimerRef timer = CFRunLoopTimerCreate(NULL, CFAbsoluteTimeGetCurrent(),
            0, 0, 0, timer_fire, &timerContext);
        CFRunLoopAddTimer(cfloop, timer, kCFRunLoopCommonModes);
        CHECK(CFRunLoopTimerGetInterval(timer) == 0);
        [loop runMode:(__bridge NSString *)custom beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        CHECK(!observers && !sources && !timers);
        CFRunLoopAddCommonMode(cfloop, custom);
        [loop runMode:(__bridge NSString *)custom beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        CHECK(observers == 1 && sources == 1 && timers == 1);
        CFRunLoopObserverInvalidate(obs);
        CFRunLoopSourceInvalidate(src);
        CFRunLoopTimerInvalidate(timer);
        CFRelease(obs);
        CFRelease(src);
        CFRelease(timer);
    }
    puts("CFRunLoop common modes ok");
    return 0;
}
