/* NSText and NSTextView: an editable attributed string with a caret and a
 * selection. */
#import <objc/message.h>
#import <objc/runtime.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#import "AppKitTextViewPrivate.h"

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

@implementation NSTextView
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
    tv.autoresizingMask = NSViewWidthSizable;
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
- (NSTextAlignment)alignment { return _alignment; }
- (void)setAlignment:(NSTextAlignment)a {
    _alignment = a;
    [self _bn_applyParagraphStyle];
}
- (NSWritingDirection)baseWritingDirection { return _writingDirection ? _writingDirection.integerValue : NSWritingDirectionNatural; }
- (void)setBaseWritingDirection:(NSWritingDirection)d {
    _writingDirection = @(d);
    [self _bn_applyParagraphStyle];
}
- (NSParagraphStyle *)defaultParagraphStyle { return _defaultParagraphStyle; }
- (void)setDefaultParagraphStyle:(NSParagraphStyle *)p {
    _defaultParagraphStyle = [p copy];
    if (p) _alignment = p.alignment;
    [self _bn_applyParagraphStyle];
}
- (NSDictionary *)markedTextAttributes { return _markedTextAttributes ?: @{}; }
- (void)setMarkedTextAttributes:(NSDictionary *)a { _markedTextAttributes = [a copy]; }
- (NSDictionary *)selectedTextAttributes {
    return _selectedTextAttributes ?: @{NSBackgroundColorAttributeName : NSColor.selectedTextBackgroundColor};
}
- (void)setSelectedTextAttributes:(NSDictionary *)a { _selectedTextAttributes = [a copy]; }
- (NSDictionary *)linkTextAttributes {
    return _linkTextAttributes ?: @{NSForegroundColorAttributeName : NSColor.linkColor, NSUnderlineStyleAttributeName : @1};
}
- (void)setLinkTextAttributes:(NSDictionary *)a { _linkTextAttributes = [a copy]; }
- (void)setDisplaysLinkToolTips:(BOOL)b {}
- (void)setUsesFontPanel:(BOOL)b {}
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
    [self _bn_fitContainer];
    self.needsDisplay = YES;
}
- (NSPoint)textContainerOrigin { return NSMakePoint(_inset.width, _inset.height); }
- (id<NSTextViewDelegate>)delegate { return _delegate; }
- (void)setDelegate:(id<NSTextViewDelegate>)d { _delegate = d; }
- (NSRange)selectedRange { return _selected; }
- (void)setSelectedRange:(NSRange)r {
    _typingUndo = nil; /* typing elsewhere is a new step */
    _columnX = nil;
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
/* In a scroll view the text is never smaller than what shows of it, so a
 * click below the last line still lands in it. */
- (void)sizeToFit {
    NSRect used = [_layoutManager usedRectForTextContainer:_container];
    NSRect f = self.frame;
    NSSize least = _minSize;
    if ([self.superview isKindOfClass:[NSClipView class]]) {
        NSSize shown = self.superview.bounds.size;
        least = NSMakeSize(MAX(least.width, shown.width), MAX(least.height, shown.height));
    }
    if (_vResizable) f.size.height = MIN(_maxSize.height, MAX(least.height, used.size.height + 2 * _inset.height));
    if (_hResizable) f.size.width = MIN(_maxSize.width, MAX(least.width, used.size.width + 2 * _inset.width));
    if (!NSEqualRects(f, self.frame)) self.frame = f;
}
- (void)resizeWithOldSuperviewSize:(NSSize)old {
    [super resizeWithOldSuperviewSize:old];
    if ([self.superview isKindOfClass:[NSClipView class]]) [self sizeToFit];
}
- (void)viewDidMoveToSuperview {
    [super viewDidMoveToSuperview];
    if ([self.superview isKindOfClass:[NSClipView class]]) [self sizeToFit];
}
- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    [self _bn_fitContainer];
}
- (void)_bn_fitContainer {
    if (_container.widthTracksTextView)
        _container.size = NSMakeSize(MAX(0, self.frame.size.width - 2 * _inset.width), _container.size.height);
}
- (void)_bn_setSecure:(BOOL)b { _secure = b; }
- (BOOL)_bn_isSecure { return _secure; }
/* The size of the text on lines of its own, however wide the view is. */
- (NSSize)_bn_textSize {
    NSString *shown = _secure ? bn_bullets(_storage.length) : _storage.string;
    NSSize s = [shown sizeWithAttributes:self._bn_attributes];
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
- (NSRange)_bn_paragraphAt:(NSUInteger)i {
    NSString *str = _storage.string;
    NSUInteger start, end;
    [str getLineStart:&start end:NULL contentsEnd:&end forRange:NSMakeRange(MIN(i, str.length), 0)];
    return NSMakeRange(start, end - start);
}
/* The line as laid out, up to where the insertion point still is on it. */
- (NSRange)_bn_lineAt:(NSUInteger)i {
    NSRange para = [self _bn_paragraphAt:i], line;
    if (!para.length) return para;
    [_layoutManager lineFragmentRectForGlyphAtIndex:MIN(i, _storage.length - 1) effectiveRange:&line];
    NSUInteger end = NSMaxRange(line) < NSMaxRange(para) ? NSMaxRange(line) - 1 : NSMaxRange(para);
    return NSMakeRange(line.location, end - line.location);
}
- (void)moveToBeginningOfLine:(id)s { self.selectedRange = NSMakeRange([self _bn_lineAt:_selected.location].location, 0); }
- (void)moveToEndOfLine:(id)s { self.selectedRange = NSMakeRange(NSMaxRange([self _bn_lineAt:_selected.location]), 0); }
- (void)moveToBeginningOfParagraph:(id)s { self.selectedRange = NSMakeRange([self _bn_paragraphAt:_selected.location].location, 0); }
- (void)moveToEndOfParagraph:(id)s { self.selectedRange = NSMakeRange(NSMaxRange([self _bn_paragraphAt:_selected.location]), 0); }
/* To the line above or below, as near as it has a place to the x the
 * first of several such moves began at. */
- (void)_bn_moveToY:(CGFloat)y from:(NSRect)caret {
    NSNumber *x = _columnX ?: @(caret.origin.x);
    self.selectedRange = NSMakeRange([self _bn_indexForPoint:NSMakePoint(x.doubleValue, y)], 0);
    _columnX = x;
}
- (void)moveUp:(id)s {
    NSRect caret = [self _bn_rectForIndex:_selected.location];
    if (caret.origin.y <= self.textContainerOrigin.y) return [self moveToBeginningOfDocument:s];
    [self _bn_moveToY:caret.origin.y - 1 from:caret];
}
- (void)moveDown:(id)s {
    NSRect caret = [self _bn_rectForIndex:NSMaxRange(_selected)];
    if (NSMaxY(caret) >= NSMaxY([self _bn_rectForIndex:_storage.length])) return [self moveToEndOfDocument:s];
    [self _bn_moveToY:NSMaxY(caret) + 1 from:caret];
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
- (void)moveToBeginningOfParagraphAndModifySelection:(id)s { [self _bn_extend:@selector(moveToBeginningOfParagraph:) forward:NO]; }
- (void)moveToEndOfParagraphAndModifySelection:(id)s { [self _bn_extend:@selector(moveToEndOfParagraph:) forward:YES]; }
- (void)moveToBeginningOfDocumentAndModifySelection:(id)s { [self _bn_extend:@selector(moveToBeginningOfDocument:) forward:NO]; }
- (void)moveToEndOfDocumentAndModifySelection:(id)s { [self _bn_extend:@selector(moveToEndOfDocument:) forward:YES]; }
- (void)moveToLeftEndOfLineAndModifySelection:(id)s { [self _bn_extend:@selector(moveToBeginningOfLine:) forward:NO]; }
- (void)moveToRightEndOfLineAndModifySelection:(id)s { [self _bn_extend:@selector(moveToEndOfLine:) forward:YES]; }
- (void)moveToLeftEndOfLine:(id)s { [self moveToBeginningOfLine:s]; }
- (void)moveToRightEndOfLine:(id)s { [self moveToEndOfLine:s]; }

- (void)deleteToEndOfParagraph:(id)s {
    NSRange line = [self _bn_paragraphAt:_selected.location];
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
/* Where the insertion point before a character is drawn. */
- (NSRect)_bn_rectForIndex:(NSUInteger)i {
    NSPoint o = self.textContainerOrigin;
    NSRect extra = _layoutManager.extraLineFragmentRect;
    if (i >= _storage.length && extra.size.height > 0)
        return NSMakeRect(o.x + _container.lineFragmentPadding, o.y + extra.origin.y, 1, extra.size.height);
    NSRect line = [_layoutManager lineFragmentRectForGlyphAtIndex:i effectiveRange:NULL];
    return NSMakeRect(o.x + [_layoutManager locationForGlyphAtIndex:i].x, o.y + line.origin.y, 1, line.size.height);
}
- (NSRect)firstRectForCharacterRange:(NSRange)r actualRange:(NSRangePointer)actual {
    if (actual) *actual = r;
    NSRect local = [self _bn_rectForIndex:r.location];
    return self.window ? [self.window convertRectToScreen:[self convertRect:local toView:nil]] : local;
}
/* The insertion point nearest `p` (view coordinates): on the line at its
 * height, the character boundary closest to its x. Past the end of a line
 * that wraps it stays on that line, before the last character. */
- (NSUInteger)_bn_indexForPoint:(NSPoint)p {
    NSUInteger n = _storage.length;
    p.x -= self.textContainerOrigin.x;
    p.y -= self.textContainerOrigin.y;
    if (p.y < 0 || !n) return 0;
    NSRange line;
    NSRect last = [_layoutManager lineFragmentRectForGlyphAtIndex:n effectiveRange:NULL];
    if (p.y >= NSMaxY(last)) return n;
    CGFloat through = 0;
    NSUInteger i = [_layoutManager glyphIndexForPoint:p inTextContainer:_container fractionOfDistanceThroughGlyph:&through];
    if (i >= n) return n;
    NSRange c = [_storage.string rangeOfComposedCharacterSequenceAtIndex:i];
    if (c.length > 1) {
        CGFloat left = [_layoutManager locationForGlyphAtIndex:c.location].x, right = [self _bn_rectForIndex:NSMaxRange(c)].origin.x;
        through = p.x + self.textContainerOrigin.x > (left + right) / 2 ? 1 : 0;
    }
    if (through < 0.5) return c.location;
    [_layoutManager lineFragmentRectForGlyphAtIndex:i effectiveRange:&line];
    return NSMaxRange(c) < NSMaxRange(line) || NSMaxRange(line) == n ? NSMaxRange(c) : c.location;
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
- (void)drawViewBackgroundInRect:(NSRect)rect {
    if (!_drawsBackground || !_backgroundColor) return;
    [_backgroundColor setFill];
    NSRectFill(rect);
}
- (BOOL)shouldDrawInsertionPoint { return _editable && self.window.firstResponder == self && !_selected.length; }
- (void)drawRect:(NSRect)dirty {
    [self drawViewBackgroundInRect:dirty];
    NSPoint o = self.textContainerOrigin;
    NSRange shown = [_layoutManager glyphRangeForBoundingRect:NSOffsetRect(dirty, -o.x, -o.y) inTextContainer:_container];
    NSRange selected = NSIntersectionRange(_selected, shown);
    [_layoutManager drawBackgroundForGlyphRange:shown atPoint:o];
    if (selected.length) {
        NSUInteger n;
        const NSRect *rects = [_layoutManager rectArrayForCharacterRange:selected withinSelectedCharacterRange:_selected
                                                         inTextContainer:_container rectCount:&n];
        [self.selectedTextAttributes[NSBackgroundColorAttributeName] ?: NSColor.selectedTextBackgroundColor setFill];
        for (NSUInteger i = 0; i < n; i++) NSRectFill(NSOffsetRect(rects[i], o.x, o.y));
    }
    [_layoutManager drawGlyphsForGlyphRange:shown atPoint:o];
    if (self.shouldDrawInsertionPoint) {
        [_insertionPointColor setFill];
        NSRectFill([self _bn_rectForIndex:_selected.location]);
    }
}
@end
