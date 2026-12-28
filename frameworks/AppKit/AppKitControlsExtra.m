/* Standard AppKit controls: NSStepper, NSSlider, NSSwitch, NSPopUpButton,
 * NSBox, NSGridView, NSSearchField, NSTableView/NSOutlineView/NSTableColumn/
 * NSTableCellView, and NSTabView/NSTabViewItem/NSTabViewController.
 * Implemented as categories over the generated classes in AppKitClasses.m
 * using associated state boxes so existing subclasses and callers work
 * seamlessly without altering ivar layouts. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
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
    for (NSMenuItem *it in self.itemArray) [out addObject:it.title ?: @""];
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
    return [self itemAtIndex:index].title ?: @"";
}
- (NSMenuItem *)selectedItem { return [self itemAtIndex:self.indexOfSelectedItem]; }
- (NSMenuItem *)lastItem { return self.itemArray.lastObject; }
- (NSString *)titleOfSelectedItem { return self.selectedItem.title; }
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
        if ([items[i].title isEqualToString:title]) return (NSInteger)i;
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
        [super setTitle:item.title ?: @""];
        if ([self.controlView isKindOfClass:[NSPopUpButton class]])
            [(NSPopUpButton *)self.controlView _bn_syncDisplayedTitle:item.title ?: @""];
    }
}
- (NSString *)title {
    if (self.titleOfSelectedItem) return self.titleOfSelectedItem;
    BNPopUpState *st = self._bn_pu;
    if (st->pullsDown && st->usesItemFromMenu && self.numberOfItems > 0)
        return [self itemAtIndex:0].title ?: [super title];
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
    }
    return self;
}
@end
static const char kBoxKey;

@implementation NSBox (BittenBox)
- (BNBoxState *)_bn_bx { return assoc_box(self, &kBoxKey, [BNBoxState class]); }
- (NSString *)title { return self._bn_bx->title; }
- (void)setTitle:(NSString *)t { self._bn_bx->title = [t copy]; self.needsDisplay = YES; }
- (NSInteger)titlePosition { return self._bn_bx->titlePosition; }
- (void)setTitlePosition:(NSInteger)p { self._bn_bx->titlePosition = p; self.needsDisplay = YES; }
- (NSInteger)boxType { return self._bn_bx->boxType; }
- (void)setBoxType:(NSInteger)t { self._bn_bx->boxType = t; self.needsDisplay = YES; }
- (NSInteger)borderType { return self._bn_bx->borderType; }
- (void)setBorderType:(NSInteger)t { self._bn_bx->borderType = t; self.needsDisplay = YES; }
- (NSColor *)borderColor { return self._bn_bx->borderColor ?: [NSColor separatorColor]; }
- (void)setBorderColor:(NSColor *)c { self._bn_bx->borderColor = c; self.needsDisplay = YES; }
- (NSColor *)fillColor { return self._bn_bx->fillColor ?: [NSColor clearColor]; }
- (void)setFillColor:(NSColor *)c { self._bn_bx->fillColor = c; self.needsDisplay = YES; }
- (CGFloat)borderWidth { return self._bn_bx->borderWidth; }
- (void)setBorderWidth:(CGFloat)w { self._bn_bx->borderWidth = w; self.needsDisplay = YES; }
- (CGFloat)cornerRadius { return self._bn_bx->cornerRadius; }
- (void)setCornerRadius:(CGFloat)r { self._bn_bx->cornerRadius = r; self.needsDisplay = YES; }
- (NSSize)contentViewMargins { return self._bn_bx->contentViewMargins; }
- (void)setContentViewMargins:(NSSize)m { self._bn_bx->contentViewMargins = m; }
- (BOOL)isTransparent { return self._bn_bx->transparent; }
- (void)setTransparent:(BOOL)t { self._bn_bx->transparent = t; self.needsDisplay = YES; }
- (NSView *)contentView {
    BNBoxState *s = self._bn_bx;
    if (!s->contentView) {
        s->contentView = [[NSView alloc] initWithFrame:self.bounds];
        [self addSubview:s->contentView];
    }
    return s->contentView;
}
- (void)setContentView:(NSView *)v {
    BNBoxState *s = self._bn_bx;
    [s->contentView removeFromSuperview];
    s->contentView = v;
    if (v) {
        v.frame = self.bounds;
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

/* ---- NSTableView, NSTableColumn, NSTableCellView ----------------------------------------- */

@interface BNTableColumnState : NSObject {
  @public
    NSString *identifier, *title, *headerToolTip;
    CGFloat width, minWidth, maxWidth;
    NSUInteger resizingMask;
    BOOL hidden, editable;
    NSCell *headerCell, *dataCell;
    id sortDescriptorPrototype;
}
@end
@implementation BNTableColumnState
- (instancetype)init {
    if ((self = [super init])) {
        identifier = @""; title = @"";
        width = 100; minWidth = 10; maxWidth = 10000;
        editable = YES;
    }
    return self;
}
@end
static const char kTableColKey;

@implementation NSTableColumn (BittenTableColumn)
- (BNTableColumnState *)_bn_tc { return assoc_box(self, &kTableColKey, [BNTableColumnState class]); }
- (instancetype)initWithIdentifier:(NSString *)identifier {
    self = [super init];
    if (self) self._bn_tc->identifier = [identifier copy] ?: @"";
    return self;
}
- (NSString *)identifier { return self._bn_tc->identifier; }
- (void)setIdentifier:(NSString *)i { self._bn_tc->identifier = [i copy] ?: @""; }
- (NSString *)title { return self._bn_tc->title; }
- (void)setTitle:(NSString *)t {
    self._bn_tc->title = [t copy] ?: @"";
    if (self._bn_tc->headerCell) self._bn_tc->headerCell.stringValue = self._bn_tc->title;
}
- (CGFloat)width { return self._bn_tc->width; }
- (void)setWidth:(CGFloat)w { self._bn_tc->width = w; }
- (CGFloat)minWidth { return self._bn_tc->minWidth; }
- (void)setMinWidth:(CGFloat)w { self._bn_tc->minWidth = w; }
- (CGFloat)maxWidth { return self._bn_tc->maxWidth; }
- (void)setMaxWidth:(CGFloat)w { self._bn_tc->maxWidth = w; }
- (NSUInteger)resizingMask { return self._bn_tc->resizingMask; }
- (void)setResizingMask:(NSUInteger)m { self._bn_tc->resizingMask = m; }
- (BOOL)isHidden { return self._bn_tc->hidden; }
- (void)setHidden:(BOOL)h { self._bn_tc->hidden = h; }
- (BOOL)isEditable { return self._bn_tc->editable; }
- (void)setEditable:(BOOL)e { self._bn_tc->editable = e; }
- (NSString *)headerToolTip { return self._bn_tc->headerToolTip; }
- (void)setHeaderToolTip:(NSString *)t { self._bn_tc->headerToolTip = [t copy]; }
- (id)sortDescriptorPrototype { return self._bn_tc->sortDescriptorPrototype; }
- (void)setSortDescriptorPrototype:(id)s { self._bn_tc->sortDescriptorPrototype = s; }
- (NSCell *)headerCell {
    BNTableColumnState *s = self._bn_tc;
    if (!s->headerCell) {
        s->headerCell = [[NSTextFieldCell alloc] initTextCell:s->title ?: @""];
    }
    return s->headerCell;
}
- (void)setHeaderCell:(NSCell *)c { self._bn_tc->headerCell = c; }
- (NSCell *)dataCell {
    BNTableColumnState *s = self._bn_tc;
    if (!s->dataCell) s->dataCell = [[NSTextFieldCell alloc] initTextCell:@""];
    return s->dataCell;
}
- (void)setDataCell:(NSCell *)c { self._bn_tc->dataCell = c; }
- (void)sizeToFit {}
@end

@interface BNTableCellViewState : NSObject {
  @public
    NSTextField *textField;
    NSImageView *imageView;
    id objectValue;
}
@end
@implementation BNTableCellViewState
@end
static const char kTableCellViewKey;

@implementation NSTableCellView (BittenTableCellView)
- (BNTableCellViewState *)_bn_tcv { return assoc_box(self, &kTableCellViewKey, [BNTableCellViewState class]); }
- (NSTextField *)textField { return self._bn_tcv->textField; }
- (void)setTextField:(NSTextField *)tf { self._bn_tcv->textField = tf; }
- (NSImageView *)imageView { return self._bn_tcv->imageView; }
- (void)setImageView:(NSImageView *)iv { self._bn_tcv->imageView = iv; }
- (id)objectValue { return self._bn_tcv->objectValue; }
- (void)setObjectValue:(id)v { self._bn_tcv->objectValue = v; }
@end

@interface BNTableState : NSObject {
  @public
    __weak id dataSource, delegate;
    NSMutableArray<NSTableColumn *> *columns;
    NSInteger selectedRow;
    CGFloat rowHeight;
    NSSize intercellSpacing;
    NSView *headerView, *cornerView;
    NSColor *backgroundColor, *gridColor;
    BOOL alternating, multiSel, emptySel, colReorder, colResize, colSel, typeSelect, floatsGroupRows, autoRowHeights;
    NSInteger selectionHighlightStyle, columnAutoresizingStyle, style, rowSizeStyle, clickedRow, clickedColumn;
    NSUInteger gridStyleMask;
    SEL doubleAction;
    NSArray *sortDescriptors;
    NSString *autosaveName;
    BOOL autosaveTableColumns, verticalMotionCanBeginDrag;
    NSInteger draggingFeedbackStyle;
    __weak NSTableColumn *highlightedColumn;
    id selectedIndexes;
}
@end
@implementation BNTableState
- (instancetype)init {
    if ((self = [super init])) {
        columns = [NSMutableArray array];
        selectedRow = -1;
        clickedRow = -1;
        clickedColumn = -1;
        rowHeight = 20;
        intercellSpacing = NSMakeSize(3, 2);
        emptySel = YES;
        backgroundColor = [NSColor clearColor];
        gridColor = [NSColor separatorColor];
        Class mcls = NSClassFromString(@"NSMutableIndexSet");
        if (mcls) selectedIndexes = ((id (*)(id, SEL))objc_msgSend)(mcls, @selector(indexSet));
    }
    return self;
}
@end
static const char kTableKey;

@implementation NSTableView (BittenTableView)
- (BNTableState *)_bn_tv { return assoc_box(self, &kTableKey, [BNTableState class]); }
- (id)dataSource { return self._bn_tv->dataSource; }
- (void)setDataSource:(id)ds { self._bn_tv->dataSource = ds; }
- (id)delegate { return self._bn_tv->delegate; }
- (void)setDelegate:(id)d { self._bn_tv->delegate = d; }
- (NSArray<NSTableColumn *> *)tableColumns { return [self._bn_tv->columns copy]; }
- (void)addTableColumn:(NSTableColumn *)col { if (col) [self._bn_tv->columns addObject:col]; }
- (void)removeTableColumn:(NSTableColumn *)col { [self._bn_tv->columns removeObject:col]; }
- (NSInteger)numberOfColumns { return (NSInteger)self._bn_tv->columns.count; }
- (NSInteger)numberOfRows {
    id ds = self._bn_tv->dataSource;
    if (ds && [ds respondsToSelector:@selector(numberOfRowsInTableView:)]) {
        return ((NSInteger (*)(id, SEL, id))objc_msgSend)(ds, @selector(numberOfRowsInTableView:), self);
    }
    return 0;
}
- (NSInteger)selectedRow { return self._bn_tv->selectedRow; }
- (void)selectRowIndexes:(id)indexes byExtendingSelection:(BOOL)extend {
    BNTableState *st = self._bn_tv;
    if (st->selectedIndexes) {
        if (!extend) ((void (*)(id, SEL))objc_msgSend)(st->selectedIndexes, @selector(removeAllIndexes));
        if (indexes && [indexes respondsToSelector:@selector(firstIndex)]) {
            NSUInteger cur = ((NSUInteger (*)(id, SEL))objc_msgSend)(indexes, @selector(firstIndex));
            while (cur != NSNotFound) {
                ((void (*)(id, SEL, NSUInteger))objc_msgSend)(st->selectedIndexes, @selector(addIndex:), cur);
                if (![indexes respondsToSelector:@selector(indexGreaterThanIndex:)]) break;
                cur = ((NSUInteger (*)(id, SEL, NSUInteger))objc_msgSend)(indexes, @selector(indexGreaterThanIndex:), cur);
            }
        }
        NSUInteger idx = ((NSUInteger (*)(id, SEL))objc_msgSend)(st->selectedIndexes, @selector(firstIndex));
        st->selectedRow = (idx == NSNotFound) ? -1 : (NSInteger)idx;
    } else if (indexes && [indexes respondsToSelector:@selector(firstIndex)]) {
        NSUInteger idx = ((NSUInteger (*)(id, SEL))objc_msgSend)(indexes, @selector(firstIndex));
        st->selectedRow = (idx == NSNotFound) ? -1 : (NSInteger)idx;
    }
    self.needsDisplay = YES;
}
- (void)deselectAll:(id)sender {
    (void)sender;
    BNTableState *st = self._bn_tv;
    if (st->selectedIndexes) ((void (*)(id, SEL))objc_msgSend)(st->selectedIndexes, @selector(removeAllIndexes));
    st->selectedRow = -1;
    self.needsDisplay = YES;
}
- (BOOL)isFlipped { return YES; }
- (void)reloadData { self.needsDisplay = YES; }
- (CGFloat)rowHeight { return self._bn_tv->rowHeight; }
- (void)setRowHeight:(CGFloat)h { self._bn_tv->rowHeight = h; }
- (NSSize)intercellSpacing { return self._bn_tv->intercellSpacing; }
- (void)setIntercellSpacing:(NSSize)s { self._bn_tv->intercellSpacing = s; }
- (NSView *)headerView { return self._bn_tv->headerView; }
- (void)setHeaderView:(NSView *)v { self._bn_tv->headerView = v; }
- (BOOL)usesAlternatingRowBackgroundColors { return self._bn_tv->alternating; }
- (void)setUsesAlternatingRowBackgroundColors:(BOOL)b { self._bn_tv->alternating = b; }
- (BOOL)allowsMultipleSelection { return self._bn_tv->multiSel; }
- (void)setAllowsMultipleSelection:(BOOL)b { self._bn_tv->multiSel = b; }
- (BOOL)allowsEmptySelection { return self._bn_tv->emptySel; }
- (void)setAllowsEmptySelection:(BOOL)b { self._bn_tv->emptySel = b; }
- (BOOL)allowsColumnReordering { return self._bn_tv->colReorder; }
- (void)setAllowsColumnReordering:(BOOL)b { self._bn_tv->colReorder = b; }
- (BOOL)allowsColumnResizing { return self._bn_tv->colResize; }
- (void)setAllowsColumnResizing:(BOOL)b { self._bn_tv->colResize = b; }
- (BOOL)allowsColumnSelection { return self._bn_tv->colSel; }
- (void)setAllowsColumnSelection:(BOOL)b { self._bn_tv->colSel = b; }
- (NSInteger)selectionHighlightStyle { return self._bn_tv->selectionHighlightStyle; }
- (void)setSelectionHighlightStyle:(NSInteger)s { self._bn_tv->selectionHighlightStyle = s; }
- (NSInteger)columnAutoresizingStyle { return self._bn_tv->columnAutoresizingStyle; }
- (void)setColumnAutoresizingStyle:(NSInteger)s { self._bn_tv->columnAutoresizingStyle = s; }
- (NSUInteger)gridStyleMask { return self._bn_tv->gridStyleMask; }
- (void)setGridStyleMask:(NSUInteger)m { self._bn_tv->gridStyleMask = m; }
- (SEL)doubleAction { return self._bn_tv->doubleAction; }
- (void)setDoubleAction:(SEL)a { self._bn_tv->doubleAction = a; }
- (NSView *)makeViewWithIdentifier:(NSString *)identifier owner:(id)owner {
    (void)identifier; (void)owner;
    return nil;
}
- (NSColor *)backgroundColor { return self._bn_tv->backgroundColor ?: [NSColor clearColor]; }
- (void)setBackgroundColor:(NSColor *)c { self._bn_tv->backgroundColor = c; self.needsDisplay = YES; }
- (NSColor *)gridColor { return self._bn_tv->gridColor ?: [NSColor separatorColor]; }
- (void)setGridColor:(NSColor *)c { self._bn_tv->gridColor = c; }
- (NSView *)cornerView { return self._bn_tv->cornerView; }
- (void)setCornerView:(NSView *)v { self._bn_tv->cornerView = v; }
- (NSInteger)style { return self._bn_tv->style; }
- (void)setStyle:(NSInteger)s { self._bn_tv->style = s; }
- (NSInteger)rowSizeStyle { return self._bn_tv->rowSizeStyle; }
- (void)setRowSizeStyle:(NSInteger)s { self._bn_tv->rowSizeStyle = s; }
- (BOOL)allowsTypeSelect { return self._bn_tv->typeSelect; }
- (void)setAllowsTypeSelect:(BOOL)b { self._bn_tv->typeSelect = b; }
- (BOOL)floatsGroupRows { return self._bn_tv->floatsGroupRows; }
- (void)setFloatsGroupRows:(BOOL)b { self._bn_tv->floatsGroupRows = b; }
- (BOOL)usesAutomaticRowHeights { return self._bn_tv->autoRowHeights; }
- (void)setUsesAutomaticRowHeights:(BOOL)b { self._bn_tv->autoRowHeights = b; }
- (NSInteger)clickedRow { return self._bn_tv->clickedRow; }
- (NSInteger)clickedColumn { return self._bn_tv->clickedColumn; }
- (id)selectedRowIndexes {
    BNTableState *st = self._bn_tv;
    if (st->selectedIndexes) return [st->selectedIndexes copy];
    Class cls = NSClassFromString(@"NSIndexSet");
    if (!cls) return nil;
    return st->selectedRow >= 0
        ? ((id (*)(id, SEL, NSUInteger))objc_msgSend)(cls, @selector(indexSetWithIndex:), (NSUInteger)st->selectedRow)
        : ((id (*)(id, SEL))objc_msgSend)(cls, @selector(indexSet));
}
- (BOOL)isRowSelected:(NSInteger)row {
    if (row < 0) return NO;
    BNTableState *st = self._bn_tv;
    if (st->selectedIndexes)
        return ((BOOL (*)(id, SEL, NSUInteger))objc_msgSend)(st->selectedIndexes, @selector(containsIndex:), (NSUInteger)row);
    return st->selectedRow == row;
}
- (NSInteger)numberOfSelectedRows {
    BNTableState *st = self._bn_tv;
    if (st->selectedIndexes) return (NSInteger)((NSUInteger (*)(id, SEL))objc_msgSend)(st->selectedIndexes, @selector(count));
    return st->selectedRow >= 0 ? 1 : 0;
}
- (void)deselectRow:(NSInteger)row {
    BNTableState *st = self._bn_tv;
    if (st->selectedIndexes) {
        if (row >= 0) ((void (*)(id, SEL, NSUInteger))objc_msgSend)(st->selectedIndexes, @selector(removeIndex:), (NSUInteger)row);
        NSUInteger first = ((NSUInteger (*)(id, SEL))objc_msgSend)(st->selectedIndexes, @selector(firstIndex));
        st->selectedRow = (first == NSNotFound) ? -1 : (NSInteger)first;
    } else if (st->selectedRow == row) {
        st->selectedRow = -1;
    }
}
- (CGFloat)_bn_rowStep:(NSInteger)row {
    BNTableState *st = self._bn_tv;
    CGFloat h = st->rowHeight > 0 ? st->rowHeight : 17.0;
    id del = st->delegate;
    if (del && [del respondsToSelector:@selector(tableView:heightOfRow:)]) {
        CGFloat dh = ((CGFloat (*)(id, SEL, id, NSInteger))objc_msgSend)(del, @selector(tableView:heightOfRow:), self, row);
        if (dh > 0) h = dh;
    }
    return h + st->intercellSpacing.height;
}
- (NSRect)rectOfRow:(NSInteger)row {
    NSInteger n = self.numberOfRows;
    if (row < 0 || row >= n) return NSZeroRect;
    CGFloat y = 0;
    id del = self._bn_tv->delegate;
    BOOL customH = (del && [del respondsToSelector:@selector(tableView:heightOfRow:)]);
    if (customH) {
        for (NSInteger r = 0; r < row; r++) y += [self _bn_rowStep:r];
    } else {
        y = row * [self _bn_rowStep:0];
    }
    CGFloat step = [self _bn_rowStep:row];
    return NSMakeRect(0, y, self.bounds.size.width, step);
}
- (NSRect)rectOfColumn:(NSInteger)col {
    NSArray<NSTableColumn *> *cols = self._bn_tv->columns;
    if (col < 0 || col >= (NSInteger)cols.count) return NSZeroRect;
    CGFloat sp = self._bn_tv->intercellSpacing.width;
    CGFloat x = 0;
    for (NSInteger c = 0; c < col; c++) x += cols[(NSUInteger)c].width + sp;
    return NSMakeRect(x, 0, cols[(NSUInteger)col].width + sp, self.bounds.size.height);
}
- (NSRect)frameOfCellAtColumn:(NSInteger)col row:(NSInteger)row {
    NSRect rr = [self rectOfRow:row];
    NSRect cr = [self rectOfColumn:col];
    if (NSIsEmptyRect(rr) || NSIsEmptyRect(cr)) return NSZeroRect;
    NSSize sp = self._bn_tv->intercellSpacing;
    return NSMakeRect(cr.origin.x + sp.width * 0.5, rr.origin.y + sp.height * 0.5,
                      fmax(0, cr.size.width - sp.width), fmax(0, rr.size.height - sp.height));
}
- (NSRange)rowsInRect:(NSRect)rect {
    NSInteger n = self.numberOfRows;
    if (n <= 0 || rect.size.height <= 0) return NSMakeRange(0, 0);
    CGFloat minY = NSMinY(rect), maxY = NSMaxY(rect);
    NSInteger first = -1, last = -1;
    CGFloat y = 0;
    for (NSInteger r = 0; r < n; r++) {
        CGFloat step = [self _bn_rowStep:r];
        if (y + step > minY && y < maxY) {
            if (first < 0) first = r;
            last = r;
        }
        y += step;
        if (y >= maxY) break;
    }
    if (first < 0) return NSMakeRange(0, 0);
    return NSMakeRange((NSUInteger)first, (NSUInteger)(last - first + 1));
}
- (NSInteger)rowAtPoint:(NSPoint)point {
    NSInteger n = self.numberOfRows;
    if (n <= 0 || point.y < 0) return -1;
    CGFloat y = 0;
    for (NSInteger r = 0; r < n; r++) {
        CGFloat step = [self _bn_rowStep:r];
        if (point.y >= y && point.y < y + step) return r;
        y += step;
    }
    return -1;
}
- (NSInteger)columnAtPoint:(NSPoint)point {
    NSArray<NSTableColumn *> *cols = self._bn_tv->columns;
    CGFloat sp = self._bn_tv->intercellSpacing.width;
    CGFloat x = 0;
    for (NSUInteger c = 0; c < cols.count; c++) {
        CGFloat w = cols[c].width + sp;
        if (point.x >= x && point.x < x + w) return (NSInteger)c;
        x += w;
    }
    return -1;
}
- (NSInteger)columnWithIdentifier:(NSString *)identifier {
    NSArray<NSTableColumn *> *cols = self._bn_tv->columns;
    for (NSUInteger c = 0; c < cols.count; c++) {
        if ([cols[c].identifier isEqualToString:identifier]) return (NSInteger)c;
    }
    return -1;
}
- (NSTableColumn *)tableColumnWithIdentifier:(NSString *)identifier {
    NSInteger idx = [self columnWithIdentifier:identifier];
    return idx >= 0 ? self._bn_tv->columns[(NSUInteger)idx] : nil;
}
- (id)columnIndexesInRect:(NSRect)rect {
    Class mcls = NSClassFromString(@"NSMutableIndexSet");
    id set = mcls ? ((id (*)(id, SEL))objc_msgSend)(mcls, @selector(indexSet)) : nil;
    if (!set) return nil;
    NSArray<NSTableColumn *> *cols = self._bn_tv->columns;
    CGFloat sp = self._bn_tv->intercellSpacing.width, x = 0;
    for (NSUInteger c = 0; c < cols.count; c++) {
        CGFloat w = cols[c].width + sp;
        if (x + w > NSMinX(rect) && x < NSMaxX(rect))
            ((void (*)(id, SEL, NSUInteger))objc_msgSend)(set, @selector(addIndex:), c);
        x += w;
    }
    return set;
}
- (void)noteNumberOfRowsChanged { self.needsDisplay = YES; }
- (NSArray *)sortDescriptors { return self._bn_tv->sortDescriptors ?: @[]; }
- (void)setSortDescriptors:(NSArray *)sd { self._bn_tv->sortDescriptors = [sd copy]; }
- (NSString *)autosaveName { return self._bn_tv->autosaveName; }
- (void)setAutosaveName:(NSString *)name { self._bn_tv->autosaveName = [name copy]; }
- (BOOL)autosaveTableColumns { return self._bn_tv->autosaveTableColumns; }
- (void)setAutosaveTableColumns:(BOOL)b { self._bn_tv->autosaveTableColumns = b; }
- (NSTableColumn *)highlightedTableColumn { return self._bn_tv->highlightedColumn; }
- (void)setHighlightedTableColumn:(NSTableColumn *)col { self._bn_tv->highlightedColumn = col; }
- (void)setIndicatorImage:(NSImage *)img inTableColumn:(NSTableColumn *)col { (void)img; (void)col; }
- (NSImage *)indicatorImageInTableColumn:(NSTableColumn *)col { (void)col; return nil; }
- (NSInteger)draggingDestinationFeedbackStyle { return self._bn_tv->draggingFeedbackStyle; }
- (void)setDraggingDestinationFeedbackStyle:(NSInteger)s { self._bn_tv->draggingFeedbackStyle = s; }
- (BOOL)verticalMotionCanBeginDrag { return self._bn_tv->verticalMotionCanBeginDrag; }
- (void)setVerticalMotionCanBeginDrag:(BOOL)b { self._bn_tv->verticalMotionCanBeginDrag = b; }
- (void)scrollRowToVisible:(NSInteger)row { (void)row; }
- (void)sizeLastColumnToFit {}
- (void)beginUpdates {}
- (void)endUpdates {}
- (void)insertRowsAtIndexes:(id)indexes withAnimation:(NSUInteger)anim { (void)indexes; (void)anim; self.needsDisplay = YES; }
- (void)removeRowsAtIndexes:(id)indexes withAnimation:(NSUInteger)anim { (void)indexes; (void)anim; self.needsDisplay = YES; }
- (void)reloadDataForRowIndexes:(id)rows columnIndexes:(id)cols { (void)rows; (void)cols; self.needsDisplay = YES; }
- (void)noteHeightOfRowsWithIndexesChanged:(id)rows { (void)rows; }
- (NSView *)viewAtColumn:(NSInteger)col row:(NSInteger)row makeIfNecessary:(BOOL)make { (void)col; (void)row; (void)make; return nil; }
- (NSView *)rowViewAtRow:(NSInteger)row makeIfNecessary:(BOOL)make { (void)row; (void)make; return nil; }
- (void)registerNib:(id)nib forIdentifier:(NSString *)identifier { (void)nib; (void)identifier; }
@end

extern NSString *const NSOutlineViewItemWillExpandNotification, *const NSOutlineViewItemDidExpandNotification,
    *const NSOutlineViewItemWillCollapseNotification, *const NSOutlineViewItemDidCollapseNotification;

/* ---- NSOutlineView ----------------------------------------------------------------------- */

@interface BNOutlineState : NSObject {
  @public
    CGFloat indentationPerLevel;
    BOOL indentationMarkerFollowsCell, autosaveExpandedItems, stronglyReferencesItems;
    __weak id outlineTableColumn;
    NSMutableArray *flatItems;
    NSMutableArray<NSNumber *> *flatLevels;
    NSMutableSet *expanded;
    NSMutableArray<NSView *> *rowViews;
    BOOL rebuilding;
}
@end
@implementation BNOutlineState
- (instancetype)init {
    if ((self = [super init])) {
        indentationPerLevel = 16.0;
        indentationMarkerFollowsCell = YES;
        flatItems = [NSMutableArray array];
        flatLevels = [NSMutableArray array];
        expanded = [NSMutableSet set];
        rowViews = [NSMutableArray array];
    }
    return self;
}
@end
static const char kOutlineKey;

@implementation NSOutlineView (BittenOutlineView)
- (BOOL)isFlipped { return YES; }
- (BNOutlineState *)_bn_ov { return assoc_box(self, &kOutlineKey, [BNOutlineState class]); }
- (CGFloat)indentationPerLevel { return self._bn_ov->indentationPerLevel; }
- (void)setIndentationPerLevel:(CGFloat)v { self._bn_ov->indentationPerLevel = v; }
- (BOOL)indentationMarkerFollowsCell { return self._bn_ov->indentationMarkerFollowsCell; }
- (void)setIndentationMarkerFollowsCell:(BOOL)b { self._bn_ov->indentationMarkerFollowsCell = b; }
- (BOOL)autosaveExpandedItems { return self._bn_ov->autosaveExpandedItems; }
- (void)setAutosaveExpandedItems:(BOOL)b { self._bn_ov->autosaveExpandedItems = b; }
- (BOOL)stronglyReferencesItems { return self._bn_ov->stronglyReferencesItems; }
- (void)setStronglyReferencesItems:(BOOL)b { self._bn_ov->stronglyReferencesItems = b; }
- (id)outlineTableColumn { return self._bn_ov->outlineTableColumn ?: self.tableColumns.firstObject; }
- (void)setOutlineTableColumn:(id)col { self._bn_ov->outlineTableColumn = col; }
- (void)_bn_collectChildrenOf:(id)parent level:(NSInteger)level {
    id ds = self.dataSource;
    if (!ds || ![ds respondsToSelector:@selector(outlineView:numberOfChildrenOfItem:)] ||
        ![ds respondsToSelector:@selector(outlineView:child:ofItem:)])
        return;
    NSInteger n = ((NSInteger (*)(id, SEL, id, id))objc_msgSend)(ds, @selector(outlineView:numberOfChildrenOfItem:), self, parent);
    for (NSInteger i = 0; i < n; i++) {
        id child = ((id (*)(id, SEL, id, NSInteger, id))objc_msgSend)(ds, @selector(outlineView:child:ofItem:), self, i, parent);
        if (!child) continue;
        [self._bn_ov->flatItems addObject:child];
        [self._bn_ov->flatLevels addObject:@(level)];
        if ([self._bn_ov->expanded containsObject:child]) [self _bn_collectChildrenOf:child level:level + 1];
    }
}
- (void)_bn_rebuildRows {
    BNOutlineState *s = self._bn_ov;
    if (s->rebuilding) return;
    s->rebuilding = YES;
    for (NSView *rv in [s->rowViews copy]) [rv removeFromSuperview];
    [s->rowViews removeAllObjects];
    id del = self.delegate;
    id col = self.outlineTableColumn;
    CGFloat w = self.superview ? self.superview.bounds.size.width : self.bounds.size.width;
    if (w <= 0) w = 400;
    CGFloat y = 0;
    CGFloat gap = self.intercellSpacing.height;
    BOOL hasViewDel = del && [del respondsToSelector:@selector(outlineView:viewForTableColumn:item:)];
    BOOL hasHeightDel = del && [del respondsToSelector:@selector(outlineView:heightOfRowByItem:)];
    BOOL hasGroupDel = del && [del respondsToSelector:@selector(outlineView:isGroupItem:)];
    for (NSUInteger i = 0; i < s->flatItems.count; i++) {
        id item = s->flatItems[i];
        NSInteger lvl = s->flatLevels[i].integerValue;
        BOOL isGroup = hasGroupDel && ((BOOL (*)(id, SEL, id, id))objc_msgSend)(del, @selector(outlineView:isGroupItem:), self, item);
        CGFloat rh = self.rowHeight > 0 ? self.rowHeight : 24.0;
        if (hasHeightDel) {
            CGFloat dh = ((CGFloat (*)(id, SEL, id, id))objc_msgSend)(del, @selector(outlineView:heightOfRowByItem:), self, item);
            if (dh > 0) rh = dh;
        }
        NSView *cell = hasViewDel ? ((NSView *(*)(id, SEL, id, id, id))objc_msgSend)(
                                        del, @selector(outlineView:viewForTableColumn:item:), self, isGroup ? nil : col, item)
                                  : nil;
        if (cell) {
            CGFloat indent = lvl * s->indentationPerLevel;
            cell.translatesAutoresizingMaskIntoConstraints = YES;
            cell.frame = NSMakeRect(indent, y, fmax(0, w - indent), rh);
            [self addSubview:cell];
            [s->rowViews addObject:cell];
        }
        y += rh + gap;
    }
    if (y < self.superview.bounds.size.height) y = self.superview.bounds.size.height;
    [self setFrameSize:NSMakeSize(w, y)];
    s->rebuilding = NO;
    self.needsDisplay = YES;
}
- (void)layout {
    [super layout];
    BNOutlineState *s = self._bn_ov;
    if (!s->flatItems.count && self.dataSource) [self reloadData];
    else if (s->flatItems.count && !s->rowViews.count) [self _bn_rebuildRows];
    else if (self.superview && fabs(self.frame.size.width - self.superview.bounds.size.width) > 1.0 &&
             self.superview.bounds.size.width > 0)
        [self _bn_rebuildRows];
}
- (void)reloadData { [self _bn_relist]; }
- (NSInteger)numberOfRows {
    if (!self._bn_ov->flatItems.count && self.dataSource) [self reloadData];
    return (NSInteger)self._bn_ov->flatItems.count;
}
- (id)itemAtRow:(NSInteger)row {
    NSArray *a = self._bn_ov->flatItems;
    return (row >= 0 && (NSUInteger)row < a.count) ? a[(NSUInteger)row] : nil;
}
- (NSInteger)rowForItem:(id)item {
    if (!item) return -1;
    NSUInteger idx = [self._bn_ov->flatItems indexOfObjectIdenticalTo:item];
    if (idx == NSNotFound) idx = [self._bn_ov->flatItems indexOfObject:item];
    return idx == NSNotFound ? -1 : (NSInteger)idx;
}
- (BOOL)isItemExpanded:(id)item { return item && [self._bn_ov->expanded containsObject:item]; }
/* Item changes redo the rows here and not through -reloadData: subclasses
 * expand items from their own -reloadData (PXSourceList's groups). */
- (void)_bn_relist {
    BNOutlineState *s = self._bn_ov;
    [s->flatItems removeAllObjects];
    [s->flatLevels removeAllObjects];
    [self _bn_collectChildrenOf:nil level:0];
    [self _bn_rebuildRows];
}
- (NSArray *)_bn_childrenOf:(id)item {
    id ds = self.dataSource;
    NSMutableArray *children = [NSMutableArray array];
    if (![ds respondsToSelector:@selector(outlineView:numberOfChildrenOfItem:)] ||
        ![ds respondsToSelector:@selector(outlineView:child:ofItem:)])
        return children;
    NSInteger n = ((NSInteger (*)(id, SEL, id, id))objc_msgSend)(ds, @selector(outlineView:numberOfChildrenOfItem:), self, item);
    for (NSInteger i = 0; i < n; i++) {
        id c = ((id (*)(id, SEL, id, NSInteger, id))objc_msgSend)(ds, @selector(outlineView:child:ofItem:), self, i, item);
        if (c) [children addObject:c];
    }
    return children;
}
- (BOOL)isExpandable:(id)item {
    id ds = self.dataSource;
    if (![ds respondsToSelector:@selector(outlineView:isItemExpandable:)]) return [self _bn_childrenOf:item].count > 0;
    return ((BOOL (*)(id, SEL, id, id))objc_msgSend)(ds, @selector(outlineView:isItemExpandable:), self, item);
}
- (BOOL)_bn_delegateAllows:(SEL)ask item:(id)item {
    id d = self.delegate;
    return ![d respondsToSelector:ask] || ((BOOL (*)(id, SEL, id, id))objc_msgSend)(d, ask, self, item);
}
- (void)_bn_post:(NSString *)name item:(id)item {
    [[NSNotificationCenter defaultCenter] postNotificationName:name object:self userInfo:@{@"NSObject" : item}];
}
/* Adds what opened to `opened`, innermost first. */
- (void)_bn_expand:(id)item children:(BOOL)children opened:(NSMutableArray *)opened {
    BNOutlineState *s = self._bn_ov;
    BOOL changed = NO;
    if (item && ![s->expanded containsObject:item] && [self isExpandable:item] &&
        [self _bn_delegateAllows:@selector(outlineView:shouldExpandItem:) item:item]) {
        [self _bn_post:NSOutlineViewItemWillExpandNotification item:item];
        [s->expanded addObject:item];
        changed = YES;
    }
    if (children)
        for (id c in [self _bn_childrenOf:item]) [self _bn_expand:c children:YES opened:opened];
    if (changed) [opened addObject:item];
}
- (void)expandItem:(id)item expandChildren:(BOOL)children {
    NSMutableArray *opened = [NSMutableArray array];
    [self _bn_expand:item children:children || !item opened:opened];
    if (!opened.count) return;
    [self _bn_relist]; /* observers find the new rows */
    for (id i in opened) [self _bn_post:NSOutlineViewItemDidExpandNotification item:i];
}
- (void)expandItem:(id)item { [self expandItem:item expandChildren:NO]; }
- (void)_bn_collapse:(id)item children:(BOOL)children closed:(NSMutableArray *)closed {
    BNOutlineState *s = self._bn_ov;
    if (children)
        for (id c in [self _bn_childrenOf:item]) [self _bn_collapse:c children:YES closed:closed];
    if (item && [s->expanded containsObject:item] && [self _bn_delegateAllows:@selector(outlineView:shouldCollapseItem:) item:item]) {
        [self _bn_post:NSOutlineViewItemWillCollapseNotification item:item];
        [s->expanded removeObject:item];
        [closed addObject:item];
    }
}
- (void)collapseItem:(id)item collapseChildren:(BOOL)children {
    NSMutableArray *closed = [NSMutableArray array];
    [self _bn_collapse:item children:children || !item closed:closed];
    if (!closed.count) return;
    [self _bn_relist];
    for (id i in closed) [self _bn_post:NSOutlineViewItemDidCollapseNotification item:i];
}
- (void)collapseItem:(id)item { [self collapseItem:item collapseChildren:NO]; }
- (void)reloadItem:(id)item reloadChildren:(BOOL)rc { (void)item; (void)rc; [self _bn_relist]; }
- (void)reloadItem:(id)item { [self reloadItem:item reloadChildren:NO]; }
- (NSInteger)levelForItem:(id)item {
    NSInteger r = [self rowForItem:item];
    return r >= 0 ? [self levelForRow:r] : 0;
}
- (NSInteger)levelForRow:(NSInteger)row {
    NSArray<NSNumber *> *lv = self._bn_ov->flatLevels;
    return (row >= 0 && (NSUInteger)row < lv.count) ? lv[(NSUInteger)row].integerValue : 0;
}
- (id)parentForItem:(id)item { (void)item; return nil; }
- (NSInteger)childIndexForItem:(id)item { return [self rowForItem:item]; }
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
@end
