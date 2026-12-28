/* Value witnesses and metadata of the builtin reference types and of thick
 * closures. */
#define _GNU_SOURCE
#include <string.h>

#include "heap.h"

/* ---- value witnesses of the builtin reference types -------------------------------------
 * Builtin.NativeObject ($sBoWV), Builtin.UnknownObject ($sBOWV) and
 * Builtin.BridgeObject ($sBbWV), the tables swiftc uses for class references
 * and class-constrained existentials. Each is a single strong pointer whose extra inhabitants are the even values below 4 GiB (the
 * zero page Darwin reserves on x86-64); odd values are Objective-C tagged
 * pointers, so they stay valid. This matches what swiftc inlines. */
static unsigned pointer_get_enum_tag(const sw_opaque *v, unsigned empty_cases, const sw_metadata *self) {
    if (!empty_cases) return 0;
    uint64_t p;
    memcpy(&p, v, 8);
    if (p & 0xFFFFFFFF00000001ull) return 0;
    return (unsigned)(p >> 1) + 1;
}
static void pointer_store_enum_tag(sw_opaque *v, unsigned which, unsigned empty_cases, const sw_metadata *self) {
    if (!which) return; /* the payload is already in place */
    uint64_t p = (uint64_t)(which - 1) << 1;
    memcpy(v, &p, 8);
}

#define REF_VWT(prefix, retain, release)                                                                \
    static sw_opaque *prefix##_init_buffer(sw_value_buffer *d, sw_value_buffer *s, const sw_metadata *m) { \
        d->w[0] = retain(s->w[0]);                                                                     \
        return (sw_opaque *)d;                                                                         \
    }                                                                                                  \
    static void prefix##_destroy(sw_opaque *o, const sw_metadata *m) { release(*(void **)o); }        \
    static sw_opaque *prefix##_init_copy(sw_opaque *d, sw_opaque *s, const sw_metadata *m) {          \
        *(void **)d = retain(*(void **)s);                                                             \
        return d;                                                                                      \
    }                                                                                                  \
    static sw_opaque *prefix##_assign_copy(sw_opaque *d, sw_opaque *s, const sw_metadata *m) {        \
        void *old = *(void **)d;                                                                       \
        *(void **)d = retain(*(void **)s);                                                             \
        release(old);                                                                                  \
        return d;                                                                                      \
    }                                                                                                  \
    static sw_opaque *prefix##_init_take(sw_opaque *d, sw_opaque *s, const sw_metadata *m) {          \
        *(void **)d = *(void **)s;                                                                     \
        return d;                                                                                      \
    }                                                                                                  \
    static sw_opaque *prefix##_assign_take(sw_opaque *d, sw_opaque *s, const sw_metadata *m) {        \
        void *old = *(void **)d;                                                                       \
        *(void **)d = *(void **)s;                                                                     \
        release(old);                                                                                  \
        return d;                                                                                      \
    }
#define REF_VWT_INIT(prefix)                                                                          \
    {                                                                                                  \
        prefix##_init_buffer, prefix##_destroy, prefix##_init_copy, prefix##_assign_copy,             \
            prefix##_init_take, prefix##_assign_take, pointer_get_enum_tag,                            \
            pointer_store_enum_tag, 8, 8, 7 | SW_VW_IS_NON_POD, 0x7FFFFFFF                          \
    }

static void *native_retain(void *o) { return sw_retain(o); }
static void native_release(void *o) { sw_release_n(o, 1); }
REF_VWT(native, native_retain, native_release)
REF_VWT(unknown, sw_unknown_retain, sw_unknown_release)
REF_VWT(bridge, sw_bridge_retain, sw_bridge_release)
const sw_vwt sw_vwt_native_object = REF_VWT_INIT(native);
const sw_vwt sw_vwt_unknown_object = REF_VWT_INIT(unknown);
const sw_vwt sw_vwt_bridge_object = REF_VWT_INIT(bridge);
DX_EXPORT("_$sBoWV", &sw_vwt_native_object);
DX_EXPORT("_$sBOWV", &sw_vwt_unknown_object);
DX_EXPORT("_$sBbWV", &sw_vwt_bridge_object);
/* Their metadata ({value witnesses, kind}; the address point is the second
 * word), which the runtime needs when a generic type has a field of one of
 * these types, e.g. _BridgeStorage's Builtin.BridgeObject. */
static const struct { const sw_vwt *vwt; uintptr_t kind; }
    md_native_object = {&sw_vwt_native_object, SW_KIND_OPAQUE},
    md_unknown_object = {&sw_vwt_unknown_object, SW_KIND_OPAQUE},
    md_bridge_object = {&sw_vwt_bridge_object, SW_KIND_OPAQUE};
DX_EXPORT("_$sBoN", &md_native_object);
DX_EXPORT("_$sBON", &md_unknown_object);
DX_EXPORT("_$sBbN", &md_bridge_object);

/* () -> () ($syycWV), the table swiftc uses for any thick closure value:
 * a function pointer and a (nullable) native context. A function pointer
 * has no alignment bits to spare, so its extra inhabitants are simply the
 * values below 4 GiB. */
typedef struct {
    void *fn;
    sw_heap_object *ctx;
} closure;
static sw_opaque *closure_init_buffer(sw_value_buffer *d, sw_value_buffer *s, const sw_metadata *m) {
    d->w[0] = s->w[0];
    d->w[1] = sw_retain(s->w[1]);
    return (sw_opaque *)d;
}
static void closure_destroy(sw_opaque *o, const sw_metadata *m) { sw_release(((closure *)o)->ctx); }
static sw_opaque *closure_init_copy(sw_opaque *d, sw_opaque *s, const sw_metadata *m) {
    *(closure *)d = *(closure *)s;
    sw_retain(((closure *)d)->ctx);
    return d;
}
static sw_opaque *closure_assign_copy(sw_opaque *d, sw_opaque *s, const sw_metadata *m) {
    sw_heap_object *old = ((closure *)d)->ctx;
    *(closure *)d = *(closure *)s;
    sw_retain(((closure *)d)->ctx);
    sw_release(old);
    return d;
}
static sw_opaque *closure_init_take(sw_opaque *d, sw_opaque *s, const sw_metadata *m) {
    *(closure *)d = *(closure *)s;
    return d;
}
static sw_opaque *closure_assign_take(sw_opaque *d, sw_opaque *s, const sw_metadata *m) {
    sw_heap_object *old = ((closure *)d)->ctx;
    *(closure *)d = *(closure *)s;
    sw_release(old);
    return d;
}
static unsigned closure_get_enum_tag(const sw_opaque *v, unsigned empty_cases, const sw_metadata *m) {
    uint64_t fn = (uint64_t)((const closure *)v)->fn;
    if (!empty_cases || fn > 0xFFFFFFFEull) return 0;
    return (unsigned)fn + 1;
}
static void closure_store_enum_tag(sw_opaque *v, unsigned which, unsigned empty_cases, const sw_metadata *m) {
    if (which) ((closure *)v)->fn = (void *)(uintptr_t)(which - 1);
}
const sw_vwt sw_vwt_thick_closure = {
    closure_init_buffer, closure_destroy, closure_init_copy, closure_assign_copy, closure_init_take,
    closure_assign_take, closure_get_enum_tag, closure_store_enum_tag, 16, 16, 7 | SW_VW_IS_NON_POD, 0x7FFFFFFF,
};
DX_EXPORT("_$syycWV", &sw_vwt_thick_closure);
