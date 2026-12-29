/* Classes: the table of names, categories, realisation, and making classes
 * and instances at run time. */
#define _GNU_SOURCE
#include <stdlib.h>
#include <string.h>

#include "runtime_internal.h"

struct named_class *dx_objc_class_table;
size_t dx_objc_class_cap, dx_objc_class_count;
Class dx_objc_realized_list;

void dx_objc_class_table_put(const char *name, Class cls) {
    if (dx_objc_class_count * 2 >= dx_objc_class_cap) {
        size_t ncap = dx_objc_class_cap ? dx_objc_class_cap * 2 : 1024;
        struct named_class *nt = calloc(ncap, sizeof *nt);
        for (size_t i = 0; i < dx_objc_class_cap; i++) {
            if (!dx_objc_class_table[i].name) continue;
            size_t j = dx_objc_str_hash(dx_objc_class_table[i].name) & (ncap - 1);
            while (nt[j].name) j = (j + 1) & (ncap - 1);
            nt[j] = dx_objc_class_table[i];
        }
        free(dx_objc_class_table);
        dx_objc_class_table = nt;
        dx_objc_class_cap = ncap;
    }
    size_t i = dx_objc_str_hash(name) & (dx_objc_class_cap - 1);
    while (dx_objc_class_table[i].name) {
        if (!strcmp(dx_objc_class_table[i].name, name)) {
            if (dx_objc_class_table[i].cls != cls)
                dx_log(1, "objc: class %s is defined more than once; using the first", name);
            return;
        }
        i = (i + 1) & (dx_objc_class_cap - 1);
    }
    dx_objc_class_table[i].name = name;
    dx_objc_class_table[i].cls = cls;
    dx_objc_class_count++;
}

Class dx_objc_class_table_get(const char *name) {
    if (!dx_objc_class_cap) return NULL;
    size_t i = dx_objc_str_hash(name) & (dx_objc_class_cap - 1);
    while (dx_objc_class_table[i].name) {
        if (!strcmp(dx_objc_class_table[i].name, name)) return dx_objc_class_table[i].cls;
        i = (i + 1) & (dx_objc_class_cap - 1);
    }
    return NULL;
}

/* ---- categories ---------------------------------------------------------- */

struct pending_category *dx_objc_pending_categories;

static void rw_add_protocols(struct class_rw *rw, struct protocol_list *pl) {
    if (!pl) return;
    rw->protocols = realloc(rw->protocols, (rw->nprotocols + pl->count) * sizeof *rw->protocols);
    for (uintptr_t i = 0; i < pl->count; i++) rw->protocols[rw->nprotocols++] = pl->list[i];
}
void dx_objc_add_properties(struct class_rw *rw, struct property_list *pl) {
    if (!pl) return;
    rw->properties = realloc(rw->properties, (rw->nproperties + 1) * sizeof *rw->properties);
    rw->properties[rw->nproperties++] = pl;
}

static void propagate_cxx_flags(Class cls, uint32_t add) {
    if (!add) return;
    __atomic_fetch_or(&RW(cls)->flags, add, __ATOMIC_RELEASE);
    for (Class c = dx_objc_realized_list; c; c = RW(c)->next_realized) {
        if (RW(c)->flags & add) continue;
        for (Class s = c->superclass; s; s = s->superclass) {
            if (s == cls) {
                __atomic_fetch_or(&RW(c)->flags, add, __ATOMIC_RELEASE);
                break;
            }
        }
    }
}

static uint32_t mlist_cxx_flags(struct mlist *l) {
    uint32_t f = 0;
    for (int i = 0; l && i < l->count; i++) {
        if (l->m[i].name == SEL_cxx_construct) f |= RW_HAS_CXX_CTOR;
        else if (l->m[i].name == SEL_cxx_destruct) f |= RW_HAS_CXX_DTOR;
    }
    return f;
}

/* lock held; cls is realized */
void dx_objc_attach_category(Class cls, struct category *cat) {
    struct mlist *im = dx_objc_convert_methods(cat->instance_methods);
    if (im) {
        im->next = RW(cls)->methods;
        RW(cls)->methods = im;
        propagate_cxx_flags(cls, mlist_cxx_flags(im));
    }
    struct mlist *cm = dx_objc_convert_methods(cat->class_methods);
    if (cm) {
        if (!class_realized(cls->isa)) realize_class(cls->isa);
        cm->next = RW(cls->isa)->methods;
        RW(cls->isa)->methods = cm;
    }
    rw_add_protocols(RW(cls), cat->protocols);
    dx_objc_add_properties(RW(cls), cat->instance_properties);
}

/* ---- realisation --------------------------------------------------------- */

static struct class_rw *rw_new(const struct class_ro *ro) {
    struct class_rw *rw = aligned_alloc(16, (sizeof *rw + 15) & ~(size_t)15);
    memset(rw, 0, sizeof *rw);
    rw->flags = (ro->flags & RO_META) ? RW_META : 0;
    rw->instance_size = ro->instance_size;
    rw->ro = ro;
    return rw;
}

static Class realizing_stack[128];
static int realizing_depth;

/* lock held */
void realize_class(Class cls) {
    if (!cls || class_realized(cls)) return;
    for (int i = 0; i < realizing_depth; i++)
        if (realizing_stack[i] == cls) return;
    if (realizing_depth < 128) realizing_stack[realizing_depth++] = cls;
    const struct class_ro *ro = (const struct class_ro *)(cls->bits & CLASS_DATA_MASK);
    if (!ro) dx_fatal("objc: class at %p has no metadata", (void *)cls);
    struct class_rw *rw = rw_new(ro);
    if (!cls->cache) cls->cache = EMPTY_CACHE;

    if (cls->superclass) realize_class(cls->superclass);
    if (cls->isa && cls->isa != cls) realize_class(cls->isa);

    if (!(ro->flags & RO_META)) {
        /* Non-fragile instance variables: if the superclass grew past where
         * this class expected to start, slide this class's ivars up. */
        if (cls->superclass) {
            uint32_t super_size = RW(cls->superclass)->instance_size;
            if (ro->instance_start < super_size) {
                uint32_t align = 8;
                if (ro->ivars)
                    for (uint32_t i = 0; i < ro->ivars->count; i++) {
                        struct ivar *iv = (struct ivar *)((char *)&ro->ivars->first + i * ro->ivars->entsize);
                        uint32_t a = iv->alignment_raw == ~0u ? 8 : 1u << iv->alignment_raw;
                        if (a > align) align = a;
                    }
                uint32_t diff = (super_size - ro->instance_start + align - 1) & ~(align - 1);
                if (ro->ivars)
                    for (uint32_t i = 0; i < ro->ivars->count; i++) {
                        struct ivar *iv = (struct ivar *)((char *)&ro->ivars->first + i * ro->ivars->entsize);
                        if (iv->offset) *iv->offset += (int32_t)diff;
                    }
                rw->instance_size = ro->instance_size + diff;
                /* A Swift class keeps its own instance size in its metadata
                 * (after the Objective-C part: flags, address point, size);
                 * Swift subclasses lay out their fields from it. */
                if (cls->bits & 3) {
                    uint32_t *swift_size = (uint32_t *)((char *)cls + 48);
                    if (*swift_size < rw->instance_size) *swift_size = rw->instance_size;
                }
            }
        }
        if (cls->isa && cls->isa != cls) RW(cls->isa)->nonmeta = cls;
        if (ro->name) dx_objc_class_table_put(ro->name, cls);
    } else if (cls->isa == cls) {
        /* root metaclass */
    }

    rw->methods = dx_objc_convert_methods(ro->base_methods);
    rw->flags |= mlist_cxx_flags(rw->methods);
    if (cls->superclass && class_realized(cls->superclass))
        rw->flags |= RW(cls->superclass)->flags & (RW_HAS_CXX_CTOR | RW_HAS_CXX_DTOR);
    rw_add_protocols(rw, ro->base_protocols);
    dx_objc_add_properties(rw, ro->base_properties);

    /* Publish rw pointer before attaching categories (which look up RW(cls)),
     * keeping RW_REALIZED clear until categories are also attached. */
    __atomic_store_n(&cls->bits, (cls->bits & ~CLASS_DATA_MASK) | (uintptr_t)rw, __ATOMIC_RELEASE);
    rw->next_realized = dx_objc_realized_list;
    dx_objc_realized_list = cls;

    if (!(ro->flags & RO_META)) {
        for (struct pending_category **pp = &dx_objc_pending_categories; *pp;) {
            struct pending_category *pc = *pp;
            if (pc->cat->cls == cls) {
                dx_objc_attach_category(cls, pc->cat);
                *pp = pc->next;
                free(pc);
            } else pp = &pc->next;
        }
    }
    __atomic_fetch_or(&rw->flags, RW_REALIZED, __ATOMIC_RELEASE);
    if (realizing_depth > 0 && realizing_stack[realizing_depth - 1] == cls) realizing_depth--;
}

const char *class_name(Class cls) {
    if (!cls) return "nil";
    if (!class_realized(cls)) {
        const struct class_ro *ro = (const struct class_ro *)(cls->bits & CLASS_DATA_MASK);
        return ro && ro->name ? ro->name : "?";
    }
    return RW(cls)->ro->name ? RW(cls)->ro->name : "?";
}

Class objc_class_of(id obj) {
    if (!obj) return NULL;
    if ((uintptr_t)obj & 1) {
        const char *missing = dx_stub_value_name((uintptr_t)obj);
        if (missing) dx_fatal("objc: object constant %s is not implemented in bitten yet", missing);
        dx_fatal("objc: tagged pointer %p used; tagged objects are not supported", (void *)obj);
    }
    return obj->isa;
}

/* ---- creating classes at run time ----------------------------------------- */

struct dyn_ivar {
    struct ivar iv;
    int32_t offset;
};

/* Build a class pair in the given storage (or freshly allocated storage). */
Class make_class(Class storage, Class meta_storage, Class super, const char *name, size_t extra) {
    pthread_mutex_lock(&dx_objc_lock);
    if (super && !class_realized(super)) realize_class(super);
    /* A subclass of a Swift class made at run time (key-value observing's)
     * is a copy of the Swift class's whole metadata, as objc4 makes it:
     * Swift code reaches the vtable, sizes and destroyer through an
     * object's isa, which will be this class. */
    uintptr_t swift_bits = 0;
    Class cls;
    if (!storage && super && (super->bits & 3)) {
        uint32_t class_size = *(const uint32_t *)((const char *)super + 56);
        uint32_t address_point = *(const uint32_t *)((const char *)super + 60);
        char *mem = calloc(1, class_size + extra);
        memcpy(mem, (const char *)super - address_point, class_size);
        cls = (Class)(mem + address_point);
        swift_bits = super->bits & 3;
    } else {
        cls = storage ? storage : calloc(1, sizeof *cls + extra);
    }
    Class meta = meta_storage ? meta_storage : calloc(1, sizeof *meta + extra);
    struct class_ro *ro = calloc(1, sizeof *ro), *mro = calloc(1, sizeof *mro);
    char *nm = strdup(name);
    ro->name = mro->name = nm;
    ro->flags = super ? 0 : RO_ROOT;
    mro->flags = RO_META | (super ? 0 : RO_ROOT);
    ro->instance_start = ro->instance_size = super ? RW(super)->instance_size : (uint32_t)sizeof(void *);
    mro->instance_start = mro->instance_size = sizeof(struct objc_class);

    Class root_meta = super ? super->isa->isa : meta;
    cls->isa = meta;
    cls->superclass = super;
    meta->isa = root_meta;
    meta->superclass = super ? super->isa : cls;
    cls->cache = meta->cache = EMPTY_CACHE;
    struct class_rw *rw = rw_new(ro), *mrw = rw_new(mro);
    rw->flags |= RW_REALIZED | RW_DYNAMIC;
    if (super && class_realized(super))
        rw->flags |= RW(super)->flags & (RW_HAS_CXX_CTOR | RW_HAS_CXX_DTOR);
    mrw->flags |= RW_REALIZED | RW_DYNAMIC;
    mrw->nonmeta = cls;
    __atomic_store_n(&cls->bits, (uintptr_t)rw | swift_bits, __ATOMIC_RELEASE);
    __atomic_store_n(&meta->bits, (uintptr_t)mrw, __ATOMIC_RELEASE);
    rw->next_realized = dx_objc_realized_list;
    mrw->next_realized = cls;
    dx_objc_realized_list = meta;
    pthread_mutex_unlock(&dx_objc_lock);
    return cls;
}

/* A class a program imports but bitten does not provide: an empty root
 * class with the right name, so that loading succeeds and the first message
 * to it fails with a clear report instead of jumping into a stub. */
void *dx_objc_placeholder_class(const char *name, int want_meta) {
    Class c = dx_objc_class_table_get(name);
    if (!c) {
        c = make_class(NULL, NULL, NULL, name, 0);
        RW(c)->flags |= RW_PLACEHOLDER;
        RW(c->isa)->flags |= RW_PLACEHOLDER;
        pthread_mutex_lock(&dx_objc_lock);
        dx_objc_class_table_put(name, c);
        pthread_mutex_unlock(&dx_objc_lock);
    }
    return want_meta ? (void *)c->isa : (void *)c;
}

void dx_objc_register_class(Class cls) {
    pthread_mutex_lock(&dx_objc_lock);
    RW(cls)->flags |= RW_REGISTERED;
    dx_objc_class_table_put(RW(cls)->ro->name, cls);
    pthread_mutex_unlock(&dx_objc_lock);
}

void add_method(Class cls, const char *sel, IMP imp, const char *types) {
    struct mlist *l = malloc(sizeof *l + sizeof(struct method));
    l->count = 1;
    l->m[0].name = sel_intern(sel);
    l->m[0].types = types ? types : "";
    l->m[0].imp = imp;
    pthread_mutex_lock(&dx_objc_lock);
    if (!class_realized(cls)) realize_class(cls);
    l->next = RW(cls)->methods;
    RW(cls)->methods = l;
    propagate_cxx_flags(cls, mlist_cxx_flags(l));
    pthread_mutex_unlock(&dx_objc_lock);
}

id class_create_instance(Class cls, size_t extra) {
    if (!cls) return NULL;
    if (!class_realized(cls)) {
        pthread_mutex_lock(&dx_objc_lock);
        realize_class(cls);
        pthread_mutex_unlock(&dx_objc_lock);
    }
    size_t size = RW(cls)->instance_size + extra;
    if (size < 16) size = 16;
    id obj = calloc(1, size);
    if (!obj) return NULL;
    obj->isa = cls;
    dx_alloc_note(cls, 1);
    dx_live_note(obj, 1);
    /* C++ instance variables: constructors run from the root class down */
    if (__atomic_load_n(&RW(cls)->flags, __ATOMIC_ACQUIRE) & RW_HAS_CXX_CTOR) {
        Class chain[64];
        int n = 0;
        for (Class c = cls; c && n < 64; c = c->superclass) chain[n++] = c;
        for (int i = n - 1; i >= 0; i--) {
            pthread_mutex_lock(&dx_objc_lock);
            struct method *m = dx_objc_find_in_class(chain[i], SEL_cxx_construct);
            pthread_mutex_unlock(&dx_objc_lock);
            if (m && m->imp) ((id (*)(id, SEL))m->imp)(obj, SEL_cxx_construct);
        }
    }
    return obj;
}
