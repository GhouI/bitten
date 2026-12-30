/* CGPDFContext: the fonts of its text. A face goes into the file with the
 * outlines of the glyphs that were not used blanked, which pack to nothing;
 * glyphs keep their numbers, and those are the text's codes. */
#include <stdlib.h>
#include <string.h>

#include "pdf_write.h"
#include "../coretext/ct.h"

struct pdf_used_font {
    struct pdf_used_font *next;
    const struct ttf *face;               /* faces stay for as long as the program does */
    int object;
    uint8_t used[8192];                   /* a bit for each glyph */
};
#define HAS(set, g) ((set)[(g) >> 3] >> ((g) & 7) & 1)
#define TAG(a, b, c, d) ((uint32_t)(a) << 24 | (uint32_t)(b) << 16 | (uint32_t)(c) << 8 | (uint32_t)(d))

int pdf_out_glyph_code(const struct ttf *face, uint16_t glyph) { return face->cff && cff_is_cid(face->cff) ? cff_cid(face->cff, glyph) : glyph; }

int pdf_out_use_glyphs(struct pdf_output *o, const struct ttf *face, const uint16_t *glyphs, size_t n) {
    if (face->base) return 0; /* a variable font's file would say its default design */
    struct pdf_used_font *f = o->fonts;
    while (f && f->face != face) f = f->next;
    if (!f) {
        f = calloc(1, sizeof *f);
        if (!f) return 0;
        f->face = face, f->object = pdf_out_object(o), f->next = o->fonts;
        o->fonts = f;
        pdf_out_resource(o, PDF_FONT, f->object);
    }
    for (size_t i = 0; i < n; i++) f->used[glyphs[i] >> 3] |= (uint8_t)(1 << (glyphs[i] & 7));
    return f->object;
}

static uint32_t u16(const uint8_t *p) { return (uint32_t)(p[0] << 8 | p[1]); }
static uint32_t u32(const uint8_t *p) { return u16(p) << 16 | u16(p + 2); }
static void put32(uint8_t *p, uint32_t v) { p[0] = (uint8_t)(v >> 24), p[1] = (uint8_t)(v >> 16), p[2] = (uint8_t)(v >> 8), p[3] = (uint8_t)v; }

static bool glyph_at(const struct ttf *f, const uint8_t *loca, uint32_t loca_n, uint32_t glyf_n, uint32_t g, uint32_t *from, uint32_t *to) {
    uint32_t size = f->loca_long ? 4 : 2;
    if ((g + 2) * size > loca_n) return false;
    *from = f->loca_long ? u32(loca + 4 * g) : 2 * u16(loca + 2 * g);
    *to = f->loca_long ? u32(loca + 4 * g + 4) : 2 * u16(loca + 2 * g + 2);
    return *from < *to && *to <= glyf_n;
}
/* The glyphs a composite one is made of are used too. */
static void add_parts(const struct ttf *f, uint8_t *used, const uint8_t *loca, uint32_t loca_n, const uint8_t *glyf, uint32_t glyf_n, uint32_t g, int depth) {
    uint32_t from, to;
    if (depth > 8 || !glyph_at(f, loca, loca_n, glyf_n, g, &from, &to) || to - from < 10 || !(glyf[from] & 0x80)) return;
    for (uint32_t p = from + 10, flags = 0x20; flags & 0x20 && p + 4 <= to;) {
        flags = u16(glyf + p);
        uint32_t part = u16(glyf + p + 2);
        used[part >> 3] |= (uint8_t)(1 << (part & 7));
        add_parts(f, used, loca, loca_n, glyf, glyf_n, part, depth + 1);
        p += 4 + (flags & 1 ? 4 : 2) + (flags & 8 ? 2 : flags & 0x40 ? 4 : flags & 0x80 ? 8 : 0);
    }
}
/* A TrueType file of the tables outlines need. */
static uint8_t *truetype(const struct ttf *f, const uint8_t *shown, size_t *size) {
    static const uint32_t tags[] = {TAG('c', 'v', 't', ' '), TAG('f', 'p', 'g', 'm'), TAG('g', 'l', 'y', 'f'), TAG('h', 'e', 'a', 'd'), TAG('h', 'h', 'e', 'a'),
                                    TAG('h', 'm', 't', 'x'), TAG('l', 'o', 'c', 'a'), TAG('m', 'a', 'x', 'p'), TAG('p', 'r', 'e', 'p')};
    enum { TABLES = sizeof tags / sizeof *tags, GLYF = 2, LOCA = 6 };
    const uint8_t *from[TABLES];
    uint32_t length[TABLES] = {0};
    int count = 0;
    size_t total = 12;
    for (int i = 0; i < TABLES; i++) if ((from[i] = ttf_table(f, tags[i], &length[i])) != NULL) count++, total += 16 + ((length[i] + 3u) & ~3u);
    if (!from[GLYF] || !from[LOCA]) return NULL;
    uint8_t used[8192], *out = calloc(1, total);
    if (!out) return NULL;
    memcpy(used, shown, sizeof used);
    used[0] |= 1;
    for (int g = 0; g < f->num_glyphs; g++) if (HAS(used, g)) add_parts(f, used, from[LOCA], length[LOCA], from[GLYF], length[GLYF], (uint32_t)g, 0);
    int power = 1, log = 0;
    while (power * 2 <= count) power *= 2, log++;
    put32(out, 0x00010000);
    put32(out + 4, (uint32_t)count << 16 | (uint32_t)power * 16);
    put32(out + 8, (uint32_t)log << 16 | (uint32_t)(count - power) * 16);
    uint8_t *entry = out + 12, *at = out + 12 + 16 * count;
    for (int i = 0; i < TABLES; i++) {
        if (!from[i]) continue;
        if (i != GLYF) memcpy(at, from[i], length[i]);
        else for (int g = 0; g < f->num_glyphs; g++) {
            uint32_t a, b;
            if (HAS(used, g) && glyph_at(f, from[LOCA], length[LOCA], length[GLYF], (uint32_t)g, &a, &b)) memcpy(at + a, from[i] + a, b - a);
        }
        uint32_t sum = 0, padded = (length[i] + 3u) & ~3u;
        for (uint32_t k = 0; k < padded; k += 4) sum += u32(at + k);
        put32(entry, tags[i]), put32(entry + 4, sum), put32(entry + 8, (uint32_t)(at - out)), put32(entry + 12, length[i]);
        entry += 16, at += padded;
    }
    *size = total;
    return out;
}

static void write_unicode(struct pdf_output *o, int object, const struct pdf_used_font *f) {
    uint32_t *characters = calloc(65536, sizeof *characters);
    struct pdf_text t = {0};
    for (uint32_t c = 0x20; characters && c < 0x30000; c++) {
        if (c >= 0xd800 && c < 0xf900) continue;                 /* surrogates and private characters */
        uint16_t g = ttf_glyph(f->face, c);
        if (g && HAS(f->used, g) && !characters[g]) characters[g] = c;
    }
    pdf_print(&t, "/CIDInit /ProcSet findresource begin\n12 dict begin\nbegincmap\n/CIDSystemInfo <</Registry (Adobe) /Ordering (UCS) /Supplement 0>> def\n"
                  "/CMapName /Adobe-Identity-UCS def\n/CMapType 2 def\n1 begincodespacerange\n<0000> <FFFF>\nendcodespacerange\n");
    for (int g = 0; characters && g < 65536; g++) {
        uint32_t c = characters[g];
        if (!c) continue;
        pdf_print(&t, "1 beginbfchar\n<%04X> <", pdf_out_glyph_code(f->face, (uint16_t)g));
        if (c < 0x10000) pdf_print(&t, "%04X", c);
        else pdf_print(&t, "%04X%04X", 0xd800 + ((c - 0x10000) >> 10), 0xdc00 + ((c - 0x10000) & 0x3ff));
        pdf_print(&t, ">\nendbfchar\n");
    }
    pdf_print(&t, "endcmap\nCMapName currentdict /CMap defineresource pop\nend\nend\n");
    pdf_out_stream(o, object, "", t.bytes, t.n);
    free(t.bytes), free(characters);
}

static void write_font(struct pdf_output *o, const struct pdf_used_font *f) {
    const struct ttf *face = f->face;
    int program = pdf_out_object(o), descriptor = pdf_out_object(o), glyphs = pdf_out_object(o), unicode = pdf_out_object(o);
    size_t n = 0;
    uint8_t *bytes;
    if (face->cff) {
        uint32_t length = 0;
        const uint8_t *table = ttf_table(face, TAG('C', 'F', 'F', ' '), &length);
        bytes = malloc(length + 1);
        if (bytes) memcpy(bytes, table, n = length), cff_blank(face->cff, f->used, bytes);
    } else bytes = truetype(face, f->used, &n);
    struct pdf_text d = {0};
    char name[128];
    size_t k = 0;
    int tag = f->object;
    for (int i = 0; i < 6; i++, tag /= 26) name[k++] = (char)('A' + tag % 26);
    name[k++] = '+';
    for (const char *p = face->postscript[0] ? face->postscript : "Font"; *p && k + 1 < sizeof name; p++)
        if (*p > ' ' && *p < 127 && *p != '#' && !pdf_is_delimiter(*p)) name[k++] = *p;
    name[k] = 0;
    if (face->cff) pdf_out_stream(o, program, "/Subtype /CIDFontType0C", bytes ? bytes : (uint8_t *)"", n);
    else {
        pdf_print(&d, "/Length1 %zu", n);
        pdf_out_stream(o, program, d.bytes, bytes ? bytes : (uint8_t *)"", n);
    }
    free(bytes);
    d.n = 0;
    double em = 1000.0 / face->units_per_em;
#define EM(v) (int)lround((v) * em)
    pdf_print(&d, "<</Type /FontDescriptor /FontName /%s /Flags %d /ItalicAngle %d /Ascent %d /Descent %d /CapHeight %d /StemV 80 /FontBBox [%d %d %d %d] /%s %d 0 R>>",
              name, 4 | (face->monospace ? 1 : 0) | (face->italic ? 64 : 0), face->italic ? -12 : 0, EM(face->ascent), EM(face->descent), EM(face->cap_height),
              EM(face->x_min), EM(face->y_min), EM(face->x_max), EM(face->y_max), face->cff ? "FontFile3" : "FontFile2", program);
    pdf_out_write(o, descriptor, &d);
    d.n = 0;
    pdf_print(&d, "<</Type /Font /Subtype /CIDFontType%d /BaseFont /%s /CIDSystemInfo <</Registry (Adobe) /Ordering (Identity) /Supplement 0>> /FontDescriptor %d 0 R%s /W [",
              face->cff ? 0 : 2, name, descriptor, face->cff ? "" : " /CIDToGIDMap /Identity");
    for (int g = 0; g < 65536; g++) if (HAS(f->used, g)) pdf_print(&d, "%d [%d] ", pdf_out_glyph_code(face, (uint16_t)g), EM(ttf_advance(face, (uint16_t)g)));
    pdf_print(&d, "]>>");
    pdf_out_write(o, glyphs, &d);
    d.n = 0;
    pdf_print(&d, "<</Type /Font /Subtype /Type0 /BaseFont /%s /Encoding /Identity-H /DescendantFonts [%d 0 R] /ToUnicode %d 0 R>>", name, glyphs, unicode);
    pdf_out_write(o, f->object, &d);
    free(d.bytes);
    write_unicode(o, unicode, f);
}
void pdf_out_write_fonts(struct pdf_output *o) {
    while (o->fonts) {
        struct pdf_used_font *f = o->fonts;
        write_font(o, f);
        o->fonts = f->next;
        free(f);
    }
}
