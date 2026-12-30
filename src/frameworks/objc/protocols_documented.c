/* The protocols macOS documents, for a program that asks for one by name.
 * Apple's frameworks carry every protocol of theirs; those built here carry
 * only the ones their own code mentions. The rest are made on first use from
 * the table, once their framework is loaded. */
#include <stdbool.h>
#include <string.h>

#include "runtime_internal.h"

struct documented_method {
    const char *kind; /* - or +, then ! for a required method, ? for an optional one */
    const char *name, *types;
};
struct documented_protocol {
    const char *framework_class, *name, *parents;
    const struct documented_method *methods;
};
#define METHOD(kind, name, types) {kind, name, types},
#define PROTOCOL(framework_class, name, parents, ...) \
    {#framework_class, #name, parents, (const struct documented_method[]){__VA_ARGS__ {0}}},
static const struct documented_protocol documented[] = {
#include "protocols_documented.inc"
};
enum { DOCUMENTED = sizeof documented / sizeof *documented };

static void *method_list(const struct documented_method *from, const char *kind) {
    uint32_t n = 0;
    for (const struct documented_method *m = from; m->kind; m++) n += !strcmp(m->kind, kind);
    if (!n) return NULL;
    struct method_list_hdr *list = calloc(1, sizeof *list + n * sizeof(struct big_method));
    *list = (struct method_list_hdr){.entsize_flags = sizeof(struct big_method), .count = n};
    struct big_method *to = (struct big_method *)(list + 1);
    for (const struct documented_method *m = from; m->kind; m++)
        if (!strcmp(m->kind, kind)) *to++ = (struct big_method){m->name, m->types, NULL};
    return list;
}

static struct protocol_list *parents(const char *names) {
    size_t most = 1;
    for (const char *s = names; *s; s++) most += *s == ' ';
    struct protocol_list *list = calloc(1, sizeof *list + most * sizeof *list->list);
    while (*names) {
        char name[128];
        size_t length = strcspn(names, " ");
        if (length < sizeof name) {
            memcpy(name, names, length);
            name[length] = 0;
            struct protocol *parent = dx_objc_find_protocol(name);
            if (parent) list->list[list->count++] = parent;
        }
        names += length + (names[length] == ' ');
    }
    if (list->count) return list;
    free(list);
    return NULL;
}

/* macOS's AppKit brings QuartzCore with it; this one uses it only when it is
 * there, but what it has is still to be found. */
static bool loaded(const char *framework_class) {
    return dx_objc_lookup_class(framework_class) || (!strcmp(framework_class, "CALayer") && dx_objc_lookup_class("NSApplication"));
}

/* With dx_objc_lock held. */
struct protocol *dx_objc_documented_protocol(const char *name) {
    for (size_t i = 0; i < DOCUMENTED; i++) {
        const struct documented_protocol *d = &documented[i];
        if (strcmp(d->name, name)) continue;
        if (!loaded(d->framework_class)) return NULL;
        struct protocol *p = calloc(1, sizeof *p);
        p->name = d->name;
        p->size = sizeof *p;
        p->protocols = parents(d->parents);
        p->instance_methods = method_list(d->methods, "-!");
        p->opt_instance_methods = method_list(d->methods, "-?");
        p->class_methods = method_list(d->methods, "+!");
        p->opt_class_methods = method_list(d->methods, "+?");
        return p;
    }
    return NULL;
}
