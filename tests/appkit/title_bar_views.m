/* The views a titled window's buttons are in: a program moves them, hides them, and adds its own beside them. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

@interface NSWindow (Look)
- (uint32_t)_bn_styleFlags;
@end
@interface Closer : NSObject <NSWindowDelegate>
@end
@implementation Closer {
@public
    int asked;
}
- (BOOL)windowShouldClose:(NSWindow *)w { asked++; return NO; }
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 400, 300)
                                                  styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable |
                                                            NSWindowStyleMaskResizable | NSWindowStyleMaskFullSizeContentView
                                                    backing:NSBackingStoreBuffered defer:NO];
        NSView *content = [[NSView alloc] initWithFrame:NSZeroRect], *frame = w.contentView.superview;
        w.contentView = content;
        NSButton *close = [w standardWindowButton:NSWindowCloseButton], *small = [w standardWindowButton:NSWindowMiniaturizeButton],
                 *zoom = [w standardWindowButton:NSWindowZoomButton];
        NSView *bar = close.superview, *container = bar.superview;
        CHECK(close.window == w && small.superview == bar && zoom.superview == bar && container.superview == frame && w.contentView == content);
        CHECK(NSWidth(container.frame) == 400 && NSMaxY(container.frame) == 300 && NSHeight(bar.frame) == NSHeight(container.frame));
        [w setFrame:NSMakeRect(0, 0, 500, 200) display:NO];
        CHECK(NSWidth(bar.frame) == 500 && NSMaxY(container.frame) == 200);

        /* the content gets the clicks, but for what a program adds */
        CHECK([frame hitTest:NSMakePoint(15, 186)] == content);
        NSButton *mine = [NSButton buttonWithTitle:@"mine" target:nil action:NULL];
        mine.frame = NSMakeRect(100, 2, 60, 20);
        [bar addSubview:mine];
        CHECK([frame hitTest:NSMakePoint(120, 184)] == mine);

        /* hidden buttons are not on the display's title bar */
        uint32_t all = [w _bn_styleFlags];
        zoom.hidden = YES;
        CHECK([w _bn_styleFlags] == (all & ~16u));
        zoom.hidden = NO;
        container.hidden = YES;
        CHECK([w _bn_styleFlags] == (all & ~48u) && close.isHiddenOrHasHiddenAncestor);
        container.hidden = NO;
        CHECK([w _bn_styleFlags] == all);

        Closer *closer = [Closer new];
        w.delegate = closer;
        [close performClick:nil];
        CHECK(closer->asked == 1);
        CHECK(![[[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 9, 9) styleMask:0 backing:NSBackingStoreBuffered defer:NO] standardWindowButton:NSWindowCloseButton]);
        puts("title_bar_views ok");
    }
    return 0;
}
