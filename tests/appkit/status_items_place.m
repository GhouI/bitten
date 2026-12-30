// The window that has the status items stays on the screen as they come and change.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

static void check(NSStatusItem *item) {
    NSWindow *panel = item.button.window;
    CHECK(panel.isVisible && NSContainsRect(NSScreen.mainScreen.visibleFrame, panel.frame));
}
int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        dispatch_async(dispatch_get_main_queue(), ^{
            NSStatusItem *one = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
            one.button.title = @"One";
            check(one);
            one.length = 200;
            check(one);
            NSStatusItem *two = [NSStatusBar.systemStatusBar statusItemWithLength:40];
            check(one);
            check(two);
            puts("status items: ok");
            exit(0);
        });
        [NSApp run];
    }
    return 1;
}
