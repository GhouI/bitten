/* Reading PDF files: the file's objects, page boxes and rotation, drawing of
 * paths, text, shadings, images, soft masks and blended groups, encrypted
 * files, and files that are damaged. */
#include "cgpdf.h"
#include "pdf_samples.h"

/* No cross-reference table: it is found by looking for the objects. */
static const char file[] =
    "%PDF-1.4\n"
    "1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj\n"
    "2 0 obj << /Type /Pages /Count 2 /Kids [3 0 R 4 0 R] /MediaBox [0 0 200 100] /Resources 5 0 R >> endobj\n"
    "3 0 obj << /Type /Page /Parent 2 0 R /Contents [6 0 R 7 0 R] >> endobj\n"
    "4 0 obj << /Type /Page /Parent 2 0 R /Rotate 90 /CropBox [10 0 110 50] /Contents 8 0 R >> endobj\n"
    "5 0 obj << /Font << /F1 << /Type /Font /Subtype /Type1 /BaseFont /Helvetica >> >> /Shading << /S1 9 0 R >>\n"
    " /XObject << /Fm1 11 0 R >> /ExtGState << /Multiply << /BM /Multiply >> /Half << /ca .5 >>\n"
    " /Soft << /SMask << /S /Luminosity /G 12 0 R >> >> >> >> endobj\n"
    /* the streams of a page are one text, broken between words */
    "6 0 obj << /Length 58 >> stream\n1 0 0 rg 10 10 20 20 re f 0 1 0 RG 4 w 40 20 m 60 20 l S  \nendstream endobj\n"
    "7 0 obj << /Length 9999 >> stream\n"                                /* and a wrong length */
    "q 70 10 40 20 re W n /S1 sh Q\n"
    "BT /F1 20 Tf 10 60 Td (HHH) Tj ET\n"
    "q 20 0 0 20 120 10 cm BI /W 2 /H 2 /BPC 8 /CS /RGB /F /AHx ID ff0000 00ff00 0000ff 000000> EI Q\n"
    "q /Fm1 Do Q\n"
    "q /Half gs 0 0 0 rg 150 10 10 10 re f Q\n"
    "q /Soft gs 0 0 1 rg 100 60 40 20 re f Q\n"
    "0 0 0 1 k 170 10 10 10 re f 1 0 0 0 k 180 10 10 10 re f\n"
    "endstream endobj\n"
    "8 0 obj << /Length 33 >> stream\n1 0 0 rg 10 0 20 10 re f         \nendstream endobj\n"
    "9 0 obj << /ShadingType 2 /ColorSpace /DeviceRGB /Coords [70 0 110 0] /Function 10 0 R >> endobj\n"
    "10 0 obj << /FunctionType 4 /Domain [0 1] /Range [0 1 0 1 0 1] /Length 29 >> stream\n{ dup .5 gt { pop 1 } { pop 0 } ifelse 0 0 }\nendstream endobj\n"
    "11 0 obj << /Type /XObject /Subtype /Form /BBox [0 0 30 20] /Matrix [1 0 0 1 150 60] /Resources 5 0 R\n"
    " /Group << /S /Transparency /I true >> /Length 78 >> stream\n"
    "1 1 0 rg 0 0 20 20 re f /Multiply gs 0 1 1 rg 10 0 40 20 re f                 \nendstream endobj\n"
    "12 0 obj << /Type /XObject /Subtype /Form /BBox [100 60 120 80] /Group << /S /Transparency /CS /DeviceGray >> /Length 24 >> stream\n"
    "1 g 0 0 500 500 re f    \nendstream endobj\n"
    "trailer << /Root 1 0 R /Info << /Title (Caf\\351 \\(1\\)) /Subject <FEFF03A9> >> >>\n%%EOF\n";

static void objects(Ref d) {
    Ref s, a, info = CGPDFDocumentGetInfo(d), page = CGPDFPageGetDictionary(CGPDFDocumentGetPage(d, 1));
    char text[32];
    CHECK(CGPDFDictionaryGetString(info, "Title", &s) && CFStringGetCString(CGPDFStringCopyTextString(s), text, sizeof text, 0x08000100));
    CHECK(!strcmp(text, "Caf\xc3\xa9 (1)"));
    CHECK(CGPDFDictionaryGetString(info, "Subject", &s) && CFStringGetCString(CGPDFStringCopyTextString(s), text, sizeof text, 0x08000100));
    CHECK(!strcmp(text, "\xce\xa9"));
    const char *name = NULL;
    CHECK(CGPDFDictionaryGetName(page, "Type", &name) && !strcmp(name, "Page"));
    CHECK(!CGPDFDictionaryGetName(page, "Contents", &name) && !CGPDFDictionaryGetName(page, "Nothing", &name));
    CHECK(CGPDFDictionaryGetArray(page, "Contents", &a) && CGPDFArrayGetCount(a) == 2);
    Ref pages, box;
    long count = 0;
    CGFloat wide = 0;
    CHECK(CGPDFDictionaryGetDictionary(CGPDFDocumentGetCatalog(d), "Pages", &pages));
    CHECK(CGPDFDictionaryGetInteger(pages, "Count", &count) && count == 2);
    CHECK(CGPDFDictionaryGetArray(pages, "MediaBox", &box) && CGPDFArrayGetNumber(box, 2, &wide) && wide == 200);
    CHECK(!CGPDFArrayGetNumber(box, 4, &wide));
}

static void drawing(Ref d) {
    enum { W = 200, H = 100 };
    CGContextRef c = white(W, H);
    CGContextDrawPDFPage(c, CGPDFDocumentGetPage(d, 1));
#define IS(x, y, r, g, b) CHECK(is(c, W, H, x, y, r, g, b))
    IS(20, 20, 255, 0, 0); IS(5, 20, 255, 255, 255);
    IS(50, 20, 0, 255, 0); IS(50, 24, 255, 255, 255);
    IS(80, 20, 0, 0, 0); IS(100, 20, 255, 0, 0); IS(100, 35, 255, 255, 255);      /* a shading through a clip */
    int letters = ink(c, W, H, 10, 58, 60, 80);
    CHECK(letters > 100 && letters < 500 && !ink(c, W, H, 60, 58, 95, 80));
    IS(122, 28, 255, 0, 0); IS(138, 28, 0, 255, 0); IS(122, 12, 0, 0, 255); IS(138, 12, 0, 0, 0);
    /* in a group: yellow, green where cyan multiplies it, cyan, and its box's end */
    IS(155, 70, 255, 255, 0); IS(165, 70, 0, 255, 0); IS(175, 70, 0, 255, 255); IS(185, 70, 255, 255, 255);
    IS(155, 15, 128, 128, 128);
    IS(110, 70, 0, 0, 255); IS(130, 70, 255, 255, 255);                          /* the mask ends half way */
    IS(175, 15, 0, 0, 0); IS(185, 15, 0, 255, 255);
    CGContextRelease(c);
}

static void turned(Ref d) {
    Ref p = CGPDFDocumentGetPage(d, 2);
    CHECK(CGPDFPageGetRotationAngle(p) == 90 && CGPDFPageGetRotationAngle(CGPDFDocumentGetPage(d, 1)) == 0);
    CGRect media = CGPDFPageGetBoxRect(p, 0), crop = CGPDFPageGetBoxRect(p, 1), art = CGPDFPageGetBoxRect(p, 4);
    CHECK(media.size.width == 200 && media.size.height == 100);
    CHECK(crop.origin.x == 10 && crop.size.width == 100 && crop.size.height == 50);
    CHECK(!memcmp(&art, &crop, sizeof art));
    /* 100x50 turned is 50x100: the lower left corner goes to the upper left */
    CGContextRef c = white(50, 100);
    CGContextConcatCTM(c, CGPDFPageGetDrawingTransform(p, 1, R(0, 0, 50, 100), 0, 1));
    CGContextDrawPDFPage(c, p);
    CHECK(is(c, 50, 100, 5, 90, 255, 0, 0) && is(c, 50, 100, 5, 75, 255, 255, 255) && is(c, 50, 100, 15, 90, 255, 255, 255));
    CGContextRelease(c);
    /* made smaller to fit, never larger */
    CGAffineTransform half = CGPDFPageGetDrawingTransform(p, 1, R(0, 0, 25, 50), 0, 1), same = CGPDFPageGetDrawingTransform(p, 1, R(0, 0, 500, 1000), 0, 1);
    CHECK(half.b == -0.5 && half.c == 0.5 && same.b == -1 && same.c == 1);
}

static void sealed(const void *bytes, size_t n) {
    Ref d = open_pdf(bytes, n), title;
    CHECK(d && CGPDFDocumentIsEncrypted(d) && !CGPDFDocumentIsUnlocked(d));
    CHECK(CGPDFDocumentGetNumberOfPages(d) == 0 && !CGPDFDocumentGetPage(d, 1));
    CHECK(!CGPDFDocumentUnlockWithPassword(d, "wrong") && !CGPDFDocumentIsUnlocked(d));
    CHECK(CGPDFDocumentUnlockWithPassword(d, "open sesame") && CGPDFDocumentIsUnlocked(d));
    CHECK(CGPDFDocumentGetNumberOfPages(d) == 1);
    CHECK(CGPDFDictionaryGetString(CGPDFDocumentGetInfo(d), "Title", &title) && CFEqual(CGPDFStringCopyTextString(title), string("Sealed")));
    CGContextRef c = white(100, 80);
    CGContextDrawPDFPage(c, CGPDFDocumentGetPage(d, 1));
    CHECK(is(c, 100, 80, 20, 20, 255, 0, 0) && is(c, 100, 80, 70, 50, 0, 0, 255) && is(c, 100, 80, 45, 35, 255, 255, 255));
    CGContextRelease(c);
    CGPDFDocumentRelease(d);
    d = open_pdf(bytes, n);
    CHECK(CGPDFDocumentUnlockWithPassword(d, "owner") && CGPDFDocumentGetNumberOfPages(d) == 1);
    CGPDFDocumentRelease(d);
}

int main(void) {
    Ref d = open_pdf(file, sizeof file - 1);
    CHECK(d && CGPDFDocumentGetNumberOfPages(d) == 2);
    CHECK(!CGPDFDocumentIsEncrypted(d) && CGPDFDocumentIsUnlocked(d));
    CHECK(!CGPDFDocumentGetPage(d, 0) && !CGPDFDocumentGetPage(d, 3));
    objects(d);
    drawing(d);
    turned(d);
    /* they are Objective-C objects too, which a program keeps in an NSArray */
    extern void *objc_msgSend(void), *sel_registerName(const char *);
    const void *(*send)(Ref, void *) = (void *)objc_msgSend;
    CHECK(send(d, sel_registerName("retain")) == d && send(CGPDFDocumentGetPage(d, 1), sel_registerName("self")));
    CGPDFDocumentRelease(d);
    CGPDFDocumentRelease(d);
    sealed(pdf_aes256, sizeof pdf_aes256);
    sealed(pdf_rc4, sizeof pdf_rc4);
    /* not a PDF, and a file cut anywhere: no page or a page, but no crash */
    CHECK(!open_pdf("GIF89a", 6) && !open_pdf(file, 12));
    for (size_t n = 40; n < sizeof file; n += 97) {
        Ref cut = open_pdf(file, n), page = cut ? CGPDFDocumentGetPage(cut, 1) : NULL;
        CGContextRef c = white(200, 100);
        if (page) CGContextDrawPDFPage(c, page);
        CGContextRelease(c);
        if (cut) CGPDFDocumentRelease(cut);
    }
    puts("pdf ok");
    return 0;
}
