/* NSButton: push buttons, check boxes, radio buttons and the other kinds. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <math.h>
#import "AppKitThemedCell.h"
#import "AppKitControlsPrivate.h"

@interface NSControl (BittenOwnCell) /* AppKitCells.m */
- (id)_bn_existingCell;
@end

CGFloat bn_push_height(NSControlSize size) {
    return size == NSControlSizeSmall ? 17 : size == NSControlSizeMini ? 14 : size == NSControlSizeLarge ? 28 : 20;
}
static CGFloat height_for_content(CGFloat usual, CGFloat content) {
    return content > usual - 2 ? content + 4 : usual;
}
CGFloat bn_push_height_for(CGFloat content, NSControlSize size) {
    return height_for_content(bn_push_height(size), content);
}
/* As Interface Builder writes them: a regular button's frame is 32 high, a
 * small one's 28, a mini one's 16; pop-up buttons have 26, 22 and 16. */
NSEdgeInsets bn_push_insets(NSControlSize size) {
    return size == NSControlSizeSmall ? NSEdgeInsetsMake(4, 6, 7, 6)
           : size == NSControlSizeMini ? NSEdgeInsetsMake(0, 2, 2, 2) : NSEdgeInsetsMake(5, 7, 7, 7);
}
NSEdgeInsets bn_popup_insets(NSControlSize size) {
    return size == NSControlSizeSmall ? NSEdgeInsetsMake(1, 3, 4, 5)
           : size == NSControlSizeMini ? NSEdgeInsetsMake(0, 2, 2, 2) : NSEdgeInsetsMake(2, 3, 4, 4);
}
NSRect bn_bezel_rect(NSRect b, NSEdgeInsets in, CGFloat height, BOOL flipped) {
    CGFloat room = b.size.height - height, around = in.top + in.bottom;
    if (room > 0 && around > 0) {
        b.origin.y += round(room * (flipped ? in.top : in.bottom) / around);
        b.size.height = height;
    }
    if (b.size.width > in.left + in.right + 8) {
        b.origin.x += in.left;
        b.size.width -= in.left + in.right;
    }
    return b;
}

static NSEdgeInsets button_insets(NSBezelStyle style, NSControlSize size) {
    switch (style) {
    case NSBezelStyleAutomatic:
    case NSBezelStylePush:
    case NSBezelStylePushDisclosure: return bn_push_insets(size);
    case NSBezelStyleToolbar: return NSEdgeInsetsMake(0, 0, 1, 0);
    default: return NSEdgeInsetsZero;
    }
}

/* Keep the standard bezel while the contents fit. Flexible and square
 * buttons take their height from the contents or the supplied frame. */
static CGFloat button_height(NSBezelStyle style, NSControlSize size, CGFloat content) {
    CGFloat usual;
    switch (style) {
    case NSBezelStyleAutomatic:
    case NSBezelStylePush:
    case NSBezelStylePushDisclosure: return bn_push_height_for(content, size);
    case NSBezelStyleToolbar:
        usual = size == NSControlSizeMini ? 15 : size == NSControlSizeSmall ? 18 : size == NSControlSizeLarge ? 28 : 22;
        break;
    case NSBezelStyleAccessoryBar:
    case NSBezelStyleAccessoryBarAction:
        usual = size == NSControlSizeMini || size == NSControlSizeSmall ? 17 : size == NSControlSizeLarge ? 25 : 19;
        break;
    case NSBezelStyleBadge: usual = size == NSControlSizeLarge ? 21 : 17; break;
    default: return 0;
    }
    return height_for_content(usual, content);
}
NSRect bn_button_face(NSRect bounds, NSBezelStyle style, NSControlSize size, CGFloat content, BOOL flipped) {
    CGFloat height = button_height(style, size, content);
    if (!height) return bounds;
    NSEdgeInsets in = button_insets(style, size);
    if (in.left || in.right) return bn_bezel_rect(bounds, in, height, flipped);
    CGFloat room = MAX(0, bounds.size.height - height);
    bounds.origin.y += flipped ? floor(room / 2) : ceil(room / 2);
    bounds.size.height -= room;
    return bounds;
}
CGFloat bn_button_radius(NSBezelStyle style, NSControlSize size, NSRect face) {
    switch (style) {
    case NSBezelStyleSmallSquare:
    case NSBezelStyleShadowlessSquare:
    case NSBezelStyleTexturedSquare: return 0;
    case NSBezelStyleBadge:
    case NSBezelStyleCircular:
    case NSBezelStyleHelpButton:
    case NSBezelStyleAccessoryBar:
    case NSBezelStyleAccessoryBarAction: return MIN(NSWidth(face), NSHeight(face)) / 2;
    case NSBezelStyleToolbar: return size == NSControlSizeLarge ? 5 : size == NSControlSizeRegular ? 4 : 3;
    default: return size == NSControlSizeMini ? 3 : size == NSControlSizeSmall ? 4 : size == NSControlSizeLarge ? 7 : 5;
    }
}

void bn_draw_button_image(NSImage *image, NSRect frame, NSColor *tint, BOOL dim) {
    if (!dim || image.isTemplate) {
        [image _bn_drawTemplateInRect:frame color:tint];
        return;
    }
    CGContextRef c = NSGraphicsContext.currentContext.CGContext;
    CGContextSaveGState(c);
    CGContextSetAlpha(c, 0.5);
    CGContextBeginTransparencyLayerWithRect(c, frame, NULL);
    [image drawInRect:frame];
    CGContextEndTransparencyLayer(c);
    CGContextRestoreGState(c);
}
static BOOL is_dark(NSColor *color) {
    NSColor *c = [color colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
    return c && 0.3 * c.redComponent + 0.59 * c.greenComponent + 0.11 * c.blueComponent < 0.6;
}
static NSRect inset(NSRect r, CGFloat d) { return NSInsetRect(r, d, d); }
static BOOL is_stacked(NSCellImagePosition p) { return p == NSImageAbove || p == NSImageBelow; }
/* The image and the title together. */
NSSize bn_button_content(NSSize image, NSSize title, NSCellImagePosition p) {
    CGFloat gap = image.width && title.width ? 4 : 0, w = MAX(image.width, title.width), h = MAX(image.height, title.height);
    if (p == NSImageOverlaps) return NSMakeSize(w, h);
    if (is_stacked(p)) return NSMakeSize(w, image.height + title.height + gap / 2);
    return NSMakeSize(image.width + title.width + gap, h);
}
void bn_button_layout(NSRect content, NSSize image, NSSize title, NSCellImagePosition position, BOOL leading, BOOL flipped,
                      NSRect *imageRect, NSRect *titleRect) {
    NSSize all = bn_button_content(image, title, position);
    CGFloat x = leading ? NSMinX(content) : MAX(NSMinX(content), NSMidX(content) - all.width / 2), y = NSMidY(content) - all.height / 2;
    NSRect i = NSMakeRect(x, NSMidY(content) - image.height / 2, image.width, image.height);
    NSRect t = NSMakeRect(x, NSMidY(content) - title.height / 2, title.width, title.height);
    if (is_stacked(position)) {
        BOOL first = (position == NSImageAbove) == flipped; /* the image has the lower y */
        i.origin = NSMakePoint(x + (all.width - image.width) / 2, first ? y : y + all.height - image.height);
        t.origin = NSMakePoint(x + (all.width - title.width) / 2, first ? y + all.height - title.height : y);
    } else if (position == NSImageOverlaps) {
        i.origin.x += (all.width - image.width) / 2;
        t.origin.x += (all.width - title.width) / 2;
    } else if (position == NSImageRight || position == NSImageTrailing) {
        i.origin.x += all.width - image.width;
    } else {
        t.origin.x += all.width - title.width;
    }
    *imageRect = i;
    *titleRect = t;
}

@implementation NSButton {
    NSString *_title, *_alternateTitle, *_keyEquivalent;
    NSAttributedString *_attributedTitle;
    NSImage *_image, *_alternateImage;
    NSCellImagePosition _imagePosition;
    NSBezelStyle _bezelStyle;
    NSButtonType _type;
    NSControlStateValue _state;
    BOOL _bordered, _transparent, _allowsMixed, _borderOnHover, _pressed, _springLoaded, _hasExplicitTitle;
    NSColor *_tint, *_bezelColor;
    NSEventModifierFlags _keyMask;
    NSImageScaling _imageScaling;
    NSImageAlignment _imageAlignment;
    NSImageSymbolConfiguration *_symbolConfiguration;
}
+ (instancetype)buttonWithTitle:(NSString *)title target:(id)target action:(SEL)action {
    NSButton *b = [[self alloc] initWithFrame:NSZeroRect];
    b.title = title;
    b.target = target;
    b.action = action;
    [b sizeToFit];
    return b;
}
+ (instancetype)buttonWithImage:(NSImage *)image target:(id)target action:(SEL)action {
    NSButton *b = [self buttonWithTitle:@"" target:target action:action];
    b.image = image;
    b.imagePosition = NSImageOnly;
    [b sizeToFit];
    return b;
}
+ (instancetype)buttonWithTitle:(NSString *)title image:(NSImage *)image target:(id)target action:(SEL)action {
    NSButton *b = [self buttonWithTitle:title target:target action:action];
    b.image = image;
    b.imagePosition = NSImageLeading;
    [b sizeToFit];
    return b;
}
+ (instancetype)checkboxWithTitle:(NSString *)title target:(id)target action:(SEL)action {
    NSButton *b = [self buttonWithTitle:title target:target action:action];
    [b setButtonType:NSButtonTypeSwitch];
    [b sizeToFit];
    return b;
}
+ (instancetype)radioButtonWithTitle:(NSString *)title target:(id)target action:(SEL)action {
    NSButton *b = [self buttonWithTitle:title target:target action:action];
    [b setButtonType:NSButtonTypeRadio];
    [b sizeToFit];
    return b;
}
- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    _title = @"Button";
    _bordered = YES;
    _bezelStyle = NSBezelStylePush;
    _keyEquivalent = @"";
    _imagePosition = NSNoImage;
    _imageScaling = NSImageScaleProportionallyDown;
    return self;
}
- (NSString *)title { return _attributedTitle ? _attributedTitle.string : _title; }
- (void)setTitle:(NSString *)t {
    _title = [t copy] ?: @"";
    _attributedTitle = nil;
    _hasExplicitTitle = YES;
    self.needsDisplay = YES;
}
- (NSAttributedString *)attributedTitle {
    return _attributedTitle ?: [[NSAttributedString alloc] initWithString:_title attributes:@{NSFontAttributeName : self.font}];
}
- (void)setAttributedTitle:(NSAttributedString *)a {
    _attributedTitle = [a copy];
    _hasExplicitTitle = YES;
    self.needsDisplay = YES;
}
- (NSString *)alternateTitle { return _alternateTitle ?: @""; }
- (void)setAlternateTitle:(NSString *)t { _alternateTitle = [t copy]; }
- (NSString *)stringValue { return _title; }
- (NSImage *)image { return _image; }
- (void)setImage:(NSImage *)i {
    _image = i;
    /* Matches macOS NSButtonCell: setting an image while imagePosition is
     * NSNoImage switches to NSImageOnly even if title was set (e.g. for
     * accessibility/VoiceOver). Callers wanting both title and image set
     * imagePosition explicitly or use buttonWithTitle:image:target:action:. */
    if (i && _imagePosition == NSNoImage) _imagePosition = NSImageOnly;
    self.needsDisplay = YES;
}
- (NSImage *)alternateImage { return _alternateImage; }
- (void)setAlternateImage:(NSImage *)i { _alternateImage = i; }
- (NSCellImagePosition)imagePosition { return _imagePosition; }
- (void)setImagePosition:(NSCellImagePosition)p { _imagePosition = p; self.needsDisplay = YES; }
- (NSImageScaling)imageScaling { return _imageScaling; }
- (void)setImageScaling:(NSImageScaling)s { _imageScaling = s; self.needsDisplay = YES; }
- (NSImageAlignment)imageAlignment { return _imageAlignment; }
- (void)setImageAlignment:(NSImageAlignment)a { _imageAlignment = a; self.needsDisplay = YES; }
- (BOOL)imageHugsTitle { return YES; }
- (void)setImageHugsTitle:(BOOL)b {}
- (NSBezelStyle)bezelStyle { return _bezelStyle; }
- (void)setBezelStyle:(NSBezelStyle)s {
    if (_bezelStyle == s) return;
    _bezelStyle = s;
    [self invalidateIntrinsicContentSize];
    self.needsDisplay = YES;
}
- (void)setControlSize:(NSControlSize)size {
    if (size == self.controlSize) return;
    [super setControlSize:size];
    [self invalidateIntrinsicContentSize];
    self.needsDisplay = YES;
}
- (void)setButtonType:(NSButtonType)t {
    _type = t;
    NSButtonCell *cell = [self _bn_existingCell];
    if ([cell isKindOfClass:[NSButtonCell class]]) cell.imageDimsWhenDisabled = !self._bn_isCheck;
    self.needsDisplay = YES;
}
- (NSControlStateValue)state { return _state; }
- (void)setState:(NSControlStateValue)s {
    _state = s;
    self.needsDisplay = YES;
}
- (BOOL)allowsMixedState { return _allowsMixed; }
- (void)setAllowsMixedState:(BOOL)b { _allowsMixed = b; }
- (BOOL)isBordered { return _bordered; }
- (void)setBordered:(BOOL)b { _bordered = b; self.needsDisplay = YES; }
- (BOOL)isTransparent { return _transparent; }
- (void)setTransparent:(BOOL)b { _transparent = b; }
- (BOOL)showsBorderOnlyWhileMouseInside { return _borderOnHover; }
- (void)setShowsBorderOnlyWhileMouseInside:(BOOL)b { _borderOnHover = b; }
- (BOOL)isSpringLoaded { return _springLoaded; }
- (void)setSpringLoaded:(BOOL)b { _springLoaded = b; }
- (NSColor *)contentTintColor { return _tint; }
- (void)setContentTintColor:(NSColor *)c { _tint = c; self.needsDisplay = YES; }
- (NSColor *)bezelColor { return _bezelColor; }
- (void)setBezelColor:(NSColor *)c { _bezelColor = c; }
- (NSString *)keyEquivalent { return _keyEquivalent; }
- (void)setKeyEquivalent:(NSString *)k { _keyEquivalent = [k copy] ?: @""; }
- (NSEventModifierFlags)keyEquivalentModifierMask { return _keyMask; }
- (void)setKeyEquivalentModifierMask:(NSEventModifierFlags)m { _keyMask = m; }
- (NSImageSymbolConfiguration *)symbolConfiguration { return _symbolConfiguration; }
- (void)setSymbolConfiguration:(NSImageSymbolConfiguration *)c { _symbolConfiguration = c; }
- (BOOL)hasDestructiveAction { return NO; }
- (void)setHasDestructiveAction:(BOOL)b {}
- (void)setPeriodicDelay:(float)delay interval:(float)interval {}
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)isFlipped { return YES; }
- (void)_bn_toggle {
    if (_type == NSButtonTypeSwitch || _type == NSButtonTypePushOnPushOff || _type == NSButtonTypeToggle ||
        _type == NSButtonTypeOnOff)
        self.state = _state == NSControlStateValueOn ? NSControlStateValueOff : NSControlStateValueOn;
    else if (_type == NSButtonTypeRadio)
        self.state = NSControlStateValueOn;
}
- (void)performClick:(id)sender {
    if (!self.isEnabled) return;
    [self _bn_toggle];
    [self sendAction:self.action to:self.target];
}
- (void)mouseDown:(NSEvent *)event {
    if (!self.isEnabled) return;
    _pressed = YES;
    self.highlighted = YES;
    self.needsDisplay = YES;
}
- (void)mouseUp:(NSEvent *)event {
    if (!_pressed) return;
    _pressed = NO;
    self.highlighted = NO;
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    if (NSPointInRect(p, self.bounds)) [self performClick:self];
    self.needsDisplay = YES;
}
- (BOOL)performKeyEquivalent:(NSEvent *)event {
    if (!_keyEquivalent.length || ![event.charactersIgnoringModifiers isEqualToString:_keyEquivalent]) return NO;
    NSEventModifierFlags relevant = NSEventModifierFlagCommand | NSEventModifierFlagShift | NSEventModifierFlagOption |
                                    NSEventModifierFlagControl;
    if ((event.modifierFlags & relevant) != (_keyMask & relevant)) return NO;
    [self performClick:self];
    return YES;
}
- (NSButtonType)_bn_buttonType { return _type; }
- (BOOL)_bn_isCheck { return _type == NSButtonTypeSwitch || _type == NSButtonTypeRadio; }
/* The title as it is drawn: an attributed one brings its own fonts and
 * colours, and has the button's where it brings none. */
- (NSAttributedString *)_bn_text:(NSString *)title color:(NSColor *)color {
    NSMutableAttributedString *text = [[NSMutableAttributedString alloc]
        initWithString:title attributes:@{NSFontAttributeName : self.font, NSForegroundColorAttributeName : color}];
    if ([title isEqualToString:_attributedTitle.string])
        [_attributedTitle enumerateAttributesInRange:NSMakeRange(0, title.length) options:0
                                          usingBlock:^(NSDictionary *own, NSRange range, BOOL *stop) {
            [text addAttributes:own range:range];
        }];
    return text;
}
- (NSSize)intrinsicContentSize {
    NSSize t = _imagePosition == NSImageOnly || !self.title.length ? NSZeroSize
                                                                   : [self _bn_text:self.title color:NSColor.controlTextColor].size;
    NSSize i = _image && _imagePosition != NSNoImage ? _image.size : NSZeroSize;
    NSSize all = bn_button_content(i, t, _imagePosition);
    CGFloat w = all.width, h = all.height;
    NSEdgeInsets in = self.alignmentRectInsets;
    if (self._bn_isCheck) return NSMakeSize(w + 20 - in.left, MAX(h, self.controlSize == NSControlSizeRegular ? 16 : 14));
    if (!_bordered && _imagePosition == NSImageOnly && _image) return i;
    if (!_bordered) return NSMakeSize(w + 4, h + 2);
    CGFloat height = button_height(_bezelStyle, self.controlSize, h);
    CGFloat pad = self.controlSize == NSControlSizeMini ? 6 : self.controlSize == NSControlSizeSmall ? 8
                  : self.controlSize == NSControlSizeLarge ? 16 : 12;
    if (_bezelStyle == NSBezelStyleToolbar || _bezelStyle == NSBezelStyleAccessoryBarAction ||
        _bezelStyle == NSBezelStyleAccessoryBar) pad = MAX(4, pad - 4);
    if (_bezelStyle == NSBezelStyleBadge || _bezelStyle == NSBezelStyleSmallSquare) pad = 6;
    return NSMakeSize(w + pad * 2, height ?: MAX(h + 8, bn_push_height(self.controlSize)));
}
- (NSEdgeInsets)alignmentRectInsets {
    if (self._bn_isCheck) return self.controlSize == NSControlSizeRegular ? NSEdgeInsetsMake(1, 2, 1, 0) : NSEdgeInsetsZero;
    return _bordered ? button_insets(_bezelStyle, self.controlSize) : NSEdgeInsetsZero;
}
- (NSSize)fittingSize { return [self frameForAlignmentRect:(NSRect){NSZeroPoint, self.intrinsicContentSize}].size; }
/* A cell of the program's own class that draws some part itself. */
- (NSButtonCell *)_bn_drawingCell {
    NSButtonCell *cell = [self _bn_existingCell];
    Class own = [cell class], usual = [NSButtonCell class];
    if (![cell isKindOfClass:usual] || own == usual) return nil;
    const SEL parts[] = {@selector(drawWithFrame:inView:), @selector(drawInteriorWithFrame:inView:), @selector(drawBezelWithFrame:inView:),
                         @selector(drawTitle:withFrame:inView:), @selector(drawImage:withFrame:inView:)};
    for (size_t i = 0; i < sizeof parts / sizeof *parts; i++)
        if (class_getMethodImplementation(own, parts[i]) != class_getMethodImplementation(usual, parts[i])) return cell;
    return nil;
}
- (void)drawRect:(NSRect)dirty {
    if (_transparent) return;
    NSRect b = self.bounds;
    NSButtonCell *drawing = [self _bn_drawingCell];
    if (drawing) {
        [drawing drawWithFrame:b inView:self];
        return;
    }
    BOOL on = _state == NSControlStateValueOn, pressed = self.isHighlighted;
    NSButtonCell *cell = [self _bn_existingCell];
    BOOL dim = !self.isEnabled && ([cell isKindOfClass:[NSButtonCell class]] ? cell.imageDimsWhenDisabled : !self._bn_isCheck);
    NSColor *fg = (dim || (!self.isEnabled && self._bn_isCheck)) ? NSColor.disabledControlTextColor : (_tint ?: NSColor.controlTextColor);
    BOOL accented = (on && _type != NSButtonTypeMomentaryPushIn) ||
                    (_bezelStyle == NSBezelStylePush && self.isEnabled && [_keyEquivalent isEqualToString:@"\r"]);
    if (_bordered && !self._bn_isCheck && !_tint && self.isEnabled && (_bezelColor ? is_dark(_bezelColor) : accented))
        fg = NSColor.whiteColor;
    BOOL alternate = _type == NSButtonTypeMomentaryChange ? pressed : on;
    NSImage *img = alternate && _alternateImage ? _alternateImage : _image;
    NSSize is = img && _imagePosition != NSNoImage ? img.size : NSZeroSize;
    NSString *title = alternate && _alternateTitle.length ? _alternateTitle : self.title;
    NSAttributedString *text = [self _bn_text:title color:fg];
    NSSize ts = _imagePosition == NSImageOnly || !title.length ? NSZeroSize : text.size;
    NSRect content = b;
    if (self._bn_isCheck) {
        BOOL mixed = _state == NSControlStateValueMixed;
        NSRect box = NSMakeRect(2, (b.size.height - 14) / 2, 14, 14);
        NSBezierPath *p = _type == NSButtonTypeRadio ? [NSBezierPath bezierPathWithOvalInRect:box]
                                                     : [NSBezierPath bezierPathWithRoundedRect:box xRadius:3.5 yRadius:3.5];
        [((on || mixed) ? NSColor.controlAccentColor : NSColor.controlBackgroundColor) setFill];
        [p fill];
        if (!on && !mixed) {
            [bn_control_edge() setStroke];
            [p stroke];
        }
        if (on) {
            if (_type == NSButtonTypeRadio) {
                [NSColor.whiteColor setFill];
                [[NSBezierPath bezierPathWithOvalInRect:inset(box, 4)] fill];
            } else {
                NSBezierPath *chk = [NSBezierPath bezierPath];
                chk.lineWidth = 1.8;
                chk.lineCapStyle = NSLineCapStyleRound;
                chk.lineJoinStyle = NSLineJoinStyleRound;
                [chk moveToPoint:NSMakePoint(box.origin.x + 3.2, box.origin.y + 7.2)];
                [chk lineToPoint:NSMakePoint(box.origin.x + 5.8, box.origin.y + 10.0)];
                [chk lineToPoint:NSMakePoint(box.origin.x + 10.8, box.origin.y + 4.2)];
                [NSColor.whiteColor setStroke];
                [chk stroke];
            }
        } else if (mixed && _type != NSButtonTypeRadio) {
            NSBezierPath *dash = [NSBezierPath bezierPath];
            dash.lineWidth = 1.8;
            dash.lineCapStyle = NSLineCapStyleRound;
            [dash moveToPoint:NSMakePoint(box.origin.x + 3.5, NSMidY(box))];
            [dash lineToPoint:NSMakePoint(box.origin.x + 10.5, NSMidY(box))];
            [NSColor.whiteColor setStroke];
            [dash stroke];
        }
        content = NSMakeRect(20, 0, b.size.width - 20, b.size.height);
    } else if (_bezelStyle == NSBezelStyleDisclosure) {
        bn_draw_themed_cell(b, BNThemedDisclosure, self.controlSize, _state, self.isEnabled, pressed);
        return;
    } else if (_bordered) {
        CGFloat height = bn_button_content(is, ts, _imagePosition).height;
        content = bn_button_face(b, _bezelStyle, self.controlSize, height, self.isFlipped);
        CGFloat radius = bn_button_radius(_bezelStyle, self.controlSize, content);
        NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:inset(content, 0.5) xRadius:radius yRadius:radius];
        NSColor *fill = _bezelColor ?: accented ? NSColor.controlAccentColor : NSColor.controlColor;
        if (pressed) fill = [fill blendedColorWithFraction:0.15 ofColor:NSColor.blackColor];
        [fill setFill];
        [p fill];
        [bn_control_edge() setStroke];
        [p stroke];
    } else if (pressed) {
        [[NSColor.labelColor colorWithAlphaComponent:0.1] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:b xRadius:4 yRadius:4] fill];
    }
    if (is.width > 0 && is.height > 0 && content.size.width > 0 && content.size.height > 0) {
        if (_imageScaling == NSImageScaleAxesIndependently) is = content.size;
        else if (_imageScaling == NSImageScaleProportionallyUpOrDown) is = fit(is, content.size);
        else if (_imageScaling == NSImageScaleProportionallyDown &&
                 (is.width > content.size.width || is.height > content.size.height))
            is = fit(is, content.size);
    }
    NSRect ir, tr;
    bn_button_layout(content, is, ts, _imagePosition, self._bn_isCheck, YES, &ir, &tr);
    if (is.width) bn_draw_button_image(img, ir, _tint ?: fg, dim);
    if (ts.width) {
        CGContextRef c = [NSGraphicsContext currentContext].CGContext;
        CGContextSaveGState(c);
        CGContextClipToRect(c, content);
        [text drawAtPoint:tr.origin];
        CGContextRestoreGState(c);
    }
}
- (void)highlight:(BOOL)on { self.highlighted = on; }
@end
