/* NSStepper, NSSlider and NSSwitch. */
#import <AppKit/AppKit.h>
#import <objc/message.h>
#include <math.h>
#import "AppKitThemedCell.h"
#import "AppKitControlsPrivate.h"

@interface NSSlider (BittenTickMarks)
- (NSRect)rectOfTickMarkAtIndex:(NSInteger)index;
@end
@interface NSSliderCell (BittenGeometry)
@property (readonly) CGFloat knobThickness;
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

static CGFloat knob_size(NSControlSize size) {
    return size == NSControlSizeMini ? 12 : size == NSControlSizeSmall ? 14 : size == NSControlSizeLarge ? 24 : 18;
}
static CGFloat tick_space(BNSliderState *s, NSControlSize size) {
    return s->numberOfTickMarks <= 0 ? 0 : size == NSControlSizeMini ? 2 : size == NSControlSizeSmall ? 3 : 4;
}
static BOOL ticks_at_min(BNSliderState *s, BOOL flipped) {
    return (s->tickMarkPosition == 1) == (s->vertical || flipped);
}
static void slider_geometry_changed(NSView *view) {
    [view invalidateIntrinsicContentSize];
    view.needsDisplay = YES;
}

@implementation NSSliderCell (BittenSliderCell)
- (BNSliderState *)_bn_sl { return assoc_box(self, &kSliderKey, [BNSliderState class]); }
- (double)minValue { return self._bn_sl->minValue; }
- (void)setMinValue:(double)v { self._bn_sl->minValue = v; }
- (double)maxValue { return self._bn_sl->maxValue; }
- (void)setMaxValue:(double)v { self._bn_sl->maxValue = v; }
- (double)altIncrementValue { return self._bn_sl->altIncrementValue; }
- (void)setAltIncrementValue:(double)v { self._bn_sl->altIncrementValue = v; }
- (NSInteger)numberOfTickMarks { return self._bn_sl->numberOfTickMarks; }
- (void)setNumberOfTickMarks:(NSInteger)n { self._bn_sl->numberOfTickMarks = n; slider_geometry_changed(self.controlView); }
- (NSInteger)tickMarkPosition { return self._bn_sl->tickMarkPosition; }
- (void)setTickMarkPosition:(NSInteger)p { self._bn_sl->tickMarkPosition = p; self.controlView.needsDisplay = YES; }
- (BOOL)allowsTickMarkValuesOnly { return self._bn_sl->allowsTickMarkValuesOnly; }
- (void)setAllowsTickMarkValuesOnly:(BOOL)b { self._bn_sl->allowsTickMarkValuesOnly = b; }
- (NSInteger)sliderType { return self._bn_sl->sliderType; }
- (void)setSliderType:(NSInteger)t { self._bn_sl->sliderType = t; slider_geometry_changed(self.controlView); }
- (BOOL)isVertical { return self._bn_sl->vertical; }
- (void)setVertical:(BOOL)v { self._bn_sl->vertical = v; slider_geometry_changed(self.controlView); }
- (NSControlSize)_bn_sliderSize {
    NSView *v = self.controlView;
    return [v isKindOfClass:[NSSlider class]] ? ((NSSlider *)v).controlSize : self.controlSize;
}
- (CGFloat)knobThickness { return knob_size(self._bn_sliderSize); }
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
    BNSliderState *s = self._bn_sl;
    NSRect b = self.trackRect;
    NSControlSize size = self._bn_sliderSize;
    CGFloat offset = tick_space(s, size) * (ticks_at_min(s, flipped) ? 0.5 : -0.5);
    CGFloat thickness = size == NSControlSizeLarge ? 6 : size == NSControlSizeMini ? 5 : 4;
    if (s->vertical) return NSMakeRect(NSMidX(b) + offset - thickness / 2, NSMinY(b), thickness, NSHeight(b));
    return NSMakeRect(NSMinX(b), NSMidY(b) + offset - thickness / 2, NSWidth(b), thickness);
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
    CGFloat kt = MIN(self.knobThickness, s->vertical ? NSHeight(bar) : NSWidth(bar));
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
    BNSliderState *s = self._bn_sl;
    NSRect knob = [self knobRectFlipped:flipped];
    CGFloat r = fmin(rect.size.width, rect.size.height) / 2.0;
    [[NSColor separatorColor] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:rect xRadius:r yRadius:r] fill];
    NSRect filled = rect;
    if (!s->vertical) filled.size.width = NSMidX(knob) - NSMinX(rect);
    else if (!flipped) filled.size.height = NSMidY(knob) - NSMinY(rect);
    else {
        filled.origin.y = NSMidY(knob);
        filled.size.height = NSMaxY(rect) - filled.origin.y;
    }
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
    BOOL fl = controlView ? controlView.isFlipped : NO;
    if (self._bn_sl->sliderType == 1 /* NSSliderTypeCircular */) {
        [self _bn_drawDialInFrame:cellFrame flipped:fl];
        return;
    }
    NSRect previous = self._bn_sl->cellFrame;
    self._bn_sl->cellFrame = cellFrame;
    NSRect bar = [self barRectFlipped:fl];
    [self drawBarInside:bar flipped:fl];
    if (self._bn_sl->numberOfTickMarks > 0) [self drawTickMarks];
    [self drawKnob];
    self._bn_sl->cellFrame = previous;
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
- (NSRect)trackRect {
    NSRect frame = self._bn_sl->cellFrame;
    return NSIsEmptyRect(frame) ? self.controlView.bounds : frame;
}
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
- (void)setNumberOfTickMarks:(NSInteger)n { self._bn_sl->numberOfTickMarks = n; slider_geometry_changed(self); }
- (NSInteger)tickMarkPosition { return self._bn_sl->tickMarkPosition; }
- (void)setTickMarkPosition:(NSInteger)p { self._bn_sl->tickMarkPosition = p; self.needsDisplay = YES; }
- (BOOL)allowsTickMarkValuesOnly { return self._bn_sl->allowsTickMarkValuesOnly; }
- (void)setAllowsTickMarkValuesOnly:(BOOL)b { self._bn_sl->allowsTickMarkValuesOnly = b; }
- (NSInteger)sliderType { return self._bn_sl->sliderType; }
- (void)setSliderType:(NSInteger)t { self._bn_sl->sliderType = t; slider_geometry_changed(self); }
- (BOOL)isVertical { return self._bn_sl->vertical; }
- (void)setVertical:(BOOL)v { self._bn_sl->vertical = v; slider_geometry_changed(self); }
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
- (NSEdgeInsets)alignmentRectInsets {
    if (self.sliderType == 1) return NSEdgeInsetsZero;
    return self.isVertical ? NSEdgeInsetsMake(0, 1, 0, 1) : NSEdgeInsetsMake(1, 0, 1, 0);
}
- (NSSize)intrinsicContentSize {
    if (self._bn_sl->sliderType == 1) return self.controlSize == NSControlSizeRegular ? NSMakeSize(28, 30) : NSMakeSize(18, 20);
    CGFloat cross = knob_size(self.controlSize) - 1 + tick_space(self._bn_sl, self.controlSize);
    return self.isVertical ? NSMakeSize(cross, NSViewNoIntrinsicMetric) : NSMakeSize(NSViewNoIntrinsicMetric, cross);
}
- (NSSize)fittingSize { return [self frameForAlignmentRect:(NSRect){NSZeroPoint, super.fittingSize}].size; }
- (void)_bn_updateFromEvent:(NSEvent *)event send:(BOOL)send {
    if (!self.isEnabled) return;
    BNSliderState *s = self._bn_sl;
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    NSRect b = self.bounds;
    double frac = 0;
    if (s->sliderType == 1) {
        frac = atan2(p.x - NSMidX(b), NSMidY(b) - p.y) / (2 * M_PI);
        if (frac < 0) frac += 1;
    } else {
        CGFloat length = s->vertical ? NSHeight(b) : NSWidth(b);
        CGFloat knob = [(NSSliderCell *)self.cell knobThickness];
        CGFloat distance = s->vertical ? p.y - NSMinY(b) : p.x - NSMinX(b);
        if (s->vertical && self.isFlipped) distance = length - distance;
        if (length <= knob) return;
        frac = (distance - knob / 2) / (length - knob);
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
    NSInteger n = self.numberOfTickMarks;
    if (index < 0 || index >= n) return NSZeroRect;
    CGFloat at = n > 1 ? (CGFloat)index / (n - 1) : 0.5;
    BOOL vertical = self.isVertical, near = ticks_at_min(self._bn_sl, self.isFlipped);
    if (vertical && self.isFlipped) at = 1 - at;
    CGFloat length = vertical ? NSHeight(b) : NSWidth(b);
    CGFloat knob = MIN(length, [(NSSliderCell *)self.cell knobThickness]);
    CGFloat pos = knob / 2 + at * (length - knob) - 0.5;
    CGFloat mark = tick_space(self._bn_sl, self.controlSize) + 1;
    if (vertical) return NSMakeRect(near ? NSMinX(b) : NSMaxX(b) - mark, NSMinY(b) + pos, mark, 1);
    return NSMakeRect(NSMinX(b) + pos, near ? NSMinY(b) : NSMaxY(b) - mark, 1, mark);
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
