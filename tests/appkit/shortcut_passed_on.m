// A view takes a shortcut, finds later that it has no use for it, and passes it up:
// the menu then has it, once.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

static int chosen;
@interface Later : NSView { @public NSEvent *kept; } @end
@implementation Later
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)performKeyEquivalent:(NSEvent *)event {
    if (kept) return NO;
    kept = event;
    return YES;
}
@end
@interface Target : NSObject @end
@implementation Target
- (void)choose:(id)sender { chosen++; }
@end

static NSEvent *key(NSString *letter, NSEventModifierFlags flags, NSWindow *window) {
    return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:flags timestamp:0 windowNumber:window.windowNumber
                             context:nil characters:letter charactersIgnoringModifiers:letter isARepeat:NO keyCode:0];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        Target *target = [Target new];
        NSMenu *bar = [NSMenu new], *menu = [NSMenu new];
        NSMenuItem *item = [menu addItemWithTitle:@"Choose" action:@selector(choose:) keyEquivalent:@"j"];
        item.target = target;
        [bar addItemWithTitle:@"App" action:NULL keyEquivalent:@""].submenu = menu;
        NSApp.mainMenu = bar;
        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 200, 100) styleMask:NSWindowStyleMaskTitled
                                                         backing:NSBackingStoreBuffered defer:NO];
        Later *view = [Later new];
        window.contentView = view;
        [window makeKeyAndOrderFront:nil];
        [window makeFirstResponder:view];
        [NSApp sendEvent:key(@"j", NSEventModifierFlagCommand, window)];
        CHECK(view->kept && chosen == 0);
        [view.nextResponder keyDown:view->kept];
        CHECK(chosen == 1);
        [view.nextResponder keyDown:key(@"j", 0, window)];
        [view.nextResponder keyDown:key(@"k", NSEventModifierFlagCommand, window)];
        CHECK(chosen == 1);
        puts("shortcut passed on: ok");
    }
    return 0;
}
