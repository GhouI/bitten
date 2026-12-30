// Colours made from hue, saturation and brightness, and what a new bezier
// path starts with: the defaults a program sets, its winding rule when it is
// filled, and Core Graphics paths going in and out.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)
#define NEAR(a, b) (fabs((a) - (b)) < 0.002)
#define RAISES(want, ...) do { NSString *got = nil; @try { __VA_ARGS__; } @catch (NSException *e) { got = e.name; } \
    CHECK([got isEqual:want]); } while (0)

static BOOL rgba(NSColor *c, CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    CGFloat v[4];
    [c getRed:&v[0] green:&v[1] blue:&v[2] alpha:&v[3]];
    return NEAR(v[0], r) && NEAR(v[1], g) && NEAR(v[2], b) && NEAR(v[3], a);
}
/* The coverage at the middle of two squares, one inside the other, filled as one path. */
static int middle(NSBezierPath *path) {
    unsigned char px[20 * 20 * 4];
    memset(px, 0, sizeof px);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(px, 20, 20, 8, 80, space, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:c flipped:NO];
    [NSColor.blackColor set];
    [path fill];
    [NSGraphicsContext restoreGraphicsState];
    CGContextRelease(c);
    CHECK(px[(10 * 20 + 2) * 4 + 3] == 255);
    return px[(10 * 20 + 10) * 4 + 3];
}
static NSBezierPath *squares(void) {
    NSBezierPath *p = [NSBezierPath bezierPathWithRect:NSMakeRect(0, 0, 20, 20)];
    [p appendBezierPathWithRect:NSMakeRect(5, 5, 10, 10)];
    return p;
}

int main(void) {
    @autoreleasepool {
        /* the six corners of the wheel, and between two of them */
        const CGFloat corner[6][3] = {{1, 0, 0}, {1, 1, 0}, {0, 1, 0}, {0, 1, 1}, {0, 0, 1}, {1, 0, 1}};
        for (int i = 0; i < 6; i++) {
            const CGFloat *k = corner[i];
            CHECK(rgba([NSColor colorWithHue:i / 6.0 + 1e-9 saturation:1 brightness:1 alpha:1], k[0], k[1], k[2], 1));
            CHECK(rgba([NSColor colorWithDeviceHue:i / 6.0 + 1e-9 saturation:1 brightness:1 alpha:1], k[0], k[1], k[2], 1));
        }
        CHECK(rgba([NSColor colorWithHue:1.0 / 12 saturation:1 brightness:1 alpha:0.5], 1, 0.5, 0, 0.5));
        CHECK(rgba([NSColor colorWithHue:0.6 saturation:0 brightness:0.3 alpha:1], 0.3, 0.3, 0.3, 1));
        CHECK(rgba([NSColor colorWithHue:0.6 saturation:0.5 brightness:0 alpha:1], 0, 0, 0, 1));
        CHECK(rgba([NSColor colorWithHue:1 saturation:1 brightness:1 alpha:1], 1, 0, 0, 1));
        CHECK(rgba([NSColor colorWithDeviceHue:-1 saturation:2 brightness:2 alpha:2], 1, 0, 0, 1));
        /* and back */
        for (CGFloat h = 0.05; h < 1; h += 0.1) {
            CGFloat v[4];
            NSColor *c = [NSColor colorWithHue:h saturation:0.4 brightness:0.7 alpha:0.9];
            [c getHue:&v[0] saturation:&v[1] brightness:&v[2] alpha:&v[3]];
            CHECK(NEAR(v[0], h) && NEAR(v[1], 0.4) && NEAR(v[2], 0.7) && NEAR(v[3], 0.9));
        }
        NSColor *wide = [NSColor colorWithColorSpace:NSColorSpace.displayP3ColorSpace hue:1.0 / 3 + 1e-9 saturation:1 brightness:1 alpha:1];
        CGFloat p3[4];
        [wide getComponents:p3];
        CHECK([wide.colorSpace isEqual:NSColorSpace.displayP3ColorSpace] && NEAR(p3[0], 0) && NEAR(p3[1], 1) && NEAR(p3[2], 0));
        /* a grey has two components, and no more are written */
        CGFloat two[4] = {-5, -5, -5, -5}, grey[2] = {0.25, 0.5};
        NSColor *g = [NSColor colorWithColorSpace:NSColorSpace.genericGamma22GrayColorSpace components:grey count:2];
        [g getComponents:two];
        CHECK(g.numberOfComponents == 2 && NEAR(two[0], 0.25) && NEAR(two[1], 0.5) && two[2] == -5 && two[3] == -5);
        RAISES(NSInvalidArgumentException, [NSColor colorWithColorSpace:NSColorSpace.genericGamma22GrayColorSpace hue:0 saturation:0 brightness:0 alpha:1]);

        /* what a path starts with */
        NSBezierPath *old = [NSBezierPath bezierPath];
        CHECK(old.lineWidth == 1 && old.miterLimit == 10 && NEAR(old.flatness, 0.6) && old.lineCapStyle == NSLineCapStyleButt &&
              old.lineJoinStyle == NSLineJoinStyleMiter && old.windingRule == NSWindingRuleNonZero);
        CHECK(NSBezierPath.defaultLineWidth == 1 && NSBezierPath.defaultMiterLimit == 10 && NEAR(NSBezierPath.defaultFlatness, 0.6));
        NSBezierPath.defaultLineWidth = 3;
        NSBezierPath.defaultMiterLimit = 4;
        NSBezierPath.defaultFlatness = 0.2;
        NSBezierPath.defaultLineCapStyle = NSLineCapStyleRound;
        NSBezierPath.defaultLineJoinStyle = NSLineJoinStyleBevel;
        NSBezierPath.defaultWindingRule = NSWindingRuleEvenOdd;
        NSBezierPath *new = [NSBezierPath bezierPath];
        CHECK(new.lineWidth == 3 && new.miterLimit == 4 && NEAR(new.flatness, 0.2) && new.lineCapStyle == NSLineCapStyleRound &&
              new.lineJoinStyle == NSLineJoinStyleBevel && new.windingRule == NSWindingRuleEvenOdd);
        CHECK(NSBezierPath.defaultLineCapStyle == NSLineCapStyleRound && NSBezierPath.defaultWindingRule == NSWindingRuleEvenOdd);
        CHECK(old.lineWidth == 1 && old.windingRule == NSWindingRuleNonZero);
        NSBezierPath *kept = [new copy];
        NSBezierPath.defaultLineWidth = 1;
        NSBezierPath.defaultMiterLimit = 10;
        NSBezierPath.defaultFlatness = 0.6;
        NSBezierPath.defaultLineCapStyle = NSLineCapStyleButt;
        NSBezierPath.defaultLineJoinStyle = NSLineJoinStyleMiter;
        CHECK(kept.lineWidth == 3 && kept.lineCapStyle == NSLineCapStyleRound && kept.windingRule == NSWindingRuleEvenOdd);

        /* the winding rule decides whether the inner square is a hole */
        CHECK(middle(squares()) == 0);
        NSBezierPath.defaultWindingRule = NSWindingRuleNonZero;
        CHECK(middle(squares()) == 255);
        NSBezierPath *hole = squares();
        hole.windingRule = NSWindingRuleEvenOdd;
        CHECK(middle(hole) == 0);

        /* Core Graphics paths: the path keeps its own copy */
        CGMutablePathRef cg = CGPathCreateMutable();
        CGPathAddRect(cg, NULL, CGRectMake(1, 2, 30, 40));
        NSBezierPath *from = [NSBezierPath bezierPathWithCGPath:cg];
        CHECK(NSEqualRects(from.bounds, NSMakeRect(1, 2, 30, 40)) && CGPathEqualToPath(from.CGPath, cg));
        CGPathAddRect(cg, NULL, CGRectMake(0, 0, 100, 100));
        CHECK(NSEqualRects(from.bounds, NSMakeRect(1, 2, 30, 40)));
        from.CGPath = cg;
        CHECK(NSEqualRects(from.bounds, NSMakeRect(0, 0, 100, 100)));
        from.CGPath = from.CGPath;
        CHECK(NSEqualRects(from.bounds, NSMakeRect(0, 0, 100, 100)));
        CGPathRelease(cg);

        /* an arc without a direction goes counterclockwise */
        NSBezierPath *a = [NSBezierPath bezierPath], *b = [NSBezierPath bezierPath], *w = [NSBezierPath bezierPath];
        [a appendBezierPathWithArcWithCenter:NSZeroPoint radius:10 startAngle:0 endAngle:90];
        [b appendBezierPathWithArcWithCenter:NSZeroPoint radius:10 startAngle:0 endAngle:90 clockwise:NO];
        [w appendBezierPathWithArcWithCenter:NSZeroPoint radius:10 startAngle:0 endAngle:90 clockwise:YES];
        CHECK(CGPathEqualToPath(a.CGPath, b.CGPath) && !CGPathEqualToPath(a.CGPath, w.CGPath));
        CHECK(NEAR(a.currentPoint.x, 0) && NEAR(a.currentPoint.y, 10) && a.bounds.origin.x > -0.01);
        puts("path_and_hue: ok");
    }
    return 0;
}
