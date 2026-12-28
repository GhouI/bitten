// The text system: key interpretation into commands and text, input
// contexts for NSTextInputClient views, NSTextView editing, and the
// NSString line and composed-character helpers it relies on.
#import <AppKit/AppKit.h>
#import <objc/message.h>
#include <stdio.h>
#include <math.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

static NSEvent *key(NSString *chars, NSEventModifierFlags mods) {
    return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:mods timestamp:0
                        windowNumber:0 context:nil characters:chars charactersIgnoringModifiers:chars
                           isARepeat:NO keyCode:0];
}

@interface Client : NSView <NSTextInputClient>
@property (strong) NSMutableString *typed;
@property (strong) NSMutableArray *commands;
@end
@implementation Client
- (void)insertText:(id)s replacementRange:(NSRange)r { [self.typed appendString:s]; }
- (void)doCommandBySelector:(SEL)sel { [self.commands addObject:NSStringFromSelector(sel)]; }
- (void)setMarkedText:(id)s selectedRange:(NSRange)a replacementRange:(NSRange)b {}
- (void)unmarkText {}
- (NSRange)selectedRange { return NSMakeRange(0, 0); }
- (NSRange)markedRange { return NSMakeRange(NSNotFound, 0); }
- (BOOL)hasMarkedText { return NO; }
- (NSAttributedString *)attributedSubstringForProposedRange:(NSRange)r actualRange:(NSRangePointer)a { return nil; }
- (NSArray *)validAttributesForMarkedText { return @[]; }
- (NSRect)firstRectForCharacterRange:(NSRange)r actualRange:(NSRangePointer)a { return NSZeroRect; }
- (NSUInteger)characterIndexForPoint:(NSPoint)p { return 0; }
@end

/* The text field being edited: the first responder, or the field editor's
 * delegate when a field editor is editing it. */
static id focused(NSWindow *w) {
    id fr = w.firstResponder;
    if ([fr isKindOfClass:[NSTextView class]] && ((NSTextView *)fr).isFieldEditor) return ((NSTextView *)fr).delegate;
    return fr;
}

@interface NSTextView (Undeclared)
- (void)moveToEndOfParagraph:(id)sender;
- (NSBitmapImageRep *)bitmapImageRepForCachingDisplayInRect:(NSRect)r;
- (void)cacheDisplayInRect:(NSRect)r toBitmapImageRep:(NSBitmapImageRep *)rep;
@end
/* In text that wraps, the insertion point, clicks, the selection and the
 * arrow keys go by the lines as they are drawn. */
static BOOL marked(NSBitmapImageRep *rep, NSRect r) {
    for (NSInteger y = (NSInteger)NSMinY(r); y < NSMaxY(r); y++)
        for (NSInteger x = (NSInteger)NSMinX(r); x < NSMaxX(r); x++) {
            const unsigned char *p = rep.bitmapData + y * rep.bytesPerRow + x * 4;
            if (p[0] > 200 && p[1] < 60 && p[2] < 60) return YES;
        }
    return NO;
}
static void wrapped_lines(void) {
    NSTextView *t = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 120, 200)];
    NSLayoutManager *m = t.layoutManager;
    t.string = @"Several words that take three lines or more here\nand a last one";
    NSRange first, second;
    NSRect line = [m lineFragmentRectForGlyphAtIndex:0 effectiveRange:&first];
    NSRect next = [m lineFragmentRectForGlyphAtIndex:NSMaxRange(first) effectiveRange:&second];
    CHECK(NSMaxRange(second) < [t.string rangeOfString:@"\n"].location && next.origin.y == NSMaxY(line));

    NSUInteger at = second.location + 2;
    CGFloat x = [m locationForGlyphAtIndex:at].x;
    CHECK([t characterIndexForInsertionAtPoint:NSMakePoint(x + 1, NSMidY(next))] == at);
    CHECK([t characterIndexForInsertionAtPoint:NSMakePoint(119, NSMidY(line))] == NSMaxRange(first) - 1);
    CHECK([t characterIndexForInsertionAtPoint:NSMakePoint(5, 199)] == t.string.length);
    NSRect caret = [t firstRectForCharacterRange:NSMakeRange(at, 0) actualRange:NULL];
    CHECK(caret.origin.x == x && caret.origin.y == next.origin.y && caret.size.height == next.size.height);

    t.selectedRange = NSMakeRange(2, 0);
    [t moveDown:nil];
    CHECK(NSLocationInRange(t.selectedRange.location, second));
    [t moveToEndOfLine:nil];
    CHECK(t.selectedRange.location == NSMaxRange(second) - 1);
    [t moveToBeginningOfLine:nil];
    CHECK(t.selectedRange.location == second.location);
    [t moveUp:nil];
    CHECK(t.selectedRange.location == 0);
    [t moveToEndOfParagraph:nil];
    CHECK(t.selectedRange.location == [t.string rangeOfString:@"\n"].location);

    t.selectedTextAttributes = @{NSBackgroundColorAttributeName : [NSColor colorWithSRGBRed:1 green:0 blue:0 alpha:1]};
    t.selectedRange = NSMakeRange(second.location, 3);
    NSBitmapImageRep *rep = [t bitmapImageRepForCachingDisplayInRect:t.bounds];
    [t cacheDisplayInRect:t.bounds toBitmapImageRep:rep];
    CHECK(rep.pixelsWide == 120 && marked(rep, NSInsetRect(NSMakeRect(5, next.origin.y, 15, next.size.height), 1, 1)));
    CHECK(!marked(rep, line));
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        wrapped_lines();
        Client *c = [[Client alloc] initWithFrame:NSZeroRect];
        c.typed = [NSMutableString string];
        c.commands = [NSMutableArray array];
        NSTextInputContext *ctx = c.inputContext;
        CHECK(ctx && ctx.client == c && c.inputContext == ctx);
        CHECK([ctx handleEvent:key(@"h", 0)] && [ctx handleEvent:key(@"i", 0)]);
        [ctx handleEvent:key(@"\r", 0)];
        [ctx handleEvent:key(@"\x7f", 0)];
        unichar left = 0xF702;
        [ctx handleEvent:key([NSString stringWithCharacters:&left length:1], NSEventModifierFlagShift)];
        CHECK([c.typed isEqualToString:@"hi"]);
        CHECK([c.commands isEqual:(@[ @"insertNewline:", @"deleteBackward:", @"moveLeftAndModifySelection:" ])]);
        [c interpretKeyEvents:@[ key(@"!", 0) ]];
        CHECK([c.typed isEqualToString:@"hi!"]);
        CHECK(![[[NSView alloc] initWithFrame:NSZeroRect] inputContext]);

        NSWindow *first = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 100, 100) styleMask:NSWindowStyleMaskTitled
                                                        backing:NSBackingStoreBuffered defer:NO];
        NSTextView *opening = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 50, 50)];
        [first.contentView addSubview:opening];
        first.initialFirstResponder = opening;
        CHECK(first.firstResponder == first);
        [first makeKeyAndOrderFront:nil];
        CHECK(first.firstResponder == opening);
        [first orderOut:nil];

        NSTextView *tv = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)];
        for (NSString *s in @[ @"a", @"b", @"c" ]) [tv keyDown:key(s, 0)];
        CHECK([tv.string isEqualToString:@"abc"] && tv.selectedRange.location == 3);
        [tv keyDown:key([NSString stringWithCharacters:&left length:1], 0)];
        [tv keyDown:key(@"\x7f", 0)];
        CHECK([tv.string isEqualToString:@"ac"] && tv.selectedRange.location == 1);
        [tv keyDown:key(@"\r", 0)];
        [tv insertText:@"xyz"];
        CHECK([tv.string isEqualToString:@"a\nxyzc"]);
        [tv moveUp:nil];
        CHECK(tv.selectedRange.location == 1);
        tv.string = @"reset";
        CHECK([tv.textStorage.string isEqualToString:@"reset"] && tv.selectedRange.location == 5);
        tv.editable = NO;
        [tv insertText:@"!"];
        CHECK([tv.string isEqualToString:@"reset"]);

        NSString *s = @"one\r\ntwo\nthree";
        NSUInteger start, end, contents;
        [s getLineStart:&start end:&end contentsEnd:&contents forRange:NSMakeRange(6, 0)];
        CHECK(start == 5 && contents == 8 && end == 9);
        [s getLineStart:&start end:&end contentsEnd:&contents forRange:NSMakeRange(1, 0)];
        CHECK(start == 0 && contents == 3 && end == 5);
        NSString *e = @"éx";
        CHECK(NSEqualRanges([e rangeOfComposedCharacterSequenceAtIndex:0], NSMakeRange(0, 2)));
        // NSTextView's text settings: alignment shapes the text and what
        // is typed next; programmatic edits and range attributes.
        NSTextView *tv2 = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 200, 50)];
        tv2.string = @"hello";
        tv2.alignment = NSTextAlignmentCenter;
        CHECK(tv2.alignment == NSTextAlignmentCenter);
        NSParagraphStyle *ps = [tv2.textStorage attribute:NSParagraphStyleAttributeName atIndex:0 effectiveRange:NULL];
        CHECK(ps.alignment == NSTextAlignmentCenter);
        CHECK(((NSParagraphStyle *)tv2.typingAttributes[NSParagraphStyleAttributeName]).alignment == NSTextAlignmentCenter);
        [tv2 replaceCharactersInRange:NSMakeRange(0, 1) withString:@"j"];
        CHECK([tv2.string isEqualToString:@"jello"]);
        NSColor *red = NSColor.redColor;
        [tv2 setTextColor:red range:NSMakeRange(1, 2)];
        CHECK([tv2.textStorage attribute:NSForegroundColorAttributeName atIndex:1 effectiveRange:NULL] == red);
        [tv2 setAlignment:NSTextAlignmentRight range:NSMakeRange(0, 2)];
        ps = [tv2.textStorage attribute:NSParagraphStyleAttributeName atIndex:4 effectiveRange:NULL];
        CHECK(ps.alignment == NSTextAlignmentRight); /* the whole paragraph */
        tv2.automaticQuoteSubstitutionEnabled = YES;
        CHECK(tv2.isAutomaticQuoteSubstitutionEnabled && !tv2.isGrammarCheckingEnabled);
        NSColor *blue = NSColor.blueColor;
        tv2.selectedTextAttributes = @{NSForegroundColorAttributeName : blue};
        CHECK(tv2.selectedTextAttributes[NSForegroundColorAttributeName] == blue);
        // A text field made in code is bezeled, not bordered; the two exclude each other.
        NSTextField *field = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 100, 20)];
        CHECK(field.isBezeled && !field.isBordered && field.drawsBackground);
        field.bordered = YES;
        CHECK(field.isBordered && !field.isBezeled);
        field.bezeled = YES;
        CHECK(field.isBezeled && !field.isBordered);
        // x86-64 macOS keeps AppKit's original alignment values.
        CHECK(NSTextAlignmentRight == 1 && NSTextAlignmentCenter == 2);

        // Points map to insertion points: before the text, past its end, on
        // the second line; a click puts the insertion point there, shift
        // extends the selection and a double click selects the word.
        NSTextView *pv = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 300, 100)];
        pv.font = [NSFont systemFontOfSize:12];
        pv.string = @"hello world\nsecond";
        CHECK([pv characterIndexForInsertionAtPoint:NSMakePoint(0, 2)] == 0);
        CHECK([pv characterIndexForInsertionAtPoint:NSMakePoint(290, 2)] == 11);
        NSUInteger mid = [pv characterIndexForInsertionAtPoint:NSMakePoint(40, 2)];
        CHECK(mid > 0 && mid < 11);
        CGFloat lh = ceil(pv.font.ascender - pv.font.descender);
        CHECK([pv characterIndexForInsertionAtPoint:NSMakePoint(290, lh + 2)] == 18);
        CHECK([pv characterIndexForInsertionAtPoint:NSMakePoint(5, 10 * lh)] == 18);
        NSWindow *tw = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 100) styleMask:NSWindowStyleMaskTitled
                                                     backing:NSBackingStoreBuffered defer:NO];
        [tw.contentView addSubview:pv];
        NSPoint inWindow = [pv convertPoint:NSMakePoint(290, 2) toView:nil];
        NSEvent *click = [NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:inWindow modifierFlags:0 timestamp:0
                                        windowNumber:tw.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1];
        [pv mouseDown:click];
        CHECK(pv.selectedRange.location == 11 && pv.selectedRange.length == 0);
        NSEvent *shift = [NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:[pv convertPoint:NSMakePoint(0, 2) toView:nil]
                                       modifierFlags:NSEventModifierFlagShift timestamp:0 windowNumber:tw.windowNumber
                                             context:nil eventNumber:0 clickCount:1 pressure:1];
        [pv mouseDown:shift];
        CHECK(pv.selectedRange.location == 0 && pv.selectedRange.length == 11);
        NSEvent *dbl = [NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:[pv convertPoint:NSMakePoint(5, 2) toView:nil]
                                     modifierFlags:0 timestamp:0 windowNumber:tw.windowNumber context:nil eventNumber:0
                                        clickCount:2 pressure:1];
        [pv mouseDown:dbl];
        CHECK(pv.selectedRange.location == 0 && pv.selectedRange.length == 5);
        NSEvent *triple = [NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:[pv convertPoint:NSMakePoint(5, 2) toView:nil]
                                        modifierFlags:0 timestamp:0 windowNumber:tw.windowNumber context:nil eventNumber:0
                                           clickCount:3 pressure:1];
        [pv mouseDown:triple]; /* the whole first paragraph, with its line ending */
        CHECK(pv.selectedRange.location == 0 && pv.selectedRange.length == 12);
        // Words and extending the selection from the keyboard: option-arrows
        // move by word, option-delete deletes one, shift extends from a
        // fixed anchor (and back over it).
        NSTextView *wv = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 300, 100)];
        wv.string = @"one two, three";
        wv.selectedRange = NSMakeRange(14, 0);
        [wv moveWordLeft:nil];
        CHECK(wv.selectedRange.location == 9);
        [wv moveWordLeft:nil];
        CHECK(wv.selectedRange.location == 4);
        [wv moveWordRight:nil];
        CHECK(wv.selectedRange.location == 7);
        [wv deleteWordBackward:nil];
        CHECK([wv.string isEqualToString:@"one , three"] && wv.selectedRange.location == 4);
        wv.string = @"hello world";
        wv.selectedRange = NSMakeRange(5, 0);
        [wv moveRightAndModifySelection:nil];
        [wv moveRightAndModifySelection:nil];
        CHECK(NSEqualRanges(wv.selectedRange, NSMakeRange(5, 2)));
        [wv moveLeftAndModifySelection:nil];
        [wv moveLeftAndModifySelection:nil];
        [wv moveLeftAndModifySelection:nil];
        CHECK(NSEqualRanges(wv.selectedRange, NSMakeRange(4, 1)));
        [wv moveToEndOfLineAndModifySelection:nil];
        CHECK(NSEqualRanges(wv.selectedRange, NSMakeRange(5, 6)));
        [wv moveWordLeftAndModifySelection:nil];
        CHECK(NSEqualRanges(wv.selectedRange, NSMakeRange(5, 1)));
        wv.string = @"ab\ncd";
        wv.selectedRange = NSMakeRange(1, 0);
        [wv moveDownAndModifySelection:nil];
        CHECK(NSEqualRanges(wv.selectedRange, NSMakeRange(1, 3)));
        [wv deleteWordForward:nil];
        CHECK([wv.string isEqualToString:@"ad"]);

        // Tab in a field editor moves between the window's text fields, in
        // reading order, and back with backtab; in a text view it is text.
        NSWindow *kw = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 200) styleMask:NSWindowStyleMaskTitled
                                                     backing:NSBackingStoreBuffered defer:NO];
        NSTextField *top = [[NSTextField alloc] initWithFrame:NSMakeRect(10, 150, 100, 20)];
        NSTextField *bottomRight = [[NSTextField alloc] initWithFrame:NSMakeRect(150, 50, 100, 20)];
        NSTextField *bottomLeft = [[NSTextField alloc] initWithFrame:NSMakeRect(10, 50, 100, 20)];
        NSTextField *label = [NSTextField labelWithString:@"label"];
        label.frame = NSMakeRect(10, 100, 100, 20);
        for (NSView *v in @[ bottomRight, top, label, bottomLeft ]) [kw.contentView addSubview:v];
        [kw makeFirstResponder:top];
        CHECK(focused(kw) == top);
        [kw selectNextKeyView:nil];
        CHECK(focused(kw) == bottomLeft);
        [kw selectNextKeyView:nil];
        CHECK(focused(kw) == bottomRight);
        [kw selectNextKeyView:nil];
        CHECK(focused(kw) == top);
        [kw selectPreviousKeyView:nil];
        CHECK(focused(kw) == bottomRight);
        [kw selectPreviousKeyView:nil];
        CHECK(focused(kw) == bottomLeft);
        NSTextView *plain = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 100, 50)];
        [plain insertTab:nil];
        CHECK([plain.string isEqualToString:@"\t"]);

        // Undo: typed characters undo as one step and redo; a deletion
        // undoes with the text put back selected.
        NSWindow *uw = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 200) styleMask:NSWindowStyleMaskTitled
                                                     backing:NSBackingStoreBuffered defer:NO];
        NSTextView *uv = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 300, 100)];
        uv.allowsUndo = YES;
        [uw.contentView addSubview:uv];
        [uw makeFirstResponder:uv];
        NSUndoManager *um = uv.undoManager;
        CHECK(um != nil);
        for (NSString *ch in @[ @"a", @"b", @"c" ]) [uv keyDown:key(ch, 0)];
        CHECK([uv.string isEqualToString:@"abc"]);
        CHECK(um.canUndo);
        ((void (*)(id, SEL, id))objc_msgSend)(uv, @selector(undo:), nil);
        CHECK([uv.string isEqualToString:@""]);
        ((void (*)(id, SEL, id))objc_msgSend)(uv, @selector(redo:), nil);
        CHECK([uv.string isEqualToString:@"abc"]);
        uv.selectedRange = NSMakeRange(3, 0);
        [uv deleteWordBackward:nil];
        CHECK([uv.string isEqualToString:@""]);
        [um undo];
        CHECK([uv.string isEqualToString:@"abc"] && NSEqualRanges(uv.selectedRange, NSMakeRange(0, 3)));
        uv.allowsUndo = NO;
        [uv insertText:@"!"];
        [um undo];
        CHECK([uv.string isEqualToString:@"!"]); /* nothing registered: the last step was the deletion's undo */

        // The context menu: AppKit's text menu, enabled for what can be
        // done; the case transformations change the selection.
        NSTextView *mv = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 200, 50)];
        mv.string = @"hello world";
        mv.selectedRange = NSMakeRange(0, 0);
        NSEvent *rc = [NSEvent mouseEventWithType:NSEventTypeRightMouseDown location:NSZeroPoint modifierFlags:0 timestamp:0
                                     windowNumber:0 context:nil eventNumber:0 clickCount:1 pressure:1];
        NSMenu *cm = [mv menuForEvent:rc];
        CHECK(cm && [[cm itemAtIndex:0].title isEqualToString:@"Cut"] && ![cm itemAtIndex:0].isEnabled && ![cm itemAtIndex:1].isEnabled);
        mv.selectedRange = NSMakeRange(6, 5);
        cm = [mv menuForEvent:rc];
        CHECK([cm itemAtIndex:0].isEnabled && [cm itemAtIndex:1].isEnabled);
        ((void (*)(id, SEL, id))objc_msgSend)(mv, @selector(uppercaseWord:), nil);
        CHECK([mv.string isEqualToString:@"hello WORLD"] && NSEqualRanges(mv.selectedRange, NSMakeRange(6, 5)));
        mv.selectedRange = NSMakeRange(2, 0);
        ((void (*)(id, SEL, id))objc_msgSend)(mv, @selector(capitalizeWord:), nil);
        CHECK([mv.string isEqualToString:@"Hello WORLD"]);
        NSMenu *own = [[NSMenu alloc] initWithTitle:@"own"];
        mv.menu = own;
        CHECK([mv menuForEvent:rc] == own);

        puts("appkit text ok");
    }
    return 0;
}
