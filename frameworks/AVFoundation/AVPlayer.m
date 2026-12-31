/* Players and their items. An item's sound goes through a sample buffer
 * renderer, by the time of the player's synchronizer. An item that cannot be
 * read reaches the failed state, and the player's clock never moves. */
#import "AVHost.h"
#include <math.h>

@implementation NSValue (AVFoundation)
+ (NSValue *)valueWithCMTime:(CMTime)time { return [self valueWithBytes:&time objCType:@encode(CMTime)]; }
+ (NSValue *)valueWithCMTimeRange:(CMTimeRange)range { return [self valueWithBytes:&range objCType:@encode(CMTimeRange)]; }
- (CMTime)CMTimeValue {
    CMTime time = kCMTimeInvalid;
    [self getValue:&time];
    return time;
}
- (CMTimeRange)CMTimeRangeValue {
    CMTimeRange range = {kCMTimeInvalid, kCMTimeInvalid};
    [self getValue:&range];
    return range;
}
@end

@interface AVPlayer ()
- (void)_bn_known:(AVPlayerItem *)item;
- (void)_bn_timesChanged:(AVPlayerItem *)item;
- (CMTimebaseRef)_bn_timebase;
@end
@interface AVPlayerItemTrack ()
- (instancetype)initWithTrack:(AVAssetTrack *)track;
@end
@implementation AVPlayerItemTrack
- (instancetype)initWithTrack:(AVAssetTrack *)track {
    if ((self = [super init])) {
        _assetTrack = track;
        _enabled = YES;
    }
    return self;
}
@end

/* ---- items ------------------------------------------------------------------------ */

@implementation AVPlayerItem {
    AVAsset *_asset;
    AVPlayerItemStatus _status;
    NSError *_error;
    NSArray *_tracks;
    NSMutableArray<AVPlayerItemOutput *> *_outputs;
    __weak AVPlayer *_player;
    BOOL _attached;
    CMTime _forwardEnd;
}
@synthesize reversePlaybackEndTime = _reversePlaybackEndTime, _bn_start = _start;
+ (instancetype)playerItemWithURL:(NSURL *)URL { return [[self alloc] initWithURL:URL]; }
+ (instancetype)playerItemWithAsset:(AVAsset *)asset { return [[self alloc] initWithAsset:asset]; }
+ (instancetype)playerItemWithAsset:(AVAsset *)asset automaticallyLoadedAssetKeys:(NSArray *)keys {
    return [[self alloc] initWithAsset:asset automaticallyLoadedAssetKeys:keys];
}
- (instancetype)initWithURL:(NSURL *)URL { return [self initWithAsset:[AVAsset assetWithURL:URL]]; }
- (instancetype)initWithAsset:(AVAsset *)asset { return [self initWithAsset:asset automaticallyLoadedAssetKeys:nil]; }
- (instancetype)initWithAsset:(AVAsset *)asset automaticallyLoadedAssetKeys:(NSArray *)keys {
    if ((self = [super init])) {
        _asset = asset;
        _tracks = @[];
        _outputs = [NSMutableArray array];
        _forwardEnd = _reversePlaybackEndTime = kCMTimeInvalid;
        _start = kCMTimeZero;
    }
    return self;
}
- (id)copyWithZone:(NSZone *)zone {
    AVPlayerItem *copy = [[AVPlayerItem alloc] initWithAsset:_asset];
    copy.forwardPlaybackEndTime = _forwardEnd;
    copy.reversePlaybackEndTime = _reversePlaybackEndTime;
    return copy;
}
- (CMTime)forwardPlaybackEndTime { return _forwardEnd; }
- (void)setForwardPlaybackEndTime:(CMTime)time {
    _forwardEnd = time;
    [self._bn_current _bn_timesChanged:self];
}
/* Where playing it is over. */
- (CMTime)_bn_end {
    CMTime whole = self.duration;
    return CMTIME_IS_NUMERIC(_forwardEnd) && CMTimeCompare(_forwardEnd, whole) < 0 ? _forwardEnd : whole;
}
/* An item is prepared once a player has it, and what it finds is told later. */
- (void)_bn_attach:(AVPlayer *)player {
    _player = player;
    if (_attached) {
        if (_status) [player _bn_known:self];
        return;
    }
    _attached = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        NSArray *changes = @[ @"error", @"duration", @"tracks", @"loadedTimeRanges", @"seekableTimeRanges", @"playbackBufferEmpty",
                              @"playbackLikelyToKeepUp", @"status" ];
        BOOL good = self->_asset._bn_sound != nil;
        if (!good) changes = @[ @"error", @"status" ];
        for (NSString *key in changes) [self willChangeValueForKey:key];
        if (good) {
            self->_tracks = @[ [[AVPlayerItemTrack alloc] initWithTrack:self->_asset.tracks.firstObject] ];
            self->_status = AVPlayerItemStatusReadyToPlay;
        } else {
            self->_error = self->_asset._bn_failure;
            self->_status = AVPlayerItemStatusFailed;
        }
        for (NSString *key in changes.reverseObjectEnumerator) [self didChangeValueForKey:key];
        [self->_player _bn_known:self];
    });
}
- (AVPlayer *)_bn_current {
    AVPlayer *player = _player;
    return player.currentItem == self ? player : nil;
}
- (AVPlayerItemStatus)status { return _status; }
- (NSError *)error { return _error; }
- (AVAsset *)asset { return _asset; }
- (NSArray *)tracks { return _tracks; }
- (CMTime)duration { return _status == AVPlayerItemStatusReadyToPlay ? _asset.duration : kCMTimeIndefinite; }
- (CMTime)currentTime { return self._bn_current ? self._bn_current.currentTime : kCMTimeZero; }
- (CMTimebaseRef)timebase { return _status == AVPlayerItemStatusReadyToPlay ? self._bn_current._bn_timebase : NULL; }
- (CGSize)presentationSize { return CGSizeMake(0, 0); }
- (NSArray *)loadedTimeRanges {
    return _status == AVPlayerItemStatusReadyToPlay ? @[ [NSValue valueWithCMTimeRange:(CMTimeRange){kCMTimeZero, self.duration}] ] : @[];
}
- (NSArray *)seekableTimeRanges { return self.loadedTimeRanges; }
- (BOOL)isPlaybackLikelyToKeepUp { return _status == AVPlayerItemStatusReadyToPlay; }
- (BOOL)isPlaybackBufferFull { return NO; }
- (BOOL)isPlaybackBufferEmpty { return _status != AVPlayerItemStatusReadyToPlay; }
- (void)seekToTime:(CMTime)time completionHandler:(void (^)(BOOL))handler {
    AVPlayer *player = self._bn_current;
    if (player) [player seekToTime:time completionHandler:handler];
    else if (handler) dispatch_async(dispatch_get_main_queue(), ^{ handler(NO); });
}
- (void)cancelPendingSeeks {} /* a seek is done at once */
- (NSArray *)outputs {
    @synchronized(self) { return [_outputs copy]; }
}
- (void)addOutput:(AVPlayerItemOutput *)output {
    if (!output || output._bn_item) [NSException raise:NSInvalidArgumentException format:@"*** -[AVPlayerItem addOutput:] the output is nil or belongs to an item"];
    @synchronized(self) { [_outputs addObject:output]; }
    output._bn_item = self;
}
- (void)removeOutput:(AVPlayerItemOutput *)output {
    @synchronized(self) {
        if (![_outputs containsObject:output]) return;
        [_outputs removeObjectIdenticalTo:output];
    }
    output._bn_item = nil;
}
@end

/* ---- players ------------------------------------------------------------------------- */

@implementation AVPlayer {
    AVPlayerItem *_item;
    AVSampleBufferRenderSynchronizer *_synchronizer;
    AVSampleBufferAudioRenderer *_renderer;
    dispatch_queue_t _feeding;
    NSUInteger _turn; /* what was asked for before a seek is not enqueued after it */
    float _rate;
    id _end;
}
@synthesize volume = _volume, muted = _muted, actionAtItemEnd = _actionAtItemEnd;
+ (instancetype)playerWithURL:(NSURL *)URL { return [[self alloc] initWithURL:URL]; }
+ (instancetype)playerWithPlayerItem:(AVPlayerItem *)item { return [[self alloc] initWithPlayerItem:item]; }
- (instancetype)init {
    if ((self = [super init])) {
        _volume = 1;
        _actionAtItemEnd = AVPlayerActionAtItemEndPause;
        _automaticallyWaitsToMinimizeStalling = _preventsDisplaySleepDuringVideoPlayback = _allowsExternalPlayback = YES;
        _synchronizer = [AVSampleBufferRenderSynchronizer new];
        _feeding = dispatch_queue_create("AVPlayer", NULL);
    }
    return self;
}
- (instancetype)initWithURL:(NSURL *)URL { return [self initWithPlayerItem:[AVPlayerItem playerItemWithURL:URL]]; }
- (instancetype)initWithPlayerItem:(AVPlayerItem *)item {
    if ((self = [self init])) {
        _item = item;
        [item _bn_attach:self];
    }
    return self;
}
- (void)dealloc {
    [_renderer stopRequestingMediaData];
    dispatch_release(_feeding);
}
- (AVPlayerItem *)currentItem {
    @synchronized(self) { return _item; }
}
- (CMTimebaseRef)_bn_timebase { return _synchronizer.timebase; }
- (void)replaceCurrentItemWithPlayerItem:(AVPlayerItem *)item {
    if (item == self.currentItem) return;
    [self willChangeValueForKey:@"currentItem"];
    @synchronized(self) {
        _turn++;
        [_renderer stopRequestingMediaData];
        [_renderer flush];
        if (_end) [_synchronizer removeTimeObserver:_end];
        _end = nil;
        [_synchronizer setRate:0 time:item ? item._bn_start : kCMTimeZero];
        _item = item;
    }
    [self didChangeValueForKey:@"currentItem"];
    if (!item && _rate) self.rate = 0;
    [item _bn_attach:self];
}
/* What came of the current item. */
- (void)_bn_known:(AVPlayerItem *)item {
    BOOL failed = item.status == AVPlayerItemStatusFailed;
    @synchronized(self) {
        if (item != _item || _end) return;
        __weak AVPlayer *player = self;
        __weak AVPlayerItem *one = item;
        if (!failed)
            _end = [_synchronizer addBoundaryTimeObserverForTimes:@[ [NSValue valueWithCMTime:item._bn_end] ] queue:NULL
                                                       usingBlock:^{ [player _bn_ended:one]; }];
    }
    if (_rate) self.rate = failed ? 0 : _rate;
}
/* The item ends elsewhere from now on. */
- (void)_bn_timesChanged:(AVPlayerItem *)item {
    @synchronized(self) {
        if (item != _item || !_end) return;
        [_synchronizer removeTimeObserver:_end];
        _end = nil;
    }
    [self _bn_known:item];
}
- (void)_bn_ended:(AVPlayerItem *)item {
    if (!item || item != self.currentItem || CMTimeCompare(_synchronizer.currentTime, item._bn_end) < 0) return;
    if (_rate && _renderer && !_renderer._bn_isPlayedOut) { /* the output takes its sound in pieces */
        __weak AVPlayer *player = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ [player _bn_ended:item]; });
        return;
    }
    BOOL advances = _actionAtItemEnd == AVPlayerActionAtItemEndAdvance;
    if (_actionAtItemEnd == AVPlayerActionAtItemEndPause) {
        self.rate = 0;
        [_synchronizer setRate:0 time:item._bn_end];
    }
    [NSNotificationCenter.defaultCenter postNotificationName:AVPlayerItemDidPlayToEndTimeNotification object:item];
    if (advances && item == self.currentItem) [self _bn_advance];
}
- (void)_bn_advance {}
- (AVPlayerActionAtItemEnd)actionAtItemEnd { return _actionAtItemEnd; }
- (void)setActionAtItemEnd:(AVPlayerActionAtItemEnd)action {
    if (action == AVPlayerActionAtItemEndAdvance && ![self isKindOfClass:AVQueuePlayer.class])
        [NSException raise:NSInvalidArgumentException format:@"*** -[AVPlayer setActionAtItemEnd:] only a queue player can advance"];
    _actionAtItemEnd = action;
}
/* The rest of the item cannot be decoded. */
- (void)_bn_broke:(AVPlayerItem *)item {
    if (!item || item != self.currentItem) return;
    self.rate = 0;
    [NSNotificationCenter.defaultCenter postNotificationName:AVPlayerItemFailedToPlayToEndTimeNotification object:item
                                                    userInfo:@{AVPlayerItemFailedToPlayToEndTimeErrorKey : BNDamaged()}];
}
/* Plays from a time; the lock is held. */
- (void)_bn_playFrom:(CMTime)time {
    BNSoundFile *sound = _item.asset._bn_sound;
    [_synchronizer setRate:0 time:time];
    if (!_renderer) {
        _renderer = [AVSampleBufferAudioRenderer new];
        _renderer.volume = _volume;
        _renderer.muted = _muted;
        [_synchronizer addRenderer:_renderer];
    }
    [_renderer stopRequestingMediaData];
    [_renderer flush];
    NSUInteger turn = ++_turn;
    BNSoundReader *reader = [[BNSoundReader alloc] initWithFile:sound stored:NO from:(int64_t)(CMTimeGetSeconds(time) * sound.format.mSampleRate) to:MIN(sound.frames, (int64_t)llround(CMTimeGetSeconds(_item._bn_end) * sound.format.mSampleRate))];
    __weak AVPlayer *weak = self;
    __weak AVPlayerItem *item = _item;
    [_renderer requestMediaDataWhenReadyOnQueue:_feeding usingBlock:^{
        AVPlayer *player = weak;
        if (!player) return;
        @synchronized(player) {
            if (player->_turn != turn) return;
            while (player->_renderer.isReadyForMoreMediaData) {
                CMSampleBufferRef samples = [reader newSamples:4096];
                if (!samples) {
                    [player->_renderer stopRequestingMediaData];
                    if (!reader || reader.failed) dispatch_async(dispatch_get_main_queue(), ^{ [player _bn_broke:item]; });
                    return;
                }
                [player->_renderer enqueueSampleBuffer:samples];
                CFRelease(samples);
            }
        }
    }];
    [_synchronizer setRate:_rate];
}
/* The player itself is in order; it is each item that cannot be played. */
- (AVPlayerStatus)status { return AVPlayerStatusReadyToPlay; }
- (NSError *)error { return nil; }
- (AVPlayerTimeControlStatus)timeControlStatus {
    @synchronized(self) {
        if (!_rate) return AVPlayerTimeControlStatusPaused;
        return _item.status == AVPlayerItemStatusReadyToPlay ? AVPlayerTimeControlStatusPlaying : AVPlayerTimeControlStatusWaitingToPlayAtSpecifiedRate;
    }
}
- (float)rate { return _rate; }
/* Asking for a rate that cannot be had gets a notification that it is still 0. */
+ (BOOL)automaticallyNotifiesObserversForKey:(NSString *)key {
    return ![key isEqualToString:@"rate"] && [super automaticallyNotifiesObserversForKey:key];
}
- (void)setRate:(float)rate {
    [self willChangeValueForKey:@"rate"];
    [self willChangeValueForKey:@"timeControlStatus"];
    @synchronized(self) {
        BOOL ready = _item.status == AVPlayerItemStatusReadyToPlay;
        if (!_item || _item.status == AVPlayerItemStatusFailed || rate < 0) rate = 0; /* nothing plays backwards */
        if (ready && CMTimeCompare(self.currentTime, _item._bn_end) >= 0) rate = 0;
        _rate = rate;
        if (ready && rate && !CMTimebaseGetRate(_synchronizer.timebase)) [self _bn_playFrom:self.currentTime];
        else if (ready || !rate) [_synchronizer setRate:rate];
    }
    [self didChangeValueForKey:@"timeControlStatus"];
    [self didChangeValueForKey:@"rate"];
}
- (void)play { self.rate = 1; }
- (void)pause { self.rate = 0; }
- (float)volume { return _volume; }
- (void)setVolume:(float)volume {
    @synchronized(self) { _renderer.volume = _volume = volume; }
}
- (BOOL)isMuted { return _muted; }
- (void)setMuted:(BOOL)muted {
    @synchronized(self) { _renderer.muted = _muted = muted; }
}
- (CMTime)currentTime {
    @synchronized(self) {
        if (!_item || _item.status == AVPlayerItemStatusFailed) return kCMTimeZero;
        CMTime time = _synchronizer.currentTime;
        BOOL over = _item.status == AVPlayerItemStatusReadyToPlay && CMTimeCompare(time, _item._bn_end) > 0;
        return over ? _item._bn_end : time;
    }
}
- (void)seekToTime:(CMTime)time { [self seekToTime:time completionHandler:nil]; }
- (void)seekToTime:(CMTime)time completionHandler:(void (^)(BOOL))handler {
    BOOL can = NO, ended = NO;
    AVPlayerItem *item;
    @synchronized(self) {
        item = _item;
        if (item && item.status != AVPlayerItemStatusFailed && CMTIME_IS_VALID(time)) {
            can = YES;
            if (CMTimeCompare(time, kCMTimeZero) < 0) time = kCMTimeZero;
            if (item.status == AVPlayerItemStatusReadyToPlay && CMTimeCompare(time, item._bn_end) >= 0) {
                time = item._bn_end;
                ended = _rate > 0;
            }
            if (_rate && !ended && item.status == AVPlayerItemStatusReadyToPlay) [self _bn_playFrom:time];
            else [_synchronizer setRate:0 time:time];
        }
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        if (can) [NSNotificationCenter.defaultCenter postNotificationName:AVPlayerItemTimeJumpedNotification object:item];
        if (ended) [self _bn_ended:item];
        if (handler) handler(can);
    });
}
- (void)seekToTime:(CMTime)time toleranceBefore:(CMTime)before toleranceAfter:(CMTime)after { [self seekToTime:time completionHandler:nil]; }
- (void)seekToTime:(CMTime)time toleranceBefore:(CMTime)before toleranceAfter:(CMTime)after
    completionHandler:(void (^)(BOOL))handler {
    [self seekToTime:time completionHandler:handler];
}
- (id)addPeriodicTimeObserverForInterval:(CMTime)interval queue:(dispatch_queue_t)queue
                              usingBlock:(void (^)(CMTime))block {
    return [_synchronizer addPeriodicTimeObserverForInterval:interval queue:queue usingBlock:block];
}
- (id)addBoundaryTimeObserverForTimes:(NSArray *)times queue:(dispatch_queue_t)queue usingBlock:(void (^)(void))block {
    return [_synchronizer addBoundaryTimeObserverForTimes:times queue:queue usingBlock:block];
}
- (void)removeTimeObserver:(id)observer { [_synchronizer removeTimeObserver:observer]; }
@end
