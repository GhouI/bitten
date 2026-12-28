/* What each view, control and cell reads from a nib: the keys Interface
 * Builder writes, through -initWithCoder:. Controls keep their state in
 * themselves, so a control takes it over from the cell in its nib. */
#import <AppKit/AppKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <math.h>
#include <string.h>
#import "AppKitFieldEditor.h"
#import "AppKitNibCoder.h"

/* The implementation bitten's own class nearest to `cls` has: the one a
 * program's subclass overrides. */
static IMP framework_imp(Class cls, SEL sel) {
    for (Class c = cls; c; c = class_getSuperclass(c)) {
        const char *image = class_getImageName(c);
        if (image && strstr(image, "/System/Library/Frameworks/")) return class_getMethodImplementation(c, sel);
    }
    return class_getMethodImplementation(cls, sel);
}
typedef id (*init_frame_fn)(__attribute__((ns_consumed)) id, SEL, NSRect) __attribute__((ns_returns_retained));
typedef id (*init_nib_fn)(__attribute__((ns_consumed)) id, SEL, id, id) __attribute__((ns_returns_retained));
typedef id (*init_fn)(__attribute__((ns_consumed)) id, SEL) __attribute__((ns_returns_retained));
id bn_framework_init_frame(__attribute__((ns_consumed)) id obj, NSRect frame) {
    init_frame_fn f = (init_frame_fn)framework_imp(object_getClass(obj), @selector(initWithFrame:));
    return f(obj, @selector(initWithFrame:), frame);
}
id bn_framework_init(__attribute__((ns_consumed)) id obj) {
    init_fn f = (init_fn)framework_imp(object_getClass(obj), @selector(init));
    return f(obj, @selector(init));
}

static id decode(NSCoder *c, NSString *key, Class cls) {
    id o = [c decodeObjectForKey:key];
    return [o isKindOfClass:cls] ? o : nil;
}
static BOOL has(NSCoder *c, NSString *key) { return [c containsValueForKey:key]; }

void bn_nib_decode_view(NSView *v, NSCoder *c) {
    if (has(c, @"NSvFlags")) {
        uint32_t f = (uint32_t)[c decodeIntForKey:@"NSvFlags"];
        v.autoresizingMask = (NSAutoresizingMaskOptions)(f & 0x3f);
        v.autoresizesSubviews = (f & 0x100) != 0;
        if (f & 0x80000000u) v.hidden = YES;
    }
    if (has(c, @"NSAutoresizingMask")) v.autoresizingMask = (NSAutoresizingMaskOptions)[c decodeIntegerForKey:@"NSAutoresizingMask"];
    if (has(c, @"NSHidden")) v.hidden = [c decodeBoolForKey:@"NSHidden"];
    NSArray *subviews = decode(c, @"NSSubviews", [NSArray class]);
    for (id sub in subviews)
        if ([sub isKindOfClass:[NSView class]] && sub != v && [sub superview] != v) [v addSubview:sub];
    NSString *s = decode(c, @"NSBounds", [NSString class]);
    if (s) v.bounds = NSRectFromString(s);
    if (has(c, @"NSDoNotTranslateAutoresizingMask"))
        v.translatesAutoresizingMaskIntoConstraints = ![c decodeBoolForKey:@"NSDoNotTranslateAutoresizingMask"];
    if (has(c, @"NSViewTranslatesAutoresizingMaskIntoConstraints"))
        v.translatesAutoresizingMaskIntoConstraints = [c decodeBoolForKey:@"NSViewTranslatesAutoresizingMaskIntoConstraints"];
    if ((s = decode(c, @"NSHuggingPriority", [NSString class]))) {
        NSSize p = NSSizeFromString(s);
        [v setContentHuggingPriority:(NSLayoutPriority)p.width forOrientation:NSLayoutConstraintOrientationHorizontal];
        [v setContentHuggingPriority:(NSLayoutPriority)p.height forOrientation:NSLayoutConstraintOrientationVertical];
    }
    if ((s = decode(c, @"NSAntiCompressionPriority", [NSString class]))) {
        NSSize p = NSSizeFromString(s);
        [v setContentCompressionResistancePriority:(NSLayoutPriority)p.width
                                    forOrientation:NSLayoutConstraintOrientationHorizontal];
        [v setContentCompressionResistancePriority:(NSLayoutPriority)p.height
                                    forOrientation:NSLayoutConstraintOrientationVertical];
    }
    if ((s = decode(c, @"NSReuseIdentifierKey", [NSString class]) ?: decode(c, @"NSUserInterfaceItemIdentifier", [NSString class])))
        v.identifier = s;
    if ([c isKindOfClass:[BNNibCoder class]]) [(BNNibCoder *)c deferLinksOfView:v];
}

/* ---- controls ---- */

static void take_button_cell(NSButton *b, NSButtonCell *cell) {
    [b setButtonType:((NSButtonType (*)(id, SEL))objc_msgSend)(cell, @selector(_bn_buttonType))];
    b.bordered = cell.isBordered;
    b.bezelStyle = cell.bezelStyle;
    b.transparent = ((BOOL (*)(id, SEL))objc_msgSend)(cell, @selector(isTransparent));
    b.showsBorderOnlyWhileMouseInside = cell.showsBorderOnlyWhileMouseInside;
    b.imageScaling = ((NSImageScaling (*)(id, SEL))objc_msgSend)(cell, @selector(imageScaling));
    if (![b isKindOfClass:[NSPopUpButton class]]) {
        id title = cell.objectValue;
        if ([title isKindOfClass:[NSAttributedString class]]) b.attributedTitle = title;
        else b.title = cell.stringValue ?: @"";
        b.image = cell.image;
        b.imagePosition = cell.imagePosition;
        b.state = cell.state;
    }
    if (cell.alternateTitle.length) b.alternateTitle = cell.alternateTitle;
    if (cell.alternateImage) b.alternateImage = cell.alternateImage;
    if (cell.keyEquivalent.length) {
        b.keyEquivalent = cell.keyEquivalent;
        b.keyEquivalentModifierMask = cell.keyEquivalentModifierMask;
    }
}
static void take_text_cell(NSTextField *t, NSTextFieldCell *cell) {
    t.editable = cell.isEditable;
    t.selectable = cell.isSelectable || cell.isEditable;
    t.bordered = cell.isBordered;
    t.bezeled = cell.isBezeled;
    t.bezelStyle = cell.bezelStyle;
    t.drawsBackground = cell.drawsBackground;
    if (cell.backgroundColor) t.backgroundColor = cell.backgroundColor;
    if (cell.textColor) t.textColor = cell.textColor;
    if (cell.placeholderString) t.placeholderString = cell.placeholderString;
    if (cell.placeholderAttributedString) t.placeholderAttributedString = cell.placeholderAttributedString;
    t.wraps = cell.wraps;
    [t _bn_setSendsActionOnEndEditing:cell.sendsActionOnEndEditing];
}

@implementation NSControl (BittenNibCoding)
- (instancetype)initWithCoder:(NSCoder *)c {
    if (!(self = [super initWithCoder:c])) return nil;
    if (!c.allowsKeyedCoding) return self;
    NSCell *cell = decode(c, @"NSCell", [NSCell class]);
    if (cell) {
        self.enabled = cell.isEnabled;
        if (cell.font) self.font = cell.font;
        self.alignment = cell.alignment;
        self.lineBreakMode = cell.lineBreakMode;
        self.controlSize = cell.controlSize;
        if (cell.tag) self.tag = cell.tag;
        if (cell.action) {
            self.action = cell.action;
            self.target = cell.target;
        }
        id formatter = ((id (*)(id, SEL))objc_msgSend)(cell, @selector(formatter));
        if (formatter && [self respondsToSelector:@selector(setFormatter:)])
            ((void (*)(id, SEL, id))objc_msgSend)(self, @selector(setFormatter:), formatter);
        if ([self isKindOfClass:[NSButton class]]) {
            if ([cell isKindOfClass:[NSButtonCell class]]) take_button_cell((NSButton *)self, (NSButtonCell *)cell);
        } else if ([self isKindOfClass:[NSTextField class]]) {
            if ([cell isKindOfClass:[NSTextFieldCell class]]) take_text_cell((NSTextField *)self, (NSTextFieldCell *)cell);
            id value = cell.objectValue;
            if ([value isKindOfClass:[NSAttributedString class]]) {
                self.attributedStringValue = value;
            } else {
                NSString *shown = value && ![value isKindOfClass:[NSString class]] &&
                                          [formatter respondsToSelector:@selector(stringForObjectValue:)]
                                      ? [formatter stringForObjectValue:value] : cell.stringValue;
                self.stringValue = shown ?: @"";
            }
        }
        [self setCell:cell]; /* last: from here on it answers for the control */
    }
    if (has(c, @"NSEnabled")) self.enabled = [c decodeBoolForKey:@"NSEnabled"];
    if (has(c, @"NSTag")) self.tag = [c decodeIntegerForKey:@"NSTag"];
    if (has(c, @"NSControlSize")) self.controlSize = (NSControlSize)[c decodeIntegerForKey:@"NSControlSize"];
    if (has(c, @"NSControlRefusesFirstResponder"))
        self.refusesFirstResponder = [c decodeBoolForKey:@"NSControlRefusesFirstResponder"];
    NSString *action = decode(c, @"NSControlAction", [NSString class]) ?: decode(c, @"NSAction", [NSString class]);
    if (action.length && ![self isKindOfClass:[NSScroller class]]) {
        self.action = NSSelectorFromString(action);
        self.target = [c decodeObjectForKey:@"NSControlTarget"] ?: [c decodeObjectForKey:@"NSTarget"];
    }
    return self;
}
@end

@implementation NSTextField (BittenNibCoding)
- (instancetype)initWithCoder:(NSCoder *)c {
    if (!(self = [super initWithCoder:c])) return nil;
    if ([c decodeBoolForKey:@"NSControlUsesSingleLineMode"]) self.usesSingleLineMode = YES;
    double w = [c decodeDoubleForKey:@"NSPreferredMaxLayoutWidth"];
    if (w > 0 && ![c decodeBoolForKey:@"NSControlAutosetMaxLayoutWidth"]) self.preferredMaxLayoutWidth = w;
    if (has(c, @"NSMaximumNumberOfLines")) self.maximumNumberOfLines = [c decodeIntegerForKey:@"NSMaximumNumberOfLines"];
    id delegate = [c decodeObjectForKey:@"NSDelegate"];
    if (delegate) self.delegate = delegate;
    return self;
}
@end

@implementation NSImageView (BittenNibCoding)
- (instancetype)initWithCoder:(NSCoder *)c {
    if (!(self = [super initWithCoder:c])) return nil;
    self.editable = [c decodeBoolForKey:@"NSEditable"];
    NSCell *cell = decode(c, @"NSCell", [NSCell class]);
    if (cell.image) self.image = cell.image;
    NSNumber *scale = objc_getAssociatedObject(cell, "NSScale"), *align = objc_getAssociatedObject(cell, "NSAlign");
    NSNumber *style = objc_getAssociatedObject(cell, "NSStyle");
    if (scale) self.imageScaling = (NSImageScaling)scale.integerValue;
    if (align) self.imageAlignment = (NSImageAlignment)align.integerValue;
    if (style) self.imageFrameStyle = (NSImageFrameStyle)style.integerValue;
    return self;
}
@end

@implementation NSImageCell
- (instancetype)initWithCoder:(NSCoder *)c {
    if (!(self = [super initWithCoder:c])) return nil;
    static const char *const names[] = {"NSScale", "NSAlign", "NSStyle"};
    for (int i = 0; i < 3; i++) {
        NSString *key = [NSString stringWithUTF8String:names[i]];
        if (has(c, key)) objc_setAssociatedObject(self, names[i], @([c decodeIntegerForKey:key]), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return self;
}
@end

@implementation NSSliderCell (BittenNibCoding)
- (instancetype)initWithCoder:(NSCoder *)c {
    if (!(self = [super initWithCoder:c])) return nil;
    objc_setAssociatedObject(self, @selector(initWithCoder:), @{
        @"min" : @([c decodeDoubleForKey:@"NSMinValue"]), @"max" : @([c decodeDoubleForKey:@"NSMaxValue"]),
        @"value" : @([c decodeDoubleForKey:@"NSValue"]), @"alt" : @([c decodeDoubleForKey:@"NSAltIncValue"]),
        @"ticks" : @([c decodeIntegerForKey:@"NSNumberOfTickMarks"]), @"tickAt" : @([c decodeIntegerForKey:@"NSTickMarkPosition"]),
        @"ticksOnly" : @([c decodeBoolForKey:@"NSAllowsTickMarkValuesOnly"]), @"type" : @([c decodeIntegerForKey:@"NSSliderType"]),
        @"vertical" : @([c decodeBoolForKey:@"NSVertical"]),
    }, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return self;
}
@end
@implementation NSSlider (BittenNibCoding)
- (instancetype)initWithCoder:(NSCoder *)c {
    if (!(self = [super initWithCoder:c])) return nil;
    NSCell *cell = decode(c, @"NSCell", [NSCell class]);
    NSDictionary *d = cell ? objc_getAssociatedObject(cell, @selector(initWithCoder:)) : nil;
    if (!d) return self;
    self.minValue = [d[@"min"] doubleValue];
    self.maxValue = [d[@"max"] doubleValue];
    self.altIncrementValue = [d[@"alt"] doubleValue];
    self.numberOfTickMarks = [d[@"ticks"] integerValue];
    self.tickMarkPosition = [d[@"tickAt"] integerValue];
    self.allowsTickMarkValuesOnly = [d[@"ticksOnly"] boolValue];
    self.sliderType = [d[@"type"] integerValue];
    self.vertical = [d[@"vertical"] boolValue];
    self.doubleValue = [d[@"value"] doubleValue];
    return self;
}
@end

@implementation NSStepperCell (BittenNibCoding)
- (instancetype)initWithCoder:(NSCoder *)c {
    if (!(self = [super initWithCoder:c])) return nil;
    self.minValue = [c decodeDoubleForKey:@"NSMinValue"];
    self.maxValue = has(c, @"NSMaxValue") ? [c decodeDoubleForKey:@"NSMaxValue"] : 59;
    self.increment = has(c, @"NSIncrement") ? [c decodeDoubleForKey:@"NSIncrement"] : 1;
    self.valueWraps = [c decodeBoolForKey:@"NSValueWraps"];
    self.doubleValue = [c decodeDoubleForKey:@"NSValue"];
    return self;
}
@end
@implementation NSStepper (BittenNibCoding)
- (instancetype)initWithCoder:(NSCoder *)c {
    if (!(self = [super initWithCoder:c])) return nil;
    NSStepperCell *cell = decode(c, @"NSCell", [NSStepperCell class]);
    if (cell) {
        self.minValue = cell.minValue;
        self.maxValue = cell.maxValue;
        self.increment = cell.increment;
        self.valueWraps = cell.valueWraps;
        self.doubleValue = cell.doubleValue;
    }
    return self;
}
@end

/* One segment, as the nib has it. */
@interface NSSegmentItem : NSObject {
  @public
    NSString *label, *toolTip;
    NSImage *image;
    CGFloat width;
    NSInteger tag, scaling;
    BOOL selected, disabled;
    NSMenu *menu;
}
@end
@implementation NSSegmentItem
- (instancetype)initWithCoder:(NSCoder *)c {
    if (!(self = [super init])) return nil;
    label = decode(c, @"NSSegmentItemLabel", [NSString class]);
    toolTip = decode(c, @"NSSegmentItemTooltip", [NSString class]);
    image = decode(c, @"NSSegmentItemImage", [NSImage class]);
    menu = decode(c, @"NSSegmentItemMenu", [NSMenu class]);
    width = [c decodeDoubleForKey:@"NSSegmentItemWidth"];
    tag = [c decodeIntegerForKey:@"NSSegmentItemTag"];
    scaling = [c decodeIntegerForKey:@"NSSegmentItemImageScaling"];
    selected = [c decodeBoolForKey:@"NSSegmentItemSelected"];
    disabled = [c decodeBoolForKey:@"NSSegmentItemDisabled"];
    return self;
}
@end
static const char kSegmentItems;
@implementation NSSegmentedCell (BittenNibCoding)
- (instancetype)initWithCoder:(NSCoder *)c {
    if (!(self = [super initWithCoder:c])) return nil;
    objc_setAssociatedObject(self, &kSegmentItems, @{
        @"items" : decode(c, @"NSSegmentImages", [NSArray class]) ?: @[],
        @"tracking" : @([c decodeIntegerForKey:@"NSTrackingMode"]), @"style" : @([c decodeIntegerForKey:@"NSSegmentStyle"]),
        @"distribution" : @([c decodeIntegerForKey:@"NSSegmentDistribution"]),
        @"selected" : has(c, @"NSSelectedSegment") ? @([c decodeIntegerForKey:@"NSSelectedSegment"]) : @-1,
    }, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return self;
}
@end
@implementation NSSegmentedControl (BittenNibCoding)
- (instancetype)initWithCoder:(NSCoder *)c {
    if (!(self = [super initWithCoder:c])) return nil;
    NSCell *cell = decode(c, @"NSCell", [NSCell class]);
    NSDictionary *d = cell ? objc_getAssociatedObject(cell, &kSegmentItems) : nil;
    if (!d) return self;
    NSArray *items = d[@"items"];
    self.segmentCount = (NSInteger)items.count;
    self.trackingMode = (NSSegmentSwitchTracking)[d[@"tracking"] integerValue];
    self.segmentStyle = (NSSegmentStyle)[d[@"style"] integerValue];
    self.segmentDistribution = (NSSegmentDistribution)[d[@"distribution"] integerValue];
    for (NSUInteger i = 0; i < items.count; i++) {
        NSSegmentItem *it = items[i];
        if (![it isKindOfClass:[NSSegmentItem class]]) continue;
        NSInteger n = (NSInteger)i;
        if (it->label) [self setLabel:it->label forSegment:n];
        if (it->image) [self setImage:it->image forSegment:n];
        if (it->toolTip) [self setToolTip:it->toolTip forSegment:n];
        if (it->menu) [self setMenu:it->menu forSegment:n];
        [self setWidth:it->width forSegment:n];
        [self setTag:it->tag forSegment:n];
        [self setEnabled:!it->disabled forSegment:n];
        if (it->selected) [self setSelected:YES forSegment:n];
    }
    NSInteger selected = [d[@"selected"] integerValue];
    if (selected >= 0 && selected < (NSInteger)items.count) self.selectedSegment = selected;
    return self;
}
@end

@implementation NSProgressIndicator (BittenNibCoding)
- (instancetype)initWithCoder:(NSCoder *)c {
    if (!(self = [super initWithCoder:c])) return nil;
    int f = [c decodeIntForKey:@"NSpiFlags"];
    self.indeterminate = (f & 0x2) != 0;
    self.style = (f & 0x1000) ? NSProgressIndicatorStyleSpinning : NSProgressIndicatorStyleBar;
    self.displayedWhenStopped = !(f & 0x2000);
    self.controlSize = (f & 0x100) ? NSControlSizeSmall : NSControlSizeRegular;
    if (has(c, @"NSMinValue")) self.minValue = [c decodeDoubleForKey:@"NSMinValue"];
    if (has(c, @"NSMaxValue")) self.maxValue = [c decodeDoubleForKey:@"NSMaxValue"];
    return self;
}
@end

@implementation NSColorWell (BittenNibCoding)
- (instancetype)initWithCoder:(NSCoder *)c {
    if (!(self = [super initWithCoder:c])) return nil;
    NSColor *color = decode(c, @"NSColor", [NSColor class]);
    if (color) self.color = color;
    return self;
}
@end

/* ---- containers ---- */

@implementation NSBox (BittenNibCoding)
- (instancetype)initWithCoder:(NSCoder *)c {
    if (!(self = [super initWithCoder:c])) return nil;
    self.borderType = [c decodeIntegerForKey:@"NSBorderType"];
    self.boxType = [c decodeIntegerForKey:@"NSBoxType"];
    self.titlePosition = [c decodeIntegerForKey:@"NSTitlePosition"];
    self.transparent = [c decodeBoolForKey:@"NSTransparent"];
    NSString *s = decode(c, @"NSOffsets", [NSString class]);
    if (s) self.contentViewMargins = NSSizeFromString(s);
    NSCell *title = decode(c, @"NSTitleCell", [NSCell class]);
    self.title = title.stringValue ?: @"";
    NSColor *border = decode(c, @"NSBorderColor2", [NSColor class]), *fill = decode(c, @"NSFillColor2", [NSColor class]);
    if (border) self.borderColor = border;
    if (fill) self.fillColor = fill;
    if (has(c, @"NSCornerRadius2")) self.cornerRadius = [c decodeDoubleForKey:@"NSCornerRadius2"];
    if (has(c, @"NSBorderWidth2")) self.borderWidth = [c decodeDoubleForKey:@"NSBorderWidth2"];
    NSView *content = decode(c, @"NSContentView", [NSView class]);
    if (content) {
        NSRect frame = content.frame;
        self.contentView = content;
        content.frame = frame;
    }
    return self;
}
@end

@implementation NSTabViewItem (BittenNibCoding)
- (instancetype)initWithCoder:(NSCoder *)c {
    if (!(self = [self initWithIdentifier:[c decodeObjectForKey:@"NSIdentifier"]])) return nil;
    self.label = decode(c, @"NSLabel", [NSString class]) ?: @"";
    NSView *v = decode(c, @"NSView", [NSView class]);
    if (v) self.view = v;
    NSImage *image = decode(c, @"NSTabViewItemImage", [NSImage class]);
    if (image) self.image = image;
    return self;
}
@end
@implementation NSTabView (BittenNibCoding)
- (instancetype)initWithCoder:(NSCoder *)c {
    if (!(self = [super initWithCoder:c])) return nil;
    NSFont *font = decode(c, @"NSFont", [NSFont class]);
    if (font) self.font = font;
    self.allowsTruncatedLabels = [c decodeBoolForKey:@"NSAllowTruncatedLabels"];
    self.drawsBackground = [c decodeBoolForKey:@"NSDrawsBackground"];
    self.tabViewType = ([c decodeIntForKey:@"NSTvFlags"] & 0x7);
    /* the selected item's view is a subview of the nib's too: selecting
     * the item puts it back */
    for (NSView *v in [self.subviews copy]) [v removeFromSuperview];
    for (id item in decode(c, @"NSTabViewItems", [NSArray class]))
        if ([item isKindOfClass:[NSTabViewItem class]]) [self addTabViewItem:item];
    id selected = [c decodeObjectForKey:@"NSSelectedTabViewItem"];
    if ([selected isKindOfClass:[NSTabViewItem class]]) [self selectTabViewItem:selected];
    return self;
}
@end

@interface NSStackViewContainer : NSObject {
  @public
    NSArray *views;
}
@end
@implementation NSStackViewContainer
- (instancetype)initWithCoder:(NSCoder *)c {
    if ((self = [super init]))
        views = decode(c, @"NSStackViewContainerNonDroppedViews", [NSArray class]) ?: decode(c, @"NSSubviews", [NSArray class]);
    return self;
}
@end
@implementation NSStackView (BittenNibCoding)
- (instancetype)initWithCoder:(NSCoder *)c {
    if (!(self = [super initWithCoder:c])) return nil;
    self.orientation = (NSUserInterfaceLayoutOrientation)[c decodeIntegerForKey:@"NSStackViewOrientation"];
    if (has(c, @"NSStackViewAlignment")) self.alignment = (NSLayoutAttribute)[c decodeIntegerForKey:@"NSStackViewAlignment"];
    if (has(c, @"NSStackViewSpacing")) self.spacing = [c decodeDoubleForKey:@"NSStackViewSpacing"];
    if (has(c, @"NSStackViewdistribution"))
        self.distribution = (NSStackViewDistribution)[c decodeIntegerForKey:@"NSStackViewdistribution"];
    self.edgeInsets = NSEdgeInsetsMake([c decodeDoubleForKey:@"NSStackViewEdgeInsets.top"],
                                       [c decodeDoubleForKey:@"NSStackViewEdgeInsets.left"],
                                       [c decodeDoubleForKey:@"NSStackViewEdgeInsets.bottom"],
                                       [c decodeDoubleForKey:@"NSStackViewEdgeInsets.right"]);
    self.detachesHiddenViews = [c decodeBoolForKey:@"NSStackViewDetachesHiddenViews"];
    if (has(c, @"NSStackViewHorizontalHugging"))
        [self setHuggingPriority:(NSLayoutPriority)round([c decodeDoubleForKey:@"NSStackViewHorizontalHugging"])
                  forOrientation:NSLayoutConstraintOrientationHorizontal];
    if (has(c, @"NSStackViewVerticalHugging"))
        [self setHuggingPriority:(NSLayoutPriority)round([c decodeDoubleForKey:@"NSStackViewVerticalHugging"])
                  forOrientation:NSLayoutConstraintOrientationVertical];
    NSArray *keys = @[ @"NSStackViewBeginningContainer", @"NSStackViewMiddleContainer", @"NSStackViewEndContainer" ];
    BOOL any = NO;
    for (NSUInteger g = 0; g < keys.count; g++) {
        NSStackViewContainer *box = decode(c, keys[g], [NSStackViewContainer class]);
        for (id v in box ? box->views : nil) {
            if (![v isKindOfClass:[NSView class]]) continue;
            any = YES;
            [self addView:v inGravity:(NSStackViewGravity)(NSStackViewGravityLeading + (NSInteger)g)];
        }
    }
    if (!any)
        for (id v in decode(c, @"NSSubviews", [NSArray class]))
            if ([v isKindOfClass:[NSView class]]) [self addArrangedSubview:v];
    return self;
}
@end

@implementation NSSplitView (BittenNibCoding)
- (instancetype)initWithCoder:(NSCoder *)c {
    if (!(self = [super initWithCoder:c])) return nil;
    self.vertical = [c decodeBoolForKey:@"NSIsVertical"];
    if (has(c, @"NSDividerStyle")) self.dividerStyle = [c decodeIntegerForKey:@"NSDividerStyle"];
    NSString *name = decode(c, @"NSAutosaveName", [NSString class]);
    if (name.length) self.autosaveName = name;
    return self;
}
@end

@implementation NSVisualEffectView (BittenNibCoding)
- (instancetype)initWithCoder:(NSCoder *)c {
    if (!(self = [super initWithCoder:c])) return nil;
    if (has(c, @"NSVisualEffectViewMaterial"))
        self.material = (NSVisualEffectMaterial)[c decodeIntegerForKey:@"NSVisualEffectViewMaterial"];
    if (has(c, @"NSVisualEffectViewBlendingMode"))
        self.blendingMode = (NSVisualEffectBlendingMode)[c decodeIntegerForKey:@"NSVisualEffectViewBlendingMode"];
    if (has(c, @"NSVisualEffectViewState"))
        self.state = (NSVisualEffectState)[c decodeIntegerForKey:@"NSVisualEffectViewState"];
    return self;
}
@end

/* ---- tables ---- */

@interface NSTableView (BittenSetUp)
- (void)_bn_setUp;
@end

@implementation NSTableColumn (BittenNibCoding)
- (instancetype)initWithCoder:(NSCoder *)c {
    if (!(self = [self initWithIdentifier:decode(c, @"NSIdentifier", [NSString class]) ?: @""])) return nil;
    if (has(c, @"NSMinWidth")) self.minWidth = [c decodeDoubleForKey:@"NSMinWidth"];
    if (has(c, @"NSMaxWidth")) self.maxWidth = [c decodeDoubleForKey:@"NSMaxWidth"];
    self.width = [c decodeDoubleForKey:@"NSWidth"];
    self.resizingMask = (NSUInteger)[c decodeIntegerForKey:@"NSResizingMask"];
    self.editable = [c decodeBoolForKey:@"NSIsEditable"];
    self.hidden = [c decodeBoolForKey:@"NSHidden"];
    NSCell *header = decode(c, @"NSHeaderCell", [NSCell class]), *data = decode(c, @"NSDataCell", [NSCell class]);
    if (header) {
        self.title = header.stringValue ?: @"";
        self.headerCell = (id)header;
    }
    if (data) self.dataCell = (id)data;
    id sort = [c decodeObjectForKey:@"NSSortDescriptorPrototype"];
    if (sort) self.sortDescriptorPrototype = sort;
    return self;
}
@end
@implementation NSTableView (BittenNibCoding)
- (instancetype)initWithCoder:(NSCoder *)c {
    if (!(self = [super initWithCoder:c])) return nil;
    [self _bn_setUp];
    if (has(c, @"NSRowHeight")) self.rowHeight = [c decodeDoubleForKey:@"NSRowHeight"];
    if (has(c, @"NSIntercellSpacingWidth"))
        self.intercellSpacing = NSMakeSize([c decodeDoubleForKey:@"NSIntercellSpacingWidth"],
                                           [c decodeDoubleForKey:@"NSIntercellSpacingHeight"]);
    NSColor *background = decode(c, @"NSBackgroundColor", [NSColor class]), *grid = decode(c, @"NSGridColor", [NSColor class]);
    if (background) self.backgroundColor = background;
    if (grid) self.gridColor = grid;
    uint32_t f = (uint32_t)[c decodeIntForKey:@"NSTvFlags"];
    self.allowsColumnReordering = (f & 0x80000000u) != 0;
    self.allowsColumnResizing = (f & 0x40000000u) != 0;
    self.allowsEmptySelection = (f & 0x10000000u) != 0;
    self.allowsMultipleSelection = (f & 0x08000000u) != 0;
    self.allowsColumnSelection = (f & 0x04000000u) != 0;
    self.usesAlternatingRowBackgroundColors = (f & 0x00800000u) != 0;
    if (has(c, @"NSGridStyleMask")) self.gridStyleMask = (NSUInteger)[c decodeIntegerForKey:@"NSGridStyleMask"];
    if (has(c, @"NSTableViewSelectionHighlightStyle"))
        self.selectionHighlightStyle = [c decodeIntegerForKey:@"NSTableViewSelectionHighlightStyle"];
    if (has(c, @"NSColumnAutoresizingStyle"))
        self.columnAutoresizingStyle = [c decodeIntegerForKey:@"NSColumnAutoresizingStyle"];
    if (has(c, @"NSTableViewStyle")) self.style = [c decodeIntegerForKey:@"NSTableViewStyle"];
    if (has(c, @"NSTableViewRowSizeStyle")) self.rowSizeStyle = [c decodeIntegerForKey:@"NSTableViewRowSizeStyle"];
    self.allowsTypeSelect = [c decodeBoolForKey:@"NSAllowsTypeSelect"];
    for (id column in decode(c, @"NSTableColumns", [NSArray class]))
        if ([column isKindOfClass:[NSTableColumn class]]) [self addTableColumn:column];
    self.headerView = decode(c, @"NSHeaderView", [NSTableHeaderView class]);
    NSView *corner = decode(c, @"NSCornerView", [NSView class]);
    if (corner) self.cornerView = corner;
    NSDictionary *views = decode(c, @"NSTableViewArchivedReusableViewsKey", [NSDictionary class]);
    for (id key in views) [self registerNib:views[key] forIdentifier:key];
    NSString *name = decode(c, @"NSAutosaveName", [NSString class]);
    if (name.length) self.autosaveName = name;
    id source = [c decodeObjectForKey:@"NSDataSource"], delegate = [c decodeObjectForKey:@"NSDelegate"];
    if (source) self.dataSource = source;
    if (delegate) self.delegate = delegate;
    return self;
}
@end
@implementation NSOutlineView (BittenNibCoding)
- (instancetype)initWithCoder:(NSCoder *)c {
    if (!(self = [super initWithCoder:c])) return nil;
    if (has(c, @"NSOutlineViewIndentationPerLevelKey"))
        self.indentationPerLevel = [c decodeDoubleForKey:@"NSOutlineViewIndentationPerLevelKey"];
    id column = [c decodeObjectForKey:@"NSOutlineViewOutlineTableColumnKey"];
    if (column) self.outlineTableColumn = column;
    return self;
}
@end

/* ---- text ---- */

/* The parts of a text view in a nib: a chain from its container to the
 * storage with the text, and flags shared between views. */
@interface BNNibTextPart : NSObject {
  @public
    id next;
    int flags;
    NSColor *background;
}
@end
@implementation BNNibTextPart
- (instancetype)initWithCoder:(NSCoder *)c {
    if (!(self = [super init])) return nil;
    next = [c decodeObjectForKey:@"NSLayoutManager"] ?: [c decodeObjectForKey:@"NSTextStorage"] ?: [c decodeObjectForKey:@"NSString"];
    flags = [c decodeIntForKey:@"NSFlags"];
    background = decode(c, @"NSBackgroundColor", [NSColor class]);
    return self;
}
@end
@interface NSTextViewSharedData : BNNibTextPart
@end
@implementation NSTextViewSharedData
@end

@implementation NSTextView (BittenNibCoding)
- (instancetype)initWithCoder:(NSCoder *)c {
    if (!(self = [super initWithCoder:c])) return nil;
    NSTextViewSharedData *shared = decode(c, @"NSSharedData", [NSTextViewSharedData class]);
    if (shared) {
        self.editable = (shared->flags & 0x1) != 0;
        self.selectable = (shared->flags & 0x2) != 0;
        self.richText = (shared->flags & 0x4) != 0;
        self.fieldEditor = (shared->flags & 0x10) != 0;
        self.drawsBackground = (shared->flags & 0x800) != 0;
        if (shared->background) self.backgroundColor = shared->background;
    }
    NSColor *color = decode(c, @"NSTextViewTextColor", [NSColor class]);
    if (color) self.textColor = color;
    id delegate = [c decodeObjectForKey:@"NSDelegate"];
    if (delegate) self.delegate = delegate;
    return self;
}
@end

@implementation NSViewController (BittenNibCoding)
- (instancetype)initWithCoder:(NSCoder *)c {
    NSString *name = decode(c, @"NSNibName", [NSString class]);
    NSBundle *bundle = [c isKindOfClass:[BNNibCoder class]] ? ((BNNibCoder *)c).bundle : nil;
    init_nib_fn f = (init_nib_fn)framework_imp(object_getClass(self), @selector(initWithNibName:bundle:));
    self = f(self, @selector(initWithNibName:bundle:), name, bundle);
    NSString *title = decode(c, @"NSTitle", [NSString class]);
    if (title) self.title = title;
    return self;
}
@end
