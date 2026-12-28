/* OpenGL in views. A context draws off screen (src/frameworks/opengl/cgl.c);
 * a flushed frame becomes an image the view shows over its own drawing. */
#import <AppKit/AppKit.h>
#include <math.h>
#include <objc/runtime.h>
#include <stdlib.h>
#include <time.h>

int CGLChoosePixelFormat(const uint32_t *, CGLPixelFormatObj *, int *);
CGLPixelFormatObj CGLRetainPixelFormat(CGLPixelFormatObj);
void CGLReleasePixelFormat(CGLPixelFormatObj);
int CGLDescribePixelFormat(CGLPixelFormatObj, int, uint32_t, int *);
int CGLCreateContext(CGLPixelFormatObj, CGLContextObj, CGLContextObj *);
CGLContextObj CGLRetainContext(CGLContextObj);
void CGLReleaseContext(CGLContextObj);
CGLPixelFormatObj CGLGetPixelFormat(CGLContextObj);
int CGLSetCurrentContext(CGLContextObj);
CGLContextObj CGLGetCurrentContext(void);
int CGLFlushDrawable(CGLContextObj);
int CGLSetParameter(CGLContextObj, int, const int *);
int CGLGetParameter(CGLContextObj, int, int *);
void bitten_cgl_set_presenter(CGLContextObj, void (*)(void *, void *, int, int), void *);
void bitten_cgl_set_size(CGLContextObj, int, int);

@interface NSWindow (BittenOpenGL)
- (void)_bn_invalidateRect:(NSRect)r;
- (void)_bn_displayPending;
@end

@interface NSView (BittenOpenGLCoding)
- (instancetype)initWithCoder:(NSCoder *)coder;
@end

/* ---- pixel formats ---- */
@implementation NSOpenGLPixelFormat {
    CGLPixelFormatObj _format;
}
- (instancetype)initWithAttributes:(const NSOpenGLPixelFormatAttribute *)attributes {
    if (!(self = [super init])) return nil;
    int screens;
    if (CGLChoosePixelFormat(attributes, &_format, &screens) || !_format) return nil;
    return self;
}
- (instancetype)initWithCGLPixelFormatObj:(CGLPixelFormatObj)format {
    if (!format || !(self = [super init])) return nil;
    _format = CGLRetainPixelFormat(format);
    return self;
}
/* A nib keeps the attributes as big-endian 32-bit numbers. */
- (instancetype)initWithCoder:(NSCoder *)coder {
    NSData *data = [coder containsValueForKey:@"NSPixelAttributes"] ? [coder decodeObjectForKey:@"NSPixelAttributes"] : nil;
    NSUInteger n = data.length / 4;
    NSOpenGLPixelFormatAttribute attributes[n + 1];
    const uint32_t *stored = data.bytes;
    for (NSUInteger i = 0; i < n; i++) attributes[i] = __builtin_bswap32(stored[i]);
    attributes[n] = 0;
    return [self initWithAttributes:attributes];
}
- (void)encodeWithCoder:(NSCoder *)coder {}
- (void)dealloc { CGLReleasePixelFormat(_format); }
- (CGLPixelFormatObj)CGLPixelFormatObj { return _format; }
- (int)numberOfVirtualScreens { return 1; }
- (void)getValues:(int *)values forAttribute:(NSOpenGLPixelFormatAttribute)attribute forVirtualScreen:(int)screen {
    CGLDescribePixelFormat(_format, screen, attribute, values);
}
@end

/* ---- the frame a view shows ---- */
static const char kSurfaceKey, kBestResolutionKey, kExtendedRangeKey;
@implementation NSView (BittenOpenGLSurface)
- (void)_bn_setSurface:(CGImageRef)image {
    objc_setAssociatedObject(self, &kSurfaceKey, (__bridge id)image, OBJC_ASSOCIATION_RETAIN);
}
- (NSSize)_bn_surfaceSize {
    CGFloat scale = self.wantsBestResolutionOpenGLSurface && self.window ? self.window.backingScaleFactor : 1;
    return NSMakeSize(round(self.bounds.size.width * scale), round(self.bounds.size.height * scale));
}
/* Whether the surface can be shown again without asking the view to draw:
 * a flushed frame is not a reason for drawRect:. */
- (BOOL)_bn_surfaceIsCurrent {
    id image = objc_getAssociatedObject(self, &kSurfaceKey);
    if (!image || self.needsDisplay) return NO;
    NSSize size = [self _bn_surfaceSize];
    return CGImageGetWidth((__bridge CGImageRef)image) == (size_t)size.width &&
           CGImageGetHeight((__bridge CGImageRef)image) == (size_t)size.height;
}
- (void)_bn_drawSurfaceIn:(CGContextRef)c flipped:(BOOL)flipped {
    id image = objc_getAssociatedObject(self, &kSurfaceKey);
    if (!image) return;
    NSRect b = self.bounds;
    CGContextSaveGState(c);
    if (flipped) {
        CGContextTranslateCTM(c, 0, NSMinY(b) + NSMaxY(b));
        CGContextScaleCTM(c, 1, -1);
    }
    CGContextDrawImage(c, b, (__bridge CGImageRef)image);
    CGContextRestoreGState(c);
}
- (BOOL)wantsBestResolutionOpenGLSurface { return [objc_getAssociatedObject(self, &kBestResolutionKey) boolValue]; }
- (void)setWantsBestResolutionOpenGLSurface:(BOOL)flag {
    objc_setAssociatedObject(self, &kBestResolutionKey, @(flag), OBJC_ASSOCIATION_RETAIN);
}
- (BOOL)wantsExtendedDynamicRangeOpenGLSurface { return [objc_getAssociatedObject(self, &kExtendedRangeKey) boolValue]; }
- (void)setWantsExtendedDynamicRangeOpenGLSurface:(BOOL)flag {
    objc_setAssociatedObject(self, &kExtendedRangeKey, @(flag), OBJC_ASSOCIATION_RETAIN);
}
@end

/* ---- contexts ---- */
static _Thread_local __unsafe_unretained NSOpenGLContext *current;

@implementation NSOpenGLContext {
    CGLContextObj _context;
    NSOpenGLPixelFormat *_format;
    __weak NSView *_view;
    struct timespec _shown;
    int _transparent;
    BOOL _created, _presents; /* made its CGL context; draws into a view */
}
static void release_pixels(void *info, const void *data, size_t size) { free((void *)data); }

static void present(void *info, void *pixels, int width, int height) {
    [(__bridge NSOpenGLContext *)info _bn_present:pixels width:width height:height];
}
- (void)_bn_present:(void *)pixels width:(int)width height:(int)height {
    NSView *view = _view;
    if (!view) {
        free(pixels);
        return;
    }
    CGDataProviderRef provider = CGDataProviderCreateWithData(NULL, pixels, (size_t)width * height * 4, release_pixels);
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGImageRef image = CGImageCreate(width, height, 8, 32, (size_t)width * 4, rgb,
                                     (_transparent ? kCGImageAlphaPremultipliedFirst : kCGImageAlphaNoneSkipFirst) | kCGBitmapByteOrder32Little,
                                     provider, NULL, false, kCGRenderingIntentDefault);
    CGColorSpaceRelease(rgb);
    CGDataProviderRelease(provider);
    [view _bn_setSurface:image];
    CGImageRelease(image);
    if ([NSThread isMainThread]) {
        if ([NSGraphicsContext currentContext]) return; /* in drawRect:, after which the frame is drawn */
        /* Shown now: a program that draws in a loop of its own may not
         * return to the run loop between frames. */
        [view.window _bn_invalidateRect:[view convertRect:view.bounds toView:nil]];
        [view.window _bn_displayPending];
    } else {
        dispatch_async(dispatch_get_main_queue(), ^{
            [view.window _bn_invalidateRect:[view convertRect:view.bounds toView:nil]];
        });
    }
}

- (instancetype)initWithFormat:(NSOpenGLPixelFormat *)format shareContext:(NSOpenGLContext *)share {
    if (!(self = [super init])) return nil;
    if (!format || CGLCreateContext(format.CGLPixelFormatObj, share.CGLContextObj, &_context)) return nil;
    _format = format;
    _created = YES;
    return self;
}
- (instancetype)initWithCGLContextObj:(CGLContextObj)context {
    if (!context || !(self = [super init])) return nil;
    _context = CGLRetainContext(context);
    _format = [[NSOpenGLPixelFormat alloc] initWithCGLPixelFormatObj:CGLGetPixelFormat(context)];
    return self;
}
- (void)dealloc {
    if (current == self) current = nil;
    if (!_context) return;
    /* An object made around a program's CGL context leaves that as it is. */
    if (_presents) bitten_cgl_set_presenter(_context, NULL, NULL);
    if (_created && CGLGetCurrentContext() == _context) CGLSetCurrentContext(NULL);
    CGLReleaseContext(_context);
}
- (NSOpenGLPixelFormat *)pixelFormat { return _format; }
- (CGLContextObj)CGLContextObj { return _context; }

- (NSView *)view { return _view; }
- (void)setView:(NSView *)view {
    if (_view != view) [_view _bn_setSurface:NULL];
    _view = view;
    _presents = view != nil;
    bitten_cgl_set_presenter(_context, view ? present : NULL, (__bridge void *)self);
    [self update];
}
- (void)clearDrawable { self.view = nil; }
- (void)setFullScreen {}
/* The view moved or changed size. */
- (void)update {
    NSView *view = _view;
    if (!view) return;
    NSSize size = [view _bn_surfaceSize];
    bitten_cgl_set_size(_context, (int)size.width, (int)size.height);
}
- (void)makeCurrentContext {
    [self update];
    CGLSetCurrentContext(_context);
    current = self;
}
+ (void)clearCurrentContext {
    CGLSetCurrentContext(NULL);
    current = nil;
}
+ (NSOpenGLContext *)currentContext {
    CGLContextObj c = CGLGetCurrentContext();
    if (!c) return nil;
    if (current && current->_context == c) return current;
    return [[self alloc] initWithCGLContextObj:c]; /* made current through CGL */
}
- (void)flushBuffer {
    CGLFlushDrawable(_context);
    int interval = 0;
    CGLGetParameter(_context, NSOpenGLContextParameterSwapInterval, &interval);
    if (interval > 0) {
        /* wait for the next refresh of a 60 Hz display */
        struct timespec now;
        clock_gettime(CLOCK_MONOTONIC, &now);
        int64_t since = (now.tv_sec - _shown.tv_sec) * 1000000000LL + now.tv_nsec - _shown.tv_nsec, frame = 1000000000LL / 60 * interval;
        if (since >= 0 && since < frame) {
            struct timespec wait = {(frame - since) / 1000000000LL, (frame - since) % 1000000000LL};
            nanosleep(&wait, NULL);
        }
        clock_gettime(CLOCK_MONOTONIC, &_shown);
    }
}
- (void)setValues:(const int *)values forParameter:(NSOpenGLContextParameter)parameter {
    if (parameter == NSOpenGLContextParameterSurfaceOpacity) _transparent = !*values;
    CGLSetParameter(_context, (int)parameter, values);
}
- (void)getValues:(int *)values forParameter:(NSOpenGLContextParameter)parameter { CGLGetParameter(_context, (int)parameter, values); }
- (int)currentVirtualScreen { return 0; }
- (void)setCurrentVirtualScreen:(int)screen {}
@end

/* ---- NSOpenGLView ---- */
@implementation NSOpenGLView {
    NSOpenGLContext *_context;
    NSOpenGLPixelFormat *_format;
    BOOL _prepared;
    NSSize _shapedSize;
}
+ (NSOpenGLPixelFormat *)defaultPixelFormat {
    static const NSOpenGLPixelFormatAttribute attributes[] = {NSOpenGLPFADoubleBuffer, NSOpenGLPFADepthSize, 24, 0};
    return [[NSOpenGLPixelFormat alloc] initWithAttributes:attributes];
}
- (instancetype)initWithFrame:(NSRect)frame { return [self initWithFrame:frame pixelFormat:[[self class] defaultPixelFormat]]; }
- (instancetype)initWithFrame:(NSRect)frame pixelFormat:(NSOpenGLPixelFormat *)format {
    if ((self = [super initWithFrame:frame])) _format = format;
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super initWithCoder:coder]))
        _format = ([coder containsValueForKey:@"NSPixelFormat"] ? [coder decodeObjectForKey:@"NSPixelFormat"] : nil) ?: [[self class] defaultPixelFormat];
    return self;
}
- (NSOpenGLPixelFormat *)pixelFormat { return _format; }
- (void)setPixelFormat:(NSOpenGLPixelFormat *)format { _format = format; }
- (NSOpenGLContext *)openGLContext {
    if (!_context && _format) self.openGLContext = [[NSOpenGLContext alloc] initWithFormat:_format shareContext:nil];
    return _context;
}
- (void)setOpenGLContext:(NSOpenGLContext *)context {
    if (_context == context) return;
    [_context clearDrawable];
    _context = context;
    context.view = self;
    _prepared = NO;
}
- (void)clearGLContext { self.openGLContext = nil; }
- (void)prepareOpenGL {}
- (void)reshape {}
- (void)update { [_context update]; }
- (BOOL)isOpaque { return YES; }
/* Makes the context current, telling the subclass of its first use and of
 * each new size, before the subclass draws. */
- (void)_bn_lockContext {
    NSOpenGLContext *context = self.openGLContext;
    if (!context) return;
    if (context.view != self) context.view = self;
    [context makeCurrentContext];
    if (!_prepared) {
        _prepared = YES;
        [self prepareOpenGL];
        _shapedSize = NSMakeSize(-1, -1);
    }
    if (!NSEqualSizes(_shapedSize, self.bounds.size)) {
        _shapedSize = self.bounds.size;
        [self update];
        [self reshape];
    }
}
@end
