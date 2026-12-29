// -[NSView display] draws the view now: with what is behind it and in front of
// it, and not the rest of the window, which waits until it is asked for.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

@interface NSWindow (BittenBacking)
- (CGContextRef)_bn_backingContext;
@end

@interface Coloured : NSView
@property unsigned colour;
@property int drawn;
@end
@implementation Coloured
- (void)drawRect:(NSRect)r {
    self.drawn++;
    [[NSColor colorWithDeviceRed:(self.colour >> 16) / 255.0 green:(self.colour >> 8 & 255) / 255.0 blue:(self.colour & 255) / 255.0
                           alpha:1] setFill];
    NSRectFill(self.bounds);
}
@end
@interface Updates : NSObject <NSWindowDelegate>
@property int count;
@end
@implementation Updates
- (void)windowDidUpdate:(NSNotification *)n { self.count++; }
@end

static NSWindow *window;
static unsigned pixel(int x, int y) {
    CGContextRef c = [window _bn_backingContext];
    const uint32_t *row = (const uint32_t *)((const char *)CGBitmapContextGetData(c) +
                                             (CGBitmapContextGetHeight(c) - 1 - (size_t)y) * CGBitmapContextGetBytesPerRow(c));
    return row[x] & 0xFFFFFF;
}
static void turn(void) { [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]]; }
static Coloured *place(NSView *parent, NSRect frame, unsigned colour) {
    Coloured *v = [[Coloured alloc] initWithFrame:frame];
    v.colour = colour;
    v.clipsToBounds = YES;
    [parent addSubview:v];
    return v;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 400, 200) styleMask:NSWindowStyleMaskBorderless
                                               backing:NSBackingStoreBuffered defer:NO];
        Coloured *behind = place(window.contentView, NSMakeRect(0, 0, 200, 200), 0x102030);
        Coloured *view = place(behind, NSMakeRect(50, 50, 100, 100), 0x0000FF);
        Coloured *inside = place(view, NSMakeRect(0, 0, 20, 20), 0x00FF00);
        Coloured *front = place(window.contentView, NSMakeRect(140, 50, 20, 100), 0xFFFF00);
        Coloured *away = place(window.contentView, NSMakeRect(300, 50, 50, 50), 0xFF0000);
        Updates *updates = [Updates new];
        window.delegate = updates;
        [window makeKeyAndOrderFront:nil];
        turn();
        CHECK(pixel(100, 100) == 0x0000FF && pixel(55, 55) == 0x00FF00 && pixel(145, 100) == 0xFFFF00);
        CHECK(pixel(320, 70) == 0xFF0000);

        /* at once, with its subviews and under what is in front */
        int before = view.drawn, others = away.drawn;
        updates.count = 0;
        view.colour = 0x00FFFF;
        inside.colour = 0xFF00FF;
        away.colour = 0x808080;
        [view display];
        CHECK(view.drawn == before + 1);
        CHECK(pixel(100, 100) == 0x00FFFF && pixel(55, 55) == 0xFF00FF && pixel(145, 100) == 0xFFFF00);
        CHECK(pixel(30, 30) == 0x102030);
        CHECK(!view.needsDisplay);
        /* the rest of the window was not asked, then or after */
        CHECK(away.drawn == others && pixel(320, 70) == 0xFF0000);
        CHECK(updates.count == 1);
        turn();
        CHECK(view.drawn == before + 1 && away.drawn == others && updates.count == 1);

        /* each call draws; the last one is what shows */
        for (unsigned i = 1; i <= 20; i++) {
            view.colour = i * 0x010101;
            [view display];
        }
        CHECK(view.drawn == before + 21 && pixel(100, 100) == 20 * 0x010101);

        /* what was asked for elsewhere is not forgotten */
        away.needsDisplay = YES;
        [view display];
        turn();
        CHECK(away.drawn == others + 1 && pixel(320, 70) == 0x808080);

        /* the window's own draws everything, as does its content view's */
        others = away.drawn;
        [window display];
        CHECK(away.drawn == others + 1);
        [window.contentView display];
        CHECK(away.drawn == others + 2);

        /* what a hidden view was in front of */
        front.hidden = YES;
        turn();
        CHECK(pixel(145, 100) == 20 * 0x010101);

        /* no window, or one that is not up */
        Coloured *loose = [[Coloured alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)];
        [loose display];
        CHECK(!loose.drawn);
        [window orderOut:nil];
        before = view.drawn;
        [view display];
        CHECK(view.drawn == before);
        view.colour = 0x123456;
        [window orderFront:nil];
        turn();
        CHECK(pixel(100, 100) == 0x123456);
        printf("view display ok\n");
    }
    return 0;
}
