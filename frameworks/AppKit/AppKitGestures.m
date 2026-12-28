/* Gesture recognizers. A window shows a press, and the drags and release
 * after it, to the recognizers of the view under it and of the views that
 * one is in (-[NSWindow sendEvent:] asks bn_gestures_take). Once one
 * recognizes its gesture the view gets no more of those events; until then
 * a recognizer may also hold back the press. There is no trackpad, so
 * magnification and rotation come only from programs' own events. */
#import <AppKit/AppKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <math.h>

@interface NSObject (BittenGestureDelegate)
- (BOOL)gestureRecognizer:(NSGestureRecognizer *)r shouldAttemptToRecognizeWithEvent:(NSEvent *)event;
- (BOOL)gestureRecognizer:(NSGestureRecognizer *)r shouldRecognizeSimultaneouslyWithGestureRecognizer:(NSGestureRecognizer *)other;
@end
@interface NSGestureRecognizer (BittenEvents)
- (void)mouseDown:(NSEvent *)event;
- (void)rightMouseDown:(NSEvent *)event;
- (void)mouseDragged:(NSEvent *)event;
- (void)rightMouseDragged:(NSEvent *)event;
- (void)mouseUp:(NSEvent *)event;
- (void)rightMouseUp:(NSEvent *)event;
- (void)reset;
@end

static BOOL under_way(NSGestureRecognizerState s) { return s == NSGestureRecognizerStateBegan || s == NSGestureRecognizerStateChanged; }
static BOOL recognized(NSGestureRecognizer *r) { return under_way(r.state) || r.state == NSGestureRecognizerStateEnded; }
static CGFloat distance(NSPoint a, NSPoint b) { return hypot(a.x - b.x, a.y - b.y); }

@implementation NSGestureRecognizer {
  @protected
    __weak id _target;
    SEL _action;
    __weak NSView *_view;
    NSGestureRecognizerState _state;
    BOOL _enabled, _delays;
    __weak id<NSGestureRecognizerDelegate> _delegate;
    NSPoint _location; /* the last event's, in the window */
}
- (instancetype)initWithTarget:(id)target action:(SEL)action {
    if ((self = [super init])) {
        _target = target;
        _action = action;
        _enabled = YES;
    }
    return self;
}
- (instancetype)init { return [self initWithTarget:nil action:NULL]; }
- (id)target { return _target; }
- (void)setTarget:(id)t { _target = t; }
- (SEL)action { return _action; }
- (void)setAction:(SEL)a { _action = a; }
- (NSView *)view { return _view; }
- (void)_bn_setView:(NSView *)v { _view = v; }
- (BOOL)isEnabled { return _enabled; }
- (void)setEnabled:(BOOL)e {
    _enabled = e;
    if (!e && under_way(_state)) self.state = NSGestureRecognizerStateCancelled;
}
- (id<NSGestureRecognizerDelegate>)delegate { return _delegate; }
- (void)setDelegate:(id<NSGestureRecognizerDelegate>)d { _delegate = d; }
- (BOOL)delaysPrimaryMouseButtonEvents { return _delays; }
- (void)setDelaysPrimaryMouseButtonEvents:(BOOL)b { _delays = b; }
- (NSUInteger)modifierFlags { return NSApp.currentEvent.modifierFlags; }

- (NSGestureRecognizerState)state { return _state; }
/* Every state but possible and failed is reported to the target. A gesture
 * the delegate does not allow to start fails instead. */
- (void)setState:(NSGestureRecognizerState)s {
    id<NSGestureRecognizerDelegate> d = _delegate;
    BOOL starts = _state == NSGestureRecognizerStatePossible && (s == NSGestureRecognizerStateBegan || s == NSGestureRecognizerStateEnded);
    if (starts && [d respondsToSelector:@selector(gestureRecognizerShouldBegin:)] && ![d gestureRecognizerShouldBegin:self])
        s = NSGestureRecognizerStateFailed;
    _state = s;
    if (s != NSGestureRecognizerStatePossible && s != NSGestureRecognizerStateFailed) [self _bn_fire];
}
- (void)_bn_fire {
    id t = _target;
    if (t && _action) ((void (*)(id, SEL, id))objc_msgSend)(t, _action, self);
}
- (void)reset {}
- (void)_bn_over {
    _state = NSGestureRecognizerStatePossible;
    [self reset];
}

- (NSPoint)_bn_windowLocation { return _location; }
- (void)_bn_setWindowLocation:(NSPoint)p { _location = p; }
- (NSPoint)locationInView:(NSView *)view { return view ? [view convertPoint:_location fromView:nil] : _location; }

/* For subclasses. */
- (void)mouseDown:(NSEvent *)event {}
- (void)rightMouseDown:(NSEvent *)event {}
- (void)otherMouseDown:(NSEvent *)event {}
- (void)mouseDragged:(NSEvent *)event {}
- (void)rightMouseDragged:(NSEvent *)event {}
- (void)otherMouseDragged:(NSEvent *)event {}
- (void)mouseUp:(NSEvent *)event {}
- (void)rightMouseUp:(NSEvent *)event {}
- (void)otherMouseUp:(NSEvent *)event {}
- (void)keyDown:(NSEvent *)event {}
- (void)keyUp:(NSEvent *)event {}
- (void)flagsChanged:(NSEvent *)event {}
- (void)magnifyWithEvent:(NSEvent *)event {}
- (void)rotateWithEvent:(NSEvent *)event {}
- (BOOL)canPreventGestureRecognizer:(NSGestureRecognizer *)other { return YES; }
- (BOOL)canBePreventedByGestureRecognizer:(NSGestureRecognizer *)other { return YES; }
- (BOOL)shouldRequireFailureOfGestureRecognizer:(NSGestureRecognizer *)other { return NO; }
- (BOOL)shouldBeRequiredToFailByGestureRecognizer:(NSGestureRecognizer *)other { return NO; }
@end

/* The recognizers here follow one press of one of the buttons in their
 * mask; the left and right events go through the same three methods. */
@interface BNPressRecognizer ()
- (void)_bn_pressed:(NSEvent *)event;
- (void)_bn_moved:(NSEvent *)event;
- (void)_bn_released:(NSEvent *)event;
@end
@implementation BNPressRecognizer
- (instancetype)initWithTarget:(id)target action:(SEL)action {
    if ((self = [super initWithTarget:target action:action])) _buttons = 1;
    return self;
}
- (NSUInteger)buttonMask { return _buttons; }
- (void)setButtonMask:(NSUInteger)m { _buttons = m; }
- (NSInteger)numberOfTouchesRequired { return 1; }
- (void)setNumberOfTouchesRequired:(NSInteger)n {}
- (void)_bn_press:(NSEvent *)event button:(NSUInteger)button {
    if (!(_buttons & button)) {
        self.state = NSGestureRecognizerStateFailed;
        return;
    }
    _start = event.locationInWindow;
    [self _bn_pressed:event];
}
- (void)_bn_pressed:(NSEvent *)event {}
- (void)_bn_moved:(NSEvent *)event {}
- (void)_bn_released:(NSEvent *)event {}
- (void)mouseDown:(NSEvent *)event { [self _bn_press:event button:1]; }
- (void)rightMouseDown:(NSEvent *)event { [self _bn_press:event button:2]; }
- (void)mouseDragged:(NSEvent *)event { [self _bn_moved:event]; }
- (void)rightMouseDragged:(NSEvent *)event { [self _bn_moved:event]; }
- (void)mouseUp:(NSEvent *)event { [self _bn_released:event]; }
- (void)rightMouseUp:(NSEvent *)event { [self _bn_released:event]; }
@end

enum { CLICK_SLOP = 5, PAN_SLOP = 3 };

@implementation NSClickGestureRecognizer {
    NSInteger _clicks;
}
- (instancetype)initWithTarget:(id)target action:(SEL)action {
    if ((self = [super initWithTarget:target action:action])) {
        _clicks = 1;
        _delays = YES;
    }
    return self;
}
- (NSInteger)numberOfClicksRequired { return _clicks; }
- (void)setNumberOfClicksRequired:(NSInteger)n { _clicks = n; }
- (void)_bn_pressed:(NSEvent *)event {
    if (event.clickCount % MAX(_clicks, 1)) self.state = NSGestureRecognizerStateFailed;
}
- (void)_bn_moved:(NSEvent *)event {
    if (distance(event.locationInWindow, _start) > CLICK_SLOP) self.state = NSGestureRecognizerStateFailed;
}
- (void)_bn_released:(NSEvent *)event { self.state = NSGestureRecognizerStateEnded; }
@end

@implementation NSPressGestureRecognizer {
    NSTimeInterval _minimumPressDuration;
    CGFloat _allowableMovement;
    NSTimer *_timer;
}
- (instancetype)initWithTarget:(id)target action:(SEL)action {
    if ((self = [super initWithTarget:target action:action])) {
        _minimumPressDuration = 0.5;
        _allowableMovement = 10;
        _delays = YES;
    }
    return self;
}
- (NSTimeInterval)minimumPressDuration { return _minimumPressDuration; }
- (void)setMinimumPressDuration:(NSTimeInterval)d { _minimumPressDuration = d; }
- (CGFloat)allowableMovement { return _allowableMovement; }
- (void)setAllowableMovement:(CGFloat)m { _allowableMovement = m; }
- (void)reset {
    [_timer invalidate];
    _timer = nil;
}
- (void)_bn_pressed:(NSEvent *)event {
    __weak NSPressGestureRecognizer *me = self;
    _timer = [NSTimer scheduledTimerWithTimeInterval:_minimumPressDuration repeats:NO block:^(NSTimer *t) {
        if (me.state == NSGestureRecognizerStatePossible) me.state = NSGestureRecognizerStateBegan;
    }];
}
- (void)_bn_moved:(NSEvent *)event {
    if (under_way(_state)) self.state = NSGestureRecognizerStateChanged;
    else if (distance(event.locationInWindow, _start) > _allowableMovement) self.state = NSGestureRecognizerStateFailed;
}
- (void)_bn_released:(NSEvent *)event { self.state = under_way(_state) ? NSGestureRecognizerStateEnded : NSGestureRecognizerStateFailed; }
@end

@implementation NSPanGestureRecognizer {
    NSPoint _from, _last, _velocity; /* in the window */
    NSTimeInterval _lastTime;
}
static NSPoint in_view(NSPoint a, NSPoint b, NSView *view) { /* the way from a to b */
    if (view) a = [view convertPoint:a fromView:nil], b = [view convertPoint:b fromView:nil];
    return NSMakePoint(b.x - a.x, b.y - a.y);
}
- (NSPoint)translationInView:(NSView *)view { return in_view(_from, _location, view); }
- (void)setTranslation:(NSPoint)t inView:(NSView *)view {
    NSPoint here = view ? [view convertPoint:_location fromView:nil] : _location;
    here = NSMakePoint(here.x - t.x, here.y - t.y);
    _from = view ? [view convertPoint:here toView:nil] : here;
}
- (NSPoint)velocityInView:(NSView *)view { return in_view(NSZeroPoint, _velocity, view); }
- (void)_bn_pressed:(NSEvent *)event {
    _from = _last = _start;
    _velocity = NSZeroPoint;
    _lastTime = event.timestamp;
}
- (void)_bn_moved:(NSEvent *)event {
    NSPoint p = event.locationInWindow;
    NSTimeInterval passed = event.timestamp - _lastTime;
    if (passed > 0) _velocity = NSMakePoint((p.x - _last.x) / passed, (p.y - _last.y) / passed);
    _last = p;
    _lastTime = event.timestamp;
    if (under_way(_state)) self.state = NSGestureRecognizerStateChanged;
    else if (distance(p, _start) > PAN_SLOP) self.state = NSGestureRecognizerStateBegan;
}
- (void)_bn_released:(NSEvent *)event { self.state = under_way(_state) ? NSGestureRecognizerStateEnded : NSGestureRecognizerStateFailed; }
@end

@implementation NSMagnificationGestureRecognizer
@end
@implementation NSRotationGestureRecognizer
- (CGFloat)rotationInDegrees { return self.rotation * 180 / M_PI; }
- (void)setRotationInDegrees:(CGFloat)degrees { self.rotation = degrees * M_PI / 180; }
@end

@implementation NSView (BittenGestures)
- (NSArray<NSGestureRecognizer *> *)gestureRecognizers {
    return [objc_getAssociatedObject(self, @selector(gestureRecognizers)) copy] ?: @[];
}
- (void)setGestureRecognizers:(NSArray<NSGestureRecognizer *> *)g {
    for (NSGestureRecognizer *r in self.gestureRecognizers) [r _bn_setView:nil];
    objc_setAssociatedObject(self, @selector(gestureRecognizers), [g mutableCopy], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    for (NSGestureRecognizer *r in g) [r _bn_setView:self];
}
- (void)addGestureRecognizer:(NSGestureRecognizer *)r {
    NSMutableArray *a = objc_getAssociatedObject(self, @selector(gestureRecognizers));
    if (!a) objc_setAssociatedObject(self, @selector(gestureRecognizers), a = [NSMutableArray array],
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (r && ![a containsObject:r]) [a addObject:r];
    [r _bn_setView:self];
}
- (void)removeGestureRecognizer:(NSGestureRecognizer *)r {
    [objc_getAssociatedObject(self, @selector(gestureRecognizers)) removeObject:r];
    [r _bn_setView:nil];
}
@end

/* ---- events ---- */

/* A press the recognizers are following. */
@interface BNGesturePress : NSObject {
  @public
    NSArray<NSGestureRecognizer *> *recognizers; /* the innermost view's first */
    NSView *target;
    NSEvent *held; /* the press, while the view has not seen it */
}
@end
@implementation BNGesturePress
@end
static char press_key;

/* What the recognizers do with an event, once one has begun: it alone goes
 * on, with those it may be recognized alongside. */
static BOOL offer(BNGesturePress *press, SEL message, NSEvent *event) {
    for (NSGestureRecognizer *r in press->recognizers) {
        if (r.state == NSGestureRecognizerStateFailed || r.state == NSGestureRecognizerStateCancelled) continue;
        BOOL before = recognized(r);
        [r _bn_setWindowLocation:event.locationInWindow];
        ((void (*)(id, SEL, id))objc_msgSend)(r, message, event);
        if (before || !recognized(r)) continue;
        for (NSGestureRecognizer *other in press->recognizers) {
            if (other == r || recognized(other)) continue;
            BOOL both = NO;
            for (int i = 0; i < 2 && !both; i++) {
                id d = i ? other.delegate : r.delegate;
                if ([d respondsToSelector:@selector(gestureRecognizer:shouldRecognizeSimultaneouslyWithGestureRecognizer:)])
                    both = [d gestureRecognizer:i ? other : r shouldRecognizeSimultaneouslyWithGestureRecognizer:i ? r : other];
            }
            if (!both) other.state = NSGestureRecognizerStateFailed;
        }
    }
    for (NSGestureRecognizer *r in press->recognizers)
        if (recognized(r)) return YES;
    return NO;
}

/* Shows an event for `target` to the recognizers over it. YES when the view
 * is not to have it. */
BOOL bn_gestures_take(NSWindow *window, NSView *target, NSEvent *event) {
    BNGesturePress *press = objc_getAssociatedObject(window, &press_key);
    BOOL right = event.type == NSEventTypeRightMouseDown || event.type == NSEventTypeRightMouseDragged || event.type == NSEventTypeRightMouseUp;
    if (event.type == NSEventTypeLeftMouseDown || event.type == NSEventTypeRightMouseDown) {
        NSMutableArray *all = [NSMutableArray array];
        for (NSView *v = target; v; v = v.superview) {
            for (NSGestureRecognizer *r in v.gestureRecognizers) {
                id d = r.delegate;
                if (r.isEnabled && (![d respondsToSelector:@selector(gestureRecognizer:shouldAttemptToRecognizeWithEvent:)] ||
                                    [d gestureRecognizer:r shouldAttemptToRecognizeWithEvent:event])) [all addObject:r];
            }
            /* A control answers its own clicks, whatever it is in. */
            if ([v isKindOfClass:NSControl.class] && [(NSControl *)v isEnabled]) break;
        }
        objc_setAssociatedObject(window, &press_key, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!all.count) return NO;
        press = [BNGesturePress new];
        press->recognizers = all;
        press->target = target;
        objc_setAssociatedObject(window, &press_key, press, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (offer(press, right ? @selector(rightMouseDown:) : @selector(mouseDown:), event)) return YES;
        for (NSGestureRecognizer *r in all)
            if (r.delaysPrimaryMouseButtonEvents && r.state == NSGestureRecognizerStatePossible) press->held = event;
        return press->held != nil;
    }
    if (!press) return NO;
    BOOL up = event.type == NSEventTypeLeftMouseUp || event.type == NSEventTypeRightMouseUp;
    BOOL taken = offer(press, up ? right ? @selector(rightMouseUp:) : @selector(mouseUp:)
                                 : right ? @selector(rightMouseDragged:) : @selector(mouseDragged:), event);
    if (up) {
        objc_setAssociatedObject(window, &press_key, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        for (NSGestureRecognizer *r in press->recognizers) [r _bn_over];
    }
    if (taken) {
        press->held = nil;
        return YES;
    }
    if (!press->held) return NO;
    for (NSGestureRecognizer *r in press->recognizers)
        if (!up && r.delaysPrimaryMouseButtonEvents && r.state == NSGestureRecognizerStatePossible) return YES;
    /* No gesture after all: the view gets the press, and finds this event
     * next in the queue, as it does if it follows the mouse itself. */
    NSEvent *held = press->held;
    press->held = nil;
    objc_setAssociatedObject(window, &press_key, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!up)
        for (NSGestureRecognizer *r in press->recognizers) [r _bn_over];
    [NSApp postEvent:event atStart:YES];
    if (right) [press->target rightMouseDown:held];
    else [press->target mouseDown:held];
    return YES;
}
