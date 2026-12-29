/* CAMetalDisplayLink: a display link that brings the Metal layer's next
 * drawable with each tick, for its delegate to draw into. */
#import "CALayerInternal.h"

@implementation CAMetalDisplayLinkUpdate {
  @package
    id _drawable;
    CFTimeInterval _target, _shown;
}
- (id)drawable { return _drawable; }
- (CFTimeInterval)targetTimestamp { return _target; }
- (CFTimeInterval)targetPresentationTimestamp { return _shown; }
@end

@implementation CAMetalDisplayLink {
    CAMetalLayer *_layer;
    CADisplayLink *_link;
    __weak id<CAMetalDisplayLinkDelegate> _delegate;
}
@synthesize preferredFrameLatency = _preferredFrameLatency;
- (instancetype)initWithMetalLayer:(CAMetalLayer *)layer {
    if (!(self = [super init])) return nil;
    _layer = layer;
    _preferredFrameLatency = 2;
    _link = [CADisplayLink _bn_displayLinkWithTarget:self selector:@selector(_bn_tick:)];
    return self;
}
- (id<CAMetalDisplayLinkDelegate>)delegate { return _delegate; }
- (void)setDelegate:(id<CAMetalDisplayLinkDelegate>)d { _delegate = d; }
- (BOOL)isPaused { return _link.isPaused; }
- (void)setPaused:(BOOL)b { _link.paused = b; }
- (CAFrameRateRange)preferredFrameRateRange { return _link.preferredFrameRateRange; }
- (void)setPreferredFrameRateRange:(CAFrameRateRange)r { _link.preferredFrameRateRange = r; }
- (void)addToRunLoop:(NSRunLoop *)loop forMode:(NSRunLoopMode)mode {
    [_link addToRunLoop:loop forMode:mode];
    /* the run loop keeps the link, as macOS's does, until it is invalidated */
    objc_setAssociatedObject(_link, @selector(addToRunLoop:forMode:), self, OBJC_ASSOCIATION_RETAIN);
}
- (void)removeFromRunLoop:(NSRunLoop *)loop forMode:(NSRunLoopMode)mode {
    [_link removeFromRunLoop:loop forMode:mode];
    objc_setAssociatedObject(_link, @selector(addToRunLoop:forMode:), nil, OBJC_ASSOCIATION_RETAIN);
}
- (void)invalidate {
    [_link invalidate];
    objc_setAssociatedObject(_link, @selector(addToRunLoop:forMode:), nil, OBJC_ASSOCIATION_RETAIN);
}
- (void)_bn_tick:(CADisplayLink *)link {
    id<CAMetalDisplayLinkDelegate> d = _delegate;
    id drawable = d ? [_layer nextDrawable] : nil;
    if (!drawable) return;
    CAMetalDisplayLinkUpdate *u = [CAMetalDisplayLinkUpdate new];
    u->_drawable = drawable;
    u->_target = link.targetTimestamp;
    u->_shown = link.timestamp + link.duration * MAX(1, _preferredFrameLatency);
    [d metalDisplayLink:self needsUpdate:u];
}
@end
