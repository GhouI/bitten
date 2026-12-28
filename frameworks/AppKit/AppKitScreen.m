/* NSScreen: one screen, as large as BITTEN_SCREEN says. */
#import <AppKit/AppKit.h>
#include <stdlib.h>
#include <math.h>
#import "AppKitInternal.h"

NSString *const NSDeviceResolution = @"NSDeviceResolution";
/* A window depth: bits per sample, bits per pixel in the low byte's place,
 * and the colour model above them. 0x208 is 24-bit RGB. */
enum { BNDepth24RGB = 0x208 };
typedef int BNWindowDepth;

@implementation NSScreen
/* One screen; its size comes from BITTEN_SCREEN=WxH (default 1440x900). */
+ (NSScreen *)mainScreen {
    static NSScreen *main;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        main = [[NSScreen alloc] init];
    });
    return main;
}
+ (NSArray *)screens { return @[ [self mainScreen] ]; }
- (NSRect)frame {
    double w = 1440, h = 900;
    const char *env = getenv("BITTEN_SCREEN");
    if (env) {
        char *x;
        double ew = strtod(env, &x);
        if (*x == 'x') {
            double eh = strtod(x + 1, NULL);
            if (ew > 0 && eh > 0) { w = ew; h = eh; }
        }
    }
    return NSMakeRect(0, 0, w, h);
}
- (NSRect)visibleFrame {
    NSRect f = self.frame;
    f.size.height -= 25; /* menu bar */
    return f;
}
- (CGFloat)backingScaleFactor { return 1; }
- (NSString *)localizedName { return @"Bitten Display"; }
- (NSDictionary *)deviceDescription {
    return @{
        @"NSScreenNumber": @1,
        @"NSDeviceSize": [NSValue valueWithSize:self.frame.size],
        @"NSDeviceResolution": [NSValue valueWithSize:NSMakeSize(72, 72)],
        @"NSDeviceBitsPerSample": @8,
        @"NSDeviceColorSpaceName": @"NSCalibratedRGBColorSpace",
        @"NSDeviceIsScreen": @"YES",
    };
}
+ (NSScreen *)deepestScreen { return [self mainScreen]; }
- (CGFloat)userSpaceScaleFactor { return 1; }
+ (BOOL)screensHaveSeparateSpaces { return YES; }
- (int)depth { return BNDepth24RGB; }
- (const int *)supportedWindowDepths {
    static const int depths[] = {BNDepth24RGB, 0};
    return depths;
}
- (NSColorSpace *)colorSpace { return [NSColorSpace sRGBColorSpace]; }
- (BOOL)canRepresentDisplayGamut:(NSInteger)gamut { return gamut == 1; }
- (NSRect)convertRectToBacking:(NSRect)r {
    CGFloat s = self.backingScaleFactor;
    return NSMakeRect(r.origin.x * s, r.origin.y * s, r.size.width * s, r.size.height * s);
}
- (NSRect)convertRectFromBacking:(NSRect)r {
    CGFloat s = 1 / self.backingScaleFactor;
    return NSMakeRect(r.origin.x * s, r.origin.y * s, r.size.width * s, r.size.height * s);
}
- (NSEdgeInsets)safeAreaInsets { return NSEdgeInsetsMake(0, 0, 0, 0); }
- (NSRect)auxiliaryTopLeftArea { return NSZeroRect; }
- (NSRect)auxiliaryTopRightArea { return NSZeroRect; }
- (NSRect)backingAlignedRect:(NSRect)r options:(NSUInteger)options { return bn_pixel_aligned(r, self.backingScaleFactor); }
@end

NSRect bn_pixel_aligned(NSRect r, CGFloat scale) {
    CGFloat x = round(NSMinX(r) * scale) / scale, y = round(NSMinY(r) * scale) / scale;
    return NSMakeRect(x, y, round(NSMaxX(r) * scale) / scale - x, round(NSMaxY(r) * scale) / scale - y);
}

NSInteger NSBitsPerSampleFromDepth(BNWindowDepth depth) { return depth & 0xff; }

NSInteger NSBitsPerPixelFromDepth(BNWindowDepth depth) {
    NSInteger bits = depth & 0xff;
    switch (depth >> 8) {
    case 1: return bits;           /* grey */
    case 2: return bits * 3;       /* RGB */
    }
    return bits * 4;
}

BOOL NSPlanarFromDepth(BNWindowDepth depth) { return NO; }

NSString *NSColorSpaceFromDepth(BNWindowDepth depth) {
    return depth >> 8 == 1 ? @"NSCalibratedWhiteColorSpace" : @"NSCalibratedRGBColorSpace";
}

BNWindowDepth NSBestDepth(NSString *space, NSInteger bps, NSInteger bpp, BOOL planar, BOOL *exact) {
    if (exact) *exact = bps == 8 && bpp == 24;
    return BNDepth24RGB;
}
