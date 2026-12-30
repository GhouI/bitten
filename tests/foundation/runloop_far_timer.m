/* A CFRunLoopTimer whose date and interval are infinitely far away waits
 * until it is given a nearer date, and can be given another each time it
 * fires, from the loop's own thread and from others. */
#import <Foundation/Foundation.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

static int fired;
static void fire(CFRunLoopTimerRef timer, void *info) {
    fired++;
    CFRunLoopTimerSetNextFireDate(timer, HUGE_VAL);
}
static int after(CFRunLoopTimerRef timer, double delay) {
    int before = fired;
    CFRunLoopTimerSetNextFireDate(timer, CFAbsoluteTimeGetCurrent() + delay);
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, false);
    return fired - before;
}

int main(void) {
    @autoreleasepool {
        CFRunLoopTimerRef timer = CFRunLoopTimerCreate(NULL, HUGE_VALF, HUGE_VALF, 0, 0, fire, NULL);
        CFRunLoopAddTimer(CFRunLoopGetCurrent(), timer, kCFRunLoopCommonModes);
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, false);
        CHECK(!fired);
        for (int i = 0; i < 20; i++) CHECK(after(timer, 0.005) == 1);
        CHECK(after(timer, -1) == 1);
        dispatch_async(dispatch_get_global_queue(0, 0), ^{
            usleep(20000);
            CFRunLoopTimerSetNextFireDate(timer, CFAbsoluteTimeGetCurrent() + 0.01);
        });
        int before = fired;
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.2, false);
        CHECK(fired == before + 1);
        CHECK(CFRunLoopTimerIsValid(timer) && isinf(CFRunLoopTimerGetNextFireDate(timer)));
    }
    puts("runloop_far_timer ok");
    return 0;
}
