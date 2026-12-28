// System symbol images are drawn from their names: each known name puts
// ink in its square, filled variants knock their glyph out of the fill,
// and unknown names still draw something (an outline, unlike eye or
// lineweight); command is its looped square, not a keyboard; the expand
// arrows point to the corners and a grid is boxes, not one rectangle. SYMBOLS_PPM=path writes the grid.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

static const char *names[] = {
    "chevron.right", "chevron.up.chevron.down", "arrow.clockwise.circle", "arrow.up.circle.fill",
    "arrow.uturn.backward", "arrow.triangle.2.circlepath", "xmark", "xmark.circle.fill",
    "plus", "checkmark.circle", "ellipsis", "magnifyingglass",
    "gearshape", "trash", "doc.on.doc", "folder",
    "terminal", "sidebar.left", "square.and.arrow.up", "exclamationmark.triangle",
    "questionmark.circle", "info.circle", "line.3.horizontal", "bolt.horizontal.circle",
    "clock", "globe", "lock", "circle.lefthalf.filled",
    "arrow.up.and.down", "chevron.left.forwardslash.chevron.right", "person", "no.such.symbol",
    "rectangle.split.2x1", "rectangle.split.1x2", "command", "keyboard", "eye", "lineweight",
    "arrow.up.left.and.arrow.down.right", "rectangle.grid.2x2", "rectangle", "speaker.slash",
    "shippingbox.fill", "sun.max", "gauge.with.dots.needle.33percent", "hand.raised.fill", "waveform.path.ecg",
    "point.3.connected.trianglepath.dotted", "desktopcomputer.and.macbook",
    "minus", "minus.rectangle", "plus.capsule", "exclamationmark.shield", "xmark.octagon.fill", "square.dashed",
    "arrow.trianglehead.2.clockwise", "arrow.clockwise", "arrowshape.up.fill", "arrow.up",
    "person.badge.clock", "person", "key",
    "record.circle.fill", "exclamationmark.terminal", "exclamationmark",
    "square.stack.3d.up", "square",
    "doc.on.clipboard", "doc.on.doc", "text.alignleft", "text.alignright",
    "pip.enter", "pip.exit", "puzzlepiece.extension", "puzzlepiece.extension.fill",
    "aspectratio", "crop", "rotate.left", "paintbrush.fill", "captions.bubble", "computermouse", "circlebadge.fill",
};
enum { N = sizeof names / sizeof *names, S = 32, COLS = 8 };

int main(void) {
    @autoreleasepool {
        int rows = (N + COLS - 1) / COLS, W = COLS * S, H = rows * S;
        CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
        CGContextRef c = CGBitmapContextCreate(NULL, W, H, 8, W * 4, rgb,
                                               kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
        CGContextSetRGBFillColor(c, 1, 1, 1, 1);
        CGContextFillRect(c, CGRectMake(0, 0, W, H));
        [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:c flipped:NO]];
        /* no system symbol is named with capitals: such a name is the program's own */
        CHECK(![NSImage imageWithSystemSymbolName:@"PerfectMatch" accessibilityDescription:nil]);
        for (int i = 0; i < N; i++) {
            NSImage *img = [NSImage imageWithSystemSymbolName:@(names[i]) accessibilityDescription:nil];
            CHECK(img != nil);
            int col = i % COLS, row = i / COLS;
            [img drawInRect:NSMakeRect(col * S + 4, H - (row + 1) * S + 4, S - 8, S - 8)];
        }
        const unsigned char *px = CGBitmapContextGetData(c);
        for (int i = 0; i < N; i++) {
            int col = i % COLS, row = i / COLS, ink = 0;
            for (int y = row * S; y < (row + 1) * S; y++)
                for (int x = col * S; x < (col + 1) * S; x++) ink += px[(y * W + x) * 4] < 0x80;
            if (ink < 12) printf("no ink for %s\n", names[i]);
            CHECK(ink >= 12);
        }
        /* xmark.circle.fill: the centre is knocked out, the ring around it filled */
        int col = 7 % COLS, row = 7 / COLS, cx = col * S + S / 2, cy = row * S + S / 2;
        CHECK(px[(cy * W + cx) * 4] > 0xC0);
        CHECK(px[(cy * W + cx + 5) * 4] < 0x80);
        /* split.2x1 is divided side by side, split.1x2 one above the other:
         * left of the middle, on the middle row, only 1x2 has ink */
        int dark[2] = {0, 0};
        for (int k = 0; k < 2; k++) {
            int i = 32 + k, x = (i % COLS) * S + 11, y0 = (i / COLS) * S + 14;
            for (int y = y0; y < y0 + 4; y++) dark[k] |= px[(y * W + x) * 4] < 0x80;
        }
        CHECK(!dark[0] && dark[1]);
        /* the stand-in for an unknown name is an outline, empty in the
         * middle; the eye's pupil and the middle rule are not */
        int centre[5] = {31, 36, 37, 41, 42}; /* and speaker.slash's stroke, the filled box */
        for (int k = 0; k < 5; k++) {
            int i = centre[k], x = (i % COLS) * S + S / 2, y = (i / COLS) * S + S / 2;
            CHECK((px[(y * W + x) * 4] < 0x80) == (k > 0));
        }
        /* command is the looped square, not the keyboard */
        int differ = 0;
        for (int y = 0; y < S; y++)
            for (int x = 0; x < S; x++) {
                int a = ((34 / COLS) * S + y) * W + (34 % COLS) * S + x, b = ((35 / COLS) * S + y) * W + (35 % COLS) * S + x;
                differ += (px[a * 4] < 0x80) != (px[b * 4] < 0x80);
            }
        CHECK(differ > 40);
        /* the expand arrows point out to the corners, leaving the middle clear */
        {
            int i = 38, x = (i % COLS) * S + S / 2, y = (i / COLS) * S + S / 2;
            CHECK(px[(y * W + x) * 4] > 0xC0);
        }
        /* a grid is not a plain rectangle */
        differ = 0;
        for (int y = 0; y < S; y++)
            for (int x = 0; x < S; x++) {
                int a = ((39 / COLS) * S + y) * W + (39 % COLS) * S + x, b = ((40 / COLS) * S + y) * W + (40 % COLS) * S + x;
                differ += (px[a * 4] < 0x80) != (px[b * 4] < 0x80);
            }
        CHECK(differ > 40);
        /* containers named after the glyph: minus.rectangle is a minus in a
         * box, so the box's edge has ink where the bare minus has none; the
         * capsule, shield and octagon likewise draw beyond their glyph */
        for (int k = 0; k < 4; k++) {
            int i = 50 + k, x = (i % COLS) * S + S / 2, edge = 0;
            for (int y = (i / COLS) * S + 4; y < (i / COLS) * S + S / 2 - 4; y++) edge |= px[(y * W + x) * 4] < 0x80;
            CHECK(edge);
        }
        {
            int i = 49, x = (i % COLS) * S + S / 2, edge = 0;
            for (int y = (i / COLS) * S + 4; y < (i / COLS) * S + S / 2 - 4; y++) edge |= px[(y * W + x) * 4] < 0x80;
            CHECK(!edge);
        }
        /* two arrows round a circle are not the single circular arrow; a
         * block arrow is not the line arrow */
        for (int k = 0; k < 2; k++) {
            int i = 55 + 2 * k, j = i + 1;
            differ = 0;
            for (int y = 0; y < S; y++)
                for (int x = 0; x < S; x++) {
                    int a = ((i / COLS) * S + y) * W + (i % COLS) * S + x, b = ((j / COLS) * S + y) * W + (j % COLS) * S + x;
                    differ += (px[a * 4] < 0x80) != (px[b * 4] < 0x80);
                }
            CHECK(differ > 40);
        }
        /* a badge cuts into its base and adds its mark; key has its own glyph */
        differ = 0;
        for (int y = 0; y < S; y++)
            for (int x = 0; x < S; x++) {
                int a = ((59 / COLS) * S + y) * W + (59 % COLS) * S + x, b = ((60 / COLS) * S + y) * W + (60 % COLS) * S + x;
                differ += (px[a * 4] < 0x80) != (px[b * 4] < 0x80);
            }
        if (differ <= 15) printf("badge differs by %d pixels\n", differ);
        CHECK(differ > 15);
        {
            int i = 61, x = (i % COLS) * S + S / 2, y = (i / COLS) * S + S / 2;
            CHECK(px[(y * W + x) * 4] < 0x80);
        }
        /* record.circle.fill: a dot knocked out of a filled circle (dark
         * between them); the terminal-window container is drawn */
        {
            int i = 62, x = (i % COLS) * S + S / 2, y = (i / COLS) * S + S / 2;
            CHECK(px[(y * W + x) * 4] > 0xC0 && px[(y * W + x + 6) * 4] < 0x80);
        }
        differ = 0;
        for (int y = 0; y < S; y++)
            for (int x = 0; x < S; x++) {
                int a = ((63 / COLS) * S + y) * W + (63 % COLS) * S + x, b = ((64 / COLS) * S + y) * W + (64 % COLS) * S + x;
                differ += (px[a * 4] < 0x80) != (px[b * 4] < 0x80);
            }
        CHECK(differ > 40);
        /* stacked 3D layers are not a plain square */
        differ = 0;
        for (int y = 0; y < S; y++)
            for (int x = 0; x < S; x++) {
                int a = ((65 / COLS) * S + y) * W + (65 % COLS) * S + x, b = ((66 / COLS) * S + y) * W + (66 % COLS) * S + x;
                differ += (px[a * 4] < 0x80) != (px[b * 4] < 0x80);
            }
        CHECK(differ > 40);
        /* a clipboard is not stacked pages; left- and right-aligned text differ */
        for (int k = 0; k < 2; k++) {
            int i = 67 + 2 * k, j = i + 1;
            differ = 0;
            for (int y = 0; y < S; y++)
                for (int x = 0; x < S; x++) {
                    int a = ((i / COLS) * S + y) * W + (i % COLS) * S + x, b = ((j / COLS) * S + y) * W + (j % COLS) * S + x;
                    differ += (px[a * 4] < 0x80) != (px[b * 4] < 0x80);
                }
            CHECK(differ > 40);
        }
        if (getenv("SYMBOLS_PPM")) {
            FILE *f = fopen(getenv("SYMBOLS_PPM"), "wb");
            fprintf(f, "P6 %d %d 255\n", W, H);
            for (int i = 0; i < W * H; i++) fputc(px[i * 4 + 2], f), fputc(px[i * 4 + 1], f), fputc(px[i * 4], f);
            fclose(f);
        }
        printf("ok\n");
    }
    return 0;
}
