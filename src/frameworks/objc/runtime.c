/* Objective-C runtime: images as the loader brings them in, +load, and
 * start-up. Written against the documented modern Objective-C ABI. */
#define _GNU_SOURCE
#include <malloc.h>
#include <string.h>

#include "runtime_internal.h"

pthread_mutex_t dx_objc_lock;
pthread_cond_t dx_objc_init_cond = PTHREAD_COND_INITIALIZER;

/* ---- image loading (called by the loader) -------------------------------- */

struct dx_image;
void *dx_image_section(const struct dx_image *img, const char *sect, size_t *size);

struct pending_load {
    struct pending_load *next;
    Class cls;            /* class +load */
    struct category *cat; /* or category +load */
};
static struct pending_load *load_head, **load_tail = &load_head;
struct protocol **dx_objc_protocol_table;
size_t dx_objc_protocol_count, dx_objc_protocol_cap;
static struct objc_class protocol_class, protocol_meta;

static struct protocol *protocol_canonical(struct protocol *p) {
    for (size_t i = 0; i < dx_objc_protocol_count; i++)
        if (!strcmp(dx_objc_protocol_table[i]->name, p->name)) return dx_objc_protocol_table[i];
    if (dx_objc_protocol_count == dx_objc_protocol_cap) {
        dx_objc_protocol_cap = dx_objc_protocol_cap ? dx_objc_protocol_cap * 2 : 64;
        dx_objc_protocol_table = realloc(dx_objc_protocol_table, dx_objc_protocol_cap * sizeof *dx_objc_protocol_table);
    }
    dx_objc_protocol_table[dx_objc_protocol_count++] = p;
    return p;
}

/* With dx_objc_lock held. */
struct protocol *dx_objc_find_protocol(const char *name) {
    for (size_t i = 0; i < dx_objc_protocol_count; i++)
        if (!strcmp(dx_objc_protocol_table[i]->name, name)) return dx_objc_protocol_table[i];
    struct protocol *p = dx_objc_documented_protocol(name);
    if (!p) return NULL;
    p->isa = &protocol_class;
    return protocol_canonical(p);
}

/* Called for each image after its fixups and before its pages are made
 * read-only. */
void dx_objc_image_fixups(const struct dx_image *img) {
    size_t n;
    const char **selrefs = dx_image_section(img, "__objc_selrefs", &n);
    if (!selrefs && !dx_image_section(img, "__objc_classlist", &n) &&
        !dx_image_section(img, "__objc_catlist", &n) && !dx_image_section(img, "__objc_protolist", &n))
        return;
    pthread_mutex_lock(&dx_objc_lock);
    selrefs = dx_image_section(img, "__objc_selrefs", &n);
    for (size_t i = 0; selrefs && i < n / sizeof(void *); i++)
        selrefs[i] = dx_objc_sel_intern_impl(selrefs[i], 1);

    struct protocol **protos = dx_image_section(img, "__objc_protolist", &n);
    for (size_t i = 0; protos && i < n / sizeof(void *); i++) {
        if (!protos[i]) continue;
        struct protocol *canon = protocol_canonical(protos[i]);
        canon->isa = &protocol_class;
    }
    struct protocol **protorefs = dx_image_section(img, "__objc_protorefs", &n);
    for (size_t i = 0; protorefs && i < n / sizeof(void *); i++)
        if (protorefs[i]) protorefs[i] = protocol_canonical(protorefs[i]);

    /* Classes are realised lazily, but they must be findable by name. */
    Class *classes = dx_image_section(img, "__objc_classlist", &n);
    for (size_t i = 0; classes && i < n / sizeof(void *); i++) {
        Class c = classes[i];
        if (!c || class_realized(c)) continue;
        const struct class_ro *ro = (const struct class_ro *)(c->bits & CLASS_DATA_MASK);
        if (ro && ro->name) dx_objc_class_table_put(ro->name, c);
    }

    struct category **cats = dx_image_section(img, "__objc_catlist", &n);
    for (size_t i = 0; cats && i < n / sizeof(void *); i++) {
        struct category *cat = cats[i];
        if (!cat || !cat->cls) continue; /* category on a missing weak class */
        if (class_realized(cat->cls)) {
            dx_objc_attach_category(cat->cls, cat);
        } else {
            struct pending_category *pc = malloc(sizeof *pc);
            pc->cat = cat;
            pc->next = dx_objc_pending_categories;
            dx_objc_pending_categories = pc;
        }
    }

    Class *nl = dx_image_section(img, "__objc_nlclslist", &n);
    for (size_t i = 0; nl && i < n / sizeof(void *); i++) {
        struct pending_load *pl = calloc(1, sizeof *pl);
        pl->cls = nl[i];
        *load_tail = pl;
        load_tail = &pl->next;
    }
    struct category **nlc = dx_image_section(img, "__objc_nlcatlist", &n);
    for (size_t i = 0; nlc && i < n / sizeof(void *); i++) {
        struct pending_load *pl = calloc(1, sizeof *pl);
        pl->cat = nlc[i];
        *load_tail = pl;
        load_tail = &pl->next;
    }
    pthread_mutex_unlock(&dx_objc_lock);
    flush_caches();
}

struct loaded_class {
    struct loaded_class *next;
    Class cls;
};
static struct loaded_class *loaded_classes;

static int load_was_called(Class cls) {
    for (struct loaded_class *l = loaded_classes; l; l = l->next)
        if (l->cls == cls) return 1;
    return 0;
}

static void call_class_load(Class cls) {
    if (!cls || load_was_called(cls)) return;
    pthread_mutex_lock(&dx_objc_lock);
    if (!class_realized(cls)) realize_class(cls);
    struct loaded_class *l = malloc(sizeof *l);
    l->cls = cls;
    l->next = loaded_classes;
    loaded_classes = l;
    pthread_mutex_unlock(&dx_objc_lock);
    call_class_load(cls->superclass);
    /* +load is not inherited: only the class's own base method list counts */
    struct mlist *own = dx_objc_convert_methods(RW(cls->isa)->ro->base_methods);
    for (int i = 0; own && i < own->count; i++)
        if (own->m[i].name == SEL_load && own->m[i].imp)
            ((void (*)(id, SEL))own->m[i].imp)((id)cls, SEL_load);
    free(own);
}

/* Called once all newly mapped images are bound, before their initialisers. */
void dx_objc_images_ready(void) {
    for (;;) {
        pthread_mutex_lock(&dx_objc_lock);
        struct pending_load *pl = load_head;
        /* classes first, then categories */
        struct pending_load **pp = &load_head;
        while (*pp && !(*pp)->cls) pp = &(*pp)->next;
        if (*pp) pl = *pp;
        else pp = &load_head;
        if (!pl) {
            load_tail = &load_head;
            pthread_mutex_unlock(&dx_objc_lock);
            return;
        }
        *pp = pl->next;
        if (!load_head) load_tail = &load_head;
        else if (load_tail == &pl->next) {
            load_tail = &load_head;
            while (*load_tail) load_tail = &(*load_tail)->next;
        }
        pthread_mutex_unlock(&dx_objc_lock);
        if (pl->cls) call_class_load(pl->cls);
        else if (pl->cat && pl->cat->cls) {
            call_class_load(pl->cat->cls);
            struct mlist *cm = dx_objc_convert_methods(pl->cat->class_methods);
            for (int i = 0; cm && i < cm->count; i++)
                if (cm->m[i].name == SEL_load && cm->m[i].imp)
                    ((void (*)(id, SEL))cm->m[i].imp)((id)pl->cat->cls, SEL_load);
            free(cm);
        }
        free(pl);
    }
}

/* ---- start-up ---- */
void dx_objc_arc_init(void);

__attribute__((constructor(101))) static void runtime_init(void) {
    pthread_mutexattr_t a;
    pthread_mutexattr_init(&a);
    pthread_mutexattr_settype(&a, PTHREAD_MUTEX_RECURSIVE);
    pthread_mutex_init(&dx_objc_lock, &a);
    SEL_retain = sel_intern("retain");
    SEL_release = sel_intern("release");
    SEL_autorelease = sel_intern("autorelease");
    SEL_dealloc = sel_intern("dealloc");
    SEL_alloc = sel_intern("alloc");
    SEL_allocWithZone = sel_intern("allocWithZone:");
    SEL_init = sel_intern("init");
    SEL_new = sel_intern("new");
    SEL_class = sel_intern("class");
    SEL_self = sel_intern("self");
    SEL_copy = sel_intern("copy");
    SEL_copyWithZone = sel_intern("copyWithZone:");
    SEL_mutableCopyWithZone = sel_intern("mutableCopyWithZone:");
    SEL_initialize = sel_intern("initialize");
    SEL_load = sel_intern("load");
    SEL_cxx_destruct = sel_intern(".cxx_destruct");
    SEL_cxx_construct = sel_intern(".cxx_construct");
    SEL_resolveInstanceMethod = sel_intern("resolveInstanceMethod:");
    SEL_resolveClassMethod = sel_intern("resolveClassMethod:");
    SEL_forwardingTargetForSelector = sel_intern("forwardingTargetForSelector:");
    SEL_methodSignatureForSelector = sel_intern("methodSignatureForSelector:");
    SEL_forwardInvocation = sel_intern("forwardInvocation:");
    SEL_doesNotRecognizeSelector = sel_intern("doesNotRecognizeSelector:");
    SEL_respondsToSelector = sel_intern("respondsToSelector:");
    SEL_isKindOfClass = sel_intern("isKindOfClass:");
    SEL_retainCount = sel_intern("retainCount");
    SEL_allowsWeakReference = sel_intern("allowsWeakReference");
    SEL_retainWeakReference = sel_intern("retainWeakReference");
    dx_objc_arc_init();
    make_class(&protocol_class, &protocol_meta, &dx_NSObject_class, "Protocol", 0);
    dx_objc_register_class(&protocol_class);
}
DX_EXPORT("_OBJC_CLASS_$_Protocol", &protocol_class);
DX_EXPORT("_OBJC_METACLASS_$_Protocol", &protocol_meta);
