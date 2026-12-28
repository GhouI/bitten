/* CoreGraphics: shadings through a function, images cut out by masks, and
 * the display a point is on. */
#include "darwin.h"
typedef double CGFloat;
typedef struct { CGFloat x, y; } CGPoint;
typedef struct { CGPoint origin; struct { CGFloat width, height; } size; } CGRect;
typedef const void *CGRef;
typedef unsigned char Byte;
struct callbacks { unsigned version; void (*evaluate)(void *, const CGFloat *, CGFloat *); void (*release)(void *); };
CGRef CGColorSpaceCreateDeviceRGB(void), CGColorSpaceCreateDeviceGray(void);
CGRef CGFunctionCreate(void *, size_t, const CGFloat *, size_t, const CGFloat *, const struct callbacks *);
CGRef CGShadingCreateAxial(CGRef, CGPoint, CGPoint, CGRef, int, int);
CGRef CGShadingCreateRadial(CGRef, CGPoint, CGFloat, CGPoint, CGFloat, CGRef, int, int);
void CGContextDrawShading(CGRef, CGRef), CGShadingRelease(CGRef), CGFunctionRelease(CGRef);
CGRef CGBitmapContextCreate(void *, size_t, size_t, size_t, size_t, CGRef, uint32_t);
Byte *CGBitmapContextGetData(CGRef);
void CGContextDrawImage(CGRef, CGRect, CGRef);
CGRef CFDataCreate(CGRef, const Byte *, long), CGDataProviderCreateWithCFData(CGRef);
CGRef CGImageCreate(size_t, size_t, size_t, size_t, size_t, CGRef, uint32_t, CGRef, const CGFloat *, int, int);
CGRef CGImageMaskCreate(size_t, size_t, size_t, size_t, size_t, CGRef, const CGFloat *, int);
CGRef CGImageCreateWithMask(CGRef, CGRef);
int CGGetDisplaysWithPoint(CGPoint, uint32_t, uint32_t *, uint32_t *), CGGetDisplaysWithRect(CGRect, uint32_t, uint32_t *, uint32_t *);

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

static int released;
static void ramp(void *info, const CGFloat *in, CGFloat *out) {
    out[0] = *in / *(CGFloat *)info;
    out[1] = 0;
    out[2] = 2; /* past its range */
    out[3] = 1;
}
static void done(void *info) { (void)info; released++; }
static CGRef bitmap(void) { return CGBitmapContextCreate(NULL, 16, 16, 8, 64, CGColorSpaceCreateDeviceRGB(), 1); }
static int near(int a, int b) { return a - b < 6 && b - a < 6; }
static CGRef provider(const Byte *p, long n) { return CGDataProviderCreateWithCFData(CFDataCreate(0, p, n)); }

int main(void) {
    CGFloat scale = 10, domain[] = {0, 10}, range[] = {0, 1, 0, 1, 0, 1, 0, 1};
    struct callbacks calls = {0, ramp, done};
    CGRef rgb = CGColorSpaceCreateDeviceRGB(), f = CGFunctionCreate(&scale, 1, domain, 4, range, &calls);
    CHECK(f && !CGShadingCreateAxial(CGColorSpaceCreateDeviceGray(), (CGPoint){0, 0}, (CGPoint){1, 0}, f, 0, 0));
    CGRef axial = CGShadingCreateAxial(rgb, (CGPoint){4, 0}, (CGPoint){12, 0}, f, 0, 1);
    CGRef radial = CGShadingCreateRadial(rgb, (CGPoint){8, 8}, 0, (CGPoint){8, 8}, 6, f, 0, 0);
    CGFunctionRelease(f);
    CGRef c = bitmap();
    CGContextDrawShading(c, axial);
    Byte *p = CGBitmapContextGetData(c) + 8 * 64;
    CHECK(p[3 * 4 + 3] == 0);                                               /* before the start, not extended */
    CHECK(near(p[8 * 4], 143) && p[8 * 4 + 1] == 0 && p[8 * 4 + 2] == 255 && p[8 * 4 + 3] == 255);
    CHECK(p[15 * 4] == 255 && p[15 * 4 + 3] == 255);                        /* past the end, extended */
    c = bitmap();
    CGContextDrawShading(c, radial);
    p = CGBitmapContextGetData(c) + 8 * 64;
    CHECK(p[8 * 4] < 40 && p[13 * 4] > 200 && p[15 * 4 + 3] == 0);
    CHECK(!released);
    CGShadingRelease(axial);
    CGShadingRelease(radial);
    CHECK(released == 1);

    static const Byte red[] = {255, 0, 0, 255, 255, 0, 0, 255}, levels[] = {255, 0};
    CGRef image = CGImageCreate(2, 1, 8, 32, 8, rgb, 1, provider(red, 8), 0, 0, 0);
    CGRef stencil = CGImageMaskCreate(2, 1, 8, 8, 2, provider(levels, 2), 0, 0);
    CGRef light = CGImageCreate(2, 1, 8, 8, 2, CGColorSpaceCreateDeviceGray(), 0, provider(levels, 2), 0, 0, 0);
    CGRect all = {{0, 0}, {2, 1}};
    c = bitmap();
    CGContextDrawImage(c, all, CGImageCreateWithMask(image, stencil)); /* a mask's 0 paints */
    p = CGBitmapContextGetData(c) + 15 * 64;
    CHECK(p[3] == 0 && p[4] == 255 && p[7] == 255);
    c = bitmap();
    CGContextDrawImage(c, all, CGImageCreateWithMask(image, light)); /* a grey image's white does */
    p = CGBitmapContextGetData(c) + 15 * 64;
    CHECK(p[0] == 255 && p[3] == 255 && p[7] == 0);

    uint32_t display = 0, count = 9;
    CHECK(!CGGetDisplaysWithPoint((CGPoint){5, 5}, 1, &display, &count) && count == 1 && display);
    CHECK(!CGGetDisplaysWithPoint((CGPoint){-5, 5}, 1, &display, &count) && count == 0);
    CHECK(!CGGetDisplaysWithRect((CGRect){{-5, -5}, {20, 20}}, 1, &display, &count) && count == 1);
    puts("cg shading ok");
    return 0;
}
