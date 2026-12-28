// Images drawn upright in a flipped context (respectFlipped:YES): a system
// symbol keeps its top at the top, and a drawing handler sees a context
// whose flippedness is the image's own, so what it draws at its bottom
// (y-up image) lands at the bottom.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

enum { W = 40, H = 40 };

/* Ink (dark or opaque pixels) in rows [y0, y1) of the bitmap, rows top first. */
static int ink(const unsigned char *px, int y0, int y1) {
    int n = 0;
    for (int y = y0; y < y1; y++)
        for (int x = 0; x < W; x++) n += px[(y * W + x) * 4 + 3] > 0x80;
    return n;
}

/* A flipped NSGraphicsContext over a fresh bitmap (y running down). */
static CGContextRef flipped_context(void) {
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, W, H, 8, W * 4, rgb, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb);
    CGContextTranslateCTM(c, 0, H);
    CGContextScaleCTM(c, 1, -1);
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:c flipped:YES]];
    return c;
}

int main(void) {
    @autoreleasepool {
        /* arrow.up: the head (wide) is at the top, the shaft (narrow) below */
        CGContextRef c = flipped_context();
        NSImage *arrow = [NSImage imageWithSystemSymbolName:@"arrow.up" accessibilityDescription:nil];
        [arrow drawInRect:NSMakeRect(0, 0, W, H) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver
                 fraction:1 respectFlipped:YES hints:nil];
        const unsigned char *px = CGBitmapContextGetData(c);
        CHECK(ink(px, 0, H / 3) > ink(px, 2 * H / 3, H));
        CGContextRelease(c);

        /* a y-up handler image filling its lower half */
        __block BOOL sawFlipped = YES;
        NSImage *half = [NSImage imageWithSize:NSMakeSize(W, H) flipped:NO drawingHandler:^BOOL(NSRect r) {
            sawFlipped = [NSGraphicsContext currentContext].isFlipped;
            [[NSColor blackColor] setFill];
            NSRectFill(NSMakeRect(0, 0, r.size.width, r.size.height / 2));
            return YES;
        }];
        c = flipped_context();
        [half drawInRect:NSMakeRect(0, 0, W, H) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver
                fraction:1 respectFlipped:YES hints:nil];
        px = CGBitmapContextGetData(c);
        CHECK(!sawFlipped);
        CHECK(ink(px, H / 2 + 2, H) > 0 && ink(px, 0, H / 2 - 2) == 0);
        CGContextRelease(c);

        /* the older call takes no notice of the flipping: programs turn the
         * context over themselves first */
        for (int turned = 0; turned < 2; turned++) {
            c = flipped_context();
            if (turned) {
                NSAffineTransform *over = [NSAffineTransform transform];
                [over scaleXBy:1 yBy:-1];
                [over translateXBy:0 yBy:-H];
                [over concat];
            }
            [half drawInRect:NSMakeRect(0, 0, W, H) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1];
            px = CGBitmapContextGetData(c);
            CHECK((ink(px, H / 2 + 2, H) > 0) == turned && (ink(px, 0, H / 2 - 2) > 0) == !turned);
            CGContextRelease(c);
        }
        printf("ok\n");
    }
    return 0;
}
