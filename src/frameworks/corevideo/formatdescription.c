/* What CoreVideo knows of a pixel format, as a dictionary. */
#include "cv.h"

#define KEYS(X) \
    X(kCVPixelFormatConstant, "PixelFormat") \
    X(kCVPixelFormatContainsAlpha, "ContainsAlpha") \
    X(kCVPixelFormatContainsYCbCr, "ContainsYCbCr") \
    X(kCVPixelFormatContainsRGB, "ContainsRGB") \
    X(kCVPixelFormatContainsGrayscale, "ContainsGrayscale") \
    X(kCVPixelFormatPlanes, "Planes") \
    X(kCVPixelFormatBlockWidth, "BlockWidth") \
    X(kCVPixelFormatBlockHeight, "BlockHeight") \
    X(kCVPixelFormatBitsPerBlock, "BitsPerBlock") \
    X(kCVPixelFormatHorizontalSubsampling, "HorizontalSubsampling") \
    X(kCVPixelFormatVerticalSubsampling, "VerticalSubsampling")
#define DECLARE(tag, value) static const void *d_##tag; DX_EXPORT("_" #tag, &d_##tag);
KEYS(DECLARE)
__attribute__((constructor)) static void format_keys(void) {
#define INITIALIZE(tag, value) d_##tag = d___CFStringMakeConstantString(value);
    KEYS(INITIALIZE)
}
extern const void *d_kCVPixelFormatComponentRange, *d_kCVPixelFormatComponentRange_VideoRange, *d_kCVPixelFormatComponentRange_FullRange;

static bool among(uint32_t code, const uint32_t *list) {
    for (; *list; list++) if (*list == code) return true;
    return false;
}
static void put_number(struct cf_dict *dict, const void *key, int64_t value) {
    const void *n = d_CFNumberCreate(NULL, 4, &value); /* kCFNumberSInt64Type */
    cv_put(dict, key, n);
    d_CFRelease(n);
}
static void put_plane(struct cf_dict *d, const struct cv_plane_format *p) {
    if (p->group > 1) put_number(d, d_kCVPixelFormatBlockWidth, p->group);
    put_number(d, d_kCVPixelFormatBitsPerBlock, p->bytes * 8);
    if (p->xshift) put_number(d, d_kCVPixelFormatHorizontalSubsampling, 1 << p->xshift);
    if (p->yshift) put_number(d, d_kCVPixelFormatVerticalSubsampling, 1 << p->yshift);
}
/* NULL for a format there is none of. */
static struct cf_dict *d_CVPixelFormatDescriptionCreateWithPixelFormatType(const void *allocator, uint32_t code) {
    static const uint32_t gray[] = {'b16g', 'L008', 'L010', 'L016', 'L00h', 'L00f', 0};
    static const uint32_t alpha[] = {32, 'BGRA', 'ABGR', 'RGBA', 'b64a', 'l64r', 'b32a', 'RGhA', 'RGfA', 'v408', 'r408', 'y408', 'y416', 0};
    static const uint32_t rgb[] = {32, 'BGRA', 'ABGR', 'RGBA', 24, '24BG', 16, 'L555', 'L565', 'B565', 'b64a', 'l64r', 'b48r',
                                   'R10k', 'l10r', 'w30r', 'RGhA', 'RGfA', 0};
    static const uint32_t neither[] = {'b16g', 'b32a', 'L008', '2C08', 'L010', 'L016', '2C16', 'L00h', 'L00f', '2C0h', '2C0f',
                                       'hdep', 'fdep', 'hdis', 'fdis', 0};
    static const uint32_t full[] = {'yuvf', 'f420', '420f', '422f', '444f', 'xf20', 'xf22', 'xf44', 0};
    const struct cv_format *f = cv_format(code);
    if (!f) return NULL;
    struct cf_dict *d = cv_mutable_dict();
    const bool is_rgb = among(code, rgb), yuv = !is_rgb && !among(code, neither);
#define FLAG(key, value) cv_put(d, d_##key, (value) ? d_kCFBooleanTrue : d_kCFBooleanFalse)
    put_number(d, d_kCVPixelFormatConstant, code);
    FLAG(kCVPixelFormatContainsAlpha, among(code, alpha));
    FLAG(kCVPixelFormatContainsRGB, is_rgb);
    FLAG(kCVPixelFormatContainsYCbCr, yuv);
    FLAG(kCVPixelFormatContainsGrayscale, among(code, gray));
    /* r408's and y408's luma have ranges of their own */
    if (is_rgb || (yuv && code != 'r408' && code != 'y408'))
        cv_put(d, d_kCVPixelFormatComponentRange, is_rgb || among(code, full) ? d_kCVPixelFormatComponentRange_FullRange
                                                                              : d_kCVPixelFormatComponentRange_VideoRange);
    if (!f->planes) {
        put_plane(d, &f->plane[0]);
        return d;
    }
    const void *planes[CV_MAX_PLANES];
    for (int i = 0; i < f->planes; i++) {
        struct cf_dict *p = cv_mutable_dict();
        put_plane(p, &f->plane[i]);
        planes[i] = p;
    }
    struct cf_array *list = d_CFArrayCreate(NULL, planes, f->planes, &d_kCFTypeArrayCallBacks);
    cv_put(d, d_kCVPixelFormatPlanes, list);
    d_CFRelease(list);
    for (int i = 0; i < f->planes; i++) d_CFRelease(planes[i]);
    return d;
}
DX_FN(CVPixelFormatDescriptionCreateWithPixelFormatType);
static struct cf_array *d_CVPixelFormatDescriptionArrayCreateWithAllPixelFormatTypes(const void *allocator) {
    const void *codes[128];
    CFIndex n = 0;
    for (const struct cv_format *f; n < 128 && (f = cv_format_at((size_t)n)); n++) {
        int64_t code = f->code;
        codes[n] = d_CFNumberCreate(NULL, 4, &code);
    }
    struct cf_array *all = d_CFArrayCreate(NULL, codes, n, &d_kCFTypeArrayCallBacks);
    while (n) d_CFRelease(codes[--n]);
    return all;
}
DX_FN(CVPixelFormatDescriptionArrayCreateWithAllPixelFormatTypes);

/* The compressed formats are layouts of Apple's graphics processors. */
static Boolean d_CVIsCompressedPixelFormatAvailable(uint32_t code) { return 0; }
DX_FN(CVIsCompressedPixelFormatAvailable);
