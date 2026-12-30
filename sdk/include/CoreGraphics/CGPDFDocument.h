/* PDF documents and their pages (src/frameworks/coregraphics/pdf_api.c). */
#ifndef BITTEN_CGPDFDOCUMENT_H
#define BITTEN_CGPDFDOCUMENT_H
#include <CoreGraphics/CGContext.h>

typedef struct CGPDFDocument *CGPDFDocumentRef;
typedef struct CGPDFPage *CGPDFPageRef;
typedef CF_ENUM(int32_t, CGPDFBox) { kCGPDFMediaBox = 0, kCGPDFCropBox = 1, kCGPDFBleedBox = 2, kCGPDFTrimBox = 3, kCGPDFArtBox = 4 };

CGPDFDocumentRef _Nullable CGPDFDocumentCreateWithProvider(CGDataProviderRef _Nullable provider);
void CGPDFDocumentRelease(CGPDFDocumentRef _Nullable document);
size_t CGPDFDocumentGetNumberOfPages(CGPDFDocumentRef _Nullable document);
CGPDFPageRef _Nullable CGPDFDocumentGetPage(CGPDFDocumentRef _Nullable document, size_t pageNumber);
CGRect CGPDFPageGetBoxRect(CGPDFPageRef _Nullable page, CGPDFBox box);
int CGPDFPageGetRotationAngle(CGPDFPageRef _Nullable page);
CGAffineTransform CGPDFPageGetDrawingTransform(CGPDFPageRef _Nullable page, CGPDFBox box, CGRect rect, int rotate, bool preserveAspectRatio);
void CGContextDrawPDFPage(CGContextRef _Nullable c, CGPDFPageRef _Nullable page);
#endif
