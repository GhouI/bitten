/* Exception unwinding through Mach-O code.
 *
 * Mach-O images describe their frames in __TEXT,__unwind_info ("compact
 * unwind": a 32-bit code per function), falling back to DWARF FDEs in
 * __TEXT,__eh_frame for the functions the codes cannot express. The host's
 * unwinder (libgcc) understands neither section where it finds it, but it
 * accepts DWARF registered at run time. So each image's tables are
 * rewritten once as an ordinary .eh_frame and registered: libgcc then walks
 * Mach-O and host frames alike, which matters because exceptions cross
 * host code (a qsort comparator, a dispatch block, an Objective-C callback).
 *
 * This happens on the first throw after an image loads, so programs that
 * never throw pay nothing. */
#define _GNU_SOURCE
#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <unwind.h>

#include "dx.h"
#include "loader_internal.h"

void __register_frame(void *begin);
void __deregister_frame(void *begin);

enum {
    DWARF_RBX = 3, DWARF_RBP = 6, DWARF_RSP = 7, DWARF_RA = 16,
    CFA_OFFSET = 0x80, CFA_DEF_CFA = 0x0c, CFA_VAL_EXPRESSION = 0x16,
    OP_DEREF = 0x06, OP_CONST1U = 0x08, OP_CONST8U = 0x0e, OP_AND = 0x1a, OP_MINUS = 0x1c,
    PE_ABSPTR = 0x00, PE_OMIT = 0xff, PE_PCREL = 0x10, PE_INDIRECT = 0x80,
};

/* mach-o/compact_unwind_encoding.h */
enum {
    UNWIND_HAS_LSDA = 0x40000000,
    UNWIND_PERSONALITY_SHIFT = 28,
    UNWIND_MODE_MASK = 0x0f000000,
    UNWIND_MODE_RBP_FRAME = 0x01000000,
    UNWIND_MODE_STACK_IMMD = 0x02000000,
    UNWIND_MODE_STACK_IND = 0x03000000,
    UNWIND_MODE_DWARF = 0x04000000,
    PAGE_REGULAR = 2,
    PAGE_COMPRESSED = 3,
};
struct unwind_header {
    uint32_t version, encodings_off, n_encodings, personalities_off, n_personalities, index_off, n_index;
};
struct unwind_index {
    uint32_t func, page_off, lsda_off;
};
struct unwind_lsda {
    uint32_t func, lsda;
};
struct unwind_page {
    uint32_t kind;
    uint16_t entries_off, n_entries;
    uint16_t encodings_off, n_encodings; /* compressed pages only */
};

struct out {
    uint8_t *p;
    size_t n, cap;
};

static void put(struct out *o, const void *data, size_t n) {
    if (o->n + n > o->cap) {
        o->cap = (o->cap + n) * 2 + 4096;
        o->p = realloc(o->p, o->cap);
        if (!o->p) dx_fatal("unwinder: out of memory");
    }
    memcpy(o->p + o->n, data, n);
    o->n += n;
}
static void put8(struct out *o, uint8_t v) { put(o, &v, 1); }
static void put32(struct out *o, uint32_t v) { put(o, &v, 4); }
static void put64(struct out *o, uint64_t v) { put(o, &v, 8); }
static void put_uleb(struct out *o, uint64_t v) {
    do {
        uint8_t b = v & 0x7f;
        v >>= 7;
        put8(o, v ? b | 0x80 : b);
    } while (v);
}

/* Pads a CIE or FDE with DW_CFA_nop and fills in its length. */
static void finish_entry(struct out *o, size_t start) {
    while ((o->n - start) % 8 != 4) put8(o, 0);
    uint32_t len = (uint32_t)(o->n - start - 4);
    memcpy(o->p + start, &len, 4);
}

static uint64_t get_uleb(const uint8_t **p, const uint8_t *end) {
    uint64_t v = 0;
    for (int shift = 0; *p < end; shift += 7) {
        uint8_t b = *(*p)++;
        if (shift < 64) v |= (uint64_t)(b & 0x7f) << shift;
        if (!(b & 0x80)) break;
    }
    return v;
}
static uint32_t get32(const uint8_t *p) {
    uint32_t v;
    memcpy(&v, p, 4);
    return v;
}

/* A CIE in the rewritten table; every pointer in it and its FDEs is absolute. */
static size_t begin_cie(struct out *o, uintptr_t personality, int signal) {
    size_t start = o->n;
    put32(o, 0);
    put32(o, 0);
    put8(o, 1);
    put(o, "z", 1);
    if (personality) put(o, "P", 1);
    put(o, "LR", 2);
    if (signal) put(o, "S", 1);
    put8(o, 0);
    return start;
}
static void put_augmentation(struct out *o, uintptr_t personality) {
    put_uleb(o, personality ? 11 : 2);
    if (personality) {
        put8(o, PE_ABSPTR);
        put64(o, personality);
    }
    put8(o, PE_ABSPTR);
    put8(o, PE_ABSPTR);
}
static size_t begin_fde(struct out *o, size_t cie, uintptr_t pc, uintptr_t size, uintptr_t lsda) {
    size_t start = o->n;
    put32(o, 0);
    put32(o, (uint32_t)(start + 4 - cie));
    put64(o, pc);
    put64(o, size);
    put_uleb(o, 8);
    put64(o, lsda);
    return start;
}

/* ---- Swift's async functions ---------------------------------------------
 *
 * Their first instruction sets bit 60 of the caller's rbp, before saving it,
 * to mark the frame for debuggers; their last clears it again. Unwinding has
 * to clear it as well: the caller's frame is found through that register. */

static int marks_rbp(uintptr_t pc) {
    static const uint8_t bts[] = {0x48, 0x0f, 0xba, 0xed, 0x3c}; /* btsq $60, %rbp */
    static const uint8_t or[] = {0x48, 0x0b, 0x2d};              /* orq flags(%rip), %rbp */
    return !memcmp((const void *)pc, bts, sizeof bts) || !memcmp((const void *)pc, or, sizeof or);
}
/* The caller's rbp is what lies `offset` below the CFA, without the mark. */
static void put_marked_rbp(struct out *o, uint8_t offset) {
    put8(o, CFA_VAL_EXPRESSION);
    put_uleb(o, DWARF_RBP);
    put_uleb(o, 14);
    put8(o, OP_CONST1U);
    put8(o, offset);
    put8(o, OP_MINUS);
    put8(o, OP_DEREF);
    put8(o, OP_CONST8U);
    put64(o, ~((uint64_t)1 << 60));
    put8(o, OP_AND);
}
/* Copies an async function's frame instructions; the data alignment is -8. */
static void put_marked_insns(struct out *o, const uint8_t *p, const uint8_t *end) {
    while (p < end) {
        const uint8_t *insn = p;
        uint8_t op = *p++;
        if ((op & 0xc0) == CFA_OFFSET) {
            uint64_t slot = get_uleb(&p, end);
            if (op == (CFA_OFFSET | DWARF_RBP) && slot < 32) {
                put_marked_rbp(o, (uint8_t)(slot * 8));
                continue;
            }
        } else if (!(op & 0xc0)) {
            /* operands: numbers, then a block's length and the block */
            static const uint8_t numbers[0x17] = {[0x05] = 2, [0x06] = 1, [0x07] = 1, [0x08] = 1, [0x09] = 2, [0x0c] = 2,
                [0x0d] = 1, [0x0e] = 1, [0x10] = 1, [0x11] = 2, [0x12] = 2, [0x13] = 1, [0x14] = 2, [0x15] = 2, [0x16] = 1};
            if (op == 0x01) p += 8;                    /* set_loc */
            else if (op >= 0x02 && op <= 0x04) p += 1 << (op - 2); /* advance_loc1, 2, 4 */
            else if (op == 0x2e) get_uleb(&p, end);    /* GNU_args_size */
            else if (op < sizeof numbers) for (int i = 0; i < numbers[op]; i++) get_uleb(&p, end);
            if (op == 0x0f || op == 0x10 || op == CFA_VAL_EXPRESSION) {
                uint64_t n = get_uleb(&p, end);
                p += n;
            }
        }
        if (p > end) p = end;
        put(o, insn, (size_t)(p - insn));
    }
}

/* ---- __eh_frame ---------------------------------------------------------- */

struct fde {
    uintptr_t pc, size, lsda;
    const uint8_t *cie, *insns, *end;
};
struct cie {
    uintptr_t personality;
    uint64_t code_align;
    const uint8_t *data_align, *insns, *end; /* data_align: the raw SLEB128 */
    uint8_t ra, lsda_enc, fde_enc;
    int signal, has_aug;
};

static uintptr_t read_encoded(const uint8_t **pp, const uint8_t *end, uint8_t enc) {
    const uint8_t *p = *pp;
    if (enc == PE_OMIT) return 0;
    uintptr_t v = 0;
    int size = 8;
    switch (enc & 0x0f) {
    case 0x02: case 0x0a: size = 2; break;
    case 0x03: case 0x0b: size = 4; break;
    case 0x00: case 0x04: case 0x0c: break;
    default: dx_fatal("unwinder: unsupported pointer encoding 0x%x in __eh_frame", enc);
    }
    if (p + size > end) dx_fatal("unwinder: truncated __eh_frame");
    memcpy(&v, p, (size_t)size);
    if ((enc & 0x0f) == 0x0a) v = (uintptr_t)(intptr_t)(int16_t)v;
    if ((enc & 0x0f) == 0x0b) v = (uintptr_t)(intptr_t)(int32_t)v;
    if (v && (enc & 0x70) == PE_PCREL) v += (uintptr_t)p;
    if (v && (enc & PE_INDIRECT)) v = *(uintptr_t *)v;
    *pp = p + size;
    return v;
}

static int parse_cie(const uint8_t *p, const uint8_t *limit, struct cie *c) {
    memset(c, 0, sizeof *c);
    if (p + 9 > limit) return 0;
    uint32_t len = get32(p);
    if (len == 0xffffffff || len > (size_t)(limit - p) - 4 || get32(p + 4) != 0) return 0;
    c->end = p + 4 + len;
    p += 8;
    if (*p != 1 && *p != 3) return 0;
    uint8_t version = *p++;
    const char *aug = (const char *)p;
    p = memchr(p, 0, (size_t)(c->end - p));
    if (!p) return 0;
    p++;
    c->code_align = get_uleb(&p, c->end);
    c->data_align = p;
    get_uleb(&p, c->end);
    c->ra = version == 1 ? *p++ : (uint8_t)get_uleb(&p, c->end);
    c->lsda_enc = PE_OMIT;
    if (*aug == 'z') {
        c->has_aug = 1;
        uint64_t n = get_uleb(&p, c->end);
        const uint8_t *insns = p + n;
        for (const char *a = aug + 1; *a; a++) {
            if (*a == 'P') {
                uint8_t enc = *p++;
                c->personality = read_encoded(&p, c->end, enc);
            } else if (*a == 'L') c->lsda_enc = *p++;
            else if (*a == 'R') c->fde_enc = *p++;
            else if (*a == 'S') c->signal = 1;
        }
        p = insns;
    }
    c->insns = p;
    return p <= c->end;
}

static int fde_by_pc(const void *a, const void *b) {
    uintptr_t x = ((const struct fde *)a)->pc, y = ((const struct fde *)b)->pc;
    return x < y ? -1 : x > y;
}

static struct fde *read_eh_frame(const uint8_t *sect, size_t size, size_t *count) {
    struct fde *list = NULL;
    size_t n = 0, cap = 0;
    const uint8_t *limit = sect + size, *last_cie = NULL;
    struct cie c = {0};
    for (const uint8_t *p = sect; p + 8 <= limit;) {
        uint32_t len = get32(p);
        if (!len || len == 0xffffffff || len > (size_t)(limit - p) - 4) break;
        const uint8_t *end = p + 4 + len, *id = p + 4;
        uint32_t back = get32(id);
        if (back && back <= (size_t)(id - sect)) {
            const uint8_t *cie = id - back;
            if (cie != last_cie) last_cie = parse_cie(cie, limit, &c) ? cie : NULL;
            if (last_cie) {
                struct fde f = {.cie = cie, .end = end};
                const uint8_t *q = id + 4;
                f.pc = read_encoded(&q, end, c.fde_enc);
                f.size = read_encoded(&q, end, c.fde_enc & 0x0f);
                if (c.has_aug) {
                    uint64_t aug = get_uleb(&q, end);
                    const uint8_t *insns = q + aug;
                    if (aug) f.lsda = read_encoded(&q, end, c.lsda_enc);
                    q = insns;
                }
                f.insns = q;
                if (f.pc && f.size && q <= end) {
                    if (n == cap) {
                        cap = cap ? cap * 2 : 256;
                        list = realloc(list, cap * sizeof *list);
                        if (!list) dx_fatal("unwinder: out of memory");
                    }
                    list[n++] = f;
                }
            }
        }
        p = end;
    }
    if (n) qsort(list, n, sizeof *list, fde_by_pc);
    *count = n;
    return list;
}

struct table {
    struct out o;
    uintptr_t base;
    size_t cies[4]; /* offset + 1 of the CIE for each compact personality */
    uintptr_t personalities[4];
    struct fde *fdes;
    size_t n_fdes;
    const uint8_t *copied_cie; /* the last __eh_frame CIE rewritten, and where to */
    size_t copied_at;
    int copied_by_8; /* its data alignment is -8 */
    const uint8_t *starts, *starts_end; /* what is unread of LC_FUNCTION_STARTS */
    uint64_t start;                     /* the last function start read */
};

static void copy_fde(struct table *t, const struct fde *f) {
    if (t->copied_cie != f->cie) {
        struct cie c;
        if (!parse_cie(f->cie, f->end, &c)) return;
        t->copied_at = begin_cie(&t->o, c.personality, c.signal);
        put_uleb(&t->o, c.code_align);
        const uint8_t *p = c.data_align;
        t->copied_by_8 = *p == 0x78;
        do put8(&t->o, *p);
        while (*p++ & 0x80);
        put8(&t->o, c.ra);
        put_augmentation(&t->o, c.personality);
        put(&t->o, c.insns, (size_t)(c.end - c.insns));
        finish_entry(&t->o, t->copied_at);
        t->copied_cie = f->cie;
    }
    size_t start = begin_fde(&t->o, t->copied_at, f->pc, f->size, f->lsda);
    if (t->copied_by_8 && marks_rbp(f->pc)) put_marked_insns(&t->o, f->insns, f->end);
    else put(&t->o, f->insns, (size_t)(f->end - f->insns));
    finish_entry(&t->o, start);
}

static const struct fde *find_fde(const struct table *t, uintptr_t pc) {
    size_t lo = 0, hi = t->n_fdes;
    while (lo < hi) {
        size_t mid = (lo + hi) / 2;
        if (t->fdes[mid].pc + t->fdes[mid].size <= pc) lo = mid + 1;
        else hi = mid;
    }
    return lo < t->n_fdes && t->fdes[lo].pc <= pc ? &t->fdes[lo] : NULL;
}

/* ---- __unwind_info ------------------------------------------------------- */

static size_t compact_cie(struct table *t, unsigned personality) {
    if (!t->cies[personality]) {
        uintptr_t routine = t->personalities[personality];
        size_t start = begin_cie(&t->o, routine, 0);
        put_uleb(&t->o, 1);
        put8(&t->o, 0x78); /* data alignment -8 */
        put8(&t->o, DWARF_RA);
        put_augmentation(&t->o, routine);
        put8(&t->o, CFA_DEF_CFA);
        put_uleb(&t->o, DWARF_RSP);
        put_uleb(&t->o, 8);
        put8(&t->o, CFA_OFFSET | DWARF_RA);
        put_uleb(&t->o, 1);
        finish_entry(&t->o, start);
        t->cies[personality] = start + 1;
    }
    return t->cies[personality] - 1;
}

/* Compact register numbers 1..6 are rbx, r12, r13, r14, r15, rbp. */
static const uint8_t compact_reg[8] = {0, DWARF_RBX, 12, 13, 14, 15, DWARF_RBP, 0};

/* The registers a frameless function pushed, in address order: the encoding
 * holds which of the 6 they are as a permutation number. */
static void frameless_registers(uint32_t enc, unsigned count, uint8_t out[6]) {
    static const uint8_t radix[7][6] = {
        {0}, {1}, {5, 1}, {20, 4, 1}, {60, 12, 3, 1}, {120, 24, 6, 2, 1}, {120, 24, 6, 2, 1, 1},
    };
    uint32_t perm = enc & 0x3ff;
    uint8_t used[7] = {0};
    for (unsigned i = 0; i < count; i++) {
        unsigned digit = count == 6 && i == 5 ? 0 : perm / radix[count][i];
        perm -= digit * radix[count][i];
        for (uint8_t r = 1; r < 7; r++) {
            if (used[r]) continue;
            if (!digit--) {
                used[r] = 1;
                out[i] = r;
                break;
            }
        }
    }
}

static void put_compact(struct table *t, uint32_t func, uint32_t end, uint32_t enc, uintptr_t lsda, int marked) {
    uintptr_t pc = t->base + func;
    uint32_t mode = enc & UNWIND_MODE_MASK;
    size_t cie = compact_cie(t, enc >> UNWIND_PERSONALITY_SHIFT & 3);
    size_t start = begin_fde(&t->o, cie, pc, end - func, lsda);
    if (mode == UNWIND_MODE_RBP_FRAME) {
        put8(&t->o, CFA_DEF_CFA);
        put_uleb(&t->o, DWARF_RBP);
        put_uleb(&t->o, 16);
        if (marked) put_marked_rbp(&t->o, 16);
        else {
            put8(&t->o, CFA_OFFSET | DWARF_RBP);
            put_uleb(&t->o, 2);
        }
        unsigned first = 2 + (enc >> 16 & 0xff);
        for (unsigned i = 0; i < 5; i++) {
            unsigned reg = enc >> (3 * i) & 7;
            if (!reg || !compact_reg[reg]) continue;
            put8(&t->o, CFA_OFFSET | compact_reg[reg]);
            put_uleb(&t->o, first - i);
        }
    } else {
        uint32_t size = (enc >> 16 & 0xff) * 8;
        unsigned count = enc >> 10 & 7;
        /* too large for the code: read it from the function's `sub $n, %rsp` */
        if (mode == UNWIND_MODE_STACK_IND)
            size = get32((const uint8_t *)pc + (enc >> 16 & 0xff)) + 8 * (enc >> 13 & 7);
        if (count > 6) count = 0;
        put8(&t->o, CFA_DEF_CFA);
        put_uleb(&t->o, DWARF_RSP);
        put_uleb(&t->o, size);
        uint8_t regs[6] = {0};
        frameless_registers(enc, count, regs);
        for (unsigned i = 0; i < count; i++) {
            if (!regs[i]) continue;
            put8(&t->o, CFA_OFFSET | compact_reg[regs[i]]);
            put_uleb(&t->o, 1 + count - i);
        }
    }
    finish_entry(&t->o, start);
}

/* The first function that starts after `func`, or UINT64_MAX. The entries,
 * and so what is asked for, come in order of address. */
static uint64_t start_after(struct table *t, uint64_t func) {
    while (t->start <= func) {
        uint64_t step = t->starts < t->starts_end ? get_uleb(&t->starts, t->starts_end) : 0;
        t->start = step ? t->start + step : UINT64_MAX;
    }
    return t->start;
}

static void emit_compact(struct table *t, uint32_t func, uint32_t end, uint32_t enc, uintptr_t lsda) {
    uint32_t mode = enc & UNWIND_MODE_MASK;
    if (!mode || end <= func) return;
    if (mode == UNWIND_MODE_DWARF) {
        const struct fde *f = find_fde(t, t->base + func);
        if (f) copy_fde(t, f);
        return;
    }
    if (mode > UNWIND_MODE_STACK_IND) return;
    int marked = mode == UNWIND_MODE_RBP_FRAME && marks_rbp(t->base + func);
    /* Linkers give neighbouring functions with the same code one entry (not
     * those with an LSDA, whose addresses count from the entry's start), so
     * it is cut where async functions and others meet. */
    if (mode == UNWIND_MODE_RBP_FRAME && !lsda) {
        for (uint64_t at = start_after(t, func); at < end; at = start_after(t, at)) {
            int marks = marks_rbp(t->base + at);
            if (marks == marked) continue;
            put_compact(t, func, (uint32_t)at, enc, 0, marked);
            func = (uint32_t)at;
            marked = marks;
        }
    }
    put_compact(t, func, end, enc, lsda, marked);
}

static uintptr_t find_lsda(const struct table *t, const struct unwind_lsda *list, size_t n, uint32_t func) {
    size_t lo = 0, hi = n;
    while (lo < hi) {
        size_t mid = (lo + hi) / 2;
        if (list[mid].func < func) lo = mid + 1;
        else hi = mid;
    }
    return lo < n && list[lo].func == func ? t->base + list[lo].lsda : 0;
}

static void convert_unwind_info(struct table *t, const uint8_t *sect) {
    const struct unwind_header *h = (const void *)sect;
    if (h->version != 1) return;
    const uint32_t *common = (const void *)(sect + h->encodings_off);
    const uint32_t *personalities = (const void *)(sect + h->personalities_off);
    for (uint32_t i = 0; i < h->n_personalities && i < 3; i++)
        t->personalities[i + 1] = *(uintptr_t *)(t->base + personalities[i]);
    const struct unwind_index *index = (const void *)(sect + h->index_off);
    for (uint32_t i = 0; i + 1 < h->n_index; i++) {
        if (!index[i].page_off) continue;
        const struct unwind_page *page = (const void *)(sect + index[i].page_off);
        const uint32_t *entries = (const void *)((const uint8_t *)page + page->entries_off);
        const uint32_t *local = (const void *)((const uint8_t *)page + page->encodings_off);
        const struct unwind_lsda *lsdas = (const void *)(sect + index[i].lsda_off);
        size_t n_lsdas = (index[i + 1].lsda_off - index[i].lsda_off) / sizeof *lsdas;
        for (uint32_t j = 0; j < page->n_entries; j++) {
            uint32_t func, enc, end = index[i + 1].func;
            if (page->kind == PAGE_REGULAR) {
                func = entries[2 * j];
                enc = entries[2 * j + 1];
                if (j + 1 < page->n_entries) end = entries[2 * j + 2];
            } else if (page->kind == PAGE_COMPRESSED) {
                uint32_t e = entries[j] >> 24;
                func = index[i].func + (entries[j] & 0xffffff);
                enc = e < h->n_encodings ? common[e] : local[e - h->n_encodings];
                if (j + 1 < page->n_entries) end = index[i].func + (entries[j + 1] & 0xffffff);
            } else break;
            emit_compact(t, func, end, enc, enc & UNWIND_HAS_LSDA ? find_lsda(t, lsdas, n_lsdas, func) : 0);
        }
    }
}

static void register_image(const void *header) {
    const struct dx_image *img = dx_image_for_address(header, NULL, NULL);
    if (!img) return;
    struct table t = {.base = (uintptr_t)header};
    size_t info_size = 0, eh_size = 0;
    const uint8_t *info = dx_image_section(img, "__unwind_info", &info_size);
    const uint8_t *eh = dx_image_section(img, "__eh_frame", &eh_size);
    for (int i = 0; i < img->nsegs; i++) { /* the list, as far as its segment goes: a damaged file may say more */
        const struct seg *s = &img->segs[i];
        if (img->starts_off < s->fileoff || img->starts_off - s->fileoff >= s->filesize) continue;
        uint64_t left = s->filesize - (img->starts_off - s->fileoff);
        t.starts = (const uint8_t *)(img->slide + s->vmaddr + (img->starts_off - s->fileoff));
        t.starts_end = t.starts + (img->starts_size < left ? img->starts_size : left);
        break;
    }
    if (eh && eh_size) t.fdes = read_eh_frame(eh, eh_size, &t.n_fdes);
    if (info && info_size >= sizeof(struct unwind_header)) convert_unwind_info(&t, info);
    else for (size_t i = 0; i < t.n_fdes; i++) copy_fde(&t, &t.fdes[i]);
    free(t.fdes);
    if (!t.o.n) return;
    put32(&t.o, 0);
    __register_frame(t.o.p);
}

/* Makes the unwind tables of every loaded image known to the host unwinder. */
void dx_unwind_sync(void) {
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    static uint32_t registered;
    uint32_t count = dx_image_count();
    if (__atomic_load_n(&registered, __ATOMIC_ACQUIRE) >= count) return;
    pthread_mutex_lock(&lock);
    uint32_t i = registered;
    /* another thread may be half way through loading an image: its
     * personality pointers are not bound yet */
    while (i < count && dx_image_is_bound(i)) register_image(dx_image_header(i++));
    __atomic_store_n(&registered, i, __ATOMIC_RELEASE);
    pthread_mutex_unlock(&lock);
}

/* ---- the _Unwind_* interface --------------------------------------------- */

static _Unwind_Reason_Code d_raise(struct _Unwind_Exception *e) {
    dx_unwind_sync();
    return _Unwind_RaiseException(e);
}
DX_EXPORT("__Unwind_RaiseException", d_raise);
static _Unwind_Reason_Code d_forced_unwind(struct _Unwind_Exception *e, _Unwind_Stop_Fn stop, void *arg) {
    dx_unwind_sync();
    return _Unwind_ForcedUnwind(e, stop, arg);
}
DX_EXPORT("__Unwind_ForcedUnwind", d_forced_unwind);
static _Unwind_Reason_Code d_resume_or_rethrow(struct _Unwind_Exception *e) {
    dx_unwind_sync();
    return _Unwind_Resume_or_Rethrow(e);
}
DX_EXPORT("__Unwind_Resume_or_Rethrow", d_resume_or_rethrow);
/* Darwin's walk starts at the caller and returns what the visitor stopped
 * it with; the host's starts here and returns an error of its own. */
struct walk {
    _Unwind_Trace_Fn visit;
    void *arg;
    int depth;
    _Unwind_Reason_Code stopped;
};
static _Unwind_Reason_Code walk_visit(struct _Unwind_Context *context, void *arg) {
    struct walk *w = arg;
    if (!w->depth++) return _URC_NO_REASON;
    return w->stopped = w->visit(context, w->arg);
}
static _Unwind_Reason_Code d_unwind_backtrace(_Unwind_Trace_Fn visit, void *arg) {
    if (!visit) return _URC_END_OF_STACK;
    struct walk w = {visit, arg, 0, _URC_NO_REASON};
    dx_unwind_sync();
    _Unwind_Reason_Code r = _Unwind_Backtrace(walk_visit, &w);
    return w.stopped ? w.stopped : r;
}
DX_EXPORT("__Unwind_Backtrace", d_unwind_backtrace);
static void *d_find_enclosing(void *pc) {
    dx_unwind_sync();
    return _Unwind_FindEnclosingFunction(pc);
}
DX_EXPORT("__Unwind_FindEnclosingFunction", d_find_enclosing);
DX_EXPORT("__Unwind_Resume", _Unwind_Resume);
DX_EXPORT("__Unwind_DeleteException", _Unwind_DeleteException);
DX_EXPORT("__Unwind_GetGR", _Unwind_GetGR);
DX_EXPORT("__Unwind_SetGR", _Unwind_SetGR);
static _Unwind_Ptr d_get_ip(struct _Unwind_Context *c) { return c ? _Unwind_GetIP(c) : 0; }
DX_EXPORT("__Unwind_GetIP", d_get_ip);
static _Unwind_Ptr d_get_ip_info(struct _Unwind_Context *c, int *before) {
    *before = 0;
    return c ? _Unwind_GetIPInfo(c, before) : 0;
}
DX_EXPORT("__Unwind_GetIPInfo", d_get_ip_info);
DX_EXPORT("__Unwind_SetIP", _Unwind_SetIP);
static _Unwind_Word d_get_cfa(struct _Unwind_Context *c) { return c ? _Unwind_GetCFA(c) : 0; }
DX_EXPORT("__Unwind_GetCFA", d_get_cfa);
DX_EXPORT("__Unwind_GetRegionStart", _Unwind_GetRegionStart);
DX_EXPORT("__Unwind_GetLanguageSpecificData", _Unwind_GetLanguageSpecificData);
DX_EXPORT("__Unwind_GetTextRelBase", _Unwind_GetTextRelBase);
DX_EXPORT("__Unwind_GetDataRelBase", _Unwind_GetDataRelBase);

/* libgcc's older registration of whole sections, for programs that bring its
 * start files. */
extern void __register_frame_info(const void *, void *), __register_frame_info_bases(const void *, void *, void *, void *);
extern void __register_frame_info_table(void *, void *), __register_frame_info_table_bases(void *, void *, void *, void *);
extern void __register_frame_table(void *), *__deregister_frame_info(const void *), *__deregister_frame_info_bases(const void *);
extern const void *_Unwind_Find_FDE(void *, void *);
DX_PASS(__register_frame_info); DX_PASS(__register_frame_info_bases); DX_PASS(__register_frame_info_table);
DX_PASS(__register_frame_info_table_bases); DX_PASS(__register_frame_table); DX_PASS(__deregister_frame_info);
DX_PASS(__deregister_frame_info_bases); DX_PASS(_Unwind_Find_FDE);

/* For code generated at run time: a JIT registers each function's FDE on
 * macOS, where the host's version takes a whole section. A copy made here
 * supplies the CIE and terminator it needs. */
struct jit_frame {
    struct jit_frame *next;
    const uint8_t *fde;
    uint8_t *copy;
};
static struct jit_frame *jit_frames;
static pthread_mutex_t jit_lock = PTHREAD_MUTEX_INITIALIZER;

static void d_register_frame(const uint8_t *fde) {
    uint32_t len = fde ? get32(fde) : 0, back = len ? get32(fde + 4) : 0;
    if (!back) return;
    const uint8_t *cie = fde + 4 - back;
    size_t n = 0;
    struct table t = {0};
    /* read_eh_frame wants the CIE before the FDE in one range, which
     * the back-pointer guarantees */
    t.fdes = read_eh_frame(cie, (size_t)(fde + 4 + len - cie), &n);
    for (size_t i = 0; i < n; i++)
        if (t.fdes[i].end == fde + 4 + len) copy_fde(&t, &t.fdes[i]);
    free(t.fdes);
    if (!t.o.n) return;
    put32(&t.o, 0);
    struct jit_frame *f = malloc(sizeof *f);
    if (!f) dx_fatal("unwinder: out of memory");
    *f = (struct jit_frame){.fde = fde, .copy = t.o.p};
    __register_frame(f->copy);
    pthread_mutex_lock(&jit_lock);
    f->next = jit_frames;
    jit_frames = f;
    pthread_mutex_unlock(&jit_lock);
}
DX_EXPORT("___register_frame", d_register_frame);
static void d_deregister_frame(const uint8_t *fde) {
    pthread_mutex_lock(&jit_lock);
    struct jit_frame **link = &jit_frames, *f;
    while ((f = *link) && f->fde != fde) link = &f->next;
    if (f) *link = f->next;
    pthread_mutex_unlock(&jit_lock);
    if (!f) return;
    __deregister_frame(f->copy);
    free(f->copy);
    free(f);
}
DX_EXPORT("___deregister_frame", d_deregister_frame);
