/* CFRunLoop is NSRunLoop: a queue its thread drains, which tells observers
 * when it is about to wait and when it has woken. Each loop has its own
 * observers, timers and sources; one lock guards all of them. An observer or
 * a timer belongs to one loop at a time, a source to any number. Also the CF constants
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
const CFStringRef _kCFBundleNumericVersionKey = (__bridge CFStringRef)@"CFBundleNumericVersion";
const CFStringRef kCFBundleDevelopmentRegionKey = (__bridge CFStringRef)@"CFBundleDevelopmentRegion";
const CFStringRef kCFBundleNameKey = (__bridge CFStringRef)@"CFBundleName";
const CFStringRef kCFBundleLocalizationsKey = (__bridge CFStringRef)@"CFBundleLocalizations";

static id loops_lock(void) { return [NSRunLoop class]; }
static const char common_modes_key;
static NSMutableSet<NSString *> *common_modes_for(NSRunLoop *loop);
BOOL _bn_runloop_is_common(NSRunLoop *loop, NSString *mode) {
    @synchronized(loops_lock()) { return [common_modes_for(loop) containsObject:mode]; }
}

static BOOL is_common_mode_name(NSString *mode) {
    return [mode isEqualToString:NSRunLoopCommonModes];
}

static NSString *current_mode_of(NSRunLoop *loop) {
    return loop.currentMode ?: NSDefaultRunLoopMode;
}

/* Must be called while holding loops_lock(). */
static NSMutableSet<NSString *> *common_modes_for(NSRunLoop *loop) {
    NSMutableSet<NSString *> *common = objc_getAssociatedObject(loop, &common_modes_key);
    if (!common) {
        common = [NSMutableSet setWithObject:NSDefaultRunLoopMode];
        objc_setAssociatedObject(loop, &common_modes_key, common, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return common;
}

@interface __NSCFRunLoopObserver : NSObject {
  @public
    CFOptionFlags _activities;
    BOOL _repeats, _valid;
    CFIndex _order;
    NSMutableSet<NSString *> *_modes;
    CFRunLoopObserverContext _context;
    void *_info;
    void (*_release)(const void *);
    void (^_block)(CFRunLoopObserverRef, CFRunLoopActivity);
    __weak NSRunLoop *_loop;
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
    CFTimeInterval _interval, _tolerance;
    BOOL _valid;
    BOOL _scheduled;
    BOOL _pending;
    BOOL _fired;
    uint64_t _gen;
    NSMutableSet<NSString *> *_modes;
    CFRunLoopTimerCallBack _callout;
    CFIndex _order;
    CFRunLoopTimerContext _context;
    void *_info;
    void (*_release)(const void *);
    dispatch_source_t _source;
    __weak NSRunLoop *_loop;
}
- (void)arm;
- (void)disarm;
- (void)deliver;
@end

@interface __NSCFRunLoopSource : NSObject {
  @public
    BOOL _valid;
    _Atomic bool _signaled;
    NSMapTable<NSRunLoop *, NSMutableSet<NSString *> *> *_modes; /* the loops it is in, each with the modes */
    CFIndex _order;
    CFRunLoopSourceContext _context;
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


@implementation BNLoopItems
- (instancetype)init {
    if ((self = [super init])) {
        _observers = [NSMutableArray array];
        _commonObservers = [NSMutableArray array];
        _timers = [NSMutableArray array];
        _commonTimers = [NSMutableArray array];
        _sources = [NSMutableArray array];
        _commonSources = [NSMutableArray array];
    }
    return self;
}
@end

static void deliver_pending_timers(NSRunLoop *loop);
static void deliver_pending_sources(NSRunLoop *loop);
static void dispatch_source_perform(__NSCFRunLoopSource *s, NSRunLoop *loop);

/* Called by a run loop around each turn. */
void _bn_runloop_notify(NSRunLoop *loop, CFRunLoopActivity activity) {
    BNLoopItems *items = [loop _bn_items];
    NSArray<__NSCFRunLoopObserver *> *now;
    @synchronized(loops_lock()) {
        now = items->_observers.count ? [items->_observers copy] : nil;
    }
    for (__NSCFRunLoopObserver *o in now) {
        void (^block)(CFRunLoopObserverRef, CFRunLoopActivity) = nil;
        BOOL fire = NO;
        @synchronized(loops_lock()) {
            NSString *mode = current_mode_of(loop);
            if (o->_valid && (o->_activities & activity) && [o->_modes containsObject:mode]) {
                fire = YES;
                block = o->_block;
                if (!o->_repeats) {
                    o->_valid = NO;
                    [o->_modes removeAllObjects];
                    [items->_commonObservers removeObjectIdenticalTo:o];
                    [items->_observers removeObjectIdenticalTo:o];
                }
            }
        }
        if (fire && block) block((__bridge CFRunLoopObserverRef)o, activity);
    }
    if (activity & kCFRunLoopBeforeTimers) deliver_pending_timers(loop);
    if (activity & kCFRunLoopBeforeSources) deliver_pending_sources(loop);
}

CFRunLoopRef CFRunLoopGetMain(void) { return (__bridge CFRunLoopRef)[NSRunLoop mainRunLoop]; }
CFRunLoopRef CFRunLoopGetCurrent(void) { return (__bridge CFRunLoopRef)[NSRunLoop currentRunLoop]; }

void CFRunLoopAddCommonMode(CFRunLoopRef rl, CFRunLoopMode mode) {
    NSRunLoop *loop = (__bridge NSRunLoop *)rl;
    NSString *name = [(__bridge NSString *)mode copy];
    if (!loop || !name.length || is_common_mode_name(name)) return;
    NSMutableArray<__NSCFRunLoopSource *> *scheduled = nil;
    NSMutableArray<__NSCFRunLoopSource *> *signaled = nil;
    @synchronized(loops_lock()) {
        NSMutableSet<NSString *> *common = common_modes_for(loop);
        if ([common containsObject:name]) return;
        [common addObject:name];
        BNLoopItems *items = [loop _bn_items];
        {
            for (__NSCFRunLoopObserver *o in items->_commonObservers)
                if (o->_valid) [o->_modes addObject:name];
            for (__NSCFRunLoopTimer *t in items->_commonTimers)
                if (t->_valid) [t->_modes addObject:name];
            for (__NSCFRunLoopSource *s in items->_commonSources) {
                if (!s->_valid) continue;
                NSMutableSet<NSString *> *modes = [s->_modes objectForKey:loop];
                if (modes && ![modes containsObject:name]) {
                    [modes addObject:name];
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
        dispatch_source_perform(s, loop);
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
    if (context) o->_context = *context;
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
    NSRunLoop *loop = (__bridge NSRunLoop *)rl;
    if (!loop || !observer || !mode) return;
    BNLoopItems *items = [loop _bn_items];
    __NSCFRunLoopObserver *o = (__bridge __NSCFRunLoopObserver *)observer;
    NSString *m = [(__bridge NSString *)mode copy];
    if (!m.length) return;
    @synchronized(loops_lock()) {
        if (!o->_valid || (o->_loop && o->_loop != loop)) return;
        o->_loop = loop;
        if (!o->_modes) o->_modes = [NSMutableSet set];
        if (is_common_mode_name(m)) {
                if ([items->_commonObservers indexOfObjectIdenticalTo:o] == NSNotFound) [items->_commonObservers addObject:o];
            [o->_modes unionSet:common_modes_for(loop)];
        } else {
            [o->_modes addObject:m];
        }
        if ([items->_observers indexOfObjectIdenticalTo:o] == NSNotFound) {
            NSUInteger i = 0;
            while (i < items->_observers.count && items->_observers[i]->_order <= o->_order) i++;
            [items->_observers insertObject:o atIndex:i];
        }
    }
}
void CFRunLoopRemoveObserver(CFRunLoopRef rl, CFRunLoopObserverRef observer, CFRunLoopMode mode) {
    NSRunLoop *loop = (__bridge NSRunLoop *)rl;
    if (!loop || !observer || !mode) return;
    BNLoopItems *items = [loop _bn_items];
    __NSCFRunLoopObserver *o = (__bridge __NSCFRunLoopObserver *)observer;
    NSString *m = (__bridge NSString *)mode;
    @synchronized(loops_lock()) {
        if (o->_loop != loop) return;
        if (is_common_mode_name(m)) {
            [items->_commonObservers removeObjectIdenticalTo:o];
            [o->_modes minusSet:common_modes_for(loop)];
        } else {
            [o->_modes removeObject:m];
        }
        if (!o->_modes.count && [items->_commonObservers indexOfObjectIdenticalTo:o] == NSNotFound)
        {
            [items->_observers removeObjectIdenticalTo:o];
            o->_loop = nil;
        }
    }
}
Boolean CFRunLoopContainsObserver(CFRunLoopRef rl, CFRunLoopObserverRef observer, CFRunLoopMode mode) {
    NSRunLoop *loop = (__bridge NSRunLoop *)rl;
    if (!loop || !observer || !mode) return NO;
    BNLoopItems *items = [loop _bn_items];
    __NSCFRunLoopObserver *o = (__bridge __NSCFRunLoopObserver *)observer;
    NSString *m = (__bridge NSString *)mode;
    @synchronized(loops_lock()) {
        if (!o->_valid || o->_loop != loop) return NO;
        if (is_common_mode_name(m)) return [items->_commonObservers indexOfObjectIdenticalTo:o] != NSNotFound;
        return [o->_modes containsObject:m];
    }
}
CFRunLoopMode CFRunLoopCopyCurrentMode(CFRunLoopRef rl) {
    NSString *mode = ((__bridge NSRunLoop *)rl).currentMode;
    return mode ? (__bridge_retained CFRunLoopMode)mode : NULL;
}
void CFRunLoopObserverInvalidate(CFRunLoopObserverRef observer) {
    if (!observer) return;
    __NSCFRunLoopObserver *o = (__bridge __NSCFRunLoopObserver *)observer;
    @synchronized(loops_lock()) {
        BNLoopItems *items = [o->_loop _bn_items];
        o->_valid = NO;
        [o->_modes removeAllObjects];
        if (items) {
            [items->_commonObservers removeObjectIdenticalTo:o];
            [items->_observers removeObjectIdenticalTo:o];
        }
    }
}
Boolean CFRunLoopObserverIsValid(CFRunLoopObserverRef observer) {
    if (!observer) return NO;
    @synchronized(loops_lock()) {
        return ((__bridge __NSCFRunLoopObserver *)observer)->_valid;
    }
}

@implementation __NSCFRunLoopTimer
- (void)arm {
    [self disarm];
    NSRunLoop *loop = _loop;
    if (!_valid || !_scheduled || !loop) return;
    if (_interval <= 0 && _fired) return;
    double delta = _fireDate - CFAbsoluteTimeGetCurrent();
    if (delta > 315360000.0) return; /* distantFuture (>10 years): wait until rescheduled */
    if (delta < 0) delta = 0;
    uint64_t gen = ++_gen;
    dispatch_source_t s = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, [loop _bn_queue]);
    uint64_t interval_ns = _interval > 0 ? (uint64_t)(_interval * 1e9) : DISPATCH_TIME_FOREVER;
    dispatch_source_set_timer(s, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delta * 1e9)), interval_ns, 0);
    __weak __NSCFRunLoopTimer *weakSelf = self;
    dispatch_source_set_event_handler(s, ^{
        _bn_runloop_note_nonsource();
        __NSCFRunLoopTimer *strong = weakSelf;
        if (!strong) return;
        @synchronized(loops_lock()) {
            if (!strong->_valid || !strong->_scheduled || strong->_gen != gen) return;
            strong->_pending = YES;
        }
        [strong deliver];
    });
    _source = s;
    dispatch_resume(s);
}
- (void)deliver {
    CFRunLoopTimerCallBack cb = NULL;
    void *info = NULL;
    @synchronized(loops_lock()) {
        NSRunLoop *loop = _loop;
        if (!_valid || !_scheduled || !loop || ![_modes containsObject:current_mode_of(loop)]) return;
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

static void deliver_pending_timers(NSRunLoop *loop) {
    BNLoopItems *items = [loop _bn_items];
    NSArray<__NSCFRunLoopTimer *> *timers;
    @synchronized(loops_lock()) {
        timers = [items->_timers copy];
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
    t->_order = order;
    t->_modes = [NSMutableSet set];
    t->_callout = callout;
    if (context) {
        t->_context = *context;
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
    @synchronized(loops_lock()) {
        return ((__bridge __NSCFRunLoopTimer *)timer)->_fireDate;
    }
}
void CFRunLoopTimerSetNextFireDate(CFRunLoopTimerRef timer, CFAbsoluteTime fireDate) {
    if (!timer) return;
    __NSCFRunLoopTimer *t = (__bridge __NSCFRunLoopTimer *)timer;
    @synchronized(loops_lock()) {
        t->_fireDate = fireDate;
        t->_pending = NO;
        t->_fired = NO;
        if (t->_valid && t->_scheduled) [t arm];
    }
}
CFTimeInterval CFRunLoopTimerGetInterval(CFRunLoopTimerRef timer) {
    return timer ? ((__bridge __NSCFRunLoopTimer *)timer)->_interval : 0;
}
/* How late a timer may be. None is made late on purpose, so it is only kept. */
CFTimeInterval CFRunLoopTimerGetTolerance(CFRunLoopTimerRef timer) {
    return timer ? ((__bridge __NSCFRunLoopTimer *)timer)->_tolerance : 0;
}
void CFRunLoopTimerSetTolerance(CFRunLoopTimerRef timer, CFTimeInterval tolerance) {
    if (timer) ((__bridge __NSCFRunLoopTimer *)timer)->_tolerance = tolerance > 0 ? tolerance : 0;
}
void CFRunLoopTimerInvalidate(CFRunLoopTimerRef timer) {
    if (!timer) return;
    __NSCFRunLoopTimer *t = (__bridge __NSCFRunLoopTimer *)timer;
    @synchronized(loops_lock()) {
        BNLoopItems *items = [t->_loop _bn_items];
        t->_valid = NO;
        t->_scheduled = NO;
        t->_pending = NO;
        [t->_modes removeAllObjects];
        [t disarm];
        if (items) {
            [items->_commonTimers removeObjectIdenticalTo:t];
            [items->_timers removeObjectIdenticalTo:t];
        }
    }
}
Boolean CFRunLoopTimerIsValid(CFRunLoopTimerRef timer) {
    if (!timer) return NO;
    @synchronized(loops_lock()) {
        return ((__bridge __NSCFRunLoopTimer *)timer)->_valid;
    }
}
void CFRunLoopAddTimer(CFRunLoopRef rl, CFRunLoopTimerRef timer, CFRunLoopMode mode) {
    NSRunLoop *loop = (__bridge NSRunLoop *)rl;
    if (!loop || !timer || !mode) return;
    BNLoopItems *items = [loop _bn_items];
    __NSCFRunLoopTimer *t = (__bridge __NSCFRunLoopTimer *)timer;
    NSString *m = [(__bridge NSString *)mode copy];
    if (!m.length) return;
    @synchronized(loops_lock()) {
        if (!t->_valid || (t->_loop && t->_loop != loop)) return;
        t->_loop = loop;
        if (!t->_modes) t->_modes = [NSMutableSet set];
        if (is_common_mode_name(m)) {
                if ([items->_commonTimers indexOfObjectIdenticalTo:t] == NSNotFound) [items->_commonTimers addObject:t];
            [t->_modes unionSet:common_modes_for(loop)];
        } else {
            [t->_modes addObject:m];
        }
        if ([items->_timers indexOfObjectIdenticalTo:t] == NSNotFound) [items->_timers addObject:t];
        if (!t->_scheduled) {
            t->_scheduled = YES;
            [t arm];
        }
    }
}
void CFRunLoopRemoveTimer(CFRunLoopRef rl, CFRunLoopTimerRef timer, CFRunLoopMode mode) {
    NSRunLoop *loop = (__bridge NSRunLoop *)rl;
    if (!loop || !timer || !mode) return;
    BNLoopItems *items = [loop _bn_items];
    __NSCFRunLoopTimer *t = (__bridge __NSCFRunLoopTimer *)timer;
    NSString *m = (__bridge NSString *)mode;
    @synchronized(loops_lock()) {
        if (t->_loop != loop) return;
        if (is_common_mode_name(m)) {
            [items->_commonTimers removeObjectIdenticalTo:t];
            [t->_modes minusSet:common_modes_for(loop)];
        } else {
            [t->_modes removeObject:m];
        }
        if (!t->_modes.count && [items->_commonTimers indexOfObjectIdenticalTo:t] == NSNotFound) {
            t->_scheduled = NO;
            t->_pending = NO;
            [t disarm];
            [items->_timers removeObjectIdenticalTo:t];
            t->_loop = nil;
        }
    }
}
Boolean CFRunLoopContainsTimer(CFRunLoopRef rl, CFRunLoopTimerRef timer, CFRunLoopMode mode) {
    NSRunLoop *loop = (__bridge NSRunLoop *)rl;
    if (!loop || !timer || !mode) return NO;
    BNLoopItems *items = [loop _bn_items];
    __NSCFRunLoopTimer *t = (__bridge __NSCFRunLoopTimer *)timer;
    NSString *m = (__bridge NSString *)mode;
    @synchronized(loops_lock()) {
        if (!t->_valid || t->_loop != loop) return NO;
        if (is_common_mode_name(m)) return [items->_commonTimers indexOfObjectIdenticalTo:t] != NSNotFound;
        return [t->_modes containsObject:m];
    }
}

static void source_perform(__NSCFRunLoopSource *s, NSRunLoop *loop) {
    void (*fn)(void *) = NULL;
    void *info = NULL;
    @synchronized(loops_lock()) {
        if (!s->_valid || ![[s->_modes objectForKey:loop] containsObject:current_mode_of(loop)]) return;
        if (!atomic_exchange(&s->_signaled, false)) return;
        fn = s->_perform;
        info = s->_info;
        [loop _bn_noteSource];
    }
    if (fn) fn(info);
}

static void deliver_pending_sources(NSRunLoop *loop) {
    BNLoopItems *items = [loop _bn_items];
    NSArray<__NSCFRunLoopSource *> *sources;
    @synchronized(loops_lock()) {
        sources = items->_sources.count ? [items->_sources copy] : nil;
    }
    for (__NSCFRunLoopSource *source in sources) source_perform(source, loop);
}

static void dispatch_source_perform(__NSCFRunLoopSource *s, NSRunLoop *loop) {
    __weak NSRunLoop *weakLoop = loop; /* the loop's own queue must not keep it */
    dispatch_async([loop _bn_queue], ^{
        _bn_runloop_note_nonsource(); /* source_perform counts what it performs */
        NSRunLoop *home = weakLoop;
        if (home) source_perform(s, home);
    });
}

CFRunLoopSourceRef CFRunLoopSourceCreate(CFAllocatorRef allocator, CFIndex order, CFRunLoopSourceContext *context) {
    __NSCFRunLoopSource *s = [__NSCFRunLoopSource new];
    s->_valid = YES;
    s->_order = order;
    s->_modes = [NSMapTable weakToStrongObjectsMapTable];
    if (context) {
        s->_context = *context;
        s->_info = context->info;
        if (context->retain && s->_info) s->_info = (void *)context->retain(s->_info);
        s->_release = context->release;
        s->_schedule = context->schedule;
        s->_cancel = context->cancel;
        s->_perform = context->perform;
    }
    return (__bridge_retained CFRunLoopSourceRef)s;
}

/* Must be called while holding loops_lock(). */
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
    __NSCFRunLoopSource *s = (__bridge __NSCFRunLoopSource *)source;
    NSArray<NSRunLoop *> *loops;
    @synchronized(loops_lock()) {
        if (!s->_valid) return;
        atomic_store(&s->_signaled, true);
        loops = s->_modes.keyEnumerator.allObjects;
    }
    for (NSRunLoop *loop in loops) dispatch_source_perform(s, loop); /* the first to turn performs it */
}
void CFRunLoopSourceInvalidate(CFRunLoopSourceRef source) {
    if (!source) return;
    __NSCFRunLoopSource *s = (__bridge __NSCFRunLoopSource *)source;
    NSMapTable<NSRunLoop *, NSMutableSet<NSString *> *> *left;
    @synchronized(loops_lock()) {
        if (!s->_valid) return;
        s->_valid = NO;
        atomic_store(&s->_signaled, false);
        stop_source_polling(s);
        left = s->_modes;
        s->_modes = nil;
        for (NSRunLoop *loop in left) {
            BNLoopItems *items = [loop _bn_items];
            [items->_commonSources removeObjectIdenticalTo:s];
            [items->_sources removeObjectIdenticalTo:s];
        }
    }
    if (s->_cancel)
        for (NSRunLoop *loop in left)
            for (NSString *m in [left objectForKey:loop])
                s->_cancel(s->_info, (__bridge CFRunLoopRef)loop, (__bridge CFRunLoopMode)m);
    release_source_info(s);
}
Boolean CFRunLoopSourceIsValid(CFRunLoopSourceRef source) {
    if (!source) return NO;
    @synchronized(loops_lock()) {
        return ((__bridge __NSCFRunLoopSource *)source)->_valid;
    }
}
void CFRunLoopAddSource(CFRunLoopRef rl, CFRunLoopSourceRef source, CFRunLoopMode mode) {
    NSRunLoop *loop = (__bridge NSRunLoop *)rl;
    if (!loop || !source || !mode) return;
    __NSCFRunLoopSource *s = (__bridge __NSCFRunLoopSource *)source;
    NSString *m = [(__bridge NSString *)mode copy];
    if (!m.length) return;
    NSMutableSet<NSString *> *added;
    BOOL signaled = NO;
    @synchronized(loops_lock()) {
        if (!s->_valid) return;
        BNLoopItems *items = [loop _bn_items];
        NSMutableSet<NSString *> *modes = [s->_modes objectForKey:loop];
        if (!modes) {
            modes = [NSMutableSet set];
            [s->_modes setObject:modes forKey:loop];
            [items->_sources addObject:s];
        }
        if (is_common_mode_name(m)) {
            if ([items->_commonSources indexOfObjectIdenticalTo:s] == NSNotFound) [items->_commonSources addObject:s];
            added = [common_modes_for(loop) mutableCopy];
        } else {
            added = [NSMutableSet setWithObject:m];
        }
        [added minusSet:modes];
        [modes unionSet:added];
        start_source_polling(s, loop);
        signaled = atomic_load(&s->_signaled);
    }
    if (s->_schedule)
        for (NSString *am in added) s->_schedule(s->_info, rl, (__bridge CFRunLoopMode)am);
    if (signaled) dispatch_source_perform(s, loop);
}
void CFRunLoopRemoveSource(CFRunLoopRef rl, CFRunLoopSourceRef source, CFRunLoopMode mode) {
    NSRunLoop *loop = (__bridge NSRunLoop *)rl;
    if (!loop || !source || !mode) return;
    __NSCFRunLoopSource *s = (__bridge __NSCFRunLoopSource *)source;
    NSString *m = (__bridge NSString *)mode;
    NSMutableSet<NSString *> *removed;
    @synchronized(loops_lock()) {
        BNLoopItems *items = [loop _bn_items];
        NSMutableSet<NSString *> *modes = [s->_modes objectForKey:loop];
        if (!modes) return;
        if (is_common_mode_name(m)) {
            [items->_commonSources removeObjectIdenticalTo:s];
            removed = [common_modes_for(loop) mutableCopy];
        } else {
            removed = [NSMutableSet setWithObject:m];
        }
        [removed intersectSet:modes];
        [modes minusSet:removed];
        if (!modes.count && [items->_commonSources indexOfObjectIdenticalTo:s] == NSNotFound) {
            [s->_modes removeObjectForKey:loop];
            [items->_sources removeObjectIdenticalTo:s];
            if (!s->_modes.count) stop_source_polling(s);
        }
    }
    if (s->_cancel)
        for (NSString *rm in removed) s->_cancel(s->_info, rl, (__bridge CFRunLoopMode)rm);
}
Boolean CFRunLoopContainsSource(CFRunLoopRef rl, CFRunLoopSourceRef source, CFRunLoopMode mode) {
    NSRunLoop *loop = (__bridge NSRunLoop *)rl;
    if (!loop || !source || !mode) return NO;
    __NSCFRunLoopSource *s = (__bridge __NSCFRunLoopSource *)source;
    NSString *m = (__bridge NSString *)mode;
    @synchronized(loops_lock()) {
        if (!s->_valid) return NO;
        if (is_common_mode_name(m)) return [[loop _bn_items]->_commonSources indexOfObjectIdenticalTo:s] != NSNotFound;
        return [[s->_modes objectForKey:loop] containsObject:m];
    }
}

Boolean CFRunLoopTimerDoesRepeat(CFRunLoopTimerRef timer) { return CFRunLoopTimerGetInterval(timer) > 0; }
/* When the first of a mode's timers is due; 0 when it has none. Those added
 * as NSTimer are dispatch timers and are not counted. */
CFAbsoluteTime CFRunLoopGetNextTimerFireDate(CFRunLoopRef rl, CFRunLoopMode mode) {
    NSRunLoop *loop = (__bridge NSRunLoop *)rl;
    CFAbsoluteTime first = 0;
    @synchronized(loops_lock()) {
        for (__NSCFRunLoopTimer *t in [loop _bn_items]->_timers)
            if (t->_valid && [t->_modes containsObject:(__bridge NSString *)mode] && (!first || t->_fireDate < first)) first = t->_fireDate;
    }
    return first;
}

/* ---- what observers, timers and sources were made with ---- */

enum { RUN_LOOP_TYPE = 204, OBSERVER_TYPE = 205, TIMER_TYPE = 206, SOURCE_TYPE = 207 };
@implementation NSRunLoop (BittenCFTypeID)
- (CFTypeID)_cfTypeID { return RUN_LOOP_TYPE; }
@end
@implementation __NSCFRunLoopObserver (BittenCFTypeID)
- (CFTypeID)_cfTypeID { return OBSERVER_TYPE; }
@end
@implementation __NSCFRunLoopTimer (BittenCFTypeID)
- (CFTypeID)_cfTypeID { return TIMER_TYPE; }
@end
@implementation __NSCFRunLoopSource (BittenCFTypeID)
- (CFTypeID)_cfTypeID { return SOURCE_TYPE; }
@end
CFTypeID CFRunLoopGetTypeID(void) { return RUN_LOOP_TYPE; }
CFTypeID CFRunLoopObserverGetTypeID(void) { return OBSERVER_TYPE; }
CFTypeID CFRunLoopTimerGetTypeID(void) { return TIMER_TYPE; }
CFTypeID CFRunLoopSourceGetTypeID(void) { return SOURCE_TYPE; }

/* Every mode something was put in, and the common ones. */
CFArrayRef CFRunLoopCopyAllModes(CFRunLoopRef rl) {
    NSRunLoop *loop = (__bridge NSRunLoop *)rl;
    @synchronized(loops_lock()) {
        NSMutableSet<NSString *> *modes = [common_modes_for(loop) mutableCopy];
        BNLoopItems *items = [loop _bn_items];
        for (__NSCFRunLoopObserver *o in items->_observers) [modes unionSet:o->_modes];
        for (__NSCFRunLoopTimer *t in items->_timers) [modes unionSet:t->_modes];
        for (__NSCFRunLoopSource *s in items->_sources) [modes unionSet:[s->_modes objectForKey:loop]];
        return (__bridge_retained CFArrayRef)modes.allObjects;
    }
}
CFOptionFlags CFRunLoopObserverGetActivities(CFRunLoopObserverRef o) { return ((__bridge __NSCFRunLoopObserver *)o)->_activities; }
Boolean CFRunLoopObserverDoesRepeat(CFRunLoopObserverRef o) { return ((__bridge __NSCFRunLoopObserver *)o)->_repeats; }
CFIndex CFRunLoopObserverGetOrder(CFRunLoopObserverRef o) { return ((__bridge __NSCFRunLoopObserver *)o)->_order; }
void CFRunLoopObserverGetContext(CFRunLoopObserverRef observer, CFRunLoopObserverContext *context) {
    __NSCFRunLoopObserver *o = (__bridge __NSCFRunLoopObserver *)observer;
    *context = o->_context;
    context->info = o->_info;
}
CFIndex CFRunLoopTimerGetOrder(CFRunLoopTimerRef t) { return ((__bridge __NSCFRunLoopTimer *)t)->_order; }
void CFRunLoopTimerGetContext(CFRunLoopTimerRef timer, CFRunLoopTimerContext *context) {
    __NSCFRunLoopTimer *t = (__bridge __NSCFRunLoopTimer *)timer;
    *context = t->_context;
    context->info = t->_info;
}
CFIndex CFRunLoopSourceGetOrder(CFRunLoopSourceRef s) { return ((__bridge __NSCFRunLoopSource *)s)->_order; }
void CFRunLoopSourceGetContext(CFRunLoopSourceRef source, CFRunLoopSourceContext *context) {
    __NSCFRunLoopSource *s = (__bridge __NSCFRunLoopSource *)source;
    *context = s->_context;
    context->info = s->_info;
}
