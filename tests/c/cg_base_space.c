/* The transformation set outright, and the base space shadows are measured in. */
#include "darwin.h"

typedef struct { double a, b, c, d, tx, ty; } Transform;
typedef struct { double x, y, w, h; } Rect;
typedef struct { double w, h; } Size;
void *CGColorSpaceCreateDeviceRGB(void), *CGBitmapContextCreate(void *, unsigned long, unsigned long, unsigned long, unsigned long, void *, unsigned);
void CGContextSetCTM(void *, Transform), CGContextSetBaseCTM(void *, Transform), CGContextSetShadow(void *, Size, double);
Transform CGContextGetCTM(void *);
void CGContextFillRect(void *, Rect), CGContextSetRGBFillColor(void *, double, double, double, double), CGContextSaveGState(void *), CGContextRestoreGState(void *);

static unsigned char bits[100][100][4];
static int alpha(int x, int y) { return bits[99 - y][x][3]; }

int main(void) {
    void *c = CGBitmapContextCreate(bits, 100, 100, 8, 400, CGColorSpaceCreateDeviceRGB(), 1);
    CGContextSetRGBFillColor(c, 1, 0, 0, 1);
    CGContextSetCTM(c, (Transform){2, 0, 0, 2, 10, 20});
    Transform t = CGContextGetCTM(c);
    CHECK(t.a == 2 && t.d == 2 && t.tx == 10 && t.ty == 20);
    CGContextFillRect(c, (Rect){0, 0, 5, 5});
    CHECK(alpha(15, 25) == 255 && alpha(5, 25) == 0 && alpha(22, 25) == 0);

    memset(bits, 0, sizeof bits);
    CGContextSetCTM(c, (Transform){1, 0, 0, 1, 0, 0});
    CGContextSaveGState(c);
    CGContextSetBaseCTM(c, (Transform){2, 0, 0, 2, 0, 0});
    CGContextSetShadow(c, (Size){20, 0}, 0);
    CGContextFillRect(c, (Rect){10, 40, 10, 10});
    CHECK(alpha(15, 45) == 255 && alpha(35, 45) == 0 && alpha(55, 45) > 0); /* 20 there are 40 here */
    CGContextRestoreGState(c);

    memset(bits, 0, sizeof bits);
    CGContextSetShadow(c, (Size){20, 0}, 0);
    CGContextFillRect(c, (Rect){10, 40, 10, 10});
    CHECK(alpha(35, 45) > 0 && alpha(55, 45) == 0);
    puts("cg base space: ok");
    return 0;
}
