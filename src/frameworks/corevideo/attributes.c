/* What several clients ask of a pixel buffer, as one set of attributes, whether
 * a buffer meets a set, and the colour space it carries. */
#include "cv.h"

extern const void *d_kCVPixelBufferPixelFormatTypeKey, *d_kCVPixelBufferWidthKey, *d_kCVPixelBufferHeightKey,
    *d_kCVPixelBufferExtendedPixelsLeftKey, *d_kCVPixelBufferExtendedPixelsTopKey, *d_kCVPixelBufferExtendedPixelsRightKey,
    *d_kCVPixelBufferExtendedPixelsBottomKey, *d_kCVPixelBufferBytesPerRowAlignmentKey, *d_kCVPixelBufferPlaneAlignmentKey,
    *d_kCVPixelBufferIOSurfacePropertiesKey, *d_kCVImageBufferCGColorSpaceKey;

/* A format, or a list of formats to choose from. */
static CFIndex format_count(const void *formats) { return d_CFGetTypeID(formats) == CF_ARRAY ? d_CFArrayGetCount(formats) : 1; }
static const void *format_at(const void *formats, CFIndex i) {
    return d_CFGetTypeID(formats) == CF_ARRAY ? d_CFArrayGetValueAtIndex(formats, i) : formats;
}
static bool has_format(const void *formats, const void *format) {
    for (CFIndex i = 0; i < format_count(formats); i++) if (d_CFEqual(format_at(formats, i), format)) return true;
    return false;
}

static bool is(const void *key, const void *a, const void *b) { return d_CFEqual(key, a) || d_CFEqual(key, b); }
static bool is_extension(const void *key) {
    return is(key, d_kCVPixelBufferExtendedPixelsLeftKey, d_kCVPixelBufferExtendedPixelsRightKey) ||
           is(key, d_kCVPixelBufferExtendedPixelsTopKey, d_kCVPixelBufferExtendedPixelsBottomKey);
}
static int64_t common_multiple(int64_t a, int64_t b) {
    if (a <= 0 || b <= 0) return a > b ? a : b;
    int64_t x = a, y = b;
    while (y) {
        int64_t rest = x % y;
        x = y;
        y = rest;
    }
    return a / x * b;
}

/* `value` joined with what is there for `key`; false when no buffer can be both. */
static bool resolve(struct cf_dict *into, const void *key, const void *value) {
    const void *there = d_CFDictionaryGetValue(into, key);
    if (!there || d_CFEqual(there, value)) {
        cv_put(into, key, value);
        return true;
    }
    if (d_CFEqual(key, d_kCVPixelBufferPixelFormatTypeKey)) {
        struct cf_array *both = d_CFArrayCreateMutable(NULL, 0, &d_kCFTypeArrayCallBacks);
        for (CFIndex i = 0; i < format_count(there); i++)
            if (has_format(value, format_at(there, i))) d_CFArrayAppendValue(both, format_at(there, i));
        CFIndex n = d_CFArrayGetCount(both);
        if (n) cv_put(into, key, n == 1 ? d_CFArrayGetValueAtIndex(both, 0) : both);
        d_CFRelease(both);
        return n > 0;
    }
    const CFTypeID type = d_CFGetTypeID(value);
    if (type != d_CFGetTypeID(there)) return false;
    if (type == CF_BOOLEAN) { /* what one client needs, the buffer has */
        cv_put(into, key, d_kCFBooleanTrue);
        return true;
    }
    if (type == CF_DICTIONARY) {
        struct cf_dict *joined = d_CFDictionaryCreateMutableCopy(NULL, 0, there);
        const CFIndex n = d_CFDictionaryGetCount(value);
        const void **keys = calloc((size_t)n * 2 + 1, sizeof *keys);
        d_CFDictionaryGetKeysAndValues(value, keys, keys + n);
        bool good = true;
        for (CFIndex i = 0; good && i < n; i++) good = resolve(joined, keys[i], keys[n + i]);
        if (good) cv_put(into, key, joined);
        free(keys);
        d_CFRelease(joined);
        return good;
    }
    if (type != CF_NUMBER) return false;
    int64_t a = (int64_t)cv_number(there, 0), b = (int64_t)cv_number(value, 0);
    if (is(key, d_kCVPixelBufferBytesPerRowAlignmentKey, d_kCVPixelBufferPlaneAlignmentKey)) a = common_multiple(a, b);
    else if (is_extension(key)) a = a > b ? a : b;
    else return false;
    const void *number = d_CFNumberCreate(NULL, 4, &a); /* kCFNumberSInt64Type */
    cv_put(into, key, number);
    d_CFRelease(number);
    return true;
}

static int32_t d_CVPixelBufferCreateResolvedAttributesDictionary(const void *allocator, const struct cf_array *sets, struct cf_dict **out) {
    if (!out) return kCVReturnInvalidArgument;
    *out = NULL;
    struct cf_dict *resolved = cv_mutable_dict();
    bool good = true;
    for (CFIndex s = 0; good && sets && s < d_CFArrayGetCount(sets); s++) {
        const struct cf_dict *set = d_CFArrayGetValueAtIndex(sets, s);
        const CFIndex n = d_CFDictionaryGetCount(set);
        const void **keys = calloc((size_t)n * 2 + 1, sizeof *keys);
        d_CFDictionaryGetKeysAndValues(set, keys, keys + n);
        for (CFIndex i = 0; good && i < n; i++) good = resolve(resolved, keys[i], keys[n + i]);
        free(keys);
    }
    if (!good) {
        d_CFRelease(resolved);
        return kCVReturnInvalidPixelBufferAttributes;
    }
    *out = resolved;
    return kCVReturnSuccess;
}
DX_FN(CVPixelBufferCreateResolvedAttributesDictionary);

static Boolean d_CVPixelBufferIsCompatibleWithAttributes(struct cv_pixel_buffer *b, const struct cf_dict *wanted) {
    if (!cv_pixel_buffer(b)) return 0;
    if (!wanted) return 1;
#define WANTED(key) cv_number(d_CFDictionaryGetValue(wanted, d_##key), 0)
    const void *formats = d_CFDictionaryGetValue(wanted, d_kCVPixelBufferPixelFormatTypeKey);
    if (formats) {
        int64_t code = b->code;
        const void *format = d_CFNumberCreate(NULL, 4, &code);
        bool good = has_format(formats, format);
        d_CFRelease(format);
        if (!good) return 0;
    }
    const double width = WANTED(kCVPixelBufferWidthKey), height = WANTED(kCVPixelBufferHeightKey);
    if ((width && width != (double)b->width) || (height && height != (double)b->height)) return 0;
    const void *extensions[] = {d_kCVPixelBufferExtendedPixelsLeftKey, d_kCVPixelBufferExtendedPixelsRightKey,
                                d_kCVPixelBufferExtendedPixelsTopKey, d_kCVPixelBufferExtendedPixelsBottomKey};
    for (int i = 0; i < 4; i++)
        if (cv_number(d_CFDictionaryGetValue(wanted, extensions[i]), 0) > (double)b->extended[i]) return 0;
    const int64_t row = (int64_t)WANTED(kCVPixelBufferBytesPerRowAlignmentKey), plane = (int64_t)WANTED(kCVPixelBufferPlaneAlignmentKey);
    for (uint32_t i = 0; i < (b->planes ? b->planes : 1); i++) {
        if (row > 0 && b->plane[i].row_bytes % (size_t)row) return 0;
        if (plane > 0 && (uintptr_t)b->plane[i].base % (size_t)plane) return 0;
    }
    return !d_CFDictionaryGetValue(wanted, d_kCVPixelBufferIOSurfacePropertiesKey) || b->surface;
}
DX_FN(CVPixelBufferIsCompatibleWithAttributes);

/* Borrowed from the buffer, which has one only when it was attached. */
static const void *d_CVImageBufferGetColorSpace(struct cv_pixel_buffer *b) {
    const void *space = cv_pixel_buffer(b) ? cv_attachment(&b->attachments, d_kCVImageBufferCGColorSpaceKey, NULL, false) : NULL;
    return space && d_CFGetTypeID(space) == CF_CG_COLORSPACE ? space : NULL;
}
DX_FN(CVImageBufferGetColorSpace);
