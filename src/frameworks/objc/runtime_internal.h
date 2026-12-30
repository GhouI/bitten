/* Shared by the files that were cut from the runtime's core: runtime.c,
 * selectors.c, classes.c, lookup.c, alloc_stats.c and the API files. */
#ifndef BITTEN_RUNTIME_INTERNAL_H
#define BITTEN_RUNTIME_INTERNAL_H
#include "objc_internal.h"

struct named_class {
    const char *name;
    Class cls;
};

struct empty_cache {
    struct cache c;
    struct cache_entry e[2];
};

#define EMPTY_CACHE (&dx_objc_empty_cache_storage.c)

struct pending_category {
    struct pending_category *next;
    struct category *cat;
};

#define REALIZED(cls)                                  \
    do {                                               \
        if ((cls) && !class_realized(cls)) {           \
            pthread_mutex_lock(&dx_objc_lock);         \
            realize_class(cls);                        \
            pthread_mutex_unlock(&dx_objc_lock);       \
        }                                              \
    } while (0)

/* runtime.c */
extern pthread_cond_t dx_objc_init_cond;
extern struct protocol **dx_objc_protocol_table;
extern size_t dx_objc_protocol_count, dx_objc_protocol_cap;
struct protocol *dx_objc_find_protocol(const char *name);
/* protocols_documented.c: a new one, or NULL */
struct protocol *dx_objc_documented_protocol(const char *name);

/* selectors.c */
uint64_t dx_objc_str_hash(const char *s);
SEL dx_objc_sel_intern_impl(const char *name, int adopt);

/* classes.c */
extern struct named_class *dx_objc_class_table;
extern size_t dx_objc_class_cap, dx_objc_class_count;
extern Class dx_objc_realized_list;
void dx_objc_class_table_put(const char *name, Class cls);
Class dx_objc_class_table_get(const char *name);
extern struct pending_category *dx_objc_pending_categories;
void dx_objc_attach_category(Class cls, struct category *cat);
void dx_objc_register_class(Class cls);
void dx_objc_add_properties(struct class_rw *rw, struct property_list *pl);

/* lookup.c */
extern struct empty_cache dx_objc_empty_cache_storage;
struct mlist *dx_objc_convert_methods(void *raw);
struct method *dx_objc_find_in_class(Class cls, SEL sel);
struct method *dx_objc_find_method(Class cls, SEL sel);

/* alloc_stats.c */
void dx_objc_selector_dump(void);
extern const char *dx_objc_methods_of;

/* class_api.c */
const char *d_sel_getName(SEL sel);
Class d_object_getClass(id obj);
Method *d_class_copyMethodList(Class cls, unsigned *count);
void dx_objc_methods_note(const void *cls);
Class *d_objc_copyClassList(unsigned *count);

#endif
