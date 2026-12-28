/* Standard AppKit controls: NSStepper, NSSlider, NSSwitch, NSPopUpButton,
 * NSBox, NSGridView, NSSearchField, and NSTabView/NSTabViewItem/NSTabViewController.
 * Implemented as categories over the generated classes in AppKitClasses.m
 * using associated state boxes so existing subclasses and callers work
 * seamlessly without altering ivar layouts. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "AppKitThemedCell.h"
#include <math.h>

static id assoc_box(id owner, const void *key, Class boxClass) {
    id box = objc_getAssociatedObject(owner, key);
    if (!box) {
        box = [boxClass new];
        objc_setAssociatedObject(owner, key, box, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return box;
}

/* ---- NSStepper --------------------------------------------------------------------------- */

@interface BNStepperState : NSObject {
  @public
    double minValue, maxValue, increment, value;
    BOOL valueWraps, autorepeat;
}
@end
@implementation BNStepperState
- (instancetype)init {
    if ((self = [super init])) {
        minValue = 0; maxValue = 100; increment = 1; value = 0;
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
    NSRect b = self.bounds;
    [[NSColor controlColor] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(b, 0.5, 0.5) xRadius:4 yRadius:4] fill];
    [[NSColor separatorColor] setStroke];
    [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(b, 0.5, 0.5) xRadius:4 yRadius:4] stroke];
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
    double frac = (s->maxValue > s->minValue) ? (s->value - s->minValue) / (s->maxValue - s->minValue) : 0;
    if (frac < 0) frac = 0;
    if (frac > 1) frac = 1;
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
    double frac = (s->maxValue > s->minValue) ? (s->value - s->minValue) / (s->maxValue - s->minValue) : 0;
    if (frac < 0) frac = 0;
    if (frac > 1) frac = 1;
    CGFloat r = fmin(rect.size.width, rect.size.height) / 2.0;
    [[NSColor separatorColor] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:rect xRadius:r yRadius:r] fill];
    NSRect filled = s->vertical
                        ? NSMakeRect(rect.origin.x, rect.origin.y, rect.size.width, rect.size.height * frac)
                        : NSMakeRect(rect.origin.x, rect.origin.y, rect.size.width * frac, rect.size.height);
    NSColor *accent = s->trackFillColor ?: [NSColor controlAccentColor];
    [accent setFill];
    [[NSBezierPath bezierPathWithRoundedRect:filled xRadius:r yRadius:r] fill];
}
- (void)drawKnob:(NSRect)knobRect {
    [[NSColor whiteColor] setFill];
    [[NSBezierPath bezierPathWithOvalInRect:knobRect] fill];
    [[NSColor separatorColor] setStroke];
    [[NSBezierPath bezierPathWithOvalInRect:knobRect] stroke];
}
- (void)drawKnob {
    BOOL fl = self.controlView ? self.controlView.isFlipped : NO;
    [self drawKnob:[self knobRectFlipped:fl]];
}
- (void)drawWithFrame:(NSRect)cellFrame inView:(NSView *)controlView {
    self.controlView = controlView;
    self._bn_sl->cellFrame = cellFrame;
    BOOL fl = controlView ? controlView.isFlipped : NO;
    NSRect bar = [self barRectFlipped:fl];
    [self drawBarInside:bar flipped:fl];
    [self drawKnob];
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
- (NSSize)intrinsicContentSize { return self._bn_sl->vertical ? NSMakeSize(21, -1) : NSMakeSize(-1, 21); }
- (void)_bn_updateFromEvent:(NSEvent *)event send:(BOOL)send {
    if (!self.isEnabled) return;
    BNSliderState *s = self._bn_sl;
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    NSRect b = self.bounds;
    double frac = 0;
    if (s->vertical) {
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

/* ---- NSPopUpButton & NSPopUpButtonCell ----------------------------------------------------- */

@interface BNPopUpState : NSObject {
  @public
    NSMenu *menu;
    NSInteger selectedIndex;
    BOOL pullsDown, autoenablesItems, usesItemFromMenu, altersStateOfSelectedItem;
    NSRectEdge preferredEdge;
}
@end
@implementation BNPopUpState
- (instancetype)init {
    if ((self = [super init])) {
        menu = [[NSMenu alloc] initWithTitle:@""];
        selectedIndex = -1;
        autoenablesItems = YES;
        usesItemFromMenu = YES;
        altersStateOfSelectedItem = YES;
        preferredEdge = NSRectEdgeMaxY;
    }
    return self;
}
@end
static const char kPopUpKey;

@interface NSPopUpButton (BittenPopUpSync)
- (void)_bn_syncDisplayedTitle:(NSString *)title;
@end

/* What an item shows: its title, or an attributed one given alone. */
static NSString *title_of(NSMenuItem *item) {
    return item.title.length ? item.title : item.attributedTitle.string ?: item.title;
}

@implementation NSPopUpButtonCell
- (BNPopUpState *)_bn_pu { return assoc_box(self, &kPopUpKey, [BNPopUpState class]); }
- (instancetype)initTextCell:(NSString *)title pullsDown:(BOOL)flag {
    self = [super initTextCell:title];
    if (self) self._bn_pu->pullsDown = flag;
    return self;
}
- (instancetype)initTextCell:(NSString *)title {
    return [self initTextCell:title pullsDown:NO];
}
- (id)copyWithZone:(NSZone *)zone {
    NSPopUpButtonCell *c = [super copyWithZone:zone];
    BNPopUpState *src = self._bn_pu, *dst = c._bn_pu;
    dst->pullsDown = src->pullsDown;
    dst->autoenablesItems = src->autoenablesItems;
    dst->usesItemFromMenu = src->usesItemFromMenu;
    dst->altersStateOfSelectedItem = src->altersStateOfSelectedItem;
    dst->preferredEdge = src->preferredEdge;
    NSMenu *m = [[NSMenu alloc] initWithTitle:src->menu.title ?: @""];
    for (NSMenuItem *item in src->menu.itemArray) [m addItem:[item copy]];
    dst->menu = m;
    dst->selectedIndex = (src->selectedIndex >= 0 && src->selectedIndex < (NSInteger)m.numberOfItems) ? src->selectedIndex : -1;
    [c synchronizeTitleAndSelectedItem];
    return c;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    if (!coder.allowsKeyedCoding) return;
    BNPopUpState *st = self._bn_pu;
    [coder encodeBool:st->pullsDown forKey:@"NSPullDown"];
    [coder encodeBool:st->autoenablesItems forKey:@"NSAutoenablesItems"];
    [coder encodeBool:st->usesItemFromMenu forKey:@"NSUsesItemFromMenu"];
    [coder encodeBool:st->altersStateOfSelectedItem forKey:@"NSAltersStateOfSelectedItem"];
    [coder encodeInteger:(NSInteger)st->preferredEdge forKey:@"NSPreferredEdge"];
    if (st->menu) [coder encodeObject:st->menu forKey:@"NSMenu"];
    [coder encodeInteger:self.indexOfSelectedItem forKey:@"NSSelectedIndex"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if (!(self = [super initWithCoder:coder])) return nil;
    if (!coder.allowsKeyedCoding) return self;
    BNPopUpState *st = self._bn_pu;
    if ([coder containsValueForKey:@"NSPullDown"]) st->pullsDown = [coder decodeBoolForKey:@"NSPullDown"];
    if ([coder containsValueForKey:@"NSAutoenablesItems"]) st->autoenablesItems = [coder decodeBoolForKey:@"NSAutoenablesItems"];
    if ([coder containsValueForKey:@"NSUsesItemFromMenu"]) st->usesItemFromMenu = [coder decodeBoolForKey:@"NSUsesItemFromMenu"];
    if ([coder containsValueForKey:@"NSAltersStateOfSelectedItem"])
        st->altersStateOfSelectedItem = [coder decodeBoolForKey:@"NSAltersStateOfSelectedItem"];
    if ([coder containsValueForKey:@"NSPreferredEdge"])
        st->preferredEdge = (NSRectEdge)[coder decodeIntegerForKey:@"NSPreferredEdge"];
    id decodedMenu = [coder containsValueForKey:@"NSMenu"] ? [coder decodeObjectForKey:@"NSMenu"] : nil;
    if ([decodedMenu isKindOfClass:[NSMenu class]]) st->menu = decodedMenu;
    if ([coder containsValueForKey:@"NSSelectedIndex"]) {
        NSInteger idx = [coder decodeIntegerForKey:@"NSSelectedIndex"];
        st->selectedIndex = (idx >= 0 && idx < (NSInteger)st->menu.numberOfItems) ? idx : -1;
    } else if (!st->pullsDown && st->menu.numberOfItems > 0) {
        st->selectedIndex = 0;
    }
    [self synchronizeTitleAndSelectedItem];
    return self;
}
- (void)drawBezelWithFrame:(NSRect)frame inView:(NSView *)view {
    if (self.isBordered && !self.isTransparent) [self _bn_drawThemed:self.pullsDown ? BNThemedPullDown : BNThemedPopUp inFrame:frame];
}
- (BOOL)pullsDown { return self._bn_pu->pullsDown; }
- (void)setPullsDown:(BOOL)b {
    self._bn_pu->pullsDown = b;
    [self synchronizeTitleAndSelectedItem];
    self.controlView.needsDisplay = YES;
}
- (BOOL)autoenablesItems { return self._bn_pu->autoenablesItems; }
- (void)setAutoenablesItems:(BOOL)b { self._bn_pu->autoenablesItems = b; }
- (BOOL)usesItemFromMenu { return self._bn_pu->usesItemFromMenu; }
- (void)setUsesItemFromMenu:(BOOL)b {
    self._bn_pu->usesItemFromMenu = b;
    [self synchronizeTitleAndSelectedItem];
}
- (BOOL)altersStateOfSelectedItem { return self._bn_pu->altersStateOfSelectedItem; }
- (void)setAltersStateOfSelectedItem:(BOOL)b { self._bn_pu->altersStateOfSelectedItem = b; }
- (NSRectEdge)preferredEdge { return self._bn_pu->preferredEdge; }
- (void)setPreferredEdge:(NSRectEdge)edge { self._bn_pu->preferredEdge = edge; }
- (NSMenu *)menu { return self._bn_pu->menu; }
- (void)setMenu:(NSMenu *)m {
    BNPopUpState *st = self._bn_pu;
    st->menu = m ?: [[NSMenu alloc] initWithTitle:@""];
    NSInteger count = (NSInteger)st->menu.numberOfItems;
    if (count == 0) {
        st->selectedIndex = -1;
    } else if (st->selectedIndex < 0 || st->selectedIndex >= count) {
        NSInteger found = -1;
        NSArray<NSMenuItem *> *items = st->menu.itemArray;
        for (NSUInteger i = 0; i < items.count; i++) {
            if (items[i].state == NSControlStateValueOn) { found = (NSInteger)i; break; }
        }
        if (found >= 0) st->selectedIndex = found;
        else st->selectedIndex = st->pullsDown ? -1 : 0;
    }
    if (!st->pullsDown && st->altersStateOfSelectedItem && st->selectedIndex >= 0) {
        NSArray<NSMenuItem *> *items = st->menu.itemArray;
        for (NSUInteger i = 0; i < items.count; i++)
            items[i].state = ((NSInteger)i == st->selectedIndex) ? NSControlStateValueOn : NSControlStateValueOff;
    }
    [self synchronizeTitleAndSelectedItem];
    self.controlView.needsDisplay = YES;
}
- (NSArray<NSMenuItem *> *)itemArray { return self._bn_pu->menu.itemArray; }
- (NSInteger)numberOfItems { return self._bn_pu->menu.numberOfItems; }
- (NSArray<NSString *> *)itemTitles {
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    for (NSMenuItem *it in self.itemArray) [out addObject:title_of(it) ?: @""];
    return out;
}
- (void)addItemWithTitle:(NSString *)title {
    [self insertItemWithTitle:title atIndex:self.numberOfItems];
}
- (void)addItemsWithTitles:(NSArray<NSString *> *)titles {
    for (NSString *t in titles) [self addItemWithTitle:t];
}
- (void)insertItemWithTitle:(NSString *)title atIndex:(NSInteger)index {
    BNPopUpState *st = self._bn_pu;
    NSInteger count = self.numberOfItems;
    if (index < 0) index = 0;
    if (index > count) index = count;
    NSMenuItem *it = [[NSMenuItem alloc] initWithTitle:title ?: @"" action:NULL keyEquivalent:@""];
    [st->menu insertItem:it atIndex:index];
    if (st->selectedIndex < 0) {
        if (!st->pullsDown) {
            st->selectedIndex = 0;
            if (st->altersStateOfSelectedItem) it.state = NSControlStateValueOn;
        }
    } else if (index <= st->selectedIndex) {
        st->selectedIndex++;
    }
    [self synchronizeTitleAndSelectedItem];
    self.controlView.needsDisplay = YES;
}
- (void)removeAllItems {
    BNPopUpState *st = self._bn_pu;
    [st->menu removeAllItems];
    st->selectedIndex = -1;
    [self synchronizeTitleAndSelectedItem];
    self.controlView.needsDisplay = YES;
}
- (void)removeItemAtIndex:(NSInteger)index {
    BNPopUpState *st = self._bn_pu;
    NSInteger count = self.numberOfItems;
    if (index < 0 || index >= count) return;
    [st->menu removeItemAtIndex:index];
    NSInteger remaining = self.numberOfItems;
    if (remaining == 0) {
        st->selectedIndex = -1;
    } else if (index < st->selectedIndex) {
        st->selectedIndex--;
    } else if (index == st->selectedIndex) {
        st->selectedIndex = MIN(index, remaining - 1);
        if (!st->pullsDown && st->altersStateOfSelectedItem)
            [self itemAtIndex:st->selectedIndex].state = NSControlStateValueOn;
    }
    [self synchronizeTitleAndSelectedItem];
    self.controlView.needsDisplay = YES;
}
- (void)removeItemWithTitle:(NSString *)title {
    NSInteger idx = [self indexOfItemWithTitle:title];
    if (idx >= 0) [self removeItemAtIndex:idx];
}
- (NSInteger)indexOfSelectedItem {
    NSInteger idx = self._bn_pu->selectedIndex;
    return (idx >= 0 && idx < self.numberOfItems) ? idx : -1;
}
- (NSMenuItem *)itemAtIndex:(NSInteger)index {
    return (index >= 0 && index < self.numberOfItems) ? self.itemArray[(NSUInteger)index] : nil;
}
- (NSString *)itemTitleAtIndex:(NSInteger)index {
    return title_of([self itemAtIndex:index]) ?: @"";
}
- (NSMenuItem *)selectedItem { return [self itemAtIndex:self.indexOfSelectedItem]; }
- (NSMenuItem *)lastItem { return self.itemArray.lastObject; }
- (NSString *)titleOfSelectedItem { return title_of(self.selectedItem); }
- (NSInteger)selectedTag { return self.selectedItem ? self.selectedItem.tag : -1; }
- (NSInteger)indexOfItem:(NSMenuItem *)item {
    if (!item) return -1;
    NSUInteger idx = [self.itemArray indexOfObjectIdenticalTo:item];
    return idx == NSNotFound ? -1 : (NSInteger)idx;
}
- (NSInteger)indexOfItemWithTitle:(NSString *)title {
    if (!title) return -1;
    NSArray<NSMenuItem *> *items = self.itemArray;
    for (NSUInteger i = 0; i < items.count; i++)
        if ([title_of(items[i]) isEqualToString:title]) return (NSInteger)i;
    return -1;
}
- (NSInteger)indexOfItemWithTag:(NSInteger)tag {
    NSArray<NSMenuItem *> *items = self.itemArray;
    for (NSUInteger i = 0; i < items.count; i++)
        if (items[i].tag == tag) return (NSInteger)i;
    return -1;
}
- (NSInteger)indexOfItemWithRepresentedObject:(id)obj {
    NSArray<NSMenuItem *> *items = self.itemArray;
    for (NSUInteger i = 0; i < items.count; i++)
        if (items[i].representedObject == obj || [items[i].representedObject isEqual:obj]) return (NSInteger)i;
    return -1;
}
- (NSMenuItem *)itemWithTitle:(NSString *)title { return [self itemAtIndex:[self indexOfItemWithTitle:title]]; }
- (void)selectItemAtIndex:(NSInteger)index {
    BNPopUpState *st = self._bn_pu;
    NSInteger oldIdx = self.indexOfSelectedItem;
    if (!st->pullsDown && st->altersStateOfSelectedItem && oldIdx >= 0)
        [self itemAtIndex:oldIdx].state = NSControlStateValueOff;
    st->selectedIndex = (index >= 0 && index < self.numberOfItems) ? index : -1;
    if (!st->pullsDown && st->altersStateOfSelectedItem && st->selectedIndex >= 0)
        [self itemAtIndex:st->selectedIndex].state = NSControlStateValueOn;
    [self synchronizeTitleAndSelectedItem];
    self.controlView.needsDisplay = YES;
}
- (void)selectItem:(NSMenuItem *)item {
    [self selectItemAtIndex:[self indexOfItem:item]];
}
- (void)selectItemWithTitle:(NSString *)title { [self selectItemAtIndex:[self indexOfItemWithTitle:title]]; }
- (BOOL)selectItemWithTag:(NSInteger)tag {
    NSInteger idx = [self indexOfItemWithTag:tag];
    if (idx < 0) return NO;
    [self selectItemAtIndex:idx];
    return YES;
}
- (void)synchronizeTitleAndSelectedItem {
    BNPopUpState *st = self._bn_pu;
    if (!st->usesItemFromMenu) return;
    NSMenuItem *item = st->pullsDown ? (self.selectedItem ?: [self itemAtIndex:0]) : self.selectedItem;
    if (item) {
        [super setTitle:title_of(item) ?: @""];
        if ([self.controlView isKindOfClass:[NSPopUpButton class]])
            [(NSPopUpButton *)self.controlView _bn_syncDisplayedTitle:title_of(item) ?: @""];
    }
}
- (NSString *)title {
    if (self.titleOfSelectedItem) return self.titleOfSelectedItem;
    BNPopUpState *st = self._bn_pu;
    if (st->pullsDown && st->usesItemFromMenu && self.numberOfItems > 0)
        return title_of([self itemAtIndex:0]) ?: [super title];
    return [super title];
}
- (void)setTitle:(NSString *)title {
    if (self.pullsDown) {
        [super setTitle:title ?: @""];
        return;
    }
    if (!title.length) {
        [super setTitle:@""];
        return;
    }
    NSInteger idx = [self indexOfItemWithTitle:title];
    if (idx >= 0) {
        [self selectItemAtIndex:idx];
    } else {
        [self addItemWithTitle:title];
        [self selectItemAtIndex:self.numberOfItems - 1];
    }
}
@end

@implementation NSPopUpButton
- (NSPopUpButtonCell *)_bn_popupCell {
    id cell = self.cell;
    if ([cell isKindOfClass:[NSPopUpButtonCell class]]) return cell;
    NSPopUpButtonCell *state = assoc_box(self, @selector(_bn_popupCell), [NSPopUpButtonCell class]);
    state.controlView = self;
    return state;
}
- (void)_bn_syncDisplayedTitle:(NSString *)title {
    [super setTitle:title ?: @""];
}
- (instancetype)initWithFrame:(NSRect)frame pullsDown:(BOOL)flag {
    self = [super initWithFrame:frame];
    if (self) self._bn_popupCell.pullsDown = flag;
    return self;
}
- (void)setCell:(NSCell *)cell {
    [super setCell:cell];
    if ([cell isKindOfClass:[NSPopUpButtonCell class]])
        [(NSPopUpButtonCell *)cell synchronizeTitleAndSelectedItem];
    self.needsDisplay = YES;
}
- (BOOL)pullsDown { return self._bn_popupCell.pullsDown; }
- (void)setPullsDown:(BOOL)b { self._bn_popupCell.pullsDown = b; }
- (BOOL)autoenablesItems { return self._bn_popupCell.autoenablesItems; }
- (void)setAutoenablesItems:(BOOL)b { self._bn_popupCell.autoenablesItems = b; }
- (NSRectEdge)preferredEdge { return self._bn_popupCell.preferredEdge; }
- (void)setPreferredEdge:(NSRectEdge)edge { self._bn_popupCell.preferredEdge = edge; }
- (NSMenu *)menu { return self._bn_popupCell.menu; }
- (void)setMenu:(NSMenu *)menu { self._bn_popupCell.menu = menu; }
- (NSArray<NSMenuItem *> *)itemArray { return self._bn_popupCell.itemArray; }
- (NSArray<NSString *> *)itemTitles { return self._bn_popupCell.itemTitles; }
- (NSInteger)numberOfItems { return self._bn_popupCell.numberOfItems; }
- (void)addItemWithTitle:(NSString *)title { [self._bn_popupCell addItemWithTitle:title]; }
- (void)addItemsWithTitles:(NSArray<NSString *> *)titles { [self._bn_popupCell addItemsWithTitles:titles]; }
- (void)insertItemWithTitle:(NSString *)title atIndex:(NSInteger)i { [self._bn_popupCell insertItemWithTitle:title atIndex:i]; }
- (void)removeAllItems { [self._bn_popupCell removeAllItems]; }
- (void)removeItemAtIndex:(NSInteger)i { [self._bn_popupCell removeItemAtIndex:i]; }
- (void)removeItemWithTitle:(NSString *)title { [self._bn_popupCell removeItemWithTitle:title]; }
- (NSInteger)indexOfSelectedItem { return self._bn_popupCell.indexOfSelectedItem; }
- (NSMenuItem *)itemAtIndex:(NSInteger)i { return [self._bn_popupCell itemAtIndex:i]; }
- (NSString *)itemTitleAtIndex:(NSInteger)i { return [self._bn_popupCell itemTitleAtIndex:i]; }
- (NSMenuItem *)selectedItem { return self._bn_popupCell.selectedItem; }
- (NSMenuItem *)lastItem { return self._bn_popupCell.lastItem; }
- (NSString *)titleOfSelectedItem { return self._bn_popupCell.titleOfSelectedItem; }
- (NSInteger)selectedTag { return self._bn_popupCell.selectedTag; }
- (NSInteger)indexOfItem:(NSMenuItem *)item { return [self._bn_popupCell indexOfItem:item]; }
- (NSInteger)indexOfItemWithTitle:(NSString *)title { return [self._bn_popupCell indexOfItemWithTitle:title]; }
- (NSInteger)indexOfItemWithTag:(NSInteger)tag { return [self._bn_popupCell indexOfItemWithTag:tag]; }
- (NSInteger)indexOfItemWithRepresentedObject:(id)obj { return [self._bn_popupCell indexOfItemWithRepresentedObject:obj]; }
- (NSMenuItem *)itemWithTitle:(NSString *)title { return [self._bn_popupCell itemWithTitle:title]; }
- (void)selectItemAtIndex:(NSInteger)i { [self._bn_popupCell selectItemAtIndex:i]; }
- (void)selectItem:(NSMenuItem *)item { [self._bn_popupCell selectItem:item]; }
- (void)selectItemWithTitle:(NSString *)title { [self._bn_popupCell selectItemWithTitle:title]; }
- (BOOL)selectItemWithTag:(NSInteger)tag { return [self._bn_popupCell selectItemWithTag:tag]; }
- (void)synchronizeTitleAndSelectedItem { [self._bn_popupCell synchronizeTitleAndSelectedItem]; }
- (NSString *)title { return self.titleOfSelectedItem ?: self._bn_popupCell.title ?: [super title]; }
/* Wide enough for any of its items. */
- (NSSize)intrinsicContentSize {
    NSSize s = [super intrinsicContentSize];
    NSDictionary *attributes = @{NSFontAttributeName : self.font};
    CGFloat own = self.attributedTitle.size.width, widest = own;
    if (!self.pullsDown)
        for (NSMenuItem *item in self.itemArray) widest = MAX(widest, [title_of(item) sizeWithAttributes:attributes].width);
    s.width += widest - own;
    return s;
}
- (void)setTitle:(NSString *)title {
    [self._bn_popupCell setTitle:title];
    [super setTitle:self.title ?: @""];
}
@end

/* ---- NSBox ------------------------------------------------------------------------------- */

@interface BNBoxState : NSObject {
  @public
    NSString *title;
    NSInteger titlePosition, boxType, borderType;
    NSColor *borderColor, *fillColor;
    CGFloat borderWidth, cornerRadius;
    NSSize contentViewMargins;
    BOOL transparent;
    NSView *contentView;
}
@end
@implementation BNBoxState
- (instancetype)init {
    if ((self = [super init])) {
        title = @"Box";
        borderWidth = 1;
        contentViewMargins = NSMakeSize(5, 5);
        titlePosition = 2; /* at the top */
    }
    return self;
}
@end
static const char kBoxKey;

@interface NSBox (BittenTitleFont)
@property (strong) NSFont *titleFont;
@end
@implementation NSBox (BittenBox)
- (BNBoxState *)_bn_bx { return assoc_box(self, &kBoxKey, [BNBoxState class]); }
- (NSString *)title { return self._bn_bx->title; }
- (void)setTitle:(NSString *)t { self._bn_bx->title = [t copy]; [self _bn_placeContent]; self.needsDisplay = YES; }
- (NSInteger)titlePosition { return self._bn_bx->titlePosition; }
- (void)setTitlePosition:(NSInteger)p { self._bn_bx->titlePosition = p; [self _bn_placeContent]; self.needsDisplay = YES; }
- (NSInteger)boxType { return self._bn_bx->boxType; }
- (void)setBoxType:(NSInteger)t { self._bn_bx->boxType = t; [self _bn_placeContent]; self.needsDisplay = YES; }
- (NSInteger)borderType { return self._bn_bx->borderType; }
- (void)setBorderType:(NSInteger)t { self._bn_bx->borderType = t; [self _bn_placeContent]; self.needsDisplay = YES; }
- (NSColor *)borderColor { return self._bn_bx->borderColor ?: [NSColor separatorColor]; }
- (void)setBorderColor:(NSColor *)c { self._bn_bx->borderColor = c; self.needsDisplay = YES; }
- (NSColor *)fillColor { return self._bn_bx->fillColor ?: [NSColor clearColor]; }
- (void)setFillColor:(NSColor *)c { self._bn_bx->fillColor = c; self.needsDisplay = YES; }
- (CGFloat)borderWidth { return self._bn_bx->borderWidth; }
- (void)setBorderWidth:(CGFloat)w { self._bn_bx->borderWidth = w; [self _bn_placeContent]; self.needsDisplay = YES; }
- (CGFloat)cornerRadius { return self._bn_bx->cornerRadius; }
- (void)setCornerRadius:(CGFloat)r { self._bn_bx->cornerRadius = r; self.needsDisplay = YES; }
- (NSSize)contentViewMargins { return self._bn_bx->contentViewMargins; }
- (void)setContentViewMargins:(NSSize)m { self._bn_bx->contentViewMargins = m; [self _bn_placeContent]; }
- (BOOL)isTransparent { return self._bn_bx->transparent; }
- (void)setTransparent:(BOOL)t { self._bn_bx->transparent = t; self.needsDisplay = YES; }
/* The title of a plain box stands above its frame, or below it. */
- (NSDictionary *)_bn_titleAttributes {
    return @{NSFontAttributeName : self.titleFont, NSForegroundColorAttributeName : NSColor.labelColor};
}
- (CGFloat)_bn_titleHeight {
    BNBoxState *s = self._bn_bx;
    if (s->boxType != 0 || !s->titlePosition || !s->title.length) return 0;
    return ceil([s->title sizeWithAttributes:self._bn_titleAttributes].height) + 2;
}
- (NSRect)_bn_frameRect {
    NSRect r = self.bounds;
    CGFloat h = [self _bn_titleHeight];
    BOOL below = self._bn_bx->titlePosition >= 4;
    if (below != self.isFlipped) r.origin.y += h;
    r.size.height -= h;
    return r;
}
- (CGFloat)_bn_borderLine {
    BNBoxState *s = self._bn_bx;
    return s->boxType == 0 || s->borderType ? s->borderWidth : 0;
}
- (void)_bn_placeContent {
    BNBoxState *s = self._bn_bx;
    if (!s->contentView) return;
    CGFloat line = self._bn_borderLine;
    NSRect r = [self _bn_frameRect];
    CGFloat dx = MIN(r.size.width / 2, line + s->contentViewMargins.width),
            dy = MIN(r.size.height / 2, line + s->contentViewMargins.height);
    s->contentView.frame = NSInsetRect(r, MAX(0, dx), MAX(0, dy));
}
- (void)resizeSubviewsWithOldSize:(NSSize)old {
    [super resizeSubviewsWithOldSize:old];
    [self _bn_placeContent];
}
- (NSView *)contentView {
    BNBoxState *s = self._bn_bx;
    if (!s->contentView) {
        s->contentView = [[NSView alloc] initWithFrame:self.bounds];
        [self _bn_placeContent];
        [self addSubview:s->contentView];
    }
    return s->contentView;
}
- (void)setContentView:(NSView *)v {
    BNBoxState *s = self._bn_bx;
    [s->contentView removeFromSuperview];
    s->contentView = v;
    if (v) {
        [self _bn_placeContent];
        [self addSubview:v];
    }
}
- (void)sizeToFit {}
- (void)drawRect:(NSRect)dirty {
    BNBoxState *s = self._bn_bx;
    if (s->transparent) return;
    NSRect b = self.bounds;
    if (s->boxType == 2 /* NSBoxSeparator */) {
        [[NSColor separatorColor] setFill];
        NSRectFill(b);
        return;
    }
    if ([self _bn_titleHeight] > 0) {
        NSSize size = [s->title sizeWithAttributes:self._bn_titleAttributes];
        BOOL below = s->titlePosition >= 4;
        [s->title drawAtPoint:NSMakePoint(8, below != self.isFlipped ? 0 : NSMaxY(b) - ceil(size.height))
               withAttributes:self._bn_titleAttributes];
        b = [self _bn_frameRect];
    }
    if (s->boxType == 0 && !s->fillColor && !s->borderColor && b.size.width > 1 && b.size.height > 1) {
        NSBezierPath *frame = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(b, 0.5, 0.5) xRadius:5 yRadius:5];
        [[NSColor.labelColor colorWithAlphaComponent:0.03] setFill];
        [frame fill];
        [NSColor.separatorColor setStroke];
        [frame stroke];
        return;
    }
    NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(b, 0.5, 0.5)
                                                      xRadius:s->cornerRadius yRadius:s->cornerRadius];
    if (s->fillColor) { [s->fillColor setFill]; [p fill]; }
    if (s->borderWidth > 0 && s->borderColor) { [s->borderColor setStroke]; [p stroke]; }
}
@end

/* ---- NSGridView -------------------------------------------------------------------------- */

@interface NSGridCell : NSObject
@property (strong) NSView *contentView;
@property NSInteger xPlacement;
@property NSInteger yPlacement;
@property NSInteger rowAlignment;
@property (strong) NSArray *customPlacementConstraints;
@end
@implementation NSGridCell
+ (NSView *)emptyContentView {
    static NSView *empty;
    if (!empty) empty = [[NSView alloc] initWithFrame:NSZeroRect];
    return empty;
}
@end

@interface NSGridRow : NSObject
@property (weak) NSGridView *gridView;
@property (strong) NSMutableArray<NSGridCell *> *cells;
@property NSInteger yPlacement;
@property NSInteger rowAlignment;
@property CGFloat height;
@property CGFloat topPadding;
@property CGFloat bottomPadding;
@property (nonatomic, getter=isHidden) BOOL hidden;
- (NSGridCell *)cellAtIndex:(NSInteger)index;
- (void)mergeCellsInRange:(NSRange)range;
@end
@implementation NSGridRow
- (instancetype)init {
    if ((self = [super init])) _cells = [NSMutableArray array];
    return self;
}
- (void)setHidden:(BOOL)hidden {
    _hidden = hidden;
    NSView *empty = [NSGridCell emptyContentView];
    for (NSGridCell *cell in _cells) {
        if (cell.contentView && cell.contentView != empty) cell.contentView.hidden = hidden;
    }
}
- (NSInteger)numberOfCells { return (NSInteger)_cells.count; }
- (NSGridCell *)cellAtIndex:(NSInteger)index {
    return (index >= 0 && index < (NSInteger)_cells.count) ? _cells[(NSUInteger)index] : nil;
}
- (void)mergeCellsInRange:(NSRange)range {}
@end

@interface NSGridColumn : NSObject
@property (weak) NSGridView *gridView;
@property NSInteger xPlacement;
@property CGFloat width;
@property CGFloat leadingPadding;
@property CGFloat trailingPadding;
@property (nonatomic, getter=isHidden) BOOL hidden;
@end
@implementation NSGridColumn
@end

@interface BNGridState : NSObject {
  @public
    NSMutableArray<NSGridRow *> *rows;
    NSMutableArray<NSGridColumn *> *columns;
    CGFloat rowSpacing, columnSpacing;
    NSInteger xPlacement, yPlacement, rowAlignment;
}
@end
@implementation BNGridState
- (instancetype)init {
    if ((self = [super init])) {
        rows = [NSMutableArray array];
        columns = [NSMutableArray array];
        rowSpacing = 6; columnSpacing = 6;
    }
    return self;
}
@end
static const char kGridKey;

@implementation NSGridView (BittenGridView)
- (BNGridState *)_bn_gr { return assoc_box(self, &kGridKey, [BNGridState class]); }
+ (instancetype)gridViewWithNumberOfColumns:(NSInteger)cols rows:(NSInteger)rows {
    NSGridView *g = [[self alloc] initWithFrame:NSZeroRect];
    for (NSInteger r = 0; r < rows; r++) {
        NSMutableArray *views = [NSMutableArray array];
        for (NSInteger c = 0; c < cols; c++) [views addObject:[NSGridCell emptyContentView]];
        [g addRowWithViews:views];
    }
    return g;
}
+ (instancetype)gridViewWithViews:(NSArray<NSArray<NSView *> *> *)rows {
    NSGridView *g = [[self alloc] initWithFrame:NSZeroRect];
    for (NSArray<NSView *> *r in rows) [g addRowWithViews:r];
    return g;
}
- (NSInteger)numberOfRows { return (NSInteger)self._bn_gr->rows.count; }
- (NSInteger)numberOfColumns { return (NSInteger)self._bn_gr->columns.count; }
- (CGFloat)rowSpacing { return self._bn_gr->rowSpacing; }
- (void)setRowSpacing:(CGFloat)s { self._bn_gr->rowSpacing = s; }
- (CGFloat)columnSpacing { return self._bn_gr->columnSpacing; }
- (void)setColumnSpacing:(CGFloat)s { self._bn_gr->columnSpacing = s; }
- (NSInteger)xPlacement { return self._bn_gr->xPlacement; }
- (void)setXPlacement:(NSInteger)p { self._bn_gr->xPlacement = p; }
- (NSInteger)yPlacement { return self._bn_gr->yPlacement; }
- (void)setYPlacement:(NSInteger)p { self._bn_gr->yPlacement = p; }
- (NSInteger)rowAlignment { return self._bn_gr->rowAlignment; }
- (void)setRowAlignment:(NSInteger)a { self._bn_gr->rowAlignment = a; }
- (NSGridRow *)addRowWithViews:(NSArray<NSView *> *)views {
    return [self insertRowAtIndex:self.numberOfRows withViews:views];
}
- (NSGridRow *)insertRowAtIndex:(NSInteger)index withViews:(NSArray<NSView *> *)views {
    BNGridState *s = self._bn_gr;
    NSGridRow *row = [NSGridRow new];
    row.gridView = self;
    while ((NSInteger)s->columns.count < (NSInteger)views.count) {
        NSGridColumn *col = [NSGridColumn new];
        col.gridView = self;
        [s->columns addObject:col];
    }
    for (NSView *v in views) {
        NSGridCell *cell = [NSGridCell new];
        if (v && v != [NSGridCell emptyContentView]) {
            cell.contentView = v;
            if (v.superview != self) [self addSubview:v];
        }
        [row.cells addObject:cell];
    }
    if (index < 0) index = 0;
    if (index > (NSInteger)s->rows.count) index = (NSInteger)s->rows.count;
    [s->rows insertObject:row atIndex:(NSUInteger)index];
    return row;
}
- (void)removeRowAtIndex:(NSInteger)index {
    BNGridState *s = self._bn_gr;
    if (index < 0 || index >= (NSInteger)s->rows.count) return;
    for (NSGridCell *c in s->rows[(NSUInteger)index].cells) [c.contentView removeFromSuperview];
    [s->rows removeObjectAtIndex:(NSUInteger)index];
}
- (NSGridRow *)rowAtIndex:(NSInteger)index {
    BNGridState *s = self._bn_gr;
    return (index >= 0 && index < (NSInteger)s->rows.count) ? s->rows[(NSUInteger)index] : nil;
}
- (NSGridColumn *)columnAtIndex:(NSInteger)index {
    BNGridState *s = self._bn_gr;
    return (index >= 0 && index < (NSInteger)s->columns.count) ? s->columns[(NSUInteger)index] : nil;
}
- (NSGridCell *)cellAtColumnIndex:(NSInteger)col rowIndex:(NSInteger)row {
    return [[self rowAtIndex:row] cellAtIndex:col];
}
- (void)mergeCellsInHorizontalRange:(NSRange)hr verticalRange:(NSRange)vr {}
@end

/* ---- NSSearchField ----------------------------------------------------------------------- */

@interface BNSearchFieldState : NSObject {
  @public
    BOOL sendsWholeSearchString, sendsSearchStringImmediately;
    NSString *recentsAutosaveName;
    NSArray<NSString *> *recentSearches;
    NSInteger maximumRecents;
}
@end
@implementation BNSearchFieldState
- (instancetype)init {
    if ((self = [super init])) {
        recentSearches = @[];
        maximumRecents = 10;
    }
    return self;
}
@end
static const char kSearchFieldKey;

@implementation NSSearchField (BittenSearchField)
- (BNSearchFieldState *)_bn_sf { return assoc_box(self, &kSearchFieldKey, [BNSearchFieldState class]); }
- (BOOL)sendsWholeSearchString { return self._bn_sf->sendsWholeSearchString; }
- (void)setSendsWholeSearchString:(BOOL)b { self._bn_sf->sendsWholeSearchString = b; }
- (BOOL)sendsSearchStringImmediately { return self._bn_sf->sendsSearchStringImmediately; }
- (void)setSendsSearchStringImmediately:(BOOL)b { self._bn_sf->sendsSearchStringImmediately = b; }
- (NSString *)recentsAutosaveName { return self._bn_sf->recentsAutosaveName; }
- (void)setRecentsAutosaveName:(NSString *)n { self._bn_sf->recentsAutosaveName = [n copy]; }
- (NSArray<NSString *> *)recentSearches { return self._bn_sf->recentSearches; }
- (void)setRecentSearches:(NSArray<NSString *> *)a { self._bn_sf->recentSearches = [a copy] ?: @[]; }
- (NSInteger)maximumRecents { return self._bn_sf->maximumRecents; }
- (void)setMaximumRecents:(NSInteger)m { self._bn_sf->maximumRecents = m; }
@end

/* ---- NSTabView, NSTabViewItem, NSTabViewController --------------------------------------- */

@interface BNTabItemState : NSObject {
  @public
    id identifier;
    NSString *label;
    NSView *view;
    NSViewController *viewController;
    NSImage *image;
}
@end
@implementation BNTabItemState
@end
static const char kTabItemKey;

@implementation NSTabViewItem (BittenTabViewItem)
- (BNTabItemState *)_bn_ti { return assoc_box(self, &kTabItemKey, [BNTabItemState class]); }
- (instancetype)initWithIdentifier:(id)identifier {
    self = [super init];
    if (self) self._bn_ti->identifier = identifier;
    return self;
}
+ (instancetype)tabViewItemWithViewController:(NSViewController *)vc {
    NSTabViewItem *item = [[self alloc] initWithIdentifier:vc.title ?: @""];
    item.viewController = vc;
    item.label = vc.title ?: @"";
    return item;
}
- (id)identifier { return self._bn_ti->identifier; }
- (void)setIdentifier:(id)i { self._bn_ti->identifier = i; }
- (NSString *)label { return self._bn_ti->label ?: @""; }
- (void)setLabel:(NSString *)l { self._bn_ti->label = [l copy]; }
- (NSView *)view { return self._bn_ti->view ?: self._bn_ti->viewController.view; }
- (void)setView:(NSView *)v { self._bn_ti->view = v; }
- (NSViewController *)viewController { return self._bn_ti->viewController; }
- (void)setViewController:(NSViewController *)vc { self._bn_ti->viewController = vc; }
- (NSImage *)image { return self._bn_ti->image; }
- (void)setImage:(NSImage *)img { self._bn_ti->image = img; }
@end

@interface BNTabViewState : NSObject {
  @public
    NSMutableArray<NSTabViewItem *> *items;
    NSInteger selectedIndex;
    __weak id delegate;
    NSInteger tabViewType, tabPosition, tabViewBorderType;
    BOOL drawsBackground, allowsTruncatedLabels;
    NSFont *font;
    NSUInteger controlSize;
}
@end
@implementation BNTabViewState
- (instancetype)init {
    if ((self = [super init])) {
        items = [NSMutableArray array];
        selectedIndex = -1;
        drawsBackground = YES;
    }
    return self;
}
@end
static const char kTabViewKey;

@implementation NSTabView (BittenTabView)
- (BNTabViewState *)_bn_tabv { return assoc_box(self, &kTabViewKey, [BNTabViewState class]); }
- (NSArray<NSTabViewItem *> *)tabViewItems { return [self._bn_tabv->items copy]; }
- (NSInteger)numberOfTabViewItems { return (NSInteger)self._bn_tabv->items.count; }
- (NSTabViewItem *)selectedTabViewItem {
    BNTabViewState *s = self._bn_tabv;
    return (s->selectedIndex >= 0 && s->selectedIndex < (NSInteger)s->items.count)
        ? s->items[(NSUInteger)s->selectedIndex] : nil;
}
- (void)addTabViewItem:(NSTabViewItem *)item {
    if (!item) return;
    BNTabViewState *s = self._bn_tabv;
    [s->items addObject:item];
    if (s->selectedIndex < 0) [self selectTabViewItemAtIndex:0];
}
- (void)removeTabViewItem:(NSTabViewItem *)item {
    BNTabViewState *s = self._bn_tabv;
    [s->items removeObject:item];
    if (s->selectedIndex >= (NSInteger)s->items.count) s->selectedIndex = (NSInteger)s->items.count - 1;
}
- (void)selectTabViewItemAtIndex:(NSInteger)index {
    BNTabViewState *s = self._bn_tabv;
    if (index < 0 || index >= (NSInteger)s->items.count) return;
    [self.selectedTabViewItem.view removeFromSuperview];
    s->selectedIndex = index;
    NSView *v = self.selectedTabViewItem.view;
    if (v) {
        v.translatesAutoresizingMaskIntoConstraints = YES;
        v.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        v.frame = self.bounds;
        [self addSubview:v];
    }
    self.needsDisplay = YES;
}
- (void)layout {
    [super layout];
    NSView *v = self.selectedTabViewItem.view;
    if (v && v.superview == self) v.frame = self.bounds;
}
- (void)selectTabViewItem:(NSTabViewItem *)item {
    NSUInteger idx = item ? [self._bn_tabv->items indexOfObjectIdenticalTo:item] : NSNotFound;
    if (idx != NSNotFound) [self selectTabViewItemAtIndex:(NSInteger)idx];
}
- (void)selectTabViewItemWithIdentifier:(id)identifier {
    BNTabViewState *s = self._bn_tabv;
    for (NSUInteger i = 0; i < s->items.count; i++) {
        if ([s->items[i].identifier isEqual:identifier]) {
            [self selectTabViewItemAtIndex:(NSInteger)i];
            return;
        }
    }
}
- (id)delegate { return self._bn_tabv->delegate; }
- (void)setDelegate:(id)d { self._bn_tabv->delegate = d; }
- (NSInteger)tabViewType { return self._bn_tabv->tabViewType; }
- (void)setTabViewType:(NSInteger)t { self._bn_tabv->tabViewType = t; }
- (NSInteger)tabPosition { return self._bn_tabv->tabPosition; }
- (void)setTabPosition:(NSInteger)p { self._bn_tabv->tabPosition = p; }
- (NSInteger)tabViewBorderType { return self._bn_tabv->tabViewBorderType; }
- (void)setTabViewBorderType:(NSInteger)t { self._bn_tabv->tabViewBorderType = t; }
- (BOOL)drawsBackground { return self._bn_tabv->drawsBackground; }
- (void)setDrawsBackground:(BOOL)b { self._bn_tabv->drawsBackground = b; self.needsDisplay = YES; }
- (BOOL)allowsTruncatedLabels { return self._bn_tabv->allowsTruncatedLabels; }
- (void)setAllowsTruncatedLabels:(BOOL)b { self._bn_tabv->allowsTruncatedLabels = b; }
- (NSFont *)font { return self._bn_tabv->font ?: [NSFont systemFontOfSize:13]; }
- (void)setFont:(NSFont *)f { self._bn_tabv->font = f; }
- (NSUInteger)controlSize { return self._bn_tabv->controlSize; }
- (void)setControlSize:(NSUInteger)s { self._bn_tabv->controlSize = s; }
- (NSRect)contentRect { return self.bounds; }
- (NSSize)minimumSize { return NSMakeSize(100, 60); }
- (NSTabViewItem *)tabViewItemAtIndex:(NSInteger)index {
    BNTabViewState *s = self._bn_tabv;
    return (index >= 0 && index < (NSInteger)s->items.count) ? s->items[(NSUInteger)index] : nil;
}
- (NSInteger)indexOfTabViewItem:(NSTabViewItem *)item {
    NSUInteger idx = item ? [self._bn_tabv->items indexOfObjectIdenticalTo:item] : NSNotFound;
    return idx == NSNotFound ? NSNotFound : (NSInteger)idx;
}
- (NSInteger)indexOfTabViewItemWithIdentifier:(id)identifier {
    BNTabViewState *s = self._bn_tabv;
    for (NSUInteger i = 0; i < s->items.count; i++)
        if ([s->items[i].identifier isEqual:identifier]) return (NSInteger)i;
    return NSNotFound;
}
- (void)insertTabViewItem:(NSTabViewItem *)item atIndex:(NSInteger)index {
    if (!item) return;
    BNTabViewState *s = self._bn_tabv;
    NSUInteger idx = index < 0 ? 0 : ((NSUInteger)index > s->items.count ? s->items.count : (NSUInteger)index);
    [s->items insertObject:item atIndex:idx];
    if (s->selectedIndex < 0) [self selectTabViewItemAtIndex:0];
}
@end

static const char kTabVCKey, kTabVCStyleKey, kTabVCTransKey, kTabVCPropTitleKey;
@implementation NSTabViewController (BittenTabViewController)
- (void)loadView {
    self.view = self.tabView;
}
- (NSTabView *)tabView {
    NSTabView *tv = objc_getAssociatedObject(self, &kTabVCKey);
    if (!tv) {
        tv = [[NSTabView alloc] initWithFrame:NSMakeRect(0, 0, 520, 420)];
        objc_setAssociatedObject(self, &kTabVCKey, tv, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return tv;
}
- (void)setTabView:(NSTabView *)tv {
    objc_setAssociatedObject(self, &kTabVCKey, tv, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (NSInteger)tabStyle { return [objc_getAssociatedObject(self, &kTabVCStyleKey) integerValue]; }
- (void)setTabStyle:(NSInteger)s { objc_setAssociatedObject(self, &kTabVCStyleKey, @(s), OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (NSUInteger)transitionOptions { return [objc_getAssociatedObject(self, &kTabVCTransKey) unsignedIntegerValue]; }
- (void)setTransitionOptions:(NSUInteger)o { objc_setAssociatedObject(self, &kTabVCTransKey, @(o), OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (BOOL)canPropagateSelectedChildViewControllerTitle {
    NSNumber *n = objc_getAssociatedObject(self, &kTabVCPropTitleKey);
    return n ? n.boolValue : YES;
}
- (void)setCanPropagateSelectedChildViewControllerTitle:(BOOL)b {
    objc_setAssociatedObject(self, &kTabVCPropTitleKey, @(b), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (NSArray<NSTabViewItem *> *)tabViewItems { return self.tabView.tabViewItems; }
- (void)setTabViewItems:(NSArray<NSTabViewItem *> *)items {
    for (NSTabViewItem *old in [self.tabView.tabViewItems copy]) [self removeTabViewItem:old];
    for (NSTabViewItem *it in items) [self addTabViewItem:it];
}
- (void)addTabViewItem:(NSTabViewItem *)item {
    if (item.viewController) [self addChildViewController:item.viewController];
    [self.tabView addTabViewItem:item];
}
- (void)insertTabViewItem:(NSTabViewItem *)item atIndex:(NSInteger)index {
    if (item.viewController) [self addChildViewController:item.viewController];
    [self.tabView insertTabViewItem:item atIndex:index];
}
- (void)removeTabViewItem:(NSTabViewItem *)item {
    [self.tabView removeTabViewItem:item];
}
- (NSTabViewItem *)tabViewItemForViewController:(NSViewController *)vc {
    for (NSTabViewItem *it in self.tabView.tabViewItems)
        if (it.viewController == vc) return it;
    return nil;
}
- (NSInteger)selectedTabViewItemIndex { return self.tabView._bn_tabv->selectedIndex; }
- (void)setSelectedTabViewItemIndex:(NSInteger)i {
    [self.tabView selectTabViewItemAtIndex:i];
    NSTabViewItem *cur = self.tabView.selectedTabViewItem;
    if (cur && self.canPropagateSelectedChildViewControllerTitle) {
        NSString *t = cur.viewController.title.length ? cur.viewController.title : cur.label;
        if (t.length) {
            self.title = t;
            self.view.window.title = t;
        }
    }
    if (self.view.window.toolbar && cur)
        self.view.window.toolbar.selectedItemIdentifier = [self _bn_toolbarIDForItem:cur index:i];
}
- (NSString *)_bn_toolbarIDForItem:(NSTabViewItem *)it index:(NSInteger)idx {
    if ([it.identifier isKindOfClass:[NSString class]] && ((NSString *)it.identifier).length)
        return (NSString *)it.identifier;
    if (it.label.length) return it.label;
    return [NSString stringWithFormat:@"tab.%ld", (long)idx];
}
- (void)_bn_attachToolbarToWindow:(NSWindow *)w {
    if (!w || w.toolbar || self.tabStyle != 2 /* NSTabViewControllerTabStyleToolbar */) return;
    if (!self.tabViewItems.count) return;
    NSToolbar *tb = [[NSToolbar alloc] initWithIdentifier:@"BNTabViewControllerToolbar"];
    tb.delegate = (id<NSToolbarDelegate>)self;
    tb.displayMode = NSToolbarDisplayModeIconAndLabel;
    w.toolbar = tb;
    NSInteger sel = self.selectedTabViewItemIndex;
    if (sel >= 0 && (NSUInteger)sel < self.tabViewItems.count)
        tb.selectedItemIdentifier = [self _bn_toolbarIDForItem:self.tabViewItems[(NSUInteger)sel] index:sel];
    if (self.canPropagateSelectedChildViewControllerTitle && self.tabView.selectedTabViewItem) {
        NSTabViewItem *cur = self.tabView.selectedTabViewItem;
        NSString *t = cur.viewController.title.length ? cur.viewController.title : cur.label;
        if (t.length) w.title = t;
    }
}
- (NSArray<NSToolbarItemIdentifier> *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar {
    (void)toolbar;
    NSMutableArray<NSToolbarItemIdentifier> *ids = [NSMutableArray array];
    NSArray<NSTabViewItem *> *items = self.tabViewItems;
    for (NSUInteger i = 0; i < items.count; i++)
        [ids addObject:[self _bn_toolbarIDForItem:items[i] index:(NSInteger)i]];
    return ids;
}
- (NSArray<NSToolbarItemIdentifier> *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar {
    return [self toolbarDefaultItemIdentifiers:toolbar];
}
- (NSArray<NSToolbarItemIdentifier> *)toolbarSelectableItemIdentifiers:(NSToolbar *)toolbar {
    return [self toolbarDefaultItemIdentifiers:toolbar];
}
- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar itemForItemIdentifier:(NSToolbarItemIdentifier)ident
    willBeInsertedIntoToolbar:(BOOL)flag {
    (void)toolbar; (void)flag;
    NSArray<NSTabViewItem *> *items = self.tabViewItems;
    for (NSUInteger i = 0; i < items.count; i++) {
        NSTabViewItem *it = items[i];
        if ([[self _bn_toolbarIDForItem:it index:(NSInteger)i] isEqualToString:ident]) {
            NSToolbarItem *ti = [[NSToolbarItem alloc] initWithItemIdentifier:ident];
            NSString *lbl = it.label.length ? it.label : (it.viewController.title ?: @"");
            ti.label = lbl;
            ti.paletteLabel = lbl;
            ti.image = it.image;
            ti.tag = (NSInteger)i;
            ti.target = self;
            ti.action = @selector(_bn_toolbarTabSelected:);
            return ti;
        }
    }
    return nil;
}
- (void)_bn_toolbarTabSelected:(NSToolbarItem *)sender {
    self.selectedTabViewItemIndex = sender.tag;
}
@end

/* ---- NSColorPanel ---- */

@interface NSColorPanel : NSPanel
@property (class, readonly, strong) NSColorPanel *sharedColorPanel;
@property (class, readonly) BOOL sharedColorPanelExists;
@property (copy) NSColor *color;
@property BOOL showsAlpha;
@property (getter=isContinuous) BOOL continuous;
@property NSInteger mode;
- (void)setTarget:(id)target;
- (void)setAction:(SEL)action;
@end

@implementation NSColorPanel {
    NSColor *_color;
    BOOL _showsAlpha, _continuous;
    NSInteger _mode;
    __weak id _target;
    SEL _action;
}
static NSColorPanel *shared_color_panel;
+ (NSColorPanel *)sharedColorPanel {
    if (!shared_color_panel) {
        shared_color_panel = [[self alloc] initWithContentRect:NSMakeRect(100, 100, 260, 320)
                                                     styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                       backing:NSBackingStoreBuffered defer:YES];
        shared_color_panel.title = @"Colors";
        shared_color_panel->_color = [NSColor whiteColor];
    }
    return shared_color_panel;
}
+ (BOOL)sharedColorPanelExists { return shared_color_panel != nil; }
- (NSColor *)color { return _color ?: [NSColor whiteColor]; }
- (void)setColor:(NSColor *)c {
    _color = c ?: [NSColor whiteColor];
    if (_target && _action) ((void (*)(id, SEL, id))objc_msgSend)(_target, _action, self);
}
- (BOOL)showsAlpha { return _showsAlpha; }
- (void)setShowsAlpha:(BOOL)s { _showsAlpha = s; }
- (BOOL)isContinuous { return _continuous; }
- (void)setContinuous:(BOOL)c { _continuous = c; }
- (NSInteger)mode { return _mode; }
- (void)setMode:(NSInteger)m { _mode = m; }
- (void)setTarget:(id)t { _target = t; }
- (void)setAction:(SEL)a { _action = a; }
- (void)attachColorList:(id)list {}
- (void)detachColorList:(id)list {}
@end
