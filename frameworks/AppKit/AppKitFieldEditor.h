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

@interface NSTextView (BittenFieldEditor)
/* Shows a bullet for each character and never copies its text. */
- (void)_bn_setSecure:(BOOL)secure;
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
- (void)_bn_editingEndedBy:(NSInteger)movement in:(NSWindow *)window;
- (void)_bn_setSendsActionOnEndEditing:(BOOL)b;
- (void)textDidChange:(NSNotification *)n;
- (BOOL)textView:(NSTextView *)editor doCommandBySelector:(SEL)command;
@end
@interface NSControl (BittenValues)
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
