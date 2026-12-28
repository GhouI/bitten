/* What NSTextView's parts share: AppKitTextView.m (its text, selection and
 * editing) and AppKitTextViewActions.m (its menu, settings and commands). */
#import <AppKit/AppKit.h>
#import "AppKitFieldEditor.h"

@class _BNTextUndo;
@interface NSTextView () {
    NSTextStorage *_storage;
    NSTextContainer *_container;
    NSLayoutManager *_layoutManager;
    NSRange _selected;
    NSRange _marked;
    NSSize _inset, _minSize, _maxSize;
    NSColor *_insertionPointColor, *_backgroundColor, *_textColor;
    NSFont *_font;
    NSDictionary *_typingAttributes, *_markedTextAttributes, *_selectedTextAttributes, *_linkTextAttributes;
    NSTextAlignment _alignment;
    NSNumber *_writingDirection; /* nil: natural */
    NSNumber *_columnX;           /* where moves up and down began, or nil */
    NSParagraphStyle *_defaultParagraphStyle;
    BOOL _editable, _selectable, _rich, _drawsBackground, _allowsUndo, _hResizable, _vResizable, _fieldEditor,
        _usesFindBar, _importsGraphics, _continuousSpellChecking;
    __weak id<NSTextViewDelegate> _delegate;
    BOOL _secure, _editing, _ending, _forced;
    NSInteger _movement;               /* what is ending the editing */
    _BNTextUndo *_typingUndo; /* the open "Typing" step, extended while typing continues */
}
@end
@interface NSTextView (BittenUndoManager)
- (id)_bn_undoManager;
- (NSUInteger)_bn_wordLeftFrom:(NSUInteger)i;
- (NSUInteger)_bn_wordRightFrom:(NSUInteger)i;
- (void)_bn_replace:(NSRange)r with:(NSString *)s;
@end
