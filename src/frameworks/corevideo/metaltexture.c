/* CVMetalTextureCache: Metal textures over the memory of pixel buffers.
 *
 * bitten's Metal device renders on the CPU, so a texture can use a plane's
 * memory as it is: what a shader writes appears in the pixel buffer. */
#include "../../include/dx_objc.h"
#include "cv.h"

struct cv_texture_cache {
    struct cf_object base;
    void *device;
    struct cf_dict *texture_attributes;
};
struct cv_texture {
    struct cf_object base;
    struct cv_attachments attachments;
    void *texture;
    struct cv_pixel_buffer *image;
};
#define TEXTURE_TAGS(X) \
    X(kCVMetalTextureCacheMaximumTextureAgeKey, "MaximumTextureAge") \
    X(kCVMetalTextureUsage, "MetalTextureUsage") \
    X(kCVMetalTextureStorageMode, "MetalTextureStorageMode")
#define DECLARE(tag, value) static const void *d_##tag; DX_EXPORT("_" #tag, &d_##tag);
TEXTURE_TAGS(DECLARE)
__attribute__((constructor)) static void texture_tags(void) {
#define INITIALIZE(tag, value) d_##tag = d___CFStringMakeConstantString(value);
    TEXTURE_TAGS(INITIALIZE)
}

static void cache_destroy(void *object) {
    struct cv_texture_cache *c = object;
    d_CFRelease(c->device);
    if (c->texture_attributes) d_CFRelease(c->texture_attributes);
}
static const struct cf_ops cache_ops = {.destroy = cache_destroy};
CF_TYPE_ID(CVMetalTextureCache, CF_CV_METAL_TEXTURE_CACHE);
static void texture_destroy(void *object) {
    struct cv_texture *t = object;
    d_CFRelease(t->texture);
    d_CFRelease(t->image);
    cv_attachments_destroy(&t->attachments);
}
static const struct cf_ops texture_ops = {.destroy = texture_destroy};
CF_TYPE_ID(CVMetalTexture, CF_CV_METAL_TEXTURE);

static int32_t d_CVMetalTextureCacheCreate(const void *allocator, const struct cf_dict *attributes, void *device,
                                           const struct cf_dict *texture_attributes, struct cv_texture_cache **out) {
    if (!out || !device) return kCVReturnInvalidArgument;
    *out = cf_alloc(allocator, sizeof **out, CF_CV_METAL_TEXTURE_CACHE, &cache_ops);
    if (!*out) return kCVReturnAllocationFailed;
    (*out)->device = (void *)d_CFRetain(device);
    (*out)->texture_attributes = texture_attributes ? d_CFDictionaryCreateCopy(NULL, texture_attributes) : NULL;
    return kCVReturnSuccess;
}
DX_FN(CVMetalTextureCacheCreate);

static int32_t d_CVMetalTextureCacheCreateTextureFromImage(
    const void *allocator, struct cv_texture_cache *cache, struct cv_pixel_buffer *image, const struct cf_dict *attributes,
    uint64_t format, size_t width, size_t height, size_t index, struct cv_texture **out) {
    if (!out) return kCVReturnInvalidArgument;
    *out = NULL;
    if (!cache || !cv_pixel_buffer(image) || index >= (image->planes ? image->planes : 1)) return kCVReturnInvalidArgument;
    const struct cv_plane *p = &image->plane[index];
    if (!width || !height || width > p->width || height > p->height) return kCVReturnInvalidSize;
    dx_sel make = dx_sel_register("_newTextureWithPixelFormat:width:height:bytes:bytesPerRow:owner:");
    bool (*responds)(void *, dx_sel, dx_sel) = dx_registry_lookup("_objc_msgSend");
    if (!responds(cache->device, dx_sel_register("respondsToSelector:"), make)) return kCVReturnUnsupported;
    void *(*send)(void *, dx_sel, uint64_t, uint64_t, uint64_t, void *, uint64_t, void *) = (void *)responds;
    void *texture = send(cache->device, make, format, width, height, p->base, p->row_bytes, image);
    if (!texture) return kCVReturnPixelBufferNotMetalCompatible;
    struct cv_texture *t = cf_alloc(allocator, sizeof *t, CF_CV_METAL_TEXTURE, &texture_ops);
    if (!t) {
        d_CFRelease(texture);
        return kCVReturnAllocationFailed;
    }
    cv_attachments_init(&t->attachments);
    t->texture = texture;
    t->image = (void *)d_CFRetain(image);
    cv_propagate(&image->attachments, &t->attachments);
    *out = t;
    return kCVReturnSuccess;
}
DX_FN(CVMetalTextureCacheCreateTextureFromImage);

static void *d_CVMetalTextureGetTexture(struct cv_texture *t) { return t ? t->texture : NULL; }
DX_FN(CVMetalTextureGetTexture);
static Boolean d_CVMetalTextureIsFlipped(struct cv_texture *t) { return t != NULL; }
DX_FN(CVMetalTextureIsFlipped);
/* The clean part's corners, of a texture whose first row is the top. */
static void d_CVMetalTextureGetCleanTexCoords(struct cv_texture *t, float lower_left[2], float lower_right[2],
                                              float upper_right[2], float upper_left[2]) {
    if (!t) return;
    cv_rect r = cv_clean_rect(t->image);
    const double w = (double)t->image->width, h = (double)t->image->height;
    const float left = (float)(r.x / w), right = (float)((r.x + r.width) / w), top = (float)(r.y / h), bottom = (float)((r.y + r.height) / h);
    lower_left[0] = upper_left[0] = left;
    lower_right[0] = upper_right[0] = right;
    lower_left[1] = lower_right[1] = bottom;
    upper_left[1] = upper_right[1] = top;
}
DX_FN(CVMetalTextureGetCleanTexCoords);
/* Textures are not kept after their last release, so nothing is there to drop. */
static void d_CVMetalTextureCacheFlush(struct cv_texture_cache *cache, uint64_t options) {}
DX_FN(CVMetalTextureCacheFlush);

/* ---- CVOpenGLTextureCache ----
 * Not made: OpenGL's textures are the host's, and share no memory with a
 * pixel buffer. A program importing this gets no Metal device
 * (MTLCreateSystemDefaultDevice) and shows its frames through OpenGL. */
static int32_t no_opengl_texture(void) { return -6660; /* kCVReturnError */ }
DX_EXPORT("_CVOpenGLTextureCacheCreate", no_opengl_texture);
DX_EXPORT("_CVOpenGLTextureCacheCreateTextureFromImage", no_opengl_texture);
static long nothing(void) { return 0; }
DX_EXPORT("_CVOpenGLTextureCacheRelease", nothing);
DX_EXPORT("_CVOpenGLTextureCacheFlush", nothing);
DX_EXPORT("_CVOpenGLTextureRelease", nothing);
DX_EXPORT("_CVOpenGLTextureGetName", nothing);
