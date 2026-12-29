/* What the PDF tests use of CoreGraphics. */
#ifndef TESTS_CGPDF_H
#define TESTS_CGPDF_H
#include "darwin.h"
typedef double CGFloat;
typedef struct { CGFloat x, y; } CGPoint;
typedef struct { CGFloat width, height; } CGSize;
typedef struct { CGPoint origin; CGSize size; } CGRect;
typedef struct { CGFloat a, b, c, d, tx, ty; } CGAffineTransform;
typedef const void *Ref;
typedef void *CGContextRef;
#define R(x, y, w, h) ((CGRect){{x, y}, {w, h}})

void CFRelease(Ref);
Ref CFStringCreateWithCString(Ref, const char *, uint32_t);
unsigned char CFStringGetCString(Ref, char *, long, uint32_t), CFEqual(Ref, Ref);
Ref CFDataCreate(Ref, const void *, long);
void *CFDataCreateMutable(Ref, long);
const uint8_t *CFDataGetBytePtr(Ref);
long CFDataGetLength(Ref);
Ref CFDictionaryCreate(Ref, const void **, const void **, long, const void *, const void *);
extern const char kCFTypeDictionaryKeyCallBacks[], kCFTypeDictionaryValueCallBacks[];

Ref CGColorSpaceCreateDeviceRGB(void), CGDataProviderCreateWithCFData(Ref), CGDataConsumerCreateWithCFData(void *);
CGContextRef CGBitmapContextCreate(void *, size_t, size_t, size_t, size_t, Ref, uint32_t);
uint8_t *CGBitmapContextGetData(CGContextRef);
Ref CGBitmapContextCreateImage(CGContextRef);
void CGContextRelease(CGContextRef), CGContextSaveGState(CGContextRef), CGContextRestoreGState(CGContextRef);
void CGContextSetRGBFillColor(CGContextRef, CGFloat, CGFloat, CGFloat, CGFloat), CGContextFillRect(CGContextRef, CGRect);
void CGContextTranslateCTM(CGContextRef, CGFloat, CGFloat), CGContextScaleCTM(CGContextRef, CGFloat, CGFloat);
void CGContextConcatCTM(CGContextRef, CGAffineTransform), CGContextSetAlpha(CGContextRef, CGFloat), CGContextSetBlendMode(CGContextRef, int);
void CGContextDrawImage(CGContextRef, CGRect, Ref), CGContextClipToRect(CGContextRef, CGRect);
void CGContextBeginTransparencyLayer(CGContextRef, Ref), CGContextEndTransparencyLayer(CGContextRef);

Ref CGPDFDocumentCreateWithProvider(Ref), CGPDFDocumentGetPage(Ref, size_t), CGPDFDocumentGetInfo(Ref), CGPDFDocumentGetCatalog(Ref);
void CGPDFDocumentRelease(Ref);
size_t CGPDFDocumentGetNumberOfPages(Ref);
_Bool CGPDFDocumentIsEncrypted(Ref), CGPDFDocumentIsUnlocked(Ref), CGPDFDocumentUnlockWithPassword(Ref, const char *);
CGRect CGPDFPageGetBoxRect(Ref, int);
int CGPDFPageGetRotationAngle(Ref);
Ref CGPDFPageGetDictionary(Ref);
CGAffineTransform CGPDFPageGetDrawingTransform(Ref, int, CGRect, int, _Bool);
void CGContextDrawPDFPage(CGContextRef, Ref);
_Bool CGPDFDictionaryGetString(Ref, const char *, Ref *), CGPDFDictionaryGetName(Ref, const char *, const char **);
_Bool CGPDFDictionaryGetInteger(Ref, const char *, long *), CGPDFDictionaryGetNumber(Ref, const char *, CGFloat *);
_Bool CGPDFDictionaryGetArray(Ref, const char *, Ref *), CGPDFDictionaryGetDictionary(Ref, const char *, Ref *);
_Bool CGPDFDictionaryGetStream(Ref, const char *, Ref *), CGPDFArrayGetNumber(Ref, size_t, CGFloat *);
size_t CGPDFArrayGetCount(Ref), CGPDFDictionaryGetCount(Ref);
Ref CGPDFStringCopyTextString(Ref), CGPDFStreamCopyData(Ref, int *);

CGContextRef CGPDFContextCreate(Ref, const CGRect *, Ref);
void CGPDFContextBeginPage(CGContextRef, Ref), CGPDFContextEndPage(CGContextRef), CGPDFContextClose(CGContextRef);
void CGContextBeginPage(CGContextRef, const CGRect *), CGContextEndPage(CGContextRef);

static inline Ref string(const char *s) { return CFStringCreateWithCString(0, s, 0x08000100); }
static inline Ref open_pdf(const void *bytes, size_t n) {
    return CGPDFDocumentCreateWithProvider(CGDataProviderCreateWithCFData(CFDataCreate(0, bytes, (long)n)));
}
/* A white bitmap, and its pixel at (x, y) with y up. */
static inline CGContextRef white(size_t w, size_t h) {
    CGContextRef c = CGBitmapContextCreate(NULL, w, h, 8, w * 4, CGColorSpaceCreateDeviceRGB(), 1);
    CGContextSetRGBFillColor(c, 1, 1, 1, 1);
    CGContextFillRect(c, R(0, 0, w, h));
    return c;
}
static inline int is(CGContextRef c, size_t w, size_t h, int x, int y, int r, int g, int b) {
    const uint8_t *p = CGBitmapContextGetData(c) + ((h - 1 - (size_t)y) * w + (size_t)x) * 4;
    int dr = p[0] - r, dg = p[1] - g, db = p[2] - b;
    if (dr * dr <= 16 && dg * dg <= 16 && db * db <= 16) return 1;
    printf("at %d,%d: %d %d %d, not %d %d %d\n", x, y, p[0], p[1], p[2], r, g, b);
    return 0;
}
/* Pixels darker than half inside a rectangle. */
static inline int ink(CGContextRef c, size_t w, size_t h, int x0, int y0, int x1, int y1) {
    int n = 0;
    for (int y = y0; y < y1; y++)
        for (int x = x0; x < x1; x++) n += CGBitmapContextGetData(c)[((h - 1 - (size_t)y) * w + (size_t)x) * 4 + 1] < 128;
    return n;
}
#endif
