/* NSScroller: its parts, what the mouse does with them, and how overlay
 * scrollers come and go. */
#import <AppKit/AppKit.h>
#include <math.h>
#import "AppKitScrollPrivate.h"

@interface NSResponder (BittenCoding)
- (void)encodeWithCoder:(NSCoder *)coder;
- (nullable instancetype)initWithCoder:(NSCoder *)coder;
@end

/* How long an overlay scroller stays after the last scroll, and how long it
 * takes to fade. Apple gives no numbers. */
static const NSTimeInterval kStays = 0.7, kFades = 0.25, kStep = 1.0 / 30;

static NSScrollerStyle preferred_style = NSScrollerStyleOverlay;
static NSScrollerStyle style_from_settings(void) {
    NSString *s = [NSUserDefaults.standardUserDefaults stringForKey:@"AppleShowScrollBars"];
    return [s isEqualToString:@"Always"] ? NSScrollerStyleLegacy : NSScrollerStyleOverlay;
}
NSArray<NSScrollView *> *bn_scroll_views(void); /* AppKitScroll.m */
static void settings_changed(void) {
    NSScrollerStyle now = style_from_settings();
    if (now == preferred_style) return;
    preferred_style = now;
    for (NSScrollView *v in bn_scroll_views()) [v _bn_takeStyle:now];
    [NSNotificationCenter.defaultCenter postNotificationName:NSPreferredScrollerStyleDidChangeNotification object:nil];
}

@implementation NSScroller {
    double _value;
    CGFloat _knobProportion;
    NSScrollerStyle _style;
    NSScrollerKnobStyle _knobStyle;
    NSScrollerPart _hitPart;
    BOOL _fades, _inside, _held;        /* the pointer is in it, or holds its knob */
    __weak NSScroller *_partner;
    CGFloat _shown;                     /* 0 gone, 1 there */
    NSTimeInterval _until;
    NSTimer *_timer;
}
- (void)dealloc { [_timer invalidate]; }
+ (CGFloat)scrollerWidthForControlSize:(NSControlSize)size scrollerStyle:(NSScrollerStyle)style {
    BOOL small = size == NSControlSizeSmall || size == NSControlSizeMini;
    return style == NSScrollerStyleOverlay ? (small ? 14 : 16) : (small ? 11 : 15);
}
/* The user's "Show scroll bars" setting. Without one macOS goes by the pointing
 * device; the display does not tell which, so bars overlay, the same on every
 * machine. */
+ (NSScrollerStyle)preferredScrollerStyle {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        preferred_style = style_from_settings();
        [NSNotificationCenter.defaultCenter addObserverForName:NSUserDefaultsDidChangeNotification object:nil queue:nil
                                                    usingBlock:^(NSNotification *n) {
            if (NSThread.isMainThread) settings_changed();
            else dispatch_async(dispatch_get_main_queue(), ^{ settings_changed(); });
        }];
    });
    return preferred_style;
}
/* A subclass says so itself, once it is ready for them. */
+ (BOOL)isCompatibleWithOverlayScrollers { return self == [NSScroller class]; }
- (double)doubleValue { return _value; }
- (void)setDoubleValue:(double)v {
    v = v > 1 ? 1 : v > 0 ? v : 0;
    if (v == _value) return;
    _value = v;
    self.needsDisplay = YES;
}
- (float)floatValue { return (float)_value; }
- (void)setFloatValue:(float)v { self.doubleValue = v; }
- (CGFloat)knobProportion { return _knobProportion; }
- (void)setKnobProportion:(CGFloat)p {
    p = p > 1 ? 1 : p > 0 ? p : 0;
    if (p == _knobProportion) return;
    _knobProportion = p;
    self.needsDisplay = YES;
}
- (NSScrollerStyle)scrollerStyle { return _style; }
- (void)setScrollerStyle:(NSScrollerStyle)s {
    _style = s;
    self.needsDisplay = YES;
}
- (NSScrollerKnobStyle)knobStyle { return _knobStyle; }
- (void)setKnobStyle:(NSScrollerKnobStyle)s {
    _knobStyle = s;
    self.needsDisplay = YES;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    if (!coder.allowsKeyedCoding) return;
    [coder encodeDouble:_value forKey:@"NSValue"];
    [coder encodeDouble:_knobProportion forKey:@"NSPercent"];
    [coder encodeInteger:(NSInteger)_style forKey:@"NSScrollerStyle"];
    [coder encodeInteger:(NSInteger)_knobStyle forKey:@"NSScrollerKnobStyle"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if (!(self = [super initWithCoder:coder])) return nil;
    if (!coder.allowsKeyedCoding) return self;
    if ([coder containsValueForKey:@"NSValue"]) self.doubleValue = [coder decodeDoubleForKey:@"NSValue"];
    if ([coder containsValueForKey:@"NSPercent"]) _knobProportion = [coder decodeDoubleForKey:@"NSPercent"];
    if ([coder containsValueForKey:@"NSScrollerStyle"])
        _style = (NSScrollerStyle)[coder decodeIntegerForKey:@"NSScrollerStyle"];
    if ([coder containsValueForKey:@"NSScrollerKnobStyle"])
        _knobStyle = (NSScrollerKnobStyle)[coder decodeIntegerForKey:@"NSScrollerKnobStyle"];
    return self;
}
+ (CGFloat)scrollerWidth { return [self scrollerWidthForControlSize:NSControlSizeRegular]; }
+ (CGFloat)scrollerWidthForControlSize:(NSControlSize)size {
    return [self scrollerWidthForControlSize:size scrollerStyle:NSScrollerStyleLegacy];
}
/* The value grows downwards and to the right. */
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (BOOL)_bn_vertical { return self.bounds.size.height >= self.bounds.size.width; }
- (NSScrollerPart)hitPart { return _hitPart; }
/* Scrollers have had no arrows since OS X 10.7: it is the knob that needs room. */
- (NSUsableScrollerParts)usableParts {
    NSSize s = self.bounds.size;
    return MAX(s.width, s.height) >= 2 * MIN(s.width, s.height) + 4 ? NSAllScrollerParts : NSNoScrollerParts;
}
- (void)checkSpaceForParts { self.needsDisplay = YES; }
- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    [self checkSpaceForParts];
}
- (NSRect)rectForPart:(NSScrollerPart)part {
    NSRect b = self.bounds;
    BOOL vertical = self._bn_vertical;
    CGFloat length = vertical ? b.size.height : b.size.width, knob = MIN(length, MAX(20, length * _knobProportion));
    CGFloat at = (length - knob) * _value, from, to;
    if (part == NSScrollerKnobSlot) return b;
    if (self.usableParts == NSNoScrollerParts) return NSZeroRect;
    switch (part) {
    case NSScrollerKnob: from = at, to = at + knob; break;
    case NSScrollerDecrementPage: from = 0, to = at; break;
    case NSScrollerIncrementPage: from = at + knob, to = length; break;
    default: return NSZeroRect;
    }
    if (to <= from) return NSZeroRect;
    return vertical ? NSMakeRect(0, from, b.size.width, to - from) : NSMakeRect(from, 0, to - from, b.size.height);
}
- (NSScrollerPart)testPart:(NSPoint)point {
    NSPoint p = [self convertPoint:point fromView:nil];
    static const NSScrollerPart parts[] = {NSScrollerKnob, NSScrollerDecrementPage, NSScrollerIncrementPage, NSScrollerKnobSlot};
    for (size_t i = 0; i < sizeof parts / sizeof *parts; i++)
        if (NSMouseInRect(p, [self rectForPart:parts[i]], YES)) return parts[i];
    return NSScrollerNoPart;
}

/* ---- coming and going ---- */

- (BOOL)_bn_isOverlaid { return _fades && _style == NSScrollerStyleOverlay; }
- (BOOL)_bn_isPinned { return _inside || _held; }
- (void)_bn_fadeWith:(NSScroller *)partner {
    _partner = partner;
    if (_fades) return;
    _fades = YES;
    self.needsDisplay = YES;
    [self addTrackingArea:[[NSTrackingArea alloc]
                              initWithRect:NSZeroRect
                                   options:NSTrackingMouseEnteredAndExited | NSTrackingMouseMoved | NSTrackingActiveAlways |
                                           NSTrackingInVisibleRect
                                     owner:self
                                  userInfo:nil]];
}
- (void)_bn_reveal {
    if (!self._bn_isOverlaid || _knobProportion >= 1 || !self.window) return;
    _until = NSDate.timeIntervalSinceReferenceDate + kStays;
    if (_shown < 1) {
        _shown = 1;
        self.needsDisplay = YES;
    }
    if (!_timer) [self _bn_tickAfter:kStays];
}
- (void)_bn_tickAfter:(NSTimeInterval)wait {
    __weak NSScroller *me = self;
    _timer = [NSTimer timerWithTimeInterval:wait repeats:NO block:^(NSTimer *t) { [me _bn_tick]; }];
    [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
}
- (void)_bn_tick {
    _timer = nil;
    if (!_shown) return;
    NSScroller *partner = _partner;
    NSTimeInterval now = NSDate.timeIntervalSinceReferenceDate;
    if (self._bn_isPinned || (partner && partner->_shown && partner._bn_isPinned)) _until = now + kStays;
    if (now < _until) {
        [self _bn_tickAfter:_until - now];
        return;
    }
    _shown = MAX(0, _shown - kStep / kFades);
    self.needsDisplay = YES;
    if (_shown) [self _bn_tickAfter:kStep];
}
- (void)_bn_pointer:(BOOL)inside {
    if (inside && (!self._bn_isOverlaid || !_shown)) return;
    if (inside) [self _bn_reveal];
    if (_inside == inside) return;
    _inside = inside;
    _until = NSDate.timeIntervalSinceReferenceDate + kStays;
    self.needsDisplay = YES;
}
- (void)mouseEntered:(NSEvent *)event { [self _bn_pointer:YES]; }
- (void)mouseMoved:(NSEvent *)event { [self _bn_pointer:YES]; }
- (void)mouseExited:(NSEvent *)event { [self _bn_pointer:NO]; }
/* What an overlay scroller covers is the content's until the scroller shows. */
- (NSView *)hitTest:(NSPoint)point {
    if (self._bn_isOverlaid && !_shown) return nil;
    return [super hitTest:point];
}

/* ---- drawing ---- */

- (void)drawKnobSlotInRect:(NSRect)rect highlight:(BOOL)highlight {
    [[[NSColor labelColor] colorWithAlphaComponent:0.06] setFill];
    NSRectFillUsingOperation(rect, NSCompositingOperationSourceOver);
}
/* An overlay scroller's knob is slim, at the outer edge, until the pointer
 * comes to it. By default it is dark with a light edge, to show on anything. */
- (void)drawKnob {
    NSRect r = [self rectForPart:NSScrollerKnob];
    if (NSIsEmptyRect(r)) return;
    BOOL vertical = self._bn_vertical, overlay = _style == NSScrollerStyleOverlay;
    CGFloat across = vertical ? r.size.width : r.size.height, side = MAX(2, floor(across / 4)), wide = across - 2 * side;
    if (overlay && self._bn_isOverlaid) {
        wide = self._bn_isPinned ? across - 5 : floor(across / 2) - 1;
        BOOL onLeft = vertical && self.userInterfaceLayoutDirection == NSUserInterfaceLayoutDirectionRightToLeft;
        side = onLeft ? 2 : across - 2 - wide;
    }
    r = vertical ? NSMakeRect(r.origin.x + side, r.origin.y + 2, wide, r.size.height - 4)
                 : NSMakeRect(r.origin.x + 2, r.origin.y + side, r.size.width - 4, wide);
    CGFloat radius = MIN(r.size.width, r.size.height) / 2;
    NSScrollerKnobStyle knob = overlay ? _knobStyle : NSScrollerKnobStyleDefault;
    NSColor *color = knob == NSScrollerKnobStyleLight ? NSColor.whiteColor
                     : knob == NSScrollerKnobStyleDark || overlay ? NSColor.blackColor : NSColor.labelColor;
    [[color colorWithAlphaComponent:_hitPart == NSScrollerKnob || self._bn_isPinned ? 0.6 : 0.45] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:r xRadius:radius yRadius:radius] fill];
    if (!overlay || knob != NSScrollerKnobStyleDefault) return;
    [[NSColor.whiteColor colorWithAlphaComponent:0.35] setStroke];
    [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(r, -0.5, -0.5) xRadius:radius + 0.5 yRadius:radius + 0.5] stroke];
}
- (void)drawRect:(NSRect)dirty {
    BOOL knob = self.enabled && _knobProportion < 1, slot = _style == NSScrollerStyleLegacy;
    if (self._bn_isOverlaid) {
        if (!_shown || !knob) return;
        slot = self._bn_isPinned;
    }
    CGContextRef c = _shown < 1 && self._bn_isOverlaid ? NSGraphicsContext.currentContext.CGContext : NULL;
    if (c) {
        CGContextSaveGState(c);
        CGContextSetAlpha(c, _shown);
        CGContextBeginTransparencyLayer(c, NULL);
    }
    if (slot) [self drawKnobSlotInRect:[self rectForPart:NSScrollerKnobSlot] highlight:NO];
    if (knob) [self drawKnob];
    if (c) {
        CGContextEndTransparencyLayer(c);
        CGContextRestoreGState(c);
    }
}

/* ---- the mouse ---- */

- (void)_bn_hit:(NSScrollerPart)part {
    _hitPart = part;
    [self sendAction:self.action to:self.target];
}
- (void)_bn_hold:(BOOL)held {
    _held = held;
    if (!held) _until = NSDate.timeIntervalSinceReferenceDate + kStays;
    NSScrollView *scroll = [self.superview isKindOfClass:[NSScrollView class]] ? (NSScrollView *)self.superview : nil;
    [scroll _bn_knobHeld:held];
}
- (void)trackKnob:(NSEvent *)event {
    BOOL vertical = self._bn_vertical;
    NSRect knob = [self rectForPart:NSScrollerKnob], slot = self.bounds;
    CGFloat room = vertical ? slot.size.height - knob.size.height : slot.size.width - knob.size.width;
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    CGFloat held = vertical ? p.y - knob.origin.y : p.x - knob.origin.x;
    _hitPart = NSScrollerKnob;
    self.needsDisplay = YES;
    [self _bn_hold:YES];
    while (event && event.type != NSEventTypeLeftMouseUp) {
        event = [NSApp nextEventMatchingMask:NSEventMaskLeftMouseUp | NSEventMaskLeftMouseDragged untilDate:NSDate.distantFuture
                                      inMode:NSEventTrackingRunLoopMode dequeue:YES];
        p = [self convertPoint:event.locationInWindow fromView:nil];
        double value = room > 0 ? ((vertical ? p.y : p.x) - held) / room : 0, old = _value;
        self.doubleValue = value;
        if (_value != old) [self _bn_hit:NSScrollerKnob];
    }
    [self _bn_hold:NO];
}
/* The user's "Click in the scroll bar to" setting: the next page, or the spot
 * that is clicked. Option does the other. */
- (BOOL)_bn_jumpsFor:(NSEvent *)event {
    BOOL option = (event.modifierFlags & NSEventModifierFlagOption) != 0;
    return [NSUserDefaults.standardUserDefaults boolForKey:@"AppleScrollerPagingBehavior"] != option;
}
/* A page for the press, and more while the button is held outside the knob. */
- (void)mouseDown:(NSEvent *)event {
    if (!self.enabled) return;
    NSPoint at = event.locationInWindow;
    NSScrollerPart part = [self testPart:at];
    if ((part == NSScrollerDecrementPage || part == NSScrollerIncrementPage) && [self _bn_jumpsFor:event]) {
        BOOL vertical = self._bn_vertical;
        NSRect knob = [self rectForPart:NSScrollerKnob], slot = self.bounds;
        NSPoint p = [self convertPoint:at fromView:nil];
        CGFloat length = vertical ? knob.size.height : knob.size.width;
        CGFloat room = (vertical ? slot.size.height : slot.size.width) - length;
        if (room > 0) {
            self.doubleValue = ((vertical ? p.y : p.x) - length / 2) / room;
            [self _bn_hit:NSScrollerKnob];
        }
        part = NSScrollerKnob;
    }
    if (part == NSScrollerKnob) [self trackKnob:event];
    NSDate *next = [NSDate dateWithTimeIntervalSinceNow:0.5];
    BOOL paging = part == NSScrollerDecrementPage || part == NSScrollerIncrementPage;
    if (paging) [self _bn_hit:part];
    while (paging) {
        event = [NSApp nextEventMatchingMask:NSEventMaskLeftMouseUp | NSEventMaskLeftMouseDragged untilDate:next
                                      inMode:NSEventTrackingRunLoopMode dequeue:YES];
        if (event.type == NSEventTypeLeftMouseUp) break;
        if (event) {
            at = event.locationInWindow;
            if (next.timeIntervalSinceNow > 0) continue;
        }
        if ([self testPart:at] == part) [self _bn_hit:part];
        next = [NSDate dateWithTimeIntervalSinceNow:0.1];
    }
    _hitPart = NSScrollerNoPart;
    self.needsDisplay = YES;
}
@end
