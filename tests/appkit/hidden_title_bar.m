// A titled window that says its content fills the frame (Electron's do, to
// hide the title bar) is shown whole, with only the buttons over its top.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

@interface NSWindow (Shown)
- (uint32_t)_bn_styleFlags;
- (NSRect)_bn_clientRect;
@end
@interface WholeWindow : NSWindow
@end
@implementation WholeWindow
- (NSRect)contentRectForFrameRect:(NSRect)frame { return frame; }
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        const NSRect r = {{100, 100}, {400, 300}};
        const NSWindowStyleMask titled = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable;
        NSWindow *plain = [[NSWindow alloc] initWithContentRect:r styleMask:titled backing:NSBackingStoreBuffered defer:NO];
        NSWindow *whole = [[WholeWindow alloc] initWithContentRect:r styleMask:titled backing:NSBackingStoreBuffered defer:NO];
        [plain setFrame:r display:NO];
        [whole setFrame:r display:NO];
        CHECK(NSEqualRects([plain _bn_clientRect], NSMakeRect(100, 100, 400, 272)) && plain.contentView.frame.size.height == 272);
        CHECK(NSEqualRects([whole _bn_clientRect], r) && whole.contentView.frame.size.height == 300);
        CHECK(!([plain _bn_styleFlags] & 5) && ([whole _bn_styleFlags] & 5) == 4);
        NSWindow *none = [[WholeWindow alloc] initWithContentRect:r styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
        CHECK(NSEqualRects([none _bn_clientRect], r) && ([none _bn_styleFlags] & 5) == 1);
        puts("hidden title bar ok");
    }
    return 0;
}
