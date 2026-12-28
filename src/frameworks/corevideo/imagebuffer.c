/* CoreVideo image buffer color attachment constants and CGColorSpace resolution.
 *
 * Translates standard SDR/linear color attachments (Rec. 709, Rec. 601, sRGB,
 * Display P3, DCI-P3, and SDR Rec. 2020) into retained named CGColorSpaceRefs.
 * Unrepresented profiles (explicit ICC blobs, HDR PQ/HLG transfer functions,
 * or incomplete/unknown tags) return NULL rather than guessing. */
#include "dx.h"
#include "../coregraphics/cg.h"

#define IMAGE_TAGS(X) \
    X(kCVImageBufferCGColorSpaceKey, "CGColorSpace") \
    X(kCVImageBufferColorPrimariesKey, "CVImageBufferColorPrimaries") \
    X(kCVImageBufferTransferFunctionKey, "CVImageBufferTransferFunction") \
    X(kCVImageBufferYCbCrMatrixKey, "CVImageBufferYCbCrMatrix") \
    X(kCVImageBufferICCProfileKey, "CVImageBufferICCProfile") \
    X(kCVImageBufferGammaLevelKey, "CVImageBufferGammaLevel") \
    X(kCVImageBufferColorPrimaries_ITU_R_709_2, "ITU_R_709_2") \
    X(kCVImageBufferColorPrimaries_EBU_3213, "EBU_3213") \
    X(kCVImageBufferColorPrimaries_SMPTE_C, "SMPTE_C") \
    X(kCVImageBufferColorPrimaries_P22, "P22") \
    X(kCVImageBufferColorPrimaries_DCI_P3, "DCI_P3") \
    X(kCVImageBufferColorPrimaries_P3_D65, "P3_D65") \
    X(kCVImageBufferColorPrimaries_ITU_R_2020, "ITU_R_2020") \
    X(kCVImageBufferTransferFunction_ITU_R_709_2, "ITU_R_709_2") \
    X(kCVImageBufferTransferFunction_SMPTE_240M_1995, "SMPTE_240M_1995") \
    X(kCVImageBufferTransferFunction_UseGamma, "UseGamma") \
    X(kCVImageBufferTransferFunction_EBU_3213, "EBU_3213") \
    X(kCVImageBufferTransferFunction_SMPTE_C, "SMPTE_C") \
    X(kCVImageBufferTransferFunction_sRGB, "IEC_sRGB") \
    X(kCVImageBufferTransferFunction_Linear, "Linear") \
    X(kCVImageBufferTransferFunction_ITU_R_2020, "ITU_R_2020") \
    X(kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ, "SMPTE_ST_2084_PQ") \
    X(kCVImageBufferTransferFunction_ITU_R_2100_HLG, "ITU_R_2100_HLG") \
    X(kCVImageBufferTransferFunction_SMPTE_ST_428_1, "SMPTE_ST_428_1") \
    X(kCVImageBufferYCbCrMatrix_ITU_R_709_2, "ITU_R_709_2") \
    X(kCVImageBufferYCbCrMatrix_ITU_R_601_4, "ITU_R_601_4") \
    X(kCVImageBufferYCbCrMatrix_SMPTE_240M_1995, "SMPTE_240M_1995") \
    X(kCVImageBufferYCbCrMatrix_ITU_R_2020, "ITU_R_2020")

#define DECLARE(tag, value) const void *d_##tag; DX_EXPORT("_" #tag, &d_##tag);
IMAGE_TAGS(DECLARE)
#undef DECLARE

__attribute__((constructor)) static void image_tags(void) {
#define INITIALIZE(tag, value) d_##tag = d___CFStringMakeConstantString(value);
    IMAGE_TAGS(INITIALIZE)
#undef INITIALIZE
}

static bool valid_ycbcr_matrix(const void *matrix) {
    return d_CFEqual(matrix, d_kCVImageBufferYCbCrMatrix_ITU_R_709_2) ||
           d_CFEqual(matrix, d_kCVImageBufferYCbCrMatrix_ITU_R_601_4) ||
           d_CFEqual(matrix, d_kCVImageBufferYCbCrMatrix_SMPTE_240M_1995) ||
           d_CFEqual(matrix, d_kCVImageBufferYCbCrMatrix_ITU_R_2020);
}

static const void *resolve_cg_space_name(const void *primaries, const void *transfer) {
    if (d_CFEqual(primaries, d_kCVImageBufferColorPrimaries_ITU_R_709_2)) {
        if (d_CFEqual(transfer, d_kCVImageBufferTransferFunction_ITU_R_709_2)) return d_kCGColorSpaceITUR_709;
        if (d_CFEqual(transfer, d_kCVImageBufferTransferFunction_sRGB)) return d_kCGColorSpaceSRGB;
        if (d_CFEqual(transfer, d_kCVImageBufferTransferFunction_Linear)) return d_kCGColorSpaceLinearSRGB;
        return NULL;
    }
    if (d_CFEqual(primaries, d_kCVImageBufferColorPrimaries_SMPTE_C) ||
        d_CFEqual(primaries, d_kCVImageBufferColorPrimaries_EBU_3213)) {
        if (d_CFEqual(transfer, d_kCVImageBufferTransferFunction_ITU_R_709_2) ||
            d_CFEqual(transfer, d_kCVImageBufferTransferFunction_SMPTE_C) ||
            d_CFEqual(transfer, d_kCVImageBufferTransferFunction_EBU_3213) ||
            d_CFEqual(transfer, d_kCVImageBufferTransferFunction_SMPTE_240M_1995))
            return d_kCGColorSpaceITUR_709;
        if (d_CFEqual(transfer, d_kCVImageBufferTransferFunction_sRGB)) return d_kCGColorSpaceSRGB;
        if (d_CFEqual(transfer, d_kCVImageBufferTransferFunction_Linear)) return d_kCGColorSpaceLinearSRGB;
        return NULL;
    }
    if (d_CFEqual(primaries, d_kCVImageBufferColorPrimaries_P3_D65)) {
        if (d_CFEqual(transfer, d_kCVImageBufferTransferFunction_sRGB) ||
            d_CFEqual(transfer, d_kCVImageBufferTransferFunction_ITU_R_709_2))
            return d_kCGColorSpaceDisplayP3;
        if (d_CFEqual(transfer, d_kCVImageBufferTransferFunction_Linear)) return d_kCGColorSpaceLinearDisplayP3;
        return NULL;
    }
    if (d_CFEqual(primaries, d_kCVImageBufferColorPrimaries_DCI_P3)) {
        if (d_CFEqual(transfer, d_kCVImageBufferTransferFunction_sRGB) ||
            d_CFEqual(transfer, d_kCVImageBufferTransferFunction_ITU_R_709_2))
            return d_kCGColorSpaceDCIP3;
        if (d_CFEqual(transfer, d_kCVImageBufferTransferFunction_Linear)) return d_kCGColorSpaceLinearDisplayP3;
        return NULL;
    }
    if (d_CFEqual(primaries, d_kCVImageBufferColorPrimaries_ITU_R_2020)) {
        if (d_CFEqual(transfer, d_kCVImageBufferTransferFunction_ITU_R_2020) ||
            d_CFEqual(transfer, d_kCVImageBufferTransferFunction_ITU_R_709_2))
            return d_kCGColorSpaceITUR_2020;
        if (d_CFEqual(transfer, d_kCVImageBufferTransferFunction_Linear)) return d_kCGColorSpaceLinearITUR_2020;
        return NULL;
    }
    return NULL;
}

static struct cg_colorspace *d_CVImageBufferCreateColorSpaceFromAttachments(const struct cf_dict *attachments) {
    if (!attachments || d_CFGetTypeID(attachments) != CF_DICTIONARY) return NULL;

    const void *explicit_cs = d_CFDictionaryGetValue(attachments, d_kCVImageBufferCGColorSpaceKey);
    if (explicit_cs && d_CFGetTypeID(explicit_cs) == CF_CG_COLORSPACE)
        return (struct cg_colorspace *)d_CFRetain(explicit_cs);

    if (d_CFDictionaryGetValue(attachments, d_kCVImageBufferICCProfileKey)) return NULL;

    const void *primaries = d_CFDictionaryGetValue(attachments, d_kCVImageBufferColorPrimariesKey);
    const void *transfer = d_CFDictionaryGetValue(attachments, d_kCVImageBufferTransferFunctionKey);
    const void *matrix = d_CFDictionaryGetValue(attachments, d_kCVImageBufferYCbCrMatrixKey);

    if (!primaries || !transfer) return NULL;
    if (d_CFGetTypeID(primaries) != CF_STRING || d_CFGetTypeID(transfer) != CF_STRING) return NULL;
    if (matrix && (d_CFGetTypeID(matrix) != CF_STRING || !valid_ycbcr_matrix(matrix))) return NULL;

    const void *cg_name = resolve_cg_space_name(primaries, transfer);
    if (!cg_name) return NULL;
    struct cg_colorspace *space = d_CGColorSpaceCreateWithName(cg_name);
    if (space) DX_TRACE("CoreVideo: created color space from image attachments");
    return space;
}
DX_FN(CVImageBufferCreateColorSpaceFromAttachments);

/* ---- code points (ITU-T H.273) ------------------------------------------- */

struct code_point { int code; const void *const *name; };
#define CODE(code, tag) {code, &d_kCVImageBuffer##tag}
/* The first entry for a name is the code it maps back to. */
static const struct code_point primaries[] = {
    CODE(1, ColorPrimaries_ITU_R_709_2), CODE(5, ColorPrimaries_EBU_3213), CODE(6, ColorPrimaries_SMPTE_C),
    CODE(7, ColorPrimaries_SMPTE_C), CODE(9, ColorPrimaries_ITU_R_2020), CODE(11, ColorPrimaries_DCI_P3),
    CODE(12, ColorPrimaries_P3_D65), CODE(22, ColorPrimaries_P22), {0, NULL},
}, transfers[] = {
    CODE(1, TransferFunction_ITU_R_709_2), CODE(6, TransferFunction_ITU_R_709_2),
    CODE(7, TransferFunction_SMPTE_240M_1995), CODE(8, TransferFunction_Linear), CODE(13, TransferFunction_sRGB),
    CODE(14, TransferFunction_ITU_R_2020), CODE(15, TransferFunction_ITU_R_2020),
    CODE(16, TransferFunction_SMPTE_ST_2084_PQ), CODE(17, TransferFunction_SMPTE_ST_428_1),
    CODE(18, TransferFunction_ITU_R_2100_HLG), {0, NULL},
}, matrices[] = {
    CODE(1, YCbCrMatrix_ITU_R_709_2), CODE(6, YCbCrMatrix_ITU_R_601_4), CODE(5, YCbCrMatrix_ITU_R_601_4),
    CODE(7, YCbCrMatrix_SMPTE_240M_1995), CODE(9, YCbCrMatrix_ITU_R_2020), {0, NULL},
};
#undef CODE
static const void *name_of(const struct code_point *list, int code) {
    for (; list->name; list++) if (list->code == code) return *list->name;
    return NULL;
}
static int code_of(const struct code_point *list, const void *name) {
    for (; name && list->name; list++) if (d_CFEqual(name, *list->name)) return list->code;
    return 2; /* unspecified */
}
#define CODE_POINTS(kind, list) \
    static const void *d_CV##kind##GetStringForIntegerCodePoint(int code) { return name_of(list, code); } \
    DX_FN(CV##kind##GetStringForIntegerCodePoint); \
    static int d_CV##kind##GetIntegerCodePointForString(const void *name) { return code_of(list, name); } \
    DX_FN(CV##kind##GetIntegerCodePointForString)
CODE_POINTS(ColorPrimaries, primaries);
CODE_POINTS(TransferFunction, transfers);
CODE_POINTS(YCbCrMatrix, matrices);
