/* What running a CFRunLoop reports: a handled source, a time-out or a stop. */
#import <Foundation/Foundation.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

static void count(void *info) { ++*(int *)info; }

int main(void) {
    @autoreleasepool {
        CFRunLoopRef loop = CFRunLoopGetMain();
        CFStringRef mode = kCFRunLoopDefaultMode;

        /* Nothing to do: times out, at once or after the time given. */
        CHECK(CFRunLoopRunInMode(mode, 0, true) == kCFRunLoopRunTimedOut);
        CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
        CHECK(CFRunLoopRunInMode(mode, 0.05, true) == kCFRunLoopRunTimedOut);
        CHECK(CFAbsoluteTimeGetCurrent() - start >= 0.049);

        /* A source ends the run only when asked to; draining ends. */
        int performed = 0;
        CFRunLoopSourceContext context = {.info = &performed, .perform = count};
        CFRunLoopSourceRef source = CFRunLoopSourceCreate(NULL, 0, &context);
        CFRunLoopAddSource(loop, source, mode);
        CFRunLoopSourceSignal(source);
        CHECK(CFRunLoopRunInMode(mode, 5, true) == kCFRunLoopRunHandledSource && performed == 1);
        CHECK(CFRunLoopRunInMode(mode, 0, true) == kCFRunLoopRunTimedOut && performed == 1);
        CFRunLoopSourceSignal(source);
        CHECK(CFRunLoopRunInMode(mode, 0.03, false) == kCFRunLoopRunTimedOut && performed == 2);
        CFRunLoopRemoveSource(loop, source, mode);
        CFRelease(source);

        __block int blocks = 0;
        dispatch_async(dispatch_get_main_queue(), ^{ blocks++; });
        CHECK(CFRunLoopRunInMode(mode, 5, true) == kCFRunLoopRunHandledSource && blocks == 1);

        /* Timers are not sources: the run goes on past them. */
        __block int fired = 0;
        NSTimer *timer = [NSTimer scheduledTimerWithTimeInterval:0.01 repeats:YES block:^(NSTimer *t) { fired++; }];
        start = CFAbsoluteTimeGetCurrent();
        CHECK(CFRunLoopRunInMode(mode, 0.1, true) == kCFRunLoopRunTimedOut && fired >= 2);
        CHECK(CFAbsoluteTimeGetCurrent() - start >= 0.099);
        [timer invalidate];

        /* A wake-up is not a source either. */
        CFRunLoopWakeUp(loop);
        CHECK(CFRunLoopRunInMode(mode, 0.02, true) == kCFRunLoopRunTimedOut);

        /* A stop ends the innermost run only. */
        __block CFRunLoopRunResult inner = 0;
        [NSTimer scheduledTimerWithTimeInterval:0.01 repeats:NO block:^(NSTimer *t) {
            [NSTimer scheduledTimerWithTimeInterval:0.01 repeats:NO block:^(NSTimer *u) { CFRunLoopStop(loop); }];
            inner = CFRunLoopRunInMode(kCFRunLoopDefaultMode, 5, false);
        }];
        CHECK(CFRunLoopRunInMode(mode, 0.1, false) == kCFRunLoopRunTimedOut && inner == kCFRunLoopRunStopped);

        /* A loop run from a main queue block still gets timers. */
        __block int nested = 0;
        __block BOOL returned = NO;
        dispatch_async(dispatch_get_main_queue(), ^{
            [NSTimer scheduledTimerWithTimeInterval:0.01 repeats:NO block:^(NSTimer *t) { nested++; }];
            CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, false);
            returned = nested == 1;
        });
        CHECK(CFRunLoopRunInMode(mode, 5, true) == kCFRunLoopRunHandledSource && returned);

        /* A stop from another thread ends CFRunLoopRun. */
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_MSEC), dispatch_get_global_queue(0, 0), ^{
            CFRunLoopStop(loop);
        });
        CFRunLoopRun();

        /* Another thread's loop: times out and stops as well. */
        __block CFRunLoopRef other = NULL;
        __block CFRunLoopRunResult first = 0, second = 0;
        dispatch_semaphore_t ready = dispatch_semaphore_create(0), done = dispatch_semaphore_create(0);
        [NSThread detachNewThreadWithBlock:^{
            first = CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.02, true);
            other = (CFRunLoopRef)CFRetain(CFRunLoopGetCurrent());
            [NSTimer scheduledTimerWithTimeInterval:0.02 repeats:NO block:^(NSTimer *t) { dispatch_semaphore_signal(ready); }];
            second = CFRunLoopRunInMode(kCFRunLoopDefaultMode, 10, false);
            dispatch_semaphore_signal(done);
        }];
        dispatch_semaphore_wait(ready, DISPATCH_TIME_FOREVER);
        CFRunLoopStop(other);
        dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
        CHECK(first == kCFRunLoopRunTimedOut && second == kCFRunLoopRunStopped);
        CFRelease(other);
    }
    puts("runloop_results ok");
    return 0;
}
