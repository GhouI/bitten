/* NSColor: its components, the fixed colours, and drawing with it. */
#import <objc/message.h>
#import <objc/runtime.h>
#import "AppKitDrawingPrivate.h"

/* ---- NSColor -------------------------------------------------------------------------- */

@implementation NSColor {
    CGFloat _r, _g, _b, _a;
}
@dynamic CGColor, patternImage; /* below */
@dynamic colorSpace, numberOfComponents, whiteComponent; /* AppKitColorSpace.m */
+ (NSColor *)colorWithSRGBRed:(CGFloat)r green:(CGFloat)g blue:(CGFloat)b alpha:(CGFloat)a {
    NSColor *c = [[self alloc] init];
    c->_r = r; c->_g = g; c->_b = b;
    c->_a = MAX(0, MIN(a, 1)); /* VLC asks for 100 */
    return c;
}
+ (NSColor *)colorWithRed:(CGFloat)r green:(CGFloat)g blue:(CGFloat)b alpha:(CGFloat)a {
    return [self colorWithSRGBRed:r green:g blue:b alpha:a];
}
+ (NSColor *)colorWithCalibratedRed:(CGFloat)r green:(CGFloat)g blue:(CGFloat)b alpha:(CGFloat)a {
    return [self colorWithSRGBRed:r green:g blue:b alpha:a];
}
+ (NSColor *)colorWithWhite:(CGFloat)w alpha:(CGFloat)a { return [self colorWithSRGBRed:w green:w blue:w alpha:a]; }
- (id)copyWithZone:(NSZone *)zone { return self; }
- (CGFloat)redComponent { return _r; }
- (CGFloat)greenComponent { return _g; }
- (CGFloat)blueComponent { return _b; }
- (CGFloat)alphaComponent { return _a; }
- (NSColor *)colorWithAlphaComponent:(CGFloat)a { return [NSColor colorWithSRGBRed:_r green:_g blue:_b alpha:a]; }
/* By value, as AppKit's: programs key caches by a colour's description
 * (an address in it would make every colour object a new key). */
- (NSString *)description {
    return [NSString stringWithFormat:@"sRGB IEC61966-2.1 colorspace %g %g %g %g", _r, _g, _b, _a];
}
- (BOOL)isEqual:(id)other {
    if (other == self) return YES;
    if (![other isKindOfClass:[NSColor class]] || [other class] != [self class]) return NO;
    NSColor *o = other;
    return o->_r == _r && o->_g == _g && o->_b == _b && o->_a == _a;
}
- (NSUInteger)hash {
    return (NSUInteger)(_r * 255) * 16777619u ^ (NSUInteger)(_g * 255) * 65599u ^ (NSUInteger)(_b * 255) * 257u ^
           (NSUInteger)(_a * 255);
}
/* The fixed named colours (the system colours that change with the
 * appearance are in AppKitDynamicColor.m). */
/* One object each, as on macOS: programs keep them without retaining them. */
#define FIXED_COLOR(name, value)       \
    +(NSColor *)name {                 \
        static NSColor *color;         \
        static dispatch_once_t once;   \
        dispatch_once(&once, ^{        \
            color = value;             \
        });                            \
        return color;                  \
    }
FIXED_COLOR(blackColor, [NSColor colorWithWhite:0 alpha:1])
FIXED_COLOR(whiteColor, [NSColor colorWithWhite:1 alpha:1])
FIXED_COLOR(clearColor, [NSColor colorWithWhite:0 alpha:0])
FIXED_COLOR(grayColor, [NSColor colorWithWhite:0.5 alpha:1])
FIXED_COLOR(lightGrayColor, [NSColor colorWithWhite:2.0 / 3.0 alpha:1])
FIXED_COLOR(darkGrayColor, [NSColor colorWithWhite:1.0 / 3.0 alpha:1])
FIXED_COLOR(redColor, [NSColor colorWithSRGBRed:1 green:0 blue:0 alpha:1])
FIXED_COLOR(greenColor, [NSColor colorWithSRGBRed:0 green:1 blue:0 alpha:1])
FIXED_COLOR(blueColor, [NSColor colorWithSRGBRed:0 green:0 blue:1 alpha:1])
FIXED_COLOR(cyanColor, [NSColor colorWithSRGBRed:0 green:1 blue:1 alpha:1])
FIXED_COLOR(magentaColor, [NSColor colorWithSRGBRed:1 green:0 blue:1 alpha:1])
FIXED_COLOR(yellowColor, [NSColor colorWithSRGBRed:1 green:1 blue:0 alpha:1])
FIXED_COLOR(orangeColor, [NSColor colorWithSRGBRed:1 green:0.5 blue:0 alpha:1])
FIXED_COLOR(purpleColor, [NSColor colorWithSRGBRed:0.5 green:0 blue:0.5 alpha:1])
FIXED_COLOR(brownColor, [NSColor colorWithSRGBRed:0.6 green:0.4 blue:0.2 alpha:1])
FIXED_COLOR(controlAccentColor, [NSColor colorWithSRGBRed:0 green:0.48 blue:1 alpha:1])
+ (NSColor *)selectedContentBackgroundColor { return [self controlAccentColor]; }
@end

/* ---- drawing with a colour ---- */

@implementation NSColor (BittenDrawing)
- (void)set {
    [self setFill];
    [self setStroke];
}
- (NSImage *)patternImage { return nil; }
- (void)setFill {
    CGContextRef c = current_cg();
    if (c && self.patternImage) CGContextSetFillColorWithColor(c, self.CGColor);
    else if (c) CGContextSetRGBFillColor(c, self.redComponent, self.greenComponent, self.blueComponent, self.alphaComponent);
}
- (void)setStroke {
    CGContextRef c = current_cg();
    if (c && self.patternImage) CGContextSetStrokeColorWithColor(c, self.CGColor);
    else if (c) CGContextSetRGBStrokeColor(c, self.redComponent, self.greenComponent, self.blueComponent, self.alphaComponent);
}
/* Made once per colour and kept with it (colours are immutable). */
- (CGColorRef)CGColor {
    static const char key;
    id cached = objc_getAssociatedObject(self, &key);
    if (cached) return (__bridge CGColorRef)cached;
    CGColorRef c = CGColorCreateSRGB(self.redComponent, self.greenComponent, self.blueComponent, self.alphaComponent);
    objc_setAssociatedObject(self, &key, (__bridge_transfer id)c, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return c;
}
+ (NSColor *)colorWithCGColor:(CGColorRef)cg {
    const CGFloat *c = CGColorGetComponents(cg);
    size_t n = CGColorGetNumberOfComponents(cg);
    if (n >= 4) return [NSColor colorWithSRGBRed:c[0] green:c[1] blue:c[2] alpha:c[3]];
    if (n == 2) return [NSColor colorWithWhite:c[0] alpha:c[1]];
    return [NSColor blackColor];
}
/* From a CoreImage colour (its components, read through the runtime:
 * AppKit doesn't link CoreImage). */
+ (NSColor *)colorWithCIColor:(id)ci {
    CGFloat (*get)(id, SEL) = (CGFloat (*)(id, SEL))objc_msgSend;
    if (![ci respondsToSelector:@selector(red)]) return [NSColor blackColor];
    return [NSColor colorWithSRGBRed:get(ci, sel_registerName("red")) green:get(ci, sel_registerName("green"))
                                blue:get(ci, sel_registerName("blue")) alpha:get(ci, sel_registerName("alpha"))];
}
@end
