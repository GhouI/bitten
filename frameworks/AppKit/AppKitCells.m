/* Cells. Controls here draw themselves rather than through cells, but
 * programs still reach for a control's cell (or subclass one, through
 * +cellClass) to set alignment, wrapping, fonts and the like, and some draw
 * with a cell directly. A cell holds that state and draws its title and
 * image in a frame. */
#import <AppKit/AppKit.h>
#import <AppKit/AppKitCells.h>
#include <math.h>
#include <objc/message.h>
#include <objc/runtime.h>
#import "AppKitFieldEditor.h"
#import "AppKitNibCoder.h"
#import "AppKitThemedCell.h"
#import "AppKitAssociated.h"

static BOOL bn_cell_can_encode(id obj) {
    if (!obj) return NO;
    return [obj isKindOfClass:[NSString class]] || [obj isKindOfClass:[NSNumber class]] ||
           [obj isKindOfClass:[NSData class]] || [obj isKindOfClass:[NSArray class]] ||
           [obj isKindOfClass:[NSDictionary class]] || [obj isKindOfClass:[NSSet class]] ||
           [obj isKindOfClass:[NSDate class]] || [obj isKindOfClass:[NSURL class]] ||
           [obj respondsToSelector:@selector(encodeWithCoder:)];
}

NSAttributedString *bn_dressed(NSAttributedString *own, NSDictionary *otherwise) {
    NSMutableAttributedString *text = [[NSMutableAttributedString alloc] initWithString:own.string attributes:otherwise];
    [own enumerateAttributesInRange:NSMakeRange(0, own.length) options:0 usingBlock:^(NSDictionary *a, NSRange range, BOOL *stop) {
        [text addAttributes:a range:range];
    }];
    return text;
}
BOOL bn_is_text_color(NSColor *c) {
    return [c isEqual:[NSColor labelColor]] || [c isEqual:[NSColor secondaryLabelColor]] || [c isEqual:[NSColor textColor]] ||
           [c isEqual:[NSColor controlTextColor]] || [c isEqual:[NSColor blackColor]];
}

@implementation NSCell {
    id _objectValue;
    BOOL _bordered, _bezeled;
    BOOL _hasLayoutDirection;
    NSUserInterfaceLayoutDirection _layoutDirection;
}
@synthesize type = _type, image = _image, font = _font, alignment = _alignment, lineBreakMode = _lineBreakMode,
            wraps = _wraps, scrollable = _scrollable, usesSingleLineMode = _usesSingleLineMode,
            truncatesLastVisibleLine = _truncatesLastVisibleLine, enabled = _enabled, editable = _editable,
            selectable = _selectable, highlighted = _highlighted,
            state = _state, tag = _tag, target = _target, action = _action, representedObject = _representedObject,
            controlSize = _controlSize, focusRingType = _focusRingType, controlView = _controlView;

- (instancetype)init {
    if ((self = [super init])) {
        _enabled = YES;
        _alignment = NSTextAlignmentNatural;
        _lineBreakMode = NSLineBreakByWordWrapping;
        _objectValue = @"";
    }
    return self;
}
- (instancetype)initTextCell:(NSString *)string {
    if ((self = [self init])) {
        _type = NSTextCellType;
        _objectValue = [string copy] ?: @"";
    }
    return self;
}
- (instancetype)initImageCell:(NSImage *)image {
    if ((self = [self init])) {
        _type = NSImageCellType;
        _image = image;
        _objectValue = nil;
    }
    return self;
}
- (id)copyWithZone:(NSZone *)zone {
    NSCell *c = [[[self class] allocWithZone:zone] init];
    c->_type = _type;
    c->_objectValue = [_objectValue respondsToSelector:@selector(copyWithZone:)] ? [_objectValue copy] : _objectValue;
    c->_image = _image;
    c->_font = _font;
    c->_alignment = _alignment;
    c->_hasLayoutDirection = _hasLayoutDirection;
    c->_layoutDirection = _layoutDirection;
    c->_lineBreakMode = _lineBreakMode;
    c->_wraps = _wraps;
    c->_scrollable = _scrollable;
    c->_usesSingleLineMode = _usesSingleLineMode;
    c->_truncatesLastVisibleLine = _truncatesLastVisibleLine;
    c->_enabled = _enabled;
    c->_editable = _editable;
    c->_selectable = _selectable;
    c->_bordered = _bordered;
    c->_bezeled = _bezeled;
    c->_highlighted = _highlighted;
    c->_state = _state;
    c->_tag = _tag;
    c->_target = _target;
    c->_action = _action;
    c->_representedObject = _representedObject;
    c->_controlSize = _controlSize;
    c->_focusRingType = _focusRingType;
    return c;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    if (!coder.allowsKeyedCoding) return;
    if (bn_cell_can_encode(_objectValue)) [coder encodeObject:_objectValue forKey:@"NSContents"];
    [coder encodeInteger:(NSInteger)_type forKey:@"NSCellType"];
    if (bn_cell_can_encode(_font)) [coder encodeObject:_font forKey:@"NSFont"];
    [coder encodeInteger:(NSInteger)_alignment forKey:@"NSAlignment"];
    [coder encodeInteger:(NSInteger)_lineBreakMode forKey:@"NSLineBreakMode"];
    [coder encodeBool:_wraps forKey:@"NSWraps"];
    [coder encodeBool:_scrollable forKey:@"NSScrollable"];
    [coder encodeBool:_usesSingleLineMode forKey:@"NSUsesSingleLineMode"];
    [coder encodeBool:_truncatesLastVisibleLine forKey:@"NSTruncatesLastVisibleLine"];
    [coder encodeBool:_enabled forKey:@"NSEnabled"];
    [coder encodeBool:_editable forKey:@"NSEditable"];
    [coder encodeBool:_selectable forKey:@"NSSelectable"];
    [coder encodeBool:_bordered forKey:@"NSBordered"];
    [coder encodeBool:_bezeled forKey:@"NSBezeled"];
    [coder encodeBool:_highlighted forKey:@"NSHighlighted"];
    [coder encodeInteger:_state forKey:@"NSState"];
    [coder encodeInteger:_tag forKey:@"NSTag"];
    [coder encodeInteger:(NSInteger)_controlSize forKey:@"NSControlSize"];
    [coder encodeInteger:(NSInteger)_focusRingType forKey:@"NSFocusRingType"];
    if (_hasLayoutDirection)
        [coder encodeInteger:(NSInteger)_layoutDirection forKey:@"NSUserInterfaceLayoutDirection"];
}

- (instancetype)initWithCoder:(NSCoder *)coder {
    if (!(self = bn_framework_init(self))) return nil;
    if (!coder.allowsKeyedCoding) return self;
    if ([coder containsValueForKey:@"NSContents"]) _objectValue = [coder decodeObjectForKey:@"NSContents"];
    if ([coder containsValueForKey:@"NSCellFlags"]) [self _bn_takeNibFlags:coder];
    if ([coder containsValueForKey:@"NSCellType"]) _type = (NSCellType)[coder decodeIntegerForKey:@"NSCellType"];
    if ([coder containsValueForKey:@"NSFont"]) _font = [coder decodeObjectForKey:@"NSFont"];
    if ([coder containsValueForKey:@"NSAlignment"]) _alignment = (NSTextAlignment)[coder decodeIntegerForKey:@"NSAlignment"];
    if ([coder containsValueForKey:@"NSLineBreakMode"]) _lineBreakMode = (NSLineBreakMode)[coder decodeIntegerForKey:@"NSLineBreakMode"];
    if ([coder containsValueForKey:@"NSWraps"]) _wraps = [coder decodeBoolForKey:@"NSWraps"];
    if ([coder containsValueForKey:@"NSScrollable"]) _scrollable = [coder decodeBoolForKey:@"NSScrollable"];
    if ([coder containsValueForKey:@"NSUsesSingleLineMode"]) _usesSingleLineMode = [coder decodeBoolForKey:@"NSUsesSingleLineMode"];
    if ([coder containsValueForKey:@"NSTruncatesLastVisibleLine"]) _truncatesLastVisibleLine = [coder decodeBoolForKey:@"NSTruncatesLastVisibleLine"];
    if ([coder containsValueForKey:@"NSEnabled"]) _enabled = [coder decodeBoolForKey:@"NSEnabled"];
    if ([coder containsValueForKey:@"NSEditable"]) _editable = [coder decodeBoolForKey:@"NSEditable"];
    if ([coder containsValueForKey:@"NSSelectable"]) _selectable = [coder decodeBoolForKey:@"NSSelectable"];
    if ([coder containsValueForKey:@"NSBordered"]) _bordered = [coder decodeBoolForKey:@"NSBordered"];
    if ([coder containsValueForKey:@"NSBezeled"]) _bezeled = [coder decodeBoolForKey:@"NSBezeled"];
    if ([coder containsValueForKey:@"NSHighlighted"]) _highlighted = [coder decodeBoolForKey:@"NSHighlighted"];
    if ([coder containsValueForKey:@"NSState"]) _state = (NSControlStateValue)[coder decodeIntegerForKey:@"NSState"];
    if ([coder containsValueForKey:@"NSTag"]) _tag = [coder decodeIntegerForKey:@"NSTag"];
    if ([coder containsValueForKey:@"NSControlSize"]) _controlSize = (NSControlSize)[coder decodeIntegerForKey:@"NSControlSize"];
    if ([coder containsValueForKey:@"NSFocusRingType"]) _focusRingType = (NSFocusRingType)[coder decodeIntegerForKey:@"NSFocusRingType"];
    if ([coder containsValueForKey:@"NSUserInterfaceLayoutDirection"]) {
        _layoutDirection = (NSUserInterfaceLayoutDirection)[coder decodeIntegerForKey:@"NSUserInterfaceLayoutDirection"];
        _hasLayoutDirection = YES;
    }
    return self;
}

/* The two words of flags in a nib. */
- (void)_bn_takeNibFlags:(NSCoder *)coder {
    uint32_t f = (uint32_t)[coder decodeIntForKey:@"NSCellFlags"], f2 = (uint32_t)[coder decodeIntForKey:@"NSCellFlags2"];
    _focusRingType = (NSFocusRingType)(f & 0x3);
    _wraps = !(f & 0x40);
    _scrollable = (f & 0x100000) != 0;
    _selectable = (f & 0x200000) != 0;
    _bezeled = (f & 0x400000) != 0;
    _bordered = (f & 0x800000) != 0;
    _type = (NSCellType)((f >> 26) & 0x3);
    _editable = (f & 0x10000000) != 0;
    _enabled = !(f & 0x20000000);
    _highlighted = (f & 0x40000000) != 0;
    _state = (f & 0x80000000) ? NSControlStateValueOn : NSControlStateValueOff;
    _lineBreakMode = (NSLineBreakMode)((f2 >> 9) & 0x7);
    if (!_wraps && _lineBreakMode < NSLineBreakByClipping) _lineBreakMode = NSLineBreakByClipping;
    _controlSize = (NSControlSize)((f2 >> 17) & 0x7);
    _alignment = (NSTextAlignment)((f2 >> 26) & 0x7);
    self.sendsActionOnEndEditing = (f2 & 0x400000) != 0;
    id support = [coder decodeObjectForKey:@"NSSupport"];
    if ([support isKindOfClass:[NSFont class]]) _font = support;
    if ([_objectValue isKindOfClass:[NSImage class]]) _image = _objectValue;
    _representedObject = [coder decodeObjectForKey:@"NSRepresentedObject"];
    id action = [coder decodeObjectForKey:@"NSAction"];
    if ([action isKindOfClass:[NSString class]]) {
        _action = NSSelectorFromString(action);
        _target = [coder decodeObjectForKey:@"NSTarget"];
    }
    objc_setAssociatedObject(self, @selector(formatter), [coder decodeObjectForKey:@"NSFormatter"],
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (BOOL)sendsActionOnEndEditing { return [objc_getAssociatedObject(self, @selector(sendsActionOnEndEditing)) boolValue]; }
- (void)setSendsActionOnEndEditing:(BOOL)b {
    objc_setAssociatedObject(self, @selector(sendsActionOnEndEditing), @(b), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if ([(id)_controlView isKindOfClass:[NSTextField class]]) [(NSTextField *)_controlView _bn_setSendsActionOnEndEditing:b];
}
- (id)formatter { return objc_getAssociatedObject(self, @selector(formatter)); }
- (void)setFormatter:(id)f { objc_setAssociatedObject(self, @selector(formatter), f, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }

- (BOOL)isBordered { return _bordered; }
- (void)setBordered:(BOOL)flag {
    _bordered = flag;
    if (flag) _bezeled = NO;
    [_controlView setNeedsDisplay:YES];
}
- (BOOL)isBezeled { return _bezeled; }
- (void)setBezeled:(BOOL)flag {
    _bezeled = flag;
    if (flag) _bordered = NO;
    [_controlView setNeedsDisplay:YES];
}

- (NSUserInterfaceLayoutDirection)userInterfaceLayoutDirection {
    return _hasLayoutDirection ? _layoutDirection : [NSApp userInterfaceLayoutDirection];
}
- (void)setUserInterfaceLayoutDirection:(NSUserInterfaceLayoutDirection)direction {
    if (_hasLayoutDirection && _layoutDirection == direction) return;
    _layoutDirection = direction;
    _hasLayoutDirection = YES;
    [_controlView setNeedsDisplay:YES];
}

- (id)objectValue { return _objectValue; }
- (void)setObjectValue:(id)v {
    _objectValue = [v respondsToSelector:@selector(copyWithZone:)] ? [v copy] : v;
    [_controlView setNeedsDisplay:YES];
}
- (NSString *)stringValue {
    id v = _objectValue;
    if ([v isKindOfClass:[NSString class]]) return v;
    if ([v isKindOfClass:[NSAttributedString class]]) return [v string];
    NSString *formatted = v && self.formatter ? [(id)self.formatter stringForObjectValue:v] : nil;
    return formatted ?: ([v description] ?: @"");
}
- (void)setStringValue:(NSString *)s { self.objectValue = s ?: @""; }
- (NSAttributedString *)attributedStringValue {
    id v = _objectValue;
    if ([v isKindOfClass:[NSAttributedString class]]) return v;
    NSMutableDictionary *attrs = [NSMutableDictionary dictionary];
    if (_font) attrs[NSFontAttributeName] = _font;
    return [[NSAttributedString alloc] initWithString:self.stringValue attributes:attrs];
}
- (void)setAttributedStringValue:(NSAttributedString *)s { self.objectValue = s; }
- (NSString *)title { return self.stringValue; }
- (void)setTitle:(NSString *)t { self.stringValue = t; }
- (double)doubleValue { return [self.stringValue doubleValue]; }
- (void)setDoubleValue:(double)v { self.objectValue = @(v); }
- (NSInteger)integerValue { return [self.stringValue integerValue]; }
- (void)setIntegerValue:(NSInteger)v { self.objectValue = @(v); }
- (int)intValue { return [self.stringValue intValue]; }
- (void)setIntValue:(int)v { self.objectValue = @(v); }
- (float)floatValue { return [self.stringValue floatValue]; }
- (void)setFloatValue:(float)v { self.objectValue = @(v); }

- (NSFont *)_bn_font { return self.font ?: [NSFont systemFontOfSize:[NSFont systemFontSize]]; }
- (BOOL)_bn_dimsText { return !self.isEnabled; }
- (NSDictionary *)_bn_textAttributes {
    NSMutableParagraphStyle *p = [NSMutableParagraphStyle new];
    p.alignment = _alignment;
    p.lineBreakMode = _lineBreakMode;
    NSColor *color = self._bn_dimsText ? [NSColor disabledControlTextColor] : [NSColor labelColor];
    if ([self respondsToSelector:@selector(textColor)]) {
        NSColor *c = ((NSColor * (*)(id, SEL))objc_msgSend)(self, @selector(textColor));
        if (c && (self.isEnabled || !bn_is_text_color(c))) color = c;
    }
    if (self.backgroundStyle == 1 && bn_is_text_color(color)) color = [NSColor alternateSelectedControlTextColor];
    return @{NSFontAttributeName : [self _bn_font], NSParagraphStyleAttributeName : p,
             NSForegroundColorAttributeName : color};
}
/* Attributed text with the cell's font and colour where it brings none. */
- (NSAttributedString *)_bn_dressed:(NSAttributedString *)own {
    return bn_dressed(own, [self _bn_textAttributes]);
}
- (NSAttributedString *)_bn_displayString {
    id v = _objectValue;
    if ([v isKindOfClass:[NSAttributedString class]]) return [self _bn_dressed:v];
    return [[NSAttributedString alloc] initWithString:self.stringValue attributes:[self _bn_textAttributes]];
}

- (NSSize)cellSize { return [self cellSizeForBounds:NSMakeRect(0, 0, 1e7, 1e7)]; }
- (NSSize)cellSizeForBounds:(NSRect)bounds {
    NSSize s = NSZeroSize;
    if (_type == NSImageCellType || (_image && !self.stringValue.length)) {
        s = _image ? _image.size : NSZeroSize;
    } else {
        s = [[self _bn_displayString] size];
        if (_image) {
            s.width += _image.size.width + 4;
            s.height = MAX(s.height, _image.size.height);
        }
    }
    if (_bordered || _bezeled) {
        s.width += 6;
        s.height += 4;
    }
    s.width = ceil(MIN(s.width, bounds.size.width));
    s.height = ceil(MIN(s.height, bounds.size.height));
    return s;
}
- (NSRect)drawingRectForBounds:(NSRect)rect {
    return (_bordered || _bezeled) ? NSInsetRect(rect, 3, 2) : rect;
}
- (NSRect)titleRectForBounds:(NSRect)rect { return [self drawingRectForBounds:rect]; }
- (NSRect)imageRectForBounds:(NSRect)rect {
    NSRect r = [self drawingRectForBounds:rect];
    if (!_image) return NSMakeRect(NSMidX(r), NSMidY(r), 0, 0);
    NSSize s = _image.size;
    CGFloat k = MIN(1, MIN(r.size.width / MAX(s.width, 1), r.size.height / MAX(s.height, 1)));
    s = NSMakeSize(s.width * k, s.height * k);
    return NSMakeRect(NSMidX(r) - s.width / 2, NSMidY(r) - s.height / 2, s.width, s.height);
}
- (void)drawWithFrame:(NSRect)cellFrame inView:(NSView *)controlView {
    [self drawInteriorWithFrame:cellFrame inView:controlView];
    if (!_bordered && !_bezeled) return;
    /* over the interior, which may fill the whole frame */
    [[NSColor colorWithWhite:0 alpha:0.2] setStroke];
    NSBezierPath *p = [NSBezierPath bezierPathWithRect:NSInsetRect(cellFrame, 0.5, 0.5)];
    p.lineWidth = 1;
    [p stroke];
}
- (void)drawInteriorWithFrame:(NSRect)cellFrame inView:(NSView *)controlView {
    if (_image && (_type == NSImageCellType || !self.stringValue.length)) {
        [_image drawInRect:[self imageRectForBounds:cellFrame]];
        return;
    }
    NSRect r = [self titleRectForBounds:cellFrame];
    [[self _bn_displayString] drawInRect:r];
}
ASSOC_NUMBER(NSInteger, baseWritingDirection, setBaseWritingDirection, -1, integerValue)
ASSOC_NUMBER(BOOL, allowsMixedState, setAllowsMixedState, NO, boolValue)
- (NSInteger)nextState {
    if (self.state == NSControlStateValueOn) return NSControlStateValueOff;
    return self.state == NSControlStateValueOff && self.allowsMixedState ? NSControlStateValueMixed : NSControlStateValueOn;
}
- (void)setNextState { self.state = self.nextState; }
- (void)setNeedsDisplay { [_controlView setNeedsDisplay:YES]; }
- (NSInteger)backgroundStyle { return [objc_getAssociatedObject(self, @selector(backgroundStyle)) integerValue]; }
- (void)setBackgroundStyle:(NSInteger)s { objc_setAssociatedObject(self, @selector(backgroundStyle), @(s), OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
/* The cell's whole text always fits its tool tip's place: nothing expands. */
- (NSRect)expansionFrameWithFrame:(NSRect)frame inView:(NSView *)view { return NSZeroRect; }
- (void)drawWithExpansionFrame:(NSRect)frame inView:(NSView *)view { [self drawInteriorWithFrame:frame inView:view]; }
- (NSUInteger)hitTestForEvent:(NSEvent *)event inRect:(NSRect)frame ofView:(NSView *)view {
    NSPoint p = [view convertPoint:event.locationInWindow fromView:nil];
    return NSMouseInRect(p, frame, view.isFlipped) ? 1 /* content */ : 0;
}
- (BOOL)startTrackingAt:(NSPoint)start inView:(NSView *)view { return YES; }
- (BOOL)continueTracking:(NSPoint)last at:(NSPoint)at inView:(NSView *)view { return YES; }
- (void)stopTracking:(NSPoint)last at:(NSPoint)stop inView:(NSView *)view mouseIsUp:(BOOL)up {}
- (BOOL)showsFirstResponder { return [assoc(self, @selector(showsFirstResponder)) boolValue]; }
- (void)setShowsFirstResponder:(BOOL)b { set_assoc(self, @selector(showsFirstResponder), @(b)); }
- (void)performClick:(id)sender {
    id view = self.controlView;
    if (self.isEnabled && self.action) [NSApp sendAction:self.action to:self.target from:view ?: self];
}
@end

/* A control here draws from its own state, where in AppKit the state is its
 * cell's. A cell that is some control's (and not one shared by the rows of
 * a table, say) therefore passes what it is given to that control, and
 * answers with what the control has. */
@interface NSControl (BittenOwnCell)
- (id)_bn_existingCell;
@end
@interface NSTextField (BittenCellSize)
- (NSSize)_bn_sizeInWidth:(CGFloat)width;
- (NSEdgeInsets)_bn_insets;
@end
static id owner_of(NSCell *cell, Class kind) {
    NSView *v = cell.controlView;
    return [v isKindOfClass:kind] && [(NSControl *)v _bn_existingCell] == cell ? v : nil;
}
#define PASS(type, get, set, SETTER)                          \
    -(type)get {                                              \
        OWNER_CLASS *v = OWNER;                               \
        return v ? v.get : [super get];                       \
    }                                                         \
    -(void)SETTER : (type)value {                             \
        [super SETTER:value];                                 \
        OWNER_CLASS *v = OWNER;                               \
        if (v) [v SETTER:value];                              \
    }

@implementation NSActionCell
@end

static const char kCellKey; /* a control's cell */
/* (A pop-up button's state is kept by its cell already.) */
#define OWNER_CLASS NSButton
#define OWNER ((NSButton *)([self isKindOfClass:[NSPopUpButtonCell class]] ? nil : owner_of(self, [NSButton class])))
@implementation NSButtonCell {
    NSString *_keyEquivalent; /* these are used without a button */
    NSBezelStyle _bezelStyle;
    NSCellImagePosition _imagePosition;
}
#define PASS_BUTTON(type, get, SETTER, ivar)                  \
    -(type)get {                                              \
        NSButton *b = OWNER;                                  \
        return b ? b.get : ivar;                              \
    }                                                         \
    -(void)SETTER : (type)value {                             \
        ivar = value;                                         \
        OWNER.get = value;                                    \
    }
PASS_BUTTON(NSBezelStyle, bezelStyle, setBezelStyle, _bezelStyle)
PASS_BUTTON(NSCellImagePosition, imagePosition, setImagePosition, _imagePosition)
PASS(BOOL, isBordered, isBordered, setBordered)
PASS(BOOL, isEnabled, isEnabled, setEnabled)
PASS(BOOL, isHighlighted, isHighlighted, setHighlighted)
PASS(NSImage *, image, image, setImage)
PASS(NSControlStateValue, state, state, setState)
PASS(NSFont *, font, font, setFont)
PASS(NSControlSize, controlSize, controlSize, setControlSize)
- (id)objectValue {
    NSButton *b = OWNER;
    return b ? b.title : [super objectValue];
}
- (void)setObjectValue:(id)value {
    [super setObjectValue:value];
    NSButton *b = OWNER;
    if (!b) return;
    if ([value isKindOfClass:[NSAttributedString class]]) b.attributedTitle = value;
    else b.title = [super stringValue];
}
- (NSString *)stringValue {
    NSButton *b = OWNER;
    return b ? b.title : [super stringValue];
}
- (NSString *)keyEquivalent {
    NSButton *b = OWNER;
    return b ? b.keyEquivalent : _keyEquivalent;
}
- (void)setKeyEquivalent:(NSString *)key {
    _keyEquivalent = [key copy];
    OWNER.keyEquivalent = key;
}
- (NSAttributedString *)attributedTitle {
    NSButton *b = OWNER;
    return b ? b.attributedTitle : self.attributedStringValue;
}
- (void)setAttributedTitle:(NSAttributedString *)title { self.objectValue = title; }
- (NSSize)cellSizeForBounds:(NSRect)bounds {
    NSButton *b = owner_of(self, [NSButton class]);
    if (!b) return [super cellSizeForBounds:bounds];
    NSSize s = b.fittingSize;
    return NSMakeSize(ceil(MIN(s.width, bounds.size.width)), ceil(MIN(s.height, bounds.size.height)));
}
@synthesize alternateTitle = _alternateTitle,
            alternateImage = _alternateImage, backgroundColor = _backgroundColor,
            imageDimsWhenDisabled = _imageDimsWhenDisabled,
            showsBorderOnlyWhileMouseInside = _showsBorderOnlyWhileMouseInside,
            keyEquivalentModifierMask = _keyEquivalentModifierMask;
- (NSButtonType)_bn_buttonType {
    return (NSButtonType)[objc_getAssociatedObject(self, @selector(setButtonType:)) integerValue];
}
- (instancetype)init {
    if ((self = [super init])) {
        self.alignment = NSTextAlignmentCenter;
        self.lineBreakMode = NSLineBreakByTruncatingTail;
        self.bordered = YES;
        _bezelStyle = NSBezelStylePush;
        _imageDimsWhenDisabled = YES;
    }
    return self;
}
- (void)setButtonType:(NSButtonType)type {
    objc_setAssociatedObject(self, @selector(setButtonType:), @(type), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    _imageDimsWhenDisabled = type != NSButtonTypeSwitch && type != NSButtonTypeRadio;
    [self._bn_button setButtonType:type];
}
- (NSUInteger)highlightsBy {
    return [objc_getAssociatedObject(self, @selector(highlightsBy)) unsignedIntegerValue];
}
- (void)setHighlightsBy:(NSUInteger)mask {
    objc_setAssociatedObject(self, @selector(highlightsBy), @(mask), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (NSUInteger)showsStateBy {
    return [objc_getAssociatedObject(self, @selector(showsStateBy)) unsignedIntegerValue];
}
- (void)setShowsStateBy:(NSUInteger)mask {
    objc_setAssociatedObject(self, @selector(showsStateBy), @(mask), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (BOOL)isTransparent {
    return [objc_getAssociatedObject(self, @selector(isTransparent)) boolValue];
}
- (void)setTransparent:(BOOL)t {
    objc_setAssociatedObject(self, @selector(isTransparent), @(t), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (NSImageScaling)imageScaling {
    NSNumber *n = objc_getAssociatedObject(self, @selector(imageScaling));
    return n ? (NSImageScaling)n.integerValue : NSImageScaleProportionallyDown;
}
- (void)setImageScaling:(NSImageScaling)s {
    objc_setAssociatedObject(self, @selector(imageScaling), @(s), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (instancetype)initTextCell:(NSString *)string {
    if ((self = [super initTextCell:string])) {
        self.alignment = NSTextAlignmentCenter;
        self.bordered = YES;
        _bezelStyle = NSBezelStylePush;
        _imageDimsWhenDisabled = YES;
    }
    return self;
}
- (id)copyWithZone:(NSZone *)zone {
    NSButtonCell *c = [super copyWithZone:zone];
    c->_bezelStyle = _bezelStyle;
    c->_imagePosition = _imagePosition;
    c->_alternateTitle = [_alternateTitle copy];
    c->_alternateImage = _alternateImage;
    c->_backgroundColor = [_backgroundColor copy];
    c->_showsBorderOnlyWhileMouseInside = _showsBorderOnlyWhileMouseInside;
    NSButton *b = self._bn_button;
    [c setButtonType:b ? b._bn_buttonType : self._bn_buttonType];
    c->_imageDimsWhenDisabled = _imageDimsWhenDisabled;
    c.highlightsBy = self.highlightsBy;
    c.showsStateBy = self.showsStateBy;
    c.transparent = self.isTransparent;
    c.imageScaling = self.imageScaling;
    return c;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    if (!coder.allowsKeyedCoding) return;
    [coder encodeInteger:(NSInteger)_bezelStyle forKey:@"NSBezelStyle"];
    [coder encodeInteger:(NSInteger)_imagePosition forKey:@"NSImagePosition"];
    if (_alternateTitle) [coder encodeObject:_alternateTitle forKey:@"NSAlternateTitle"];
    [coder encodeBool:_imageDimsWhenDisabled forKey:@"NSImageDimsWhenDisabled"];
    [coder encodeBool:_showsBorderOnlyWhileMouseInside forKey:@"NSShowsBorderOnlyWhileMouseInside"];
    [coder encodeBool:self.isTransparent forKey:@"NSTransparent"];
    [coder encodeInteger:(NSInteger)self.highlightsBy forKey:@"NSHighlightsBy"];
    [coder encodeInteger:(NSInteger)self.showsStateBy forKey:@"NSShowsStateBy"];
    [coder encodeInteger:(NSInteger)self.imageScaling forKey:@"NSImageScaling"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if (!(self = [super initWithCoder:coder])) return nil;
    if (!coder.allowsKeyedCoding) return self;
    if ([coder containsValueForKey:@"NSBezelStyle"]) _bezelStyle = (NSBezelStyle)[coder decodeIntegerForKey:@"NSBezelStyle"];
    if ([coder containsValueForKey:@"NSImagePosition"]) _imagePosition = (NSCellImagePosition)[coder decodeIntegerForKey:@"NSImagePosition"];
    if ([coder containsValueForKey:@"NSAlternateTitle"]) _alternateTitle = [[coder decodeObjectForKey:@"NSAlternateTitle"] copy];
    if ([coder containsValueForKey:@"NSImageDimsWhenDisabled"]) _imageDimsWhenDisabled = [coder decodeBoolForKey:@"NSImageDimsWhenDisabled"];
    if ([coder containsValueForKey:@"NSShowsBorderOnlyWhileMouseInside"])
        _showsBorderOnlyWhileMouseInside = [coder decodeBoolForKey:@"NSShowsBorderOnlyWhileMouseInside"];
    if ([coder containsValueForKey:@"NSTransparent"]) self.transparent = [coder decodeBoolForKey:@"NSTransparent"];
    if ([coder containsValueForKey:@"NSHighlightsBy"]) self.highlightsBy = (NSUInteger)[coder decodeIntegerForKey:@"NSHighlightsBy"];
    if ([coder containsValueForKey:@"NSShowsStateBy"]) self.showsStateBy = (NSUInteger)[coder decodeIntegerForKey:@"NSShowsStateBy"];
    if ([coder containsValueForKey:@"NSImageScaling"]) self.imageScaling = (NSImageScaling)[coder decodeIntegerForKey:@"NSImageScaling"];
    if ([coder containsValueForKey:@"NSButtonFlags"]) [self _bn_takeNibButtonFlags:coder];
    return self;
}
- (void)_bn_takeNibButtonFlags:(NSCoder *)coder {
    uint32_t f = (uint32_t)[coder decodeIntForKey:@"NSButtonFlags"], f2 = (uint32_t)[coder decodeIntForKey:@"NSButtonFlags2"];
    NSInteger type = [coder containsValueForKey:@"NSAuxButtonType"] ? [coder decodeIntegerForKey:@"NSAuxButtonType"]
                                                                   : NSButtonTypeMomentaryPushIn;
    [self setButtonType:(NSButtonType)type];
    self.bordered = (f & 0x00800000) != 0;
    self.transparent = (f & 0x00008000) != 0;
    _imageDimsWhenDisabled = !(f & 0x00001000);
    if (f & 0x00400000) _imagePosition = (f & 0x00080000) ? NSImageOverlaps : NSImageOnly;
    else if (!(f & 0x00080000)) _imagePosition = NSNoImage;
    else if (f & 0x00200000) _imagePosition = (f & 0x00100000) ? NSImageLeft : NSImageRight;
    else _imagePosition = (f & 0x00100000) ? NSImageBelow : NSImageAbove;
    self.highlightsBy = ((f >> 31) & 1 ? 2 : 0) | ((f >> 27) & 1 ? 1 : 0) | ((f >> 26) & 1 ? 8 : 0) | ((f >> 25) & 1 ? 4 : 0);
    self.showsStateBy = ((f >> 30) & 1 ? 1 : 0) | ((f >> 29) & 1 ? 8 : 0) | ((f >> 28) & 1 ? 4 : 0);
    if (![coder containsValueForKey:@"NSBezelStyle"]) _bezelStyle = (NSBezelStyle)((f2 & 0x7) | ((f2 & 0x20) >> 2));
    _showsBorderOnlyWhileMouseInside = (f2 & 0x10) != 0;
    static const NSImageScaling scalings[4] = {NSImageScaleNone, NSImageScaleAxesIndependently, NSImageScaleProportionallyDown,
                                               NSImageScaleProportionallyUpOrDown};
    self.imageScaling = scalings[(f2 >> 6) & 0x3];
    _keyEquivalentModifierMask = f2 & 0xffffff00u & (NSEventModifierFlagShift | NSEventModifierFlagControl |
                                                     NSEventModifierFlagOption | NSEventModifierFlagCommand);
    id s = [coder decodeObjectForKey:@"NSKeyEquivalent"];
    if ([s isKindOfClass:[NSString class]]) _keyEquivalent = [s copy];
    s = [coder decodeObjectForKey:@"NSAlternateContents"];
    if ([s isKindOfClass:[NSString class]]) _alternateTitle = [s copy];
    /* (check boxes and radio buttons name their own drawing) */
    if (type != NSButtonTypeSwitch && type != NSButtonTypeRadio) {
        id image = [coder decodeObjectForKey:@"NSNormalImage"], alternate = [coder decodeObjectForKey:@"NSAlternateImage"];
        if ([image isKindOfClass:[NSImage class]]) self.image = image;
        if ([alternate isKindOfClass:[NSImage class]]) _alternateImage = alternate;
    }
}
/* The button this cell belongs to, which holds the type, state and bezel. */
- (NSButton *)_bn_button {
    NSButton *b = (NSButton *)self.controlView;
    return [b isKindOfClass:[NSButton class]] && objc_getAssociatedObject(b, &kCellKey) == self ? b : nil;
}
- (BNThemedCell)_bn_themed {
    NSButton *b = self._bn_button;
    NSButtonType type = b ? b._bn_buttonType : self._bn_buttonType;
    if (type == NSButtonTypeSwitch) return BNThemedCheckBox;
    if (type == NSButtonTypeRadio) return BNThemedRadio;
    return (b ? b.bezelStyle : _bezelStyle) == NSBezelStyleDisclosure ? BNThemedDisclosure : BNThemedNone;
}
- (BOOL)_bn_drawThemed:(BNThemedCell)what inFrame:(NSRect)frame {
    NSButton *b = self._bn_button;
    return bn_draw_themed_cell(frame, what, b ? b.controlSize : self.controlSize, b ? b.state : self.state,
                               b ? b.isEnabled : self.isEnabled, b ? b.isHighlighted : self.isHighlighted);
}
- (BOOL)_bn_isCheck {
    BNThemedCell what = self._bn_themed;
    return what == BNThemedCheckBox || what == BNThemedRadio;
}
- (NSRect)_bn_faceForBounds:(NSRect)bounds inView:(NSView *)view {
    NSImage *image = self._bn_imageShown;
    NSSize title = self._bn_showsTitle ? self._bn_titleShown.size : NSZeroSize;
    CGFloat height = bn_button_content(image ? image.size : NSZeroSize, title, self.imagePosition).height;
    return bn_button_face(bounds, self.bezelStyle, self.controlSize, height, view.isFlipped);
}
- (NSRect)drawingRectForBounds:(NSRect)rect {
    if (self.isBordered && !self._bn_isCheck && ![self isKindOfClass:[NSPopUpButtonCell class]])
        rect = [self _bn_faceForBounds:rect inView:self.controlView];
    return [super drawingRectForBounds:rect];
}
- (BOOL)_bn_dimsText { return !self.isEnabled && (self._bn_isCheck || self.imageDimsWhenDisabled); }
- (NSRect)titleRectForBounds:(NSRect)rect {
    if (self._bn_isCheck) return NSMakeRect(rect.origin.x + 20, rect.origin.y, MAX(0, rect.size.width - 20), rect.size.height);
    NSRect r = [super titleRectForBounds:rect];
    if (!self._bn_imageShown || !self._bn_showsTitle) return r;
    NSRect image, title;
    [self _bn_layOut:rect image:&image title:&title];
    return NSIntersectionRect(title, r);
}
- (NSRect)imageRectForBounds:(NSRect)rect {
    NSRect image, title;
    [self _bn_layOut:rect image:&image title:&title];
    return image;
}
- (NSImage *)_bn_imageShown {
    if (self.imagePosition == NSNoImage) return nil;
    NSButton *b = self._bn_button;
    NSButtonType type = b ? b._bn_buttonType : self._bn_buttonType;
    BOOL alternate = type == NSButtonTypeMomentaryChange ? self.isHighlighted : self.state == NSControlStateValueOn;
    return alternate ? (b.alternateImage ?: _alternateImage ?: self.image) : self.image;
}
- (BOOL)_bn_showsTitle { return self.stringValue.length && self.imagePosition != NSImageOnly; }
- (void)_bn_layOut:(NSRect)bounds image:(NSRect *)image title:(NSRect *)title {
    NSRect r = [self drawingRectForBounds:bounds];
    NSImage *shown = self._bn_imageShown;
    NSSize s = shown ? shown.size : NSZeroSize, t = self._bn_showsTitle ? self._bn_titleShown.size : NSZeroSize;
    CGFloat k = MIN(1, MIN(r.size.width / MAX(s.width, 1), r.size.height / MAX(s.height, 1)));
    NSView *view = self.controlView;
    bn_button_layout(r, NSMakeSize(s.width * k, s.height * k), t, self.imagePosition, NO, view ? view.isFlipped : YES, image, title);
}
/* The push button Return presses, or one that is on: Qt draws its default
 * button so. */
- (BOOL)_bn_isAccented {
    return self.isEnabled && !_backgroundColor &&
           ([self.keyEquivalent isEqualToString:@"\r"] ||
            (self.bezelStyle == NSBezelStylePush && self.state == NSControlStateValueOn));
}
- (void)drawBezelWithFrame:(NSRect)frame inView:(NSView *)controlView {
    if (self.isTransparent || self._bn_isCheck) return;
    if (self._bn_themed == BNThemedDisclosure && [self _bn_drawThemed:BNThemedDisclosure inFrame:frame]) return;
    if (!self.isBordered) return;
    frame = [self _bn_faceForBounds:frame inView:controlView];
    NSColor *face = _backgroundColor ?: self._bn_isAccented ? NSColor.controlAccentColor : NSColor.controlColor;
    if (self.isHighlighted) face = [face blendedColorWithFraction:0.15 ofColor:NSColor.blackColor];
    [face setFill];
    CGFloat radius = bn_button_radius(self.bezelStyle, self.controlSize, frame);
    NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(frame, 0.5, 0.5) xRadius:radius yRadius:radius];
    [p fill];
    [[NSColor colorWithWhite:0 alpha:0.15] setStroke];
    [p stroke];
}
/* The box, the bezel, or without either what the button shows. */
- (NSRect)focusRingMaskBoundsForFrame:(NSRect)frame inView:(NSView *)view {
    if (self.isTransparent) return NSZeroRect;
    if (self._bn_isCheck) return NSMakeRect(frame.origin.x + 2, NSMidY(frame) - 7, 14, 14);
    if (self.isBordered) return [self _bn_faceForBounds:frame inView:view];
    return frame;
}
- (void)drawFocusRingMaskWithFrame:(NSRect)frame inView:(NSView *)view {
    NSRect r = [self focusRingMaskBoundsForFrame:frame inView:view];
    if (NSIsEmptyRect(r)) return;
    if (self._bn_isCheck || self.isBordered) {
        CGFloat radius = self._bn_themed == BNThemedRadio ? 7 : self._bn_isCheck ? 3.5
                         : bn_button_radius(self.bezelStyle, self.controlSize, r);
        [[NSBezierPath bezierPathWithRoundedRect:r xRadius:radius yRadius:radius] fill];
        return;
    }
    NSImage *image = self._bn_imageShown;
    if (image) [image drawInRect:[self imageRectForBounds:frame]];
    if (self._bn_showsTitle) [self drawTitle:self._bn_titleShown withFrame:[self titleRectForBounds:frame] inView:view];
}
- (void)drawImage:(NSImage *)image withFrame:(NSRect)frame inView:(NSView *)controlView {
    BOOL dim = !self.isEnabled && self.imageDimsWhenDisabled;
    NSColor *color = dim ? NSColor.disabledControlTextColor : OWNER.contentTintColor ?: NSColor.controlTextColor;
    bn_draw_button_image(image, frame, color, dim);
}
- (NSRect)drawTitle:(NSAttributedString *)title withFrame:(NSRect)frame inView:(NSView *)controlView {
    NSSize s = title.size;
    /* a check or radio button's stays beside its box */
    CGFloat x = frame.origin.x, room = self._bn_isCheck ? 0 : MAX(0, frame.size.width - s.width);
    if (self.alignment == NSTextAlignmentCenter) x += room / 2;
    else if (self.alignment == NSTextAlignmentRight) x += room;
    NSRect r = NSMakeRect(x, NSMidY(frame) - s.height / 2, fmin(frame.size.width, s.width + 1), s.height);
    [title drawInRect:r];
    return r;
}
- (void)drawWithFrame:(NSRect)cellFrame inView:(NSView *)controlView {
    if (self.isTransparent) return;
    [self drawBezelWithFrame:cellFrame inView:controlView];
    [self drawInteriorWithFrame:cellFrame inView:controlView];
}
/* The button's title in the cell's font and colour, or in what it brings. */
- (NSAttributedString *)_bn_titleShown {
    NSAttributedString *own = OWNER.attributedTitle;
    return own ? [self _bn_dressed:own] : [self _bn_displayString];
}
- (void)drawInteriorWithFrame:(NSRect)cellFrame inView:(NSView *)controlView {
    NSImage *img = self._bn_imageShown;
    if (self._bn_isCheck) [self _bn_drawThemed:self._bn_themed inFrame:cellFrame];
    else if (img) [self drawImage:img withFrame:[self imageRectForBounds:cellFrame] inView:controlView];
    if (!self._bn_showsTitle) return;
    NSAttributedString *title = self._bn_titleShown;
    if (self.isBordered && !self._bn_isCheck && self._bn_isAccented && title.length) {
        NSMutableAttributedString *light = [title mutableCopy];
        [light addAttribute:NSForegroundColorAttributeName value:NSColor.whiteColor range:NSMakeRange(0, title.length)];
        title = light;
    }
    [self drawTitle:title withFrame:[self titleRectForBounds:cellFrame] inView:controlView];
}
@end

#undef OWNER_CLASS
#undef OWNER
#define OWNER_CLASS NSTextField
#define OWNER ((NSTextField *)owner_of(self, [NSTextField class]))
#define PASS_OWN(type, get, SETTER, ivar)                     \
    -(type)get {                                              \
        NSTextField *v = OWNER;                               \
        return v ? v.get : ivar;                              \
    }                                                         \
    -(void)SETTER : (type)value {                             \
        ivar = value;                                         \
        NSTextField *v = OWNER;                               \
        if (v) [v SETTER:value];                              \
    }
@implementation NSTextFieldCell {
    NSTextFieldBezelStyle _bezelStyle;
    NSColor *_textColor, *_backgroundColor;
    BOOL _drawsBackground;
    NSString *_placeholderString;
    NSAttributedString *_placeholderAttributedString;
}
/* Never nil: a program keeps a cell's colour to put it back for the next row. */
- (NSColor *)textColor {
    NSTextField *f = OWNER;
    return f ? f.textColor : _textColor ?: [NSColor controlTextColor];
}
- (void)setTextColor:(NSColor *)color {
    _textColor = color;
    OWNER.textColor = color;
}
PASS_OWN(NSColor *, backgroundColor, setBackgroundColor, _backgroundColor)
PASS_OWN(BOOL, drawsBackground, setDrawsBackground, _drawsBackground)
PASS_OWN(NSString *, placeholderString, setPlaceholderString, _placeholderString)
PASS_OWN(NSAttributedString *, placeholderAttributedString, setPlaceholderAttributedString, _placeholderAttributedString)
PASS(NSFont *, font, font, setFont)
PASS(NSTextAlignment, alignment, alignment, setAlignment)
PASS(NSLineBreakMode, lineBreakMode, lineBreakMode, setLineBreakMode)
PASS(BOOL, usesSingleLineMode, usesSingleLineMode, setUsesSingleLineMode)
- (id)objectValue {
    NSTextField *f = OWNER;
    return f ? f.objectValue : [super objectValue];
}
- (void)setObjectValue:(id)value {
    [super setObjectValue:value];
    NSTextField *f = OWNER;
    if (!f) return;
    if ([value isKindOfClass:[NSAttributedString class]]) f.attributedStringValue = value;
    else f.objectValue = value;
}
- (NSString *)stringValue {
    NSTextField *f = OWNER;
    return f ? f.stringValue : [super stringValue];
}
- (NSAttributedString *)attributedStringValue {
    NSTextField *f = OWNER;
    return f ? f.attributedStringValue : [super attributedStringValue];
}
- (NSAttributedString *)_bn_displayString {
    NSTextField *f = OWNER;
    return f ? f._bn_shownString : [super _bn_displayString];
}
- (void)setWraps:(BOOL)flag {
    [super setWraps:flag];
    NSTextField *f = OWNER;
    if (f) f.lineBreakMode = flag ? NSLineBreakByWordWrapping : NSLineBreakByClipping;
}
- (NSSize)cellSizeForBounds:(NSRect)bounds {
    NSTextField *f = OWNER;
    if (!f) return [super cellSizeForBounds:bounds];
    NSSize s = [f _bn_sizeInWidth:bounds.size.width < 1e6 ? bounds.size.width : 0];
    return NSMakeSize(ceil(MIN(s.width, bounds.size.width)), ceil(MIN(s.height, bounds.size.height)));
}
- (NSRect)drawingRectForBounds:(NSRect)rect {
    NSTextField *f = OWNER;
    if (!f) return [super drawingRectForBounds:rect];
    NSEdgeInsets e = f._bn_insets;
    return NSMakeRect(rect.origin.x + e.left, rect.origin.y + e.top, MAX(0, rect.size.width - e.left - e.right),
                      MAX(0, rect.size.height - e.top - e.bottom));
}
- (NSTextFieldBezelStyle)bezelStyle { return _bezelStyle; }
- (void)setBezelStyle:(NSTextFieldBezelStyle)style {
    _bezelStyle = style;
    NSView *view = self.controlView;
    if ([view isKindOfClass:[NSTextField class]] && ((NSTextField *)view).bezelStyle != style)
        ((NSTextField *)view).bezelStyle = style;
    [view setNeedsDisplay:YES];
}
- (void)setBezeled:(BOOL)flag {
    [super setBezeled:flag];
    NSView *view = self.controlView;
    if ([view isKindOfClass:[NSTextField class]] && ((NSTextField *)view).isBezeled != flag)
        ((NSTextField *)view).bezeled = flag;
}
- (void)setBordered:(BOOL)flag {
    [super setBordered:flag];
    NSView *view = self.controlView;
    if ([view isKindOfClass:[NSTextField class]] && ((NSTextField *)view).isBordered != flag)
        ((NSTextField *)view).bordered = flag;
}
- (id)copyWithZone:(NSZone *)zone {
    NSTextFieldCell *cell = [super copyWithZone:zone];
    cell->_bezelStyle = _bezelStyle;
    cell.drawsBackground = _drawsBackground;
    cell.backgroundColor = _backgroundColor;
    cell.textColor = _textColor;
    cell.placeholderString = _placeholderString;
    cell.placeholderAttributedString = _placeholderAttributedString;
    return cell;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    if (!coder.allowsKeyedCoding) return;
    [coder encodeInteger:(NSInteger)_bezelStyle forKey:@"NSTextFieldBezelStyle"];
    [coder encodeBool:_drawsBackground forKey:@"NSDrawsBackground"];
    if (_placeholderString) [coder encodeObject:_placeholderString forKey:@"NSPlaceholderString"];
    if (bn_cell_can_encode(_placeholderAttributedString))
        [coder encodeObject:_placeholderAttributedString forKey:@"NSPlaceholderAttributedString"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if (!(self = [super initWithCoder:coder])) return nil;
    if (!coder.allowsKeyedCoding) return self;
    if ([coder containsValueForKey:@"NSTextFieldBezelStyle"])
        _bezelStyle = (NSTextFieldBezelStyle)[coder decodeIntegerForKey:@"NSTextFieldBezelStyle"];
    else if ([coder containsValueForKey:@"NSBezelStyle"])
        _bezelStyle = (NSTextFieldBezelStyle)[coder decodeIntegerForKey:@"NSBezelStyle"];
    else if ([coder containsValueForKey:@"NSTextBezelStyle"])
        _bezelStyle = (NSTextFieldBezelStyle)[coder decodeIntegerForKey:@"NSTextBezelStyle"];
    id background = [coder decodeObjectForKey:@"NSBackgroundColor"], text = [coder decodeObjectForKey:@"NSTextColor"];
    if ([background isKindOfClass:[NSColor class]]) _backgroundColor = background;
    if ([text isKindOfClass:[NSColor class]]) _textColor = text;
    if ([coder containsValueForKey:@"NSDrawsBackground"]) _drawsBackground = [coder decodeBoolForKey:@"NSDrawsBackground"];
    else if ([self isKindOfClass:[NSSearchFieldCell class]]) _drawsBackground = self.isBezeled;
    if ([coder containsValueForKey:@"NSPlaceholderString"])
    {
        id p = [coder decodeObjectForKey:@"NSPlaceholderString"];
        if ([p isKindOfClass:[NSString class]]) _placeholderString = [p copy];
        else if ([p isKindOfClass:[NSAttributedString class]]) _placeholderAttributedString = [p copy];
    }
    if ([coder containsValueForKey:@"NSPlaceholderAttributedString"])
        _placeholderAttributedString = [[coder decodeObjectForKey:@"NSPlaceholderAttributedString"] copy];
    return self;
}
- (void)drawWithFrame:(NSRect)frame inView:(NSView *)view {
    if (!self.isBezeled || self.bezelStyle != NSTextFieldRoundedBezel) {
        [super drawWithFrame:frame inView:view];
        return;
    }
    NSRect inset = NSInsetRect(frame, 0.5, 0.5);
    if (inset.size.width <= 0 || inset.size.height <= 0) {
        [self drawInteriorWithFrame:frame inView:view];
        return;
    }
    CGFloat r = MAX(0, MIN(5, MIN(inset.size.width, inset.size.height) / 2));
    NSBezierPath *outline = [NSBezierPath bezierPathWithRoundedRect:inset xRadius:r yRadius:r];
    [NSGraphicsContext saveGraphicsState];
    [outline addClip];
    [self drawInteriorWithFrame:frame inView:view];
    [NSGraphicsContext restoreGraphicsState];
    [NSColor.separatorColor setStroke];
    outline.lineWidth = 1;
    [outline stroke];
}
- (void)drawInteriorWithFrame:(NSRect)cellFrame inView:(NSView *)controlView {
    /* asked, not read: a field's own settings are its cell's */
    if (self.drawsBackground && self.backgroundColor) {
        [self.backgroundColor setFill];
        NSRectFill(cellFrame);
    }
    if (!self.stringValue.length && (self.placeholderAttributedString || self.placeholderString.length)) {
        NSAttributedString *p = self.placeholderAttributedString
            ?: [[NSAttributedString alloc] initWithString:self.placeholderString
                                               attributes:@{NSFontAttributeName : [self _bn_font],
                                                            NSForegroundColorAttributeName : [NSColor placeholderTextColor]}];
        [p drawInRect:[self titleRectForBounds:cellFrame]];
        return;
    }
    [super drawInteriorWithFrame:cellFrame inView:controlView];
}
@end

/* ---- controls and their cells ---- */

@implementation NSControl (BittenCells)
/* The class a control's cell is made from: what the program set for the
 * class (or a superclass), else the usual one for text fields and buttons. */
+ (Class)_bn_defaultCellClass {
    for (Class c = self; c && c != [NSControl class]; c = class_getSuperclass(c)) {
        Class set = objc_getAssociatedObject(c, @selector(cellClass));
        if (set) return set;
    }
    if ([self isSubclassOfClass:[NSSearchField class]]) return [NSSearchFieldCell class];
    if ([self isSubclassOfClass:[NSSecureTextField class]]) return [NSSecureTextFieldCell class];
    if ([self isSubclassOfClass:[NSTokenField class]]) return [NSTokenFieldCell class];
    if ([self isSubclassOfClass:[NSTextField class]]) return [NSTextFieldCell class];
    if ([self isSubclassOfClass:[NSPopUpButton class]]) return [NSPopUpButtonCell class];
    if ([self isSubclassOfClass:[NSButton class]]) return [NSButtonCell class];
    if ([self isSubclassOfClass:[NSSlider class]]) return [NSSliderCell class];
    if ([self isSubclassOfClass:[NSSegmentedControl class]]) return [NSSegmentedCell class];
    return [NSActionCell class];
}
+ (Class)cellClass { return [self _bn_defaultCellClass]; }
- (id)_bn_existingCell {
    return objc_getAssociatedObject(self, &kCellKey);
}
- (id)cell {
    NSCell *c = objc_getAssociatedObject(self, &kCellKey);
    if (!c) {
        c = [[[[self class] cellClass] alloc] initTextCell:@""];
        if ([self isKindOfClass:[NSButton class]] && [c isKindOfClass:[NSButtonCell class]]) {
            NSButtonType type = [(NSButton *)self _bn_buttonType];
            if (type == NSButtonTypeSwitch || type == NSButtonTypeRadio) ((NSButtonCell *)c).imageDimsWhenDisabled = NO;
        }
        if ([self isKindOfClass:[NSTextField class]] && [c isKindOfClass:[NSTextFieldCell class]]) {
            NSTextField *tf = (NSTextField *)self;
            NSTextFieldCell *tc = (NSTextFieldCell *)c;
            tc.bezeled = tf.isBezeled;
            if (tf.isBordered) tc.bordered = YES;
            tc.bezelStyle = tf.bezelStyle;
            tc.drawsBackground = tf.drawsBackground;
        }
        c.controlView = self;
        objc_setAssociatedObject(self, &kCellKey, c, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return c;
}
- (void)setCell:(id)cell {
    /* A cell that comes with a value brings it to its control. */
    id value = nil;
    if ([cell isKindOfClass:[NSTextFieldCell class]] || ([cell isKindOfClass:[NSButtonCell class]] &&
                                                         ![cell isKindOfClass:[NSPopUpButtonCell class]]))
        value = [cell objectValue];
    if ([cell isKindOfClass:[NSButtonCell class]] && [self isKindOfClass:[NSButton class]] &&
        ![cell isKindOfClass:[NSPopUpButtonCell class]]) {
        NSButton *b = (NSButton *)self;
        [b setButtonType:[cell _bn_buttonType]];
        b.controlSize = [cell controlSize];
        if ([cell font]) b.font = [cell font];
        b.bezelStyle = [cell bezelStyle];
        b.bordered = [cell isBordered];
        b.imagePosition = [cell imagePosition];
    }
    if ([cell isKindOfClass:[NSCell class]]) ((NSCell *)cell).controlView = self;
    objc_setAssociatedObject(self, &kCellKey, cell, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if ([value isKindOfClass:[NSNumber class]] || ([value respondsToSelector:@selector(length)] && [value length]))
        [cell setObjectValue:value];
}
@end
