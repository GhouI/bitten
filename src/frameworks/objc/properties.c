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
static void d_objc_copyStruct(void *dest, const void *src, ptrdiff_t size, char atomic, char strong) {
    (void)strong;
    if (atomic) {
        pthread_mutex_t *l1 = prop_lock((void *)src), *l2 = prop_lock(dest);
        if (l1 == l2) {
            pthread_mutex_lock(l1);
            memmove(dest, src, (size_t)size);
            pthread_mutex_unlock(l1);
        } else {
            if (l1 > l2) { pthread_mutex_t *tmp = l1; l1 = l2; l2 = tmp; }
            pthread_mutex_lock(l1);
            pthread_mutex_lock(l2);
            memmove(dest, src, (size_t)size);
            pthread_mutex_unlock(l2);
            pthread_mutex_unlock(l1);
        }
        return;
    }
    memmove(dest, src, (size_t)size);
}
DX_FN(objc_copyStruct);
