/* NSTokenField: a field of objects, each shown as a token on its own piece
 * of background, that go on to further lines. The value is the array of the
 * objects; the delegate says how each is shown, drawn and written. In the
 * field's text, and in its editor's, a token is one attachment, and what is
 * typed becomes one at a tokenizing character or when editing ends. */
#import <AppKit/AppKit.h>
#include <math.h>
#import "AppKitAssociated.h"
#import "AppKitFieldEditor.h"

/* ---- a token in a text ---- */

@interface _BNToken : NSTextAttachment {
  @public
    id object;
    NSString *shown;
    NSFont *font;
    NSTokenStyle style;
    BOOL enabled;
}
@end
@implementation _BNToken
static const CGFloat kInside = 5, kBetween = 1;
- (id)attachmentCell { return self; }
- (CGFloat)_bn_margin { return style == NSTokenStyleNone ? 0 : kInside + kBetween; }
- (NSSize)cellSize {
    return NSMakeSize(ceil([shown sizeWithAttributes:@{NSFontAttributeName : font}].width) + 2 * self._bn_margin,
                      ceil(font.ascender) + ceil(-font.descender));
}
- (NSPoint)cellBaselineOffset { return NSMakePoint(0, -ceil(-font.descender)); }
- (void)drawWithFrame:(NSRect)frame inView:(NSView *)view characterIndex:(NSUInteger)i layoutManager:(NSLayoutManager *)m {
    NSTextView *editor = [view isKindOfClass:[NSTextView class]] ? (NSTextView *)view : nil;
    BOOL chosen = editor && NSLocationInRange(i, editor.selectedRange) && editor.window.firstResponder == editor;
    if (style != NSTokenStyleNone) {
        NSColor *back = chosen ? NSColor.controlAccentColor : enabled ? [NSColor.controlAccentColor colorWithAlphaComponent:0.25]
                                                                      : [NSColor.labelColor colorWithAlphaComponent:0.08];
        CGFloat r = style == NSTokenStyleSquared || style == NSTokenStylePlainSquared ? 2 : 4;
        [back setFill];
        [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(frame, kBetween, 0.5) xRadius:r yRadius:r] fill];
    }
    NSColor *ink = chosen && style != NSTokenStyleNone ? NSColor.alternateSelectedControlTextColor
                   : enabled ? NSColor.labelColor : NSColor.disabledControlTextColor;
    [shown drawInRect:NSInsetRect(frame, self._bn_margin, 0) withAttributes:@{NSFontAttributeName : font,
                                                                              NSForegroundColorAttributeName : ink}];
}
@end

/* ---- the field ---- */

@implementation NSTokenField {
    NSArray *_objects;
    NSCharacterSet *_tokenizing;
    NSTokenStyle _tokenStyle;
    NSTimeInterval _completionDelay;
    CGFloat _givenWidth;
}
+ (NSCharacterSet *)defaultTokenizingCharacterSet { return [NSCharacterSet characterSetWithCharactersInString:@","]; }
+ (NSTimeInterval)defaultCompletionDelay { return 0; }
- (NSCharacterSet *)tokenizingCharacterSet { return _tokenizing ?: [[self class] defaultTokenizingCharacterSet]; }
- (void)setTokenizingCharacterSet:(NSCharacterSet *)s { _tokenizing = [s copy]; }
- (NSTimeInterval)completionDelay { return _completionDelay; }
- (void)setCompletionDelay:(NSTimeInterval)d { _completionDelay = d; }
- (NSTokenStyle)tokenStyle { return _tokenStyle; }
- (void)setTokenStyle:(NSTokenStyle)s {
    _tokenStyle = s;
    self.needsDisplay = YES;
}

- (id)_bn_delegateFor:(SEL)method {
    id d = self.delegate;
    return [d respondsToSelector:method] ? d : nil;
}
static NSString *text_of(id object) { return [object isKindOfClass:[NSString class]] ? object : [object description] ?: @""; }
- (NSAttributedString *)_bn_token:(id)object {
    _BNToken *t = [_BNToken new];
    t->object = object;
    t->shown = [[self _bn_delegateFor:@selector(tokenField:displayStringForRepresentedObject:)] tokenField:self
                                                                         displayStringForRepresentedObject:object] ?: text_of(object);
    t->style = [[self _bn_delegateFor:@selector(tokenField:styleForRepresentedObject:)] tokenField:self styleForRepresentedObject:object];
    if (t->style == NSTokenStyleDefault) t->style = _tokenStyle;
    t->font = self.font;
    t->enabled = self.isEnabled;
    NSMutableAttributedString *s = [[NSAttributedString attributedStringWithAttachment:t] mutableCopy];
    [s addAttribute:NSFontAttributeName value:t->font range:NSMakeRange(0, s.length)];
    return s;
}
- (NSAttributedString *)_bn_tokens:(NSArray *)objects {
    NSMutableAttributedString *all = [NSMutableAttributedString new];
    for (id object in objects) [all appendAttributedString:[self _bn_token:object]];
    return all;
}
/* The objects a text stands for: those of its tokens, and one for each piece
 * of the rest. */
- (NSArray *)_bn_objectsOf:(NSAttributedString *)text {
    NSMutableArray *objects = [NSMutableArray array];
    [text enumerateAttribute:NSAttachmentAttributeName inRange:NSMakeRange(0, text.length) options:0
                  usingBlock:^(_BNToken *t, NSRange r, BOOL *stop) {
        if ([t isKindOfClass:[_BNToken class]]) {
            [objects addObject:t->object];
            return;
        }
        NSMutableArray *added = [NSMutableArray array];
        for (NSString *piece in [[text.string substringWithRange:r] componentsSeparatedByCharactersInSet:self.tokenizingCharacterSet]) {
            NSString *s = [piece stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (!s.length) continue;
            id d = [self _bn_delegateFor:@selector(tokenField:representedObjectForEditingString:)];
            [added addObject:[d tokenField:self representedObjectForEditingString:s] ?: s];
        }
        id d = added.count && [self _bn_editor] ? [self _bn_delegateFor:@selector(tokenField:shouldAddObjects:atIndex:)] : nil;
        [objects addObjectsFromArray:d ? [d tokenField:self shouldAddObjects:added atIndex:objects.count] ?: @[] : added];
    }];
    return objects;
}

/* ---- the value ---- */

- (id)objectValue { return [self _bn_isEdited] ? [self _bn_objectsOf:[self _bn_editor].textStorage] : _objects ?: @[]; }
- (void)setObjectValue:(id)value {
    if ([value isKindOfClass:[NSAttributedString class]]) value = [value string];
    if ([value isKindOfClass:[NSString class]]) value = [self _bn_objectsOf:[[NSAttributedString alloc] initWithString:value]];
    else if (value && ![value isKindOfClass:[NSArray class]]) value = @[ value ];
    _objects = [value copy];
    [self _bn_showInEditor:nil];
    [self invalidateIntrinsicContentSize];
    self.needsDisplay = YES;
}
- (void)_bn_storeObject:(id)object string:(NSString *)string { self.objectValue = object ?: string; }
- (void)setStringValue:(NSString *)s { self.objectValue = s ?: @""; }
- (void)setAttributedStringValue:(NSAttributedString *)s { self.objectValue = s.string ?: @""; }
- (NSString *)stringValue {
    NSMutableArray *strings = [NSMutableArray array];
    id d = [self _bn_delegateFor:@selector(tokenField:editingStringForRepresentedObject:)];
    for (id object in self.objectValue)
        [strings addObject:[d tokenField:self editingStringForRepresentedObject:object] ?: text_of(object)];
    return [strings componentsJoinedByString:@","];
}
- (NSAttributedString *)attributedStringValue { return [self _bn_tokens:self.objectValue]; }
- (NSAttributedString *)_bn_shownString { return self.attributedStringValue; }

/* ---- size and drawing ---- */

static NSTextStorage *laid_out(NSAttributedString *text, CGFloat width) {
    NSTextStorage *s = [[NSTextStorage alloc] initWithAttributedString:text];
    NSLayoutManager *m = [NSLayoutManager new];
    NSTextContainer *c = [[NSTextContainer alloc] initWithSize:NSMakeSize(width > 0 ? width : 1e7, 1e7)];
    c.lineFragmentPadding = 0;
    [m addTextContainer:c];
    [s addLayoutManager:m];
    return s;
}
- (BOOL)_bn_wraps { return YES; }
- (NSSize)_bn_sizeInWidth:(CGFloat)width {
    NSEdgeInsets e = self._bn_insets;
    NSTextStorage *s = laid_out(self._bn_shownString, width > 0 ? MAX(1, width - e.left - e.right) : 0);
    NSLayoutManager *m = s.layoutManagers.firstObject;
    NSRect used = [m usedRectForTextContainer:m.textContainers.firstObject];
    CGFloat line = ceil(self.font.ascender) + ceil(-self.font.descender);
    return NSMakeSize(ceil(NSMaxX(used)) + e.left + e.right, MAX(line, NSMaxY(used)) + e.top + e.bottom);
}
/* It takes any width, and the height its tokens need in it. */
- (NSSize)intrinsicContentSize {
    return NSMakeSize(NSViewNoIntrinsicMetric, [self _bn_sizeInWidth:_givenWidth > 0 ? _givenWidth : self.frame.size.width].height);
}
- (NSSize)fittingSize { return [self _bn_sizeInWidth:0]; }
- (BOOL)_bn_laidOutInWidth:(CGFloat)width {
    if (width <= 0 || fabs(width - _givenWidth) < 0.5) return NO;
    CGFloat was = self.intrinsicContentSize.height;
    _givenWidth = width;
    return fabs(self.intrinsicContentSize.height - was) > 0.5;
}
- (void)_bn_drawText:(NSAttributedString *)text inRect:(NSRect)rect {
    if (!self._bn_shownString.length) return [super _bn_drawText:text inRect:rect]; /* the placeholder */
    NSTextStorage *s = laid_out(text, rect.size.width);
    [NSGraphicsContext saveGraphicsState];
    [[NSBezierPath bezierPathWithRect:rect] addClip];
    [s.layoutManagers.firstObject drawGlyphsForGlyphRange:NSMakeRange(0, s.length) atPoint:rect.origin];
    [NSGraphicsContext restoreGraphicsState];
}

/* ---- editing ---- */

- (void)_bn_showInEditor:(NSString *)string {
    NSTextView *e = [self _bn_editor];
    if (!e) return;
    [e.textStorage setAttributedString:[self _bn_tokens:_objects]];
    e.selectedRange = NSMakeRange(e.textStorage.length, 0);
    [self _bn_layOutEditor];
}
- (BOOL)_bn_beginEditing {
    BOOL editing = [self _bn_editor] != nil, began = [super _bn_beginEditing];
    if (began && !editing) [self _bn_showInEditor:nil];
    return began;
}
- (BOOL)_bn_isEdited {
    NSTextView *e = [self _bn_editor];
    if (!e) return NO;
    NSTextStorage *s = e.textStorage;
    if (s.length != _objects.count) return YES;
    for (NSUInteger i = 0; i < s.length; i++) {
        _BNToken *t = [s attribute:NSAttachmentAttributeName atIndex:i effectiveRange:NULL];
        if (![t isKindOfClass:[_BNToken class]] || ![t->object isEqual:_objects[i]]) return YES;
    }
    return NO;
}
- (NSSize)_bn_editorSizeIn:(NSSize)shown {
    NSTextView *e = [self _bn_editor];
    if (e.frame.size.width != shown.width) e.frame = NSMakeRect(0, 0, shown.width, e.frame.size.height);
    return NSMakeSize(shown.width, MAX(shown.height, NSMaxY([e.layoutManager usedRectForTextContainer:e.textContainer])));
}
- (void)_bn_takeEdited:(NSString *)text { _objects = [self _bn_objectsOf:[self _bn_editor].textStorage]; }
- (void)textDidChange:(NSNotification *)n {
    NSTextView *e = [self _bn_editor];
    NSRange r = [e.string rangeOfCharacterFromSet:self.tokenizingCharacterSet];
    while (r.location != NSNotFound) {
        NSUInteger from = r.location;
        while (from && ![e.textStorage attribute:NSAttachmentAttributeName atIndex:from - 1 effectiveRange:NULL]) from--;
        NSRange typed = NSMakeRange(from, NSMaxRange(r) - from);
        NSUInteger caret = e.selectedRange.location, before = e.textStorage.length;
        [e.textStorage replaceCharactersInRange:typed
                           withAttributedString:[self _bn_tokens:[self _bn_objectsOf:[e.textStorage attributedSubstringFromRange:typed]]]];
        caret = caret >= NSMaxRange(typed) ? caret + e.textStorage.length - before : MIN(caret, e.textStorage.length);
        e.selectedRange = NSMakeRange(caret, 0);
        r = [e.string rangeOfCharacterFromSet:self.tokenizingCharacterSet];
    }
    [super textDidChange:n];
}
@end

/* The cell's settings are its field's. */
@implementation NSTokenFieldCell (BittenTokens)
- (NSTokenField *)_bn_field { return [self.controlView isKindOfClass:[NSTokenField class]] ? (NSTokenField *)self.controlView : nil; }
- (NSTokenStyle)tokenStyle { return self._bn_field.tokenStyle; }
- (void)setTokenStyle:(NSTokenStyle)s { self._bn_field.tokenStyle = s; }
- (NSCharacterSet *)tokenizingCharacterSet {
    return self._bn_field.tokenizingCharacterSet ?: [NSTokenField defaultTokenizingCharacterSet];
}
- (void)setTokenizingCharacterSet:(NSCharacterSet *)s { self._bn_field.tokenizingCharacterSet = s; }
- (NSTimeInterval)completionDelay { return self._bn_field.completionDelay; }
- (void)setCompletionDelay:(NSTimeInterval)d { self._bn_field.completionDelay = d; }
+ (NSCharacterSet *)defaultTokenizingCharacterSet { return [NSTokenField defaultTokenizingCharacterSet]; }
+ (NSTimeInterval)defaultCompletionDelay { return 0; }
@end
