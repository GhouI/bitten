/* NSRunLoop and NSTimer over dispatch.
 *
 * The main run loop is the main dispatch queue and the run loop queue
 * beside it: running it waits on their wake descriptor
 * (_dispatch_get_main_queue_port_4CF) and drains them
 * (_bn_dispatch_main_drain). Timers and performed blocks reach it through
 * the second, so they go on in a loop run from a main queue block. Other threads' run loops get a serial queue of their
 * own; their timers fire there, and running such a loop serves its
 * connections until a stop or the limit. CFRunLoop's observers, sources and
 * timers and the connections of distributed objects follow run loop modes; NSTimer and performed selectors run in every mode. */
#import "FoundationInternal.h"
#include <math.h>
#include <poll.h>
#include <pthread.h>

int _dispatch_get_main_queue_port_4CF(void);
int _bn_dispatch_main_drain(void);
/* Distributed objects (NSConnection.m). */
BOOL _bn_connections_handle(NSRunLoop *loop, NSString *mode);
void _bn_connections_wait(NSRunLoop *loop, NSDate *limit);
void _bn_runloop_notify(CFRunLoopActivity activity);

/* What a turn of the main loop did. A run that ends after one source must
 * tell sources from timers, but both arrive as main queue tasks: tasks that
 * are not sources (timers, wake-ups) count themselves in
 * _bn_runloop_nonsources, and a CFRunLoopSource counts itself in
 * _bn_runloop_sources when it performs. */
int _bn_runloop_nonsources, _bn_runloop_sources;
void _bn_runloop_note_nonsource(void) {
    if ([NSThread isMainThread]) _bn_runloop_nonsources++;
}

NSRunLoopMode const NSDefaultRunLoopMode = @"kCFRunLoopDefaultMode";
NSRunLoopMode const NSRunLoopCommonModes = @"kCFRunLoopCommonModes";
NSRunLoopMode const NSModalPanelRunLoopMode = @"NSModalPanelRunLoopMode";
NSRunLoopMode const NSEventTrackingRunLoopMode = @"NSEventTrackingRunLoopMode";

static pthread_key_t loop_key;
static pthread_once_t loop_once = PTHREAD_ONCE_INIT;
static void loop_key_destroy(void *p) { if (p) CFRelease(p); }
static void make_loop_key(void) { pthread_key_create(&loop_key, loop_key_destroy); }

@interface NSTimer ()
- (void)_bn_scheduleOn:(dispatch_queue_t)queue;
@end

@implementation NSRunLoop {
    dispatch_queue_t _queue;
    BOOL _isMain;
    NSString *_currentMode;
    _Atomic(BOOL) _stopped;
    NSCondition *_wake; /* what a background loop waits on */
    BOOL _woken;        /* since it last did, under _wake */
}

+ (NSRunLoop *)mainRunLoop {
    static NSRunLoop *main;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        main = [NSRunLoop new];
        main->_isMain = YES;
        main->_queue = _bn_dispatch_runloop_queue();
    });
    return main;
}
+ (NSRunLoop *)currentRunLoop {
    if ([NSThread isMainThread]) return [self mainRunLoop];
    pthread_once(&loop_once, make_loop_key);
    NSRunLoop *loop = (__bridge NSRunLoop *)pthread_getspecific(loop_key);
    if (!loop) {
        loop = [NSRunLoop new];
        loop->_queue = dispatch_queue_create("org.bitten.runloop", NULL);
        loop->_wake = [NSCondition new];
        pthread_setspecific(loop_key, (__bridge_retained void *)loop); /* lives with the thread */
    }
    return loop;
}

- (dispatch_queue_t)_bn_queue { return _queue; }
- (void)dealloc {
    if (_queue && !_isMain) dispatch_release(_queue);
}
- (CFRunLoopRef)getCFRunLoop { return (__bridge CFRunLoopRef)self; }
- (NSRunLoopMode)currentMode { return _currentMode; }
- (void)_bn_setCurrentMode:(NSRunLoopMode)mode { _currentMode = [mode copy]; }

- (void)addTimer:(NSTimer *)timer forMode:(NSRunLoopMode)mode { [timer _bn_scheduleOn:_queue]; }
- (void)performBlock:(void (^)(void))block { dispatch_async(_queue, block); }
- (void)performInModes:(NSArray<NSRunLoopMode> *)modes block:(void (^)(void))block { dispatch_async(_queue, block); }
- (void)performSelector:(SEL)selector target:(id)target argument:(id)arg order:(NSUInteger)order
                  modes:(NSArray<NSRunLoopMode> *)modes {
    dispatch_async(_queue, ^{
        ((void (*)(id, SEL, id))objc_msgSend)(target, selector, arg);
    });
}

- (void)_bn_wake {
    if (_isMain) {
        dispatch_async(_queue, ^{ _bn_runloop_note_nonsource(); });
        return;
    }
    [_wake lock];
    _woken = YES;
    [_wake broadcast];
    [_wake unlock];
}
- (void)_bn_stop {
    _stopped = YES;
    [self _bn_wake];
}

/* One turn of the main loop: what is ready, then a wait of `ms` at most
 * (none when something was ready), then what the wait brought. Each half
 * drains what it autoreleased, as AppKit's loop does. YES when a source was
 * handled. */
- (BOOL)_bn_turnMode:(NSRunLoopMode)mode wait:(int)ms {
    int savedNonsources = _bn_runloop_nonsources, savedSources = _bn_runloop_sources, tasks = 0;
    _bn_runloop_nonsources = _bn_runloop_sources = 0;
    BOOL handled;
    @autoreleasepool {
        _bn_runloop_notify(kCFRunLoopBeforeTimers);
        _bn_runloop_notify(kCFRunLoopBeforeSources);
        if (_bn_connections_handle(self, mode)) _bn_runloop_sources++;
        handled = _bn_runloop_sources > 0;
        _bn_runloop_notify(kCFRunLoopBeforeWaiting);
    }
    struct pollfd fd = {.fd = _dispatch_get_main_queue_port_4CF(), .events = POLLIN};
    poll(&fd, 1, handled || _stopped ? 0 : ms);
    @autoreleasepool {
        _bn_runloop_notify(kCFRunLoopAfterWaiting);
        tasks = _bn_dispatch_main_drain();
    }
    handled = tasks - _bn_runloop_nonsources + _bn_runloop_sources > 0;
    _bn_runloop_nonsources = savedNonsources;
    _bn_runloop_sources = savedSources;
    return handled;
}

/* Runs the loop until `limit`, a stop or, with `once`, the first source. */
- (CFRunLoopRunResult)_bn_runMode:(NSRunLoopMode)mode until:(NSDate *)limit once:(BOOL)once {
    BOOL savedStopped = _stopped;
    NSString *savedMode = _currentMode;
    _stopped = NO;
    _currentMode = [mode copy];
    BOOL onMain = _isMain && [NSThread isMainThread];
    CFRunLoopRunResult result = 0;
    if (onMain) _bn_runloop_notify(kCFRunLoopEntry);
    while (!result) {
        NSTimeInterval left = limit ? limit.timeIntervalSinceNow : 0;
        BOOL handled = NO;
        if (!onMain) _bn_notification_queues_turn(mode);
        if ([mode isEqualToString:NSConnectionReplyMode]) {
            /* Only connections have business in this mode. */
            handled = _bn_connections_handle(self, mode);
            if (!handled && left > 0) _bn_connections_wait(self, limit);
        } else if (onMain) {
            handled = [self _bn_turnMode:mode wait:left <= 0 ? 0 : left > 86400 ? 86400000 : (int)ceil(left * 1000)];
        } else if (!(handled = _bn_connections_handle(self, mode)) && left > 0) {
            /* A background loop's timers run on its queue. */
            [_wake lock];
            if (!_stopped && !_woken) [_wake waitUntilDate:limit];
            _woken = NO;
            [_wake unlock];
        }
        if (handled && once) result = kCFRunLoopRunHandledSource;
        else if (_stopped) result = kCFRunLoopRunStopped;
        else if (!limit || limit.timeIntervalSinceNow <= 0) result = kCFRunLoopRunTimedOut;
    }
    if (onMain) _bn_runloop_notify(kCFRunLoopExit);
    _currentMode = savedMode;
    _stopped = savedStopped;
    return result;
}

/* Runs the loop until a source was handled or `limit` came. */
- (BOOL)runMode:(NSRunLoopMode)mode beforeDate:(NSDate *)limit {
    /* What a background loop would return for happens on its queue, unseen
     * here: let the caller look at its condition once a second. */
    if (!_isMain && limit.timeIntervalSinceNow > 1) limit = [NSDate dateWithTimeIntervalSinceNow:1];
    [self _bn_runMode:mode until:limit once:YES];
    return YES;
}
- (void)runUntilDate:(NSDate *)limit {
    while ([limit timeIntervalSinceNow] > 0)
        [self runMode:NSDefaultRunLoopMode beforeDate:limit];
}
- (void)run {
    for (;;) [self runMode:NSDefaultRunLoopMode beforeDate:[NSDate distantFuture]];
}
- (void)acceptInputForMode:(NSRunLoopMode)mode beforeDate:(NSDate *)limit {
    [self runMode:mode beforeDate:limit];
}
- (NSDate *)limitDateForMode:(NSRunLoopMode)mode { return [NSDate distantFuture]; }
@end

@implementation NSTimer {
    dispatch_source_t _source;
    void (^_block)(NSTimer *);
    id _target;
    SEL _selector;
    id _userInfo;
    NSTimeInterval _interval, _tolerance;
    NSDate *_fireDate;
    BOOL _repeats, _valid;
}

- (instancetype)_initWithFireDate:(NSDate *)date interval:(NSTimeInterval)ti repeats:(BOOL)repeats {
    if ((self = [super init])) {
        _fireDate = date;
        _interval = ti > 0 ? ti : 0.0001;
        _repeats = repeats;
        _valid = YES;
    }
    return self;
}
- (instancetype)initWithFireDate:(NSDate *)date interval:(NSTimeInterval)ti repeats:(BOOL)repeats
                           block:(void (^)(NSTimer *))block {
    if ((self = [self _initWithFireDate:date interval:ti repeats:repeats])) _block = [block copy];
    return self;
}
- (instancetype)initWithFireDate:(NSDate *)date interval:(NSTimeInterval)ti target:(id)target selector:(SEL)s
                        userInfo:(id)ui repeats:(BOOL)rep {
    if ((self = [self _initWithFireDate:date interval:ti repeats:rep])) {
        _target = target;
        _selector = s;
        _userInfo = ui;
    }
    return self;
}
+ (NSTimer *)timerWithTimeInterval:(NSTimeInterval)ti repeats:(BOOL)repeats block:(void (^)(NSTimer *))block {
    return [[self alloc] initWithFireDate:[NSDate dateWithTimeIntervalSinceNow:ti] interval:ti repeats:repeats block:block];
}
+ (NSTimer *)scheduledTimerWithTimeInterval:(NSTimeInterval)ti repeats:(BOOL)repeats block:(void (^)(NSTimer *))block {
    NSTimer *t = [self timerWithTimeInterval:ti repeats:repeats block:block];
    [[NSRunLoop currentRunLoop] addTimer:t forMode:NSDefaultRunLoopMode];
    return t;
}
+ (NSTimer *)timerWithTimeInterval:(NSTimeInterval)ti target:(id)t selector:(SEL)s userInfo:(id)ui repeats:(BOOL)rep {
    return [[self alloc] initWithFireDate:[NSDate dateWithTimeIntervalSinceNow:ti] interval:ti target:t selector:s
                                 userInfo:ui repeats:rep];
}
+ (NSTimer *)scheduledTimerWithTimeInterval:(NSTimeInterval)ti target:(id)t selector:(SEL)s userInfo:(id)ui
                                    repeats:(BOOL)rep {
    NSTimer *timer = [self timerWithTimeInterval:ti target:t selector:s userInfo:ui repeats:rep];
    [[NSRunLoop currentRunLoop] addTimer:timer forMode:NSDefaultRunLoopMode];
    return timer;
}

/* Sets the source going for the fire date; one a century or more away
 * (distantFuture parks a timer) never comes due. */
- (void)_bn_arm {
    NSTimeInterval delay = [_fireDate timeIntervalSinceNow];
    if (delay < 0) delay = 0;
    dispatch_time_t start = delay > 3e9 ? DISPATCH_TIME_FOREVER
                                        : dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC));
    dispatch_source_set_timer(_source, start, _repeats ? (uint64_t)(_interval * NSEC_PER_SEC) : DISPATCH_TIME_FOREVER,
                              (uint64_t)(_tolerance * NSEC_PER_SEC));
}
- (void)_bn_scheduleOn:(dispatch_queue_t)queue {
    @synchronized(self) {
        if (!_valid || _source) return;
        _source = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, queue);
        [self _bn_arm];
        /* The source keeps the timer alive while it is scheduled, as a run
         * loop retains its timers. */
        NSTimer *timer = self;
        dispatch_source_set_event_handler(_source, ^{
            _bn_runloop_note_nonsource();
            [timer fire];
        });
        dispatch_resume(_source);
    }
}

- (void)fire {
    void (^block)(NSTimer *) = nil;
    id target = nil;
    SEL selector = NULL;
    BOOL repeats = NO;
    NSTimeInterval interval = 0;
    @synchronized(self) {
        if (!_valid) return;
        block = _block;
        target = _target;
        selector = _selector;
        repeats = _repeats;
        interval = _interval;
    }
    if (block) block(self);
    else if (target) ((void (*)(id, SEL, id))objc_msgSend)(target, selector, self);
    if (repeats) {
        @synchronized(self) {
            if (_valid) _fireDate = [NSDate dateWithTimeIntervalSinceNow:interval];
        }
    } else {
        [self invalidate];
    }
}
- (void)invalidate {
    dispatch_source_t source;
    @synchronized(self) {
        _valid = NO;
        source = _source;
        _source = NULL;
        _block = nil;
        _target = nil;
        _userInfo = nil;
    }
    if (source) {
        /* Drop the handler (and with it the timer) once cancelled. */
        dispatch_source_set_event_handler(source, ^{});
        dispatch_source_cancel(source);
        dispatch_release(source);
    }
}
- (BOOL)isValid {
    @synchronized(self) { return _valid; }
}
- (NSDate *)fireDate {
    @synchronized(self) { return _fireDate; }
}
- (void)setFireDate:(NSDate *)date {
    @synchronized(self) {
        _fireDate = date;
        if (_source) [self _bn_arm];
    }
}
- (NSTimeInterval)timeInterval { return _repeats ? _interval : 0; }
- (NSTimeInterval)tolerance {
    @synchronized(self) { return _tolerance; }
}
- (void)setTolerance:(NSTimeInterval)t {
    @synchronized(self) { _tolerance = t; }
}
- (id)userInfo {
    @synchronized(self) { return _userInfo; }
}
@end

/* ---- delayed performs -------------------------------------------------------
 * -performSelector:withObject:afterDelay: queues the message on the current
 * run loop's queue after the delay; the cancel methods mark matching
 * requests so they do nothing when they come due. */
@interface _BNPerformRequest : NSObject {
  @public
    __unsafe_unretained id _target;
    SEL _selector;
    id _argument;
    BOOL _cancelled;
}
@end
@implementation _BNPerformRequest
@end

static NSMutableArray<_BNPerformRequest *> *pending_performs;
static pthread_mutex_t performs_lock = PTHREAD_MUTEX_INITIALIZER;

@implementation NSObject (NSDelayedPerforming)
- (void)performSelector:(SEL)selector withObject:(id)argument afterDelay:(NSTimeInterval)delay
                inModes:(NSArray<NSRunLoopMode> *)modes {
    _BNPerformRequest *r = [_BNPerformRequest new];
    r->_target = self;
    r->_selector = selector;
    r->_argument = argument;
    id strongSelf = self; /* the target is kept until the request runs */
    pthread_mutex_lock(&performs_lock);
    if (!pending_performs) pending_performs = [NSMutableArray array];
    [pending_performs addObject:r];
    pthread_mutex_unlock(&performs_lock);
    dispatch_queue_t q = [[NSRunLoop currentRunLoop] _bn_queue];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), q, ^{
        _bn_runloop_note_nonsource(); /* a timer on macOS */
        pthread_mutex_lock(&performs_lock);
        [pending_performs removeObjectIdenticalTo:r];
        BOOL cancelled = r->_cancelled;
        pthread_mutex_unlock(&performs_lock);
        if (!cancelled) ((void (*)(id, SEL, id))objc_msgSend)(strongSelf, r->_selector, r->_argument);
    });
}
- (void)performSelector:(SEL)selector withObject:(id)argument afterDelay:(NSTimeInterval)delay {
    [self performSelector:selector withObject:argument afterDelay:delay inModes:@[ NSDefaultRunLoopMode ]];
}
+ (void)cancelPreviousPerformRequestsWithTarget:(id)target selector:(SEL)selector object:(id)argument {
    pthread_mutex_lock(&performs_lock);
    for (_BNPerformRequest *r in pending_performs)
        if (r->_target == target && r->_selector == selector &&
            (r->_argument == argument || [r->_argument isEqual:argument]))
            r->_cancelled = YES;
    pthread_mutex_unlock(&performs_lock);
}
+ (void)cancelPreviousPerformRequestsWithTarget:(id)target {
    pthread_mutex_lock(&performs_lock);
    for (_BNPerformRequest *r in pending_performs)
        if (r->_target == target) r->_cancelled = YES;
    pthread_mutex_unlock(&performs_lock);
}
@end

@implementation NSObject (NSThreadPerformAdditions)
- (void)performSelectorOnMainThread:(SEL)selector withObject:(id)arg waitUntilDone:(BOOL)wait
                              modes:(NSArray<NSString *> *)modes {
    id me = self;
    if (wait && [NSThread isMainThread]) {
        ((void (*)(id, SEL, id))objc_msgSend)(me, selector, arg);
        return;
    }
    void (^block)(void) = ^{ ((void (*)(id, SEL, id))objc_msgSend)(me, selector, arg); };
    if (!wait) {
        dispatch_async(_bn_dispatch_runloop_queue(), block);
        return;
    }
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    dispatch_async(_bn_dispatch_runloop_queue(), ^{
        block();
        dispatch_semaphore_signal(done);
    });
    dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
}
- (void)performSelectorOnMainThread:(SEL)selector withObject:(id)arg waitUntilDone:(BOOL)wait {
    [self performSelectorOnMainThread:selector withObject:arg waitUntilDone:wait modes:@[ NSRunLoopCommonModes ]];
}
- (void)performSelectorInBackground:(SEL)selector withObject:(id)arg {
    id me = self;
    dispatch_async(dispatch_get_global_queue(0, 0), ^{ ((void (*)(id, SEL, id))objc_msgSend)(me, selector, arg); });
}
@end
