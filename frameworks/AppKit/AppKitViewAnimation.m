/* NSAnimation: a value that goes from 0 to 1 over a time along a curve,
 * and NSViewAnimation: the frames and fading of views and windows driven
 * by one. */

#import <AppKit/AppKit.h>
#include <math.h>

NSString *const NSViewAnimationTargetKey = @"NSViewAnimationTargetKey";
NSString *const NSViewAnimationEffectKey = @"NSViewAnimationEffectKey";
NSString *const NSViewAnimationFadeInEffect = @"NSViewAnimationFadeInEffect";
NSString *const NSViewAnimationFadeOutEffect = @"NSViewAnimationFadeOutEffect";


NSNotificationName const NSAnimationProgressMarkNotification = @"NSAnimationProgressMarkNotification";
NSString *const NSAnimationProgressMark = @"NSAnimationProgressMark";

/* Another animation's progress that starts or stops this one. */
@interface _BNAnimationLink : NSObject {
@public
    __weak NSAnimation *target;
    float progress;
    BOOL start;
}
@end
@implementation _BNAnimationLink
@end

@implementation NSAnimation {
    NSTimeInterval _duration, _startedAt; /* _startedAt: when progress was 0 */
    NSAnimationCurve _curve;
    NSAnimationBlockingMode _blockingMode;
    float _frameRate, _progress;
    __weak id<NSAnimationDelegate> _delegate;
    NSMutableArray<NSNumber *> *_marks;
    NSMutableArray<_BNAnimationLink *> *_links;
    __weak NSAnimation *_startAfter, *_stopAfter;
    NSTimer *_timer; /* keeps the animation alive while it runs */
    BOOL _animating;
}
- (instancetype)initWithDuration:(NSTimeInterval)duration animationCurve:(NSAnimationCurve)curve {
    self = [super init];
    _duration = duration;
    _curve = curve;
    _marks = [NSMutableArray array];
    _links = [NSMutableArray array];
    return self;
}
- (instancetype)init { return [self initWithDuration:0.5 animationCurve:NSAnimationEaseInOut]; }
- (id)copyWithZone:(NSZone *)zone {
    NSAnimation *a = [[[self class] alloc] initWithDuration:_duration animationCurve:_curve];
    a->_blockingMode = _blockingMode;
    a->_frameRate = _frameRate;
    a->_progress = _progress;
    a->_delegate = _delegate;
    a->_marks = [_marks mutableCopy];
    return a;
}
- (NSTimeInterval)duration { return _duration; }
- (void)setDuration:(NSTimeInterval)d {
    if (d < 0) [NSException raise:NSInvalidArgumentException format:@"-[NSAnimation setDuration:]: negative duration"];
    _duration = d;
    _startedAt = [NSDate timeIntervalSinceReferenceDate] - _progress * d;
}
- (NSAnimationBlockingMode)animationBlockingMode { return _blockingMode; }
- (void)setAnimationBlockingMode:(NSAnimationBlockingMode)m { _blockingMode = m; }
- (float)frameRate { return _frameRate; }
- (void)setFrameRate:(float)r {
    if (r < 0) [NSException raise:NSInvalidArgumentException format:@"-[NSAnimation setFrameRate:]: negative rate"];
    _frameRate = r;
}
- (NSAnimationCurve)animationCurve { return _curve; }
- (void)setAnimationCurve:(NSAnimationCurve)c { _curve = c; }
- (id<NSAnimationDelegate>)delegate { return _delegate; }
- (void)setDelegate:(id<NSAnimationDelegate>)d { _delegate = d; }
- (BOOL)isAnimating { return _animating; }
- (NSArray<NSRunLoopMode> *)runLoopModesForAnimating { return nil; }

/* The height at x of the timing curve from (0, 0) to (1, 1) with control
 * points (x1, 0) and (x2, 1). */
static float curve_value(float x, float x1, float x2) {
    float lo = 0, hi = 1, t = x;
    for (int i = 0; i < 20; i++, t = (lo + hi) / 2) {
        float at = 3 * (1 - t) * (1 - t) * t * x1 + 3 * (1 - t) * t * t * x2 + t * t * t;
        if (at < x) lo = t;
        else hi = t;
    }
    return 3 * (1 - t) * t * t + t * t * t;
}
- (float)currentValue {
    id<NSAnimationDelegate> d = _delegate;
    if ([d respondsToSelector:@selector(animation:valueForProgress:)]) return [d animation:self valueForProgress:_progress];
    if (_progress <= 0 || _progress >= 1) return _progress;
    switch (_curve) {
    case NSAnimationEaseInOut: return curve_value(_progress, 0.42f, 0.58f);
    case NSAnimationEaseIn: return curve_value(_progress, 0.42f, 1);
    case NSAnimationEaseOut: return curve_value(_progress, 0, 0.58f);
    default: return _progress;
    }
}

- (NSArray<NSNumber *> *)progressMarks { return [_marks copy]; }
- (void)setProgressMarks:(NSArray<NSNumber *> *)marks { _marks = [NSMutableArray arrayWithArray:marks ?: @[]]; }
- (void)addProgressMark:(NSAnimationProgress)p {
    [self removeProgressMark:p];
    [_marks addObject:@(p)];
    [_marks sortUsingComparator:^NSComparisonResult(NSNumber *a, NSNumber *b) { return [a compare:b]; }];
}
- (void)removeProgressMark:(NSAnimationProgress)p { [_marks removeObject:@(p)]; }

- (void)_bn_drop:(NSAnimation *)a start:(BOOL)start {
    for (_BNAnimationLink *l in [_links copy])
        if (l->start == start && (!l->target || l->target == a)) [_links removeObject:l];
}
- (void)_bn_link:(NSAnimation *)a at:(float)p start:(BOOL)start {
    _BNAnimationLink *l = [_BNAnimationLink new];
    l->target = a;
    l->progress = p;
    l->start = start;
    [_links addObject:l];
}
- (void)startWhenAnimation:(NSAnimation *)a reachesProgress:(NSAnimationProgress)p {
    [self clearStartAnimation];
    [a _bn_link:self at:p start:YES];
    _startAfter = a;
}
- (void)stopWhenAnimation:(NSAnimation *)a reachesProgress:(NSAnimationProgress)p {
    [self clearStopAnimation];
    [a _bn_link:self at:p start:NO];
    _stopAfter = a;
}
- (void)clearStartAnimation {
    [_startAfter _bn_drop:self start:YES];
    _startAfter = nil;
}
- (void)clearStopAnimation {
    [_stopAfter _bn_drop:self start:NO];
    _stopAfter = nil;
}

- (NSAnimationProgress)currentProgress { return _progress; }
- (void)setCurrentProgress:(NSAnimationProgress)p {
    float from = _progress;
    _progress = fminf(fmaxf(p, 0), 1);
    _startedAt = [NSDate timeIntervalSinceReferenceDate] - _progress * _duration;
    if (_animating) [self _bn_passedFrom:from];
}
/* Reports the marks between the last progress and this one. */
- (void)_bn_passedFrom:(float)from {
    id<NSAnimationDelegate> d = _delegate;
    for (NSNumber *mark in self.progressMarks) {
        float m = mark.floatValue;
        if (m <= from || m > _progress) continue;
        if ([d respondsToSelector:@selector(animation:didReachProgressMark:)]) [d animation:self didReachProgressMark:m];
        [[NSNotificationCenter defaultCenter] postNotificationName:NSAnimationProgressMarkNotification object:self
                                                          userInfo:@{NSAnimationProgressMark : mark}];
    }
    for (_BNAnimationLink *l in [_links copy]) {
        if (l->progress > _progress || (l->progress <= from && from > 0)) continue;
        if (l->start) [l->target startAnimation];
        else [l->target stopAnimation];
    }
}

- (void)_bn_end {
    _animating = NO;
    [_timer invalidate];
    _timer = nil;
}
- (void)_bn_tick:(NSTimer *)t {
    if (!_animating) return;
    NSTimeInterval began = _startedAt;
    double p = _duration > 0 ? ([NSDate timeIntervalSinceReferenceDate] - began) / _duration : 1;
    self.currentProgress = (float)fmin(p, 1);
    if (!_animating) return; /* stopped by the program at this step */
    if (p < 1) {
        _startedAt = began; /* setting the progress rounds it */
        return;
    }
    [self _bn_end];
    id<NSAnimationDelegate> d = _delegate;
    if ([d respondsToSelector:@selector(animationDidEnd:)]) [d animationDidEnd:self];
}
- (void)_bn_scheduleIn:(NSArray<NSRunLoopMode> *)modes {
    NSTimeInterval step = 1.0 / (_frameRate > 0 ? _frameRate : 60);
    _timer = [NSTimer timerWithTimeInterval:step target:self selector:@selector(_bn_tick:) userInfo:nil repeats:YES];
    for (NSRunLoopMode mode in modes) [[NSRunLoop currentRunLoop] addTimer:_timer forMode:mode];
}
- (void)_bn_runIn:(NSRunLoopMode)mode {
    [self _bn_scheduleIn:@[ mode ]];
    while (_animating) @autoreleasepool {
        [[NSRunLoop currentRunLoop] runMode:mode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
    }
}
/* Goes on from where it was stopped, or from the start once it is over. */
- (void)startAnimation {
    if (_animating) return;
    id<NSAnimationDelegate> d = _delegate;
    if ([d respondsToSelector:@selector(animationShouldStart:)] && ![d animationShouldStart:self]) return;
    _animating = YES;
    self.currentProgress = _progress < 1 ? _progress : 0;
    if (!_animating) return;
    if (_blockingMode == NSAnimationBlocking) {
        NSAnimation *keep = self;
        [keep _bn_runIn:@"NSAnimationBlockingMode"];
    } else if (_blockingMode == NSAnimationNonblockingThreaded) {
        [NSThread detachNewThreadSelector:@selector(_bn_runIn:) toTarget:self withObject:NSDefaultRunLoopMode];
    } else {
        [self _bn_scheduleIn:self.runLoopModesForAnimating
                                 ?: @[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode, NSEventTrackingRunLoopMode ]];
    }
}
- (void)stopAnimation {
    if (!_animating) return;
    NSAnimation *keep = self; /* the timer may hold the last reference */
    [keep _bn_end];
    id<NSAnimationDelegate> d = _delegate;
    if ([d respondsToSelector:@selector(animationDidStop:)]) [d animationDidStop:keep];
}
@end

@implementation NSViewAnimation {
    NSArray<NSDictionary *> *_viewAnimations;
    NSArray<NSValue *> *_from; /* the frames at the start, for entries that name none */
}
- (instancetype)initWithViewAnimations:(NSArray<NSDictionary *> *)animations {
    self = [super init];
    self.viewAnimations = animations;
    return self;
}
- (id)copyWithZone:(NSZone *)zone {
    NSViewAnimation *a = [super copyWithZone:zone];
    a.viewAnimations = _viewAnimations;
    return a;
}
- (NSArray<NSDictionary *> *)viewAnimations { return _viewAnimations ?: @[]; }
- (void)setViewAnimations:(NSArray<NSDictionary *> *)a {
    _viewAnimations = [a copy];
    _from = nil;
}
- (void)startAnimation {
    if (!self.isAnimating && (self.currentProgress <= 0 || self.currentProgress >= 1)) _from = nil;
    [super startAnimation];
}
- (void)setCurrentProgress:(NSAnimationProgress)p {
    [super setCurrentProgress:p];
    if (!_from) {
        NSMutableArray *from = [NSMutableArray array];
        for (NSDictionary *d in _viewAnimations)
            [from addObject:d[NSViewAnimationStartFrameKey] ?: [NSValue valueWithRect:[d[NSViewAnimationTargetKey] frame]]];
        _from = from;
    }
    float v = self.currentValue;
    BOOL over = self.currentProgress >= 1;
    NSUInteger i = 0;
    for (NSDictionary *d in _viewAnimations) {
        id target = d[NSViewAnimationTargetKey];
        NSWindow *window = [target isKindOfClass:[NSWindow class]] ? target : nil;
        NSView *view = window ? nil : target;
        NSRect a = [_from[i++] rectValue], b = d[NSViewAnimationEndFrameKey] ? [d[NSViewAnimationEndFrameKey] rectValue] : a;
        NSRect r = over ? b : NSMakeRect(a.origin.x + (b.origin.x - a.origin.x) * v, a.origin.y + (b.origin.y - a.origin.y) * v,
                                         a.size.width + (b.size.width - a.size.width) * v,
                                         a.size.height + (b.size.height - a.size.height) * v);
        if (!NSEqualRects(r, [target frame])) {
            if (window) [window setFrame:r display:YES];
            else view.frame = r;
        }
        NSString *effect = d[NSViewAnimationEffectKey];
        if ([effect isEqual:NSViewAnimationFadeInEffect]) {
            [target setAlphaValue:v];
            if (view.isHidden) view.hidden = NO;
            if (window && !window.isVisible) [window orderFront:self];
        } else if ([effect isEqual:NSViewAnimationFadeOutEffect]) {
            /* it ends hidden, and opaque for when it is shown again */
            if (over) {
                if (window) [window orderOut:self];
                else view.hidden = YES;
            }
            [target setAlphaValue:over ? 1 : 1 - v];
        }
    }
}
@end
