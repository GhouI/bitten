/* Outputs of player items. What can be played is sound alone, so there is
 * never a picture or a line of text: a video output has no new pixel buffer
 * for any time, and a legible output's delegate hears nothing. The times are
 * the item's. */
#import "AVHost.h"

extern uint64_t mach_absolute_time(void);

@implementation AVPlayerItemOutput
@synthesize _bn_item = _item;
- (CMTime)itemTimeForMachAbsoluteTime:(int64_t)time { return [self itemTimeForHostTime:(double)time / 1e9]; }
- (CMTime)itemTimeForHostTime:(CFTimeInterval)seconds {
    AVPlayerItem *item = _item;
    CMTimebaseRef timebase = item.timebase;
    if (!item) return kCMTimeInvalid;
    if (!timebase) return item.currentTime;
    double ahead = (seconds - (double)mach_absolute_time() / 1e9) * CMTimebaseGetRate(timebase);
    return CMTimeAdd(CMTimebaseGetTime(timebase), CMTimeMakeWithSeconds(ahead, 1000000000));
}
@end

@implementation AVPlayerItemVideoOutput
- (instancetype)initWithPixelBufferAttributes:(NSDictionary *)attributes { return [super init]; }
- (instancetype)initWithOutputSettings:(NSDictionary *)settings { return [super init]; }
- (BOOL)hasNewPixelBufferForItemTime:(CMTime)time { return NO; }
- (CVPixelBufferRef)copyPixelBufferForItemTime:(CMTime)time itemTimeForDisplay:(CMTime *)display {
    if (display) *display = kCMTimeInvalid;
    return NULL;
}
- (void)setDelegate:(id<AVPlayerItemOutputPullDelegate>)delegate queue:(dispatch_queue_t)queue {
    _delegate = delegate;
    BNHoldQueue(&_delegateQueue, queue);
}
- (void)dealloc { BNHoldQueue(&_delegateQueue, NULL); }
- (void)requestNotificationOfMediaDataChangeWithAdvanceInterval:(NSTimeInterval)interval {} /* there will be no data */
@end

@implementation AVPlayerItemLegibleOutput
- (instancetype)init {
    if ((self = [super init])) _textStylingResolution = @"AVPlayerItemLegibleOutputTextStylingResolutionDefault";
    return self;
}
- (void)dealloc { BNHoldQueue(&_delegateQueue, NULL); }
- (instancetype)initWithMediaSubtypesForNativeRepresentation:(NSArray *)subtypes { return [self init]; }
- (void)setDelegate:(id<AVPlayerItemLegibleOutputPushDelegate>)delegate queue:(dispatch_queue_t)queue {
    _delegate = delegate;
    BNHoldQueue(&_delegateQueue, queue);
}
@end
