#import <AppKit/AppKit.h>

int main(void) {
    NSRect content = NSMakeRect(15, 26, 300, 200);
    NSWindowStyleMask normal = NSWindowStyleMaskTitled | NSWindowStyleMaskResizable;
    NSRect frame = [NSWindow frameRectForContentRect:content styleMask:normal];
    if (!NSEqualRects(frame, NSMakeRect(15, 26, 300, 228)) ||
        !NSEqualRects(content, [NSWindow contentRectForFrameRect:frame styleMask:normal])) return 1;
    if (!NSEqualRects(content, [NSWindow frameRectForContentRect:content styleMask:NSWindowStyleMaskBorderless]) ||
        !NSEqualRects(content, [NSWindow frameRectForContentRect:content styleMask:normal | NSWindowStyleMaskFullSizeContentView]))
        return 2;
    return 0;
}
