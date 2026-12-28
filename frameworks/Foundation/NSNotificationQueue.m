/* NSNotificationQueue: notifications held until the thread's run loop has
 * finished a turn (NSPostASAP) or is about to wait (NSPostWhenIdle), with
 * later ones like them folded in. */
#import "FoundationInternal.h"

@interface BNQueuedNotification : NSObject {
  @public
    NSNotification *_note;
    NSArray<NSRunLoopMode> *_modes;
    BOOL _idle, _common;
}
@end
@implementation BNQueuedNotification
@end

static NSString *const waiting_queues = @"BNWaitingNotificationQueues";

@implementation NSNotificationQueue {
    NSNotificationCenter *_center;
    NSMutableArray<BNQueuedNotification *> *_waiting;
    CFRunLoopObserverRef _observer; /* the main thread's queues, while something waits */
}
+ (NSNotificationQueue *)defaultQueue {
    NSMutableDictionary *thread = NSThread.currentThread.threadDictionary;
    NSNotificationQueue *queue = thread[@"BNDefaultNotificationQueue"];
    if (!queue) thread[@"BNDefaultNotificationQueue"] = queue = [[NSNotificationQueue alloc] init];
    return queue;
}
- (instancetype)init { return [self initWithNotificationCenter:NSNotificationCenter.defaultCenter]; }
- (instancetype)initWithNotificationCenter:(NSNotificationCenter *)center {
    if ((self = [super init])) {
        _center = center;
        _waiting = [NSMutableArray array];
    }
    return self;
}

static BOOL alike(NSNotification *a, NSNotification *b, NSUInteger mask) {
    if (!(mask & 3)) return a == b;
    return (!(mask & NSNotificationCoalescingOnName) || [a.name isEqualToString:b.name]) &&
           (!(mask & NSNotificationCoalescingOnSender) || a.object == b.object);
}
- (void)dequeueNotificationsMatching:(NSNotification *)notification coalesceMask:(NSUInteger)mask {
    for (NSUInteger i = _waiting.count; i-- > 0;)
        if (alike(_waiting[i]->_note, notification, mask)) [_waiting removeObjectAtIndex:i];
}

/* Post what this mode lets through: what was asked for as soon as possible,
 * and before a wait what was to come when idle. A notification leaves the
 * queue before it is posted, and those its observers add wait their turn. */
- (void)_bn_postInMode:(NSRunLoopMode)mode idle:(BOOL)idle {
    NSMutableArray<BNQueuedNotification *> *now = [NSMutableArray array];
    BOOL common = _bn_runloop_is_common(NSRunLoop.currentRunLoop, mode);
    for (int wantIdle = 0; wantIdle <= idle; wantIdle++)
        for (BNQueuedNotification *entry in _waiting)
            if (entry->_idle == wantIdle && ((common && entry->_common) || [entry->_modes containsObject:mode])) [now addObject:entry];
    for (BNQueuedNotification *entry in now) {
        if ([_waiting indexOfObjectIdenticalTo:entry] == NSNotFound) continue; /* dequeued by an observer */
        [_waiting removeObjectIdenticalTo:entry];
        [_center postNotification:entry->_note];
    }
    if (_waiting.count || !_observer) return;
    CFRunLoopObserverInvalidate(_observer);
    CFRelease(_observer);
    _observer = NULL;
}

- (void)enqueueNotification:(NSNotification *)notification postingStyle:(NSPostingStyle)style {
    [self enqueueNotification:notification postingStyle:style
                 coalesceMask:NSNotificationCoalescingOnName | NSNotificationCoalescingOnSender forModes:nil];
}
- (void)enqueueNotification:(NSNotification *)notification postingStyle:(NSPostingStyle)style
               coalesceMask:(NSNotificationCoalescing)mask forModes:(NSArray<NSRunLoopMode> *)modes {
    if (mask) [self dequeueNotificationsMatching:notification coalesceMask:mask];
    if (!modes.count) modes = @[ NSDefaultRunLoopMode ];
    NSRunLoop *loop = NSRunLoop.currentRunLoop;
    if (style == NSPostNow) {
        NSRunLoopMode mode = loop.currentMode;
        if (!mode || [modes containsObject:mode] || ([modes containsObject:NSRunLoopCommonModes] && _bn_runloop_is_common(loop, mode)))
            [_center postNotification:notification];
        return;
    }
    BNQueuedNotification *entry = [BNQueuedNotification new];
    entry->_note = notification;
    entry->_idle = style == NSPostWhenIdle;
    entry->_modes = [modes copy];
    entry->_common = [modes containsObject:NSRunLoopCommonModes];
    [_waiting addObject:entry];
    if (!NSThread.isMainThread) { /* these run loops have no observers, and call _bn_notification_queues_turn */
        NSMutableDictionary *thread = NSThread.currentThread.threadDictionary;
        NSMutableArray *queues = thread[waiting_queues];
        if (!queues) thread[waiting_queues] = queues = [NSMutableArray array];
        if ([queues indexOfObjectIdenticalTo:self] == NSNotFound) [queues addObject:self];
        return;
    }
    if (!_observer) {
        _observer = CFRunLoopObserverCreateWithHandler(NULL, kCFRunLoopBeforeTimers | kCFRunLoopBeforeWaiting | kCFRunLoopExit, 1, 0,
            ^(CFRunLoopObserverRef observer, CFRunLoopActivity activity) {
                [self _bn_postInMode:NSRunLoop.currentRunLoop.currentMode ?: NSDefaultRunLoopMode
                                idle:activity == kCFRunLoopBeforeWaiting];
            });
    }
    for (NSRunLoopMode mode in entry->_modes) CFRunLoopAddObserver(CFRunLoopGetMain(), _observer, CFS(mode));
}
- (BOOL)_bn_isEmpty { return !_waiting.count; }
@end

void _bn_notification_queues_turn(NSRunLoopMode mode) {
    NSMutableArray<NSNotificationQueue *> *queues = NSThread.currentThread.threadDictionary[waiting_queues];
    for (NSNotificationQueue *queue in [queues copy]) {
        [queue _bn_postInMode:mode idle:YES];
        if ([queue _bn_isEmpty]) [queues removeObjectIdenticalTo:queue];
    }
}
