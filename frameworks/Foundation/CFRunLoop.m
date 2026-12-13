/* CFRunLoop over the main dispatch queue, as NSRunLoop is: the main run
 * loop is the main queue drained by -[NSRunLoop runMode:beforeDate:], which
 * tells observers when it is about to wait and when it has woken. Other
 * threads' run loops have no sources of their own. Also the CF constants
 * programs import through Foundation (bundle keys, the shared booleans and
 * empty collections' objects). */
#import <Foundation/Foundation.h>

const CFRunLoopMode kCFRunLoopDefaultMode = (__bridge CFStringRef)@"kCFRunLoopDefaultMode";
const CFRunLoopMode kCFRunLoopCommonModes = (__bridge CFStringRef)@"kCFRunLoopCommonModes";

const CFStringRef kCFBundleInfoDictionaryVersionKey = (__bridge CFStringRef)@"CFBundleInfoDictionaryVersion";
const CFStringRef kCFBundleExecutableKey = (__bridge CFStringRef)@"CFBundleExecutable";
const CFStringRef kCFBundleIdentifierKey = (__bridge CFStringRef)@"CFBundleIdentifier";
const CFStringRef kCFBundleVersionKey = (__bridge CFStringRef)@"CFBundleVersion";
const CFStringRef kCFBundleDevelopmentRegionKey = (__bridge CFStringRef)@"CFBundleDevelopmentRegion";
const CFStringRef kCFBundleNameKey = (__bridge CFStringRef)@"CFBundleName";
const CFStringRef kCFBundleLocalizationsKey = (__bridge CFStringRef)@"CFBundleLocalizations";

@interface __NSCFRunLoopObserver : NSObject {
  @public
    CFOptionFlags _activities;
    BOOL _repeats, _valid;
    CFIndex _order;
    void (^_block)(CFRunLoopObserverRef, CFRunLoopActivity);
}
@end
@implementation __NSCFRunLoopObserver
@end

static NSMutableArray<__NSCFRunLoopObserver *> *main_observers;

/* Called by the main NSRunLoop around each turn. */
void _bn_runloop_notify(CFRunLoopActivity activity) {
    if (!main_observers.count) return;
    NSArray *now = [main_observers copy];
    for (__NSCFRunLoopObserver *o in now) {
        if (!o->_valid || !(o->_activities & activity)) continue;
        o->_block((__bridge CFRunLoopObserverRef)o, activity);
        if (!o->_repeats) {
            o->_valid = NO;
            [main_observers removeObjectIdenticalTo:o];
        }
    }
}

CFRunLoopRef CFRunLoopGetMain(void) { return (__bridge CFRunLoopRef)[NSRunLoop mainRunLoop]; }
CFRunLoopRef CFRunLoopGetCurrent(void) { return (__bridge CFRunLoopRef)[NSRunLoop currentRunLoop]; }
void CFRunLoopRun(void) { [[NSRunLoop currentRunLoop] run]; }
CFRunLoopRunResult CFRunLoopRunInMode(CFRunLoopMode mode, CFTimeInterval seconds, Boolean returnAfterSourceHandled) {
    [[NSRunLoop currentRunLoop] runMode:(__bridge NSString *)mode beforeDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
    return returnAfterSourceHandled ? kCFRunLoopRunHandledSource : kCFRunLoopRunTimedOut;
}
void CFRunLoopStop(CFRunLoopRef rl) {}
void CFRunLoopWakeUp(CFRunLoopRef rl) {
    if ((__bridge NSRunLoop *)rl == [NSRunLoop mainRunLoop]) dispatch_async(dispatch_get_main_queue(), ^{});
}
Boolean CFRunLoopIsWaiting(CFRunLoopRef rl) {
    return NO;
}
void CFRunLoopPerformBlock(CFRunLoopRef rl, CFTypeRef mode, void (^block)(void)) {
    [(__bridge NSRunLoop *)rl performBlock:block];
}

CFRunLoopObserverRef CFRunLoopObserverCreate(CFAllocatorRef allocator, CFOptionFlags activities,
                                             Boolean repeats, CFIndex order,
                                             CFRunLoopObserverCallBack callout,
                                             CFRunLoopObserverContext *context) {
    void *info = context ? context->info : NULL;
    if (context && context->retain && info) info = (void *)context->retain(info);
    void (*rel)(const void *) = context ? context->release : NULL;
    __NSCFRunLoopObserver *o = [__NSCFRunLoopObserver new];
    o->_activities = activities;
    o->_repeats = repeats;
    o->_order = order;
    o->_valid = YES;
    o->_block = ^(CFRunLoopObserverRef obs, CFRunLoopActivity act) {
        if (callout) callout(obs, act, info);
    };
    (void)rel;
    return (__bridge_retained CFRunLoopObserverRef)o;
}
CFRunLoopObserverRef CFRunLoopObserverCreateWithHandler(CFAllocatorRef allocator, CFOptionFlags activities,
                                                        Boolean repeats, CFIndex order,
                                                        void (^block)(CFRunLoopObserverRef, CFRunLoopActivity)) {
    __NSCFRunLoopObserver *o = [__NSCFRunLoopObserver new];
    o->_activities = activities;
    o->_repeats = repeats;
    o->_order = order;
    o->_valid = YES;
    o->_block = [block copy];
    return (__bridge_retained CFRunLoopObserverRef)o;
}
void CFRunLoopAddObserver(CFRunLoopRef rl, CFRunLoopObserverRef observer, CFRunLoopMode mode) {
    if ((__bridge NSRunLoop *)rl != [NSRunLoop mainRunLoop]) return;
    __NSCFRunLoopObserver *o = (__bridge __NSCFRunLoopObserver *)observer;
    if (!main_observers) main_observers = [NSMutableArray array];
    if ([main_observers indexOfObjectIdenticalTo:o] != NSNotFound) return;
    NSUInteger i = 0;
    while (i < main_observers.count && main_observers[i]->_order <= o->_order) i++;
    [main_observers insertObject:o atIndex:i];
}
void CFRunLoopRemoveObserver(CFRunLoopRef rl, CFRunLoopObserverRef observer, CFRunLoopMode mode) {
    [main_observers removeObjectIdenticalTo:(__bridge id)observer];
}
void CFRunLoopObserverInvalidate(CFRunLoopObserverRef observer) {
    __NSCFRunLoopObserver *o = (__bridge __NSCFRunLoopObserver *)observer;
    o->_valid = NO;
    [main_observers removeObjectIdenticalTo:o];
}
Boolean CFRunLoopObserverIsValid(CFRunLoopObserverRef observer) {
    return ((__bridge __NSCFRunLoopObserver *)observer)->_valid;
}

@interface __NSCFRunLoopTimer : NSObject {
  @public
    CFAbsoluteTime _fireDate;
    CFTimeInterval _interval;
    BOOL _valid;
    BOOL _scheduled;
    CFRunLoopTimerCallBack _callout;
    void *_info;
    void (*_release)(const void *);
    dispatch_source_t _source;
}
- (void)arm;
- (void)disarm;
@end

@implementation __NSCFRunLoopTimer
- (void)arm {
    [self disarm];
    if (!_valid || !_scheduled) return;
    double delta = _fireDate - CFAbsoluteTimeGetCurrent();
    if (delta > 315360000.0) return; /* distantFuture (>10 years): wait until rescheduled */
    if (delta < 0) delta = 0;
    dispatch_source_t s = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    uint64_t interval_ns = _interval > 0 ? (uint64_t)(_interval * 1e9) : DISPATCH_TIME_FOREVER;
    dispatch_source_set_timer(s, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delta * 1e9)), interval_ns, 0);
    __weak __NSCFRunLoopTimer *weakSelf = self;
    dispatch_source_set_event_handler(s, ^{
        __NSCFRunLoopTimer *strong = weakSelf;
        if (!strong || !strong->_valid) return;
        if (strong->_interval <= 0) {
            [strong disarm];
        }
        if (strong->_callout) strong->_callout((__bridge CFRunLoopTimerRef)strong, strong->_info);
    });
    _source = s;
    dispatch_resume(s);
}
- (void)disarm {
    if (_source) {
        dispatch_source_cancel(_source);
        _source = NULL;
    }
}
- (void)dealloc {
    [self disarm];
    if (_release && _info) _release(_info);
}
@end

static NSMutableArray<__NSCFRunLoopTimer *> *main_timers;

CFRunLoopTimerRef CFRunLoopTimerCreate(CFAllocatorRef allocator, CFAbsoluteTime fireDate, CFTimeInterval interval,
                                       CFOptionFlags flags, CFIndex order,
                                       CFRunLoopTimerCallBack callout, CFRunLoopTimerContext *context) {
    __NSCFRunLoopTimer *t = [__NSCFRunLoopTimer new];
    t->_fireDate = fireDate;
    t->_interval = interval;
    t->_valid = YES;
    t->_callout = callout;
    if (context) {
        t->_info = context->info;
        if (context->retain && t->_info) t->_info = (void *)context->retain(t->_info);
        t->_release = context->release;
    }
    return (__bridge_retained CFRunLoopTimerRef)t;
}
void CFRunLoopTimerSetNextFireDate(CFRunLoopTimerRef timer, CFAbsoluteTime fireDate) {
    if (!timer) return;
    __NSCFRunLoopTimer *t = (__bridge __NSCFRunLoopTimer *)timer;
    t->_fireDate = fireDate;
    if (t->_valid && t->_scheduled) [t arm];
}
void CFRunLoopTimerInvalidate(CFRunLoopTimerRef timer) {
    if (!timer) return;
    __NSCFRunLoopTimer *t = (__bridge __NSCFRunLoopTimer *)timer;
    t->_valid = NO;
    t->_scheduled = NO;
    [t disarm];
    [main_timers removeObjectIdenticalTo:t];
}
Boolean CFRunLoopTimerIsValid(CFRunLoopTimerRef timer) {
    return timer ? ((__bridge __NSCFRunLoopTimer *)timer)->_valid : NO;
}
void CFRunLoopAddTimer(CFRunLoopRef rl, CFRunLoopTimerRef timer, CFRunLoopMode mode) {
    if (!timer || (__bridge NSRunLoop *)rl != [NSRunLoop mainRunLoop]) return;
    __NSCFRunLoopTimer *t = (__bridge __NSCFRunLoopTimer *)timer;
    if (!t->_valid) return;
    if (!main_timers) main_timers = [NSMutableArray array];
    if ([main_timers indexOfObjectIdenticalTo:t] == NSNotFound) [main_timers addObject:t];
    t->_scheduled = YES;
    [t arm];
}
void CFRunLoopRemoveTimer(CFRunLoopRef rl, CFRunLoopTimerRef timer, CFRunLoopMode mode) {
    if (!timer) return;
    __NSCFRunLoopTimer *t = (__bridge __NSCFRunLoopTimer *)timer;
    t->_scheduled = NO;
    [t disarm];
    [main_timers removeObjectIdenticalTo:t];
}

@interface __NSCFRunLoopSource : NSObject {
  @public
    BOOL _valid;
    BOOL _scheduled;
    BOOL _signaled;
    void *_info;
    void (*_release)(const void *);
    void (*_schedule)(void *, CFRunLoopRef, CFRunLoopMode);
    void (*_cancel)(void *, CFRunLoopRef, CFRunLoopMode);
    void (*_perform)(void *);
    __weak NSRunLoop *_runLoop;
    NSString *_mode;
    uint64_t (*_probe)(void);
    uint64_t _lastProbe;
    NSTimer *_pollTimer;
}
@end

static void stop_source_polling(__NSCFRunLoopSource *source) {
    if (!source->_pollTimer) return;
    [source->_pollTimer invalidate];
    source->_pollTimer = nil;
}

static void release_source_info(__NSCFRunLoopSource *source) {
    void (*rel)(const void *) = source->_release;
    void *info = source->_info;
    source->_release = NULL;
    source->_info = NULL;
    if (rel && info) rel(info);
}

@implementation __NSCFRunLoopSource
- (void)dealloc {
    stop_source_polling(self);
    release_source_info(self);
}
@end

static NSMutableArray<__NSCFRunLoopSource *> *main_sources;

static void dispatch_source_perform(__NSCFRunLoopSource *s) {
    if (!s || !s->_valid || !s->_scheduled || !s->_signaled) return;
    s->_signaled = NO;
    if (s->_perform) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (s->_valid && s->_perform) s->_perform(s->_info);
        });
    }
}

static void start_source_polling(__NSCFRunLoopSource *source, NSRunLoop *loop, CFRunLoopMode mode) {
    if (!source->_probe || source->_pollTimer) return;
    source->_lastProbe = source->_probe();
    __weak __NSCFRunLoopSource *weakSource = source;
    source->_pollTimer = [NSTimer timerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *timer) {
        __NSCFRunLoopSource *s = weakSource;
        if (!s || !s->_scheduled || !s->_valid) {
            [timer invalidate];
            return;
        }
        uint64_t current = s->_probe();
        if (current != s->_lastProbe) {
            s->_lastProbe = current;
            if (s->_perform) s->_perform(s->_info);
        }
    }];
    [loop addTimer:source->_pollTimer forMode:(__bridge NSString *)mode ?: NSDefaultRunLoopMode];
}

CFRunLoopSourceRef CFRunLoopSourceCreate(CFAllocatorRef allocator, CFIndex order, CFRunLoopSourceContext *context) {
    __NSCFRunLoopSource *s = [__NSCFRunLoopSource new];
    s->_valid = YES;
    if (context) {
        s->_info = context->info;
        if (context->retain && s->_info) s->_info = (void *)context->retain(s->_info);
        s->_release = context->release;
        s->_schedule = context->schedule;
        s->_cancel = context->cancel;
        s->_perform = context->perform;
    }
    return (__bridge_retained CFRunLoopSourceRef)s;
}

/* Internal bridge for native backends that expose a state query without a
 * Darwin notification port. Polling runs on the run loop where scheduled. */
CFRunLoopSourceRef _bn_runloop_source_on_change(uint64_t (*probe)(void), void (*callback)(void *),
                                                void *context) {
    if (!probe || !callback) return NULL;
    CFRunLoopSourceContext ctx = { .info = context, .perform = callback };
    CFRunLoopSourceRef ref = CFRunLoopSourceCreate(NULL, 0, &ctx);
    if (!ref) return NULL;
    __NSCFRunLoopSource *source = (__bridge __NSCFRunLoopSource *)ref;
    source->_probe = probe;
    return ref;
}

void CFRunLoopSourceSignal(CFRunLoopSourceRef source) {
    if (!source) return;
    __NSCFRunLoopSource *s = (__bridge __NSCFRunLoopSource *)source;
    if (!s->_valid) return;
    s->_signaled = YES;
    dispatch_source_perform(s);
}
void CFRunLoopSourceInvalidate(CFRunLoopSourceRef source) {
    if (!source) return;
    __NSCFRunLoopSource *s = (__bridge __NSCFRunLoopSource *)source;
    if (!s->_valid) return;
    BOOL wasScheduled = s->_scheduled;
    NSRunLoop *rl = s->_runLoop;
    NSString *mode = s->_mode;
    void (*cancel)(void *, CFRunLoopRef, CFRunLoopMode) = s->_cancel;
    void *info = s->_info;
    s->_valid = NO;
    s->_scheduled = NO;
    s->_signaled = NO;
    s->_runLoop = nil;
    s->_mode = nil;
    stop_source_polling(s);
    [main_sources removeObjectIdenticalTo:s];
    if (wasScheduled && cancel) cancel(info, (__bridge CFRunLoopRef)rl, (__bridge CFRunLoopMode)mode);
    release_source_info(s);
}
Boolean CFRunLoopSourceIsValid(CFRunLoopSourceRef source) {
    return source ? ((__bridge __NSCFRunLoopSource *)source)->_valid : NO;
}
void CFRunLoopAddSource(CFRunLoopRef rl, CFRunLoopSourceRef source, CFRunLoopMode mode) {
    if (!rl || !source || (__bridge NSRunLoop *)rl != [NSRunLoop mainRunLoop]) return;
    __NSCFRunLoopSource *s = (__bridge __NSCFRunLoopSource *)source;
    if (!s->_valid) return;
    if (!main_sources) main_sources = [NSMutableArray array];
    BOOL newlyScheduled = !s->_scheduled;
    if ([main_sources indexOfObjectIdenticalTo:s] == NSNotFound) [main_sources addObject:s];
    s->_scheduled = YES;
    s->_runLoop = (__bridge NSRunLoop *)rl;
    s->_mode = mode ? [(__bridge NSString *)mode copy] : NSDefaultRunLoopMode;
    if (newlyScheduled && s->_schedule) s->_schedule(s->_info, rl, mode);
    start_source_polling(s, (__bridge NSRunLoop *)rl, mode);
    if (s->_signaled) dispatch_source_perform(s);
}
void CFRunLoopRemoveSource(CFRunLoopRef rl, CFRunLoopSourceRef source, CFRunLoopMode mode) {
    if (!source) return;
    if (rl && (__bridge NSRunLoop *)rl != [NSRunLoop mainRunLoop]) return;
    __NSCFRunLoopSource *s = (__bridge __NSCFRunLoopSource *)source;
    BOOL wasScheduled = s->_scheduled;
    NSRunLoop *prevLoop = s->_runLoop;
    NSString *prevMode = s->_mode;
    s->_scheduled = NO;
    s->_runLoop = nil;
    s->_mode = nil;
    stop_source_polling(s);
    [main_sources removeObjectIdenticalTo:s];
    if (wasScheduled && s->_cancel) {
        s->_cancel(s->_info, rl ?: (__bridge CFRunLoopRef)prevLoop,
                   mode ?: (__bridge CFRunLoopMode)prevMode);
    }
}
