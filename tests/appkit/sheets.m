// A window with a sheet up takes no clicks, scrolling or keys and isn't closed
// by the user; a second sheet waits for the first, a critical one doesn't.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

static int downs, ups, scrolls, keys, equivalents;
@interface Seen : NSView
@end
@implementation Seen
- (BOOL)acceptsFirstResponder { return YES; }
- (void)mouseDown:(NSEvent *)e { downs++; }
- (void)mouseUp:(NSEvent *)e { ups++; }
- (void)scrollWheel:(NSEvent *)e { scrolls++; }
- (void)keyDown:(NSEvent *)e { keys++; }
- (BOOL)performKeyEquivalent:(NSEvent *)e { equivalents++; return NO; }
@end

static NSWindow *window(CGFloat size) {
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, size, size) styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                backing:NSBackingStoreBuffered defer:NO];
    w.releasedWhenClosed = NO;
    w.contentView = [Seen new];
    return w;
}
static void mouse(NSWindow *w, NSEventType type) {
    [NSApp sendEvent:[NSEvent mouseEventWithType:type location:NSMakePoint(20, 20) modifierFlags:0 timestamp:0 windowNumber:w.windowNumber
                                         context:nil eventNumber:0 clickCount:1 pressure:1]];
}
static void key(NSWindow *w, NSEventModifierFlags flags) {
    [NSApp sendEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:flags timestamp:0 windowNumber:w.windowNumber
                                       context:nil characters:@"j" charactersIgnoringModifiers:@"j" isARepeat:NO keyCode:38]];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *w = window(300), *a = window(100), *b = window(100), *c = window(100);
        [w makeKeyAndOrderFront:nil];
        [w makeFirstResponder:w.contentView];
        mouse(w, NSEventTypeLeftMouseDown);
        CHECK(downs == 1 && !w.attachedSheet);

        __block int ended = 0;
        [w beginSheet:a completionHandler:^(NSModalResponse r) { ended = ended * 10 + (int)r; }];
        CHECK(w.attachedSheet == a && a.sheetParent == w && a.isKeyWindow && w.isMainWindow);
        /* the press that opened it ends; then nothing more */
        mouse(w, NSEventTypeLeftMouseUp);
        CHECK(ups == 1);
        mouse(w, NSEventTypeLeftMouseDown);
        mouse(w, NSEventTypeScrollWheel);
        CHECK(downs == 1 && scrolls == 0);
        [w performClose:nil];
        CHECK(w.isVisible);
        /* it stays in front, with the keyboard */
        [w makeKeyAndOrderFront:nil];
        CHECK(a.isKeyWindow && !w.isKeyWindow);
        [a makeFirstResponder:nil];
        [w makeFirstResponder:w.contentView];
        key(w, 0);
        CHECK(keys == 0);
        mouse(a, NSEventTypeLeftMouseDown);
        CHECK(downs == 2);

        /* the second waits, a critical one goes on top at once */
        [w beginSheet:b completionHandler:^(NSModalResponse r) { ended = ended * 10 + (int)r; }];
        CHECK(!b.isVisible && w.attachedSheet == a && a.isKeyWindow);
        [w beginCriticalSheet:c completionHandler:^(NSModalResponse r) { ended = ended * 10 + (int)r; }];
        CHECK(c.isVisible && w.attachedSheet == c && c.isKeyWindow);
        CHECK(([w.sheets isEqualToArray:@[ c, a, b ]]));
        [w endSheet:c returnCode:3];
        CHECK(ended == 3 && !c.isVisible && w.attachedSheet == a && a.isKeyWindow && !b.isVisible);
        [w endSheet:a returnCode:4];
        CHECK(ended == 34 && !a.isVisible && w.attachedSheet == b && b.isVisible && b.isKeyWindow);
        [w endSheet:b returnCode:5];
        CHECK(ended == 345 && !w.attachedSheet && !w.sheets.count && w.isKeyWindow);
        mouse(w, NSEventTypeLeftMouseDown);
        key(w, 0);
        CHECK(downs == 3 && keys == 1);

        /* one that is only put away frees the window too, but not while the program is hidden */
        [w beginSheet:a completionHandler:nil];
        [NSApp hide:nil];
        [NSApp unhide:nil];
        CHECK(a.isVisible && w.attachedSheet == a);
        [w beginSheet:b completionHandler:nil];
        [a orderOut:nil];
        CHECK(w.attachedSheet == b && b.isVisible);
        [b close];
        CHECK(!w.attachedSheet);
        mouse(w, NSEventTypeLeftMouseDown);
        CHECK(downs == 4);
        [w performClose:nil];
        CHECK(!w.isVisible);
        puts("sheets: ok");
    }
    return 0;
}
