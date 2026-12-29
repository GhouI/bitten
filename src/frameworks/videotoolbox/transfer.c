/* VTPixelTransferSession: copy a picture into another pixel buffer, scaling it
 * and converting between RGB and Y'CbCr formats; and VTPixelRotationSession,
 * which turns and mirrors one. This is arithmetic, so it works without the
 * hardware that VideoToolbox's codecs need.
 *
 * Colours are converted by matrix and range only: primaries and transfer
 * functions pass through, and are carried over as attachments. */
#include <math.h>

#include "../corevideo/cv.h"

enum {
    kVTPropertyNotSupportedErr = -12900, kVTParameterErr = -12902, kVTInvalidSessionErr = -12903,
    kVTAllocationFailedErr = -12904, kVTPixelTransferNotSupportedErr = -12905, kVTPixelRotationNotSupportedErr = -12914,
};
#define TRANSFER_TAGS(X) \
    X(kVTPixelTransferPropertyKey_ScalingMode, "ScalingMode") \
    X(kVTPixelTransferPropertyKey_DestinationCleanAperture, "DestinationCleanAperture") \
    X(kVTPixelTransferPropertyKey_DestinationPixelAspectRatio, "DestinationPixelAspectRatio") \
    X(kVTPixelTransferPropertyKey_DownsamplingMode, "DownsamplingMode") \
    X(kVTPixelTransferPropertyKey_DestinationColorPrimaries, "DestinationColorPrimaries") \
    X(kVTPixelTransferPropertyKey_DestinationTransferFunction, "DestinationTransferFunction") \
    X(kVTPixelTransferPropertyKey_DestinationICCProfile, "DestinationICCProfile") \
    X(kVTPixelTransferPropertyKey_DestinationYCbCrMatrix, "DestinationYCbCrMatrix") \
    X(kVTPixelTransferPropertyKey_RealTime, "RealTime") \
    X(kVTScalingMode_Normal, "Normal") \
    X(kVTScalingMode_CropSourceToCleanAperture, "CropSourceToCleanAperture") \
    X(kVTScalingMode_Letterbox, "Letterbox") \
    X(kVTScalingMode_Trim, "Trim") \
    X(kVTDownsamplingMode_Decimate, "Decimate") \
    X(kVTDownsamplingMode_Average, "Average") \
    X(kVTPixelRotationPropertyKey_Rotation, "Rotation") \
    X(kVTPixelRotationPropertyKey_FlipHorizontalOrientation, "FlipHorizontalOrientation") \
    X(kVTPixelRotationPropertyKey_FlipVerticalOrientation, "FlipVerticalOrientation") \
    X(kVTRotation_0, "0") \
    X(kVTRotation_CW90, "CW90") \
    X(kVTRotation_180, "180") \
    X(kVTRotation_CCW90, "CCW90")
#define DECLARE(tag, value) static const void *d_##tag; DX_EXPORT("_" #tag, &d_##tag);
TRANSFER_TAGS(DECLARE)
__attribute__((constructor)) static void transfer_tags(void) {
#define INITIALIZE(tag, value) d_##tag = d___CFStringMakeConstantString(value);
    TRANSFER_TAGS(INITIALIZE)
}

struct vt_transfer {
    struct cf_object base;
    struct cv_attachments properties; /* as attachments, for their locking */
    bool invalid;
};
static void transfer_destroy(void *object) { cv_attachments_destroy(&((struct vt_transfer *)object)->properties); }
static const struct cf_ops transfer_ops = {.destroy = transfer_destroy};
CF_TYPE_ID(VTPixelTransferSession, CF_VT_PIXEL_TRANSFER);
CF_TYPE_ID(VTPixelRotationSession, CF_VT_PIXEL_ROTATION);

static int32_t new_session(const void *allocator, uint32_t type, struct vt_transfer **out) {
    if (!out) return kVTParameterErr;
    *out = cf_alloc(allocator, sizeof **out, type, &transfer_ops);
    if (!*out) return kVTAllocationFailedErr;
    cv_attachments_init(&(*out)->properties);
    return 0;
}
static int32_t d_VTPixelTransferSessionCreate(const void *allocator, struct vt_transfer **out) {
    return new_session(allocator, CF_VT_PIXEL_TRANSFER, out);
}
DX_FN(VTPixelTransferSessionCreate);
static int32_t d_VTPixelRotationSessionCreate(const void *allocator, struct vt_transfer **out) {
    return new_session(allocator, CF_VT_PIXEL_ROTATION, out);
}
DX_FN(VTPixelRotationSessionCreate);
static struct vt_transfer *session(const void *object) {
    CFTypeID type = object && cf_is_cf(object) ? d_CFGetTypeID(object) : 0;
    struct vt_transfer *s = type == CF_VT_PIXEL_TRANSFER || type == CF_VT_PIXEL_ROTATION ? (void *)object : NULL;
    return s && !s->invalid ? s : NULL;
}
static bool rotates(const struct vt_transfer *s) { return d_CFGetTypeID(s) == CF_VT_PIXEL_ROTATION; }
static void d_VTPixelTransferSessionInvalidate(void *object) {
    struct vt_transfer *s = session(object);
    if (s) s->invalid = true;
}
DX_FN(VTPixelTransferSessionInvalidate);
DX_EXPORT("_VTPixelRotationSessionInvalidate", d_VTPixelTransferSessionInvalidate);

/* The only sessions there are: no codec is available, so no others exist. */
static bool known(const struct vt_transfer *s, const void *key) {
    if (rotates(s))
        return d_CFEqual(key, d_kVTPixelRotationPropertyKey_Rotation) ||
               d_CFEqual(key, d_kVTPixelRotationPropertyKey_FlipHorizontalOrientation) ||
               d_CFEqual(key, d_kVTPixelRotationPropertyKey_FlipVerticalOrientation);
    const void *keys[] = {
        d_kVTPixelTransferPropertyKey_ScalingMode, d_kVTPixelTransferPropertyKey_DestinationCleanAperture,
        d_kVTPixelTransferPropertyKey_DestinationPixelAspectRatio, d_kVTPixelTransferPropertyKey_DownsamplingMode,
        d_kVTPixelTransferPropertyKey_DestinationColorPrimaries, d_kVTPixelTransferPropertyKey_DestinationTransferFunction,
        d_kVTPixelTransferPropertyKey_DestinationICCProfile, d_kVTPixelTransferPropertyKey_DestinationYCbCrMatrix,
        d_kVTPixelTransferPropertyKey_RealTime,
    };
    for (size_t i = 0; i < sizeof keys / sizeof *keys; i++) if (d_CFEqual(key, keys[i])) return true;
    return false;
}
static int32_t d_VTSessionSetProperty(void *object, const void *key, const void *value) {
    struct vt_transfer *s = session(object);
    if (!s) return kVTInvalidSessionErr;
    if (!key) return kVTParameterErr;
    if (!known(s, key)) return kVTPropertyNotSupportedErr;
    if (value) cv_attach(&s->properties, key, value, 0);
    else cv_detach(&s->properties, key);
    return 0;
}
DX_FN(VTSessionSetProperty);
static int32_t d_VTSessionSetProperties(void *object, const struct cf_dict *dict) {
    if (!session(object)) return kVTInvalidSessionErr;
    if (!dict) return kVTParameterErr;
    CFIndex n = ((CFIndex (*)(const struct cf_dict *))dx_registry_lookup("_CFDictionaryGetCount"))(dict);
    const void **pairs = malloc((size_t)(n ? n : 1) * 2 * sizeof *pairs);
    if (!pairs) return kVTAllocationFailedErr;
    ((void (*)(const struct cf_dict *, const void **, const void **))
         dx_registry_lookup("_CFDictionaryGetKeysAndValues"))(dict, pairs, pairs + n);
    int32_t status = 0;
    for (CFIndex i = 0; i < n; i++) {
        int32_t one = d_VTSessionSetProperty(object, pairs[i], pairs[n + i]);
        if (one) status = one;
    }
    free(pairs);
    return status;
}
DX_FN(VTSessionSetProperties);
static int32_t d_VTSessionCopyProperty(void *object, const void *key, const void *allocator, void *out) {
    if (out) *(const void **)out = NULL;
    struct vt_transfer *s = session(object);
    if (!s) return kVTInvalidSessionErr;
    if (!key || !out) return kVTParameterErr;
    if (!known(s, key)) return kVTPropertyNotSupportedErr;
    *(const void **)out = cv_attachment(&s->properties, key, NULL, true);
    return 0;
}
DX_FN(VTSessionCopyProperty);
static int32_t d_VTSessionCopySupportedPropertyDictionary(void *object, struct cf_dict **out) {
    if (out) *out = NULL;
    struct vt_transfer *s = session(object);
    if (!s) return kVTInvalidSessionErr;
    if (!out) return kVTParameterErr;
    *out = cv_mutable_dict();
    struct cf_dict *nothing = cv_mutable_dict();
    if (rotates(s)) {
        cv_put(*out, d_kVTPixelRotationPropertyKey_Rotation, nothing);
        cv_put(*out, d_kVTPixelRotationPropertyKey_FlipHorizontalOrientation, nothing);
        cv_put(*out, d_kVTPixelRotationPropertyKey_FlipVerticalOrientation, nothing);
        d_CFRelease(nothing);
        return 0;
    }
    cv_put(*out, d_kVTPixelTransferPropertyKey_ScalingMode, nothing);
    cv_put(*out, d_kVTPixelTransferPropertyKey_DestinationCleanAperture, nothing);
    cv_put(*out, d_kVTPixelTransferPropertyKey_DownsamplingMode, nothing);
    cv_put(*out, d_kVTPixelTransferPropertyKey_DestinationYCbCrMatrix, nothing);
    d_CFRelease(nothing);
    return 0;
}
DX_FN(VTSessionCopySupportedPropertyDictionary);

/* ---- pixels ------------------------------------------------------------------- */

/* Red, green, blue or luma, blue difference, red difference; then alpha. */
typedef struct { float c[4]; } pixel;
enum layout { RGB8, GRAY8, ARGB16, YUV_PLANES, YUV_BLOCKS };
struct view {
    struct cv_pixel_buffer *b;
    const struct cv_format *f;
    enum layout layout;
    int8_t place[4]; /* byte of red, green, blue, alpha; or of Y0, Cb, Y1, Cr */
    int step;
    bool yuv, full, deep; /* deep: 16 bits a sample, from the top */
};

static bool open_view(struct cv_pixel_buffer *b, struct view *v) {
    static const struct { uint32_t code; int step; int8_t place[4]; } rgb[] = {
        {'BGRA', 4, {2, 1, 0, 3}}, {32, 4, {1, 2, 3, 0}}, {'ABGR', 4, {3, 2, 1, 0}}, {'RGBA', 4, {0, 1, 2, 3}},
        {24, 3, {0, 1, 2, -1}}, {'24BG', 3, {2, 1, 0, -1}},
    };
    *v = (struct view){.b = b, .f = cv_format(b->code)};
    for (size_t i = 0; i < sizeof rgb / sizeof *rgb; i++)
        if (rgb[i].code == b->code) {
            v->step = rgb[i].step;
            memcpy(v->place, rgb[i].place, 4);
            return true;
        }
    if (b->code == 'L008') { v->layout = GRAY8; return true; }
    if (b->code == 'b64a') { v->layout = ARGB16; return true; }
    v->yuv = true;
    if (b->code == '2vuy' || b->code == 'yuvs' || b->code == 'yuvf') {
        v->layout = YUV_BLOCKS;
        v->full = b->code == 'yuvf';
        memcpy(v->place, b->code == '2vuy' ? (int8_t[]){1, 0, 3, 2} : (int8_t[]){0, 1, 2, 3}, 4);
        return true;
    }
    if (!v->f || !v->f->planes || b->planes != v->f->planes) return false;
    v->layout = YUV_PLANES;
    v->deep = v->f->plane[0].bytes == 2;
    v->full = b->code == '420f' || b->code == '422f' || b->code == '444f' || b->code == 'f420' ||
              b->code == 'xf20' || b->code == 'xf22' || b->code == 'xf44';
    return true;
}

static float luma_in(const struct view *v, float n) { /* n in steps of 1 / 256 */
    return v->full ? n / (v->deep ? 255.75f : 255.f) : (n - 16) / 219;
}
static float chroma_in(const struct view *v, float n) { return (n - 128) / (v->full ? 255.f : 224.f); }
static float sample(const struct view *v, const uint8_t *p) {
    return v->deep ? (float)(p[0] | p[1] << 8) / 256 : *p;
}

static pixel read_pixel(const struct view *v, size_t x, size_t y) {
    const struct cv_plane *p = v->b->plane;
    pixel r = {{0, 0, 0, 1}};
    if (v->layout == RGB8) {
        const uint8_t *s = p->base + y * p->row_bytes + x * (size_t)v->step;
        for (int i = 0; i < 4; i++) if (v->place[i] >= 0) r.c[i] = (float)s[v->place[i]] / 255;
    } else if (v->layout == GRAY8) {
        r.c[0] = r.c[1] = r.c[2] = (float)p->base[y * p->row_bytes + x] / 255;
    } else if (v->layout == ARGB16) {
        const uint8_t *s = p->base + y * p->row_bytes + x * 8; /* big-endian */
        for (int i = 0; i < 4; i++) r.c[i] = (float)(s[(i + 1) % 4 * 2] << 8 | s[(i + 1) % 4 * 2 + 1]) / 65535;
    } else if (v->layout == YUV_BLOCKS) {
        const uint8_t *s = p->base + y * p->row_bytes + x / 2 * 4;
        r.c[0] = luma_in(v, s[v->place[x & 1 ? 2 : 0]]);
        r.c[1] = chroma_in(v, s[v->place[1]]);
        r.c[2] = chroma_in(v, s[v->place[3]]);
    } else {
        size_t size = v->deep ? 2 : 1, cx = x >> v->f->plane[1].xshift, cy = y >> v->f->plane[1].yshift;
        r.c[0] = luma_in(v, sample(v, p[0].base + y * p[0].row_bytes + x * size));
        const uint8_t *cb, *cr;
        if (v->f->planes == 2) {
            cb = p[1].base + cy * p[1].row_bytes + cx * 2 * size;
            cr = cb + size;
        } else {
            cb = p[1].base + cy * p[1].row_bytes + cx * size;
            cr = p[2].base + cy * p[2].row_bytes + cx * size;
        }
        r.c[1] = chroma_in(v, sample(v, cb));
        r.c[2] = chroma_in(v, sample(v, cr));
    }
    return r;
}

static uint32_t clamp(float n, float limit) { return n <= 0 ? 0 : n >= limit ? (uint32_t)limit : (uint32_t)(n + 0.5f); }
static void store(const struct view *v, uint8_t *p, float n) {
    if (!v->deep) { *p = (uint8_t)clamp(n, 255); return; }
    /* Ten bits at the top of sixteen, or all sixteen for the sv formats. */
    bool sixteen = v->b->code == 'sv22' || v->b->code == 'sv44';
    uint32_t value = sixteen ? clamp(n * 256, 65535) : clamp(n * 4, 1023) << 6;
    p[0] = (uint8_t)value;
    p[1] = (uint8_t)(value >> 8);
}
static float luma_out(const struct view *v, float n) {
    return v->full ? n * (v->deep ? 255.75f : 255.f) : 16 + n * 219;
}
static float chroma_out(const struct view *v, float n) { return 128 + n * (v->full ? 255.f : 224.f); }

/* Write rows [y, y + count) from `rows`; count covers whole chroma rows. */
static void write_rows(const struct view *v, size_t y, size_t count, const pixel *rows) {
    const struct cv_plane *p = v->b->plane;
    size_t width = v->b->width;
    for (size_t j = 0; j < count; j++) {
        const pixel *in = rows + j * width;
        uint8_t *line = p[0].base + (y + j) * p[0].row_bytes;
        for (size_t x = 0; x < width; x++) {
            const float *c = in[x].c;
            if (v->layout == RGB8) {
                uint8_t *s = line + x * (size_t)v->step;
                for (int i = 0; i < 4; i++) if (v->place[i] >= 0) s[v->place[i]] = (uint8_t)clamp(c[i] * 255, 255);
            } else if (v->layout == GRAY8) {
                line[x] = (uint8_t)clamp((0.2126f * c[0] + 0.7152f * c[1] + 0.0722f * c[2]) * 255, 255);
            } else if (v->layout == ARGB16) {
                for (int i = 0; i < 4; i++) {
                    uint32_t n = clamp(c[i] * 65535, 65535);
                    line[x * 8 + (size_t)((i + 1) % 4 * 2)] = (uint8_t)(n >> 8);
                    line[x * 8 + (size_t)((i + 1) % 4 * 2) + 1] = (uint8_t)n;
                }
            } else if (v->layout == YUV_BLOCKS) {
                uint8_t *s = line + x / 2 * 4;
                s[v->place[x & 1 ? 2 : 0]] = (uint8_t)clamp(luma_out(v, c[0]), 255);
                if (x & 1) continue;
                const float *next = x + 1 < width ? in[x + 1].c : c;
                s[v->place[1]] = (uint8_t)clamp(chroma_out(v, (c[1] + next[1]) / 2), 255);
                s[v->place[3]] = (uint8_t)clamp(chroma_out(v, (c[2] + next[2]) / 2), 255);
            } else store(v, line + x * (v->deep ? 2 : 1), luma_out(v, c[0]));
        }
    }
    if (v->layout != YUV_PLANES) return;
    size_t size = v->deep ? 2 : 1, across = (size_t)1 << v->f->plane[1].xshift, down = (size_t)1 << v->f->plane[1].yshift;
    for (size_t j = 0; j < count; j += down)
        for (size_t x = 0; x < width; x += across) {
            float cb = 0, cr = 0, n = 0;
            for (size_t b = j; b < j + down && b < count; b++)
                for (size_t a = x; a < x + across && a < width; a++, n++) {
                    cb += rows[b * width + a].c[1];
                    cr += rows[b * width + a].c[2];
                }
            size_t cx = x / across, cy = (y + j) / down;
            bool two = v->f->planes == 2;
            uint8_t *first = p[1].base + cy * p[1].row_bytes + cx * (two ? 2 : 1) * size;
            uint8_t *second = two ? first + size : p[2].base + cy * p[2].row_bytes + cx * size;
            store(v, first, chroma_out(v, cb / n));
            store(v, second, chroma_out(v, cr / n));
        }
}

struct weights { float red, blue; };
static struct weights matrix_of(struct cv_pixel_buffer *b, const void *name) {
    if (!name) name = cv_attachment(&b->attachments, d_kCVImageBufferYCbCrMatrixKey, NULL, false);
    if (name && d_CFEqual(name, d_kCVImageBufferYCbCrMatrix_ITU_R_601_4)) return (struct weights){0.299f, 0.114f};
    if (name && d_CFEqual(name, d_kCVImageBufferYCbCrMatrix_ITU_R_2020)) return (struct weights){0.2627f, 0.0593f};
    if (name && d_CFEqual(name, d_kCVImageBufferYCbCrMatrix_SMPTE_240M_1995)) return (struct weights){0.212f, 0.087f};
    if (name && d_CFEqual(name, d_kCVImageBufferYCbCrMatrix_ITU_R_709_2)) return (struct weights){0.2126f, 0.0722f};
    return b->height < 720 ? (struct weights){0.299f, 0.114f} : (struct weights){0.2126f, 0.0722f};
}
static void to_rgb(float *c, struct weights w) {
    float y = c[0], r = y + 2 * (1 - w.red) * c[2], b = y + 2 * (1 - w.blue) * c[1];
    c[1] = (y - w.red * r - w.blue * b) / (1 - w.red - w.blue);
    c[0] = r;
    c[2] = b;
}
static void to_yuv(float *c, struct weights w) {
    float y = w.red * c[0] + (1 - w.red - w.blue) * c[1] + w.blue * c[2];
    float cb = (c[2] - y) / (2 * (1 - w.blue)), cr = (c[0] - y) / (2 * (1 - w.red));
    c[0] = y;
    c[1] = cb;
    c[2] = cr;
}

/* The source at a point measured in pixel centres, between four pixels. */
static pixel between(const struct view *v, double x, double y) {
    double limit_x = (double)v->b->width - 1, limit_y = (double)v->b->height - 1;
    x = fmin(fmax(x, 0), limit_x);
    y = fmin(fmax(y, 0), limit_y);
    size_t x0 = (size_t)x, y0 = (size_t)y;
    float fx = (float)(x - (double)x0), fy = (float)(y - (double)y0);
    pixel a = read_pixel(v, x0, y0);
    if (fx > 0) {
        pixel b = read_pixel(v, x0 + 1, y0);
        for (int i = 0; i < 4; i++) a.c[i] += (b.c[i] - a.c[i]) * fx;
    }
    if (fy > 0) {
        pixel c = read_pixel(v, x0, y0 + 1);
        if (fx > 0) {
            pixel d = read_pixel(v, x0 + 1, y0 + 1);
            for (int i = 0; i < 4; i++) c.c[i] += (d.c[i] - c.c[i]) * fx;
        }
        for (int i = 0; i < 4; i++) a.c[i] += (c.c[i] - a.c[i]) * fy;
    }
    return a;
}

static int32_t transfer(struct view *src, struct view *dst, cv_rect from, cv_rect to, struct weights in,
                        struct weights out, bool average) {
    size_t width = dst->b->width, height = dst->b->height;
    size_t group = dst->layout == YUV_PLANES ? (size_t)1 << dst->f->plane[1].yshift : 1;
    pixel *rows = malloc(width * group * sizeof *rows);
    if (!rows) return kVTAllocationFailedErr;
    double sx = from.width / to.width, sy = from.height / to.height;
    bool exact = sx == 1 && sy == 1 && from.x - to.x == rint(from.x - to.x) && from.y - to.y == rint(from.y - to.y);
    int nx = average && sx > 1 ? (int)fmin(ceil(sx), 16) : 1, ny = average && sy > 1 ? (int)fmin(ceil(sy), 16) : 1;
    bool convert = src->yuv != dst->yuv || (src->yuv && (in.red != out.red || in.blue != out.blue));
    for (size_t y = 0; y < height; y += group) {
        size_t count = height - y < group ? height - y : group;
        for (size_t j = 0; j < count; j++)
            for (size_t x = 0; x < width; x++) {
                pixel *p = &rows[j * width + x];
                double dx = (double)x + 0.5 - to.x, dy = (double)(y + j) + 0.5 - to.y;
                *p = (pixel){{0, 0, 0, 1}}; /* black in either form */
                if (dx < 0 || dy < 0 || dx > to.width || dy > to.height) continue;
                double cx = from.x + dx * sx, cy = from.y + dy * sy;
                if (exact) {
                    if (cx >= 0 && cy >= 0 && cx < (double)src->b->width && cy < (double)src->b->height)
                        *p = read_pixel(src, (size_t)cx, (size_t)cy);
                } else if (nx * ny == 1) *p = between(src, cx - 0.5, cy - 0.5);
                else {
                    p->c[3] = 0;
                    for (int a = 0; a < ny; a++)
                        for (int b = 0; b < nx; b++) {
                            pixel q = between(src, cx - 0.5 + ((b + 0.5) / nx - 0.5) * sx,
                                              cy - 0.5 + ((a + 0.5) / ny - 0.5) * sy);
                            for (int i = 0; i < 4; i++) p->c[i] += q.c[i] / (float)(nx * ny);
                        }
                }
                if (convert && src->yuv) to_rgb(p->c, in);
                if (convert && dst->yuv) to_yuv(p->c, out);
            }
        write_rows(dst, y, count, rows);
    }
    free(rows);
    return 0;
}

static int32_t d_VTPixelTransferSessionTransferImage(void *object, struct cv_pixel_buffer *from,
                                                     struct cv_pixel_buffer *to) {
    struct vt_transfer *s = session(object);
    if (!s || rotates(s)) return kVTInvalidSessionErr;
    if (!(from = cv_pixel_buffer(from)) || !(to = cv_pixel_buffer(to))) return kVTParameterErr;
    struct view src, dst;
    if (!open_view(from, &src) || !open_view(to, &dst)) return kVTPixelTransferNotSupportedErr;
#define PROPERTY(name) cv_attachment(&s->properties, d_kVTPixelTransferPropertyKey_##name, NULL, false)
    const void *mode = PROPERTY(ScalingMode), *sampling = PROPERTY(DownsamplingMode);
    const void *aperture = PROPERTY(DestinationCleanAperture), *matrix = PROPERTY(DestinationYCbCrMatrix);
    struct weights in = matrix_of(from, NULL), out;
    cv_propagate(&from->attachments, &to->attachments);
    if (aperture) cv_attach(&to->attachments, d_kCVImageBufferCleanApertureKey, aperture, ATTACH_PROPAGATE);
    if (matrix) cv_attach(&to->attachments, d_kCVImageBufferYCbCrMatrixKey, matrix, ATTACH_PROPAGATE);
    /* Without a matrix of its own, the result keeps the source's. */
    out = cv_attachment(&to->attachments, d_kCVImageBufferYCbCrMatrixKey, NULL, false) || !src.yuv ? matrix_of(to, NULL) : in;

    cv_rect source = {0, 0, (double)from->width, (double)from->height};
    cv_rect target = {0, 0, (double)to->width, (double)to->height};
    if (mode && !d_CFEqual(mode, d_kVTScalingMode_Normal)) {
        source = cv_clean_rect(from);
        target = cv_clean_rect(to);
        double sx = target.width / source.width, sy = target.height / source.height;
        if (d_CFEqual(mode, d_kVTScalingMode_Letterbox)) {
            double scale = fmin(sx, sy), w = source.width * scale, h = source.height * scale;
            target = (cv_rect){target.x + (target.width - w) / 2, target.y + (target.height - h) / 2, w, h};
        } else if (d_CFEqual(mode, d_kVTScalingMode_Trim)) {
            double scale = fmax(sx, sy), w = target.width / scale, h = target.height / scale;
            source = (cv_rect){source.x + (source.width - w) / 2, source.y + (source.height - h) / 2, w, h};
        }
    }
    if (source.width <= 0 || source.height <= 0 || target.width <= 0 || target.height <= 0) return kVTParameterErr;
    return transfer(&src, &dst, source, target, in, out, sampling && d_CFEqual(sampling, d_kVTDownsamplingMode_Average));
}
DX_FN(VTPixelTransferSessionTransferImage);

/* ---- turning ----------------------------------------------------------------------------- */

/* The picture is turned first and mirrored then. The formats have to be of one
 * kind, and the destination of the turned size: nothing is scaled here. */
static int32_t d_VTPixelRotationSessionRotateImage(void *object, struct cv_pixel_buffer *from, struct cv_pixel_buffer *to) {
    struct vt_transfer *s = session(object);
    if (!s || !rotates(s)) return kVTInvalidSessionErr;
    if (!(from = cv_pixel_buffer(from)) || !(to = cv_pixel_buffer(to))) return kVTParameterErr;
    struct view src, dst;
    if (!open_view(from, &src) || !open_view(to, &dst) || src.yuv != dst.yuv) return kVTPixelRotationNotSupportedErr;
#define TURN(name) cv_attachment(&s->properties, d_kVTPixelRotationPropertyKey_##name, NULL, false)
    const void *angle = TURN(Rotation), *across = TURN(FlipHorizontalOrientation), *down = TURN(FlipVerticalOrientation);
    bool clockwise = angle && d_CFEqual(angle, d_kVTRotation_CW90), counter = angle && d_CFEqual(angle, d_kVTRotation_CCW90);
    bool half = angle && d_CFEqual(angle, d_kVTRotation_180), sideways = clockwise || counter;
    bool mirror_x = across && d_CFEqual(across, d_kCFBooleanTrue), mirror_y = down && d_CFEqual(down, d_kCFBooleanTrue);
    size_t width = to->width, height = to->height;
    if (width != (sideways ? from->height : from->width) || height != (sideways ? from->width : from->height))
        return kVTPixelRotationNotSupportedErr;
    size_t group = dst.layout == YUV_PLANES ? (size_t)1 << dst.f->plane[1].yshift : 1;
    pixel *rows = malloc(width * group * sizeof *rows);
    if (!rows) return kVTAllocationFailedErr;
    for (size_t y = 0; y < height; y += group) {
        size_t count = height - y < group ? height - y : group;
        for (size_t j = 0; j < count; j++)
            for (size_t x = 0; x < width; x++) {
                size_t tx = mirror_x ? width - 1 - x : x, ty = mirror_y ? height - 1 - (y + j) : y + j; /* in the turned picture */
                size_t sx = clockwise ? ty : counter ? from->width - 1 - ty : half ? from->width - 1 - tx : tx;
                size_t sy = clockwise ? from->height - 1 - tx : counter ? tx : half ? from->height - 1 - ty : ty;
                rows[j * width + x] = read_pixel(&src, sx, sy);
            }
        write_rows(&dst, y, count, rows);
    }
    free(rows);
    cv_propagate(&from->attachments, &to->attachments);
    return 0;
}
DX_FN(VTPixelRotationSessionRotateImage);

/* ---- a picture for drawing ----------------------------------------------------------- */

static int32_t d_VTCreateCGImageFromCVPixelBuffer(struct cv_pixel_buffer *image, const struct cf_dict *options,
                                                  void **out) {
    if (!out) return kVTParameterErr;
    *out = NULL;
    struct view src, dst;
    if (!cv_pixel_buffer(image)) return kVTParameterErr;
    if (!open_view(image, &src)) return kVTPixelTransferNotSupportedErr;
    struct cv_pixel_buffer *copy;
    if (d_CVPixelBufferCreate(NULL, image->width, image->height, 'BGRA', NULL, &copy)) return kVTAllocationFailedErr;
    open_view(copy, &dst);
    cv_rect whole = {0, 0, (double)image->width, (double)image->height};
    struct weights w = matrix_of(image, NULL);
    int32_t status = transfer(&src, &dst, whole, whole, w, w, false);
    if (!status) {
        struct cf_dict *shown = cv_copy_attachments(&image->attachments, ATTACH_PROPAGATE);
        void *(*space_of)(const struct cf_dict *) = dx_registry_lookup("_CVImageBufferCreateColorSpaceFromAttachments");
        void *(*device)(void) = (void *(*)(void))dx_registry_lookup("_CGColorSpaceCreateDeviceRGB");
        void *(*provider_of)(const void *) = dx_registry_lookup("_CGDataProviderCreateWithCFData");
        void *(*image_of)(size_t, size_t, size_t, size_t, size_t, void *, uint32_t, void *, const double *, bool, int32_t) =
            dx_registry_lookup("_CGImageCreate");
        void *space = shown ? space_of(shown) : NULL;
        if (!space) space = device();
        const struct cv_plane *p = &copy->plane[0];
        struct cf_data *bytes = d_CFDataCreate(NULL, p->base, (CFIndex)(p->row_bytes * p->height));
        void *provider = bytes ? provider_of(bytes) : NULL;
        /* 32 bits, little-endian, alpha first but not premultiplied. */
        if (provider) *out = image_of(image->width, image->height, 8, 32, p->row_bytes, space, 4 | 2 << 12, provider, NULL, true, 0);
        if (provider) d_CFRelease(provider);
        if (bytes) d_CFRelease(bytes);
        if (space) d_CFRelease(space);
        if (shown) d_CFRelease(shown);
        if (!*out) status = kVTAllocationFailedErr;
    }
    d_CFRelease(copy);
    return status;
}
DX_FN(VTCreateCGImageFromCVPixelBuffer);
