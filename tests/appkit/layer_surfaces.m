// Frames shown as a browser shows them: surfaces set as the contents of a
// layer within a flipped layer, itself in a view's own layer.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

typedef void *IOSurfaceRef;
IOSurfaceRef IOSurfaceCreate(CFDictionaryRef);
void *IOSurfaceGetBaseAddress(IOSurfaceRef);
size_t IOSurfaceGetBytesPerRow(IOSurfaceRef);
int IOSurfaceLock(IOSurfaceRef, unsigned, unsigned *), IOSurfaceUnlock(IOSurfaceRef, unsigned, unsigned *);
Boolean IOSurfaceIsInUse(IOSurfaceRef);

@interface NSWindow (BittenBacking)
- (CGContextRef)_bn_backingContext;
@end

static unsigned pixel(CGContextRef c, int x, int y) {
    const uint32_t *row = (const uint32_t *)((const char *)CGBitmapContextGetData(c) +
                                             (CGBitmapContextGetHeight(c) - 1 - (size_t)y) * CGBitmapContextGetBytesPerRow(c));
    return row[x] & 0xFFFFFF;
}
/* `top` above, `bottom` below */
static IOSurfaceRef frame(size_t w, size_t h, uint32_t top, uint32_t bottom) {
    IOSurfaceRef s = IOSurfaceCreate((__bridge CFDictionaryRef)@{@"IOSurfaceWidth" : @(w), @"IOSurfaceHeight" : @(h),
                                                                @"IOSurfaceBytesPerElement" : @4, @"IOSurfacePixelFormat" : @((unsigned)'BGRA')});
    IOSurfaceLock(s, 0, NULL);
    for (size_t y = 0; y < h; y++)
        for (size_t x = 0; x < w; x++)
            ((uint32_t *)((char *)IOSurfaceGetBaseAddress(s) + y * IOSurfaceGetBytesPerRow(s)))[x] =
                0xFF000000 | (y < h / 2 ? top : bottom);
    IOSurfaceUnlock(s, 0, NULL);
    return s;
}
static void turn(void) { [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]]; }

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 100, 80)
                                                  styleMask:NSWindowStyleMaskBorderless
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
        NSView *v = [[NSView alloc] initWithFrame:NSMakeRect(10, 20, 40, 40)];
        CHECK(dlopen("/System/Library/Frameworks/QuartzCore.framework/QuartzCore", RTLD_NOW));
        Class layer = NSClassFromString(@"CALayer");
        CALayer *root = [layer new], *flipped = [layer new], *content = [layer new];
        root.bounds = CGRectMake(0, 0, 10, 10);
        flipped.anchorPoint = content.anchorPoint = CGPointZero;
        flipped.geometryFlipped = YES;
        flipped.autoresizingMask = kCALayerWidthSizable | kCALayerHeightSizable;
        flipped.frame = root.bounds;
        [root addSublayer:flipped];
        [flipped addSublayer:content];
        v.layer = root;
        v.wantsLayer = YES;
        [w.contentView addSubview:v];
        CHECK(CGRectEqualToRect(flipped.bounds, CGRectMake(0, 0, 40, 40))); /* grew with the view's layer */

        IOSurfaceRef a = frame(40, 30, 0xFF0000, 0x00FF00), b = frame(40, 30, 0x0000FF, 0x00FF00);
        CHECK(!IOSurfaceIsInUse(a));
        content.bounds = CGRectMake(0, 0, 40, 30);
        content.contents = (__bridge id)a;
        CHECK(IOSurfaceIsInUse(a) && !IOSurfaceIsInUse(b));
        [w makeKeyAndOrderFront:nil];
        turn();
        /* the 30 rows hang from the view's top, at y = 60 */
        CGContextRef c = [w _bn_backingContext];
        CHECK(pixel(c, 20, 55) == 0xFF0000 && pixel(c, 20, 35) == 0x00FF00);
        CHECK(pixel(c, 20, 25) != 0xFF0000 && pixel(c, 20, 25) != 0x00FF00);

        content.contents = (__bridge id)b; /* the next frame */
        CHECK(!IOSurfaceIsInUse(a) && IOSurfaceIsInUse(b));
        turn();
        c = [w _bn_backingContext];
        CHECK(pixel(c, 20, 55) == 0x0000FF);
        content.position = CGPointMake(0, 10); /* down */
        turn();
        c = [w _bn_backingContext];
        CHECK(pixel(c, 20, 55) != 0x0000FF && pixel(c, 20, 45) == 0x0000FF && pixel(c, 20, 25) == 0x00FF00);
        CHECK(CGPointEqualToPoint([content convertPoint:CGPointZero toLayer:root], CGPointMake(0, 30)));

        content.contents = nil;
        CHECK(!IOSurfaceIsInUse(b));
        CFRelease(a);
        CFRelease(b);
        printf("ok\n");
    }
    return 0;
}
