/* Pixel buffers on the memory of an IOSurface: around one that a program has,
 * or, when a buffer's attributes have kCVPixelBufferIOSurfacePropertiesKey,
 * with one of their own. Surfaces are Foundation's here (IOSurface.m); a
 * program without it has none to give. */
#include "cv.h"

static const void *(*create)(const struct cf_dict *);
static size_t (*whole[3])(const void *), (*of_plane[3])(const void *, size_t), (*plane_count)(const void *), (*alloc_size)(const void *);
static void *(*base)(const void *), *(*base_of_plane)(const void *, size_t);
static uint32_t (*pixel_format)(const void *);
static int (*lock)(const void *, uint32_t, uint32_t *), (*unlock)(const void *, uint32_t, uint32_t *);
static void (*set_value)(const void *, const void *, const void *);
static bool have_surfaces(void) {
    static pthread_mutex_t mutex = PTHREAD_MUTEX_INITIALIZER;
    pthread_mutex_lock(&mutex);
    if (!create && dx_global_lookup("_IOSurfaceCreate")) {
        const char *const names[] = {"_IOSurfaceGetWidth", "_IOSurfaceGetHeight", "_IOSurfaceGetBytesPerRow"};
        const char *const planes[] = {"_IOSurfaceGetWidthOfPlane", "_IOSurfaceGetHeightOfPlane", "_IOSurfaceGetBytesPerRowOfPlane"};
        for (int i = 0; i < 3; i++) {
            whole[i] = dx_global_lookup(names[i]);
            of_plane[i] = dx_global_lookup(planes[i]);
        }
        plane_count = dx_global_lookup("_IOSurfaceGetPlaneCount");
        alloc_size = dx_global_lookup("_IOSurfaceGetAllocSize");
        base = dx_global_lookup("_IOSurfaceGetBaseAddress");
        base_of_plane = dx_global_lookup("_IOSurfaceGetBaseAddressOfPlane");
        pixel_format = dx_global_lookup("_IOSurfaceGetPixelFormat");
        lock = dx_global_lookup("_IOSurfaceLock");
        unlock = dx_global_lookup("_IOSurfaceUnlock");
        set_value = dx_global_lookup("_IOSurfaceSetValue");
        create = dx_global_lookup("_IOSurfaceCreate");
    }
    bool have = create != NULL;
    pthread_mutex_unlock(&mutex);
    return have;
}

static void number(struct cf_dict *dict, const char *key, size_t value) {
    int64_t n = (int64_t)value;
    const void *boxed = d_CFNumberCreate(NULL, 4, &n); /* kCFNumberSInt64Type */
    cv_put(dict, d___CFStringMakeConstantString(key), boxed);
    d_CFRelease(boxed);
}
const void *cv_surface_create(const struct cv_format *f, size_t width, size_t height, const struct cv_plane *planes,
                              const size_t *offsets, size_t size, uint8_t **memory) {
    if (!have_surfaces()) return NULL;
    struct cf_dict *d = cv_mutable_dict();
    number(d, "IOSurfaceWidth", width);
    number(d, "IOSurfaceHeight", height);
    number(d, "IOSurfacePixelFormat", f->code);
    number(d, "IOSurfaceAllocSize", size);
    number(d, "IOSurfaceBytesPerRow", planes[0].row_bytes);
    if (f->plane[0].group == 1) number(d, "IOSurfaceBytesPerElement", f->plane[0].bytes);
    const void *info[CV_MAX_PLANES];
    for (size_t i = 0; i < f->planes; i++) {
        struct cf_dict *p = cv_mutable_dict();
        number(p, "IOSurfacePlaneWidth", planes[i].width);
        number(p, "IOSurfacePlaneHeight", planes[i].height);
        number(p, "IOSurfacePlaneBytesPerRow", planes[i].row_bytes);
        number(p, "IOSurfacePlaneBytesPerElement", f->plane[i].bytes);
        number(p, "IOSurfacePlaneOffset", offsets[i]);
        info[i] = p;
    }
    if (f->planes) {
        struct cf_array *list = d_CFArrayCreate(NULL, info, f->planes, &d_kCFTypeArrayCallBacks);
        cv_put(d, d___CFStringMakeConstantString("IOSurfacePlaneInfo"), list);
        d_CFRelease(list);
        for (size_t i = 0; i < f->planes; i++) d_CFRelease(info[i]);
    }
    const void *surface = create(d);
    d_CFRelease(d);
    if (surface) *memory = base(surface);
    return surface;
}
void cv_surface_lock(struct cv_pixel_buffer *b, bool on, uint64_t flags) { (on ? lock : unlock)(b->surface, (uint32_t)flags, NULL); }

static int32_t d_CVPixelBufferCreateWithIOSurface(const void *allocator, const void *surface, const struct cf_dict *attributes,
                                                  struct cv_pixel_buffer **out) {
    if (out) *out = NULL;
    if (!surface || !out || !have_surfaces()) return kCVReturnInvalidArgument;
    const struct cv_format *f = cv_format(pixel_format(surface));
    size_t planes = plane_count(surface), width = whole[0](surface), height = whole[1](surface);
    if (!f || planes != f->planes) return kCVReturnInvalidPixelFormat;
    struct cv_plane plane[CV_MAX_PLANES] = {{base(surface), width, height, whole[2](surface)}};
    for (size_t i = 0; i < planes; i++)
        plane[i] = (struct cv_plane){base_of_plane(surface, i), of_plane[0](surface, i), of_plane[1](surface, i), of_plane[2](surface, i)};
    int32_t status = cv_wrap(allocator, width, height, f->code, attributes, out);
    if (status) return status;
    struct cv_pixel_buffer *b = *out;
    b->surface = d_CFRetain(surface);
    b->planes = (uint32_t)planes;
    memcpy(b->plane, plane, sizeof plane);
    b->base_address = base(surface);
    b->data_size = alloc_size(surface);
    return kCVReturnSuccess;
}
DX_FN(CVPixelBufferCreateWithIOSurface);
