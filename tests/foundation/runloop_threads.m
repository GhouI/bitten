// Run loops of threads other than the main one: what is added to such a loop
// happens on its thread, while that thread runs it, and nowhere else.
#import <Foundation/Foundation.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

struct worker {
    pthread_t thread;
    CFRunLoopRef loop;
    CFRunLoopSourceRef source;
    dispatch_semaphore_t ready, done;
    _Atomic int performed, observed, timed, blocks, ns_timed, scheduled, cancelled, waits;
};
static void on_thread(struct worker *w) { CHECK(pthread_equal(pthread_self(), w->thread) && CFRunLoopGetCurrent() == w->loop); }
static void perform(void *info) {
    struct worker *w = info;
    on_thread(w);
    w->performed++;
    dispatch_semaphore_signal(w->done);
}
static void schedule(void *info, CFRunLoopRef loop, CFRunLoopMode mode) { ((struct worker *)info)->scheduled++; }
static void cancel(void *info, CFRunLoopRef loop, CFRunLoopMode mode) { ((struct worker *)info)->cancelled++; }
static void observe(CFRunLoopObserverRef o, CFRunLoopActivity a, void *info) {
    struct worker *w = info;
    on_thread(w);
    w->observed |= (int)a;
    if (a == kCFRunLoopBeforeWaiting) w->waits++;
}
static void tick(CFRunLoopTimerRef t, void *info) {
    struct worker *w = info;
    on_thread(w);
    w->timed++;
}
static void *work(void *p) {
    struct worker *w = p;
    @autoreleasepool {
        w->loop = CFRunLoopGetCurrent();
        CHECK(w->loop != CFRunLoopGetMain());
        CFRunLoopSourceContext c = {.info = w, .perform = perform, .schedule = schedule, .cancel = cancel};
        w->source = CFRunLoopSourceCreate(NULL, 0, &c);
        CFRunLoopAddSource(w->loop, w->source, kCFRunLoopCommonModes);
        CHECK(w->scheduled == 1 && CFRunLoopContainsSource(w->loop, w->source, kCFRunLoopDefaultMode));
        CHECK(!CFRunLoopContainsSource(CFRunLoopGetMain(), w->source, kCFRunLoopDefaultMode));
        CFRunLoopObserverContext oc = {.info = w};
        CFRunLoopObserverRef o = CFRunLoopObserverCreate(NULL, kCFRunLoopAllActivities, true, 0, observe, &oc);
        CFRunLoopAddObserver(w->loop, o, kCFRunLoopCommonModes);
        CFRunLoopTimerContext tc = {.info = w};
        CFRunLoopTimerRef t = CFRunLoopTimerCreate(NULL, CFAbsoluteTimeGetCurrent() + 0.02, 0.02, 0, 0, tick, &tc);
        CFRunLoopAddTimer(w->loop, t, kCFRunLoopDefaultMode);
        NSTimer *nt = [NSTimer scheduledTimerWithTimeInterval:0.02 repeats:YES block:^(NSTimer *x) { on_thread(w); w->ns_timed++; }];
        usleep(100000);
        CHECK(w->timed == 0 && w->ns_timed == 0 && w->observed == 0); /* the loop is not running */
        dispatch_semaphore_signal(w->ready);
        CFRunLoopRun();
        CHECK(w->observed == (kCFRunLoopEntry | kCFRunLoopBeforeTimers | kCFRunLoopBeforeSources | kCFRunLoopBeforeWaiting |
                              kCFRunLoopAfterWaiting | kCFRunLoopExit));
        /* one source ends a run that asks for it; a stopped timer and source stay quiet */
        [nt invalidate];
        CFRunLoopTimerInvalidate(t);
        int before = w->performed, timed = w->timed;
        CFRunLoopSourceSignal(w->source);
        CHECK(CFRunLoopRunInMode(kCFRunLoopDefaultMode, 5, true) == kCFRunLoopRunHandledSource && w->performed == before + 1);
        CHECK(CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.06, true) == kCFRunLoopRunTimedOut && w->timed == timed);
        CFRunLoopRemoveSource(w->loop, w->source, kCFRunLoopCommonModes);
        CHECK(w->cancelled == 1);
        /* what is on no loop any more, or never was, can be invalidated */
        CFRunLoopRemoveObserver(w->loop, o, kCFRunLoopCommonModes);
        CFRunLoopObserverInvalidate(o);
        CHECK(!CFRunLoopObserverIsValid(o));
        CFRunLoopTimerRef unused = CFRunLoopTimerCreate(NULL, CFAbsoluteTimeGetCurrent(), 1, 0, 0, tick, &tc);
        CFRunLoopTimerInvalidate(unused);
        CHECK(!CFRunLoopTimerIsValid(unused));
        CFRelease(unused);
        CFRelease(o);
        CFRelease(t);
    }
    return NULL;
}
static void nested(void *info) {
    int *depth = info;
    if (++*depth == 1) {
        dispatch_async(dispatch_get_global_queue(0, 0), ^{});
        CHECK(CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, false) == kCFRunLoopRunTimedOut);
    }
}

int main(void) {
    @autoreleasepool {
        struct worker w = {.ready = dispatch_semaphore_create(0), .done = dispatch_semaphore_create(0)};
        dispatch_time_t (^soon)(void) = ^{ return dispatch_time(DISPATCH_TIME_NOW, 5 * (int64_t)NSEC_PER_SEC); };
        CHECK(pthread_create(&w.thread, NULL, work, &w) == 0);
        CHECK(dispatch_semaphore_wait(w.ready, soon()) == 0);
        struct worker *wp = &w;
        for (int i = 1; i <= 50; i++) { /* the main thread is blocked meanwhile, as Chromium's is */
            CFRunLoopSourceSignal(w.source);
            CFRunLoopWakeUp(w.loop);
            CHECK(dispatch_semaphore_wait(w.done, soon()) == 0 && w.performed == i);
        }
        CFRunLoopPerformBlock(w.loop, kCFRunLoopDefaultMode, ^{ on_thread(wp); wp->blocks++; dispatch_semaphore_signal(wp->done); });
        CFRunLoopWakeUp(w.loop);
        CHECK(dispatch_semaphore_wait(w.done, soon()) == 0 && w.blocks == 1);
        for (int i = 0; i < 500 && (w.timed < 3 || w.ns_timed < 3); i++) usleep(10000);
        CHECK(w.timed >= 3 && w.ns_timed >= 3);
        CFRunLoopStop(w.loop);
        pthread_join(w.thread, NULL);
        CFRelease(w.source);

        /* a source that runs its loop again, on the main thread */
        int depth = 0;
        CFRunLoopSourceContext c = {.info = &depth, .perform = nested};
        CFRunLoopSourceRef s = CFRunLoopSourceCreate(NULL, 0, &c);
        CFRunLoopAddSource(CFRunLoopGetMain(), s, kCFRunLoopDefaultMode);
        CFRunLoopSourceSignal(s);
        CHECK(CFRunLoopRunInMode(kCFRunLoopDefaultMode, 5, true) == kCFRunLoopRunHandledSource && depth == 1);
        CFRunLoopSourceInvalidate(s);
        CFRelease(s);

        /* loops of many short threads come and go */
        for (int i = 0; i < 200; i++) {
            pthread_t t;
            CHECK(pthread_create(&t, NULL, (void *(*)(void *))CFRunLoopGetCurrent, NULL) == 0);
            pthread_join(t, NULL);
        }
        int fd = dup(0);
        CHECK(fd < 100);
        printf("ok\n");
    }
    return 0;
}
