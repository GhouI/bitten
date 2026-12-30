/* Runtime API: instance variables. */
#define _GNU_SOURCE
#include <malloc.h>
#include <string.h>

#include "runtime_internal.h"

static struct ivar *find_ivar(Class cls, const char *name) {
    for (Class c = cls; c; c = c->superclass) {
        REALIZED(c);
        struct ivar_list *l = RW(c)->ro->ivars;
        for (uint32_t i = 0; l && i < l->count; i++) {
            struct ivar *iv = (struct ivar *)((char *)&l->first + i * l->entsize);
            if (iv->name && !strcmp(iv->name, name)) return iv;
        }
    }
    return NULL;
}
static struct ivar *d_class_getInstanceVariable(Class cls, const char *name) {
    return cls && name ? find_ivar(cls, name) : NULL;
}
DX_FN(class_getInstanceVariable);
static const char *d_ivar_getName(struct ivar *iv) { return iv ? iv->name : NULL; }
DX_FN(ivar_getName);
static const char *d_ivar_getTypeEncoding(struct ivar *iv) { return iv ? iv->type : NULL; }
DX_FN(ivar_getTypeEncoding);
static ptrdiff_t d_ivar_getOffset(struct ivar *iv) { return iv && iv->offset ? *iv->offset : 0; }
DX_FN(ivar_getOffset);
static struct ivar **d_class_copyIvarList(Class cls, unsigned *count) {
    if (count) *count = 0;
    if (!cls) return NULL;
    REALIZED(cls);
    struct ivar_list *l = RW(cls)->ro->ivars;
    if (!l || !l->count) return NULL;
    struct ivar **out = dx_malloc((l->count + 1) * sizeof *out);
    for (uint32_t i = 0; i < l->count; i++) out[i] = (struct ivar *)((char *)&l->first + i * l->entsize);
    out[l->count] = NULL;
    if (count) *count = l->count;
    return out;
}
DX_FN(class_copyIvarList);
enum ivar_ownership { IVAR_UNKNOWN, IVAR_UNRETAINED, IVAR_STRONG, IVAR_WEAK };

/* An Objective-C 2.0 ivar layout is a NUL-terminated byte stream describing
 * pointer-sized slots starting from the declaring class's aligned instance
 * start. Each byte's high nibble skips unowned slots and low nibble marks
 * owned (strong or weak) slots. */
static int layout_marks(const uint8_t *layout, size_t slot) {
    if (!layout) return 0;
    for (unsigned char run; (run = *layout++) != 0;) {
        size_t skip = run >> 4, scan = run & 15;
        if (slot < skip) return 0;
        slot -= skip;
        if (slot < scan) return 1;
        slot -= scan;
    }
    return 0;
}

static enum ivar_ownership ownership_for_ivar(Class cls, struct ivar *iv) {
    if (!cls || !iv || !iv->offset) return IVAR_UNRETAINED;
    for (Class c = cls; c; c = c->superclass) {
        REALIZED(c);
        struct class_rw *rw = RW(c);
        const struct class_ro *ro = rw->ro;
        struct ivar_list *list = ro->ivars;
        for (uint32_t i = 0; list && i < list->count; i++) {
            struct ivar *entry = (struct ivar *)((char *)&list->first + i * list->entsize);
            if (entry != iv) continue;
            if (iv->size < sizeof(void *)) return IVAR_UNRETAINED;
            size_t slide = rw->instance_size > ro->instance_size
                               ? (size_t)(rw->instance_size - ro->instance_size)
                               : 0;
            size_t start = ((size_t)ro->instance_start + slide + sizeof(void *) - 1) & ~(sizeof(void *) - 1);
            if (*iv->offset < 0 || (size_t)*iv->offset < start)
                return (ro->flags & RO_IS_ARR) ? IVAR_UNRETAINED : IVAR_UNKNOWN;
            size_t displacement = (size_t)*iv->offset - start;
            if (displacement % sizeof(void *)) return IVAR_UNRETAINED;
            size_t slot = displacement / sizeof(void *);
            if (layout_marks(ro->ivar_layout, slot)) return IVAR_STRONG;
            if (layout_marks(ro->weak_ivar_layout, slot)) return IVAR_WEAK;
            return (ro->flags & RO_IS_ARR) ? IVAR_UNRETAINED : IVAR_UNKNOWN;
        }
    }
    return IVAR_UNRETAINED;
}

static id d_object_getIvar(id obj, struct ivar *iv) {
    if (!obj || !iv || !iv->offset) return NULL;
    id *slot = (id *)((char *)obj + *iv->offset);
    if (ownership_for_ivar(objc_class_of(obj), iv) == IVAR_WEAK)
        return dx_objc_autorelease(dx_objc_load_weak_retained((void **)slot));
    return *slot;
}
DX_FN(object_getIvar);

static void object_set_ivar_impl(id obj, struct ivar *iv, id value, int assume_strong) {
    if (!obj || !iv || !iv->offset) return;
    id *slot = (id *)((char *)obj + *iv->offset);
    enum ivar_ownership ownership = ownership_for_ivar(objc_class_of(obj), iv);
    if (ownership == IVAR_UNKNOWN) ownership = assume_strong ? IVAR_STRONG : IVAR_UNRETAINED;
    if (ownership == IVAR_WEAK) {
        dx_objc_store_weak((void **)slot, value);
    } else if (ownership == IVAR_STRONG) {
        id previous = *slot;
        if (previous == value) return;
        dx_objc_retain(value);
        *slot = value;
        dx_objc_release(previous);
    } else {
        *slot = value;
    }
}
static void d_object_setIvar(id obj, struct ivar *iv, id value) {
    object_set_ivar_impl(obj, iv, value, 0);
}
DX_FN(object_setIvar);
static void d_object_setIvarWithStrongDefault(id obj, struct ivar *iv, id value) {
    object_set_ivar_impl(obj, iv, value, 1);
}
DX_FN(object_setIvarWithStrongDefault);
static void *d_object_getIndexedIvars(id obj) {
    if (!obj) return NULL;
    Class c = objc_class_of(obj);
    return (char *)obj + ((RW(c)->instance_size + 7) & ~7u);
}
DX_FN(object_getIndexedIvars);
static struct ivar *d_object_getInstanceVariable(id obj, const char *name, void **out) {
    if (!obj || !name) {
        if (out) *out = NULL;
        return NULL;
    }
    struct ivar *iv = find_ivar(objc_class_of(obj), name);
    if (out) *out = iv ? d_object_getIvar(obj, iv) : NULL;
    return iv;
}
DX_FN(object_getInstanceVariable);
static struct ivar *d_object_setInstanceVariable(id obj, const char *name, void *value) {
    if (!obj || !name) return NULL;
    struct ivar *iv = find_ivar(objc_class_of(obj), name);
    if (iv) object_set_ivar_impl(obj, iv, (id)value, 0);
    return iv;
}
DX_FN(object_setInstanceVariable);
static struct ivar *d_object_setInstanceVariableWithStrongDefault(id obj, const char *name, void *value) {
    if (!obj || !name) return NULL;
    struct ivar *iv = find_ivar(objc_class_of(obj), name);
    if (iv) object_set_ivar_impl(obj, iv, (id)value, 1);
    return iv;
}
DX_FN(object_setInstanceVariableWithStrongDefault);

/* class_addIvar: only before objc_registerClassPair */
static char d_class_addIvar(Class cls, const char *name, size_t size, uint8_t align_log2, const char *types) {
    if (!cls || !name) return 0;
    struct class_rw *rw = RW(cls);
    if (!(rw->flags & RW_DYNAMIC) || (rw->flags & RW_REGISTERED) || find_ivar(cls, name)) return 0;
    struct class_ro *ro = (struct class_ro *)rw->ro;
    uint32_t n = ro->ivars ? ro->ivars->count : 0;
    struct ivar_list *nl = calloc(1, sizeof(uint32_t) * 2 + (n + 1) * sizeof(struct ivar));
    nl->entsize = sizeof(struct ivar);
    nl->count = n + 1;
    if (n) memcpy(&nl->first, &ro->ivars->first, n * sizeof(struct ivar));
    struct ivar *iv = &nl->first + n;
    size_t align = (size_t)1 << align_log2;
    uint32_t off = (uint32_t)((rw->instance_size + align - 1) & ~(align - 1));
    int32_t *slot = malloc(sizeof *slot);
    *slot = (int32_t)off;
    iv->offset = slot;
    iv->name = strdup(name);
    iv->type = strdup(types ? types : "");
    iv->alignment_raw = align_log2;
    iv->size = (uint32_t)size;
    ro->ivars = nl;
    ro->instance_size = rw->instance_size = off + (uint32_t)size;
    return 1;
}
DX_FN(class_addIvar);
