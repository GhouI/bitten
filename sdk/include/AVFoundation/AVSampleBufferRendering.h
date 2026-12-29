/* Playing sample buffers of sound, in time with others. */
#import <CoreMedia/CoreMedia.h>
#import <Foundation/Foundation.h>

#pragma clang assume_nonnull begin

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
@optional
@property (readonly) CMTimebaseRef timebase;
@property (readonly) BOOL hasSufficientMediaDataForReliablePlaybackStart;
@end

extern NSNotificationName const AVSampleBufferAudioRendererWasFlushedAutomaticallyNotification,
    AVSampleBufferAudioRendererOutputConfigurationDidChangeNotification, AVSampleBufferRenderSynchronizerRateDidChangeNotification;
extern NSString *const AVSampleBufferAudioRendererFlushTimeKey;

@interface AVSampleBufferAudioRenderer : NSObject <AVQueuedSampleBufferRendering>
@property (readonly) AVQueuedSampleBufferRenderingStatus status;
@property (nullable, readonly) NSError *error;
@property (nullable, copy) NSString *audioOutputDeviceUniqueID, *audioTimePitchAlgorithm;
@property float volume;
@property (getter=isMuted) BOOL muted;
@property NSUInteger allowedAudioSpatializationFormats;
- (void)flushFromSourceTime:(CMTime)time completionHandler:(void (^)(BOOL flushSucceeded))handler;
@end

@interface AVSampleBufferRenderSynchronizer : NSObject
@property (readonly) CMTimebaseRef timebase;
@property float rate;
@property BOOL delaysRateChangeUntilHasSufficientMediaData;
@property (readonly) NSArray<id<AVQueuedSampleBufferRendering>> *renderers;
- (CMTime)currentTime;
- (void)setRate:(float)rate time:(CMTime)time;
- (void)setRate:(float)rate time:(CMTime)time atHostTime:(CMTime)hostTime;
- (void)addRenderer:(id<AVQueuedSampleBufferRendering>)renderer;
- (void)removeRenderer:(id<AVQueuedSampleBufferRendering>)renderer atTime:(CMTime)time
     completionHandler:(nullable void (^)(BOOL didRemoveRenderer))handler;
- (id)addPeriodicTimeObserverForInterval:(CMTime)interval queue:(nullable dispatch_queue_t)queue usingBlock:(void (^)(CMTime time))block;
- (id)addBoundaryTimeObserverForTimes:(NSArray<NSValue *> *)times queue:(nullable dispatch_queue_t)queue usingBlock:(void (^)(void))block;
- (void)removeTimeObserver:(id)observer;
@end

#pragma clang assume_nonnull end
