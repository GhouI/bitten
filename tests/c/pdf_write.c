/* Writing PDF files: what is drawn into one is there when it is opened and
 * drawn again, pages keep their sizes, and a page of another file goes in as
 * it is. */
#include "cgpdf.h"

extern Ref kCGPDFContextTitle, kCGPDFContextUserPassword, kCGPDFContextMediaBox, kCTFontAttributeName;
Ref CTFontCreateWithName(Ref, CGFloat, const void *), CFAttributedStringCreate(Ref, Ref, Ref), CTLineCreateWithAttributedString(Ref);
void CTLineDraw(Ref, CGContextRef), CGContextSetTextPosition(CGContextRef, CGFloat, CGFloat);
Ref CGGradientCreateWithColorComponents(Ref, const CGFloat *, const CGFloat *, size_t);
void CGContextDrawLinearGradient(CGContextRef, Ref, CGPoint, CGPoint, uint32_t);

static Ref one(Ref key, Ref value) { return CFDictionaryCreate(0, &key, &value, 1, kCFTypeDictionaryKeyCallBacks, kCFTypeDictionaryValueCallBacks); }
static void text(CGContextRef c, const char *font, CGFloat x, CGFloat y, const char *s) {
    CGContextSetTextPosition(c, x, y);
    CTLineDraw(CTLineCreateWithAttributedString(CFAttributedStringCreate(0, string(s), one(kCTFontAttributeName, CTFontCreateWithName(string(font), 20, NULL)))), c);
}
static void picture(CGContextRef c) {
    CGContextSetRGBFillColor(c, 1, 0, 0, 1);
    CGContextFillRect(c, R(10, 10, 20, 20));
    CGContextSaveGState(c);
    CGContextSetAlpha(c, 0.5);
    CGContextBeginTransparencyLayer(c, NULL);
    CGContextSetRGBFillColor(c, 0, 0, 0, 1);
    CGContextFillRect(c, R(40, 10, 20, 20));
    CGContextSetRGBFillColor(c, 0, 0, 1, 1);
    CGContextFillRect(c, R(50, 10, 20, 20));
    CGContextEndTransparencyLayer(c);
    CGContextRestoreGState(c);
    CGContextSaveGState(c);
    CGContextSetRGBFillColor(c, 1, 1, 0, 1);
    CGContextFillRect(c, R(80, 10, 20, 20));
    CGContextSetBlendMode(c, 1);                                /* multiply */
    CGContextSetRGBFillColor(c, 0, 1, 1, 1);
    CGContextFillRect(c, R(90, 10, 20, 20));
    CGContextRestoreGState(c);
    /* an image half clear: red above, nothing below */
    uint8_t px[4 * 4 * 4] = {0};
    for (int i = 0; i < 8; i++) px[i * 4] = px[i * 4 + 3] = 255;
    Ref image = CGBitmapContextCreateImage(CGBitmapContextCreate(px, 4, 4, 8, 16, CGColorSpaceCreateDeviceRGB(), 1));
    CGContextDrawImage(c, R(120, 10, 20, 20), image);
    CGFloat colours[8] = {1, 0, 0, 1, 0, 0, 1, 1}, at[2] = {0, 1};
    CGContextSaveGState(c);
    CGContextClipToRect(c, R(150, 10, 40, 20));
    CGContextDrawLinearGradient(c, CGGradientCreateWithColorComponents(CGColorSpaceCreateDeviceRGB(), colours, at, 2), (CGPoint){160, 0}, (CGPoint){180, 0}, 3);
    CGContextRestoreGState(c);
    text(c, "Helvetica", 10, 60, "HH \xc3\xa9");
    text(c, "NimbusRoman-Regular", 100, 60, "HH \xc3\xa9");       /* CFF outlines, where it is installed */
}
static void same(CGContextRef c) {
    enum { W = 200, H = 100 };
    CHECK(is(c, W, H, 20, 20, 255, 0, 0) && is(c, W, H, 35, 20, 255, 255, 255));
    CHECK(is(c, W, H, 45, 20, 128, 128, 128) && is(c, W, H, 55, 20, 128, 128, 255) && is(c, W, H, 65, 20, 128, 128, 255));
    CHECK(is(c, W, H, 85, 20, 255, 255, 0) && is(c, W, H, 95, 20, 0, 255, 0) && is(c, W, H, 105, 20, 0, 255, 255));
    CHECK(is(c, W, H, 130, 27, 255, 0, 0) && is(c, W, H, 130, 12, 255, 255, 255));
    CHECK(is(c, W, H, 153, 20, 255, 0, 0) && is(c, W, H, 187, 20, 0, 0, 255) && is(c, W, H, 145, 20, 255, 255, 255));
    CHECK(ink(c, W, H, 10, 58, 60, 85) > 80 && ink(c, W, H, 100, 58, 150, 85) > 60);
}

int main(void) {
    void *bytes = CFDataCreateMutable(0, 0);
    CGRect media = R(0, 0, 200, 100), tall = R(0, 0, 50, 300);
    CGContextRef c = CGPDFContextCreate(CGDataConsumerCreateWithCFData(bytes), &media, one(kCGPDFContextTitle, string("T\xc3\xaftle \xce\xa9")));
    CHECK(c);
    CGPDFContextBeginPage(c, NULL);
    picture(c);
    CGPDFContextEndPage(c);
    CGContextBeginPage(c, &tall);
    /* the state is new on every page */
    CGContextFillRect(c, R(0, 0, 10, 10));
    CGContextEndPage(c);
    CGPDFContextBeginPage(c, one(kCGPDFContextMediaBox, CFDataCreate(0, &tall, sizeof tall)));
    CGPDFContextEndPage(c);
    CGPDFContextClose(c);
    CGContextRelease(c);

    long n = CFDataGetLength(bytes);
    CHECK(n > 500 && !memcmp(CFDataGetBytePtr(bytes), "%PDF-1.", 7));
    Ref d = open_pdf(CFDataGetBytePtr(bytes), (size_t)n), title;
    CHECK(d && CGPDFDocumentGetNumberOfPages(d) == 3);
    CHECK(CGPDFDictionaryGetString(CGPDFDocumentGetInfo(d), "Title", &title) && CFEqual(CGPDFStringCopyTextString(title), string("T\xc3\xaftle \xce\xa9")));
    CGRect box = CGPDFPageGetBoxRect(CGPDFDocumentGetPage(d, 1), 0);
    CHECK(box.size.width == 200 && box.size.height == 100);
    for (size_t i = 2; i <= 3; i++) {
        box = CGPDFPageGetBoxRect(CGPDFDocumentGetPage(d, i), 0);
        CHECK(box.size.width == 50 && box.size.height == 300);
    }
    CGContextRef direct = white(200, 100), read = white(200, 100), second = white(50, 300);
    picture(direct);
    same(direct);
    CGContextDrawPDFPage(read, CGPDFDocumentGetPage(d, 1));
    same(read);
    CGContextDrawPDFPage(second, CGPDFDocumentGetPage(d, 2));
    CHECK(is(second, 50, 300, 5, 5, 0, 0, 0) && is(second, 50, 300, 15, 5, 255, 255, 255));

    /* a page of that file in another, at half its size: still a form and its
     * fonts, not a picture of them */
    void *again = CFDataCreateMutable(0, 0);
    c = CGPDFContextCreate(CGDataConsumerCreateWithCFData(again), &media, NULL);
    CGPDFContextBeginPage(c, NULL);
    CGContextTranslateCTM(c, 100, 0);
    CGContextScaleCTM(c, 0.5, 0.5);
    CGContextDrawPDFPage(c, CGPDFDocumentGetPage(d, 1));
    CGPDFContextEndPage(c);
    CGContextRelease(c);                                        /* which closes it */
    CGPDFDocumentRelease(d);
    d = open_pdf(CFDataGetBytePtr(again), (size_t)CFDataGetLength(again));
    CHECK(d && CGPDFDocumentGetNumberOfPages(d) == 1);
    CGContextRef half = white(200, 100);
    CGContextDrawPDFPage(half, CGPDFDocumentGetPage(d, 1));
    CHECK(is(half, 200, 100, 110, 10, 255, 0, 0) && is(half, 200, 100, 20, 20, 255, 255, 255) && ink(half, 200, 100, 105, 29, 130, 43) > 15);
    Ref resources, objects;
    CHECK(CGPDFDictionaryGetDictionary(CGPDFPageGetDictionary(CGPDFDocumentGetPage(d, 1)), "Resources", &resources));
    CHECK(CGPDFDictionaryGetDictionary(resources, "XObject", &objects) && CGPDFDictionaryGetCount(objects) == 1);

    /* a password is not promised where it would not be kept */
    CHECK(!CGPDFContextCreate(CGDataConsumerCreateWithCFData(CFDataCreateMutable(0, 0)), &media, one(kCGPDFContextUserPassword, string("x"))));
    puts("pdf_write ok");
    return 0;
}
