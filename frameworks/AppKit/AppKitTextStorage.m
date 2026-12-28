/* NSTextStorage: attributed text that tells its layout managers what
 * changed. Edits between -beginEditing and -endEditing are reported once,
 * as one range. A subclass keeps its own characters and attributes and
 * calls -edited:range:changeInLength: as this class does. */

#import <AppKit/AppKit.h>

NSNotificationName const NSTextStorageWillProcessEditingNotification = @"NSTextStorageWillProcessEditingNotification";
NSNotificationName const NSTextStorageDidProcessEditingNotification = @"NSTextStorageDidProcessEditingNotification";

@implementation NSTextStorage {
    NSMutableAttributedString *_contents;
    NSMutableArray<NSLayoutManager *> *_layoutManagers;
    NSInteger _nesting, _changeInLength;
    NSTextStorageEditActions _editedMask;
    NSRange _editedRange;
    BOOL _processing;
    __weak id<NSTextStorageDelegate> _delegate;
}
static NSTextStorage *set_up(NSTextStorage *s, NSMutableAttributedString *contents) {
    s->_contents = contents;
    s->_layoutManagers = [NSMutableArray array];
    s->_editedRange = NSMakeRange(NSNotFound, 0);
    return s;
}
- (instancetype)init {
    self = [super init];
    return self ? set_up(self, [NSMutableAttributedString new]) : nil;
}
- (instancetype)initWithString:(NSString *)s { return [self initWithString:s attributes:nil]; }
- (instancetype)initWithString:(NSString *)s attributes:(NSDictionary *)attrs {
    self = [super init];
    return self ? set_up(self, [[NSMutableAttributedString alloc] initWithString:s attributes:attrs]) : nil;
}
- (instancetype)initWithAttributedString:(NSAttributedString *)a {
    self = [super init];
    return self ? set_up(self, [[NSMutableAttributedString alloc] initWithAttributedString:a]) : nil;
}
- (void)dealloc {
    for (NSLayoutManager *m in _layoutManagers) m.textStorage = nil;
}

- (NSString *)string { return _contents.string; }
- (NSDictionary *)attributesAtIndex:(NSUInteger)i effectiveRange:(NSRangePointer)range {
    return [_contents attributesAtIndex:i effectiveRange:range];
}
- (void)replaceCharactersInRange:(NSRange)range withString:(NSString *)s {
    [_contents replaceCharactersInRange:range withString:s];
    [self edited:NSTextStorageEditedCharacters range:range changeInLength:(NSInteger)s.length - (NSInteger)range.length];
}
- (void)setAttributes:(NSDictionary *)attrs range:(NSRange)range {
    [_contents setAttributes:attrs range:range];
    [self edited:NSTextStorageEditedAttributes range:range changeInLength:0];
}

- (NSArray<NSLayoutManager *> *)layoutManagers { return [_layoutManagers copy]; }
- (void)addLayoutManager:(NSLayoutManager *)m {
    if ([_layoutManagers containsObject:m]) return;
    [_layoutManagers addObject:m];
    m.textStorage = self;
}
- (void)removeLayoutManager:(NSLayoutManager *)m {
    if (![_layoutManagers containsObject:m]) return;
    m.textStorage = nil;
    [_layoutManagers removeObject:m];
}
- (id<NSTextStorageDelegate>)delegate { return _delegate; }
- (void)setDelegate:(id<NSTextStorageDelegate>)d { _delegate = d; }

- (NSTextStorageEditActions)editedMask { return _editedMask; }
- (NSRange)editedRange { return _editedRange; }
- (NSInteger)changeInLength { return _changeInLength; }
/* `range` is the range before the change; the range kept is the one after. */
- (void)edited:(NSTextStorageEditActions)mask range:(NSRange)range changeInLength:(NSInteger)delta {
    if (_editedRange.location != NSNotFound) range = NSUnionRange(_editedRange, range);
    range.length = (NSUInteger)((NSInteger)range.length + delta);
    _editedRange = range;
    _editedMask |= mask;
    _changeInLength += delta;
    if (!_nesting && !_processing) [self processEditing];
}
- (void)beginEditing { _nesting++; }
- (void)endEditing {
    if (_nesting && --_nesting) return;
    if (_editedMask && !_processing) [self processEditing];
}
/* The delegate may still change characters and attributes in the first
 * half and attributes in the second; that joins this round of editing. */
- (void)processEditing {
    _processing = YES;
    @try {
        NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
        id<NSTextStorageDelegate> d = _delegate;
        [center postNotificationName:NSTextStorageWillProcessEditingNotification object:self];
        if ([d respondsToSelector:@selector(textStorage:willProcessEditing:range:changeInLength:)])
            [d textStorage:self willProcessEditing:_editedMask range:_editedRange changeInLength:_changeInLength];
        if (!self.fixesAttributesLazily) [self fixAttributesInRange:_editedRange];
        [center postNotificationName:NSTextStorageDidProcessEditingNotification object:self];
        if ([d respondsToSelector:@selector(textStorage:didProcessEditing:range:changeInLength:)])
            [d textStorage:self didProcessEditing:_editedMask range:_editedRange changeInLength:_changeInLength];
        for (NSLayoutManager *m in self.layoutManagers)
            [m processEditingForTextStorage:self edited:_editedMask range:_editedRange changeInLength:_changeInLength
                           invalidatedRange:_editedRange];
    } @finally {
        _editedMask = 0;
        _editedRange = NSMakeRange(NSNotFound, 0);
        _changeInLength = 0;
        _processing = NO;
    }
}
- (BOOL)fixesAttributesLazily { return NO; }
- (void)invalidateAttributesInRange:(NSRange)range { [self fixAttributesInRange:range]; }
- (void)ensureAttributesAreFixedInRange:(NSRange)range {}
@end

/* A paragraph has the style of its first character, and only the
 * attachment character carries an attachment. (Fonts without a glyph for a
 * character are substituted when the text is drawn.) */
@implementation NSMutableAttributedString (NSAttributedStringAttributeFixing)
- (void)fixAttributesInRange:(NSRange)range {
    [self fixParagraphStyleAttributeInRange:range];
    [self fixAttachmentAttributeInRange:range];
}
- (void)fixParagraphStyleAttributeInRange:(NSRange)range {
    NSString *s = self.string;
    NSRange all = [s paragraphRangeForRange:range];
    for (NSUInteger i = all.location; i < NSMaxRange(all);) {
        NSRange p = [s paragraphRangeForRange:NSMakeRange(i, 0)], r;
        if (!p.length) break;
        NSParagraphStyle *style = [self attribute:NSParagraphStyleAttributeName atIndex:p.location longestEffectiveRange:&r inRange:p];
        if (r.length < p.length) {
            if (style) [self addAttribute:NSParagraphStyleAttributeName value:style range:p];
            else [self removeAttribute:NSParagraphStyleAttributeName range:p];
        }
        i = NSMaxRange(p);
    }
}
- (void)fixAttachmentAttributeInRange:(NSRange)range {
    NSString *s = self.string;
    [self enumerateAttribute:@"NSAttachment" inRange:range options:0 usingBlock:^(id v, NSRange r, BOOL *stop) {
        if (!v) return;
        for (NSUInteger i = r.location; i < NSMaxRange(r); i++)
            if ([s characterAtIndex:i] != 0xFFFC) [self removeAttribute:@"NSAttachment" range:NSMakeRange(i, 1)];
    }];
}
@end

/* There to be subclassed and given to a layout manager. The layout manager
 * lays the text out itself and never asks a typesetter object to. */
@implementation NSTypesetter
/* From the bottom of the glyph's line up to its baseline. */
- (CGFloat)baselineOffsetInLayoutManager:(NSLayoutManager *)m glyphIndex:(NSUInteger)i {
    return [m lineFragmentRectForGlyphAtIndex:i effectiveRange:NULL].size.height - [m locationForGlyphAtIndex:i].y;
}
@end
@implementation NSATSTypesetter
@end
