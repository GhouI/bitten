/* CAOpenGLLayer: a layer whose contents an OpenGL context draws. The context
 * is off screen (src/frameworks/opengl/cgl.c) and hands over each finished
 * frame, which becomes the layer's contents. As on a Mac, programs draw into
 * a framebuffer object, which some of them (IINA) rely on. */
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
int CGLLockContext(CGLContextObj);
int CGLUnlockContext(CGLContextObj);
void glFlush(void);
void glGenFramebuffers(int, uint32_t *);
void glGenRenderbuffers(int, uint32_t *);
void glBindFramebuffer(uint32_t, uint32_t);
void glBindRenderbuffer(uint32_t, uint32_t);
void glRenderbufferStorage(uint32_t, uint32_t, int, int);
void glFramebufferRenderbuffer(uint32_t, uint32_t, uint32_t, uint32_t);
void glBlitFramebuffer(int, int, int, int, int, int, int, int, uint32_t, uint32_t);
void glViewport(int, int, int, int);
void glDisable(uint32_t);
void glGetIntegerv(uint32_t, int *);
enum {
    GL_FRAMEBUFFER = 0x8D40, GL_READ_FRAMEBUFFER = 0x8CA8, GL_DRAW_FRAMEBUFFER = 0x8CA9, GL_RENDERBUFFER = 0x8D41,
    GL_RENDERBUFFER_BINDING = 0x8CA7, GL_COLOR_ATTACHMENT0 = 0x8CE0, GL_DEPTH_STENCIL_ATTACHMENT = 0x821A, GL_RGBA8 = 0x8058,
    GL_DEPTH24_STENCIL8 = 0x88F0, GL_COLOR_BUFFER_BIT = 0x4000, GL_NEAREST = 0x2600, GL_SCISSOR_TEST = 0x0C11,
};
void bitten_cgl_set_presenter(CGLContextObj, void (*)(void *, void *, int, int), void *);
void bitten_cgl_set_size(CGLContextObj, int, int);

@interface CALayer (BittenContents)
- (void)_bn_storeContents:(id)contents;
- (void)_bn_changed;
@end

@implementation CAOpenGLLayer {
    CGLPixelFormatObj _format;
    CGLContextObj _context;
    CGColorSpaceRef _colorspace;
    uint32_t _framebuffer, _buffers[2];  /* colour; depth and stencil */
    int _width, _height;
}
@synthesize asynchronous = _asynchronous, wantsExtendedDynamicRangeContent = _wantsExtendedDynamicRangeContent;
- (CGColorSpaceRef)colorspace { return _colorspace; }
- (void)setColorspace:(CGColorSpaceRef)space {
    CGColorSpaceRetain(space);
    CGColorSpaceRelease(_colorspace);
    _colorspace = space;
}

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
    id contents = (__bridge_transfer id)image;
    if ([NSThread isMainThread]) [layer _bn_storeContents:contents];
    else dispatch_async(dispatch_get_main_queue(), ^{
        [layer _bn_storeContents:contents];
        [layer _bn_changed];
    });
}

- (void)dealloc {
    if (_context) {
        bitten_cgl_set_presenter(_context, NULL, NULL);
        [self releaseCGLContext:_context];
    }
    if (_format) [self releaseCGLPixelFormat:_format];
    CGColorSpaceRelease(_colorspace);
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
- (void)_bn_bindFramebufferOfWidth:(int)width height:(int)height {
    BOOL made = _framebuffer != 0;
    if (!made) {
        glGenFramebuffers(1, &_framebuffer);
        glGenRenderbuffers(2, _buffers);
    }
    glBindFramebuffer(GL_FRAMEBUFFER, _framebuffer);
    if (width != _width || height != _height) {
        int bound = 0;
        glGetIntegerv(GL_RENDERBUFFER_BINDING, &bound);
        for (int i = 0; i < 2; i++) {
            glBindRenderbuffer(GL_RENDERBUFFER, _buffers[i]);
            glRenderbufferStorage(GL_RENDERBUFFER, i ? GL_DEPTH24_STENCIL8 : GL_RGBA8, width, height);
            if (!made) glFramebufferRenderbuffer(GL_FRAMEBUFFER, i ? GL_DEPTH_STENCIL_ATTACHMENT : GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, _buffers[i]);
        }
        glBindRenderbuffer(GL_RENDERBUFFER, (uint32_t)bound);
        _width = width;
        _height = height;
    }
    glViewport(0, 0, width, height);
}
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
    CGLLockContext(_context);
    CGLContextObj before = CGLGetCurrentContext();
    if ([self canDrawInCGLContext:_context pixelFormat:_format forLayerTime:now displayTime:NULL]) {
        bitten_cgl_set_size(_context, width, height);
        if (CGLSetCurrentContext(_context)) { /* another thread keeps it */
            CGLUnlockContext(_context);
            return;
        }
        [self _bn_bindFramebufferOfWidth:width height:height];
        [self drawInCGLContext:_context pixelFormat:_format forLayerTime:now displayTime:NULL];
        CGLSetCurrentContext(_context); /* the program may have left another one */
        glDisable(GL_SCISSOR_TEST);
        glBindFramebuffer(GL_READ_FRAMEBUFFER, _framebuffer);
        glBindFramebuffer(GL_DRAW_FRAMEBUFFER, 0);
        glBlitFramebuffer(0, 0, width, height, 0, 0, width, height, GL_COLOR_BUFFER_BIT, GL_NEAREST);
        glBindFramebuffer(GL_FRAMEBUFFER, 0);
        /* Set only now: the program may flush by itself, which shows nothing. */
        bitten_cgl_set_presenter(_context, take_frame, (__bridge void *)self);
        CGLFlushDrawable(_context);
        bitten_cgl_set_presenter(_context, NULL, NULL);
        if (!asked && [NSThread isMainThread]) [self _bn_changed]; /* the program's own idea: no one is about to show it */
    }
    if (before != _context) CGLSetCurrentContext(before);
    CGLUnlockContext(_context);
}
- (void)setNeedsDisplay {
    [super setNeedsDisplay];
    [self _bn_changed];
}
- (void)setNeedsDisplayInRect:(CGRect)r {
    [super setNeedsDisplayInRect:r];
    [self _bn_changed];
}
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
