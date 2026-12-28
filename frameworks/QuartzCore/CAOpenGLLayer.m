/* CAOpenGLLayer: a layer whose contents an OpenGL context draws. The context
 * is off screen (src/frameworks/opengl/cgl.c) and hands over each finished
 * frame, which becomes the layer's contents. */
#import <QuartzCore/QuartzCore.h>
#include <math.h>
#include <stdlib.h>

int CGLChoosePixelFormat(const uint32_t *, CGLPixelFormatObj *, int *);
void CGLReleasePixelFormat(CGLPixelFormatObj);
int CGLCreateContext(CGLPixelFormatObj, CGLContextObj, CGLContextObj *);
void CGLReleaseContext(CGLContextObj);
int CGLSetCurrentContext(CGLContextObj);
CGLContextObj CGLGetCurrentContext(void);
int CGLFlushDrawable(CGLContextObj);
void glFlush(void);
void glViewport(int, int, int, int);
void bitten_cgl_set_presenter(CGLContextObj, void (*)(void *, void *, int, int), void *);
void bitten_cgl_set_size(CGLContextObj, int, int);

@interface CALayer (BittenContents)
- (void)_bn_storeContents:(id)contents;
- (void)_bn_changed;
@end

@implementation CAOpenGLLayer {
    CGLPixelFormatObj _format;
    CGLContextObj _context;
}
@synthesize asynchronous = _asynchronous;

static void release_pixels(void *info, const void *data, size_t size) { free((void *)data); }
static void take_frame(void *info, void *pixels, int width, int height) {
    CAOpenGLLayer *layer = (__bridge CAOpenGLLayer *)info;
    /* An opaque layer's alpha means nothing: VLC leaves it 0. */
    CGImageAlphaInfo alpha = layer.opaque ? kCGImageAlphaNoneSkipFirst : kCGImageAlphaPremultipliedFirst;
    CGDataProviderRef provider = CGDataProviderCreateWithData(NULL, pixels, (size_t)width * height * 4, release_pixels);
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGImageRef image = CGImageCreate(width, height, 8, 32, (size_t)width * 4, rgb, alpha | kCGBitmapByteOrder32Little, provider,
                                     NULL, false, kCGRenderingIntentDefault);
    CGColorSpaceRelease(rgb);
    CGDataProviderRelease(provider);
    [layer _bn_storeContents:(__bridge_transfer id)image];
}

- (void)dealloc {
    if (_context) {
        bitten_cgl_set_presenter(_context, NULL, NULL);
        [self releaseCGLContext:_context];
    }
    if (_format) [self releaseCGLPixelFormat:_format];
}

/* ---- for subclasses to override ---- */
- (CGLPixelFormatObj)copyCGLPixelFormatForDisplayMask:(uint32_t)mask {
    static const uint32_t attributes[] = {73 /* accelerated */, 5 /* double buffer */, 8, 24 /* colour size */, 0};
    CGLPixelFormatObj format = NULL;
    int screens;
    CGLChoosePixelFormat(attributes, &format, &screens);
    return format;
}
- (void)releaseCGLPixelFormat:(CGLPixelFormatObj)format { CGLReleasePixelFormat(format); }
- (CGLContextObj)copyCGLContextForPixelFormat:(CGLPixelFormatObj)format {
    CGLContextObj context = NULL;
    CGLCreateContext(format, NULL, &context);
    return context;
}
- (void)releaseCGLContext:(CGLContextObj)context { CGLReleaseContext(context); }
- (BOOL)canDrawInCGLContext:(CGLContextObj)context pixelFormat:(CGLPixelFormatObj)format forLayerTime:(CFTimeInterval)time
                displayTime:(const struct CVTimeStamp *)stamp { return YES; }
- (void)drawInCGLContext:(CGLContextObj)context pixelFormat:(CGLPixelFormatObj)format forLayerTime:(CFTimeInterval)time
             displayTime:(const struct CVTimeStamp *)stamp { glFlush(); }

/* ---- drawing ---- */
- (void)display {
    BOOL asked = self.needsDisplay;
    [super display]; /* no longer asked for */
    CGFloat scale = self.contentsScale;
    int width = (int)round(self.bounds.size.width * scale), height = (int)round(self.bounds.size.height * scale);
    if (width <= 0 || height <= 0) return;
    if (!_context) {
        if (!_format) _format = [self copyCGLPixelFormatForDisplayMask:1];
        if (_format) _context = [self copyCGLContextForPixelFormat:_format];
        if (!_context) return;
    }
    CFTimeInterval now = CACurrentMediaTime();
    CGLContextObj before = CGLGetCurrentContext();
    if ([self canDrawInCGLContext:_context pixelFormat:_format forLayerTime:now displayTime:NULL]) {
        bitten_cgl_set_size(_context, width, height);
        CGLSetCurrentContext(_context);
        glViewport(0, 0, width, height); /* programs read the layer's size from it */
        [self drawInCGLContext:_context pixelFormat:_format forLayerTime:now displayTime:NULL];
        CGLSetCurrentContext(_context); /* the program may have left another one */
        /* Set only now: the program may flush by itself, which shows nothing. */
        bitten_cgl_set_presenter(_context, take_frame, (__bridge void *)self);
        CGLFlushDrawable(_context);
        bitten_cgl_set_presenter(_context, NULL, NULL);
        if (!asked) [self _bn_changed]; /* the program's own idea: no one is about to show it */
    }
    CGLSetCurrentContext(before);
}
- (void)setNeedsDisplay {
    [super setNeedsDisplay];
    [self _bn_changed];
}
- (void)setNeedsDisplayInRect:(CGRect)r { [self setNeedsDisplay]; }
- (void)setBounds:(CGRect)bounds {
    CGSize size = self.bounds.size;
    [super setBounds:bounds];
    if (!CGSizeEqualToSize(size, bounds.size)) [self setNeedsDisplay];
}

/* An asynchronous layer is asked for a frame at every refresh of a 60 Hz
 * display. */
- (void)_bn_tick {
    if (!_asynchronous) return;
    [self setNeedsDisplay];
    __weak CAOpenGLLayer *layer = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 60), dispatch_get_main_queue(), ^{ [layer _bn_tick]; });
}
- (void)setAsynchronous:(BOOL)flag {
    if (flag == _asynchronous) return;
    _asynchronous = flag;
    if (flag) dispatch_async(dispatch_get_main_queue(), ^{ [self _bn_tick]; });
}
@end
