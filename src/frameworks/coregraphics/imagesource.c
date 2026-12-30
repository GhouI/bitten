/* ImageIO's image sources over the decoders here: PNG (png.c), baseline JPEG
 * (jpeg.c), JPEG 2000 (jpeg2000.c), and TIFF (tiff.c) and GIF (gif.c), which
 * may hold several images. A source holds the file's bytes; images are
 * decoded when asked for. Other formats are recognised by their signature (so the type is
 * right) but decode to nothing: their status is kCGImageStatusUnknownType.
 * Thumbnails are the full image. */
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "cg.h"

enum { STATUS_UNKNOWN_TYPE = -3, STATUS_INVALID_DATA = -4, STATUS_COMPLETE = 0 };

#define IMAGEIO_CONSTANTS(X) \
    X(kCGImagePropertyPixelWidth, "PixelWidth") \
    X(kCGImagePropertyPixelHeight, "PixelHeight") \
    X(kCGImagePropertyHasAlpha, "HasAlpha") \
    X(kCGImagePropertyColorModel, "ColorModel") \
    X(kCGImagePropertyColorModelRGB, "RGB") \
    X(kCGImagePropertyDepth, "Depth") \
    X(kCGImagePropertyOrientation, "Orientation") \
    X(kCGImagePropertyDPIWidth, "DPIWidth") \
    X(kCGImagePropertyDPIHeight, "DPIHeight") \
    X(kCGImagePropertyTIFFDictionary, "{TIFF}") \
    X(kCGImagePropertyTIFFCompression, "Compression") \
    X(kCGImagePropertyGIFDictionary, "{GIF}") \
    X(kCGImagePropertyGIFDelayTime, "DelayTime") \
    X(kCGImagePropertyGIFUnclampedDelayTime, "UnclampedDelayTime") \
    X(kCGImagePropertyGIFLoopCount, "LoopCount") \
    X(kCGImagePropertyGIFHasGlobalColorMap, "HasGlobalColorMap") \
    X(kCGImageSourceShouldCache, "kCGImageSourceShouldCache") \
    X(kCGImageSourceShouldCacheImmediately, "kCGImageSourceShouldCacheImmediately") \
    X(kCGImageSourceShouldAllowFloat, "kCGImageSourceShouldAllowFloat") \
    X(kCGImageSourceTypeIdentifierHint, "kCGImageSourceTypeIdentifierHint") \
    X(kCGImageSourceCreateThumbnailFromImageIfAbsent, "kCGImageSourceCreateThumbnailFromImageIfAbsent") \
    X(kCGImageSourceCreateThumbnailFromImageAlways, "kCGImageSourceCreateThumbnailFromImageAlways") \
    X(kCGImageSourceCreateThumbnailWithTransform, "kCGImageSourceCreateThumbnailWithTransform") \
    X(kCGImageSourceThumbnailMaxPixelSize, "kCGImageSourceThumbnailMaxPixelSize") \
    X(kCGImageDestinationLossyCompressionQuality, "kCGImageDestinationLossyCompressionQuality") \
    X(kCGImageDestinationBackgroundColor, "kCGImageDestinationBackgroundColor")

#define IO_DECLARE(name, value) const struct cf_string *d_##name; DX_EXPORT("_" #name, &d_##name);
IMAGEIO_CONSTANTS(IO_DECLARE)
#undef IO_DECLARE
__attribute__((constructor)) static void imageio_constants_init(void) {
#define IO_INIT(name, value) d_##name = d___CFStringMakeConstantString(value);
    IMAGEIO_CONSTANTS(IO_INIT)
#undef IO_INIT
}

struct cg_image_source {
    struct cf_object base;
    uint8_t *bytes;
    size_t length;
    size_t count;                          /* images the file says it has */
    struct cg_image **images;              /* each decoded on first use */
    bool *tried;
    struct cg_gif *gif;                    /* or NULL; images[0] is then the frame last asked for */
};
static void source_destroy(void *object) {
    struct cg_image_source *s = object;
    free(s->bytes);
    for (size_t i = 0; s->images && i < s->count; i++)
        if (s->images[i]) cg_release(s->images[i]);
    free(s->images);
    free(s->tried);
    cg_gif_close(s->gif);
}
static const struct cf_ops source_ops = {.destroy = source_destroy};
CF_TYPE_ID(CGImageSource, CF_CG_IMAGE_SOURCE);

static struct cg_image_source *source_with(const uint8_t *bytes, size_t n) {
    struct cg_image_source *s = cf_alloc(NULL, sizeof *s, CF_CG_IMAGE_SOURCE, &source_ops);
    if (!s) return NULL;
    s->bytes = malloc(n ? n : 1);
    if (!s->bytes) { cg_release(s); return NULL; }
    if (n) memcpy(s->bytes, bytes, n);
    s->length = n;
    s->gif = cg_gif_open(bytes, n);
    s->count = s->gif ? s->gif->count : cg_tiff_count(bytes, n);
    if (!s->count) s->count = 1;
    s->images = calloc(s->count, sizeof *s->images);
    s->tried = calloc(s->count, sizeof *s->tried);
    if (!s->images || !s->tried) { cg_release(s); return NULL; }
    return s;
}

static const char *type_of(const struct cg_image_source *s) {
    const uint8_t *b = s->bytes;
    size_t n = s->length;
    if (n >= 8 && !memcmp(b, "\x89PNG\r\n\x1a\n", 8)) return "public.png";
    if (n >= 3 && b[0] == 0xff && b[1] == 0xd8 && b[2] == 0xff) return "public.jpeg";
    if (cg_is_jpeg2000(b, n)) return "public.jpeg-2000";
    if (n >= 6 && (!memcmp(b, "GIF87a", 6) || !memcmp(b, "GIF89a", 6))) return "com.compuserve.gif";
    if (n >= 4 && (!memcmp(b, "II*\0", 4) || !memcmp(b, "MM\0*", 4))) return "public.tiff";
    if (n >= 2 && !memcmp(b, "BM", 2)) return "com.microsoft.bmp";
    if (n >= 4 && !memcmp(b, "\0\0\1\0", 4)) return "com.microsoft.ico";
    if (n >= 4 && !memcmp(b, "icns", 4)) return "com.apple.icns";
    if (n >= 12 && !memcmp(b, "RIFF", 4) && !memcmp(b + 8, "WEBP", 4)) return "org.webmproject.webp";
    if (n >= 12 && !memcmp(b + 4, "ftypheic", 8)) return "public.heic";
    return NULL;
}

static struct cg_image *decoded(struct cg_image_source *s, size_t i) {
    if (i >= s->count) return NULL;
    if (s->gif) { /* its last frame is kept: hundreds would take gigabytes */
        if (s->gif->next == i + 1 && s->images[0]) return s->images[0];
        if (s->gif->next > i) cg_gif_rewind(s->gif);
        const uint8_t *rgba = NULL;
        while (s->gif->next <= i) rgba = cg_gif_next(s->gif, s->bytes, s->length);
        cg_release(s->images[0]);
        return s->images[0] = cg_image_from_rgba(rgba, s->gif->width, s->gif->height);
    }
    if (!s->tried[i]) {
        s->tried[i] = true;
        size_t w = 0, h = 0;
        uint8_t *rgba = cg_png_decode(s->bytes, s->length, &w, &h);
        if (!rgba) rgba = cg_jpeg_decode(s->bytes, s->length, &w, &h);
        if (!rgba) rgba = cg_jpeg2000_decode(s->bytes, s->length, &w, &h);
        if (!rgba) rgba = cg_tiff_decode(s->bytes, s->length, i, &w, &h);
        if (rgba) {
            s->images[i] = cg_image_from_rgba(rgba, w, h);
            free(rgba);
        }
    }
    return s->images[i];
}

static bool has_image(struct cg_image_source *s, size_t i) { return s && (s->gif ? i < s->count : decoded(s, i) != NULL); }

/* Pixels an inch, or 0 when the file does not say. */
static double dpi_of(const struct cg_image_source *s, size_t i, bool vertical) {
    const uint8_t *b = s->bytes;
    const char *type = type_of(s);
    if (type && !strcmp(type, "public.png"))
        for (size_t at = 8; at + 12 <= s->length && memcmp(b + at + 4, "IDAT", 4);) {
            const size_t length = (size_t)b[at] << 24 | (size_t)b[at + 1] << 16 | (size_t)b[at + 2] << 8 | b[at + 3];
            if (length > s->length - at - 12) break;
            const uint8_t *v = b + at + 8 + (vertical ? 4 : 0);
            if (!memcmp(b + at + 4, "pHYs", 4) && length == 9 && b[at + 16] == 1) /* pixels a metre: 2835 is 72 */
                return floor(((size_t)v[0] << 24 | (size_t)v[1] << 16 | (size_t)v[2] << 8 | v[3]) * 0.0254 + 0.5);
            at += 12 + length;
        }
    if (type && !strcmp(type, "public.jpeg") && s->length >= 18 && !memcmp(b + 6, "JFIF", 5) && b[13]) {
        const uint8_t *v = b + (vertical ? 16 : 14);
        return (v[0] << 8 | v[1]) * (b[13] == 2 ? 2.54 : 1);
    }
    return cg_tiff_dpi(b, s->length, i, vertical);
}

static struct cg_image_source *d_CGImageSourceCreateWithData(const struct cf_data *data, const void *options) {
    if (!data || d_CFGetTypeID(data) != CF_DATA) return NULL;
    return source_with(d_CFDataGetBytePtr(data), (size_t)d_CFDataGetLength(data));
}
DX_FN(CGImageSourceCreateWithData);

static struct cg_image_source *d_CGImageSourceCreateWithDataProvider(const struct cg_provider *p, const void *options) {
    return p ? source_with(p->bytes, p->length) : NULL;
}
DX_FN(CGImageSourceCreateWithDataProvider);

typedef Boolean (*url_path_fn)(const void *, Boolean, uint8_t *, CFIndex);
static struct cg_image_source *d_CGImageSourceCreateWithURL(const void *url, const void *options) {
    url_path_fn path_of = (url_path_fn)dx_registry_lookup("_CFURLGetFileSystemRepresentation");
    char path[4096];
    if (!url || !path_of || !path_of(url, 1, (uint8_t *)path, sizeof path)) return NULL;
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;
    uint8_t *bytes = NULL;
    size_t n = 0, cap = 0;
    for (;;) {
        if (n == cap) {
            cap = cap ? cap * 2 : 65536;
            uint8_t *q = realloc(bytes, cap);
            if (!q) { free(bytes); fclose(f); return NULL; }
            bytes = q;
        }
        size_t got = fread(bytes + n, 1, cap - n, f);
        if (!got) break;
        n += got;
    }
    fclose(f);
    struct cg_image_source *s = source_with(bytes, n);
    free(bytes);
    return s;
}
DX_FN(CGImageSourceCreateWithURL);

static int d_CGImageSourceGetStatus(struct cg_image_source *s) {
    if (!s) return STATUS_INVALID_DATA;
    if (!type_of(s)) return STATUS_UNKNOWN_TYPE;
    return has_image(s, 0) ? STATUS_COMPLETE : STATUS_UNKNOWN_TYPE;
}
DX_FN(CGImageSourceGetStatus);
static int d_CGImageSourceGetStatusAtIndex(struct cg_image_source *s, size_t i) {
    return i == 0 ? d_CGImageSourceGetStatus(s) : has_image(s, i) ? STATUS_COMPLETE : STATUS_INVALID_DATA;
}
DX_FN(CGImageSourceGetStatusAtIndex);

/* The types it decodes. */
static const struct cf_array *d_CGImageSourceCopyTypeIdentifiers(void) {
    const void *types[] = {d___CFStringMakeConstantString("public.png"), d___CFStringMakeConstantString("public.jpeg"),
                           d___CFStringMakeConstantString("public.tiff"), d___CFStringMakeConstantString("public.jpeg-2000"),
                           d___CFStringMakeConstantString("com.compuserve.gif")};
    return d_CFArrayCreate(NULL, types, 5, &d_kCFTypeArrayCallBacks);
}
DX_FN(CGImageSourceCopyTypeIdentifiers);

static size_t d_CGImageSourceGetCount(struct cg_image_source *s) { return has_image(s, 0) ? s->count : 0; }
DX_FN(CGImageSourceGetCount);

static const struct cf_string *d_CGImageSourceGetType(struct cg_image_source *s) {
    const char *t = s ? type_of(s) : NULL;
    return t ? d___CFStringMakeConstantString(t) : NULL;
}
DX_FN(CGImageSourceGetType);

struct cg_image *d_CGImageSourceCreateImageAtIndex(struct cg_image_source *s, size_t i, const void *options) {
    struct cg_image *img = s ? decoded(s, i) : NULL;
    return img ? cg_retain(img) : NULL;
}
DX_FN(CGImageSourceCreateImageAtIndex);
/* The image made smaller: each pixel the average of those it covers. */
static struct cg_image *smaller(const struct cg_image *img, size_t w, size_t h) {
    uint8_t *out = malloc(w * h * 4);
    if (!out) return NULL;
    for (size_t y = 0; y < h; y++) {
        const size_t top = y * img->height / h, bottom = (y + 1) * img->height / h;
        for (size_t x = 0; x < w; x++) {
            const size_t left = x * img->width / w, right = (x + 1) * img->width / w, n = (bottom - top) * (right - left);
            uint64_t sum[4] = {0};
            for (size_t sy = top; sy < bottom; sy++)
                for (size_t sx = left; sx < right; sx++)
                    for (int c = 0; c < 4; c++) sum[c] += img->rgba[(sy * img->width + sx) * 4 + (size_t)c];
            for (int c = 0; c < 4; c++) out[(y * w + x) * 4 + (size_t)c] = (uint8_t)((sum[c] + n / 2) / n);
        }
    }
    struct cg_image *made = cg_image_from_rgba(out, w, h);
    free(out);
    return made;
}
static struct cg_image *d_CGImageSourceCreateThumbnailAtIndex(struct cg_image_source *s, size_t i, const void *options) {
    struct cg_image *img = d_CGImageSourceCreateImageAtIndex(s, i, options);
    const void *limit = options ? d_CFDictionaryGetValue(options, d_kCGImageSourceThumbnailMaxPixelSize) : NULL;
    double most = 0;
    if (!img || !limit || !d_CFNumberGetValue(limit, 13 /* double */, &most) || most < 1) return img;
    const size_t longest = img->width > img->height ? img->width : img->height;
    if (longest <= most) return img;
    const double scale = most / (double)longest;
    size_t w = (size_t)((double)img->width * scale + 0.5), h = (size_t)((double)img->height * scale + 0.5);
    struct cg_image *made = smaller(img, w ? w : 1, h ? h : 1);
    cg_release(img);
    return made;
}
DX_FN(CGImageSourceCreateThumbnailAtIndex);

/* {GIF: ...}: a frame's delay in seconds, or what is said of the whole file. */
static struct cf_dict *gif_properties(const struct cg_gif *g, const struct cg_gif_frame *f) {
    const double unclamped = f ? f->delay / 100.0 : 0, delay = unclamped < 0.1 ? 0.1 : unclamped;
    const void *keys[2], *vals[2];
    if (f) {
        keys[0] = d_kCGImagePropertyGIFDelayTime;
        keys[1] = d_kCGImagePropertyGIFUnclampedDelayTime;
        vals[0] = d_CFNumberCreate(NULL, 13 /* double */, &delay);
        vals[1] = d_CFNumberCreate(NULL, 13, &unclamped);
    } else {
        keys[0] = d_kCGImagePropertyGIFLoopCount;
        keys[1] = d_kCGImagePropertyGIFHasGlobalColorMap;
        vals[0] = d_CFNumberCreate(NULL, 3, &g->loops);
        vals[1] = d_CFRetain(g->global_map ? d_kCFBooleanTrue : d_kCFBooleanFalse);
    }
    struct cf_dict *d = d_CFDictionaryCreate(NULL, keys, vals, 2, &d_kCFTypeDictionaryKeyCallBacks, &d_kCFTypeDictionaryValueCallBacks);
    for (int i = 0; i < 2; i++) d_CFRelease(vals[i]);
    return d;
}
static struct cf_dict *properties(struct cg_image_source *s, size_t at) {
    if (!has_image(s, at)) return NULL;
    const struct cg_image *img = s->gif ? NULL : decoded(s, at);
    int w = (int)(img ? img->width : s->gif->width), h = (int)(img ? img->height : s->gif->height), depth = 8;
    double across = dpi_of(s, at, false), down = dpi_of(s, at, true);
    const void *keys[7] = {d_kCGImagePropertyColorModel, d_kCGImagePropertyPixelWidth, d_kCGImagePropertyPixelHeight,
                           d_kCGImagePropertyDepth, d_kCGImagePropertyDPIWidth, d_kCGImagePropertyDPIHeight};
    const void *vals[7] = {d_kCGImagePropertyColorModelRGB, d_CFNumberCreate(NULL, 3, &w), d_CFNumberCreate(NULL, 3, &h),
                          d_CFNumberCreate(NULL, 3, &depth), d_CFNumberCreate(NULL, 13 /* double */, &across),
                          d_CFNumberCreate(NULL, 13, &down)};
    struct cf_dict *own = s->gif ? gif_properties(s->gif, &s->gif->frames[at]) : NULL; /* the format's */
    const int compression = cg_tiff_compression(s->bytes, s->length, at);
    if (compression) {
        const void *number = d_CFNumberCreate(NULL, 3, &compression);
        own = d_CFDictionaryCreate(NULL, (const void *[]){d_kCGImagePropertyTIFFCompression}, &number, 1, &d_kCFTypeDictionaryKeyCallBacks,
                                   &d_kCFTypeDictionaryValueCallBacks);
        d_CFRelease(number);
    }
    int count = across > 0 && down > 0 ? 6 : 4;
    const void *resolution[] = {vals[4], vals[5]};
    if (own) {
        keys[count] = s->gif ? d_kCGImagePropertyGIFDictionary : d_kCGImagePropertyTIFFDictionary;
        vals[count++] = own;
    }
    struct cf_dict *d = d_CFDictionaryCreate(NULL, keys, vals, count, &d_kCFTypeDictionaryKeyCallBacks,
                                             &d_kCFTypeDictionaryValueCallBacks);
    for (int i = 1; i < 4; i++) d_CFRelease(vals[i]);
    for (int i = 0; i < 2; i++) d_CFRelease(resolution[i]);
    if (own) d_CFRelease(own);
    return d;
}
static struct cf_dict *d_CGImageSourceCopyPropertiesAtIndex(struct cg_image_source *s, size_t i, const void *options) {
    return s ? properties(s, i) : NULL;
}
DX_FN(CGImageSourceCopyPropertiesAtIndex);
static struct cf_dict *d_CGImageSourceCopyProperties(struct cg_image_source *s, const void *options) {
    const void *key = d_kCGImagePropertyGIFDictionary, *gif = s && s->gif ? gif_properties(s->gif, NULL) : NULL;
    struct cf_dict *d = d_CFDictionaryCreate(NULL, &key, &gif, gif ? 1 : 0, &d_kCFTypeDictionaryKeyCallBacks, &d_kCFTypeDictionaryValueCallBacks);
    if (gif) d_CFRelease(gif);
    return d;
}
DX_FN(CGImageSourceCopyProperties);

static struct cg_image *d_CGImageCreateWithJPEGDataProvider(const struct cg_provider *p, const CGFloat *decode,
                                                            bool interpolate, int intent) {
    if (!p) return NULL;
    size_t w = 0, h = 0;
    uint8_t *rgba = cg_jpeg_decode(p->bytes, p->length, &w, &h);
    if (!rgba) return NULL;
    struct cg_image *img = cg_image_from_rgba(rgba, w, h);
    free(rgba);
    return img;
}
DX_FN(CGImageCreateWithJPEGDataProvider);

/* CoreGraphics' own PNG entry point. */
static struct cg_image *d_CGImageCreateWithPNGDataProvider(const struct cg_provider *p, const CGFloat *decode,
                                                           bool interpolate, int intent) {
    if (!p) return NULL;
    size_t w = 0, h = 0;
    uint8_t *rgba = cg_png_decode(p->bytes, p->length, &w, &h);
    if (!rgba) return NULL;
    struct cg_image *img = cg_image_from_rgba(rgba, w, h);
    free(rgba);
    return img;
}
DX_FN(CGImageCreateWithPNGDataProvider);
