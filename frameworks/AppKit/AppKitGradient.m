/* NSGradient. */
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdlib.h>
#include <stdarg.h>

@implementation NSGradient {
    NSArray<NSColor *> *_colors;
    NSArray<NSNumber *> *_locations;
    NSColorSpace *_space;
}
- (instancetype)initWithStartingColor:(NSColor *)a endingColor:(NSColor *)b {
    return [self initWithColors:@[ a, b ]];
}
- (instancetype)initWithColors:(NSArray<NSColor *> *)colors {
    NSMutableArray *l = [NSMutableArray array];
    for (NSUInteger i = 0; i < colors.count; i++) [l addObject:@(colors.count > 1 ? (double)i / (colors.count - 1) : 0)];
    return [self initWithColors:colors locations:l];
}
- (instancetype)initWithColors:(NSArray<NSColor *> *)colors locations:(NSArray<NSNumber *> *)locations {
    if (colors.count < 1) return nil;
    self = [super init];
    _colors = [colors copy];
    _locations = [locations copy];
    return self;
}
- (instancetype)initWithColorsAndLocations:(NSColor *)first, ... {
    NSMutableArray *c = [NSMutableArray array], *l = [NSMutableArray array];
    va_list ap;
    va_start(ap, first);
    for (NSColor *color = first; color; color = va_arg(ap, NSColor *)) {
        [c addObject:color];
        [l addObject:@(va_arg(ap, double))];
    }
    va_end(ap);
    return [self initWithColors:c locations:l];
}
- (NSInteger)numberOfColorStops { return _colors.count; }
- (void)getColor:(NSColor **)color location:(CGFloat *)location atIndex:(NSInteger)i {
    if (color) *color = _colors[i];
    if (location) *location = _locations[i].doubleValue;
}
- (NSColor *)interpolatedColorAtLocation:(CGFloat)t {
    if (_colors.count == 1 || t <= _locations.firstObject.doubleValue) return _colors.firstObject;
    for (NSUInteger i = 1; i < _colors.count; i++) {
        double a = _locations[i - 1].doubleValue, b = _locations[i].doubleValue;
        if (t <= b) return [_colors[i - 1] blendedColorWithFraction:b > a ? (t - a) / (b - a) : 1 ofColor:_colors[i]];
    }
    return _colors.lastObject;
}
- (CGGradientRef)_bn_cg {
    size_t n = _colors.count;
    CGFloat *comps = calloc(n * 4, sizeof(CGFloat)), *locs = calloc(n, sizeof(CGFloat));
    for (size_t i = 0; i < n; i++) {
        NSColor *c = _colors[i];
        comps[4 * i] = c.redComponent;
        comps[4 * i + 1] = c.greenComponent;
        comps[4 * i + 2] = c.blueComponent;
        comps[4 * i + 3] = c.alphaComponent;
        locs[i] = _locations[i].doubleValue;
    }
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGGradientRef g = CGGradientCreateWithColorComponents(rgb, comps, locs, n);
    CGColorSpaceRelease(rgb);
    free(comps);
    free(locs);
    return g;
}
- (void)drawFromPoint:(NSPoint)a toPoint:(NSPoint)b options:(NSGradientDrawingOptions)options {
    CGContextRef c = [NSGraphicsContext currentContext].CGContext;
    if (!c) return;
    CGGradientRef g = [self _bn_cg];
    CGContextDrawLinearGradient(c, g, a, b, (CGGradientDrawingOptions)options);
    CGGradientRelease(g);
}
- (void)drawInRect:(NSRect)rect angle:(CGFloat)angle {
    CGContextRef c = [NSGraphicsContext currentContext].CGContext;
    if (!c) return;
    /* From corner to corner: as far as the rectangle reaches that way. */
    double r = angle * M_PI / 180, reach = (fabs(cos(r)) * rect.size.width + fabs(sin(r)) * rect.size.height) / 2,
           dx = cos(r) * reach, dy = sin(r) * reach;
    NSPoint m = NSMakePoint(NSMidX(rect), NSMidY(rect));
    CGContextSaveGState(c);
    CGContextClipToRect(c, rect);
    [self drawFromPoint:NSMakePoint(m.x - dx, m.y - dy) toPoint:NSMakePoint(m.x + dx, m.y + dy)
                options:NSGradientDrawsBeforeStartingLocation | NSGradientDrawsAfterEndingLocation];
    CGContextRestoreGState(c);
}
- (void)drawInBezierPath:(NSBezierPath *)path angle:(CGFloat)angle {
    CGContextRef c = [NSGraphicsContext currentContext].CGContext;
    if (!c) return;
    CGContextSaveGState(c);
    [path addClip];
    [self drawInRect:path.bounds angle:angle];
    CGContextRestoreGState(c);
}
- (void)drawInRect:(NSRect)rect relativeCenterPosition:(NSPoint)p {
    CGContextRef c = [NSGraphicsContext currentContext].CGContext;
    if (!c) return;
    NSPoint m = NSMakePoint(NSMidX(rect) + p.x * rect.size.width / 2, NSMidY(rect) + p.y * rect.size.height / 2);
    CGGradientRef g = [self _bn_cg];
    CGContextSaveGState(c);
    CGContextClipToRect(c, rect);
    CGContextDrawRadialGradient(c, g, m, 0, m, hypot(rect.size.width, rect.size.height) / 2, 3);
    CGContextRestoreGState(c);
    CGGradientRelease(g);
}
- (id)copyWithZone:(NSZone *)zone { return self; }
- (void)drawInBezierPath:(NSBezierPath *)path relativeCenterPosition:(NSPoint)p {
    CGContextRef c = [NSGraphicsContext currentContext].CGContext;
    if (!c) return;
    CGContextSaveGState(c);
    [path addClip];
    [self drawInRect:path.bounds relativeCenterPosition:p];
    CGContextRestoreGState(c);
}
- (void)drawFromCenter:(NSPoint)from radius:(CGFloat)start toCenter:(NSPoint)to radius:(CGFloat)end options:(NSGradientDrawingOptions)options {
    CGContextRef c = [NSGraphicsContext currentContext].CGContext;
    if (!c) return;
    CGGradientRef g = [self _bn_cg];
    CGContextDrawRadialGradient(c, g, from, start, to, end, (CGGradientDrawingOptions)options);
    CGGradientRelease(g);
}
- (instancetype)initWithColors:(NSArray<NSColor *> *)colors atLocations:(const CGFloat *)locations
                    colorSpace:(NSColorSpace *)space {
    NSMutableArray *l = [NSMutableArray array], *own = [NSMutableArray array];
    for (NSUInteger i = 0; i < colors.count; i++) {
        [l addObject:@(locations ? locations[i] : colors.count > 1 ? (double)i / (colors.count - 1) : 0)];
        [own addObject:(space ? [colors[i] colorUsingColorSpace:space] : nil) ?: colors[i]];
    }
    if ((self = [self initWithColors:own locations:l])) _space = space;
    return self;
}
- (NSColorSpace *)colorSpace { return _space ?: [NSColorSpace genericRGBColorSpace]; }
@end
