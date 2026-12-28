/* Shared by text fields and the text view that edits them. */
#import <AppKit/AppKit.h>

enum {
    NSTextMovementReturn = 0x10, NSTextMovementTab = 0x11, NSTextMovementBacktab = 0x12, NSTextMovementCancel = 0x17,
};

@interface NSObject (BittenFormatters)
- (NSString *)stringForObjectValue:(id)value;
- (NSString *)editingStringForObjectValue:(id)value;
- (BOOL)getObjectValue:(id *)value forString:(NSString *)string errorDescription:(NSString **)error;
@end

NSString *bn_bullets(NSUInteger n);
/* Whether a colour is one that turns white on a selected row. */
BOOL bn_is_text_color(NSColor *c);
NSAttributedString *bn_dressed(NSAttributedString *own, NSDictionary *otherwise); /* attributes for where it has none */

@interface NSTextView (BittenFieldEditor)
/* Shows a bullet for each character and never copies its text. */
- (void)_bn_setSecure:(BOOL)secure;
- (BOOL)_bn_isSecure;
- (NSRect)_bn_rectForIndex:(NSUInteger)index;
- (NSSize)_bn_textSize;
- (void)_bn_detachAsFieldEditor;
- (void)_bn_forceEndEditing;
- (void)delete:(id)sender;
@end

@interface NSTextField (BittenEditing)
- (NSEdgeInsets)_bn_insets;
- (NSTextView *)_bn_editor;
- (void)_bn_layOutEditor;
- (void)_bn_showInEditor:(NSString *)string;
- (BOOL)_bn_isEdited;
- (BOOL)_bn_beginEditing;
- (void)_bn_takeEdited:(NSString *)text;
/* The editor's size in the part of the field that shows it. */
- (NSSize)_bn_editorSizeIn:(NSSize)shown;
/* In the field's text area. */
- (void)_bn_drawText:(NSAttributedString *)text inRect:(NSRect)rect;
- (NSSize)_bn_sizeInWidth:(CGFloat)width;
- (BOOL)_bn_wraps;
/* On a selected row, where text is white. */
- (void)_bn_setOnSelection:(BOOL)b;
- (NSColor *)_bn_drawnColor;
- (BOOL)_bn_laidOutInWidth:(CGFloat)width;
- (NSString *)_bn_shownPlaceholder;
- (NSAttributedString *)_bn_shownString;
- (void)_bn_editingEndedBy:(NSInteger)movement in:(NSWindow *)window;
- (void)_bn_setSendsActionOnEndEditing:(BOOL)b;
- (void)textDidChange:(NSNotification *)n;
- (BOOL)textView:(NSTextView *)editor doCommandBySelector:(SEL)command;
@end
@interface NSControl (BittenValues)
/* Writes what the user did to what the control is bound to. */
- (void)_bn_pushBindings;
- (BOOL)_bn_updatesContinuously;
- (void)_bn_storeObject:(id)object string:(NSString *)string;
@end
@interface NSSearchField (BittenEditing)
@property BOOL sendsWholeSearchString;
@end
@interface NSWindow (BittenFieldEditor)
- (void)_bn_dropFirstResponder;
- (BOOL)performKeyEquivalent:(NSEvent *)event;
- (void)selectKeyViewFollowingView:(NSView *)view;
- (void)selectKeyViewPrecedingView:(NSView *)view;
@end
