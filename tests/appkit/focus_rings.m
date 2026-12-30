// Focus rings: NSSetFocusRingStyle rings what is drawn; the view with the
// keyboard is ringed around the mask that it, or its cell, draws.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

static const unsigned char *at(CGContextRef c, int x, int y) {
    size_t h = CGBitmapContextGetHeight(c);
    return (const unsigned char *)CGBitmapContextGetData(c) + (h - 1 - y) * CGBitmapContextGetBytesPerRow(c) + x * 4;
}
#define ALPHA(c, x, y) at(c, x, y)[3]
static BOOL plain(CGContextRef c, int x, int y) {
    const unsigned char *p = at(c, x, y);
    return p[0] == 255 && p[1] == 255 && p[2] == 255;
}

static void style(NSFocusRingPlacement placement, BOOL shape) {
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, 60, 60, 8, 240, rgb, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb);
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:c flipped:NO]];
    [NSGraphicsContext saveGraphicsState];
    NSSetFocusRingStyle(placement);
    [[NSColor redColor] setFill];
    NSRectFill(NSMakeRect(20, 20, 20, 20));
    [NSGraphicsContext restoreGraphicsState];
    NSRectFill(NSMakeRect(50, 50, 5, 5)); /* restored: no ring */
    [NSGraphicsContext restoreGraphicsState];
    CHECK(ALPHA(c, 18, 30) > 60 && ALPHA(c, 41, 30) > 60 && ALPHA(c, 30, 18) > 60 && ALPHA(c, 30, 41) > 60);
    CHECK(at(c, 18, 30)[2] > at(c, 18, 30)[0]); /* blue rather than red */
    CHECK(ALPHA(c, 13, 30) == 0 && ALPHA(c, 48, 52) == 0);
    CHECK(shape ? at(c, 30, 30)[0] == 255 : ALPHA(c, 30, 30) == 0);
    CGContextRelease(c);
}

@interface Ringed : NSView
@property NSRect part;
@property int masks;
@end
@implementation Ringed
- (BOOL)acceptsFirstResponder { return YES; }
- (NSRect)focusRingMaskBounds { return self.part; }
- (void)drawFocusRingMask {
    self.masks++;
    NSRectFill(self.part);
}
@end
@interface Bare : NSView
@end
@implementation Bare
- (BOOL)acceptsFirstResponder { return YES; }
@end
@interface RingCell : NSButtonCell
@property int masks;
@end
@implementation RingCell
- (void)drawFocusRingMaskWithFrame:(NSRect)frame inView:(NSView *)view {
    self.masks++;
    [super drawFocusRingMaskWithFrame:frame inView:view];
}
@end

int main(void) {
    @autoreleasepool {
        setenv("BITTEN_DISPLAY_PORT", "0", 1);
        [NSApplication sharedApplication];
        style(NSFocusRingOnly, NO);
        style(NSFocusRingBelow, YES);
        style(NSFocusRingAbove, YES);

        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 200) styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered defer:NO];
        w.backgroundColor = [NSColor whiteColor];
        Ringed *v = [[Ringed alloc] initWithFrame:NSMakeRect(20, 20, 60, 60)];
        v.part = NSMakeRect(20, 20, 20, 20);
        Bare *bare = [[Bare alloc] initWithFrame:NSMakeRect(120, 20, 60, 60)];
        [w.contentView addSubview:v];
        [w.contentView addSubview:bare];
        NSTextField *field = [[NSTextField alloc] initWithFrame:NSMakeRect(20, 140, 80, 22)];
        [w.contentView addSubview:field];
        [w makeKeyAndOrderFront:nil];
        CHECK(NSEqualRects(bare.focusRingMaskBounds, NSZeroRect));
        [w makeFirstResponder:bare];
        [w display];
        CGContextRef c = [w _bn_backingContext];
        CHECK(plain(c, 38, 50) && plain(c, 118, 50) && plain(c, 18, 150));
        [w makeFirstResponder:v];
        [w displayIfNeeded];
        CHECK(v.masks > 0 && !plain(c, 38, 50) && plain(c, 50, 50) && plain(c, 30, 50)); /* the ring, not the mask */
        v.part = NSMakeRect(30, 20, 20, 20);
        int before = v.masks;
        [v noteFocusRingMaskChanged];
        [w displayIfNeeded];
        CHECK(v.masks > before && plain(c, 38, 50) && !plain(c, 48, 50));
        v.focusRingType = NSFocusRingTypeNone;
        [w display];
        CHECK(plain(c, 48, 50));

        /* a field that is being edited, and one no longer edited */
        CHECK([w makeFirstResponder:field]);
        [w displayIfNeeded];
        CHECK(!plain(c, 18, 150));
        [w makeFirstResponder:bare];
        [w displayIfNeeded];
        CHECK(plain(c, 18, 150));

        /* cells: NSCell has no mask, a button's is what it looks like */
        NSCell *cell = [[NSCell alloc] initTextCell:@"x"];
        NSRect frame = NSMakeRect(0, 0, 80, 24);
        CHECK(NSIsEmptyRect([cell focusRingMaskBoundsForFrame:frame inView:v]));
        [cell drawFocusRingMaskWithFrame:frame inView:v];
        NSButton *button = [[NSButton alloc] initWithFrame:NSMakeRect(20, 100, 80, 24)];
        RingCell *own = [[RingCell alloc] initTextCell:@"OK"];
        button.cell = own;
        button.bezelStyle = NSBezelStylePush;
        [w.contentView addSubview:button];
        NSRect mask = [own focusRingMaskBoundsForFrame:button.bounds inView:button];
        CHECK(!NSIsEmptyRect(mask) && NSContainsRect(button.bounds, mask));
        [w makeFirstResponder:button];
        [w displayIfNeeded];
        CHECK(own.masks > 0);
        own.focusRingType = NSFocusRingTypeNone;
        CHECK(button.focusRingType == NSFocusRingTypeNone);
        [w close];
        printf("focus rings: ok\n");
    }
    return 0;
}
