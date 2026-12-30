/* CoreText inside mrun: TrueType fonts (ttf.c), finding them (fonts.c),
 * CTFont and its descriptors (font.c), lines and runs (line.c). */
#ifndef DX_CT_H
#define DX_CT_H

#include <stdbool.h>
#include <stdint.h>

#include "../coregraphics/cg.h"

typedef const void *Ref;
/* A registry symbol, looked up once per use site (the registry never
 * changes; a race only stores the same value twice). */
#define CT_LOOKUP(sym)                                         \
    ({                                                         \
        static void *ct_sym_;                                  \
        if (!ct_sym_) ct_sym_ = dx_registry_lookup(sym);       \
        ct_sym_;                                               \
    })
#define CALL(ret, name, args) ((ret(*) args)CT_LOOKUP("_" #name))
#define UTF8 0x08000100u
#define UTF16LE 0x14000100u

/* ---- TrueType (ttf.c) ------------------------------------------------- */

struct ttf {
    char *path;
    uint8_t *data;
    size_t size;
    uint32_t offset;                /* of this face (TrueType collections) */
    /* tables: offsets into data, 0 when absent */
    uint32_t cmap, glyf, loca, hmtx, head, hhea, maxp, os2, post, name, kern;
    uint32_t cmap_sub;              /* the subtable used */
    int cmap_format;
    int units_per_em, num_glyphs, num_hmetrics, loca_long;
    int ascent, descent, line_gap, cap_height, x_height, underline_pos, underline_thickness;
    int x_min, y_min, x_max, y_max;
    int weight;                     /* usWeightClass, 100..900 */
    bool italic, monospace;
    char family[96], style[64], full[160], postscript[96];
    struct cff *cff;                /* the outlines, when they are not in glyf */
    /* of a variable font away from its default design (variation.c): */
    struct ttf *base;               /* the face at the default */
    const double *design, *places;  /* the value on each axis, and it from -1 to 1 */
};

struct ttf *ttf_open(const char *path, int index);   /* NULL when not a TrueType font */
struct ttf *ttf_open_data(const void *bytes, size_t size, int index);   /* copies the bytes */
struct ttf *ttf_open_embedded(const void *bytes, size_t size);   /* and need not have names or a cmap */
void ttf_close(struct ttf *f);
bool ct_has_file(const char *path);
void ct_unregister_file(const char *path);
uint16_t ttf_glyph(const struct ttf *f, uint32_t codepoint);
uint32_t ttf_cmap_for(const struct ttf *f, int platform, int encoding);  /* a subtable, for ttf_glyph_in, or 0 */
uint16_t ttf_glyph_in(const struct ttf *f, uint32_t subtable, uint32_t code);
int ttf_advance(const struct ttf *f, uint16_t glyph);
/* The outline in font units, transformed by t (may be NULL), appended to p. */
void ttf_outline(const struct ttf *f, uint16_t glyph, const CGAffineTransform *t, struct cg_path *p);
bool ttf_glyph_box(const struct ttf *f, uint16_t glyph, int box[4]);   /* xmin ymin xmax ymax */
const uint8_t *ttf_table(const struct ttf *f, uint32_t tag, uint32_t *length);
void ttf_name(const struct ttf *f, int id, char *out, size_t size);      /* from its name table */

/* ---- variable fonts (variation.c) -------------------------------------- */

struct ttf_axis { uint32_t tag; double least, normal, most; bool hidden; char name[64]; };
int ttf_axis_count(const struct ttf *f);             /* 0 for a font that does not vary */
bool ttf_axis(const struct ttf *f, int i, struct ttf_axis *axis);
double ttf_axis_value(const struct ttf *f, int i);
struct ttf *ttf_varied(struct ttf *f, const double *values);     /* the face at these values, one for each axis */
/* How far each point of a glyph, and the four after them that say where it
 * starts and ends, are from the default design. A composite glyph's points
 * are its parts, and it has no contours. */
bool ttf_glyph_moves(const struct ttf *f, uint16_t glyph, int points, const uint8_t *ends, int contours, const double *xs, const double *ys,
                     double *dx, double *dy);

/* ---- CFF (cff.c) and Type 1 (type1.c) fonts ------------------------------
 * Outlines are in the font's own units; the matrix takes them to an em of 1.
 * A CFF font only borrows its bytes. */

struct cff *cff_open(const uint8_t *data, size_t size);
void cff_close(struct cff *f);
int cff_glyph_count(const struct cff *f);
bool cff_is_cid(const struct cff *f);
CGAffineTransform cff_matrix(const struct cff *f);
uint16_t cff_cid(const struct cff *f, uint16_t glyph);
uint16_t cff_glyph_for_cid(const struct cff *f, uint32_t cid);
uint16_t cff_glyph_for_name(const struct cff *f, const char *name);
uint16_t cff_glyph_for_code(const struct cff *f, int code);
void cff_outline(const struct cff *f, uint16_t glyph, const CGAffineTransform *t, struct cg_path *path);

/* In a copy of the font's bytes, makes the glyphs whose bit is not set draw
 * nothing. */
void cff_blank(const struct cff *f, const uint8_t *used, uint8_t *copy);

struct type1 *type1_open(const uint8_t *data, size_t size);
void type1_close(struct type1 *f);
CGAffineTransform type1_matrix(const struct type1 *f);
int type1_glyph_for_name(const struct type1 *f, const char *name);          /* -1 for none */
const char *type1_name_for_code(const struct type1 *f, int code);
double type1_advance(const struct type1 *f, int glyph);
void type1_outline(const struct type1 *f, int glyph, const CGAffineTransform *t, struct cg_path *path);

/* ---- glyph names (glyph_names.c) --------------------------------------- */

enum ct_encoding { CT_STANDARD_ENCODING, CT_WINDOWS_ENCODING, CT_MAC_ENCODING, CT_SYMBOL_ENCODING };
const char *ct_encoding_name(enum ct_encoding e, int code);
const char *ct_standard_name(int code);
uint32_t ct_name_unicode(const char *name);
const char *ct_unicode_name(uint32_t c);
extern const char *cff_standard_strings[391];
uint16_t ct_glyph_with_name(const struct ttf *f, const char *name);         /* by its post table (cgfont.c) */

/* ---- the fonts on the system (fonts.c) -------------------------------- */

/* The face for a font name (PostScript, full or family name, or an Apple
 * name mapped to an open equivalent: the system UI font, Helvetica, Menlo,
 * Times...), never NULL while any font is installed. */
struct ttf *ct_face_for_name(const char *name);
/* The same family in another weight and slant. */
struct ttf *ct_face_variant(const struct ttf *f, int weight, bool italic);
/* A face that has a glyph for the code point, preferring f. */
struct ttf *ct_face_covering(const struct ttf *f, uint32_t codepoint);
/* Register the faces in a font file (CTFontManager); the first, or NULL. */
struct ttf *ct_register_file(const char *path);
int ct_face_count(void);
/* Installed (and registered) face i, 0 <= i < ct_face_count(). */
struct ttf *ct_face_at(int i);

/* ---- CTFont (font.c) ----------------------------------------------------- */

struct ct_font {
    struct cf_object base;
    struct ttf *face;
    CGFloat size;
    CGAffineTransform matrix;
    Ref requested_name;             /* CFString the font was asked for by */
};

struct ct_font *ct_font_new(struct ttf *face, CGFloat size, const CGAffineTransform *matrix, Ref name);
struct ct_font *ct_default_font(void);
CGFloat ct_scale(const struct ct_font *f);           /* points per font unit */
CGFloat ct_ascent(const struct ct_font *f);
CGFloat ct_descent(const struct ct_font *f);
CGFloat ct_leading(const struct ct_font *f);
Ref ct_cfstring(const char *utf8);
Ref ct_table_tags(const struct ttf *face);          /* CFArray of the tags, as integers */
/* A CTFont for an attribute value: a CTFont, or an NSFont (by -fontName and
 * -pointSize), or NULL. Returned retained. */
struct ct_font *ct_font_from_value(Ref value);
/* A CGColor for a color attribute: a CGColor or an NSColor (-CGColor). */
Ref ct_color_from_value(Ref value);
/* Fast axis-aligned glyph coverage cache; returns false if caller should fall back to path fill. */
bool ct_draw_glyphs_cached(const struct ct_font *f, const uint16_t *glyphs, const CGPoint *positions, size_t n,
                           void *ctx, CGAffineTransform tm, const CGFloat *override_rgba);

/* Attribute names, shared with Foundation and AppKit. */
extern const void *d_kCTFontAttributeName, *d_kCTForegroundColorAttributeName,
    *d_kCTForegroundColorFromContextAttributeName, *d_kCTKernAttributeName;
extern Ref ct_ns_color_attribute;                    /* @"NSColor" */

#endif
