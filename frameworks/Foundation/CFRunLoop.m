/* CFRunLoop over the main dispatch queue, as NSRunLoop is: the main run
 * loop is the main queue drained by -[NSRunLoop runMode:beforeDate:], which
 * tells observers when it is about to wait and when it has woken. Other
 * threads' run loops have no sources of their own. Also the CF constants
 * programs import through Foundation (bundle keys, the shared booleans and
 * empty collections' objects). */
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include <stdatomic.h>

const CFRunLoopMode kCFRunLoopDefaultMode = (__bridge CFStringRef)@"kCFRunLoopDefaultMode";
const CFRunLoopMode kCFRunLoopCommonModes = (__bridge CFStringRef)@"kCFRunLoopCommonModes";

static const char common_modes_key;

void CFRunLoopAddCommonMode(CFRunLoopRef rl, CFRunLoopMode mode) {
    NSRunLoop *loop = (__bridge NSRunLoop *)rl;
    NSString *name = (__bridge NSString *)mode;
    if (!loop || !name.length || [name isEqualToString:NSRunLoopCommonModes]) return;
    @synchronized(loop) {
        NSMutableSet *common = objc_getAssociatedObject(loop, &common_modes_key);
        if (!common) {
            common = [NSMutableSet set];
            objc_setAssociatedObject(loop, &common_modes_key, common, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        [common addObject:name];
    }
}

static BOOL modes_include(NSRunLoop *loop, NSSet<NSString *> *modes) {
    NSString *current = loop.currentMode ?: NSDefaultRunLoopMode;
    if ([modes containsObject:current]) return YES;
    if (![modes containsObject:NSRunLoopCommonModes]) return NO;
    if ([current isEqualToString:NSDefaultRunLoopMode]) return YES;
    @synchronized(loop) {
        return [objc_getAssociatedObject(loop, &common_modes_key) containsObject:current];
    }
}

static void deliver_pending_timers(void);
static void deliver_pending_sources(void);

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
    NSMutableSet<NSString *> *_modes;
    void (^_block)(CFRunLoopObserverRef, CFRunLoopActivity);
}
@end
@implementation __NSCFRunLoopObserver
@end

static NSMutableArray<__NSCFRunLoopObserver *> *main_observers;

/* Called by the main NSRunLoop around each turn. */
void _bn_runloop_notify(CFRunLoopActivity activity) {
    NSRunLoop *loop = [NSRunLoop mainRunLoop];
    NSArray *now = [main_observers copy];
    for (__NSCFRunLoopObserver *o in now) {
        if (!o->_valid || !(o->_activities & activity) || !modes_include(loop, o->_modes)) continue;
        o->_block((__bridge CFRunLoopObserverRef)o, activity);
        if (!o->_repeats) {
            o->_valid = NO;
            [main_observers removeObjectIdenticalTo:o];
        }
    }
    if (activity & kCFRunLoopBeforeTimers) deliver_pending_timers();
    if (activity & kCFRunLoopBeforeSources) deliver_pending_sources();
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
    if (!observer || !mode || (__bridge NSRunLoop *)rl != [NSRunLoop mainRunLoop]) return;
    __NSCFRunLoopObserver *o = (__bridge __NSCFRunLoopObserver *)observer;
    if (!o->_modes) o->_modes = [NSMutableSet set];
    [o->_modes addObject:(__bridge NSString *)mode];
    if (!main_observers) main_observers = [NSMutableArray array];
    if ([main_observers indexOfObjectIdenticalTo:o] != NSNotFound) return;
    NSUInteger i = 0;
    while (i < main_observers.count && main_observers[i]->_order <= o->_order) i++;
    [main_observers insertObject:o atIndex:i];
}
void CFRunLoopRemoveObserver(CFRunLoopRef rl, CFRunLoopObserverRef observer, CFRunLoopMode mode) {
    if (!observer || !mode || (__bridge NSRunLoop *)rl != [NSRunLoop mainRunLoop]) return;
    __NSCFRunLoopObserver *o = (__bridge __NSCFRunLoopObserver *)observer;
    [o->_modes removeObject:(__bridge NSString *)mode];
    if (!o->_modes.count) [main_observers removeObjectIdenticalTo:o];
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
    BOOL _pending;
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
        strong->_pending = YES;
        [strong deliver];
    });
    _source = s;
    dispatch_resume(s);
}
- (void)deliver {
    if (!_valid || !_scheduled || !_pending || !modes_include([NSRunLoop mainRunLoop], _modes)) return;
    _pending = NO;
    if (_interval <= 0) [self disarm];
    if (_callout) _callout((__bridge CFRunLoopTimerRef)self, _info);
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

static void deliver_pending_timers(void) {
    for (__NSCFRunLoopTimer *timer in [main_timers copy]) [timer deliver];
}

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
    t->_pending = NO;
    if (t->_valid && t->_scheduled) [t arm];
}
CFTimeInterval CFRunLoopTimerGetInterval(CFRunLoopTimerRef timer) {
    return timer ? ((__bridge __NSCFRunLoopTimer *)timer)->_interval : 0;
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
    if (!timer || !mode || (__bridge NSRunLoop *)rl != [NSRunLoop mainRunLoop]) return;
    __NSCFRunLoopTimer *t = (__bridge __NSCFRunLoopTimer *)timer;
    if (!t->_valid) return;
    if (!t->_modes) t->_modes = [NSMutableSet set];
    [t->_modes addObject:(__bridge NSString *)mode];
    if (t->_scheduled) return;
    if (!main_timers) main_timers = [NSMutableArray array];
    if ([main_timers indexOfObjectIdenticalTo:t] == NSNotFound) [main_timers addObject:t];
    t->_scheduled = YES;
    [t arm];
}
void CFRunLoopRemoveTimer(CFRunLoopRef rl, CFRunLoopTimerRef timer, CFRunLoopMode mode) {
    if (!timer || !mode || (__bridge NSRunLoop *)rl != [NSRunLoop mainRunLoop]) return;
    __NSCFRunLoopTimer *t = (__bridge __NSCFRunLoopTimer *)timer;
    [t->_modes removeObject:(__bridge NSString *)mode];
    if (t->_modes.count) return;
    t->_scheduled = NO;
    [t disarm];
    [main_timers removeObjectIdenticalTo:t];
}

@interface __NSCFRunLoopSource : NSObject {
  @public
    BOOL _valid;
    BOOL _scheduled;
    _Atomic bool _signaled;
    NSMutableSet<NSString *> *_modes;
    void *_info;
    void (*_release)(const void *);
    void (*_perform)(void *);
}
@end
@implementation __NSCFRunLoopSource
- (void)dealloc {
    if (_release && _info) _release(_info);
}
@end

static NSMutableArray<__NSCFRunLoopSource *> *main_sources;

static void source_perform(__NSCFRunLoopSource *s) {
    if (!s || !s->_valid || !s->_scheduled ||
        !modes_include([NSRunLoop mainRunLoop], s->_modes)) return;
    if (!atomic_exchange(&s->_signaled, false)) return;
    if (s->_perform) s->_perform(s->_info);
}

static void deliver_pending_sources(void) {
    for (__NSCFRunLoopSource *source in [main_sources copy]) source_perform(source);
}

static void dispatch_source_perform(__NSCFRunLoopSource *s) {
    dispatch_async(dispatch_get_main_queue(), ^{ source_perform(s); });
}

CFRunLoopSourceRef CFRunLoopSourceCreate(CFAllocatorRef allocator, CFIndex order, CFRunLoopSourceContext *context) {
    __NSCFRunLoopSource *s = [__NSCFRunLoopSource new];
    s->_valid = YES;
    if (context) {
        s->_info = context->info;
        if (context->retain && s->_info) s->_info = (void *)context->retain(s->_info);
        s->_release = context->release;
        s->_perform = context->perform;
    }
    return (__bridge_retained CFRunLoopSourceRef)s;
}
void CFRunLoopSourceSignal(CFRunLoopSourceRef source) {
    if (!source) return;
    __NSCFRunLoopSource *s = (__bridge __NSCFRunLoopSource *)source;
    atomic_store(&s->_signaled, true);
    dispatch_source_perform(s);
}
void CFRunLoopSourceInvalidate(CFRunLoopSourceRef source) {
    if (!source) return;
    __NSCFRunLoopSource *s = (__bridge __NSCFRunLoopSource *)source;
    s->_valid = NO;
    s->_scheduled = NO;
    [main_sources removeObjectIdenticalTo:s];
}
Boolean CFRunLoopSourceIsValid(CFRunLoopSourceRef source) {
    return source ? ((__bridge __NSCFRunLoopSource *)source)->_valid : NO;
}
void CFRunLoopAddSource(CFRunLoopRef rl, CFRunLoopSourceRef source, CFRunLoopMode mode) {
    if (!source || !mode || (__bridge NSRunLoop *)rl != [NSRunLoop mainRunLoop]) return;
    __NSCFRunLoopSource *s = (__bridge __NSCFRunLoopSource *)source;
    if (!s->_valid) return;
    if (!s->_modes) s->_modes = [NSMutableSet set];
    [s->_modes addObject:(__bridge NSString *)mode];
    if (!main_sources) main_sources = [NSMutableArray array];
    if ([main_sources indexOfObjectIdenticalTo:s] == NSNotFound) [main_sources addObject:s];
    s->_scheduled = YES;
    if (atomic_load(&s->_signaled)) dispatch_source_perform(s);
}
void CFRunLoopRemoveSource(CFRunLoopRef rl, CFRunLoopSourceRef source, CFRunLoopMode mode) {
    if (!source || !mode || (__bridge NSRunLoop *)rl != [NSRunLoop mainRunLoop]) return;
    __NSCFRunLoopSource *s = (__bridge __NSCFRunLoopSource *)source;
    [s->_modes removeObject:(__bridge NSString *)mode];
    if (s->_modes.count) return;
    s->_scheduled = NO;
    [main_sources removeObjectIdenticalTo:s];
}
