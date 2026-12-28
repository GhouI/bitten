/* Typing in text fields: the window's field editor stands in the field,
 * the field's delegate hears of it, and Return, Tab and a refusal end (or
 * keep) the editing. Control values go through formatters. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

@interface Percent : NSFormatter
@end
@implementation Percent
- (NSString *)stringForObjectValue:(id)v {
    return [v isKindOfClass:[NSNumber class]] ? [NSString stringWithFormat:@"%ld%%", (long)([v doubleValue] * 100)] : nil;
}
- (BOOL)getObjectValue:(id *)v forString:(NSString *)s errorDescription:(NSString **)e {
    if (![s hasSuffix:@"%"]) return NO;
    if (v) *v = @([s doubleValue] / 100);
    return YES;
}
@end

@interface Listener : NSObject <NSTextFieldDelegate>
@property int begins, changes, ends, actions;
@property NSInteger movement;
@property BOOL refuse;
@property (copy) NSString *seen;
@end
@implementation Listener
- (void)controlTextDidBeginEditing:(NSNotification *)n { self.begins++; }
- (void)controlTextDidChange:(NSNotification *)n {
    self.changes++;
    self.seen = [n.object stringValue];
    CHECK(n.userInfo[@"NSFieldEditor"] == [n.object currentEditor]);
}
- (void)controlTextDidEndEditing:(NSNotification *)n {
    self.ends++;
    self.movement = [n.userInfo[@"NSTextMovement"] integerValue];
}
- (BOOL)control:(NSControl *)c textShouldEndEditing:(NSText *)t { return !self.refuse; }
- (void)act:(id)sender {
    self.actions++;
    self.seen = [sender stringValue];
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 200) styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered defer:NO];
        Listener *l = [Listener new];
        NSTextField *a = [[NSTextField alloc] initWithFrame:NSMakeRect(10, 150, 100, 22)];
        NSTextField *b = [[NSTextField alloc] initWithFrame:NSMakeRect(10, 100, 100, 22)];
        a.stringValue = @"one";
        a.delegate = l;
        a.target = l;
        a.action = @selector(act:);
        [w.contentView addSubview:a];
        [w.contentView addSubview:b];
        [w makeKeyAndOrderFront:nil];

        CHECK(a.currentEditor == nil && [w makeFirstResponder:a]);
        NSTextView *e = (NSTextView *)a.currentEditor;
        CHECK(e && w.firstResponder == e && e.isFieldEditor && (id)e.delegate == a);
        CHECK(NSEqualRanges(e.selectedRange, NSMakeRange(0, 3)));
        [e insertText:@"tw" replacementRange:NSMakeRange(NSNotFound, 0)];
        [e insertText:@"o" replacementRange:NSMakeRange(NSNotFound, 0)];
        CHECK([a.stringValue isEqualToString:@"two"] && [l.seen isEqualToString:@"two"]);
        CHECK(l.begins == 1 && l.changes == 2 && l.ends == 0 && l.actions == 0);

        /* Tab goes to the next field, without the action. */
        [e doCommandBySelector:@selector(insertTab:)];
        CHECK(l.ends == 1 && l.movement == 0x11 && l.actions == 0);
        CHECK(a.currentEditor == nil && [a.stringValue isEqualToString:@"two"]);
        CHECK(b.currentEditor != nil && w.firstResponder == b.currentEditor);

        /* Return sends the action and leaves the text selected. */
        [w makeFirstResponder:a];
        [(NSTextView *)a.currentEditor insertText:@"three" replacementRange:NSMakeRange(NSNotFound, 0)];
        [(NSTextView *)a.currentEditor doCommandBySelector:@selector(insertNewline:)];
        CHECK(l.actions == 1 && l.movement == 0x10 && [l.seen isEqualToString:@"three"]);
        CHECK(a.currentEditor && NSEqualRanges([(NSTextView *)a.currentEditor selectedRange], NSMakeRange(0, 5)));

        /* A delegate can keep the editing going. */
        l.refuse = YES;
        CHECK(![w makeFirstResponder:b] && a.currentEditor && w.firstResponder == a.currentEditor);
        l.refuse = NO;
        CHECK([w makeFirstResponder:b] && !a.currentEditor && b.currentEditor);

        /* A value set meanwhile shows in the editor; giving up drops what was typed. */
        b.stringValue = @"set";
        CHECK([b.currentEditor.string isEqualToString:@"set"]);
        [(NSTextView *)b.currentEditor insertText:@"!" replacementRange:NSMakeRange(NSNotFound, 0)];
        CHECK([b abortEditing] && !b.currentEditor && w.firstResponder == w && [b.stringValue isEqualToString:@"set"]);

        /* Disabled fields and labels take no typing. */
        b.enabled = NO;
        CHECK(!b.acceptsFirstResponder);
        b.enabled = YES;

        /* Values, with and without a formatter. */
        b.floatValue = 1.5f;
        CHECK([b.stringValue isEqualToString:@"1.5"] && b.doubleValue == 1.5 && b.intValue == 1);
        b.integerValue = 12345678;
        CHECK([b.stringValue isEqualToString:@"12345678"] && b.integerValue == 12345678);
        b.formatter = [Percent new];
        b.doubleValue = 0.25;
        CHECK([b.stringValue isEqualToString:@"25%"] && b.doubleValue == 0.25);
        [w makeFirstResponder:b];
        [(NSTextView *)b.currentEditor insertText:@"40" replacementRange:NSMakeRange(NSNotFound, 0)];
        CHECK(![w makeFirstResponder:nil] && b.currentEditor);
        [(NSTextView *)b.currentEditor insertText:@"%" replacementRange:NSMakeRange(NSNotFound, 0)];
        CHECK([w makeFirstResponder:nil] && [b.objectValue isEqual:@0.4] && [b.stringValue isEqualToString:@"40%"]);

        /* Numbers follow the typing, and giving up brings the old one back. */
        b.formatter = nil;
        b.integerValue = 10;
        [w makeFirstResponder:b];
        CHECK(b.integerValue == 10 && [b.objectValue isEqual:@10]);
        [(NSTextView *)b.currentEditor insertText:@"20" replacementRange:NSMakeRange(NSNotFound, 0)];
        CHECK(b.integerValue == 20 && [b.objectValue isEqual:@"20"]);
        [b abortEditing];
        CHECK(b.integerValue == 10);

        /* An attributed value set meanwhile shows, and outlives the editing. */
        [w makeFirstResponder:b];
        b.objectValue = [[NSAttributedString alloc] initWithString:@"styled" attributes:@{@"mark" : @1}];
        CHECK([b.currentEditor.string isEqualToString:@"styled"] && [b.stringValue isEqualToString:@"styled"]);
        CHECK([w makeFirstResponder:nil] && [b.stringValue isEqualToString:@"styled"]);
        CHECK([b.attributedStringValue attribute:@"mark" atIndex:0 effectiveRange:NULL]);

        /* The window can end editing that the delegate would keep going. */
        [w makeFirstResponder:a];
        [(NSTextView *)a.currentEditor insertText:@"forced" replacementRange:NSMakeRange(NSNotFound, 0)];
        l.refuse = YES;
        [w endEditingFor:a];
        l.refuse = NO;
        CHECK(!a.currentEditor && w.firstResponder == w && [a.stringValue isEqualToString:@"forced"]);

        /* A password field has an editor of its own that copies nothing. */
        NSSecureTextField *s = [[NSSecureTextField alloc] initWithFrame:NSMakeRect(10, 50, 100, 22)];
        [w.contentView addSubview:s];
        [w makeFirstResponder:s];
        NSTextView *se = (NSTextView *)s.currentEditor;
        CHECK(se && se != e);
        [se insertText:@"secret" replacementRange:NSMakeRange(NSNotFound, 0)];
        [[NSPasteboard generalPasteboard] clearContents];
        [se selectAll:nil];
        [se copy:nil];
        CHECK([[NSPasteboard generalPasteboard] stringForType:NSPasteboardTypeString] == nil);
        CHECK([w makeFirstResponder:nil] && [s.stringValue isEqualToString:@"secret"]);

        printf("field_editing ok\n");
    }
    return 0;
}
