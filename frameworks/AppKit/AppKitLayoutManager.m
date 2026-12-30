/* NSLayoutManager: lines of a text storage in the first of its containers,
 * laid out when first asked for and kept until the text or the container
 * changes. There is one glyph for each character: a ligature or a
 * composed character is drawn as such, and the characters after its first
 * have no width of their own. Text runs left to right. */
#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>
#import "AppKitAssociated.h"
#import "AppKitFieldEditor.h"

CFAttributedStringRef bn_ct_string(NSAttributedString *s);
void bn_draw_line(CTLineRef line, NSAttributedString *text, CGContextRef c, const NSRect *clip);
@interface NSTextView (BittenStorageEdited)
- (void)_bn_storageEdited;
- (void)_bn_setTextStorage:(NSTextStorage *)s;
@end
@interface NSObject (BittenAttachmentCell)
- (NSSize)cellSize;
- (NSPoint)cellBaselineOffset;
- (void)drawWithFrame:(NSRect)frame inView:(NSView *)view characterIndex:(NSUInteger)i layoutManager:(NSLayoutManager *)m;
- (void)drawWithFrame:(NSRect)frame inView:(NSView *)view;
@end

/* One line. `edge` has the x of each character's left edge, and of the end. */
@interface _BNLine : NSObject {
  @public
    NSRange chars;
    CGFloat x, y, height, ascent, *edge;
}
@end
@implementation _BNLine
- (void)dealloc { free(edge); }
- (CGFloat)width { return edge[chars.length] - x; }
@end

APPKIT_EXTERN NSString *const NSStrikethroughColorAttributeName;

static BOOL is_newline(unichar c) { return c == '\n' || c == '\r' || c == 0x2028 || c == 0x2029 || c == 0x85; }

/* The room an attachment takes: x and y are its origin from the baseline, up. */
static NSRect attachment_box(NSTextAttachment *a, NSTextContainer *c, NSUInteger i) {
    id cell = a.attachmentCell;
    if ([cell respondsToSelector:@selector(cellFrameForTextContainer:proposedLineFragment:glyphPosition:characterIndex:)])
        return [cell cellFrameForTextContainer:c proposedLineFragment:NSMakeRect(0, 0, c.size.width, c.size.height)
                                 glyphPosition:NSZeroPoint characterIndex:i];
    if ([cell respondsToSelector:@selector(cellSize)]) {
        NSRect r = {NSZeroPoint, [cell cellSize]};
        if ([cell respondsToSelector:@selector(cellBaselineOffset)]) r.origin = [cell cellBaselineOffset];
        return r;
    }
    return a.bounds;
}
static CGFloat number(NSDictionary *d, NSString *key) {
    id v = d[key];
    return [v isKindOfClass:[NSNumber class]] ? [v doubleValue] : 0;
}
static NSFont *font_of(NSDictionary *d) { return d[NSFontAttributeName] ?: [NSFont systemFontOfSize:[NSFont systemFontSize]]; }

@implementation NSLayoutManager {
    __unsafe_unretained NSTextStorage *_textStorage;
    id _typesetter;
    NSMutableArray<NSTextContainer *> *_containers;
    BOOL _allowsNonContiguousLayout;
    NSMutableAttributedString *_temporary;       /* the storage's characters with the temporary attributes */
    NSMutableArray<_BNLine *> *_lines;
    CGFloat _bottom, _widest;                    /* of the lines; the extra line is below */
    CGFloat _forWidth, _forPadding;              /* what the lines were laid out for */
    NSLineBreakMode _forMode;
    NSUInteger _forLines;
    NSRect *_rects;                              /* the last rectArray… answer */
}
@synthesize usesScreenFonts = _usesScreenFonts, backgroundLayoutEnabled = _backgroundLayoutEnabled,
            usesFontLeading = _usesFontLeading, showsInvisibleCharacters = _showsInvisibleCharacters,
            showsControlCharacters = _showsControlCharacters;
- (instancetype)init {
    self = [super init];
    _containers = [NSMutableArray array];
    _backgroundLayoutEnabled = _usesFontLeading = YES;
    return self;
}
- (void)dealloc { free(_rects); }

/* ---- text and containers ---- */

- (NSTextStorage *)textStorage { return _textStorage; }
- (void)setTextStorage:(NSTextStorage *)s {
    _textStorage = s;
    _temporary = nil;
    _lines = nil;
    for (NSTextContainer *c in _containers)
        if (s) [c.textView _bn_setTextStorage:s];
}
/* Moves this layout manager, and with it its text views, to other text. */
- (void)replaceTextStorage:(NSTextStorage *)s {
    NSLayoutManager *keep = self; /* the storage holds its layout managers */
    [_textStorage removeLayoutManager:keep];
    [s addLayoutManager:keep];
}
- (id)typesetter {
    if (!_typesetter) _typesetter = [NSATSTypesetter new];
    return _typesetter;
}
- (void)setTypesetter:(id)t { _typesetter = t; }
- (NSTextView *)firstTextView {
    for (NSTextContainer *c in _containers)
        if (c.textView) return c.textView;
    return nil;
}
- (void)processEditingForTextStorage:(NSTextStorage *)s edited:(NSTextStorageEditActions)what range:(NSRange)r
                      changeInLength:(NSInteger)delta invalidatedRange:(NSRange)invalid {
    _lines = nil;
    if (_temporary && (what & NSTextStorageEditedCharacters)) {
        NSRange old = NSMakeRange(r.location, (NSUInteger)((NSInteger)r.length - delta));
        if (NSMaxRange(old) <= _temporary.length)
            [_temporary replaceCharactersInRange:old withAttributedString:[[NSAttributedString alloc]
                                                                              initWithString:[s.string substringWithRange:r]]];
        if (_temporary.length != s.length) _temporary = nil;
    }
    for (NSTextContainer *c in _containers) [c.textView _bn_storageEdited];
}
- (NSArray<NSTextContainer *> *)textContainers { return [_containers copy]; }
- (void)addTextContainer:(NSTextContainer *)c {
    [_containers addObject:c];
    c.layoutManager = self;
}
- (void)removeTextContainerAtIndex:(NSUInteger)i {
    [_containers removeObjectAtIndex:i];
    _lines = nil;
}
- (BOOL)allowsNonContiguousLayout { return _allowsNonContiguousLayout; }
- (void)setAllowsNonContiguousLayout:(BOOL)b { _allowsNonContiguousLayout = b; }

/* ---- layout ---- */

/* The advance of each character of `text`; a tab's is found when its place
 * on a line is known. */
static void advances(NSAttributedString *text, CGFloat *adv, NSTextContainer *in, NSUInteger from) {
    CFAttributedStringRef ct = bn_ct_string(text);
    CTLineRef line = CTLineCreateWithAttributedString(ct);
    CFArrayRef runs = CTLineGetGlyphRuns(line);
    NSUInteger n = text.length;
    for (CFIndex i = 0; runs && i < CFArrayGetCount(runs); i++) {
        CTRunRef run = CFArrayGetValueAtIndex(runs, i);
        const CGSize *a = CTRunGetAdvancesPtr(run);
        const CFIndex *at = CTRunGetStringIndicesPtr(run);
        for (CFIndex k = 0; a && at && k < CTRunGetGlyphCount(run); k++)
            if (at[k] >= 0 && (NSUInteger)at[k] < n) adv[at[k]] += a[k].width;
    }
    CFRelease(line);
    CFRelease(ct);
    [text enumerateAttribute:NSAttachmentAttributeName inRange:NSMakeRange(0, n) options:0
                  usingBlock:^(NSTextAttachment *a, NSRange r, BOOL *stop) {
                      if (!a) return;
                      for (NSUInteger i = r.location; i < NSMaxRange(r); i++)
                          adv[i] = [text.string characterAtIndex:i] == 0xFFFC ? attachment_box(a, in, from + i).size.width : 0;
                  }];
}
static CGFloat tab_after(CGFloat x, NSParagraphStyle *style) {
    for (NSTextTab *t in style.tabStops)
        if (t.location > x + 0.01) return t.location;
    CGFloat every = style.defaultTabInterval > 0 ? style.defaultTabInterval : 28;
    return (floor((x + 0.01) / every) + 1) * every;
}
/* How far the text of a line reaches above and below its baseline. */
static void line_height(NSAttributedString *text, NSRange r, CGFloat *ascent, CGFloat *descent, NSTextContainer *in) {
    __block CGFloat up = 0, down = 0;
    [text enumerateAttributesInRange:r options:0 usingBlock:^(NSDictionary *d, NSRange at, BOOL *stop) {
        NSTextAttachment *a = d[NSAttachmentAttributeName];
        CGFloat above, below;
        if (a) {
            NSRect box = attachment_box(a, in, at.location);
            above = NSMaxY(box);
            below = -NSMinY(box);
        } else {
            NSFont *f = font_of(d);
            above = f.ascender;
            below = -f.descender + MAX(0, f.leading);
        }
        CGFloat raised = number(d, NSBaselineOffsetAttributeName);
        up = MAX(up, above + raised);
        down = MAX(down, below - raised);
    }];
    *ascent = up;
    *descent = down;
}
/* The text itself, or a bullet for each character of a password. */
- (NSAttributedString *)_bn_text:(NSRange)r {
    NSAttributedString *text = [_textStorage attributedSubstringFromRange:r];
    if (!r.length || ![self.firstTextView _bn_isSecure]) return text;
    return [[NSAttributedString alloc] initWithString:bn_bullets(r.length) attributes:[text attributesAtIndex:0 effectiveRange:NULL]];
}
- (void)_bn_layOutParagraph:(NSRange)para in:(CGFloat)width {
    NSTextStorage *s = _textStorage;
    NSString *str = s.string;
    NSParagraphStyle *style = [s attribute:NSParagraphStyleAttributeName atIndex:para.location effectiveRange:NULL]
                                  ?: NSParagraphStyle.defaultParagraphStyle;
    CGFloat *adv = calloc(para.length, sizeof *adv);
    advances([self _bn_text:para], adv, _containers.firstObject, para.location);
    BOOL bounded = width < 1e6;
    CGFloat right = style.tailIndent > 0 ? MIN(width, style.tailIndent) : width + style.tailIndent;
    NSLineBreakMode mode = style.lineBreakMode != NSLineBreakByWordWrapping ? style.lineBreakMode : _forMode;
    BOOL wraps = bounded && (mode == NSLineBreakByWordWrapping || mode == NSLineBreakByCharWrapping);
    BOOL first = YES;
    if (para.location) _bottom += style.paragraphSpacingBefore;
    for (NSUInteger start = 0; start < para.length && !(_forLines && _lines.count >= _forLines);) {
        CGFloat left = first ? style.firstLineHeadIndent : style.headIndent, x = left;
        _BNLine *line = [_BNLine new];
        line->edge = malloc((para.length - start + 1) * sizeof(CGFloat));
        NSUInteger n = 0, end = para.length - start, space = NSNotFound;
        for (; n < end; n++) {
            unichar c = [str characterAtIndex:para.location + start + n];
            BOOL newline = is_newline(c);
            CGFloat next = newline ? x : c == '\t' ? tab_after(x, style) : x + adv[start + n];
            if (c == ' ' || c == '\t') space = n;
            if (wraps && !newline && n && next > right + 0.01 && next > x && space != n) {
                if (mode == NSLineBreakByWordWrapping && space != NSNotFound) n = space + 1;
                break;
            }
            line->edge[n] = x;
            x = next;
            if (c == '\t' && wraps && next > right && n) {      /* a tab past the end goes on the next line */
                x = line->edge[n];
                break;
            }
        }
        if (n < end && space != NSNotFound && n == space + 1) x = line->edge[n];
        line->edge[n] = x;
        line->chars = NSMakeRange(para.location + start, n);
        CGFloat ascent, descent;
        line_height(s, line->chars, &ascent, &descent, _containers.firstObject);
        CGFloat height = ceil(ascent) + ceil(descent), least = style.minimumLineHeight, most = style.maximumLineHeight;
        if (style.lineHeightMultiple > 0) least = MAX(least, height * style.lineHeightMultiple);
        if (height < least) {
            ascent += least - height;
            height = least;
        } else if (most > 0 && height > most) {
            ascent -= height - most;
            height = most;
        }
        line->ascent = ceil(ascent);
        line->y = _bottom;
        line->height = height;
        if (bounded && (style.alignment == NSTextAlignmentCenter || style.alignment == NSTextAlignmentRight)) {
            NSUInteger shown = n;
            while (shown && ([str characterAtIndex:line->chars.location + shown - 1] == ' ' ||
                             is_newline([str characterAtIndex:line->chars.location + shown - 1])))
                shown--;
            CGFloat spare = MAX(0, right - line->edge[shown]);
            if (style.alignment == NSTextAlignmentCenter) spare = floor(spare / 2);
            for (NSUInteger i = 0; i <= n; i++) line->edge[i] += spare;
            left += spare;
        }
        for (NSUInteger i = 0; i <= n; i++) line->edge[i] += _forPadding;
        line->x = left + _forPadding;
        [_lines addObject:line];
        _widest = MAX(_widest, line->edge[n]);
        _bottom += height + style.lineSpacing;
        start += n;
        first = NO;
    }
    _bottom += style.paragraphSpacing;
    free(adv);
}
- (NSArray<_BNLine *> *)_bn_lines {
    NSTextContainer *c = _containers.firstObject;
    NSTextStorage *s = _textStorage;
    CGFloat width = c.size.width, padding = c.lineFragmentPadding;
    if (_lines && width == _forWidth && padding == _forPadding && c.lineBreakMode == _forMode &&
        c.maximumNumberOfLines == _forLines)
        return _lines;
    _forWidth = width;
    _forPadding = padding;
    _forMode = c.lineBreakMode;
    _forLines = c.maximumNumberOfLines;
    _lines = [NSMutableArray array];
    _bottom = _widest = 0;
    width = width <= 0 ? 1e7 : MAX(1, width - 2 * padding);
    NSString *str = s.string;
    for (NSUInteger at = 0, n = str.length; c && at < n && !(_forLines && _lines.count >= _forLines);) {
        NSRange para = [str paragraphRangeForRange:NSMakeRange(at, 0)];
        [self _bn_layOutParagraph:para in:width];
        at = NSMaxRange(para);
    }
    return _lines;
}
/* The line a character is on; the last one for what is after the text. */
- (_BNLine *)_bn_lineOf:(NSUInteger)i {
    NSArray<_BNLine *> *lines = [self _bn_lines];
    NSUInteger lo = 0, hi = lines.count;
    while (lo + 1 < hi) {
        NSUInteger mid = (lo + hi) / 2;
        if (lines[mid]->chars.location <= i) lo = mid;
        else hi = mid;
    }
    return lines.count ? lines[lo] : nil;
}
- (void)ensureLayoutForTextContainer:(NSTextContainer *)c { [self _bn_lines]; }
- (void)ensureLayoutForCharacterRange:(NSRange)r { [self _bn_lines]; }
- (void)invalidateLayoutForCharacterRange:(NSRange)r actualCharacterRange:(NSRangePointer)actual {
    _lines = nil;
    if (actual) *actual = r;
}
- (void)invalidateDisplayForCharacterRange:(NSRange)r {
    for (NSTextContainer *c in _containers) [c.textView setNeedsDisplay:YES];
}

/* ---- glyphs and characters ---- */

- (NSUInteger)numberOfGlyphs { return _textStorage.length; }
- (NSUInteger)glyphIndexForCharacterAtIndex:(NSUInteger)i { return i; }
- (NSUInteger)characterIndexForGlyphAtIndex:(NSUInteger)i { return i; }
- (NSRange)glyphRangeForCharacterRange:(NSRange)r actualCharacterRange:(NSRangePointer)actual {
    if (actual) *actual = r;
    return r;
}
- (NSRange)characterRangeForGlyphRange:(NSRange)r actualGlyphRange:(NSRangePointer)actual {
    if (actual) *actual = r;
    return r;
}
- (NSRange)glyphRangeForTextContainer:(NSTextContainer *)c {
    _BNLine *last = c == _containers.firstObject ? [self _bn_lines].lastObject : nil;
    return NSMakeRange(0, last ? NSMaxRange(last->chars) : 0);
}
- (NSTextContainer *)textContainerForGlyphAtIndex:(NSUInteger)i effectiveRange:(NSRangePointer)range {
    NSRange all = [self glyphRangeForTextContainer:_containers.firstObject];
    if (range) *range = all;
    return NSLocationInRange(i, all) ? _containers.firstObject : nil;
}
- (NSUInteger)getGlyphs:(NSGlyph *)glyphs range:(NSRange)range {
    NSTextStorage *s = _textStorage;
    range = NSIntersectionRange(range, NSMakeRange(0, s.length));
    if (!glyphs) return range.length;
    for (NSUInteger i = range.location; i < NSMaxRange(range);) {
        NSRange run;
        NSFont *font = font_of([s attributesAtIndex:i longestEffectiveRange:&run inRange:range]);
        CTFontRef ct = CTFontCreateWithName((__bridge CFStringRef)font.fontName, font.pointSize, NULL);
        for (; i < NSMaxRange(run); i++) {
            unichar c = [s.string characterAtIndex:i];
            CGGlyph g = 0;
            if (ct) CTFontGetGlyphsForCharacters(ct, &c, &g, 1);
            glyphs[i - range.location] = c < ' ' || is_newline(c) ? NSControlGlyph : g;
        }
        if (ct) CFRelease(ct);
    }
    return range.length;
}
- (NSUInteger)getGlyphsInRange:(NSRange)range glyphs:(NSGlyph *)glyphs characterIndexes:(NSUInteger *)characters
             glyphInscriptions:(NSUInteger *)inscriptions elasticBits:(BOOL *)elastic bidiLevels:(unsigned char *)levels {
    NSUInteger n = [self getGlyphs:glyphs range:range];
    for (NSUInteger i = 0; characters && i < n; i++) characters[i] = range.location + i;
    if (inscriptions) memset(inscriptions, 0, n * sizeof *inscriptions);
    if (elastic) memset(elastic, 0, n * sizeof *elastic);
    if (levels) memset(levels, 0, n);
    return n;
}
- (NSGlyph)glyphAtIndex:(NSUInteger)i {
    NSGlyph g = NSNullGlyph;
    [self getGlyphs:&g range:NSMakeRange(i, 1)];
    return g;
}

/* ---- where things are, in the container ---- */

- (CGFloat)defaultLineHeightForFont:(NSFont *)f { return ceil(f.ascender) + ceil(-f.descender + MAX(0, f.leading)); }
- (CGFloat)defaultBaselineOffsetForFont:(NSFont *)font { return ceil(font.ascender); }
- (NSRect)lineFragmentUsedRectForGlyphAtIndex:(NSUInteger)i effectiveRange:(NSRangePointer)range {
    _BNLine *l = [self _bn_lineOf:i];
    if (range) *range = l ? l->chars : NSMakeRange(0, 0);
    return l ? NSMakeRect(l->x - _forPadding, l->y, l.width + 2 * _forPadding, l->height) : NSZeroRect;
}
- (NSRect)lineFragmentRectForGlyphAtIndex:(NSUInteger)i effectiveRange:(NSRangePointer)range {
    _BNLine *l = [self _bn_lineOf:i];
    if (range) *range = l ? l->chars : NSMakeRange(0, 0);
    return l ? NSMakeRect(0, l->y, _forWidth, l->height) : NSZeroRect;
}
- (NSRect)lineFragmentUsedRectForGlyphAtIndex:(NSUInteger)i effectiveRange:(NSRangePointer)range withoutAdditionalLayout:(BOOL)b {
    return [self lineFragmentUsedRectForGlyphAtIndex:i effectiveRange:range];
}
- (NSRect)lineFragmentRectForGlyphAtIndex:(NSUInteger)i effectiveRange:(NSRangePointer)range withoutAdditionalLayout:(BOOL)b {
    return [self lineFragmentRectForGlyphAtIndex:i effectiveRange:range];
}
/* From the origin of its line's rectangle. */
- (NSPoint)locationForGlyphAtIndex:(NSUInteger)i {
    _BNLine *l = [self _bn_lineOf:i];
    return l ? NSMakePoint(l->edge[MIN(i - l->chars.location, l->chars.length)], l->ascent) : NSZeroPoint;
}
/* The empty line after a final newline, or of an empty text. */
- (NSRect)extraLineFragmentRect {
    NSTextStorage *s = _textStorage;
    NSTextContainer *c = _containers.firstObject;
    if (!c || (s.length && !is_newline([s.string characterAtIndex:s.length - 1]))) return NSZeroRect;
    NSFont *font = s.length ? [s attribute:NSFontAttributeName atIndex:s.length - 1 effectiveRange:NULL] : c.textView.font;
    [self _bn_lines];
    return NSMakeRect(0, _bottom, _forWidth, [self defaultLineHeightForFont:font ?: [NSFont systemFontOfSize:0]]);
}
- (NSRect)extraLineFragmentUsedRect {
    NSRect r = self.extraLineFragmentRect;
    if (r.size.height > 0) r.size.width = 2 * _forPadding;
    return r;
}
- (NSTextContainer *)extraLineFragmentTextContainer { return self.extraLineFragmentRect.size.height > 0 ? _containers.firstObject : nil; }
- (NSRect)usedRectForTextContainer:(NSTextContainer *)c {
    if (c != _containers.firstObject || !_textStorage.length) return NSZeroRect;
    NSRect extra = self.extraLineFragmentRect;
    _BNLine *last = [self _bn_lines].lastObject;
    CGFloat left = _widest;
    for (_BNLine *l in _lines) left = MIN(left, l->x);
    left -= _forPadding;
    return NSMakeRect(left, 0, _widest + _forPadding - left, extra.size.height > 0 ? NSMaxY(extra) : last->y + last->height);
}
- (NSRect *)rectArrayForGlyphRange:(NSRange)r withinSelectedGlyphRange:(NSRange)selected inTextContainer:(NSTextContainer *)c
                         rectCount:(NSUInteger *)count {
    NSArray<_BNLine *> *lines = [self _bn_lines];
    NSUInteger n = 0, end = NSMaxRange(r);
    _rects = realloc(_rects, (lines.count + 1) * sizeof *_rects);
    for (_BNLine *l in lines) {
        NSUInteger from = l->chars.location, to = NSMaxRange(l->chars);
        BOOL here = r.length ? r.location < to && end > from : r.location >= from && (r.location < to || l == lines.lastObject);
        if (!here) continue;
        CGFloat x = l->edge[MIN(MAX(r.location, from) - from, l->chars.length)], right = l->edge[MIN(end, to) - from];
        /* a selection that goes on to the next line reaches the margin */
        if (selected.location != NSNotFound && NSMaxRange(selected) > to && end >= to && _forWidth < 1e6) right = _forWidth;
        _rects[n++] = NSMakeRect(x, l->y, right - x, l->height);
    }
    if (count) *count = n;
    return _rects;
}
- (NSRect *)rectArrayForCharacterRange:(NSRange)r withinSelectedCharacterRange:(NSRange)selected
                       inTextContainer:(NSTextContainer *)c rectCount:(NSUInteger *)count {
    return [self rectArrayForGlyphRange:r withinSelectedGlyphRange:selected inTextContainer:c rectCount:count];
}
- (NSRect)boundingRectForGlyphRange:(NSRange)r inTextContainer:(NSTextContainer *)c {
    NSUInteger n;
    NSRect *rects = [self rectArrayForGlyphRange:r withinSelectedGlyphRange:NSMakeRange(NSNotFound, 0) inTextContainer:c rectCount:&n];
    NSRect all = n ? rects[0] : NSZeroRect;
    for (NSUInteger i = 1; i < n; i++) {
        CGFloat x = MIN(NSMinX(all), NSMinX(rects[i])), right = MAX(NSMaxX(all), NSMaxX(rects[i]));
        all = NSMakeRect(x, NSMinY(all), right - x, NSMaxY(rects[i]) - NSMinY(all));
    }
    return all;
}
- (NSUInteger)glyphIndexForPoint:(NSPoint)p inTextContainer:(NSTextContainer *)c fractionOfDistanceThroughGlyph:(CGFloat *)fraction {
    if (fraction) *fraction = 0;
    _BNLine *l = nil;
    for (_BNLine *each in [self _bn_lines]) {
        l = each;
        if (p.y < each->y + each->height) break;
    }
    if (!l) return 0;
    NSUInteger i = 0, n = l->chars.length;
    while (i + 1 < n && l->edge[i + 1] <= p.x) i++;
    CGFloat w = l->edge[i + 1] - l->edge[i];
    if (fraction && w > 0) *fraction = MAX(0, MIN(1, (p.x - l->edge[i]) / w));
    return l->chars.location + i;
}
- (NSUInteger)glyphIndexForPoint:(NSPoint)p inTextContainer:(NSTextContainer *)c {
    return [self glyphIndexForPoint:p inTextContainer:c fractionOfDistanceThroughGlyph:NULL];
}
- (NSUInteger)characterIndexForPoint:(NSPoint)p inTextContainer:(NSTextContainer *)c
    fractionOfDistanceBetweenInsertionPoints:(CGFloat *)fraction {
    return [self glyphIndexForPoint:p inTextContainer:c fractionOfDistanceThroughGlyph:fraction];
}
- (NSRange)glyphRangeForBoundingRect:(NSRect)rect inTextContainer:(NSTextContainer *)c {
    NSRange r = NSMakeRange(0, 0);
    for (_BNLine *l in [self _bn_lines])
        if (l->y < NSMaxY(rect) && l->y + l->height > NSMinY(rect)) r = r.length ? NSUnionRange(r, l->chars) : l->chars;
    return r;
}

/* ---- temporary attributes: for drawing only ---- */

- (NSMutableAttributedString *)_bn_temporary {
    if (!_temporary) _temporary = [[NSMutableAttributedString alloc] initWithString:_textStorage.string ?: @""];
    return _temporary;
}
- (void)addTemporaryAttribute:(NSString *)name value:(id)value forCharacterRange:(NSRange)r {
    [self._bn_temporary addAttribute:name value:value range:r];
}
- (void)addTemporaryAttributes:(NSDictionary *)d forCharacterRange:(NSRange)r { [self._bn_temporary addAttributes:d range:r]; }
- (void)setTemporaryAttributes:(NSDictionary *)d forCharacterRange:(NSRange)r { [self._bn_temporary setAttributes:d range:r]; }
- (void)removeTemporaryAttribute:(NSString *)name forCharacterRange:(NSRange)r { [_temporary removeAttribute:name range:r]; }
- (NSDictionary *)temporaryAttributesAtCharacterIndex:(NSUInteger)i effectiveRange:(NSRangePointer)range {
    return [self._bn_temporary attributesAtIndex:i effectiveRange:range];
}

/* ---- drawing ---- */

- (NSAttributedString *)_bn_shown:(NSRange)r {
    NSAttributedString *plain = [self _bn_text:r];
    if (!_temporary) return plain;
    NSMutableAttributedString *s = [plain mutableCopy];
    [_temporary enumerateAttributesInRange:r options:0 usingBlock:^(NSDictionary *d, NSRange at, BOOL *stop) {
        if (d.count) [s addAttributes:d range:NSMakeRange(at.location - r.location, at.length)];
    }];
    return s;
}
- (void)drawBackgroundForGlyphRange:(NSRange)glyphs atPoint:(NSPoint)origin {
    glyphs = NSIntersectionRange(glyphs, NSMakeRange(0, _textStorage.length));
    if (!glyphs.length) return;
    [[self _bn_shown:glyphs] enumerateAttribute:NSBackgroundColorAttributeName inRange:NSMakeRange(0, glyphs.length) options:0
                                     usingBlock:^(NSColor *color, NSRange at, BOOL *stop) {
        if (!color) return;
        NSUInteger n;
        NSRect *rects = [self rectArrayForGlyphRange:NSMakeRange(glyphs.location + at.location, at.length)
                            withinSelectedGlyphRange:NSMakeRange(NSNotFound, 0) inTextContainer:self->_containers.firstObject
                                           rectCount:&n];
        [color setFill];
        for (NSUInteger i = 0; i < n; i++) NSRectFill(NSOffsetRect(rects[i], origin.x, origin.y));
    }];
}
/* The lines under and through [x, right) that a run's attributes ask for. */
static void draw_rules(NSDictionary *d, CGFloat x, CGFloat right, CGFloat baseline, CGFloat down) {
    NSFont *f = font_of(d);
    CGFloat thick = MAX(1, round(f.pointSize / 14));
    NSColor *own = d[NSForegroundColorAttributeName] ?: NSColor.labelColor;
    NSInteger under = (NSInteger)number(d, NSUnderlineStyleAttributeName), through = (NSInteger)number(d, NSStrikethroughStyleAttributeName);
    if (under) {
        [(d[NSUnderlineColorAttributeName] ?: own) setFill];
        CGFloat y = baseline + down * (1 + thick / 2);
        NSRectFill(NSMakeRect(x, y - thick / 2, right - x, thick));
        if ((under & 0xf) == 9 /* double */) NSRectFill(NSMakeRect(x, y + down * 2 * thick - thick / 2, right - x, thick));
    }
    if (through) {
        [(d[NSStrikethroughColorAttributeName] ?: own) setFill];
        NSRectFill(NSMakeRect(x, baseline - down * f.ascender * 0.3 - thick / 2, right - x, thick));
    }
}
- (void)drawGlyphsForGlyphRange:(NSRange)glyphs atPoint:(NSPoint)origin {
    NSGraphicsContext *g = NSGraphicsContext.currentContext;
    CGContextRef c = g.CGContext;
    glyphs = NSIntersectionRange(glyphs, NSMakeRange(0, _textStorage.length));
    if (!c || !glyphs.length) return;
    BOOL flipped = g.isFlipped;
    CGFloat down = flipped ? 1 : -1;
    CGContextSaveGState(c);
    for (_BNLine *l in [self _bn_lines]) {
        NSRange r = NSIntersectionRange(l->chars, glyphs);
        if (!r.length) continue;
        NSAttributedString *text = [self _bn_shown:r];
        NSString *str = text.string;
        CGFloat baseline = origin.y + l->y + l->ascent;
        CGFloat *edge = l->edge + (r.location - l->chars.location);
        [text enumerateAttributesInRange:NSMakeRange(0, r.length) options:0 usingBlock:^(NSDictionary *d, NSRange at, BOOL *stop) {
            NSTextAttachment *a = d[NSAttachmentAttributeName];
            CGFloat y = baseline - down * number(d, NSBaselineOffsetAttributeName);
            if (a) {
                NSRect box = attachment_box(a, self->_containers.firstObject, r.location + at.location);
                NSRect frame = NSMakeRect(origin.x + edge[at.location] + box.origin.x,
                                          flipped ? y - NSMaxY(box) : y + box.origin.y, box.size.width, box.size.height);
                id cell = a.attachmentCell;
                NSView *view = self->_containers.firstObject.textView;
                if ([cell respondsToSelector:@selector(drawWithFrame:inView:characterIndex:layoutManager:)])
                    [cell drawWithFrame:frame inView:view characterIndex:r.location + at.location layoutManager:self];
                else if ([cell respondsToSelector:@selector(drawWithFrame:inView:)]) [cell drawWithFrame:frame inView:view];
                else [a.image drawInRect:frame];
                return;
            }
            /* tabs and newlines are gaps between what is drawn */
            for (NSUInteger i = at.location, end = NSMaxRange(at); i < end;) {
                NSUInteger from = i;
                while (i < end && [str characterAtIndex:i] != '\t' && !is_newline([str characterAtIndex:i])) i++;
                if (i > from) {
                    NSAttributedString *part = [text attributedSubstringFromRange:NSMakeRange(from, i - from)];
                    CFAttributedStringRef ct = bn_ct_string(part);
                    CTLineRef line = CTLineCreateWithAttributedString(ct);
                    CGContextSetTextMatrix(c, CGAffineTransformMake(1, 0, 0, -down, 0, 0));
                    CGContextSetTextPosition(c, origin.x + edge[from], y);
                    bn_draw_line(line, part, c, NULL);
                    CFRelease(line);
                    CFRelease(ct);
                }
                i++;
            }
            draw_rules(d, origin.x + edge[at.location], origin.x + edge[NSMaxRange(at)], y, down);
        }];
    }
    CGContextRestoreGState(c);
}
- (NSInteger)typesetterBehavior { return [assoc(self, @selector(typesetterBehavior)) integerValue]; }
- (void)setTypesetterBehavior:(NSInteger)behavior { set_assoc(self, @selector(typesetterBehavior), @(behavior)); }
@end

@implementation NSAttributedString (BittenWords)
/* Where the word after `at` starts, or the word at or before it. */
- (NSUInteger)nextWordFromIndex:(NSUInteger)at forward:(BOOL)forward {
    NSString *s = self.string;
    NSUInteger n = s.length;
    NSMutableCharacterSet *word = [[NSCharacterSet alphanumericCharacterSet] mutableCopy];
    [word addCharactersInString:@"_"];
#define IN_WORD(i) [word characterIsMember:[s characterAtIndex:(i)]]
    at = MIN(at, n);
    if (forward) {
        while (at < n && IN_WORD(at)) at++;
        while (at < n && !IN_WORD(at)) at++;
    } else {
        while (at && !IN_WORD(at - 1)) at--;
        while (at && IN_WORD(at - 1)) at--;
    }
    return at;
}
@end
