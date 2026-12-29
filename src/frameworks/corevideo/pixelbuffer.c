/* CoreVideo pixel buffers: images in memory, packed or in planes, with the
 * attachments that say how to show them, and pools that reuse their memory.
 *
 * The memory is ordinary, or an IOSurface's when the attributes ask for one
 * (iosurface.c). */
#include "cv.h"

#define PIXEL_TAGS(X) \
    X(kCVPixelBufferPixelFormatTypeKey, "PixelFormatType") \
    X(kCVPixelBufferMemoryAllocatorKey, "MemoryAllocator") \
    X(kCVPixelBufferWidthKey, "Width") \
    X(kCVPixelBufferHeightKey, "Height") \
    X(kCVPixelBufferExtendedPixelsLeftKey, "ExtendedPixelsLeft") \
    X(kCVPixelBufferExtendedPixelsTopKey, "ExtendedPixelsTop") \
    X(kCVPixelBufferExtendedPixelsRightKey, "ExtendedPixelsRight") \
    X(kCVPixelBufferExtendedPixelsBottomKey, "ExtendedPixelsBottom") \
    X(kCVPixelBufferBytesPerRowAlignmentKey, "BytesPerRowAlignment") \
    X(kCVPixelBufferPlaneAlignmentKey, "PlaneAlignment") \
    X(kCVPixelBufferCGBitmapContextCompatibilityKey, "CGBitmapContextCompatibility") \
    X(kCVPixelBufferCGImageCompatibilityKey, "CGImageCompatibility") \
    X(kCVPixelBufferOpenGLCompatibilityKey, "OpenGLCompatibility") \
    X(kCVPixelFormatOpenGLCompatibility, "OpenGLCompatibility") \
    X(kCVPixelBufferIOSurfaceOpenGLTextureCompatibilityKey, "IOSurfaceOpenGLTextureCompatibility") \
    X(kCVPixelBufferIOSurfacePropertiesKey, "IOSurfaceProperties") \
    X(kCVPixelBufferMetalCompatibilityKey, "MetalCompatibility") \
    X(kCVPixelBufferPoolMinimumBufferCountKey, "MinimumBufferCount") \
    X(kCVPixelBufferPoolMaximumBufferAgeKey, "MaximumBufferAge") \
    X(kCVPixelBufferPoolAllocationThresholdKey, "AllocationThreshold") \
    X(kCVPixelBufferPoolFreeBufferNotification, "PoolFreeBuffer") \
    X(kCVBufferPropagatedAttachmentsKey, "PropagatedAttachments") \
    X(kCVBufferNonPropagatedAttachmentsKey, "NonPropagatedAttachments") \
    X(kCVBufferMovieTimeKey, "CVBufferMovieTime") \
    X(kCVBufferTimeValueKey, "TimeValue") \
    X(kCVBufferTimeScaleKey, "TimeScale") \
    X(kCVPixelFormatComponentRange, "ComponentRange") \
    X(kCVPixelFormatComponentRange_VideoRange, "VideoRange") \
    X(kCVPixelFormatComponentRange_FullRange, "FullRange") \
    X(kCVPixelFormatComponentRange_WideRange, "WideRange") \
    X(kCVImageBufferCleanApertureKey, "CVCleanAperture") \
    X(kCVImageBufferCleanApertureWidthKey, "Width") \
    X(kCVImageBufferCleanApertureHeightKey, "Height") \
    X(kCVImageBufferCleanApertureHorizontalOffsetKey, "HorizontalOffset") \
    X(kCVImageBufferCleanApertureVerticalOffsetKey, "VerticalOffset") \
    X(kCVImageBufferPreferredCleanApertureKey, "CVPreferredCleanAperture") \
    X(kCVImageBufferFieldCountKey, "CVFieldCount") \
    X(kCVImageBufferFieldDetailKey, "CVFieldDetail") \
    X(kCVImageBufferFieldDetailTemporalTopFirst, "TemporalTopFirst") \
    X(kCVImageBufferFieldDetailTemporalBottomFirst, "TemporalBottomFirst") \
    X(kCVImageBufferFieldDetailSpatialFirstLineEarly, "SpatialFirstLineEarly") \
    X(kCVImageBufferFieldDetailSpatialFirstLineLate, "SpatialFirstLineLate") \
    X(kCVImageBufferPixelAspectRatioKey, "CVPixelAspectRatio") \
    X(kCVImageBufferPixelAspectRatioHorizontalSpacingKey, "HorizontalSpacing") \
    X(kCVImageBufferPixelAspectRatioVerticalSpacingKey, "VerticalSpacing") \
    X(kCVImageBufferDisplayDimensionsKey, "CVDisplayDimensions") \
    X(kCVImageBufferDisplayWidthKey, "Width") \
    X(kCVImageBufferDisplayHeightKey, "Height") \
    X(kCVImageBufferChromaSubsamplingKey, "CVImageBufferChromaSubsampling") \
    X(kCVImageBufferChromaSubsampling_420, "4:2:0") \
    X(kCVImageBufferChromaSubsampling_422, "4:2:2") \
    X(kCVImageBufferChromaSubsampling_411, "4:1:1") \
    X(kCVImageBufferChromaLocationTopFieldKey, "CVImageBufferChromaLocationTopField") \
    X(kCVImageBufferChromaLocationBottomFieldKey, "CVImageBufferChromaLocationBottomField") \
    X(kCVImageBufferChromaLocation_Left, "Left") \
    X(kCVImageBufferChromaLocation_Center, "Center") \
    X(kCVImageBufferChromaLocation_TopLeft, "TopLeft") \
    X(kCVImageBufferChromaLocation_Top, "Top") \
    X(kCVImageBufferChromaLocation_BottomLeft, "BottomLeft") \
    X(kCVImageBufferChromaLocation_Bottom, "Bottom") \
    X(kCVImageBufferChromaLocation_DV420, "DV 4:2:0") \
    X(kCVImageBufferMasteringDisplayColorVolumeKey, "MasteringDisplayColorVolume") \
    X(kCVImageBufferContentLightLevelInfoKey, "ContentLightLevelInfo") \
    X(kCVImageBufferAmbientViewingEnvironmentKey, "AmbientViewingEnvironment") \
    X(kCVImageBufferAlphaChannelIsOpaque, "AlphaChannelIsOpaque")

#define DECLARE(tag, value) const void *d_##tag; DX_EXPORT("_" #tag, &d_##tag);
PIXEL_TAGS(DECLARE)
#undef DECLARE
__attribute__((constructor)) static void pixel_tags(void) {
#define INITIALIZE(tag, value) d_##tag = d___CFStringMakeConstantString(value);
    PIXEL_TAGS(INITIALIZE)
#undef INITIALIZE
}

struct cf_dict *cv_mutable_dict(void) {
    struct cf_dict *(*make)(const void *, CFIndex, const void *, const void *) =
        dx_registry_lookup("_CFDictionaryCreateMutable");
    return make(NULL, 0, &d_kCFTypeDictionaryKeyCallBacks, &d_kCFTypeDictionaryValueCallBacks);
}
void cv_put(struct cf_dict *dict, const void *key, const void *value) {
    void (*set)(struct cf_dict *, const void *, const void *) = dx_registry_lookup("_CFDictionarySetValue");
    if (value) set(dict, key, value);
}
double cv_number(const void *number, double otherwise) {
    double value; /* 13: kCFNumberDoubleType */
    return number && d_CFGetTypeID(number) == CF_NUMBER && d_CFNumberGetValue(number, 13, &value) ? value : otherwise;
}
static double attribute(const struct cf_dict *dict, const void *key, double otherwise) {
    return dict ? cv_number(d_CFDictionaryGetValue(dict, key), otherwise) : otherwise;
}

/* ---- attachments ----------------------------------------------------------- */

void cv_attachments_init(struct cv_attachments *a) { pthread_mutex_init(&a->lock, NULL); }
void cv_attachments_destroy(struct cv_attachments *a) {
    for (int i = 0; i < 2; i++) if (a->of[i]) d_CFRelease(a->of[i]);
    pthread_mutex_destroy(&a->lock);
}
const void *cv_attachment(struct cv_attachments *a, const void *key, uint32_t *mode, bool retain) {
    const void *value = NULL;
    pthread_mutex_lock(&a->lock);
    for (uint32_t i = 0; key && i < 2 && !value; i++) {
        value = a->of[i] ? d_CFDictionaryGetValue(a->of[i], key) : NULL;
        if (value && mode) *mode = i;
    }
    if (value && retain) d_CFRetain(value);
    pthread_mutex_unlock(&a->lock);
    return value;
}
/* The dictionaries are replaced, not changed: callers may hold one that
 * CVBufferGetAttachments returned. */
static void edit(struct cv_attachments *a, uint32_t mode, const void *key, const void *value) {
    void (*removex)(struct cf_dict *, const void *) = dx_registry_lookup("_CFDictionaryRemoveValue");
    struct cf_dict *(*copy)(const void *, CFIndex, const struct cf_dict *) =
        dx_registry_lookup("_CFDictionaryCreateMutableCopy");
    struct cf_dict *old = a->of[mode];
    if (!value && (!old || !d_CFDictionaryGetValue(old, key))) return;
    struct cf_dict *fresh = old ? copy(NULL, 0, old) : cv_mutable_dict();
    if (value) cv_put(fresh, key, value);
    else removex(fresh, key);
    a->of[mode] = fresh;
    if (old) d_CFRelease(old);
}
void cv_attach(struct cv_attachments *a, const void *key, const void *value, uint32_t mode) {
    if (!key || !value) return;
    mode = mode == ATTACH_PROPAGATE;
    pthread_mutex_lock(&a->lock);
    edit(a, !mode, key, NULL);
    edit(a, mode, key, value);
    pthread_mutex_unlock(&a->lock);
}
void cv_detach(struct cv_attachments *a, const void *key) {
    if (!key) return;
    pthread_mutex_lock(&a->lock);
    edit(a, 0, key, NULL);
    edit(a, 1, key, NULL);
    pthread_mutex_unlock(&a->lock);
}
void cv_detach_all(struct cv_attachments *a) {
    pthread_mutex_lock(&a->lock);
    for (int i = 0; i < 2; i++) {
        if (a->of[i]) d_CFRelease(a->of[i]);
        a->of[i] = NULL;
    }
    pthread_mutex_unlock(&a->lock);
}
void cv_attach_all(struct cv_attachments *a, const struct cf_dict *dict, uint32_t mode) {
    CFIndex (*count)(const struct cf_dict *) = dx_registry_lookup("_CFDictionaryGetCount");
    void (*get)(const struct cf_dict *, const void **, const void **) =
        dx_registry_lookup("_CFDictionaryGetKeysAndValues");
    CFIndex n = dict ? count(dict) : 0;
    if (!n) return;
    const void **pairs = malloc((size_t)n * 2 * sizeof *pairs);
    if (!pairs) return;
    get(dict, pairs, pairs + n);
    for (CFIndex i = 0; i < n; i++) cv_attach(a, pairs[i], pairs[n + i], mode);
    free(pairs);
}
struct cf_dict *cv_copy_attachments(struct cv_attachments *a, uint32_t mode) {
    pthread_mutex_lock(&a->lock);
    struct cf_dict *dict = a->of[mode == ATTACH_PROPAGATE];
    if (dict) d_CFRetain(dict);
    pthread_mutex_unlock(&a->lock);
    return dict;
}
void cv_propagate(struct cv_attachments *from, struct cv_attachments *to) {
    struct cf_dict *dict = cv_copy_attachments(from, ATTACH_PROPAGATE);
    if (!dict) return;
    cv_attach_all(to, dict, ATTACH_PROPAGATE);
    d_CFRelease(dict);
}

struct cv_buffer { struct cf_object base; struct cv_attachments attachments; };

static void d_CVBufferSetAttachment(struct cv_buffer *b, const void *key, const void *value, uint32_t mode) {
    if (b) cv_attach(&b->attachments, key, value, mode);
}
DX_FN(CVBufferSetAttachment);
static void d_CVBufferSetAttachments(struct cv_buffer *b, const struct cf_dict *dict, uint32_t mode) {
    if (b) cv_attach_all(&b->attachments, dict, mode);
}
DX_FN(CVBufferSetAttachments);
static const void *d_CVBufferGetAttachment(struct cv_buffer *b, const void *key, uint32_t *mode) {
    return b ? cv_attachment(&b->attachments, key, mode, false) : NULL;
}
DX_FN(CVBufferGetAttachment);
static const void *d_CVBufferCopyAttachment(struct cv_buffer *b, const void *key, uint32_t *mode) {
    return b ? cv_attachment(&b->attachments, key, mode, true) : NULL;
}
DX_FN(CVBufferCopyAttachment);
static Boolean d_CVBufferHasAttachment(struct cv_buffer *b, const void *key) {
    return d_CVBufferGetAttachment(b, key, NULL) != NULL;
}
DX_FN(CVBufferHasAttachment);
static struct cf_dict *d_CVBufferCopyAttachments(struct cv_buffer *b, uint32_t mode) {
    return b ? cv_copy_attachments(&b->attachments, mode) : NULL;
}
DX_FN(CVBufferCopyAttachments);
static struct cf_dict *d_CVBufferGetAttachments(struct cv_buffer *b, uint32_t mode) {
    return b ? b->attachments.of[mode == ATTACH_PROPAGATE] : NULL;
}
DX_FN(CVBufferGetAttachments);
static void d_CVBufferRemoveAttachment(struct cv_buffer *b, const void *key) {
    if (b) cv_detach(&b->attachments, key);
}
DX_FN(CVBufferRemoveAttachment);
static void d_CVBufferRemoveAllAttachments(struct cv_buffer *b) { if (b) cv_detach_all(&b->attachments); }
DX_FN(CVBufferRemoveAllAttachments);
static void d_CVBufferPropagateAttachments(struct cv_buffer *from, struct cv_buffer *to) {
    if (from && to) cv_propagate(&from->attachments, &to->attachments);
}
DX_FN(CVBufferPropagateAttachments);

/* Unlike CFRetain and CFRelease, these accept NULL. */
static const void *cv_retain(const void *object) { return object ? d_CFRetain(object) : NULL; }
static void cv_release(const void *object) { if (object) d_CFRelease(object); }
DX_EXPORT("_CVBufferRetain", cv_retain);
DX_EXPORT("_CVBufferRelease", cv_release);
DX_EXPORT("_CVPixelBufferRetain", cv_retain);
DX_EXPORT("_CVPixelBufferRelease", cv_release);
DX_EXPORT("_CVPixelBufferPoolRetain", cv_retain);
DX_EXPORT("_CVPixelBufferPoolRelease", cv_release);

/* ---- pixel formats ----------------------------------------------------------- */

#define PACKED(size) 0, {{0, 0, 1, size}}, 0
#define THREE(xs, ys, n) 3, {{0, 0, 1, n}, {xs, ys, 1, n}, {xs, ys, 1, n}}, 0
#define TWO(xs, ys, n) 2, {{0, 0, 1, n}, {xs, ys, 1, 2 * (n)}}, 0
static const struct cv_format formats[] = {
    {32, PACKED(4)}, {'BGRA', PACKED(4)}, {'ABGR', PACKED(4)}, {'RGBA', PACKED(4)},
    {24, PACKED(3)}, {'24BG', PACKED(3)}, {16, PACKED(2)}, {'L555', PACKED(2)}, {'L565', PACKED(2)}, {'B565', PACKED(2)},
    {'b64a', PACKED(8)}, {'l64r', PACKED(8)}, {'b48r', PACKED(6)}, {'b16g', PACKED(2)}, {'b32a', PACKED(4)},
    {'R10k', PACKED(4)}, {'l10r', PACKED(4)}, {'w30r', PACKED(4)},
    {'L008', PACKED(1)}, {'2C08', PACKED(2)}, {'L010', PACKED(2)}, {'L016', PACKED(2)}, {'2C16', PACKED(4)},
    {'L00h', PACKED(2)}, {'L00f', PACKED(4)}, {'2C0h', PACKED(4)}, {'2C0f', PACKED(8)},
    {'RGhA', PACKED(8)}, {'RGfA', PACKED(16)}, {'hdep', PACKED(2)}, {'fdep', PACKED(4)}, {'hdis', PACKED(2)}, {'fdis', PACKED(4)},
    {'v408', PACKED(4)}, {'r408', PACKED(4)}, {'y408', PACKED(4)}, {'y416', PACKED(8)}, {'v308', PACKED(3)},
    {'2vuy', 0, {{0, 0, 2, 4}}, 0}, {'yuvs', 0, {{0, 0, 2, 4}}, 0}, {'yuvf', 0, {{0, 0, 2, 4}}, 0},
    {'v216', 0, {{0, 0, 2, 8}}, 0}, {'v210', 0, {{0, 0, 48, 128}}, 128},
    {'y420', THREE(1, 1, 1)}, {'f420', THREE(1, 1, 1)},
    {'420v', TWO(1, 1, 1)}, {'420f', TWO(1, 1, 1)}, {'422v', TWO(1, 0, 1)}, {'422f', TWO(1, 0, 1)},
    {'444v', TWO(0, 0, 1)}, {'444f', TWO(0, 0, 1)},
    {'x420', TWO(1, 1, 2)}, {'xf20', TWO(1, 1, 2)}, {'x422', TWO(1, 0, 2)}, {'xf22', TWO(1, 0, 2)},
    {'x444', TWO(0, 0, 2)}, {'xf44', TWO(0, 0, 2)}, {'sv22', TWO(1, 0, 2)}, {'sv44', TWO(0, 0, 2)},
};
const struct cv_format *cv_format(uint32_t code) {
    for (size_t i = 0; i < sizeof formats / sizeof *formats; i++) if (formats[i].code == code) return &formats[i];
    return NULL;
}

const struct cv_format *cv_format_at(size_t i) { return i < sizeof formats / sizeof *formats ? &formats[i] : NULL; }

/* ---- pixel buffers ------------------------------------------------------------- */

/* A pool keeps the memory of released buffers for the next ones. */
struct cv_pool {
    struct cf_object base;
    pthread_mutex_t lock;
    size_t width, height, spare_size;
    uint32_t code;
    int outstanding;
    struct cf_dict *pool_attributes, *attributes;
    struct spare { struct spare *next; } *spares;
};

static void buffer_destroy(void *object) {
    struct cv_pixel_buffer *b = object;
    cv_attachments_destroy(&b->attachments);
    if (b->release) {
        if (b->planes) {
            const void *planes[CV_MAX_PLANES];
            for (uint32_t i = 0; i < b->planes; i++) planes[i] = b->plane[i].base;
            ((void (*)(void *, const void *, size_t, size_t, const void **))b->release)(
                b->release_context, b->release_address, b->data_size, b->planes, planes);
        } else ((void (*)(void *, const void *))b->release)(b->release_context, b->release_address);
    }
    struct cv_pool *pool = b->pool;
    if (pool) {
        pthread_mutex_lock(&pool->lock);
        pool->outstanding--;
        if (b->memory && b->memory_size == pool->spare_size) {
            struct spare *spare = b->memory;
            spare->next = pool->spares;
            pool->spares = spare;
            b->memory = NULL;
        }
        pthread_mutex_unlock(&pool->lock);
        d_CFRelease(pool);
    }
    free(b->memory);
    if (b->surface) d_CFRelease(b->surface);
    if (b->attributes) d_CFRelease(b->attributes);
}
static const struct cf_ops buffer_ops = {.destroy = buffer_destroy};
CF_TYPE_ID(CVPixelBuffer, CF_CV_PIXEL_BUFFER);

static size_t round_up(size_t n, size_t to) { return (n + to - 1) / to * to; }
static uint32_t big(size_t n) { return __builtin_bswap32((uint32_t)n); }

static int32_t create(const void *allocator, size_t width, size_t height, uint32_t code,
                      const struct cf_dict *attributes, struct cv_pool *pool, struct cv_pixel_buffer **out) {
    if (!out) return kCVReturnInvalidArgument;
    *out = NULL;
    if (attributes && d_CFGetTypeID(attributes) != CF_DICTIONARY) return kCVReturnInvalidPixelBufferAttributes;
    const struct cv_format *f = cv_format(code);
    if (!f) return kCVReturnInvalidPixelFormat;
    if (!width || !height || width > 1 << 20 || height > 1 << 20) return kCVReturnInvalidSize;

    size_t extended[4] = {
        (size_t)attribute(attributes, d_kCVPixelBufferExtendedPixelsLeftKey, 0),
        (size_t)attribute(attributes, d_kCVPixelBufferExtendedPixelsRightKey, 0),
        (size_t)attribute(attributes, d_kCVPixelBufferExtendedPixelsTopKey, 0),
        (size_t)attribute(attributes, d_kCVPixelBufferExtendedPixelsBottomKey, 0),
    };
    size_t align = (size_t)attribute(attributes, d_kCVPixelBufferBytesPerRowAlignmentKey, 64);
    if (align < 16 || align & (align - 1)) align = 64;
    if (f->align > align) align = f->align;

    /* The memory starts with the planes' places, for planar formats. */
    size_t planes = f->planes ? f->planes : 1, offsets[CV_MAX_PLANES], inset[CV_MAX_PLANES];
    struct cv_plane plane[CV_MAX_PLANES];
    size_t size = f->planes ? 64 : 0;
    for (size_t i = 0; i < planes; i++) {
        const struct cv_plane_format *p = &f->plane[i];
        size_t w = width + extended[0] + extended[1], h = height + extended[2] + extended[3];
        size_t across = (w + (1u << p->xshift) - 1) >> p->xshift, down = (h + (1u << p->yshift) - 1) >> p->yshift;
        plane[i].width = (width + (1u << p->xshift) - 1) >> p->xshift;
        plane[i].height = (height + (1u << p->yshift) - 1) >> p->yshift;
        plane[i].row_bytes = round_up((across + p->group - 1) / p->group * p->bytes, align);
        inset[i] = (extended[2] >> p->yshift) * plane[i].row_bytes +
                   (extended[0] >> p->xshift) / p->group * p->bytes;
        offsets[i] = size;
        size += round_up(down * plane[i].row_bytes, 64);
    }

    void *memory = NULL;
    uint8_t *shared = NULL; /* a surface may be in use elsewhere after the buffer is gone, so pools do not reuse them */
    const void *surface = attributes && d_CFDictionaryGetValue(attributes, d_kCVPixelBufferIOSurfacePropertiesKey)
                              ? cv_surface_create(f, width, height, plane, offsets, size, &shared) : NULL;
    if (pool && !surface) {
        pthread_mutex_lock(&pool->lock);
        if (pool->spare_size == size && pool->spares) {
            memory = pool->spares;
            pool->spares = pool->spares->next;
        }
        pool->spare_size = size;
        pthread_mutex_unlock(&pool->lock);
    }
    if (!surface && !memory && posix_memalign(&memory, 64, size)) return kCVReturnAllocationFailed;
    struct cv_pixel_buffer *b = cf_alloc(allocator, sizeof *b, CF_CV_PIXEL_BUFFER, &buffer_ops);
    if (!b) {
        free(memory);
        if (surface) d_CFRelease(surface);
        return kCVReturnAllocationFailed;
    }
    cv_attachments_init(&b->attachments);
    b->width = width;
    b->height = height;
    b->code = code;
    b->planes = f->planes;
    b->memory = memory;
    b->surface = surface;
    if (surface) memory = shared;
    b->memory_size = b->data_size = size;
    memcpy(b->extended, extended, sizeof extended);
    memset(memory, 0, f->planes ? 64 : 0);
    for (size_t i = 0; i < planes; i++) {
        plane[i].base = (uint8_t *)memory + offsets[i] + inset[i];
        b->plane[i] = plane[i];
        /* CVPlanarPixelBufferInfo: big-endian offset and row bytes of each plane. */
        if (f->planes) {
            ((uint32_t *)memory)[2 * i] = big(offsets[i] + inset[i]);
            ((uint32_t *)memory)[2 * i + 1] = big(plane[i].row_bytes);
        }
    }
    b->base_address = f->planes ? memory : plane[0].base;
    b->attributes = attributes ? d_CFDictionaryCreateCopy(NULL, attributes) : NULL;
    if (pool) {
        b->pool = (void *)d_CFRetain(pool);
        __atomic_add_fetch(&pool->outstanding, 1, __ATOMIC_RELAXED);
    }
    *out = b;
    return kCVReturnSuccess;
}

int32_t d_CVPixelBufferCreate(const void *allocator, size_t width, size_t height, uint32_t code,
                              const struct cf_dict *attributes, struct cv_pixel_buffer **out) {
    return create(allocator, width, height, code, attributes, NULL, out);
}
DX_FN(CVPixelBufferCreate);

int32_t cv_wrap(const void *allocator, size_t width, size_t height, uint32_t code,
                const struct cf_dict *attributes, struct cv_pixel_buffer **out) {
    if (!out) return kCVReturnInvalidArgument;
    *out = NULL;
    if (!width || !height) return kCVReturnInvalidSize;
    struct cv_pixel_buffer *b = cf_alloc(allocator, sizeof *b, CF_CV_PIXEL_BUFFER, &buffer_ops);
    if (!b) return kCVReturnAllocationFailed;
    cv_attachments_init(&b->attachments);
    b->width = width;
    b->height = height;
    b->code = code;
    b->attributes = attributes ? d_CFDictionaryCreateCopy(NULL, attributes) : NULL;
    *out = b;
    return kCVReturnSuccess;
}

static int32_t d_CVPixelBufferCreateWithBytes(const void *allocator, size_t width, size_t height, uint32_t code,
                                              void *bytes, size_t row_bytes, void (*release)(void), void *context,
                                              const struct cf_dict *attributes, struct cv_pixel_buffer **out) {
    if (!bytes) return kCVReturnInvalidArgument;
    if (!cv_format(code)) return kCVReturnInvalidPixelFormat;
    int32_t status = cv_wrap(allocator, width, height, code, attributes, out);
    if (status) return status;
    struct cv_pixel_buffer *b = *out;
    b->plane[0] = (struct cv_plane){bytes, width, height, row_bytes};
    b->base_address = bytes;
    b->data_size = row_bytes * height;
    b->release = release;
    b->release_context = context;
    b->release_address = bytes;
    return status;
}
DX_FN(CVPixelBufferCreateWithBytes);

static int32_t d_CVPixelBufferCreateWithPlanarBytes(
    const void *allocator, size_t width, size_t height, uint32_t code, void *data, size_t data_size,
    size_t planes, void *bases[], size_t widths[], size_t heights[], size_t rows[], void (*release)(void),
    void *context, const struct cf_dict *attributes, struct cv_pixel_buffer **out) {
    if (!planes || planes > CV_MAX_PLANES || !bases || !widths || !heights || !rows) return kCVReturnInvalidArgument;
    if (!cv_format(code)) return kCVReturnInvalidPixelFormat;
    int32_t status = cv_wrap(allocator, width, height, code, attributes, out);
    if (status) return status;
    struct cv_pixel_buffer *b = *out;
    b->planes = (uint32_t)planes;
    for (size_t i = 0; i < planes; i++) b->plane[i] = (struct cv_plane){bases[i], widths[i], heights[i], rows[i]};
    b->base_address = data;
    b->data_size = data_size;
    b->release = release;
    b->release_context = context;
    b->release_address = data;
    return status;
}
DX_FN(CVPixelBufferCreateWithPlanarBytes);

static int32_t d_CVPixelBufferLockBaseAddress(struct cv_pixel_buffer *b, uint64_t flags) {
    if (!b) return kCVReturnInvalidArgument;
    atomic_fetch_add(&b->locks, 1);
    if (b->surface) cv_surface_lock(b, true, flags);
    return kCVReturnSuccess;
}
DX_FN(CVPixelBufferLockBaseAddress);
static int32_t d_CVPixelBufferUnlockBaseAddress(struct cv_pixel_buffer *b, uint64_t flags) {
    if (!b) return kCVReturnInvalidArgument;
    if (atomic_fetch_sub(&b->locks, 1) > 0) {
        if (b->surface) cv_surface_lock(b, false, flags);
        return kCVReturnSuccess;
    }
    atomic_fetch_add(&b->locks, 1);
    return kCVReturnError; /* it was not locked */
}
DX_FN(CVPixelBufferUnlockBaseAddress);

#define GET(type, name, value) \
    static type d_CVPixelBuffer##name(struct cv_pixel_buffer *b) { return b ? (value) : 0; } \
    DX_FN(CVPixelBuffer##name)
GET(size_t, GetWidth, b->width);
GET(size_t, GetHeight, b->height);
GET(uint32_t, GetPixelFormatType, b->code);
GET(void *, GetBaseAddress, b->base_address);
GET(size_t, GetBytesPerRow, b->plane[0].row_bytes);
GET(size_t, GetDataSize, b->data_size);
GET(Boolean, IsPlanar, b->planes != 0);
GET(size_t, GetPlaneCount, b->planes);
GET(const void *, GetIOSurface, b->surface);
static struct cf_dict *d_CVPixelBufferCopyCreationAttributes(struct cv_pixel_buffer *b) {
    if (!b) return NULL;
    struct cf_dict *d = cv_mutable_dict();
    struct cv_attachments given = {.lock = PTHREAD_MUTEX_INITIALIZER, .of = {d}};
    cv_attach_all(&given, b->attributes, ATTACH_LOCAL);
    d = given.of[0];
    int64_t numbers[] = {(int64_t)b->width, (int64_t)b->height, b->code};
    const void *keys[] = {d_kCVPixelBufferWidthKey, d_kCVPixelBufferHeightKey, d_kCVPixelBufferPixelFormatTypeKey};
    for (int i = 0; i < 3; i++) {
        const void *n = d_CFNumberCreate(NULL, 4, &numbers[i]); /* kCFNumberSInt64Type */
        cv_put(d, keys[i], n);
        d_CFRelease(n);
    }
    return d;
}
DX_FN(CVPixelBufferCopyCreationAttributes);

#define PLANE(type, name, field) \
    static type d_CVPixelBuffer##name(struct cv_pixel_buffer *b, size_t i) { \
        return b && i < b->planes ? b->plane[i].field : 0; \
    } \
    DX_FN(CVPixelBuffer##name)
PLANE(void *, GetBaseAddressOfPlane, base);
PLANE(size_t, GetWidthOfPlane, width);
PLANE(size_t, GetHeightOfPlane, height);
PLANE(size_t, GetBytesPerRowOfPlane, row_bytes);

static void d_CVPixelBufferGetExtendedPixels(struct cv_pixel_buffer *b, size_t *left, size_t *right,
                                             size_t *top, size_t *bottom) {
    size_t *out[] = {left, right, top, bottom};
    for (int i = 0; i < 4; i++) if (out[i]) *out[i] = b ? b->extended[i] : 0;
}
DX_FN(CVPixelBufferGetExtendedPixels);

/* Repeat the picture's edge into the extra pixels around it. */
static int32_t d_CVPixelBufferFillExtendedPixels(struct cv_pixel_buffer *b) {
    const struct cv_format *f = b ? cv_format(b->code) : NULL;
    if (!f) return kCVReturnInvalidArgument;
    for (size_t i = 0; i < (f->planes ? f->planes : 1u); i++) {
        const struct cv_plane_format *p = &f->plane[i];
        if (p->group != 1 && (b->extended[0] || b->extended[1])) return kCVReturnUnsupported;
        size_t left = b->extended[0] >> p->xshift, right = b->extended[1] >> p->xshift;
        size_t top = b->extended[2] >> p->yshift, bottom = b->extended[3] >> p->yshift, n = p->bytes;
        struct cv_plane *q = &b->plane[i];
        for (size_t y = 0; y < q->height; y++) {
            uint8_t *row = q->base + y * q->row_bytes, *end = row + q->width * n;
            for (size_t x = 0; x < left; x++) memcpy(row - (x + 1) * n, row, n);
            for (size_t x = 0; x < right; x++) memcpy(end + x * n, end - n, n);
        }
        uint8_t *first = q->base - left * n, *last = first + (q->height - 1) * q->row_bytes;
        size_t across = p->group == 1 ? (left + q->width + right) * n : q->row_bytes;
        for (size_t y = 0; y < top; y++) memcpy(first - (y + 1) * q->row_bytes, first, across);
        for (size_t y = 0; y < bottom; y++) memcpy(last + (y + 1) * q->row_bytes, last, across);
    }
    return kCVReturnSuccess;
}
DX_FN(CVPixelBufferFillExtendedPixels);

/* ---- how to show an image buffer --------------------------------------------------- */

cv_rect cv_clean_rect(struct cv_pixel_buffer *b) {
    cv_rect r = {0, 0, (double)b->width, (double)b->height};
    const struct cf_dict *a = cv_attachment(&b->attachments, d_kCVImageBufferCleanApertureKey, NULL, false);
    if (!a || d_CFGetTypeID(a) != CF_DICTIONARY) return r;
    double w = attribute(a, d_kCVImageBufferCleanApertureWidthKey, r.width);
    double h = attribute(a, d_kCVImageBufferCleanApertureHeightKey, r.height);
    /* Offsets are from the middle of the picture to the middle of the aperture, y down. */
    r.x = (r.width - w) / 2 + attribute(a, d_kCVImageBufferCleanApertureHorizontalOffsetKey, 0);
    r.y = (r.height - h) / 2 + attribute(a, d_kCVImageBufferCleanApertureVerticalOffsetKey, 0);
    r.width = w;
    r.height = h;
    return r;
}
static cv_rect d_CVImageBufferGetCleanRect(struct cv_pixel_buffer *b) {
    return b ? cv_clean_rect(b) : (cv_rect){0};
}
DX_FN(CVImageBufferGetCleanRect);
typedef struct { double width, height; } cv_size;
static cv_size d_CVImageBufferGetEncodedSize(struct cv_pixel_buffer *b) {
    return b ? (cv_size){(double)b->width, (double)b->height} : (cv_size){0};
}
DX_FN(CVImageBufferGetEncodedSize);
static cv_size d_CVImageBufferGetDisplaySize(struct cv_pixel_buffer *b) {
    if (!b) return (cv_size){0};
    const struct cf_dict *a = cv_attachment(&b->attachments, d_kCVImageBufferDisplayDimensionsKey, NULL, false);
    cv_rect r = cv_clean_rect(b);
    if (a && d_CFGetTypeID(a) == CF_DICTIONARY)
        return (cv_size){attribute(a, d_kCVImageBufferDisplayWidthKey, r.width),
                         attribute(a, d_kCVImageBufferDisplayHeightKey, r.height)};
    a = cv_attachment(&b->attachments, d_kCVImageBufferPixelAspectRatioKey, NULL, false);
    if (a && d_CFGetTypeID(a) == CF_DICTIONARY) {
        double across = attribute(a, d_kCVImageBufferPixelAspectRatioHorizontalSpacingKey, 1);
        double down = attribute(a, d_kCVImageBufferPixelAspectRatioVerticalSpacingKey, 1);
        if (across > 0 && down > 0) r.width = r.width * across / down;
    }
    return (cv_size){r.width, r.height};
}
DX_FN(CVImageBufferGetDisplaySize);
static Boolean d_CVImageBufferIsFlipped(struct cv_pixel_buffer *b) { return b != NULL; } /* the top row is first */
DX_FN(CVImageBufferIsFlipped);

/* ---- pools ----------------------------------------------------------------------------- */

static void drop_spares(struct cv_pool *pool) {
    for (struct spare *s = pool->spares, *next; s; s = next) {
        next = s->next;
        free(s);
    }
    pool->spares = NULL;
}
static void pool_destroy(void *object) {
    struct cv_pool *pool = object;
    drop_spares(pool);
    if (pool->attributes) d_CFRelease(pool->attributes);
    if (pool->pool_attributes) d_CFRelease(pool->pool_attributes);
    pthread_mutex_destroy(&pool->lock);
}
static const struct cf_ops pool_ops = {.destroy = pool_destroy};
CF_TYPE_ID(CVPixelBufferPool, CF_CV_PIXEL_BUFFER_POOL);

static int32_t d_CVPixelBufferPoolCreate(const void *allocator, const struct cf_dict *pool_attributes,
                                         const struct cf_dict *attributes, struct cv_pool **out) {
    if (!out) return kCVReturnInvalidArgument;
    *out = NULL;
    if (!attributes || d_CFGetTypeID(attributes) != CF_DICTIONARY) return kCVReturnInvalidPixelBufferAttributes;
    /* The format may be a list to choose from. */
    const void *format = d_CFDictionaryGetValue(attributes, d_kCVPixelBufferPixelFormatTypeKey);
    uint32_t code = 0;
    if (format && d_CFGetTypeID(format) == CF_ARRAY)
        for (CFIndex i = 0; !code && i < d_CFArrayGetCount(format); i++) {
            uint32_t candidate = (uint32_t)(int64_t)cv_number(d_CFArrayGetValueAtIndex(format, i), 0);
            if (cv_format(candidate)) code = candidate;
        }
    else code = (uint32_t)(int64_t)cv_number(format, 0);
    double width = attribute(attributes, d_kCVPixelBufferWidthKey, 0);
    double height = attribute(attributes, d_kCVPixelBufferHeightKey, 0);
    if (!cv_format(code) || width < 1 || height < 1) return kCVReturnInvalidPixelBufferAttributes;
    struct cv_pool *pool = cf_alloc(allocator, sizeof *pool, CF_CV_PIXEL_BUFFER_POOL, &pool_ops);
    if (!pool) return kCVReturnAllocationFailed;
    pthread_mutex_init(&pool->lock, NULL);
    pool->width = (size_t)width;
    pool->height = (size_t)height;
    pool->code = code;
    pool->attributes = d_CFDictionaryCreateCopy(NULL, attributes);
    pool->pool_attributes = pool_attributes ? d_CFDictionaryCreateCopy(NULL, pool_attributes) : NULL;
    *out = pool;
    return kCVReturnSuccess;
}
DX_FN(CVPixelBufferPoolCreate);

static int32_t d_CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(
    const void *allocator, struct cv_pool *pool, const struct cf_dict *aux, struct cv_pixel_buffer **out) {
    if (!pool || !out) return kCVReturnInvalidArgument;
    *out = NULL;
    double threshold = attribute(aux, d_kCVPixelBufferPoolAllocationThresholdKey, 0);
    if (threshold > 0 && __atomic_load_n(&pool->outstanding, __ATOMIC_RELAXED) >= threshold)
        return kCVReturnWouldExceedAllocationThreshold;
    int32_t status = create(allocator, pool->width, pool->height, pool->code, pool->attributes, pool, out);
    if (!status) {
        const struct cf_dict *given = d_CFDictionaryGetValue(pool->attributes, d_kCVBufferPropagatedAttachmentsKey);
        cv_attach_all(&(*out)->attachments, given, ATTACH_PROPAGATE);
        given = d_CFDictionaryGetValue(pool->attributes, d_kCVBufferNonPropagatedAttachmentsKey);
        cv_attach_all(&(*out)->attachments, given, ATTACH_LOCAL);
    }
    return status;
}
DX_FN(CVPixelBufferPoolCreatePixelBufferWithAuxAttributes);
static int32_t d_CVPixelBufferPoolCreatePixelBuffer(const void *allocator, struct cv_pool *pool,
                                                    struct cv_pixel_buffer **out) {
    return d_CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(allocator, pool, NULL, out);
}
DX_FN(CVPixelBufferPoolCreatePixelBuffer);
static const struct cf_dict *d_CVPixelBufferPoolGetAttributes(struct cv_pool *pool) {
    return pool ? pool->pool_attributes : NULL;
}
DX_FN(CVPixelBufferPoolGetAttributes);
static const struct cf_dict *d_CVPixelBufferPoolGetPixelBufferAttributes(struct cv_pool *pool) {
    return pool ? pool->attributes : NULL;
}
DX_FN(CVPixelBufferPoolGetPixelBufferAttributes);
static void d_CVPixelBufferPoolFlush(struct cv_pool *pool, uint64_t options) {
    if (!pool) return;
    pthread_mutex_lock(&pool->lock);
    drop_spares(pool);
    pthread_mutex_unlock(&pool->lock);
}
DX_FN(CVPixelBufferPoolFlush);
