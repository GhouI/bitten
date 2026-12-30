/* Runtime API: selectors, objects, classes, methods, class pairs and
 * imp_implementationWithBlock. */
#define _GNU_SOURCE
#include <malloc.h>
#include <string.h>
#include <sys/mman.h>

#include "runtime_internal.h"

/* Dispatch passes a snapshot of the original SysV call. Foundation owns
 * the type encoding and NSInvocation; libobjc does not link against it. */
extern void dx_objc_forward(void), dx_objc_forward_stret(void), dx_objc_forward_fpret(void);

void *dx_image_section(const struct dx_image *img, const char *sect, size_t *size);

/* ---- public runtime API ---------------------------------------------------- */

static SEL d_sel_registerName(const char *name) { return sel_intern(name); }
DX_FN(sel_registerName);
DX_EXPORT("_sel_getUid", d_sel_registerName);
const char *d_sel_getName(SEL sel) { return sel ? sel : "<null selector>"; }
DX_FN(sel_getName);
static char d_sel_isEqual(SEL a, SEL b) { return a == b; }
DX_FN(sel_isEqual);
static char d_sel_isMapped(SEL s) { return s != NULL; }
DX_FN(sel_isMapped);

dx_class dx_objc_lookup_class(const char *name) {
    if (!name) return NULL;
    pthread_mutex_lock(&dx_objc_lock);
    Class c = dx_objc_class_table_get(name);
    if (c && !class_realized(c)) realize_class(c);
    pthread_mutex_unlock(&dx_objc_lock);
    return (dx_class)c;
}
static Class d_objc_getClass(const char *name) {
    Class c = (Class)dx_objc_lookup_class(name);
    if (!c) dx_log(2, "objc_getClass(%s): no such class", name ? name : "(null)");
    return c;
}
DX_FN(objc_getClass);
DX_EXPORT("_objc_lookUpClass", d_objc_getClass);
static Class d_objc_getRequiredClass(const char *name) {
    Class c = d_objc_getClass(name);
    if (!c) dx_fatal("objc_getRequiredClass: class %s not found", name);
    return c;
}
DX_FN(objc_getRequiredClass);
static Class d_objc_getMetaClass(const char *name) {
    Class c = d_objc_getClass(name);
    return c ? c->isa : NULL;
}
DX_FN(objc_getMetaClass);

Class d_object_getClass(id obj) { return obj ? objc_class_of(obj) : NULL; }
DX_FN(object_getClass);
static Class d_object_setClass(id obj, Class cls) {
    if (!obj) return NULL;
    Class old = obj->isa;
    obj->isa = cls;
    return old;
}
DX_FN(object_setClass);
static const char *d_object_getClassName(id obj) { return obj ? class_name(objc_class_of(obj)) : "nil"; }
DX_FN(object_getClassName);
static char d_object_isClass(id obj) {
    if (!obj) return 0;
    Class c = objc_class_of(obj);
    return class_realized(c) && class_is_meta(c);
}
DX_FN(object_isClass);

static const char *d_class_getName(Class cls) { return cls ? class_name(cls) : "nil"; }
DX_FN(class_getName);
static Class d_class_getSuperclass(Class cls) { return cls ? cls->superclass : NULL; }
DX_FN(class_getSuperclass);
/* Re-parents a class and its metaclass (deprecated, still exported).
 * Toll-free bridging uses it to put a CF type's class under its public
 * class once that class is loaded (CTFont under NSFont). */
static Class d_class_setSuperclass(Class cls, Class super) {
    if (!cls || !super) return NULL;
    pthread_mutex_lock(&dx_objc_lock);
    realize_class(cls);
    realize_class(super);
    Class old = cls->superclass;
    cls->superclass = super;
    if (cls->isa && super->isa) cls->isa->superclass = super->isa;
    pthread_mutex_unlock(&dx_objc_lock);
    flush_caches();
    return old;
}
DX_FN(class_setSuperclass);
static char d_class_isMetaClass(Class cls) {
    if (!cls) return 0;
    REALIZED(cls);
    return class_is_meta(cls);
}
DX_FN(class_isMetaClass);
static size_t d_class_getInstanceSize(Class cls) {
    if (!cls) return 0;
    REALIZED(cls);
    return (RW(cls)->instance_size + 7) & ~(size_t)7;
}
DX_FN(class_getInstanceSize);
static int d_class_getVersion(Class cls) { return cls && class_realized(cls) ? RW(cls)->version : 0; }
DX_FN(class_getVersion);
static void d_class_setVersion(Class cls, int v) {
    if (!cls) return;
    pthread_mutex_lock(&dx_objc_lock);
    if (!class_realized(cls)) realize_class(cls);
    RW(cls)->version = v;
    pthread_mutex_unlock(&dx_objc_lock);
}
DX_FN(class_setVersion);

static Method d_class_getInstanceMethod(Class cls, SEL sel) {
    if (!cls || !sel) return NULL;
    pthread_mutex_lock(&dx_objc_lock);
    if (!class_realized(cls)) realize_class(cls);
    Method m = dx_objc_find_method(cls, sel);
    pthread_mutex_unlock(&dx_objc_lock);
    return m;
}
DX_FN(class_getInstanceMethod);
static Method d_class_getClassMethod(Class cls, SEL sel) {
    if (!cls) return NULL;
    REALIZED(cls);
    return d_class_getInstanceMethod(class_is_meta(cls) ? cls : cls->isa, sel);
}
DX_FN(class_getClassMethod);

static IMP d_class_getMethodImplementation(Class cls, SEL sel) {
    if (!cls || !sel) return NULL;
    IMP imp = class_lookup_imp(cls, sel);
    return imp ? imp : (IMP)dx_objc_forward;
}
DX_FN(class_getMethodImplementation);
static IMP d_class_getMethodImplementation_stret(Class cls, SEL sel) {
    if (!cls || !sel) return NULL;
    IMP imp = class_lookup_imp(cls, sel);
    return imp ? imp : (IMP)dx_objc_forward_stret;
}
DX_FN(class_getMethodImplementation_stret);
static char d_class_respondsToSelector(Class cls, SEL sel) {
    return cls && sel && class_lookup_imp(cls, sel) != NULL;
}
DX_FN(class_respondsToSelector);

static char d_class_addMethod(Class cls, SEL sel, IMP imp, const char *types) {
    if (!cls || !sel || !imp) return 0;
    pthread_mutex_lock(&dx_objc_lock);
    if (!class_realized(cls)) realize_class(cls);
    int exists = dx_objc_find_in_class(cls, sel) != NULL;
    pthread_mutex_unlock(&dx_objc_lock);
    if (exists) return 0;
    add_method(cls, sel, imp, types);
    flush_caches();
    return 1;
}
DX_FN(class_addMethod);
static IMP d_class_replaceMethod(Class cls, SEL sel, IMP imp, const char *types) {
    if (!cls || !sel || !imp) return NULL;
    pthread_mutex_lock(&dx_objc_lock);
    if (!class_realized(cls)) realize_class(cls);
    struct method *m = dx_objc_find_in_class(cls, sel);
    IMP old = NULL;
    if (m) {
        old = m->imp;
        m->imp = imp;
    }
    pthread_mutex_unlock(&dx_objc_lock);
    if (!m) add_method(cls, sel, imp, types);
    flush_caches();
    return old;
}
DX_FN(class_replaceMethod);

Method *d_class_copyMethodList(Class cls, unsigned *count) {
    if (count) *count = 0;
    if (!cls) return NULL;
    pthread_mutex_lock(&dx_objc_lock);
    if (!class_realized(cls)) realize_class(cls);
    unsigned n = 0;
    for (struct mlist *l = RW(cls)->methods; l; l = l->next) n += l->count;
    Method *out = n ? dx_malloc((n + 1) * sizeof *out) : NULL;
    unsigned k = 0;
    for (struct mlist *l = RW(cls)->methods; l && out; l = l->next)
        for (int i = 0; i < l->count; i++) out[k++] = &l->m[i];
    if (out) out[k] = NULL;
    pthread_mutex_unlock(&dx_objc_lock);
    if (count) *count = n;
    return out;
}
DX_FN(class_copyMethodList);

void dx_objc_methods_note(const void *cls) {
    static const void *seen[256];
    static int nseen;
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    const char *name = class_name((Class)cls);
    if (!name || !strstr(name, dx_objc_methods_of)) return;
    pthread_mutex_lock(&lock);
    for (int i = 0; i < nseen; i++)
        if (seen[i] == cls) {
            pthread_mutex_unlock(&lock);
            return;
        }
    if (nseen < 256) seen[nseen++] = cls;
    pthread_mutex_unlock(&lock);
    unsigned n = 0;
    Method *ms = d_class_copyMethodList((Class)cls, &n);
    fprintf(stderr, "bitten: %s made; methods:", name);
    for (unsigned i = 0; i < n; i++) fprintf(stderr, " %s@%p", ms[i]->name, (void *)ms[i]->imp);
    fprintf(stderr, "\n");
    dx_free(ms);
}

static SEL d_method_getName(Method m) { return m ? m->name : NULL; }
DX_FN(method_getName);
static IMP d_method_getImplementation(Method m) { return m ? m->imp : NULL; }
DX_FN(method_getImplementation);
static const char *d_method_getTypeEncoding(Method m) { return m ? m->types : NULL; }
DX_FN(method_getTypeEncoding);
static IMP d_method_setImplementation(Method m, IMP imp) {
    if (!m) return NULL;
    IMP old = m->imp;
    m->imp = imp;
    flush_caches();
    return old;
}
DX_FN(method_setImplementation);
static void d_method_exchangeImplementations(Method a, Method b) {
    if (!a || !b) return;
    IMP t = a->imp;
    a->imp = b->imp;
    b->imp = t;
    flush_caches();
}
DX_FN(method_exchangeImplementations);

/* Skip one type in an Objective-C type encoding. */
static const char *skip_type(const char *t) {
    while (*t && strchr("rnNoORV", *t)) t++; /* qualifiers */
    if (*t == '{' || *t == '(' || *t == '[') {
        char open = *t, close = open == '{' ? '}' : open == '(' ? ')' : ']';
        int depth = 0;
        do {
            if (*t == open) depth++;
            else if (*t == close) depth--;
            t++;
        } while (*t && depth);
    } else if (*t == '^') {
        return skip_type(t + 1);
    } else if (*t == '@' && t[1] == '?') {
        t += 2;
    } else if (*t == '@' && t[1] == '"') {
        t += 2;
        while (*t && *t != '"') t++;
        if (*t) t++;
    } else if (*t == 'b') {
        t++;
    } else if (*t) {
        t++;
    }
    while (*t == '+' || *t == '-' || (*t >= '0' && *t <= '9')) t++; /* frame offset */
    return t;
}
static unsigned d_method_getNumberOfArguments(Method m) {
    if (!m || !m->types) return 0;
    const char *t = skip_type(m->types);
    unsigned n = 0;
    while (*t) {
        t = skip_type(t);
        n++;
    }
    return n;
}
DX_FN(method_getNumberOfArguments);
static char *copy_type_range(const char *a, const char *b) {
    while (b > a && (b[-1] == '+' || b[-1] == '-' || (b[-1] >= '0' && b[-1] <= '9'))) b--;
    char *out = dx_malloc((size_t)(b - a) + 1);
    memcpy(out, a, (size_t)(b - a));
    out[b - a] = 0;
    return out;
}
static char *d_method_copyReturnType(Method m) {
    if (!m || !m->types) return NULL;
    return copy_type_range(m->types, skip_type(m->types));
}
DX_FN(method_copyReturnType);
static char *d_method_copyArgumentType(Method m, unsigned index) {
    if (!m || !m->types) return NULL;
    const char *t = skip_type(m->types);
    for (unsigned i = 0; *t; i++) {
        const char *next = skip_type(t);
        if (i == index) return copy_type_range(t, next);
        t = next;
    }
    return NULL;
}
DX_FN(method_copyArgumentType);
static void d_method_getReturnType(Method m, char *dst, size_t len) {
    char *t = d_method_copyReturnType(m);
    if (len) {
        strncpy(dst, t ? t : "", len - 1);
        dst[len - 1] = 0;
    }
    dx_free(t);
}
DX_FN(method_getReturnType);

/* ---- class pairs ---- */
static Class d_objc_allocateClassPair(Class super, const char *name, size_t extra) {
    if (!name || dx_objc_lookup_class(name)) return NULL;
    return make_class(NULL, NULL, super, name, extra);
}
DX_FN(objc_allocateClassPair);
static void d_objc_registerClassPair(Class cls) {
    if (cls) dx_objc_register_class(cls);
}
DX_FN(objc_registerClassPair);
static void d_objc_disposeClassPair(Class cls) { (void)cls; /* classes are kept: caches may reference them */ }
DX_FN(objc_disposeClassPair);

static int d_objc_getClassList(Class *buffer, int max) {
    pthread_mutex_lock(&dx_objc_lock);
    int n = 0;
    for (size_t i = 0; i < dx_objc_class_cap; i++) {
        if (!dx_objc_class_table[i].name) continue;
        if (buffer && n < max) buffer[n] = dx_objc_class_table[i].cls;
        n++;
    }
    pthread_mutex_unlock(&dx_objc_lock);
    return n;
}
DX_FN(objc_getClassList);
Class *d_objc_copyClassList(unsigned *count) {
    int n = d_objc_getClassList(NULL, 0);
    Class *out = dx_malloc((n + 1) * sizeof *out);
    n = d_objc_getClassList(out, n);
    out[n] = NULL;
    if (count) *count = (unsigned)n;
    return out;
}
DX_FN(objc_copyClassList);

/* ---- block-backed IMP trampolines & introspection extras ---------------- */
extern void *dx_block_copy(const void *b);
extern void dx_block_release(const void *b);

struct block_imp_slot {
    uint8_t code[32];
    void *block;
};
static struct block_imp_slot *block_imp_pool;
static size_t block_imp_used, block_imp_cap;
static pthread_mutex_t block_imp_lock = PTHREAD_MUTEX_INITIALIZER;

static IMP d_imp_implementationWithBlock(id block) {
    if (!block) return NULL;
    void *copied = dx_block_copy(block);
    if (!copied) return NULL;
    void *invoke = *((void **)((uint8_t *)copied + 16));
    pthread_mutex_lock(&block_imp_lock);
    if (block_imp_used == block_imp_cap) {
        size_t page = 4096;
        struct block_imp_slot *p = mmap(NULL, page, PROT_READ | PROT_WRITE | PROT_EXEC,
                                        MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (p == MAP_FAILED) {
            pthread_mutex_unlock(&block_imp_lock);
            dx_block_release(copied);
            return NULL;
        }
        block_imp_pool = p;
        block_imp_used = 0;
        block_imp_cap = page / sizeof *p;
    }
    struct block_imp_slot *slot = &block_imp_pool[block_imp_used++];
    slot->block = copied;
    /* mov rsi, rdi; movabs rdi, copied; movabs r11, invoke; jmp r11 */
    uint8_t *c = slot->code;
    c[0] = 0x48; c[1] = 0x89; c[2] = 0xfe;
    c[3] = 0x48; c[4] = 0xbf; memcpy(c + 5, &copied, 8);
    c[13] = 0x49; c[14] = 0xbb; memcpy(c + 15, &invoke, 8);
    c[23] = 0x41; c[24] = 0xff; c[25] = 0xe3;
    pthread_mutex_unlock(&block_imp_lock);
    return (IMP)slot->code;
}
DX_FN(imp_implementationWithBlock);

static const uint8_t *d_class_getIvarLayout(Class cls) {
    if (!cls) return NULL;
    REALIZED(cls);
    return RW(cls)->ro->ivar_layout;
}
DX_FN(class_getIvarLayout);

static const uint8_t *d_class_getWeakIvarLayout(Class cls) {
    if (!cls) return NULL;
    REALIZED(cls);
    return RW(cls)->ro->weak_ivar_layout;
}
DX_FN(class_getWeakIvarLayout);

static void d_class_setIvarLayout(Class cls, const uint8_t *layout) {
    if (!cls) return;
    REALIZED(cls);
    struct class_rw *rw = RW(cls);
    if ((rw->flags & RW_DYNAMIC) && !(rw->flags & RW_REGISTERED))
        ((struct class_ro *)rw->ro)->ivar_layout = layout;
}
DX_FN(class_setIvarLayout);

static void d_class_setWeakIvarLayout(Class cls, const uint8_t *layout) {
    if (!cls) return;
    REALIZED(cls);
    struct class_rw *rw = RW(cls);
    if ((rw->flags & RW_DYNAMIC) && !(rw->flags & RW_REGISTERED))
        ((struct class_ro *)rw->ro)->weak_ivar_layout = layout;
}
DX_FN(class_setWeakIvarLayout);

static const char **d_objc_copyClassNamesForImage(const char *image, unsigned *out_count) {
    if (out_count) *out_count = 0;
    if (!image) return NULL;
    uint32_t n = dx_image_count();
    const struct dx_image *target = NULL;
    for (uint32_t i = 0; i < n; i++) {
        const char *name = dx_image_name(i);
        if (name && !strcmp(name, image)) {
            target = dx_image_for_address(dx_image_header(i), NULL, NULL);
            break;
        }
    }
    if (!target) return NULL;
    size_t bytes = 0;
    Class *classes = dx_image_section(target, "__objc_classlist", &bytes);
    size_t count = classes ? bytes / sizeof(Class) : 0;
    const char **out = dx_malloc((count + 1) * sizeof *out);
    if (!out) return NULL;
    size_t k = 0;
    for (size_t i = 0; i < count; i++) {
        const char *cname = d_class_getName(classes[i]);
        if (cname) out[k++] = cname;
    }
    out[k] = NULL;
    if (out_count) *out_count = (unsigned)k;
    return out;
}
DX_FN(objc_copyClassNamesForImage);

static const char *d_class_getImageName(Class cls) {
    if (!cls) return NULL;
    const char *img = NULL;
    if (dx_image_for_address(cls, &img, NULL)) return img;
    const struct class_ro *ro = class_realized(cls)
        ? RW(cls)->ro
        : (const struct class_ro *)(cls->bits & CLASS_DATA_MASK);
    if (ro) {
        if (dx_image_for_address(ro, &img, NULL)) return img;
        if (ro->name && dx_image_for_address(ro->name, &img, NULL)) return img;
        if (ro->base_methods && dx_image_for_address(ro->base_methods, &img, NULL)) return img;
        if (ro->ivars && dx_image_for_address(ro->ivars, &img, NULL)) return img;
    }
    return NULL;
}
DX_FN(class_getImageName);

static Class d_objc_initializeClassPair(Class super, const char *name, Class cls, Class meta) {
    (void)super; (void)name; (void)meta;
    return cls;
}
DX_FN(objc_initializeClassPair);

/* A class as the compiler writes them, but which no image lists: the Swift
 * runtime makes generic classes so, and hands them over here. */
static Class d_objc_readClassPair(Class cls, const void *image_info) {
    (void)image_info;
    if (!cls) return NULL;
    pthread_mutex_lock(&dx_objc_lock);
    const char *name = class_name(cls);
    Class there = name ? dx_objc_class_table_get(name) : NULL;
    if (there && there != cls) cls = NULL;
    else {
        if (name && !there) dx_objc_class_table_put(name, cls);
        realize_class(cls);
    }
    pthread_mutex_unlock(&dx_objc_lock);
    return cls;
}
DX_FN(objc_readClassPair);
/* A reference to a class whose metadata Swift has yet to make has its low
 * bit set, and leads to the function that makes it. */
static Class d_objc_loadClassref(Class *reference) {
    struct stub { uintptr_t isa; Class (*initializer)(void *stub, void *unused); };
    uintptr_t there = __atomic_load_n((uintptr_t *)reference, __ATOMIC_ACQUIRE);
    if (!(there & 1)) return (Class)there;
    struct stub *stub = (struct stub *)(there & ~(uintptr_t)1);
    Class made = stub->initializer(stub, NULL);
    __atomic_store_n((uintptr_t *)reference, (uintptr_t)made, __ATOMIC_RELEASE);
    return made;
}
DX_FN(objc_loadClassref);
