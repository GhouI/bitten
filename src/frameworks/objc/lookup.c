/* Finding the method for a message: caches, method lists, +initialize,
 * forwarding, and the slow path of msgsend.S. */
#define _GNU_SOURCE
#include <malloc.h>
#include <string.h>

#include "runtime_internal.h"

struct empty_cache dx_objc_empty_cache_storage = {{0, 0}, {{0, 0}, {(SEL)1, (IMP)&dx_objc_empty_cache_storage}}};

DX_EXPORT("__objc_empty_cache", &dx_objc_empty_cache_storage);
static void *empty_vtable[2];
DX_EXPORT("__objc_empty_vtable", empty_vtable);

static struct cache *cache_new(size_t slots) {
    struct cache *c = calloc(1, sizeof *c + (slots + 1) * sizeof(struct cache_entry));
    c->mask = slots - 1;
    c->e[slots].sel = (SEL)1;
    c->e[slots].imp = (IMP)c;
    return c;
}

/* lock held */
static void cache_fill(Class cls, SEL sel, IMP imp) {
    struct cache *c = cls->cache;
    if (!c || c == EMPTY_CACHE || c->mask == 0 || (c->count + 1) * 4 > (c->mask + 1) * 3) {
        size_t slots = (!c || c == EMPTY_CACHE || c->mask == 0) ? 8 : (c->mask + 1) * 2;
        /* the old table may still be read by another thread: never freed */
        c = cache_new(slots);
        __atomic_store_n(&cls->cache, c, __ATOMIC_RELEASE);
    }
    size_t i = ((uintptr_t)sel >> 4) & c->mask;
    while (c->e[i].sel) {
        if (c->e[i].sel == sel) return;
        i = (i + 1) & c->mask;
    }
    c->e[i].imp = imp;
    __atomic_store_n(&c->e[i].sel, sel, __ATOMIC_RELEASE);
    c->count++;
}

void flush_caches(void) {
    pthread_mutex_lock(&dx_objc_lock);
    for (Class c = dx_objc_realized_list; c; c = RW(c)->next_realized) {
        __atomic_store_n(&c->cache, EMPTY_CACHE, __ATOMIC_RELEASE);
        RW(c)->rr_state = 0;
    }
    pthread_mutex_unlock(&dx_objc_lock);
}

/* ---- method lists ------------------------------------------------------- */

struct mlist *dx_objc_convert_methods(void *raw) {
    struct method_list_hdr *h = raw;
    if (!h || !h->count) return NULL;
    struct mlist *l = malloc(sizeof *l + h->count * sizeof(struct method));
    l->next = NULL;
    l->count = (int)h->count;
    uint32_t entsize = h->entsize_flags & 0xfffc;
    uint8_t *p = (uint8_t *)(h + 1);
    for (uint32_t i = 0; i < h->count; i++, p += entsize) {
        struct method *m = &l->m[i];
        if (h->entsize_flags & METHOD_LIST_SMALL) {
            struct small_method *s = (void *)p;
            const char *nameref = (const char *)&s->name + s->name;
            if (h->entsize_flags & METHOD_LIST_DIRECT_SEL) m->name = dx_objc_sel_intern_impl(nameref, 1);
            else m->name = dx_objc_sel_intern_impl(*(const char **)nameref, 1);
            m->types = (const char *)&s->types + s->types;
            m->imp = s->imp ? (IMP)((uintptr_t)&s->imp + s->imp) : NULL;
        } else {
            struct big_method *b = (void *)p;
            m->name = dx_objc_sel_intern_impl(b->name, 1);
            m->types = b->types;
            m->imp = (IMP)b->imp;
        }
    }
    return l;
}

struct method *dx_objc_find_in_class(Class cls, SEL sel) {
    for (struct mlist *l = RW(cls)->methods; l; l = l->next)
        for (int i = 0; i < l->count; i++)
            if (l->m[i].name == sel) return &l->m[i];
    return NULL;
}

struct method *dx_objc_find_method(Class cls, SEL sel) {
    for (Class c = cls; c; c = c->superclass) {
        if (!class_realized(c)) realize_class(c);
        struct method *m = dx_objc_find_in_class(c, sel);
        if (m) return m;
    }
    return NULL;
}

IMP class_lookup_imp(Class cls, SEL sel) {
    pthread_mutex_lock(&dx_objc_lock);
    if (!class_realized(cls)) realize_class(cls);
    struct method *m = dx_objc_find_method(cls, sel);
    pthread_mutex_unlock(&dx_objc_lock);
    return m ? m->imp : NULL;
}

/* ---- +initialize --------------------------------------------------------- */

static pthread_mutex_t init_lock = PTHREAD_MUTEX_INITIALIZER;

void ensure_initialized(Class cls) {
    if (!cls) return;
    if (RW(cls)->flags & RW_PLACEHOLDER) return; /* nothing to initialize; real messages report */
    if (__atomic_load_n(&RW(cls)->flags, __ATOMIC_ACQUIRE) & RW_INITIALIZED) return;
    if (cls->superclass) ensure_initialized(cls->superclass);
    pthread_mutex_lock(&init_lock);
    struct class_rw *rw = RW(cls);
    for (;;) {
        if (__atomic_load_n(&rw->flags, __ATOMIC_ACQUIRE) & RW_INITIALIZED) {
            pthread_mutex_unlock(&init_lock);
            return;
        }
        if (!(rw->flags & RW_INITIALIZING)) break;
        if (pthread_equal(rw->init_thread, pthread_self())) {
            pthread_mutex_unlock(&init_lock);
            return; /* message sent from inside +initialize */
        }
        pthread_cond_wait(&dx_objc_init_cond, &init_lock);
    }
    __atomic_fetch_or(&rw->flags, RW_INITIALIZING, __ATOMIC_RELAXED);
    rw->init_thread = pthread_self();
    pthread_mutex_unlock(&init_lock);

    MSG(void, id, SEL)((id)cls, SEL_initialize);

    pthread_mutex_lock(&init_lock);
    __atomic_fetch_and(&rw->flags, ~RW_INITIALIZING, __ATOMIC_RELAXED);
    __atomic_fetch_or(&rw->flags, RW_INITIALIZED, __ATOMIC_RELEASE);
    pthread_cond_broadcast(&dx_objc_init_cond);
    pthread_mutex_unlock(&init_lock);
}

/* ---- slow-path lookup (called from msgsend.S) ---------------------------- */

extern int dx_stub_mode; /* BITTEN_STUBS=zero */

/* With BITTEN_STUBS=zero, says once per class and selector that nothing
 * answers and lets the message return zero, as missing functions do. */
int dx_objc_stub_message(Class cls, int meta, SEL sel) {
    static struct { Class cls; SEL sel; } seen[1024];
    static _Atomic unsigned count;
    if (!dx_stub_mode) return 0;
    unsigned n = count < 1024 ? count : 1024;
    for (unsigned i = 0; i < n; i++)
        if (seen[i].cls == cls && seen[i].sel == sel) return 1;
    unsigned at = count++;
    if (at < 1024) { seen[at].cls = cls; seen[at].sel = sel; }
    fprintf(stderr, "bitten: objc: %c[%s %s]: unrecognized selector (returning 0)\n", meta ? '+' : '-',
            class_name(cls), sel);
    return 1;
}

static id unrecognized(id self, SEL sel) {
    Class cls = objc_class_of(self);
    int meta = class_realized(cls) && class_is_meta(cls);
    Class named = meta ? (Class)self : cls;
    if (dx_objc_stub_message(named, meta, sel)) return NULL;
    if (class_realized(named) && (RW(named)->flags & RW_PLACEHOLDER))
        dx_fatal("objc: %c[%s %s]: class %s is not implemented in bitten yet", meta ? '+' : '-',
                 class_name(named), sel, class_name(named));
    dx_fatal("objc: %c[%s %s]: unrecognized selector sent to %s %p\n"
             "  (no compatible forwarding handler)",
             meta ? '+' : '-', class_name(meta ? (Class)self : cls), sel, meta ? "class" : "instance",
             (void *)self);
}

/* Dispatch passes a snapshot of the original SysV call. Foundation owns
 * the type encoding and NSInvocation; libobjc does not link against it. */
extern void dx_objc_forward(void), dx_objc_forward_stret(void), dx_objc_forward_fpret(void);

static IMP invocation_forwarder(Class cls) {
    Class invocation = (Class)dx_objc_lookup_class("NSInvocation");
    if (!invocation) return NULL;
    if (!class_lookup_imp(cls, SEL_methodSignatureForSelector) ||
        !class_lookup_imp(cls, SEL_forwardInvocation))
        return NULL;
    return class_lookup_imp(invocation->isa,
                            sel_intern("_bittenForwardReceiver:selector:registers:vectors:stack:mode:result:"));
}

void dx_objc_forward_frame(const uint64_t *gp, const uint64_t *xmm,
                           const uint64_t *stack, int mode, uint64_t *result) {
    int stret = (mode == 1);
    memset(result, 0, 4 * sizeof(*result));
    if (stret) result[0] = gp[0];
    id receiver = (id)(uintptr_t)gp[stret];
    SEL sel = (SEL)(uintptr_t)gp[stret + 1];
    if (!receiver) return;
    Class cls = objc_class_of(receiver);
    int meta = class_realized(cls) && class_is_meta(cls);
    Class named = meta ? (Class)receiver : cls;
    if (class_realized(named) && (RW(named)->flags & RW_PLACEHOLDER)) {
        unrecognized(receiver, sel);
        return;
    }

    if (sel != SEL_methodSignatureForSelector && sel != SEL_forwardInvocation &&
        sel != SEL_doesNotRecognizeSelector) {
        Class invocation = (Class)dx_objc_lookup_class("NSInvocation");
        IMP bridge = invocation_forwarder(cls);
        if (bridge) {
            SEL entry = sel_intern("_bittenForwardReceiver:selector:registers:vectors:stack:mode:result:");
            if (((signed char (*)(id, SEL, id, SEL, const uint64_t *, const uint64_t *,
                                  const uint64_t *, int, uint64_t *))bridge)
                ((id)invocation, entry, receiver, sel, gp, xmm, stack, mode, result))
                return;
        }
    }

    static _Atomic int dumped;
    if (!dumped++) dx_objc_selector_dump();
    if (dx_objc_stub_message(named, meta, sel)) return;
    if (sel != SEL_doesNotRecognizeSelector) {
        IMP dnr = class_lookup_imp(cls, SEL_doesNotRecognizeSelector);
        if (dnr) {
            ((void (*)(id, SEL, SEL))dnr)(receiver, SEL_doesNotRecognizeSelector, sel);
            return;
        }
    }
    unrecognized(receiver, sel);
}

static IMP objc_lookup_impl(id *receiver_slot, SEL sel, Class cls, int mode, int depth) {
    id receiver = *receiver_slot;
    if ((uintptr_t)receiver & 1) {
        const char *missing = dx_stub_value_name((uintptr_t)receiver);
        if (missing) dx_fatal("objc: message %s sent to object constant %s, which is not implemented in bitten yet", sel, missing);
        dx_fatal("objc: message %s sent to tagged pointer %p; tagged objects are not supported", sel,
                 (void *)receiver);
    }
    pthread_mutex_lock(&dx_objc_lock);
    if (!class_realized(cls)) realize_class(cls);
    Class inst = cls;
    if (class_is_meta(cls)) {
        /* the receiver is a class object */
        inst = (Class)receiver;
        if (!class_realized(inst)) realize_class(inst);
    }
    pthread_mutex_unlock(&dx_objc_lock);
    ensure_initialized(inst);

    for (int attempt = 0; attempt < 2; attempt++) {
        pthread_mutex_lock(&dx_objc_lock);
        struct method *m = dx_objc_find_method(cls, sel);
        if (m && m->imp) {
            if (RW(inst)->flags & RW_INITIALIZED) cache_fill(cls, sel, m->imp);
            IMP imp = m->imp;
            pthread_mutex_unlock(&dx_objc_lock);
            return imp;
        }
        /* Step 1: dynamic method resolution, once */
        SEL rsel = class_is_meta(cls) ? SEL_resolveClassMethod : SEL_resolveInstanceMethod;
        struct method *res = (attempt == 0 && !(RW(inst)->flags & RW_PLACEHOLDER))
                                 ? dx_objc_find_method(inst->isa, rsel)
                                 : NULL;
        pthread_mutex_unlock(&dx_objc_lock);
        if (!res || !res->imp) break;
        if (!((char (*)(id, SEL, SEL))res->imp)((id)inst, rsel, sel)) break;
    }

    /* Step 2: fast forwarding target */
    if (sel != SEL_forwardingTargetForSelector && depth < 16 && !(RW(inst)->flags & RW_PLACEHOLDER)) {
        Class recv_cls = objc_class_of(receiver);
        IMP fwd = class_lookup_imp(recv_cls, SEL_forwardingTargetForSelector);
        if (fwd) {
            id target = ((id (*)(id, SEL, SEL))fwd)(receiver, SEL_forwardingTargetForSelector, sel);
            if (target && target != receiver) {
                *receiver_slot = target;
                return objc_lookup_impl(receiver_slot, sel, objc_class_of(target), mode, depth + 1);
            }
        }
    }

    /* Step 3 & 4: full NSInvocation forwarding -> doesNotRecognizeSelector: */
    if (mode == 0) return (IMP)dx_objc_forward;
    if (mode == 1) return (IMP)dx_objc_forward_stret;
    if (mode == 2) return (IMP)dx_objc_forward_fpret;
    return (IMP)unrecognized;
}

IMP dx_objc_lookup(id *receiver_slot, SEL sel, Class cls, int mode) {
    return objc_lookup_impl(receiver_slot, sel, cls, mode, 0);
}

/* ---- dispatch entry points ---- */
void dx_objc_msgSend_fpret(void), dx_objc_msgSend_fp2ret(void), dx_objc_msgSend_stret(void),
    dx_objc_msgSendSuper(void), dx_objc_msgSendSuper2(void), dx_objc_msgSendSuper_stret(void),
    dx_objc_msgSendSuper2_stret(void), dx_method_invoke(void), dx_method_invoke_stret(void);
void (*const dx_objc_msgSend_ptr)(void) = dx_objc_msgSend;
DX_EXPORT("_objc_msgSend", dx_objc_msgSend);
DX_EXPORT("_objc_msgSend_fpret", dx_objc_msgSend_fpret);
DX_EXPORT("_objc_msgSend_fp2ret", dx_objc_msgSend_fp2ret);
DX_EXPORT("_objc_msgSend_stret", dx_objc_msgSend_stret);
DX_EXPORT("_objc_msgSendSuper", dx_objc_msgSendSuper);
DX_EXPORT("_objc_msgSendSuper2", dx_objc_msgSendSuper2);
DX_EXPORT("_objc_msgSendSuper_stret", dx_objc_msgSendSuper_stret);
DX_EXPORT("_objc_msgSendSuper2_stret", dx_objc_msgSendSuper2_stret);
DX_EXPORT("_method_invoke", dx_method_invoke);
DX_EXPORT("_method_invoke_stret", dx_method_invoke_stret);
DX_EXPORT("__objc_msgForward", dx_objc_forward);
DX_EXPORT("__objc_msgForward_stret", dx_objc_forward_stret);
