/* NSStepper, NSSlider and NSSwitch. */
#import <AppKit/AppKit.h>
#import <objc/message.h>
#include <math.h>
#import "AppKitThemedCell.h"
#import "AppKitControlsPrivate.h"

@interface NSSlider (BittenTickMarks)
- (NSRect)rectOfTickMarkAtIndex:(NSInteger)index;
@end

/* ---- NSStepper --------------------------------------------------------------------------- */

@interface BNStepperState : NSObject {
  @public
    double minValue, maxValue, increment, value;
    BOOL valueWraps, autorepeat;
    NSInteger pressed; /* 1: the upper half, 2: the lower */
}
@end
@implementation BNStepperState
- (instancetype)init {
    if ((self = [super init])) {
        minValue = 0; maxValue = 59; increment = 1; value = 0;
        valueWraps = YES; autorepeat = YES;
    }
    return self;
}
@end
static const char kStepperKey;

@implementation NSStepper (BittenStepper)
- (BNStepperState *)_bn_st { return assoc_box(self, &kStepperKey, [BNStepperState class]); }
- (double)minValue { return self._bn_st->minValue; }
- (void)setMinValue:(double)v { self._bn_st->minValue = v; }
- (double)maxValue { return self._bn_st->maxValue; }
- (void)setMaxValue:(double)v { self._bn_st->maxValue = v; }
- (double)increment { return self._bn_st->increment; }
- (void)setIncrement:(double)v { self._bn_st->increment = v; }
- (BOOL)valueWraps { return self._bn_st->valueWraps; }
- (void)setValueWraps:(BOOL)v { self._bn_st->valueWraps = v; }
- (BOOL)autorepeat { return self._bn_st->autorepeat; }
- (void)setAutorepeat:(BOOL)v { self._bn_st->autorepeat = v; }
- (double)doubleValue { return self._bn_st->value; }
- (void)setDoubleValue:(double)v {
    BNStepperState *s = self._bn_st;
    if (v < s->minValue) v = s->minValue;
    if (v > s->maxValue) v = s->maxValue;
    s->value = v;
    self.needsDisplay = YES;
}
- (float)floatValue { return (float)self.doubleValue; }
- (void)setFloatValue:(float)v { self.doubleValue = v; }
- (NSInteger)integerValue { return (NSInteger)llround(self.doubleValue); }
- (void)setIntegerValue:(NSInteger)v { self.doubleValue = (double)v; }
- (int)intValue { return (int)self.integerValue; }
- (void)setIntValue:(int)v { self.doubleValue = (double)v; }
- (NSString *)stringValue { return [NSString stringWithFormat:@"%g", self.doubleValue]; }
- (void)setStringValue:(NSString *)s { self.doubleValue = s.doubleValue; }
- (NSSize)intrinsicContentSize { return NSMakeSize(19, 27); }
- (void)drawRect:(NSRect)dirty {
    bn_draw_themed_cell(NSInsetRect(self.bounds, 2, 1), BNThemedStepper, self.controlSize, self._bn_st->pressed, self.isEnabled, NO);
}
- (void)_bn_step {
    BNStepperState *s = self._bn_st;
    double v = s->value + (s->pressed == 1 ? s->increment : -s->increment);
    if (v > s->maxValue) v = s->valueWraps ? s->minValue : s->maxValue;
    else if (v < s->minValue) v = s->valueWraps ? s->maxValue : s->minValue;
    self.doubleValue = v;
    [self sendAction:self.action to:self.target];
}
/* While the button is held down. */
- (void)_bn_repeat {
    if (!self._bn_st->pressed || !self.window) return;
    [self _bn_step];
    [self performSelector:@selector(_bn_repeat) withObject:nil afterDelay:0.075];
}
- (void)mouseDown:(NSEvent *)event {
    if (!self.isEnabled) return;
    BNStepperState *s = self._bn_st;
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    s->pressed = (p.y < NSMidY(self.bounds)) == self.isFlipped ? 1 : 2;
    self.needsDisplay = YES;
    if (!s->autorepeat) return;
    [self _bn_step];
    [self performSelector:@selector(_bn_repeat) withObject:nil afterDelay:0.4];
}
- (void)mouseUp:(NSEvent *)event {
    BNStepperState *s = self._bn_st;
    if (!s->pressed) return;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(_bn_repeat) object:nil];
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    if (!s->autorepeat && NSPointInRect(p, self.bounds)) [self _bn_step];
    s->pressed = 0;
    self.needsDisplay = YES;
}
@end

/* ---- NSSlider ---------------------------------------------------------------------------- */

@interface BNSliderState : NSObject {
  @public
    double minValue, maxValue, altIncrementValue, value;
    NSInteger numberOfTickMarks, tickMarkPosition, sliderType;
    BOOL allowsTickMarkValuesOnly, vertical, continuous;
    NSColor *trackFillColor;
    NSRect cellFrame;
}
@end
@implementation BNSliderState
- (instancetype)init {
    if ((self = [super init])) {
        minValue = 0; maxValue = 100; value = 0; continuous = YES;
    }
    return self;
}
@end
static const char kSliderKey;

@implementation NSSliderCell (BittenSliderCell)
- (BNSliderState *)_bn_sl { return assoc_box(self, &kSliderKey, [BNSliderState class]); }
- (double)minValue { return self._bn_sl->minValue; }
- (void)setMinValue:(double)v { self._bn_sl->minValue = v; }
- (double)maxValue { return self._bn_sl->maxValue; }
- (void)setMaxValue:(double)v { self._bn_sl->maxValue = v; }
- (double)altIncrementValue { return self._bn_sl->altIncrementValue; }
- (void)setAltIncrementValue:(double)v { self._bn_sl->altIncrementValue = v; }
- (NSInteger)numberOfTickMarks { return self._bn_sl->numberOfTickMarks; }
- (void)setNumberOfTickMarks:(NSInteger)n { self._bn_sl->numberOfTickMarks = n; }
- (NSInteger)tickMarkPosition { return self._bn_sl->tickMarkPosition; }
- (void)setTickMarkPosition:(NSInteger)p { self._bn_sl->tickMarkPosition = p; }
- (BOOL)allowsTickMarkValuesOnly { return self._bn_sl->allowsTickMarkValuesOnly; }
- (void)setAllowsTickMarkValuesOnly:(BOOL)b { self._bn_sl->allowsTickMarkValuesOnly = b; }
- (NSInteger)sliderType { return self._bn_sl->sliderType; }
- (void)setSliderType:(NSInteger)t { self._bn_sl->sliderType = t; }
- (BOOL)isVertical { return self._bn_sl->vertical; }
- (void)setVertical:(BOOL)v { self._bn_sl->vertical = v; }
- (CGFloat)knobThickness { return 21.0; }
- (double)doubleValue { return self._bn_sl->value; }
- (void)setDoubleValue:(double)v {
    BNSliderState *s = self._bn_sl;
    if (s->maxValue > s->minValue) {
        if (v < s->minValue) v = s->minValue;
        if (v > s->maxValue) v = s->maxValue;
    }
    s->value = v;
    if (self.controlView) self.controlView.needsDisplay = YES;
}
- (float)floatValue { return (float)self.doubleValue; }
- (void)setFloatValue:(float)v { self.doubleValue = v; }
- (NSInteger)integerValue { return (NSInteger)llround(self.doubleValue); }
- (void)setIntegerValue:(NSInteger)v { self.doubleValue = (double)v; }
- (int)intValue { return (int)self.integerValue; }
- (void)setIntValue:(int)v { self.doubleValue = (double)v; }
- (NSRect)_bn_defaultBarRectFlipped:(BOOL)flipped {
    (void)flipped;
    NSRect b = self._bn_sl->cellFrame;
    if (NSIsEmptyRect(b) && self.controlView) b = self.controlView.bounds;
    if (self._bn_sl->vertical) return NSMakeRect(NSMidX(b) - 2, b.origin.y + 6, 4, fmax(0, b.size.height - 12));
    return NSMakeRect(b.origin.x + 6, NSMidY(b) - 2, fmax(0, b.size.width - 12), 4);
}
- (NSRect)barRectFlipped:(BOOL)flipped {
    return [self _bn_defaultBarRectFlipped:flipped];
}
- (NSRect)knobRectFlipped:(BOOL)flipped {
    /* Use default bar geometry directly so subclasses overriding barRectFlipped:
     * can safely call [super knobRectFlipped:] without infinite recursion. */
    NSRect bar = [self _bn_defaultBarRectFlipped:flipped];
    BNSliderState *s = self._bn_sl;
    double frac = self._bn_fraction;
    CGFloat kt = self.knobThickness;
    if (kt <= 0) kt = 21.0;
    if (s->vertical) {
        CGFloat span = fmax(0, bar.size.height - kt);
        CGFloat ky = bar.origin.y + (flipped ? (1.0 - frac) : frac) * span;
        return NSMakeRect(NSMidX(bar) - kt / 2, ky, kt, kt);
    }
    CGFloat span = fmax(0, bar.size.width - kt);
    CGFloat kx = bar.origin.x + frac * span;
    return NSMakeRect(kx, NSMidY(bar) - kt / 2, kt, kt);
}
- (void)drawBarInside:(NSRect)rect flipped:(BOOL)flipped {
    (void)flipped;
    BNSliderState *s = self._bn_sl;
    double frac = self._bn_fraction;
    CGFloat r = fmin(rect.size.width, rect.size.height) / 2.0;
    [[NSColor separatorColor] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:rect xRadius:r yRadius:r] fill];
    NSRect filled = s->vertical
                        ? NSMakeRect(rect.origin.x, rect.origin.y, rect.size.width, rect.size.height * frac)
                        : NSMakeRect(rect.origin.x, rect.origin.y, rect.size.width * frac, rect.size.height);
    NSColor *accent = !self._bn_isOn ? [NSColor tertiaryLabelColor] : s->trackFillColor ?: [NSColor controlAccentColor];
    [accent setFill];
    [[NSBezierPath bezierPathWithRoundedRect:filled xRadius:r yRadius:r] fill];
}
- (void)drawKnob:(NSRect)knobRect {
    [[NSColor whiteColor] setFill];
    [[NSBezierPath bezierPathWithOvalInRect:knobRect] fill];
    [bn_control_edge() setStroke];
    [[NSBezierPath bezierPathWithOvalInRect:knobRect] stroke];
}
- (void)drawKnob {
    BOOL fl = self.controlView ? self.controlView.isFlipped : NO;
    [self drawKnob:[self knobRectFlipped:fl]];
}
/* Its control says whether it can be used. */
- (BOOL)_bn_isOn {
    id view = self.controlView;
    return [view isKindOfClass:[NSControl class]] ? ((NSControl *)view).isEnabled : self.isEnabled;
}
/* How far along its values the slider is, from 0 to 1. */
- (double)_bn_fraction {
    BNSliderState *s = self._bn_sl;
    double f = s->maxValue > s->minValue ? (s->value - s->minValue) / (s->maxValue - s->minValue) : 0;
    return f < 0 ? 0 : f > 1 ? 1 : f;
}
/* A dial: a dot on its face goes clockwise around from the top. */
- (void)_bn_drawDialInFrame:(NSRect)frame flipped:(BOOL)flipped {
    BNSliderState *s = self._bn_sl;
    CGFloat side = fmin(frame.size.width, frame.size.height) - 2, up = flipped ? -1 : 1;
    NSPoint c = NSMakePoint(NSMidX(frame), NSMidY(frame));
    if (s->numberOfTickMarks > 0) {
        [[NSColor tertiaryLabelColor] setFill];
        for (NSInteger i = 0; i < s->numberOfTickMarks; i++) {
            double a = 2 * M_PI * i / s->numberOfTickMarks;
            NSRectFillUsingOperation(NSMakeRect(c.x + sin(a) * (side / 2 - 0.5) - 0.5, c.y + up * cos(a) * (side / 2 - 0.5) - 0.5, 1, 1),
                                     NSCompositingOperationSourceOver);
        }
        side -= 6;
    }
    if (side < 4) return;
    NSBezierPath *face = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(c.x - side / 2, c.y - side / 2, side, side)];
    [[NSColor controlColor] setFill];
    [face fill];
    [bn_control_edge() setStroke];
    [face stroke];
    double a = 2 * M_PI * self._bn_fraction;
    CGFloat dot = fmax(3, side / 6), r = side / 2 - dot;
    [(self._bn_isOn ? [NSColor controlTextColor] : [NSColor disabledControlTextColor]) setFill];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(c.x + sin(a) * r - dot / 2, c.y + up * cos(a) * r - dot / 2, dot, dot)] fill];
}
- (void)drawWithFrame:(NSRect)cellFrame inView:(NSView *)controlView {
    self.controlView = controlView;
    self._bn_sl->cellFrame = cellFrame;
    BOOL fl = controlView ? controlView.isFlipped : NO;
    if (self._bn_sl->sliderType == 1 /* NSSliderTypeCircular */) {
        [self _bn_drawDialInFrame:cellFrame flipped:fl];
        return;
    }
    NSRect bar = [self barRectFlipped:fl];
    [self drawBarInside:bar flipped:fl];
    if (self._bn_sl->numberOfTickMarks > 0) [self drawTickMarks];
    [self drawKnob];
}
- (NSRect)rectOfTickMarkAtIndex:(NSInteger)index { return [(id)self.controlView rectOfTickMarkAtIndex:index]; }
- (void)drawTickMarks {
    NSSlider *slider = (id)self.controlView;
    if (![slider isKindOfClass:[NSSlider class]]) return;
    [[NSColor tertiaryLabelColor] setFill];
    for (NSInteger i = 0;; i++) {
        NSRect r = [slider rectOfTickMarkAtIndex:i];
        if (NSIsEmptyRect(r)) break;
        NSRectFill(r);
    }
}
- (NSRect)trackRect { return self.controlView.bounds; }
@end

@implementation NSSlider (BittenSlider)
- (BNSliderState *)_bn_sl {
    id c = self.cell;
    if ([c isKindOfClass:[NSSliderCell class]]) return [c _bn_sl];
    return assoc_box(self, &kSliderKey, [BNSliderState class]);
}
+ (instancetype)sliderWithValue:(double)value minValue:(double)minValue maxValue:(double)maxValue
                         target:(id)target action:(SEL)action {
    NSSlider *s = [[self alloc] initWithFrame:NSMakeRect(0, 0, 120, 30)];
    s.minValue = minValue;
    s.maxValue = maxValue;
    s.doubleValue = value;
    s.target = target;
    s.action = action;
    return s;
}
+ (instancetype)sliderWithTarget:(id)target action:(SEL)action {
    return [self sliderWithValue:0 minValue:0 maxValue:1 target:target action:action];
}
- (double)minValue { return self._bn_sl->minValue; }
- (void)setMinValue:(double)v { self._bn_sl->minValue = v; }
- (double)maxValue { return self._bn_sl->maxValue; }
- (void)setMaxValue:(double)v { self._bn_sl->maxValue = v; }
- (double)altIncrementValue { return self._bn_sl->altIncrementValue; }
- (void)setAltIncrementValue:(double)v { self._bn_sl->altIncrementValue = v; }
- (NSInteger)numberOfTickMarks { return self._bn_sl->numberOfTickMarks; }
- (void)setNumberOfTickMarks:(NSInteger)n { self._bn_sl->numberOfTickMarks = n; }
- (NSInteger)tickMarkPosition { return self._bn_sl->tickMarkPosition; }
- (void)setTickMarkPosition:(NSInteger)p { self._bn_sl->tickMarkPosition = p; }
- (BOOL)allowsTickMarkValuesOnly { return self._bn_sl->allowsTickMarkValuesOnly; }
- (void)setAllowsTickMarkValuesOnly:(BOOL)b { self._bn_sl->allowsTickMarkValuesOnly = b; }
- (NSInteger)sliderType { return self._bn_sl->sliderType; }
- (void)setSliderType:(NSInteger)t { self._bn_sl->sliderType = t; }
- (BOOL)isVertical { return self._bn_sl->vertical; }
- (void)setVertical:(BOOL)v { self._bn_sl->vertical = v; }
- (BOOL)isContinuous { return self._bn_sl->continuous; }
- (void)setContinuous:(BOOL)c { self._bn_sl->continuous = c; }
- (NSColor *)trackFillColor { return self._bn_sl->trackFillColor; }
- (void)setTrackFillColor:(NSColor *)c { self._bn_sl->trackFillColor = c; self.needsDisplay = YES; }
- (double)doubleValue { return self._bn_sl->value; }
- (void)setDoubleValue:(double)v {
    BNSliderState *s = self._bn_sl;
    if (s->maxValue > s->minValue) {
        if (v < s->minValue) v = s->minValue;
        if (v > s->maxValue) v = s->maxValue;
    }
    s->value = v;
    self.needsDisplay = YES;
}
- (float)floatValue { return (float)self.doubleValue; }
- (void)setFloatValue:(float)v { self.doubleValue = v; }
- (NSInteger)integerValue { return (NSInteger)llround(self.doubleValue); }
- (void)setIntegerValue:(NSInteger)v { self.doubleValue = (double)v; }
- (int)intValue { return (int)self.integerValue; }
- (void)setIntValue:(int)v { self.doubleValue = (double)v; }
- (BOOL)isFlipped { return YES; }
- (NSSize)intrinsicContentSize {
    if (self._bn_sl->sliderType == 1) return self.controlSize == NSControlSizeRegular ? NSMakeSize(28, 30) : NSMakeSize(18, 20);
    return self._bn_sl->vertical ? NSMakeSize(21, -1) : NSMakeSize(-1, 21);
}
- (void)_bn_updateFromEvent:(NSEvent *)event send:(BOOL)send {
    if (!self.isEnabled) return;
    BNSliderState *s = self._bn_sl;
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    NSRect b = self.bounds;
    double frac = 0;
    if (s->sliderType == 1) {
        frac = atan2(p.x - NSMidX(b), NSMidY(b) - p.y) / (2 * M_PI);
        if (frac < 0) frac += 1;
    } else if (s->vertical) {
        CGFloat len = fmax(1.0, b.size.height - 12.0);
        frac = (p.y - 6.0) / len;
    } else {
        CGFloat len = fmax(1.0, b.size.width - 12.0);
        frac = (p.x - 6.0) / len;
    }
    if (frac < 0) frac = 0;
    if (frac > 1) frac = 1;
    double v = s->minValue + frac * (s->maxValue - s->minValue);
    if (s->allowsTickMarkValuesOnly && s->numberOfTickMarks > 1) {
        double step = (s->maxValue - s->minValue) / (double)(s->numberOfTickMarks - 1);
        v = s->minValue + round((v - s->minValue) / step) * step;
    }
    self.doubleValue = v;
    if (send && self.action) [self sendAction:self.action to:self.target];
}
- (void)mouseDown:(NSEvent *)event {
    [self _bn_updateFromEvent:event send:self.isContinuous];
}
- (void)mouseDragged:(NSEvent *)event {
    [self _bn_updateFromEvent:event send:self.isContinuous];
}
- (void)mouseUp:(NSEvent *)event {
    [self _bn_updateFromEvent:event send:YES];
}
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    id c = self.cell;
    if ([c respondsToSelector:@selector(drawWithFrame:inView:)]) {
        [c drawWithFrame:self.bounds inView:self];
    }
}
- (NSRect)rectOfTickMarkAtIndex:(NSInteger)index {
    NSRect b = self.bounds;
    NSInteger n = [(id)self respondsToSelector:@selector(numberOfTickMarks)]
        ? ((NSInteger (*)(id, SEL))objc_msgSend)(self, @selector(numberOfTickMarks)) : 0;
    if (index < 0 || index >= n) return NSZeroRect;
    CGFloat inset = 8, at = n > 1 ? (CGFloat)index / (n - 1) : 0.5;
    if (b.size.width >= b.size.height)
        return NSMakeRect(b.origin.x + inset + at * (b.size.width - 2 * inset), b.origin.y, 1, 7);
    return NSMakeRect(b.origin.x, b.origin.y + inset + at * (b.size.height - 2 * inset), 7, 1);
}
@end

/* ---- NSSwitch ---------------------------------------------------------------------------- */

@interface BNSwitchState : NSObject {
  @public
    NSControlStateValue state;
}
@end
@implementation BNSwitchState
@end
static const char kSwitchKey;

@implementation NSSwitch (BittenSwitch)
- (BNSwitchState *)_bn_sw { return assoc_box(self, &kSwitchKey, [BNSwitchState class]); }
- (NSControlStateValue)state { return self._bn_sw->state; }
- (void)setState:(NSControlStateValue)s {
    self._bn_sw->state = s;
    self.needsDisplay = YES;
}
- (NSSize)intrinsicContentSize { return NSMakeSize(38, 22); }
- (void)mouseDown:(NSEvent *)event {
    if (!self.isEnabled) return;
    self.state = (self.state == NSControlStateValueOn) ? NSControlStateValueOff : NSControlStateValueOn;
    [self sendAction:self.action to:self.target];
}
- (void)drawRect:(NSRect)dirty {
    NSRect b = self.bounds;
    BOOL on = self.state == NSControlStateValueOn;
    NSRect pill = NSMakeRect(0, (b.size.height - 20) / 2, 36, 20);
    [(on ? [NSColor controlAccentColor] : [NSColor separatorColor]) setFill];
    [[NSBezierPath bezierPathWithRoundedRect:pill xRadius:10 yRadius:10] fill];
    NSRect knob = NSMakeRect(on ? pill.origin.x + 18 : pill.origin.x + 2, pill.origin.y + 2, 16, 16);
    [[NSColor whiteColor] setFill];
    [[NSBezierPath bezierPathWithOvalInRect:knob] fill];
}
@end

@implementation NSStepperCell
- (instancetype)init {
    if ((self = [super init])) {
        _maxValue = 59;
        _increment = 1;
        _valueWraps = _autorepeat = YES;
    }
    return self;
}
- (NSSize)cellSize { return NSMakeSize(19, 27); }
- (void)drawWithFrame:(NSRect)frame inView:(NSView *)view {
    bn_draw_themed_cell(NSInsetRect(frame, 2, 1), BNThemedStepper, self.controlSize, 0, self.isEnabled, NO);
}
@end
