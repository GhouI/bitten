/* CoreGraphics: runs of opaque pixels are copied and filled whole, and give
 * the very bytes that blending each pixel by itself gives: images with
 * opaque, partly clear and clear pixels in runs of every length, in each
 * layout of a bitmap, through clips and group alpha; colours brighter than
 * their alpha stop at 255, and the unused byte of a bitmap without alpha
 * stays as it is. */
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
void CGContextRelease(CGContextRef), CGImageRelease(CGRef), CGDataProviderRelease(CGRef);
void CGContextSetRGBFillColor(CGContextRef, CGFloat, CGFloat, CGFloat, CGFloat);
void CGContextFillRect(CGContextRef, CGRect), CGContextClipToRect(CGContextRef, CGRect), CGContextSetAlpha(CGContextRef, CGFloat);
void CGContextDrawImage(CGContextRef, CGRect, CGRef);
CGRef CGDataProviderCreateWithData(void *, const void *, size_t, void *);
CGRef CGImageCreate(size_t, size_t, size_t, size_t, size_t, CGRef, uint32_t, CGRef, const CGFloat *, int, int);

enum { W = 61, H = 40, LITTLE = 2 << 12 };
/* CGBitmapInfo, and where red, green, blue and the fourth byte are. */
static const struct { uint32_t info; int r, g, b, a; int alpha; } kinds[] = {
    {1, 0, 1, 2, 3, 1}, {2, 1, 2, 3, 0, 1}, {1 | LITTLE, 3, 2, 1, 0, 1}, {2 | LITTLE, 2, 1, 0, 3, 1},
    {5, 0, 1, 2, 3, 0}, {6, 1, 2, 3, 0, 0}, {5 | LITTLE, 3, 2, 1, 0, 0}, {6 | LITTLE, 2, 1, 0, 3, 0},
};
static uint32_t seed = 1;
static uint32_t any(uint32_t n) { seed = seed * 1103515245 + 12345; return (seed >> 8) % n; }
static uint8_t to8(CGFloat v) { return v <= 0 ? 0 : v >= 1 ? 255 : (uint8_t)(v * 255 + 0.5); }

/* One pixel, source over, in fractions. */
static void over(uint8_t *d, int kind, const uint8_t s[4], CGFloat k) {
    const int at[4] = {kinds[kind].r, kinds[kind].g, kinds[kind].b, kinds[kind].a};
    if (!s[3] || k <= 0) return;
    for (int i = 0; i < (kinds[kind].alpha ? 4 : 3); i++)
        d[at[i]] = to8(s[i] / 255.0 * k + d[at[i]] / 255.0 * (1 - s[3] / 255.0 * k));
}

static void same(const char *what, int kind, int turn, const uint8_t *got, const uint8_t *want) {
    for (int i = 0; i < W * H * 4; i++)
        if (got[i] != want[i]) {
            printf("%s, info 0x%x, turn %d: byte %d of the pixel at %d, %d is %d, not %d\n", what, kinds[kind].info, turn, i % 4,
                   i / 4 % W, i / 4 / W, got[i], want[i]);
            exit(1);
        }
}

int main(void) {
    static uint8_t image[W * H * 4], got[W * H * 4], want[W * H * 4];
    CGRef rgb = CGColorSpaceCreateDeviceRGB();
    for (int turn = 0; turn < 48; turn++)
        for (int kind = 0; kind < 8; kind++) {
            for (int i = 0; i < W * H;) {
                int run = 1 + (int)any(turn % 2 ? 40 : 5), what = (int)any(4);
                uint8_t a = (uint8_t)(what < 2 ? 255 : what == 2 ? any(256) : 0);
                for (; run-- && i < W * H; i++) {
                    if (what == 2) a = (uint8_t)any(256);
                    for (int k = 0; k < 3; k++) image[i * 4 + k] = (uint8_t)any(turn % 3 ? a + 1u : 256);
                    image[i * 4 + 3] = a;
                }
            }
            for (int i = 0; i < W * H * 4; i++) got[i] = want[i] = (uint8_t)any(256);
            CGFloat alpha = turn % 4 == 3 ? 0.7071 : 1;
            /* the clip's left and right columns are half and three quarters covered */
            int clip = turn % 3 == 1, x0 = clip ? (int)any(20) : 0, x1 = clip ? W - (int)any(20) : W;
            CGFloat cover[W];
            CGRef data = CGDataProviderCreateWithData(NULL, image, sizeof image, NULL);
            CGRef picture = CGImageCreate(W, H, 8, 32, W * 4, rgb, 1, data, NULL, 0, 0);
            CGContextRef c = CGBitmapContextCreate(got, W, H, 8, W * 4, rgb, kinds[kind].info);
            CHECK(picture && c);
            CGContextSetAlpha(c, alpha);
            if (clip) CGContextClipToRect(c, R(x0 + 0.5, 0, x1 - x0 - 0.75, H));
            CGContextDrawImage(c, R(0, 0, W, H), picture);
            for (int i = 0; i < W * H; i++) {
                int x = i % W;
                /* a clip keeps its coverage in bytes */
                cover[x] = !clip ? 1 : x < x0 || x >= x1 ? 0 : x == x0 ? 128 / 255.0 : x == x1 - 1 ? 191 / 255.0 : 1;
                over(want + i * 4, kind, image + i * 4, alpha * cover[x]);
            }
            same("image", kind, turn, got, want);

            /* an opaque colour, over a run of whole pixels with a part of one at each end */
            int from = (int)any(20), to = from + 2 + (int)any(W - 22);
            const uint8_t colour[4] = {(uint8_t)any(256), (uint8_t)any(256), (uint8_t)any(256), 255};
            CGContextSetRGBFillColor(c, colour[0] / 255.0, colour[1] / 255.0, colour[2] / 255.0, 1);
            if (kinds[kind].alpha) {
                CGContextFillRect(c, R(from + 0.5, 3, to - from - 0.75, H - 8));
                for (int y = 5; y < H - 3; y++)
                    for (int x = from; x < to; x++) {
                        uint8_t *w = want + (y * W + x) * 4, *g = got + (w - want);
                        over(w, kind, colour, alpha * cover[x] * (x == from ? 0.5 : x == to - 1 ? 0.75 : 1));
                        /* half a value may round either way at the ends */
                        for (int i = 0; i < 4 && (x == from || x == to - 1); i++)
                            if (g[i] - w[i] == 1 || w[i] - g[i] == 1) w[i] = g[i];
                    }
                same("fill", kind, turn, got, want);
            }
            CGContextRelease(c);
            CGImageRelease(picture);
            CGDataProviderRelease(data);
        }
    printf("cgopaque ok\n");
    return 0;
}
