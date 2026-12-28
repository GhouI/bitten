/* The older AppKit calls SWT is written against. */
#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#include <stdio.h>
#include <string.h>

@interface NSScreen (Classic)
- (NSDictionary *)deviceDescription;
@end
@interface NSColor (Classic)
+ (NSColor *)colorWithPatternImage:(NSImage *)image;
- (NSColor *)colorUsingColorSpaceName:(NSString *)name;
@end
@interface NSBezierPath (Classic)
- (NSInteger)elementCount;
- (NSUInteger)elementAtIndex:(NSInteger)index associatedPoints:(NSPoint *)points;
@end
@interface NSControl (Classic)
+ (Class)cellClass;
+ (void)setCellClass:(Class)c;
- (id)cell;
@end
@interface NSBitmapImageRep (Classic)
- (instancetype)initWithBitmapDataPlanes:(unsigned char **)planes pixelsWide:(NSInteger)w pixelsHigh:(NSInteger)h
                           bitsPerSample:(NSInteger)bps samplesPerPixel:(NSInteger)spp hasAlpha:(BOOL)alpha
                                isPlanar:(BOOL)planar colorSpaceName:(NSString *)space bitmapFormat:(NSUInteger)format
                             bytesPerRow:(NSInteger)row bitsPerPixel:(NSInteger)bits;
- (NSUInteger)bitmapFormat;
@end
@interface NSGraphicsContext (Classic)
+ (NSGraphicsContext *)graphicsContextWithGraphicsPort:(void *)port flipped:(BOOL)flipped;
@end
@interface NSBezierPath (ClassicGlyphs)
- (void)appendBezierPathWithGlyphs:(const unsigned *)glyphs count:(NSInteger)n inFont:(NSFont *)font;
@end
@interface NSWindow (Classic)
- (void)setDefaultButtonCell:(id)cell;
@end
@interface NSCalendarDate : NSDate
+ (NSCalendarDate *)dateWithYear:(NSInteger)y month:(NSUInteger)mo day:(NSUInteger)d hour:(NSUInteger)h
                          minute:(NSUInteger)mi second:(NSUInteger)s timeZone:(NSTimeZone *)zone;
- (NSInteger)yearOfCommonEra;
- (NSInteger)monthOfYear;
- (NSInteger)dayOfMonth;
@end
extern NSString *const NSDeviceResolution, *const NSAccessibilityRowsAttribute, *const NSURLPboardType;

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d %s\n", __FILE__, __LINE__, #c); return 1; } } while (0)

@interface OwnCell : NSTextFieldCell
@end
@implementation OwnCell
@end
@interface OwnField : NSTextField
@end
@implementation OwnField
@end

static NSBitmapImageRep *rep(NSInteger spp, BOOL alpha, NSUInteger format, unsigned char *bytes) {
    return [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:bytes ? &bytes : NULL pixelsWide:1 pixelsHigh:1
        bitsPerSample:8 samplesPerPixel:spp hasAlpha:alpha isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace
        bitmapFormat:format bytesPerRow:4 bitsPerPixel:32];
}
static BOOL close_to(CGFloat a, CGFloat b) { return a - b < 0.02 && b - a < 0.02; }

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        CHECK([NSScreen mainScreen].deviceDescription[NSDeviceResolution] != nil);
        CHECK([NSAccessibilityRowsAttribute isEqual:@"AXRows"] && [NSURLPboardType isEqual:@"Apple URL pasteboard type"]);

        /* a program derives its cell from the class's own one, then sets it */
        CHECK([NSTextField cellClass] == [NSTextFieldCell class] && [NSButton cellClass] == [NSButtonCell class]);
        [OwnField setCellClass:[OwnCell class]];
        CHECK([OwnField cellClass] == [OwnCell class] && [NSTextField cellClass] == [NSTextFieldCell class]);
        CHECK([[[OwnField alloc] initWithFrame:NSMakeRect(0, 0, 9, 9)].cell isKindOfClass:[OwnCell class]]);

        /* alpha first and not multiplied into the colours */
        unsigned char argb[4] = {128, 200, 100, 0};
        NSColor *c = [rep(4, YES, 3, argb) colorAtX:0 y:0];
        CHECK(close_to(c.redComponent, 200 / 255.0) && close_to(c.greenComponent, 100 / 255.0) && close_to(c.alphaComponent, 0.5));
        CHECK(rep(4, YES, 3, NULL).bitmapFormat == 3 && rep(4, YES, 4, NULL) == nil);
        NSBitmapImageRep *skip = rep(3, NO, 1, NULL);
        NSGraphicsContext *g = [NSGraphicsContext graphicsContextWithBitmapImageRep:skip];
        CHECK(g && [NSGraphicsContext graphicsContextWithGraphicsPort:g.graphicsPort flipped:YES].isFlipped);
        CGContextSetRGBFillColor(g.CGContext, 1, 0, 0, 1);
        CGContextFillRect(g.CGContext, CGRectMake(0, 0, 1, 1));
        CHECK(skip.bitmapData[1] == 255 && skip.bitmapData[2] == 0 && skip.bitmapData[3] == 0);

        NSBezierPath *path = [NSBezierPath bezierPath];
        [path moveToPoint:NSMakePoint(1, 2)];
        [path lineToPoint:NSMakePoint(3, 4)];
        NSPoint at[3];
        CHECK(path.elementCount == 2 && [path elementAtIndex:1 associatedPoints:at] == 1 && at[0].x == 3 && at[0].y == 4);

        NSImage *tile = [[NSImage alloc] initWithSize:NSMakeSize(1, 1)];
        [tile addRepresentation:skip];
        NSColor *tiled = [NSColor colorWithPatternImage:tile];
        NSBitmapImageRep *canvas = rep(3, NO, 0, NULL);
        NSGraphicsContext *on = [NSGraphicsContext graphicsContextWithBitmapImageRep:canvas];
        [NSGraphicsContext setCurrentContext:on];
        [[NSColor greenColor] set];
        [NSGraphicsContext saveGraphicsState];
        [tiled set];
        NSRectFill(NSMakeRect(0, 0, 1, 1));
        CHECK(canvas.bitmapData[0] == 255 && canvas.bitmapData[1] == 0);
        [NSGraphicsContext restoreGraphicsState];
        NSRectFill(NSMakeRect(0, 0, 1, 1));
        CHECK(canvas.bitmapData[0] == 0 && canvas.bitmapData[1] == 255);

        NSFont *font = [NSFont systemFontOfSize:20];
        unichar h = 'H';
        CGGlyph glyph = 0;
        CTFontGetGlyphsForCharacters((__bridge CTFontRef)font, &h, &glyph, 1);
        unsigned ii[2] = {glyph, glyph};
        NSBezierPath *two = [NSBezierPath bezierPath], *one = [NSBezierPath bezierPath];
        [one appendBezierPathWithGlyphs:ii count:1 inFont:font];
        [two appendBezierPathWithGlyphs:ii count:2 inFont:font];
        CHECK(ii[0] && two.bounds.size.width > 1.9 * one.bounds.size.width && close_to(two.bounds.size.height, one.bounds.size.height));

        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 50, 50) styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered defer:YES];
        NSButton *b = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, 50, 20)];
        [w setDefaultButtonCell:b.cell];
        CHECK([b.keyEquivalent isEqual:@"\r"]);
        [w setDefaultButtonCell:nil];
        CHECK([b.keyEquivalent isEqual:@""]);
        CHECK(close_to([[NSColor redColor] colorUsingColorSpaceName:NSDeviceRGBColorSpace].redComponent, 1));

        NSAttributedString *text = [[NSAttributedString alloc] initWithString:@"one\ntwo"];
        CHECK([[text valueForKey:@"paragraphs"] count] == 2);

        NSCalendarDate *d = [NSCalendarDate dateWithYear:2024 month:2 day:29 hour:1 minute:2 second:3
                                                timeZone:[NSTimeZone timeZoneWithName:@"UTC"]];
        CHECK(d.yearOfCommonEra == 2024 && d.monthOfYear == 2 && d.dayOfMonth == 29);

        /* activation is announced once the app has finished launching */
        __block BOOL early = NO, told = NO;
        [[NSNotificationCenter defaultCenter] addObserverForName:NSApplicationDidBecomeActiveNotification object:nil queue:nil
                                                      usingBlock:^(NSNotification *n) { told = YES; }];
        [NSApp finishLaunching];
        early = told;
        [[NSRunLoop mainRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:1]];
        CHECK(!early && told);
        puts("appkit classic calls ok");
    }
    return 0;
}
