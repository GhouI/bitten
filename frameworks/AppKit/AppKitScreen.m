/* NSScreen: one screen, as large as BITTEN_SCREEN says. */
#import <AppKit/AppKit.h>
#include <stdlib.h>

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
@end
