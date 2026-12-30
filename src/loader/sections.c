/* Work done section by section: thread-local variables and initializers. */
#define _GNU_SOURCE
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "loader_internal.h"

/* provided by thread.c / tlv.S */
unsigned long dx_tsd_key_alloc(void (*destructor)(void *));
void *dx_tlv_get_addr(struct tlv_descriptor *);

extern char **d_NXArgv;

/* ---- sections: TLV, initializers ------------------------------------- */

void dx_ldr_each_section(struct dx_image *img, section_cb cb, void *ctx) {
    struct mach_header_64 *mh = (void *)img->cmds;
    uint8_t *p = img->cmds + sizeof *mh;
    for (uint32_t i = 0; i < mh->ncmds; i++) {
        struct load_command *lc = (void *)p;
        if (lc->cmd == LC_SEGMENT_64) {
            struct segment_command_64 *sc = (void *)p;
            struct section_64 *sec = (void *)(sc + 1);
            for (uint32_t j = 0; j < sc->nsects; j++) cb(img, &sec[j], ctx);
        }
        p += lc->cmdsize;
    }
}

/* Find a section by name in the image's data segments (__DATA,
 * __DATA_CONST, __DATA_DIRTY). Returns its mapped address. */
struct section_query {
    const char *name;
    void *addr;
    size_t size;
};
static void section_query_cb(struct dx_image *img, struct section_64 *s, void *ctx) {
    struct section_query *q = ctx;
    /* Objective-C metadata is in __DATA*, Swift metadata (__swift5_*) in
     * __TEXT; the names queried are unique across both. */
    if (q->addr || (strncmp(s->segname, "__DATA", 6) && strncmp(s->segname, "__TEXT", 16)) ||
        strncmp(s->sectname, q->name, 16))
        return;
    q->addr = (void *)(s->addr + img->slide);
    q->size = s->size;
}
void *dx_image_section(const struct dx_image *img, const char *sect, size_t *size) {
    struct section_query q = {sect, NULL, 0};
    dx_ldr_each_section((struct dx_image *)img, section_query_cb, &q);
    if (size) *size = q.size;
    return q.addr;
}

void dx_ldr_tlv_scan_cb(struct dx_image *img, struct section_64 *s, void *ctx) {
    (void)ctx;
    uint32_t type = s->flags & SECTION_TYPE;
    if (type == S_THREAD_LOCAL_REGULAR || type == S_THREAD_LOCAL_ZEROFILL) {
        uintptr_t a = s->addr + img->slide;
        if (!img->tlv_size) {
            img->tlv_start = a;
            img->tlv_size = s->size;
        } else {
            uintptr_t lo = a < img->tlv_start ? a : img->tlv_start;
            uintptr_t hi = a + s->size > img->tlv_start + img->tlv_size
                               ? a + s->size
                               : img->tlv_start + img->tlv_size;
            img->tlv_start = lo;
            img->tlv_size = hi - lo;
        }
        img->has_tlv = 1;
    }
}

static void tlv_free(void *p) { free(p); }

void dx_ldr_tlv_desc_cb(struct dx_image *img, struct section_64 *s, void *ctx) {
    (void)ctx;
    if ((s->flags & SECTION_TYPE) != S_THREAD_LOCAL_VARIABLES) return;
    if (!img->tlv_key) img->tlv_key = dx_tsd_key_alloc(tlv_free);
    struct tlv_descriptor *d = (void *)(s->addr + img->slide);
    size_t n = s->size / sizeof *d;
    for (size_t i = 0; i < n; i++) {
        d[i].thunk = dx_tlv_get_addr;
        d[i].key = img->tlv_key;
    }
}

static struct dx_image *image_for_tlv_key(unsigned long key) {
    for (int i = 0; i < dx_ldr_nimages; i++)
        if (dx_ldr_images[i]->tlv_key == key) return dx_ldr_images[i];
    return NULL;
}

static void tlv_init_cb(struct dx_image *img, struct section_64 *s, void *ctx) {
    (void)ctx;
    if ((s->flags & SECTION_TYPE) != S_THREAD_LOCAL_INIT_FUNCTION_POINTERS) return;
    void (**fns)(void) = (void *)(s->addr + img->slide);
    for (size_t i = 0; i < s->size / 8; i++) fns[i]();
}

/* Slow path of the TLV thunk: first access on this thread. */
void *dx_tlv_allocate(struct tlv_descriptor *d) {
    struct dx_image *img = image_for_tlv_key(d->key);
    if (!img) dx_fatal("thread-local access with unknown key %lu", d->key);
    void *block = calloc(1, img->tlv_size ? img->tlv_size : 8);
    if (img->tlv_size) memcpy(block, (void *)img->tlv_start, img->tlv_size);
    dx_thread_self()->tsd[d->key] = block;
    dx_ldr_each_section(img, tlv_init_cb, NULL);
    return block;
}

struct program_vars {
    const void *mh;
    int *NXArgcPtr;
    char ***NXArgvPtr;
    char ***environPtr;
    const char **__prognamePtr;
};
extern int d_NXArgc;
extern char **d_NXArgv;
extern const char *d___progname;

static void init_cb(struct dx_image *img, struct section_64 *s, void *ctx) {
    (void)ctx;
    uint32_t type = s->flags & SECTION_TYPE;
    struct program_vars vars = {img->mh, &d_NXArgc, &d_NXArgv, &environ, &d___progname};
    typedef void (*init_fn)(int, char **, char **, const char **, struct program_vars *);
    if (type == S_MOD_INIT_FUNC_POINTERS) {
        init_fn *fns = (void *)(s->addr + img->slide);
        for (size_t i = 0; i < s->size / 8; i++) {
            DX_TRACE("init %s: %p", img->path, (void *)fns[i]);
            fns[i](dx_argc, dx_argv, environ, dx_ldr_apple_strings, &vars);
        }
    } else if (type == S_INIT_FUNC_OFFSETS) {
        uint32_t *offs = (void *)(s->addr + img->slide);
        for (size_t i = 0; i < s->size / 4; i++) {
            init_fn fn = (init_fn)((uintptr_t)img->mh + offs[i]);
            DX_TRACE("init %s: %p", img->path, (void *)fn);
            fn(dx_argc, dx_argv, environ, dx_ldr_apple_strings, &vars);
        }
    }
}

void dx_ldr_initialise(struct dx_image *img) {
    if (img->inited || img->visiting) return;
    img->visiting = 1;
    for (int i = 0; i < img->ndeps; i++)
        if (img->deps[i].img) dx_ldr_initialise(img->deps[i].img);
    for (int i = 0; i < img->nproviders; i++) dx_ldr_initialise(img->providers[i]);
    img->visiting = 0;
    if (img->inited) return;
    img->inited = 1;
    dx_ldr_each_section(img, init_cb, NULL);
}

void dx_run_initializers(void) {
    for (int i = 0; i < dx_ldr_nimages; i++) dx_ldr_initialise(dx_ldr_images[i]);
}
