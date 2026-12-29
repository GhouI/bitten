/* CAMetalDisplayLink: a display link that has each frame's drawable ready. */
#import <QuartzCore/QuartzCore.h>

@interface CAMetalDisplayLinkUpdate ()
- (instancetype)initWithDrawable:(id)drawable target:(CFTimeInterval)target presentation:(CFTimeInterval)presentation;
@end
@implementation CAMetalDisplayLinkUpdate
- (instancetype)initWithDrawable:(id)drawable target:(CFTimeInterval)target presentation:(CFTimeInterval)presentation {
    if ((self = [super init])) {
        _drawable = drawable;
        _targetTimestamp = target;
        _targetPresentationTimestamp = presentation;
    }
    return self;
}
@end

/* What the timer holds, so that the link itself can go. */
@interface BNMetalTick : NSObject
@property (weak) CAMetalDisplayLink *link;
@end
@interface CAMetalDisplayLink ()
- (void)_bn_tick;
@end
@implementation BNMetalTick
- (void)tick:(CADisplayLink *)link { [self.link _bn_tick]; }
@end

@implementation CAMetalDisplayLink {
    CAMetalLayer *_layer;
    CADisplayLink *_ticks;
}
- (instancetype)initWithMetalLayer:(CAMetalLayer *)layer {
    if ((self = [super init])) {
        BNMetalTick *tick = [BNMetalTick new];
        tick.link = self;
        _layer = layer;
        _preferredFrameLatency = 2;
        _ticks = [CADisplayLink _bn_displayLinkWithTarget:tick selector:@selector(tick:)];
    }
    return self;
}
- (void)dealloc { [_ticks invalidate]; }
/* A frame passes when every drawable is still in use. */
- (void)_bn_tick {
    id<CAMetalDisplayLinkDelegate> delegate = self.delegate;
    id drawable = delegate ? [_layer nextDrawable] : nil;
    if (!drawable) return;
    CFTimeInterval target = _ticks.targetTimestamp, frames = _preferredFrameLatency > 1 ? _preferredFrameLatency - 1 : 0;
    [delegate metalDisplayLink:self needsUpdate:[[CAMetalDisplayLinkUpdate alloc] initWithDrawable:drawable target:target
                                                                                      presentation:target + frames * _ticks.duration]];
}
- (void)addToRunLoop:(NSRunLoop *)runloop forMode:(NSRunLoopMode)mode { [_ticks addToRunLoop:runloop forMode:mode]; }
- (void)removeFromRunLoop:(NSRunLoop *)runloop forMode:(NSRunLoopMode)mode { [_ticks removeFromRunLoop:runloop forMode:mode]; }
- (void)invalidate { [_ticks invalidate]; }
- (BOOL)isPaused { return _ticks.isPaused; }
- (void)setPaused:(BOOL)paused { _ticks.paused = paused; }
- (CAFrameRateRange)preferredFrameRateRange { return _ticks.preferredFrameRateRange; }
- (void)setPreferredFrameRateRange:(CAFrameRateRange)range { _ticks.preferredFrameRateRange = range; }
@end
