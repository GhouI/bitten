/* The gl functions: the host's, and the few of Apple's own that are other
 * names for standard ones. */
#include <dlfcn.h>
#include <pthread.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

#include "dx.h"
#include "opengl.h"

/* What a function the host lacks does: nothing, and returns 0. */
long dx_gl_missing(void) { return 0; }

#define GL(name)                 \
    extern void bitten_##name(void); \
    DX_EXPORT("_" #name, bitten_##name);
#include "names.h"
#undef GL

extern void *bitten_gl_slots[];
static const char *const gl_names[] = {
#define GL(name) #name,
#include "names.h"
#undef GL
};

static void bind_all(void) {
    for (size_t i = 0; i < sizeof gl_names / sizeof *gl_names; i++) {
        void *f = dx_gl_host(gl_names[i]);
        if (f) bitten_gl_slots[i] = f;
    }
}
void dx_gl_bind_all(void) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, bind_all);
}

/* ---- Apple's extensions ---- */
#define ALIAS(apple, name) DX_EXPORT("_" #apple, bitten_##name)
ALIAS(glBindVertexArrayAPPLE, glBindVertexArray);
ALIAS(glDeleteVertexArraysAPPLE, glDeleteVertexArrays);
ALIAS(glGenVertexArraysAPPLE, glGenVertexArrays);
ALIAS(glIsVertexArrayAPPLE, glIsVertexArray);
ALIAS(glFlushMappedBufferRangeAPPLE, glFlushMappedBufferRange);
ALIAS(glFlushRenderAPPLE, glFlush);
ALIAS(glFinishRenderAPPLE, glFinish);
ALIAS(glSwapAPPLE, glFlush);

/* Hints about memory, which the host manages by itself. */
static void d_hint(void) {}
DX_EXPORT("_glBufferParameteriAPPLE", d_hint);
DX_EXPORT("_glTextureRangeAPPLE", d_hint);
DX_EXPORT("_glVertexArrayRangeAPPLE", d_hint);
DX_EXPORT("_glFlushVertexArrayRangeAPPLE", d_hint);
DX_EXPORT("_glVertexArrayParameteriAPPLE", d_hint);
static unsigned d_purge(unsigned type, unsigned name, unsigned option) {
    (void)type, (void)name;
    return option;
}
DX_EXPORT("_glObjectPurgeableAPPLE", d_purge);
DX_EXPORT("_glObjectUnpurgeableAPPLE", d_purge);

/* Fences, each finished as soon as anyone asks. */
static void d_glGenFencesAPPLE(int n, unsigned *fences) {
    static unsigned last;
    while (n-- > 0) *fences++ = __atomic_add_fetch(&last, 1, __ATOMIC_RELAXED);
}
DX_FN(glGenFencesAPPLE);
DX_EXPORT("_glDeleteFencesAPPLE", d_hint);
DX_EXPORT("_glSetFenceAPPLE", d_hint);
static unsigned char d_glIsFenceAPPLE(unsigned fence) { return fence != 0; }
DX_FN(glIsFenceAPPLE);
static unsigned char d_glTestFenceAPPLE(unsigned fence) {
    (void)fence;
    bitten_glFinish();
    return 1;
}
DX_FN(glTestFenceAPPLE);
static unsigned char d_glTestObjectAPPLE(unsigned type, unsigned name) {
    (void)type;
    return d_glTestFenceAPPLE(name);
}
DX_FN(glTestObjectAPPLE);
ALIAS(glFinishFenceAPPLE, glFinish);
ALIAS(glFinishObjectAPPLE, glFinish);
