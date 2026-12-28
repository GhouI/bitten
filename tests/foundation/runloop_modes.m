/* CFRunLoop common modes, observers, sources, timers, deduplication, and removal semantics. */
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

struct source_state {
    int performs;
    int schedules;
    int cancels;
};

static void on_perform(void *info) { ((struct source_state *)info)->performs++; }
static void on_schedule(void *info, CFRunLoopRef rl, CFRunLoopMode mode) {
    (void)rl; (void)mode;
    ((struct source_state *)info)->schedules++;
}
static void on_cancel(void *info, CFRunLoopRef rl, CFRunLoopMode mode) {
    (void)rl; (void)mode;
    ((struct source_state *)info)->cancels++;
}
static void on_timer(CFRunLoopTimerRef timer, void *info) {
    (void)timer;
    ++*(int *)info;
}

int main(void) {
    @autoreleasepool {
        NSRunLoop *loop = [NSRunLoop mainRunLoop];
        CFRunLoopRef cfloop = CFRunLoopGetMain();
        CFRunLoopMode custom = (__bridge CFRunLoopMode)@"CustomTrackingMode";
        CFRunLoopMode privateMode = (__bridge CFRunLoopMode)@"PrivateOnlyMode";

        __block int observers = 0;
        __block CFRunLoopActivity lastActivity = 0;
        struct source_state srcState = {0, 0, 0};
        int timers = 0;

        /* Register observer, source, and timer on kCFRunLoopCommonModes BEFORE adding custom mode. */
        CFRunLoopObserverRef obs = CFRunLoopObserverCreateWithHandler(NULL, kCFRunLoopBeforeSources,
            YES, 0, ^(CFRunLoopObserverRef observer, CFRunLoopActivity activity) {
                (void)observer;
                observers++;
                lastActivity = activity;
            });
        CFRunLoopAddObserver(cfloop, obs, kCFRunLoopCommonModes);
        CFRunLoopAddObserver(cfloop, obs, kCFRunLoopCommonModes); /* deduplication */
        CHECK(CFRunLoopContainsObserver(cfloop, obs, kCFRunLoopCommonModes));
        CHECK(CFRunLoopContainsObserver(cfloop, obs, kCFRunLoopDefaultMode));
        CHECK(!CFRunLoopContainsObserver(cfloop, obs, custom));

        CFRunLoopSourceContext sourceContext = {
            .info = &srcState,
            .schedule = on_schedule,
            .cancel = on_cancel,
            .perform = on_perform,
        };
        CFRunLoopSourceRef src = CFRunLoopSourceCreate(NULL, 0, &sourceContext);
        CFRunLoopAddSource(cfloop, src, kCFRunLoopCommonModes);
        CFRunLoopAddSource(cfloop, src, kCFRunLoopCommonModes); /* deduplication */
        CHECK(srcState.schedules == 1); /* scheduled in kCFRunLoopDefaultMode */
        CHECK(CFRunLoopContainsSource(cfloop, src, kCFRunLoopCommonModes));
        CHECK(CFRunLoopContainsSource(cfloop, src, kCFRunLoopDefaultMode));
        CHECK(!CFRunLoopContainsSource(cfloop, src, custom));
        CFRunLoopSourceSignal(src);

        CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
        CFRunLoopTimerContext timerContext = {.info = &timers};
        CFRunLoopTimerRef timer = CFRunLoopTimerCreate(NULL, now, 0, 0, 0, on_timer, &timerContext);
        CFRunLoopAddTimer(cfloop, timer, kCFRunLoopCommonModes);
        CHECK(CFRunLoopTimerGetInterval(timer) == 0);
        CHECK(CFRunLoopTimerGetNextFireDate(timer) == now);
        CHECK(CFRunLoopContainsTimer(cfloop, timer, kCFRunLoopCommonModes));
        CHECK(CFRunLoopContainsTimer(cfloop, timer, kCFRunLoopDefaultMode));
        CHECK(!CFRunLoopContainsTimer(cfloop, timer, custom));

        /* Custom mode is not a common mode yet: nothing should fire. */
        [loop runMode:(__bridge NSString *)custom beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        CHECK(observers == 0 && srcState.performs == 0 && timers == 0);

        /* Adding custom mode retroactively schedules common-mode items; repeated calls deduplicate. */
        CFRunLoopAddCommonMode(cfloop, custom);
        CFRunLoopAddCommonMode(cfloop, custom);
        CFRunLoopAddCommonMode(cfloop, kCFRunLoopCommonModes);
        CHECK(srcState.schedules == 2);
        CHECK(CFRunLoopContainsObserver(cfloop, obs, custom));
        CHECK(CFRunLoopContainsSource(cfloop, src, custom));
        CHECK(CFRunLoopContainsTimer(cfloop, timer, custom));

        /* Now running in custom mode delivers observer, source, and timer. */
        [loop runMode:(__bridge NSString *)custom beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        CHECK(observers == 1 && lastActivity == kCFRunLoopBeforeSources);
        CHECK(srcState.performs == 1 && timers == 1);

        /* Removing from concrete custom mode stops firing in custom while keeping default mode active. */
        CFRunLoopRemoveObserver(cfloop, obs, custom);
        CFRunLoopRemoveSource(cfloop, src, custom);
        CHECK(!CFRunLoopContainsObserver(cfloop, obs, custom));
        CHECK(CFRunLoopContainsObserver(cfloop, obs, kCFRunLoopDefaultMode));
        CHECK(!CFRunLoopContainsSource(cfloop, src, custom));
        CHECK(CFRunLoopContainsSource(cfloop, src, kCFRunLoopDefaultMode));
        CHECK(srcState.cancels == 1);

        CFRunLoopSourceSignal(src);
        [loop runMode:(__bridge NSString *)custom beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
        CHECK(observers == 1 && srcState.performs == 1);

        [loop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        CHECK(observers == 2 && srcState.performs == 2);

        /* Removing from kCFRunLoopCommonModes preserves an explicit non-common mode registration. */
        CFRunLoopAddSource(cfloop, src, privateMode);
        CFRunLoopRemoveSource(cfloop, src, kCFRunLoopCommonModes);
        CHECK(!CFRunLoopContainsSource(cfloop, src, kCFRunLoopCommonModes));
        CHECK(!CFRunLoopContainsSource(cfloop, src, kCFRunLoopDefaultMode));
        CHECK(CFRunLoopContainsSource(cfloop, src, privateMode));

        CFRunLoopSourceSignal(src);
        [loop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
        CHECK(srcState.performs == 2);
        [loop runMode:(__bridge NSString *)privateMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        CHECK(srcState.performs == 3);

        /* NULL safety and invalidation. */
        CHECK(!CFRunLoopObserverIsValid(NULL) && !CFRunLoopTimerIsValid(NULL) && !CFRunLoopSourceIsValid(NULL));
        CFRunLoopObserverInvalidate(NULL);
        CFRunLoopTimerInvalidate(NULL);
        CFRunLoopSourceInvalidate(NULL);

        CFRunLoopObserverInvalidate(obs);
        CFRunLoopSourceInvalidate(src);
        CFRunLoopTimerInvalidate(timer);
        CHECK(!CFRunLoopObserverIsValid(obs) && !CFRunLoopSourceIsValid(src) && !CFRunLoopTimerIsValid(timer));
        CFRelease(obs);
        CFRelease(src);
        CFRelease(timer);
    }
    puts("runloop_modes ok");
    return 0;
}
