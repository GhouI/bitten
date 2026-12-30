/* CoreText: CTFont, CTFontDescriptor, CTFontCollection, CTFontManager and
 * the attribute keys. A CTFont is a TrueType face (ttf.c) at a size; its
 * name is the one it was asked for, so programs that ask for the system
 * font get its name back. */
#include <pthread.h>
#include <string.h>

#include "font.h"

/* ---- the font object --------------------------------------------------------------- */

static void font_destroy(void *o) { cg_release(((struct ct_font *)o)->requested_name); }

static Boolean font_equal(const void *a, const void *b) {
    const struct ct_font *x = a, *y = b;
    return x->face == y->face && x->size == y->size;
}
static CFHashCode font_hash(const void *o) {
    const struct ct_font *f = o;
    return (CFHashCode)(uintptr_t)f->face ^ (CFHashCode)(f->size * 64);
}
static const struct cf_ops font_ops = {font_destroy, font_equal, font_hash, NULL};

struct ct_font *ct_font_new(struct ttf *face, CGFloat size, const CGAffineTransform *matrix, Ref name) {
    if (!face) return NULL;
    struct ct_font *f = cf_alloc(NULL, sizeof *f, CF_CT_FONT, &font_ops);
    if (!f) return NULL;
    f->face = face;
    f->size = size > 0 ? size : 12;
    f->matrix = matrix ? *matrix : CG_IDENTITY;
    f->requested_name = name ? cg_retain(name) : ct_cfstring(face->postscript[0] ? face->postscript : face->full);
    return f;
}

static struct ct_font *default_font_val;
static pthread_once_t default_font_once = PTHREAD_ONCE_INIT;
static void init_default_font(void) {
    struct ttf *face = ct_face_for_name("Helvetica");
    if (!face) return;
    default_font_val = ct_font_new(face, 12, NULL, ct_konst("Helvetica"));
    if (default_font_val) atomic_store(&default_font_val->base.refs, LONG_MAX);
}
struct ct_font *ct_default_font(void) {
    pthread_once(&default_font_once, init_default_font);
    return default_font_val;
}

CGFloat ct_scale(const struct ct_font *f) { return f->size / f->face->units_per_em; }
CGFloat ct_ascent(const struct ct_font *f) { return f->face->ascent * ct_scale(f); }
CGFloat ct_descent(const struct ct_font *f) { return -f->face->descent * ct_scale(f); }
CGFloat ct_leading(const struct ct_font *f) { return f->face->line_gap * ct_scale(f); }

int ct_debug = -1;

static struct ct_font *d_CTFontCreateWithName(Ref name, CGFloat size, const CGAffineTransform *matrix) {
    char n[256];
    ct_cstring(name, n, sizeof n);
    CT_TRACE("CTFontCreateWithName %s -> %s\n", n, ct_face_for_name(n) ? ct_face_for_name(n)->postscript : "(none)");
    return ct_font_new(ct_face_for_name(n), size, matrix, name);
}
DX_FN(CTFontCreateWithName);

/* The UI fonts are the system font in a few sizes and two weights, but for
 * the user's fixed-pitch one. */
static struct ct_font *d_CTFontCreateUIFontForLanguage(uint32_t type, CGFloat size, Ref language) {
    enum {
        FIXED_PITCH = 1, EMPHASIZED = 3, SMALL = 4, SMALL_EMPHASIZED = 5, MINI = 6, MINI_EMPHASIZED = 7,
        UTILITY_TITLE = 17, ALERT_HEADER = 18, DETAIL = 19, DETAIL_EMPHASIZED = 20, SMALL_TOOLBAR = 22, TOOL_TIP = 25,
    };
    bool fixed = type == FIXED_PITCH;
    bool bold = type == EMPHASIZED || type == SMALL_EMPHASIZED || type == MINI_EMPHASIZED || type == ALERT_HEADER ||
                type == DETAIL_EMPHASIZED;
    bool mini = type == MINI || type == MINI_EMPHASIZED;
    bool small = type == SMALL || type == SMALL_EMPHASIZED || type == UTILITY_TITLE || type == DETAIL ||
                 type == DETAIL_EMPHASIZED || type == SMALL_TOOLBAR || type == TOOL_TIP;
    struct ttf *face = ct_face_for_name(fixed ? "Menlo" : ".AppleSystemUIFont");
    if (bold && face) face = ct_face_variant(face, 700, false);
    return ct_font_new(face, size > 0 ? size : mini ? 9 : small ? 11 : 13, NULL,
                       bold ? NULL : ct_konst(fixed ? "Menlo-Regular" : ".AppleSystemUIFont"));
}
DX_FN(CTFontCreateUIFontForLanguage);

/* The face at the place on its axes that a descriptor gives. */
static struct ttf *described(struct ttf *face, const struct ct_desc *d) {
    return d ? ct_face_varied(face, d_CFDictionaryGetValue(d->attributes, d_kCTFontVariationAttribute), false) : face;
}
static struct ct_font *d_CTFontCreateCopyWithAttributes(const struct ct_font *f, CGFloat size,
                                                        const CGAffineTransform *matrix, Ref descriptor) {
    if (!f) return NULL;
    return ct_font_new(described(f->face, descriptor), size > 0 ? size : f->size, matrix ? matrix : &f->matrix, f->requested_name);
}
DX_FN(CTFontCreateCopyWithAttributes);

static struct ct_font *d_CTFontCreateCopyWithSymbolicTraits(const struct ct_font *f, CGFloat size,
                                                            const CGAffineTransform *matrix, uint32_t value,
                                                            uint32_t mask) {
    if (!f) return NULL;
    int weight = f->face->weight;
    bool italic = f->face->italic;
    if (mask & TRAIT_BOLD) weight = (value & TRAIT_BOLD) ? 700 : 400;
    if (mask & TRAIT_ITALIC) italic = (value & TRAIT_ITALIC) != 0;
    struct ttf *face = ct_face_variant(f->face, weight, italic);
    return ct_font_new(face, size > 0 ? size : f->size, matrix ? matrix : &f->matrix, NULL);
}
DX_FN(CTFontCreateCopyWithSymbolicTraits);

static uint32_t d_CTFontGetSymbolicTraits(const struct ct_font *f) {
    if (!f) return 0;
    return (f->face->italic ? TRAIT_ITALIC : 0) | (f->face->weight >= 600 ? TRAIT_BOLD : 0) |
           (f->face->monospace ? TRAIT_MONO : 0);
}
DX_FN(CTFontGetSymbolicTraits);
/* The Macintosh encoding that suits the font's characters: Roman (0) unless
 * it is of symbols (33) alone. */
static uint32_t d_CTFontGetStringEncoding(const struct ct_font *f) { return f && !ttf_glyph(f->face, 'a') && ttf_glyph(f->face, 0xf061) ? 33 : 0; }
DX_FN(CTFontGetStringEncoding);

/* A font for the characters in range: the font itself, or a fallback that
 * covers the first character it lacks. */
static struct ct_font *d_CTFontCreateForString(const struct ct_font *f, Ref string, CFRange range) {
    if (!f) return NULL;
    CFIndex len = string ? CALL(CFIndex, CFStringGetLength, (Ref))(string) : 0;
    for (CFIndex i = range.location; i < range.location + range.length && i < len; i++) {
        uint16_t c;
        CALL(void, CFStringGetCharacters, (Ref, CFRange, uint16_t *))(string, (CFRange){i, 1}, &c);
        uint32_t cp = c;
        if (c >= 0xd800 && c < 0xdc00 && i + 1 < len) {
            uint16_t lo;
            CALL(void, CFStringGetCharacters, (Ref, CFRange, uint16_t *))(string, (CFRange){i + 1, 1}, &lo);
            if (lo >= 0xdc00 && lo < 0xe000) {
                cp = 0x10000 + ((uint32_t)(c - 0xd800) << 10) + (lo - 0xdc00);
                i++;
            }
        }
        struct ttf *face = ct_face_covering(f->face, cp);
        if (face != f->face) return ct_font_new(face, f->size, &f->matrix, NULL);
    }
    return cg_retain(f);
}
DX_FN(CTFontCreateForString);

static CGFloat d_CTFontGetSize(const struct ct_font *f) { return f ? f->size : 0; }
DX_FN(CTFontGetSize);
static CGAffineTransform d_CTFontGetMatrix(const struct ct_font *f) { return f ? f->matrix : CG_IDENTITY; }
DX_FN(CTFontGetMatrix);
static CGFloat d_CTFontGetAscent(const struct ct_font *f) { return f ? ct_ascent(f) : 0; }
DX_FN(CTFontGetAscent);
static CGFloat d_CTFontGetDescent(const struct ct_font *f) { return f ? ct_descent(f) : 0; }
DX_FN(CTFontGetDescent);
static CGFloat d_CTFontGetLeading(const struct ct_font *f) { return f ? ct_leading(f) : 0; }
DX_FN(CTFontGetLeading);
static unsigned d_CTFontGetUnitsPerEm(const struct ct_font *f) { return f ? (unsigned)f->face->units_per_em : 0; }
DX_FN(CTFontGetUnitsPerEm);
/* A CGFont here is a CTFont of one point per font unit. */
static struct ct_font *d_CTFontCopyGraphicsFont(const struct ct_font *f, Ref *attributes) {
    if (attributes) *attributes = NULL;
    return f ? ct_font_new(f->face, f->face->units_per_em, NULL, NULL) : NULL;
}
DX_FN(CTFontCopyGraphicsFont);
static struct ct_font *d_CTFontCreateWithGraphicsFont(const struct ct_font *g, CGFloat size, const CGAffineTransform *m, Ref attributes) {
    return g ? ct_font_new(described(g->face, attributes), size > 0 ? size : 12, m, NULL) : NULL;
}
DX_FN(CTFontCreateWithGraphicsFont);
static struct ct_font *d_CGFontCreateWithFontName(Ref name) {
    char text[256];
    if (!name || !CALL(Boolean, CFStringGetCString, (Ref, char *, CFIndex, uint32_t))(name, text, sizeof text, UTF8)) return NULL;
    struct ttf *face = ct_face_for_name(text);
    return face ? ct_font_new(face, face->units_per_em, NULL, NULL) : NULL;
}
DX_FN(CGFontCreateWithFontName);
static struct ct_font *d_CGFontRetain(struct ct_font *f) { return cg_retain(f); }
DX_FN(CGFontRetain);
static void d_CGFontRelease(struct ct_font *f) { cg_release(f); }
DX_FN(CGFontRelease);
static int d_CGFontGetUnitsPerEm(const struct ct_font *f) { return f ? f->face->units_per_em : 0; }
DX_FN(CGFontGetUnitsPerEm);
static int d_CGFontGetAscent(const struct ct_font *f) { return f ? f->face->ascent : 0; }
DX_FN(CGFontGetAscent);
static int d_CGFontGetDescent(const struct ct_font *f) { return f ? f->face->descent : 0; }
DX_FN(CGFontGetDescent);
static size_t d_CGFontGetNumberOfGlyphs(const struct ct_font *f) { return f ? (size_t)f->face->num_glyphs : 0; }
DX_FN(CGFontGetNumberOfGlyphs);
static bool d_CGFontGetGlyphAdvances(const struct ct_font *f, const uint16_t *glyphs, size_t n, int *out) {
    if (!f) return false;
    for (size_t i = 0; i < n; i++) out[i] = ttf_advance(f->face, glyphs[i]);
    return true;
}
DX_FN(CGFontGetGlyphAdvances);
static Ref d_CGFontCopyPostScriptName(const struct ct_font *f) { return f ? ct_cfstring(f->face->postscript) : NULL; }
DX_FN(CGFontCopyPostScriptName);

static CFIndex d_CTFontGetGlyphCount(const struct ct_font *f) { return f ? f->face->num_glyphs : 0; }
DX_FN(CTFontGetGlyphCount);
static CGFloat d_CTFontGetCapHeight(const struct ct_font *f) { return f ? f->face->cap_height * ct_scale(f) : 0; }
DX_FN(CTFontGetCapHeight);
static CGFloat d_CTFontGetXHeight(const struct ct_font *f) { return f ? f->face->x_height * ct_scale(f) : 0; }
DX_FN(CTFontGetXHeight);
static CGFloat d_CTFontGetUnderlinePosition(const struct ct_font *f) { return f ? f->face->underline_pos * ct_scale(f) : 0; }
DX_FN(CTFontGetUnderlinePosition);
static CGFloat d_CTFontGetUnderlineThickness(const struct ct_font *f) { return f ? f->face->underline_thickness * ct_scale(f) : 0; }
DX_FN(CTFontGetUnderlineThickness);
static CGFloat d_CTFontGetSlantAngle(const struct ct_font *f) { return f && f->face->italic ? -12 : 0; }
DX_FN(CTFontGetSlantAngle);
static CGRect d_CTFontGetBoundingBox(const struct ct_font *f) {
    if (!f) return (CGRect){{0, 0}, {0, 0}};
    CGFloat s = ct_scale(f);
    return (CGRect){{f->face->x_min * s, f->face->y_min * s},
                    {(f->face->x_max - f->face->x_min) * s, (f->face->y_max - f->face->y_min) * s}};
}
DX_FN(CTFontGetBoundingBox);

/* UTF-16 to glyphs; a surrogate pair maps to one glyph and a zero after it,
 * as CTFontGetGlyphsForCharacters does. */
static bool d_CTFontGetGlyphsForCharacters(const struct ct_font *f, const uint16_t *chars, uint16_t *glyphs, CFIndex n) {
    bool all = true;
    for (CFIndex i = 0; f && i < n; i++) {
        uint32_t c = chars[i];
        if (c >= 0xd800 && c < 0xdc00 && i + 1 < n && chars[i + 1] >= 0xdc00 && chars[i + 1] < 0xe000) {
            c = 0x10000 + ((c - 0xd800) << 10) + (chars[i + 1] - 0xdc00u);
            glyphs[i] = ttf_glyph(f->face, c);
            glyphs[i + 1] = 0;
            if (!glyphs[i]) all = false;
            i++;
            continue;
        }
        glyphs[i] = ttf_glyph(f->face, c);
        if (!glyphs[i]) all = false;
    }
    return f && all;
}
DX_FN(CTFontGetGlyphsForCharacters);

static double d_CTFontGetAdvancesForGlyphs(const struct ct_font *f, int orientation, const uint16_t *glyphs,
                                           CGSize *advances, CFIndex n) {
    double total = 0;
    for (CFIndex i = 0; f && i < n; i++) {
        CGFloat a = orientation == 2 ? f->size : ttf_advance(f->face, glyphs[i]) * ct_scale(f);  /* vertical: 1 em */
        if (advances) advances[i] = orientation == 2 ? (CGSize){0, a} : (CGSize){a, 0};
        total += a;
    }
    return total;
}
DX_FN(CTFontGetAdvancesForGlyphs);

static CGRect d_CTFontGetBoundingRectsForGlyphs(const struct ct_font *f, int orientation, const uint16_t *glyphs,
                                                CGRect *rects, CFIndex n) {
    CGFloat x0 = INFINITY, y0 = INFINITY, x1 = -INFINITY, y1 = -INFINITY;
    for (CFIndex i = 0; f && i < n; i++) {
        int b[4];
        CGRect r = {{0, 0}, {0, 0}};
        if (ttf_glyph_box(f->face, glyphs[i], b)) {
            CGFloat s = ct_scale(f);
            r = (CGRect){{b[0] * s, b[1] * s}, {(b[2] - b[0]) * s, (b[3] - b[1]) * s}};
            x0 = fmin(x0, r.origin.x); y0 = fmin(y0, r.origin.y);
            x1 = fmax(x1, r.origin.x + r.size.width); y1 = fmax(y1, r.origin.y + r.size.height);
        }
        if (rects) rects[i] = r;
    }
    if (x0 > x1) return (CGRect){{0, 0}, {0, 0}};
    return (CGRect){{x0, y0}, {x1 - x0, y1 - y0}};
}
DX_FN(CTFontGetBoundingRectsForGlyphs);

/* A glyph's outline in points (y up), through matrix when given. */
static struct cg_path *d_CTFontCreatePathForGlyph(const struct ct_font *f, uint16_t glyph, const CGAffineTransform *matrix) {
    if (!f) return NULL;
    CGFloat s = ct_scale(f);
    CGAffineTransform t = cg_concat((CGAffineTransform){s, 0, 0, s, 0, 0}, f->matrix);
    if (matrix) t = cg_concat(t, *matrix);
    struct cg_path *p = cg_path_new();
    if (p) ttf_outline(f->face, glyph, &t, p);
    return p;
}
DX_FN(CTFontCreatePathForGlyph);

/* Draw glyphs at positions (in text space) with the context's text matrix
 * and fill color. */
static void d_CTFontDrawGlyphs(const struct ct_font *f, const uint16_t *glyphs, const CGPoint *positions, size_t n,
                               void *ctx) {
    if (!f || !ctx || !glyphs || !n) return;
    CGAffineTransform tm = CALL(CGAffineTransform, CGContextGetTextMatrix, (void *))(ctx);
    if (ct_draw_glyphs_cached(f, glyphs, positions, n, ctx, tm, NULL)) return;
    if (cg_pdf_glyphs(ctx, f->face, cg_concat((CGAffineTransform){f->size, 0, 0, f->size, 0, 0}, f->matrix), glyphs, positions, n, tm)) return;
    struct cg_path *p = cg_path_new();
    if (!p) return;
    CGFloat s = ct_scale(f);
    for (size_t i = 0; i < n; i++) {
        CGPoint at = positions ? positions[i] : (CGPoint){0, 0};
        CGAffineTransform g = cg_concat(cg_concat((CGAffineTransform){s, 0, 0, s, 0, 0}, f->matrix),
                                        (CGAffineTransform){1, 0, 0, 1, at.x, at.y});
        g = cg_concat(g, tm);
        ttf_outline(f->face, glyphs[i], &g, p);
    }
    cg_context_fill_path(ctx, p);
    cg_release(p);
}
DX_FN(CTFontDrawGlyphs);

/* ---- names and attributes ------------------------------------------------------------- */

/* Apple's own fonts are served by stand-ins (fonts.c); a font asked for by
 * one of their names reports that font's names, as on a Mac. */
static const struct { const char *prefix, *family, *ps; } apple_fonts[] = {
    {".AppleSystemUIFontMonospaced", ".AppleSystemUIFontMonospaced", ".SFNSMono"},
    {".AppleSystemUIFont", ".AppleSystemUIFont", ".SFNS"},
    {".SFNSMono", ".AppleSystemUIFontMonospaced", ".SFNSMono"},
    {".SFNS", ".AppleSystemUIFont", ".SFNS"},
    {"SFMono", "SF Mono", "SFMono"}, {"SF Mono", "SF Mono", "SFMono"},
    {"SFPro", "SF Pro", "SFPro"}, {"SF Pro", "SF Pro", "SFPro"},
    {"Menlo", "Menlo", "Menlo"}, {"Monaco", "Monaco", "Monaco"},
    {"HelveticaNeue", "Helvetica Neue", "HelveticaNeue"}, {"Helvetica Neue", "Helvetica Neue", "HelveticaNeue"},
    {"Helvetica", "Helvetica", "Helvetica"}, {"Courier New", "Courier New", "CourierNewPSMT"},
    {"Courier", "Courier", "Courier"}, {"Times New Roman", "Times New Roman", "TimesNewRomanPSMT"},
    {"Times", "Times", "Times"}, {"Lucida Grande", "Lucida Grande", "LucidaGrande"},
    {"LucidaGrande", "Lucida Grande", "LucidaGrande"}, {"Geneva", "Geneva", "Geneva"},
    {"Andale Mono", "Andale Mono", "AndaleMono"},
};
int ct_apple_index(const char *name) {
    for (size_t i = 0; i < sizeof apple_fonts / sizeof *apple_fonts; i++)
        if (!strncasecmp(name, apple_fonts[i].prefix, strlen(apple_fonts[i].prefix))) return (int)i;
    return -1;
}
/* The names a font reports: its face's, or the Apple font's it stands in
 * for. Returns 1 when standing in. */
/* A style in Apple's words: Book, Roman and Normal are Regular, Oblique is
 * Italic ("Bold Oblique" -> "Bold Italic"). */
static void apple_style_words(const char *style, char *words, size_t n) {
    if (!style || !style[0] || !strcasecmp(style, "Book") || !strcasecmp(style, "Roman") || !strcasecmp(style, "Normal"))
        style = "Regular";
    size_t w = 0;
    for (const char *c = style; *c && w + 7 < n;) {
        if (!strncasecmp(c, "Oblique", 7)) { memcpy(words + w, "Italic", 6); w += 6; c += 7; }
        else words[w++] = *c++;
    }
    words[w] = 0;
}
static int reported_names(const struct ct_font *f, char *family, char *ps, char *full, size_t n);
/* The style a font reports: its face's, or in Apple's words when it stands
 * in for an Apple font (as its descriptors say). */
Ref ct_reported_style(const struct ct_font *f) {
    char fam[256], ps[256], full[256], words[64];
    if (!reported_names(f, fam, ps, full, sizeof fam)) return ct_cfstring(f->face->style);
    apple_style_words(f->face->style, words, sizeof words);
    return ct_cfstring(words);
}
static int reported_names(const struct ct_font *f, char *family, char *ps, char *full, size_t n) {
    char req[256] = "";
    if (f->requested_name) ct_cstring(f->requested_name, req, sizeof req);
    int a = req[0] ? ct_apple_index(req) : -1;
    if (a < 0 || !strcasecmp(f->face->family, apple_fonts[a].family)) {
        snprintf(family, n, "%s", f->face->family);
        snprintf(ps, n, "%s", f->face->postscript[0] ? f->face->postscript : f->face->full);
        snprintf(full, n, "%s", f->face->full);
        return 0;
    }
    /* Apple's style words; the PostScript name drops the spaces (Menlo-BoldItalic) */
    char words[64], st[64];
    apple_style_words(f->face->style, words, sizeof words);
    size_t k = 0;
    for (const char *c = words; *c && k + 1 < sizeof st; c++)
        if (*c != ' ') st[k++] = *c;
    st[k] = 0;
    snprintf(family, n, "%s", apple_fonts[a].family);
    snprintf(ps, n, "%s-%s", apple_fonts[a].ps, st);
    snprintf(full, n, "%s %s", apple_fonts[a].family, words);
    return 1;
}
Ref d_CTFontCopyPostScriptName(const struct ct_font *f) {
    if (!f) return NULL;
    char fam[256], ps[256], full[256];
    reported_names(f, fam, ps, full, sizeof fam);
    return ct_cfstring(ps);
}
DX_FN(CTFontCopyPostScriptName);
Ref d_CTFontCopyFamilyName(const struct ct_font *f) {
    if (!f) return NULL;
    char fam[256], ps[256], full[256];
    reported_names(f, fam, ps, full, sizeof fam);
    return ct_cfstring(fam);
}
DX_FN(CTFontCopyFamilyName);
Ref d_CTFontCopyFullName(const struct ct_font *f) {
    if (!f) return NULL;
    char fam[256], ps[256], full[256];
    reported_names(f, fam, ps, full, sizeof fam);
    return ct_cfstring(full);
}
DX_FN(CTFontCopyFullName);
static Ref d_CTFontCopyDisplayName(const struct ct_font *f) { return d_CTFontCopyFullName(f); }
DX_FN(CTFontCopyDisplayName);

static Ref d_CTFontCopyName(const struct ct_font *f, Ref key) {
    if (!f || !key) return NULL;
    if (d_CFEqual(key, d_kCTFontFamilyNameKey)) return d_CTFontCopyFamilyName(f);
    if (d_CFEqual(key, d_kCTFontSubFamilyNameKey) || d_CFEqual(key, d_kCTFontStyleNameKey)) return ct_reported_style(f);
    if (d_CFEqual(key, d_kCTFontFullNameKey) || d_CFEqual(key, d_kCTFontUniqueNameKey)) return d_CTFontCopyFullName(f);
    if (d_CFEqual(key, d_kCTFontPostScriptNameKey)) return d_CTFontCopyPostScriptName(f);
    return NULL;
}
DX_FN(CTFontCopyName);

Ref ct_number(double v) {
    return CALL(Ref, CFNumberCreate, (Ref, CFIndex, const void *))(NULL, 13 /* kCFNumberDoubleType */, &v);
}

Ref ct_make_dict(const void **keys, const void **values, CFIndex n) {
    return CALL(Ref, CFDictionaryCreate, (Ref, const void **, const void **, CFIndex, const void *, const void *))(
        NULL, keys, values, n, CT_LOOKUP("_kCFTypeDictionaryKeyCallBacks"),
        CT_LOOKUP("_kCFTypeDictionaryValueCallBacks"));
}

Ref ct_make_array(const void **values, CFIndex n) {
    return CALL(Ref, CFArrayCreate, (Ref, const void **, CFIndex, const void *))(
        NULL, values, n, CT_LOOKUP("_kCFTypeArrayCallBacks"));
}

/* kCTFontWeightTrait is -1..1, 0 regular: usWeightClass mapped piecewise. */
static double weight_trait(int w) {
    static const struct { int w; double t; } k[] = {{100, -0.8}, {200, -0.6}, {300, -0.4}, {400, 0},
                                                     {500, 0.23}, {600, 0.3}, {700, 0.4}, {800, 0.56}, {900, 0.62}};
    if (w <= 100) return -0.8;
    for (int i = 1; i < 9; i++)
        if (w <= k[i].w) return k[i - 1].t + (k[i].t - k[i - 1].t) * (w - k[i - 1].w) / (k[i].w - k[i - 1].w);
    return 0.62;
}

Ref d_CTFontCopyTraits(const struct ct_font *f) {
    if (!f) return NULL;
    Ref sym = ct_number(d_CTFontGetSymbolicTraits(f)), weight = ct_number(weight_trait(f->face->weight));
    Ref slant = ct_number(f->face->italic ? 0.07 : 0), width = ct_number(0);  /* clockwise is positive */
    const void *keys[] = {d_kCTFontSymbolicTrait, d_kCTFontWeightTrait, d_kCTFontSlantTrait, d_kCTFontWidthTrait};
    const void *vals[] = {sym, weight, slant, width};
    Ref d = ct_make_dict(keys, vals, 4);
    cg_release(sym); cg_release(weight); cg_release(slant); cg_release(width);
    return d;
}
DX_FN(CTFontCopyTraits);

static Ref url_for(const char *path) {
    Ref s = ct_cfstring(path);
    Ref url = CALL(Ref, CFURLCreateWithFileSystemPath, (Ref, Ref, CFIndex, Boolean))(NULL, s, 0, 0);
    cg_release(s);
    return url;
}

Ref d_CTFontCopyAttribute(const struct ct_font *f, Ref key) {
    if (!f || !key) return NULL;
    if (d_CFEqual(key, d_kCTFontNameAttribute)) return d_CTFontCopyPostScriptName(f);
    if (d_CFEqual(key, d_kCTFontFamilyNameAttribute)) return ct_cfstring(f->face->family);
    if (d_CFEqual(key, d_kCTFontStyleNameAttribute)) return ct_reported_style(f);
    if (d_CFEqual(key, d_kCTFontDisplayNameAttribute)) return ct_cfstring(f->face->full);
    if (d_CFEqual(key, d_kCTFontSizeAttribute)) return ct_number(f->size);
    if (d_CFEqual(key, d_kCTFontTraitsAttribute)) return d_CTFontCopyTraits(f);
    if (d_CFEqual(key, d_kCTFontURLAttribute)) return f->face->path ? url_for(f->face->path) : NULL;
    if (d_CFEqual(key, d_kCTFontVariationAttribute)) return ct_variation(f->face, false);
    if (d_CFEqual(key, d_kCTFontVariationAxesAttribute)) return ct_variation_axes(f->face, false);
    if (d_CFEqual(key, d_kCTFontFormatAttribute)) return ct_number(3); /* kCTFontFormatTrueType */
    return NULL;
}
DX_FN(CTFontCopyAttribute);

static Ref d_CTFontCopyTable(const struct ct_font *f, uint32_t tag, uint32_t options) {
    uint32_t len = 0;
    const uint8_t *t = f ? ttf_table(f->face, tag, &len) : NULL;
    return t ? CALL(Ref, CFDataCreate, (Ref, const uint8_t *, CFIndex))(NULL, t, len) : NULL;
}
DX_FN(CTFontCopyTable);

/* ---- variable fonts ---- */

Ref ct_tag_number(uint32_t tag) {
    int64_t v = tag;
    return CALL(Ref, CFNumberCreate, (Ref, CFIndex, const void *))(NULL, 4 /* kCFNumberSInt64Type */, &v);
}
static Ref axis_key(const struct ttf_axis *a, bool names) { return names ? ct_cfstring(a->name) : ct_tag_number(a->tag); }
struct ttf *ct_face_varied(struct ttf *face, Ref values, bool names) {
    int n = face && values ? ttf_axis_count(face) : 0;
    if (!n) return face;
    double at[n];
    for (int i = 0; i < n; i++) {
        struct ttf_axis a;
        ttf_axis(face, i, &a);
        at[i] = ttf_axis_value(face, i);
        Ref key = axis_key(&a, names), v = d_CFDictionaryGetValue(values, key);
        if (v) CALL(Boolean, CFNumberGetValue, (Ref, CFIndex, void *))(v, 13 /* double */, &at[i]);
        cg_release(key);
    }
    return ttf_varied(face, at);
}
Ref ct_variation(const struct ttf *face, bool names) {
    int n = ttf_axis_count(face);
    if (!n) return NULL;
    const void *keys[n], *values[n];
    for (int i = 0; i < n; i++) {
        struct ttf_axis a;
        ttf_axis(face, i, &a);
        keys[i] = axis_key(&a, names);
        values[i] = ct_number(ttf_axis_value(face, i));
    }
    Ref d = ct_make_dict(keys, values, n);
    for (int i = 0; i < n; i++) cg_release(keys[i]), cg_release(values[i]);
    return d;
}
Ref ct_variation_axes(const struct ttf *face, bool names) {
    int n = ttf_axis_count(face);
    if (!n) return NULL;
    const void *axes[n];
    for (int i = 0; i < n; i++) {
        struct ttf_axis a;
        ttf_axis(face, i, &a);
        const void *ct_keys[] = {d_kCTFontVariationAxisNameKey, d_kCTFontVariationAxisMinimumValueKey, d_kCTFontVariationAxisMaximumValueKey,
                                 d_kCTFontVariationAxisDefaultValueKey, d_kCTFontVariationAxisIdentifierKey, d_kCTFontVariationAxisHiddenKey};
        const void *cg_keys[] = {d_kCGFontVariationAxisName, d_kCGFontVariationAxisMinValue, d_kCGFontVariationAxisMaxValue,
                                 d_kCGFontVariationAxisDefaultValue};
        const void *values[] = {ct_cfstring(a.name), ct_number(a.least), ct_number(a.most), ct_number(a.normal), ct_tag_number(a.tag), ct_number(1)};
        axes[i] = ct_make_dict(names ? cg_keys : ct_keys, values, names ? 4 : a.hidden ? 6 : 5);
        for (int k = 0; k < 6; k++) cg_release(values[k]);
    }
    Ref list = ct_make_array(axes, n);
    for (int i = 0; i < n; i++) cg_release(axes[i]);
    return list;
}
static Ref d_CTFontCopyVariation(const struct ct_font *f) { return f ? ct_variation(f->face, false) : NULL; }
DX_FN(CTFontCopyVariation);
static Ref d_CTFontCopyVariationAxes(const struct ct_font *f) { return f ? ct_variation_axes(f->face, false) : NULL; }
DX_FN(CTFontCopyVariationAxes);
static Ref d_CGFontCopyVariations(const struct ct_font *f) { return f ? ct_variation(f->face, true) : NULL; }
DX_FN(CGFontCopyVariations);
static Ref d_CGFontCopyVariationAxes(const struct ct_font *f) { return f ? ct_variation_axes(f->face, true) : NULL; }
DX_FN(CGFontCopyVariationAxes);
static struct ct_font *d_CGFontCreateCopyWithVariations(const struct ct_font *f, Ref variations) {
    return f ? ct_font_new(ct_face_varied(f->face, variations, true), f->size, &f->matrix, NULL) : NULL;
}
DX_FN(CGFontCreateCopyWithVariations);
/* Text here is set without any of a font's features. */
static Ref d_CTFontCopyFeatures(const struct ct_font *f) { return NULL; }
DX_FN(CTFontCopyFeatures);
CF_TYPE_ID(CTFont, CF_CT_FONT);

/* ---- names in a language, tables, and one family's fonts ------------------------------ */

static Ref in_english(Ref value, Ref *language) {
    if (language) *language = value ? ct_cfstring("en") : NULL;
    return value;
}
static Ref d_CTFontCopyLocalizedName(const struct ct_font *f, Ref key, Ref *language) {
    return in_english(d_CTFontCopyName(f, key), language);
}
DX_FN(CTFontCopyLocalizedName);
static Ref d_CTFontDescriptorCopyLocalizedAttribute(const struct ct_desc *d, Ref key, Ref *language) {
    return in_english(d_CTFontDescriptorCopyAttribute(d, key), language);
}
DX_FN(CTFontDescriptorCopyLocalizedAttribute);
static bool d_CTFontDescriptorIsSystemUIFont(const struct ct_desc *d) {
    char name[256];
    return d && ct_cstring(d_CFDictionaryGetValue(d->attributes, d_kCTFontNameAttribute), name, sizeof name) &&
           (!strncmp(name, ".AppleSystemUIFont", 18) || !strncmp(name, ".SFNS", 5));
}
DX_FN(CTFontDescriptorIsSystemUIFont);
static struct ct_font *d_CTFontCreateForStringWithLanguage(const struct ct_font *f, Ref string, CFRange range,
                                                           Ref language) {
    return d_CTFontCreateForString(f, string, range);
}
DX_FN(CTFontCreateForStringWithLanguage);
static Ref d_CTFontCopyVariationAxesInternal(const struct ct_font *f) { return d_CTFontCopyVariationAxes(f); }
DX_FN(CTFontCopyVariationAxesInternal);
/* The array holds the tags themselves, not numbers. */
Ref ct_table_tags(const struct ttf *face) {
    const uint8_t *directory = face->data + face->offset;
    unsigned n = (unsigned)(directory[4] << 8 | directory[5]);
    if (face->offset + 12 + 16 * (size_t)n > face->size) n = 0;
    const void **tags = calloc(n ? n : 1, sizeof *tags);
    for (unsigned i = 0; tags && i < n; i++) {
        const uint8_t *t = directory + 12 + 16 * i;
        tags[i] = (void *)(uintptr_t)((uint32_t)t[0] << 24 | t[1] << 16 | t[2] << 8 | t[3]);
    }
    Ref a = CALL(Ref, CFArrayCreate, (Ref, const void **, CFIndex, Ref))(NULL, tags, tags ? n : 0, NULL);
    free(tags);
    return a;
}
static Ref d_CTFontCopyAvailableTables(const struct ct_font *f, uint32_t options) {
    return f ? ct_table_tags(f->face) : NULL;
}
DX_FN(CTFontCopyAvailableTables);
static Ref d_CTFontCopyCharacterSet(const struct ct_font *f) {
    if (!f) return NULL;
    Ref (*create)(Ref) = dx_global_lookup("_CFCharacterSetCreateMutable"); /* Foundation's */
    void (*add)(Ref, CFRange) = dx_global_lookup("_CFCharacterSetAddCharactersInRange");
    if (!create || !add) return NULL;
    Ref set = create(NULL);
    CFRange run = {0, 0};
    for (uint32_t c = 0; c <= 0x110000; c++) {
        if (c < 0x110000 && ttf_glyph(f->face, c)) {
            if (!run.length) run.location = c;
            run.length++;
        } else if (run.length) {
            add(set, run);
            run.length = 0;
        }
        if (c == 0x3ffff) c = 0xdffff; /* nothing is assigned between */
    }
    return set;
}
DX_FN(CTFontCopyCharacterSet);
static Ref d_CTFontCollectionCreateMatchingFontDescriptorsForFamily(const struct ct_collection *c, Ref family,
                                                                    Ref options) {
    if (!family) return NULL;
    const void *k[] = {d_kCTFontFamilyNameAttribute}, *v[] = {family};
    Ref dict = ct_make_dict(k, v, 1);
    struct ct_desc *d = ct_desc_new(dict);
    cg_release(dict);
    Ref found = d_CTFontDescriptorCreateMatchingFontDescriptors(d, NULL);
    cg_release(d);
    return found;
}
DX_FN(CTFontCollectionCreateMatchingFontDescriptorsForFamily);

/* ---- values from attributed strings ------------------------------------------------- */

static void *msg(void *obj, const char *sel) {
    void *(*send)(void *, void *) = CT_LOOKUP("_objc_msgSend");
    void *(*reg)(const char *) = CT_LOOKUP("_sel_registerName");
    return send(obj, reg(sel));
}

static bool responds(void *obj, const char *sel) {
    bool (*send)(void *, void *, void *) = CT_LOOKUP("_objc_msgSend");
    void *(*reg)(const char *) = CT_LOOKUP("_sel_registerName");
    return send(obj, reg("respondsToSelector:"), reg(sel));
}

struct ct_font *ct_font_from_value(Ref v) {
    if (!v) return NULL;
    if (cf_is_cf(v)) return ((const struct cf_object *)v)->type == CF_CT_FONT ? cg_retain(v) : NULL;
    /* An NSFont: by name and size. */
    if (!responds((void *)v, "fontName") || !responds((void *)v, "pointSize")) return NULL;
    Ref name = msg((void *)v, "fontName");
    double (*size_of)(void *, void *) = CT_LOOKUP("_objc_msgSend");
    void *(*reg)(const char *) = CT_LOOKUP("_sel_registerName");
    CGFloat size = size_of((void *)v, reg("pointSize"));
    return d_CTFontCreateWithName(name, size, NULL);
}

Ref ct_color_from_value(Ref v) {
    if (!v) return NULL;
    if (cf_is_cf(v)) return ((const struct cf_object *)v)->type == CF_CG_COLOR ? v : NULL;
    return responds((void *)v, "CGColor") ? msg((void *)v, "CGColor") : NULL;
}
