/* Editing in text fields. A window has one text view, its field editor,
 * that stands in the field being edited: the field is its delegate, and
 * takes the text over when editing ends. */
#import <AppKit/AppKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <math.h>
#import "AppKitFieldEditor.h"
#import "AppKitItemsPrivate.h"

extern void bn_popovers_give_back_key(NSWindow *window); /* AppKitPopover.m */

NSString *bn_bullets(NSUInteger n) { return [@"" stringByPaddingToLength:n withString:@"\u2022" startingAtIndex:0]; }

static const char kEditor, kSecureEditor, kEndSends, kClip, kGiven;

@implementation NSWindow (BittenFieldEditor)
- (NSText *)fieldEditor:(BOOL)create forObject:(id)object {
    id<NSWindowDelegate> d = self.delegate;
    if ([d respondsToSelector:@selector(windowWillReturnFieldEditor:toObject:)]) {
        id own = ((id (*)(id, SEL, id, id))objc_msgSend)(d, @selector(windowWillReturnFieldEditor:toObject:), self, object);
        if ([own isKindOfClass:[NSTextView class]]) return own;
    }
    BOOL secure = [object isKindOfClass:[NSSecureTextField class]];
    const void *key = secure ? &kSecureEditor : &kEditor;
    NSTextView *e = objc_getAssociatedObject(self, key);
    if (!e && create) {
        e = [[NSTextView alloc] initWithFrame:NSZeroRect];
        e.fieldEditor = YES;
        e.richText = NO;
        [e _bn_setSecure:secure];
        objc_setAssociatedObject(self, key, e, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return e;
}
@end

@implementation NSTextField (BittenEditing)
- (NSTextView *)_bn_editor {
    NSClipView *clip = objc_getAssociatedObject(self, &kClip);
    return (NSTextView *)clip.documentView;
}
- (NSText *)currentEditor { return [self _bn_editor]; }
- (BOOL)_bn_sendsActionOnEndEditing { return [objc_getAssociatedObject(self, &kEndSends) boolValue]; }
- (void)_bn_setSendsActionOnEndEditing:(BOOL)b {
    objc_setAssociatedObject(self, &kEndSends, @(b), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (NSRect)_bn_textRect {
    NSEdgeInsets e = [self _bn_insets];
    NSRect b = self.bounds;
    return NSMakeRect(e.left, e.top, MAX(0, b.size.width - e.left - e.right), MAX(0, b.size.height - e.top - e.bottom));
}
/* Puts a value set while the field is edited in its editor. */
- (void)_bn_showInEditor:(NSString *)string {
    NSTextView *e = [self _bn_editor];
    if (!e) return;
    objc_setAssociatedObject(self, &kGiven, string ?: @"", OBJC_ASSOCIATION_COPY_NONATOMIC);
    if ([e.string isEqualToString:string ?: @""]) return;
    e.string = string ?: @"";
    [self _bn_layOutEditor];
}
/* Whether the editor's text is no longer what the field gave it. */
- (BOOL)_bn_isEdited {
    NSTextView *e = [self _bn_editor];
    return e && ![e.string isEqualToString:objc_getAssociatedObject(self, &kGiven) ?: @""];
}
- (NSSize)_bn_editorSizeIn:(NSSize)shown {
    NSSize text = [[self _bn_editor] _bn_textSize];
    return NSMakeSize(MAX(shown.width, ceil(text.width) + 2), MAX(shown.height, ceil(text.height)));
}
/* The editor is as wide as its text, in a clip the size of the field's
 * text area that follows the insertion point. */
- (void)_bn_layOutEditor {
    NSClipView *clip = objc_getAssociatedObject(self, &kClip);
    NSTextView *e = (NSTextView *)clip.documentView;
    if (!e) return;
    NSSize shown = clip.frame.size;
    NSSize size = [self _bn_editorSizeIn:shown];
    CGFloat w = size.width, h = size.height;
    if (e.frame.size.width != w || e.frame.size.height != h) e.frame = NSMakeRect(0, 0, w, h);
    NSRect end = [e _bn_rectForIndex:NSMaxRange(e.selectedRange)];
    NSPoint o = clip.bounds.origin;
    if (NSMaxX(end) > o.x + shown.width) o.x = NSMaxX(end) - shown.width;
    if (end.origin.x < o.x) o.x = end.origin.x;
    if (NSMaxY(end) > o.y + shown.height) o.y = NSMaxY(end) - shown.height;
    if (end.origin.y < o.y) o.y = end.origin.y;
    [clip scrollToPoint:NSMakePoint(MAX(0, MIN(o.x, w - shown.width)), MAX(0, MIN(o.y, h - shown.height)))];
}
- (BOOL)_bn_beginEditing {
    NSWindow *w = self.window;
    if (!w || !self.isEnabled || !(self.isEditable || self.isSelectable)) return NO;
    if ([self _bn_editor]) return YES;
    NSTextView *e = (NSTextView *)[w fieldEditor:YES forObject:self];
    if (![e isKindOfClass:[NSTextView class]]) return NO;
    if (w.firstResponder == e && ![w makeFirstResponder:nil]) return NO;

    NSClipView *clip = [[NSClipView alloc] initWithFrame:[self _bn_textRect]];
    clip.drawsBackground = NO;
    clip.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    e.delegate = nil;
    e.drawsBackground = NO;
    e.editable = self.isEditable;
    e.selectable = YES;
    e.verticallyResizable = e.horizontallyResizable = NO;
    e.textContainer.lineFragmentPadding = 0;
    e.textContainerInset = NSZeroSize;
    e.font = self.font;
    e.textColor = self.textColor;
    e.typingAttributes = @{NSFontAttributeName : self.font, NSForegroundColorAttributeName : self.textColor};
    NSString *text = self.stringValue;
    NSFormatter *f = self.formatter;
    if ([f respondsToSelector:@selector(editingStringForObjectValue:)] && text.length)
        text = [f editingStringForObjectValue:self.objectValue] ?: text;
    e.string = text;
    objc_setAssociatedObject(self, &kGiven, text, OBJC_ASSOCIATION_COPY_NONATOMIC);
    clip.documentView = e;
    [self addSubview:clip];
    objc_setAssociatedObject(self, &kClip, clip, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    e.delegate = (id<NSTextViewDelegate>)self;
    [self _bn_layOutEditor];
    self.needsDisplay = YES;
    return [w makeFirstResponder:e];
}
/* Takes the editor out of the field, leaving the field's value alone. */
- (NSString *)_bn_removeEditor {
    NSClipView *clip = objc_getAssociatedObject(self, &kClip);
    NSTextView *e = (NSTextView *)clip.documentView;
    if (!e) return nil;
    NSString *text = [e.string copy];
    objc_setAssociatedObject(self, &kClip, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (e.delegate == (id)self) e.delegate = nil;
    [e _bn_detachAsFieldEditor];
    [clip removeFromSuperview];
    self.needsDisplay = YES;
    return text;
}

- (BOOL)becomeFirstResponder {
    if (![self _bn_beginEditing]) return NO;
    [[self _bn_editor] selectAll:nil];
    return YES;
}
- (void)selectText:(id)sender {
    if ([self _bn_editor]) {
        [[self _bn_editor] selectAll:nil];
        bn_popovers_give_back_key(self.window);
    }
    else if (self.window) [self.window makeFirstResponder:self];
}
- (void)mouseDown:(NSEvent *)event {
    NSTextView *e = [self _bn_editor];
    if (e) [e mouseDown:event];
    else [super mouseDown:event];
}
- (void)mouseDragged:(NSEvent *)event {
    NSTextView *e = [self _bn_editor];
    if (e) [e mouseDragged:event];
    else [super mouseDragged:event];
}
- (void)mouseUp:(NSEvent *)event {
    NSTextView *e = [self _bn_editor];
    if (e) [e mouseUp:event];
    else [super mouseUp:event];
}

/* The value typed so far, without ending editing. */
- (void)validateEditing {
    NSTextView *e = [self _bn_editor];
    if ([self _bn_isEdited]) [self _bn_takeEdited:e.string];
}
- (BOOL)abortEditing {
    NSTextView *e = [self _bn_editor];
    if (!e) return NO;
    NSWindow *w = self.window;
    [self _bn_removeEditor];
    if (w.firstResponder == e) [w _bn_dropFirstResponder];
    return YES;
}
- (void)_bn_takeEdited:(NSString *)text {
    NSFormatter *f = self.formatter;
    id value = nil;
    NSString *error = nil;
    if (f && [f respondsToSelector:@selector(getObjectValue:forString:errorDescription:)] &&
        [f getObjectValue:&value forString:text errorDescription:&error] && value)
        [self _bn_storeObject:value string:[f stringForObjectValue:value] ?: text];
    else
        [self _bn_storeObject:nil string:text];
}

- (void)_bn_tell:(SEL)method name:(NSString *)name info:(NSDictionary *)more {
    NSTextView *e = [self _bn_editor];
    NSMutableDictionary *info = [NSMutableDictionary dictionaryWithDictionary:more ?: @{}];
    if (e) info[@"NSFieldEditor"] = e;
    NSNotification *n = [NSNotification notificationWithName:name object:self userInfo:info];
    id d = self.delegate;
    if ([d respondsToSelector:method]) ((void (*)(id, SEL, id))objc_msgSend)(d, method, n);
    [[NSNotificationCenter defaultCenter] postNotification:n];
}

/* ---- as the editor's delegate ---- */

- (BOOL)textShouldBeginEditing:(NSText *)editor {
    id d = self.delegate;
    return [d respondsToSelector:@selector(control:textShouldBeginEditing:)]
               ? ((BOOL (*)(id, SEL, id, id))objc_msgSend)(d, @selector(control:textShouldBeginEditing:), self, editor) : YES;
}
- (void)textDidBeginEditing:(NSNotification *)n {
    [self _bn_tell:@selector(controlTextDidBeginEditing:) name:NSControlTextDidBeginEditingNotification info:nil];
}
- (void)textDidChange:(NSNotification *)n {
    [self _bn_layOutEditor];
    if ([self _bn_updatesContinuously]) [self _bn_pushBindings];
    [self _bn_tell:@selector(controlTextDidChange:) name:NSControlTextDidChangeNotification info:nil];
}
- (BOOL)textShouldEndEditing:(NSText *)editor {
    NSFormatter *f = self.formatter;
    id value = nil, d = self.delegate;
    NSString *error = nil, *text = editor.string;
    if (f && text.length && [f respondsToSelector:@selector(getObjectValue:forString:errorDescription:)] &&
        ![f getObjectValue:&value forString:text errorDescription:&error]) {
        BOOL accept = [d respondsToSelector:@selector(control:didFailToFormatString:errorDescription:)] &&
                      ((BOOL (*)(id, SEL, id, id, id))objc_msgSend)(d, @selector(control:didFailToFormatString:errorDescription:),
                                                                    self, text, error);
        if (!accept) {
            NSBeep();
            return NO;
        }
    }
    return [d respondsToSelector:@selector(control:textShouldEndEditing:)]
               ? ((BOOL (*)(id, SEL, id, id))objc_msgSend)(d, @selector(control:textShouldEndEditing:), self, editor) : YES;
}
- (void)textDidEndEditing:(NSNotification *)n {
    NSTextView *e = [self _bn_editor];
    if (!e) return;
    NSInteger movement = [n.userInfo[@"NSTextMovement"] integerValue];
    if (self.isEditable && [self _bn_isEdited]) {
        [self _bn_takeEdited:e.string];
        [self _bn_pushBindings];
    }
    [self _bn_tell:@selector(controlTextDidEndEditing:) name:NSControlTextDidEndEditingNotification
              info:@{@"NSTextMovement" : @(movement)}];
    [self _bn_removeEditor];
    if (movement != NSTextMovementReturn && self.isEditable && [self _bn_sendsActionOnEndEditing])
        [self sendAction:self.action to:self.target];
}
/* Once the editor is out of the field: Return sends the action (with
 * none, it presses the window's default button) and leaves the text
 * selected; Tab goes on to the next field. */
- (void)_bn_editingEndedBy:(NSInteger)movement in:(NSWindow *)window {
    if (movement == NSTextMovementTab) {
        [window selectKeyViewFollowingView:self];
    } else if (movement == NSTextMovementBacktab) {
        [window selectKeyViewPrecedingView:self];
    } else if (movement == NSTextMovementReturn) {
        BOOL sent = self.action && [self sendAction:self.action to:self.target];
        if (window.isVisible && self.window == window && window.firstResponder == window && !self.isHiddenOrHasHiddenAncestor)
            [self selectText:nil];
        NSEvent *event = [NSApp currentEvent];
        if (!sent && event.type == NSEventTypeKeyDown) [window performKeyEquivalent:event];
    }
}
- (BOOL)textView:(NSTextView *)editor doCommandBySelector:(SEL)command {
    id d = self.delegate;
    if ([d respondsToSelector:@selector(control:textView:doCommandBySelector:)] &&
        ((BOOL (*)(id, SEL, id, id, SEL))objc_msgSend)(d, @selector(control:textView:doCommandBySelector:), self, editor, command))
        return YES;
    return NO;
}
@end

@implementation NSSearchField (BittenEditing)
- (void)textDidChange:(NSNotification *)n {
    [super textDidChange:n];
    self.needsDisplay = YES;                /* its cross comes and goes with the text */
    if (!self.sendsWholeSearchString) {
        [self validateEditing];
        [self sendAction:self.action to:self.target];
    }
}
- (BOOL)textView:(NSTextView *)editor doCommandBySelector:(SEL)command {
    if ([super textView:editor doCommandBySelector:command]) return YES;
    if (command != @selector(cancelOperation:)) return NO;
    if (!editor.string.length) {
        bn_search_cancelled(self);
        return NO;
    }
    [editor selectAll:nil];
    [editor delete:nil];
    if (self.sendsWholeSearchString) {
        [self validateEditing];
        [self sendAction:self.action to:self.target];
    }
    bn_search_cancelled(self);
    return YES;
}
@end
