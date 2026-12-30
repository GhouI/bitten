/* Finding symbols: export tries and symbol tables, the search order of an
 * import, and what the loader itself provides. */
#define _GNU_SOURCE
#include <fcntl.h>
#include <limits.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

#include "loader_internal.h"

static void *trie_lookup(struct dx_image *img, const char *name, int depth) {
    if (!img->trie_size) return NULL;
    const uint8_t *start = dx_ldr_img_off(img, img->trie_off);
    const uint8_t *last = dx_ldr_img_off(img, (uint64_t)img->trie_off + img->trie_size - 1);
    if (!start || last != start + img->trie_size - 1) return NULL;
    const uint8_t *end = start + img->trie_size;
    const uint8_t *p = start;
    const char *s = name;
    for (int guard = 0; guard < 4096; guard++) {
        if (p >= end) return NULL;
        uint64_t term = dx_ldr_read_uleb(&p, end);
        if (term > (size_t)(end - p)) return NULL;
        const uint8_t *children = p + term;
        if (*s == 0 && term) {
            const uint8_t *term_end = children;
            uint64_t flags = dx_ldr_read_uleb(&p, term_end);
            if (flags & EXPORT_SYMBOL_FLAGS_REEXPORT) {
                uint64_t ord = dx_ldr_read_uleb(&p, term_end);
                if (p >= term_end) return NULL;
                const char *imp = (const char *)p;
                if (!*imp) imp = name;
                else if (!memchr(imp, 0, (size_t)(term_end - p))) return NULL;
                if (ord == 0 || ord > (uint64_t)img->ndeps || depth > 8) return NULL;
                struct dep *d = &img->deps[ord - 1];
                if (d->img) return dx_ldr_lookup_in_image(d->img, imp, depth + 1);
                return dx_registry_lookup(imp);
            }
            uint64_t value = dx_ldr_read_uleb(&p, term_end);
            if (flags & EXPORT_SYMBOL_FLAGS_STUB_AND_RESOLVER) {
                uint64_t resolver = dx_ldr_read_uleb(&p, term_end);
                void *(*fn)(void) = (void *)((uintptr_t)img->mh + resolver);
                return fn();
            }
            if ((flags & EXPORT_SYMBOL_FLAGS_KIND_MASK) == EXPORT_SYMBOL_FLAGS_KIND_ABSOLUTE)
                return (void *)value;
            return (void *)((uintptr_t)img->mh + value);
        }
        if (children >= end) return NULL;
        p = children;
        unsigned n = *p++;
        const uint8_t *next = NULL;
        for (unsigned i = 0; i < n && p < end; i++) {
            const char *edge = (const char *)p;
            size_t len = strnlen(edge, end - p);
            if (len == (size_t)(end - p)) return NULL;
            p += len + 1;
            if (p >= end) return NULL;
            uint64_t off = dx_ldr_read_uleb(&p, end);
            if (strncmp(s, edge, len)) continue;
            if (off >= img->trie_size) return NULL;
            /* Older ld64 can put a name, and longer names it begins, under
             * an empty edge: taken when no other matches. */
            next = start + off;
            if (!len) continue;
            s += len;
            break;
        }
        if (!next) return NULL;
        p = next;
    }
    return NULL;
}

static void *symtab_lookup(struct dx_image *img, const char *name) {
    if (!img->symtab.nsyms) return NULL;
    struct nlist_64 *syms = dx_ldr_img_off(img, img->symtab.symoff);
    const char *strs = dx_ldr_img_off(img, img->symtab.stroff);
    if (!syms || !strs) return NULL;
    for (uint32_t i = 0; i < img->symtab.nsyms; i++) {
        struct nlist_64 *n = &syms[i];
        if (n->n_type & N_STAB) continue;
        if (!(n->n_type & N_EXT)) continue;
        if ((n->n_type & N_TYPE) != N_SECT) continue;
        if (n->n_strx >= img->symtab.strsize) continue;
        if (!strcmp(strs + n->n_strx, name)) return (void *)(n->n_value + img->slide);
    }
    return NULL;
}

/* Whether the program itself (not a library of its) imports name. */
bool dx_main_imports(const char *name) {
    struct dx_image *img = dx_ldr_main_image;
    if (!img || !img->symtab.nsyms) return false;
    const struct nlist_64 *syms = dx_ldr_img_off(img, img->symtab.symoff);
    const char *strs = dx_ldr_img_off(img, img->symtab.stroff);
    if (!syms || !strs) return false;
    for (uint32_t i = 0; i < img->symtab.nsyms; i++) {
        const struct nlist_64 *n = &syms[i];
        if ((n->n_type & (N_STAB | N_TYPE | N_EXT)) == N_EXT && n->n_strx < img->symtab.strsize && !strcmp(strs + n->n_strx, name)) return true;
    }
    return false;
}

void *dx_ldr_lookup_in_image(struct dx_image *img, const char *name, int depth) {
    void *r = trie_lookup(img, name, depth);
    if (r) return r;
    if (!img->trie_size) {
        r = symtab_lookup(img, name);
        if (r) return r;
    }
    if (depth > 8) return NULL;
    for (int i = 0; i < img->ndeps; i++) {
        if (!img->deps[i].reexport || !img->deps[i].img) continue;
        r = dx_ldr_lookup_in_image(img->deps[i].img, name, depth + 1);
        if (r) return r;
    }
    return NULL;
}

void *dx_image_lookup(struct dx_image *img, const char *name) {
    void *r = dx_ldr_lookup_in_image(img, name, 0);
    if (!r && img == dx_ldr_main_image) r = symtab_lookup(img, name);
    return r;
}

/* dlsym on a handle: the image, then the libraries it was linked with,
 * nearest first. */
static void *lookup_in_graph(struct dx_image *img, int skip_first, const char *name) {
    struct dx_image *queue[MAX_IMAGES];
    int n = 0;
    queue[n++] = img;
    for (int i = 0; i < n; i++) {
        void *r = i || !skip_first ? dx_image_lookup(queue[i], name) : NULL;
        if (r) return r;
        for (int d = 0; d < queue[i]->ndeps; d++) {
            struct dx_image *dep = queue[i]->deps[d].img;
            int seen = !dep;
            for (int k = 0; k < n && !seen; k++) seen = queue[k] == dep;
            if (!seen && n < MAX_IMAGES) queue[n++] = dep;
        }
    }
    return NULL;
}

/* Frameworks whose names other libraries have as well: a program that finds
 * cblas_dgemm or glFlush through a handle asks what that library can do. */
static const struct { const char *source, *names[2]; } named_alike[] = {
    {"/accelerate/", {"/Accelerate.framework/", "/vecLib.framework/"}}, {"/opengl/", {"/OpenGL.framework/", "/GLUT.framework/"}}};
static const char corefoundation[] = "/System/Library/Frameworks/CoreFoundation.framework/";
static bool is_corefoundation(const char *name) { return !strncmp(name, "_CF", 3) || !strncmp(name, "_kCF", 4); }
/* img and everything it was linked with, nearest first. */
static int reach(struct dx_image *img, struct dx_image **queue) {
    int n = 0;
    queue[n++] = img;
    for (int i = 0; i < n; i++)
        for (int d = 0; d < queue[i]->ndeps; d++) {
            struct dx_image *dep = queue[i]->deps[d].img;
            int seen = !dep;
            for (int k = 0; k < n && !seen; k++) seen = queue[k] == dep;
            if (!seen && n < MAX_IMAGES) queue[n++] = dep;
        }
    return n;
}
static bool links(struct dx_image *img, const char *library) {
    struct dx_image *queue[MAX_IMAGES];
    int n = reach(img, queue);
    for (int i = 0; i < n; i++)
        for (int d = 0; d < queue[i]->ndeps; d++)
            if (queue[i]->deps[d].name && strstr(queue[i]->deps[d].name, library)) return true;
    return false;
}
void *dx_handle_lookup(struct dx_image *img, const char *name) {
    void *found = lookup_in_graph(img, 0, name);
    if (found) return found;
    const struct dx_export *e = dx_registry_find(name);
    if (!e) return is_corefoundation(name) && links(img, corefoundation) ? dx_provider_lookup(corefoundation, name) : NULL;
    for (size_t i = 0; i < sizeof named_alike / sizeof *named_alike; i++)
        if (strstr(e->source, named_alike[i].source) && !links(img, named_alike[i].names[0]) && !links(img, named_alike[i].names[1])) return NULL;
    return e->addr;
}

/* RTLD_SELF and RTLD_NEXT: the caller's image (not for RTLD_NEXT) and its
 * libraries, the images loaded after it, then what bitten itself provides. */
void *dx_lookup_from(const void *caller, int skip_caller, const char *name) {
    struct dx_image *self = (struct dx_image *)dx_image_for_address(caller, NULL, NULL);
    void *found = self ? lookup_in_graph(self, skip_caller, name) : NULL;
    if (found) return found;
    int i = 0;
    while (self && i < dx_ldr_nimages && dx_ldr_images[i] != self) i++;
    for (i += self && skip_caller; i < dx_ldr_nimages; i++) {
        void *r = dx_ldr_lookup_in_image(dx_ldr_images[i], name, 0);
        if (r) return r;
    }
    return dx_registry_lookup(name);
}

void *dx_global_lookup(const char *name) {
    for (int i = 0; i < dx_ldr_nimages; i++) {
        void *r = dx_ldr_lookup_in_image(dx_ldr_images[i], name, 0);
        if (r) return r;
    }
    return dx_registry_lookup(name);
}

/* What a system library has: the program's own libraries may define the same
 * names, and never stand in for it. */
static void *system_lookup(const char *name, struct dx_image **from) {
    for (int i = 0; i < dx_ldr_nimages; i++) {
        const char *id = dx_ldr_images[i]->install_name;
        if (!id || (strncmp(id, "/System/", 8) && strncmp(id, "/usr/lib/", 9))) continue;
        void *r = dx_ldr_lookup_in_image(dx_ldr_images[i], name, 0);
        if (!r) continue;
        *from = dx_ldr_images[i];
        return r;
    }
    return dx_registry_lookup(name);
}
void *dx_system_lookup(const char *name) {
    struct dx_image *from;
    return system_lookup(name, &from);
}

/* img uses what provider has, without naming it: provider is initialised
 * first, unless it was itself linked with img. */
static void add_provider(struct dx_image *img, struct dx_image *provider) {
    if (!provider) return;
    for (int i = 0; i < img->nproviders; i++)
        if (img->providers[i] == provider) return;
    struct dx_image *queue[MAX_IMAGES];
    int n = reach(provider, queue);
    for (int i = 0; i < n; i++)
        if (queue[i] == img) return;
    img->providers = realloc(img->providers, (img->nproviders + 1) * sizeof *img->providers);
    if (!img->providers) dx_fatal("out of memory");
    img->providers[img->nproviders++] = provider;
}

/* Symbols the loader itself provides. */
static void *loader_symbol(const char *name);

/* What crt1.o and dylib1.o of old toolchains call to reach dyld: name is a
 * C symbol such as "__dyld_register_func_for_add_image". */
int dx_ldr_classic_func_lookup(const char *name, void **address) {
    *address = dx_registry_lookup(name);
    if (!*address && name[0] == '_') *address = dx_registry_lookup(name + 1);
    return *address != NULL;
}

struct cf_string;
struct cf_string *d___CFStringMakeConstantString(const char *bytes) __attribute__((weak));

static int ends_with(const char *s, const char *suffix) {
    size_t n = strlen(s), m = strlen(suffix);
    return n > m && !strcmp(s + n - m, suffix);
}
/* NSURLIsDirectoryKey, NSURLErrorDomain, kCTFontNameAttribute, ...: names
 * of Apple's string constants. (Not a bare "...Name": NSFullUserName and
 * friends are functions.) */
static int looks_like_object_constant(const char *name) {
    static const char *const prefixes[] = {"_NS", "_k", "_UN", "_WK", "_AV", "_CA", "_UT", "_CI", "_MT", NULL};
    static const char *const suffixes[] = {"Notification", "Key", "Domain", "Identifier", "Mode", "Attribute",
                                           "AttributeName", "TransformerName", "Modes", NULL};
    int prefixed = 0;
    for (int i = 0; prefixes[i]; i++)
        if (!strncmp(name, prefixes[i], strlen(prefixes[i]))) prefixed = 1;
    if (!prefixed || strchr(name, '$')) return 0;
    if (!strncmp(name, "_k", 2) && strstr(name, "Notify")) return 1; /* kTISNotify..., kAXNotify... */
    for (int i = 0; suffixes[i]; i++)
        if (ends_with(name, suffixes[i])) return 1;
    return 0;
}

/* Some of what CoreFoundation, IOKit and other C libraries export is written
 * in Objective-C here, in Foundation and AppKit. A program that links only the
 * C library gets the one that has it, as a library of that library: it is
 * initialised before the program is. A name that neither has loads neither. */
static const char foundation[] = "/System/Library/Frameworks/Foundation.framework/Versions/C/Foundation";
static const char appkit[] = "/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit";
static const struct { const char *library, *provider; } written_in[] = {
    {"/ApplicationServices.framework/", appkit}, {"/Carbon.framework/", appkit}, {"/System/Library/", foundation}};

/* A library's file, mapped to read its export trie and nothing else. */
static struct dx_image *open_exports(const char *file) {
    int fd = open(file, O_RDONLY | O_CLOEXEC);
    uint64_t offset, size;
    if (fd < 0) return NULL;
    uint8_t *base = dx_ldr_find_slice(fd, &offset, &size) || offset ? MAP_FAILED : mmap(NULL, size, PROT_READ, MAP_PRIVATE, fd, 0);
    close(fd);
    if (base == MAP_FAILED) return NULL;
    struct dx_image *img = calloc(1, sizeof *img);
    if (!img) dx_fatal("out of memory");
    img->mh = (void *)base;
    img->slide = (uintptr_t)base;
    img->segs[0] = (struct seg){.vmsize = size, .filesize = size};
    img->nsegs = 1;
    const uint8_t *p = base + sizeof *img->mh;
    for (uint32_t i = 0; i < img->mh->ncmds; i++, p += ((const struct load_command *)p)->cmdsize) {
        uint32_t cmd = ((const struct load_command *)p)->cmd;
        if (cmd == LC_DYLD_INFO || cmd == LC_DYLD_INFO_ONLY) {
            img->trie_off = ((const struct dyld_info_command *)p)->export_off;
            img->trie_size = ((const struct dyld_info_command *)p)->export_size;
        } else if (cmd == LC_DYLD_EXPORTS_TRIE) {
            img->trie_off = ((const struct linkedit_data_command *)p)->dataoff;
            img->trie_size = ((const struct linkedit_data_command *)p)->datasize;
        }
    }
    return img;
}

static const char *provider_for(const char *library, const char *name) {
    static struct dx_image *exports[sizeof written_in / sizeof *written_in];
    for (size_t i = 0; i < sizeof written_in / sizeof *written_in; i++) {
        char buffer[PATH_MAX];
        if (!strstr(library, written_in[i].library)) continue;
        struct dx_image *has = __atomic_load_n(&exports[i], __ATOMIC_ACQUIRE);
        if (!has) {
            const char *file = dx_path(written_in[i].provider, buffer, sizeof buffer);
            has = file == written_in[i].provider ? NULL : open_exports(file);
            __atomic_store_n(&exports[i], has, __ATOMIC_RELEASE);
        }
        if (has && trie_lookup(has, name, 0)) return written_in[i].provider;
    }
    return NULL;
}

/* The same for dlsym, in a program that is running: one thread loads the
 * provider, and none is given an address in it before it is initialised. */
static int providers_loading;
void *dx_provider_lookup(const char *library, const char *name) {
    char buffer[PATH_MAX];
    const char *provider = provider_for(library, name);
    if (!provider) return NULL;
    dx_dyld_lock();
    __atomic_add_fetch(&providers_loading, 1, __ATOMIC_SEQ_CST);
    struct dx_image *img = dx_load_image(dx_path(provider, buffer, sizeof buffer), 0, NULL);
    if (img) dx_ldr_initialise(img);
    __atomic_sub_fetch(&providers_loading, 1, __ATOMIC_SEQ_CST);
    dx_dyld_unlock();
    return img ? dx_ldr_lookup_in_image(img, name, 0) : NULL;
}
void dx_provider_wait(void) {
    if (!__atomic_load_n(&providers_loading, __ATOMIC_SEQ_CST)) return;
    dx_dyld_lock();
    dx_dyld_unlock();
}

void *dx_ldr_resolve(struct dx_image *img, int64_t ordinal, const char *name, int weak) {
    void *r = NULL;
    const char *lib = NULL;
    if (ordinal > 0 && ordinal <= img->ndeps) {
        struct dep *d = &img->deps[ordinal - 1];
        lib = d->name;
        if (d->img) r = dx_ldr_lookup_in_image(d->img, name, 0);
        if (!r) r = loader_symbol(name);
        if (!r) r = dx_registry_lookup(name);
    } else if (ordinal == BIND_SPECIAL_DYLIB_SELF) {
        lib = "(self)";
        r = dx_ldr_lookup_in_image(img, name, 0);
        if (!r) r = symtab_lookup(img, name);
    } else if (ordinal == BIND_SPECIAL_DYLIB_MAIN_EXECUTABLE) {
        lib = "(main)";
        if (dx_ldr_main_image) r = dx_image_lookup(dx_ldr_main_image, name);
    } else {
        lib = "(flat)";
        r = dx_global_lookup(name);
        if (!r) r = loader_symbol(name);
    }
    if (!r) r = loader_symbol(name);
    if (!r) r = dx_registry_lookup(name);
    /* macOS moves symbols between its libraries and re-exports them (apps
     * bind NSUserDefaults to CoreFoundation, which Foundation implements
     * here), so a system library's missing symbol may live in another
     * loaded system image. */
    if (!r && lib && (!strncmp(lib, "/System/", 8) || !strncmp(lib, "/usr/lib/", 9) || dx_ldr_is_system_swift(lib))) {
        struct dx_image *from = NULL;
        r = system_lookup(name, &from);
        add_provider(img, from);
    }
    if (!r) r = dx_host_library_symbol(lib, name);
    const char *path = !r && ordinal > 0 && ordinal <= img->ndeps && !img->deps[ordinal - 1].img ? provider_for(lib, name) : NULL;
    struct dx_image *provider = path ? dx_ldr_map_library(path) : NULL;
    if (provider) {
        r = dx_ldr_lookup_in_image(provider, name, 0);
        add_provider(img, provider);
    }
    if (r) return r;
    if (weak) {
        dx_ldr_note_weak_missing(img, lib, name);
        return NULL;
    }
    dx_ldr_note_missing(img, lib, name);
    /* Object constants (extern NSString *const NSFooKey and the like) are
     * read, not called: binding them to code hands programs the stub's
     * instruction bytes as an object pointer. Give them a slot holding an
     * immortal string of their own name, which is what most of Apple's
     * constants contain. */
    if (looks_like_object_constant(name) && d___CFStringMakeConstantString) {
        void **slot = malloc(sizeof *slot);
        *slot = d___CFStringMakeConstantString(name + 1);
        return slot;
    }
    /* Objective-C classes nobody provides get a placeholder class rather
     * than a code stub: messaging a stub crashes without saying what was
     * missing. */
    if (dx_objc_placeholder_class && !strncmp(name, "_OBJC_CLASS_$_", 14))
        return dx_objc_placeholder_class(name + 14, 0);
    if (dx_objc_placeholder_class && !strncmp(name, "_OBJC_METACLASS_$_", 18))
        return dx_objc_placeholder_class(name + 18, 1);
    return dx_ldr_make_stub(name);
}

/* ---- loader-provided symbols ----------------------------------------- */

void dx_ldr_stub_binder(void) { dx_fatal("dyld_stub_binder called (lazy binding is resolved eagerly)"); }
static void tlv_bootstrap(void) { dx_fatal("__tlv_bootstrap called"); }
static const struct mach_header_64 *mh_execute_header(void) { return dx_ldr_main_image ? dx_ldr_main_image->mh : NULL; }

static void *loader_symbol(const char *name) {
    if (!strcmp(name, "dyld_stub_binder")) return dx_ldr_stub_binder;
    if (!strcmp(name, "__tlv_bootstrap")) return tlv_bootstrap;
    if (!strcmp(name, "__mh_execute_header")) return (void *)mh_execute_header();
    return NULL;
}
