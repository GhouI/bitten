/* AVFoundation without media decoders. Assets can be made and asked about,
 * and say that they are not playable; a player item for one fails with
 * AVErrorDecoderNotFound, as on a Mac for a format it has no decoder for.
 * AVSampleBufferDisplayLayer shows uncompressed frames. */
#ifndef BITTEN_AVFOUNDATION_H
#define BITTEN_AVFOUNDATION_H
#import <AVFAudio/AVFAudio.h>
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
enum { AVErrorUnknown = -11800, AVErrorFileFormatNotRecognized = -11828, AVErrorDecoderNotFound = -11833 };

typedef NS_ENUM(NSInteger, AVKeyValueStatus) {
    AVKeyValueStatusUnknown, AVKeyValueStatusLoading, AVKeyValueStatusLoaded, AVKeyValueStatusFailed,
    AVKeyValueStatusCancelled,
};

@class AVAssetTrack;
@interface AVAsset : NSObject <NSCopying>
+ (instancetype)assetWithURL:(NSURL *)URL;
@property (readonly) CMTime duration;
@property (readonly) float preferredRate, preferredVolume;
@property (readonly) CGAffineTransform preferredTransform;
@property (readonly) NSArray<AVAssetTrack *> *tracks;
@property (readonly) NSArray *metadata, *commonMetadata, *availableMetadataFormats, *availableChapterLocales;
@property (readonly, getter=isPlayable) BOOL playable;
@property (readonly, getter=isExportable) BOOL exportable;
@property (readonly, getter=isReadable) BOOL readable;
@property (readonly, getter=isComposable) BOOL composable;
@property (readonly) BOOL hasProtectedContent, providesPreciseDurationAndTiming;
- (nullable AVAssetTrack *)trackWithTrackID:(int32_t)trackID;
- (NSArray<AVAssetTrack *> *)tracksWithMediaType:(AVMediaType)mediaType;
- (NSArray<AVAssetTrack *> *)tracksWithMediaCharacteristic:(NSString *)characteristic;
- (AVKeyValueStatus)statusOfValueForKey:(NSString *)key error:(NSError *_Nullable *_Nullable)error;
- (void)loadValuesAsynchronouslyForKeys:(NSArray<NSString *> *)keys
                      completionHandler:(nullable void (^)(void))handler;
- (void)cancelLoading;
@end
@interface AVURLAsset : AVAsset
+ (instancetype)URLAssetWithURL:(NSURL *)URL options:(nullable NSDictionary<NSString *, id> *)options;
- (instancetype)initWithURL:(NSURL *)URL options:(nullable NSDictionary<NSString *, id> *)options;
+ (NSArray<NSString *> *)audiovisualTypes;
+ (NSArray<NSString *> *)audiovisualMIMETypes;
+ (BOOL)isPlayableExtendedMIMEType:(NSString *)type;
@property (readonly, copy) NSURL *URL;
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
@property (readonly) CGSize presentationSize;
@property (readonly) NSArray<NSValue *> *loadedTimeRanges, *seekableTimeRanges;
@property (readonly, getter=isPlaybackLikelyToKeepUp) BOOL playbackLikelyToKeepUp;
@property (readonly, getter=isPlaybackBufferFull) BOOL playbackBufferFull;
@property (readonly, getter=isPlaybackBufferEmpty) BOOL playbackBufferEmpty;
- (CMTime)currentTime;
- (void)seekToTime:(CMTime)time completionHandler:(nullable void (^)(BOOL finished))handler;
- (void)cancelPendingSeeks;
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

@interface AVPlayerLayer : CALayer
+ (AVPlayerLayer *)playerLayerWithPlayer:(nullable AVPlayer *)player;
@property (nullable, retain) AVPlayer *player;
@property (copy) AVLayerVideoGravity videoGravity;
@property (readonly, getter=isReadyForDisplay) BOOL readyForDisplay;
@property (readonly) CGRect videoRect;
@end

typedef NS_ENUM(NSInteger, AVQueuedSampleBufferRenderingStatus) {
    AVQueuedSampleBufferRenderingStatusUnknown, AVQueuedSampleBufferRenderingStatusRendering,
    AVQueuedSampleBufferRenderingStatusFailed,
};
@protocol AVQueuedSampleBufferRendering <NSObject>
- (void)enqueueSampleBuffer:(CMSampleBufferRef)sampleBuffer;
- (void)flush;
@property (readonly, getter=isReadyForMoreMediaData) BOOL readyForMoreMediaData;
- (void)requestMediaDataWhenReadyOnQueue:(dispatch_queue_t)queue usingBlock:(void (^)(void))block;
- (void)stopRequestingMediaData;
@end
@interface AVSampleBufferVideoRenderer : NSObject <AVQueuedSampleBufferRendering>
@property (readonly) AVQueuedSampleBufferRenderingStatus status;
@property (nullable, readonly) NSError *error;
@property (readonly) BOOL requiresFlushToResumeDecoding;
- (void)flushWithRemovalOfDisplayedImage:(BOOL)remove completionHandler:(nullable void (^)(void))handler;
@end
@interface AVSampleBufferDisplayLayer : CALayer <AVQueuedSampleBufferRendering>
@property (copy) AVLayerVideoGravity videoGravity;
@property (readonly) AVQueuedSampleBufferRenderingStatus status;
@property (nullable, readonly) NSError *error;
@property (readonly) BOOL requiresFlushToResumeDecoding;
@property BOOL preventsCapture, preventsDisplaySleepDuringVideoPlayback;
@property (readonly) AVSampleBufferVideoRenderer *sampleBufferRenderer;
- (void)flushAndRemoveImage;
@end

/* ---- capture: no cameras (AVCapture.m) ---- */

extern NSString *const AVCaptureDeviceTypeBuiltInWideAngleCamera, *const AVCaptureDeviceTypeExternalUnknown,
    *const AVCaptureDeviceTypeExternal, *const AVCaptureDeviceTypeContinuityCamera, *const AVCaptureDeviceTypeDeskViewCamera;
extern NSNotificationName const AVCaptureDeviceWasConnectedNotification, AVCaptureDeviceWasDisconnectedNotification,
    AVCaptureSessionRuntimeErrorNotification, AVCaptureSessionDidStartRunningNotification,
    AVCaptureSessionDidStopRunningNotification;
extern NSString *const AVCaptureSessionErrorKey, *const AVCaptureSessionPresetPhoto, *const AVCaptureSessionPresetHigh,
    *const AVCaptureSessionPresetMedium, *const AVCaptureSessionPresetLow;
extern NSString *const AVVideoCodecKey, *const AVVideoWidthKey, *const AVVideoHeightKey, *const AVVideoScalingModeKey,
    *const AVVideoScalingModeResizeAspectFill, *const AVVideoCodecTypeJPEG;
enum { AVErrorDeviceNotConnected = -11814 };
typedef NS_ENUM(NSInteger, AVAuthorizationStatus) {
    AVAuthorizationStatusNotDetermined, AVAuthorizationStatusRestricted, AVAuthorizationStatusDenied, AVAuthorizationStatusAuthorized,
};
typedef NS_ENUM(NSInteger, AVCaptureDevicePosition) {
    AVCaptureDevicePositionUnspecified, AVCaptureDevicePositionBack, AVCaptureDevicePositionFront,
};
typedef NS_ENUM(NSInteger, AVCaptureMicrophoneMode) {
    AVCaptureMicrophoneModeStandard, AVCaptureMicrophoneModeWideSpectrum, AVCaptureMicrophoneModeVoiceIsolation,
};
@interface AVCaptureDevice : NSObject
+ (NSArray<AVCaptureDevice *> *)devices;
+ (NSArray<AVCaptureDevice *> *)devicesWithMediaType:(AVMediaType)type;
+ (nullable AVCaptureDevice *)defaultDeviceWithMediaType:(AVMediaType)type;
+ (nullable AVCaptureDevice *)defaultDeviceWithDeviceType:(NSString *)deviceType
                                                 mediaType:(nullable AVMediaType)type
                                                  position:(AVCaptureDevicePosition)position;
+ (nullable AVCaptureDevice *)deviceWithUniqueID:(NSString *)uniqueID;
+ (AVAuthorizationStatus)authorizationStatusForMediaType:(AVMediaType)type;
+ (void)requestAccessForMediaType:(AVMediaType)type completionHandler:(void (^)(BOOL granted))handler;
/* The effects of Control Center: none is on. */
@property (class, readonly) AVCaptureMicrophoneMode preferredMicrophoneMode, activeMicrophoneMode;
@property (class, getter=isCenterStageEnabled) BOOL centerStageEnabled;
@property (class, readonly, getter=isPortraitEffectEnabled) BOOL portraitEffectEnabled;
@property (class, readonly, getter=isStudioLightEnabled) BOOL studioLightEnabled;
@property (class, readonly) BOOL reactionEffectsEnabled;
+ (void)showSystemUserInterface:(NSInteger)interface;
@end
@interface AVCaptureDeviceDiscoverySession : NSObject
+ (instancetype)discoverySessionWithDeviceTypes:(NSArray<NSString *> *)types
                                      mediaType:(nullable AVMediaType)type
                                       position:(AVCaptureDevicePosition)position;
@property (readonly) NSArray<AVCaptureDevice *> *devices;
@end
@interface AVCaptureInput : NSObject
@end
@interface AVCaptureDeviceInput : AVCaptureInput
+ (nullable instancetype)deviceInputWithDevice:(AVCaptureDevice *)device error:(NSError *_Nullable *_Nullable)error;
- (nullable instancetype)initWithDevice:(AVCaptureDevice *)device error:(NSError *_Nullable *_Nullable)error;
@end
@interface AVCaptureOutput : NSObject
@property (readonly) NSArray *connections;
- (nullable id)connectionWithMediaType:(AVMediaType)type;
@end
@interface AVCaptureVideoDataOutput : AVCaptureOutput
- (void)setSampleBufferDelegate:(nullable id)delegate queue:(nullable dispatch_queue_t)queue;
@property (nullable, readonly) id sampleBufferDelegate;
@property (nullable, readonly) dispatch_queue_t sampleBufferCallbackQueue;
@property (nullable, copy) NSDictionary<NSString *, id> *videoSettings;
@property BOOL alwaysDiscardsLateVideoFrames;
@property (readonly) NSArray<NSNumber *> *availableVideoCVPixelFormatTypes;
@end
@interface AVCaptureSession : NSObject
@property (copy) NSString *sessionPreset;
@property (readonly) NSArray *inputs;
@property (readonly) NSArray<AVCaptureOutput *> *outputs;
@property (readonly, getter=isRunning) BOOL running;
- (BOOL)canSetSessionPreset:(NSString *)preset;
- (BOOL)canAddInput:(AVCaptureInput *)input;
- (void)addInput:(AVCaptureInput *)input;
- (void)removeInput:(AVCaptureInput *)input;
- (BOOL)canAddOutput:(AVCaptureOutput *)output;
- (void)addOutput:(AVCaptureOutput *)output;
- (void)removeOutput:(AVCaptureOutput *)output;
- (void)beginConfiguration;
- (void)commitConfiguration;
- (void)startRunning;
- (void)stopRunning;
@end

#pragma clang assume_nonnull end
#endif
