/* CAMetalLayer: the textures a program draws and the layer shows. */
#import "CALayerInternal.h"
#include <dlfcn.h>
#include <stdlib.h>
#include <string.h>
#include <objc/message.h>
#include <objc/runtime.h>

/* Drawables come from bitten's software Metal device (found through the
 * runtime: QuartzCore does not link Metal); presenting one makes its
 * pixels the layer's contents. */
@implementation CAMetalLayer {
    CGColorSpaceRef _colorspace;
}
@synthesize device = _device, pixelFormat = _pixelFormat, framebufferOnly = _framebufferOnly,
            drawableSize = _drawableSize, maximumDrawableCount = _maximumDrawableCount,
            presentsWithTransaction = _presentsWithTransaction,
            wantsExtendedDynamicRangeContent = _wantsExtendedDynamicRangeContent,
            displaySyncEnabled = _displaySyncEnabled, allowsNextDrawableTimeout = _allowsNextDrawableTimeout;
- (instancetype)init {
    if ((self = [super init])) {
        _pixelFormat = 80;                         /* MTLPixelFormatBGRA8Unorm */
        _framebufferOnly = YES;
        _maximumDrawableCount = 3;
        _displaySyncEnabled = YES;
        _allowsNextDrawableTimeout = YES;
    }
    return self;
}
- (void)dealloc { ca_set_retained((CFTypeRef *)&_colorspace, NULL); }
- (id)preferredDevice {
    /* returns +1, as Metal's does */
    typedef id (*create_fn)(void) __attribute__((ns_returns_retained));
    create_fn create = (create_fn)dlsym(RTLD_DEFAULT, "MTLCreateSystemDefaultDevice");
    return create ? create() : nil;
}
- (CGColorSpaceRef)colorspace { return _colorspace; }
- (void)setColorspace:(CGColorSpaceRef)c { ca_set_retained((CFTypeRef *)&_colorspace, c); }
- (id)nextDrawable {
    Class c = objc_getClass("BNMTLDrawable");
    if (!c) return nil;
    CGSize s = _drawableSize;
    if (s.width <= 0 || s.height <= 0) {
        CGRect b = self.bounds;
        CGFloat k = self.contentsScale > 0 ? self.contentsScale : 1;
        s = CGSizeMake(b.size.width * k, b.size.height * k);
    }
    if (s.width < 1 || s.height < 1) return nil;
    return ((id (*)(id, SEL, id, id, NSUInteger, NSUInteger, NSUInteger))objc_msgSend)(
        c, @selector(_bn_drawableForLayer:device:format:width:height:), self, _device, _pixelFormat,
        (NSUInteger)s.width, (NSUInteger)s.height);
}
/* A presented drawable's pixels (BGRA or RGBA, 8 bits; or half floats). */
- (void)_bn_presentPixels:(const void *)pixels width:(NSUInteger)w height:(NSUInteger)h bytesPerRow:(NSUInteger)bpr
                   format:(int)format {
    if (!pixels || !w || !h) return;
    size_t outbpr = w * 4;
    CFDataRef data = NULL;
    BOOL bgra = format == 2 || format == 7;
    if ((format == 1 || format == 6 || format == 2 || format == 7) && bpr == outbpr) {
        /* 8-bit rows with no padding: the data is made from them directly */
        data = CFDataCreate(NULL, pixels, (CFIndex)(outbpr * h));
    } else {
        uint8_t *copy = calloc(h, outbpr);
        if (!copy) return;
        for (NSUInteger y = 0; y < h; y++) {
            const uint8_t *src = (const uint8_t *)pixels + y * bpr;
            uint8_t *dst = copy + y * outbpr;
            if (format == 5) {                      /* RGBA16F */
                for (NSUInteger x = 0; x < w; x++) {
                    uint16_t hpx[4];
                    memcpy(hpx, src + x * 8, 8);
                    for (int c = 0; c < 4; c++) {
                        uint16_t hv = hpx[c];
                        uint32_t e = (hv >> 10) & 0x1f, m = hv & 0x3ff, bits = 0;
                        float f = 0;
                        if (!(hv & 0x8000)) {
                            if (e == 0) {
                                if (m) {
                                    uint32_t exp = 127 - 14;
                                    while (!(m & 0x400)) { m <<= 1; exp--; }
                                    bits = (exp << 23) | ((m & 0x3ff) << 13);
                                    memcpy(&f, &bits, 4);
                                }
                            } else if (e == 31) {
                                f = m ? 0.0f : 1.0f;
                            } else {
                                bits = ((e + 112) << 23) | (m << 13);
                                memcpy(&f, &bits, 4);
                            }
                        }
                        dst[4 * x + (c < 3 ? 2 - c : 3)] = (uint8_t)(!(f > 0) ? 0 : f >= 1 ? 255 : (f * 255.0f + 0.5f));
                    }
                }
            } else if (format == 3) {               /* RGBA32F */
                for (NSUInteger x = 0; x < w; x++) {
                    float fpx[4];
                    memcpy(fpx, src + x * 16, 16);
                    for (int c = 0; c < 4; c++) {
                        float f = fpx[c];
                        dst[4 * x + (c < 3 ? 2 - c : 3)] = (uint8_t)(!(f > 0) ? 0 : f >= 1 ? 255 : (f * 255.0f + 0.5f));
                    }
                }
            } else if (format == 0) {               /* R8 */
                for (NSUInteger x = 0; x < w; x++) {
                    dst[4 * x] = src[x]; dst[4 * x + 1] = 0; dst[4 * x + 2] = 0; dst[4 * x + 3] = 255;
                }
            } else if (format == 4) {               /* RG8 */
                for (NSUInteger x = 0; x < w; x++) {
                    dst[4 * x] = src[2 * x]; dst[4 * x + 1] = src[2 * x + 1]; dst[4 * x + 2] = 0; dst[4 * x + 3] = 255;
                }
            } else if (format == 1 || format == 6 || format == 2 || format == 7) {
                memcpy(dst, src, outbpr);
            }
        }
        if (format == 5 || format == 3) bgra = YES;
        data = CFDataCreate(NULL, copy, (CFIndex)(outbpr * h));
        free(copy);
    }
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGDataProviderRef dp = CGDataProviderCreateWithCFData(data);
    CGBitmapInfo info = bgra ? (kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little)
                             : (CGBitmapInfo)kCGImageAlphaPremultipliedLast;
    CGImageRef img = CGImageCreate(w, h, 8, 32, outbpr, cs, info, dp, NULL, false, kCGRenderingIntentDefault);
    CGDataProviderRelease(dp);
    CFRelease(data);
    CGColorSpaceRelease(cs);
    if (!img) return;
    id contents = (__bridge_transfer id)img;
    dispatch_async(dispatch_get_main_queue(), ^{
        [self _bn_storeContents:contents];
        [self setNeedsDisplay];
        /* The window redraws to show the frame: the nearest view up the
         * layer tree (AppKit sets itself as its backing layer's delegate). */
        for (CALayer *l = self; l; l = l.superlayer) {
            id d = l.delegate;
            if ([d respondsToSelector:@selector(setNeedsDisplay:)]) {
                ((void (*)(id, SEL, BOOL))objc_msgSend)(d, @selector(setNeedsDisplay:), YES);
                break;
            }
        }
    });
}
@end
