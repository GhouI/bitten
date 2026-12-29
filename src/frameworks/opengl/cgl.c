/* CGL, the layer of OpenGL.framework that makes contexts, over the host's
 * EGL.
 *
 * A context draws into an off-screen surface the size of its view. Showing a
 * frame reads that surface back and hands the pixels to whoever owns the
 * context: AppKit, for a context in a window. */
#include <dlfcn.h>
#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include "dx.h"
#include "opengl.h"

/* ---- the host's EGL ---- */
typedef void *EGLDisplay, *EGLConfig, *EGLContext, *EGLSurface;
enum {
    EGL_ALPHA_SIZE = 0x3021, EGL_RED_SIZE = 0x3024, EGL_GREEN_SIZE = 0x3023, EGL_BLUE_SIZE = 0x3022,
    EGL_DEPTH_SIZE = 0x3025, EGL_STENCIL_SIZE = 0x3026, EGL_SAMPLES = 0x3031, EGL_SAMPLE_BUFFERS = 0x3032,
    EGL_SURFACE_TYPE = 0x3033, EGL_NONE = 0x3038, EGL_RENDERABLE_TYPE = 0x3040, EGL_HEIGHT = 0x3056, EGL_WIDTH = 0x3057,
    EGL_PBUFFER_BIT = 1, EGL_OPENGL_BIT = 8, EGL_OPENGL_API = 0x30A2, EGL_CONTEXT_MAJOR_VERSION = 0x3098,
    EGL_CONTEXT_MINOR_VERSION = 0x30FB, EGL_CONTEXT_OPENGL_PROFILE_MASK = 0x30FD, EGL_CONTEXT_OPENGL_CORE_PROFILE_BIT = 1,
    EGL_CONTEXT_OPENGL_FORWARD_COMPATIBLE = 0x31B1, EGL_PLATFORM_SURFACELESS_MESA = 0x31DD,
};
static struct {
    void *(*GetProcAddress)(const char *);
    EGLDisplay (*GetPlatformDisplay)(unsigned, void *, const int *);
    EGLDisplay (*GetDisplay)(void *);
    unsigned (*Initialize)(EGLDisplay, int *, int *);
    unsigned (*BindAPI)(unsigned);
    unsigned (*ChooseConfig)(EGLDisplay, const int *, EGLConfig *, int, int *);
    EGLContext (*CreateContext)(EGLDisplay, EGLConfig, EGLContext, const int *);
    unsigned (*DestroyContext)(EGLDisplay, EGLContext);
    EGLSurface (*CreatePbufferSurface)(EGLDisplay, EGLConfig, const int *);
    unsigned (*DestroySurface)(EGLDisplay, EGLSurface);
    unsigned (*MakeCurrent)(EGLDisplay, EGLSurface, EGLSurface, EGLContext);
} egl;
static EGLDisplay display;

static void load(void) {
    void *lib = dlopen("libEGL.so.1", RTLD_LAZY | RTLD_LOCAL);
    if (!lib) {
        dx_log(1, "OpenGL: no libEGL.so.1 on this system, so there are no OpenGL contexts");
        return;
    }
#define FIND(name) if (!(*(void **)&egl.name = dlsym(lib, "egl" #name))) return
    FIND(GetProcAddress);
    FIND(GetDisplay);
    FIND(Initialize);
    FIND(BindAPI);
    FIND(ChooseConfig);
    FIND(CreateContext);
    FIND(DestroyContext);
    FIND(CreatePbufferSurface);
    FIND(DestroySurface);
    FIND(MakeCurrent);
#undef FIND
    *(void **)&egl.GetPlatformDisplay = egl.GetProcAddress("eglGetPlatformDisplayEXT");
    int major, minor;
    /* No window system: every surface is off screen. */
    EGLDisplay d = egl.GetPlatformDisplay ? egl.GetPlatformDisplay(EGL_PLATFORM_SURFACELESS_MESA, NULL, NULL) : NULL;
    if (!d || !egl.Initialize(d, &major, &minor)) {
        d = egl.GetDisplay(NULL);
        if (!d || !egl.Initialize(d, &major, &minor)) {
            dx_log(1, "OpenGL: the host's EGL has no usable display");
            return;
        }
    }
    if (!egl.BindAPI(EGL_OPENGL_API)) return;
    display = d;
}
bool dx_gl_available(void) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, load);
    return display != NULL;
}
void *dx_gl_host(const char *name) { return dx_gl_available() ? egl.GetProcAddress(name) : NULL; }

/* ---- pixel formats ---- */
enum {
    NO_ERROR = 0, BAD_ATTRIBUTE = 10000, BAD_PIXEL_FORMAT = 10002, BAD_CONTEXT = 10004, BAD_VALUE = 10008,
    BAD_ALLOC = 10016,
};
enum {
    PFA_ALL_RENDERERS = 1, PFA_DOUBLE_BUFFER = 5, PFA_AUX_BUFFERS = 7, PFA_COLOR_SIZE = 8, PFA_ALPHA_SIZE = 11,
    PFA_DEPTH_SIZE = 12, PFA_STENCIL_SIZE = 13, PFA_ACCUM_SIZE = 14, PFA_SAMPLE_BUFFERS = 55, PFA_SAMPLES = 56,
    PFA_RENDERER_ID = 70, PFA_ACCELERATED = 73, PFA_SCREEN_MASK = 84, PFA_PROFILE = 99, PFA_VIRTUAL_SCREENS = 128,
};
enum { PROFILE_LEGACY = 0x1000, PROFILE_CORE_3 = 0x3200, PROFILE_CORE_4 = 0x4100, RENDERER = 0x20400 /* Apple's software one */ };
struct format {
    int refs;
    int color, alpha, depth, stencil, samples, profile;
    bool double_buffer;
};

static int d_CGLChoosePixelFormat(const int *attributes, struct format **out, int *screens) {
    *out = NULL;
    if (screens) *screens = 0;
    struct format f = {.refs = 1, .color = 24, .profile = PROFILE_LEGACY};
    for (const int *a = attributes; a && *a; a++) {
        switch (*a) {
        case PFA_DOUBLE_BUFFER: f.double_buffer = true; break;
        case PFA_COLOR_SIZE: f.color = *++a; break;
        case PFA_ALPHA_SIZE: f.alpha = *++a; break;
        case PFA_DEPTH_SIZE: f.depth = *++a; break;
        case PFA_STENCIL_SIZE: f.stencil = *++a; break;
        case PFA_SAMPLES: f.samples = *++a; break;
        case PFA_PROFILE: f.profile = *++a; break;
        case PFA_AUX_BUFFERS:
        case PFA_ACCUM_SIZE:
        case PFA_SAMPLE_BUFFERS:
        case PFA_RENDERER_ID:
        case PFA_SCREEN_MASK:
        case PFA_VIRTUAL_SCREENS: a++; break;
        default: break; /* a flag: a wish about hardware or buffers */
        }
    }
    if (f.profile != PROFILE_LEGACY && f.profile != PROFILE_CORE_3 && f.profile != PROFILE_CORE_4) return BAD_ATTRIBUTE;
    if (!dx_gl_available()) return NO_ERROR; /* as when nothing matches: no format */
    struct format *copy = malloc(sizeof f);
    if (!copy) return BAD_ALLOC;
    *copy = f;
    *out = copy;
    if (screens) *screens = 1;
    return NO_ERROR;
}
DX_FN(CGLChoosePixelFormat);
static struct format *d_CGLRetainPixelFormat(struct format *f) {
    if (f) __atomic_add_fetch(&f->refs, 1, __ATOMIC_RELAXED);
    return f;
}
DX_FN(CGLRetainPixelFormat);
static void d_CGLReleasePixelFormat(struct format *f) {
    if (f && !__atomic_sub_fetch(&f->refs, 1, __ATOMIC_ACQ_REL)) free(f);
}
DX_FN(CGLReleasePixelFormat);
static int d_CGLDestroyPixelFormat(struct format *f) {
    d_CGLReleasePixelFormat(f);
    return NO_ERROR;
}
DX_FN(CGLDestroyPixelFormat);
static unsigned d_CGLGetPixelFormatRetainCount(struct format *f) { return f ? (unsigned)f->refs : 0; }
DX_FN(CGLGetPixelFormatRetainCount);
static int d_CGLDescribePixelFormat(struct format *f, int screen, int attribute, int *value) {
    if (!f) return BAD_PIXEL_FORMAT;
    if (screen || !value) return BAD_VALUE;
    switch (attribute) {
    case PFA_DOUBLE_BUFFER: *value = f->double_buffer; break;
    case PFA_COLOR_SIZE: *value = f->color; break;
    case PFA_ALPHA_SIZE: *value = f->alpha ? f->alpha : 8; break;
    case PFA_DEPTH_SIZE: *value = f->depth ? 24 : 0; break;
    case PFA_STENCIL_SIZE: *value = f->stencil ? 8 : 0; break;
    case PFA_SAMPLE_BUFFERS: *value = f->samples > 0; break;
    case PFA_SAMPLES: *value = f->samples; break;
    case PFA_PROFILE: *value = f->profile; break;
    case PFA_SCREEN_MASK:
    case PFA_VIRTUAL_SCREENS:
    case PFA_ALL_RENDERERS:
    case PFA_ACCELERATED: *value = 1; break;
    case PFA_RENDERER_ID: *value = RENDERER; break;
    default: *value = 0;
    }
    return NO_ERROR;
}
DX_FN(CGLDescribePixelFormat);

static EGLConfig config_for(const struct format *f) {
    /* Depth and stencil always, since programs that forget to ask for them
     * get them on real hardware. Never more than one sample: Mesa cannot
     * read back the pixels of a multisampled pbuffer, and frames are shown
     * by reading them. */
    static const int want[] = {EGL_SURFACE_TYPE, EGL_PBUFFER_BIT, EGL_RENDERABLE_TYPE, EGL_OPENGL_BIT, EGL_RED_SIZE, 8,
                               EGL_GREEN_SIZE, 8, EGL_BLUE_SIZE, 8, EGL_ALPHA_SIZE, 8, EGL_DEPTH_SIZE, 24, EGL_STENCIL_SIZE, 8,
                               EGL_SAMPLE_BUFFERS, 0, EGL_NONE};
    EGLConfig c = NULL;
    int n = 0;
    return egl.ChooseConfig(display, want, &c, 1, &n) && n ? c : NULL;
}

/* ---- contexts ---- */
typedef void presenter(void *info, void *pixels, int width, int height);
struct group { int refs; }; /* contexts that share textures and buffers */
struct context {
    int refs;
    struct group *group;
    struct format *format;
    EGLConfig config;
    EGLContext egl;
    EGLSurface surface;
    int width, height;           /* the surface's */
    int want_width, want_height; /* the view's, taken up when next current */
    pthread_mutex_t lock;
    int depth;              /* of the lock */
    pthread_t locker;
    bool lent;              /* made current while locked */
    bool bound;             /* to the thread `binder`, as far as EGL knows */
    bool shared;            /* more than one thread uses it */
    int wanted;             /* how many threads wait for `binder` to let go */
    pthread_t binder;
    int parameters[4]; /* swap interval, opacity, order, backing size... */
    bool enabled[1024];
    presenter *present;
    void *present_info;
    void *client;
};
static __thread struct context *current;
/* A Mac lets a context be current on several threads at once, as long as they
 * take turns; EGL binds it to one. So a thread lets go of its context, which
 * stays its current one, when it gives up the lock it took to use it, when it
 * is about to wait for that lock and when it sleeps for want of work. It gets
 * it back when it next takes the lock or makes the context current, and, if no
 * other thread uses the context, when it wakes. */
static __thread bool unbound, slept;
static pthread_mutex_t binding = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t let_go = PTHREAD_COND_INITIALIZER;

static void bound_to(struct context *c, bool bound) {
    pthread_mutex_lock(&binding);
    if (bound || pthread_equal(c->binder, pthread_self())) c->bound = bound;
    if (bound) c->binder = pthread_self();
    else pthread_cond_broadcast(&let_go);
    pthread_mutex_unlock(&binding);
}
static void unbind(void) {
    if (!current || unbound || !egl.MakeCurrent(display, NULL, NULL, NULL)) return;
    unbound = true;
    bound_to(current, false);
}
/* Binds a context to this thread in place of `current`, or with NULL none.
 * One that another thread is busy with is waited for, though not for ever:
 * that thread may be waiting for this one. */
static bool bind(struct context *c) {
    if (c) {
        pthread_mutex_lock(&binding);
        if (c->bound && !pthread_equal(c->binder, pthread_self())) {
            struct timespec limit;
            clock_gettime(CLOCK_REALTIME, &limit);
            limit.tv_sec += 5;
            c->shared = true;
            __atomic_add_fetch(&c->wanted, 1, __ATOMIC_RELAXED);
            while (c->bound && !pthread_cond_timedwait(&let_go, &binding, &limit)) {}
            __atomic_sub_fetch(&c->wanted, 1, __ATOMIC_RELAXED);
        } else if (c->binder && !pthread_equal(c->binder, pthread_self())) c->shared = true;
        pthread_mutex_unlock(&binding);
    }
    if (!egl.MakeCurrent(display, c ? c->surface : NULL, c ? c->surface : NULL, c ? c->egl : NULL)) return false;
    if (current && current != c && !unbound) bound_to(current, false);
    unbound = false;
    if (c) bound_to(c, true);
    return true;
}
static bool holds_lock(struct context *c) { return c->depth && pthread_equal(c->locker, pthread_self()); }

static bool make_surface(struct context *c, int width, int height) {
    int size[] = {EGL_WIDTH, width, EGL_HEIGHT, height, EGL_NONE};
    EGLSurface s = egl.CreatePbufferSurface(display, c->config, size);
    if (!s) return false;
    EGLSurface old = c->surface;
    c->surface = s;
    c->width = width;
    c->height = height;
    if (current == c && !unbound) egl.MakeCurrent(display, s, s, c->egl);
    if (old) egl.DestroySurface(display, old);
    return true;
}
static void take_size(struct context *c) {
    if (c->want_width != c->width || c->want_height != c->height) make_surface(c, c->want_width, c->want_height);
}

static int d_CGLCreateContext(struct format *f, struct context *share, struct context **out) {
    *out = NULL;
    if (!f) return BAD_PIXEL_FORMAT;
    if (!dx_gl_available()) return BAD_ALLOC;
    struct context *c = calloc(1, sizeof *c);
    if (!c) return BAD_ALLOC;
    c->refs = 1;
    c->config = config_for(f);
    egl.BindAPI(EGL_OPENGL_API); /* a per-thread setting */
    static const int legacy[] = {EGL_NONE};
    static const int core[] = {EGL_CONTEXT_MAJOR_VERSION, 4, EGL_CONTEXT_MINOR_VERSION, 1,
                               EGL_CONTEXT_OPENGL_PROFILE_MASK, EGL_CONTEXT_OPENGL_CORE_PROFILE_BIT,
                               EGL_CONTEXT_OPENGL_FORWARD_COMPATIBLE, 1, EGL_NONE};
    static const int core3[] = {EGL_CONTEXT_MAJOR_VERSION, 3, EGL_CONTEXT_MINOR_VERSION, 2,
                                EGL_CONTEXT_OPENGL_PROFILE_MASK, EGL_CONTEXT_OPENGL_CORE_PROFILE_BIT,
                                EGL_CONTEXT_OPENGL_FORWARD_COMPATIBLE, 1, EGL_NONE};
    if (c->config) {
        EGLContext shared = share ? share->egl : NULL;
        c->egl = egl.CreateContext(display, c->config, shared, f->profile == PROFILE_LEGACY ? legacy : core);
        if (!c->egl && f->profile == PROFILE_CORE_3) c->egl = egl.CreateContext(display, c->config, shared, core3);
    }
    c->want_width = c->want_height = 16; /* until it has a view */
    c->group = share ? share->group : calloc(1, sizeof *c->group);
    if (!c->group || !c->egl || !make_surface(c, 16, 16)) {
        if (c->egl) egl.DestroyContext(display, c->egl);
        if (!share) free(c->group);
        free(c);
        return BAD_ALLOC;
    }
    __atomic_add_fetch(&c->group->refs, 1, __ATOMIC_RELAXED);
    c->format = d_CGLRetainPixelFormat(f);
    pthread_mutexattr_t recursive;
    pthread_mutexattr_init(&recursive);
    pthread_mutexattr_settype(&recursive, PTHREAD_MUTEX_RECURSIVE);
    pthread_mutex_init(&c->lock, &recursive);
    pthread_mutexattr_destroy(&recursive);
    dx_gl_bind_all();
    *out = c;
    return NO_ERROR;
}
DX_FN(CGLCreateContext);

static int d_CGLSetCurrentContext(struct context *c) {
    if (c && holds_lock(c)) c->lent = true;
    if (c == current) {
        if (c && unbound && !bind(c)) return BAD_CONTEXT;
        if (c) take_size(c);
        return NO_ERROR;
    }
    if (!dx_gl_available()) return c ? BAD_CONTEXT : NO_ERROR;
    egl.BindAPI(EGL_OPENGL_API);
    if (!bind(c)) return BAD_CONTEXT;
    if (c) __atomic_add_fetch(&c->refs, 1, __ATOMIC_RELAXED);
    struct context *old = current;
    current = c;
    if (c) take_size(c);
    void d_CGLReleaseContext(struct context *);
    d_CGLReleaseContext(old);
    return NO_ERROR;
}
DX_FN(CGLSetCurrentContext);
static struct context *d_CGLGetCurrentContext(void) { return current; }
void *dx_gl_current(void) { return current; }
const void *dx_gl_group(const void *context) { return context ? ((const struct context *)context)->group : NULL; }
DX_FN(CGLGetCurrentContext);

static struct context *d_CGLRetainContext(struct context *c) {
    if (c) __atomic_add_fetch(&c->refs, 1, __ATOMIC_RELAXED);
    return c;
}
DX_FN(CGLRetainContext);
void d_CGLReleaseContext(struct context *c) {
    if (!c || __atomic_sub_fetch(&c->refs, 1, __ATOMIC_ACQ_REL)) return;
    bool last = !__atomic_sub_fetch(&c->group->refs, 1, __ATOMIC_ACQ_REL);
    dx_gl_surfaces_forget(c, last ? c->group : NULL);
    if (last) free(c->group);
    egl.DestroyContext(display, c->egl);
    egl.DestroySurface(display, c->surface);
    d_CGLReleasePixelFormat(c->format);
    pthread_mutex_destroy(&c->lock);
    free(c);
}
DX_FN(CGLReleaseContext);
static int d_CGLDestroyContext(struct context *c) {
    if (!c) return BAD_CONTEXT;
    if (c == current) d_CGLSetCurrentContext(NULL);
    d_CGLReleaseContext(c);
    return NO_ERROR;
}
DX_FN(CGLDestroyContext);
static unsigned d_CGLGetContextRetainCount(struct context *c) { return c ? (unsigned)c->refs : 0; }
DX_FN(CGLGetContextRetainCount);
static struct format *d_CGLGetPixelFormat(struct context *c) { return c ? c->format : NULL; }
DX_FN(CGLGetPixelFormat);
static void *d_CGLGetShareGroup(struct context *c) { return c; }
DX_FN(CGLGetShareGroup);
static int d_CGLLockContext(struct context *c) {
    if (!c) return BAD_CONTEXT;
    if (pthread_mutex_trylock(&c->lock)) {
        if (c == current) unbind(); /* its holder may need it */
        pthread_mutex_lock(&c->lock);
    }
    c->locker = pthread_self();
    if (!c->depth++) c->lent = false;
    if (c == current && unbound && bind(c)) c->lent = true;
    return NO_ERROR;
}
DX_FN(CGLLockContext);
static int d_CGLUnlockContext(struct context *c) {
    if (!c || !holds_lock(c)) return BAD_CONTEXT;
    if (c->depth == 1 && c->lent && c == current) unbind();
    c->depth--;
    pthread_mutex_unlock(&c->lock);
    return NO_ERROR;
}
DX_FN(CGLUnlockContext);

/* Around the wait of a run loop or a dispatch thread. */
void bitten_gl_sleep(int blocks) {
    slept = current && !unbound && !holds_lock(current) && (blocks || __atomic_load_n(&current->wanted, __ATOMIC_RELAXED));
    if (slept) unbind();
}
void bitten_gl_wake(void) {
    if (slept && current && unbound && !current->shared) bind(current);
    slept = false;
}
DX_EXPORT("__bn_gl_sleep", bitten_gl_sleep);
DX_EXPORT("__bn_gl_wake", bitten_gl_wake);

/* ---- showing a frame ---- */

/* For AppKit: who shows this context's frames, and how large they are. */
void bitten_cgl_set_presenter(struct context *c, presenter *present, void *info) {
    c->present = present;
    c->present_info = info;
}
DX_EXPORT("_bitten_cgl_set_presenter", bitten_cgl_set_presenter);
void bitten_cgl_set_size(struct context *c, int width, int height) {
    c->want_width = width > 0 ? width : 1;
    c->want_height = height > 0 ? height : 1;
    if (c == current) take_size(c);
}
DX_EXPORT("_bitten_cgl_set_size", bitten_cgl_set_size);

/* The surface's pixels, top row first, as 32-bit little-endian ARGB in
 * memory the caller frees. Leaves the program's OpenGL state as it was. */
static void *read_surface(struct context *c) {
    enum {
        READ_FRAMEBUFFER = 0x8CA8, READ_FRAMEBUFFER_BINDING = 0x8CAA, PIXEL_PACK_BUFFER = 0x88EB, PIXEL_PACK_BUFFER_BINDING = 0x88ED,
        PACK_SWAP_BYTES = 0x0D00, PACK_LSB_FIRST = 0x0D01, PACK_ROW_LENGTH = 0x0D02, PACK_SKIP_ROWS = 0x0D03,
        PACK_SKIP_PIXELS = 0x0D04, PACK_ALIGNMENT = 0x0D05, BGRA = 0x80E1, UNSIGNED_INT_8_8_8_8_REV = 0x8367,
    };
    static void (*get)(unsigned, int *), (*store)(unsigned, int), (*bind_framebuffer)(unsigned, unsigned),
        (*bind_buffer)(unsigned, unsigned), (*read)(int, int, int, int, unsigned, unsigned, void *);
    if (!read) {
        *(void **)&get = dx_gl_host("glGetIntegerv");
        *(void **)&store = dx_gl_host("glPixelStorei");
        *(void **)&bind_framebuffer = dx_gl_host("glBindFramebuffer");
        *(void **)&bind_buffer = dx_gl_host("glBindBuffer");
        *(void **)&read = dx_gl_host("glReadPixels");
    }
    size_t row = (size_t)c->width * 4;
    char *pixels = calloc((size_t)c->height, row), *swap = malloc(row);
    if (!pixels || !swap) {
        free(pixels);
        free(swap);
        return NULL;
    }
    static const unsigned pack[] = {PACK_SWAP_BYTES, PACK_LSB_FIRST, PACK_ROW_LENGTH, PACK_SKIP_ROWS, PACK_SKIP_PIXELS, PACK_ALIGNMENT};
    int framebuffer = 0, buffer = 0, packed[6];
    get(READ_FRAMEBUFFER_BINDING, &framebuffer);
    get(PIXEL_PACK_BUFFER_BINDING, &buffer);
    for (int i = 0; i < 6; i++) {
        get(pack[i], &packed[i]);
        store(pack[i], pack[i] == PACK_ALIGNMENT ? 4 : 0);
    }
    if (framebuffer) bind_framebuffer(READ_FRAMEBUFFER, 0);
    if (buffer) bind_buffer(PIXEL_PACK_BUFFER, 0);
    read(0, 0, c->width, c->height, BGRA, UNSIGNED_INT_8_8_8_8_REV, pixels);
    if (framebuffer) bind_framebuffer(READ_FRAMEBUFFER, (unsigned)framebuffer);
    if (buffer) bind_buffer(PIXEL_PACK_BUFFER, (unsigned)buffer);
    for (int i = 0; i < 6; i++) store(pack[i], packed[i]);
    for (int top = 0, bottom = c->height - 1; top < bottom; top++, bottom--) {
        memcpy(swap, pixels + (size_t)top * row, row);
        memcpy(pixels + (size_t)top * row, pixels + (size_t)bottom * row, row);
        memcpy(pixels + (size_t)bottom * row, swap, row);
    }
    free(swap);
    return pixels;
}
static int d_CGLFlushDrawable(struct context *c) {
    if (!c) return BAD_CONTEXT;
    if (c == current && !unbound) dx_gl_surfaces_flush();
    if (!c->present) return NO_ERROR;
    struct context *before = d_CGLRetainContext(current);
    bool switched = before != c || unbound, none = !before || unbound;
    if (switched && __atomic_load_n(&c->bound, __ATOMIC_RELAXED) && !pthread_equal(c->binder, pthread_self())) {
        d_CGLReleaseContext(before);
        return BAD_CONTEXT; /* another thread is drawing in it */
    }
    /* No take_size here: a new surface would lose the frame. */
    if (switched) egl.MakeCurrent(display, c->surface, c->surface, c->egl);
    void *pixels = read_surface(c);
    int width = c->width, height = c->height;
    if (switched) egl.MakeCurrent(display, none ? NULL : before->surface, none ? NULL : before->surface, none ? NULL : before->egl);
    d_CGLReleaseContext(before);
    if (pixels) c->present(c->present_info, pixels, width, height);
    return NO_ERROR;
}
DX_FN(CGLFlushDrawable);
static int d_CGLUpdateContext(struct context *c) {
    if (!c) return BAD_CONTEXT;
    if (c == current) take_size(c);
    return NO_ERROR;
}
DX_FN(CGLUpdateContext);
static int d_CGLClearDrawable(struct context *c) {
    if (!c) return BAD_CONTEXT;
    c->present = NULL;
    return NO_ERROR;
}
DX_FN(CGLClearDrawable);

/* ---- parameters ---- */
enum {
    CP_SWAP_INTERVAL = 222, CP_CLIENT_STORAGE = 226, CP_SURFACE_ORDER = 235, CP_SURFACE_OPACITY = 236, CP_BACKING_SIZE = 304,
    CP_RENDERER = 309, CP_GPU_VERTEX = 310, CP_GPU_FRAGMENT = 311, CP_HAS_DRAWABLE = 314,
};
static int parameter_slot(int p) {
    return p == CP_SWAP_INTERVAL ? 0 : p == CP_SURFACE_ORDER ? 1 : p == CP_SURFACE_OPACITY ? 2 : -1;
}
static int d_CGLSetParameter(struct context *c, int p, const int *value) {
    if (!c) return BAD_CONTEXT;
    int slot = parameter_slot(p);
    if (slot >= 0) c->parameters[slot] = *value;
    else if (p == CP_CLIENT_STORAGE) memcpy(&c->client, value, sizeof c->client);
    else if (p == CP_BACKING_SIZE) bitten_cgl_set_size(c, value[0], value[1]);
    return NO_ERROR;
}
DX_FN(CGLSetParameter);
static int d_CGLGetParameter(struct context *c, int p, int *value) {
    if (!c) return BAD_CONTEXT;
    int slot = parameter_slot(p);
    if (slot >= 0) *value = c->parameters[slot];
    else if (p == CP_CLIENT_STORAGE) memcpy(value, &c->client, sizeof c->client);
    else if (p == CP_BACKING_SIZE) value[0] = c->width, value[1] = c->height;
    else *value = p == CP_RENDERER ? RENDERER : p == CP_HAS_DRAWABLE ? c->present != NULL : p == CP_GPU_VERTEX || p == CP_GPU_FRAGMENT;
    return NO_ERROR;
}
DX_FN(CGLGetParameter);
static int d_CGLEnable(struct context *c, int what) {
    if (!c) return BAD_CONTEXT;
    if ((unsigned)what < 1024) c->enabled[what] = true;
    return NO_ERROR;
}
DX_FN(CGLEnable);
static int d_CGLDisable(struct context *c, int what) {
    if (!c) return BAD_CONTEXT;
    if ((unsigned)what < 1024) c->enabled[what] = false;
    return NO_ERROR;
}
DX_FN(CGLDisable);
static int d_CGLIsEnabled(struct context *c, int what, int *on) {
    if (!c) return BAD_CONTEXT;
    *on = (unsigned)what < 1024 && c->enabled[what];
    return NO_ERROR;
}
DX_FN(CGLIsEnabled);
static int d_CGLSetVirtualScreen(struct context *c, int screen) { return !c ? BAD_CONTEXT : screen ? BAD_VALUE : NO_ERROR; }
DX_FN(CGLSetVirtualScreen);
static int d_CGLGetVirtualScreen(struct context *c, int *screen) {
    *screen = 0;
    return c ? NO_ERROR : BAD_CONTEXT;
}
DX_FN(CGLGetVirtualScreen);
static int global_options[1024];
static int d_CGLSetGlobalOption(int option, const int *value) {
    if ((unsigned)option < 1024) global_options[option] = *value;
    return NO_ERROR;
}
DX_FN(CGLSetGlobalOption);
DX_EXPORT("_CGLSetOption", d_CGLSetGlobalOption);
static int d_CGLGetGlobalOption(int option, int *value) {
    *value = (unsigned)option < 1024 ? global_options[option] : 0;
    return NO_ERROR;
}
DX_FN(CGLGetGlobalOption);
DX_EXPORT("_CGLGetOption", d_CGLGetGlobalOption);
static void d_CGLGetVersion(int *major, int *minor) {
    *major = 1;
    *minor = 4;
}
DX_FN(CGLGetVersion);

/* ---- renderers: one ---- */
struct renderers { int count; };
static int d_CGLQueryRendererInfo(unsigned displays, struct renderers **out, int *count) {
    (void)displays;
    struct renderers *r = malloc(sizeof *r);
    if (!r) return BAD_ALLOC;
    r->count = dx_gl_available();
    *out = r;
    if (count) *count = r->count;
    return NO_ERROR;
}
DX_FN(CGLQueryRendererInfo);
static int d_CGLDestroyRendererInfo(struct renderers *r) {
    free(r);
    return NO_ERROR;
}
DX_FN(CGLDestroyRendererInfo);
static int d_CGLDescribeRenderer(struct renderers *r, int index, int property, int *value) {
    if (!r || index < 0 || index >= r->count) return BAD_VALUE;
    switch (property) {
    case 70: *value = RENDERER; break;
    case 128: *value = r->count; break;
    case 73: /* accelerated */
    case 74: case 76: case 80: case 81: case 84: *value = 1; break;
    case 120: *value = 1024 << 20; break; /* video memory, texture memory */
    case 121: *value = 1024 << 20; break;
    case 131: case 132: *value = 1024; break; /* the same in megabytes */
    case 133: *value = 0x410; break; /* GL 4.1 */
    default: *value = 0;
    }
    return NO_ERROR;
}
DX_FN(CGLDescribeRenderer);
static const char *d_CGLErrorString(int error) {
    static const char *const text[] = {
        "invalid pixel format attribute", "invalid renderer property", "invalid pixel format", "invalid renderer information",
        "invalid context", "invalid drawable", "invalid display", "invalid context state", "invalid numerical value",
        "invalid share context", "invalid enumerant", "invalid offscreen drawable", "invalid fullscreen drawable",
        "invalid window", "invalid memory address", "invalid code module", "invalid memory allocation", "invalid CoreGraphics connection",
    };
    if (!error) return "no error";
    return error >= 10000 && error < 10018 ? text[error - 10000] : "unknown error";
}
DX_FN(CGLErrorString);
