/* Core Video's attached color tags survive CFDictionary ownership and
 * select the matching SDR profile, not a generic or guessed profile. */
#include "darwin.h"

typedef const void *CFRef;
extern CFRef const kCVImageBufferColorPrimariesKey, kCVImageBufferTransferFunctionKey, kCVImageBufferYCbCrMatrixKey;
extern CFRef const kCVImageBufferColorPrimaries_ITU_R_709_2, kCVImageBufferTransferFunction_ITU_R_709_2;
extern CFRef const kCVImageBufferYCbCrMatrix_ITU_R_709_2, kCVImageBufferTransferFunction_sRGB;
extern CFRef const kCVImageBufferTransferFunction_ITU_R_2100_HLG;
extern char kCFTypeDictionaryKeyCallBacks, kCFTypeDictionaryValueCallBacks;
CFRef CFDictionaryCreate(void *, const void **, const void **, long, const void *, const void *);
CFRef CVImageBufferCreateColorSpaceFromAttachments(CFRef);
CFRef CGColorSpaceGetName(CFRef);
size_t CGColorSpaceGetNumberOfComponents(CFRef);
CFRef __CFStringMakeConstantString(const char *);
unsigned char CFEqual(CFRef, CFRef);
void CFRelease(CFRef);

static CFRef profile(CFRef transfer, int count) {
    CFRef keys[] = {kCVImageBufferColorPrimariesKey, kCVImageBufferTransferFunctionKey, kCVImageBufferYCbCrMatrixKey};
    CFRef data[] = {kCVImageBufferColorPrimaries_ITU_R_709_2, transfer, kCVImageBufferYCbCrMatrix_ITU_R_709_2};
    CFRef attachments = CFDictionaryCreate(0, keys, data, count, &kCFTypeDictionaryKeyCallBacks,
                                            &kCFTypeDictionaryValueCallBacks);
    CFRef result = CVImageBufferCreateColorSpaceFromAttachments(attachments);
    CFRelease(attachments);
    return result;
}

int main(void) {
    CFRef bt709 = profile(kCVImageBufferTransferFunction_ITU_R_709_2, 3);
    if (!bt709 || CGColorSpaceGetNumberOfComponents(bt709) != 3 ||
        !CFEqual(CGColorSpaceGetName(bt709), __CFStringMakeConstantString("kCGColorSpaceITUR_709"))) return 1;
    CFRelease(bt709);
    CFRef srgb = profile(kCVImageBufferTransferFunction_sRGB, 3);
    if (!srgb || !CFEqual(CGColorSpaceGetName(srgb), __CFStringMakeConstantString("kCGColorSpaceSRGB"))) return 2;
    CFRelease(srgb);
    if (profile(kCVImageBufferTransferFunction_ITU_R_2100_HLG, 3)) return 3;
    if (profile(kCVImageBufferTransferFunction_ITU_R_709_2, 2)) return 4;
    if (CVImageBufferCreateColorSpaceFromAttachments(0)) return 5;
    puts("Core Video SDR attachment conversion ok");
    return 0;
}
