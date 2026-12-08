/* Translate Core Video's standard SDR image attachments to a named Core
 * Graphics profile. Unrepresented profiles are not silently relabeled. */
#include "dx.h"
#include "../coregraphics/cg.h"

struct cf_string *d___CFStringMakeConstantString(const char *bytes);

#define IMAGE_TAGS(X) \
    X(kCVImageBufferColorPrimariesKey, "ColorPrimaries") \
    X(kCVImageBufferTransferFunctionKey, "TransferFunction") \
    X(kCVImageBufferYCbCrMatrixKey, "YCbCrMatrix") \
    X(kCVImageBufferICCProfileKey, "ICCProfile") \
    X(kCVImageBufferColorPrimaries_ITU_R_709_2, "ITU_R_709_2") \
    X(kCVImageBufferTransferFunction_ITU_R_709_2, "ITU_R_709_2") \
    X(kCVImageBufferYCbCrMatrix_ITU_R_709_2, "ITU_R_709_2") \
    X(kCVImageBufferTransferFunction_sRGB, "sRGB") \
    X(kCVImageBufferTransferFunction_Linear, "Linear") \
    X(kCVImageBufferGammaLevelKey, "GammaLevel") \
    X(kCVImageBufferColorPrimaries_EBU_3213, "EBU_3213") \
    X(kCVImageBufferColorPrimaries_SMPTE_C, "SMPTE_C") \
    X(kCVImageBufferColorPrimaries_ITU_R_2020, "ITU_R_2020") \
    X(kCVImageBufferYCbCrMatrix_ITU_R_2020, "ITU_R_2020") \
    X(kCVImageBufferYCbCrMatrix_ITU_R_601_4, "ITU_R_601_4") \
    X(kCVImageBufferYCbCrMatrix_SMPTE_240M_1995, "SMPTE_240M_1995") \
    X(kCVImageBufferTransferFunction_SMPTE_240M_1995, "SMPTE_240M_1995") \
    X(kCVImageBufferTransferFunction_ITU_R_2020, "ITU_R_2020") \
    X(kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ, "SMPTE_ST_2084_PQ") \
    X(kCVImageBufferTransferFunction_ITU_R_2100_HLG, "ITU_R_2100_HLG") \
    X(kCVImageBufferTransferFunction_SMPTE_ST_428_1, "SMPTE_ST_428_1") \
    X(kCVImageBufferTransferFunction_UseGamma, "UseGamma")

#define DECLARE(tag, value) static const void *tag; DX_EXPORT("_" #tag, &tag);
IMAGE_TAGS(DECLARE)
#undef DECLARE

__attribute__((constructor)) static void image_tags(void) {
#define INITIALIZE(tag, value) tag = d___CFStringMakeConstantString(value);
    IMAGE_TAGS(INITIALIZE)
#undef INITIALIZE
}

static struct cg_colorspace *d_CVImageBufferCreateColorSpaceFromAttachments(const struct cf_dict *attachments) {
    if (!attachments || d_CFDictionaryGetValue(attachments, kCVImageBufferICCProfileKey)) return NULL;
    const void *primaries = d_CFDictionaryGetValue(attachments, kCVImageBufferColorPrimariesKey);
    const void *transfer = d_CFDictionaryGetValue(attachments, kCVImageBufferTransferFunctionKey);
    const void *matrix = d_CFDictionaryGetValue(attachments, kCVImageBufferYCbCrMatrixKey);
    if (!primaries || !transfer || !matrix ||
        !d_CFEqual(primaries, kCVImageBufferColorPrimaries_ITU_R_709_2) ||
        !d_CFEqual(matrix, kCVImageBufferYCbCrMatrix_ITU_R_709_2)) return NULL;

    const char *name = NULL;
    if (d_CFEqual(transfer, kCVImageBufferTransferFunction_ITU_R_709_2)) name = "kCGColorSpaceITUR_709";
    else if (d_CFEqual(transfer, kCVImageBufferTransferFunction_sRGB)) name = "kCGColorSpaceSRGB";
    else if (d_CFEqual(transfer, kCVImageBufferTransferFunction_Linear)) name = "kCGColorSpaceLinearSRGB";
    if (!name) return NULL;
    struct cg_colorspace *space = d_CGColorSpaceCreateWithName(d___CFStringMakeConstantString(name));
    if (space) DX_TRACE("CoreVideo: created color space %s from image attachments", name);
    return space;
}
DX_FN(CVImageBufferCreateColorSpaceFromAttachments);
