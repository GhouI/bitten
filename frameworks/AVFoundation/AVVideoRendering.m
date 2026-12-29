/* AVSampleBufferDisplayLayer and its renderer: uncompressed frames, each shown
 * when its time comes by a timebase, or by the host clock without one, or at
 * once if its attachments say so. */
#import "AVHost.h"
#include <math.h>

@interface BNFrame : NSObject
@property id contents;
@property double due;
@end
@implementation BNFrame
@end

@interface AVSampleBufferVideoRenderer ()
- (instancetype)initWithLayer:(AVSampleBufferDisplayLayer *)layer;
@end
@implementation AVSampleBufferVideoRenderer {
    __weak AVSampleBufferDisplayLayer *_layer;
    AVQueuedSampleBufferRenderingStatus _status;
    NSError *_error;
    NSMutableArray<BNFrame *> *_frames; /* whose time has not come */
    dispatch_source_t _ticks, _request;
    CMTimebaseRef _timebase, _host;
}
enum { MANY = 30 };
- (instancetype)initWithLayer:(AVSampleBufferDisplayLayer *)layer {
    if ((self = [super init])) {
        _layer = layer;
        _frames = [NSMutableArray array];
        CMClockRef clock = CMClockGetHostTimeClock();
        CMTimebaseCreateWithSourceClock(NULL, clock, &_host);
        CMTime now = CMClockGetTime(clock);
        CMTimebaseSetRateAndAnchorTime(_host, 1, now, now);
    }
    return self;
}
- (void)dealloc {
    BNStop(&_ticks);
    BNStop(&_request);
    if (_timebase) CFRelease(_timebase);
    CFRelease(_host);
}
- (CMTimebaseRef)timebase { return _timebase ?: _host; }
- (void)_bn_setTimebase:(CMTimebaseRef)timebase {
    @synchronized(self) {
        if (timebase) CFRetain(timebase);
        if (_timebase) CFRelease(_timebase);
        _timebase = timebase;
    }
}
- (AVQueuedSampleBufferRenderingStatus)status { return _status; }
- (NSError *)error { return _error; }
- (BOOL)requiresFlushToResumeDecoding { return _status == AVQueuedSampleBufferRenderingStatusFailed; }
- (BOOL)isReadyForMoreMediaData {
    @synchronized(self) { return _status != AVQueuedSampleBufferRenderingStatusFailed && _frames.count < MANY; }
}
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
    CVImageBufferRef image = CMSampleBufferGetImageBuffer(buffer);
    CGImageRef picture = NULL;
    if (!image || VTCreateCGImageFromCVPixelBuffer(image, NULL, &picture)) { /* compressed, or an unknown format */
        [self _bn_setStatus:AVQueuedSampleBufferRenderingStatusFailed error:BNNoDecoder()];
        return;
    }
    BNFrame *frame = [BNFrame new];
    frame.contents = (__bridge_transfer id)picture;
    [self _bn_setStatus:AVQueuedSampleBufferRenderingStatusRendering error:nil];
    if (marked(buffer, kCMSampleAttachmentKey_DoNotDisplay)) return;
    CMTime due = CMSampleBufferGetOutputPresentationTimeStamp(buffer);
    BOOL now = marked(buffer, kCMSampleAttachmentKey_DisplayImmediately) || !CMTIME_IS_NUMERIC(due);
    frame.due = now ? -INFINITY : CMTimeGetSeconds(due);
    @synchronized(self) {
        [_frames addObject:frame];
        if (!_ticks) {
            _ticks = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
            __weak AVSampleBufferVideoRenderer *renderer = self;
            dispatch_source_set_timer(_ticks, DISPATCH_TIME_NOW, 2 * NSEC_PER_MSEC, NSEC_PER_MSEC / 2);
            dispatch_source_set_event_handler(_ticks, ^{ [renderer _bn_show]; });
            dispatch_resume(_ticks);
        }
    }
    if (NSThread.isMainThread) [self _bn_show];
}
/* Shows the last frame whose time has come, on the main thread. */
- (void)_bn_show {
    BNFrame *shown = nil;
    @synchronized(self) {
        double now = CMTimeGetSeconds(CMTimebaseGetTime(self.timebase));
        for (NSUInteger i = 0; i < _frames.count;) {
            BNFrame *frame = _frames[i];
            if (frame.due > now) {
                i++;
                continue;
            }
            if (!shown || frame.due >= shown.due || isinf(frame.due)) shown = frame;
            [_frames removeObjectAtIndex:i];
        }
        if (!_frames.count) BNStop(&_ticks);
    }
    if (shown) _layer.contents = shown.contents;
}
- (void)flush {
    @synchronized(self) { [_frames removeAllObjects]; }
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
    __weak AVSampleBufferVideoRenderer *renderer = self;
    [self stopRequestingMediaData];
    dispatch_source_t request = BNAskWhile(queue, ^{ return renderer.isReadyForMoreMediaData; }, block);
    @synchronized(self) { _request = request; }
}
- (void)stopRequestingMediaData {
    @synchronized(self) {
        BNStop(&_request);
    }
}
@end

@implementation AVSampleBufferDisplayLayer {
    AVLayerVideoGravity _videoGravity;
    AVSampleBufferVideoRenderer *_renderer;
    CMTimebaseRef _control;
}
- (instancetype)init {
    if ((self = [super init])) {
        _renderer = [[AVSampleBufferVideoRenderer alloc] initWithLayer:self];
        self.videoGravity = AVLayerVideoGravityResizeAspect;
    }
    return self;
}
- (void)dealloc {
    if (_control) CFRelease(_control);
}
- (AVLayerVideoGravity)videoGravity { return _videoGravity; }
- (void)setVideoGravity:(AVLayerVideoGravity)gravity {
    _videoGravity = [gravity copy];
    self.contentsGravity = BNContentsGravity(gravity);
}
- (AVSampleBufferVideoRenderer *)sampleBufferRenderer { return _renderer; }
- (CMTimebaseRef)timebase { return _renderer.timebase; }
- (CMTimebaseRef)controlTimebase { return _control; }
- (void)setControlTimebase:(CMTimebaseRef)timebase {
    if (timebase) CFRetain(timebase);
    if (_control) CFRelease(_control);
    _control = timebase;
    [_renderer _bn_setTimebase:timebase];
}
- (void)_bn_setTimebase:(CMTimebaseRef)timebase { [_renderer _bn_setTimebase:timebase ?: _control]; }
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
