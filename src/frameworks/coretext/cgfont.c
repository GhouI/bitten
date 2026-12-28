/* CGFont calls past the basic ones font.c has: tables, names, boxes. A CGFont
 * is a CTFont of one point per font unit. */
#include <stdlib.h>
#include <string.h>

#include "ct.h"

static struct ct_font *d_CGFontCreateWithDataProvider(const struct cg_provider *p) {
    struct ttf *face = p ? ttf_open_data(p->bytes, p->length, 0) : NULL;
    return face ? ct_font_new(face, face->units_per_em, NULL, NULL) : NULL;
}
DX_FN(CGFontCreateWithDataProvider);

static Ref d_CGFontCopyTableForTag(const struct ct_font *f, uint32_t tag) {
    uint32_t length = 0;
    const uint8_t *t = f ? ttf_table(f->face, tag, &length) : NULL;
    return t ? CALL(Ref, CFDataCreate, (Ref, const uint8_t *, CFIndex))(NULL, t, length) : NULL;
}
DX_FN(CGFontCopyTableForTag);
static Ref d_CGFontCopyTableTags(const struct ct_font *f) { return f ? ct_table_tags(f->face) : NULL; }
DX_FN(CGFontCopyTableTags);
static Ref d_CGFontCopyFullName(const struct ct_font *f) {
    return f ? ct_cfstring(f->face->full[0] ? f->face->full : f->face->family) : NULL;
}
DX_FN(CGFontCopyFullName);

#define METRIC(name, field) \
    static int d_CGFontGet##name(const struct ct_font *f) { return f ? f->face->field : 0; } \
    DX_FN(CGFontGet##name)
METRIC(Leading, line_gap);
METRIC(CapHeight, cap_height);
METRIC(XHeight, x_height);
static CGRect d_CGFontGetFontBBox(const struct ct_font *f) {
    if (!f) return (CGRect){0};
    const struct ttf *t = f->face;
    return (CGRect){{t->x_min, t->y_min}, {t->x_max - t->x_min, t->y_max - t->y_min}};
}
DX_FN(CGFontGetFontBBox);
static bool d_CGFontGetGlyphBBoxes(const struct ct_font *f, const uint16_t *glyphs, size_t n, CGRect *boxes) {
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
static uint16_t d_CGFontGetGlyphWithGlyphName(const struct ct_font *f, Ref name) {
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
