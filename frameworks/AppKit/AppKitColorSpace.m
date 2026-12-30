/* NSColorSpace, and NSColor's colour-space methods. Colours keep sRGB
 * components (extended: outside 0...1 for wider gamuts) and remember the
 * space they were made in; their component accessors report sRGB. */

#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <math.h>
#include <string.h>
#import "AppKitAssociated.h"
#import "AppKitImagePrivate.h"

CFDataRef CGColorSpaceCopyICCData(CGColorSpaceRef space);
NSString *const NSCalibratedRGBColorSpace = @"NSCalibratedRGBColorSpace";
NSString *const NSDeviceWhiteColorSpace = @"NSDeviceWhiteColorSpace";
NSString *const NSDeviceCMYKColorSpace = @"NSDeviceCMYKColorSpace";
NSString *const NSNamedColorSpace = @"NSNamedColorSpace";
NSString *const NSPatternColorSpace = @"NSPatternColorSpace";
NSString *const NSCustomColorSpace = @"NSCustomColorSpace";

@implementation NSColorSpace {
    NSString *_name;
    CFStringRef _cgName;
    NSInteger _model;
    NSInteger _components;
    CGColorSpaceRef _lab; /* a Lab space, which has no name to make it from */
}
static NSColorSpace *space(NSString *name, CFStringRef cg, NSInteger model, NSInteger n) {
    NSColorSpace *s = [[NSColorSpace alloc] init];
    s->_name = name;
    s->_cgName = cg;
    s->_model = model;
    s->_components = n;
    return s;
}
#define SPACE(sel, label, cgname, model, n)                                \
    +(NSColorSpace *)sel {                                                 \
        static NSColorSpace *s;                                            \
        static dispatch_once_t once;                                       \
        dispatch_once(&once, ^{ s = space(@label, cgname, model, n); });   \
        return s;                                                          \
    }
SPACE(sRGBColorSpace, "sRGB IEC61966-2.1", kCGColorSpaceSRGB, NSColorSpaceModelRGB, 3)
SPACE(extendedSRGBColorSpace, "Extended sRGB", kCGColorSpaceExtendedSRGB, NSColorSpaceModelRGB, 3)
SPACE(displayP3ColorSpace, "Display P3", kCGColorSpaceDisplayP3, NSColorSpaceModelRGB, 3)
SPACE(genericRGBColorSpace, "Generic RGB", kCGColorSpaceSRGB, NSColorSpaceModelRGB, 3)
SPACE(deviceRGBColorSpace, "Device RGB", kCGColorSpaceSRGB, NSColorSpaceModelRGB, 3)
SPACE(genericGamma22GrayColorSpace, "Generic Gray Gamma 2.2", kCGColorSpaceGenericGrayGamma2_2,
      NSColorSpaceModelGray, 1)
SPACE(extendedGenericGamma22GrayColorSpace, "Extended Gray", kCGColorSpaceGenericGrayGamma2_2,
      NSColorSpaceModelGray, 1)
SPACE(deviceGrayColorSpace, "Device Gray", kCGColorSpaceGenericGrayGamma2_2, NSColorSpaceModelGray, 1)
SPACE(genericGrayColorSpace, "Generic Gray", kCGColorSpaceGenericGray, NSColorSpaceModelGray, 1)
+ (NSArray<NSColorSpace *> *)availableColorSpacesWithModel:(NSColorSpaceModel)model {
    NSMutableArray *all = [NSMutableArray array];
    for (NSColorSpace *s in @[ self.sRGBColorSpace, self.displayP3ColorSpace, self.genericRGBColorSpace,
                               self.genericGrayColorSpace, self.genericGamma22GrayColorSpace ])
        if (model == NSColorSpaceModelUnknown || s->_model == model) [all addObject:s];
    return all;
}
- (instancetype)initWithCGColorSpace:(CGColorSpaceRef)cs {
    self = [super init];
    _name = @"Color space";
    _cgName = kCGColorSpaceSRGB;
    _model = CGColorSpaceGetModel(cs) == kCGColorSpaceModelMonochrome ? NSColorSpaceModelGray : NSColorSpaceModelRGB;
    _components = _model == NSColorSpaceModelGray ? 1 : 3;
    if (CGColorSpaceGetModel(cs) == kCGColorSpaceModelLab) {
        _name = @"Lab";
        _model = NSColorSpaceModelLAB;
        _lab = CGColorSpaceRetain(cs);
    }
    CFStringRef name = CGColorSpaceGetName(cs);
    if (name && CFEqual(name, kCGColorSpaceDisplayP3)) {
        _name = @"Display P3";
        _cgName = kCGColorSpaceDisplayP3;
    } else if (name && CFEqual(name, kCGColorSpaceSRGB)) {
        _name = @"sRGB IEC61966-2.1";
    }
    return self;
}
- (BOOL)isEqual:(id)other {
    if (self == other) return YES;
    if (![other isKindOfClass:[NSColorSpace class]]) return NO;
    NSColorSpace *o = other;
    if (_lab || o->_lab) return _lab == o->_lab;
    return _model == o->_model && CFEqual(_cgName, o->_cgName) && [_name isEqualToString:o->_name];
}
- (NSUInteger)hash { return (NSUInteger)_model * 31 + _name.hash; }
- (void)dealloc { CGColorSpaceRelease(_lab); }
- (NSString *)localizedName { return _name; }
- (NSColorSpaceModel)colorSpaceModel { return _model; }
- (NSInteger)numberOfColorComponents { return _components; }
- (CGColorSpaceRef)CGColorSpace {
    if (_lab) return _lab;
    static const char key;
    id cached = objc_getAssociatedObject(self, &key);
    if (cached) return (__bridge CGColorSpaceRef)cached;
    CGColorSpaceRef c = CGColorSpaceCreateWithName(_cgName);
    if (!c) return NULL;
    objc_setAssociatedObject(self, &key, (__bridge_transfer id)c, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return c;
}
- (BOOL)isP3 { return _cgName == kCGColorSpaceDisplayP3; }
- (NSString *)description { return [NSString stringWithFormat:@"%@ colorspace", _name]; }
- (id)copyWithZone:(NSZone *)zone { return self; }
static const char k_icc;
+ (NSColorSpace *)genericCMYKColorSpace { return [NSColorSpace sRGBColorSpace]; }
- (instancetype)initWithICCProfileData:(NSData *)data {
    /* The profile's own colour space, at offset 16: RGB and grey are kept,
     * others are not converted here. */
    if (data.length < 128) return nil;
    const char *model = (const char *)data.bytes + 16;
    BOOL grey = !memcmp(model, "GRAY", 4);
    if (!grey && memcmp(model, "RGB ", 4)) return nil;
    CGColorSpaceRef cs = CGColorSpaceCreateWithName(grey ? kCGColorSpaceGenericGrayGamma2_2 : kCGColorSpaceSRGB);
    self = [self initWithCGColorSpace:cs];
    CGColorSpaceRelease(cs);
    if (self) set_assoc(self, &k_icc, [data copy]);
    return self;
}
- (NSData *)ICCProfileData {
    NSData *given = assoc(self, &k_icc);
    return given ?: (__bridge_transfer NSData *)CGColorSpaceCopyICCData(self.CGColorSpace);
}
@end

/* Display P3 and sRGB share the transfer curve and white point; only the
 * primaries differ. */
static double to_linear(double v) {
    double a = fabs(v), r = a <= 0.04045 ? a / 12.92 : pow((a + 0.055) / 1.055, 2.4);
    return v < 0 ? -r : r;
}
static double from_linear(double v) {
    double a = fabs(v), r = a <= 0.0031308 ? a * 12.92 : 1.055 * pow(a, 1 / 2.4) - 0.055;
    return v < 0 ? -r : r;
}
static void p3_to_srgb(const CGFloat in[3], CGFloat out[3]) {
    static const double m[3][3] = {{1.2249401, -0.2249404, 0.0}, {-0.0420569, 1.0420571, 0.0},
                                   {-0.0196376, -0.0786361, 1.0982735}};
    double l[3] = {to_linear(in[0]), to_linear(in[1]), to_linear(in[2])};
    for (int i = 0; i < 3; i++) out[i] = from_linear(m[i][0] * l[0] + m[i][1] * l[1] + m[i][2] * l[2]);
}
static void srgb_to_p3(const CGFloat in[3], CGFloat out[3]) {
    static const double m[3][3] = {{0.8224621, 0.1775380, 0.0}, {0.0331941, 0.9668058, 0.0},
                                   {0.0170827, 0.0723974, 0.9105199}};
    double l[3] = {to_linear(in[0]), to_linear(in[1]), to_linear(in[2])};
    for (int i = 0; i < 3; i++) out[i] = from_linear(m[i][0] * l[0] + m[i][1] * l[1] + m[i][2] * l[2]);
}

/* Spaces here are sRGB, Display P3 or grey; a Lab one's colours CoreGraphics converts. */
BOOL bn_space_converts(NSColorSpace *space) { return space.colorSpaceModel == NSColorSpaceModelGray || space.colorSpaceModel == NSColorSpaceModelRGB; }
void bn_space_to_srgb(NSColorSpace *space, const CGFloat *in, CGFloat out[3]) {
    if (space.isP3) p3_to_srgb(in, out);
    else for (int k = 0; k < 3; k++) out[k] = in[space.colorSpaceModel == NSColorSpaceModelGray ? 0 : k];
}
void bn_space_from_srgb(NSColorSpace *space, const CGFloat in[3], CGFloat *out) {
    if (space.isP3) srgb_to_p3(in, out);
    else if (space.colorSpaceModel == NSColorSpaceModelGray) out[0] = 0.2126 * in[0] + 0.7152 * in[1] + 0.0722 * in[2];
    else for (int k = 0; k < 3; k++) out[k] = in[k];
}

static const char space_key, lab_key; /* lab_key: a Lab colour's own components, as a CGColor */

@implementation NSColor (BittenColorSpace)
+ (NSColor *)colorWithDisplayP3Red:(CGFloat)r green:(CGFloat)g blue:(CGFloat)b alpha:(CGFloat)a {
    CGFloat in[3] = {r, g, b}, out[3];
    p3_to_srgb(in, out);
    NSColor *c = [NSColor colorWithSRGBRed:out[0] green:out[1] blue:out[2] alpha:a];
    objc_setAssociatedObject(c, &space_key, [NSColorSpace displayP3ColorSpace], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return c;
}
+ (NSColor *)colorWithColorSpace:(NSColorSpace *)space components:(const CGFloat *)comps count:(NSInteger)n {
    NSColor *c;
    if (space.colorSpaceModel == NSColorSpaceModelLAB && n >= 3) {
        CGFloat full[4] = {comps[0], comps[1], comps[2], n > 3 ? comps[3] : 1};
        CGColorRef lab = CGColorCreate(space.CGColorSpace, full);
        CGColorRef rgb = CGColorCreateCopyByMatchingToColorSpace([NSColorSpace sRGBColorSpace].CGColorSpace, 0, lab, NULL);
        c = [NSColor colorWithCGColor:rgb];
        CGColorRelease(rgb);
        objc_setAssociatedObject(c, &lab_key, (__bridge_transfer id)lab, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else if (space.colorSpaceModel == NSColorSpaceModelGray || n < 3) {
        c = [NSColor colorWithWhite:n > 0 ? comps[0] : 0 alpha:n > 1 ? comps[1] : 1];
    } else if ([space isP3]) {
        return [self colorWithDisplayP3Red:comps[0] green:comps[1] blue:comps[2] alpha:n > 3 ? comps[3] : 1];
    } else {
        c = [NSColor colorWithSRGBRed:comps[0] green:comps[1] blue:comps[2] alpha:n > 3 ? comps[3] : 1];
    }
    objc_setAssociatedObject(c, &space_key, space, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return c;
}
+ (NSColor *)colorWithDeviceRed:(CGFloat)r green:(CGFloat)g blue:(CGFloat)b alpha:(CGFloat)a {
    return [self colorWithSRGBRed:r green:g blue:b alpha:a];
}
+ (NSColor *)colorWithDeviceWhite:(CGFloat)w alpha:(CGFloat)a { return [self colorWithWhite:w alpha:a]; }
+ (NSColor *)colorWithCalibratedWhite:(CGFloat)w alpha:(CGFloat)a { return [self colorWithWhite:w alpha:a]; }
static CGFloat within(CGFloat v) { return v < 0 ? 0 : v > 1 ? 1 : v; }
/* Hue goes round: what is past 1 starts again at red. */
static void hsb_to_rgb(CGFloat h, CGFloat s, CGFloat b, CGFloat out[3]) {
    CGFloat sixth = (h - floor(h)) * 6;
    int sector = (int)sixth;
    CGFloat part = sixth - sector, p = b * (1 - s), q = b * (1 - s * part), t = b * (1 - s * (1 - part));
    const CGFloat each[6][3] = {{b, t, p}, {q, b, p}, {p, b, t}, {p, q, b}, {t, p, b}, {b, p, q}};
    for (int i = 0; i < 3; i++) out[i] = each[sector % 6][i];
}
+ (NSColor *)colorWithHue:(CGFloat)h saturation:(CGFloat)s brightness:(CGFloat)b alpha:(CGFloat)a {
    CGFloat c[3];
    hsb_to_rgb(h, s, b, c);
    return [self colorWithRed:c[0] green:c[1] blue:c[2] alpha:within(a)];
}
+ (NSColor *)colorWithCalibratedHue:(CGFloat)h saturation:(CGFloat)s brightness:(CGFloat)b alpha:(CGFloat)a {
    CGFloat c[3];
    hsb_to_rgb(within(h), within(s), within(b), c);
    return [self colorWithCalibratedRed:c[0] green:c[1] blue:c[2] alpha:within(a)];
}
+ (NSColor *)colorWithDeviceHue:(CGFloat)h saturation:(CGFloat)s brightness:(CGFloat)b alpha:(CGFloat)a {
    CGFloat c[3];
    hsb_to_rgb(within(h), within(s), within(b), c);
    return [self colorWithDeviceRed:c[0] green:c[1] blue:c[2] alpha:within(a)];
}
+ (NSColor *)colorWithColorSpace:(NSColorSpace *)space hue:(CGFloat)h saturation:(CGFloat)s brightness:(CGFloat)b alpha:(CGFloat)a {
    if (space.colorSpaceModel != NSColorSpaceModelRGB)
        [NSException raise:NSInvalidArgumentException format:@"+[NSColor colorWithColorSpace:hue:saturation:brightness:alpha:]: %@ is not an RGB color space", space.localizedName];
    CGFloat c[4];
    hsb_to_rgb(h, s, b, c);
    c[3] = within(a);
    return [self colorWithColorSpace:space components:c count:4];
}
- (NSColorSpace *)colorSpace {
    NSColorSpace *s = objc_getAssociatedObject(self, &space_key);
    return s ? s : [NSColorSpace sRGBColorSpace];
}
/* Some of the system's colours are plain ones here: they have no name. */
- (NSColorName)colorNameComponent { return nil; }
- (NSString *)colorSpaceName {
    return self.colorSpace.colorSpaceModel == NSColorSpaceModelGray ? @"NSCalibratedWhiteColorSpace" : @"NSCalibratedRGBColorSpace";
}
- (NSColor *)colorUsingColorSpace:(NSColorSpace *)space {
    if (!space) return nil;
    if (space == self.colorSpace) return self;
    CGFloat srgb[3] = {self.redComponent, self.greenComponent, self.blueComponent};
    if ([space isP3]) {
        CGFloat p3[4];
        srgb_to_p3(srgb, p3);
        p3[3] = self.alphaComponent;
        return [NSColor colorWithColorSpace:space components:p3 count:4];
    }
    if (space.colorSpaceModel == NSColorSpaceModelGray) {
        CGFloat g[2] = {0.2126 * srgb[0] + 0.7152 * srgb[1] + 0.0722 * srgb[2], self.alphaComponent};
        return [NSColor colorWithColorSpace:space components:g count:2];
    }
    if (space.colorSpaceModel == NSColorSpaceModelLAB) {
        CGColorRef lab = CGColorCreateCopyByMatchingToColorSpace(space.CGColorSpace, 0, self.CGColor, NULL);
        NSColor *c = [NSColor colorWithColorSpace:space components:CGColorGetComponents(lab) count:4];
        CGColorRelease(lab);
        return c;
    }
    CGFloat out[4] = {srgb[0], srgb[1], srgb[2], self.alphaComponent};
    return [NSColor colorWithColorSpace:space components:out count:4];
}
- (NSInteger)numberOfComponents { return self.colorSpace.numberOfColorComponents + 1; }
- (void)getComponents:(CGFloat *)components {
    id lab = objc_getAssociatedObject(self, &lab_key);
    if (lab) {
        memcpy(components, CGColorGetComponents((__bridge CGColorRef)lab), 4 * sizeof *components);
        return;
    }
    NSColorSpace *in = self.colorSpace;
    if (in.colorSpaceModel == NSColorSpaceModelGray) { /* room for two is all a program gives */
        components[0] = self.whiteComponent;
        components[1] = self.alphaComponent;
        return;
    }
    CGFloat srgb[3] = {self.redComponent, self.greenComponent, self.blueComponent};
    if (in.isP3) srgb_to_p3(srgb, components);
    else memcpy(components, srgb, sizeof srgb);
    components[3] = self.alphaComponent;
}
- (void)getRed:(CGFloat *)r green:(CGFloat *)g blue:(CGFloat *)b alpha:(CGFloat *)a {
    if (r) *r = self.redComponent;
    if (g) *g = self.greenComponent;
    if (b) *b = self.blueComponent;
    if (a) *a = self.alphaComponent;
}
- (void)getHue:(CGFloat *)h saturation:(CGFloat *)s brightness:(CGFloat *)b alpha:(CGFloat *)a {
    CGFloat r = self.redComponent, g = self.greenComponent, bl = self.blueComponent;
    CGFloat hi = fmax(r, fmax(g, bl)), d = hi - fmin(r, fmin(g, bl)), hue = 0;
    if (d > 0) hue = (hi == r ? fmod((g - bl) / d + 6, 6) : hi == g ? (bl - r) / d + 2 : (r - g) / d + 4) / 6;
    if (h) *h = hue;
    if (s) *s = hi > 0 ? d / hi : 0;
    if (b) *b = hi;
    if (a) *a = self.alphaComponent;
}
- (CGFloat)hueComponent {
    CGFloat h;
    [self getHue:&h saturation:NULL brightness:NULL alpha:NULL];
    return h;
}
- (CGFloat)saturationComponent {
    CGFloat s;
    [self getHue:NULL saturation:&s brightness:NULL alpha:NULL];
    return s;
}
- (CGFloat)brightnessComponent {
    CGFloat b;
    [self getHue:NULL saturation:NULL brightness:&b alpha:NULL];
    return b;
}
- (CGFloat)whiteComponent { return 0.2126 * self.redComponent + 0.7152 * self.greenComponent + 0.0722 * self.blueComponent; }
@end
