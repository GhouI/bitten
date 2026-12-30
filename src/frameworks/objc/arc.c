/* Objective-C object lifetime: reference counts, weak references,
 * associated objects, destruction, autorelease pools and the ARC entry
 * points the compiler emits. */
#define _GNU_SOURCE
#include <stdlib.h>
#include <malloc.h>
#include <string.h>

#include "arc_internal.h"

/* ---- side table -----------------------------------------------------------
 * Reference counts live outside the objects, in sharded hash tables keyed by
 * address. An object with no entry has a retain count of one. */
#define SHARDS 64
struct rc_entry {
    id obj;          /* NULL: empty, (id)1: deleted */
    uintptr_t extra; /* retain count minus one */
    unsigned deallocating : 1, weakly_referenced : 1, has_assoc : 1;
};
/* A shard's lock is held only for a probe of its table (no calls out), so
 * a spinlock: every retain and release takes one, and an uncontended
 * pthread mutex costs several times as much. */
struct shard {
    _Atomic int lock;
    struct rc_entry *e;
    size_t cap, used, live;
} shards[SHARDS];

static struct shard *shard_for(id obj) { return &shards[((uintptr_t)obj >> 4) % SHARDS]; }
static inline void shard_lock(struct shard *s) {
    while (__atomic_exchange_n(&s->lock, 1, __ATOMIC_ACQUIRE))
        while (__atomic_load_n(&s->lock, __ATOMIC_RELAXED)) __builtin_ia32_pause();
}
static inline void shard_unlock(struct shard *s) { __atomic_store_n(&s->lock, 0, __ATOMIC_RELEASE); }

static struct rc_entry *rc_find(struct shard *s, id obj, int create) {
    if (!s->cap) {
        if (!create) return NULL;
        s->cap = 64;
        s->e = calloc(s->cap, sizeof *s->e);
    }
    if (create && (s->used + 1) * 2 > s->cap) {
        size_t ncap = s->live * 4 > s->cap ? s->cap * 2 : s->cap;
        struct rc_entry *ne = calloc(ncap, sizeof *ne);
        for (size_t i = 0; i < s->cap; i++) {
            if (!s->e[i].obj || s->e[i].obj == (id)1) continue;
            size_t j = ((uintptr_t)s->e[i].obj >> 4) * 0x9E3779B97F4A7C15ULL >> 32 & (ncap - 1);
            while (ne[j].obj) j = (j + 1) & (ncap - 1);
            ne[j] = s->e[i];
        }
        free(s->e);
        s->e = ne;
        s->cap = ncap;
        s->used = s->live;
    }
    size_t i = ((uintptr_t)obj >> 4) * 0x9E3779B97F4A7C15ULL >> 32 & (s->cap - 1);
    struct rc_entry *tomb = NULL;
    while (s->e[i].obj) {
        if (s->e[i].obj == obj) return &s->e[i];
        if (s->e[i].obj == (id)1 && !tomb) tomb = &s->e[i];
        i = (i + 1) & (s->cap - 1);
    }
    if (!create) return NULL;
    struct rc_entry *e = tomb ? tomb : &s->e[i];
    if (!tomb) s->used++;
    s->live++;
    memset(e, 0, sizeof *e);
    e->obj = obj;
    /* a Swift object marks itself, so its deallocation looks the entry up */
    dx_swift_note_objc_side(obj);
    return e;
}

static void rc_remove(struct shard *s, struct rc_entry *e) {
    e->obj = (id)1;
    s->live--;
}

id root_retain(id obj) {
    struct shard *s = shard_for(obj);
    shard_lock(s);
    rc_find(s, obj, 1)->extra++;
    shard_unlock(s);
    if (dx_rr_active) dx_rr_note(obj, 1);
    return obj;
}

int root_try_retain(id obj) {
    struct shard *s = shard_for(obj);
    shard_lock(s);
    struct rc_entry *e = rc_find(s, obj, 1);
    int ok = !e->deallocating;
    if (ok) e->extra++;
    shard_unlock(s);
    if (ok && dx_rr_active) dx_rr_note(obj, 1);
    return ok;
}

void root_release(id obj) {
    if (dx_rr_active) dx_rr_note(obj, -1);
    struct shard *s = shard_for(obj);
    shard_lock(s);
    struct rc_entry *e = rc_find(s, obj, 0);
    if (e && e->extra > 0) {
        e->extra--;
        if (!e->extra && !e->weakly_referenced && !e->has_assoc && !e->deallocating) rc_remove(s, e);
        shard_unlock(s);
        return;
    }
    if (e && e->deallocating) { /* over-release during dealloc: ignore */
        shard_unlock(s);
        return;
    }
    if (!e) e = rc_find(s, obj, 1);
    e->deallocating = 1;
    shard_unlock(s);
    MSG(void, id, SEL)(obj, SEL_dealloc);
}

unsigned long root_retain_count(id obj) {
    struct shard *s = shard_for(obj);
    shard_lock(s);
    struct rc_entry *e = rc_find(s, obj, 0);
    unsigned long n = e ? e->extra + 1 : 1;
    shard_unlock(s);
    return n;
}

/* ---- weak references ------------------------------------------------------ */

struct weak_ref {
    struct weak_ref *next;
    id referent;
    id *slot;
};
/* Weak references and associated objects hang off these buckets by
 * object. A program has tens of thousands of objects with a few of each
 * (views keep several associated values), so the table is large and the
 * address is mixed: short chains keep lookups (and the lock) brief. */
#define WEAK_BUCKETS (1 << 16)
static struct weak_ref *weak_table[WEAK_BUCKETS];
static pthread_mutex_t weak_lock = PTHREAD_MUTEX_INITIALIZER;

static size_t weak_bucket(id obj) { return (size_t)(((uintptr_t)obj >> 4) * 0x9E3779B97F4A7C15ull >> 48) & (WEAK_BUCKETS - 1); }

/* Whether `slot` is a __weak variable pointing at `referent` (for
 * BITTEN_FIND_REFS: a weak reference doesn't keep it alive). */
int dx_objc_is_weak_slot(void *referent, void *slot) {
    int found = 0;
    pthread_mutex_lock(&weak_lock);
    for (struct weak_ref *w = weak_table[weak_bucket((id)referent)]; w && !found; w = w->next)
        found = w->slot == (id *)slot && w->referent == (id)referent;
    pthread_mutex_unlock(&weak_lock);
    return found;
}

static void weak_unregister(id referent, id *slot) {
    for (struct weak_ref **pp = &weak_table[weak_bucket(referent)]; *pp; pp = &(*pp)->next)
        if ((*pp)->slot == slot && (*pp)->referent == referent) {
            struct weak_ref *w = *pp;
            *pp = w->next;
            free(w);
            return;
        }
}

static int custom_rr(Class c);

/* Classes with their own reference counting (Swift's root class) decide
 * whether a weak reference may be formed or loaded, through the same
 * messages as on macOS. Returns -1 when the class has no say. */
static int ask_custom_weak(id obj, SEL sel) {
    Class c = objc_class_of(obj);
    if (!class_realized(c)) {
        pthread_mutex_lock(&dx_objc_lock);
        realize_class(c);
        pthread_mutex_unlock(&dx_objc_lock);
    }
    if (!custom_rr(c) || !class_lookup_imp(c, sel)) return -1;
    return MSG(char, id, SEL)(obj, sel) != 0;
}

extern int dx_objc_weak_custom_rr;
void cf_weakly_referenced(void *object);   /* corefoundation/cf.c */
static id store_weak(id *location, id obj) {
    /* Query custom weak permission outside weak_lock so custom
     * -allowsWeakReference / +initialize cannot deadlock on weak_lock. */
    if (obj) {
        int allowed = ask_custom_weak(obj, SEL_allowsWeakReference);
        if (allowed == 0) obj = NULL;
    }
    if (obj) cf_weakly_referenced(obj);
    pthread_mutex_lock(&weak_lock);
    id old = *location;
    if (old) weak_unregister(old, location);
    if (obj) {
        struct shard *s = shard_for(obj);
        shard_lock(s);
        struct rc_entry *e = rc_find(s, obj, 0);
        int dying = e && e->deallocating;
        shard_unlock(s);
        if (dying) obj = NULL;
    }
    *location = obj;
    if (obj) {
        struct weak_ref *w = malloc(sizeof *w);
        w->referent = obj;
        w->slot = location;
        size_t b = weak_bucket(obj);
        w->next = weak_table[b];
        weak_table[b] = w;
        struct shard *s = shard_for(obj);
        shard_lock(s);
        rc_find(s, obj, 1)->weakly_referenced = 1;
        shard_unlock(s);
        /* Objects that count their own references (CF's) die without
         * NSObject's dealloc; they clear their weak references through
         * dx_objc_weak_referent_dying. */
        if (custom_rr(objc_class_of(obj))) __atomic_store_n(&dx_objc_weak_custom_rr, 1, __ATOMIC_RELAXED);
    }
    pthread_mutex_unlock(&weak_lock);
    return obj;
}

static void weak_clear(id obj) {
    pthread_mutex_lock(&weak_lock);
    for (struct weak_ref **pp = &weak_table[weak_bucket(obj)]; *pp;) {
        struct weak_ref *w = *pp;
        if (w->referent == obj) {
            *w->slot = NULL;
            *pp = w->next;
            free(w);
        } else pp = &w->next;
    }
    pthread_mutex_unlock(&weak_lock);
}

int dx_objc_weak_custom_rr;
/* Called by objects with their own reference counts as they die: clears
 * the weak references to them. */
void dx_objc_weak_referent_dying(void *obj) {
    struct shard *s = shard_for(obj);
    shard_lock(s);
    struct rc_entry *e = rc_find(s, obj, 0);
    int weak = e && e->weakly_referenced;
    if (e) rc_remove(s, e);
    shard_unlock(s);
    if (weak) weak_clear(obj);
}

static id d_objc_storeWeak(id *location, id obj) { return store_weak(location, obj); }
DX_FN(objc_storeWeak);
static id d_objc_initWeak(id *location, id obj) {
    *location = NULL;
    return obj ? store_weak(location, obj) : NULL;
}
DX_FN(objc_initWeak);
static void d_objc_destroyWeak(id *location) {
    pthread_mutex_lock(&weak_lock);
    if (*location) weak_unregister(*location, location);
    *location = NULL;
    pthread_mutex_unlock(&weak_lock);
}
DX_FN(objc_destroyWeak);
static id d_objc_loadWeakRetained(id *location) {
    pthread_mutex_lock(&weak_lock);
    id obj = *location;
    if (obj) {
        /* objects with their own retain/release decide for themselves */
        int r = ask_custom_weak(obj, SEL_retainWeakReference);
        if (r < 0 && custom_rr(objc_class_of(obj))) {
            /* Their own retain, not the side table's: a side-table retain
             * would be balanced by a release of their own count. They clear
             * their weak references before they die, so obj is alive. */
            d_objc_retain(obj);
            r = 1;
        }
        if (r < 0) r = root_try_retain(obj);
        if (!r) obj = NULL;
    }
    pthread_mutex_unlock(&weak_lock);
    return obj;
}
DX_FN(objc_loadWeakRetained);
static id d_objc_loadWeak(id *location) { return d_objc_autorelease(d_objc_loadWeakRetained(location)); }
DX_FN(objc_loadWeak);
static void d_objc_copyWeak(id *dst, id *src) {
    id obj = d_objc_loadWeakRetained(src);
    d_objc_initWeak(dst, obj);
    d_objc_release(obj);
}
DX_FN(objc_copyWeak);
static void d_objc_moveWeak(id *dst, id *src) {
    d_objc_copyWeak(dst, src);
    d_objc_destroyWeak(src);
}
DX_FN(objc_moveWeak);
void *dx_objc_init_weak(void **slot, void *obj) { return d_objc_initWeak((id *)slot, obj); }
void *dx_objc_store_weak(void **slot, void *obj) { return store_weak((id *)slot, obj); }
void *dx_objc_load_weak_retained(void **slot) { return d_objc_loadWeakRetained((id *)slot); }
void dx_objc_destroy_weak(void **slot) { d_objc_destroyWeak((id *)slot); }
void dx_objc_copy_weak(void **dst, void **src) { d_objc_copyWeak((id *)dst, (id *)src); }
void dx_objc_move_weak(void **dst, void **src) { d_objc_moveWeak((id *)dst, (id *)src); }

/* ---- associated objects --------------------------------------------------- */

/* One record per object, in a hash chain by object; its associations are
 * a small array of key, value and policy (views have a dozen or so, read
 * on every layout and drawing pass: an array, not a list, to search). */
struct assoc_kv {
    const void *key;
    id value;
    uintptr_t policy;
};
struct assoc {
    struct assoc *next;
    id object;
    unsigned n, cap;
    struct assoc_kv *kv;
};
static struct assoc *assoc_table[WEAK_BUCKETS];
static pthread_mutex_t assoc_lock = PTHREAD_MUTEX_INITIALIZER;

static struct assoc *assoc_find(id object, struct assoc ***where) {
    struct assoc **pp = &assoc_table[weak_bucket(object)];
    for (; *pp; pp = &(*pp)->next)
        if ((*pp)->object == object) break;
    if (where) *where = pp;
    return *pp;
}

static void d_objc_setAssociatedObject(id object, const void *key, id value, uintptr_t policy) {
    if (!object) return;
    id keep = NULL;
    switch (policy & 0xff) {
    case 1: keep = d_objc_retain(value); break;
    case 3: keep = value ? MSG(id, id, SEL, void *)(value, SEL_copyWithZone, NULL) : NULL; break;
    default: keep = value; break;
    }
    id old = NULL;
    uintptr_t old_policy = 0;
    int created = 0;
    pthread_mutex_lock(&assoc_lock);
    struct assoc **pp;
    struct assoc *a = assoc_find(object, &pp);
    unsigned i = 0;
    if (a)
        for (; i < a->n; i++)
            if (a->kv[i].key == key) break;
    if (a && i < a->n) {
        old = a->kv[i].value;
        old_policy = a->kv[i].policy;
        if (value) {
            a->kv[i].value = keep;
            a->kv[i].policy = policy;
        } else {
            a->kv[i] = a->kv[--a->n];
        }
    } else if (value) {
        if (!a) {
            a = calloc(1, sizeof *a);
            a->object = object;
            a->next = assoc_table[weak_bucket(object)];
            assoc_table[weak_bucket(object)] = a;
            created = 1;
        }
        if (a->n == a->cap) {
            a->cap = a->cap ? a->cap * 2 : 4;
            a->kv = realloc(a->kv, a->cap * sizeof *a->kv);
        }
        a->kv[a->n++] = (struct assoc_kv){key, keep, policy};
    }
    if (created) {
        /* (under the association lock, as before: dealloc checks the mark) */
        struct shard *sh = shard_for(object);
        shard_lock(sh);
        rc_find(sh, object, 1)->has_assoc = 1;
        shard_unlock(sh);
    }
    pthread_mutex_unlock(&assoc_lock);
    if (old && (old_policy & 0xff)) d_objc_release(old);
}
DX_FN(objc_setAssociatedObject);

/* As Apple's runtime: only the atomic policies (OBJC_ASSOCIATION_RETAIN,
 * _COPY: getter bits 0x100 retain, 0x200 autorelease) hand the value out
 * retained and autoreleased; the nonatomic ones return it as stored (the
 * association keeps it alive), with no autorelease pool entry per read. */
static id d_objc_getAssociatedObject(id object, const void *key) {
    id value = NULL;
    uintptr_t policy = 0;
    int retained = 0;
    pthread_mutex_lock(&assoc_lock);
    struct assoc *a = assoc_find(object, NULL);
    if (a)
        for (unsigned i = 0; i < a->n; i++)
            if (a->kv[i].key == key) {
                value = a->kv[i].value;
                policy = a->kv[i].policy;
                if (value && (policy & 0x100) && !custom_rr(objc_class_of(value))) {
                    root_retain(value);
                    retained = 1;
                }
                break;
            }
    pthread_mutex_unlock(&assoc_lock);
    if (value && (policy & 0x100) && !retained) d_objc_retain(value);
    if (value && (policy & 0x100) && (policy & 0x200)) d_objc_autorelease(value);
    return value;
}
DX_FN(objc_getAssociatedObject);

static void d_objc_removeAssociatedObjects(id object) {
    pthread_mutex_lock(&assoc_lock);
    struct assoc **pp;
    struct assoc *a = assoc_find(object, &pp);
    if (a) *pp = a->next;
    pthread_mutex_unlock(&assoc_lock);
    if (!a) return;
    for (unsigned i = 0; i < a->n; i++)
        if (a->kv[i].policy & 0xff) d_objc_release(a->kv[i].value);
    free(a->kv);
    free(a);
}
DX_FN(objc_removeAssociatedObjects);

/* ---- destruction ---------------------------------------------------------- */

static void *d_objc_destructInstance(id obj) {
    if (!obj) return NULL;
    /* ARC-generated ivar releases and C++ destructors, most-derived first */
    Class cls = objc_class_of(obj);
    if (cls && class_realized(cls) && (__atomic_load_n(&RW(cls)->flags, __ATOMIC_ACQUIRE) & RW_HAS_CXX_DTOR)) {
        for (Class c = cls; c; c = c->superclass) {
            pthread_mutex_lock(&dx_objc_lock);
            IMP imp = NULL;
            for (struct mlist *l = RW(c)->methods; l && !imp; l = l->next)
                for (int i = 0; i < l->count; i++)
                    if (l->m[i].name == SEL_cxx_destruct) imp = l->m[i].imp;
            pthread_mutex_unlock(&dx_objc_lock);
            if (imp) ((void (*)(id, SEL))imp)(obj, SEL_cxx_destruct);
        }
    }
    dx_objc_object_destroyed(obj);
    return obj;
}
DX_FN(objc_destructInstance);

/* Clears what the runtime keeps about an object outside it: associated
 * objects, __weak variables, its side-table entry. Also used by the Swift
 * runtime, whose objects are freed without objc_destructInstance. */
void dx_objc_object_destroyed(void *object) {
    id obj = object;
    struct shard *s = shard_for(obj);
    shard_lock(s);
    struct rc_entry *e = rc_find(s, obj, 0);
    int weak = e && e->weakly_referenced, assoc = e && e->has_assoc;
    if (!weak && !assoc) {
        /* Most objects: nothing to clear but the entry, under one lock. */
        if (e) rc_remove(s, e);
        shard_unlock(s);
        return;
    }
    shard_unlock(s);
    if (assoc) d_objc_removeAssociatedObjects(obj);
    if (weak) weak_clear(obj);
    shard_lock(s);
    e = rc_find(s, obj, 0);
    if (e) rc_remove(s, e);
    shard_unlock(s);
}

void object_dispose_impl(id obj) {
    if (!obj) return;
    dx_alloc_note(obj->isa, -1);
    dx_live_note(obj, -1);
    if (dx_rr_active) dx_rr_forget(obj);
    d_objc_destructInstance(obj);
    /* BITTEN_HEAP_QUARANTINE=3: keep freed objects' memory, poisoned (debugging) */
    static int zombies = -1;   /* read once: this runs for every object freed */
    if (zombies < 0) {
        const char *q = getenv("BITTEN_HEAP_QUARANTINE");
        zombies = q && q[0] == '3';
    }
    if (zombies) {
        /* the class stays in the second word, for reporting a zombie */
        Class was = obj->isa;
        memset(obj, 0xdd, malloc_usable_size(obj));
        ((Class *)obj)[1] = was;
        return;
    }
    free(obj);
}
static id d_object_dispose(id obj) {
    object_dispose_impl(obj);
    return NULL;
}
DX_FN(object_dispose);
static id d_class_createInstance(Class cls, size_t extra) { return class_create_instance(cls, extra); }
DX_FN(class_createInstance);
static id d_objc_constructInstance(Class cls, void *bytes) {
    if (!cls || !bytes) return NULL;
    id obj = bytes;
    obj->isa = cls;
    return obj;
}
DX_FN(objc_constructInstance);
static id d_object_copy(id obj, size_t extra) {
    if (!obj) return NULL;
    Class c = objc_class_of(obj);
    id copy = class_create_instance(c, extra);
    memcpy((char *)copy + sizeof(void *), (char *)obj + sizeof(void *),
           RW(c)->instance_size - sizeof(void *) + extra);
    return copy;
}
DX_FN(object_copy);

/* ---- retain / release entry points ---------------------------------------- */

/* Does this class use NSObject's own retain/release? */
static int default_rr(Class cls);
static int custom_rr(Class c) { return !default_rr(c); }
static int default_rr(Class cls) {
    struct class_rw *rw = RW(cls);
    if (!rw->rr_state) {
        int custom = class_lookup_imp(cls, SEL_retain) != (IMP)dx_objc_ns_retain ||
                     class_lookup_imp(cls, SEL_release) != (IMP)dx_objc_ns_release ||
                     class_lookup_imp(cls, SEL_autorelease) != (IMP)dx_objc_ns_autorelease;
        rw->rr_state = custom ? 2 : 1;
    }
    return rw->rr_state == 1;
}

/* A retain of an object freed under BITTEN_HEAP_QUARANTINE=3. */
static void zombie(id obj, const char *what) {
    fprintf(stderr, "bitten: %s of freed %s %p\n", what, class_name(((Class *)obj)[1]), (void *)obj);
    abort();
}
id d_objc_retain(id obj) {
    if (!obj || ((uintptr_t)obj & 1)) return obj;
    Class c = obj->isa;
    if ((uintptr_t)c == 0xddddddddddddddddull) zombie(obj, "retain");
    if (class_realized(c) && default_rr(c)) return root_retain(obj);
    return MSG(id, id, SEL)(obj, SEL_retain);
}
DX_FN(objc_retain);
void d_objc_release(id obj) {
    if (!obj || ((uintptr_t)obj & 1)) return;
    Class c = obj->isa;
    if (class_realized(c) && default_rr(c)) root_release(obj);
    else MSG(void, id, SEL)(obj, SEL_release);
}
DX_FN(objc_release);
void *dx_objc_retain(void *obj) { return d_objc_retain(obj); }
void dx_objc_release(void *obj) { d_objc_release(obj); }

/* ---- autorelease pools ----------------------------------------------------- */

struct pool {
    id *objs;
    size_t count, cap;
    size_t depth; /* number of pools pushed */
};
static __thread struct pool tls_pool;
pthread_key_t dx_objc_pool_key;
#define POOL_MARK ((id)(uintptr_t)-1)

static void pool_push_obj(struct pool *p, id obj) {
    if (p->count == p->cap) {
        p->cap = p->cap ? p->cap * 2 : 256;
        p->objs = realloc(p->objs, p->cap * sizeof *p->objs);
    }
    p->objs[p->count++] = obj;
}

static void *d_objc_autoreleasePoolPush(void) {
    struct pool *p = &tls_pool;
    if (!p->cap) pthread_setspecific(dx_objc_pool_key, p);
    pool_push_obj(p, POOL_MARK);
    p->depth++;
    return (void *)(uintptr_t)p->count; /* token: index just past the mark */
}
DX_FN(objc_autoreleasePoolPush);
/* The underscored spellings the compiler emits for @autoreleasepool in
 * Swift on newer SDKs. */
DX_EXPORT("__objc_autoreleasePoolPush", d_objc_autoreleasePoolPush);

static void pool_drain_to(struct pool *p, size_t mark_index) {
    while (p->count > mark_index) {
        id obj = p->objs[--p->count];
        if (obj == POOL_MARK) {
            if (p->depth) p->depth--;
            continue;
        }
        d_objc_release(obj);
    }
}

static void d_objc_autoreleasePoolPop(void *token) {
    struct pool *p = &tls_pool;
    size_t idx = (size_t)(uintptr_t)token;
    if (!idx || idx > p->count) return;
    pool_drain_to(p, idx - 1);
}
DX_FN(objc_autoreleasePoolPop);
DX_EXPORT("__objc_autoreleasePoolPop", d_objc_autoreleasePoolPop);

void dx_objc_pool_thread_exit(void *arg) {
    struct pool *p = arg;
    pool_drain_to(p, 0);
    free(p->objs);
    p->objs = NULL;
    p->cap = 0;
}

id d_objc_autorelease(id obj) {
    if (!obj || ((uintptr_t)obj & 1)) return obj;
    Class c = obj->isa;
    if (class_realized(c) && !default_rr(c)) return MSG(id, id, SEL)(obj, SEL_autorelease);
    struct pool *p = &tls_pool;
    if (!p->cap) pthread_setspecific(dx_objc_pool_key, p);
    /* with no pool in place the object waits for thread exit */
    pool_push_obj(p, obj);
    return obj;
}
DX_FN(objc_autorelease);
void *dx_objc_autorelease(void *obj) { return d_objc_autorelease(obj); }

id root_autorelease(id obj) {
    struct pool *p = &tls_pool;
    if (!p->cap) pthread_setspecific(dx_objc_pool_key, p);
    pool_push_obj(p, obj);
    return obj;
}

/* Return-value handshake. A method that returns an autoreleased object
 * tail-calls objc_autoreleaseReturnValue; if the code it will return to
 * immediately hands the value to objc_retainAutoreleasedReturnValue (or
 * objc_unsafeClaimAutoreleasedReturnValue), the object is passed at +1 and
 * never enters a pool. Programs observe this: without it objects live until
 * the next pool drain. The caller is recognised by its instructions:
 *   mov %rax,%rdi ; call <stub or *got> */
static id d_objc_retainAutoreleasedReturnValue(id obj);
static id d_objc_unsafeClaimAutoreleasedReturnValue(id obj);
static __thread id returned_plus_one_obj;

static int caller_accepts_uncached(const uint8_t *ra);
/* The answer for a call site never changes (code doesn't), and the
 * image lookup is a walk over every image: remembered per return
 * address, in one word each (address << 1 | answer), so threads racing
 * on a slot see an old answer or a new one, never a torn one. */
static _Atomic uintptr_t accepts_cache[4096];
static int caller_accepts(const uint8_t *ra) {
    uintptr_t a = (uintptr_t)ra;
    _Atomic uintptr_t *slot = &accepts_cache[(a >> 2) & 4095];
    uintptr_t v = *slot;
    if (v >> 1 == a) return (int)(v & 1);
    int ok = caller_accepts_uncached(ra);
    *slot = a << 1 | (uintptr_t)ok;
    return ok;
}
static int caller_accepts_uncached(const uint8_t *ra) {
    if (!dx_image_for_address(ra, NULL, NULL)) return 0;
    if (ra[0] != 0x48 || ra[1] != 0x89 || ra[2] != 0xc7) return 0;
    const uint8_t *p = ra + 3;
    void *target = NULL;
    if (p[0] == 0xe8 || p[0] == 0xe9) { /* call/jmp rel32, to a stub: jmp *slot(%rip) */
        int32_t rel;
        memcpy(&rel, p + 1, 4);
        const uint8_t *stub = p + 5 + rel;
        if (!dx_image_for_address(stub, NULL, NULL) || stub[0] != 0xff || stub[1] != 0x25) return 0;
        memcpy(&rel, stub + 2, 4);
        const uint8_t *got = stub + 6 + rel;
        if (!dx_image_for_address(got, NULL, NULL)) return 0;
        memcpy(&target, got, sizeof target);
    } else if (p[0] == 0xff && (p[1] == 0x15 || p[1] == 0x25)) { /* call/jmp *slot(%rip) */
        int32_t rel;
        memcpy(&rel, p + 2, 4);
        const uint8_t *got = p + 6 + rel;
        if (!dx_image_for_address(got, NULL, NULL)) return 0;
        memcpy(&target, got, sizeof target);
    }
    return target == (void *)d_objc_retainAutoreleasedReturnValue ||
           target == (void *)d_objc_unsafeClaimAutoreleasedReturnValue;
}

__attribute__((noinline)) static id d_objc_autoreleaseReturnValue(id obj) {
    if (obj && caller_accepts(__builtin_return_address(0))) {
        returned_plus_one_obj = obj;
        return obj;
    }
    return d_objc_autorelease(obj);
}
DX_FN(objc_autoreleaseReturnValue);
__attribute__((noinline)) static id d_objc_retainAutoreleaseReturnValue(id obj) {
    if (obj && caller_accepts(__builtin_return_address(0))) {
        id r = d_objc_retain(obj);
        returned_plus_one_obj = r;
        return r;
    }
    return d_objc_autorelease(d_objc_retain(obj));
}
DX_FN(objc_retainAutoreleaseReturnValue);
static id d_objc_retainAutoreleasedReturnValue(id obj) {
    if (obj && returned_plus_one_obj == obj) {
        returned_plus_one_obj = NULL;
        return obj;
    }
    returned_plus_one_obj = NULL;
    return d_objc_retain(obj);
}
DX_FN(objc_retainAutoreleasedReturnValue);
static id d_objc_unsafeClaimAutoreleasedReturnValue(id obj) {
    if (obj && returned_plus_one_obj == obj) {
        returned_plus_one_obj = NULL;
        d_objc_release(obj);
        return obj;
    }
    returned_plus_one_obj = NULL;
    return obj;
}
DX_FN(objc_unsafeClaimAutoreleasedReturnValue);
static id d_objc_retainAutorelease(id obj) { return d_objc_autorelease(d_objc_retain(obj)); }
DX_FN(objc_retainAutorelease);
static void d_objc_storeStrong(id *location, id obj) {
    id old = *location;
    if (old == obj) return;
    d_objc_retain(obj);
    *location = obj;
    d_objc_release(old);
}
DX_FN(objc_storeStrong);
static id d_objc_retainBlock(id block) { return dx_block_copy(block); }
DX_FN(objc_retainBlock);

static id d_objc_alloc(Class cls) { return cls ? MSG(id, id, SEL)((id)cls, SEL_alloc) : NULL; }
DX_FN(objc_alloc);
static id d_objc_allocWithZone(Class cls) { return cls ? MSG(id, id, SEL, void *)((id)cls, SEL_allocWithZone, NULL) : NULL; }
DX_FN(objc_allocWithZone);
static id d_objc_alloc_init(Class cls) {
    id obj = d_objc_alloc(cls);
    return obj ? MSG(id, id, SEL)(obj, SEL_init) : NULL;
}
DX_FN(objc_alloc_init);
static id d_objc_opt_new(Class cls) { return cls ? MSG(id, id, SEL)((id)cls, SEL_new) : NULL; }
DX_FN(objc_opt_new);
static id d_objc_opt_self(id obj) { return obj ? MSG(id, id, SEL)(obj, SEL_self) : NULL; }
DX_FN(objc_opt_self);
static Class d_objc_opt_class(id obj) { return obj ? MSG(Class, id, SEL)(obj, SEL_class) : NULL; }
DX_FN(objc_opt_class);
static char d_objc_opt_isKindOfClass(id obj, Class cls) {
    return obj ? MSG(char, id, SEL, Class)(obj, SEL_isKindOfClass, cls) : 0;
}
DX_FN(objc_opt_isKindOfClass);
static char d_objc_opt_respondsToSelector(id obj, SEL sel) {
    return obj ? MSG(char, id, SEL, SEL)(obj, SEL_respondsToSelector, sel) : 0;
}
DX_FN(objc_opt_respondsToSelector);
