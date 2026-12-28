/* The text system: key interpretation (NSResponder's interpretKeyEvents:,
 * NSTextInputContext for NSTextInputClient views), NSText and NSTextView
 * (an editable attributed string with a caret and selection), and the
 * NSTextContainer, NSLayoutManager, NSTextAttachment and NSTextRange
 * objects around them. */

#import <AppKit/AppKit.h>
#import "AppKitFieldEditor.h"
#import <objc/message.h>
#import <objc/runtime.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

/* ---- key bindings: what a key press means to the text system ---- */

enum {
    K_UP = 0xF700, K_DOWN = 0xF701, K_LEFT = 0xF702, K_RIGHT = 0xF703, K_DELETE_FWD = 0xF728, K_HOME = 0xF729,
    K_END = 0xF72B, K_PGUP = 0xF72C, K_PGDN = 0xF72D,
};
/* The command a key means, or NULL for text to insert. */
static SEL command_for(NSEvent *e) {
    NSString *chars = e.charactersIgnoringModifiers;
    if (!chars.length) return NULL;
    unichar c = [chars characterAtIndex:0];
    NSEventModifierFlags m = e.modifierFlags;
    BOOL shift = (m & NSEventModifierFlagShift) != 0, cmd = (m & NSEventModifierFlagCommand) != 0,
         opt = (m & NSEventModifierFlagOption) != 0, ctl = (m & NSEventModifierFlagControl) != 0;
#define S(plain, shifted) (shift ? @selector(shifted) : @selector(plain))
    switch (c) {
    case '\r': case 3: return opt ? @selector(insertNewlineIgnoringFieldEditor:) : @selector(insertNewline:);
    case '\n': return @selector(insertLineBreak:);
    case '\t': return shift ? @selector(insertBacktab:) : @selector(insertTab:);
    case 25: return @selector(insertBacktab:);
    case 27: return @selector(cancelOperation:);
    case 127: case 8:
        return opt ? @selector(deleteWordBackward:) : cmd ? @selector(deleteToBeginningOfLine:) : @selector(deleteBackward:);
    case K_DELETE_FWD: return opt ? @selector(deleteWordForward:) : @selector(deleteForward:);
    case K_LEFT:
        if (cmd) return S(moveToBeginningOfLine:, moveToBeginningOfLineAndModifySelection:);
        if (opt) return S(moveWordLeft:, moveWordLeftAndModifySelection:);
        return S(moveLeft:, moveLeftAndModifySelection:);
    case K_RIGHT:
        if (cmd) return S(moveToEndOfLine:, moveToEndOfLineAndModifySelection:);
        if (opt) return S(moveWordRight:, moveWordRightAndModifySelection:);
        return S(moveRight:, moveRightAndModifySelection:);
    case K_UP:
        if (cmd) return S(moveToBeginningOfDocument:, moveToBeginningOfDocumentAndModifySelection:);
        return S(moveUp:, moveUpAndModifySelection:);
    case K_DOWN:
        if (cmd) return S(moveToEndOfDocument:, moveToEndOfDocumentAndModifySelection:);
        return S(moveDown:, moveDownAndModifySelection:);
    case K_HOME: return @selector(scrollToBeginningOfDocument:);
    case K_END: return @selector(scrollToEndOfDocument:);
    case K_PGUP: return @selector(scrollPageUp:);
    case K_PGDN: return @selector(scrollPageDown:);
    default: break;
    }
#undef S
    if (ctl) {
        switch (c) {
        case 'a': return @selector(moveToBeginningOfParagraph:);
        case 'e': return @selector(moveToEndOfParagraph:);
        case 'b': return @selector(moveBackward:);
        case 'f': return @selector(moveForward:);
        case 'p': return @selector(moveUp:);
        case 'n': return @selector(moveDown:);
        case 'd': return @selector(deleteForward:);
        case 'h': return @selector(deleteBackward:);
        case 'k': return @selector(deleteToEndOfParagraph:);
        case 'o': return @selector(insertNewlineIgnoringFieldEditor:);
        case 't': return @selector(transpose:);
        case 'l': return @selector(centerSelectionInVisibleArea:);
        default: return @selector(noop:);
        }
    }
    if (cmd) return @selector(noop:);
    if (c >= 0xF700 && c <= 0xF8FF) return @selector(noop:);
    return NULL;
}

/* The bindings above, or a dictionary a program put in their place. Its
 * keys are a character after any of ^ (control), ~ (option), $ (shift),
 * @ (command) and # (numeric keypad); a value is a command, an array of
 * commands, or a dictionary for the key pressed next. */
@implementation NSKeyBindingManager {
    NSDictionary *_dictionary, *_parsed, *_next; /* _next: after the first key of a sequence */
}
+ (NSKeyBindingManager *)sharedKeyBindingManager {
    static NSKeyBindingManager *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [self new]; });
    return shared;
}
enum { M_CTRL = 1, M_OPT = 2, M_SHIFT = 4, M_CMD = 8, M_PAD = 16 };
static NSString *key_name(unichar c, unsigned mods) { return [NSString stringWithFormat:@"%u %u", mods, c]; }
static NSDictionary *parse_bindings(NSDictionary *d) {
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    for (NSString *key in d) {
        if (![key isKindOfClass:[NSString class]] || !key.length) continue;
        unsigned mods = 0;
        for (NSUInteger i = 0; i + 1 < key.length; i++) {
            unichar m = [key characterAtIndex:i];
            mods |= m == '^' ? M_CTRL : m == '~' ? M_OPT : m == '$' ? M_SHIFT : m == '@' ? M_CMD : m == '#' ? M_PAD : 0;
        }
        unichar c = [key characterAtIndex:key.length - 1];
        if (c >= 'A' && c <= 'Z') {
            c += 'a' - 'A';
            mods |= M_SHIFT;
        }
        id v = d[key];
        out[key_name(c, mods)] = [v isKindOfClass:[NSDictionary class]] ? parse_bindings(v) : v;
    }
    return out;
}
- (NSDictionary *)dictionary { return _dictionary; }
- (void)setDictionary:(NSDictionary *)d {
    _dictionary = [d copy];
    _parsed = d ? parse_bindings(d) : nil;
    _next = nil;
}
/* Whether the key means commands (then performed), and not text. */
- (BOOL)_bn_performCommandsFor:(NSEvent *)e with:(void (NS_NOESCAPE ^)(SEL))perform {
    if (!_parsed) {
        SEL cmd = command_for(e);
        if (cmd) perform(cmd);
        return cmd != NULL;
    }
    NSString *chars = e.charactersIgnoringModifiers;
    if (!chars.length) return NO;
    unichar c = [chars characterAtIndex:0];
    NSEventModifierFlags m = e.modifierFlags;
    unsigned mods = (m & NSEventModifierFlagControl ? M_CTRL : 0) | (m & NSEventModifierFlagOption ? M_OPT : 0) |
                    (m & NSEventModifierFlagShift ? M_SHIFT : 0) | (m & NSEventModifierFlagCommand ? M_CMD : 0);
    if (c >= 'A' && c <= 'Z') c += 'a' - 'A';
    NSDictionary *from = _next ?: _parsed;
    _next = nil;
    id v = nil;
    if (m & NSEventModifierFlagNumericPad) v = from[key_name(c, mods | M_PAD)];
    if (!v) v = from[key_name(c, mods)];
    /* "?" already says shift */
    if (!v && !(c >= 'a' && c <= 'z')) v = from[key_name(c, mods & ~(unsigned)M_SHIFT)];
    if ([v isKindOfClass:[NSDictionary class]]) {
        _next = v;
        return YES;
    }
    if (v) {
        for (NSString *name in [v isKindOfClass:[NSArray class]] ? v : @[ v ]) perform(NSSelectorFromString(name));
        return YES;
    }
    if (from != _parsed) return YES; /* no such sequence */
    if ((mods & (M_CTRL | M_CMD)) || (c >= 0xF700 && c <= 0xF8FF)) {
        perform(@selector(noop:));
        return YES;
    }
    return NO;
}
@end

@implementation NSResponder (BittenTextInput)
- (void)interpretKeyEvents:(NSArray<NSEvent *> *)events {
    for (NSEvent *e in events) {
        if (e.type != NSEventTypeKeyDown) continue;
        if ([[NSKeyBindingManager sharedKeyBindingManager] _bn_performCommandsFor:e
                                                                             with:^(SEL cmd) { [self doCommandBySelector:cmd]; }])
            continue;
        if (e.characters.length) [self insertText:e.characters];
    }
}
- (void)doCommandBySelector:(SEL)sel {
    if (sel == @selector(noop:)) return;
    if (getenv("BITTEN_EVENT_DEBUG"))
        fprintf(stderr, "bitten: command %s at %s%s\n", sel_getName(sel), object_getClassName(self),
                [self respondsToSelector:sel] ? " (handled)" : "");
    if ([self respondsToSelector:sel]) ((void (*)(id, SEL, id))objc_msgSend)(self, sel, nil);
    else [self.nextResponder doCommandBySelector:sel];
}
- (void)insertText:(id)text { [self.nextResponder insertText:text]; }
- (void)flushBufferedKeyEvents {}
@end

/* ---- NSTextInputContext ---- */

static NSTextInputContext *current_context;

@implementation NSTextInputContext {
    __weak id<NSTextInputClient> _client;
    BOOL _acceptsGlyphInfo;
    NSArray<NSString *> *_allowedLocales;
    NSString *_selectedSource;
}
+ (NSTextInputContext *)currentInputContext { return current_context; }
- (instancetype)initWithClient:(id<NSTextInputClient>)client {
    self = [super init];
    _client = client;
    _selectedSource = @"com.apple.keylayout.US";
    return self;
}
- (id<NSTextInputClient>)client { return _client; }
- (BOOL)acceptsGlyphInfo { return _acceptsGlyphInfo; }
- (void)setAcceptsGlyphInfo:(BOOL)b { _acceptsGlyphInfo = b; }
- (NSArray<NSString *> *)allowedInputSourceLocales { return _allowedLocales; }
- (void)setAllowedInputSourceLocales:(NSArray<NSString *> *)a { _allowedLocales = [a copy]; }
- (NSArray<NSTextInputSourceIdentifier> *)keyboardInputSources { return @[ _selectedSource ]; }
- (NSTextInputSourceIdentifier)selectedKeyboardInputSource { return _selectedSource; }
- (void)setSelectedKeyboardInputSource:(NSTextInputSourceIdentifier)s { _selectedSource = [s copy]; }
+ (NSString *)localizedNameForInputSource:(NSTextInputSourceIdentifier)s { return @"U.S."; }
- (void)activate { current_context = self; }
- (void)deactivate {
    if (current_context == self) current_context = nil;
}
/* Key presses become insertText:replacementRange: or doCommandBySelector:
 * on the client. There is no input method, so no marked text. */
- (BOOL)handleEvent:(NSEvent *)event {
    id<NSTextInputClient> c = _client;
    if (!c || event.type != NSEventTypeKeyDown) return NO;
    __block BOOL handled = YES;
    if ([[NSKeyBindingManager sharedKeyBindingManager] _bn_performCommandsFor:event with:^(SEL cmd) {
            if (cmd != @selector(noop:)) [c doCommandBySelector:cmd];
            else handled = NO;
        }]) {
        return handled;
    } else if (event.characters.length) {
        [c insertText:event.characters replacementRange:NSMakeRange(NSNotFound, 0)];
    } else {
        return NO;
    }
    return YES;
}
- (void)discardMarkedText {
    id<NSTextInputClient> c = _client;
    if ([c hasMarkedText]) [c unmarkText];
}
- (void)invalidateCharacterCoordinates {}
@end

@implementation NSView (BittenInputContext)
- (NSTextInputContext *)inputContext {
    if (![self conformsToProtocol:@protocol(NSTextInputClient)]) return nil;
    NSTextInputContext *c = objc_getAssociatedObject(self, @selector(inputContext));
    if (!c) {
        c = [[NSTextInputContext alloc] initWithClient:(id<NSTextInputClient>)self];
        objc_setAssociatedObject(self, @selector(inputContext), c, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return c;
}
@end

/* ---- text containers, layout managers, attachments, ranges ---- */

@implementation NSTextContainer {
    NSSize _size;
    CGFloat _padding;
    BOOL _widthTracks, _heightTracks;
    __weak NSTextView *_textView;
    __weak NSLayoutManager *_layoutManager;
    NSLineBreakMode _lineBreakMode;
    NSUInteger _maximumNumberOfLines;
}
- (instancetype)initWithSize:(NSSize)size {
    self = [super init];
    _size = size;
    _padding = 5;
    _lineBreakMode = NSLineBreakByWordWrapping;
    return self;
}
- (instancetype)init { return [self initWithSize:NSMakeSize(1e7, 1e7)]; }
- (instancetype)initWithContainerSize:(NSSize)size { return [self initWithSize:size]; }
- (NSSize)size { return _size; }
- (void)setSize:(NSSize)s { _size = s; }
- (NSSize)containerSize { return _size; }
- (void)setContainerSize:(NSSize)s { _size = s; }
- (CGFloat)lineFragmentPadding { return _padding; }
- (void)setLineFragmentPadding:(CGFloat)p { _padding = p; }
- (BOOL)widthTracksTextView { return _widthTracks; }
- (void)setWidthTracksTextView:(BOOL)b { _widthTracks = b; }
- (BOOL)heightTracksTextView { return _heightTracks; }
- (void)setHeightTracksTextView:(BOOL)b { _heightTracks = b; }
- (NSTextView *)textView { return _textView; }
- (void)setTextView:(NSTextView *)v { _textView = v; }
- (NSLayoutManager *)layoutManager { return _layoutManager; }
- (void)setLayoutManager:(NSLayoutManager *)m { _layoutManager = m; }
- (NSLineBreakMode)lineBreakMode { return _lineBreakMode; }
- (void)setLineBreakMode:(NSLineBreakMode)m { _lineBreakMode = m; }
- (NSUInteger)maximumNumberOfLines { return _maximumNumberOfLines; }
- (void)setMaximumNumberOfLines:(NSUInteger)n { _maximumNumberOfLines = n; }
@end

@implementation NSLayoutManager {
    __unsafe_unretained NSTextStorage *_textStorage;
    id _typesetter;
    NSMutableArray<NSTextContainer *> *_containers;
    BOOL _allowsNonContiguousLayout;
}
- (instancetype)init {
    self = [super init];
    _containers = [NSMutableArray array];
    return self;
}
- (NSTextStorage *)textStorage { return _textStorage; }
- (void)setTextStorage:(NSTextStorage *)s {
    _textStorage = s;
    for (NSTextContainer *c in _containers)
        if (s) [c.textView _bn_setTextStorage:s];
}
/* Moves this layout manager, and with it its text views, to other text. */
- (void)replaceTextStorage:(NSTextStorage *)s {
    NSLayoutManager *keep = self; /* the storage holds its layout managers */
    [_textStorage removeLayoutManager:keep];
    [s addLayoutManager:keep];
}
/* Kept for the program; text is laid out by CoreText, not by it. */
- (id)typesetter { return _typesetter; }
- (void)setTypesetter:(id)t { _typesetter = t; }
- (NSTextView *)firstTextView {
    for (NSTextContainer *c in _containers)
        if (c.textView) return c.textView;
    return nil;
}
- (void)processEditingForTextStorage:(NSTextStorage *)s edited:(NSTextStorageEditActions)what range:(NSRange)r
                      changeInLength:(NSInteger)delta invalidatedRange:(NSRange)invalid {
    for (NSTextContainer *c in _containers) [c.textView _bn_storageEdited];
}
- (NSArray<NSTextContainer *> *)textContainers { return [_containers copy]; }
- (void)addTextContainer:(NSTextContainer *)c {
    [_containers addObject:c];
    c.layoutManager = self;
}
- (void)removeTextContainerAtIndex:(NSUInteger)i { [_containers removeObjectAtIndex:i]; }
- (BOOL)allowsNonContiguousLayout { return _allowsNonContiguousLayout; }
- (void)setAllowsNonContiguousLayout:(BOOL)b { _allowsNonContiguousLayout = b; }
- (void)ensureLayoutForTextContainer:(NSTextContainer *)c {}
- (void)ensureLayoutForCharacterRange:(NSRange)r {}
- (NSUInteger)numberOfGlyphs { return _textStorage.length; }
- (NSRange)glyphRangeForTextContainer:(NSTextContainer *)c { return NSMakeRange(0, _textStorage.length); }
- (NSRange)glyphRangeForCharacterRange:(NSRange)r actualCharacterRange:(NSRangePointer)actual {
    if (actual) *actual = r;
    return r;
}
- (NSRange)characterRangeForGlyphRange:(NSRange)r actualGlyphRange:(NSRangePointer)actual {
    if (actual) *actual = r;
    return r;
}
- (NSRect)usedRectForTextContainer:(NSTextContainer *)c {
    NSAttributedString *s = _textStorage;
    if (!s.length) return NSZeroRect;
    CGFloat w = c.size.width - 2 * c.lineFragmentPadding;
    NSRect r = [s boundingRectWithSize:NSMakeSize(w > 0 && w < 1e6 ? w : 0, 1e7)
                               options:NSStringDrawingUsesLineFragmentOrigin
                               context:nil];
    r.size.width += 2 * c.lineFragmentPadding;
    return r;
}
- (NSRect)boundingRectForGlyphRange:(NSRange)r inTextContainer:(NSTextContainer *)c {
    return [self usedRectForTextContainer:c];
}
- (CGFloat)defaultLineHeightForFont:(NSFont *)font { return ceil(font.ascender - font.descender + font.leading); }
- (CGFloat)defaultBaselineOffsetForFont:(NSFont *)font { return ceil(font.ascender); }
/* One glyph per character here. */
- (NSUInteger)glyphIndexForCharacterAtIndex:(NSUInteger)i { return i; }
- (NSUInteger)characterIndexForGlyphAtIndex:(NSUInteger)i { return i; }
/* The empty line after a final newline (or none): below the text. */
- (NSRect)extraLineFragmentRect {
    NSAttributedString *s = _textStorage;
    NSTextContainer *c = _containers.firstObject;
    if (!c || (s.length && ![[NSCharacterSet newlineCharacterSet] characterIsMember:[s.string characterAtIndex:s.length - 1]]))
        return NSZeroRect;
    NSFont *font = s.length ? [s attribute:NSFontAttributeName atIndex:s.length - 1 effectiveRange:NULL] : nil;
    CGFloat h = [self defaultLineHeightForFont:font ?: [NSFont systemFontOfSize:0]];
    return NSMakeRect(0, NSMaxY([self usedRectForTextContainer:c]), c.size.width, h);
}
- (NSTextContainer *)extraLineFragmentTextContainer { return NSEqualRects(self.extraLineFragmentRect, NSZeroRect) ? nil : _containers.firstObject; }
- (void)invalidateLayoutForCharacterRange:(NSRange)r actualCharacterRange:(NSRangePointer)actual {
    if (actual) *actual = r;
}
- (void)invalidateDisplayForCharacterRange:(NSRange)r {}
@end

/* A string of the attachment character carrying the attachment (as
 * AppKit's NSAttributedString addition makes one). */
@implementation NSAttributedString (BittenAttachment)
+ (NSAttributedString *)attributedStringWithAttachment:(NSTextAttachment *)attachment {
    unichar c = 0xFFFC;
    NSString *s = [NSString stringWithCharacters:&c length:1];
    return [[NSAttributedString alloc] initWithString:s attributes:attachment ? @{ @"NSAttachment" : attachment } : @{}];
}
@end

/* The Look Up panel: there is none here. */
@implementation NSView (BittenDefinition)
- (void)showDefinitionForAttributedString:(NSAttributedString *)s atPoint:(NSPoint)p {}
- (void)showDefinitionForAttributedString:(NSAttributedString *)s range:(NSRange)r options:(NSDictionary *)o
            baselineOriginProvider:(NSPoint (^)(NSRange))provider {}
@end

@implementation NSTextAttachment {
    NSData *_contents;
    NSString *_fileType;
    NSImage *_image;
    NSRect _bounds;
    id _fileWrapper;
    id _attachmentCell;
}
- (instancetype)initWithData:(NSData *)data ofType:(NSString *)uti {
    self = [super init];
    _contents = data;
    _fileType = [uti copy];
    return self;
}
- (instancetype)init { return [self initWithData:nil ofType:nil]; }
- (instancetype)initWithFileWrapper:(id )w {
    self = [self initWithData:nil ofType:nil];
    _fileWrapper = w;
    return self;
}
+ (NSAttributedString *)_bn_attachmentString { return nil; }
- (NSData *)contents { return _contents; }
- (void)setContents:(NSData *)d { _contents = d; }
- (NSString *)fileType { return _fileType; }
- (void)setFileType:(NSString *)t { _fileType = [t copy]; }
- (NSImage *)image {
    if (!_image && _contents) _image = [[NSImage alloc] initWithData:_contents];
    return _image;
}
- (void)setImage:(NSImage *)i { _image = i; }
- (NSRect)bounds {
    if (NSIsEmptyRect(_bounds) && self.image) return NSMakeRect(0, 0, self.image.size.width, self.image.size.height);
    return _bounds;
}
- (void)setBounds:(NSRect)b { _bounds = b; }
- (id )fileWrapper { return _fileWrapper; }
- (void)setFileWrapper:(id )w { _fileWrapper = w; }
- (id)attachmentCell { return _attachmentCell; }
- (void)setAttachmentCell:(id)c { _attachmentCell = c; }
@end

@implementation NSTextRange {
    id<NSTextLocation> _location, _end;
}
- (instancetype)initWithLocation:(id<NSTextLocation>)location endLocation:(id<NSTextLocation>)end {
    if (end && [location compare:end] == NSOrderedDescending) return nil;
    self = [super init];
    _location = location;
    _end = end ?: location;
    return self;
}
- (instancetype)initWithLocation:(id<NSTextLocation>)location { return [self initWithLocation:location endLocation:nil]; }
- (id<NSTextLocation>)location { return _location; }
- (id<NSTextLocation>)endLocation { return _end; }
- (BOOL)isEmpty { return [_location compare:_end] == NSOrderedSame; }
- (BOOL)isEqualToTextRange:(NSTextRange *)o {
    return [_location compare:o.location] == NSOrderedSame && [_end compare:o.endLocation] == NSOrderedSame;
}
- (BOOL)containsLocation:(id<NSTextLocation>)l {
    return [_location compare:l] != NSOrderedDescending && [l compare:_end] == NSOrderedAscending;
}
- (BOOL)containsRange:(NSTextRange *)r {
    return [_location compare:r.location] != NSOrderedDescending && [r.endLocation compare:_end] != NSOrderedDescending;
}
- (BOOL)intersectsWithTextRange:(NSTextRange *)r {
    return [_location compare:r.endLocation] == NSOrderedAscending && [r.location compare:_end] == NSOrderedAscending;
}
@end

/* ---- NSText and NSTextView ---- */

@implementation NSText
@end

/* One undoable replacement: what to put back (`old`) over `range`, and
 * the selection to restore. */
@interface _BNTextUndo : NSObject {
  @public
    NSRange range;
    NSString *old;
}
@end
@implementation _BNTextUndo
@end
@interface NSTextView (BittenUndoManager)
- (id)_bn_undoManager;
@end

@implementation NSTextView {
    NSTextStorage *_storage;
    NSTextContainer *_container;
    NSLayoutManager *_layoutManager;
    NSRange _selected;
    NSRange _marked;
    NSSize _inset, _minSize, _maxSize;
    NSColor *_insertionPointColor, *_backgroundColor, *_textColor;
    NSFont *_font;
    NSDictionary *_typingAttributes;
    BOOL _editable, _selectable, _rich, _drawsBackground, _allowsUndo, _hResizable, _vResizable, _fieldEditor,
        _usesFindBar, _importsGraphics, _continuousSpellChecking;
    __weak id<NSTextViewDelegate> _delegate;
    BOOL _secure, _editing, _ending, _forced;
    NSInteger _movement;               /* what is ending the editing */
    _BNTextUndo *_typingUndo; /* the open "Typing" step, extended while typing continues */
}
- (instancetype)initWithFrame:(NSRect)frame textContainer:(NSTextContainer *)container {
    self = [super initWithFrame:frame];
    _container = container ?: [[NSTextContainer alloc] initWithSize:NSMakeSize(frame.size.width, 1e7)];
    _container.textView = self;
    _container.widthTracksTextView = YES;
    /* a container already set up with a layout manager and text brings them */
    _layoutManager = _container.layoutManager;
    if (!_layoutManager) {
        _layoutManager = [NSLayoutManager new];
        [_layoutManager addTextContainer:_container];
    }
    _storage = _layoutManager.textStorage;
    if (!_storage) {
        _storage = [NSTextStorage new];
        [_storage addLayoutManager:_layoutManager];
    }
    _editable = _selectable = _rich = _drawsBackground = YES;
    _vResizable = YES;
    _maxSize = NSMakeSize(1e7, 1e7);
    _backgroundColor = NSColor.textBackgroundColor;
    _insertionPointColor = NSColor.textColor;
    return self;
}
- (instancetype)initWithFrame:(NSRect)frame { return [self initWithFrame:frame textContainer:nil]; }
- (instancetype)initUsingTextLayoutManager:(BOOL)b { return [self initWithFrame:NSZeroRect]; }
+ (instancetype)scrollableTextView {
    NSScrollView *sv = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)];
    NSTextView *tv = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)];
    sv.documentView = tv;
    sv.hasVerticalScroller = YES;
    return (NSTextView *)sv;
}
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstResponder { return _selectable; }
- (NSTextStorage *)textStorage { return _storage; }
- (void)_bn_setTextStorage:(NSTextStorage *)s {
    if (s == _storage) return;
    _storage = s;
    _marked = NSMakeRange(NSNotFound, 0);
    _typingUndo = nil;
    [self _bn_storageEdited];
}
/* The text changed, by this view or by the program. */
- (void)_bn_storageEdited {
    NSUInteger n = _storage.length;
    if (NSMaxRange(_selected) > n) {
        NSUInteger at = MIN(_selected.location, n);
        _selected = NSMakeRange(at, MIN(_selected.length, n - at));
    }
    self.needsDisplay = YES;
}
- (NSTextContainer *)textContainer { return _container; }
- (void)setTextContainer:(NSTextContainer *)c {
    _container = c;
    c.textView = self;
}
- (NSLayoutManager *)layoutManager { return _layoutManager; }
- (id)textLayoutManager { return nil; }
- (NSString *)string { return _storage.string; }
- (NSFont *)font { return _font ?: [NSFont userFixedPitchFontOfSize:0] ?: [NSFont systemFontOfSize:13]; }
- (void)setFont:(NSFont *)f {
    _font = f;
    if (_storage.length && f) [_storage addAttribute:NSFontAttributeName value:f range:NSMakeRange(0, _storage.length)];
    self.needsDisplay = YES;
}
- (NSColor *)textColor { return _textColor ?: NSColor.textColor; }
- (void)setTextColor:(NSColor *)c {
    _textColor = c;
    if (_storage.length && c)
        [_storage addAttribute:NSForegroundColorAttributeName value:c range:NSMakeRange(0, _storage.length)];
    self.needsDisplay = YES;
}
- (NSDictionary *)_bn_attributes {
    NSMutableDictionary *d = [NSMutableDictionary dictionaryWithDictionary:_typingAttributes ?: @{}];
    if (!d[NSFontAttributeName]) d[NSFontAttributeName] = self.font;
    if (!d[NSForegroundColorAttributeName]) d[NSForegroundColorAttributeName] = self.textColor;
    return d;
}
- (NSDictionary *)typingAttributes { return self._bn_attributes; }
- (void)setTypingAttributes:(NSDictionary *)a { _typingAttributes = [a copy]; }
- (void)setString:(NSString *)s {
    [_storage setAttributedString:[[NSAttributedString alloc] initWithString:s ?: @"" attributes:self._bn_attributes]];
    _selected = NSMakeRange(_storage.length, 0);
    [self _bn_changed:NO];
}
- (BOOL)isEditable { return _editable; }
- (void)setEditable:(BOOL)b {
    _editable = b;
    if (b) _selectable = YES;
}
- (BOOL)isSelectable { return _selectable; }
- (void)setSelectable:(BOOL)b { _selectable = b; }
- (BOOL)isRichText { return _rich; }
- (void)setRichText:(BOOL)b { _rich = b; }
- (BOOL)importsGraphics { return _importsGraphics; }
- (void)setImportsGraphics:(BOOL)b { _importsGraphics = b; }
- (BOOL)isFieldEditor { return _fieldEditor; }
- (void)setFieldEditor:(BOOL)b { _fieldEditor = b; }
- (BOOL)drawsBackground { return _drawsBackground; }
- (void)setDrawsBackground:(BOOL)b { _drawsBackground = b; }
- (NSColor *)backgroundColor { return _backgroundColor; }
- (void)setBackgroundColor:(NSColor *)c { _backgroundColor = c; }
- (NSColor *)insertionPointColor { return _insertionPointColor; }
- (void)setInsertionPointColor:(NSColor *)c { _insertionPointColor = c; }
- (BOOL)allowsUndo { return _allowsUndo; }
- (void)setAllowsUndo:(BOOL)b { _allowsUndo = b; }
- (BOOL)usesFindBar { return _usesFindBar; }
- (void)setUsesFindBar:(BOOL)b { _usesFindBar = b; }
/* The old find panel: no panel here, so only remembered. */
- (BOOL)usesFindPanel { return [objc_getAssociatedObject(self, @selector(usesFindPanel)) boolValue]; }
- (void)setUsesFindPanel:(BOOL)b { objc_setAssociatedObject(self, @selector(usesFindPanel), @(b), OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (BOOL)isContinuousSpellCheckingEnabled { return _continuousSpellChecking; }
- (void)setContinuousSpellCheckingEnabled:(BOOL)b { _continuousSpellChecking = b; }
- (void)setAutomaticQuoteSubstitutionEnabled:(BOOL)b {}
- (void)setAutomaticDashSubstitutionEnabled:(BOOL)b {}
- (void)setAutomaticTextReplacementEnabled:(BOOL)b {}
- (void)setAutomaticSpellingCorrectionEnabled:(BOOL)b {}
- (void)setAutomaticLinkDetectionEnabled:(BOOL)b {}
- (void)setAutomaticDataDetectionEnabled:(BOOL)b {}
- (void)setAutomaticTextCompletionEnabled:(BOOL)b {}
- (void)setGrammarCheckingEnabled:(BOOL)b {}
- (void)setSmartInsertDeleteEnabled:(BOOL)b {}
- (void)setDisplaysLinkToolTips:(BOOL)b {}
- (void)setUsesFontPanel:(BOOL)b {}
- (void)setUsesRuler:(BOOL)b {}
- (void)setAllowsImageEditing:(BOOL)b {}
- (BOOL)isHorizontallyResizable { return _hResizable; }
- (void)setHorizontallyResizable:(BOOL)b { _hResizable = b; }
- (BOOL)isVerticallyResizable { return _vResizable; }
- (void)setVerticallyResizable:(BOOL)b { _vResizable = b; }
- (NSSize)minSize { return _minSize; }
- (void)setMinSize:(NSSize)s { _minSize = s; }
- (NSSize)maxSize { return _maxSize; }
- (void)setMaxSize:(NSSize)s { _maxSize = s; }
- (NSSize)textContainerInset { return _inset; }
- (void)setTextContainerInset:(NSSize)s {
    _inset = s;
    self.needsDisplay = YES;
}
- (NSPoint)textContainerOrigin { return NSMakePoint(_inset.width, _inset.height); }
- (id<NSTextViewDelegate>)delegate { return _delegate; }
- (void)setDelegate:(id<NSTextViewDelegate>)d { _delegate = d; }
- (NSRange)selectedRange { return _selected; }
- (void)setSelectedRange:(NSRange)r {
    _typingUndo = nil; /* typing elsewhere is a new step */
    NSUInteger n = _storage.length;
    if (r.location > n) r.location = n;
    if (NSMaxRange(r) > n) r.length = n - r.location;
    _selected = r;
    self.needsDisplay = YES;
    if (_fieldEditor && [(id)_delegate isKindOfClass:[NSTextField class]]) [(NSTextField *)_delegate _bn_layOutEditor];
    [[NSNotificationCenter defaultCenter] postNotificationName:NSTextViewDidChangeSelectionNotification object:self];
}
- (NSArray<NSValue *> *)selectedRanges { return @[ [NSValue valueWithRange:_selected] ]; }
- (void)setSelectedRanges:(NSArray<NSValue *> *)r { if (r.count) self.selectedRange = r[0].rangeValue; }
- (void)selectAll:(id)sender { self.selectedRange = NSMakeRange(0, _storage.length); }
- (void)scrollRangeToVisible:(NSRange)r {
    NSRect line = [self _bn_rectForIndex:MIN(r.location, _storage.length)];
    [self scrollRectToVisible:line];
}
/* Grows or shrinks to the text when resizable. */
- (void)sizeToFit {
    NSRect used = [_layoutManager usedRectForTextContainer:_container];
    NSRect f = self.frame;
    if (_vResizable) f.size.height = MIN(_maxSize.height, MAX(_minSize.height, used.size.height + 2 * _inset.height));
    if (_hResizable) f.size.width = MIN(_maxSize.width, MAX(_minSize.width, used.size.width + 2 * _inset.width));
    if (!NSEqualRects(f, self.frame)) self.frame = f;
}
- (void)setFrame:(NSRect)f {
    [super setFrame:f];
    if (_container.widthTracksTextView)
        _container.size = NSMakeSize(MAX(0, f.size.width - 2 * _inset.width), _container.size.height);
}
- (void)_bn_setSecure:(BOOL)b { _secure = b; }
/* What is drawn: the text, or a bullet for each character of a password. */
- (NSString *)_bn_shown { return _secure ? bn_bullets(_storage.length) : _storage.string; }
- (NSSize)_bn_textSize {
    NSSize s = [self._bn_shown sizeWithAttributes:self._bn_attributes];
    return NSMakeSize(s.width + 2 * _container.lineFragmentPadding, s.height);
}
- (void)_bn_detachAsFieldEditor {
    _typingUndo = nil;
    _editing = NO;
}
/* Ends editing whatever the delegate says: what was typed is taken as it is. */
- (void)_bn_forceEndEditing {
    _forced = YES;
    [self resignFirstResponder];
    _forced = NO;
}
/* Editing ends when the view gives first responder up: its delegate may
 * refuse, and is told what ended it. */
- (BOOL)resignFirstResponder {
    if (_ending) return YES;
    id d = _delegate;
    NSInteger movement = _movement;
    if (_fieldEditor || _editing) {
        if (_editable && !_forced && [d respondsToSelector:@selector(textShouldEndEditing:)] &&
            !((BOOL (*)(id, SEL, id))objc_msgSend)(d, @selector(textShouldEndEditing:), self)) {
            _movement = 0;
            return NO;
        }
        _ending = YES;
        NSNotification *n = [NSNotification notificationWithName:NSTextDidEndEditingNotification object:self
                                                        userInfo:@{@"NSTextMovement" : @(movement)}];
        if ([d respondsToSelector:@selector(textDidEndEditing:)])
            ((void (*)(id, SEL, id))objc_msgSend)(d, @selector(textDidEndEditing:), n);
        [[NSNotificationCenter defaultCenter] postNotification:n];
        _ending = _editing = NO;
    }
    _movement = 0;
    self.needsDisplay = YES;
    return YES;
}
- (void)_bn_endFieldEditing:(NSInteger)movement {
    NSWindow *w = self.window;
    NSTextField *field = [(id)_delegate isKindOfClass:[NSTextField class]] ? (NSTextField *)_delegate : nil;
    _movement = movement;
    BOOL ended = [w makeFirstResponder:nil];
    _movement = 0;
    if (ended) [field _bn_editingEndedBy:movement in:w];
}
- (void)_bn_changed:(BOOL)byUser {
    if (_vResizable || _hResizable) [self sizeToFit];
    self.needsDisplay = YES;
    if (byUser) {
        id<NSTextViewDelegate> d = _delegate;
        if (!_editing) {
            _editing = YES;
            NSNotification *b = [NSNotification notificationWithName:NSTextDidBeginEditingNotification object:self];
            if ([d respondsToSelector:@selector(textDidBeginEditing:)])
                ((void (*)(id, SEL, id))objc_msgSend)(d, @selector(textDidBeginEditing:), b);
            [[NSNotificationCenter defaultCenter] postNotification:b];
        }
        NSNotification *n = [NSNotification notificationWithName:NSTextDidChangeNotification object:self];
        if ([d respondsToSelector:@selector(textDidChange:)]) [d textDidChange:n];
        [[NSNotificationCenter defaultCenter] postNotification:n];
    }
}
- (BOOL)shouldChangeTextInRange:(NSRange)r replacementString:(NSString *)s {
    if (!_editable) return NO;
    id<NSTextViewDelegate> d = _delegate;
    if (!_editing && [d respondsToSelector:@selector(textShouldBeginEditing:)] &&
        !((BOOL (*)(id, SEL, id))objc_msgSend)(d, @selector(textShouldBeginEditing:), self))
        return NO;
    if ([d respondsToSelector:@selector(textView:shouldChangeTextInRange:replacementString:)])
        return [d textView:self shouldChangeTextInRange:r replacementString:s];
    return YES;
}
- (void)didChangeText { [self _bn_changed:YES]; }
- (void)_bn_replace:(NSRange)r with:(NSString *)s {
    if (![self shouldChangeTextInRange:r replacementString:s]) return;
    [self _bn_noteUndoFor:r with:s];
    [_storage replaceCharactersInRange:r
                  withAttributedString:[[NSAttributedString alloc] initWithString:s attributes:self._bn_attributes]];
    _selected = NSMakeRange(r.location + s.length, 0);
    [self didChangeText];
}
/* Undo, when the view allows it: each replacement registers its inverse
 * with the undo manager. Characters typed one after another at the
 * insertion point extend one step ("Undo Typing"), as in AppKit; moving
 * the selection or starting a new line ends it. */
- (void)_bn_noteUndoFor:(NSRange)r with:(NSString *)s {
    if (!_allowsUndo) return;
    NSUndoManager *um = [self _bn_undoManager];
    if (!um || !um.isUndoRegistrationEnabled) return;
    BOOL replaying = um.isUndoing || um.isRedoing;
    BOOL typing = !replaying && r.length == 0 && s.length > 0 && [s rangeOfString:@"\n"].location == NSNotFound;
    if (typing && _typingUndo && r.location == NSMaxRange(_typingUndo->range)) {
        _typingUndo->range.length += s.length;
        return;
    }
    _BNTextUndo *u = [_BNTextUndo new];
    u->range = NSMakeRange(r.location, s.length);
    u->old = [_storage.string substringWithRange:r];
    _typingUndo = typing ? u : nil;
    __weak NSTextView *weakSelf = self;
    [um registerUndoWithTarget:self handler:^(id target) {
        NSTextView *tv = weakSelf;
        if (!tv) return;
        tv->_typingUndo = nil;
        NSRange at = u->range;
        if (NSMaxRange(at) > tv->_storage.length) return;
        [tv _bn_replace:at with:u->old];
        /* the text put back is selected; with none, the insertion point is where it was */
        tv.selectedRange = NSMakeRange(at.location, u->old.length);
    }];
    if (!replaying) [um setActionName:typing ? @"Typing" : @""];
}
- (void)insertText:(id)text {
    NSString *s = [text isKindOfClass:[NSAttributedString class]] ? [text string] : text;
    [self _bn_replace:_marked.length ? _marked : _selected with:s ?: @""];
    _marked = NSMakeRange(NSNotFound, 0);
}
- (void)insertText:(id)text replacementRange:(NSRange)r {
    if (r.location != NSNotFound) _selected = r;
    [self insertText:text];
}
- (void)keyDown:(NSEvent *)e {
    if (!_selectable) {
        [super keyDown:e];
        return;
    }
    [self interpretKeyEvents:@[ e ]];
}
- (void)doCommandBySelector:(SEL)sel {
    id<NSTextViewDelegate> d = _delegate;
    if (getenv("BITTEN_EVENT_DEBUG"))
        fprintf(stderr, "bitten: text view command %s, delegate %s\n", sel_getName(sel), d ? object_getClassName(d) : "none");
    if ([d respondsToSelector:@selector(textView:doCommandBySelector:)] && [d textView:self doCommandBySelector:sel]) return;
    [super doCommandBySelector:sel];
}
- (void)insertNewline:(id)s {
    if (_fieldEditor) [self _bn_endFieldEditing:NSTextMovementReturn];
    else [self insertText:@"\n"];
}
- (void)insertLineBreak:(id)s { [self insertText:@"\n"]; }
- (void)insertNewlineIgnoringFieldEditor:(id)s { [self insertText:@"\n"]; }
/* In a field editor Tab and Shift-Tab move between controls, as in
 * AppKit; in a text view Tab is a character. */
- (void)insertTab:(id)s {
    if (_fieldEditor && [(id)_delegate isKindOfClass:[NSTextField class]]) [self _bn_endFieldEditing:NSTextMovementTab];
    else if (_fieldEditor) [self.window selectNextKeyView:self];
    else [self insertText:@"\t"];
}
- (void)insertBacktab:(id)s {
    if (_fieldEditor && [(id)_delegate isKindOfClass:[NSTextField class]]) [self _bn_endFieldEditing:NSTextMovementBacktab];
    else if (_fieldEditor) [self.window selectPreviousKeyView:self];
}
- (void)deleteBackward:(id)s {
    if (_selected.length) [self _bn_replace:_selected with:@""];
    else if (_selected.location > 0) {
        NSRange r = [_storage.string rangeOfComposedCharacterSequenceAtIndex:_selected.location - 1];
        [self _bn_replace:r with:@""];
    }
}
- (void)deleteForward:(id)s {
    if (_selected.length) [self _bn_replace:_selected with:@""];
    else if (_selected.location < _storage.length) {
        NSRange r = [_storage.string rangeOfComposedCharacterSequenceAtIndex:_selected.location];
        [self _bn_replace:r with:@""];
    }
}
- (void)moveLeft:(id)s {
    NSUInteger i = _selected.length ? _selected.location : (_selected.location ? _selected.location - 1 : 0);
    self.selectedRange = NSMakeRange(i, 0);
}
- (void)moveRight:(id)s {
    NSUInteger i = _selected.length ? NSMaxRange(_selected) : MIN(_selected.location + 1, _storage.length);
    self.selectedRange = NSMakeRange(i, 0);
}
- (void)moveBackward:(id)s { [self moveLeft:s]; }
- (void)moveForward:(id)s { [self moveRight:s]; }
- (void)moveToBeginningOfDocument:(id)s { self.selectedRange = NSMakeRange(0, 0); }
- (void)moveToEndOfDocument:(id)s { self.selectedRange = NSMakeRange(_storage.length, 0); }
- (NSRange)_bn_lineAt:(NSUInteger)i {
    NSString *str = _storage.string;
    NSUInteger start, end;
    [str getLineStart:&start end:NULL contentsEnd:&end forRange:NSMakeRange(MIN(i, str.length), 0)];
    return NSMakeRange(start, end - start);
}
- (void)moveToBeginningOfLine:(id)s { self.selectedRange = NSMakeRange([self _bn_lineAt:_selected.location].location, 0); }
- (void)moveToEndOfLine:(id)s { self.selectedRange = NSMakeRange(NSMaxRange([self _bn_lineAt:_selected.location]), 0); }
- (void)moveToBeginningOfParagraph:(id)s { [self moveToBeginningOfLine:s]; }
- (void)moveToEndOfParagraph:(id)s { [self moveToEndOfLine:s]; }
- (void)moveUp:(id)s {
    NSRange line = [self _bn_lineAt:_selected.location];
    if (line.location == 0) return [self moveToBeginningOfDocument:s];
    NSRange prev = [self _bn_lineAt:line.location - 1];
    self.selectedRange = NSMakeRange(prev.location + MIN(_selected.location - line.location, prev.length), 0);
}
- (void)moveDown:(id)s {
    NSRange line = [self _bn_lineAt:_selected.location];
    NSUInteger next = NSMaxRange(line) + 1;
    if (next > _storage.length) return [self moveToEndOfDocument:s];
    NSRange n = [self _bn_lineAt:next];
    self.selectedRange = NSMakeRange(n.location + MIN(_selected.location - line.location, n.length), 0);
}
/* Words: runs of letters and digits. Leftward goes to the start of the
 * word before the caret (past any spaces and punctuation), rightward to
 * the end of the word after it. */
- (NSUInteger)_bn_wordLeftFrom:(NSUInteger)i {
    NSString *str = _storage.string;
    NSCharacterSet *word = NSCharacterSet.alphanumericCharacterSet;
    while (i > 0 && ![word characterIsMember:[str characterAtIndex:i - 1]]) i--;
    while (i > 0 && [word characterIsMember:[str characterAtIndex:i - 1]]) i--;
    return i;
}
- (NSUInteger)_bn_wordRightFrom:(NSUInteger)i {
    NSString *str = _storage.string;
    NSCharacterSet *word = NSCharacterSet.alphanumericCharacterSet;
    NSUInteger n = str.length;
    while (i < n && ![word characterIsMember:[str characterAtIndex:i]]) i++;
    while (i < n && [word characterIsMember:[str characterAtIndex:i]]) i++;
    return i;
}
- (void)moveWordLeft:(id)s {
    self.selectedRange = NSMakeRange(_selected.length ? _selected.location : [self _bn_wordLeftFrom:_selected.location], 0);
}
- (void)moveWordRight:(id)s {
    self.selectedRange = NSMakeRange(_selected.length ? NSMaxRange(_selected) : [self _bn_wordRightFrom:_selected.location], 0);
}
- (void)moveWordBackward:(id)s { [self moveWordLeft:s]; }
- (void)moveWordForward:(id)s { [self moveWordRight:s]; }
- (void)deleteWordBackward:(id)s {
    if (_selected.length) return [self _bn_replace:_selected with:@""];
    NSUInteger from = [self _bn_wordLeftFrom:_selected.location];
    [self _bn_replace:NSMakeRange(from, _selected.location - from) with:@""];
}
- (void)deleteWordForward:(id)s {
    if (_selected.length) return [self _bn_replace:_selected with:@""];
    NSUInteger to = [self _bn_wordRightFrom:_selected.location];
    [self _bn_replace:NSMakeRange(_selected.location, to - _selected.location) with:@""];
}

/* Extending the selection by a movement: one end (the anchor) stays, the
 * other moves as the plain movement would move a caret there. */
static const char k_tv_kbd_anchor;
- (void)_bn_extend:(SEL)move forward:(BOOL)forward {
    NSRange sel = _selected;
    NSNumber *a = objc_getAssociatedObject(self, &k_tv_kbd_anchor);
    NSUInteger anchor;
    if (!sel.length) anchor = sel.location;
    else if (a && (a.unsignedIntegerValue == sel.location || a.unsignedIntegerValue == NSMaxRange(sel))) anchor = a.unsignedIntegerValue;
    else anchor = forward ? sel.location : NSMaxRange(sel);
    NSUInteger head = anchor == sel.location ? NSMaxRange(sel) : sel.location;
    _selected = NSMakeRange(head, 0);
    ((void (*)(id, SEL, id))objc_msgSend)(self, move, nil);
    NSUInteger moved = _selected.location;
    objc_setAssociatedObject(self, &k_tv_kbd_anchor, @(anchor), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    self.selectedRange = NSMakeRange(MIN(anchor, moved), (NSUInteger)labs((long)anchor - (long)moved));
}
- (void)moveLeftAndModifySelection:(id)s { [self _bn_extend:@selector(moveLeft:) forward:NO]; }
- (void)moveRightAndModifySelection:(id)s { [self _bn_extend:@selector(moveRight:) forward:YES]; }
- (void)moveBackwardAndModifySelection:(id)s { [self _bn_extend:@selector(moveLeft:) forward:NO]; }
- (void)moveForwardAndModifySelection:(id)s { [self _bn_extend:@selector(moveRight:) forward:YES]; }
- (void)moveUpAndModifySelection:(id)s { [self _bn_extend:@selector(moveUp:) forward:NO]; }
- (void)moveDownAndModifySelection:(id)s { [self _bn_extend:@selector(moveDown:) forward:YES]; }
- (void)moveWordLeftAndModifySelection:(id)s { [self _bn_extend:@selector(moveWordLeft:) forward:NO]; }
- (void)moveWordRightAndModifySelection:(id)s { [self _bn_extend:@selector(moveWordRight:) forward:YES]; }
- (void)moveWordBackwardAndModifySelection:(id)s { [self _bn_extend:@selector(moveWordLeft:) forward:NO]; }
- (void)moveWordForwardAndModifySelection:(id)s { [self _bn_extend:@selector(moveWordRight:) forward:YES]; }
- (void)moveToBeginningOfLineAndModifySelection:(id)s { [self _bn_extend:@selector(moveToBeginningOfLine:) forward:NO]; }
- (void)moveToEndOfLineAndModifySelection:(id)s { [self _bn_extend:@selector(moveToEndOfLine:) forward:YES]; }
- (void)moveToBeginningOfParagraphAndModifySelection:(id)s { [self _bn_extend:@selector(moveToBeginningOfLine:) forward:NO]; }
- (void)moveToEndOfParagraphAndModifySelection:(id)s { [self _bn_extend:@selector(moveToEndOfLine:) forward:YES]; }
- (void)moveToBeginningOfDocumentAndModifySelection:(id)s { [self _bn_extend:@selector(moveToBeginningOfDocument:) forward:NO]; }
- (void)moveToEndOfDocumentAndModifySelection:(id)s { [self _bn_extend:@selector(moveToEndOfDocument:) forward:YES]; }
- (void)moveToLeftEndOfLineAndModifySelection:(id)s { [self _bn_extend:@selector(moveToBeginningOfLine:) forward:NO]; }
- (void)moveToRightEndOfLineAndModifySelection:(id)s { [self _bn_extend:@selector(moveToEndOfLine:) forward:YES]; }
- (void)moveToLeftEndOfLine:(id)s { [self moveToBeginningOfLine:s]; }
- (void)moveToRightEndOfLine:(id)s { [self moveToEndOfLine:s]; }

- (void)deleteToEndOfParagraph:(id)s {
    NSRange line = [self _bn_lineAt:_selected.location];
    NSUInteger end = NSMaxRange(line);
    [self _bn_replace:NSMakeRange(_selected.location, end > _selected.location ? end - _selected.location : MIN(1, _storage.length - _selected.location)) with:@""];
}
- (void)deleteToBeginningOfLine:(id)s {
    NSRange line = [self _bn_lineAt:_selected.location];
    [self _bn_replace:NSMakeRange(line.location, _selected.location - line.location) with:@""];
}
- (void)scrollToBeginningOfDocument:(id)s { [self scrollRangeToVisible:NSMakeRange(0, 0)]; }
- (void)scrollToEndOfDocument:(id)s { [self scrollRangeToVisible:NSMakeRange(_storage.length, 0)]; }
- (void)copy:(id)sender {
    if (!_selected.length || _secure) return;
    NSPasteboard *pb = [NSPasteboard generalPasteboard];
    [pb clearContents];
    [pb setString:[_storage.string substringWithRange:_selected] forType:NSPasteboardTypeString];
}
- (void)cut:(id)sender {
    if (_secure) return;
    [self copy:sender];
    if (_editable) [self _bn_replace:_selected with:@""];
}
- (void)paste:(id)sender {
    NSString *s = [[NSPasteboard generalPasteboard] stringForType:NSPasteboardTypeString];
    if (s) [self insertText:s];
}
/* NSTextInputClient. */
- (void)setMarkedText:(id)text selectedRange:(NSRange)sel replacementRange:(NSRange)r {
    NSString *s = [text isKindOfClass:[NSAttributedString class]] ? [text string] : text;
    NSRange target = r.location != NSNotFound ? r : (_marked.length ? _marked : _selected);
    [_storage replaceCharactersInRange:target withString:s ?: @""];
    _marked = NSMakeRange(target.location, s.length);
    _selected = NSMakeRange(target.location + sel.location, sel.length);
    self.needsDisplay = YES;
}
- (void)unmarkText { _marked = NSMakeRange(NSNotFound, 0); }
- (BOOL)hasMarkedText { return _marked.location != NSNotFound && _marked.length > 0; }
- (NSRange)markedRange { return self.hasMarkedText ? _marked : NSMakeRange(NSNotFound, 0); }
- (NSArray<NSAttributedStringKey> *)validAttributesForMarkedText { return @[]; }
- (NSAttributedString *)attributedSubstringForProposedRange:(NSRange)r actualRange:(NSRangePointer)actual {
    NSUInteger n = _storage.length;
    if (r.location >= n) return nil;
    r.length = MIN(r.length, n - r.location);
    if (actual) *actual = r;
    return [_storage attributedSubstringFromRange:r];
}
- (NSRect)_bn_rectForIndex:(NSUInteger)i {
    NSString *str = self._bn_shown;
    NSFont *f = self.font;
    CGFloat lh = ceil(f.ascender - f.descender);
    NSUInteger line = 0, start = 0;
    for (NSUInteger k = 0; k < i && k < str.length; k++)
        if ([str characterAtIndex:k] == '\n') {
            line++;
            start = k + 1;
        }
    NSString *prefix = [str substringWithRange:NSMakeRange(start, MIN(i, str.length) - start)];
    CGFloat x = [prefix sizeWithAttributes:self._bn_attributes].width;
    return NSMakeRect(_inset.width + _container.lineFragmentPadding + x, _inset.height + line * lh, 1, lh);
}
- (NSRect)firstRectForCharacterRange:(NSRange)r actualRange:(NSRangePointer)actual {
    if (actual) *actual = r;
    NSRect local = [self _bn_rectForIndex:r.location];
    return self.window ? [self.window convertRectToScreen:[self convertRect:local toView:nil]] : local;
}
/* The insertion point nearest `p` (view coordinates): on the line under
 * it, the character boundary closest to its x. */
- (NSUInteger)_bn_indexForPoint:(NSPoint)p {
    NSString *str = self._bn_shown;
    NSUInteger n = str.length;
    NSFont *f = self.font;
    CGFloat lh = ceil(f.ascender - f.descender);
    NSInteger line = lh > 0 ? (NSInteger)floor((p.y - _inset.height) / lh) : 0;
    if (line < 0) return 0;
    NSUInteger start = 0;
    for (NSInteger k = 0; k < line; k++) {
        NSRange nl = [str rangeOfString:@"\n" options:0 range:NSMakeRange(start, n - start)];
        if (nl.location == NSNotFound) return n;   /* below the last line */
        start = nl.location + 1;
    }
    NSRange nl = [str rangeOfString:@"\n" options:0 range:NSMakeRange(start, n - start)];
    NSUInteger end = nl.location == NSNotFound ? n : nl.location;
    CGFloat x = p.x - _inset.width - _container.lineFragmentPadding, before = 0;
    NSDictionary *attrs = self._bn_attributes;
    for (NSUInteger i = start; i < end;) {
        NSRange c = [str rangeOfComposedCharacterSequenceAtIndex:i];
        CGFloat after = [[str substringWithRange:NSMakeRange(start, NSMaxRange(c) - start)] sizeWithAttributes:attrs].width;
        if (x < (before + after) / 2) return i;
        before = after;
        i = NSMaxRange(c);
    }
    return end;
}
- (NSUInteger)characterIndexForInsertionAtPoint:(NSPoint)p { return [self _bn_indexForPoint:p]; }
- (NSUInteger)characterIndexForPoint:(NSPoint)screenPoint {
    NSPoint p = screenPoint;
    if (self.window) p = [self convertPoint:[self.window convertPointFromScreen:screenPoint] fromView:nil];
    return [self _bn_indexForPoint:p];
}
/* A click puts the insertion point there (shift extends the selection, a
 * double click selects the word); dragging selects from where it began. */
static const char k_tv_anchor;
- (void)mouseDown:(NSEvent *)event {
    if (!self.isSelectable && !self.isEditable) {
        [super mouseDown:event];
        return;
    }
    NSUInteger i = [self _bn_indexForPoint:[self convertPoint:event.locationInWindow fromView:nil]];
    NSUInteger anchor = i;
    if (event.modifierFlags & NSEventModifierFlagShift) {
        anchor = i < _selected.location ? NSMaxRange(_selected) : _selected.location;
        self.selectedRange = NSMakeRange(MIN(anchor, i), (NSUInteger)labs((long)anchor - (long)i));
    } else if (event.clickCount >= 3 && _storage.length) {
        /* the paragraph (with its line ending) */
        NSUInteger start, end;
        [_storage.string getParagraphStart:&start end:&end contentsEnd:NULL forRange:NSMakeRange(MIN(i, _storage.length), 0)];
        self.selectedRange = NSMakeRange(start, end - start);
        anchor = start;
    } else if (event.clickCount == 2 && _storage.length) {
        /* the run of letters and digits around the click (or the one character) */
        NSString *str = _storage.string;
        NSCharacterSet *word = NSCharacterSet.alphanumericCharacterSet;
        NSUInteger at = MIN(i, str.length - 1), lo = at, hi = at + 1;
        if ([word characterIsMember:[str characterAtIndex:at]]) {
            while (lo > 0 && [word characterIsMember:[str characterAtIndex:lo - 1]]) lo--;
            while (hi < str.length && [word characterIsMember:[str characterAtIndex:hi]]) hi++;
        }
        NSRange w = NSMakeRange(lo, hi - lo);
        self.selectedRange = w;
        anchor = w.location;
    } else {
        self.selectedRange = NSMakeRange(i, 0);
    }
    objc_setAssociatedObject(self, &k_tv_anchor, @(anchor), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (void)mouseDragged:(NSEvent *)event {
    NSNumber *a = objc_getAssociatedObject(self, &k_tv_anchor);
    if (!a) return;
    NSUInteger anchor = a.unsignedIntegerValue, i = [self _bn_indexForPoint:[self convertPoint:event.locationInWindow fromView:nil]];
    self.selectedRange = NSMakeRange(MIN(anchor, i), (NSUInteger)labs((long)anchor - (long)i));
}
- (void)mouseUp:(NSEvent *)event {
    objc_setAssociatedObject(self, &k_tv_anchor, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (void)drawRect:(NSRect)dirty {
    NSRect b = self.bounds;
    if (_drawsBackground && _backgroundColor) {
        [_backgroundColor setFill];
        NSRectFill(dirty);
    }
    CGFloat pad = _container.lineFragmentPadding;
    NSRect textRect = NSMakeRect(_inset.width + pad, _inset.height, MAX(0, b.size.width - 2 * (_inset.width + pad)),
                                 MAX(0, b.size.height - 2 * _inset.height));
    if (_selected.length) {
        NSRect a = [self _bn_rectForIndex:_selected.location], z = [self _bn_rectForIndex:NSMaxRange(_selected)];
        [NSColor.selectedTextBackgroundColor setFill];
        if (a.origin.y == z.origin.y) NSRectFill(NSMakeRect(a.origin.x, a.origin.y, z.origin.x - a.origin.x, a.size.height));
        else NSRectFill(NSMakeRect(textRect.origin.x, a.origin.y, textRect.size.width, NSMaxY(z) - a.origin.y));
    }
    if (_secure) [self._bn_shown drawInRect:textRect withAttributes:self._bn_attributes];
    else if (_storage.length) [_storage drawInRect:textRect];
    if (_editable && self.window.firstResponder == self && !_selected.length) {
        [_insertionPointColor setFill];
        NSRectFill([self _bn_rectForIndex:_selected.location]);
    }
}
@end

/* Writing Tools (an Apple Intelligence feature) is not offered here; the
 * settings are kept so they read back. Shared by text fields and views. */
static const char k_writing_allows, k_writing_behavior, k_writing_options, k_completion;
#define WRITING_TOOLS                                                                                         \
    -(BOOL)allowsWritingTools {                                                                               \
        NSNumber *n = objc_getAssociatedObject(self, &k_writing_allows);                                      \
        return n ? n.boolValue : YES;                                                                         \
    }                                                                                                         \
    -(void)setAllowsWritingTools : (BOOL)b {                                                                  \
        objc_setAssociatedObject(self, &k_writing_allows, @(b), OBJC_ASSOCIATION_RETAIN_NONATOMIC);           \
    }                                                                                                         \
    -(NSWritingToolsBehavior)writingToolsBehavior {                                                           \
        return [objc_getAssociatedObject(self, &k_writing_behavior) integerValue];                            \
    }                                                                                                         \
    -(void)setWritingToolsBehavior : (NSWritingToolsBehavior)b {                                              \
        objc_setAssociatedObject(self, &k_writing_behavior, @(b), OBJC_ASSOCIATION_RETAIN_NONATOMIC);         \
    }                                                                                                         \
    -(NSWritingToolsResultOptions)allowedWritingToolsResultOptions {                                          \
        return [objc_getAssociatedObject(self, &k_writing_options) unsignedIntegerValue];                     \
    }                                                                                                         \
    -(void)setAllowedWritingToolsResultOptions : (NSWritingToolsResultOptions)o {                             \
        objc_setAssociatedObject(self, &k_writing_options, @(o), OBJC_ASSOCIATION_RETAIN_NONATOMIC);          \
    }
@implementation NSTextField (BittenWritingTools)
WRITING_TOOLS
- (BOOL)isAutomaticTextCompletionEnabled { return [objc_getAssociatedObject(self, &k_completion) boolValue]; }
- (void)setAutomaticTextCompletionEnabled:(BOOL)b {
    objc_setAssociatedObject(self, &k_completion, @(b), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end
/* The rest of NSText's and NSTextView's settings. Alignment, writing
 * direction and the default paragraph style shape the text (as a paragraph
 * style on the whole text and on what is typed next); the others are kept
 * and reported back. */
static const char k_tv_align, k_tv_direction, k_tv_paragraph, k_tv_marked, k_tv_selectedAttrs, k_tv_link,
    k_tv_flags, k_tv_prediction, k_tv_bgchange;
@implementation NSTextView (BittenTextSettings)
- (void)_bn_applyParagraphStyle {
    NSMutableParagraphStyle *p = [(self.defaultParagraphStyle ?: NSParagraphStyle.defaultParagraphStyle) mutableCopy];
    p.alignment = self.alignment;
    p.baseWritingDirection = self.baseWritingDirection;
    NSMutableDictionary *typing = [self.typingAttributes mutableCopy];
    typing[NSParagraphStyleAttributeName] = p;
    self.typingAttributes = typing;
    NSMutableAttributedString *storage = self.textStorage;
    if (storage.length) [storage addAttribute:NSParagraphStyleAttributeName value:p range:NSMakeRange(0, storage.length)];
    self.needsDisplay = YES;
}
- (NSTextAlignment)alignment { return [objc_getAssociatedObject(self, &k_tv_align) integerValue]; }
- (void)setAlignment:(NSTextAlignment)a {
    objc_setAssociatedObject(self, &k_tv_align, @(a), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [self _bn_applyParagraphStyle];
}
- (NSWritingDirection)baseWritingDirection {
    NSNumber *n = objc_getAssociatedObject(self, &k_tv_direction);
    return n ? n.integerValue : NSWritingDirectionNatural;
}
- (void)setBaseWritingDirection:(NSWritingDirection)d {
    objc_setAssociatedObject(self, &k_tv_direction, @(d), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [self _bn_applyParagraphStyle];
}
- (NSParagraphStyle *)defaultParagraphStyle { return objc_getAssociatedObject(self, &k_tv_paragraph); }
- (void)setDefaultParagraphStyle:(NSParagraphStyle *)p {
    objc_setAssociatedObject(self, &k_tv_paragraph, [p copy], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (p) objc_setAssociatedObject(self, &k_tv_align, @(p.alignment), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [self _bn_applyParagraphStyle];
}
- (NSDictionary *)markedTextAttributes { return objc_getAssociatedObject(self, &k_tv_marked) ?: @{}; }
- (void)setMarkedTextAttributes:(NSDictionary *)a { objc_setAssociatedObject(self, &k_tv_marked, [a copy], OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (NSDictionary *)selectedTextAttributes {
    return objc_getAssociatedObject(self, &k_tv_selectedAttrs) ?: @{NSBackgroundColorAttributeName : NSColor.selectedTextBackgroundColor};
}
- (void)setSelectedTextAttributes:(NSDictionary *)a {
    objc_setAssociatedObject(self, &k_tv_selectedAttrs, [a copy], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (NSDictionary *)linkTextAttributes {
    return objc_getAssociatedObject(self, &k_tv_link) ?: @{NSForegroundColorAttributeName : NSColor.linkColor,
                                                            NSUnderlineStyleAttributeName : @1};
}
- (void)setLinkTextAttributes:(NSDictionary *)a { objc_setAssociatedObject(self, &k_tv_link, [a copy], OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
/* on/off settings kept as bits */
enum { TV_RULER = 1, TV_RULER_VISIBLE = 2, TV_INSPECTOR = 4, TV_QUOTES = 8, TV_DASHES = 16, TV_REPLACE = 32,
       TV_SPELLING = 64, TV_LINKS = 128, TV_DATA = 256, TV_COMPLETION = 512, TV_GRAMMAR = 1024, TV_SMART = 2048 };
static BOOL tv_flag(id tv, unsigned bit) { return ([objc_getAssociatedObject(tv, &k_tv_flags) unsignedIntValue] & bit) != 0; }
static void tv_set_flag(id tv, unsigned bit, BOOL on) {
    unsigned v = [objc_getAssociatedObject(tv, &k_tv_flags) unsignedIntValue];
    v = on ? v | bit : v & ~bit;
    objc_setAssociatedObject(tv, &k_tv_flags, @(v), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (BOOL)usesRuler { return tv_flag(self, TV_RULER); }
- (void)setUsesRuler:(BOOL)b { tv_set_flag(self, TV_RULER, b); }
- (BOOL)isRulerVisible { return tv_flag(self, TV_RULER_VISIBLE); }
- (void)setRulerVisible:(BOOL)b { tv_set_flag(self, TV_RULER_VISIBLE, b); }
- (BOOL)usesInspectorBar { return tv_flag(self, TV_INSPECTOR); }
- (void)setUsesInspectorBar:(BOOL)b { tv_set_flag(self, TV_INSPECTOR, b); }
- (BOOL)isAutomaticQuoteSubstitutionEnabled { return tv_flag(self, TV_QUOTES); }
- (void)setAutomaticQuoteSubstitutionEnabled:(BOOL)b { tv_set_flag(self, TV_QUOTES, b); }
- (BOOL)isAutomaticDashSubstitutionEnabled { return tv_flag(self, TV_DASHES); }
- (void)setAutomaticDashSubstitutionEnabled:(BOOL)b { tv_set_flag(self, TV_DASHES, b); }
- (BOOL)isAutomaticTextReplacementEnabled { return tv_flag(self, TV_REPLACE); }
- (void)setAutomaticTextReplacementEnabled:(BOOL)b { tv_set_flag(self, TV_REPLACE, b); }
- (BOOL)isAutomaticSpellingCorrectionEnabled { return tv_flag(self, TV_SPELLING); }
- (void)setAutomaticSpellingCorrectionEnabled:(BOOL)b { tv_set_flag(self, TV_SPELLING, b); }
- (BOOL)isAutomaticLinkDetectionEnabled { return tv_flag(self, TV_LINKS); }
- (void)setAutomaticLinkDetectionEnabled:(BOOL)b { tv_set_flag(self, TV_LINKS, b); }
- (BOOL)isAutomaticDataDetectionEnabled { return tv_flag(self, TV_DATA); }
- (void)setAutomaticDataDetectionEnabled:(BOOL)b { tv_set_flag(self, TV_DATA, b); }
- (BOOL)isAutomaticTextCompletionEnabled { return tv_flag(self, TV_COMPLETION); }
- (void)setAutomaticTextCompletionEnabled:(BOOL)b { tv_set_flag(self, TV_COMPLETION, b); }
- (BOOL)isGrammarCheckingEnabled { return tv_flag(self, TV_GRAMMAR); }
- (void)setGrammarCheckingEnabled:(BOOL)b { tv_set_flag(self, TV_GRAMMAR, b); }
- (BOOL)smartInsertDeleteEnabled { return tv_flag(self, TV_SMART); }
- (void)setSmartInsertDeleteEnabled:(BOOL)b { tv_set_flag(self, TV_SMART, b); }
- (BOOL)allowsDocumentBackgroundColorChange { return [objc_getAssociatedObject(self, &k_tv_bgchange) boolValue]; }
- (void)setAllowsDocumentBackgroundColorChange:(BOOL)b {
    objc_setAssociatedObject(self, &k_tv_bgchange, @(b), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (NSInteger)inlinePredictionType { return [objc_getAssociatedObject(self, &k_tv_prediction) integerValue]; }
- (void)setInlinePredictionType:(NSInteger)t {
    objc_setAssociatedObject(self, &k_tv_prediction, @(t), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (void)setMathExpressionCompletionType:(NSInteger)t {}
- (id)textContentStorage { return nil; } /* TextKit 1 only */
- (void)setSelectedRange:(NSRange)r affinity:(NSInteger)a stillSelecting:(BOOL)still { self.selectedRange = r; }
/* paragraph settings for part of the text */
- (void)_bn_paragraphs:(NSRange)r change:(void (^)(NSMutableParagraphStyle *))change {
    NSMutableAttributedString *storage = self.textStorage;
    if (NSMaxRange(r) > storage.length) return;
    if (!r.length) { /* an empty range sets what is typed there next */
        NSMutableDictionary *typing = [self.typingAttributes mutableCopy];
        NSMutableParagraphStyle *p = [(typing[NSParagraphStyleAttributeName] ?: NSParagraphStyle.defaultParagraphStyle) mutableCopy];
        change(p);
        typing[NSParagraphStyleAttributeName] = p;
        self.typingAttributes = typing;
        return;
    }
    NSRange whole = [storage.string paragraphRangeForRange:r];
    [storage enumerateAttribute:NSParagraphStyleAttributeName inRange:whole options:0
                     usingBlock:^(id value, NSRange sub, BOOL *stop) {
                         NSMutableParagraphStyle *p = [(value ?: NSParagraphStyle.defaultParagraphStyle) mutableCopy];
                         change(p);
                         [storage addAttribute:NSParagraphStyleAttributeName value:p range:sub];
                     }];
    self.needsDisplay = YES;
}
- (void)setAlignment:(NSTextAlignment)a range:(NSRange)r {
    [self _bn_paragraphs:r change:^(NSMutableParagraphStyle *p) { p.alignment = a; }];
}
- (void)setBaseWritingDirection:(NSWritingDirection)d range:(NSRange)r {
    [self _bn_paragraphs:r change:^(NSMutableParagraphStyle *p) { p.baseWritingDirection = d; }];
}
- (NSAttributedString *)attributedString { return [self.textStorage copy] ?: [[NSAttributedString alloc] init]; }
/* replaces text as typing would: asks first, then reports the change */
- (BOOL)performValidatedReplacementInRange:(NSRange)r withAttributedString:(NSAttributedString *)s {
    if (NSMaxRange(r) > self.textStorage.length) return NO;
    if (![self shouldChangeTextInRange:r replacementString:s.string]) return NO;
    [self.textStorage replaceCharactersInRange:r withAttributedString:s ?: [[NSAttributedString alloc] init]];
    self.selectedRange = NSMakeRange(r.location + s.length, 0);
    [self didChangeText];
    return YES;
}
- (void)showFindIndicatorForRange:(NSRange)r { [self scrollRangeToVisible:r]; }
- (void)breakUndoCoalescing {}
- (void)invalidateTextContainerOrigin {}
- (void)updateInsertionPointStateAndRestartTimer:(BOOL)restart { self.needsDisplay = YES; }
- (void)alignLeft:(id)sender { [self setAlignment:NSTextAlignmentLeft range:self.selectedRange]; }
- (void)alignRight:(id)sender { [self setAlignment:NSTextAlignmentRight range:self.selectedRange]; }
- (void)alignCenter:(id)sender { [self setAlignment:NSTextAlignmentCenter range:self.selectedRange]; }
- (void)alignJustified:(id)sender { [self setAlignment:NSTextAlignmentJustified range:self.selectedRange]; }
/* programmatic edits: no delegate check, as in AppKit */
- (void)replaceCharactersInRange:(NSRange)r withString:(NSString *)s {
    NSMutableAttributedString *storage = self.textStorage;
    if (NSMaxRange(r) > storage.length) return;
    [storage replaceCharactersInRange:r withAttributedString:[[NSAttributedString alloc] initWithString:s ?: @""
                                                                                            attributes:self.typingAttributes]];
    self.needsDisplay = YES;
}
- (void)delete:(id)sender {
    NSRange r = self.selectedRange;
    if (r.length && [self shouldChangeTextInRange:r replacementString:@""]) {
        [self.textStorage deleteCharactersInRange:r];
        self.selectedRange = NSMakeRange(r.location, 0);
        [self didChangeText];
    }
}
/* The context menu: the view's own menu if it has one, else AppKit's
 * standard text menu (Cut, Copy, Paste, and the case transformations),
 * which the delegate may change. */
+ (NSMenu *)defaultMenu {
    NSMenu *m = [[NSMenu alloc] initWithTitle:@"Text"];
    [m addItemWithTitle:@"Cut" action:@selector(cut:) keyEquivalent:@""];
    [m addItemWithTitle:@"Copy" action:@selector(copy:) keyEquivalent:@""];
    [m addItemWithTitle:@"Paste" action:@selector(paste:) keyEquivalent:@""];
    [m addItem:[NSMenuItem separatorItem]];
    NSMenuItem *transform = [m addItemWithTitle:@"Transformations" action:NULL keyEquivalent:@""];
    NSMenu *sub = [[NSMenu alloc] initWithTitle:@"Transformations"];
    [sub addItemWithTitle:@"Make Upper Case" action:@selector(uppercaseWord:) keyEquivalent:@""];
    [sub addItemWithTitle:@"Make Lower Case" action:@selector(lowercaseWord:) keyEquivalent:@""];
    [sub addItemWithTitle:@"Capitalize" action:@selector(capitalizeWord:) keyEquivalent:@""];
    transform.submenu = sub;
    return m;
}
- (NSMenu *)menuForEvent:(NSEvent *)event {
    if (self.menu) return self.menu;
    if (!_selectable) return nil;
    NSMenu *m = [[self class] defaultMenu];
    m.autoenablesItems = NO;
    BOOL hasText = [[NSPasteboard generalPasteboard] stringForType:NSPasteboardTypeString].length > 0;
    for (NSMenuItem *item in m.itemArray) {
        item.target = self;
        if (item.action == @selector(cut:)) item.enabled = _editable && _selected.length > 0;
        else if (item.action == @selector(copy:)) item.enabled = _selected.length > 0;
        else if (item.action == @selector(paste:)) item.enabled = _editable && hasText;
        for (NSMenuItem *subItem in item.submenu.itemArray) {
            subItem.target = self;
            subItem.enabled = _editable && _selected.length > 0;
        }
        if (item.submenu) item.submenu.autoenablesItems = NO;
    }
    id d = self.delegate;
    if ([d respondsToSelector:@selector(textView:menu:forEvent:atIndex:)]) {
        NSUInteger at = [self characterIndexForInsertionAtPoint:[self.window convertPointToScreen:event.locationInWindow]];
        m = ((NSMenu * (*)(id, SEL, NSTextView *, NSMenu *, NSEvent *, NSUInteger))objc_msgSend)(
            d, @selector(textView:menu:forEvent:atIndex:), self, m, event, at);
    }
    return m;
}
/* Case changes of the selection (the word at the insertion point when none). */
- (void)_bn_transformSelection:(NSString * (^)(NSString *))change {
    NSRange r = _selected;
    if (!r.length) {
        NSUInteger lo = [self _bn_wordLeftFrom:_selected.location], hi = [self _bn_wordRightFrom:lo];
        r = NSMakeRange(lo, hi - lo);
    }
    if (!r.length || !_editable) return;
    NSString *s = change([_storage.string substringWithRange:r]);
    [self _bn_replace:r with:s];
    self.selectedRange = NSMakeRange(r.location, s.length);
}
- (void)uppercaseWord:(id)sender { [self _bn_transformSelection:^(NSString *s) { return s.uppercaseString; }]; }
- (void)lowercaseWord:(id)sender { [self _bn_transformSelection:^(NSString *s) { return s.lowercaseString; }]; }
- (void)capitalizeWord:(id)sender { [self _bn_transformSelection:^(NSString *s) { return s.capitalizedString; }]; }

- (id)_bn_undoManager {
    return [self respondsToSelector:@selector(undoManager)] ? ((id (*)(id, SEL))objc_msgSend)(self, @selector(undoManager)) : nil;
}
- (void)undo:(id)sender { ((void (*)(id, SEL))objc_msgSend)(self._bn_undoManager, @selector(undo)); }
- (void)redo:(id)sender { ((void (*)(id, SEL))objc_msgSend)(self._bn_undoManager, @selector(redo)); }
- (void)setFont:(NSFont *)font range:(NSRange)r {
    if (font && NSMaxRange(r) <= self.textStorage.length) [self.textStorage addAttribute:NSFontAttributeName value:font range:r];
    self.needsDisplay = YES;
}
- (void)setTextColor:(NSColor *)color range:(NSRange)r {
    if (NSMaxRange(r) > self.textStorage.length) return;
    if (color) [self.textStorage addAttribute:NSForegroundColorAttributeName value:color range:r];
    else [self.textStorage removeAttribute:NSForegroundColorAttributeName range:r];
    self.needsDisplay = YES;
}
@end

@implementation NSTextView (BittenWritingTools)
WRITING_TOOLS
- (BOOL)usesAdaptiveColorMappingForDarkAppearance {
    return [objc_getAssociatedObject(self, @selector(usesAdaptiveColorMappingForDarkAppearance)) boolValue];
}
- (void)setUsesAdaptiveColorMappingForDarkAppearance:(BOOL)b {
    objc_setAssociatedObject(self, @selector(usesAdaptiveColorMappingForDarkAppearance), @(b), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end

/* The cell class set for a control class (cells: AppKitCells.m). */
@implementation NSControl (BittenCellClass)
+ (void)setCellClass:(Class)c { objc_setAssociatedObject(self, @selector(cellClass), c, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (BOOL)isContinuous { return [objc_getAssociatedObject(self, @selector(isContinuous)) boolValue]; }
- (void)setContinuous:(BOOL)b {
    objc_setAssociatedObject(self, @selector(isContinuous), @(b), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end
