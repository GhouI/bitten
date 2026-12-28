/* NSAnimationContext and animator proxies. Changes made in an animation
 * group take effect at once (there is no compositor to interpolate them);
 * completion handlers run when the outermost group ends, on the next turn
 * of the main loop, as they would after a zero-length animation. */

#import <AppKit/AppKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <math.h>

@implementation NSAnimationContext {
    NSTimeInterval _duration;
    id _timingFunction;
    BOOL _allowsImplicitAnimation;
    void (^_completionHandler)(void);
}
static NSMutableArray<NSAnimationContext *> *stack(void) {
    NSMutableDictionary *t = [NSThread currentThread].threadDictionary;
    NSMutableArray *s = t[@"BNAnimationContextStack"];
    if (!s) t[@"BNAnimationContextStack"] = s = [NSMutableArray array];
    return s;
}
+ (NSAnimationContext *)currentContext {
    NSMutableArray *s = stack();
    if (!s.count) {
        NSAnimationContext *c = [[NSAnimationContext alloc] init];
        c->_duration = 0.25;
        [s addObject:c];
    }
    return s.lastObject;
}
+ (void)beginGrouping {
    NSAnimationContext *c = [[NSAnimationContext alloc] init];
    c->_duration = 0.25;
    [stack() addObject:c];
}
+ (void)endGrouping {
    NSMutableArray *s = stack();
    if (!s.count) return;
    NSAnimationContext *c = s.lastObject;
    [s removeLastObject];
    void (^done)(void) = c->_completionHandler;
    if (done) dispatch_async(dispatch_get_main_queue(), done);
}
+ (void)runAnimationGroup:(void (^)(NSAnimationContext *))changes completionHandler:(void (^)(void))completion {
    [self beginGrouping];
    NSAnimationContext *c = [self currentContext];
    if (completion) c.completionHandler = completion;
    if (changes) changes(c);
    [self endGrouping];
}
+ (void)runAnimationGroup:(void (^)(NSAnimationContext *))changes {
    [self runAnimationGroup:changes completionHandler:nil];
}
- (NSTimeInterval)duration { return _duration; }
- (void)setDuration:(NSTimeInterval)d { _duration = d; }
- (id)timingFunction { return _timingFunction; }
- (void)setTimingFunction:(id)f { _timingFunction = f; }
- (BOOL)allowsImplicitAnimation { return _allowsImplicitAnimation; }
- (void)setAllowsImplicitAnimation:(BOOL)b { _allowsImplicitAnimation = b; }
- (void (^)(void))completionHandler { return _completionHandler; }
- (void)setCompletionHandler:(void (^)(void))h { _completionHandler = [h copy]; }
@end

/* The animator proxy is the object itself: setting a property through it
 * sets the property. */
@implementation NSView (BittenAnimator)
- (instancetype)animator { return self; }
- (NSDictionary *)animations { return objc_getAssociatedObject(self, @selector(animations)) ?: @{}; }
- (void)setAnimations:(NSDictionary *)a {
    objc_setAssociatedObject(self, @selector(animations), [a copy], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (id)animationForKey:(NSString *)key { return self.animations[key]; }
+ (id)defaultAnimationForKey:(NSString *)key { return nil; }
@end
@implementation NSWindow (BittenAnimator)
- (instancetype)animator { return self; }
- (NSDictionary *)animations { return objc_getAssociatedObject(self, @selector(animations)) ?: @{}; }
- (void)setAnimations:(NSDictionary *)a {
    objc_setAssociatedObject(self, @selector(animations), [a copy], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (id)animationForKey:(NSString *)key { return self.animations[key]; }
+ (id)defaultAnimationForKey:(NSString *)key { return nil; }
@end

/* NSAnimation: progress from 0 to 1 over a duration, reported through
 * -setCurrentProgress: (which subclasses override to draw). */
@interface NSAnimation : NSObject <NSCopying>
@property NSTimeInterval duration;
@property float frameRate;
@property NSInteger animationCurve, animationBlockingMode;
@property (weak) id delegate;
@property (nonatomic) float currentProgress;
@end
NSString *const NSAnimationProgressMarkNotification = @"NSAnimationProgressMarkNotification";
NSString *const NSAnimationProgressMark = @"NSAnimationProgressMark";
@implementation NSAnimation {
    NSTimer *_timer;
    NSDate *_start;
    NSArray<NSNumber *> *_marks;
}
- (instancetype)init { return [self initWithDuration:0.25 animationCurve:0]; }
- (instancetype)initWithDuration:(NSTimeInterval)duration animationCurve:(NSInteger)curve {
    if ((self = [super init])) {
        _duration = duration;
        _animationCurve = curve;
        _frameRate = 60;
    }
    return self;
}
- (id)copyWithZone:(NSZone *)zone {
    NSAnimation *a = [[[self class] alloc] initWithDuration:_duration animationCurve:_animationCurve];
    a.frameRate = _frameRate;
    a.animationBlockingMode = _animationBlockingMode;
    a.progressMarks = _marks;
    return a;
}
- (NSArray<NSNumber *> *)progressMarks { return _marks ?: @[]; }
- (void)setProgressMarks:(NSArray<NSNumber *> *)marks { _marks = [marks copy]; }
- (void)addProgressMark:(float)mark { _marks = [self.progressMarks arrayByAddingObject:@(mark)]; }
- (void)removeProgressMark:(float)mark {
    NSMutableArray *left = [self.progressMarks mutableCopy];
    [left removeObject:@(mark)];
    _marks = left;
}
- (NSArray<NSRunLoopMode> *)runLoopModesForAnimating { return nil; }
- (BOOL)isAnimating { return _timer != nil; }
- (float)currentValue {
    float p = _currentProgress;
    id delegate = _delegate;
    if ([delegate respondsToSelector:@selector(animation:valueForProgress:)])
        return ((float (*)(id, SEL, id, float))objc_msgSend)(delegate, @selector(animation:valueForProgress:), self, p);
    switch (_animationCurve) {
    case 0: return p * p * (3 - 2 * p); /* ease in and out */
    case 1: return p * p;               /* ease in */
    case 2: return p * (2 - p);         /* ease out */
    default: return p;
    }
}
- (void)_bnFinish:(BOOL)completed {
    if (!_timer) return;
    [_timer invalidate];
    _timer = nil;
    id delegate = _delegate;
    SEL ended = completed ? @selector(animationDidEnd:) : @selector(animationDidStop:);
    if ([delegate respondsToSelector:ended]) ((void (*)(id, SEL, id))objc_msgSend)(delegate, ended, self);
}
- (void)_bnStep:(NSTimer *)timer {
    double p = _duration > 0 ? -_start.timeIntervalSinceNow / _duration : 1;
    float before = _currentProgress;
    self.currentProgress = (float)fmin(fmax(p, 0), 1);
    for (NSNumber *mark in self.progressMarks) {
        if (mark.floatValue <= before || mark.floatValue > _currentProgress) continue;
        id delegate = _delegate;
        if ([delegate respondsToSelector:@selector(animation:didReachProgressMark:)])
            ((void (*)(id, SEL, id, float))objc_msgSend)(delegate, @selector(animation:didReachProgressMark:), self, mark.floatValue);
        [[NSNotificationCenter defaultCenter] postNotificationName:NSAnimationProgressMarkNotification object:self
                                                          userInfo:@{NSAnimationProgressMark : mark}];
    }
    if (p >= 1) [self _bnFinish:YES];
}
- (void)startAnimation {
    if (_timer) return;
    id delegate = _delegate;
    if ([delegate respondsToSelector:@selector(animationShouldStart:)] &&
        !((BOOL (*)(id, SEL, id))objc_msgSend)(delegate, @selector(animationShouldStart:), self)) return;
    float from = _currentProgress < 1 ? _currentProgress : 0;
    _currentProgress = from;
    _start = [NSDate dateWithTimeIntervalSinceNow:-from * _duration];
    _timer = [NSTimer timerWithTimeInterval:1 / fmax(_frameRate > 0 ? _frameRate : 60, 1) target:self
                                   selector:@selector(_bnStep:) userInfo:nil repeats:YES];
    NSRunLoop *loop = _animationBlockingMode == 0 ? [NSRunLoop currentRunLoop] : [NSRunLoop mainRunLoop];
    NSString *blocking = @"NSAnimationBlockingRunLoopMode";
    if (_animationBlockingMode == 0) {
        [loop addTimer:_timer forMode:blocking];
        while (_timer && [loop runMode:blocking beforeDate:[NSDate distantFuture]]) {}
    } else for (NSRunLoopMode mode in self.runLoopModesForAnimating ?: @[ NSRunLoopCommonModes ]) [loop addTimer:_timer forMode:mode];
}
- (void)stopAnimation { [self _bnFinish:NO]; }
- (void)startWhenAnimation:(NSAnimation *)a reachesProgress:(float)p {}
- (void)stopWhenAnimation:(NSAnimation *)a reachesProgress:(float)p {}
- (void)clearStartAnimation {}
- (void)clearStopAnimation {}
- (void)dealloc { [_timer invalidate]; }
@end
