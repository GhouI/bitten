/* AVFoundation with one decoder, for AAC-LC. It and linear PCM in WAVE files
 * can be read and played; other assets say that they are not playable, and a
 * player item for one fails with AVErrorDecoderNotFound, as on a Mac for a
 * format it has no decoder for. AVSampleBufferDisplayLayer shows uncompressed frames. */
#ifndef BITTEN_AVFOUNDATION_H
#define BITTEN_AVFOUNDATION_H
#import <AVFAudio/AVFAudio.h>
#import <AVFoundation/AVAssetIO.h>
#import <AVFoundation/AVMetadata.h>
#import <AVFoundation/AVPlayerItemOutput.h>
#import <AVFoundation/AVSampleBufferRendering.h>
#include <CoreMedia/CoreMedia.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>

#pragma clang assume_nonnull begin

typedef NSString *AVMediaType NS_TYPED_ENUM;
typedef NSString *AVLayerVideoGravity NS_TYPED_ENUM;
extern AVMediaType const AVMediaTypeVideo, AVMediaTypeAudio, AVMediaTypeText, AVMediaTypeClosedCaption,
    AVMediaTypeSubtitle, AVMediaTypeTimecode, AVMediaTypeMetadata, AVMediaTypeMuxed;
extern AVLayerVideoGravity const AVLayerVideoGravityResize, AVLayerVideoGravityResizeAspect,
    AVLayerVideoGravityResizeAspectFill;
extern NSErrorDomain const AVFoundationErrorDomain;
extern NSString *const AVURLAssetPreferPreciseDurationAndTimingKey;
extern NSNotificationName const AVPlayerItemDidPlayToEndTimeNotification, AVPlayerItemFailedToPlayToEndTimeNotification,
    AVPlayerItemTimeJumpedNotification, AVPlayerItemPlaybackStalledNotification,
    AVPlayerItemNewAccessLogEntryNotification, AVPlayerItemNewErrorLogEntryNotification,
    AVSampleBufferDisplayLayerFailedToDecodeNotification;
extern NSString *const AVPlayerItemFailedToPlayToEndTimeErrorKey,
    *const AVSampleBufferDisplayLayerFailedToDecodeNotificationErrorKey;
enum { AVErrorUnknown = -11800, AVErrorDecodeFailed = -11821, AVErrorFileFormatNotRecognized = -11828, AVErrorDecoderNotFound = -11833 };

@interface NSValue (AVFoundation)
+ (NSValue *)valueWithCMTime:(CMTime)time;
+ (NSValue *)valueWithCMTimeRange:(CMTimeRange)range;
@property (readonly) CMTime CMTimeValue;
@property (readonly) CMTimeRange CMTimeRangeValue;
@end

@class AVAssetTrack;
@interface AVAsset : NSObject <NSCopying, AVAsynchronousKeyValueLoading>
+ (instancetype)assetWithURL:(NSURL *)URL;
@property (readonly) CMTime duration;
@property (readonly) float preferredRate, preferredVolume;
@property (readonly) CGAffineTransform preferredTransform;
@property (readonly) NSArray<AVAssetTrack *> *tracks;
@property (readonly) NSArray<AVMediaCharacteristic> *availableMediaCharacteristicsWithMediaSelectionOptions;
@property (readonly) NSArray *metadata, *commonMetadata, *availableMetadataFormats, *availableChapterLocales;
@property (readonly, getter=isPlayable) BOOL playable;
@property (readonly, getter=isExportable) BOOL exportable;
@property (readonly, getter=isReadable) BOOL readable;
@property (readonly, getter=isComposable) BOOL composable;
@property (readonly) BOOL hasProtectedContent, providesPreciseDurationAndTiming;
- (NSArray *)metadataForFormat:(NSString *)format;
- (nullable id)mediaSelectionGroupForMediaCharacteristic:(NSString *)characteristic;
- (nullable AVAssetTrack *)trackWithTrackID:(int32_t)trackID;
- (NSArray<AVAssetTrack *> *)tracksWithMediaType:(AVMediaType)mediaType;
- (NSArray<AVAssetTrack *> *)tracksWithMediaCharacteristic:(NSString *)characteristic;
- (void)cancelLoading;
- (void)loadTrackWithTrackID:(int32_t)trackID completionHandler:(void (^)(AVAssetTrack *_Nullable track, NSError *_Nullable error))handler;
- (void)loadTracksWithMediaType:(AVMediaType)mediaType
              completionHandler:(void (^)(NSArray<AVAssetTrack *> *_Nullable tracks, NSError *_Nullable error))handler;
- (void)loadTracksWithMediaCharacteristic:(NSString *)characteristic
                        completionHandler:(void (^)(NSArray<AVAssetTrack *> *_Nullable tracks, NSError *_Nullable error))handler;
@end
@interface AVURLAsset : AVAsset
+ (instancetype)URLAssetWithURL:(NSURL *)URL options:(nullable NSDictionary<NSString *, id> *)options;
- (instancetype)initWithURL:(NSURL *)URL options:(nullable NSDictionary<NSString *, id> *)options;
+ (NSArray<NSString *> *)audiovisualTypes;
+ (NSArray<NSString *> *)audiovisualMIMETypes;
+ (BOOL)isPlayableExtendedMIMEType:(NSString *)type;
@property (readonly, copy) NSURL *URL;
@end

@interface AVPlayerItemTrack : NSObject
@property (nullable, readonly) AVAssetTrack *assetTrack;
@property (getter=isEnabled) BOOL enabled;
@end
typedef NS_ENUM(NSInteger, AVPlayerItemStatus) {
    AVPlayerItemStatusUnknown, AVPlayerItemStatusReadyToPlay, AVPlayerItemStatusFailed,
};
@interface AVPlayerItem : NSObject <NSCopying>
+ (instancetype)playerItemWithURL:(NSURL *)URL;
+ (instancetype)playerItemWithAsset:(AVAsset *)asset;
+ (instancetype)playerItemWithAsset:(AVAsset *)asset automaticallyLoadedAssetKeys:(nullable NSArray<NSString *> *)keys;
- (instancetype)initWithURL:(NSURL *)URL;
- (instancetype)initWithAsset:(AVAsset *)asset;
- (instancetype)initWithAsset:(AVAsset *)asset automaticallyLoadedAssetKeys:(nullable NSArray<NSString *> *)keys;
@property (readonly) AVPlayerItemStatus status;
@property (nullable, readonly) NSError *error;
@property (readonly) AVAsset *asset;
@property (readonly) NSArray *tracks;
@property (readonly) CMTime duration;
@property CMTime forwardPlaybackEndTime, reversePlaybackEndTime;
@property (readonly) CGSize presentationSize;
@property (readonly) NSArray<NSValue *> *loadedTimeRanges, *seekableTimeRanges;
@property (readonly, getter=isPlaybackLikelyToKeepUp) BOOL playbackLikelyToKeepUp;
@property (readonly, getter=isPlaybackBufferFull) BOOL playbackBufferFull;
@property (readonly, getter=isPlaybackBufferEmpty) BOOL playbackBufferEmpty;
- (CMTime)currentTime;
- (void)seekToTime:(CMTime)time completionHandler:(nullable void (^)(BOOL finished))handler;
- (void)cancelPendingSeeks;
- (void)addOutput:(AVPlayerItemOutput *)output;
- (void)removeOutput:(AVPlayerItemOutput *)output;
@property (readonly) NSArray<AVPlayerItemOutput *> *outputs;
@property (nullable, readonly) CMTimebaseRef timebase;
@end

typedef NS_ENUM(NSInteger, AVPlayerStatus) { AVPlayerStatusUnknown, AVPlayerStatusReadyToPlay, AVPlayerStatusFailed };
typedef NS_ENUM(NSInteger, AVPlayerTimeControlStatus) {
    AVPlayerTimeControlStatusPaused, AVPlayerTimeControlStatusWaitingToPlayAtSpecifiedRate,
    AVPlayerTimeControlStatusPlaying,
};
typedef NS_ENUM(NSInteger, AVPlayerActionAtItemEnd) {
    AVPlayerActionAtItemEndAdvance, AVPlayerActionAtItemEndPause, AVPlayerActionAtItemEndNone,
};
@interface AVPlayer : NSObject
+ (instancetype)playerWithURL:(NSURL *)URL;
+ (instancetype)playerWithPlayerItem:(nullable AVPlayerItem *)item;
- (instancetype)initWithURL:(NSURL *)URL;
- (instancetype)initWithPlayerItem:(nullable AVPlayerItem *)item;
@property (readonly) AVPlayerStatus status;
@property (nullable, readonly) NSError *error;
@property float rate, volume;
@property (getter=isMuted) BOOL muted;
@property (readonly) AVPlayerTimeControlStatus timeControlStatus;
@property AVPlayerActionAtItemEnd actionAtItemEnd;
@property BOOL automaticallyWaitsToMinimizeStalling, preventsDisplaySleepDuringVideoPlayback, allowsExternalPlayback;
@property (nullable, copy) NSString *audioOutputDeviceUniqueID;
@property (nullable, readonly) AVPlayerItem *currentItem;
- (void)replaceCurrentItemWithPlayerItem:(nullable AVPlayerItem *)item;
- (void)play;
- (void)pause;
- (CMTime)currentTime;
- (void)seekToTime:(CMTime)time;
- (void)seekToTime:(CMTime)time completionHandler:(nullable void (^)(BOOL finished))handler;
- (void)seekToTime:(CMTime)time toleranceBefore:(CMTime)before toleranceAfter:(CMTime)after;
- (void)seekToTime:(CMTime)time toleranceBefore:(CMTime)before toleranceAfter:(CMTime)after
    completionHandler:(nullable void (^)(BOOL finished))handler;
- (id)addPeriodicTimeObserverForInterval:(CMTime)interval queue:(nullable dispatch_queue_t)queue
                              usingBlock:(void (^)(CMTime time))block;
- (id)addBoundaryTimeObserverForTimes:(NSArray<NSValue *> *)times queue:(nullable dispatch_queue_t)queue
                           usingBlock:(void (^)(void))block;
- (void)removeTimeObserver:(id)observer;
@end

/* Plays items one after the other. */
@interface AVQueuePlayer : AVPlayer
+ (instancetype)queuePlayerWithItems:(NSArray<AVPlayerItem *> *)items;
- (instancetype)initWithItems:(NSArray<AVPlayerItem *> *)items;
- (NSArray<AVPlayerItem *> *)items;
- (void)advanceToNextItem;
- (BOOL)canInsertItem:(AVPlayerItem *)item afterItem:(nullable AVPlayerItem *)afterItem;
- (void)insertItem:(AVPlayerItem *)item afterItem:(nullable AVPlayerItem *)afterItem;
- (void)removeItem:(AVPlayerItem *)item;
- (void)removeAllItems;
@end

typedef NS_ENUM(NSInteger, AVPlayerLooperStatus) {
    AVPlayerLooperStatusUnknown, AVPlayerLooperStatusReady, AVPlayerLooperStatusFailed, AVPlayerLooperStatusCancelled,
};
/* Plays copies of an item in turn, without an end. */
@interface AVPlayerLooper : NSObject
+ (instancetype)playerLooperWithPlayer:(AVQueuePlayer *)player templateItem:(AVPlayerItem *)item;
+ (instancetype)playerLooperWithPlayer:(AVQueuePlayer *)player templateItem:(AVPlayerItem *)item timeRange:(CMTimeRange)range;
- (instancetype)initWithPlayer:(AVQueuePlayer *)player templateItem:(AVPlayerItem *)item timeRange:(CMTimeRange)range;
@property (readonly) AVPlayerLooperStatus status;
@property (nullable, readonly) NSError *error;
@property (readonly) NSInteger loopCount;
@property (readonly) NSArray<AVPlayerItem *> *loopingPlayerItems;
- (void)disableLooping;
@end

@interface AVPlayerLayer : CALayer
+ (AVPlayerLayer *)playerLayerWithPlayer:(nullable AVPlayer *)player;
@property (nullable, retain) AVPlayer *player;
@property (copy) AVLayerVideoGravity videoGravity;
@property (readonly, getter=isReadyForDisplay) BOOL readyForDisplay;
@property (readonly) CGRect videoRect;
@end

@interface AVSampleBufferVideoRenderer : NSObject <AVQueuedSampleBufferRendering>
@property (readonly) AVQueuedSampleBufferRenderingStatus status;
@property (nullable, readonly) NSError *error;
@property (readonly) BOOL requiresFlushToResumeDecoding;
@property (readonly) CMTimebaseRef timebase;
- (void)flushWithRemovalOfDisplayedImage:(BOOL)remove completionHandler:(nullable void (^)(void))handler;
@end
@interface AVSampleBufferDisplayLayer : CALayer <AVQueuedSampleBufferRendering>
@property (copy) AVLayerVideoGravity videoGravity;
@property (readonly) AVQueuedSampleBufferRenderingStatus status;
@property (nullable, readonly) NSError *error;
@property (readonly) BOOL requiresFlushToResumeDecoding;
@property BOOL preventsCapture, preventsDisplaySleepDuringVideoPlayback;
@property (readonly) AVSampleBufferVideoRenderer *sampleBufferRenderer;
@property (readonly) CMTimebaseRef timebase;
@property (nullable, retain) __attribute__((NSObject)) CMTimebaseRef controlTimebase; /* frames go by the host clock without one */
- (void)flushAndRemoveImage;
@end

#pragma clang assume_nonnull end
#import <AVFoundation/AVCapture.h>
#endif
