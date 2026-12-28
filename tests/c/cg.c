/* CoreGraphics: draw into bitmap contexts and check the pixels. */
#include <stdbool.h>
#include "darwin.h"

typedef double CGFloat;
typedef struct { CGFloat x, y; } CGPoint;
typedef struct { CGFloat width, height; } CGSize;
typedef struct { CGPoint origin; CGSize size; } CGRect;
typedef struct { CGFloat a, b, c, d, tx, ty; } CGAffineTransform;
typedef void *CGContextRef;
typedef const void *CGRef;

static CGRect R(CGFloat x, CGFloat y, CGFloat w, CGFloat h) { CGRect r = {{x, y}, {w, h}}; return r; }
static CGPoint P(CGFloat x, CGFloat y) { CGPoint p = {x, y}; return p; }

CGRef CGColorSpaceCreateDeviceRGB(void), CGColorSpaceCreateDeviceGray(void);
void CGColorSpaceRelease(CGRef);
CGContextRef CGBitmapContextCreate(void *, size_t, size_t, size_t, size_t, CGRef, uint32_t);
unsigned char *CGBitmapContextGetData(CGContextRef);
size_t CGBitmapContextGetBytesPerRow(CGContextRef);
CGRef CGBitmapContextCreateImage(CGContextRef);
void CGContextRelease(CGContextRef);
void CGContextSetRGBFillColor(CGContextRef, CGFloat, CGFloat, CGFloat, CGFloat);
void CGContextSetRGBStrokeColor(CGContextRef, CGFloat, CGFloat, CGFloat, CGFloat);
void CGContextSetGrayFillColor(CGContextRef, CGFloat, CGFloat);
void CGContextFillRect(CGContextRef, CGRect), CGContextClipToRect(CGContextRef, CGRect);
void CGContextFillEllipseInRect(CGContextRef, CGRect);
void CGContextSaveGState(CGContextRef), CGContextRestoreGState(CGContextRef);
void CGContextMoveToPoint(CGContextRef, CGFloat, CGFloat), CGContextAddLineToPoint(CGContextRef, CGFloat, CGFloat);
void CGContextSetLineWidth(CGContextRef, CGFloat), CGContextStrokePath(CGContextRef), CGContextEOFillPath(CGContextRef);
void CGContextAddRect(CGContextRef, CGRect);
void CGContextSetLineDash(CGContextRef, CGFloat, const CGFloat *, size_t);
void CGContextTranslateCTM(CGContextRef, CGFloat, CGFloat), CGContextScaleCTM(CGContextRef, CGFloat, CGFloat);
CGAffineTransform CGContextGetCTM(CGContextRef);
CGPoint CGContextConvertPointToDeviceSpace(CGContextRef, CGPoint);
void CGContextSetAlpha(CGContextRef, CGFloat);
void CGContextBeginTransparencyLayer(CGContextRef, CGRef), CGContextEndTransparencyLayer(CGContextRef);
void CGContextBeginTransparencyLayerWithRect(CGContextRef, CGRect, CGRef);
void CGContextSetBlendMode(CGContextRef, int);
void CGContextSetInterpolationQuality(CGContextRef, int);
void CGContextDrawImage(CGContextRef, CGRect, CGRef);
void CGContextClearRect(CGContextRef, CGRect);
CGRect CGContextGetClipBoundingBox(CGContextRef);
CGRef CGColorCreateGenericRGB(CGFloat, CGFloat, CGFloat, CGFloat);
CGRef CGArrayFromTwo(void);
CGRef CFArrayCreate(CGRef, const void **, long, const void *);
extern const char kCFTypeArrayCallBacks[];
CGRef CGGradientCreateWithColors(CGRef, CGRef, const CGFloat *);
void CGContextDrawLinearGradient(CGContextRef, CGRef, CGPoint, CGPoint, uint32_t);
CGRef CFDataCreate(CGRef, const unsigned char *, long);
CGRef CGDataProviderCreateWithCFData(CGRef);
CGRef CGImageCreate(size_t, size_t, size_t, size_t, size_t, CGRef, uint32_t, CGRef, const CGFloat *, int, int);
size_t CGImageGetWidth(CGRef);
void *CGPathCreateMutable(void);
void CGPathAddEllipseInRect(void *, const CGAffineTransform *, CGRect);
void CGPathAddArc(void *, const CGAffineTransform *, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, int);
CGRect CGPathGetPathBoundingBox(CGRef);
int CGPathContainsPoint(CGRef, const CGAffineTransform *, CGPoint, int);
void CFRelease(CGRef);
void CGContextClip(CGContextRef);
void CGContextAddEllipseInRect(CGContextRef, CGRect), CGContextFillPath(CGContextRef), CGContextEOFillPath(CGContextRef);
void CGContextAddCurveToPoint(CGContextRef, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat);

enum { PREMUL_LAST = 1, PREMUL_FIRST = 2, ORDER32_LITTLE = 0x2000 };

static CGContextRef rgba(size_t w, size_t h) {
    CGRef s = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, w, h, 8, 0, s, PREMUL_LAST);
    CGColorSpaceRelease(s);
    return c;
}

/* The pixel whose center is at device point (x + 0.5, y + 0.5), y up. */
static unsigned char *px(CGContextRef c, size_t h, int x, int y) {
    return CGBitmapContextGetData(c) + (h - 1 - (size_t)y) * CGBitmapContextGetBytesPerRow(c) + (size_t)x * 4;
}

static int near(int a, int b, int tol) { return a - b <= tol && b - a <= tol; }

CGRef CGPatternCreate(void *, CGRect, CGAffineTransform, CGFloat, CGFloat, int, bool, const void *), CGColorSpaceCreatePattern(CGRef);
void CGPatternRelease(CGRef), CGContextSetFillPattern(CGContextRef, CGRef, const CGFloat *), CGContextSetFillColorSpace(CGContextRef, CGRef);
CGRef CGFunctionCreate(void *, size_t, const CGFloat *, size_t, const CGFloat *, const void *);
CGRef CGShadingCreateAxial(CGRef, CGPoint, CGPoint, CGRef, bool, bool);
void CGFunctionRelease(CGRef), CGShadingRelease(CGRef), CGContextDrawShading(CGContextRef, CGRef);
static void left_red(void *info, CGContextRef c) {
    CGContextSetRGBFillColor(c, 1, 0, 0, 1);
    CGContextFillRect(c, R(0, 0, 2, 4));
}
static void count_release(void *info) { ++*(int *)info; }
static void ramp_red(void *info, const CGFloat *in, CGFloat *out) { out[0] = *in; out[1] = out[2] = 0; out[3] = 1; }

int main(void) {
    CGContextRef c = rgba(100, 100);
    CHECK(c != NULL);
    /* fill */
    CGContextSetRGBFillColor(c, 1, 0, 0, 1);
    CGContextFillRect(c, R(10, 10, 20, 20));
    unsigned char *p = px(c, 100, 15, 15);
    CHECK(p[0] == 255 && p[1] == 0 && p[2] == 0 && p[3] == 255);
    CHECK(px(c, 100, 35, 15)[3] == 0 && px(c, 100, 15, 35)[3] == 0);
    CHECK(px(c, 100, 10, 10)[3] == 255 && px(c, 100, 29, 29)[3] == 255 && px(c, 100, 30, 29)[3] == 0);
    /* antialiased edge: half a pixel */
    CGContextSetRGBFillColor(c, 0, 0, 1, 1);
    CGContextFillRect(c, R(50.5, 50, 10, 10));
    CHECK(near(px(c, 100, 50, 55)[3], 128, 3) && px(c, 100, 51, 55)[3] == 255);
    /* translucent paint over red: premultiplied blend */
    CGContextSetRGBFillColor(c, 0, 0, 1, 0.5);
    CGContextFillRect(c, R(10, 10, 5, 5));
    p = px(c, 100, 12, 12);
    CHECK(near(p[0], 128, 2) && near(p[2], 128, 2) && p[3] == 255);
    /* Repeated backgrounds, a colour boundary and a fractional edge: compare
     * a row blended together to the same row blended one column at a time. */
    for (int y = 0; y < 2; y++) {
        CGContextSetRGBFillColor(c, 0.2, 0.6, 0.3, 0.8);
        CGContextFillRect(c, R(0, y, 4, 1));
        CGContextSetRGBFillColor(c, 0.7, 0.1, 0.4, 0.55);
        if (!y) CGContextFillRect(c, R(0.5, y, 7, 1));
        else for (int x = 0; x < 8; x++)
            CGContextFillRect(c, R(x ? x : 0.5, y, x == 0 || x == 7 ? 0.5 : 1, 1));
    }
    CHECK(!memcmp(px(c, 100, 0, 0), px(c, 100, 0, 1), 8 * 4));
    /* clip */
    CGContextClearRect(c, R(0, 0, 100, 100));
    CHECK(px(c, 100, 15, 15)[3] == 0);
    CGContextSaveGState(c);
    CGContextClipToRect(c, R(20, 20, 10, 10));
    CGRect cb = CGContextGetClipBoundingBox(c);
    CHECK(cb.origin.x == 20 && cb.origin.y == 20 && cb.size.width == 10 && cb.size.height == 10);
    CGContextSetRGBFillColor(c, 0, 1, 0, 1);
    CGContextFillRect(c, R(0, 0, 100, 100));
    CGContextRestoreGState(c);
    CHECK(px(c, 100, 25, 25)[1] == 255 && px(c, 100, 15, 25)[3] == 0 && px(c, 100, 35, 25)[3] == 0);
    CGContextRelease(c);

    /* stroke, dashes, even-odd, ellipse */
    c = rgba(100, 100);
    CGContextSetRGBStrokeColor(c, 0, 0, 0, 1);
    CGContextSetLineWidth(c, 4);
    CGContextMoveToPoint(c, 10, 50);
    CGContextAddLineToPoint(c, 90, 50);
    CGContextStrokePath(c);
    CHECK(px(c, 100, 50, 49)[3] == 255 && px(c, 100, 50, 51)[3] == 255 && px(c, 100, 50, 55)[3] == 0);
    CHECK(px(c, 100, 5, 50)[3] == 0);                      /* butt cap */
    CGFloat dash[] = {10, 10};
    CGContextSetLineDash(c, 0, dash, 2);
    CGContextMoveToPoint(c, 0, 80);
    CGContextAddLineToPoint(c, 100, 80);
    CGContextStrokePath(c);
    CHECK(px(c, 100, 5, 80)[3] == 255 && px(c, 100, 15, 80)[3] == 0 && px(c, 100, 25, 80)[3] == 255);
    CGContextSetRGBFillColor(c, 1, 0, 0, 1);
    CGContextAddRect(c, R(0, 0, 40, 40));
    CGContextAddRect(c, R(10, 10, 20, 20));
    CGContextEOFillPath(c);
    CHECK(px(c, 100, 5, 5)[0] == 255 && px(c, 100, 20, 20)[3] == 0);
    CGContextFillEllipseInRect(c, R(60, 0, 40, 40));
    CHECK(px(c, 100, 80, 20)[3] == 255 && px(c, 100, 61, 1)[3] == 0);
    CGContextRelease(c);

    /* CTM */
    c = rgba(50, 50);
    CGContextTranslateCTM(c, 10, 5);
    CGContextScaleCTM(c, 2, 2);
    CGAffineTransform t = CGContextGetCTM(c);
    CHECK(t.a == 2 && t.d == 2 && t.tx == 10 && t.ty == 5);
    CGPoint d = CGContextConvertPointToDeviceSpace(c, P(1, 1));
    CHECK(d.x == 12 && d.y == 7);
    CGContextSetRGBFillColor(c, 0, 1, 0, 1);
    CGContextFillRect(c, R(0, 0, 5, 5));                    /* device 10..20, 5..15 */
    CHECK(px(c, 50, 15, 10)[1] == 255 && px(c, 50, 25, 10)[3] == 0);
    CGContextRelease(c);

    /* gradient */
    c = rgba(100, 10);
    CGRef black = CGColorCreateGenericRGB(0, 0, 0, 1), white = CGColorCreateGenericRGB(1, 1, 1, 1);
    const void *colors[] = {black, white};
    CGRef array = CFArrayCreate(NULL, colors, 2, kCFTypeArrayCallBacks);
    CGRef g = CGGradientCreateWithColors(NULL, array, NULL);
    CGContextDrawLinearGradient(c, g, P(0, 0), P(100, 0), 0);
    CHECK(px(c, 10, 0, 5)[0] < 10 && px(c, 10, 99, 5)[0] > 245 && near(px(c, 10, 50, 5)[0], 128, 4));
    CGContextRelease(c);

    /* images: a 2x2 image drawn at 20x20 without interpolation */
    unsigned char pixels[16] = {255, 0, 0, 255,   0, 255, 0, 255,
                                0, 0, 255, 255,   255, 255, 255, 255};
    CGRef data = CFDataCreate(NULL, pixels, 16);
    CGRef provider = CGDataProviderCreateWithCFData(data);
    CGRef rgb = CGColorSpaceCreateDeviceRGB();
    CGRef img = CGImageCreate(2, 2, 8, 32, 8, rgb, PREMUL_LAST, provider, NULL, 0, 0);
    CHECK(img != NULL && CGImageGetWidth(img) == 2);
    c = rgba(20, 20);
    CGContextSetInterpolationQuality(c, 1);
    CGContextDrawImage(c, R(0, 0, 20, 20), img);
    CHECK(px(c, 20, 2, 17)[0] == 255 && px(c, 20, 17, 17)[1] == 255);   /* top row: red, green */
    CHECK(px(c, 20, 2, 2)[2] == 255 && px(c, 20, 17, 2)[0] == 255 && px(c, 20, 17, 2)[2] == 255);
    /* round trip through CGBitmapContextCreateImage */
    CGRef copy = CGBitmapContextCreateImage(c);
    CGContextRef c2 = rgba(20, 20);
    CGContextDrawImage(c2, R(0, 0, 20, 20), copy);
    CHECK(px(c2, 20, 2, 17)[0] == 255 && px(c2, 20, 2, 17)[1] == 0);
    CGContextRelease(c2);
    CGContextRelease(c);

    /* transparency layer at half alpha */
    c = rgba(10, 10);
    CGContextSetAlpha(c, 0.5);
    CGContextBeginTransparencyLayer(c, NULL);
    CGContextSetRGBFillColor(c, 1, 0, 0, 1);
    CGContextFillRect(c, R(0, 0, 10, 10));
    CGContextFillRect(c, R(0, 0, 5, 5));                    /* overlap stays one layer */
    CGContextEndTransparencyLayer(c);
    CHECK(near(px(c, 10, 2, 2)[3], 128, 2) && near(px(c, 10, 7, 7)[3], 128, 2));
    CGContextRelease(c);

    /* a layer with a rectangle holds only that rectangle (in device space,
     * here moved by the CTM): drawing outside it is discarded */
    c = rgba(20, 20);
    CGContextTranslateCTM(c, 2, 3);
    CGContextBeginTransparencyLayerWithRect(c, R(1, 1, 5, 5), NULL);   /* device x 3..8, y 4..9 */
    CGContextSetRGBFillColor(c, 1, 0, 0, 1);
    CGContextFillRect(c, R(-2, -3, 20, 20));
    CGContextEndTransparencyLayer(c);
    CHECK(px(c, 20, 5, 6)[0] == 255 && px(c, 20, 5, 6)[3] == 255);
    CHECK(px(c, 20, 3, 4)[3] == 255 && px(c, 20, 7, 8)[3] == 255);
    CHECK(px(c, 20, 2, 6)[3] == 0 && px(c, 20, 8, 6)[3] == 0 && px(c, 20, 5, 3)[3] == 0 && px(c, 20, 5, 9)[3] == 0);
    CHECK(px(c, 20, 15, 15)[3] == 0);
    CGContextRelease(c);
    /* a layer composited with destination-in keeps the destination only
     * where the layer painted: its empty pixels clear it */
    c = rgba(10, 10);
    CGContextSetRGBFillColor(c, 1, 0, 0, 1);
    CGContextFillRect(c, R(0, 0, 10, 10));
    CGContextSetBlendMode(c, 22);
    CGContextBeginTransparencyLayer(c, NULL);
    CGContextSetRGBFillColor(c, 0, 0, 1, 1);
    CGContextFillRect(c, R(0, 0, 5, 5));
    CGContextEndTransparencyLayer(c);
    CHECK(px(c, 10, 2, 2)[0] == 255 && px(c, 10, 2, 2)[3] == 255 && px(c, 10, 7, 7)[3] == 0);
    CGContextRelease(c);
    /* a plain layer under a clip composites inside the clip only */
    c = rgba(20, 20);
    CGContextClipToRect(c, R(10, 10, 5, 5));
    CGContextBeginTransparencyLayer(c, NULL);
    CGContextSetRGBFillColor(c, 0, 0, 1, 1);
    CGContextFillRect(c, R(0, 0, 20, 20));
    CGContextEndTransparencyLayer(c);
    CHECK(px(c, 20, 12, 12)[2] == 255 && px(c, 20, 12, 12)[3] == 255 && px(c, 20, 5, 5)[3] == 0 && px(c, 20, 16, 16)[3] == 0);
    CGContextRelease(c);
    /* drawing that pops the layer's own state (so its clip grows back)
     * still stays inside the layer's pixels */
    c = rgba(20, 20);
    CGContextSaveGState(c);
    CGContextBeginTransparencyLayerWithRect(c, R(0, 0, 4, 4), NULL);
    CGContextRestoreGState(c);
    CGContextSetRGBFillColor(c, 0, 1, 0, 1);
    CGContextFillRect(c, R(0, 0, 20, 20));
    CGContextEndTransparencyLayer(c);
    CHECK(px(c, 20, 1, 1)[1] == 255 && px(c, 20, 10, 10)[3] == 0);
    CGContextRelease(c);

    /* BGRA little-endian and gray contexts */
    CGContextRef b = CGBitmapContextCreate(NULL, 4, 4, 8, 16, rgb, PREMUL_FIRST | ORDER32_LITTLE);
    CGContextSetRGBFillColor(b, 1, 0, 0, 1);
    CGContextFillRect(b, R(0, 0, 4, 4));
    unsigned char *q = CGBitmapContextGetData(b);
    CHECK(q[0] == 0 && q[1] == 0 && q[2] == 255 && q[3] == 255);
    CGContextRelease(b);
    CGRef gs = CGColorSpaceCreateDeviceGray();
    CGContextRef gc = CGBitmapContextCreate(NULL, 4, 4, 8, 4, gs, 0);
    CGContextSetGrayFillColor(gc, 0.5, 1);
    CGContextFillRect(gc, R(0, 0, 4, 4));
    CHECK(near(CGBitmapContextGetData(gc)[5], 128, 1));
    CGContextRelease(gc);

    /* paths */
    void *path = CGPathCreateMutable();
    CGPathAddEllipseInRect(path, NULL, R(0, 0, 10, 20));
    CGRect bb = CGPathGetPathBoundingBox(path);
    CHECK(near((int)(bb.size.width * 100), 1000, 2) && near((int)(bb.size.height * 100), 2000, 2));
    CHECK(CGPathContainsPoint(path, NULL, P(5, 10), 0) && !CGPathContainsPoint(path, NULL, P(0.5, 0.5), 0));
    CFRelease(path);
    /* A rectangle clip (made directly) is the same, to the bit, as the same
     * rectangle traced with an extra point on one side (scan converted),
     * at fractional edges and inside an earlier clip. */
    {
        const CGRect rects[] = {R(10.25, 7.6, 30.3, 20.45), R(3, 4, 50, 40), R(20.5, 20.5, 0.4, 9.9), R(-5.5, 30.75, 200, 3.2),
                                R(12.1, 0, 0.8, 0.8)};
        for (int i = 0; i < 5; i++) {
            CGContextRef a = rgba(64, 64), b = rgba(64, 64);
            CGContextRef both[2] = {a, b};
            for (int k = 0; k < 2; k++) {
                CGContextRef x = both[k];
                CGContextClipToRect(x, R(5.5, 2.25, 50.5, 40.8));   /* an outer clip */
                CGRect r = rects[i];
                if (k == 0) {
                    CGContextClipToRect(x, r);
                } else {
                    CGContextMoveToPoint(x, r.origin.x, r.origin.y);
                    CGContextAddLineToPoint(x, r.origin.x + r.size.width / 3, r.origin.y);   /* the extra point */
                    CGContextAddLineToPoint(x, r.origin.x + r.size.width, r.origin.y);
                    CGContextAddLineToPoint(x, r.origin.x + r.size.width, r.origin.y + r.size.height);
                    CGContextAddLineToPoint(x, r.origin.x, r.origin.y + r.size.height);
                    CGContextClip(x);
                }
                CGContextSetRGBFillColor(x, 0.2, 0.6, 1, 1);
                CGContextFillRect(x, R(0, 0, 64, 64));
            }
            size_t bytes = 64 * CGBitmapContextGetBytesPerRow(a);
            CHECK(memcmp(CGBitmapContextGetData(a), CGBitmapContextGetData(b), bytes) == 0);
            CGContextRelease(a);
            CGContextRelease(b);
        }
    }
    /* A fill whose coverage is kept and reused (the path lies inside the
     * clip) draws exactly what the same shapes scan-converted draw (here
     * filled together with a far subpath, clipped away, so not kept), the
     * first time and when drawn again from what was kept. */
    for (int round = 0; round < 3; round++) {
        CGContextRef a = rgba(80, 60), b = rgba(80, 60);
        for (int k = 0; k < 2; k++) {
            CGContextRef x = k ? b : a;
            if (k) CGContextClipToRect(x, R(0, 0, 45, 60));
            CGContextSetRGBFillColor(x, 0.1, 0.3 + 0.2 * round, 0.9, 0.8);
            CGContextAddEllipseInRect(x, R(10.3, 12.7, 20.4, 15.1));
            CGContextMoveToPoint(x, 4.2, 40.6);
            CGContextAddCurveToPoint(x, 15.5, 58.1, 30.25, 30.3, 40.7, 52.9);
            CGContextAddLineToPoint(x, 20.1, 44.4);
            if (k) {   /* the far subpath, outside the clip */
                CGContextMoveToPoint(x, 60, 10);
                CGContextAddLineToPoint(x, 75, 12);
                CGContextAddLineToPoint(x, 70, 30);
            }
            if (round == 2) CGContextEOFillPath(x); else CGContextFillPath(x);
        }
        CHECK(memcmp(CGBitmapContextGetData(a), CGBitmapContextGetData(b), 60 * CGBitmapContextGetBytesPerRow(a)) == 0);
        CGContextRelease(a);
        CGContextRelease(b);
    }
    /* a pattern repeats its cell, is part of the saved state, and a shading runs its function */
    {
        CGContextRef x = rgba(8, 8);
        unsigned char *d = CGBitmapContextGetData(x);
        size_t row = CGBitmapContextGetBytesPerRow(x);
        struct { unsigned v; void (*draw)(void *, CGContextRef); void (*release)(void *); } how = {0, left_red, count_release};
        CGAffineTransform same = {1, 0, 0, 1, 0, 0};
        int released = 0;
        CGRef pattern = CGPatternCreate(&released, R(0, 0, 4, 4), same, 4, 4, 0, true, &how), space = CGColorSpaceCreatePattern(NULL);
        CGFloat one = 1;
        CGContextSetRGBFillColor(x, 0, 0, 1, 1);
        CGContextSaveGState(x);
        CGContextSetFillColorSpace(x, space);
        CGContextSetFillPattern(x, pattern, &one);
        CGContextFillRect(x, R(0, 0, 8, 4));
        CGContextRestoreGState(x);
        CGContextFillRect(x, R(0, 4, 8, 4));
        unsigned char *low = d + 7 * row;
        CHECK(low[0] == 255 && low[3] == 255 && low[3 * 4 + 3] == 0 && low[4 * 4] == 255 && low[7 * 4 + 3] == 0);
        CHECK(d[2] == 255 && d[0] == 0);
        CGPatternRelease(pattern);
        CGColorSpaceRelease(space);
        CHECK(released == 1);
        struct { unsigned v; void (*evaluate)(void *, const CGFloat *, CGFloat *); void (*release)(void *); } ramp = {0, ramp_red, NULL};
        CGRef rgb = CGColorSpaceCreateDeviceRGB(), f = CGFunctionCreate(NULL, 1, NULL, 4, NULL, &ramp);
        CGRef shading = CGShadingCreateAxial(rgb, P(0, 0), P(8, 0), f, false, false);
        CGContextDrawShading(x, shading);
        CHECK(d[0] < 30 && d[7 * 4] > 225 && d[7 * 4 + 1] == 0 && d[7 * 4 + 3] == 255);
        CGShadingRelease(shading);
        CGFunctionRelease(f);
        CGColorSpaceRelease(rgb);
        CGContextRelease(x);
    }
    puts("coregraphics ok");
    return 0;
}
