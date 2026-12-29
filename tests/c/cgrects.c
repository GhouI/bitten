/* CoreGraphics: a rectangle is filled, and clipped to, without scanning its
 * outline, and gives the very bytes that scanning gives: rectangles at whole
 * and broken places, thin and large ones, partly and wholly off the bitmap,
 * drawn in either direction, solid and clear colours, through clips in clips,
 * smooth and not. The same outline with one more point on a side is scanned. */
#include "darwin.h"
typedef double CGFloat;
typedef struct { CGFloat x, y; } CGPoint;
typedef struct { CGFloat width, height; } CGSize;
typedef struct { CGPoint origin; CGSize size; } CGRect;
typedef void *CGContextRef;
typedef const void *CGRef;
CGRef CGColorSpaceCreateDeviceRGB(void);
CGContextRef CGBitmapContextCreate(void *, size_t, size_t, size_t, size_t, CGRef, uint32_t);
void CGContextRelease(CGContextRef);
void CGContextSetRGBFillColor(CGContextRef, CGFloat, CGFloat, CGFloat, CGFloat);
void CGContextFillRect(CGContextRef, CGRect), CGContextClipToRect(CGContextRef, CGRect), CGContextSetAlpha(CGContextRef, CGFloat);
void CGContextFillPath(CGContextRef), CGContextEOFillPath(CGContextRef), CGContextClip(CGContextRef), CGContextEOClip(CGContextRef);
void CGContextMoveToPoint(CGContextRef, CGFloat, CGFloat), CGContextAddLineToPoint(CGContextRef, CGFloat, CGFloat);
void CGContextClosePath(CGContextRef), CGContextSetShouldAntialias(CGContextRef, _Bool);

enum { W = 83, H = 37, FIRST = 2 | (2 << 12) /* premultiplied, little endian */ };
static uint32_t seed = 7;
static uint32_t any(uint32_t n) { seed = seed * 1103515245 + 12345; return (seed >> 8) % n; }
static CGFloat place(int size) {
    CGFloat v = (int)any((uint32_t)size + 20) - 10;
    switch (any(4)) {
    case 0: return v + any(1000) / 1000.0;
    case 1: return v + any(4) / 4.0;   /* where a row's samples begin */
    default: return v;
    }
}

struct rect { CGFloat x0, y0, x1, y1; int first, back; };
static struct rect some_rect(void) {
    struct rect r = {place(W), place(H), place(W), place(H), (int)any(4), (int)any(2)};
    if (any(6) == 0) r.x1 = r.x0 + any(100) / 100.0;   /* thin */
    if (any(6) == 0) r.y1 = r.y0 + any(100) / 100.0;
    return r;
}
/* The rectangle's outline from any corner, either way round; `more` puts a point in the middle of its first side. */
static void outline(CGContextRef c, struct rect r, _Bool more) {
    const CGPoint p[4] = {{r.x0, r.y0}, {r.x1, r.y0}, {r.x1, r.y1}, {r.x0, r.y1}};
    for (int i = 0; i < 4; i++) {
        CGPoint a = p[(r.first + (r.back ? 4 - i : i)) % 4], b = p[(r.first + (r.back ? 3 - i : i + 1)) % 4];
        if (i) CGContextAddLineToPoint(c, a.x, a.y);
        else CGContextMoveToPoint(c, a.x, a.y);
        if (!i && more) CGContextAddLineToPoint(c, a.x == b.x ? a.x : (a.x + b.x) / 2, a.y == b.y ? a.y : (a.y + b.y) / 2);
    }
    CGContextClosePath(c);
}

int main(void) {
    static uint32_t got[W * H], want[W * H];
    CGRef rgb = CGColorSpaceCreateDeviceRGB();
    int covered = 0;
    for (int turn = 0; turn < 6000; turn++) {
        struct rect r = some_rect(), clips[2] = {some_rect(), some_rect()};
        int nclips = (int)any(3);
        _Bool smooth = any(4) != 0, eo = any(2), call = any(2);
        CGFloat alpha = any(3) ? 1 : any(100) / 100.0, group = any(4) ? 1 : 0.6;
        CGFloat red = any(256) / 255.0, green = any(256) / 255.0;
        for (int i = 0; i < W * H; i++) got[i] = want[i] = 0xff000000u | any(1 << 24);
        for (int scanned = 0; scanned < 2; scanned++) {
            uint32_t *pixels = scanned ? want : got;
            CGContextRef c = CGBitmapContextCreate(pixels, W, H, 8, W * 4, rgb, FIRST);
            CGContextSetShouldAntialias(c, smooth);
            for (int i = 0; i < nclips; i++) {
                outline(c, clips[i], scanned);
                if (eo) CGContextEOClip(c);
                else CGContextClip(c);
            }
            CGContextSetRGBFillColor(c, red, green, 0.25, alpha);
            CGContextSetAlpha(c, group);
            if (!scanned && call) {
                CGRect whole = {{r.x0, r.y0}, {r.x1 - r.x0, r.y1 - r.y0}};
                /* its corners are sums, which may differ from r's in the last bit */
                r.x1 = whole.origin.x + whole.size.width, r.y1 = whole.origin.y + whole.size.height;
                CGContextFillRect(c, whole);
            } else {
                outline(c, r, scanned);
                if (eo) CGContextEOFillPath(c);
                else CGContextFillPath(c);
            }
            CGContextRelease(c);
        }
        for (int i = 0; i < W * H; i++) {
            if (got[i] != want[i]) {
                printf("turn %d: the pixel at %d, %d is %08x, not %08x (%g, %g to %g, %g; %d clips)\n", turn, i % W, i / W, got[i], want[i],
                       r.x0, r.y0, r.x1, r.y1, nclips);
                return 1;
            }
            covered += (got[i] & 0xff) == 64;
        }
    }
    if (covered < 100000) {
        printf("only %d pixels were filled\n", covered);
        return 1;
    }
    /* a clip in a clip lets through the product of what each does: seen by filling white over black */
    for (int turn = 0; turn < 2000; turn++) {
        static uint32_t seen[3][W * H];
        struct rect clips[2] = {some_rect(), some_rect()};
        for (int k = 0; k < 3; k++) {
            for (int i = 0; i < W * H; i++) seen[k][i] = 0xff000000u;
            CGContextRef c = CGBitmapContextCreate(seen[k], W, H, 8, W * 4, rgb, FIRST);
            for (int i = 0; i < 2; i++)
                if (k == 2 || k == i) {
                    outline(c, clips[i], any(2));
                    CGContextClip(c);
                }
            CGContextSetRGBFillColor(c, 1, 1, 1, 1);
            CGContextFillRect(c, (CGRect){{0, 0}, {W, H}});
            CGContextRelease(c);
        }
        for (int i = 0; i < W * H; i++) {
            uint32_t a = seen[0][i] & 0xff, b = seen[1][i] & 0xff;
            if ((seen[2][i] & 0xff) != (a * b + 127) / 255) {
                printf("clips, turn %d: the pixel at %d, %d is %u, not %u times %u\n", turn, i % W, i / W, seen[2][i] & 0xff, a, b);
                return 1;
            }
        }
    }
    printf("rectangles ok\n");
    return 0;
}
