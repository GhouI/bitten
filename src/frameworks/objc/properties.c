/* What synthesized property accessors call. */
#define _GNU_SOURCE
#include <string.h>

#include "arc_internal.h"

pthread_mutex_t dx_objc_prop_locks[PROP_LOCKS];
static pthread_mutex_t *prop_lock(void *slot) { return &dx_objc_prop_locks[((uintptr_t)slot >> 4) % PROP_LOCKS]; }

static id d_objc_getProperty(id self, SEL _cmd, ptrdiff_t offset, char atomic) {
    (void)_cmd;
    id *slot = (id *)((char *)self + offset);
    if (!atomic) return *slot;
    pthread_mutex_lock(prop_lock(slot));
    id value = d_objc_retain(*slot);
    pthread_mutex_unlock(prop_lock(slot));
    return d_objc_autorelease(value);
}
DX_FN(objc_getProperty);

static void set_property(id self, ptrdiff_t offset, id value, int atomic, int copy) {
    id *slot = (id *)((char *)self + offset);
    id keep;
    if (copy == 1) keep = value ? MSG(id, id, SEL, void *)(value, SEL_copyWithZone, NULL) : NULL;
    else if (copy == 2) keep = value ? MSG(id, id, SEL, void *)(value, SEL_mutableCopyWithZone, NULL) : NULL;
    else {
        if (*slot == value) return;
        keep = d_objc_retain(value);
    }
    id old;
    if (atomic) {
        pthread_mutex_lock(prop_lock(slot));
        old = *slot;
        *slot = keep;
        pthread_mutex_unlock(prop_lock(slot));
    } else {
        old = *slot;
        *slot = keep;
    }
    d_objc_release(old);
}
static void d_objc_setProperty(id self, SEL _cmd, ptrdiff_t offset, id value, char atomic, signed char copy) {
    (void)_cmd;
    set_property(self, offset, value, atomic, copy);
}
DX_FN(objc_setProperty);
static void d_objc_setProperty_atomic(id self, SEL _cmd, id value, ptrdiff_t offset) { (void)_cmd; set_property(self, offset, value, 1, 0); }
DX_FN(objc_setProperty_atomic);
static void d_objc_setProperty_nonatomic(id self, SEL _cmd, id value, ptrdiff_t offset) { (void)_cmd; set_property(self, offset, value, 0, 0); }
DX_FN(objc_setProperty_nonatomic);
static void d_objc_setProperty_atomic_copy(id self, SEL _cmd, id value, ptrdiff_t offset) { (void)_cmd; set_property(self, offset, value, 1, 1); }
DX_FN(objc_setProperty_atomic_copy);
static void d_objc_setProperty_nonatomic_copy(id self, SEL _cmd, id value, ptrdiff_t offset) { (void)_cmd; set_property(self, offset, value, 0, 1); }
DX_FN(objc_setProperty_nonatomic_copy);
/* Both ends of a copy are locked, always in the same order. */
static void lock_pair(const void *dest, const void *src, int (*with)(pthread_mutex_t *)) {
    pthread_mutex_t *a = prop_lock((void *)src), *b = prop_lock((void *)dest);
    with(a < b ? a : b);
    if (a != b) with(a < b ? b : a);
}
static void d_objc_copyStruct(void *dest, const void *src, ptrdiff_t size, char atomic, char strong) {
    (void)strong;
    if (atomic) lock_pair(dest, src, pthread_mutex_lock);
    memmove(dest, src, (size_t)size);
    if (atomic) lock_pair(dest, src, pthread_mutex_unlock);
}
DX_FN(objc_copyStruct);
/* A C++ object is copied by its own code. */
static void d_objc_copyCppObjectAtomic(void *dest, const void *src, void (*copy)(void *, const void *)) {
    lock_pair(dest, src, pthread_mutex_lock);
    copy(dest, src);
    lock_pair(dest, src, pthread_mutex_unlock);
}
DX_FN(objc_copyCppObjectAtomic);
