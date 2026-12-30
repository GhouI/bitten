/* NSProgress: unit counts, a tree of children that report into their
 * parents' counts, cancellation and pausing with their handlers. */

#import <Foundation/Foundation.h>

NSString *const NSProgressKindFile = @"NSProgressKindFile";

@implementation NSProgress {
    int64_t _total, _completed;
    BOOL _cancelled, _paused, _cancellable, _pausable;
    void (^_cancellationHandler)(void);
    void (^_pausingHandler)(void);
    void (^_resumingHandler)(void);
    NSMutableDictionary *_userInfo;
    NSString *_localizedDescription, *_localizedAdditionalDescription, *_kind;
    __weak NSProgress *_parent;
    int64_t _pendingInParent;
    NSMutableArray<NSProgress *> *_children;
}
/* The progress that is current on this thread, last: the first one made while
 * it is becomes its child, with the units that were set aside for it. */
static NSMutableArray<NSMutableArray *> *currents(void) {
    NSMutableDictionary *mine = [NSThread currentThread].threadDictionary;
    NSMutableArray *all = mine[@"NSCurrentProgress"];
    return all ?: (mine[@"NSCurrentProgress"] = [NSMutableArray array]);
}
+ (NSProgress *)currentProgress { return currents().lastObject[0]; }
+ (NSProgress *)progressWithTotalUnitCount:(int64_t)count {
    NSProgress *p = [[self alloc] initWithParent:[NSProgress currentProgress] userInfo:nil];
    p.totalUnitCount = count;
    return p;
}
+ (NSProgress *)discreteProgressWithTotalUnitCount:(int64_t)count {
    NSProgress *p = [[self alloc] initWithParent:nil userInfo:nil];
    p.totalUnitCount = count;
    return p;
}
+ (NSProgress *)progressWithTotalUnitCount:(int64_t)count parent:(NSProgress *)parent
                          pendingUnitCount:(int64_t)pending {
    NSProgress *p = [self discreteProgressWithTotalUnitCount:count];
    [parent addChild:p withPendingUnitCount:pending];
    return p;
}
- (instancetype)init { return [self initWithParent:nil userInfo:nil]; }
- (instancetype)initWithParent:(NSProgress *)parent userInfo:(NSDictionary *)userInfo {
    self = [super init];
    _userInfo = userInfo ? [userInfo mutableCopy] : [NSMutableDictionary dictionary];
    _cancellable = YES;
    _children = [NSMutableArray array];
    if (parent) {
        NSMutableArray *current = currents().lastObject;
        if (current[0] != parent)
            [NSException raise:NSInvalidArgumentException format:@"-[NSProgress initWithParent:userInfo:]: the parent is not the current progress"];
        if (current.count == 2) {
            int64_t units = [current[1] longLongValue];
            [current removeLastObject]; /* they are given once */
            [parent addChild:self withPendingUnitCount:units];
        }
    }
    return self;
}
- (void)addChild:(NSProgress *)child withPendingUnitCount:(int64_t)pending {
    if (!child) return;
    child->_parent = self;
    child->_pendingInParent = pending;
    [_children addObject:child];
    if (_cancelled) [child cancel];
    [self _changed];
}
- (double)fractionCompleted {
    if (_total <= 0) return _total == 0 && _completed > 0 ? 1 : 0;
    double done = (double)_completed;
    for (NSProgress *c in _children)
        if (c->_completed < c->_total || c->_total <= 0) done += c.fractionCompleted * (double)c->_pendingInParent;
    double f = done / (double)_total;
    return f > 1 ? 1 : f;
}
/* A child that finishes adds its pending units to its parent. */
- (void)_changed {
    [self willChangeValueForKey:@"fractionCompleted"];
    [self didChangeValueForKey:@"fractionCompleted"];
    NSProgress *p = _parent;
    if (!p) return;
    if (_total > 0 && _completed >= _total) {
        [p->_children removeObject:self];
        _parent = nil;
        p.completedUnitCount = p->_completed + _pendingInParent;
    } else {
        [p _changed];
    }
}
/* (these setters tell observers themselves) */
+ (BOOL)automaticallyNotifiesObserversForKey:(NSString *)key {
    if ([key isEqualToString:@"totalUnitCount"] || [key isEqualToString:@"completedUnitCount"]) return NO;
    return [super automaticallyNotifiesObserversForKey:key];
}
- (int64_t)totalUnitCount { return _total; }
- (void)setTotalUnitCount:(int64_t)n {
    [self willChangeValueForKey:@"totalUnitCount"];
    _total = n;
    [self didChangeValueForKey:@"totalUnitCount"];
    [self _changed];
}
- (int64_t)completedUnitCount { return _completed; }
- (void)setCompletedUnitCount:(int64_t)n {
    [self willChangeValueForKey:@"completedUnitCount"];
    _completed = n;
    [self didChangeValueForKey:@"completedUnitCount"];
    [self _changed];
}
- (BOOL)isFinished { return _total > 0 ? _completed >= _total : _completed > 0 && _total == 0; }
- (BOOL)isIndeterminate { return _total < 0 || (_total == 0 && _completed == 0); }
- (BOOL)isCancellable { return _cancellable; }
- (void)setCancellable:(BOOL)b { _cancellable = b; }
- (BOOL)isPausable { return _pausable; }
- (void)setPausable:(BOOL)b { _pausable = b; }
- (BOOL)isCancelled { return _cancelled; }
- (BOOL)isPaused { return _paused; }
- (void)cancel {
    if (_cancelled) return;
    [self willChangeValueForKey:@"cancelled"];
    _cancelled = YES;
    [self didChangeValueForKey:@"cancelled"];
    void (^h)(void) = _cancellationHandler;
    if (h) dispatch_async(dispatch_get_global_queue(0, 0), h);
    for (NSProgress *c in [_children copy]) [c cancel];
}
- (void)pause {
    if (_paused) return;
    _paused = YES;
    void (^h)(void) = _pausingHandler;
    if (h) dispatch_async(dispatch_get_global_queue(0, 0), h);
    for (NSProgress *c in [_children copy]) [c pause];
}
- (void)resume {
    if (!_paused) return;
    _paused = NO;
    void (^h)(void) = _resumingHandler;
    if (h) dispatch_async(dispatch_get_global_queue(0, 0), h);
    for (NSProgress *c in [_children copy]) [c resume];
}
- (void (^)(void))cancellationHandler { return _cancellationHandler; }
- (void)setCancellationHandler:(void (^)(void))h {
    _cancellationHandler = [h copy];
    if (_cancelled && h) dispatch_async(dispatch_get_global_queue(0, 0), h);
}
- (void (^)(void))pausingHandler { return _pausingHandler; }
- (void)setPausingHandler:(void (^)(void))h { _pausingHandler = [h copy]; }
- (void (^)(void))resumingHandler { return _resumingHandler; }
- (void)setResumingHandler:(void (^)(void))h { _resumingHandler = [h copy]; }
- (NSDictionary *)userInfo { return [_userInfo copy]; }
- (void)setUserInfoObject:(id)object forKey:(NSString *)key {
    if (object) _userInfo[key] = object;
    else [_userInfo removeObjectForKey:key];
}
- (NSString *)kind { return _kind; }
- (void)setKind:(NSString *)k { _kind = [k copy]; }
/* What a file operation says about itself, kept in the user info. */
#define USER_INFO(getter, setter, key) \
    - (id)getter { return _userInfo[key]; } \
    - (void)setter:(id)v { [self setUserInfoObject:v forKey:key]; }
USER_INFO(fileOperationKind, setFileOperationKind, NSProgressFileOperationKindKey)
USER_INFO(fileURL, setFileURL, NSProgressFileURLKey)
USER_INFO(fileTotalCount, setFileTotalCount, NSProgressFileTotalCountKey)
USER_INFO(fileCompletedCount, setFileCompletedCount, NSProgressFileCompletedCountKey)
USER_INFO(throughput, setThroughput, NSProgressThroughputKey)
USER_INFO(estimatedTimeRemaining, setEstimatedTimeRemaining, NSProgressEstimatedTimeRemainingKey)

/* Publishing shows a file's progress in other programs, such as the Finder;
 * none here listen for it. */
- (void)publish {}
- (void)unpublish {}
- (BOOL)isOld { return NO; }
+ (id)addSubscriberForFileURL:(NSURL *)url withPublishingHandler:(NSProgressPublishingHandler)handler { return [NSObject new]; }
+ (void)removeSubscriber:(id)subscriber {}
- (NSString *)localizedDescription {
    if (_localizedDescription) return _localizedDescription;
    return [NSString stringWithFormat:@"%d%% completed", (int)(self.fractionCompleted * 100)];
}
- (void)setLocalizedDescription:(NSString *)s { _localizedDescription = [s copy]; }
- (NSString *)localizedAdditionalDescription {
    if (_localizedAdditionalDescription) return _localizedAdditionalDescription;
    return _total > 0 ? [NSString stringWithFormat:@"%lld of %lld", _completed, _total] : @"";
}
- (void)setLocalizedAdditionalDescription:(NSString *)s { _localizedAdditionalDescription = [s copy]; }
- (void)becomeCurrentWithPendingUnitCount:(int64_t)unitCount { [currents() addObject:[NSMutableArray arrayWithObjects:self, @(unitCount), nil]]; }
/* Units that no child took are done now. */
- (void)resignCurrent {
    NSMutableArray *current = currents().lastObject;
    if (!current || current[0] != self) [NSException raise:NSInternalInconsistencyException format:@"-[NSProgress resignCurrent]: %@ is not the current progress", self];
    [currents() removeLastObject];
    if (current.count == 2) self.completedUnitCount = _completed + [current[1] longLongValue];
}
- (void)performAsCurrentWithPendingUnitCount:(int64_t)unitCount usingBlock:(void (NS_NOESCAPE ^)(void))work {
    [self becomeCurrentWithPendingUnitCount:unitCount];
    @try {
        work();
    } @finally {
        [self resignCurrent];
    }
}
- (NSString *)description {
    return [NSString stringWithFormat:@"<NSProgress %p> Fraction completed: %.4f / Completed: %lld of %lld", self,
                                      self.fractionCompleted, _completed, _total];
}
@end

NSString *const NSProgressFileOperationKindKey = @"NSProgressFileOperationKindKey";
NSString *const NSProgressFileURLKey = @"NSProgressFileURLKey";
NSString *const NSProgressFileTotalCountKey = @"NSProgressFileTotalCountKey";
NSString *const NSProgressFileCompletedCountKey = @"NSProgressFileCompletedCountKey";
NSString *const NSProgressThroughputKey = @"NSProgressThroughputKey";
NSString *const NSProgressEstimatedTimeRemainingKey = @"NSProgressEstimatedTimeRemainingKey";
NSString *const NSProgressFileOperationKindDownloading = @"NSProgressFileOperationKindDownloading";
NSString *const NSProgressFileOperationKindDecompressingAfterDownloading = @"NSProgressFileOperationKindDecompressingAfterDownloading";
NSString *const NSProgressFileOperationKindReceiving = @"NSProgressFileOperationKindReceiving";
NSString *const NSProgressFileOperationKindUploading = @"NSProgressFileOperationKindUploading";
NSString *const NSProgressFileOperationKindDuplicating = @"NSProgressFileOperationKindDuplicating";
NSString *const NSProgressFileOperationKindCopying = @"NSProgressFileOperationKindCopying";
