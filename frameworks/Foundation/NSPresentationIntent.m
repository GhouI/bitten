/* NSPresentationIntent, and attributed strings from Markdown. The parser is
 * swift/Markdown.swift; what it made comes back with these objects as the
 * blocks. */
#import "FoundationInternal.h"

NSAttributedStringKey const NSImageURLAttributeName = @"NSImageURL";

@implementation NSPresentationIntent {
  @public
    NSPresentationIntentKind _kind;
    NSPresentationIntent *_parent;
    NSInteger _identity, _number; /* a level, ordinal, column or row, or how many columns */
    NSString *_hint;
    NSArray<NSNumber *> *_alignments;
}
static NSPresentationIntent *intent(NSPresentationIntentKind kind, NSInteger identity, NSInteger number, NSPresentationIntent *parent) {
    NSPresentationIntent *i = [NSPresentationIntent new];
    i->_kind = kind;
    i->_identity = identity;
    i->_number = number;
    i->_parent = parent;
    return i;
}
+ (NSPresentationIntent *)paragraphIntentWithIdentity:(NSInteger)identity nestedInsideIntent:(NSPresentationIntent *)parent {
    return intent(NSPresentationIntentKindParagraph, identity, 0, parent);
}
+ (NSPresentationIntent *)headerIntentWithIdentity:(NSInteger)identity level:(NSInteger)level nestedInsideIntent:(NSPresentationIntent *)parent {
    return intent(NSPresentationIntentKindHeader, identity, level, parent);
}
+ (NSPresentationIntent *)codeBlockIntentWithIdentity:(NSInteger)identity languageHint:(NSString *)hint
                                   nestedInsideIntent:(NSPresentationIntent *)parent {
    NSPresentationIntent *i = intent(NSPresentationIntentKindCodeBlock, identity, 0, parent);
    i->_hint = [hint copy];
    return i;
}
+ (NSPresentationIntent *)thematicBreakIntentWithIdentity:(NSInteger)identity nestedInsideIntent:(NSPresentationIntent *)parent {
    return intent(NSPresentationIntentKindThematicBreak, identity, 0, parent);
}
+ (NSPresentationIntent *)orderedListIntentWithIdentity:(NSInteger)identity nestedInsideIntent:(NSPresentationIntent *)parent {
    return intent(NSPresentationIntentKindOrderedList, identity, 0, parent);
}
+ (NSPresentationIntent *)unorderedListIntentWithIdentity:(NSInteger)identity nestedInsideIntent:(NSPresentationIntent *)parent {
    return intent(NSPresentationIntentKindUnorderedList, identity, 0, parent);
}
+ (NSPresentationIntent *)listItemIntentWithIdentity:(NSInteger)identity ordinal:(NSInteger)ordinal nestedInsideIntent:(NSPresentationIntent *)parent {
    return intent(NSPresentationIntentKindListItem, identity, ordinal, parent);
}
+ (NSPresentationIntent *)blockQuoteIntentWithIdentity:(NSInteger)identity nestedInsideIntent:(NSPresentationIntent *)parent {
    return intent(NSPresentationIntentKindBlockQuote, identity, 0, parent);
}
+ (NSPresentationIntent *)tableIntentWithIdentity:(NSInteger)identity columnCount:(NSInteger)count alignments:(NSArray<NSNumber *> *)alignments
                               nestedInsideIntent:(NSPresentationIntent *)parent {
    NSPresentationIntent *i = intent(NSPresentationIntentKindTable, identity, count, parent);
    i->_alignments = [alignments copy];
    return i;
}
+ (NSPresentationIntent *)tableHeaderRowIntentWithIdentity:(NSInteger)identity nestedInsideIntent:(NSPresentationIntent *)parent {
    return intent(NSPresentationIntentKindTableHeaderRow, identity, 0, parent);
}
+ (NSPresentationIntent *)tableRowIntentWithIdentity:(NSInteger)identity row:(NSInteger)row nestedInsideIntent:(NSPresentationIntent *)parent {
    return intent(NSPresentationIntentKindTableRow, identity, row, parent);
}
+ (NSPresentationIntent *)tableCellIntentWithIdentity:(NSInteger)identity column:(NSInteger)column nestedInsideIntent:(NSPresentationIntent *)parent {
    return intent(NSPresentationIntentKindTableCell, identity, column, parent);
}
- (NSPresentationIntentKind)intentKind { return _kind; }
- (NSPresentationIntent *)parentIntent { return _parent; }
- (NSInteger)identity { return _identity; }
/* What does not belong to the kind is 0 or nil. */
- (NSInteger)ordinal { return _kind == NSPresentationIntentKindListItem ? _number : 0; }
- (NSInteger)headerLevel { return _kind == NSPresentationIntentKindHeader ? _number : 0; }
- (NSInteger)columnCount { return _kind == NSPresentationIntentKindTable ? _number : 0; }
- (NSInteger)column { return _kind == NSPresentationIntentKindTableCell ? _number : 0; }
- (NSInteger)row { return _kind == NSPresentationIntentKindTableRow ? _number : 0; }
- (NSArray<NSNumber *> *)columnAlignments { return _alignments; }
- (NSString *)languageHint { return _hint; }
/* How many lists and quotes it is in. */
- (NSInteger)indentationLevel {
    NSInteger n = 0;
    for (NSPresentationIntent *i = _parent; i; i = i->_parent)
        n += i->_kind == NSPresentationIntentKindOrderedList || i->_kind == NSPresentationIntentKindUnorderedList ||
             i->_kind == NSPresentationIntentKindBlockQuote;
    return n;
}
static BOOL alike(NSPresentationIntent *a, NSPresentationIntent *b, BOOL identities) {
    for (; a && b; a = a->_parent, b = b->_parent) {
        if (a == b) return YES;
        if (a->_kind != b->_kind || a->_number != b->_number || (identities && a->_identity != b->_identity) ||
            (a->_hint != b->_hint && ![a->_hint isEqual:b->_hint]) ||
            (a->_alignments != b->_alignments && ![a->_alignments isEqual:b->_alignments]))
            return NO;
    }
    return a == b;
}
- (BOOL)isEquivalentToPresentationIntent:(NSPresentationIntent *)other { return other && alike(self, other, NO); }
- (BOOL)isEqual:(id)other { return [other isKindOfClass:[NSPresentationIntent class]] && alike(self, other, YES); }
- (NSUInteger)hash { return (NSUInteger)_identity * 31 + (NSUInteger)_kind; }
- (id)copyWithZone:(NSZone *)zone { return self; }
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeInteger:_kind forKey:@"kind"];
    [coder encodeInteger:_identity forKey:@"identity"];
    [coder encodeInteger:_number forKey:@"number"];
    [coder encodeObject:_hint forKey:@"languageHint"];
    [coder encodeObject:_alignments forKey:@"alignments"];
    [coder encodeObject:_parent forKey:@"parent"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super init])) {
        _kind = [coder decodeIntegerForKey:@"kind"];
        _identity = [coder decodeIntegerForKey:@"identity"];
        _number = [coder decodeIntegerForKey:@"number"];
        _hint = [coder decodeObjectOfClass:[NSString class] forKey:@"languageHint"];
        _alignments = [coder decodeObjectOfClasses:[NSSet setWithObjects:[NSArray class], [NSNumber class], nil] forKey:@"alignments"];
        _parent = [coder decodeObjectOfClass:[NSPresentationIntent class] forKey:@"parent"];
    }
    return self;
}
- (NSString *)description {
    static const char *const names[] = {"Paragraph", "Header", "OrderedList", "UnorderedList", "ListItem", "CodeBlock", "BlockQuote",
                                        "ThematicBreak", "Table", "TableHeaderRow", "TableRow", "TableCell"};
    NSString *own = [NSString stringWithFormat:@"[%s (id %ld)]", _kind >= 0 && _kind < 12 ? names[_kind] : "?", (long)_identity];
    return _parent ? [own stringByAppendingFormat:@" in %@", _parent] : own;
}
@end

/* For swift/AttributedString.swift, which has the blocks as values. */
NSPresentationIntent *_bn_presentation_intent(NSInteger kind, NSInteger identity, NSInteger number, NSString *hint,
                                              NSArray<NSNumber *> *alignments, NSPresentationIntent *parent) __attribute__((ns_returns_retained));
NSPresentationIntent *_bn_presentation_intent(NSInteger kind, NSInteger identity, NSInteger number, NSString *hint,
                                              NSArray<NSNumber *> *alignments, NSPresentationIntent *parent) {
    NSPresentationIntent *i = intent(kind, identity, number, parent);
    i->_hint = [hint copy];
    i->_alignments = [alignments copy];
    return i;
}

@implementation NSAttributedStringMarkdownParsingOptions
- (id)copyWithZone:(NSZone *)zone {
    NSAttributedStringMarkdownParsingOptions *c = [[self class] new];
    c.allowsExtendedAttributes = self.allowsExtendedAttributes;
    c.interpretedSyntax = self.interpretedSyntax;
    c.failurePolicy = self.failurePolicy;
    c.languageCode = self.languageCode;
    c.appliesSourcePositionAttributes = self.appliesSourcePositionAttributes;
    return c;
}
@end

/* swift/Markdown.swift; absent from a build without the Swift compiler. */
extern NSAttributedString *_bn_markdown(NSString *text, NSInteger syntax, NSString *language, NSURL *base) __attribute__((weak_import)) __attribute__((ns_returns_retained));

@implementation NSAttributedString (NSAttributedStringCreateFromMarkdown)
- (instancetype)initWithMarkdownString:(NSString *)text options:(NSAttributedStringMarkdownParsingOptions *)options
                               baseURL:(NSURL *)base error:(NSError **)error {
    if (!text) [NSException raise:NSInvalidArgumentException format:@"-[NSAttributedString %@]: nil string", NSStringFromSelector(_cmd)];
    NSAttributedString *made = _bn_markdown ? _bn_markdown(text, options.interpretedSyntax, options.languageCode, base) : nil;
    if (!made && error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFeatureUnsupportedError userInfo:nil];
    return made ? [self initWithAttributedString:made] : nil;
}
- (instancetype)initWithMarkdown:(NSData *)markdown options:(NSAttributedStringMarkdownParsingOptions *)options
                         baseURL:(NSURL *)base error:(NSError **)error {
    NSString *text = [[NSString alloc] initWithData:markdown encoding:NSUTF8StringEncoding];
    if (!text) {
        if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadInapplicableStringEncodingError userInfo:nil];
        return nil;
    }
    return [self initWithMarkdownString:text options:options baseURL:base error:error];
}
- (instancetype)initWithContentsOfMarkdownFileAtURL:(NSURL *)file options:(NSAttributedStringMarkdownParsingOptions *)options
                                            baseURL:(NSURL *)base error:(NSError **)error {
    NSData *data = [NSData dataWithContentsOfURL:file options:0 error:error];
    return data ? [self initWithMarkdown:data options:options baseURL:base ?: file error:error] : nil;
}
@end
