#ifndef DX_CV_H
#define DX_CV_H
/* CoreVideo buffers, shared with CoreMedia and VideoToolbox. */
#include <pthread.h>
#include <stdbool.h>
#include <string.h>

#include "../corefoundation/cf.h"

/* Formats are named by four characters. */
#pragma GCC diagnostic ignored "-Wmultichar"

enum {
    kCVReturnSuccess = 0, kCVReturnError = -6660, kCVReturnInvalidArgument = -6661,
    kCVReturnAllocationFailed = -6662, kCVReturnUnsupported = -6663,
    kCVReturnInvalidPixelFormat = -6680, kCVReturnInvalidSize = -6681,
    kCVReturnInvalidPixelBufferAttributes = -6682, kCVReturnPixelBufferNotMetalCompatible = -6684,
    kCVReturnWouldExceedAllocationThreshold = -6689, kCVReturnInvalidPoolAttributes = -6691,
};

/* Attachments: key and value pairs a buffer carries, in two dictionaries. A
 * buffer made from another inherits those that propagate. CoreMedia's
 * buffers carry them the same way. */
enum { ATTACH_LOCAL, ATTACH_PROPAGATE };
struct cv_attachments {
    pthread_mutex_t lock;
    struct cf_dict *of[2];
};
void cv_attachments_init(struct cv_attachments *);
void cv_attachments_destroy(struct cv_attachments *);
/* Borrowed; `mode` may be NULL. */
const void *cv_attachment(struct cv_attachments *, const void *key, uint32_t *mode, bool retain);
void cv_attach(struct cv_attachments *, const void *key, const void *value, uint32_t mode);
void cv_attach_all(struct cv_attachments *, const struct cf_dict *, uint32_t mode);
void cv_detach(struct cv_attachments *, const void *key);
void cv_detach_all(struct cv_attachments *);
struct cf_dict *cv_copy_attachments(struct cv_attachments *, uint32_t mode);
void cv_propagate(struct cv_attachments *from, struct cv_attachments *to);

#define CV_MAX_PLANES 3
/* One plane of a format: its size is the image's divided by 1 << shift, and
 * each group of `group` pixels across takes `bytes`. */
struct cv_plane_format { uint8_t xshift, yshift, group, bytes; };
struct cv_format {
    uint32_t code;
    uint8_t planes; /* 0: packed, described by plane[0] */
    struct cv_plane_format plane[CV_MAX_PLANES];
    uint8_t align; /* bytes per row are a multiple of this, at least */
};
const struct cv_format *cv_format(uint32_t code);
const struct cv_format *cv_format_at(size_t i); /* NULL past the last */

struct cv_plane {
    uint8_t *base;
    size_t width, height, row_bytes;
};
struct cv_pixel_buffer {
    struct cf_object base;
    struct cv_attachments attachments; /* second in every buffer type */
    size_t width, height;
    uint32_t code;
    uint32_t planes;
    struct cv_plane plane[CV_MAX_PLANES];
    void *base_address; /* what CVPixelBufferGetBaseAddress returns */
    size_t data_size, extended[4]; /* left, right, top, bottom */
    struct cf_dict *attributes;
    void *memory; /* owned storage, or NULL */
    const void *surface; /* the IOSurface that is the storage instead, or NULL */
    void *pool;
    size_t memory_size;
    void (*release)(void); /* the client's callback, for memory it supplied */
    void *release_context;
    const void *release_address;
    _Atomic int locks;
};
int32_t d_CVPixelBufferCreate(const void *allocator, size_t width, size_t height, uint32_t code,
                              const struct cf_dict *attributes, struct cv_pixel_buffer **out);
/* A buffer whose planes the caller fills in. */
int32_t cv_wrap(const void *allocator, size_t width, size_t height, uint32_t code, const struct cf_dict *attributes,
                struct cv_pixel_buffer **out);
/* iosurface.c */
const void *cv_surface_create(const struct cv_format *, size_t width, size_t height, const struct cv_plane *planes,
                              const size_t *offsets, size_t size, uint8_t **memory);
void cv_surface_lock(struct cv_pixel_buffer *, bool on, uint64_t flags);
static inline struct cv_pixel_buffer *cv_pixel_buffer(const void *object) {
    return object && cf_is_cf(object) && d_CFGetTypeID(object) == CF_CV_PIXEL_BUFFER ? (void *)object : NULL;
}

typedef struct { double x, y, width, height; } cv_rect;
cv_rect cv_clean_rect(struct cv_pixel_buffer *);
double cv_number(const void *number, double otherwise);
struct cf_dict *cv_mutable_dict(void);
void cv_put(struct cf_dict *, const void *key, const void *value);

extern const void *d_kCVImageBufferCleanApertureKey, *d_kCVImageBufferYCbCrMatrixKey, *d_kCVImageBufferYCbCrMatrix_ITU_R_601_4,
    *d_kCVImageBufferYCbCrMatrix_ITU_R_2020, *d_kCVImageBufferYCbCrMatrix_ITU_R_709_2,
    *d_kCVImageBufferYCbCrMatrix_SMPTE_240M_1995;

#endif
