/* AVFoundation (sdk/include/AVFoundation/AVFoundation.h).
 *
 * There are no audio or video decoders, so nothing here can play a file, and
 * nothing claims to: an asset loads its values asynchronously and turns out
 * not to be playable, an item reaches the failed state with
 * AVErrorDecoderNotFound, and the player's clock never moves. */
#import <AVFoundation/AVFoundation.h>

#define STRING(name, value) NSString *const name = value
STRING(AVMediaTypeVideo, @"vide");
STRING(AVMediaTypeAudio, @"soun");
STRING(AVMediaTypeText, @"text");
STRING(AVMediaTypeClosedCaption, @"clcp");
STRING(AVMediaTypeSubtitle, @"sbtl");
STRING(AVMediaTypeTimecode, @"tmcd");
STRING(AVMediaTypeMetadata, @"meta");
STRING(AVMediaTypeMuxed, @"muxx");
STRING(AVLayerVideoGravityResize, @"AVLayerVideoGravityResize");
STRING(AVLayerVideoGravityResizeAspect, @"AVLayerVideoGravityResizeAspect");
STRING(AVLayerVideoGravityResizeAspectFill, @"AVLayerVideoGravityResizeAspectFill");
STRING(AVFoundationErrorDomain, @"AVFoundationErrorDomain");
STRING(AVURLAssetPreferPreciseDurationAndTimingKey, @"AVURLAssetPreferPreciseDurationAndTimingKey");
STRING(AVPlayerItemDidPlayToEndTimeNotification, @"AVPlayerItemDidPlayToEndTimeNotification");
STRING(AVPlayerItemFailedToPlayToEndTimeNotification, @"AVPlayerItemFailedToPlayToEndTimeNotification");
STRING(AVPlayerItemTimeJumpedNotification, @"AVPlayerItemTimeJumpedNotification");
STRING(AVPlayerItemPlaybackStalledNotification, @"AVPlayerItemPlaybackStalledNotification");
STRING(AVPlayerItemNewAccessLogEntryNotification, @"AVPlayerItemNewAccessLogEntryNotification");
STRING(AVPlayerItemNewErrorLogEntryNotification, @"AVPlayerItemNewErrorLogEntryNotification");
STRING(AVPlayerItemFailedToPlayToEndTimeErrorKey, @"AVPlayerItemFailedToPlayToEndTimeErrorKey");
STRING(AVSampleBufferDisplayLayerFailedToDecodeNotification, @"AVSampleBufferDisplayLayerFailedToDecodeNotification");
STRING(AVSampleBufferDisplayLayerFailedToDecodeNotificationErrorKey,
       @"AVSampleBufferDisplayLayerFailedToDecodeNotificationErrorKey");

static NSError *no_decoder(void) {
    return [NSError errorWithDomain:AVFoundationErrorDomain code:AVErrorDecoderNotFound
                           userInfo:@{NSLocalizedDescriptionKey : @"Cannot Decode",
                                      NSLocalizedFailureReasonErrorKey : @"The decoder required for this media cannot be found."}];
}

/* ---- assets ------------------------------------------------------------------ */

@interface AVAsset ()
- (nullable NSError *)_bn_failure;
@end

@implementation AVAsset {
    NSMutableSet<NSString *> *_loaded;
}
+ (instancetype)assetWithURL:(NSURL *)URL { return (id)[AVURLAsset URLAssetWithURL:URL options:nil]; }
- (instancetype)init {
    if ((self = [super init])) _loaded = [NSMutableSet set];
    return self;
}
- (id)copyWithZone:(NSZone *)zone { return self; } /* immutable */
- (NSError *)_bn_failure { return no_decoder(); }
- (CMTime)duration { return kCMTimeZero; }
- (float)preferredRate { return 1; }
- (float)preferredVolume { return 1; }
- (CGAffineTransform)preferredTransform { return CGAffineTransformMake(1, 0, 0, 1, 0, 0); }
- (NSArray *)tracks { return @[]; }
- (NSArray *)metadata { return @[]; }
- (NSArray *)commonMetadata { return @[]; }
- (NSArray *)availableMetadataFormats { return @[]; }
- (NSArray *)availableChapterLocales { return @[]; }
- (BOOL)isPlayable { return NO; }
- (BOOL)isExportable { return NO; }
- (BOOL)isReadable { return NO; }
- (BOOL)isComposable { return NO; }
- (BOOL)hasProtectedContent { return NO; }
- (BOOL)providesPreciseDurationAndTiming { return NO; }
- (AVAssetTrack *)trackWithTrackID:(int32_t)trackID { return nil; }
- (NSArray *)tracksWithMediaType:(AVMediaType)type { return @[]; }
- (NSArray *)tracksWithMediaCharacteristic:(NSString *)characteristic { return @[]; }

/* The questions with a yes or no answer have one. Anything that would have to
 * be read out of the file fails. */
- (AVKeyValueStatus)statusOfValueForKey:(NSString *)key error:(NSError **)error {
    if (error) *error = nil;
    @synchronized(self) {
        if (![_loaded containsObject:key]) return AVKeyValueStatusUnknown;
    }
    NSError *failure = self._bn_failure;
    if (failure.code == AVErrorDecoderNotFound &&
        [@[ @"playable", @"exportable", @"readable", @"composable", @"hasProtectedContent" ] containsObject:key])
        return AVKeyValueStatusLoaded;
    if (error) *error = failure;
    return AVKeyValueStatusFailed;
}
- (void)loadValuesAsynchronouslyForKeys:(NSArray<NSString *> *)keys completionHandler:(void (^)(void))handler {
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        @synchronized(self) { [self->_loaded addObjectsFromArray:keys]; }
        if (handler) handler();
    });
}
- (void)cancelLoading {}
@end

@implementation AVURLAsset {
    NSURL *_URL;
}
+ (instancetype)URLAssetWithURL:(NSURL *)URL options:(NSDictionary *)options {
    return [[self alloc] initWithURL:URL options:options];
}
- (instancetype)initWithURL:(NSURL *)URL options:(NSDictionary *)options {
    if (!URL) [NSException raise:NSInvalidArgumentException format:@"*** -[AVURLAsset initWithURL:options:]: URL is nil"];
    if ((self = [super init])) _URL = [URL copy];
    return self;
}
- (NSURL *)URL { return _URL; }
- (NSError *)_bn_failure {
    if (_URL.isFileURL && ![NSFileManager.defaultManager fileExistsAtPath:_URL.path])
        return [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorFileDoesNotExist
                               userInfo:@{NSURLErrorKey : _URL,
                                          NSLocalizedDescriptionKey : @"The requested URL was not found on this server."}];
    return no_decoder();
}
+ (NSArray *)audiovisualTypes { return @[]; }
+ (NSArray *)audiovisualMIMETypes { return @[]; }
+ (BOOL)isPlayableExtendedMIMEType:(NSString *)type { return NO; }
- (NSString *)description { return [NSString stringWithFormat:@"<%@: %p, URL = %@>", self.class, self, _URL]; }
@end

/* ---- player items and players ---------------------------------------------------- */

@implementation AVPlayerItem {
    AVAsset *_asset;
    AVPlayerItemStatus _status;
    NSError *_error;
    BOOL _attached;
}
+ (instancetype)playerItemWithURL:(NSURL *)URL { return [[self alloc] initWithURL:URL]; }
+ (instancetype)playerItemWithAsset:(AVAsset *)asset { return [[self alloc] initWithAsset:asset]; }
+ (instancetype)playerItemWithAsset:(AVAsset *)asset automaticallyLoadedAssetKeys:(NSArray *)keys {
    return [[self alloc] initWithAsset:asset automaticallyLoadedAssetKeys:keys];
}
- (instancetype)initWithURL:(NSURL *)URL { return [self initWithAsset:[AVAsset assetWithURL:URL]]; }
- (instancetype)initWithAsset:(AVAsset *)asset { return [self initWithAsset:asset automaticallyLoadedAssetKeys:nil]; }
- (instancetype)initWithAsset:(AVAsset *)asset automaticallyLoadedAssetKeys:(NSArray *)keys {
    if ((self = [super init])) _asset = asset;
    return self;
}
- (id)copyWithZone:(NSZone *)zone { return [[AVPlayerItem alloc] initWithAsset:_asset]; }
/* An item is prepared once a player has it, and what it finds is told later. */
- (void)_bn_attach {
    if (_attached) return;
    _attached = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        [self willChangeValueForKey:@"error"];
        [self willChangeValueForKey:@"status"];
        self->_error = self->_asset._bn_failure;
        self->_status = AVPlayerItemStatusFailed;
        [self didChangeValueForKey:@"status"];
        [self didChangeValueForKey:@"error"];
    });
}
- (AVPlayerItemStatus)status { return _status; }
- (NSError *)error { return _error; }
- (AVAsset *)asset { return _asset; }
- (NSArray *)tracks { return @[]; }
- (CMTime)duration { return kCMTimeIndefinite; }
- (CMTime)currentTime { return kCMTimeZero; }
- (CGSize)presentationSize { return CGSizeMake(0, 0); }
- (NSArray *)loadedTimeRanges { return @[]; }
- (NSArray *)seekableTimeRanges { return @[]; }
- (BOOL)isPlaybackLikelyToKeepUp { return NO; }
- (BOOL)isPlaybackBufferFull { return NO; }
- (BOOL)isPlaybackBufferEmpty { return YES; }
- (void)seekToTime:(CMTime)time completionHandler:(void (^)(BOOL))handler {
    if (handler) dispatch_async(dispatch_get_main_queue(), ^{ handler(NO); });
}
- (void)cancelPendingSeeks {}
@end

@implementation AVPlayer {
    AVPlayerItem *_item;
}
+ (instancetype)playerWithURL:(NSURL *)URL { return [[self alloc] initWithURL:URL]; }
+ (instancetype)playerWithPlayerItem:(AVPlayerItem *)item { return [[self alloc] initWithPlayerItem:item]; }
- (instancetype)init {
    if ((self = [super init])) {
        _volume = 1;
        _actionAtItemEnd = AVPlayerActionAtItemEndPause;
        _automaticallyWaitsToMinimizeStalling = _preventsDisplaySleepDuringVideoPlayback = _allowsExternalPlayback = YES;
    }
    return self;
}
- (instancetype)initWithURL:(NSURL *)URL { return [self initWithPlayerItem:[AVPlayerItem playerItemWithURL:URL]]; }
- (instancetype)initWithPlayerItem:(AVPlayerItem *)item {
    if ((self = [self init])) {
        _item = item;
        [item _bn_attach];
    }
    return self;
}
- (AVPlayerItem *)currentItem { return _item; }
- (void)replaceCurrentItemWithPlayerItem:(AVPlayerItem *)item {
    if (item == _item) return;
    [self willChangeValueForKey:@"currentItem"];
    _item = item;
    [self didChangeValueForKey:@"currentItem"];
    [item _bn_attach];
}
/* The player itself is in order; it is each item that cannot be played. */
- (AVPlayerStatus)status { return AVPlayerStatusReadyToPlay; }
- (NSError *)error { return nil; }
- (AVPlayerTimeControlStatus)timeControlStatus { return AVPlayerTimeControlStatusPaused; }
- (float)rate { return 0; }
/* Asking for a rate gets a notification that it is still 0. */
+ (BOOL)automaticallyNotifiesObserversForKey:(NSString *)key {
    return ![key isEqualToString:@"rate"] && [super automaticallyNotifiesObserversForKey:key];
}
- (void)setRate:(float)rate {
    [self willChangeValueForKey:@"rate"];
    [self didChangeValueForKey:@"rate"];
}
- (void)play { self.rate = 1; }
- (void)pause { self.rate = 0; }
- (CMTime)currentTime { return _item ? _item.currentTime : kCMTimeZero; }
- (void)seekToTime:(CMTime)time {}
- (void)seekToTime:(CMTime)time completionHandler:(void (^)(BOOL))handler {
    if (handler) dispatch_async(dispatch_get_main_queue(), ^{ handler(NO); });
}
- (void)seekToTime:(CMTime)time toleranceBefore:(CMTime)before toleranceAfter:(CMTime)after {}
- (void)seekToTime:(CMTime)time toleranceBefore:(CMTime)before toleranceAfter:(CMTime)after
    completionHandler:(void (^)(BOOL))handler {
    [self seekToTime:time completionHandler:handler];
}
/* Time does not pass, so an observer is never called. */
- (id)addPeriodicTimeObserverForInterval:(CMTime)interval queue:(dispatch_queue_t)queue
                              usingBlock:(void (^)(CMTime))block {
    return [NSObject new];
}
- (id)addBoundaryTimeObserverForTimes:(NSArray *)times queue:(dispatch_queue_t)queue usingBlock:(void (^)(void))block {
    return [NSObject new];
}
- (void)removeTimeObserver:(id)observer {}
@end

/* ---- layers -------------------------------------------------------------------------- */

static NSString *contents_gravity(NSString *video) {
    if ([video isEqualToString:AVLayerVideoGravityResize]) return kCAGravityResize;
    if ([video isEqualToString:AVLayerVideoGravityResizeAspectFill]) return kCAGravityResizeAspectFill;
    return kCAGravityResizeAspect;
}

@implementation AVPlayerLayer {
    AVLayerVideoGravity _videoGravity;
}
+ (AVPlayerLayer *)playerLayerWithPlayer:(AVPlayer *)player {
    AVPlayerLayer *layer = [self layer];
    layer.player = player;
    return layer;
}
- (AVLayerVideoGravity)videoGravity { return _videoGravity ?: AVLayerVideoGravityResizeAspect; }
- (void)setVideoGravity:(AVLayerVideoGravity)gravity {
    _videoGravity = [gravity copy];
    self.contentsGravity = contents_gravity(gravity);
}
- (BOOL)isReadyForDisplay { return NO; }
- (CGRect)videoRect { return CGRectMake(0, 0, 0, 0); }
@end

/* Shows each frame when its time comes, by the host clock, or at once if its
 * attachments say so. */
@interface AVSampleBufferVideoRenderer ()
- (instancetype)initWithLayer:(AVSampleBufferDisplayLayer *)layer;
@end
@implementation AVSampleBufferVideoRenderer {
    __weak AVSampleBufferDisplayLayer *_layer;
    AVQueuedSampleBufferRenderingStatus _status;
    NSError *_error;
    NSUInteger _generation; /* frames enqueued before a flush are not shown */
}
- (instancetype)initWithLayer:(AVSampleBufferDisplayLayer *)layer {
    if ((self = [super init])) _layer = layer;
    return self;
}
- (AVQueuedSampleBufferRenderingStatus)status { return _status; }
- (NSError *)error { return _error; }
- (BOOL)requiresFlushToResumeDecoding { return _status == AVQueuedSampleBufferRenderingStatusFailed; }
- (BOOL)isReadyForMoreMediaData { return _status != AVQueuedSampleBufferRenderingStatusFailed; }
- (void)_bn_setStatus:(AVQueuedSampleBufferRenderingStatus)status error:(NSError *)error {
    if (status == _status && error == _error) return;
    id layer = _layer;
    for (id object in layer ? @[ self, layer ] : @[ self ]) {
        [object willChangeValueForKey:@"error"];
        [object willChangeValueForKey:@"status"];
    }
    _status = status;
    _error = error;
    for (id object in layer ? @[ self, layer ] : @[ self ]) {
        [object didChangeValueForKey:@"status"];
        [object didChangeValueForKey:@"error"];
    }
    if (status == AVQueuedSampleBufferRenderingStatusFailed && layer)
        [NSNotificationCenter.defaultCenter
            postNotificationName:AVSampleBufferDisplayLayerFailedToDecodeNotification object:layer
                        userInfo:@{AVSampleBufferDisplayLayerFailedToDecodeNotificationErrorKey : error}];
}
static BOOL marked(CMSampleBufferRef buffer, CFStringRef key) {
    CFArrayRef list = CMSampleBufferGetSampleAttachmentsArray(buffer, 0);
    CFTypeRef value = list && CFArrayGetCount(list) ? CFDictionaryGetValue(CFArrayGetValueAtIndex(list, 0), key) : NULL;
    return value && CFEqual(value, kCFBooleanTrue);
}
- (void)enqueueSampleBuffer:(CMSampleBufferRef)buffer {
    if (!buffer || !CMSampleBufferIsValid(buffer) || _status == AVQueuedSampleBufferRenderingStatusFailed) return;
    CVImageBufferRef frame = CMSampleBufferGetImageBuffer(buffer);
    CGImageRef picture = NULL;
    if (!frame || VTCreateCGImageFromCVPixelBuffer(frame, NULL, &picture)) { /* compressed, or an unknown format */
        [self _bn_setStatus:AVQueuedSampleBufferRenderingStatusFailed error:no_decoder()];
        return;
    }
    [self _bn_setStatus:AVQueuedSampleBufferRenderingStatusRendering error:nil];
    id contents = (__bridge_transfer id)picture;
    if (marked(buffer, kCMSampleAttachmentKey_DoNotDisplay)) return;
    double wait = 0;
    CMTime due = CMSampleBufferGetOutputPresentationTimeStamp(buffer);
    if (!marked(buffer, kCMSampleAttachmentKey_DisplayImmediately) && CMTIME_IS_NUMERIC(due))
        wait = CMTimeGetSeconds(due) - CMTimeGetSeconds(CMClockGetTime(CMClockGetHostTimeClock()));
    if (wait <= 0 && NSThread.isMainThread) {
        _layer.contents = contents;
        return;
    }
    NSUInteger generation = _generation;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, wait > 0 ? (int64_t)(wait * 1e9) : 0), dispatch_get_main_queue(), ^{
        if (generation == self->_generation) self->_layer.contents = contents;
    });
}
- (void)flush {
    _generation++;
    [self _bn_setStatus:AVQueuedSampleBufferRenderingStatusUnknown error:nil];
}
- (void)flushWithRemovalOfDisplayedImage:(BOOL)remove completionHandler:(void (^)(void))handler {
    [self flush];
    AVSampleBufferDisplayLayer *layer = _layer;
    void (^finish)(void) = ^{
        if (remove) layer.contents = nil;
        if (handler) handler();
    };
    if (NSThread.isMainThread) finish();
    else dispatch_async(dispatch_get_main_queue(), finish);
}
- (void)requestMediaDataWhenReadyOnQueue:(dispatch_queue_t)queue usingBlock:(void (^)(void))block {
    /* Frames are taken as they come, so one request is enough to be filled. */
    dispatch_async(queue, block);
}
- (void)stopRequestingMediaData {}
@end

@implementation AVSampleBufferDisplayLayer {
    AVLayerVideoGravity _videoGravity;
    AVSampleBufferVideoRenderer *_renderer;
}
- (instancetype)init {
    if ((self = [super init])) {
        _renderer = [[AVSampleBufferVideoRenderer alloc] initWithLayer:self];
        self.videoGravity = AVLayerVideoGravityResizeAspect;
    }
    return self;
}
- (AVLayerVideoGravity)videoGravity { return _videoGravity; }
- (void)setVideoGravity:(AVLayerVideoGravity)gravity {
    _videoGravity = [gravity copy];
    self.contentsGravity = contents_gravity(gravity);
}
- (AVSampleBufferVideoRenderer *)sampleBufferRenderer { return _renderer; }
- (AVQueuedSampleBufferRenderingStatus)status { return _renderer.status; }
- (NSError *)error { return _renderer.error; }
- (BOOL)requiresFlushToResumeDecoding { return _renderer.requiresFlushToResumeDecoding; }
- (BOOL)isReadyForMoreMediaData { return _renderer.isReadyForMoreMediaData; }
- (void)enqueueSampleBuffer:(CMSampleBufferRef)buffer { [_renderer enqueueSampleBuffer:buffer]; }
- (void)flush { [_renderer flush]; }
- (void)flushAndRemoveImage { [_renderer flushWithRemovalOfDisplayedImage:YES completionHandler:nil]; }
- (void)requestMediaDataWhenReadyOnQueue:(dispatch_queue_t)queue usingBlock:(void (^)(void))block {
    [_renderer requestMediaDataWhenReadyOnQueue:queue usingBlock:block];
}
- (void)stopRequestingMediaData { [_renderer stopRequestingMediaData]; }
@end
