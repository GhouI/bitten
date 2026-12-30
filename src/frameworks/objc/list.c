/* mrun --list-objc: every class and protocol of bitten's own libraries, with
 * the methods each has itself. tools/api-audit.py reads it. */
#define _GNU_SOURCE
#include <ftw.h>
#include <limits.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "runtime_internal.h"

struct method_description {
    SEL name;
    const char *types;
};
static int load(const char *path, const struct stat *st, int type, struct FTW *walk) {
    (void)st, (void)walk;
    if (type == FTW_F && dx_is_macho_file(path) && !dx_load_image(path, 0, NULL))
        fprintf(stderr, "bitten: cannot load %s\n", path);
    return 0;
}
static void methods(Class c, char kind) {
    unsigned n = 0;
    Method *list = d_class_copyMethodList(c, &n);
    for (unsigned i = 0; list && i < n; i++) printf("%c%s\n", kind, d_sel_getName(list[i]->name));
    dx_free(list);
}

int dx_objc_list_main(void) {
    static const char frameworks[] = "/System/Library/Frameworks";
    char buffer[PATH_MAX];
    const char *root = dx_path(frameworks, buffer, sizeof buffer);
    if (root == frameworks) return 1;
    char directory[PATH_MAX];
    snprintf(directory, sizeof directory, "%.*s", (int)(strlen(root) - strlen(frameworks)), root);
    nftw(directory, load, 32, FTW_PHYS);

    struct protocol **(*class_protocols)(Class, unsigned *) = dx_registry_lookup("_class_copyProtocolList");
    struct protocol **(*all_protocols)(unsigned *) = dx_registry_lookup("_objc_copyProtocolList");
    struct method_description *(*descriptions)(struct protocol *, bool, bool, unsigned *) =
        dx_registry_lookup("_protocol_copyMethodDescriptionList");
    unsigned n = 0;
    Class *classes = d_objc_copyClassList(&n);
    for (unsigned i = 0; i < n; i++) {
        realize_class(classes[i]);
        Class parent = classes[i]->superclass;
        printf("class %s %s\n", class_name(classes[i]), parent ? class_name(parent) : "-");
        methods(classes[i], '-');
        methods(d_object_getClass((id)classes[i]), '+');
        unsigned np = 0;
        struct protocol **conforms = class_protocols(classes[i], &np);
        for (unsigned k = 0; k < np; k++) printf("<%s\n", conforms[k]->name);
        dx_free(conforms);
    }
    dx_free(classes);
    struct protocol **protocols = all_protocols(&n);
    for (unsigned i = 0; i < n; i++) {
        printf("protocol %s\n", protocols[i]->name);
        for (int which = 0; which < 4; which++) {
            unsigned nm = 0;
            struct method_description *list = descriptions(protocols[i], which & 1, which >> 1, &nm);
            for (unsigned k = 0; list && k < nm; k++) printf("%c%s\n", which >> 1 ? '-' : '+', d_sel_getName(list[k].name));
            dx_free(list);
        }
    }
    dx_free(protocols);
    return 0;
}
