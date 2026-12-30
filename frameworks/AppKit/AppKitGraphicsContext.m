/* NSGraphicsContext over a CGContext, and rects filled, framed and clipped in
 * the current one. */
#include <pthread.h>
#import "AppKitDrawingPrivate.h"

/* ---- NSGraphicsContext ---------------------------------------------------- */

static pthread_key_t current_key;
static pthread_once_t current_once = PTHREAD_ONCE_INIT;
static void release_current_context(void *p) {
    if (p) (void)(__bridge_transfer NSGraphicsContext *)p;
}
static void make_current_key(void) { pthread_key_create(&current_key, release_current_context); }

@interface NSWindow (BittenSWTBacking)
- (CGContextRef)_bn_backingContext;
@end

@implementation NSGraphicsContext {
    CGContextRef _cg;
    BOOL _flipped;
    NSCompositingOperation _operation;
    NSImageInterpolation _interpolation;
    BOOL _noAntialias;
    NSPoint _patternPhase;
    NSInteger _renderingIntent;
}
/* The context's drawing state: each setting goes to the CGContext too. */
- (NSCompositingOperation)compositingOperation { return _operation; }
- (void)setCompositingOperation:(NSCompositingOperation)op {
    _operation = op;
    CGContextSetBlendMode(_cg, (CGBlendMode)bn_blend_mode_for_operation(op));
}
- (NSImageInterpolation)imageInterpolation { return _interpolation; }
- (void)setImageInterpolation:(NSImageInterpolation)i {
    _interpolation = i;
    CGContextSetInterpolationQuality(_cg, (CGInterpolationQuality)i);
}
- (BOOL)shouldAntialias { return !_noAntialias; }
- (void)setShouldAntialias:(BOOL)b {
    _noAntialias = !b;
    CGContextSetShouldAntialias(_cg, b);
}
- (NSPoint)patternPhase { return _patternPhase; }
- (void)setPatternPhase:(NSPoint)p {
    _patternPhase = p; /* patterns are not drawn yet; kept for reading back */
}
- (NSInteger)colorRenderingIntent { return _renderingIntent; }
- (void)setColorRenderingIntent:(NSInteger)i { _renderingIntent = i; }
- (NSDictionary *)attributes { return @{}; }
- (void *)graphicsPort { return _cg; }
+ (NSGraphicsContext *)graphicsContextWithCGContext:(CGContextRef)port flipped:(BOOL)flipped {
    NSGraphicsContext *c = [NSGraphicsContext new];
    c->_cg = (CGContextRef)CFRetain(port);
    c->_flipped = flipped;
    return c;
}
+ (NSGraphicsContext *)graphicsContextWithGraphicsPort:(void *)port flipped:(BOOL)flipped {
    return port ? [self graphicsContextWithCGContext:port flipped:flipped] : nil;
}
- (void)dealloc {
    if (_cg) CFRelease(_cg);
}
+ (NSGraphicsContext *)currentContext {
    pthread_once(&current_once, make_current_key);
    /* Retained and autoreleased: callers put it back with setCurrentContext:
     * after making another current, which lets go of this one. A plain
     * bridge cast would compile to neither. */
    void *context = pthread_getspecific(current_key);
    return context ? (__bridge_transfer NSGraphicsContext *)(void *)CFRetain(context) : nil;
}
+ (void)setCurrentContext:(NSGraphicsContext *)context {
    pthread_once(&current_once, make_current_key);
    NSGraphicsContext *old = (__bridge_transfer NSGraphicsContext *)pthread_getspecific(current_key);
    (void)old;
    pthread_setspecific(current_key, context ? (__bridge_retained void *)context : NULL);
}
+ (BOOL)currentContextDrawingToScreen { return YES; }
/* As documented, the class methods also save and restore which context is
 * current (per thread), so drawing that saves, switches to another context
 * (an image, a bitmap) and restores returns to where it started. */
static NSMutableArray *context_stack(void) {
    NSMutableDictionary *d = [NSThread currentThread].threadDictionary;
    NSMutableArray *a = d[@"BNGraphicsContextStack"];
    if (!a) d[@"BNGraphicsContextStack"] = a = [NSMutableArray array];
    return a;
}
+ (void)saveGraphicsState {
    NSGraphicsContext *c = [self currentContext];
    [context_stack() addObject:c ?: (id)[NSNull null]];
    [c saveGraphicsState];
}
+ (void)restoreGraphicsState {
    NSMutableArray *a = context_stack();
    if (!a.count) {
        [[self currentContext] restoreGraphicsState];
        return;
    }
    id saved = a.lastObject;
    [a removeLastObject];
    NSGraphicsContext *c = saved == (id)[NSNull null] ? nil : saved;
    [self setCurrentContext:c];
    [c restoreGraphicsState];
}
- (void)saveGraphicsState { CGContextSaveGState(_cg); }
- (void)restoreGraphicsState { CGContextRestoreGState(_cg); }
- (void)flushGraphics {}
- (CGContextRef)CGContext { return _cg; }
- (BOOL)isFlipped { return _flipped; }
- (BOOL)isDrawingToScreen { return YES; }
/* On the window's backing bitmap, or, before it has one, on nothing. */
+ (NSGraphicsContext *)graphicsContextWithWindow:(NSWindow *)window {
    CGContextRef c = [window _bn_backingContext];
    if (c) return [self graphicsContextWithCGContext:c flipped:NO];
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    c = CGBitmapContextCreate(NULL, 1, 1, 8, 4, rgb, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb);
    NSGraphicsContext *g = [self graphicsContextWithCGContext:c flipped:NO];
    CGContextRelease(c);
    return g;
}
@end

/* ---- colours and rects ---- */

void NSRectFill(NSRect r) {
    CGContextRef c = current_cg();
    if (!c) return;
    CGContextFillRect(c, r);
}
/* AppKit's compositing operations as CoreGraphics blend modes. */
int bn_blend_mode_for_operation(NSCompositingOperation op) {
    static const int map[] = {
        16, 17, 0,  18, 19, 20, 21, 22, 23, 24, 25, 26, 0,  27, /* clear .. plusLighter */
        1,  2,  3,  4,  5,  6,  7,  8,  9,  10, 11, 12, 13, 14, 15, /* multiply .. luminosity */
    };
    return (NSUInteger)op < sizeof map / sizeof *map ? map[op] : 0;
}
void NSRectFillUsingOperation(NSRect r, NSCompositingOperation op) {
    CGContextRef c = current_cg();
    if (!c) return;
    CGContextSaveGState(c);
    CGContextSetBlendMode(c, (CGBlendMode)bn_blend_mode_for_operation(op));
    CGContextFillRect(c, r);
    CGContextRestoreGState(c);
}
void NSFrameRectWithWidth(NSRect r, CGFloat w) {
    CGContextRef c = current_cg();
    if (!c) return;
    /* Inside the rect, like AppKit: four filled strips. */
    CGContextFillRect(c, CGRectMake(r.origin.x, r.origin.y, r.size.width, w));
    CGContextFillRect(c, CGRectMake(r.origin.x, CGRectGetMaxY(r) - w, r.size.width, w));
    CGContextFillRect(c, CGRectMake(r.origin.x, r.origin.y, w, r.size.height));
    CGContextFillRect(c, CGRectMake(CGRectGetMaxX(r) - w, r.origin.y, w, r.size.height));
}
void NSFrameRect(NSRect r) { NSFrameRectWithWidth(r, 1); }
void NSFrameRectWithWidthUsingOperation(NSRect r, CGFloat w, NSCompositingOperation op) {
    CGContextRef c = current_cg();
    if (!c) return;
    CGContextSaveGState(c);
    CGContextSetBlendMode(c, (CGBlendMode)bn_blend_mode_for_operation(op));
    NSFrameRectWithWidth(r, w);
    CGContextRestoreGState(c);
}
/* The end images keep their length, the middle one is stretched between. */
void NSDrawThreePartImage(NSRect frame, NSImage *start, NSImage *fill, NSImage *end, BOOL vertical, NSCompositingOperation op,
                          CGFloat alpha, BOOL flipped) {
    CGFloat length = vertical ? frame.size.height : frame.size.width;
    CGFloat first = vertical ? start.size.height : start.size.width, last = vertical ? end.size.height : end.size.width;
    if (first + last > length && first + last > 0) {
        CGFloat k = length / (first + last);
        first *= k;
        last *= k;
    }
    BOOL fromTop = vertical && !flipped; /* the start is at the top */
    NSImage *images[] = {start, fill, end};
    CGFloat at[] = {0, first, length - last}, extent[] = {first, length - first - last, last};
    for (int i = 0; i < 3; i++) {
        if (extent[i] <= 0) continue;
        CGFloat offset = fromTop ? length - at[i] - extent[i] : at[i];
        NSRect r = vertical ? NSMakeRect(frame.origin.x, frame.origin.y + offset, frame.size.width, extent[i])
                            : NSMakeRect(frame.origin.x + offset, frame.origin.y, extent[i], frame.size.height);
        [images[i] drawInRect:r fromRect:NSZeroRect operation:op fraction:alpha respectFlipped:YES hints:nil];
    }
}
void NSEraseRect(NSRect r) {
    CGContextRef c = current_cg();
    if (!c) return;
    CGContextSaveGState(c);
    CGContextSetRGBFillColor(c, 1, 1, 1, 1);
    CGContextFillRect(c, r);
    CGContextRestoreGState(c);
}

/* Intersects the current clip with r. */
void NSRectClip(NSRect r) {
    CGContextRef c = current_cg();
    if (c) CGContextClipToRect(c, r);
}
void NSRectClipList(const NSRect *rects, NSInteger count) {
    CGContextRef c = current_cg();
    if (c && count > 0) CGContextClipToRects(c, rects, (size_t)count);
}

/* ---- transforms ---- */

static CGAffineTransform matrix_of(NSAffineTransform *t) {
    NSAffineTransformStruct s = t.transformStruct;
    return CGAffineTransformMake(s.m11, s.m12, s.m21, s.m22, s.tX, s.tY);
}
@implementation NSAffineTransform (NSAppKitAdditions)
- (void)concat {
    CGContextRef c = current_cg();
    if (c) CGContextConcatCTM(c, matrix_of(self));
}
/* Instead of the context's matrix. */
- (void)set {
    CGContextRef c = current_cg();
    if (!c) return;
    CGContextConcatCTM(c, CGAffineTransformInvert(CGContextGetCTM(c)));
    CGContextConcatCTM(c, matrix_of(self));
}
- (NSBezierPath *)transformBezierPath:(NSBezierPath *)path {
    NSBezierPath *moved = [path copy];
    [moved transformUsingAffineTransform:self];
    return moved;
}
@end

/* ---- shadows ---- */

@implementation NSShadow {
    NSSize _offset;
    CGFloat _blur;
    NSColor *_color;
}
- (instancetype)init {
    self = [super init];
    _color = [NSColor colorWithWhite:0 alpha:1.0 / 3];
    return self;
}
- (NSSize)shadowOffset { return _offset; }
- (void)setShadowOffset:(NSSize)s { _offset = s; }
- (CGFloat)shadowBlurRadius { return _blur; }
- (void)setShadowBlurRadius:(CGFloat)r { _blur = r; }
- (NSColor *)shadowColor { return _color; }
- (void)setShadowColor:(NSColor *)c { _color = c; }
- (void)set {
    CGContextRef c = [NSGraphicsContext currentContext].CGContext;
    if (c) CGContextSetShadowWithColor(c, _offset, _blur, _color.CGColor);
}
- (id)copyWithZone:(NSZone *)zone {
    NSShadow *s = [[NSShadow alloc] init];
    s->_offset = _offset;
    s->_blur = _blur;
    s->_color = _color;
    return s;
}
@end

void NSDrawWindowBackground(NSRect rect) {
    [NSColor.windowBackgroundColor setFill];
    NSRectFill(rect);
}

BOOL _bn_NSIsEmptyRect(NSRect aRect) __asm__("_NSIsEmptyRect");

BOOL _bn_NSIsEmptyRect(NSRect aRect) {
    return !(aRect.size.width > 0 && aRect.size.height > 0);
}

void NSRectFillListWithColors(const NSRect *rects, NSColor *const *colors, NSInteger count) {
    for (NSInteger i = 0; i < count; i++) {
        if (colors && colors[i]) [colors[i] setFill];
        NSRectFill(rects[i]);
    }
}
void NSRectFillListWithColorsUsingOperation(const NSRect *rects, NSColor *const *colors, NSInteger count, NSCompositingOperation op) {
    for (NSInteger i = 0; i < count; i++) {
        [colors[i] setFill];
        NSRectFillUsingOperation(rects[i], op);
    }
}
