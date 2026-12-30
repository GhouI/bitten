/* String drawing (NSString and NSAttributedString, through CoreText) and
 * NSTextField: labels and fields that draw their string in their font and
 * colour, wrap or truncate, and size themselves to it. */

#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#import <objc/runtime.h>
#include <math.h>
#import "AppKitFieldEditor.h"
#include <stdlib.h>
#include <string.h>

bool bitten_cg_has_style(CGContextRef c); /* CoreGraphics' context.c */

/* ---- string drawing ---- */

CFAttributedStringRef bn_ct_string(NSAttributedString *s) {
    CFMutableAttributedStringRef m = CFAttributedStringCreateMutable(NULL, 0);
    CFAttributedStringReplaceString(m, CFRangeMake(0, 0), (__bridge CFStringRef)s.string);
    NSUInteger i = 0, n = s.length;
    while (i < n) {
        NSRange r;
        NSDictionary *d = [s attributesAtIndex:i effectiveRange:&r];
        NSFont *font = d[NSFontAttributeName] ?: [NSFont systemFontOfSize:[NSFont systemFontSize]];
        NSColor *color = d[NSForegroundColorAttributeName] ?: NSColor.labelColor;
        CTFontRef ct = CTFontCreateWithName((__bridge CFStringRef)font.fontName, font.pointSize, NULL);
        CFRange cr = CFRangeMake((CFIndex)r.location, (CFIndex)r.length);
        if (ct) {
            CFAttributedStringSetAttribute(m, cr, kCTFontAttributeName, ct);
            CFRelease(ct);
        }
        CFAttributedStringSetAttribute(m, cr, kCTForegroundColorAttributeName, color.CGColor);
        i = NSMaxRange(r);
    }
    return m;
}
static NSFont *first_font(NSAttributedString *s) {
    NSFont *f = s.length ? [s attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL] : nil;
    return f ?: [NSFont systemFontOfSize:[NSFont systemFontSize]];
}

/* Splits at newlines, then wraps each paragraph at word boundaries into
 * `width` (no wrapping when width <= 0) in O(N) using a single CTLine per
 * paragraph. */
static NSArray<NSAttributedString *> *lines_of(NSAttributedString *s, CGFloat width) {
    NSMutableArray *out = [NSMutableArray array];
    NSString *str = s.string;
    NSUInteger start = 0, n = str.length;
    while (start <= n) {
        NSRange nl = [str rangeOfString:@"\n" options:0 range:NSMakeRange(start, n - start)];
        NSUInteger end = nl.location == NSNotFound ? n : nl.location;
        NSAttributedString *para = [s attributedSubstringFromRange:NSMakeRange(start, end - start)];
        NSUInteger plen = para.length;
        if (width <= 0 || plen == 0) {
            [out addObject:para];
        } else {
            CFAttributedStringRef ct = bn_ct_string(para);
            CTLineRef full = CTLineCreateWithAttributedString(ct);
            double stack_adv[256];
            double *adv = plen <= 256 ? stack_adv : calloc(plen, sizeof *adv);
            if (plen <= 256) memset(stack_adv, 0, plen * sizeof *adv);
            if (adv && full) {
                CFArrayRef runs = CTLineGetGlyphRuns(full);
                CFIndex nruns = runs ? CFArrayGetCount(runs) : 0;
                for (CFIndex ri = 0; ri < nruns; ri++) {
                    CTRunRef run = (CTRunRef)CFArrayGetValueAtIndex(runs, ri);
                    CFIndex cnt = CTRunGetGlyphCount(run);
                    const CGSize *radv = CTRunGetAdvancesPtr(run);
                    const CFIndex *ridx = CTRunGetStringIndicesPtr(run);
                    if (!radv || !ridx) continue;
                    for (CFIndex k = 0; k < cnt; k++) {
                        CFIndex idx = ridx[k];
                        if (idx >= 0 && (NSUInteger)idx < plen) adv[idx] += radv[k].width;
                    }
                }
                NSString *pstr = para.string;
                NSUInteger ls = 0;
                while (ls < plen) {
                    NSUInteger best = plen, lastSpace = NSNotFound;
                    double w = 0;
                    for (NSUInteger i = ls; i < plen; i++) {
                        if ([pstr characterAtIndex:i] == ' ') lastSpace = i;
                        w += adv[i];
                        if (w > width && i > ls) {
                            best = lastSpace != NSNotFound && lastSpace > ls ? lastSpace + 1 : i;
                            break;
                        }
                    }
                    [out addObject:[para attributedSubstringFromRange:NSMakeRange(ls, best - ls)]];
                    ls = best;
                }
            } else {
                [out addObject:para];
            }
            if (adv != stack_adv) free(adv);
            if (full) CFRelease(full);
            if (ct) CFRelease(ct);
        }
        if (nl.location == NSNotFound) break;
        start = end + 1;
    }
    return out;
}
static NSSize line_size(NSAttributedString *line, CGFloat *ascent) {
    CFAttributedStringRef ct = bn_ct_string(line);
    CTLineRef l = CTLineCreateWithAttributedString(ct);
    CGFloat a = 0, d = 0, lead = 0;
    double w = CTLineGetTypographicBounds(l, &a, &d, &lead);
    CFRelease(l);
    CFRelease(ct);
    if (a == 0 && d == 0) {
        NSFont *f = first_font(line);
        a = f.ascender;
        d = -f.descender;
    }
    if (ascent) *ascent = a;
    return NSMakeSize(ceil(w), ceil(a + d + lead));
}
static NSSize text_size(NSAttributedString *s, CGFloat width, NSInteger maxLines) {
    NSArray *lines = lines_of(s, width);
    if (maxLines > 0 && (NSInteger)lines.count > maxLines) lines = [lines subarrayWithRange:NSMakeRange(0, maxLines)];
    CGFloat w = 0, h = 0;
    for (NSAttributedString *l in lines) {
        NSSize z = line_size(l, NULL);
        w = MAX(w, z.width);
        h += z.height;
    }
    return NSMakeSize(w, h);
}
static NSParagraphStyle *style_of(NSAttributedString *s) {
    return s.length ? [s attribute:NSParagraphStyleAttributeName atIndex:0 effectiveRange:NULL] : nil;
}
static BOOL truncates(NSLineBreakMode mode) {
    return mode == NSLineBreakByTruncatingHead || mode == NSLineBreakByTruncatingTail || mode == NSLineBreakByTruncatingMiddle;
}
/* As much of a line as fits in `width` around an ellipsis, which goes where
 * the mode says and looks like what it replaces. */
static NSAttributedString *truncated(NSAttributedString *line, CGFloat width, NSLineBreakMode mode) {
    NSUInteger n = line.length;
    if (!n || line_size(line, NULL).width <= width) return line;
    NSAttributedString *best = nil;
    NSUInteger lo = 0, hi = n - 1;
    while (lo <= hi) {
        NSUInteger keep = (lo + hi) / 2;
        NSUInteger head = mode == NSLineBreakByTruncatingHead ? 0 : mode == NSLineBreakByTruncatingTail ? keep : (keep + 1) / 2;
        NSRange cut = NSMakeRange(head, n - keep);
        /* Whole characters only. */
        NSRange first = [line.string rangeOfComposedCharacterSequenceAtIndex:cut.location];
        if (first.location < cut.location) cut = NSMakeRange(first.location, NSMaxRange(cut) - first.location);
        if (NSMaxRange(cut) < n) cut.length = NSMaxRange([line.string rangeOfComposedCharacterSequenceAtIndex:NSMaxRange(cut) - 1]) - cut.location;
        NSMutableAttributedString *t = [line mutableCopy];
        [t replaceCharactersInRange:cut withString:@"\u2026"];
        if (line_size(t, NULL).width <= width || !keep) {
            best = t;
            lo = keep + 1;
        } else {
            hi = keep - 1;
        }
    }
    return best;
}
/* A line at the text position, its parts with the shadows their attributes
 * ask for. The text ends at the clip, if there is one; its shadow does not. */
void bn_draw_line(CTLineRef line, NSAttributedString *text, CGContextRef c, const NSRect *clip) {
    BOOL __block shadowed = bitten_cg_has_style(c);
    [text enumerateAttribute:NSShadowAttributeName inRange:NSMakeRange(0, text.length) options:0
                  usingBlock:^(id shadow, NSRange at, BOOL *stop) { shadowed |= shadow != nil; }];
    if (!shadowed) {
        CGContextSaveGState(c);
        if (clip) CGContextClipToRect(c, *clip);
        CTLineDraw(line, c);
        CGContextRestoreGState(c);
        return;
    }
    for (id each in (__bridge NSArray *)CTLineGetGlyphRuns(line)) {
        CTRunRef run = (__bridge CTRunRef)each;
        CFIndex first = CTRunGetStringRange(run).location;
        NSShadow *shadow = first >= 0 && (NSUInteger)first < text.length
                               ? [text attribute:NSShadowAttributeName atIndex:(NSUInteger)first effectiveRange:NULL] : nil;
        CGContextSaveGState(c);
        if (shadow) CGContextSetShadowWithColor(c, shadow.shadowOffset, shadow.shadowBlurRadius, shadow.shadowColor.CGColor);
        CGContextBeginTransparencyLayer(c, NULL);
        if (clip) CGContextClipToRect(c, *clip);
        CTRunDraw(run, c, CFRangeMake(0, 0));
        CGContextEndTransparencyLayer(c);
        CGContextRestoreGState(c);
    }
}
/* Draws lines from the top of `rect`, in the current context's
 * orientation, shaping each output line once. */
static void draw_text_aligned(NSAttributedString *s, NSRect rect, NSInteger maxLines, BOOL wrap, NSTextAlignment al) {
    NSGraphicsContext *g = [NSGraphicsContext currentContext];
    CGContextRef c = g.CGContext;
    if (!c) return;
    BOOL flipped = g.isFlipped;
    NSArray *lines = lines_of(s, wrap ? rect.size.width : 0);
    if (maxLines > 0 && (NSInteger)lines.count > maxLines) lines = [lines subarrayWithRange:NSMakeRange(0, maxLines)];
    CGFloat y = flipped ? NSMinY(rect) : NSMaxY(rect);
    CGContextSaveGState(c);
    for (NSAttributedString *l in lines) {
        CFAttributedStringRef ct = bn_ct_string(l);
        CTLineRef line = CTLineCreateWithAttributedString(ct);
        CGFloat a = 0, d = 0, lead = 0;
        double lw = CTLineGetTypographicBounds(line, &a, &d, &lead);
        if (a == 0 && d == 0) {
            NSFont *f = first_font(l);
            a = f.ascender;
            d = -f.descender;
        }
        CGFloat h = ceil(a + d + lead);
        CGFloat x = NSMinX(rect);
        if (al == NSTextAlignmentCenter) x += MAX(0, (rect.size.width - ceil(lw)) / 2);
        else if (al == NSTextAlignmentRight) x += MAX(0, rect.size.width - ceil(lw));
        CGFloat baseline = flipped ? y + a : y - a;
        CGContextSetTextMatrix(c, flipped ? CGAffineTransformMake(1, 0, 0, -1, 0, 0) : CGAffineTransformIdentity);
        CGContextSetTextPosition(c, x, baseline);
        bn_draw_line(line, l, c, &rect);
        CFRelease(line);
        CFRelease(ct);
        y += flipped ? h : -h;
    }
    CGContextRestoreGState(c);
}
static void draw_text(NSAttributedString *s, NSRect rect, NSInteger maxLines, BOOL wrap) {
    draw_text_aligned(s, rect, maxLines, wrap, NSTextAlignmentLeft);
}
/* Each paragraph as its style asks: aligned, and wrapped, clipped or truncated. */
static void draw_styled(NSAttributedString *s, NSRect rect) {
    NSParagraphStyle *style = style_of(s);
    if (!style || (style.alignment == NSTextAlignmentLeft && style.lineBreakMode == NSLineBreakByWordWrapping)) {
        draw_text(s, rect, 0, YES);
        return;
    }
    BOOL wraps = style.lineBreakMode == NSLineBreakByWordWrapping || style.lineBreakMode == NSLineBreakByCharWrapping;
    if (truncates(style.lineBreakMode)) {
        NSMutableAttributedString *whole = [NSMutableAttributedString new];
        for (NSAttributedString *line in lines_of(s, 0)) {
            if (whole.length) [whole appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n"]];
            [whole appendAttributedString:truncated(line, rect.size.width, style.lineBreakMode)];
        }
        s = whole;
    }
    draw_text_aligned(s, rect, 0, wraps, style.alignment);
}

@implementation NSAttributedString (NSStringDrawing)
- (NSSize)size { return text_size(self, 0, 0); }
- (void)drawAtPoint:(NSPoint)p {
    NSSize s = self.size;
    BOOL flipped = [NSGraphicsContext currentContext].isFlipped;
    draw_text(self, NSMakeRect(p.x, flipped ? p.y : p.y, s.width + 1, s.height), 0, NO);
}
- (void)drawInRect:(NSRect)r { draw_styled(self, r); }
- (NSRect)boundingRectWithSize:(NSSize)size options:(NSStringDrawingOptions)options context:(id)context {
    NSSize s = text_size(self, (options & NSStringDrawingUsesLineFragmentOrigin) ? size.width : 0, 0);
    return NSMakeRect(0, 0, s.width, s.height);
}
@end

@implementation NSString (NSStringDrawing)
- (NSSize)sizeWithAttributes:(NSDictionary *)attrs {
    return [[NSAttributedString alloc] initWithString:self attributes:attrs].size;
}
- (void)drawAtPoint:(NSPoint)p withAttributes:(NSDictionary *)attrs {
    [[[NSAttributedString alloc] initWithString:self attributes:attrs] drawAtPoint:p];
}
- (void)drawInRect:(NSRect)r withAttributes:(NSDictionary *)attrs {
    [[[NSAttributedString alloc] initWithString:self attributes:attrs] drawInRect:r];
}
- (NSRect)boundingRectWithSize:(NSSize)size options:(NSStringDrawingOptions)options attributes:(NSDictionary *)attrs
                       context:(id)context {
    return [[[NSAttributedString alloc] initWithString:self attributes:attrs] boundingRectWithSize:size
                                                                                             options:options
                                                                                             context:context];
}
@end

/* ---- NSControl state shared by its subclasses ---- */

@implementation NSControl (BittenText)
- (NSTextAlignment)alignment { return [objc_getAssociatedObject(self, @selector(alignment)) integerValue]; }
- (void)setAlignment:(NSTextAlignment)a {
    objc_setAssociatedObject(self, @selector(alignment), @(a), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    self.needsDisplay = YES;
}
- (NSLineBreakMode)lineBreakMode {
    NSNumber *n = objc_getAssociatedObject(self, @selector(lineBreakMode));
    return n ? n.integerValue : NSLineBreakByWordWrapping;
}
- (void)setLineBreakMode:(NSLineBreakMode)m {
    objc_setAssociatedObject(self, @selector(lineBreakMode), @(m), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (NSInteger)selectedTag { return self.tag; }
- (BOOL)usesSingleLineMode { return ((NSCell *)self.cell).usesSingleLineMode; }
- (void)setUsesSingleLineMode:(BOOL)b { ((NSCell *)self.cell).usesSingleLineMode = b; }
- (NSControlSize)controlSize { return [objc_getAssociatedObject(self, @selector(controlSize)) integerValue]; }
- (void)setControlSize:(NSControlSize)s {
    objc_setAssociatedObject(self, @selector(controlSize), @(s), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (BOOL)isHighlighted { return [objc_getAssociatedObject(self, @selector(isHighlighted)) boolValue]; }
- (void)setHighlighted:(BOOL)h {
    objc_setAssociatedObject(self, @selector(isHighlighted), @(h), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (NSInteger)tag { return [objc_getAssociatedObject(self, @selector(tag)) integerValue]; }
- (void)setTag:(NSInteger)t { objc_setAssociatedObject(self, @selector(tag), @(t), OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (NSAttributedString *)attributedStringValue {
    return [[NSAttributedString alloc] initWithString:self.stringValue attributes:@{NSFontAttributeName : self.font}];
}
- (void)setAttributedStringValue:(NSAttributedString *)a { self.stringValue = a.string ?: @""; }
- (BOOL)sendAction:(SEL)action to:(id)target {
    if (![self isKindOfClass:[NSTextField class]] && ![self isKindOfClass:[NSTableView class]]) [self _bn_pushBindings];
    return action ? [NSApp sendAction:action to:target from:self] : NO;
}
- (void)sizeToFit {
    NSSize s = self.fittingSize;
    NSRect f = self.frame;
    f.size = s;
    self.frame = f;
}
- (NSText *)currentEditor { return nil; }
- (void)validateEditing {}
- (BOOL)abortEditing { return NO; }
- (BOOL)refusesFirstResponder { return [objc_getAssociatedObject(self, @selector(refusesFirstResponder)) boolValue]; }
- (void)setRefusesFirstResponder:(BOOL)b {
    objc_setAssociatedObject(self, @selector(refusesFirstResponder), @(b), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end

@interface NSButton (BittenCheck)
- (BOOL)_bn_isCheck;
@end
@interface NSSlider (BittenVertical)
- (BOOL)isVertical;
@end
@interface NSDatePicker : NSControl
@end
/* How firmly each kind of view keeps to its own size until it is told
 * otherwise, across and down: Interface Builder leaves these out of a nib. */
static NSSize default_hugging(NSView *v) {
    const NSSize none = {250, 250}, height = {250, 750}, both = {750, 750};
    if ([v isKindOfClass:[NSPopUpButton class]]) return height;
    if ([v isKindOfClass:[NSButton class]]) {
        NSButton *button = (NSButton *)v;
        if (button._bn_isCheck) return none;
        switch (button.bezelStyle) {
        case NSBezelStyleHelpButton: return both;
        case NSBezelStylePush: case NSBezelStyleToolbar: case NSBezelStyleAccessoryBarAction: case NSBezelStyleAccessoryBar:
        case NSBezelStylePushDisclosure: case NSBezelStyleBadge: return height;
        default: return none;
        }
    }
    if ([v isKindOfClass:[NSStepper class]]) return both;
    if ([v isKindOfClass:[NSSlider class]] && ((NSSlider *)v).isVertical) return NSMakeSize(750, 250);
    return [v isKindOfClass:[NSTextField class]] || [v isKindOfClass:[NSSlider class]] || [v isKindOfClass:[NSScroller class]] ||
                   [v isKindOfClass:[NSSegmentedControl class]] || [v isKindOfClass:[NSProgressIndicator class]] ||
                   [v isKindOfClass:[NSDatePicker class]] || [v isKindOfClass:[NSPathControl class]] ? height : none;
}
@implementation NSView (BittenLayoutPriority)
- (NSLayoutPriority)contentHuggingPriorityForOrientation:(NSLayoutConstraintOrientation)o {
    NSNumber *n = objc_getAssociatedObject(self, o ? @selector(setContentHuggingPriority:forOrientation:)
                                                   : @selector(contentHuggingPriorityForOrientation:));
    if (n) return n.floatValue;
    NSSize hugging = default_hugging(self);
    return o ? hugging.height : hugging.width;
}
- (void)setContentHuggingPriority:(NSLayoutPriority)p forOrientation:(NSLayoutConstraintOrientation)o {
    objc_setAssociatedObject(self, o ? @selector(setContentHuggingPriority:forOrientation:)
                                     : @selector(contentHuggingPriorityForOrientation:),
                             @(p), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (NSLayoutPriority)contentCompressionResistancePriorityForOrientation:(NSLayoutConstraintOrientation)o {
    NSNumber *n = objc_getAssociatedObject(self, o ? @selector(setContentCompressionResistancePriority:forOrientation:)
                                                   : @selector(contentCompressionResistancePriorityForOrientation:));
    return n ? n.floatValue : 750;
}
- (void)setContentCompressionResistancePriority:(NSLayoutPriority)p forOrientation:(NSLayoutConstraintOrientation)o {
    objc_setAssociatedObject(self, o ? @selector(setContentCompressionResistancePriority:forOrientation:)
                                     : @selector(contentCompressionResistancePriorityForOrientation:),
                             @(p), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end

/* ---- NSTextField ---- */

@interface NSControl (BittenExistingCell)
- (id)_bn_existingCell;
@end

@implementation NSTextField {
    NSColor *_textColor, *_backgroundColor;
    BOOL _editable, _selectable, _bordered, _bezeled, _drawsBackground, _singleLine, _truncatesLast, _wraps;
    NSInteger _maxLines;
    NSString *_placeholder;
    NSAttributedString *_placeholderAttributed, *_attributed;
    BOOL _onSelection;
    CGFloat _preferredMaxWidth, _givenWidth;
    NSTextFieldBezelStyle _bezelStyle;
    __weak id<NSTextFieldDelegate> _delegate;
}
+ (instancetype)labelWithString:(NSString *)s {
    NSTextField *t = [[self alloc] initWithFrame:NSZeroRect];
    t.stringValue = s ?: @"";
    t.editable = NO;
    t.selectable = NO;
    t.bezeled = NO;
    t.bordered = NO;
    t.drawsBackground = NO;
    t.lineBreakMode = NSLineBreakByClipping;
    t.maximumNumberOfLines = 1;
    [t sizeToFit];
    return t;
}
+ (instancetype)wrappingLabelWithString:(NSString *)s {
    NSTextField *t = [self labelWithString:s];
    t.lineBreakMode = NSLineBreakByWordWrapping;
    t.maximumNumberOfLines = 0;
    t.selectable = YES;
    return t;
}
+ (instancetype)labelWithAttributedString:(NSAttributedString *)a {
    NSTextField *t = [self labelWithString:a.string];
    t.attributedStringValue = a;
    [t sizeToFit];
    return t;
}
+ (instancetype)textFieldWithString:(NSString *)s {
    NSTextField *t = [[self alloc] initWithFrame:NSZeroRect];
    t.stringValue = s ?: @"";
    [t sizeToFit];
    return t;
}
- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    /* bezeled, not bordered: the two are exclusive, as in AppKit */
    _editable = _selectable = _bezeled = _drawsBackground = YES;
    _backgroundColor = NSColor.textBackgroundColor;
    _wraps = YES;
    return self;
}
- (NSColor *)textColor { return _textColor ?: NSColor.labelColor; }
- (void)setTextColor:(NSColor *)c {
    _textColor = c;
    self.needsDisplay = YES;
}
- (NSColor *)backgroundColor { return _backgroundColor; }
- (void)setBackgroundColor:(NSColor *)c { _backgroundColor = c; }
- (BOOL)isEditable { return _editable; }
- (void)setEditable:(BOOL)b { _editable = b; }
- (BOOL)isSelectable { return _selectable; }
- (void)setSelectable:(BOOL)b { _selectable = b; }
- (BOOL)isBordered { return _bordered; }
- (void)setBordered:(BOOL)b {
    /* the two are one choice: this takes a bezel away even for NO */
    _bordered = b;
    _bezeled = NO;
    id c = [self _bn_existingCell];
    if ([c isKindOfClass:[NSTextFieldCell class]] && ((NSTextFieldCell *)c).isBordered != b)
        ((NSTextFieldCell *)c).bordered = b;
    self.needsDisplay = YES;
}
- (BOOL)isBezeled { return _bezeled; }
- (void)setBezeled:(BOOL)b {
    _bezeled = b;
    if (b) _bordered = NO;
    id c = [self _bn_existingCell];
    if ([c isKindOfClass:[NSTextFieldCell class]] && ((NSTextFieldCell *)c).isBezeled != b)
        ((NSTextFieldCell *)c).bezeled = b;
    self.needsDisplay = YES;
}
- (NSTextFieldBezelStyle)bezelStyle { return _bezelStyle; }
- (void)setBezelStyle:(NSTextFieldBezelStyle)s {
    _bezelStyle = s;
    id c = [self _bn_existingCell];
    if ([c isKindOfClass:[NSTextFieldCell class]] && ((NSTextFieldCell *)c).bezelStyle != s)
        ((NSTextFieldCell *)c).bezelStyle = s;
    self.needsDisplay = YES;
}
- (BOOL)drawsBackground { return _drawsBackground; }
- (void)setDrawsBackground:(BOOL)b { _drawsBackground = b; }
- (NSInteger)maximumNumberOfLines { return _maxLines; }
- (void)setMaximumNumberOfLines:(NSInteger)n { _maxLines = n; }
- (BOOL)usesSingleLineMode { return _singleLine; }
- (void)setUsesSingleLineMode:(BOOL)b { _singleLine = b; }
- (BOOL)truncatesLastVisibleLine { return _truncatesLast; }
- (void)setTruncatesLastVisibleLine:(BOOL)b { _truncatesLast = b; }
- (BOOL)wraps { return _wraps; }
- (void)setWraps:(BOOL)b { _wraps = b; }
- (void)setScrollable:(BOOL)b {}
- (void)setAllowsDefaultTighteningForTruncation:(BOOL)b {}
- (void)setImportsGraphics:(BOOL)b {}
- (void)setAllowsEditingTextAttributes:(BOOL)b {}
- (NSString *)placeholderString { return _placeholder; }
- (void)setPlaceholderString:(NSString *)s { _placeholder = [s copy]; }
- (NSAttributedString *)placeholderAttributedString { return _placeholderAttributed; }
- (void)setPlaceholderAttributedString:(NSAttributedString *)a { _placeholderAttributed = [a copy]; }
/* What an empty field shows where the program gave it nothing to show. */
- (NSString *)_bn_shownPlaceholder { return _placeholder; }
- (CGFloat)preferredMaxLayoutWidth { return _preferredMaxWidth; }
- (void)setPreferredMaxLayoutWidth:(CGFloat)w { _preferredMaxWidth = w; }
- (id<NSTextFieldDelegate>)delegate { return _delegate; }
- (void)setDelegate:(id<NSTextFieldDelegate>)d { _delegate = d; }
/* While it is edited, a field's text is its editor's. */
- (NSString *)stringValue {
    NSTextView *e = [self _bn_editor];
    return e ? [e.string copy] : [super stringValue];
}
- (void)setStringValue:(NSString *)s {
    _attributed = nil;
    [super setStringValue:s];
    [self _bn_showInEditor:s];
}
/* What has been typed so far counts; until then the value is the one set. */
- (id)objectValue {
    if (![self _bn_isEdited]) return [super objectValue];
    NSString *typed = self.stringValue;
    id value = nil, f = self.formatter;
    if ([f respondsToSelector:@selector(getObjectValue:forString:errorDescription:)] &&
        [f getObjectValue:&value forString:typed errorDescription:NULL] && value)
        return value;
    return typed;
}
- (NSAttributedString *)attributedStringValue {
    return _attributed && ![self _bn_isEdited] ? _attributed : [[NSAttributedString alloc] initWithString:self.stringValue
                                                          attributes:@{NSFontAttributeName : self.font,
                                                                       NSForegroundColorAttributeName : [self _bn_drawnColor]}];
}
/* The text to show: with the field's font and colour where it brings none. */
- (NSAttributedString *)_bn_shownString {
    return bn_dressed(self.attributedStringValue, @{NSFontAttributeName : self.font, NSForegroundColorAttributeName : [self _bn_drawnColor]});
}
- (NSColor *)_bn_drawnColor {
    return _onSelection && bn_is_text_color(self.textColor) ? [NSColor alternateSelectedControlTextColor] : self.textColor;
}
- (void)_bn_setOnSelection:(BOOL)b {
    if (b == _onSelection) return;
    _onSelection = b;
    self.needsDisplay = YES;
}
- (void)setAttributedStringValue:(NSAttributedString *)a {
    [super setStringValue:a.string ?: @""];
    _attributed = [a copy];
    [self _bn_showInEditor:a.string];
    self.needsDisplay = YES;
}
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstResponder { return (_editable || _selectable) && self.isEnabled; }
- (NSEdgeInsets)_bn_insets {
    return (_bezeled || _bordered) ? NSEdgeInsetsMake(3, 4, 3, 4) : NSEdgeInsetsMake(0, 2, 0, 2);
}
- (BOOL)_bn_wraps { return !_singleLine && _maxLines != 1 && self.lineBreakMode == NSLineBreakByWordWrapping; }
- (NSSize)intrinsicContentSize {
    NSSize s = [self _bn_sizeInWidth:_preferredMaxWidth];
    if (_preferredMaxWidth <= 0 && _givenWidth > 0 && _givenWidth < s.width && self._bn_wraps)
        s.height = [self _bn_sizeInWidth:_givenWidth].height;
    return s;
}
/* The width layout gives a field that wraps and was not told where: it is
 * as tall as its text is in that width. YES when that is another height. */
- (BOOL)_bn_laidOutInWidth:(CGFloat)width {
    if (_preferredMaxWidth > 0 || width <= 0 || fabs(width - _givenWidth) < 0.5 || !self._bn_wraps) return NO;
    CGFloat was = self.intrinsicContentSize.height;
    _givenWidth = width;
    return fabs(self.intrinsicContentSize.height - was) > 0.5;
}
/* The size its text needs, wrapped to `width` when the field wraps (any
 * width when it is 0). */
- (NSSize)_bn_sizeInWidth:(CGFloat)width {
    NSEdgeInsets e = self._bn_insets;
    CGFloat w = self._bn_wraps && width > 0 ? MAX(1, width - e.left - e.right) : 0;
    NSAttributedString *a = self._bn_shownString;
    if (!a.length && _placeholder) a = [[NSAttributedString alloc] initWithString:_placeholder
                                                                       attributes:@{NSFontAttributeName : self.font}];
    NSSize s = text_size(a, w, _maxLines);
    if (s.height == 0) s.height = ceil(self.font.ascender - self.font.descender);
    return NSMakeSize(s.width + e.left + e.right, s.height + e.top + e.bottom);
}
- (NSSize)fittingSize { return self.intrinsicContentSize; }
- (void)drawRect:(NSRect)dirty {
    NSRect b = self.bounds;
    NSBezierPath *rounded = nil;
    if (_bezeled && self.bezelStyle == NSTextFieldRoundedBezel) {
        NSRect outline = NSInsetRect(b, 0.5, 0.5);
        if (outline.size.width > 0 && outline.size.height > 0) {
            CGFloat r = MAX(0, MIN(5, MIN(outline.size.width, outline.size.height) / 2));
            rounded = [NSBezierPath bezierPathWithRoundedRect:outline xRadius:r yRadius:r];
        }
    }
    if (_drawsBackground && _backgroundColor) {
        [_backgroundColor setFill];
        if (rounded) [rounded fill];
        else NSRectFill(b);
    }
    if (rounded) {
        [NSColor.separatorColor setStroke];
        rounded.lineWidth = 1;
        [rounded stroke];
    } else if (_bezeled || _bordered) {
        [NSColor.separatorColor setFill];
        NSFrameRect(b);
    }
    if ([self _bn_editor].string.length) return;
    NSEdgeInsets e = self._bn_insets;
    NSRect r = NSMakeRect(e.left, e.top, b.size.width - e.left - e.right, b.size.height - e.top - e.bottom);
    NSAttributedString *a = self._bn_shownString;
    if (!a.length) {
        NSString *placeholder = self._bn_shownPlaceholder;
        a = _placeholderAttributed;
        if (!a && placeholder)
            a = [[NSAttributedString alloc] initWithString:placeholder
                                                attributes:@{NSFontAttributeName : self.font,
                                                             NSForegroundColorAttributeName : NSColor.placeholderTextColor}];
    }
    if (!a.length) return;
    if ([self isKindOfClass:[NSSecureTextField class]] && self.stringValue.length)
        a = [[NSAttributedString alloc] initWithString:bn_bullets(self.stringValue.length)
                                            attributes:[a attributesAtIndex:0 effectiveRange:NULL]];
    [self _bn_drawText:a inRect:r];
}
- (void)_bn_drawText:(NSAttributedString *)text inRect:(NSRect)rect {
    draw_text_aligned(text, rect, _maxLines, self._bn_wraps, self.alignment);
}
@end
