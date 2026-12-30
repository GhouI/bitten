#import "FoundationInternal.h"
#include <math.h>
#include <pthread.h>

@implementation NSNotification
+ (instancetype)notificationWithName:(NSNotificationName)name object:(id)object userInfo:(NSDictionary *)userInfo {
    return [[self alloc] initWithName:name object:object userInfo:userInfo];
}
+ (instancetype)notificationWithName:(NSNotificationName)name object:(id)object {
    return [[self alloc] initWithName:name object:object userInfo:nil];
}
- (instancetype)initWithName:(NSNotificationName)name object:(id)object userInfo:(NSDictionary *)userInfo {
    if ((self = [super init])) {
        _name = [name copy];
        _object = object;
        _userInfo = [userInfo copy];
    }
    return self;
}
- (id)copyWithZone:(NSZone *)zone { return self; }
- (NSString *)description {
    return [NSString stringWithFormat:@"%s %p {name = %@; object = %@; userInfo = %@}", object_getClassName(self), self, _name, _object, _userInfo];
}
@end

@interface BNObservation : NSObject {
  @public
    __weak id observer;           /* selector-based registrations do not retain */
    void *observer_identity;
    SEL selector;
    NSString *name;
    __weak id object;
    BOOL has_object;
    void (^block)(NSNotification *);
    NSOperationQueue *queue;
    unsigned long long seq;       /* registration order, across the lists */
}
@end
@implementation BNObservation
@end

/* Observations are kept by name (and those for any name apart), so that a
 * post looks only at the registrations it can reach. They are delivered in
 * the order they were made, the two lists merged by registration number. */
@implementation NSNotificationCenter {
    NSMutableDictionary<NSString *, NSMutableArray<BNObservation *> *> *_byName;
    NSMutableArray<BNObservation *> *_anyName;
    /* each observer's registrations, by its address (raw pointer keys: the
     * observer may be gone), so removing one looks only at its own */
    CFMutableDictionaryRef _byObserver;
    unsigned long long _nextSeq;
    NSRecursiveLock *_lock;
}
+ (NSNotificationCenter *)defaultCenter {
    static NSNotificationCenter *shared;
    @synchronized(self) {
        if (!shared) shared = [NSNotificationCenter new];
    }
    return shared;
}
- (instancetype)init {
    if ((self = [super init])) {
        _byName = [NSMutableDictionary dictionary];
        _anyName = [NSMutableArray array];
        _byObserver = CFDictionaryCreateMutable(NULL, 0, NULL, &kCFTypeDictionaryValueCallBacks);
        _lock = [NSRecursiveLock new];
    }
    return self;
}
- (void)dealloc {
    if (_byObserver) CFRelease(_byObserver);
}
/* Registrations that can no longer be delivered: a selector observer that
 * has gone (as on macOS, it needn't remove itself), or one for a sender
 * that has gone. Called with the lock held, on the lists a call touches. */
static void forget(CFMutableDictionaryRef byObserver, BNObservation *o) {
    NSMutableArray *mine = (__bridge NSMutableArray *)CFDictionaryGetValue(byObserver, o->observer_identity);
    [mine removeObjectIdenticalTo:o];
    if (mine && !mine.count) CFDictionaryRemoveValue(byObserver, o->observer_identity);
}
static void prune(NSMutableArray<BNObservation *> *list, CFMutableDictionaryRef byObserver) {
    for (NSUInteger i = list.count; i-- > 0;) {
        BNObservation *o = list[i];
        BOOL observerGone = !o->block && !o->observer;
        BOOL senderGone = o->has_object && !o->object;
        if (observerGone || senderGone) {
            forget(byObserver, o);
            [list removeObjectAtIndex:i];
        }
    }
}
- (NSMutableArray<BNObservation *> *)_bn_listFor:(NSString *)name {
    if (!name) return _anyName;
    NSMutableArray *list = _byName[name];
    if (!list) _byName[name] = list = [NSMutableArray array];
    return list;
}
- (void)_bn_add:(BNObservation *)o {
    if ([o->name isEqualToString:NSSystemTimeZoneDidChangeNotification]) _bn_watch_time_zone();
    if ([o->name isEqualToString:NSCalendarDayChangedNotification] || [o->name isEqualToString:NSSystemClockDidChangeNotification]) _bn_watch_clock();
    [_lock lock];
    o->seq = ++_nextSeq;
    NSMutableArray *list = [self _bn_listFor:o->name];
    prune(list, _byObserver);
    /* now and then, every list: registrations of observers that have gone,
     * under names nothing posts or adds to again, go too */
    if (_nextSeq % 256 == 0) {
        prune(_anyName, _byObserver);
        for (NSMutableArray *other in _byName.allValues) prune(other, _byObserver);
    }
    [list addObject:o];
    NSMutableArray *mine = (__bridge NSMutableArray *)CFDictionaryGetValue(_byObserver, o->observer_identity);
    if (!mine) {
        mine = [NSMutableArray array];
        CFDictionarySetValue(_byObserver, o->observer_identity, (__bridge const void *)mine);
    }
    [mine addObject:o];
    [_lock unlock];
}
- (void)addObserver:(id)observer selector:(SEL)selector name:(NSNotificationName)name object:(id)object {
    if (!observer || !selector) return;
    BNObservation *o = [BNObservation new];
    o->observer = observer;
    o->observer_identity = (__bridge void *)observer;
    o->selector = selector;
    o->name = [name copy];
    o->object = object;
    o->has_object = object != nil;
    [self _bn_add:o];
}
- (id)addObserverForName:(NSNotificationName)name object:(id)object queue:(id)queue usingBlock:(void (^)(NSNotification *))block {
    BNObservation *o = [BNObservation new];
    o->observer_identity = (__bridge void *)o;
    o->name = [name copy];
    o->object = object;
    o->has_object = object != nil;
    o->queue = queue;
    o->block = [block copy];
    [self _bn_add:o];
    return o;
}
- (void)removeObserver:(id)observer { [self removeObserver:observer name:nil object:nil]; }
- (void)removeObserver:(id)observer name:(NSNotificationName)name object:(id)object {
    if (!observer) return;
    void *identity = (__bridge void *)observer;
    [_lock lock];
    /* (a block registration is removed by the token it returned, the
     * identity it is registered under) */
    NSMutableArray<BNObservation *> *mine = (__bridge NSMutableArray *)CFDictionaryGetValue(_byObserver, identity);
    for (NSUInteger i = mine.count; i-- > 0;) {
        BNObservation *o = mine[i];
        if (name && ![o->name isEqualToString:name]) continue;
        if (object && o->object != object) continue;
        [[self _bn_listFor:o->name] removeObjectIdenticalTo:o];
        [mine removeObjectAtIndex:i];
    }
    if (mine && !mine.count) CFDictionaryRemoveValue(_byObserver, identity);
    [_lock unlock];
}
- (void)postNotification:(NSNotification *)note {
    static int debug = -1;
    if (debug < 0) debug = getenv("BITTEN_NOTIFICATION_DEBUG") != NULL;
    if (debug)
        fprintf(stderr, "bitten: notification %s object %s\n", note.name.UTF8String ?: "",
                note.object ? object_getClassName(note.object) : "nil");
    NSString *name = note.name;
    [_lock lock];
    NSMutableArray<BNObservation *> *named = name ? _byName[name] : nil;
    if (named) prune(named, _byObserver);
    prune(_anyName, _byObserver);
    /* the two lists merged in registration order */
    NSUInteger n1 = named.count, n2 = _anyName.count, i = 0, j = 0;
    NSMutableArray<BNObservation *> *snapshot = [NSMutableArray arrayWithCapacity:n1 + n2];
    while (i < n1 || j < n2) {
        if (j >= n2 || (i < n1 && named[i]->seq < _anyName[j]->seq)) [snapshot addObject:named[i++]];
        else [snapshot addObject:_anyName[j++]];
    }
    [_lock unlock];
    for (BNObservation *o in snapshot) {
        if (o->has_object && o->object != note.object) continue;
        if (o->block) {
            if (o->queue && o->queue != [NSOperationQueue currentQueue]) {
                void (^b)(NSNotification *) = o->block;
                NSBlockOperation *op = [NSBlockOperation blockOperationWithBlock:^{ b(note); }];
                [o->queue addOperations:@[ op ] waitUntilFinished:YES];
            } else {
                o->block(note);
            }
        } else {
            id target = o->observer;
            if (target) ((void (*)(id, SEL, id))objc_msgSend)(target, o->selector, note);
        }
    }
}
- (void)postNotificationName:(NSNotificationName)name object:(id)object {
    [self postNotification:[NSNotification notificationWithName:name object:object userInfo:nil]];
}
- (void)postNotificationName:(NSNotificationName)name object:(id)object userInfo:(NSDictionary *)userInfo {
    [self postNotification:[NSNotification notificationWithName:name object:object userInfo:userInfo]];
}
@end

/* ---- locks ---- */
/* Taking a mutex before a date: try, then sleep a millisecond, until the
 * date passes (Darwin has no pthread_mutex_timedlock). */
static BOOL bn_lock_before(pthread_mutex_t *m, NSDate *limit) {
    for (;;) {
        if (pthread_mutex_trylock(m) == 0) return YES;
        if (!limit || limit.timeIntervalSinceNow <= 0) return NO;
        usleep(1000);
    }
}

@implementation NSLock {
    pthread_mutex_t _mutex;
}
- (instancetype)init {
    if ((self = [super init])) pthread_mutex_init(&_mutex, NULL);
    return self;
}
- (void)dealloc { pthread_mutex_destroy(&_mutex); }
- (void)lock { pthread_mutex_lock(&_mutex); }
- (void)unlock { pthread_mutex_unlock(&_mutex); }
- (BOOL)tryLock { return pthread_mutex_trylock(&_mutex) == 0; }
- (BOOL)lockBeforeDate:(NSDate *)limit { return bn_lock_before(&_mutex, limit); }
@end

@implementation NSRecursiveLock {
    pthread_mutex_t _mutex;
}
- (instancetype)init {
    if ((self = [super init])) {
        pthread_mutexattr_t attr;
        pthread_mutexattr_init(&attr);
        pthread_mutexattr_settype(&attr, PTHREAD_MUTEX_RECURSIVE);
        pthread_mutex_init(&_mutex, &attr);
        pthread_mutexattr_destroy(&attr);
    }
    return self;
}
- (void)dealloc { pthread_mutex_destroy(&_mutex); }
- (void)lock { pthread_mutex_lock(&_mutex); }
- (void)unlock { pthread_mutex_unlock(&_mutex); }
- (BOOL)tryLock { return pthread_mutex_trylock(&_mutex) == 0; }
- (BOOL)lockBeforeDate:(NSDate *)limit { return bn_lock_before(&_mutex, limit); }
@end

@implementation NSCondition {
    pthread_mutex_t _mutex;
    pthread_cond_t _cond;
}
- (instancetype)init {
    if ((self = [super init])) {
        pthread_mutex_init(&_mutex, NULL);
        pthread_cond_init(&_cond, NULL);
    }
    return self;
}
- (void)dealloc {
    pthread_cond_destroy(&_cond);
    pthread_mutex_destroy(&_mutex);
}
- (void)lock { pthread_mutex_lock(&_mutex); }
- (void)unlock { pthread_mutex_unlock(&_mutex); }
- (void)wait { pthread_cond_wait(&_cond, &_mutex); }
static struct timespec bn_timespec_from_date(NSDate *limit) {
    NSTimeInterval t = limit ? limit.timeIntervalSince1970 : 0;
    if (!(t > 0)) return (struct timespec){0, 0};
    if (t > 4e12) return (struct timespec){(time_t)4000000000000LL, 0};
    double secs = floor(t);
    long nsec = (long)((t - secs) * 1e9);
    if (nsec < 0) nsec = 0;
    if (nsec >= 1000000000L) nsec = 999999999L;
    return (struct timespec){(time_t)secs, nsec};
}

- (BOOL)waitUntilDate:(NSDate *)limit {
    struct timespec ts = bn_timespec_from_date(limit);
    return pthread_cond_timedwait(&_cond, &_mutex, &ts) == 0;
}
- (void)signal { pthread_cond_signal(&_cond); }
- (void)broadcast { pthread_cond_broadcast(&_cond); }
@end

/* A lock that can be taken only while its condition has a given value;
 * unlocking sets the condition and wakes the waiters to check it. */
@implementation NSConditionLock {
    pthread_mutex_t _mutex;
    pthread_cond_t _cond;
    NSInteger _condition;
    BOOL _held;
    NSString *_name;
}
- (instancetype)init { return [self initWithCondition:0]; }
- (instancetype)initWithCondition:(NSInteger)condition {
    if ((self = [super init])) {
        pthread_mutex_init(&_mutex, NULL);
        pthread_cond_init(&_cond, NULL);
        _condition = condition;
    }
    return self;
}
- (void)dealloc {
    pthread_cond_destroy(&_cond);
    pthread_mutex_destroy(&_mutex);
}
- (NSInteger)condition {
    pthread_mutex_lock(&_mutex);
    NSInteger c = _condition;
    pthread_mutex_unlock(&_mutex);
    return c;
}
- (NSString *)name { return _name; }
- (void)setName:(NSString *)name { _name = [name copy]; }
/* Wait (until the date, or for ever when nil) for the lock to be free and,
 * when `any` is NO, the condition to equal `want`. */
- (BOOL)_take:(NSInteger)want any:(BOOL)any before:(NSDate *)limit {
    pthread_mutex_lock(&_mutex);
    while (_held || (!any && _condition != want)) {
        if (!limit) {
            pthread_cond_wait(&_cond, &_mutex);
            continue;
        }
        struct timespec ts = bn_timespec_from_date(limit);
        if (pthread_cond_timedwait(&_cond, &_mutex, &ts) != 0 && (_held || (!any && _condition != want))) {
            pthread_mutex_unlock(&_mutex);
            return NO;
        }
    }
    _held = YES;
    pthread_mutex_unlock(&_mutex);
    return YES;
}
- (void)lock { [self _take:0 any:YES before:nil]; }
- (BOOL)tryLock { return [self _take:0 any:YES before:[NSDate distantPast]]; }
- (BOOL)lockBeforeDate:(NSDate *)limit { return [self _take:0 any:YES before:limit]; }
- (void)lockWhenCondition:(NSInteger)condition { [self _take:condition any:NO before:nil]; }
- (BOOL)tryLockWhenCondition:(NSInteger)condition { return [self _take:condition any:NO before:[NSDate distantPast]]; }
- (BOOL)lockWhenCondition:(NSInteger)condition beforeDate:(NSDate *)limit {
    return [self _take:condition any:NO before:limit];
}
- (void)unlock {
    pthread_mutex_lock(&_mutex);
    _held = NO;
    pthread_cond_broadcast(&_cond);
    pthread_mutex_unlock(&_mutex);
}
- (void)unlockWithCondition:(NSInteger)condition {
    pthread_mutex_lock(&_mutex);
    _held = NO;
    _condition = condition;
    pthread_cond_broadcast(&_cond);
    pthread_mutex_unlock(&_mutex);
}
@end

/* ---- threads ----
 * An NSThread runs -main on a new pthread once started; -main calls the
 * block or target/selector it was created with (subclasses override it).
 * The thread object is retained for the thread's life and is
 * +currentThread there. */
NSNotificationName const NSThreadWillExitNotification = @"NSThreadWillExitNotification";
NSNotificationName const NSWillBecomeMultiThreadedNotification = @"NSWillBecomeMultiThreadedNotification";
NSNotificationName const NSDidBecomeSingleThreadedNotification = @"NSDidBecomeSingleThreadedNotification";

static pthread_key_t thread_key;
static NSThread *main_thread_object;
static int became_multithreaded;

@interface NSThread () {
  @public
    NSMutableDictionary *_dictionary;
    BOOL _main;
    void (^_block)(void);
    id _target;
    SEL _selector;
    id _argument;
    _Atomic int _state; /* 0 new, 1 executing, 2 finished */
    _Atomic BOOL _cancelled;
    NSQualityOfService _qos;
    double _priority;
    NSUInteger _stackSize;
    NSRunLoop *_loop;
}
@end

static void thread_key_destroy(void *value) { CFRelease(value); }

static void thread_will_exit(NSThread *t) {
    [[NSNotificationCenter defaultCenter] postNotificationName:NSThreadWillExitNotification object:t];
    @synchronized(t) {
        t->_state = 2;
        t->_loop = nil;
    }
}

static void *thread_entry(void *arg) {
    NSThread *t = (__bridge NSThread *)arg; /* +1, released by thread_key_destroy */
    pthread_setspecific(thread_key, arg);
    @autoreleasepool {
        if (t.name) pthread_setname_np(t.name.UTF8String);
        t->_state = 1;
        [t main];
        thread_will_exit(t);
        t->_block = nil;
        t->_target = nil;
        t->_argument = nil;
    }
    return NULL;
}

int backtrace(void **frames, int size);
char **backtrace_symbols(void *const *frames, int size);
NSArray<NSString *> *_bn_call_stack_symbols(NSArray<NSNumber *> *addresses) {
    NSUInteger n = addresses.count;
    void **frames = calloc(n + 1, sizeof *frames);
    for (NSUInteger i = 0; frames && i < n; i++) frames[i] = (void *)addresses[i].unsignedLongValue;
    char **lines = frames ? backtrace_symbols(frames, (int)n) : NULL;
    NSMutableArray *all = [NSMutableArray array];
    for (NSUInteger i = 0; lines && i < n; i++) [all addObject:@(lines[i])];
    free(lines);
    free(frames);
    return all;
}

@implementation NSThread
@synthesize name = _name;
+ (void)initialize {
    if (self != [NSThread class]) return;
    pthread_key_create(&thread_key, thread_key_destroy);
    /* Foundation is first used on the main thread in practice; a thread
     * that is the process's initial thread is the main thread. */
    main_thread_object = [NSThread new];
    main_thread_object->_main = YES;
    main_thread_object->_state = 1;
    main_thread_object->_qos = NSQualityOfServiceUserInteractive;
}
- (instancetype)init {
    if ((self = [super init])) {
        _qos = NSQualityOfServiceDefault;
        _priority = 0.5;
        _stackSize = 512 * 1024;
    }
    return self;
}
- (instancetype)initWithBlock:(void (^)(void))block {
    if ((self = [self init])) _block = [block copy];
    return self;
}
- (instancetype)initWithTarget:(id)target selector:(SEL)selector object:(id)argument {
    if ((self = [self init])) {
        _target = target;
        _selector = selector;
        _argument = argument;
    }
    return self;
}
+ (NSThread *)mainThread { return main_thread_object; }
+ (NSThread *)currentThread {
    if (pthread_main_np()) return main_thread_object;
    NSThread *t = (__bridge NSThread *)pthread_getspecific(thread_key);
    if (!t) {
        t = [NSThread new];
        t->_state = 1;
        pthread_setspecific(thread_key, (__bridge_retained void *)t);
    }
    return t;
}
+ (BOOL)isMainThread { return pthread_main_np() != 0; }
+ (BOOL)isMultiThreaded { return became_multithreaded != 0; }
+ (void)sleepForTimeInterval:(NSTimeInterval)seconds {
    if (seconds <= 0) return;
    struct timespec ts = {(time_t)seconds, (long)((seconds - (double)(time_t)seconds) * 1e9)};
    extern int nanosleep(const struct timespec *, struct timespec *);
    while (nanosleep(&ts, &ts) != 0 && errno == 4) {}
}
+ (void)sleepUntilDate:(NSDate *)date { [self sleepForTimeInterval:date.timeIntervalSinceNow]; }
+ (void)exit {
    NSThread *t = [self currentThread];
    if (t->_main) exit(0);
    thread_will_exit(t);
    pthread_exit(NULL);
}
+ (double)threadPriority { return [self currentThread].threadPriority; }
+ (BOOL)setThreadPriority:(double)p {
    [self currentThread].threadPriority = p;
    return YES;
}
+ (NSArray<NSNumber *> *)callStackReturnAddresses {
    void *frames[128];
    int n = backtrace(frames, 128);
    NSMutableArray *all = [NSMutableArray array];
    for (int i = 0; i < n; i++) [all addObject:@((unsigned long)frames[i])];
    return all;
}
+ (NSArray<NSString *> *)callStackSymbols { return _bn_call_stack_symbols(self.callStackReturnAddresses); }
+ (void)detachNewThreadWithBlock:(void (^)(void))block { [[[NSThread alloc] initWithBlock:block] start]; }
+ (void)detachNewThreadSelector:(SEL)selector toTarget:(id)target withObject:(id)argument {
    [[[NSThread alloc] initWithTarget:target selector:selector object:argument] start];
}
- (void)main {
    if (_block) _block();
    else if (_target && _selector) ((void (*)(id, SEL, id))objc_msgSend)(_target, _selector, _argument);
}
- (void)start {
    int expected = 0;
    if (!__atomic_compare_exchange_n((int *)&_state, &expected, 1, 0, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE)) {
        [NSException raise:NSInvalidArgumentException format:@"*** -[NSThread start]: attempt to start the thread again"];
        return;
    }
    if (!__atomic_exchange_n(&became_multithreaded, 1, __ATOMIC_ACQ_REL))
        [[NSNotificationCenter defaultCenter] postNotificationName:NSWillBecomeMultiThreadedNotification object:nil];
    pthread_attr_t attr;
    pthread_attr_init(&attr);
    if (_stackSize >= 16384) pthread_attr_setstacksize(&attr, _stackSize);
    pthread_attr_setdetachstate(&attr, PTHREAD_CREATE_DETACHED);
    pthread_t handle;
    void *arg = (__bridge_retained void *)self;
    if (pthread_create(&handle, &attr, thread_entry, arg) != 0) {
        CFRelease(arg);
        _state = 2;
    }
    pthread_attr_destroy(&attr);
}
- (void)cancel { _cancelled = YES; }
- (BOOL)isCancelled { return _cancelled; }
- (BOOL)isExecuting { return _state == 1; }
- (BOOL)isFinished { return _state == 2; }
- (NSQualityOfService)qualityOfService { return _qos; }
- (void)setQualityOfService:(NSQualityOfService)q { _qos = q; }
- (double)threadPriority { return _priority; }
- (void)setThreadPriority:(double)p { _priority = p; }
- (NSUInteger)stackSize { return _stackSize; }
- (void)setStackSize:(NSUInteger)s { _stackSize = s; }
- (NSMutableDictionary *)threadDictionary {
    if (!_dictionary) _dictionary = [NSMutableDictionary dictionary];
    return _dictionary;
}
- (BOOL)isMainThread { return _main; }
- (NSRunLoop *)_bn_runLoop { return _loop; }
- (void)_bn_setRunLoop:(NSRunLoop *)loop { _loop = loop; }
@end

/* Distributed notifications reach other processes on macOS. Inside the
 * container nothing else listens, so this center delivers within the
 * process, which keeps an app's own observers working. */
@implementation NSDistributedNotificationCenter
+ (NSDistributedNotificationCenter *)defaultCenter {
    static NSDistributedNotificationCenter *shared;
    @synchronized(self) {
        if (!shared) shared = [NSDistributedNotificationCenter new];
    }
    return shared;
}
+ (NSDistributedNotificationCenter *)notificationCenterForType:(NSString *)type { return [self defaultCenter]; }
- (void)addObserver:(id)observer selector:(SEL)selector name:(NSNotificationName)name object:(NSString *)object
    suspensionBehavior:(NSUInteger)behavior {
    [self addObserver:observer selector:selector name:name object:object];
}
- (void)postNotificationName:(NSNotificationName)name object:(NSString *)object userInfo:(NSDictionary *)userInfo
          deliverImmediately:(BOOL)immediately {
    [self postNotificationName:name object:object userInfo:userInfo];
}
- (void)postNotificationName:(NSNotificationName)name object:(NSString *)object userInfo:(NSDictionary *)userInfo
                     options:(NSUInteger)options {
    [self postNotificationName:name object:object userInfo:userInfo];
}
@synthesize suspended = _suspended;
@end
