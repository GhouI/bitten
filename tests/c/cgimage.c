/* CoreGraphics: an image drawn at its own size on whole device pixels (the
 * aligned fast path) gives the pixels the general sampled fill gives (the
 * same image a millionth of a pixel off, unsmoothed), in a y-up and a
 * flipped CTM, with group alpha, a clip, and partly off the bitmap. */
#include "darwin.h"
typedef double CGFloat;
typedef struct { CGFloat x, y; } CGPoint;
typedef struct { CGFloat width, height; } CGSize;
typedef struct { CGPoint origin; CGSize size; } CGRect;
typedef void *CGContextRef;
typedef const void *CGRef;
static CGRect R(CGFloat x, CGFloat y, CGFloat w, CGFloat h) { CGRect r = {{x, y}, {w, h}}; return r; }
CGRef CGColorSpaceCreateDeviceRGB(void);
CGContextRef CGBitmapContextCreate(void *, size_t, size_t, size_t, size_t, CGRef, uint32_t);
unsigned char *CGBitmapContextGetData(CGContextRef);
void CGContextRelease(CGContextRef);
void CGContextSetRGBFillColor(CGContextRef, CGFloat, CGFloat, CGFloat, CGFloat);
void CGContextFillRect(CGContextRef, CGRect), CGContextClipToRect(CGContextRef, CGRect);
void CGContextTranslateCTM(CGContextRef, CGFloat, CGFloat), CGContextScaleCTM(CGContextRef, CGFloat, CGFloat);
void CGContextSetAlpha(CGContextRef, CGFloat);
void CGContextSetInterpolationQuality(CGContextRef, int);
void CGContextDrawImage(CGContextRef, CGRect, CGRef);
CGRef CFDataCreate(CGRef, const unsigned char *, long);
CGRef CGDataProviderCreateWithCFData(CGRef);
CGRef CGImageCreate(size_t, size_t, size_t, size_t, size_t, CGRef, uint32_t, CGRef, const CGFloat *, int, int);

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

enum { W = 12, H = 10, IW = 5, IH = 4 };

/* Draws the image at (x, y) in a fresh bitmap over a grey ground. */
static void draw(CGRef image, CGFloat x, CGFloat y, int flipped, unsigned char out[W * H * 4]) {
    CGContextRef c = CGBitmapContextCreate(NULL, W, H, 8, W * 4, CGColorSpaceCreateDeviceRGB(), 1 /* premultiplied last */);
    CGContextSetRGBFillColor(c, 0.4, 0.5, 0.6, 1);
    CGContextFillRect(c, R(0, 0, W, H));
    if (flipped) {
        CGContextTranslateCTM(c, 0, H);
        CGContextScaleCTM(c, 1, -1);
    }
    CGContextSetInterpolationQuality(c, 1); /* none */
    CGContextClipToRect(c, R(1, 1, W - 3, H - 2));
    CGContextSetAlpha(c, 0.7);
    CGContextDrawImage(c, R(x, y, IW, IH), image);
    memcpy(out, CGBitmapContextGetData(c), W * H * 4);
    CGContextRelease(c);
}

int main(void) {
    /* premultiplied RGBA with every alpha level class: opaque, partial, clear */
    unsigned char px[IW * IH * 4];
    for (int i = 0; i < IW * IH; i++) {
        unsigned a = (unsigned)(i * 53 % 256);
        if (i % 7 == 0) a = 255;
        if (i % 5 == 3) a = 0;
        px[i * 4 + 0] = (unsigned char)(a * ((i * 37) % 256) / 255);
        px[i * 4 + 1] = (unsigned char)(a * ((i * 91) % 256) / 255);
        px[i * 4 + 2] = (unsigned char)(a * ((i * 13) % 256) / 255);
        px[i * 4 + 3] = (unsigned char)a;
    }
    CGRef data = CFDataCreate(NULL, px, sizeof px);
    CGRef image = CGImageCreate(IW, IH, 8, 32, IW * 4, CGColorSpaceCreateDeviceRGB(), 1, CGDataProviderCreateWithCFData(data),
                                NULL, 0, 0);
    CHECK(image != NULL);
    const CGFloat spots[][2] = {{3, 2}, {0, 0}, {-2, 7}, {9, -1}};
    for (int flipped = 0; flipped < 2; flipped++)
        for (int k = 0; k < 4; k++) {
            unsigned char fast[W * H * 4], slow[W * H * 4];
            draw(image, spots[k][0], spots[k][1], flipped, fast);
            draw(image, spots[k][0] + 1e-6, spots[k][1] + 1e-6, flipped, slow);
            int worst = 0, inked = 0;
            for (int i = 0; i < W * H * 4; i++) {
                int d = fast[i] > slow[i] ? fast[i] - slow[i] : slow[i] - fast[i];
                if (d > worst) worst = d;
            }
            /* the image reached the bitmap: some pixel is not the ground */
            for (int i = 0; i < W * H; i++) inked |= fast[i * 4] != fast[0] || fast[i * 4 + 1] != fast[1];
            if (worst > 1) printf("flipped %d spot %d: off by %d\n", flipped, k, worst);
            CHECK(worst <= 1);
            CHECK(inked);
        }
    printf("cgimage ok\n");
    return 0;
}
