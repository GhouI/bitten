/* CoreVideo image buffer color attachment constants and CGColorSpace resolution. */
#include "darwin.h"

typedef const void *CFRef;

extern CFRef const kCVImageBufferCGColorSpaceKey;
extern CFRef const kCVImageBufferColorPrimariesKey, kCVImageBufferTransferFunctionKey;
extern CFRef const kCVImageBufferYCbCrMatrixKey, kCVImageBufferICCProfileKey;
extern CFRef const kCVImageBufferColorPrimaries_ITU_R_709_2;
extern CFRef const kCVImageBufferColorPrimaries_SMPTE_C;
extern CFRef const kCVImageBufferColorPrimaries_EBU_3213;
extern CFRef const kCVImageBufferColorPrimaries_P3_D65;
extern CFRef const kCVImageBufferColorPrimaries_DCI_P3;
extern CFRef const kCVImageBufferColorPrimaries_ITU_R_2020;
extern CFRef const kCVImageBufferTransferFunction_ITU_R_709_2;
extern CFRef const kCVImageBufferTransferFunction_sRGB;
extern CFRef const kCVImageBufferTransferFunction_Linear;
extern CFRef const kCVImageBufferTransferFunction_ITU_R_2020;
extern CFRef const kCVImageBufferTransferFunction_ITU_R_2100_HLG;
extern CFRef const kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ;
extern CFRef const kCVImageBufferYCbCrMatrix_ITU_R_709_2;
extern CFRef const kCVImageBufferYCbCrMatrix_ITU_R_601_4;
extern CFRef const kCVImageBufferYCbCrMatrix_ITU_R_2020;

extern CFRef const kCGColorSpaceITUR_709;
extern CFRef const kCGColorSpaceSRGB;
extern CFRef const kCGColorSpaceLinearSRGB;
extern CFRef const kCGColorSpaceDisplayP3;
extern CFRef const kCGColorSpaceLinearDisplayP3;
extern CFRef const kCGColorSpaceDCIP3;
extern CFRef const kCGColorSpaceITUR_2020;

extern const char kCFTypeDictionaryKeyCallBacks[], kCFTypeDictionaryValueCallBacks[];
CFRef CFDictionaryCreate(CFRef, const void **, const void **, long, const void *, const void *);
CFRef CVImageBufferCreateColorSpaceFromAttachments(CFRef);
CFRef CGColorSpaceCreateWithName(CFRef);
CFRef CGColorSpaceGetName(CFRef);
size_t CGColorSpaceGetNumberOfComponents(CFRef);
unsigned char CGColorSpaceIsWideGamutRGB(CFRef);
CFRef __CFStringMakeConstantString(const char *);
unsigned char CFEqual(CFRef, CFRef);
long CFGetRetainCount(CFRef);
void CFRelease(CFRef);

static CFRef make_space(CFRef primaries, CFRef transfer, CFRef matrix) {
    CFRef keys[3], vals[3];
    long n = 0;
    if (primaries) { keys[n] = kCVImageBufferColorPrimariesKey; vals[n] = primaries; n++; }
    if (transfer) { keys[n] = kCVImageBufferTransferFunctionKey; vals[n] = transfer; n++; }
    if (matrix) { keys[n] = kCVImageBufferYCbCrMatrixKey; vals[n] = matrix; n++; }
    CFRef attachments = CFDictionaryCreate(NULL, keys, vals, n, kCFTypeDictionaryKeyCallBacks,
                                           kCFTypeDictionaryValueCallBacks);
    CHECK(attachments != NULL);
    CFRef cs = CVImageBufferCreateColorSpaceFromAttachments(attachments);
    CFRelease(attachments);
    return cs;
}

int main(void) {
    /* Rec.709 (with YCbCr matrix and RGB without matrix) + ownership refcount */
    CFRef bt709 = make_space(kCVImageBufferColorPrimaries_ITU_R_709_2,
                             kCVImageBufferTransferFunction_ITU_R_709_2,
                             kCVImageBufferYCbCrMatrix_ITU_R_709_2);
    CHECK(bt709 && CFGetRetainCount(bt709) == 1);
    CHECK(CGColorSpaceGetNumberOfComponents(bt709) == 3);
    CHECK(CFEqual(CGColorSpaceGetName(bt709), kCGColorSpaceITUR_709));
    CHECK(!CGColorSpaceIsWideGamutRGB(bt709));
    CFRelease(bt709);

    CFRef bt709_rgb = make_space(kCVImageBufferColorPrimaries_ITU_R_709_2,
                                 kCVImageBufferTransferFunction_ITU_R_709_2, NULL);
    CHECK(bt709_rgb && CFEqual(CGColorSpaceGetName(bt709_rgb), kCGColorSpaceITUR_709));
    CFRelease(bt709_rgb);

    /* sRGB and Linear sRGB */
    CFRef srgb = make_space(kCVImageBufferColorPrimaries_ITU_R_709_2,
                            kCVImageBufferTransferFunction_sRGB,
                            kCVImageBufferYCbCrMatrix_ITU_R_709_2);
    CHECK(srgb && CFEqual(CGColorSpaceGetName(srgb), kCGColorSpaceSRGB));
    CFRelease(srgb);

    CFRef lin = make_space(kCVImageBufferColorPrimaries_ITU_R_709_2,
                           kCVImageBufferTransferFunction_Linear, NULL);
    CHECK(lin && CFEqual(CGColorSpaceGetName(lin), kCGColorSpaceLinearSRGB));
    CFRelease(lin);

    /* Rec.601 NTSC (SMPTE_C) & PAL (EBU_3213) */
    CFRef ntsc = make_space(kCVImageBufferColorPrimaries_SMPTE_C,
                            kCVImageBufferTransferFunction_ITU_R_709_2,
                            kCVImageBufferYCbCrMatrix_ITU_R_601_4);
    CHECK(ntsc && CGColorSpaceGetNumberOfComponents(ntsc) == 3 &&
          CFEqual(CGColorSpaceGetName(ntsc), kCGColorSpaceITUR_709));
    CFRelease(ntsc);

    CFRef pal = make_space(kCVImageBufferColorPrimaries_EBU_3213,
                           kCVImageBufferTransferFunction_sRGB,
                           kCVImageBufferYCbCrMatrix_ITU_R_601_4);
    CHECK(pal && CFEqual(CGColorSpaceGetName(pal), kCGColorSpaceSRGB));
    CFRelease(pal);

    /* Display P3, Linear Display P3, DCI-P3, and SDR Rec.2020 */
    CFRef p3 = make_space(kCVImageBufferColorPrimaries_P3_D65,
                          kCVImageBufferTransferFunction_sRGB,
                          kCVImageBufferYCbCrMatrix_ITU_R_709_2);
    CHECK(p3 && CFEqual(CGColorSpaceGetName(p3), kCGColorSpaceDisplayP3) && CGColorSpaceIsWideGamutRGB(p3));
    CFRelease(p3);

    CFRef lin_p3 = make_space(kCVImageBufferColorPrimaries_P3_D65,
                              kCVImageBufferTransferFunction_Linear, NULL);
    CHECK(lin_p3 && CFEqual(CGColorSpaceGetName(lin_p3), kCGColorSpaceLinearDisplayP3));
    CFRelease(lin_p3);

    CFRef dci = make_space(kCVImageBufferColorPrimaries_DCI_P3,
                           kCVImageBufferTransferFunction_sRGB, NULL);
    CHECK(dci && CFEqual(CGColorSpaceGetName(dci), kCGColorSpaceDCIP3) && CGColorSpaceIsWideGamutRGB(dci));
    CFRelease(dci);

    CFRef bt2020 = make_space(kCVImageBufferColorPrimaries_ITU_R_2020,
                              kCVImageBufferTransferFunction_ITU_R_2020,
                              kCVImageBufferYCbCrMatrix_ITU_R_2020);
    CHECK(bt2020 && CFEqual(CGColorSpaceGetName(bt2020), kCGColorSpaceITUR_2020) &&
          CGColorSpaceIsWideGamutRGB(bt2020));
    CFRelease(bt2020);

    /* Explicit CGColorSpace attachment retains (+1 Create rule) */
    CFRef attached_cs = CGColorSpaceCreateWithName(kCGColorSpaceDisplayP3);
    CHECK(attached_cs && CFGetRetainCount(attached_cs) == 1);
    CFRef cs_key = kCVImageBufferCGColorSpaceKey;
    CFRef cs_dict = CFDictionaryCreate(NULL, &cs_key, &attached_cs, 1,
                                       kCFTypeDictionaryKeyCallBacks, kCFTypeDictionaryValueCallBacks);
    CHECK(CFGetRetainCount(attached_cs) == 2);
    CFRef returned_cs = CVImageBufferCreateColorSpaceFromAttachments(cs_dict);
    CHECK(returned_cs == attached_cs && CFGetRetainCount(attached_cs) == 3);
    CFRelease(cs_dict);
    CHECK(CFGetRetainCount(attached_cs) == 2);
    CFRelease(returned_cs);
    CHECK(CFGetRetainCount(attached_cs) == 1);
    CFRelease(attached_cs);

    /* Negative cases: NULL, non-dict, incomplete, unknown, ICC profile, HDR */
    CHECK(CVImageBufferCreateColorSpaceFromAttachments(NULL) == NULL);
    CHECK(CVImageBufferCreateColorSpaceFromAttachments(__CFStringMakeConstantString("bad")) == NULL);
    CHECK(make_space(kCVImageBufferColorPrimaries_ITU_R_709_2, NULL, kCVImageBufferYCbCrMatrix_ITU_R_709_2) == NULL);
    CHECK(make_space(NULL, kCVImageBufferTransferFunction_sRGB, kCVImageBufferYCbCrMatrix_ITU_R_709_2) == NULL);
    CHECK(make_space(__CFStringMakeConstantString("UnknownPrimaries"),
                     kCVImageBufferTransferFunction_sRGB, NULL) == NULL);
    CHECK(make_space(kCVImageBufferColorPrimaries_ITU_R_709_2,
                     kCVImageBufferTransferFunction_sRGB,
                     __CFStringMakeConstantString("UnknownMatrix")) == NULL);
    CHECK(make_space(kCVImageBufferColorPrimaries_ITU_R_709_2,
                     kCVImageBufferTransferFunction_ITU_R_2100_HLG,
                     kCVImageBufferYCbCrMatrix_ITU_R_709_2) == NULL);
    CHECK(make_space(kCVImageBufferColorPrimaries_ITU_R_2020,
                     kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ,
                     kCVImageBufferYCbCrMatrix_ITU_R_2020) == NULL);

    CFRef icc_keys[3] = {kCVImageBufferICCProfileKey, kCVImageBufferColorPrimariesKey, kCVImageBufferTransferFunctionKey};
    CFRef icc_vals[3] = {__CFStringMakeConstantString("blob"),
                         kCVImageBufferColorPrimaries_ITU_R_709_2,
                         kCVImageBufferTransferFunction_sRGB};
    CFRef icc_dict = CFDictionaryCreate(NULL, icc_keys, icc_vals, 3,
                                        kCFTypeDictionaryKeyCallBacks, kCFTypeDictionaryValueCallBacks);
    CHECK(CVImageBufferCreateColorSpaceFromAttachments(icc_dict) == NULL);
    CFRelease(icc_dict);

    puts("CoreVideo colorspace ok");
    return 0;
}
