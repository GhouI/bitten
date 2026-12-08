/* Read the Itanium class RTTI shipped in Mach-O objects. No host C++ layout
 * dependency: the guest's class hierarchy determines dynamic_cast results. */
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

#include "dx.h"

extern void *d_si_typeinfo_vtable[8];
static void *class_typeinfo_vtable[8];
static void *vmi_typeinfo_vtable[8];
DX_EXPORT("__ZTVN10__cxxabiv117__class_type_infoE", class_typeinfo_vtable);
DX_EXPORT("__ZTVN10__cxxabiv121__vmi_class_type_infoE", vmi_typeinfo_vtable);

struct class_type {
    const void *vptr;
    uintptr_t name;
};
struct single_base_class {
    struct class_type type;
    const struct class_type *base;
};
struct base_type {
    const struct class_type *type;
    intptr_t offset_flags;
};
struct multiple_base_class {
    struct class_type type;
    unsigned flags;
    unsigned count;
    struct base_type bases[];
};

enum { base_virtual = 1, base_public = 2, base_offset_shift = 8, max_depth = 128 };

static bool same_type(const struct class_type *a, const struct class_type *b) {
    if (a == b) return true;
    if (!a || !b) return false;
    /* Apple libc++ may mark non-unique RTTI names in the high pointer bit. */
    uintptr_t name_mask = UINTPTR_MAX >> 1;
    const char *an = (const char *)(a->name & name_mask);
    const char *bn = (const char *)(b->name & name_mask);
    return an && bn && !strcmp(an, bn);
}

typedef bool (*visit_fn)(const struct class_type *, const char *, bool, void *);

static bool visit_bases(const struct class_type *t, const char *object, bool public_path,
                        unsigned depth, unsigned *budget, visit_fn visit, void *arg) {
    if (!t || !*budget || depth == max_depth) return false;
    --*budget;
    if (!visit(t, object, public_path, arg)) return false;
    if (t->vptr == &d_si_typeinfo_vtable[2]) {
        const struct single_base_class *single = (const void *)t;
        return visit_bases(single->base, object, public_path, depth + 1, budget, visit, arg);
    }
    if (t->vptr == &vmi_typeinfo_vtable[2]) {
        const struct multiple_base_class *multi = (const void *)t;
        for (unsigned i = 0; i < multi->count; i++) {
            const struct base_type *base = &multi->bases[i];
            ptrdiff_t offset = base->offset_flags >> base_offset_shift;
            if (base->offset_flags & base_virtual) {
                const char *vtable = *(const char *const *)object;
                offset = *(const ptrdiff_t *)(vtable + offset);
            }
            bool accessible = public_path && (base->offset_flags & base_public);
            if (!visit_bases(base->type, object + offset, accessible, depth + 1, budget, visit, arg))
                return false;
        }
    }
    return true;
}

struct source {
    const struct class_type *type;
    const char *object;
    bool found;
};

static bool find_public_source(const struct class_type *t, const char *object, bool public_path,
                               void *arg) {
    struct source *source = arg;
    if (public_path && object == source->object && same_type(t, source->type)) {
        source->found = true;
        return false;
    }
    return true;
}

struct match {
    const char *object;
    bool ambiguous;
    bool is_public;
};
static void record_match(struct match *m, const char *object, bool accessible) {
    if (!m->object) m->object = object;
    if (m->object != object) m->ambiguous = true;
    else m->is_public |= accessible;
}

struct cast_query {
    struct source source;
    const struct class_type *to;
    struct match down, cross;
    unsigned *budget;
};

static bool visit_cast(const struct class_type *t, const char *object, bool public_path, void *arg) {
    struct cast_query *q = arg;
    if (public_path && object == q->source.object && same_type(t, q->source.type))
        q->source.found = true;
    if (!same_type(t, q->to)) return true;

    record_match(&q->cross, object, public_path);
    struct source nested = q->source;
    nested.found = false;
    visit_bases(t, object, true, 0, q->budget, find_public_source, &nested);
    if (nested.found) record_match(&q->down, object, true);
    return true;
}

static const void *d_dynamic_cast(const char *object, const struct class_type *from,
                                 const struct class_type *to, ptrdiff_t source_to_dest_hint) {
    (void)source_to_dest_hint; /* Optional optimizer hint, not a correctness input. */
    if (!object) return NULL;
    const uintptr_t *vtable = *(const uintptr_t *const *)object;
    const char *complete = object + (ptrdiff_t)vtable[-2];
    const struct class_type *dynamic_type = (const void *)vtable[-1];

    unsigned budget = 1u << 18;
    struct cast_query query = { .source = { from, object, false }, .to = to, .budget = &budget };
    if (!visit_bases(dynamic_type, complete, true, 0, &budget, visit_cast, &query)) return NULL;
    if (query.down.object && !query.down.ambiguous) return query.down.object;
    if (query.source.found && query.cross.is_public && !query.cross.ambiguous)
        return query.cross.object;
    return NULL;
}
DX_EXPORT("___dynamic_cast", d_dynamic_cast);
