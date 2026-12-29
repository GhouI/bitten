// Windows for window_order.py to look at, moved on by the keys it types. The
// main window is ordered front before the dialog and shows after it: it is
// clear at first, as Qt's windows are.
#import <AppKit/AppKit.h>
#include <stdio.h>

static NSWindow *mainWindow, *dialog, *palette;

static void say(const char *what) {
    puts(what);
    fflush(stdout);
}
static void later(double seconds, void (^block)(void)) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), block);
}

@interface KeyView : NSView
@end
@implementation KeyView
- (BOOL)acceptsFirstResponder { return YES; }
- (void)drawRect:(NSRect)rect {
    [[NSColor whiteColor] set];
    NSRectFill(rect);
}
- (void)keyDown:(NSEvent *)event {
    printf("%s in %s\n", event.characters.UTF8String, self.window.title.UTF8String);
    fflush(stdout);
    switch ([event.characters characterAtIndex:0]) {
    case 'p': [palette orderFront:nil]; break;
    case 'm': [mainWindow makeKeyAndOrderFront:nil]; break;
    case 'd':
        later(2, ^{
            [dialog makeKeyAndOrderFront:nil];
            say("dialog is key");
        });
        break;
    case 'c': [dialog orderOut:nil]; break;
    }
}
@end

static NSWindow *window(NSString *title, double x) {
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(x, 200, 300, 200)
                                              styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                backing:NSBackingStoreBuffered defer:NO];
    w.title = title;
    w.contentView = [KeyView new];
    return w;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        mainWindow = window(@"Main", 100);
        dialog = window(@"Dialog", 150);
        palette = window(@"Palette", 200);
        mainWindow.alphaValue = 0;
        [mainWindow makeKeyAndOrderFront:nil];
        [dialog makeKeyAndOrderFront:nil];
        later(1, ^{
            mainWindow.alphaValue = 1;
            say("main shows");
        });
        [NSApp run];
    }
    return 0;
}
