/* Itanium C++ ABI __dynamic_cast over guest Mach-O RTTI metadata.
 * Traverses __class_type_info, __si_class_type_info, and __vmi_class_type_info
 * graphs directly without host C++ runtime dependencies. */
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

#include "cxx_internal.h"

enum { DX_CAST_MAX_DEPTH = 128, DX_CAST_VISIT_BUDGET = 1u << 18 };

static bool same_type(const struct dx_type_info *a, const struct dx_type_info *b) {
    if (a == b) return true;
    if (!a || !b) return false;
    /* Apple libc++ may mark non-unique RTTI names in the high pointer bit. */
    uintptr_t name_mask = UINTPTR_MAX >> 1;
    const char *an = (const char *)(a->name & name_mask);
    const char *bn = (const char *)(b->name & name_mask);
    if (!an || !bn) return false;
    if (an == bn) return true;
    /* Leading '*' marks internal-linkage types that only match by identity. */
    if (an[0] == '*' || bn[0] == '*') return false;
    return strcmp(an, bn) == 0;
}

typedef bool (*visit_fn)(const struct dx_type_info *, const char *, bool, void *);

static bool visit_bases(const struct dx_type_info *t, const char *object, bool public_path,
                        unsigned depth, unsigned *budget, visit_fn visit, void *arg) {
    if (!t || !*budget || depth == DX_CAST_MAX_DEPTH) return false;
    --*budget;
    if (!visit(t, object, public_path, arg)) return false;
    if (t->vptr == &dx_cxx_si_typeinfo_vtable[2]) {
        const struct dx_si_type_info *single = (const void *)t;
        return visit_bases(single->parent, object, public_path, depth + 1, budget, visit, arg);
    }
    if (t->vptr == &dx_cxx_vmi_typeinfo_vtable[2]) {
        const struct dx_vmi_type_info *multi = (const void *)t;
        for (unsigned i = 0; i < multi->count; i++) {
            const struct dx_vmi_base_info *base = &multi->bases[i];
            ptrdiff_t offset = base->offset_flags >> DX_VMI_OFFSET_SHIFT;
            if (base->offset_flags & DX_VMI_BASE_VIRTUAL) {
                const char *vtable = *(const char *const *)object;
                if (!vtable) return false;
                offset = *(const ptrdiff_t *)(vtable + offset);
            }
            bool accessible = public_path && (base->offset_flags & DX_VMI_BASE_PUBLIC);
            if (!visit_bases(base->type, object + offset, accessible, depth + 1, budget, visit, arg))
                return false;
        }
    }
    return true;
}

struct cast_source {
    const struct dx_type_info *type;
    const char *object;
    bool found;
};

static bool find_public_source(const struct dx_type_info *t, const char *object, bool public_path,
                               void *arg) {
    struct cast_source *source = arg;
    if (public_path && object == source->object && same_type(t, source->type)) {
        source->found = true;
        return false;
    }
    return true;
}

struct cast_match {
    const char *object;
    bool ambiguous;
    bool is_public;
};

static void record_match(struct cast_match *m, const char *object, bool accessible) {
    if (!m->object) m->object = object;
    if (m->object != object) m->ambiguous = true;
    else m->is_public |= accessible;
}

struct cast_query {
    struct cast_source source;
    const struct dx_type_info *to;
    struct cast_match down;
    struct cast_match cross;
    ptrdiff_t src2dst_hint;
    unsigned *budget;
};

static bool visit_cast(const struct dx_type_info *t, const char *object, bool public_path, void *arg) {
    struct cast_query *q = arg;
    if (public_path && object == q->source.object && same_type(t, q->source.type))
        q->source.found = true;
    if (!same_type(t, q->to)) return true;

    record_match(&q->cross, object, public_path);
    /* Hint -2 guarantees src is not a public base of dst (no downcast possible). */
    if (q->src2dst_hint != -2 || same_type(q->source.type, q->to)) {
        struct cast_source nested = q->source;
        nested.found = false;
        visit_bases(t, object, true, 0, q->budget, find_public_source, &nested);
        if (nested.found) record_match(&q->down, object, true);
    }
    return true;
}

static const void *d_dynamic_cast(const char *object, const struct dx_type_info *from,
                                  const struct dx_type_info *to, ptrdiff_t src2dst_offset) {
    if (!object || !from || !to) return NULL;
    const uintptr_t *vtable = *(const uintptr_t *const *)object;
    if (!vtable) return NULL;
    const char *complete = object + (ptrdiff_t)vtable[-2];
    const struct dx_type_info *dynamic_type = (const struct dx_type_info *)vtable[-1];
    if (!dynamic_type) return NULL;

    /* Fast path: when src is a unique public non-virtual base of dst at
     * src2dst_offset and the dynamic type matches dst, verify directly. */
    if (src2dst_offset >= 0 && same_type(dynamic_type, to) &&
        complete + src2dst_offset == object) {
        return complete;
    }

    unsigned budget = DX_CAST_VISIT_BUDGET;
    struct cast_query query = {
        .source = { from, object, false },
        .to = to,
        .src2dst_hint = src2dst_offset,
        .budget = &budget,
    };
    if (!visit_bases(dynamic_type, complete, true, 0, &budget, visit_cast, &query))
        return NULL;
    if (query.down.object && !query.down.ambiguous)
        return query.down.object;
    if (query.source.found && query.cross.is_public && !query.cross.ambiguous)
        return query.cross.object;
    return NULL;
}
DX_EXPORT("___dynamic_cast", d_dynamic_cast);

/* ---- matching a thrown object to a catch clause ---- */

enum { DX_PBASE_QUALIFIERS = 7 }; /* const, volatile, restrict */

static bool is_class_type(const struct dx_type_info *t) {
    return t->vptr == &dx_cxx_class_typeinfo_vtable[2] || t->vptr == &dx_cxx_si_typeinfo_vtable[2] ||
           t->vptr == &dx_cxx_vmi_typeinfo_vtable[2];
}

struct base_query {
    const struct dx_type_info *base;
    struct cast_match match;
};
static bool visit_base(const struct dx_type_info *t, const char *object, bool public_path, void *arg) {
    struct base_query *q = arg;
    if (same_type(t, q->base)) record_match(&q->match, object, public_path);
    return true;
}

/* Converts *object from class `from` to its unambiguous public base `to`. */
static bool to_base(const struct dx_type_info *to, const struct dx_type_info *from, void **object) {
    if (same_type(to, from)) return true;
    if (!is_class_type(to) || !is_class_type(from)) return false;
    /* A null pointer has no vtable to find virtual bases with; it converts
     * to null, so any base will do. */
    if (!*object) return true;
    unsigned budget = DX_CAST_VISIT_BUDGET;
    struct base_query q = {.base = to};
    if (!visit_bases(from, *object, true, 0, &budget, visit_base, &q)) return false;
    if (!q.match.object || q.match.ambiguous || !q.match.is_public) return false;
    *object = (void *)q.match.object;
    return true;
}

bool dx_cxx_can_catch(const struct dx_type_info *catches, const struct dx_type_info *thrown, void **object) {
    if (catches->vptr == &dx_objc_ehtype_vtable[2]) return dx_objc_can_catch(catches, thrown, object);
    if (catches->vptr != &dx_cxx_pointer_typeinfo_vtable[2]) return to_base(catches, thrown, object);

    if (thrown->vptr == &dx_cxx_fundamental_typeinfo_vtable[2] && !strcmp((const char *)thrown->name, "Dn")) {
        *object = NULL;
        return true;
    }
    if (thrown->vptr != &dx_cxx_pointer_typeinfo_vtable[2]) return false;
    const struct dx_pbase_type_info *to = (const void *)catches, *from = (const void *)thrown;
    void *pointer = *(void **)*object;
    if (!same_type(catches, thrown)) {
        if (from->flags & ~to->flags & DX_PBASE_QUALIFIERS) return false;
        bool to_void = to->pointee->vptr == &dx_cxx_fundamental_typeinfo_vtable[2] &&
                       !strcmp((const char *)to->pointee->name, "v");
        if (!to_void && !to_base(to->pointee, from->pointee, &pointer)) return false;
    }
    *object = pointer;
    return true;
}
