/* The C++ exception runtime (Itanium C++ ABI, "Level II"): throwing,
 * catching, the personality routine that reads each function's exception
 * table, std::exception_ptr and std::terminate. Objective-C exceptions are
 * C++ exceptions with a type record of their own, as on macOS, so @catch
 * and catch share all of it. src/loader/unwind.c walks the frames. */
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <unwind.h>

#include "cxx_internal.h"

struct cxa_exception {
    void *reserve;
    size_t refs; /* a dependent exception keeps the primary object here */
    const struct dx_type_info *type;
    void (*destructor)(void *);
    void (*unexpected)(void);
    void (*terminate)(void);
    struct cxa_exception *next; /* caught exceptions of this thread */
    int handlers;               /* negative while being rethrown */
    /* what the search phase found, for the cleanup phase to use */
    int switch_value;
    const uint8_t *action;
    const uint8_t *lsda;
    uintptr_t landing_pad;
    void *adjusted;
    struct _Unwind_Exception unwind;
};
_Static_assert(sizeof(struct cxa_exception) == 128, "libc++abi __cxa_exception LP64 size");

struct cxa_globals {
    struct cxa_exception *caught;
    unsigned uncaught;
};
static _Thread_local struct cxa_globals globals;

static const uint64_t CXX_CLASS = 0x434c4e47432b2b00;     /* "CLNGC++\0" */
static const uint64_t CXX_DEPENDENT = 0x434c4e47432b2b01; /* thrown from an exception_ptr */

static bool is_native(const struct _Unwind_Exception *u) { return (u->exception_class | 1) == CXX_DEPENDENT; }
static bool is_dependent(const struct _Unwind_Exception *u) { return u->exception_class == CXX_DEPENDENT; }
static struct cxa_exception *header_of(const struct _Unwind_Exception *u) {
    return (struct cxa_exception *)((char *)u - offsetof(struct cxa_exception, unwind));
}
static struct cxa_exception *header_of_object(void *object) { return (struct cxa_exception *)object - 1; }
static void *thrown_object(const struct _Unwind_Exception *u) {
    struct cxa_exception *h = header_of(u);
    return is_dependent(u) ? (void *)h->refs : (void *)(h + 1);
}

/* ---- terminate ------------------------------------------------------------ */

static void report_and_abort(void);
static void (*terminate_handler)(void) = report_and_abort;
static void (*objc_uncaught)(void *object);

static const char *type_name(const struct dx_type_info *t) {
    return (const char *)(t->name & (UINTPTR_MAX >> 1));
}

static void report_and_abort(void) {
    struct cxa_exception *h = globals.caught;
    if (!h) fprintf(stderr, "libc++abi: terminating\n");
    else if (!is_native(&h->unwind)) fprintf(stderr, "libc++abi: terminating due to uncaught foreign exception\n");
    else {
        void *object = thrown_object(&h->unwind);
        if (h->type->vptr == &dx_objc_ehtype_vtable[2] && objc_uncaught) objc_uncaught(*(void **)object);
        char *(*demangle)(const char *, char *, size_t *, int *) = dx_registry_lookup("___cxa_demangle");
        int status = -1;
        char *pretty = demangle ? demangle(type_name(h->type), NULL, NULL, &status) : NULL;
        const char *name = !status && pretty ? pretty : type_name(h->type);
        void *as_exception = object;
        if (dx_cxx_can_catch(&dx_cxx_ti_exception, h->type, &as_exception)) {
            const char *(*what)(void *) = (*(const char *(***)(void *))as_exception)[2];
            fprintf(stderr, "libc++abi: terminating due to uncaught exception of type %s: %s\n", name, what(as_exception));
        } else fprintf(stderr, "libc++abi: terminating due to uncaught exception of type %s\n", name);
    }
    abort();
}

static _Noreturn void run_terminate(void (*handler)(void)) {
    handler();
    dx_fatal("libc++abi: terminate_handler unexpectedly returned");
}
_Noreturn void dx_cxx_terminate(void) {
    struct cxa_exception *h = globals.caught;
    if (h && is_native(&h->unwind) && h->terminate) run_terminate(h->terminate);
    run_terminate(__atomic_load_n(&terminate_handler, __ATOMIC_ACQUIRE));
}
DX_EXPORT("__ZSt9terminatev", dx_cxx_terminate);

typedef void (*handler_fn)(void);
static handler_fn d_set_terminate(handler_fn f) {
    return __atomic_exchange_n(&terminate_handler, f ? f : report_and_abort, __ATOMIC_ACQ_REL);
}
DX_EXPORT("__ZSt13set_terminatePFvvE", d_set_terminate);
static handler_fn d_get_terminate(void) { return __atomic_load_n(&terminate_handler, __ATOMIC_ACQUIRE); }
DX_EXPORT("__ZSt13get_terminatev", d_get_terminate);

static handler_fn unexpected_handler = dx_cxx_terminate;
static handler_fn d_set_unexpected(handler_fn f) {
    return __atomic_exchange_n(&unexpected_handler, f ? f : dx_cxx_terminate, __ATOMIC_ACQ_REL);
}
DX_EXPORT("__ZSt14set_unexpectedPFvvE", d_set_unexpected);
static handler_fn d_get_unexpected(void) { return __atomic_load_n(&unexpected_handler, __ATOMIC_ACQUIRE); }
DX_EXPORT("__ZSt14get_unexpectedv", d_get_unexpected);
static void d_unexpected(void) { run_terminate(d_get_unexpected()); }
DX_EXPORT("__ZSt10unexpectedv", d_unexpected);

void dx_cxx_set_objc_uncaught(void (*handler)(void *object)) { objc_uncaught = handler; }

/* ---- objects -------------------------------------------------------------- */

void *dx_cxa_allocate_exception(size_t size) {
    struct cxa_exception *h = calloc(1, sizeof *h + size);
    if (!h) dx_cxx_terminate();
    return h + 1;
}
DX_EXPORT("___cxa_allocate_exception", dx_cxa_allocate_exception);
static void d_free_exception(void *object) { free(header_of_object(object)); }
DX_EXPORT("___cxa_free_exception", d_free_exception);
static void *d_allocate_dependent(void) { return dx_cxa_allocate_exception(0) - sizeof(struct cxa_exception); }
DX_EXPORT("___cxa_allocate_dependent_exception", d_allocate_dependent);
DX_EXPORT("___cxa_free_dependent_exception", free);

static void retain_object(void *object) {
    if (object) __atomic_add_fetch(&header_of_object(object)->refs, 1, __ATOMIC_RELAXED);
}
DX_EXPORT("___cxa_increment_exception_refcount", retain_object);
static void release_object(void *object) {
    if (!object) return;
    struct cxa_exception *h = header_of_object(object);
    if (__atomic_sub_fetch(&h->refs, 1, __ATOMIC_ACQ_REL)) return;
    if (h->destructor) h->destructor(object);
    free(h);
}
DX_EXPORT("___cxa_decrement_exception_refcount", release_object);

static void cleanup_primary(_Unwind_Reason_Code reason, struct _Unwind_Exception *u) {
    if (reason != _URC_FOREIGN_EXCEPTION_CAUGHT) dx_cxx_terminate();
    release_object(header_of(u) + 1);
}
static void cleanup_dependent(_Unwind_Reason_Code reason, struct _Unwind_Exception *u) {
    if (reason != _URC_FOREIGN_EXCEPTION_CAUGHT) dx_cxx_terminate();
    release_object(thrown_object(u));
    free(header_of(u));
}

/* ---- throw and catch ------------------------------------------------------ */

void *dx_cxa_begin_catch(void *arg) {
    struct _Unwind_Exception *u = arg;
    struct cxa_exception *h = header_of(u);
    if (!is_native(u)) {
        if (globals.caught) dx_cxx_terminate();
        globals.caught = h;
        return u + 1;
    }
    h->handlers = (h->handlers < 0 ? -h->handlers : h->handlers) + 1;
    if (h != globals.caught) {
        h->next = globals.caught;
        globals.caught = h;
    }
    globals.uncaught--;
    return h->adjusted;
}
DX_EXPORT("___cxa_begin_catch", dx_cxa_begin_catch);

static void *d_get_exception_ptr(void *arg) { return header_of(arg)->adjusted; }
DX_EXPORT("___cxa_get_exception_ptr", d_get_exception_ptr);

void dx_cxa_end_catch(void) {
    struct cxa_exception *h = globals.caught;
    if (!h) return;
    if (!is_native(&h->unwind)) {
        globals.caught = NULL;
        _Unwind_DeleteException(&h->unwind);
        return;
    }
    if (h->handlers < 0) { /* rethrown: it lives on in the new unwind */
        if (!++h->handlers) globals.caught = h->next;
        return;
    }
    if (--h->handlers) return;
    globals.caught = h->next;
    void *object = thrown_object(&h->unwind);
    if (is_dependent(&h->unwind)) free(h);
    release_object(object);
}
DX_EXPORT("___cxa_end_catch", dx_cxa_end_catch);

static _Noreturn void raise_unwind(struct _Unwind_Exception *u) {
    dx_unwind_sync();
    _Unwind_RaiseException(u);
    /* No handler anywhere: the stack is untouched, so a crash report shows
     * where the exception came from. */
    dx_cxa_begin_catch(u);
    dx_cxx_terminate();
}

void dx_cxa_throw(void *object, const void *type, void (*destructor)(void *)) {
    struct cxa_exception *h = header_of_object(object);
    h->refs = 1;
    h->type = type;
    h->destructor = destructor;
    h->unexpected = d_get_unexpected();
    h->terminate = d_get_terminate();
    h->unwind.exception_class = CXX_CLASS;
    h->unwind.exception_cleanup = cleanup_primary;
    globals.uncaught++;
    raise_unwind(&h->unwind);
}
DX_EXPORT("___cxa_throw", dx_cxa_throw);
static struct cxa_exception *d_init_primary(void *object, const void *type, void (*destructor)(void *)) {
    struct cxa_exception *h = header_of_object(object);
    h->refs = 0;
    h->type = type;
    h->destructor = destructor;
    h->unexpected = d_get_unexpected();
    h->terminate = d_get_terminate();
    h->unwind.exception_class = CXX_CLASS;
    h->unwind.exception_cleanup = cleanup_primary;
    return h;
}
DX_EXPORT("___cxa_init_primary_exception", d_init_primary);

void dx_cxa_rethrow(void) {
    struct cxa_exception *h = globals.caught;
    if (!h) dx_cxx_terminate();
    if (is_native(&h->unwind)) {
        h->handlers = -h->handlers;
        globals.uncaught++;
    } else globals.caught = NULL;
    raise_unwind(&h->unwind);
}
DX_EXPORT("___cxa_rethrow", dx_cxa_rethrow);

static const void *d_current_exception_type(void) {
    struct cxa_exception *h = globals.caught;
    return h && is_native(&h->unwind) ? h->type : NULL;
}
DX_EXPORT("___cxa_current_exception_type", d_current_exception_type);
static int d_uncaught_exceptions(void) { return (int)globals.uncaught; }
DX_EXPORT("__ZSt19uncaught_exceptionsv", d_uncaught_exceptions);
DX_EXPORT("___cxa_uncaught_exceptions", d_uncaught_exceptions);
static bool d_uncaught_exception(void) { return globals.uncaught != 0; }
DX_EXPORT("__ZSt18uncaught_exceptionv", d_uncaught_exception);
DX_EXPORT("___cxa_uncaught_exception", d_uncaught_exception);

/* ---- std::exception_ptr --------------------------------------------------- */

static void *d_current_primary(void) {
    struct cxa_exception *h = globals.caught;
    if (!h || !is_native(&h->unwind)) return NULL;
    void *object = thrown_object(&h->unwind);
    retain_object(object);
    return object;
}
DX_EXPORT("___cxa_current_primary_exception", d_current_primary);
static void d_rethrow_primary(void *object) {
    if (!object) return;
    struct cxa_exception *primary = header_of_object(object), *h = d_allocate_dependent();
    retain_object(object);
    h->refs = (size_t)object;
    h->type = primary->type;
    h->unexpected = d_get_unexpected();
    h->terminate = d_get_terminate();
    h->unwind.exception_class = CXX_DEPENDENT;
    h->unwind.exception_cleanup = cleanup_dependent;
    globals.uncaught++;
    raise_unwind(&h->unwind);
}
DX_EXPORT("___cxa_rethrow_primary_exception", d_rethrow_primary);

static void **d_current_exception(void **result) {
    *result = d_current_primary();
    return result;
}
DX_EXPORT("__ZSt17current_exceptionv", d_current_exception);
static void d_rethrow_exception(void **p) {
    d_rethrow_primary(*p);
    dx_cxx_terminate();
}
DX_EXPORT("__ZSt17rethrow_exceptionSt13exception_ptr", d_rethrow_exception);
static void d_ptr_copy(void **self, void *const *other) {
    *self = *other;
    retain_object(*self);
}
DX_EXPORT("__ZNSt13exception_ptrC1ERKS_", d_ptr_copy);
DX_EXPORT("__ZNSt13exception_ptrC2ERKS_", d_ptr_copy);
static void **d_ptr_assign(void **self, void *const *other) {
    void *old = *self;
    retain_object(*other);
    *self = *other;
    release_object(old);
    return self;
}
DX_EXPORT("__ZNSt13exception_ptraSERKS_", d_ptr_assign);
static void d_ptr_destroy(void **self) { release_object(*self); }
DX_EXPORT("__ZNSt13exception_ptrD1Ev", d_ptr_destroy);
DX_EXPORT("__ZNSt13exception_ptrD2Ev", d_ptr_destroy);

/* std::nested_exception: a vtable pointer, then an exception_ptr. */
static void d_nested_destroy(void **self) { release_object(self[1]); }
static void d_nested_delete(void **self) {
    release_object(self[1]);
    free(self);
}
static const char ts_nested[] = "St16nested_exception";
static const struct dx_type_info ti_nested = {&dx_cxx_class_typeinfo_vtable[2], (uintptr_t)ts_nested};
static void *vt_nested[] = {NULL, (void *)&ti_nested, d_nested_destroy, d_nested_delete};
static void d_nested_init(void **self) {
    self[0] = &vt_nested[2];
    self[1] = d_current_primary();
}
static void d_nested_rethrow(void *const *self) {
    d_rethrow_primary(self[1]);
    dx_cxx_terminate();
}
DX_EXPORT("__ZTSSt16nested_exception", ts_nested);
DX_EXPORT("__ZTISt16nested_exception", &ti_nested);
DX_EXPORT("__ZTVSt16nested_exception", vt_nested);
DX_EXPORT("__ZNSt16nested_exceptionC1Ev", d_nested_init);
DX_EXPORT("__ZNSt16nested_exceptionC2Ev", d_nested_init);
DX_EXPORT("__ZNSt16nested_exceptionD0Ev", d_nested_delete);
DX_EXPORT("__ZNSt16nested_exceptionD1Ev", d_nested_destroy);
DX_EXPORT("__ZNSt16nested_exceptionD2Ev", d_nested_destroy);
DX_EXPORT("__ZNKSt16nested_exception14rethrow_nestedEv", d_nested_rethrow);

/* ---- the personality routine ---------------------------------------------- */

static uint64_t get_uleb(const uint8_t **p) {
    uint64_t v = 0;
    for (int shift = 0;; shift += 7) {
        uint8_t b = *(*p)++;
        v |= (uint64_t)(b & 0x7f) << shift;
        if (!(b & 0x80)) return v;
    }
}
static int64_t get_sleb(const uint8_t **p) {
    uint64_t v = 0;
    int shift = 0;
    uint8_t b;
    do {
        b = *(*p)++;
        v |= (uint64_t)(b & 0x7f) << shift;
        shift += 7;
    } while (b & 0x80);
    if (shift < 64 && (b & 0x40)) v |= ~0ull << shift;
    return (int64_t)v;
}
static uintptr_t get_encoded(const uint8_t **p, uint8_t enc) {
    if (enc == 0xff) return 0;
    const uint8_t *at = *p;
    uintptr_t v = 0;
    switch (enc & 0x0f) {
    case 0x01: v = get_uleb(p); break;
    case 0x09: v = (uintptr_t)get_sleb(p); break;
    case 0x02: { uint16_t x; memcpy(&x, at, 2); v = x; *p += 2; break; }
    case 0x0a: { int16_t x; memcpy(&x, at, 2); v = (uintptr_t)(intptr_t)x; *p += 2; break; }
    case 0x03: { uint32_t x; memcpy(&x, at, 4); v = x; *p += 4; break; }
    case 0x0b: { int32_t x; memcpy(&x, at, 4); v = (uintptr_t)(intptr_t)x; *p += 4; break; }
    case 0x00: case 0x04: case 0x0c: memcpy(&v, at, 8); *p += 8; break;
    default: dx_cxx_terminate();
    }
    if (v && (enc & 0x70) == 0x10) v += (uintptr_t)at;
    if (v && (enc & 0x80)) v = *(uintptr_t *)v;
    return v;
}

struct type_table {
    const uint8_t *base;
    uint8_t enc;
};
static const struct dx_type_info *type_entry(struct type_table t, uint64_t index) {
    static const uint8_t sizes[16] = {8, 0, 2, 4, 8, 0, 0, 0, 0, 0, 2, 4, 8};
    const uint8_t *p = t.base - index * sizes[t.enc & 0x0f];
    return (const void *)get_encoded(&p, t.enc);
}
/* A throw() specification: a list of type indices that ends with 0. */
static bool violates_spec(struct type_table t, int64_t filter, const struct dx_type_info *thrown, void *object) {
    const uint8_t *p = t.base + (-filter - 1);
    for (uint64_t index; (index = get_uleb(&p));) {
        void *adjusted = object;
        if (thrown && dx_cxx_can_catch(type_entry(t, index), thrown, &adjusted)) return false;
    }
    return true;
}

struct handler {
    uintptr_t landing_pad;
    int switch_value;
    const uint8_t *action;
    void *adjusted;
    bool catches, terminate; /* neither: only a cleanup */
};

/* Finds what this frame does with the exception; false: nothing. */
static bool find_handler(struct _Unwind_Exception *u, struct _Unwind_Context *context, bool cleanups_only,
                         struct handler *out) {
    memset(out, 0, sizeof *out);
    const uint8_t *p = (const uint8_t *)_Unwind_GetLanguageSpecificData(context);
    if (!p) return false;
    bool native = is_native(u);
    void *object = native ? thrown_object(u) : u + 1;
    const struct dx_type_info *thrown = native ? header_of(u)->type : NULL;

    int before = 0;
    uintptr_t start = _Unwind_GetRegionStart(context), ip = _Unwind_GetIPInfo(context, &before) - !before - start;
    uint8_t enc = *p++;
    uintptr_t pads = enc == 0xff ? start : get_encoded(&p, enc);
    struct type_table types = {.enc = *p++};
    if (types.enc != 0xff) {
        uint64_t offset = get_uleb(&p);
        types.base = p + offset;
    }
    uint8_t site_enc = *p++;
    uint64_t sites_size = get_uleb(&p);
    const uint8_t *actions = p + sites_size;
    while (p < actions) {
        uintptr_t begin = get_encoded(&p, site_enc), size = get_encoded(&p, site_enc);
        uintptr_t pad = get_encoded(&p, site_enc);
        uint64_t action = get_uleb(&p);
        if (ip < begin) break;
        if (ip >= begin + size) continue;
        if (!pad) return false;
        out->landing_pad = pads + pad;
        out->adjusted = object;
        if (!action) return true;
        bool cleanup = false;
        for (const uint8_t *a = actions + action - 1;;) {
            out->action = a;
            int64_t filter = get_sleb(&a);
            const uint8_t *link = a;
            int64_t next = get_sleb(&a);
            if (!filter) cleanup = true;
            else if (!cleanups_only) {
                void *adjusted = object;
                bool match;
                if (filter < 0) match = violates_spec(types, filter, thrown, object);
                else {
                    const struct dx_type_info *type = type_entry(types, (uint64_t)filter);
                    match = !type || (thrown && dx_cxx_can_catch(type, thrown, &adjusted));
                }
                if (match) {
                    out->switch_value = (int)filter;
                    out->adjusted = adjusted;
                    out->catches = true;
                    return true;
                }
            }
            if (!next) break;
            a = link + next;
        }
        out->switch_value = 0;
        return cleanup;
    }
    /* A call from outside every listed range is one that must not throw. */
    out->terminate = out->catches = true;
    return true;
}

static _Unwind_Reason_Code enter_handler(struct _Unwind_Exception *u, struct _Unwind_Context *context,
                                         uintptr_t landing_pad, int switch_value) {
    _Unwind_SetGR(context, 0, (uintptr_t)u);                      /* rax */
    _Unwind_SetGR(context, 1, (uintptr_t)(intptr_t)switch_value); /* rdx */
    _Unwind_SetIP(context, landing_pad);
    return _URC_INSTALL_CONTEXT;
}

static _Unwind_Reason_Code personality(int version, _Unwind_Action actions, uint64_t exception_class,
                                       struct _Unwind_Exception *u, struct _Unwind_Context *context) {
    (void)exception_class;
    if (version != 1 || !u || !context) return _URC_FATAL_PHASE1_ERROR;
    struct cxa_exception *h = is_native(u) ? header_of(u) : NULL;
    struct handler found;
    if (actions & _UA_SEARCH_PHASE) {
        if (!find_handler(u, context, false, &found) || !found.catches) return _URC_CONTINUE_UNWIND;
        if (h) {
            h->switch_value = found.switch_value;
            h->action = found.action;
            h->lsda = (const uint8_t *)_Unwind_GetLanguageSpecificData(context);
            h->landing_pad = found.terminate ? 0 : found.landing_pad;
            h->adjusted = found.adjusted;
        }
        return _URC_HANDLER_FOUND;
    }
    if ((actions & _UA_HANDLER_FRAME) && h) {
        found.landing_pad = h->landing_pad;
        found.switch_value = h->switch_value;
        found.terminate = !h->landing_pad;
    } else if (!find_handler(u, context, !(actions & _UA_HANDLER_FRAME), &found)) return _URC_CONTINUE_UNWIND;
    if (found.terminate) {
        dx_cxa_begin_catch(u);
        dx_cxx_terminate();
    }
    return enter_handler(u, context, found.landing_pad, found.switch_value);
}
DX_EXPORT("___gxx_personality_v0", personality);
DX_EXPORT("___objc_personality_v0", personality);

/* Reached when a function throws something its throw() list leaves out: the
 * unexpected handler may throw a replacement; anything else ends the program. */
static void d_call_unexpected(void *arg) {
    struct _Unwind_Exception *u = arg;
    dx_cxa_begin_catch(u);
    run_terminate(is_native(u) && header_of(u)->unexpected ? header_of(u)->unexpected : d_get_unexpected());
}
DX_EXPORT("___cxa_call_unexpected", d_call_unexpected);

static struct cxa_globals *d_get_globals(void) { return &globals; }
DX_EXPORT("___cxa_get_globals", d_get_globals);
DX_EXPORT("___cxa_get_globals_fast", d_get_globals);
