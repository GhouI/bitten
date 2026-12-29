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

/* The Macintosh glyph set, whose names a `post` table does not repeat. */
static const char *const mac_names[258] = {
    ".notdef", ".null", "nonmarkingreturn", "space", "exclam", "quotedbl", "numbersign", "dollar", "percent",
    "ampersand", "quotesingle", "parenleft", "parenright", "asterisk", "plus", "comma", "hyphen", "period", "slash",
    "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "colon", "semicolon", "less",
    "equal", "greater", "question", "at", "A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K", "L", "M", "N", "O",
    "P", "Q", "R", "S", "T", "U", "V", "W", "X", "Y", "Z", "bracketleft", "backslash", "bracketright", "asciicircum",
    "underscore", "grave", "a", "b", "c", "d", "e", "f", "g", "h", "i", "j", "k", "l", "m", "n", "o", "p", "q", "r",
    "s", "t", "u", "v", "w", "x", "y", "z", "braceleft", "bar", "braceright", "asciitilde", "Adieresis", "Aring",
    "Ccedilla", "Eacute", "Ntilde", "Odieresis", "Udieresis", "aacute", "agrave", "acircumflex", "adieresis",
    "atilde", "aring", "ccedilla", "eacute", "egrave", "ecircumflex", "edieresis", "iacute", "igrave", "icircumflex",
    "idieresis", "ntilde", "oacute", "ograve", "ocircumflex", "odieresis", "otilde", "uacute", "ugrave",
    "ucircumflex", "udieresis", "dagger", "degree", "cent", "sterling", "section", "bullet", "paragraph",
    "germandbls", "registered", "copyright", "trademark", "acute", "dieresis", "notequal", "AE", "Oslash", "infinity",
    "plusminus", "lessequal", "greaterequal", "yen", "mu", "partialdiff", "summation", "product", "pi", "integral",
    "ordfeminine", "ordmasculine", "Omega", "ae", "oslash", "questiondown", "exclamdown", "logicalnot", "radical",
    "florin", "approxequal", "Delta", "guillemotleft", "guillemotright", "ellipsis", "nonbreakingspace", "Agrave",
    "Atilde", "Otilde", "OE", "oe", "endash", "emdash", "quotedblleft", "quotedblright", "quoteleft", "quoteright",
    "divide", "lozenge", "ydieresis", "Ydieresis", "fraction", "currency", "guilsinglleft", "guilsinglright", "fi",
    "fl", "daggerdbl", "periodcentered", "quotesinglbase", "quotedblbase", "perthousand", "Acircumflex",
    "Ecircumflex", "Aacute", "Edieresis", "Egrave", "Iacute", "Icircumflex", "Idieresis", "Igrave", "Oacute",
    "Ocircumflex", "apple", "Ograve", "Uacute", "Ucircumflex", "Ugrave", "dotlessi", "circumflex", "tilde", "macron",
    "breve", "dotaccent", "ring", "cedilla", "hungarumlaut", "ogonek", "caron", "Lslash", "lslash", "Scaron",
    "scaron", "Zcaron", "zcaron", "brokenbar", "Eth", "eth", "Yacute", "yacute", "Thorn", "thorn", "minus",
    "multiply", "onesuperior", "twosuperior", "threesuperior", "onehalf", "onequarter", "threequarters", "franc",
    "Gbreve", "gbreve", "Idotaccent", "Scedilla", "scedilla", "Cacute", "cacute", "Ccaron", "ccaron", "dcroat",
};
/* A glyph's name: in a version 2 `post` table, its index into the names
 * above followed by the table's own; in version 1 the names above alone. */
static bool glyph_name(const struct ttf *f, unsigned glyph, char out[256]) {
    uint32_t length = 0;
    const uint8_t *t = ttf_table(f, 'p' << 24 | 'o' << 16 | 's' << 8 | 't', &length);
    if (!t || length < 32 || glyph >= (unsigned)f->num_glyphs) return false;
    unsigned index = glyph;
    uint32_t at = 0;
    if (t[1] == 2 && length >= 34) {
        unsigned count = (unsigned)(t[32] << 8 | t[33]);
        at = 34 + 2 * count;
        if (glyph >= count || at > length) return false;
        index = (unsigned)(t[34 + 2 * glyph] << 8 | t[35 + 2 * glyph]);
    } else if (t[1] != 1) {
        return false;
    }
    if (index < 258) return strcpy(out, mac_names[index]);
    for (index -= 258; at && at < length && at + 1 + t[at] <= length; at += 1u + t[at], index--) {
        if (index) continue;
        memcpy(out, t + at + 1, t[at]);
        out[t[at]] = 0;
        return true;
    }
    return false;
}
uint16_t ct_glyph_with_name(const struct ttf *f, const char *want) {
    if (f->cff && !cff_is_cid(f->cff)) return cff_glyph_for_name(f->cff, want);
    uint32_t length = 0;
    const uint8_t *t = ttf_table(f, 'p' << 24 | 'o' << 16 | 's' << 8 | 't', &length);
    if (!t || length < 32) return 0;
    unsigned mac = 0;
    while (mac < 258 && strcmp(mac_names[mac], want)) mac++;
    if (t[1] == 1) return mac < 258 && mac < (unsigned)f->num_glyphs ? (uint16_t)mac : 0;
    if (t[1] != 2 || length < 34) return 0;
    unsigned count = (unsigned)(t[32] << 8 | t[33]), index = 258;
    if (34 + 2 * count > length) return 0;
    size_t n = strlen(want);
    if (mac < 258) index = mac;
    else {
        uint32_t at = 34 + 2 * count;
        while (at < length && at + 1 + t[at] <= length && (t[at] != n || memcmp(t + at + 1, want, n))) at += 1u + t[at], index++;
        if (at >= length || at + 1 + t[at] > length) return 0;
    }
    for (unsigned g = 0; g < count; g++)
        if ((unsigned)(t[34 + 2 * g] << 8 | t[35 + 2 * g]) == index) return (uint16_t)g;
    return 0;
}
static uint16_t d_CGFontGetGlyphWithGlyphName(const struct ct_font *f, Ref name) {
    char want[256];
    if (!f || !name || !CALL(Boolean, CFStringGetCString, (Ref, char *, CFIndex, uint32_t))(name, want, sizeof want, UTF8)) return 0;
    return ct_glyph_with_name(f->face, want);
}
DX_FN(CGFontGetGlyphWithGlyphName);
DX_EXPORT("_CTFontGetGlyphWithName", d_CGFontGetGlyphWithGlyphName);
static Ref d_CGFontCopyGlyphNameForGlyph(const struct ct_font *f, uint16_t glyph) {
    char name[256];
    return f && glyph_name(f->face, glyph, name) ? ct_cfstring(name) : NULL;
}
DX_FN(CGFontCopyGlyphNameForGlyph);
DX_EXPORT("_CTFontCopyNameForGlyph", d_CGFontCopyGlyphNameForGlyph);
static bool d_CGFontRenderingGetFontSmoothingDisabled(void) { return true; } /* no subpixel smoothing, as on macOS */
DX_FN(CGFontRenderingGetFontSmoothingDisabled);

/* From a glyph's horizontal origin to its vertical one: its top centre. No
 * font here has metrics of its own for that. */
static void d_CTFontGetVerticalTranslationsForGlyphs(const struct ct_font *f, const uint16_t *glyphs, CGSize *out, CFIndex n) {
    for (CFIndex i = 0; f && i < n; i++)
        out[i] = (CGSize){-ttf_advance(f->face, glyphs[i]) * ct_scale(f) / 2, -ct_ascent(f)};
}
DX_FN(CTFontGetVerticalTranslationsForGlyphs);
static uint32_t d_CTGetCoreTextVersion(void) { return 0x000d0000; } /* macOS 11's */
DX_FN(CTGetCoreTextVersion);
