/* CGFont: a face without a size, over the same TrueType reader as CTFont. */
#include <stdlib.h>
#include <string.h>

#include "ct.h"

struct cg_font {
    struct cf_object base;
    struct ttf *face; /* faces stay for the life of the program */
};
static Boolean font_equal(const void *a, const void *b) {
    return ((const struct cg_font *)a)->face == ((const struct cg_font *)b)->face;
}
static uint64_t font_hash(const void *o) { return (uintptr_t)((const struct cg_font *)o)->face >> 4; }
static const struct cf_ops ops = {.equal = font_equal, .hash = font_hash};
CF_TYPE_ID(CGFont, CF_CG_FONT);

static struct cg_font *font_new(struct ttf *face) {
    struct cg_font *f = face ? cf_alloc(NULL, sizeof *f, CF_CG_FONT, &ops) : NULL;
    if (f) f->face = face;
    return f;
}
static struct cg_font *d_CGFontCreateWithDataProvider(const struct cg_provider *p) {
    return p ? font_new(ttf_open_data(p->bytes, p->length, 0)) : NULL;
}
DX_FN(CGFontCreateWithDataProvider);
static struct cg_font *d_CGFontCreateWithFontName(Ref name) {
    char text[256];
    if (!name || !CALL(Boolean, CFStringGetCString, (Ref, char *, CFIndex, uint32_t))(name, text, sizeof text, UTF8))
        return NULL;
    return font_new(ct_face_for_name(text));
}
DX_FN(CGFontCreateWithFontName);
static struct cg_font *d_CGFontRetain(struct cg_font *f) { return f ? (void *)cg_retain(f) : NULL; }
DX_FN(CGFontRetain);
static void d_CGFontRelease(struct cg_font *f) { if (f) cg_release(f); }
DX_FN(CGFontRelease);

static struct cg_font *d_CTFontCopyGraphicsFont(const struct ct_font *f, Ref *attributes) {
    if (attributes) *attributes = NULL;
    return f ? font_new(f->face) : NULL;
}
DX_FN(CTFontCopyGraphicsFont);
static struct ct_font *d_CTFontCreateWithGraphicsFont(const struct cg_font *f, CGFloat size,
                                                      const CGAffineTransform *matrix, Ref attributes) {
    return f ? ct_font_new(f->face, size > 0 ? size : 12, matrix, NULL) : NULL;
}
DX_FN(CTFontCreateWithGraphicsFont);

static Ref d_CGFontCopyTableForTag(const struct cg_font *f, uint32_t tag) {
    uint32_t length = 0;
    const uint8_t *t = f ? ttf_table(f->face, tag, &length) : NULL;
    return t ? CALL(Ref, CFDataCreate, (Ref, const uint8_t *, CFIndex))(NULL, t, length) : NULL;
}
DX_FN(CGFontCopyTableForTag);
static Ref d_CGFontCopyTableTags(const struct cg_font *f) { return f ? ct_table_tags(f->face) : NULL; }
DX_FN(CGFontCopyTableTags);
static Ref d_CGFontCopyPostScriptName(const struct cg_font *f) {
    return f ? ct_cfstring(f->face->postscript[0] ? f->face->postscript : f->face->full) : NULL;
}
DX_FN(CGFontCopyPostScriptName);
static Ref d_CGFontCopyFullName(const struct cg_font *f) {
    return f ? ct_cfstring(f->face->full[0] ? f->face->full : f->face->family) : NULL;
}
DX_FN(CGFontCopyFullName);

static size_t d_CGFontGetNumberOfGlyphs(const struct cg_font *f) { return f ? (size_t)f->face->num_glyphs : 0; }
DX_FN(CGFontGetNumberOfGlyphs);
#define METRIC(name, field) \
    static int d_CGFontGet##name(const struct cg_font *f) { return f ? f->face->field : 0; } \
    DX_FN(CGFontGet##name)
METRIC(UnitsPerEm, units_per_em);
METRIC(Ascent, ascent);
METRIC(Descent, descent);
METRIC(Leading, line_gap);
METRIC(CapHeight, cap_height);
METRIC(XHeight, x_height);
static CGRect d_CGFontGetFontBBox(const struct cg_font *f) {
    if (!f) return (CGRect){0};
    const struct ttf *t = f->face;
    return (CGRect){{t->x_min, t->y_min}, {t->x_max - t->x_min, t->y_max - t->y_min}};
}
DX_FN(CGFontGetFontBBox);
static bool d_CGFontGetGlyphAdvances(const struct cg_font *f, const uint16_t *glyphs, size_t n, int *advances) {
    if (!f) return false;
    for (size_t i = 0; i < n; i++) advances[i] = ttf_advance(f->face, glyphs[i]);
    return true;
}
DX_FN(CGFontGetGlyphAdvances);
static bool d_CGFontGetGlyphBBoxes(const struct cg_font *f, const uint16_t *glyphs, size_t n, CGRect *boxes) {
    if (!f) return false;
    for (size_t i = 0; i < n; i++) {
        int b[4] = {0};
        ttf_glyph_box(f->face, glyphs[i], b);
        boxes[i] = (CGRect){{b[0], b[1]}, {b[2] - b[0], b[3] - b[1]}};
    }
    return true;
}
DX_FN(CGFontGetGlyphBBoxes);

/* A glyph's name in a version 2 `post` table: its index there, below 258
 * one of the Macintosh set's (not listed here), or a string that follows. */
static int post_index(const struct ttf *f, uint32_t *length, const uint8_t **table, unsigned *count) {
    const uint8_t *t = ttf_table(f, 'p' << 24 | 'o' << 16 | 's' << 8 | 't', length);
    if (!t || *length < 34 || t[0] != 0 || t[1] != 2) return -1;
    *count = (unsigned)(t[32] << 8 | t[33]);
    *table = t;
    return 34 + 2 * *count <= *length ? 0 : -1;
}
static uint16_t d_CGFontGetGlyphWithGlyphName(const struct cg_font *f, Ref name) {
    char want[256];
    const uint8_t *t;
    uint32_t length;
    unsigned count;
    if (!f || !name || post_index(f->face, &length, &t, &count) ||
        !CALL(Boolean, CFStringGetCString, (Ref, char *, CFIndex, uint32_t))(name, want, sizeof want, UTF8)) return 0;
    size_t n = strlen(want);
    unsigned string = 258;
    for (uint32_t at = 34 + 2 * count; at < length && at + 1 + t[at] <= length; at += 1u + t[at], string++) {
        if (t[at] != n || memcmp(t + at + 1, want, n)) continue;
        for (unsigned g = 0; g < count; g++)
            if ((unsigned)(t[34 + 2 * g] << 8 | t[35 + 2 * g]) == string) return (uint16_t)g;
    }
    return 0;
}
DX_FN(CGFontGetGlyphWithGlyphName);
static bool d_CGFontRenderingGetFontSmoothingDisabled(void) { return true; } /* no subpixel smoothing, as on macOS */
DX_FN(CGFontRenderingGetFontSmoothingDisabled);
