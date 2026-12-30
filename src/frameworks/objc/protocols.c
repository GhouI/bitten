/* Runtime API: properties and protocols. */
#define _GNU_SOURCE
#include <malloc.h>
#include <string.h>

#include "runtime_internal.h"

static struct property *d_class_getProperty(Class cls, const char *name) {
    if (!cls || !name) return NULL;
    pthread_mutex_lock(&dx_objc_lock);
    struct property *found = NULL;
    for (Class c = cls; c && !found; c = c->superclass) {
        if (!class_realized(c)) realize_class(c);
        for (int k = 0; k < RW(c)->nproperties && !found; k++) {
            struct property_list *l = RW(c)->properties[k];
            for (uint32_t i = 0; i < l->count; i++) {
                struct property *p = (struct property *)((char *)&l->first + i * l->entsize);
                if (!strcmp(p->name, name)) { found = p; break; }
            }
        }
    }
    pthread_mutex_unlock(&dx_objc_lock);
    return found;
}
DX_FN(class_getProperty);
static struct property **d_class_copyPropertyList(Class cls, unsigned *count) {
    if (count) *count = 0;
    if (!cls) return NULL;
    pthread_mutex_lock(&dx_objc_lock);
    if (!class_realized(cls)) realize_class(cls);
    unsigned n = 0;
    for (int k = 0; k < RW(cls)->nproperties; k++) n += RW(cls)->properties[k]->count;
    if (!n) {
        pthread_mutex_unlock(&dx_objc_lock);
        return NULL;
    }
    struct property **out = dx_malloc((n + 1) * sizeof *out);
    unsigned j = 0;
    for (int k = 0; k < RW(cls)->nproperties; k++) {
        struct property_list *l = RW(cls)->properties[k];
        for (uint32_t i = 0; i < l->count; i++) out[j++] = (struct property *)((char *)&l->first + i * l->entsize);
    }
    pthread_mutex_unlock(&dx_objc_lock);
    out[j] = NULL;
    if (count) *count = n;
    return out;
}
DX_FN(class_copyPropertyList);
static const char *d_property_getName(struct property *p) { return p ? p->name : NULL; }
DX_FN(property_getName);
static const char *d_property_getAttributes(struct property *p) { return p ? p->attributes : NULL; }
DX_FN(property_getAttributes);

/* An attribute is a letter, or a longer name in quotes, and its value. They
 * are in one string: T@"NSString",C,N,V_name */
struct attribute { const char *name, *value; };
static struct attribute *d_property_copyAttributeList(struct property *p, unsigned *count) {
    if (count) *count = 0;
    if (!p || !p->attributes || !*p->attributes) return NULL;
    size_t most = 1, length = strlen(p->attributes);
    for (const char *s = p->attributes; *s; s++) most += *s == ',';
    /* the list, and after it the text: a name and a value need two ends */
    struct attribute *list = dx_malloc((most + 1) * sizeof *list + length + 2 * most);
    if (!list) return NULL;
    char *text = (char *)(list + most + 1);
    unsigned n = 0;
    for (const char *s = p->attributes; *s;) {
        const char *end = s + 1, *name = s;
        size_t size = 1;
        if (*s == ',') { s++; continue; }
        if (*s == '"' && (end = strchr(s + 1, '"'))) {
            name = s + 1;
            size = (size_t)(end++ - name);
        } else end = s + 1;
        list[n].name = text;
        text = (char *)mempcpy(text, name, size) + 1;
        text[-1] = 0;
        s = strchrnul(end, ',');
        list[n++].value = text;
        text = (char *)mempcpy(text, end, (size_t)(s - end)) + 1;
        text[-1] = 0;
    }
    list[n] = (struct attribute){0};
    if (count) *count = n;
    return list;
}
DX_FN(property_copyAttributeList);
static char *d_property_copyAttributeValue(struct property *p, const char *name) {
    struct attribute *list = d_property_copyAttributeList(p, NULL);
    char *value = NULL;
    for (struct attribute *a = list; a && a->name && !value; a++)
        if (name && !strcmp(a->name, name)) value = dx_given(strdup(a->value));
    dx_free(list);
    return value;
}
DX_FN(property_copyAttributeValue);
static char d_class_addProperty(Class cls, const char *name, const struct attribute *attributes, unsigned count) {
    if (!cls || !name) return 0;
    size_t size = 1;
    for (unsigned i = 0; i < count; i++) size += strlen(attributes[i].name) + strlen(attributes[i].value) + 3;
    char *text = malloc(size), *at = text;
    struct property_list *added = calloc(1, sizeof *added);
    if (!text || !added) { free(text); free(added); return 0; }
    *at = 0;
    for (unsigned i = 0; i < count; i++) {
        const char *quote = strlen(attributes[i].name) > 1 ? "\"" : "";
        at += sprintf(at, "%s%s%s%s%s", i ? "," : "", quote, attributes[i].name, quote, attributes[i].value);
    }
    pthread_mutex_lock(&dx_objc_lock);
    REALIZED(cls);
    struct class_rw *rw = RW(cls);
    int exists = 0;
    for (int k = 0; k < rw->nproperties && !exists; k++)
        for (uint32_t i = 0; i < rw->properties[k]->count && !exists; i++)
            exists = !strcmp(((struct property *)((char *)&rw->properties[k]->first + i * rw->properties[k]->entsize))->name, name);
    if (!exists) {
        *added = (struct property_list){sizeof(struct property), 1, {strdup(name), text}};
        dx_objc_add_properties(rw, added);
    }
    pthread_mutex_unlock(&dx_objc_lock);
    if (exists) { free(text); free(added); }
    return !exists;
}
DX_FN(class_addProperty);

static int protocol_conforms(struct protocol *p, struct protocol *other) {
    if (!p || !other) return 0;
    if (p == other || !strcmp(p->name, other->name)) return 1;
    for (uintptr_t i = 0; p->protocols && i < p->protocols->count; i++)
        if (protocol_conforms(p->protocols->list[i], other)) return 1;
    return 0;
}
static char d_protocol_conformsToProtocol(struct protocol *p, struct protocol *other) {
    return protocol_conforms(p, other);
}
DX_FN(protocol_conformsToProtocol);
static char d_protocol_isEqual(struct protocol *a, struct protocol *b) {
    return a == b || (a && b && !strcmp(a->name, b->name));
}
DX_FN(protocol_isEqual);
static const char *d_protocol_getName(struct protocol *p) { return p ? p->name : "nil"; }
DX_FN(protocol_getName);
static struct protocol *d_objc_getProtocol(const char *name) {
    struct protocol *r = NULL;
    pthread_mutex_lock(&dx_objc_lock);
    for (size_t i = 0; name && i < dx_objc_protocol_count; i++)
        if (!strcmp(dx_objc_protocol_table[i]->name, name)) r = dx_objc_protocol_table[i];
    pthread_mutex_unlock(&dx_objc_lock);
    return r;
}
DX_FN(objc_getProtocol);
/* Whether `cls` implements every required method in a protocol method list. */
static int implements_all(Class cls, void *raw) {
    struct mlist *l = dx_objc_convert_methods(raw);
    int ok = 1;
    for (int i = 0; l && i < l->count && ok; i++)
        if (!dx_objc_find_method(cls, l->m[i].name)) ok = 0;
    free(l);
    return ok;
}
static char d_class_conformsToProtocol(Class cls, struct protocol *p) {
    if (!cls || !p) return 0;
    pthread_mutex_lock(&dx_objc_lock);
    if (!class_realized(cls)) realize_class(cls);
    for (int i = 0; i < RW(cls)->nprotocols; i++)
        if (protocol_conforms(RW(cls)->protocols[i], p)) {
            pthread_mutex_unlock(&dx_objc_lock);
            return 1;
        }
    /* Classes bitten makes at run time (NSString's toll-free-bridged
     * __NSCFString and the like) carry no protocol lists. For a class that
     * declares none (what a category adds aside), conforming means
     * implementing the protocol's required methods, so `NSString as
     * NSCopying` holds. */
    char ok = 0;
    if (!RW(cls)->ro->base_protocols && (p->instance_methods || p->class_methods) && cls->isa) {
        if (!class_realized(cls->isa)) realize_class(cls->isa);
        ok = implements_all(cls, p->instance_methods) && implements_all(cls->isa, p->class_methods);
    }
    pthread_mutex_unlock(&dx_objc_lock);
    return ok;
}
DX_FN(class_conformsToProtocol);
static char d_class_addProtocol(Class cls, struct protocol *p) {
    if (!cls || !p) return 0;
    pthread_mutex_lock(&dx_objc_lock);
    if (!class_realized(cls)) realize_class(cls);
    struct class_rw *rw = RW(cls);
    for (int i = 0; i < rw->nprotocols; i++) {
        if (rw->protocols[i] == p || (rw->protocols[i]->name && p->name && !strcmp(rw->protocols[i]->name, p->name))) {
            pthread_mutex_unlock(&dx_objc_lock);
            return 0;
        }
    }
    rw->protocols = realloc(rw->protocols, (rw->nprotocols + 1) * sizeof *rw->protocols);
    rw->protocols[rw->nprotocols++] = p;
    pthread_mutex_unlock(&dx_objc_lock);
    return 1;
}
DX_FN(class_addProtocol);
static struct protocol **d_class_copyProtocolList(Class cls, unsigned *count) {
    if (count) *count = 0;
    if (!cls) return NULL;
    pthread_mutex_lock(&dx_objc_lock);
    if (!class_realized(cls)) realize_class(cls);
    int n = RW(cls)->nprotocols;
    if (!n) {
        pthread_mutex_unlock(&dx_objc_lock);
        return NULL;
    }
    struct protocol **out = dx_malloc((n + 1) * sizeof *out);
    memcpy(out, RW(cls)->protocols, n * sizeof *out);
    pthread_mutex_unlock(&dx_objc_lock);
    out[n] = NULL;
    if (count) *count = (unsigned)n;
    return out;
}
DX_FN(class_copyProtocolList);

struct method_description {
    SEL name;
    const char *types;
};
static struct method_description *d_protocol_copyMethodDescriptionList(struct protocol *p,
    char required, char instance, unsigned *out_count) {
    if (out_count) *out_count = 0;
    if (!p) return NULL;
    void *raw = instance ? (required ? p->instance_methods : p->opt_instance_methods)
                         : (required ? p->class_methods : p->opt_class_methods);
    struct mlist *l = dx_objc_convert_methods(raw);
    if (!l || l->count <= 0) {
        free(l);
        return NULL;
    }
    unsigned n = (unsigned)l->count;
    struct method_description *out = dx_calloc((size_t)n + 1, sizeof(*out));
    if (out) {
        for (unsigned i = 0; i < n; i++)
            out[i] = (struct method_description){l->m[i].name, l->m[i].types};
        if (out_count) *out_count = n;
    }
    free(l);
    return out;
}
DX_FN(protocol_copyMethodDescriptionList);

static struct method_description d_protocol_getMethodDescription(struct protocol *p, SEL sel, char required,
                                                                 char instance) {
    struct method_description d = {NULL, NULL};
    if (!p || !sel) return d;
    void *raw = instance ? (required ? p->instance_methods : p->opt_instance_methods)
                         : (required ? p->class_methods : p->opt_class_methods);
    struct mlist *l = dx_objc_convert_methods(raw);
    for (int i = 0; l && i < l->count; i++) {
        if (l->m[i].name == sel) {
            d.name = sel;
            d.types = l->m[i].types;
            break;
        }
    }
    free(l);
    for (uintptr_t i = 0; !d.name && p->protocols && i < p->protocols->count; i++)
        d = d_protocol_getMethodDescription(p->protocols->list[i], sel, required, instance);
    return d;
}
DX_FN(protocol_getMethodDescription);

static struct property_list *protocol_properties(struct protocol *p, char required, char instance) {
    if (!p || !required) return NULL;
    if (instance) return p->instance_properties;
    if (p->size >= offsetof(struct protocol, class_properties) + sizeof(p->class_properties))
        return p->class_properties;
    return NULL;
}
static struct property **d_protocol_copyPropertyList2(struct protocol *p, unsigned *out_count,
                                                      char required, char instance) {
    if (out_count) *out_count = 0;
    struct property_list *pl = protocol_properties(p, required, instance);
    if (!pl || !pl->count) return NULL;
    unsigned n = pl->count;
    struct property **out = dx_malloc(((size_t)n + 1) * sizeof(*out));
    if (!out) return NULL;
    for (unsigned i = 0; i < n; i++)
        out[i] = (struct property *)((char *)&pl->first + i * pl->entsize);
    out[n] = NULL;
    if (out_count) *out_count = n;
    return out;
}
DX_FN(protocol_copyPropertyList2);
static struct property **d_protocol_copyPropertyList(struct protocol *p, unsigned *out_count) {
    return d_protocol_copyPropertyList2(p, out_count, 1, 1);
}
DX_FN(protocol_copyPropertyList);
static struct property *d_protocol_getProperty(struct protocol *p, const char *name,
                                               char required, char instance) {
    if (!p || !name || !required) return NULL;
    struct property_list *pl = protocol_properties(p, required, instance);
    for (uint32_t i = 0; pl && i < pl->count; i++) {
        struct property *prop = (struct property *)((char *)&pl->first + i * pl->entsize);
        if (prop->name && !strcmp(prop->name, name)) return prop;
    }
    for (uintptr_t i = 0; p->protocols && i < p->protocols->count; i++) {
        struct property *prop = d_protocol_getProperty(p->protocols->list[i], name, required, instance);
        if (prop) return prop;
    }
    return NULL;
}
DX_FN(protocol_getProperty);
static struct protocol **d_protocol_copyProtocolList(struct protocol *p, unsigned *out_count) {
    if (out_count) *out_count = 0;
    if (!p || !p->protocols || !p->protocols->count) return NULL;
    size_t n = (size_t)p->protocols->count;
    struct protocol **out = dx_malloc((n + 1) * sizeof(*out));
    if (!out) return NULL;
    memcpy(out, p->protocols->list, n * sizeof(*out));
    out[n] = NULL;
    if (out_count) *out_count = (unsigned)n;
    return out;
}
DX_FN(protocol_copyProtocolList);
static struct protocol **d_objc_copyProtocolList(unsigned *out_count) {
    if (out_count) *out_count = 0;
    pthread_mutex_lock(&dx_objc_lock);
    size_t n = dx_objc_protocol_count;
    if (!n) {
        pthread_mutex_unlock(&dx_objc_lock);
        return NULL;
    }
    struct protocol **out = dx_malloc((n + 1) * sizeof(*out));
    if (out) {
        memcpy(out, dx_objc_protocol_table, n * sizeof(*out));
        out[n] = NULL;
        if (out_count) *out_count = (unsigned)n;
    }
    pthread_mutex_unlock(&dx_objc_lock);
    return out;
}
DX_FN(objc_copyProtocolList);
