/* CMFormatDescription: what kind of media a sample buffer holds, with the
 * details a decoder needs in an extensions dictionary. Parameter sets are
 * read out of the avcC and hvcC records kept there (ISO/IEC 14496-15). */
#include <math.h>

#include "cm.h"

enum { kInvalidParameter = -12710, kAllocationFailed = -12711, kValueNotAvailable = -12718 };

#define FORMAT_TAGS(X) \
    X(kCMFormatDescriptionExtension_OriginalCompressionSettings, "OriginalCompressionSettings") \
    X(kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms, "SampleDescriptionExtensionAtoms") \
    X(kCMFormatDescriptionExtension_VerbatimSampleDescription, "VerbatimSampleDescription") \
    X(kCMFormatDescriptionExtension_VerbatimISOSampleEntry, "VerbatimISOSampleEntry") \
    X(kCMFormatDescriptionExtension_FormatName, "FormatName") \
    X(kCMFormatDescriptionExtension_Depth, "Depth") \
    X(kCMFormatDescriptionExtension_BytesPerRow, "CVBytesPerRow") \
    X(kCMFormatDescriptionExtension_FullRangeVideo, "FullRangeVideo") \
    X(kCMFormatDescriptionExtension_TemporalQuality, "TemporalQuality") \
    X(kCMFormatDescriptionExtension_SpatialQuality, "SpatialQuality") \
    X(kCMFormatDescriptionExtension_Vendor, "Vendor") \
    X(kCMFormatDescriptionExtension_Version, "Version") \
    X(kCMFormatDescriptionExtension_RevisionLevel, "RevisionLevel") \
    X(kCMFormatDescriptionExtension_ProtectedContentOriginalFormat, "CommonEncryptionOriginalFormat")
/* The rest are CoreVideo's keys and values under another name. */
#define VIDEO_TAGS(X) \
    X(Extension_CleanAperture, kCVImageBufferCleanApertureKey) \
    X(Extension_FieldCount, kCVImageBufferFieldCountKey) \
    X(Extension_FieldDetail, kCVImageBufferFieldDetailKey) \
    X(Extension_PixelAspectRatio, kCVImageBufferPixelAspectRatioKey) \
    X(Extension_ColorPrimaries, kCVImageBufferColorPrimariesKey) \
    X(Extension_TransferFunction, kCVImageBufferTransferFunctionKey) \
    X(Extension_GammaLevel, kCVImageBufferGammaLevelKey) \
    X(Extension_YCbCrMatrix, kCVImageBufferYCbCrMatrixKey) \
    X(Extension_ICCProfile, kCVImageBufferICCProfileKey) \
    X(Extension_ChromaLocationTopField, kCVImageBufferChromaLocationTopFieldKey) \
    X(Extension_ChromaLocationBottomField, kCVImageBufferChromaLocationBottomFieldKey) \
    X(Extension_MasteringDisplayColorVolume, kCVImageBufferMasteringDisplayColorVolumeKey) \
    X(Extension_ContentLightLevelInfo, kCVImageBufferContentLightLevelInfoKey) \
    X(Extension_AlphaChannelIsOpaque, kCVImageBufferAlphaChannelIsOpaque) \
    X(Key_CleanApertureWidth, kCVImageBufferCleanApertureWidthKey) \
    X(Key_CleanApertureHeight, kCVImageBufferCleanApertureHeightKey) \
    X(Key_CleanApertureHorizontalOffset, kCVImageBufferCleanApertureHorizontalOffsetKey) \
    X(Key_CleanApertureVerticalOffset, kCVImageBufferCleanApertureVerticalOffsetKey) \
    X(Key_PixelAspectRatioHorizontalSpacing, kCVImageBufferPixelAspectRatioHorizontalSpacingKey) \
    X(Key_PixelAspectRatioVerticalSpacing, kCVImageBufferPixelAspectRatioVerticalSpacingKey) \
    X(FieldDetail_TemporalTopFirst, kCVImageBufferFieldDetailTemporalTopFirst) \
    X(FieldDetail_TemporalBottomFirst, kCVImageBufferFieldDetailTemporalBottomFirst) \
    X(FieldDetail_SpatialFirstLineEarly, kCVImageBufferFieldDetailSpatialFirstLineEarly) \
    X(FieldDetail_SpatialFirstLineLate, kCVImageBufferFieldDetailSpatialFirstLineLate) \
    X(ColorPrimaries_ITU_R_709_2, kCVImageBufferColorPrimaries_ITU_R_709_2) \
    X(ColorPrimaries_EBU_3213, kCVImageBufferColorPrimaries_EBU_3213) \
    X(ColorPrimaries_SMPTE_C, kCVImageBufferColorPrimaries_SMPTE_C) \
    X(ColorPrimaries_DCI_P3, kCVImageBufferColorPrimaries_DCI_P3) \
    X(ColorPrimaries_P3_D65, kCVImageBufferColorPrimaries_P3_D65) \
    X(ColorPrimaries_ITU_R_2020, kCVImageBufferColorPrimaries_ITU_R_2020) \
    X(ColorPrimaries_P22, kCVImageBufferColorPrimaries_P22) \
    X(TransferFunction_ITU_R_709_2, kCVImageBufferTransferFunction_ITU_R_709_2) \
    X(TransferFunction_SMPTE_240M_1995, kCVImageBufferTransferFunction_SMPTE_240M_1995) \
    X(TransferFunction_UseGamma, kCVImageBufferTransferFunction_UseGamma) \
    X(TransferFunction_ITU_R_2020, kCVImageBufferTransferFunction_ITU_R_2020) \
    X(TransferFunction_SMPTE_ST_2084_PQ, kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ) \
    X(TransferFunction_ITU_R_2100_HLG, kCVImageBufferTransferFunction_ITU_R_2100_HLG) \
    X(TransferFunction_SMPTE_ST_428_1, kCVImageBufferTransferFunction_SMPTE_ST_428_1) \
    X(TransferFunction_Linear, kCVImageBufferTransferFunction_Linear) \
    X(TransferFunction_sRGB, kCVImageBufferTransferFunction_sRGB) \
    X(YCbCrMatrix_ITU_R_709_2, kCVImageBufferYCbCrMatrix_ITU_R_709_2) \
    X(YCbCrMatrix_ITU_R_601_4, kCVImageBufferYCbCrMatrix_ITU_R_601_4) \
    X(YCbCrMatrix_SMPTE_240M_1995, kCVImageBufferYCbCrMatrix_SMPTE_240M_1995) \
    X(YCbCrMatrix_ITU_R_2020, kCVImageBufferYCbCrMatrix_ITU_R_2020) \
    X(ChromaLocation_Left, kCVImageBufferChromaLocation_Left) \
    X(ChromaLocation_Center, kCVImageBufferChromaLocation_Center) \
    X(ChromaLocation_TopLeft, kCVImageBufferChromaLocation_TopLeft) \
    X(ChromaLocation_Top, kCVImageBufferChromaLocation_Top) \
    X(ChromaLocation_BottomLeft, kCVImageBufferChromaLocation_BottomLeft) \
    X(ChromaLocation_Bottom, kCVImageBufferChromaLocation_Bottom) \
    X(ChromaLocation_DV420, kCVImageBufferChromaLocation_DV420)

#define DECLARE(tag, value) static const void *d_##tag; DX_EXPORT("_" #tag, &d_##tag);
FORMAT_TAGS(DECLARE)
#define DECLARE_VIDEO(tag, value) \
    extern const void *d_##value; \
    DX_EXPORT("_kCMFormatDescription" #tag, &d_##value);
VIDEO_TAGS(DECLARE_VIDEO)
__attribute__((constructor)) static void format_tags(void) {
#define INITIALIZE(tag, value) d_##tag = d___CFStringMakeConstantString(value);
    FORMAT_TAGS(INITIALIZE)
}

enum { MEDIA_VIDEO = 'vide', MEDIA_AUDIO = 'soun' };
struct asbd { /* AudioStreamBasicDescription */
    double rate;
    uint32_t format, flags, packet_bytes, packet_frames, frame_bytes, channels, bits, reserved;
};
struct cm_format {
    struct cf_object base;
    struct cv_attachments attachments;
    uint32_t media, subtype;
    int32_t width, height;
    struct cf_dict *extensions;
    struct asbd audio;
    struct cf_data *layout, *cookie;
};

static void format_destroy(void *object) {
    struct cm_format *f = object;
    if (f->extensions) d_CFRelease(f->extensions);
    if (f->layout) d_CFRelease(f->layout);
    if (f->cookie) d_CFRelease(f->cookie);
    cv_attachments_destroy(&f->attachments);
}
static bool same(const void *a, const void *b) { return a == b || (a && b && d_CFEqual(a, b)); }
static Boolean format_equal(const void *left, const void *right) {
    const struct cm_format *a = left, *b = right;
    return a->media == b->media && a->subtype == b->subtype && a->width == b->width && a->height == b->height &&
           !memcmp(&a->audio, &b->audio, sizeof a->audio) && same(a->extensions, b->extensions) &&
           same(a->layout, b->layout) && same(a->cookie, b->cookie);
}
static CFHashCode format_hash(const void *object) {
    const struct cm_format *f = object;
    return f->media ^ (CFHashCode)f->subtype << 32 ^ (CFHashCode)(uint32_t)f->width << 12 ^ (uint32_t)f->height;
}
static const struct cf_ops format_ops = {.destroy = format_destroy, .equal = format_equal, .hash = format_hash};
CF_TYPE_ID(CMFormatDescription, CF_CM_FORMAT);

static int32_t d_CMFormatDescriptionCreate(const void *allocator, uint32_t media, uint32_t subtype,
                                           const struct cf_dict *extensions, struct cm_format **out) {
    if (!out || !media) return kInvalidParameter;
    *out = cf_alloc(allocator, sizeof **out, CF_CM_FORMAT, &format_ops);
    if (!*out) return kAllocationFailed;
    struct cm_format *f = *out;
    cv_attachments_init(&f->attachments);
    f->media = media;
    f->subtype = subtype;
    f->extensions = extensions ? d_CFDictionaryCreateCopy(NULL, extensions) : NULL;
    return 0;
}
DX_FN(CMFormatDescriptionCreate);
static int32_t d_CMVideoFormatDescriptionCreate(const void *allocator, uint32_t codec, int32_t width, int32_t height,
                                                const struct cf_dict *extensions, struct cm_format **out) {
    int32_t status = d_CMFormatDescriptionCreate(allocator, MEDIA_VIDEO, codec, extensions, out);
    if (status) return status;
    (*out)->width = width;
    (*out)->height = height;
    return 0;
}
DX_FN(CMVideoFormatDescriptionCreate);
static int32_t d_CMAudioFormatDescriptionCreate(const void *allocator, const struct asbd *audio, size_t layout_size,
                                                const void *layout, size_t cookie_size, const void *cookie,
                                                const struct cf_dict *extensions, struct cm_format **out) {
    if (!audio) return kInvalidParameter;
    int32_t status = d_CMFormatDescriptionCreate(allocator, MEDIA_AUDIO, audio->format, extensions, out);
    if (status) return status;
    (*out)->audio = *audio;
    if (layout && layout_size) (*out)->layout = d_CFDataCreate(NULL, layout, (CFIndex)layout_size);
    if (cookie && cookie_size) (*out)->cookie = d_CFDataCreate(NULL, cookie, (CFIndex)cookie_size);
    return 0;
}
DX_FN(CMAudioFormatDescriptionCreate);

static uint32_t d_CMFormatDescriptionGetMediaType(const struct cm_format *f) { return f ? f->media : 0; }
DX_FN(CMFormatDescriptionGetMediaType);
static uint32_t d_CMFormatDescriptionGetMediaSubType(const struct cm_format *f) { return f ? f->subtype : 0; }
DX_FN(CMFormatDescriptionGetMediaSubType);
static const struct cf_dict *d_CMFormatDescriptionGetExtensions(const struct cm_format *f) {
    return f ? f->extensions : NULL;
}
DX_FN(CMFormatDescriptionGetExtensions);
static const void *d_CMFormatDescriptionGetExtension(const struct cm_format *f, const void *key) {
    return f && f->extensions && key ? d_CFDictionaryGetValue(f->extensions, key) : NULL;
}
DX_FN(CMFormatDescriptionGetExtension);
static Boolean d_CMFormatDescriptionEqual(const struct cm_format *a, const struct cm_format *b) { return same(a, b); }
DX_FN(CMFormatDescriptionEqual);

static const struct asbd *d_CMAudioFormatDescriptionGetStreamBasicDescription(const struct cm_format *f) {
    return f && f->media == MEDIA_AUDIO ? &f->audio : NULL;
}
DX_FN(CMAudioFormatDescriptionGetStreamBasicDescription);
static const void *data_bytes(const struct cf_data *data, size_t *size) {
    if (size) *size = data ? (size_t)d_CFDataGetLength(data) : 0;
    return data ? d_CFDataGetBytePtr(data) : NULL;
}
static const void *d_CMAudioFormatDescriptionGetMagicCookie(const struct cm_format *f, size_t *size) {
    return data_bytes(f ? f->cookie : NULL, size);
}
DX_FN(CMAudioFormatDescriptionGetMagicCookie);
static const void *d_CMAudioFormatDescriptionGetChannelLayout(const struct cm_format *f, size_t *size) {
    return data_bytes(f ? f->layout : NULL, size);
}
DX_FN(CMAudioFormatDescriptionGetChannelLayout);

/* ---- pictures ------------------------------------------------------------------ */

struct dimensions { int32_t width, height; };
static struct dimensions d_CMVideoFormatDescriptionGetDimensions(const struct cm_format *f) {
    return f ? (struct dimensions){f->width, f->height} : (struct dimensions){0};
}
DX_FN(CMVideoFormatDescriptionGetDimensions);

static double entry(const void *dict, const void *key, double otherwise) {
    return dict && d_CFGetTypeID(dict) == CF_DICTIONARY ? cv_number(d_CFDictionaryGetValue(dict, key), otherwise)
                                                       : otherwise;
}
static cv_rect d_CMVideoFormatDescriptionGetCleanAperture(const struct cm_format *f, Boolean top_left) {
    if (!f) return (cv_rect){0};
    const void *a = d_CMFormatDescriptionGetExtension(f, d_kCVImageBufferCleanApertureKey);
    double w = entry(a, d_kCVImageBufferCleanApertureWidthKey, f->width), h = entry(a, d_kCVImageBufferCleanApertureHeightKey, f->height);
    double y = entry(a, d_kCVImageBufferCleanApertureVerticalOffsetKey, 0); /* positive is down */
    return (cv_rect){(f->width - w) / 2 + entry(a, d_kCVImageBufferCleanApertureHorizontalOffsetKey, 0),
                     (f->height - h) / 2 + (top_left ? y : -y), w, h};
}
DX_FN(CMVideoFormatDescriptionGetCleanAperture);
typedef struct { double width, height; } cm_size;
static cm_size d_CMVideoFormatDescriptionGetPresentationDimensions(const struct cm_format *f, Boolean aspect,
                                                                   Boolean aperture) {
    if (!f) return (cm_size){0};
    cm_size size = {f->width, f->height};
    if (aperture) {
        cv_rect r = d_CMVideoFormatDescriptionGetCleanAperture(f, 1);
        size = (cm_size){r.width, r.height};
    }
    const void *a = aspect ? d_CMFormatDescriptionGetExtension(f, d_kCVImageBufferPixelAspectRatioKey) : NULL;
    double across = entry(a, d_kCVImageBufferPixelAspectRatioHorizontalSpacingKey, 1);
    double down = entry(a, d_kCVImageBufferPixelAspectRatioVerticalSpacingKey, 1);
    if (across > 0 && down > 0) size.width = size.width * across / down;
    return size;
}
DX_FN(CMVideoFormatDescriptionGetPresentationDimensions);

/* The attachments a format description takes from its picture. */
static struct cf_array *d_CMVideoFormatDescriptionGetExtensionKeysCommonWithImageBuffers(void) {
    static struct cf_array *keys;
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    pthread_mutex_lock(&lock);
    if (!keys) {
        const void *all[] = {
            d_kCVImageBufferCleanApertureKey, d_kCVImageBufferFieldCountKey, d_kCVImageBufferFieldDetailKey,
            d_kCVImageBufferPixelAspectRatioKey, d_kCVImageBufferColorPrimariesKey, d_kCVImageBufferTransferFunctionKey,
            d_kCVImageBufferGammaLevelKey, d_kCVImageBufferYCbCrMatrixKey, d_kCVImageBufferICCProfileKey,
            d_kCVImageBufferChromaLocationTopFieldKey, d_kCVImageBufferChromaLocationBottomFieldKey,
            d_kCVImageBufferMasteringDisplayColorVolumeKey, d_kCVImageBufferContentLightLevelInfoKey,
            d_kCVImageBufferAlphaChannelIsOpaque,
        };
        keys = d_CFArrayCreate(NULL, all, sizeof all / sizeof *all, &d_kCFTypeArrayCallBacks);
    }
    pthread_mutex_unlock(&lock);
    return keys;
}
DX_FN(CMVideoFormatDescriptionGetExtensionKeysCommonWithImageBuffers);

int32_t cm_format_for_image(const void *allocator, struct cv_pixel_buffer *image, struct cm_format **out) {
    if (!cv_pixel_buffer(image) || !out) return kInvalidParameter;
    struct cf_array *keys = d_CMVideoFormatDescriptionGetExtensionKeysCommonWithImageBuffers();
    struct cf_dict *extensions = cv_mutable_dict();
    for (CFIndex i = 0; i < d_CFArrayGetCount(keys); i++) {
        const void *key = d_CFArrayGetValueAtIndex(keys, i), *value = cv_attachment(&image->attachments, key, NULL, true);
        if (!value) continue;
        cv_put(extensions, key, value);
        d_CFRelease(value);
    }
    if (!image->planes) {
        int64_t row = (int64_t)image->plane[0].row_bytes;
        const void *n = d_CFNumberCreate(NULL, 4, &row);
        cv_put(extensions, d_kCMFormatDescriptionExtension_BytesPerRow, n);
        d_CFRelease(n);
    }
    int32_t status = d_CMVideoFormatDescriptionCreate(allocator, image->code, (int32_t)image->width,
                                                      (int32_t)image->height, extensions, out);
    d_CFRelease(extensions);
    return status;
}
DX_EXPORT("_CMVideoFormatDescriptionCreateForImageBuffer", cm_format_for_image);

bool cm_format_matches_image(const struct cm_format *f, struct cv_pixel_buffer *image) {
    if (!f || !cv_pixel_buffer(image) || f->media != MEDIA_VIDEO || f->subtype != image->code ||
        f->width != (int32_t)image->width || f->height != (int32_t)image->height)
        return false;
    struct cf_array *keys = d_CMVideoFormatDescriptionGetExtensionKeysCommonWithImageBuffers();
    for (CFIndex i = 0; i < d_CFArrayGetCount(keys); i++) {
        const void *key = d_CFArrayGetValueAtIndex(keys, i), *value = cv_attachment(&image->attachments, key, NULL, true);
        bool equal = same(value, d_CMFormatDescriptionGetExtension(f, key));
        if (value) d_CFRelease(value);
        if (!equal) return false;
    }
    return true;
}
static Boolean d_CMVideoFormatDescriptionMatchesImageBuffer(const struct cm_format *f, struct cv_pixel_buffer *image) {
    return cm_format_matches_image(f, image);
}
DX_FN(CMVideoFormatDescriptionMatchesImageBuffer);

/* ---- parameter sets --------------------------------------------------------------- */

static const uint8_t *configuration(const struct cm_format *f, const char *atom, size_t *size) {
    const void *atoms = d_CMFormatDescriptionGetExtension(f, d_kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms);
    if (!atoms || d_CFGetTypeID(atoms) != CF_DICTIONARY) return NULL;
    const void *record = d_CFDictionaryGetValue(atoms, d___CFStringMakeConstantString(atom));
    if (record && d_CFGetTypeID(record) == CF_ARRAY && d_CFArrayGetCount(record))
        record = d_CFArrayGetValueAtIndex(record, 0);
    return record && d_CFGetTypeID(record) == CF_DATA ? data_bytes(record, size) : NULL;
}
struct cursor { const uint8_t *p, *end; };
static bool take_set(struct cursor *c, const uint8_t **set, size_t *size) {
    if (c->end - c->p < 2) return false;
    size_t n = (size_t)c->p[0] << 8 | c->p[1];
    if ((size_t)(c->end - c->p - 2) < n) return false;
    *set = c->p + 2;
    *size = n;
    c->p += 2 + n;
    return true;
}

static int32_t parameter_set(const struct cm_format *f, bool hevc, size_t index, const uint8_t **set_out,
                             size_t *size_out, size_t *count_out, int32_t *header_out) {
    if (!f || f->media != MEDIA_VIDEO) return kInvalidParameter;
    size_t size, count = 0;
    const uint8_t *record = configuration(f, hevc ? "hvcC" : "avcC", &size);
    if (!record) return kValueNotAvailable;
    if (size < (hevc ? 23u : 7u)) return kInvalidParameter;
    struct cursor c = {record + (hevc ? 23 : 5), record + size};
    int lists = hevc ? record[22] : 2;
    bool found = false;
    for (int list = 0; list < lists; list++) {
        size_t n;
        if (hevc) {
            if (c.end - c.p < 3) return kInvalidParameter;
            n = (size_t)c.p[1] << 8 | c.p[2];
            c.p += 3;
        } else {
            if (c.p == c.end) return kInvalidParameter;
            n = list ? *c.p++ : *c.p++ & 31u; /* sequence sets, then picture sets */
        }
        for (; n; n--, count++) {
            const uint8_t *set;
            size_t length;
            if (!take_set(&c, &set, &length)) return kInvalidParameter;
            if (count != index) continue;
            found = true;
            if (set_out) *set_out = set;
            if (size_out) *size_out = length;
        }
    }
    if (count_out) *count_out = count;
    if (header_out) *header_out = (record[hevc ? 21 : 4] & 3) + 1;
    /* A caller may ask only for the count and the header length. */
    return found || (!set_out && !size_out) ? 0 : kInvalidParameter;
}
static int32_t d_CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
    const struct cm_format *f, size_t index, const uint8_t **set, size_t *size, size_t *count, int32_t *header) {
    return parameter_set(f, false, index, set, size, count, header);
}
DX_FN(CMVideoFormatDescriptionGetH264ParameterSetAtIndex);
static int32_t d_CMVideoFormatDescriptionGetHEVCParameterSetAtIndex(
    const struct cm_format *f, size_t index, const uint8_t **set, size_t *size, size_t *count, int32_t *header) {
    return parameter_set(f, true, index, set, size, count, header);
}
DX_FN(CMVideoFormatDescriptionGetHEVCParameterSetAtIndex);
