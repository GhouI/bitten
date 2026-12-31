/* Assets, and the layer of a player.
 *
 * Linear PCM in WAVE, AIFF and CAF files, AAC-LC in MPEG-4 files and
 * streams, and MP3 files can be read and played. There is no other decoder of sound and none of video: any
 * other asset loads its values asynchronously and turns out not to be
 * playable, with AVErrorDecoderNotFound. */
#import "AVHost.h"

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

NSError *BNNoDecoder(void) {
    return [NSError errorWithDomain:AVFoundationErrorDomain code:AVErrorDecoderNotFound
                           userInfo:@{NSLocalizedDescriptionKey : @"Cannot Decode",
                                      NSLocalizedFailureReasonErrorKey : @"The decoder required for this media cannot be found."}];
}

NSError *BNDamaged(void) {
    return [NSError errorWithDomain:AVFoundationErrorDomain code:AVErrorDecodeFailed
                           userInfo:@{NSLocalizedDescriptionKey : @"Cannot Decode",
                                      NSLocalizedFailureReasonErrorKey : @"The media data could not be decoded. It may be damaged."}];
}

/* ---- assets ------------------------------------------------------------------ */

@implementation AVAsset {
    NSMutableSet<NSString *> *_loaded;
    AVAssetTrack *_track;
}
+ (instancetype)assetWithURL:(NSURL *)URL { return (id)[AVURLAsset URLAssetWithURL:URL options:nil]; }
- (instancetype)init {
    if ((self = [super init])) _loaded = [NSMutableSet set];
    return self;
}
- (id)copyWithZone:(NSZone *)zone { return self; } /* immutable */
- (NSError *)_bn_failure { return BNNoDecoder(); }
- (BNSoundFile *)_bn_sound { return nil; }
- (CMTime)duration { return self._bn_sound ? self._bn_sound.duration : kCMTimeZero; }
- (float)preferredRate { return 1; }
- (float)preferredVolume { return 1; }
- (CGAffineTransform)preferredTransform { return CGAffineTransformMake(1, 0, 0, 1, 0, 0); }
- (NSArray *)tracks {
    @synchronized(self) {
        if (!_track && self._bn_sound) _track = [[AVAssetTrack alloc] initWithAsset:self sound:self._bn_sound];
        return _track ? @[ _track ] : @[];
    }
}
- (NSArray *)metadata { return @[]; }
- (NSArray *)commonMetadata { return @[]; }
- (NSArray *)metadataForFormat:(NSString *)format { return @[]; }
- (NSArray *)availableMetadataFormats { return @[]; }
- (NSArray *)availableChapterLocales { return @[]; }
- (id)mediaSelectionGroupForMediaCharacteristic:(NSString *)characteristic { return nil; } /* no choice between tracks */
- (BOOL)isPlayable { return self._bn_sound != nil; }
- (BOOL)isExportable { return NO; }
- (BOOL)isReadable { return self._bn_sound != nil; }
- (BOOL)isComposable { return NO; }
- (BOOL)hasProtectedContent { return NO; }
- (BOOL)providesPreciseDurationAndTiming { return self._bn_sound != nil; }
- (AVAssetTrack *)trackWithTrackID:(int32_t)trackID {
    for (AVAssetTrack *track in self.tracks) if (track.trackID == trackID) return track;
    return nil;
}
- (NSArray *)tracksWithMediaType:(AVMediaType)type { return [type isEqualToString:AVMediaTypeAudio] ? self.tracks : @[]; }
- (NSArray *)tracksWithMediaCharacteristic:(NSString *)characteristic {
    return [characteristic isEqualToString:AVMediaCharacteristicAudible] ? self.tracks : @[];
}

/* The questions with a yes or no answer have one. Anything that would have to
 * be read out of a file that cannot be read fails. */
- (AVKeyValueStatus)statusOfValueForKey:(NSString *)key error:(NSError **)error {
    if (error) *error = nil;
    @synchronized(self) {
        if (![_loaded containsObject:key]) return AVKeyValueStatusUnknown;
    }
    if (self._bn_sound) return AVKeyValueStatusLoaded;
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
- (NSArray *)availableMediaCharacteristicsWithMediaSelectionOptions { return @[]; } /* no choice between tracks */
- (void)_bn_loadTracks:(void (^)(NSError *))handler {
    [self loadValuesAsynchronouslyForKeys:@[ @"tracks" ] completionHandler:^{
        NSError *error = nil;
        [self statusOfValueForKey:@"tracks" error:&error];
        handler(error);
    }];
}
- (void)loadTrackWithTrackID:(int32_t)trackID completionHandler:(void (^)(AVAssetTrack *, NSError *))handler {
    [self _bn_loadTracks:^(NSError *error) { handler(error ? nil : [self trackWithTrackID:trackID], error); }];
}
- (void)loadTracksWithMediaType:(AVMediaType)type completionHandler:(void (^)(NSArray *, NSError *))handler {
    [self _bn_loadTracks:^(NSError *error) { handler(error ? nil : [self tracksWithMediaType:type], error); }];
}
- (void)loadTracksWithMediaCharacteristic:(NSString *)characteristic completionHandler:(void (^)(NSArray *, NSError *))handler {
    [self _bn_loadTracks:^(NSError *error) { handler(error ? nil : [self tracksWithMediaCharacteristic:characteristic], error); }];
}
@end

@implementation AVURLAsset {
    NSURL *_URL;
    BNSoundFile *_sound;
    BOOL _looked;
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
- (BNSoundFile *)_bn_sound {
    @synchronized(self) {
        if (!_looked) _sound = [BNSoundFile soundFileWithURL:_URL];
        _looked = YES;
        return _sound;
    }
}
- (NSError *)_bn_failure {
    if (_URL.isFileURL && ![NSFileManager.defaultManager fileExistsAtPath:_URL.path])
        return [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorFileDoesNotExist
                               userInfo:@{NSURLErrorKey : _URL,
                                          NSLocalizedDescriptionKey : @"The requested URL was not found on this server."}];
    return BNNoDecoder();
}
+ (NSArray *)audiovisualTypes { return @[ AVFileTypeWAVE, AVFileTypeAIFF, AVFileTypeAIFC, AVFileTypeCoreAudioFormat, AVFileTypeAppleM4A, @"public.aac-audio", AVFileTypeMPEGLayer3 ]; }
+ (NSArray *)audiovisualMIMETypes {
    return @[ @"audio/wav", @"audio/wave", @"audio/x-wav", @"audio/vnd.wave", @"audio/aiff", @"audio/x-aiff", @"audio/x-caf", @"audio/mp4", @"audio/x-m4a", @"audio/aac",
              @"audio/mpeg", @"audio/mp3", @"audio/mpeg3", @"audio/x-mp3", @"audio/x-mpeg" ];
}
/* Codecs may be named too: of MPEG-4's, 40.2 is AAC-LC. MP3 has a name of its own. */
+ (BOOL)isPlayableExtendedMIMEType:(NSString *)type {
    NSArray<NSString *> *parts = [type.lowercaseString componentsSeparatedByString:@";"];
    NSCharacterSet *around = [NSCharacterSet characterSetWithCharactersInString:@" \t\"'"];
    if (![self.audiovisualMIMETypes containsObject:[parts.firstObject stringByTrimmingCharactersInSet:around]]) return NO;
    for (NSString *part in [parts subarrayWithRange:NSMakeRange(1, parts.count - 1)]) {
        NSArray<NSString *> *pair = [part componentsSeparatedByString:@"="];
        if (![[pair.firstObject stringByTrimmingCharactersInSet:around] isEqualToString:@"codecs"]) continue;
        for (NSString *codec in [pair.lastObject componentsSeparatedByString:@","]) {
            NSString *name = [codec stringByTrimmingCharactersInSet:around];
            if ([name hasPrefix:@"mp4a"] ? ![name isEqualToString:@"mp4a.40.2"] : ![@[ @"1", @"mp3" ] containsObject:name]) return NO;
        }
    }
    return YES;
}
- (NSString *)description { return [NSString stringWithFormat:@"<%@: %p, URL = %@>", self.class, self, _URL]; }
@end

/* ---- layers -------------------------------------------------------------------------- */

NSString *BNContentsGravity(NSString *video) {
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
    self.contentsGravity = BNContentsGravity(gravity);
}
- (BOOL)isReadyForDisplay { return NO; }
- (CGRect)videoRect { return CGRectMake(0, 0, 0, 0); }
@end
