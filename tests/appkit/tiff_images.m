/* TIFF files: written and read back, of several representations, each its
 * size in points; the one with the pixels a drawing needs is the one drawn.
 * And strips packed the ways TIFF packs them. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

static NSBitmapImageRep *filled(int pixels, CGFloat points, int red, int green, int alpha) {
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:pixels pixelsHigh:pixels bitsPerSample:8
                                                               samplesPerPixel:4 hasAlpha:YES isPlanar:NO
                                                                colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    for (int i = 0; i < pixels * pixels; i++) {
        unsigned char *p = rep.bitmapData + 4 * i;
        p[0] = red * alpha / 255, p[1] = green * alpha / 255, p[2] = 0, p[3] = alpha;
    }
    rep.size = NSMakeSize(points, points);
    return rep;
}
/* What the middle of the image is, drawn `side` pixels wide. */
static const unsigned char *drawn(NSImage *image, int side) {
    static unsigned char pixels[64 * 64 * 4];
    memset(pixels, 0, sizeof pixels);
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(pixels, 64, 64, 8, 256, rgb, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb);
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:c flipped:NO]];
    [image drawInRect:NSMakeRect(0, 0, side, side)];
    CGContextRelease(c);
    return pixels + (63 - side / 2) * 256 + side / 2 * 4;
}

/* A grey file 8 pixels wide and 2 high of one strip. */
static NSBitmapImageRep *strip(int compression, int predictor, int bits, const char *bytes, int n) {
    unsigned char file[256] = "MM\0*\0\0\0\010";
    int fields[][3] = {{256, 4, 8}, {257, 4, 2}, {258, 3, bits}, {259, 3, compression}, {262, 3, 1}, {273, 4, 160}, {277, 3, 1},
                       {278, 4, 2}, {279, 4, n}, {317, 3, predictor}};
    file[9] = 10;
    for (int i = 0; i < 10; i++) {
        unsigned char *e = file + 10 + 12 * i, *v = e + 8;
        e[0] = fields[i][0] >> 8, e[1] = fields[i][0], e[3] = fields[i][1], e[7] = 1;
        if (fields[i][1] == 3) v[0] = fields[i][2] >> 8, v[1] = fields[i][2];
        else v[2] = fields[i][2] >> 8, v[3] = fields[i][2];
    }
    memcpy(file + 160, bytes, n);
    return [NSBitmapImageRep imageRepWithData:[NSData dataWithBytes:file length:160 + n]];
}
static int grey(NSBitmapImageRep *rep, int x, int y) { return rep.bitmapData[y * rep.bytesPerRow + 4 * x]; }

int main(void) {
    @autoreleasepool {
        NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(16, 16)];
        [image addRepresentation:filled(32, 16, 0, 255, 255)];
        [image addRepresentation:filled(16, 16, 255, 0, 128)];
        NSData *data = image.TIFFRepresentation;
        CHECK(data && !memcmp(data.bytes, "II*", 4));

        NSImage *back = [[NSImage alloc] initWithData:data];
        CHECK(back.representations.count == 2 && NSEqualSizes(back.size, NSMakeSize(16, 16)));
        CHECK(back.representations[0].pixelsWide == 32 && NSEqualSizes(back.representations[0].size, NSMakeSize(16, 16)));
        CHECK([NSBitmapImageRep imageRepWithData:data].pixelsWide == 32);

        const unsigned char *p = drawn(back, 16); /* the small one, red and half there */
        CHECK(p[0] == 128 && p[1] == 0 && p[3] == 128);
        p = drawn(back, 32);
        CHECK(p[0] == 0 && p[1] == 255 && p[3] == 255);
        p = drawn(back, 60); /* larger than both */
        CHECK(p[1] == 255);

        NSBitmapImageRep *r = strip(1, 1, 1, "\x81\x0f", 2);
        CHECK(r.pixelsWide == 8 && r.pixelsHigh == 2 && NSEqualSizes(r.size, NSMakeSize(8, 2)));
        CHECK(grey(r, 0, 0) == 255 && grey(r, 1, 0) == 0 && grey(r, 7, 0) == 255 && grey(r, 3, 1) == 0 && grey(r, 4, 1) == 255);
        r = strip(32773, 1, 8, "\xf9\x40\x07\1\2\3\4\5\6\7\x08", 11); /* eight of one, then eight by themselves */
        CHECK(grey(r, 0, 0) == 0x40 && grey(r, 7, 0) == 0x40 && grey(r, 0, 1) == 1 && grey(r, 7, 1) == 8);
        r = strip(1, 2, 8, "\x0a\1\1\1\1\1\1\1\x14\2\2\2\2\2\2\2", 16); /* kept as differences */
        CHECK(grey(r, 0, 0) == 10 && grey(r, 7, 0) == 17 && grey(r, 0, 1) == 20 && grey(r, 7, 1) == 34);
        /* LZW: clear, 5, the string being made (5 5), then that again, 6, end. */
        unsigned codes[] = {256, 5, 258, 259, 258, 6, 257}, bits = 0;
        unsigned char packed[9] = {0};
        for (int i = 0; i < 7; i++)
            for (int b = 8; b >= 0; b--, bits++) packed[bits / 8] |= (codes[i] >> b & 1) << (7 - bits % 8);
        r = strip(5, 1, 8, (char *)packed, 8);
        CHECK(grey(r, 0, 0) == 5 && grey(r, 7, 0) == 5 && grey(r, 0, 1) == 6 && grey(r, 1, 1) == 0);

        for (NSUInteger n = 0; n < data.length; n += 61) /* cut short, it is no image or a part of one */
            [NSBitmapImageRep imageRepsWithData:[data subdataWithRange:NSMakeRange(0, n)]];
        printf("tiff images ok\n");
    }
    return 0;
}
