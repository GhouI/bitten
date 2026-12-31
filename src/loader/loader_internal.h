/* Shared by the files of the image loader: loader.c, stubs.c, symbols.c,
 * fixups.c, sections.c, paths.c and images.c. */
#ifndef BITTEN_LOADER_INTERNAL_H
#define BITTEN_LOADER_INTERNAL_H
#include <stdbool.h>
#include "../frameworks/hostlib/hostlib.h"
#include "dx.h"
#include "macho.h"

#define MAX_SEGS 48
#define MAX_DEPS 512
#define MAX_RPATHS 32
#define MAX_IMAGES 1024

struct seg {
    char name[17];
    uint64_t vmaddr, vmsize, fileoff, filesize;
    int prot;
};

struct dep {
    char *name;
    struct dx_image *img; /* NULL: provided by the shim registry */
    int weak, reexport;
};

struct dx_image {
    char *path;
    char *install_name;
    uint8_t *cmds; /* private copy of header + load commands */
    struct mach_header_64 *mh; /* mapped header */
    uintptr_t slide;
    uint64_t lo, hi; /* unslid address range */
    struct seg segs[MAX_SEGS];
    int nsegs;
    struct dep deps[MAX_DEPS];
    int ndeps;
    struct dx_image **providers; /* system images its imports were found in, beside deps: initialised before it */
    int nproviders;
    char *rpaths[MAX_RPATHS];
    int nrpaths;
    struct symtab_command symtab;
    struct dysymtab_command dysymtab;
    struct dyld_info_command dyld_info;
    int has_dyld_info;
    uint32_t trie_off, trie_size;
    uint32_t starts_off, starts_size; /* LC_FUNCTION_STARTS */
    uint32_t chained_off, chained_size;
    uint64_t entryoff;
    int has_entry;
    uint64_t thread_rip; /* LC_UNIXTHREAD entry (unslid), jumped to kernel-style */
    int has_thread;
    uint32_t filetype, flags;
    int bound, inited, visiting;
    struct dx_image *parent;     /* the image that had it loaded: its run paths count too */
    /* thread-local variables */
    uintptr_t tlv_start;
    size_t tlv_size;
    unsigned long tlv_key;
    int has_tlv;
};

typedef void (*section_cb)(struct dx_image *, struct section_64 *, void *);

/* loader.c */
extern struct dx_image *dx_ldr_images[MAX_IMAGES];
extern int dx_ldr_nimages;
extern struct dx_image *dx_ldr_main_image;
extern const char *dx_ldr_apple_strings[4];
uint64_t dx_ldr_read_uleb(const uint8_t **p, const uint8_t *end);
int64_t dx_ldr_read_sleb(const uint8_t **p, const uint8_t *end);
void *dx_ldr_img_off(struct dx_image *img, uint64_t off);
int dx_ldr_find_slice(int fd, uint64_t *off, uint64_t *size);

struct dx_image *dx_ldr_map_library(const char *path);

/* stubs.c */
void *dx_ldr_make_stub(const char *name);
void dx_ldr_note_missing(struct dx_image *img, const char *lib, const char *sym);
void dx_ldr_note_weak_missing(struct dx_image *img, const char *lib, const char *sym);

/* symbols.c */
void *dx_ldr_lookup_in_image(struct dx_image *img, const char *name, int depth);
int dx_ldr_classic_func_lookup(const char *name, void **address);
void *dx_ldr_resolve(struct dx_image *img, int64_t ordinal, const char *name, int weak);
void dx_ldr_stub_binder(void);

/* fixups.c */
void dx_ldr_bind_image_relocs(struct dx_image *img);

/* sections.c */
void dx_ldr_each_section(struct dx_image *img, section_cb cb, void *ctx);
void dx_ldr_tlv_scan_cb(struct dx_image *img, struct section_64 *s, void *ctx);
void dx_ldr_tlv_desc_cb(struct dx_image *img, struct section_64 *s, void *ctx);
void dx_ldr_initialise(struct dx_image *img);

/* paths.c */
int dx_ldr_resolve_dylib_path(struct dx_image *from, const char *name, char *out);
bool dx_ldr_is_system_swift(const char *name);

#endif
