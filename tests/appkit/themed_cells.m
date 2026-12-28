/* Check boxes, radio buttons, disclosure triangles and pop-up buttons drawn
 * by their cells into a program's own context, as Qt's Mac style does. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

enum { W = 60, H = 20 };
static unsigned char px[H][W][4];
/* Columns from..to that something was drawn in. */
static int inked(int from, int to) {
    int n = 0;
    for (int y = 0; y < H; y++)
        for (int x = from; x < to; x++) n += px[y][x][3] != 0;
    return n;
}
static void drawn(void (^body)(NSRect)) {
    memset(px, 0, sizeof px);
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(px, W, H, 8, W * 4, rgb, kCGImageAlphaPremultipliedLast);
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:c flipped:NO]];
    body(NSMakeRect(0, 0, W, H));
    [NSGraphicsContext restoreGraphicsState];
    CGContextRelease(c);
    CGColorSpaceRelease(rgb);
}

static int draws;
@interface Spill : NSView
@end
@implementation Spill
- (void)drawRect:(NSRect)r { draws++; }
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        CHECK([NSColor colorWithCalibratedRed:0 green:0 blue:0 alpha:100].alphaComponent == 1);
        /* A view with no width is not asked to draw. */
        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, W, H) styleMask:NSWindowStyleMaskBorderless
                                                         backing:NSBackingStoreBuffered defer:NO];
        Spill *spill = [[Spill alloc] initWithFrame:NSMakeRect(10, 0, 0, H)];
        [window.contentView addSubview:spill];
        [window orderFront:nil];
        [window display];
        CHECK(draws == 0);
        spill.frame = NSMakeRect(10, 0, 5, H);
        [window display];
        CHECK(draws > 0);
        NSButton *check = [NSButton checkboxWithTitle:@"" target:nil action:NULL];
        drawn(^(NSRect r) { [check.cell drawBezelWithFrame:r inView:check]; });
        CHECK(inked(0, W) == 0);
        drawn(^(NSRect r) { [check.cell drawInteriorWithFrame:r inView:check]; });
        CHECK(inked(0, 18) > 100 && inked(20, W) == 0);
        unsigned char off[4], on[4];
        memcpy(off, px[4][4], 4);
        check.state = NSControlStateValueOn;
        drawn(^(NSRect r) { [check.cell drawInteriorWithFrame:r inView:check]; });
        memcpy(on, px[4][4], 4);
        CHECK(memcmp(off, on, 4) != 0);

        NSButtonCell *triangle = [NSButtonCell new];
        triangle.bezelStyle = NSBezelStyleDisclosure;
        drawn(^(NSRect r) { [triangle drawBezelWithFrame:r inView:nil]; });
        int closed = inked(0, W);
        CHECK(closed > 10 && closed < 100 && inked(0, 20) == 0);

        NSPopUpButtonCell *menu = [[NSPopUpButtonCell alloc] initTextCell:@"" pullsDown:NO];
        NSButtonCell *push = [NSButtonCell new];
        static unsigned char plain[H][W][4];
        drawn(^(NSRect r) { [push drawBezelWithFrame:r inView:nil]; });
        CHECK(inked(0, W) > W * H / 2);
        CHECK(px[H / 2][W / 2][2] - px[H / 2][W / 2][0] < 30);
        /* Qt's default button: on, with a white label over it. */
        push.bezelStyle = NSBezelStylePush;
        push.state = NSControlStateValueOn;
        drawn(^(NSRect r) { [push drawBezelWithFrame:r inView:nil]; });
        CHECK(px[H / 2][W / 2][2] - px[H / 2][W / 2][0] > 100);
        NSButton *ok = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, W, H)];
        ok.keyEquivalent = @"\r";
        drawn(^(NSRect r) { [ok.cell drawBezelWithFrame:r inView:nil]; });
        CHECK(px[H / 2][W / 2][2] - px[H / 2][W / 2][0] > 100);
        push = [NSButtonCell new];
        drawn(^(NSRect r) { [push drawBezelWithFrame:r inView:nil]; });
        memcpy(plain, px, sizeof px);
        drawn(^(NSRect r) { [menu drawBezelWithFrame:r inView:nil]; });
        int arrows = 0;
        for (int y = 5; y < H - 5; y++)
            for (int x = W - 16; x < W - 4; x++) arrows += abs(px[y][x][0] - plain[y][x][0]) > 60;
        CHECK(arrows > 10);
    }
    puts("themed cells ok");
    return 0;
}
