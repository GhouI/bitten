// AppKit's older calls as wxWidgets programs make them: colours by role and
// colour space name, images composited to a point, a graphics context put
// back after another, search field buttons and level indicators.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

@interface NSColor (Classic)
+ (void)setIgnoresAlpha:(BOOL)flag;
+ (BOOL)ignoresAlpha;
+ (NSColor *)controlShadowColor;
- (NSColor *)colorUsingColorSpaceName:(NSString *)name;
@end
@interface NSImage (Classic)
- (void)compositeToPoint:(NSPoint)p operation:(NSCompositingOperation)op;
@end
@interface NSSearchFieldCell (Classic)
- (id)searchButtonCell;
- (void)setSearchButtonCell:(id)cell;
- (void)resetSearchButtonCell;
@end
@interface NSLevelIndicatorCell : NSActionCell
- (instancetype)initWithLevelIndicatorStyle:(NSUInteger)style;
@property double maxValue, warningValue, criticalValue;
@end

static CGContextRef bitmap(void) {
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, 32, 16, 8, 128, rgb, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb);
    return c;
}
static const unsigned char *pixel(CGContextRef c, int x, int y) { return (unsigned char *)CGBitmapContextGetData(c) + y * 128 + x * 4; }

int main(void) {
    [NSColor setIgnoresAlpha:NO];
    CHECK(![NSColor ignoresAlpha] && [NSColor controlShadowColor]);
    NSColor *red = [NSColor colorWithSRGBRed:1 green:0 blue:0 alpha:1];
    CHECK([red colorUsingColorSpaceName:@"NSCalibratedRGBColorSpace"].redComponent == 1);
    CHECK([red colorUsingColorSpaceName:@"NSDeviceWhiteColorSpace"].numberOfComponents == 2);
    CHECK(![red colorUsingColorSpaceName:@"NSPatternColorSpace"]);

    CGContextRef first = bitmap(), second = bitmap();
    @autoreleasepool {
        [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:first flipped:NO]];
    }
    for (int i = 0; i < 100; i++) @autoreleasepool {
        NSGraphicsContext *before = [NSGraphicsContext currentContext];
        [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:second flipped:NO]];
        [NSGraphicsContext setCurrentContext:before];
    }
    CHECK([NSGraphicsContext currentContext].CGContext == first);

    NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(4, 4)];
    [image lockFocus];
    [red setFill];
    NSRectFill(NSMakeRect(0, 0, 4, 4));
    [image unlockFocus];
    [image compositeToPoint:NSMakePoint(8, 0) operation:NSCompositingOperationSourceOver];
    CHECK(pixel(first, 10, 14)[0] > 250 && pixel(first, 10, 14)[3] == 255 && pixel(first, 2, 14)[3] == 0);

    NSSearchFieldCell *search = [[NSSearchFieldCell alloc] initTextCell:@""];
    CHECK([search searchButtonCell]);
    [search setSearchButtonCell:nil];
    CHECK(![search searchButtonCell]);
    [search resetSearchButtonCell];
    CHECK([search searchButtonCell]);

    NSLevelIndicatorCell *level = [[NSLevelIndicatorCell alloc] initWithLevelIndicatorStyle:1];
    level.maxValue = 10;
    level.criticalValue = 9;
    level.doubleValue = 5;
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:second flipped:NO]];
    [level drawWithFrame:NSMakeRect(0, 0, 32, 16) inView:nil];
    const unsigned char *full = pixel(second, 6, 8), *empty = pixel(second, 26, 8);
    CHECK(full[3] > 200 && full[1] > full[0] && empty[3] < 100);
    level.doubleValue = 10;
    [level drawWithFrame:NSMakeRect(0, 0, 32, 16) inView:nil];
    CHECK(pixel(second, 26, 8)[0] > pixel(second, 26, 8)[1]);

    puts("classic: ok");
    return 0;
}
