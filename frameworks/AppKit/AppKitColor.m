/* NSColor: its components, the fixed colours, and drawing with it. */
#import <objc/message.h>
#import <objc/runtime.h>
#include <math.h>
#import "AppKitDrawingPrivate.h"

const CGFloat NSBlack = 0, NSDarkGray = 1.0 / 3, NSLightGray = 2.0 / 3, NSWhite = 1;

/* ---- NSColor -------------------------------------------------------------------------- */

/* Implemented in AppKitBezierPath.m and AppKitBox.m. */
@interface NSBezierPath (BittenSWTState)
@property NSUInteger windingRule;
+ (NSBezierPath *)_bn_bezierPathWithCGPath:(CGPathRef)path;
- (void)_bn_setCGPath:(CGPathRef)path;
@end
@interface NSBox (BittenSWTState)
@property (copy) NSString *title;
@property NSInteger titlePosition;
@property NSSize contentViewMargins;
- (CGFloat)_bn_titleHeight;
- (CGFloat)_bn_borderLine;
@end
/* A colour that paints with an image, tiled from the window's lower left
 * corner. Its components are the image's average,
 * for code that can only use a plain colour. */
static void draw_pattern_image(void *info, CGContextRef c) {
    NSImage *image = (__bridge NSImage *)info;
    NSGraphicsContext *before = [NSGraphicsContext currentContext];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:c flipped:NO]];
    [image drawInRect:NSMakeRect(0, 0, image.size.width, image.size.height)];
    [NSGraphicsContext setCurrentContext:before];
}
static void release_pattern_image(void *info) { CFRelease(info); }
@interface BNPatternColor : NSColor
@end
@implementation BNPatternColor {
    NSImage *_image;
    CGColorRef _cg;
    CGFloat _c[4];
}
- (instancetype)initWithPatternImage:(NSImage *)image {
    if (!(self = [super init])) return nil;
    _image = image;
    unsigned char pixel[4] = {0};
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(pixel, 1, 1, 8, 4, rgb, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb);
    if (c) {
        NSGraphicsContext *before = [NSGraphicsContext currentContext];
        [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:c flipped:NO]];
        [image drawInRect:NSMakeRect(0, 0, 1, 1)];
        [NSGraphicsContext setCurrentContext:before];
        CGContextRelease(c);
    }
    CGFloat a = pixel[3] / 255.0;
    for (int i = 0; i < 3; i++) _c[i] = a > 0 ? fmin(1, pixel[i] / 255.0 / a) : 0;
    _c[3] = a;
    return self;
}
- (CGFloat)redComponent { return _c[0]; }
- (CGFloat)greenComponent { return _c[1]; }
- (CGFloat)blueComponent { return _c[2]; }
- (CGFloat)alphaComponent { return _c[3]; }
- (NSImage *)patternImage { return _image; }
- (CGColorRef)CGColor {
    if (_cg) return _cg;
    NSSize s = _image.size;
    CGPatternCallbacks callbacks = {0, draw_pattern_image, release_pattern_image};
    CGPatternRef pattern = CGPatternCreate((__bridge_retained void *)_image, CGRectMake(0, 0, s.width, s.height),
                                           CGAffineTransformIdentity, s.width, s.height, 0, true, &callbacks);
    CGColorSpaceRef space = CGColorSpaceCreatePattern(NULL);
    CGFloat alpha = 1;
    if (pattern) _cg = CGColorCreateWithPattern(space, pattern, &alpha);
    CGColorSpaceRelease(space);
    CGPatternRelease(pattern);
    return _cg;
}
- (void)dealloc { CGColorRelease(_cg); }
- (NSString *)colorSpaceName { return @"NSPatternColorSpace"; }
- (NSColor *)colorWithAlphaComponent:(CGFloat)a { return self; }
- (NSString *)description { return [NSString stringWithFormat:@"NSPatternColorSpace %@", _image]; }
- (BOOL)isEqual:(id)other { return other == self || ([other isKindOfClass:[self class]] && ((BNPatternColor *)other)->_image == _image); }
- (NSUInteger)hash { return _image.hash; }
@end

@interface NSColor (BittenElsewhere)
- (NSInteger)type;
- (NSImage *)patternImage;
@end

@interface NSTextView (BittenElsewhere)
- (BOOL)isContinuousSpellCheckingEnabled;
- (void)setContinuousSpellCheckingEnabled:(BOOL)b;
- (BOOL)isGrammarCheckingEnabled;
- (void)setGrammarCheckingEnabled:(BOOL)b;
- (BOOL)smartInsertDeleteEnabled;
- (void)setSmartInsertDeleteEnabled:(BOOL)b;
- (BOOL)isAutomaticDashSubstitutionEnabled;
- (BOOL)isAutomaticQuoteSubstitutionEnabled;
- (BOOL)isAutomaticTextReplacementEnabled;
- (BOOL)isAutomaticSpellingCorrectionEnabled;
- (BOOL)isAutomaticLinkDetectionEnabled;
- (void)setBaseWritingDirection:(NSInteger)d;
@end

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
+ (NSColor *)textInsertionPointColor { return [self controlAccentColor]; }
+ (NSColor *)colorWithPatternImage:(NSImage *)image {
    return image ? [[BNPatternColor alloc] initWithPatternImage:image] : [NSColor clearColor];
}
static BOOL ignores_alpha = YES;
+ (BOOL)ignoresAlpha { return ignores_alpha; }
+ (void)setIgnoresAlpha:(BOOL)flag { ignores_alpha = flag; }
#define ROLE(name, other) +(NSColor *)name { return [self other]; }
ROLE(controlHighlightColor, highlightColor)
ROLE(controlLightHighlightColor, highlightColor)
ROLE(controlShadowColor, separatorColor)
ROLE(controlDarkShadowColor, separatorColor)
ROLE(secondarySelectedControlColor, unemphasizedSelectedContentBackgroundColor)
ROLE(selectedMenuItemColor, selectedContentBackgroundColor)
ROLE(alternateSelectedControlColor, selectedContentBackgroundColor)
ROLE(selectedKnobColor, selectedControlColor)
ROLE(scrollBarColor, controlBackgroundColor)
ROLE(knobColor, controlColor)
ROLE(headerColor, controlBackgroundColor)
ROLE(windowFrameColor, separatorColor)
- (NSColor *)colorUsingColorSpaceName:(NSString *)name device:(NSDictionary *)device { return [self colorUsingColorSpaceName:name]; }
- (NSColor *)colorUsingColorSpaceName:(NSString *)name {
    if ([name isEqualToString:@"NSNamedColorSpace"]) return self.type == 2 ? self : nil;
    if ([name isEqualToString:@"NSPatternColorSpace"]) return self.patternImage ? self : nil;
    if ([name rangeOfString:@"White"].location != NSNotFound) return [self colorUsingColorSpace:NSColorSpace.deviceGrayColorSpace];
    if ([name rangeOfString:@"RGB"].location != NSNotFound) return [self colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
    return name ? nil : self;
}
+ (NSColor *)colorWithDeviceCyan:(CGFloat)c magenta:(CGFloat)m yellow:(CGFloat)y black:(CGFloat)k alpha:(CGFloat)a {
    return [NSColor colorWithDeviceRed:(1 - c) * (1 - k) green:(1 - m) * (1 - k) blue:(1 - y) * (1 - k) alpha:a];
}
- (void)getCyan:(CGFloat *)c magenta:(CGFloat *)m yellow:(CGFloat *)y black:(CGFloat *)k alpha:(CGFloat *)a {
    CGFloat r = self.redComponent, g = self.greenComponent, b = self.blueComponent;
    CGFloat key = 1 - fmax(r, fmax(g, b)), rest = 1 - key;
    if (c) *c = rest > 0 ? (rest - r) / rest : 0;
    if (m) *m = rest > 0 ? (rest - g) / rest : 0;
    if (y) *y = rest > 0 ? (rest - b) / rest : 0;
    if (k) *k = key;
    if (a) *a = self.alphaComponent;
}
- (void)getWhite:(CGFloat *)white alpha:(CGFloat *)alpha {
    if (white) *white = self.whiteComponent;
    if (alpha) *alpha = self.alphaComponent;
}
/* NSColorTypeComponentBased 0, Pattern 1, Catalog 2. */
- (NSInteger)type { return 0; }
- (NSColor *)colorUsingType:(NSInteger)type {
    return type == 0 ? [NSColor colorWithSRGBRed:self.redComponent green:self.greenComponent blue:self.blueComponent
                                           alpha:self.alphaComponent] : nil;
}
- (NSString *)catalogNameComponent { return @"System"; }
+ (NSColor *)unemphasizedSelectedTextColor { return [NSColor textColor]; }
+ (NSUInteger)currentControlTint { return 1; } /* NSBlueControlTint */
- (void)drawSwatchInRect:(NSRect)rect {
    [self setFill];
    NSRectFill(rect);
}
/* Effects: 0 none, 1 pressed, 2 deeply pressed, 3 disabled, 4 the pointer
 * is over it. */
- (NSColor *)colorWithSystemEffect:(NSInteger)effect {
    switch (effect) {
    case 1: return [self blendedColorWithFraction:0.15 ofColor:NSColor.blackColor] ?: self;
    case 2: return [self blendedColorWithFraction:0.25 ofColor:NSColor.blackColor] ?: self;
    case 3: return [self colorWithAlphaComponent:self.alphaComponent * 0.5];
    case 4: return [self blendedColorWithFraction:0.08 ofColor:NSColor.blackColor] ?: self;
    default: return self;
    }
}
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
