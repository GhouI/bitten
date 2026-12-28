/* Questions about loaded images: names, addresses, unwind sections, symbol
 * names. */
#define _GNU_SOURCE
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "loader_internal.h"

uint32_t dx_image_count(void) { return dx_ldr_nimages; }
const char *dx_image_name(uint32_t i) { return i < (uint32_t)dx_ldr_nimages ? dx_ldr_images[i]->path : NULL; }
const void *dx_image_header(uint32_t i) { return i < (uint32_t)dx_ldr_nimages ? dx_ldr_images[i]->mh : NULL; }
int dx_image_is_bound(uint32_t i) { return i < (uint32_t)dx_ldr_nimages && dx_ldr_images[i]->bound >= 3; }
intptr_t dx_image_slide(uint32_t i) { return i < (uint32_t)dx_ldr_nimages ? (intptr_t)dx_ldr_images[i]->slide : 0; }

const struct dx_image *dx_image_for_address(const void *addr, const char **name_out,
                                            uintptr_t *base_out) {
    uintptr_t a = (uintptr_t)addr;
    for (int i = 0; i < dx_ldr_nimages; i++) {
        struct dx_image *img = dx_ldr_images[i];
        if (a >= img->lo + img->slide && a < img->hi + img->slide) {
            if (name_out) *name_out = img->path;
            if (base_out) *base_out = (uintptr_t)img->mh;
            return img;
        }
    }
    return NULL;
}

/* Where the image holding address keeps its unwind tables, for the unwinder
 * a program brings along (LLVM's libunwind). */
struct unwind_sections {
    const void *mh, *dwarf_section;
    uintptr_t dwarf_section_length;
    const void *compact_unwind_section;
    uintptr_t compact_unwind_section_length;
};
static void unwind_sections_cb(struct dx_image *img, struct section_64 *s, void *ctx) {
    struct unwind_sections *u = ctx;
    if (strncmp(s->segname, "__TEXT", 16)) return;
    if (!strncmp(s->sectname, "__eh_frame", 16)) {
        u->dwarf_section = (void *)(s->addr + img->slide);
        u->dwarf_section_length = s->size;
    } else if (!strncmp(s->sectname, "__unwind_info", 16)) {
        u->compact_unwind_section = (void *)(s->addr + img->slide);
        u->compact_unwind_section_length = s->size;
    }
}
static bool d__dyld_find_unwind_sections(const void *address, struct unwind_sections *u) {
    struct dx_image *img = (struct dx_image *)dx_image_for_address(address, NULL, NULL);
    if (!img) return false;
    *u = (struct unwind_sections){.mh = img->mh};
    dx_ldr_each_section(img, unwind_sections_cb, u);
    return true;
}
DX_FN(_dyld_find_unwind_sections);

/* BITTEN_PERF_MAP=1: each image's symbols go to /tmp/perf-<pid>.map,
 * where `perf report` looks for code it has no ELF symbols for, so
 * profiles name the functions of the Mach-O images (frameworks and the
 * program) instead of showing bare addresses. */
static int by_value(const void *a, const void *b) {
    uint64_t x = ((const struct nlist_64 *)a)->n_value, y = ((const struct nlist_64 *)b)->n_value;
    return x < y ? -1 : x > y;
}
void perf_map_add(struct dx_image *img);
void perf_map_add(struct dx_image *img) {
    static int on = -1;
    if (on < 0) on = getenv("BITTEN_PERF_MAP") != NULL;
    if (!on || !img->symtab.nsyms) return;
    struct nlist_64 *syms = dx_ldr_img_off(img, img->symtab.symoff);
    const char *strs = dx_ldr_img_off(img, img->symtab.stroff);
    if (!syms || !strs) return;
    struct nlist_64 *list = malloc(img->symtab.nsyms * sizeof *list);
    if (!list) return;
    uint32_t n = 0;
    for (uint32_t i = 0; i < img->symtab.nsyms; i++)
        if (!(syms[i].n_type & N_STAB) && (syms[i].n_type & N_TYPE) == N_SECT && syms[i].n_strx < img->symtab.strsize)
            list[n++] = syms[i];
    qsort(list, n, sizeof *list, by_value);
    char path[64];
    snprintf(path, sizeof path, "/tmp/perf-%d.map", (int)getpid());
    FILE *f = fopen(path, "a");
    if (f) {
        for (uint32_t i = 0; i < n; i++) {
            uint64_t start = list[i].n_value + img->slide;
            uint64_t end = i + 1 < n ? list[i + 1].n_value + img->slide : start + 16;
            if (end <= start) continue;
            const char *name = strs + list[i].n_strx;
            fprintf(f, "%lx %lx %s\n", (unsigned long)start, (unsigned long)(end - start), name[0] == '_' ? name + 1 : name);
        }
        fclose(f);
    }
    free(list);
}

/* Nearest preceding symbol, for dladdr and crash reports. */
const char *dx_symbol_for_address(const void *addr, uintptr_t *sym_addr) {
    uintptr_t a = (uintptr_t)addr;
    const struct dx_image *cimg = dx_image_for_address(addr, NULL, NULL);
    if (!cimg) return NULL;
    struct dx_image *img = (struct dx_image *)cimg;
    if (!img->symtab.nsyms) return NULL;
    struct nlist_64 *syms = dx_ldr_img_off(img, img->symtab.symoff);
    const char *strs = dx_ldr_img_off(img, img->symtab.stroff);
    if (!syms || !strs) return NULL;
    const char *best = NULL;
    uintptr_t best_addr = 0;
    for (uint32_t i = 0; i < img->symtab.nsyms; i++) {
        struct nlist_64 *n = &syms[i];
        if ((n->n_type & N_STAB) || (n->n_type & N_TYPE) != N_SECT) continue;
        uintptr_t v = n->n_value + img->slide;
        if (v <= a && v > best_addr && n->n_strx < img->symtab.strsize) {
            best_addr = v;
            best = strs + n->n_strx;
        }
    }
    if (sym_addr) *sym_addr = best_addr;
    return best;
}
