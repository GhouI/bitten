/* CGLTexImageIOSurface2D: a texture that shows an IOSurface. macOS's is the
 * surface's own memory. Here it is a copy, made again when the texture is
 * bound and the surface has been written to since. What is drawn into such a
 * texture stays in OpenGL and does not reach the surface. */
#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include "../corefoundation/cf.h"
#include "dx.h"
#include "opengl.h"

enum { NO_ERROR, BAD_CONTEXT = 10004, BAD_VALUE = 10008, BAD_ALLOC = 10016 };
enum { TEXTURE_2D = 0x0DE1, RECTANGLE = 0x84F5, BOUND_2D = 0x8069, BOUND_RECTANGLE = 0x84F6, UNPACK_BUFFER = 0x88EC,
       BOUND_UNPACK_BUFFER = 0x88EF, YCBCR_422 = 0x85B9, READ_ONLY = 1 };
/* swap bytes, bits first, row length, skipped rows and pixels, alignment */
static const unsigned unpack[] = {0x0CF0, 0x0CF1, 0x0CF2, 0x0CF3, 0x0CF4, 0x0CF5};
enum { SETTINGS = sizeof unpack / sizeof *unpack, ROW_LENGTH = 2 };

struct shown {
    struct shown *next;
    void *context;
    unsigned texture, target, internal, format, type;
    int width, height;
    const void *surface;
    unsigned plane;
    uint32_t seed;
};
static struct shown *all;
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;

static void (*host_glBindTexture)(unsigned, unsigned);
static void (*host_glDeleteTextures)(int, const unsigned *);
static void (*host_glTexImage2D)(unsigned, int, int, int, int, int, unsigned, unsigned, const void *);
void bitten_glGetIntegerv(unsigned, int *);
void bitten_glPixelStorei(unsigned, int);
void bitten_glBindBuffer(unsigned, unsigned);

static void *current(void) {
    static void *(*get)(void);
    if (!get) get = dx_registry_lookup("_CGLGetCurrentContext");
    return get();
}
#define SURFACE_CALL(result, name, ...) ((result (*)(__VA_ARGS__))dx_global_lookup("_IOSurface" #name))

/* The texture is bound. */
static void copy(struct shown *s) {
    int saved[SETTINGS], buffer = 0;
    bool planar = SURFACE_CALL(size_t, GetPlaneCount, const void *)(s->surface) > 0;
    size_t row = planar ? SURFACE_CALL(size_t, GetBytesPerRowOfPlane, const void *, size_t)(s->surface, s->plane)
                        : SURFACE_CALL(size_t, GetBytesPerRow, const void *)(s->surface);
    size_t each = planar ? SURFACE_CALL(size_t, GetBytesPerElementOfPlane, const void *, size_t)(s->surface, s->plane)
                         : SURFACE_CALL(size_t, GetBytesPerElement, const void *)(s->surface);
    for (int i = 0; i < SETTINGS; i++) {
        bitten_glGetIntegerv(unpack[i], &saved[i]);
        bitten_glPixelStorei(unpack[i], i == ROW_LENGTH ? (int)(each ? row / each : 0) : i == SETTINGS - 1 ? 1 : 0);
    }
    bitten_glGetIntegerv(BOUND_UNPACK_BUFFER, &buffer);
    if (buffer) bitten_glBindBuffer(UNPACK_BUFFER, 0);
    SURFACE_CALL(int, Lock, const void *, uint32_t, uint32_t *)(s->surface, READ_ONLY, &s->seed);
    const void *pixels = planar ? SURFACE_CALL(void *, GetBaseAddressOfPlane, const void *, size_t)(s->surface, s->plane)
                                : SURFACE_CALL(void *, GetBaseAddress, const void *)(s->surface);
    host_glTexImage2D(s->target, 0, (int)s->internal, s->width, s->height, 0, s->format, s->type, pixels);
    SURFACE_CALL(int, Unlock, const void *, uint32_t, uint32_t *)(s->surface, READ_ONLY, NULL);
    if (buffer) bitten_glBindBuffer(UNPACK_BUFFER, (unsigned)buffer);
    for (int i = 0; i < SETTINGS; i++) bitten_glPixelStorei(unpack[i], saved[i]);
}
static struct shown **find(void *context, unsigned texture) {
    struct shown **s = &all;
    while (*s && ((*s)->texture != texture || (*s)->context != context)) s = &(*s)->next;
    return s;
}
static void forget(unsigned texture) {
    pthread_mutex_lock(&lock);
    struct shown **s = all ? find(current(), texture) : &all, *one = *s;
    if (one) *s = one->next;
    pthread_mutex_unlock(&lock);
    if (one) d_CFRelease(one->surface);
    free(one);
}

static void shown_glBindTexture(unsigned target, unsigned texture) {
    host_glBindTexture(target, texture);
    if (!texture || !__atomic_load_n(&all, __ATOMIC_RELAXED)) return;
    pthread_mutex_lock(&lock);
    struct shown *s = *find(current(), texture);
    if (s && SURFACE_CALL(uint32_t, GetSeed, const void *)(s->surface) != s->seed) copy(s);
    pthread_mutex_unlock(&lock);
}
static void shown_glDeleteTextures(int count, const unsigned *textures) {
    for (int i = 0; i < count && __atomic_load_n(&all, __ATOMIC_RELAXED); i++) forget(textures[i]);
    host_glDeleteTextures(count, textures);
}
static unsigned bound(unsigned target) {
    int texture = 0;
    bitten_glGetIntegerv(target == RECTANGLE ? BOUND_RECTANGLE : BOUND_2D, &texture);
    return (unsigned)texture;
}
/* A program that gives the texture other contents is done with the surface. */
static void shown_glTexImage2D(unsigned target, int level, int internal, int width, int height, int border, unsigned format, unsigned type,
                               const void *pixels) {
    if (!level && (target == TEXTURE_2D || target == RECTANGLE) && __atomic_load_n(&all, __ATOMIC_RELAXED)) forget(bound(target));
    host_glTexImage2D(target, level, internal, width, height, border, format, type, pixels);
}
void *dx_gl_surface_call(const char *name, void *host) {
    if (!strcmp(name, "glBindTexture")) return host_glBindTexture = host, shown_glBindTexture;
    if (!strcmp(name, "glDeleteTextures")) return host_glDeleteTextures = host, shown_glDeleteTextures;
    if (!strcmp(name, "glTexImage2D")) return host_glTexImage2D = host, shown_glTexImage2D;
    return host;
}

static int d_CGLTexImageIOSurface2D(void *context, unsigned target, unsigned internal, int width, int height, unsigned format, unsigned type,
                                    const void *surface, unsigned plane) {
    if (!context || context != current()) return BAD_CONTEXT;
    if ((target != RECTANGLE && target != TEXTURE_2D) || !surface || !host_glTexImage2D) return BAD_VALUE;
    size_t planes = SURFACE_CALL(size_t, GetPlaneCount, const void *)(surface);
    size_t has_width = planes ? SURFACE_CALL(size_t, GetWidthOfPlane, const void *, size_t)(surface, plane)
                              : SURFACE_CALL(size_t, GetWidth, const void *)(surface);
    size_t has_height = planes ? SURFACE_CALL(size_t, GetHeightOfPlane, const void *, size_t)(surface, plane)
                               : SURFACE_CALL(size_t, GetHeight, const void *)(surface);
    if (plane >= (planes ? planes : 1) || width < 1 || height < 1 || (size_t)width > has_width || (size_t)height > has_height) return BAD_VALUE;
    if (format == YCBCR_422) return BAD_VALUE; /* no host's OpenGL reads it */
    struct shown *s = calloc(1, sizeof *s);
    if (!s) return BAD_ALLOC;
    *s = (struct shown){NULL, context, bound(target), target, internal, format, type, width, height, d_CFRetain(surface), plane, 0};
    if (s->texture) forget(s->texture);
    pthread_mutex_lock(&lock);
    copy(s);
    if (s->texture) {
        s->next = all;
        all = s;
    }
    pthread_mutex_unlock(&lock);
    if (s->texture) return NO_ERROR;
    d_CFRelease(s->surface); /* the texture without a name keeps a copy */
    free(s);
    return NO_ERROR;
}
DX_FN(CGLTexImageIOSurface2D);
