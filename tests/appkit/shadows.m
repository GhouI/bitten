// Shadows are painted under what casts them, for paths, images, text and
// transparency layers, and by layers and views that have one.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

static CGContextRef canvas(void) {
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, 100, 100, 8, 400, rgb, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb);
    CGContextSetRGBFillColor(c, 1, 0, 0, 1);
    return c;
}
static int at(CGContextRef c, int x, int y, int part) {
    size_t h = CGBitmapContextGetHeight(c);
    return ((const unsigned char *)CGBitmapContextGetData(c))[(h - 1 - y) * CGBitmapContextGetBytesPerRow(c) + x * 4 + part];
}
#define ALPHA(c, x, y) at(c, x, y, 3)
static void shadow(CGContextRef c, CGFloat dx, CGFloat dy, CGFloat blur) {
    CGColorRef black = CGColorCreateSRGB(0, 0, 0, 1);
    CGContextSetShadowWithColor(c, CGSizeMake(dx, dy), blur, black);
    CGColorRelease(black);
}

static void paths(void) {
    CGContextRef c = canvas();
    shadow(c, 10, -10, 0);
    CGContextFillRect(c, CGRectMake(20, 40, 20, 20));
    CHECK(at(c, 30, 50, 0) == 255 && ALPHA(c, 30, 50) == 255); /* the shape, over its shadow */
    CHECK(ALPHA(c, 45, 35) == 255 && at(c, 45, 35, 0) == 0);    /* right of it and below */
    CHECK(ALPHA(c, 15, 65) == 0 && ALPHA(c, 52, 35) == 0);
    CGContextRelease(c);

    /* the offset does not follow the transformation */
    c = canvas();
    shadow(c, 0, -10, 0);
    CGContextTranslateCTM(c, 0, 100);
    CGContextScaleCTM(c, 1, -1);
    CGContextFillRect(c, CGRectMake(20, 40, 20, 20));
    CHECK(ALPHA(c, 30, 35) == 255 && ALPHA(c, 30, 65) == 0);
    CGContextRelease(c);

    /* blurred: weaker away from the edge, gone well outside the radius */
    c = canvas();
    shadow(c, 0, 0, 10);
    CGContextFillRect(c, CGRectMake(30, 30, 40, 40));
    int near = ALPHA(c, 28, 50), far = ALPHA(c, 22, 50);
    CHECK(near > far && far > 0 && near < 200 && ALPHA(c, 5, 50) == 0);
    CGContextRelease(c);

    /* what is outside the clip still casts its shadow into it */
    c = canvas();
    CGContextClipToRect(c, CGRectMake(50, 0, 50, 100));
    shadow(c, 30, 0, 0);
    CGContextFillRect(c, CGRectMake(20, 40, 20, 20));
    CHECK(ALPHA(c, 60, 50) == 255 && ALPHA(c, 30, 50) == 0);
    CGContextRelease(c);

    /* with no colour there is none, and a saved state has its own */
    c = canvas();
    CGContextSaveGState(c);
    shadow(c, 30, 0, 0);
    CGContextRestoreGState(c);
    CGContextFillRect(c, CGRectMake(10, 10, 10, 10));
    CGContextSetShadow(c, CGSizeMake(30, 0), 0);
    CGContextFillRect(c, CGRectMake(10, 30, 10, 10));
    CGContextSetShadowWithColor(c, CGSizeMake(30, 0), 0, NULL);
    CGContextFillRect(c, CGRectMake(10, 50, 10, 10));
    CHECK(ALPHA(c, 45, 15) == 0 && ALPHA(c, 45, 55) == 0);
    CHECK(ALPHA(c, 45, 35) > 80 && ALPHA(c, 45, 35) < 90); /* a third black */
    CGContextRelease(c);
}

/* Red text above and its black shadow 50 below, the same number of pixels. */
static void check_text(CGContextRef c) {
    int red = 0, black = 0;
    for (int y = 0; y < 100; y++)
        for (int x = 0; x < 100; x++) {
            if (ALPHA(c, x, y) < 200) continue;
            if (at(c, x, y, 0) > 200 && y > 50) red++;
            if (at(c, x, y, 0) < 50 && y < 50) black++;
        }
    CHECK(red > 50 && abs(red - black) <= 2);
}
static void pictures_and_text(void) {
    CGContextRef c = canvas(), small = canvas();
    CGContextFillRect(small, CGRectMake(0, 0, 100, 100));
    CGImageRef image = CGBitmapContextCreateImage(small);
    shadow(c, 30, 0, 0);
    CGContextDrawImage(c, CGRectMake(10, 10, 20, 20), image);
    CHECK(ALPHA(c, 50, 20) == 255 && at(c, 50, 20, 0) == 0 && at(c, 20, 20, 0) == 255);
    CGContextRelease(c);

    /* two overlapping shapes in one layer cast one shadow, on neither */
    c = canvas();
    shadow(c, 10, 0, 0);
    CGContextBeginTransparencyLayer(c, NULL);
    CGContextFillRect(c, CGRectMake(20, 20, 20, 20));
    CGContextFillRect(c, CGRectMake(40, 20, 20, 20));
    CGContextEndTransparencyLayer(c);
    CHECK(at(c, 45, 30, 0) == 255 && ALPHA(c, 65, 30) == 255 && at(c, 65, 30, 0) == 0);
    CGContextRelease(c);

    c = canvas();
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:c flipped:NO]];
    NSShadow *s = [NSShadow new];
    s.shadowOffset = NSMakeSize(0, -50);
    s.shadowColor = [NSColor blackColor];
    [s set];
    [@"MMM" drawAtPoint:NSMakePoint(10, 60) withAttributes:@{NSFontAttributeName : [NSFont systemFontOfSize:20],
                                                             NSForegroundColorAttributeName : [NSColor redColor]}];
    [NSGraphicsContext restoreGraphicsState];
    check_text(c);
    CGContextRelease(c);

    /* or as an attribute of the text */
    c = canvas();
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:c flipped:NO]];
    [@"MMM" drawAtPoint:NSMakePoint(10, 60) withAttributes:@{NSFontAttributeName : [NSFont systemFontOfSize:20],
                                                             NSForegroundColorAttributeName : [NSColor redColor],
                                                             NSShadowAttributeName : s}];
    [NSGraphicsContext restoreGraphicsState];
    check_text(c);
    CGContextRelease(c);
    CGContextRelease(small);
    CGImageRelease(image);
}

static void layers(void) {
    CGColorRef red = CGColorCreateSRGB(1, 0, 0, 1), black = CGColorCreateSRGB(0, 0, 0, 1);
    CALayer *l = [NSClassFromString(@"CALayer") layer];
    l.frame = CGRectMake(0, 0, 20, 20);
    l.backgroundColor = red;
    CGContextRef c = canvas();
    CGContextTranslateCTM(c, 30, 30);
    [l renderInContext:c];
    CHECK(ALPHA(c, 40, 25) == 0); /* none unless it has an opacity */
    CGContextRelease(c);
    l.shadowOpacity = 0.5;
    l.shadowColor = black;
    l.shadowRadius = 0;
    l.shadowOffset = CGSizeMake(0, -10);
    c = canvas();
    CGContextTranslateCTM(c, 30, 30);
    [l renderInContext:c];
    CHECK(abs(ALPHA(c, 40, 25) - 128) < 3 && at(c, 40, 40, 0) == 255);
    CGContextRelease(c);
    /* a path stands for the layer's shape, and is not drawn itself */
    CGPathRef path = CGPathCreateWithRect(CGRectMake(40, 0, 10, 10), NULL);
    l.shadowPath = path;
    c = canvas();
    CGContextTranslateCTM(c, 30, 30);
    [l renderInContext:c];
    CHECK(ALPHA(c, 40, 25) == 0 && ALPHA(c, 75, 35) == 0 && abs(ALPHA(c, 75, 25) - 128) < 3);
    CGContextRelease(c);
    l.shadowPath = NULL;
    l.masksToBounds = YES;
    c = canvas();
    CGContextTranslateCTM(c, 30, 30);
    [l renderInContext:c];
    CHECK(ALPHA(c, 40, 25) == 0 && at(c, 40, 40, 0) == 255);
    CGContextRelease(c);
    CGPathRelease(path);
    CGColorRelease(red);
    CGColorRelease(black);
}

static void views(void) {
    setenv("BITTEN_DISPLAY_PORT", "0", 1);
    [NSApplication sharedApplication];
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 200) styleMask:NSWindowStyleMaskBorderless
                                                backing:NSBackingStoreBuffered defer:NO];
    w.backgroundColor = [NSColor whiteColor];
    NSView *v = [[NSView alloc] initWithFrame:NSMakeRect(60, 60, 40, 40)];
    v.wantsLayer = YES;
    CGColorRef red = CGColorCreateSRGB(1, 0, 0, 1);
    v.layer.backgroundColor = red;
    CHECK(v.shadow == nil);
    NSShadow *s = [NSShadow new];
    s.shadowOffset = NSMakeSize(0, -20);
    s.shadowBlurRadius = 0;
    s.shadowColor = [NSColor blackColor];
    v.shadow = s;
    CHECK(v.layer.shadowOpacity == 1 && v.layer.shadowOffset.height == -20 && v.layer.shadowRadius == 0);
    CHECK(v.shadow.shadowOffset.height == -20);
    [w.contentView addSubview:v];
    [w orderFront:nil];
    CGContextRef c = [w _bn_backingContext];
    CHECK(at(c, 80, 80, 2) == 255 && at(c, 80, 80, 1) == 0 && at(c, 80, 50, 2) == 0 && at(c, 80, 30, 2) == 255);
    v.shadow = nil;
    [w display];
    CHECK(v.layer.shadowOpacity == 0 && v.shadow == nil && at(c, 80, 50, 2) == 255);
    CGColorRelease(red);
    [w close];
}

int main(void) {
    @autoreleasepool {
        CHECK(dlopen("/System/Library/Frameworks/QuartzCore.framework/Versions/A/QuartzCore", RTLD_NOW) != NULL);
        paths();
        pictures_and_text();
        layers();
        views();
        printf("shadows: ok\n");
    }
    return 0;
}
