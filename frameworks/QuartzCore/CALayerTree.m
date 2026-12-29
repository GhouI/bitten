/* Layer trees that leave their process: what a context's layers look like,
 * as one block of records and the surfaces they show, and layers made from
 * it again. Images and what layers draw themselves go into surfaces too, so
 * no pixels are in the block. */
#import "CALayerTree.h"
#include <float.h>
#include <math.h>
#include <string.h>

extern void *IOSurfaceCreate(CFDictionaryRef), *IOSurfaceGetBaseAddress(void *);
extern size_t IOSurfaceGetBytesPerRow(void *);
extern int IOSurfaceLock(void *, uint32_t, uint32_t *), IOSurfaceUnlock(void *, uint32_t, uint32_t *);

enum { FLIPPED = 1, MASKS = 2, HAS_BACKGROUND = 4, HAS_BORDER = 8, MAX_DEPTH = 128, MAX_SIDE = 16384 };
/* A layer, before the records of its sublayers. Both ends are this library. */
struct record {
    CGRect bounds, contentsRect;
    CGPoint position, anchorPoint;
    CATransform3D transform, sublayerTransform;
    CGFloat background[4], border[4];
    CGFloat zPosition, cornerRadius, borderWidth, contentsScale;
    float opacity;
    uint32_t flags, gravity, sublayers, host; /* the context it hosts */
    int32_t surface;                          /* -1: no contents */
    char filter[40];
};

static NSArray<NSString *> *gravities(void) {
    static NSArray *all;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        all = @[ kCAGravityResize, kCAGravityResizeAspect, kCAGravityResizeAspectFill, kCAGravityCenter, kCAGravityTop, kCAGravityBottom,
                 kCAGravityLeft, kCAGravityRight, kCAGravityTopLeft, kCAGravityTopRight, kCAGravityBottomLeft, kCAGravityBottomRight ];
    });
    return all;
}

/* ---- pixels ---- */

/* A surface of that many pixels, and what `draw` draws in it. */
static id painted(CGFloat width, CGFloat height, void (^draw)(CGContextRef)) {
    if (!(width >= 1 && height >= 1 && width <= MAX_SIDE && height <= MAX_SIDE)) return nil;
    void *s = IOSurfaceCreate((__bridge CFDictionaryRef)@{@"IOSurfaceWidth" : @((size_t)width), @"IOSurfaceHeight" : @((size_t)height),
                                                          @"IOSurfaceBytesPerElement" : @4, @"IOSurfacePixelFormat" : @((unsigned)'BGRA')});
    if (!s) return nil;
    CGColorSpaceRef rgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    IOSurfaceLock(s, 0, NULL);
    CGContextRef c = CGBitmapContextCreate(IOSurfaceGetBaseAddress(s), (size_t)width, (size_t)height, 8, IOSurfaceGetBytesPerRow(s), rgb,
                                           kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    if (c) draw(c);
    CGContextRelease(c);
    IOSurfaceUnlock(s, 0, NULL);
    CGColorSpaceRelease(rgb);
    return (__bridge_transfer id)s;
}
/* The surface with an image's pixels, kept by the layer while it shows it. */
@interface BNPaintedImage : NSObject {
  @public
    id image, surface;
}
@end
@implementation BNPaintedImage
@end
static id surface_of_contents(CALayer *l) {
    static const char key;
    id contents = l.contents;
    if (!contents || [contents isKindOfClass:NSClassFromString(@"IOSurface")]) return contents;
    if (CFGetTypeID((__bridge CFTypeRef)contents) != CGImageGetTypeID()) return nil;
    BNPaintedImage *kept = objc_getAssociatedObject(l, &key);
    if (kept && kept->image == contents) return kept->surface;
    CGImageRef image = (__bridge CGImageRef)contents;
    CGFloat w = CGImageGetWidth(image), h = CGImageGetHeight(image);
    kept = [BNPaintedImage new];
    kept->image = contents;
    kept->surface = painted(w, h, ^(CGContextRef c) { CGContextDrawImage(c, CGRectMake(0, 0, w, h), image); });
    objc_setAssociatedObject(l, &key, kept, OBJC_ASSOCIATION_RETAIN);
    return kept->surface;
}
static BOOL draws_itself(CALayer *l) {
    if ([l isKindOfClass:[CALayerHost class]]) return NO;
    SEL draw = @selector(drawInContext:);
    return [l methodForSelector:draw] != [CALayer instanceMethodForSelector:draw] ||
           [l.delegate respondsToSelector:@selector(drawLayer:inContext:)];
}

/* ---- out ---- */

static uint32_t set_color(CGFloat out[4], CGColorRef color, uint32_t flag) {
    if (!color || CGColorGetAlpha(color) <= 0) return 0;
    CGColorSpaceRef srgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGColorRef c = CGColorCreateCopyByMatchingToColorSpace(srgb, kCGRenderingIntentDefault, color, NULL);
    CGColorSpaceRelease(srgb);
    if (!c) return 0;
    const CGFloat *v = CGColorGetComponents(c);
    BOOL four = CGColorGetNumberOfComponents(c) == 4;
    if (four) memcpy(out, v, 4 * sizeof *v);
    CGColorRelease(c);
    return four ? flag : 0;
}
static int32_t add_surface(NSMutableArray *surfaces, id surface) {
    if (!surface) return -1;
    NSUInteger i = [surfaces indexOfObjectIdenticalTo:surface];
    if (i != NSNotFound) return (int32_t)i;
    if (surfaces.count >= BN_MAX_SURFACES) return -1;
    [surfaces addObject:surface];
    return (int32_t)surfaces.count - 1;
}
static struct record plain_record(void) {
    return (struct record){.contentsRect = CGRectMake(0, 0, 1, 1), .transform = CATransform3DIdentity,
                           .sublayerTransform = CATransform3DIdentity, .contentsScale = 1, .opacity = 1, .surface = -1};
}
static BOOL shown(CALayer *l) { return !l.hidden && l.opacity > 0; }

/* What a layer draws itself, under its sublayers. */
static BOOL append_drawing(CALayer *l, NSMutableData *out, NSMutableArray *surfaces) {
    CGRect r = CGRectIntegral([l _bn_drawnRect]);
    if (CGRectIsNull(r) || CGRectIsEmpty(r) || CGRectIsInfinite(r)) return NO;
    CGFloat k = l.contentsScale > 0 ? l.contentsScale : 1;
    CGSize pixels = CGSizeMake(ceil(r.size.width * k), ceil(r.size.height * k));
    BOOL flipped = l.contentsAreFlipped;
    id surface = painted(pixels.width, pixels.height, ^(CGContextRef c) {
        if (flipped) {
            CGContextTranslateCTM(c, 0, pixels.height);
            CGContextScaleCTM(c, 1, -1);
        }
        CGContextScaleCTM(c, k, k);
        CGContextTranslateCTM(c, -r.origin.x, -r.origin.y);
        [l drawInContext:c];
    });
    struct record d = plain_record();
    d.surface = add_surface(surfaces, surface);
    if (d.surface < 0) return NO;
    d.bounds = CGRectMake(0, 0, pixels.width / k, pixels.height / k);
    d.position = r.origin;
    d.contentsScale = k;
    d.zPosition = -DBL_MAX;
    [out appendBytes:&d length:sizeof d];
    return YES;
}
static void append_layer(CALayer *l, NSMutableData *out, NSMutableArray *surfaces, int depth) {
    struct record r = plain_record();
    r.bounds = l.bounds;
    r.contentsRect = l.contentsRect;
    r.position = l.position;
    r.anchorPoint = l.anchorPoint;
    r.transform = l.transform;
    r.sublayerTransform = l.sublayerTransform;
    r.zPosition = l.zPosition;
    r.cornerRadius = l.cornerRadius;
    r.borderWidth = l.borderWidth;
    r.contentsScale = l.contentsScale;
    r.opacity = l.opacity;
    r.flags = (l.geometryFlipped ? FLIPPED : 0) | (l.masksToBounds ? MASKS : 0) |
              set_color(r.background, l.backgroundColor, HAS_BACKGROUND) | set_color(r.border, l.borderColor, HAS_BORDER);
    NSUInteger gravity = [gravities() indexOfObject:l.contentsGravity ?: kCAGravityResize];
    r.gravity = gravity == NSNotFound ? 0 : (uint32_t)gravity;
    r.surface = add_surface(surfaces, surface_of_contents(l));
    if ([l isKindOfClass:[CALayerHost class]]) r.host = ((CALayerHost *)l).contextId;
    [bn_filter_name(l.compositingFilter) getCString:r.filter maxLength:sizeof r.filter encoding:NSUTF8StringEncoding];
    NSUInteger at = out.length;
    [out appendBytes:&r length:sizeof r];
    if (draws_itself(l) && append_drawing(l, out, surfaces)) r.sublayers++;
    if (depth < MAX_DEPTH)
        for (CALayer *sub in l.sublayers) {
            if (!shown(sub)) continue;
            append_layer(sub, out, surfaces, depth + 1);
            r.sublayers++;
        }
    [out replaceBytesInRange:NSMakeRange(at, sizeof r) withBytes:&r];
}
static void display(CALayer *l, int depth) {
    if (!shown(l) || depth > MAX_DEPTH) return;
    [l displayIfNeeded];
    for (CALayer *sub in l.sublayers) display(sub, depth + 1);
}
NSData *bn_layers_out(CALayer *root, NSMutableArray *surfaces) {
    NSMutableData *out = [NSMutableData data];
    if (!root || !shown(root)) return out;
    [root layoutIfNeeded];
    display(root, 0);
    append_layer(root, out, surfaces, 0);
    return out;
}

/* ---- and in again ---- */

static CGColorRef color_of(const CGFloat *v) CF_RETURNS_RETAINED {
    CGColorSpaceRef srgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGColorRef c = CGColorCreate(srgb, v);
    CGColorSpaceRelease(srgb);
    return c;
}
static CALayer *layer_in(const struct record **at, const struct record *end, NSArray *surfaces, int depth) {
    if (*at >= end || depth > MAX_DEPTH + 1) return nil;
    struct record r = *(*at)++;
    CALayer *l = r.host ? [CALayerHost new] : [CALayer new];
    l.anchorPoint = r.anchorPoint;
    l.bounds = r.bounds;
    l.position = r.position;
    l.transform = r.transform;
    l.sublayerTransform = r.sublayerTransform;
    l.contentsRect = r.contentsRect;
    l.zPosition = r.zPosition;
    l.cornerRadius = r.cornerRadius;
    l.borderWidth = r.borderWidth;
    l.contentsScale = r.contentsScale;
    l.opacity = r.opacity;
    l.geometryFlipped = (r.flags & FLIPPED) != 0;
    l.masksToBounds = (r.flags & MASKS) != 0;
    if (r.gravity < gravities().count) l.contentsGravity = gravities()[r.gravity];
    if (r.flags & HAS_BACKGROUND) {
        CGColorRef c = color_of(r.background);
        l.backgroundColor = c;
        CGColorRelease(c);
    }
    if (r.flags & HAS_BORDER) {
        CGColorRef c = color_of(r.border);
        l.borderColor = c;
        CGColorRelease(c);
    }
    r.filter[sizeof r.filter - 1] = 0;
    if (r.filter[0]) l.compositingFilter = @(r.filter);
    if (r.surface >= 0 && (NSUInteger)r.surface < surfaces.count && surfaces[(NSUInteger)r.surface] != [NSNull null])
        l.contents = surfaces[(NSUInteger)r.surface];
    if (r.host) ((CALayerHost *)l).contextId = r.host;
    for (uint32_t i = 0; i < r.sublayers; i++) {
        CALayer *sub = layer_in(at, end, surfaces, depth + 1);
        if (!sub) break;
        [l addSublayer:sub];
    }
    return l;
}
CALayer *bn_layers_in(NSData *data, NSArray *surfaces) {
    const struct record *at = data.bytes;
    return layer_in(&at, at + data.length / sizeof *at, surfaces, 0);
}
