/* Taking what a player item plays: pictures and subtitles. */
#import <CoreMedia/CoreMedia.h>
#import <Foundation/Foundation.h>

#pragma clang assume_nonnull begin

@class AVPlayerItemOutput, AVPlayerItemLegibleOutput, AVPlayerItemTrack;
@interface AVPlayerItemOutput : NSObject
@property BOOL suppressesPlayerRendering;
- (CMTime)itemTimeForHostTime:(CFTimeInterval)seconds;
- (CMTime)itemTimeForMachAbsoluteTime:(int64_t)time;
@end
@protocol AVPlayerItemOutputPullDelegate <NSObject>
@optional
- (void)outputMediaDataWillChange:(AVPlayerItemOutput *)sender;
- (void)outputSequenceWasFlushed:(AVPlayerItemOutput *)output;
@end
@interface AVPlayerItemVideoOutput : AVPlayerItemOutput
- (instancetype)initWithPixelBufferAttributes:(nullable NSDictionary<NSString *, id> *)attributes;
- (instancetype)initWithOutputSettings:(nullable NSDictionary<NSString *, id> *)settings;
- (BOOL)hasNewPixelBufferForItemTime:(CMTime)time;
- (nullable CVPixelBufferRef)copyPixelBufferForItemTime:(CMTime)time itemTimeForDisplay:(nullable CMTime *)display CF_RETURNS_RETAINED;
- (void)setDelegate:(nullable id<AVPlayerItemOutputPullDelegate>)delegate queue:(nullable dispatch_queue_t)queue;
- (void)requestNotificationOfMediaDataChangeWithAdvanceInterval:(NSTimeInterval)interval;
@property (nullable, readonly, weak) id<AVPlayerItemOutputPullDelegate> delegate;
@property (nullable, readonly) dispatch_queue_t delegateQueue;
@end
@protocol AVPlayerItemLegibleOutputPushDelegate <NSObject>
@optional
- (void)outputSequenceWasFlushed:(AVPlayerItemOutput *)output;
- (void)legibleOutput:(AVPlayerItemLegibleOutput *)output didOutputAttributedStrings:(NSArray<NSAttributedString *> *)strings
    nativeSampleBuffers:(NSArray *)buffers forItemTime:(CMTime)time;
@end
@interface AVPlayerItemLegibleOutput : AVPlayerItemOutput
- (instancetype)initWithMediaSubtypesForNativeRepresentation:(NSArray<NSNumber *> *)subtypes;
- (void)setDelegate:(nullable id<AVPlayerItemLegibleOutputPushDelegate>)delegate queue:(nullable dispatch_queue_t)queue;
@property (nullable, readonly, weak) id<AVPlayerItemLegibleOutputPushDelegate> delegate;
@property (nullable, readonly) dispatch_queue_t delegateQueue;
@property NSTimeInterval advanceIntervalForDelegateInvocation;
@property (copy) NSString *textStylingResolution;
@end

#pragma clang assume_nonnull end
