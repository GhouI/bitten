/* A player for several items in turn, and what keeps one item going round. */
#import "AVHost.h"

@interface AVPlayerLooper ()
- (void)_bn_left:(AVPlayerItem *)item;
@end

@implementation AVQueuePlayer {
    NSMutableArray<AVPlayerItem *> *_waiting; /* those after the current one */
    __weak AVPlayerLooper *_looper;
}
+ (instancetype)queuePlayerWithItems:(NSArray *)items { return [[self alloc] initWithItems:items]; }
- (instancetype)init {
    if ((self = [super init])) {
        _waiting = [NSMutableArray array];
        self.actionAtItemEnd = AVPlayerActionAtItemEndAdvance;
    }
    return self;
}
- (instancetype)initWithItems:(NSArray *)items {
    if ([NSSet setWithArray:items].count != items.count)
        [NSException raise:NSInvalidArgumentException format:@"*** -[AVQueuePlayer initWithItems:] an item is there twice"];
    if ((self = [self initWithPlayerItem:items.firstObject]) && items.count > 1)
        [_waiting addObjectsFromArray:[items subarrayWithRange:NSMakeRange(1, items.count - 1)]];
    return self;
}
- (NSArray *)items {
    @synchronized(self) {
        AVPlayerItem *current = self.currentItem;
        return current ? [@[ current ] arrayByAddingObjectsFromArray:_waiting] : @[];
    }
}
- (void)replaceCurrentItemWithPlayerItem:(AVPlayerItem *)item {
    @synchronized(self) {
        if (item) [_waiting removeObjectIdenticalTo:item];
    }
    [super replaceCurrentItemWithPlayerItem:item];
}
- (void)_bn_advance {
    AVPlayerItem *next, *before = self.currentItem;
    @synchronized(self) { next = _waiting.firstObject; }
    [self replaceCurrentItemWithPlayerItem:next];
    [_looper _bn_left:before];
}
- (void)advanceToNextItem { [self _bn_advance]; }
- (BOOL)canInsertItem:(AVPlayerItem *)item afterItem:(AVPlayerItem *)after {
    NSArray *items = self.items;
    return item && ![items containsObject:item] && (!after || [items containsObject:after]);
}
/* After nothing means at the end. */
- (void)insertItem:(AVPlayerItem *)item afterItem:(AVPlayerItem *)after {
    if (![self canInsertItem:item afterItem:after])
        [NSException raise:NSInvalidArgumentException format:@"*** -[AVQueuePlayer insertItem:afterItem:] the item is in the queue, or the other is not"];
    BOOL first;
    @synchronized(self) {
        first = !self.currentItem;
        if (!first) {
            NSUInteger at = !after ? _waiting.count : after == self.currentItem ? 0 : [_waiting indexOfObjectIdenticalTo:after] + 1;
            [_waiting insertObject:item atIndex:at];
        }
    }
    if (first) [self replaceCurrentItemWithPlayerItem:item];
}
- (void)removeItem:(AVPlayerItem *)item {
    if (item && item == self.currentItem) return [self _bn_advance];
    @synchronized(self) { [_waiting removeObjectIdenticalTo:item]; }
}
- (void)removeAllItems {
    @synchronized(self) { [_waiting removeAllObjects]; }
    [self replaceCurrentItemWithPlayerItem:nil];
}
- (void)_bn_setLooper:(AVPlayerLooper *)looper { _looper = looper; }
@end

@implementation AVPlayerLooper {
    AVQueuePlayer *_player;
    AVPlayerActionAtItemEnd _action; /* the player's own */
}
+ (instancetype)playerLooperWithPlayer:(AVQueuePlayer *)player templateItem:(AVPlayerItem *)item {
    return [self playerLooperWithPlayer:player templateItem:item timeRange:(CMTimeRange){kCMTimeInvalid, kCMTimeInvalid}];
}
+ (instancetype)playerLooperWithPlayer:(AVQueuePlayer *)player templateItem:(AVPlayerItem *)item timeRange:(CMTimeRange)range {
    return [[self alloc] initWithPlayer:player templateItem:item timeRange:range];
}
- (instancetype)initWithPlayer:(AVQueuePlayer *)player templateItem:(AVPlayerItem *)item timeRange:(CMTimeRange)range {
    BOOL whole = !CMTIME_IS_VALID(range.start) || !CMTIME_IS_VALID(range.duration);
    if (!player || !item || (!whole && (CMTimeCompare(range.start, kCMTimeZero) < 0 || CMTimeCompare(range.duration, kCMTimeZero) <= 0)))
        [NSException raise:NSInvalidArgumentException format:@"*** -[AVPlayerLooper initWithPlayer:templateItem:timeRange:] no player, no item, or a wrong time range"];
    if ((self = [super init])) {
        _player = player;
        _action = player.actionAtItemEnd;
        _loopingPlayerItems = @[ [item copy], [item copy], [item copy] ];
        for (AVPlayerItem *one in _loopingPlayerItems) {
            if (!whole) {
                one._bn_start = range.start;
                one.forwardPlaybackEndTime = CMTimeAdd(range.start, range.duration);
            }
        }
        player.actionAtItemEnd = AVPlayerActionAtItemEndAdvance;
        [player _bn_setLooper:self];
        [_loopingPlayerItems.firstObject addObserver:self forKeyPath:@"status" options:NSKeyValueObservingOptionInitial context:NULL];
        [player removeAllItems];
        for (AVPlayerItem *one in _loopingPlayerItems) [player insertItem:one afterItem:nil];
    }
    return self;
}
- (void)dealloc { [_loopingPlayerItems.firstObject removeObserver:self forKeyPath:@"status"]; }
- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    AVPlayerItem *item = object;
    if (_status != AVPlayerLooperStatusUnknown || item.status == AVPlayerItemStatusUnknown) return;
    if (item.status == AVPlayerItemStatusFailed) {
        [self willChangeValueForKey:@"error"];
        _error = item.error;
        [self didChangeValueForKey:@"error"];
    }
    [self _bn_become:_error ? AVPlayerLooperStatusFailed : AVPlayerLooperStatusReady];
}
- (void)_bn_become:(AVPlayerLooperStatus)status {
    [self willChangeValueForKey:@"status"];
    _status = status;
    [self didChangeValueForKey:@"status"];
}
/* The player went on from an item to the next: it comes round again. */
- (void)_bn_left:(AVPlayerItem *)item {
    if (_status != AVPlayerLooperStatusReady || ![_loopingPlayerItems containsObject:item]) return;
    if ([_player canInsertItem:item afterItem:nil]) [_player insertItem:item afterItem:nil];
    [self willChangeValueForKey:@"loopCount"];
    _loopCount++;
    [self didChangeValueForKey:@"loopCount"];
}
- (void)disableLooping {
    if (_status == AVPlayerLooperStatusCancelled) return;
    [self _bn_become:AVPlayerLooperStatusCancelled];
    [_player _bn_setLooper:nil];
    for (AVPlayerItem *item in _loopingPlayerItems)
        if (item != _player.currentItem) [_player removeItem:item];
    _player.actionAtItemEnd = _action;
}
@end
