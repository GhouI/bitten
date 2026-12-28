/* Boxes: heap storage for one value of a runtime type. */
#define _GNU_SOURCE
#include <pthread.h>
#include <stdlib.h>
#include <string.h>

#include "heap.h"

/* ---- boxes ------------------------------------------------------------------------------
 * swift_allocBox makes a heap box for a value of a runtime type (local
 * variables captured by closures, at -Onone and in generic code). Each boxed
 * type gets one box metadata, laid out as the ABI's generic box: heap
 * metadata header, kind, value offset, boxed type. */
typedef struct box_metadata {
    sw_heap_metadata_header header;
    uintptr_t kind; /* SW_KIND_HEAP_GENERIC_LOCAL_VARIABLE; the metadata address point */
    uint32_t offset;
    const sw_metadata *boxed;
    struct box_metadata *next;
} box_metadata;
static box_metadata *box_of(const sw_heap_object *o) {
    return (box_metadata *)((char *)o->metadata - offsetof(box_metadata, kind));
}

typedef struct {
    sw_heap_object *object;
    sw_opaque *value;
} sw_box_pair;

static size_t box_size(const box_metadata *b, size_t *align_mask) {
    const sw_vwt *v = b->boxed ? sw_vwt_of(b->boxed) : NULL;
    size_t am = v ? (v->flags & SW_VW_ALIGNMENT_MASK) : 7;
    if (am < 7) am = 7;
    *align_mask = am;
    return b->offset + (v ? v->size : 0);
}

/* BITTEN_TRACE_BOX=TypeName logs where boxes of types whose name contains
 * TypeName are allocated and freed (raw return addresses, newest first). */
static const char *trace_box_name;
static int trace_box_inited;
static void box_trace(const char *what, sw_heap_object *o, const sw_metadata *type) {
    if (!trace_box_inited) {
        trace_box_name = getenv("BITTEN_TRACE_BOX");
        trace_box_inited = 1;
    }
    if (!trace_box_name || !type) return;
    const char *name = sw_type_name(type, 1);
    if (!name || !strstr(name, trace_box_name)) return;
    char line[512];
    int n = snprintf(line, sizeof line, "bitten: box %s %p (%s):", what, (void *)o, name);
    void **fp = __builtin_frame_address(0);
    for (int i = 0; i < 10 && fp && n < (int)sizeof line - 20; i++) {
        void *ret = fp[1];
        n += snprintf(line + n, sizeof line - n, " %p", ret);
        void **next = fp[0];
        /* frames without frame pointers break the chain: stay on this stack */
        if (next <= fp || (char *)next - (char *)fp > (1 << 20)) break;
        fp = next;
    }
    fprintf(stderr, "%s\n", line);
}

static void box_destroy(void *obj) {
    sw_heap_object *o = obj;
    box_metadata *b = box_of(o);
    box_trace("freed", o, b->boxed);
    if (b->boxed) sw_vwt_of(b->boxed)->destroy((sw_opaque *)((char *)o + b->offset), b->boxed);
    d_swift_deallocObject(o, 0, 0);
}

#define BOX_BUCKETS 256
static box_metadata *box_table[BOX_BUCKETS];
static pthread_mutex_t box_lock = PTHREAD_MUTEX_INITIALIZER;

static const sw_metadata *box_metadata_for(const sw_metadata *type) {
    /* Box metadata is made once per type and never dropped: each thread
     * keeps what it used recently (existentials are boxed constantly), and
     * only a miss takes the lock. */
    static __thread box_metadata *recent[256];
    size_t r = ((uintptr_t)type >> 4) & 255;
    if (recent[r] && recent[r]->boxed == type) return (const sw_metadata *)&recent[r]->kind;
    size_t h = ((uintptr_t)type >> 4) % BOX_BUCKETS;
    pthread_mutex_lock(&box_lock);
    box_metadata *b = box_table[h];
    while (b && b->boxed != type) b = b->next;
    if (!b) {
        b = calloc(1, sizeof *b);
        b->header.destroy = box_destroy;
        b->header.vwt = &sw_vwt_native_object;
        b->kind = SW_KIND_HEAP_GENERIC_LOCAL_VARIABLE;
        size_t am = sw_vwt_of(type)->flags & SW_VW_ALIGNMENT_MASK;
        b->offset = (uint32_t)((sizeof(sw_heap_object) + am) & ~am);
        b->boxed = type;
        b->next = box_table[h];
        box_table[h] = b;
    }
    pthread_mutex_unlock(&box_lock);
    recent[r] = b;
    return (const sw_metadata *)&b->kind;
}

static sw_box_pair d_swift_allocBox(const sw_metadata *type) {
    const sw_metadata *m = box_metadata_for(type);
    box_metadata *b = (box_metadata *)((char *)m - offsetof(box_metadata, kind));
    size_t am, size = box_size(b, &am);
    sw_heap_object *o = sw_alloc_object(m, size, am);
    box_trace("made", o, type);
    return (sw_box_pair){o, (sw_opaque *)((char *)o + b->offset)};
}
DX_FN(swift_allocBox);

/* A box whose value was never initialised, or was already destroyed. */
static void d_swift_deallocBox(sw_heap_object *o) { d_swift_deallocObject(o, 0, 0); }
DX_FN(swift_deallocBox);

static sw_opaque *d_swift_projectBox(sw_heap_object *o) {
    /* boxes of empty types may be nil: any address will do for them */
    if (!o) return NULL;
    return (sw_opaque *)((char *)o + box_of(o)->offset);
}
DX_FN(swift_projectBox);

/* `buffer` is an existential buffer holding a reference to a box. Make sure
 * the box is not shared before it is written to (copy-on-write). */
static sw_box_pair d_swift_makeBoxUnique(sw_value_buffer *buffer, const sw_metadata *type, size_t align_mask) {
    sw_heap_object *box = buffer->w[0];
    size_t offset = (sizeof(sw_heap_object) + align_mask) & ~align_mask;
    sw_opaque *value = (sw_opaque *)((char *)box + offset);
    if (sw_unique(box)) return (sw_box_pair){box, value};
    sw_box_pair fresh = d_swift_allocBox(type);
    sw_vwt_of(type)->initializeWithCopy(fresh.value, value, type);
    buffer->w[0] = fresh.object;
    sw_release_n(box, 1);
    return fresh;
}
DX_FN(swift_makeBoxUnique);

/* One immortal box serves every value of an empty type. */
static struct {
    box_metadata md;
    sw_heap_object object;
} empty_box = {
    .md = {.header = {NULL, box_destroy, &sw_vwt_native_object},
           .kind = SW_KIND_HEAP_GENERIC_LOCAL_VARIABLE,
           .offset = sizeof(sw_heap_object)},
    .object = {(const sw_metadata *)&empty_box.md.kind, RC_IMMORTAL},
};
static sw_heap_object *d_swift_allocEmptyBox(void) { return &empty_box.object; }
DX_FN(swift_allocEmptyBox);

/* Fills the vtable slots of methods that were deleted (unavailable
 * initializers and the like): calling one is a bug in the program. */
static void d_swift_deletedMethodError(void) { dx_fatal("swift: fatal error: call of deleted method"); }
DX_FN(swift_deletedMethodError);
