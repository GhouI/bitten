/* CFRunLoop over the main dispatch queue, as NSRunLoop is: the main run
 * loop is the main queue drained by -[NSRunLoop runMode:beforeDate:], which
 * tells observers when it is about to wait and when it has woken. Other
 * threads' run loops have no sources of their own. Also the CF constants
 * programs import through Foundation (bundle keys, the shared booleans and
 * empty collections' objects). */
#import "FoundationInternal.h"
#import <objc/runtime.h>
#include <math.h>
#include <stdatomic.h>

const CFRunLoopMode kCFRunLoopDefaultMode = (__bridge CFStringRef)@"kCFRunLoopDefaultMode";
const CFRunLoopMode kCFRunLoopCommonModes = (__bridge CFStringRef)@"kCFRunLoopCommonModes";

const CFStringRef kCFBundleInfoDictionaryVersionKey = (__bridge CFStringRef)@"CFBundleInfoDictionaryVersion";
const CFStringRef kCFBundleExecutableKey = (__bridge CFStringRef)@"CFBundleExecutable";
const CFStringRef kCFBundleIdentifierKey = (__bridge CFStringRef)@"CFBundleIdentifier";
const CFStringRef kCFBundleVersionKey = (__bridge CFStringRef)@"CFBundleVersion";
const CFStringRef kCFBundleDevelopmentRegionKey = (__bridge CFStringRef)@"CFBundleDevelopmentRegion";
const CFStringRef kCFBundleNameKey = (__bridge CFStringRef)@"CFBundleName";
const CFStringRef kCFBundleLocalizationsKey = (__bridge CFStringRef)@"CFBundleLocalizations";

static const char common_modes_key;
static NSMutableSet<NSString *> *common_modes_for(NSRunLoop *loop);
BOOL _bn_runloop_mode_is_common(NSRunLoop *loop, NSString *mode) {
    @synchronized(loop) { return [common_modes_for(loop) containsObject:mode]; }
}

static BOOL is_common_mode_name(NSString *mode) {
    return [mode isEqualToString:NSRunLoopCommonModes];
}

static NSString *current_mode_of(NSRunLoop *loop) {
    return loop.currentMode ?: NSDefaultRunLoopMode;
}

/* Must be called while holding @synchronized(loop). */
static NSMutableSet<NSString *> *common_modes_for(NSRunLoop *loop) {
    NSMutableSet<NSString *> *common = objc_getAssociatedObject(loop, &common_modes_key);
    if (!common) {
        common = [NSMutableSet setWithObject:NSDefaultRunLoopMode];
        objc_setAssociatedObject(loop, &common_modes_key, common, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return common;
}

BOOL _bn_runloop_is_common(NSRunLoop *loop, NSString *mode) {
    @synchronized(loop) {
        return [common_modes_for(loop) containsObject:mode];
    }
}

@interface __NSCFRunLoopObserver : NSObject {
  @public
    CFOptionFlags _activities;
    BOOL _repeats, _valid;
    CFIndex _order;
    NSMutableSet<NSString *> *_modes;
    void *_info;
    void (*_release)(const void *);
    void (^_block)(CFRunLoopObserverRef, CFRunLoopActivity);
}
@end
@implementation __NSCFRunLoopObserver
- (void)dealloc {
    if (_release && _info) _release(_info);
}
@end

@interface __NSCFRunLoopTimer : NSObject {
  @public
    CFAbsoluteTime _fireDate;
    CFTimeInterval _interval;
    BOOL _valid;
    BOOL _scheduled;
    BOOL _pending;
    BOOL _fired;
    uint64_t _gen;
    NSMutableSet<NSString *> *_modes;
    CFRunLoopTimerCallBack _callout;
    void *_info;
    void (*_release)(const void *);
    dispatch_source_t _source;
}
- (void)arm;
- (void)disarm;
- (void)deliver;
@end

@interface __NSCFRunLoopSource : NSObject {
  @public
    BOOL _valid;
    BOOL _scheduled;
    _Atomic bool _signaled;
    NSMutableSet<NSString *> *_modes;
    void *_info;
    void (*_release)(const void *);
    void (*_schedule)(void *, CFRunLoopRef, CFRunLoopMode);
    void (*_cancel)(void *, CFRunLoopRef, CFRunLoopMode);
    void (*_perform)(void *);
    uint64_t (*_probe)(void);
    uint64_t _lastProbe;
    NSTimer *_pollTimer;
}
@end

static void stop_source_polling(__NSCFRunLoopSource *source) {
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

static NSMutableArray<__NSCFRunLoopObserver *> *main_observers;
static NSMutableArray<__NSCFRunLoopObserver *> *common_observers;
static NSMutableArray<__NSCFRunLoopTimer *> *main_timers;
static NSMutableArray<__NSCFRunLoopTimer *> *common_timers;
static NSMutableArray<__NSCFRunLoopSource *> *main_sources;
static NSMutableArray<__NSCFRunLoopSource *> *common_sources;

static void deliver_pending_timers(void);
static void deliver_pending_sources(void);
static void dispatch_source_perform(__NSCFRunLoopSource *s);

/* Called by the main NSRunLoop around each turn. */
void _bn_runloop_notify(CFRunLoopActivity activity) {
    NSRunLoop *loop = [NSRunLoop mainRunLoop];
    NSArray<__NSCFRunLoopObserver *> *now;
    @synchronized(loop) {
        now = [main_observers copy];
    }
    for (__NSCFRunLoopObserver *o in now) {
        void (^block)(CFRunLoopObserverRef, CFRunLoopActivity) = nil;
        BOOL fire = NO;
        @synchronized(loop) {
            NSString *mode = current_mode_of(loop);
            if (o->_valid && (o->_activities & activity) && [o->_modes containsObject:mode]) {
                fire = YES;
                block = o->_block;
                if (!o->_repeats) {
                    o->_valid = NO;
                    [o->_modes removeAllObjects];
                    [common_observers removeObjectIdenticalTo:o];
                    [main_observers removeObjectIdenticalTo:o];
                }
            }
        }
        if (fire && block) block((__bridge CFRunLoopObserverRef)o, activity);
    }
    if (activity & kCFRunLoopBeforeTimers) deliver_pending_timers();
    if (activity & kCFRunLoopBeforeSources) deliver_pending_sources();
}

CFRunLoopRef CFRunLoopGetMain(void) { return (__bridge CFRunLoopRef)[NSRunLoop mainRunLoop]; }
CFRunLoopRef CFRunLoopGetCurrent(void) { return (__bridge CFRunLoopRef)[NSRunLoop currentRunLoop]; }

void CFRunLoopAddCommonMode(CFRunLoopRef rl, CFRunLoopMode mode) {
    NSRunLoop *loop = (__bridge NSRunLoop *)rl;
    NSString *name = [(__bridge NSString *)mode copy];
    if (!loop || !name.length || is_common_mode_name(name)) return;
    NSMutableArray<__NSCFRunLoopSource *> *scheduled = nil;
    NSMutableArray<__NSCFRunLoopSource *> *signaled = nil;
    @synchronized(loop) {
        NSMutableSet<NSString *> *common = common_modes_for(loop);
        if ([common containsObject:name]) return;
        [common addObject:name];
        if (loop == [NSRunLoop mainRunLoop]) {
            for (__NSCFRunLoopObserver *o in common_observers)
                if (o->_valid) [o->_modes addObject:name];
            for (__NSCFRunLoopTimer *t in common_timers)
                if (t->_valid) [t->_modes addObject:name];
            for (__NSCFRunLoopSource *s in common_sources) {
                if (!s->_valid) continue;
                BOOL added = ![s->_modes containsObject:name];
                if (added) {
                    [s->_modes addObject:name];
                    if (s->_schedule) {
                        if (!scheduled) scheduled = [NSMutableArray array];
                        [scheduled addObject:s];
                    }
                }
                if (atomic_load(&s->_signaled)) {
                    if (!signaled) signaled = [NSMutableArray array];
                    [signaled addObject:s];
                }
            }
        }
    }
    for (__NSCFRunLoopSource *s in scheduled)
        s->_schedule(s->_info, rl, (__bridge CFRunLoopMode)name);
    for (__NSCFRunLoopSource *s in signaled)
        dispatch_source_perform(s);
}

void CFRunLoopRun(void) {
    while ([[NSRunLoop currentRunLoop] _bn_runMode:NSDefaultRunLoopMode until:[NSDate distantFuture] once:NO] !=
           kCFRunLoopRunStopped) {}
}
CFRunLoopRunResult CFRunLoopRunInMode(CFRunLoopMode mode, CFTimeInterval seconds, Boolean returnAfterSourceHandled) {
    NSString *m = (__bridge NSString *)mode ?: NSDefaultRunLoopMode;
    NSDate *limit = seconds > 0 ? [NSDate dateWithTimeIntervalSinceNow:seconds] : nil;
    return [[NSRunLoop currentRunLoop] _bn_runMode:m until:limit once:returnAfterSourceHandled];
}
void CFRunLoopStop(CFRunLoopRef rl) { [(__bridge NSRunLoop *)rl _bn_stop]; }
void CFRunLoopWakeUp(CFRunLoopRef rl) { [(__bridge NSRunLoop *)rl _bn_wake]; }
Boolean CFRunLoopIsWaiting(CFRunLoopRef rl) {
    return NO;
}
void CFRunLoopPerformBlock(CFRunLoopRef rl, CFTypeRef mode, void (^block)(void)) {
    [(__bridge NSRunLoop *)rl performBlock:block];
}

/* For CoreAudio and CoreMIDI, whose C code calls programs back on a run
 * loop: the main one, in the default mode, unless told otherwise. */
__attribute__((visibility("default"))) void bitten_call_on_loop(CFRunLoopRef loop, CFStringRef mode, void (*call)(void *), void *argument) {
    NSRunLoop *rl = loop ? (__bridge NSRunLoop *)loop : [NSRunLoop mainRunLoop];
    [rl performInModes:@[ (__bridge NSString *)mode ?: NSDefaultRunLoopMode ] block:^{ call(argument); }];
    [rl _bn_wake];
}

CFRunLoopObserverRef CFRunLoopObserverCreate(CFAllocatorRef allocator, CFOptionFlags activities,
                                             Boolean repeats, CFIndex order,
                                             CFRunLoopObserverCallBack callout,
                                             CFRunLoopObserverContext *context) {
    void *info = context ? context->info : NULL;
    if (context && context->retain && info) info = (void *)context->retain(info);
    __NSCFRunLoopObserver *o = [__NSCFRunLoopObserver new];
    o->_activities = activities;
    o->_repeats = repeats;
    o->_order = order;
    o->_valid = YES;
    o->_modes = [NSMutableSet set];
    o->_info = info;
    o->_release = context ? context->release : NULL;
    o->_block = ^(CFRunLoopObserverRef obs, CFRunLoopActivity act) {
        if (callout) callout(obs, act, info);
    };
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
    o->_modes = [NSMutableSet set];
    o->_block = [block copy];
    return (__bridge_retained CFRunLoopObserverRef)o;
}
void CFRunLoopAddObserver(CFRunLoopRef rl, CFRunLoopObserverRef observer, CFRunLoopMode mode) {
    NSRunLoop *loop = [NSRunLoop mainRunLoop];
    if (!observer || !mode || (__bridge NSRunLoop *)rl != loop) return;
    __NSCFRunLoopObserver *o = (__bridge __NSCFRunLoopObserver *)observer;
    NSString *m = [(__bridge NSString *)mode copy];
    if (!m.length) return;
    @synchronized(loop) {
        if (!o->_valid) return;
        if (!o->_modes) o->_modes = [NSMutableSet set];
        if (is_common_mode_name(m)) {
            if (!common_observers) common_observers = [NSMutableArray array];
            if ([common_observers indexOfObjectIdenticalTo:o] == NSNotFound) [common_observers addObject:o];
            [o->_modes unionSet:common_modes_for(loop)];
        } else {
            [o->_modes addObject:m];
        }
        if (!main_observers) main_observers = [NSMutableArray array];
        if ([main_observers indexOfObjectIdenticalTo:o] == NSNotFound) {
            NSUInteger i = 0;
            while (i < main_observers.count && main_observers[i]->_order <= o->_order) i++;
            [main_observers insertObject:o atIndex:i];
        }
    }
}
void CFRunLoopRemoveObserver(CFRunLoopRef rl, CFRunLoopObserverRef observer, CFRunLoopMode mode) {
    NSRunLoop *loop = [NSRunLoop mainRunLoop];
    if (!observer || !mode || (__bridge NSRunLoop *)rl != loop) return;
    __NSCFRunLoopObserver *o = (__bridge __NSCFRunLoopObserver *)observer;
    NSString *m = (__bridge NSString *)mode;
    @synchronized(loop) {
        if (is_common_mode_name(m)) {
            [common_observers removeObjectIdenticalTo:o];
            [o->_modes minusSet:common_modes_for(loop)];
        } else {
            [o->_modes removeObject:m];
        }
        if (!o->_modes.count && [common_observers indexOfObjectIdenticalTo:o] == NSNotFound)
            [main_observers removeObjectIdenticalTo:o];
    }
}
Boolean CFRunLoopContainsObserver(CFRunLoopRef rl, CFRunLoopObserverRef observer, CFRunLoopMode mode) {
    NSRunLoop *loop = [NSRunLoop mainRunLoop];
    if (!observer || !mode || (__bridge NSRunLoop *)rl != loop) return NO;
    __NSCFRunLoopObserver *o = (__bridge __NSCFRunLoopObserver *)observer;
    NSString *m = (__bridge NSString *)mode;
    @synchronized(loop) {
        if (!o->_valid) return NO;
        if (is_common_mode_name(m)) return [common_observers indexOfObjectIdenticalTo:o] != NSNotFound;
        return [o->_modes containsObject:m];
    }
}
void CFRunLoopObserverInvalidate(CFRunLoopObserverRef observer) {
    if (!observer) return;
    NSRunLoop *loop = [NSRunLoop mainRunLoop];
    __NSCFRunLoopObserver *o = (__bridge __NSCFRunLoopObserver *)observer;
    @synchronized(loop) {
        o->_valid = NO;
        [o->_modes removeAllObjects];
        [common_observers removeObjectIdenticalTo:o];
        [main_observers removeObjectIdenticalTo:o];
    }
}
Boolean CFRunLoopObserverIsValid(CFRunLoopObserverRef observer) {
    if (!observer) return NO;
    NSRunLoop *loop = [NSRunLoop mainRunLoop];
    @synchronized(loop) {
        return ((__bridge __NSCFRunLoopObserver *)observer)->_valid;
    }
}

@implementation __NSCFRunLoopTimer
- (void)arm {
    [self disarm];
    if (!_valid || !_scheduled) return;
    if (_interval <= 0 && _fired) return;
    double delta = _fireDate - CFAbsoluteTimeGetCurrent();
    if (delta > 315360000.0) return; /* distantFuture (>10 years): wait until rescheduled */
    if (delta < 0) delta = 0;
    uint64_t gen = ++_gen;
    dispatch_source_t s = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, _bn_dispatch_runloop_queue());
    uint64_t interval_ns = _interval > 0 ? (uint64_t)(_interval * 1e9) : DISPATCH_TIME_FOREVER;
    dispatch_source_set_timer(s, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delta * 1e9)), interval_ns, 0);
    __weak __NSCFRunLoopTimer *weakSelf = self;
    dispatch_source_set_event_handler(s, ^{
        _bn_runloop_note_nonsource();
        __NSCFRunLoopTimer *strong = weakSelf;
        if (!strong) return;
        NSRunLoop *loop = [NSRunLoop mainRunLoop];
        @synchronized(loop) {
            if (!strong->_valid || !strong->_scheduled || strong->_gen != gen) return;
            strong->_pending = YES;
        }
        [strong deliver];
    });
    _source = s;
    dispatch_resume(s);
}
- (void)deliver {
    NSRunLoop *loop = [NSRunLoop mainRunLoop];
    CFRunLoopTimerCallBack cb = NULL;
    void *info = NULL;
    @synchronized(loop) {
        if (!_valid || !_scheduled || ![_modes containsObject:current_mode_of(loop)]) return;
        if (_interval <= 0 && _fired) return;
        CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
        if (!_pending && _fireDate > now) return;
        _pending = NO;
        if (_interval > 0) {
            if (_fireDate <= now) {
                double steps = floor((now - _fireDate) / _interval) + 1.0;
                _fireDate += steps * _interval;
            }
        } else {
            _fired = YES;
            [self disarm];
        }
        cb = _callout;
        info = _info;
    }
    if (cb) cb((__bridge CFRunLoopTimerRef)self, info);
}
- (void)disarm {
    _gen++;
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

static void deliver_pending_timers(void) {
    NSRunLoop *loop = [NSRunLoop mainRunLoop];
    NSArray<__NSCFRunLoopTimer *> *timers;
    @synchronized(loop) {
        timers = [main_timers copy];
    }
    for (__NSCFRunLoopTimer *timer in timers) [timer deliver];
}

CFRunLoopTimerRef CFRunLoopTimerCreate(CFAllocatorRef allocator, CFAbsoluteTime fireDate, CFTimeInterval interval,
                                       CFOptionFlags flags, CFIndex order,
                                       CFRunLoopTimerCallBack callout, CFRunLoopTimerContext *context) {
    __NSCFRunLoopTimer *t = [__NSCFRunLoopTimer new];
    t->_fireDate = fireDate;
    t->_interval = interval;
    t->_valid = YES;
    t->_modes = [NSMutableSet set];
    t->_callout = callout;
    if (context) {
        t->_info = context->info;
        if (context->retain && t->_info) t->_info = (void *)context->retain(t->_info);
        t->_release = context->release;
    }
    return (__bridge_retained CFRunLoopTimerRef)t;
}
static void call_timer_block(CFRunLoopTimerRef timer, void *info) {
    ((__bridge void (^)(CFRunLoopTimerRef))info)(timer);
}
CFRunLoopTimerRef CFRunLoopTimerCreateWithHandler(CFAllocatorRef allocator, CFAbsoluteTime fireDate, CFTimeInterval interval,
                                                  CFOptionFlags flags, CFIndex order, void (^block)(CFRunLoopTimerRef)) {
    if (!block) return NULL;
    void *handler = (__bridge_retained void *)[block copy];
    CFRunLoopTimerContext context = {.info = handler, .release = CFRelease};
    return CFRunLoopTimerCreate(allocator, fireDate, interval, flags, order, call_timer_block, &context);
}
CFAbsoluteTime CFRunLoopTimerGetNextFireDate(CFRunLoopTimerRef timer) {
    if (!timer) return 0;
    NSRunLoop *loop = [NSRunLoop mainRunLoop];
    @synchronized(loop) {
        return ((__bridge __NSCFRunLoopTimer *)timer)->_fireDate;
    }
}
void CFRunLoopTimerSetNextFireDate(CFRunLoopTimerRef timer, CFAbsoluteTime fireDate) {
    if (!timer) return;
    NSRunLoop *loop = [NSRunLoop mainRunLoop];
    __NSCFRunLoopTimer *t = (__bridge __NSCFRunLoopTimer *)timer;
    @synchronized(loop) {
        t->_fireDate = fireDate;
        t->_pending = NO;
        t->_fired = NO;
        if (t->_valid && t->_scheduled) [t arm];
    }
}
CFTimeInterval CFRunLoopTimerGetInterval(CFRunLoopTimerRef timer) {
    return timer ? ((__bridge __NSCFRunLoopTimer *)timer)->_interval : 0;
}
void CFRunLoopTimerInvalidate(CFRunLoopTimerRef timer) {
    if (!timer) return;
    NSRunLoop *loop = [NSRunLoop mainRunLoop];
    __NSCFRunLoopTimer *t = (__bridge __NSCFRunLoopTimer *)timer;
    @synchronized(loop) {
        t->_valid = NO;
        t->_scheduled = NO;
        t->_pending = NO;
        [t->_modes removeAllObjects];
        [t disarm];
        [common_timers removeObjectIdenticalTo:t];
        [main_timers removeObjectIdenticalTo:t];
    }
}
Boolean CFRunLoopTimerIsValid(CFRunLoopTimerRef timer) {
    if (!timer) return NO;
    NSRunLoop *loop = [NSRunLoop mainRunLoop];
    @synchronized(loop) {
        return ((__bridge __NSCFRunLoopTimer *)timer)->_valid;
    }
}
void CFRunLoopAddTimer(CFRunLoopRef rl, CFRunLoopTimerRef timer, CFRunLoopMode mode) {
    NSRunLoop *loop = [NSRunLoop mainRunLoop];
    if (!timer || !mode || (__bridge NSRunLoop *)rl != loop) return;
    __NSCFRunLoopTimer *t = (__bridge __NSCFRunLoopTimer *)timer;
    NSString *m = [(__bridge NSString *)mode copy];
    if (!m.length) return;
    @synchronized(loop) {
        if (!t->_valid) return;
        if (!t->_modes) t->_modes = [NSMutableSet set];
        if (is_common_mode_name(m)) {
            if (!common_timers) common_timers = [NSMutableArray array];
            if ([common_timers indexOfObjectIdenticalTo:t] == NSNotFound) [common_timers addObject:t];
            [t->_modes unionSet:common_modes_for(loop)];
        } else {
            [t->_modes addObject:m];
        }
        if (!main_timers) main_timers = [NSMutableArray array];
        if ([main_timers indexOfObjectIdenticalTo:t] == NSNotFound) [main_timers addObject:t];
        if (!t->_scheduled) {
            t->_scheduled = YES;
            [t arm];
        }
    }
}
void CFRunLoopRemoveTimer(CFRunLoopRef rl, CFRunLoopTimerRef timer, CFRunLoopMode mode) {
    NSRunLoop *loop = [NSRunLoop mainRunLoop];
    if (!timer || !mode || (__bridge NSRunLoop *)rl != loop) return;
    __NSCFRunLoopTimer *t = (__bridge __NSCFRunLoopTimer *)timer;
    NSString *m = (__bridge NSString *)mode;
    @synchronized(loop) {
        if (is_common_mode_name(m)) {
            [common_timers removeObjectIdenticalTo:t];
            [t->_modes minusSet:common_modes_for(loop)];
        } else {
            [t->_modes removeObject:m];
        }
        if (!t->_modes.count && [common_timers indexOfObjectIdenticalTo:t] == NSNotFound) {
            t->_scheduled = NO;
            t->_pending = NO;
            [t disarm];
            [main_timers removeObjectIdenticalTo:t];
        }
    }
}
Boolean CFRunLoopContainsTimer(CFRunLoopRef rl, CFRunLoopTimerRef timer, CFRunLoopMode mode) {
    NSRunLoop *loop = [NSRunLoop mainRunLoop];
    if (!timer || !mode || (__bridge NSRunLoop *)rl != loop) return NO;
    __NSCFRunLoopTimer *t = (__bridge __NSCFRunLoopTimer *)timer;
    NSString *m = (__bridge NSString *)mode;
    @synchronized(loop) {
        if (!t->_valid) return NO;
        if (is_common_mode_name(m)) return [common_timers indexOfObjectIdenticalTo:t] != NSNotFound;
        return [t->_modes containsObject:m];
    }
}

static void source_perform(__NSCFRunLoopSource *s) {
    if (!s) return;
    NSRunLoop *loop = [NSRunLoop mainRunLoop];
    void (*fn)(void *) = NULL;
    void *info = NULL;
    @synchronized(loop) {
        if (!s->_valid || !s->_scheduled || ![s->_modes containsObject:current_mode_of(loop)]) return;
        if (!atomic_exchange(&s->_signaled, false)) return;
        fn = s->_perform;
        info = s->_info;
        _bn_runloop_sources++;
    }
    if (fn) fn(info);
}

static void deliver_pending_sources(void) {
    NSRunLoop *loop = [NSRunLoop mainRunLoop];
    NSArray<__NSCFRunLoopSource *> *sources;
    @synchronized(loop) {
        sources = [main_sources copy];
    }
    for (__NSCFRunLoopSource *source in sources) source_perform(source);
}

static void dispatch_source_perform(__NSCFRunLoopSource *s) {
    dispatch_async(_bn_dispatch_runloop_queue(), ^{
        _bn_runloop_note_nonsource(); /* source_perform counts what it performs */
        source_perform(s);
    });
}

CFRunLoopSourceRef CFRunLoopSourceCreate(CFAllocatorRef allocator, CFIndex order, CFRunLoopSourceContext *context) {
    __NSCFRunLoopSource *s = [__NSCFRunLoopSource new];
    s->_valid = YES;
    s->_modes = [NSMutableSet set];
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

/* Must be called while holding @synchronized(loop). */
static void start_source_polling(__NSCFRunLoopSource *source, NSRunLoop *loop) {
    if (!source->_probe || source->_pollTimer) return;
    source->_lastProbe = source->_probe();
    __weak __NSCFRunLoopSource *weakSource = source;
    source->_pollTimer = [NSTimer timerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *timer) {
        __NSCFRunLoopSource *s = weakSource;
        if (!s) {
            [timer invalidate];
            return;
        }
        uint64_t current = s->_probe();
        if (current == s->_lastProbe) return;
        s->_lastProbe = current;
        CFRunLoopSourceSignal((__bridge CFRunLoopSourceRef)s);
    }];
    [loop addTimer:source->_pollTimer forMode:NSRunLoopCommonModes];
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
    NSRunLoop *loop = [NSRunLoop mainRunLoop];
    __NSCFRunLoopSource *s = (__bridge __NSCFRunLoopSource *)source;
    BOOL shouldDispatch = NO;
    @synchronized(loop) {
        if (!s->_valid) return;
        atomic_store(&s->_signaled, true);
        shouldDispatch = s->_scheduled;
    }
    if (shouldDispatch) dispatch_source_perform(s);
}
void CFRunLoopSourceInvalidate(CFRunLoopSourceRef source) {
    if (!source) return;
    NSRunLoop *loop = [NSRunLoop mainRunLoop];
    __NSCFRunLoopSource *s = (__bridge __NSCFRunLoopSource *)source;
    NSArray<NSString *> *cancelled = nil;
    void (*cancel_fn)(void *, CFRunLoopRef, CFRunLoopMode) = NULL;
    void *info = NULL;
    @synchronized(loop) {
        if (!s->_valid) return;
        s->_valid = NO;
        s->_scheduled = NO;
        atomic_store(&s->_signaled, false);
        stop_source_polling(s);
        if (s->_cancel && s->_modes.count) {
            cancelled = s->_modes.allObjects;
            cancel_fn = s->_cancel;
            info = s->_info;
        }
        [s->_modes removeAllObjects];
        [common_sources removeObjectIdenticalTo:s];
        [main_sources removeObjectIdenticalTo:s];
    }
    CFRunLoopRef rl = (__bridge CFRunLoopRef)loop;
    for (NSString *m in cancelled) cancel_fn(info, rl, (__bridge CFRunLoopMode)m);
    release_source_info(s);
}
Boolean CFRunLoopSourceIsValid(CFRunLoopSourceRef source) {
    if (!source) return NO;
    NSRunLoop *loop = [NSRunLoop mainRunLoop];
    @synchronized(loop) {
        return ((__bridge __NSCFRunLoopSource *)source)->_valid;
    }
}
void CFRunLoopAddSource(CFRunLoopRef rl, CFRunLoopSourceRef source, CFRunLoopMode mode) {
    NSRunLoop *loop = [NSRunLoop mainRunLoop];
    if (!source || !mode || (__bridge NSRunLoop *)rl != loop) return;
    __NSCFRunLoopSource *s = (__bridge __NSCFRunLoopSource *)source;
    NSString *m = [(__bridge NSString *)mode copy];
    if (!m.length) return;
    NSMutableArray<NSString *> *added = nil;
    void (*schedule_fn)(void *, CFRunLoopRef, CFRunLoopMode) = NULL;
    void *info = NULL;
    BOOL signaled = NO;
    @synchronized(loop) {
        if (!s->_valid) return;
        if (!s->_modes) s->_modes = [NSMutableSet set];
        if (is_common_mode_name(m)) {
            if (!common_sources) common_sources = [NSMutableArray array];
            if ([common_sources indexOfObjectIdenticalTo:s] == NSNotFound) [common_sources addObject:s];
            for (NSString *cm in common_modes_for(loop)) {
                if (![s->_modes containsObject:cm]) {
                    [s->_modes addObject:cm];
                    if (s->_schedule) {
                        if (!added) added = [NSMutableArray array];
                        [added addObject:cm];
                    }
                }
            }
        } else if (![s->_modes containsObject:m]) {
            [s->_modes addObject:m];
            if (s->_schedule) added = [NSMutableArray arrayWithObject:m];
        }
        if (!main_sources) main_sources = [NSMutableArray array];
        if ([main_sources indexOfObjectIdenticalTo:s] == NSNotFound) [main_sources addObject:s];
        s->_scheduled = YES;
        start_source_polling(s, loop);
        schedule_fn = s->_schedule;
        info = s->_info;
        signaled = atomic_load(&s->_signaled);
    }
    for (NSString *am in added) schedule_fn(info, rl, (__bridge CFRunLoopMode)am);
    if (signaled) dispatch_source_perform(s);
}
void CFRunLoopRemoveSource(CFRunLoopRef rl, CFRunLoopSourceRef source, CFRunLoopMode mode) {
    NSRunLoop *loop = [NSRunLoop mainRunLoop];
    if (!source || !mode || (__bridge NSRunLoop *)rl != loop) return;
    __NSCFRunLoopSource *s = (__bridge __NSCFRunLoopSource *)source;
    NSString *m = (__bridge NSString *)mode;
    NSMutableArray<NSString *> *removed = nil;
    void (*cancel_fn)(void *, CFRunLoopRef, CFRunLoopMode) = NULL;
    void *info = NULL;
    @synchronized(loop) {
        if (is_common_mode_name(m)) {
            [common_sources removeObjectIdenticalTo:s];
            for (NSString *cm in common_modes_for(loop)) {
                if ([s->_modes containsObject:cm]) {
                    [s->_modes removeObject:cm];
                    if (s->_cancel) {
                        if (!removed) removed = [NSMutableArray array];
                        [removed addObject:cm];
                    }
                }
            }
        } else if ([s->_modes containsObject:m]) {
            [s->_modes removeObject:m];
            if (s->_cancel) removed = [NSMutableArray arrayWithObject:m];
        }
        if (!s->_modes.count && [common_sources indexOfObjectIdenticalTo:s] == NSNotFound) {
            s->_scheduled = NO;
            stop_source_polling(s);
            [main_sources removeObjectIdenticalTo:s];
        }
        cancel_fn = s->_cancel;
        info = s->_info;
    }
    for (NSString *rm in removed) cancel_fn(info, rl, (__bridge CFRunLoopMode)rm);
}
Boolean CFRunLoopContainsSource(CFRunLoopRef rl, CFRunLoopSourceRef source, CFRunLoopMode mode) {
    NSRunLoop *loop = [NSRunLoop mainRunLoop];
    if (!source || !mode || (__bridge NSRunLoop *)rl != loop) return NO;
    __NSCFRunLoopSource *s = (__bridge __NSCFRunLoopSource *)source;
    NSString *m = (__bridge NSString *)mode;
    @synchronized(loop) {
        if (!s->_valid) return NO;
        if (is_common_mode_name(m)) return [common_sources indexOfObjectIdenticalTo:s] != NSNotFound;
        return [s->_modes containsObject:m];
    }
}
