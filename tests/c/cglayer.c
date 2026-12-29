/* CGLayer, glyphs at given places, providers read through callbacks, colour
 * spaces from profiles, and what the screen's calls answer without leave to
 * look at it. */
#include "cgpdf.h"

Ref CGLayerCreateWithContext(CGContextRef, CGSize, Ref);
CGContextRef CGLayerGetContext(Ref);
CGSize CGLayerGetSize(Ref);
void CGLayerRelease(Ref), CGContextDrawLayerInRect(CGContextRef, CGRect, Ref), CGContextDrawLayerAtPoint(CGContextRef, CGPoint, Ref);
Ref CGFontCreateWithFontName(Ref), CGDataProviderCopyData(Ref);
void CGContextSetFont(CGContextRef, Ref), CGContextSetFontSize(CGContextRef, CGFloat);
unsigned short CGFontGetGlyphWithGlyphName(Ref, Ref);
void CGContextShowGlyphsAtPositions(CGContextRef, const unsigned short *, const CGPoint *, size_t);
struct sequential { uint32_t version; size_t (*read)(void *, void *, size_t); off_t (*skip)(void *, off_t); void (*rewind)(void *); void (*release)(void *); };
Ref CGDataProviderCreateSequential(void *, const struct sequential *);
extern Ref kCGColorSpaceDisplayP3, kCGDisplayShowDuplicateLowResolutionModes;
Ref CGColorSpaceCreateWithName(Ref), CGColorSpaceCopyICCData(Ref), CGColorSpaceCreateICCBased(size_t, const CGFloat *, Ref, Ref), CGColorSpaceCopyName(Ref), CGColorSpaceCreateDeviceGray(void);
size_t CGColorSpaceGetNumberOfComponents(Ref);
uint32_t CGImageGetByteOrderInfo(Ref), CGImageGetPixelFormatInfo(Ref);
Ref CGDisplayCreateImageForRect(uint32_t, CGRect), CGDisplayStreamCreate(uint32_t, size_t, size_t, int32_t, Ref, Ref);
Ref CGDisplayStreamGetRunLoopSource(Ref);
_Bool CGPreflightScreenCaptureAccess(void);
Ref CTFontDescriptorCreateWithNameAndSize(Ref, CGFloat), CTFontDescriptorCreateCopyWithSymbolicTraits(Ref, uint32_t, uint32_t), CTFontCreateWithFontDescriptor(Ref, CGFloat, const void *);
uint32_t CTFontGetSymbolicTraits(Ref), CTFontGetStringEncoding(Ref);

static int released;
struct source { const char *text; size_t at; };
static size_t few(void *info, void *to, size_t n) {
    struct source *s = info;
    size_t left = strlen(s->text) - s->at;
    n = n < 3 ? n : 3;                                  /* in small pieces */
    n = n < left ? n : left;
    memcpy(to, s->text + s->at, n);
    s->at += n;
    return n;
}
static void done(void *info) { released++; }

int main(void) {
    enum { W = 100, H = 100 };
    CGContextRef c = white(W, H);
    CGContextSaveGState(c);
    CGContextScaleCTM(c, 2, 2);
    Ref layer = CGLayerCreateWithContext(c, (CGSize){10, 10}, NULL);
    CHECK(layer && CGLayerGetSize(layer).width == 10);
    extern void *objc_msgSend(void), *sel_registerName(const char *);
    const void *(*send)(Ref, void *) = (void *)objc_msgSend;
    CHECK(send(layer, sel_registerName("self")) == layer);      /* an Objective-C object too */
    CGContextRef in = CGLayerGetContext(layer);
    CGContextSetRGBFillColor(in, 1, 0, 0, 1);
    CGContextFillRect(in, R(0, 0, 5, 5));
    CGContextFillRect(in, R(9.5, 9.5, .5, .5));          /* a pixel, as fine as the context */
    CGContextDrawLayerAtPoint(c, (CGPoint){10, 10}, layer);
    CGContextRestoreGState(c);
    CHECK(is(c, W, H, 25, 25, 255, 0, 0) && is(c, W, H, 35, 25, 255, 255, 255) && is(c, W, H, 25, 35, 255, 255, 255));
    CHECK(is(c, W, H, 39, 39, 255, 0, 0) && is(c, W, H, 38, 38, 255, 255, 255));
    CGContextDrawLayerInRect(c, R(50, 0, 50, 50), layer);
    CHECK(is(c, W, H, 60, 10, 255, 0, 0) && is(c, W, H, 90, 10, 255, 255, 255));
    CGLayerRelease(layer);
    CHECK(!CGLayerCreateWithContext(NULL, (CGSize){10, 10}, NULL));

    Ref font = CGFontCreateWithFontName(string("Helvetica"));
    c = white(W, H);
    CGContextSetRGBFillColor(c, 0, 0, 0, 1);
    CGContextSetFont(c, font);
    CGContextSetFontSize(c, 20);
    unsigned short glyphs[2] = {CGFontGetGlyphWithGlyphName(font, string("H")), CGFontGetGlyphWithGlyphName(font, string("H"))};
    CGContextShowGlyphsAtPositions(c, glyphs, (CGPoint[]){{5, 5}, {60, 70}}, 2);
    CHECK(ink(c, W, H, 5, 5, 25, 20) > 40 && ink(c, W, H, 60, 70, 80, 85) > 40 && !ink(c, W, H, 25, 5, 100, 60));

    struct source text = {"read in small pieces", 0};
    struct sequential calls = {0, few, NULL, NULL, done};
    Ref all = CGDataProviderCopyData(CGDataProviderCreateSequential(&text, &calls));
    CHECK(CFDataGetLength(all) == 20 && !memcmp(CFDataGetBytePtr(all), text.text, 20) && released == 1);

    Ref p3 = CGColorSpaceCreateWithName(kCGColorSpaceDisplayP3), profile = CGDataProviderCreateWithCFData(CGColorSpaceCopyICCData(p3));
    CGFloat range[6] = {0, 1, 0, 1, 0, 1};
    CHECK(CFEqual(CGColorSpaceCopyName(CGColorSpaceCreateICCBased(3, range, profile, NULL)), kCGColorSpaceDisplayP3));
    CHECK(CGColorSpaceGetNumberOfComponents(CGColorSpaceCreateICCBased(1, range, profile, CGColorSpaceCreateDeviceGray())) == 1);
    CHECK(!CGColorSpaceCreateICCBased(4, range, profile, NULL));

    Ref image = CGBitmapContextCreateImage(CGBitmapContextCreate(NULL, 2, 2, 8, 8, CGColorSpaceCreateDeviceRGB(), 2 | 0x2000));
    CHECK(CGImageGetByteOrderInfo(image) == 0x2000 && CGImageGetPixelFormatInfo(image) == 0);

    CHECK(!CGPreflightScreenCaptureAccess() && !CGDisplayCreateImageForRect(1, R(0, 0, 10, 10)));
    CHECK(!CGDisplayStreamCreate(1, 10, 10, 'BGRA', NULL, NULL) && !CGDisplayStreamGetRunLoopSource(NULL));
    CHECK(kCGDisplayShowDuplicateLowResolutionModes);

    Ref bold = CTFontDescriptorCreateCopyWithSymbolicTraits(CTFontDescriptorCreateWithNameAndSize(string("DejaVuSans"), 12), 2, 2);
    CHECK(bold && CTFontGetSymbolicTraits(CTFontCreateWithFontDescriptor(bold, 0, NULL)) & 2);
    CHECK(CTFontGetStringEncoding(font) == 0);
    puts("cglayer ok");
    return 0;
}
