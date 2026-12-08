#import <AppKit/AppKit.h>
#include <stdio.h>

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 100, 80)
                                                     styleMask:NSWindowStyleMaskTitled
                                                       backing:NSBackingStoreBuffered defer:YES];
        NSView *view = window.contentView;
        [window useOptimizedDrawing:YES];
        [window useOptimizedDrawing:NO];
        if (!view || window.contentView != view || window.visible) return 1;
        puts("AppKit deprecated window drawing selector ok");
    }
    return 0;
}
