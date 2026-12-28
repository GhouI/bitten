/* Shared by heap.c, weak.c, reference_witnesses.c, boxes.c and once.c. */
#ifndef BITTEN_HEAP_H
#define BITTEN_HEAP_H
#include "dx_objc.h"
#include "swift_internal.h"

#define RC_UNOWNED_MASK 0xFFFFFFFFull
#define RC_DEINITING (1ull << 32)
#define RC_HAS_WEAK (1ull << 33)

#define RC_IMMORTAL (~0ull)                 /* what swift_initStaticObject stores */

static inline int rc_immortal(uint64_t w) { return (w & RC_UNOWNED_MASK) == RC_UNOWNED_MASK; }

/* Pointers with the sign bit set are never heap objects on x86-64 (Apple's
 * runtime makes the same check), and NULL is a no-op everywhere. */
static inline int valid(const void *p) { return (intptr_t)p > 0; }

static inline uint64_t rc_load(const sw_heap_object *o) {
    return __atomic_load_n(&o->refcounts, __ATOMIC_RELAXED);
}
static inline int rc_cas(sw_heap_object *o, uint64_t *old, uint64_t new) {
    return __atomic_compare_exchange_n(&o->refcounts, old, new, 1, __ATOMIC_ACQ_REL, __ATOMIC_RELAXED);
}

/* heap.c */
void d_swift_deallocObject(sw_heap_object *o, size_t size, size_t align_mask);
int sw_unique(const sw_heap_object *o);

/* weak.c */
void sw_weak_object_deiniting(sw_heap_object *o);

/* once.c */
void d_swift_once(uintptr_t *predicate, void (*fn)(void *), void *ctx);

#endif
