/* Textures on the memory of an IOSurface (CGLTexImageIOSurface2D).
 *
 * A Mac's driver uses the surface's pages as the texture. Here the texture is
 * the host's own, and pixels are copied: into the texture when the surface has
 * changed since and the program binds it, and back into the surface when the
 * program, having drawn into the texture, flushes. That is when a Mac shows
 * the drawing to the surface's other users too. */
#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include "dx.h"
#include "opengl.h"

enum { NO_ERROR = 0, BAD_CONTEXT = 10004, BAD_VALUE = 10008, BAD_ALLOC = 10016 };
enum {
    GL_FRAMEBUFFER = 0x8D40, GL_DRAW_FRAMEBUFFER = 0x8CA9, GL_READ_FRAMEBUFFER = 0x8CA8, GL_DRAW_FRAMEBUFFER_BINDING = 0x8CA6,
    GL_READ_FRAMEBUFFER_BINDING = 0x8CAA, GL_TEXTURE_2D = 0x0DE1, GL_TEXTURE_BINDING_2D = 0x8069, GL_TEXTURE_RECTANGLE = 0x84F5,
    GL_TEXTURE_BINDING_RECTANGLE = 0x84F6, GL_READ_ONLY_LOCK = 1,
};

static struct {
    size_t (*plane_count)(const void *), (*width)(const void *), (*height)(const void *), (*row)(const void *), (*element)(const void *);
    size_t (*plane_width)(const void *, size_t), (*plane_height)(const void *, size_t), (*plane_row)(const void *, size_t),
        (*plane_element)(const void *, size_t);
    char *(*base)(const void *), *(*plane_base)(const void *, size_t);
    int (*lock)(const void *, uint32_t, uint32_t *), (*unlock)(const void *, uint32_t, uint32_t *);
    uint32_t (*seed)(const void *);
    const void *(*retain)(const void *);
    void (*release)(const void *);
} io;
static struct {
    void (*GetIntegerv)(unsigned, int *), (*PixelStorei)(unsigned, int), (*BindBuffer)(unsigned, unsigned);
    void (*TexSubImage2D)(unsigned, int, int, int, int, int, unsigned, unsigned, const void *);
    void (*GetTexImage)(unsigned, int, unsigned, unsigned, void *);
    void (*BindTexture)(unsigned, unsigned), (*DeleteTextures)(int, const unsigned *);
    void (*TexImage2D)(unsigned, int, int, int, int, int, unsigned, unsigned, const void *);
    void (*TexStorage2D)(unsigned, int, unsigned, int, int);
    void (*BindFramebuffer)(unsigned, unsigned), (*BindFramebufferEXT)(unsigned, unsigned);
    void (*FramebufferTexture2D)(unsigned, unsigned, unsigned, unsigned, int), (*FramebufferTexture2DEXT)(unsigned, unsigned, unsigned, unsigned, int);
    void (*DeleteFramebuffers)(int, const unsigned *), (*DeleteFramebuffersEXT)(int, const unsigned *);
    void (*Flush)(void), (*Finish)(void);
} gl;

enum { ATTACHED = 4 };
struct link {
    struct link *next;
    const void *group; /* the contexts that share the texture */
    unsigned texture, target, format, type;
    const void *surface;
    char *pixels;
    size_t row, element;
    int width, height;
    uint32_t seed;     /* the surface's when both were last the same */
    const void *drawn; /* the context that has drawn into it since */
    struct { const void *context; unsigned framebuffer, attachment; } attached[ATTACHED];
    unsigned next_attached;
};
static struct link *links;
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
/* Most programs have none: their calls go straight on. */
#define NO_LINKS (!__atomic_load_n(&links, __ATOMIC_ACQUIRE))

static int integer(unsigned name) {
    int value = 0;
    gl.GetIntegerv(name, &value);
    return value;
}
static int bound_texture(unsigned target) {
    return integer(target == GL_TEXTURE_RECTANGLE ? GL_TEXTURE_BINDING_RECTANGLE : GL_TEXTURE_BINDING_2D);
}
static struct link *link_of(unsigned texture) {
    const void *group = dx_gl_group(dx_gl_current());
    for (struct link *l = links; l; l = l->next)
        if (l->texture == texture && l->group == group) return l;
    return NULL;
}

/* Sets how pixels lie in the surface's memory and binds the texture, or puts
 * back what the program had. */
struct state { int buffer, texture, store[6]; };
static const unsigned pack[] = {0x0D00, 0x0D01, 0x0D02, 0x0D03, 0x0D04, 0x0D05}, unpack[] = {0x0CF0, 0x0CF1, 0x0CF2, 0x0CF3, 0x0CF4, 0x0CF5};
static void enter(struct link *l, bool reading, struct state *s) {
    const unsigned *names = reading ? pack : unpack;
    const int values[] = {0, 0, (int)(l->row / l->element), 0, 0, 1};
    s->buffer = integer(reading ? 0x88ED : 0x88EF); /* GL_PIXEL_(UN)PACK_BUFFER_BINDING */
    if (s->buffer) gl.BindBuffer(reading ? 0x88EB : 0x88EC, 0);
    for (int i = 0; i < 6; i++) {
        s->store[i] = integer(names[i]);
        gl.PixelStorei(names[i], values[i]);
    }
    s->texture = bound_texture(l->target);
    if ((unsigned)s->texture != l->texture) gl.BindTexture(l->target, l->texture);
}
static void leave(struct link *l, bool reading, const struct state *s) {
    const unsigned *names = reading ? pack : unpack;
    if ((unsigned)s->texture != l->texture) gl.BindTexture(l->target, (unsigned)s->texture);
    for (int i = 0; i < 6; i++) gl.PixelStorei(names[i], s->store[i]);
    if (s->buffer) gl.BindBuffer(reading ? 0x88EB : 0x88EC, (unsigned)s->buffer);
}
static void to_texture(struct link *l) {
    struct state s;
    if (l->drawn || l->seed == io.seed(l->surface)) return;
    io.lock(l->surface, GL_READ_ONLY_LOCK, NULL);
    enter(l, false, &s);
    gl.TexSubImage2D(l->target, 0, 0, 0, l->width, l->height, l->format, l->type, l->pixels);
    leave(l, false, &s);
    l->seed = io.seed(l->surface);
    io.unlock(l->surface, GL_READ_ONLY_LOCK, NULL);
}
static void to_surface(struct link *l) {
    struct state s;
    io.lock(l->surface, 0, NULL);
    enter(l, true, &s);
    gl.GetTexImage(l->target, 0, l->format, l->type, l->pixels);
    leave(l, true, &s);
    io.unlock(l->surface, 0, NULL);
    l->seed = io.seed(l->surface);
    l->drawn = NULL;
}
static void unlink_texture(struct link *gone) {
    for (struct link **at = &links; *at; at = &(*at)->next) {
        if (*at != gone) continue;
        __atomic_store_n(at, gone->next, __ATOMIC_RELEASE);
        break;
    }
    io.release(gone->surface);
    free(gone);
}
static bool attached_to(const struct link *l, const void *context, unsigned framebuffer) {
    for (int i = 0; i < ATTACHED; i++)
        if (framebuffer && l->attached[i].context == context && l->attached[i].framebuffer == framebuffer) return true;
    return false;
}
static void drawing_into(unsigned framebuffer) {
    const void *context = dx_gl_current();
    for (struct link *l = links; l; l = l->next) {
        if (!attached_to(l, context, framebuffer)) continue;
        to_texture(l);
        l->drawn = context;
    }
}

/* ---- the calls that matter to it ---- */
static void on_BindTexture(unsigned target, unsigned texture) {
    gl.BindTexture(target, texture);
    if (NO_LINKS || !texture) return;
    pthread_mutex_lock(&lock);
    struct link *l = link_of(texture);
    if (l && l->target == target) to_texture(l);
    pthread_mutex_unlock(&lock);
}
static void on_DeleteTextures(int n, const unsigned *textures) {
    if (!NO_LINKS) {
        pthread_mutex_lock(&lock);
        for (int i = 0; i < n; i++) {
            struct link *l = link_of(textures[i]);
            if (!l) continue;
            if (l->drawn == dx_gl_current()) to_surface(l);
            unlink_texture(l);
        }
        pthread_mutex_unlock(&lock);
    }
    gl.DeleteTextures(n, textures);
}
/* The bound texture gets an image of its own. */
static void new_image(unsigned target) {
    if (NO_LINKS || (target != GL_TEXTURE_2D && target != GL_TEXTURE_RECTANGLE)) return;
    pthread_mutex_lock(&lock);
    struct link *l = link_of((unsigned)bound_texture(target));
    if (l && l->target == target) {
        if (l->drawn == dx_gl_current()) to_surface(l);
        unlink_texture(l);
    }
    pthread_mutex_unlock(&lock);
}
static void on_TexStorage2D(unsigned target, int levels, unsigned internal, int width, int height) {
    new_image(target);
    gl.TexStorage2D(target, levels, internal, width, height);
}
static void on_TexImage2D(unsigned target, int level, int internal, int width, int height, int border, unsigned format, unsigned type, const void *pixels) {
    if (!level) new_image(target);
    gl.TexImage2D(target, level, internal, width, height, border, format, type, pixels);
}
static void bound_framebuffer(unsigned target, unsigned framebuffer) {
    if (NO_LINKS || !framebuffer || target == GL_READ_FRAMEBUFFER) return;
    pthread_mutex_lock(&lock);
    drawing_into(framebuffer);
    pthread_mutex_unlock(&lock);
}
static void attach(unsigned target, unsigned attachment, unsigned texture) {
    if (NO_LINKS) return;
    const void *context = dx_gl_current();
    unsigned framebuffer = (unsigned)integer(target == GL_READ_FRAMEBUFFER ? GL_READ_FRAMEBUFFER_BINDING : GL_DRAW_FRAMEBUFFER_BINDING);
    pthread_mutex_lock(&lock);
    for (struct link *l = links; l; l = l->next)
        for (int i = 0; i < ATTACHED; i++)
            if (l->attached[i].context == context && l->attached[i].framebuffer == framebuffer && l->attached[i].attachment == attachment)
                memset(&l->attached[i], 0, sizeof l->attached[i]);
    struct link *l = texture ? link_of(texture) : NULL;
    if (l) {
        unsigned slot = 0;
        while (slot < ATTACHED && l->attached[slot].context) slot++;
        if (slot == ATTACHED) slot = l->next_attached++ % ATTACHED;
        l->attached[slot].context = context;
        l->attached[slot].framebuffer = framebuffer;
        l->attached[slot].attachment = attachment;
        if (framebuffer == (unsigned)integer(GL_DRAW_FRAMEBUFFER_BINDING)) drawing_into(framebuffer);
    }
    pthread_mutex_unlock(&lock);
}
static void deleted_framebuffers(int n, const unsigned *framebuffers) {
    if (NO_LINKS) return;
    const void *context = dx_gl_current();
    pthread_mutex_lock(&lock);
    for (struct link *l = links; l; l = l->next)
        for (int i = 0; i < ATTACHED; i++)
            for (int k = 0; k < n; k++)
                if (l->attached[i].context == context && l->attached[i].framebuffer == framebuffers[k])
                    memset(&l->attached[i], 0, sizeof l->attached[i]);
    pthread_mutex_unlock(&lock);
}
/* EXT names are functions of their own in the host too. */
#define FRAMEBUFFERS(suffix)                                                                                              \
    static void on_BindFramebuffer##suffix(unsigned target, unsigned framebuffer) {                                       \
        gl.BindFramebuffer##suffix(target, framebuffer);                                                                  \
        bound_framebuffer(target, framebuffer);                                                                           \
    }                                                                                                                     \
    static void on_FramebufferTexture2D##suffix(unsigned target, unsigned attachment, unsigned kind, unsigned texture, int level) { \
        gl.FramebufferTexture2D##suffix(target, attachment, kind, texture, level);                                        \
        attach(target, attachment, texture);                                                                              \
    }                                                                                                                     \
    static void on_DeleteFramebuffers##suffix(int n, const unsigned *framebuffers) {                                      \
        deleted_framebuffers(n, framebuffers);                                                                            \
        gl.DeleteFramebuffers##suffix(n, framebuffers);                                                                   \
    }
FRAMEBUFFERS()
FRAMEBUFFERS(EXT)

void dx_gl_surfaces_flush(void) {
    const void *context = dx_gl_current();
    if (NO_LINKS || !context) return;
    pthread_mutex_lock(&lock);
    unsigned framebuffer = (unsigned)integer(GL_DRAW_FRAMEBUFFER_BINDING);
    for (struct link *l = links; l; l = l->next) {
        if (l->drawn != context) continue;
        to_surface(l);
        if (attached_to(l, context, framebuffer)) l->drawn = context; /* and may draw more */
    }
    pthread_mutex_unlock(&lock);
}
static void on_Flush(void) {
    dx_gl_surfaces_flush();
    gl.Flush();
}
static void on_Finish(void) {
    dx_gl_surfaces_flush();
    gl.Finish();
}
void dx_gl_surfaces_forget(const void *context, const void *group) {
    pthread_mutex_lock(&lock);
    for (struct link *l = links, *next; l; l = next) {
        next = l->next;
        if (l->group == group) {
            unlink_texture(l);
            continue;
        }
        if (l->drawn == context) l->drawn = NULL;
        for (int i = 0; i < ATTACHED; i++)
            if (l->attached[i].context == context) memset(&l->attached[i], 0, sizeof l->attached[i]);
    }
    pthread_mutex_unlock(&lock);
}

void *dx_gl_surfaces_hook(const char *name, void *host) {
#define HOOK(f)                       \
    if (!strcmp(name, "gl" #f)) {     \
        if (!host) return NULL;       \
        *(void **)&gl.f = host;       \
        return on_##f;                \
    }
    HOOK(BindTexture)
    HOOK(DeleteTextures)
    HOOK(TexImage2D)
    HOOK(TexStorage2D)
    HOOK(BindFramebuffer)
    HOOK(BindFramebufferEXT)
    HOOK(FramebufferTexture2D)
    HOOK(FramebufferTexture2DEXT)
    HOOK(DeleteFramebuffers)
    HOOK(DeleteFramebuffersEXT)
    HOOK(Flush)
    HOOK(Finish)
#undef HOOK
    return host;
}

static bool ready;
static void find(void) {
#define IO(field, name) if (!(*(void **)&io.field = dx_global_lookup("_" name))) return
    IO(plane_count, "IOSurfaceGetPlaneCount");
    IO(width, "IOSurfaceGetWidth");
    IO(height, "IOSurfaceGetHeight");
    IO(row, "IOSurfaceGetBytesPerRow");
    IO(element, "IOSurfaceGetBytesPerElement");
    IO(plane_width, "IOSurfaceGetWidthOfPlane");
    IO(plane_height, "IOSurfaceGetHeightOfPlane");
    IO(plane_row, "IOSurfaceGetBytesPerRowOfPlane");
    IO(plane_element, "IOSurfaceGetBytesPerElementOfPlane");
    IO(base, "IOSurfaceGetBaseAddress");
    IO(plane_base, "IOSurfaceGetBaseAddressOfPlane");
    IO(lock, "IOSurfaceLock");
    IO(unlock, "IOSurfaceUnlock");
    IO(seed, "IOSurfaceGetSeed");
    IO(retain, "CFRetain");
    IO(release, "CFRelease");
#undef IO
#define HOST(f) if (!(*(void **)&gl.f = dx_gl_host("gl" #f))) return
    HOST(GetIntegerv);
    HOST(PixelStorei);
    HOST(BindBuffer);
    HOST(TexSubImage2D);
    HOST(GetTexImage);
#undef HOST
    ready = gl.TexImage2D && gl.BindTexture;
}
static int d_CGLTexImageIOSurface2D(void *context, unsigned target, unsigned internal, int width, int height, unsigned format,
                                    unsigned type, const void *surface, unsigned plane) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    if (!context || context != dx_gl_current()) return BAD_CONTEXT;
    pthread_once(&once, find);
    if (!ready) return BAD_ALLOC;
    if (!surface || width <= 0 || height <= 0 || (target != GL_TEXTURE_2D && target != GL_TEXTURE_RECTANGLE)) return BAD_VALUE;
    size_t planes = io.plane_count(surface);
    if (plane && plane >= planes) return BAD_VALUE;
    if ((size_t)width > (planes ? io.plane_width(surface, plane) : io.width(surface)) ||
        (size_t)height > (planes ? io.plane_height(surface, plane) : io.height(surface))) return BAD_VALUE;
    unsigned texture = (unsigned)bound_texture(target);
    if (!texture) return BAD_VALUE;
    struct link *l = calloc(1, sizeof *l);
    if (!l) return BAD_ALLOC;
    *l = (struct link){
        .group = dx_gl_group(context), .texture = texture, .target = target, .format = format, .type = type,
        .surface = io.retain(surface), .width = width, .height = height,
        .pixels = planes ? io.plane_base(surface, plane) : io.base(surface),
        .row = planes ? io.plane_row(surface, plane) : io.row(surface),
        .element = planes ? io.plane_element(surface, plane) : io.element(surface),
    };
    if (!l->element) l->element = 1;
    on_TexImage2D(target, 0, (int)internal, width, height, 0, format, type, NULL); /* ends what it was linked with */
    pthread_mutex_lock(&lock);
    l->seed = io.seed(surface) - 1;
    to_texture(l);
    l->next = links;
    __atomic_store_n(&links, l, __ATOMIC_RELEASE);
    pthread_mutex_unlock(&lock);
    return NO_ERROR;
}
DX_FN(CGLTexImageIOSurface2D);
