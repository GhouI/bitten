/* Rebasing and binding: dyld info, chained fixups, and the relocations used
 * before both. */
#define _GNU_SOURCE
#include <stdlib.h>
#include <string.h>

#include "loader_internal.h"

static void do_rebase(struct dx_image *img, uint32_t off, uint32_t size) {
    const uint8_t *p = dx_ldr_img_off(img, off);
    if (!p || !size) return;
    const uint8_t *end = p + size;
    uint64_t seg_addr = 0, addr = 0;
    while (p < end) {
        uint8_t byte = *p++;
        uint8_t imm = byte & REBASE_IMMEDIATE_MASK;
        switch (byte & REBASE_OPCODE_MASK) {
        case REBASE_OPCODE_DONE:
            return;
        case REBASE_OPCODE_SET_TYPE_IMM:
            break;
        case REBASE_OPCODE_SET_SEGMENT_AND_OFFSET_ULEB:
            if (imm >= img->nsegs) dx_fatal("%s: bad rebase segment", img->path);
            seg_addr = img->segs[imm].vmaddr + img->slide;
            addr = seg_addr + dx_ldr_read_uleb(&p, end);
            break;
        case REBASE_OPCODE_ADD_ADDR_ULEB:
            addr += dx_ldr_read_uleb(&p, end);
            break;
        case REBASE_OPCODE_ADD_ADDR_IMM_SCALED:
            addr += imm * 8;
            break;
        case REBASE_OPCODE_DO_REBASE_IMM_TIMES:
            for (int i = 0; i < imm; i++, addr += 8) *(uint64_t *)addr += img->slide;
            break;
        case REBASE_OPCODE_DO_REBASE_ULEB_TIMES: {
            uint64_t n = dx_ldr_read_uleb(&p, end);
            for (uint64_t i = 0; i < n; i++, addr += 8) *(uint64_t *)addr += img->slide;
            break;
        }
        case REBASE_OPCODE_DO_REBASE_ADD_ADDR_ULEB:
            *(uint64_t *)addr += img->slide;
            addr += 8 + dx_ldr_read_uleb(&p, end);
            break;
        case REBASE_OPCODE_DO_REBASE_ULEB_TIMES_SKIPPING_ULEB: {
            uint64_t n = dx_ldr_read_uleb(&p, end), skip = dx_ldr_read_uleb(&p, end);
            for (uint64_t i = 0; i < n; i++, addr += 8 + skip) *(uint64_t *)addr += img->slide;
            break;
        }
        default:
            dx_fatal("%s: unknown rebase opcode 0x%x", img->path, byte);
        }
    }
}

enum bind_kind { BIND_NORMAL, BIND_LAZY, BIND_WEAK };

static void bind_one(struct dx_image *img, enum bind_kind kind, uint64_t addr, int64_t ordinal,
                     const char *name, int flags, int64_t addend) {
    if (!name) return;
    if (kind == BIND_WEAK) {
        /* Coalesce weak definitions: use the first definition found in load
         * order; leave the slot alone when nobody else defines it. */
        void *r = NULL;
        for (int i = 0; i < dx_ldr_nimages && !r; i++) r = dx_ldr_lookup_in_image(dx_ldr_images[i], name, 0);
        if (!r) r = dx_registry_lookup(name);
        if (r) *(uint64_t *)addr = (uint64_t)r + addend;
        return;
    }
    void *r = dx_ldr_resolve(img, ordinal, name, flags & BIND_SYMBOL_FLAGS_WEAK_IMPORT);
    *(uint64_t *)addr = r ? (uint64_t)r + addend : 0;
}

static void do_bind(struct dx_image *img, uint32_t off, uint32_t size, enum bind_kind kind) {
    const uint8_t *p = dx_ldr_img_off(img, off);
    if (!p || !size) return;
    const uint8_t *end = p + size;
    uint64_t addr = 0;
    int64_t ordinal = 0, addend = 0;
    const char *name = NULL;
    int flags = 0;
    while (p < end) {
        uint8_t byte = *p++;
        uint8_t imm = byte & BIND_IMMEDIATE_MASK;
        switch (byte & BIND_OPCODE_MASK) {
        case BIND_OPCODE_DONE:
            if (kind != BIND_LAZY) return;
            break; /* lazy stream: entries are separated by DONE */
        case BIND_OPCODE_SET_DYLIB_ORDINAL_IMM:
            ordinal = imm;
            break;
        case BIND_OPCODE_SET_DYLIB_ORDINAL_ULEB:
            ordinal = dx_ldr_read_uleb(&p, end);
            break;
        case BIND_OPCODE_SET_DYLIB_SPECIAL_IMM:
            ordinal = imm ? (int8_t)(0xf0 | imm) : 0;
            break;
        case BIND_OPCODE_SET_SYMBOL_TRAILING_FLAGS_IMM:
            flags = imm;
            name = (const char *)p;
            p += strnlen(name, end - p) + 1;
            break;
        case BIND_OPCODE_SET_TYPE_IMM:
            break;
        case BIND_OPCODE_SET_ADDEND_SLEB:
            addend = dx_ldr_read_sleb(&p, end);
            break;
        case BIND_OPCODE_SET_SEGMENT_AND_OFFSET_ULEB:
            if (imm >= img->nsegs) dx_fatal("%s: bad bind segment", img->path);
            addr = img->segs[imm].vmaddr + img->slide + dx_ldr_read_uleb(&p, end);
            break;
        case BIND_OPCODE_ADD_ADDR_ULEB:
            addr += dx_ldr_read_uleb(&p, end);
            break;
        case BIND_OPCODE_DO_BIND:
            bind_one(img, kind, addr, ordinal, name, flags, addend);
            addr += 8;
            break;
        case BIND_OPCODE_DO_BIND_ADD_ADDR_ULEB:
            bind_one(img, kind, addr, ordinal, name, flags, addend);
            addr += 8 + dx_ldr_read_uleb(&p, end);
            break;
        case BIND_OPCODE_DO_BIND_ADD_ADDR_IMM_SCALED:
            bind_one(img, kind, addr, ordinal, name, flags, addend);
            addr += 8 + imm * 8;
            break;
        case BIND_OPCODE_DO_BIND_ULEB_TIMES_SKIPPING_ULEB: {
            uint64_t n = dx_ldr_read_uleb(&p, end), skip = dx_ldr_read_uleb(&p, end);
            for (uint64_t i = 0; i < n; i++, addr += 8 + skip)
                bind_one(img, kind, addr, ordinal, name, flags, addend);
            break;
        }
        default:
            dx_fatal("%s: unknown bind opcode 0x%x", img->path, byte);
        }
    }
}

/* ---- fixups: chained -------------------------------------------------- */

static void do_chained(struct dx_image *img) {
    const uint8_t *base = dx_ldr_img_off(img, img->chained_off);
    if (!base) return;
    const struct dyld_chained_fixups_header *h = (const void *)base;
    const char *symbols = (const char *)base + h->symbols_offset;
    const uint8_t *imports = base + h->imports_offset;

    void **targets = calloc(h->imports_count ? h->imports_count : 1, sizeof(void *));
    int64_t *addends = calloc(h->imports_count ? h->imports_count : 1, sizeof(int64_t));
    for (uint32_t i = 0; i < h->imports_count; i++) {
        int64_t ord;
        int weak;
        uint64_t name_off;
        int64_t addend = 0;
        if (h->imports_format == DYLD_CHAINED_IMPORT) {
            uint32_t v;
            memcpy(&v, imports + 4 * i, 4);
            uint8_t u = v & 0xff;
            ord = u >= 0xf0 ? (int8_t)u : (int64_t)u;
            weak = (v >> 8) & 1;
            name_off = v >> 9;
        } else if (h->imports_format == DYLD_CHAINED_IMPORT_ADDEND) {
            uint32_t v;
            int32_t a;
            memcpy(&v, imports + 8 * i, 4);
            memcpy(&a, imports + 8 * i + 4, 4);
            uint8_t u = v & 0xff;
            ord = u >= 0xf0 ? (int8_t)u : (int64_t)u;
            weak = (v >> 8) & 1;
            name_off = v >> 9;
            addend = a;
        } else if (h->imports_format == DYLD_CHAINED_IMPORT_ADDEND64) {
            uint64_t v, a;
            memcpy(&v, imports + 16 * i, 8);
            memcpy(&a, imports + 16 * i + 8, 8);
            ord = (int16_t)(v & 0xffff);
            weak = (v >> 16) & 1;
            name_off = v >> 32;
            addend = (int64_t)a;
        } else {
            dx_fatal("%s: unsupported chained import format %u", img->path, h->imports_format);
        }
        targets[i] = dx_ldr_resolve(img, ord, symbols + name_off, weak);
        addends[i] = addend;
    }

    const struct dyld_chained_starts_in_image *starts = (const void *)(base + h->starts_offset);
    for (uint32_t s = 0; s < starts->seg_count; s++) {
        if (!starts->seg_info_offset[s]) continue;
        const struct dyld_chained_starts_in_segment *ss =
            (const void *)((const uint8_t *)starts + starts->seg_info_offset[s]);
        if (ss->pointer_format != DYLD_CHAINED_PTR_64 &&
            ss->pointer_format != DYLD_CHAINED_PTR_64_OFFSET)
            dx_fatal("%s: unsupported chained pointer format %u", img->path, ss->pointer_format);
        for (uint32_t pg = 0; pg < ss->page_count; pg++) {
            uint16_t st = ss->page_start[pg];
            if (st == DYLD_CHAINED_PTR_START_NONE) continue;
            int multi = (st & 0x8000) != 0;
            uint32_t chain_idx = multi ? (uint32_t)(st & 0x7fff) : 0;
            for (uint32_t ci = 0;; ci++) {
                uint16_t entry = multi ? ss->page_start[chain_idx + ci] : st;
                uint16_t off = entry & 0x7fff;
                int done = multi ? ((entry & 0x8000) != 0) : 1;
                uint64_t *loc = (uint64_t *)((uintptr_t)img->mh + ss->segment_offset +
                                             (uint64_t)pg * ss->page_size + off);
                for (;;) {
                    uint64_t raw = *loc;
                    uint64_t next = (raw >> 51) & 0xfff;
                    if (raw >> 63) {
                        uint32_t ord = raw & 0xffffff;
                        uint8_t addend = (raw >> 24) & 0xff;
                        if (ord >= h->imports_count)
                            dx_fatal("%s: chained bind ordinal out of range", img->path);
                        *loc = targets[ord] ? (uint64_t)targets[ord] + addends[ord] + addend : 0;
                    } else {
                        uint64_t target = raw & 0xfffffffffULL;
                        uint64_t high8 = (raw >> 36) & 0xff;
                        if (ss->pointer_format == DYLD_CHAINED_PTR_64)
                            *loc = (target + img->slide) | (high8 << 56);
                        else
                            *loc = ((uintptr_t)img->mh + target) | (high8 << 56);
                    }
                    if (!next) break;
                    loc = (uint64_t *)((uint8_t *)loc + next * 4);
                }
                if (done) break;
            }
        }
    }
    free(targets);
    free(addends);
}

/* ---- fixups: before dyld info ----------------------------------------- */

/* Libraries linked for macOS 10.5 or earlier (GCC's runtime among them)
 * carry relocation entries instead of dyld info: local ones to slide,
 * external ones to bind, and symbol pointer sections whose entries are
 * named by the indirect symbol table. */
static void *classic_symbol(struct dx_image *img, uint32_t index) {
    const struct nlist_64 *syms = dx_ldr_img_off(img, img->symtab.symoff);
    const char *strs = dx_ldr_img_off(img, img->symtab.stroff);
    if (!syms || !strs || index >= img->symtab.nsyms || syms[index].n_strx >= img->symtab.strsize)
        dx_fatal("%s: bad symbol %u in a relocation", img->path, index);
    const struct nlist_64 *n = &syms[index];
    if ((n->n_type & N_EXT) && (n->n_desc & N_WEAK_DEF)) {
        /* Weak definitions, and references to them, all mean the first one. */
        for (int i = 0; i < dx_ldr_nimages; i++) {
            void *first = dx_ldr_lookup_in_image(dx_ldr_images[i], strs + n->n_strx, 0);
            if (first) return first;
        }
    }
    if ((n->n_type & N_TYPE) == N_SECT) return (void *)(n->n_value + img->slide);
    if ((n->n_type & N_TYPE) == N_ABS) return (void *)n->n_value;
    int64_t ordinal = BIND_SPECIAL_DYLIB_FLAT_LOOKUP;
    if (img->flags & MH_TWOLEVEL) {
        ordinal = n->n_desc >> 8;
        if (ordinal == 0xfe) ordinal = BIND_SPECIAL_DYLIB_FLAT_LOOKUP;
        else if (ordinal == 0xff) ordinal = BIND_SPECIAL_DYLIB_MAIN_EXECUTABLE;
    }
    return dx_ldr_resolve(img, ordinal, strs + n->n_strx, (n->n_desc & N_WEAK_REF) != 0);
}

static void classic_pointers_cb(struct dx_image *img, struct section_64 *s, void *ctx) {
    const uint32_t *indirect = ctx;
    uint32_t type = s->flags & SECTION_TYPE;
    uintptr_t *slots = (void *)(s->addr + img->slide);
    if (type == S_LAZY_SYMBOL_POINTERS || type == S_NON_LAZY_SYMBOL_POINTERS) {
        for (uint64_t i = 0; indirect && i < s->size / 8 && s->reserved1 + i < img->dysymtab.nindirectsyms; i++) {
            uint32_t index = indirect[s->reserved1 + i];
            if (index == INDIRECT_SYMBOL_LOCAL) slots[i] += img->slide;
            else if (!(index & INDIRECT_SYMBOL_ABS)) slots[i] = (uintptr_t)classic_symbol(img, index);
        }
    } else if (!strncmp(s->segname, "__DATA", 16) && !strncmp(s->sectname, "__dyld", 16) && s->size >= 16) {
        /* dyld's entry points: the lazy binder and _dyld_func_lookup */
        slots[0] = (uintptr_t)dx_ldr_stub_binder;
        slots[1] = (uintptr_t)dx_ldr_classic_func_lookup;
    }
}

static void do_classic(struct dx_image *img) {
    const struct dysymtab_command *d = &img->dysymtab;
    /* x86-64 relocation addresses count from the first writable segment. */
    uintptr_t base = 0;
    for (int i = 0; i < img->nsegs && !base; i++)
        if (img->segs[i].prot & 2) base = img->segs[i].vmaddr + img->slide;
    const struct relocation_info *local = dx_ldr_img_off(img, d->locreloff), *external = dx_ldr_img_off(img, d->extreloff);
    for (uint32_t i = 0; local && i < d->nlocrel; i++) {
        if (local[i].r_length != 3 || local[i].r_type != X86_64_RELOC_UNSIGNED)
            dx_fatal("%s: unsupported local relocation", img->path);
        *(uintptr_t *)(base + local[i].r_address) += img->slide;
    }
    for (uint32_t i = 0; external && i < d->nextrel; i++) {
        if (external[i].r_length != 3 || external[i].r_type != X86_64_RELOC_UNSIGNED || external[i].r_pcrel)
            dx_fatal("%s: unsupported external relocation", img->path);
        *(uintptr_t *)(base + external[i].r_address) += (uintptr_t)classic_symbol(img, external[i].r_symbolnum);
    }
    dx_ldr_each_section(img, classic_pointers_cb, d->nindirectsyms ? dx_ldr_img_off(img, d->indirectsymoff) : NULL);
}

void dx_ldr_bind_image_relocs(struct dx_image *img) {
    if (img->bound >= 1) return;
    img->bound = 1;
    if (img->chained_size) {
        do_chained(img);
    } else if (img->has_dyld_info) {
        do_rebase(img, img->dyld_info.rebase_off, img->dyld_info.rebase_size);
        do_bind(img, img->dyld_info.bind_off, img->dyld_info.bind_size, BIND_NORMAL);
        do_bind(img, img->dyld_info.lazy_bind_off, img->dyld_info.lazy_bind_size, BIND_LAZY);
        do_bind(img, img->dyld_info.weak_bind_off, img->dyld_info.weak_bind_size, BIND_WEAK);
    } else {
        do_classic(img);
    }
    dx_ldr_each_section(img, dx_ldr_tlv_scan_cb, NULL);
    dx_ldr_each_section(img, dx_ldr_tlv_desc_cb, NULL);
}
