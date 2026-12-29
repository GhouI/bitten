/* CoreText: CTLine and CTRun. A line lays an attributed string out on one
 * baseline: runs of equal font and color, each character mapped to a
 * glyph of the run's font (or of a fallback face that has it), advanced by
 * the glyph widths and any kern. No shaping beyond that: no ligatures, no
 * kerning tables, no bidirectional reordering. Drawing fills the glyph
 * outlines through CoreGraphics at the context's text position, through its
 * text matrix. */
#include <pthread.h>
#include <string.h>

#include "ct.h"

struct ct_run {
    struct cf_object base;
    struct ct_font *font;
    Ref attributes;                 /* the string's attributes (+ the font used) */
    Ref color;                      /* CGColor, or NULL for black */
    bool context_color;             /* kCTForegroundColorFromContextAttributeName */
    CFRange range;                  /* in the string */
    CFIndex count;
    uint16_t *glyphs;
    CGPoint *positions;             /* relative to the line origin */
    CGSize *advances;
    CFIndex *indices;               /* string index of each glyph */
    CGFloat width;
    /* The outlines last drawn, for the range and text matrix they were
     * built for: a line drawn again needs them again. */
    struct cg_path *drawn;
    CFRange drawn_range;
    CGAffineTransform drawn_tm;
};
static pthread_mutex_t drawn_lock = PTHREAD_MUTEX_INITIALIZER;

struct ct_line {
    struct cf_object base;
    Ref runs;                       /* CFArray of ct_run */
    CFRange range;
    CGFloat width, ascent, descent, leading;
};

static void run_destroy(void *o) {
    struct ct_run *r = o;
    cg_release(r->font);
    cg_release(r->attributes);
    cg_release(r->color);
    free(r->glyphs);
    free(r->positions);
    free(r->advances);
    free(r->indices);
    if (r->drawn) cg_release(r->drawn);
}
static const struct cf_ops run_ops = {run_destroy, NULL, NULL, NULL};

static void line_destroy(void *o) { cg_release(((struct ct_line *)o)->runs); }
static const struct cf_ops line_ops = {line_destroy, NULL, NULL, NULL};

/* ---- reading attributed strings (CF or Objective-C) ------------------------------- */

struct source {
    Ref string;
    CFIndex length;
    Ref cf;                         /* a CFAttributedString, or NULL */
    void *objc;                     /* an NSAttributedString-like object */
};

static Ref attrs_at(const struct source *s, CFIndex i, CFRange *effective) {
    if (s->cf) return CALL(Ref, CFAttributedStringGetAttributes, (Ref, CFIndex, CFRange *))(s->cf, i, effective);
    void *(*send)(void *, void *, CFIndex, CFRange *) = CT_LOOKUP("_objc_msgSend");
    void *(*reg)(const char *) = CT_LOOKUP("_sel_registerName");
    return send(s->objc, reg("attributesAtIndex:effectiveRange:"), i, effective);
}

static bool open_source(Ref attributed, struct source *s) {
    memset(s, 0, sizeof *s);
    if (!attributed) return false;
    if (cf_is_cf(attributed) && ((const struct cf_object *)attributed)->type == CF_ATTRIBUTED_STRING) {
        s->cf = attributed;
        s->string = CALL(Ref, CFAttributedStringGetString, (Ref))(attributed);
    } else {
        void *(*send)(void *, void *) = CT_LOOKUP("_objc_msgSend");
        void *(*reg)(const char *) = CT_LOOKUP("_sel_registerName");
        s->objc = (void *)attributed;
        s->string = send(s->objc, reg("string"));
    }
    s->length = s->string ? CALL(CFIndex, CFStringGetLength, (Ref))(s->string) : 0;
    return s->string != NULL;
}

static Ref attr(Ref dict, Ref key) { return dict && key ? d_CFDictionaryGetValue(dict, key) : NULL; }

/* ---- layout ------------------------------------------------------------------------ */

static void grow(struct ct_run *r, CFIndex cap) {
    r->glyphs = realloc(r->glyphs, (size_t)cap * sizeof *r->glyphs);
    r->positions = realloc(r->positions, (size_t)cap * sizeof *r->positions);
    r->advances = realloc(r->advances, (size_t)cap * sizeof *r->advances);
    r->indices = realloc(r->indices, (size_t)cap * sizeof *r->indices);
}

static Ref with_font(Ref attributes, struct ct_font *font) {
    Ref m = attributes ? CALL(Ref, CFDictionaryCreateMutableCopy, (Ref, CFIndex, Ref))(NULL, 0, attributes)
                       : CALL(Ref, CFDictionaryCreateMutable, (Ref, CFIndex, const void *, const void *))(
                             NULL, 0, CT_LOOKUP("_kCFTypeDictionaryKeyCallBacks"),
                             CT_LOOKUP("_kCFTypeDictionaryValueCallBacks"));
    CALL(void, CFDictionarySetValue, (Ref, Ref, Ref))(m, d_kCTFontAttributeName, font);
    return m;
}

/* A range of the string on one line; its indices are the string's. */
static struct ct_line *layout_range(Ref attributed, CFRange part) {
    struct source src;
    if (!open_source(attributed, &src)) return NULL;
    CFIndex all = src.length, first = part.location < 0 ? 0 : part.location > all ? all : part.location;
    src.length = part.length < all - first ? first + (part.length < 0 ? 0 : part.length) : all;
    struct ct_line *line = cf_alloc(NULL, sizeof *line, CF_CT_LINE, &line_ops);
    if (!line) return NULL;
    line->range = (CFRange){first, src.length - first};
    uint16_t *chars = malloc((size_t)(src.length ? src.length : 1) * 2);
    if (!chars) { cg_release(line); return NULL; }
    if (src.length) CALL(void, CFStringGetCharacters, (Ref, CFRange, uint16_t *))(src.string, (CFRange){0, src.length}, chars);
    const void **runs = NULL;
    CFIndex nruns = 0, runcap = 0;
    CGFloat x = 0;
    struct ct_font *deflt = ct_default_font();
    for (CFIndex i = first; i < src.length;) {
        CFRange eff = {i, 1};
        Ref attrs = attrs_at(&src, i, &eff);
        if (eff.length <= 0 || eff.location + eff.length <= i) eff = (CFRange){i, 1};
        CFIndex end = eff.location + eff.length;
        if (end > src.length) end = src.length;
        struct ct_font *font = ct_font_from_value(attr(attrs, d_kCTFontAttributeName));
        if (!font) font = cg_retain(deflt);
        if (!font) break;
        Ref color = ct_color_from_value(attr(attrs, d_kCTForegroundColorAttributeName));
        if (!color) color = ct_color_from_value(attr(attrs, ct_ns_color_attribute));
        Ref fc = attr(attrs, d_kCTForegroundColorFromContextAttributeName);
        bool from_context = false;
        if (fc) {
            if (cf_is_cf(fc) && ((const struct cf_object *)fc)->type == CF_BOOLEAN)
                from_context = CALL(Boolean, CFBooleanGetValue, (Ref))(fc) != 0;
            else if (cf_is_cf(fc) && ((const struct cf_object *)fc)->type == CF_NUMBER) {
                int v = 0;
                CALL(Boolean, CFNumberGetValue, (Ref, CFIndex, void *))(fc, 3 /* kCFNumberIntType */, &v);
                from_context = v != 0;
            } else {
                from_context = true;
            }
        }
        double kern = 0;
        Ref k = attr(attrs, d_kCTKernAttributeName);
        if (k && cf_is_cf(k)) CALL(Boolean, CFNumberGetValue, (Ref, CFIndex, void *))(k, 13, &kern);
        /* Within the attribute run, split where the face changes (fallbacks). */
        while (i < end) {
            struct ct_run *r = cf_alloc(NULL, sizeof *r, CF_CT_RUN, &run_ops);
            if (!r) break;
            r->color = color ? cg_retain(color) : NULL;
            r->context_color = from_context;
            r->range.location = i;
            CFIndex cap = 16;
            grow(r, cap);
            struct ttf *face = NULL;
            CFIndex start = i;
            while (i < end) {
                uint32_t cp = chars[i];
                int units = 1;
                if (cp >= 0xd800 && cp < 0xdc00 && i + 1 < end && chars[i + 1] >= 0xdc00 && chars[i + 1] < 0xe000) {
                    cp = 0x10000 + ((cp - 0xd800) << 10) + (chars[i + 1] - 0xdc00u);
                    units = 2;
                }
                struct ttf *want = (cp == '\n' || cp == '\r' || cp == '\t') ? font->face : ct_face_covering(font->face, cp);
                if (!face) face = want;
                else if (want != face) break;
                if (r->count == cap) { cap *= 2; grow(r, cap); }
                uint16_t g = ttf_glyph(face, cp);
                CGFloat adv = (cp == '\n' || cp == '\r') ? 0 : ttf_advance(face, g) * font->size / face->units_per_em + kern;
                r->glyphs[r->count] = g;
                r->positions[r->count] = (CGPoint){x, 0};
                r->advances[r->count] = (CGSize){adv, 0};
                r->indices[r->count] = i;
                r->count++;
                r->width += adv;
                x += adv;
                i += units;
            }
            r->range.length = i - start;
            r->font = face == font->face ? cg_retain(font) : ct_font_new(face, font->size, &font->matrix, NULL);
            r->attributes = with_font(attrs, r->font);
            if (ct_ascent(r->font) > line->ascent) line->ascent = ct_ascent(r->font);
            if (ct_descent(r->font) > line->descent) line->descent = ct_descent(r->font);
            if (ct_leading(r->font) > line->leading) line->leading = ct_leading(r->font);
            if (nruns == runcap) { runcap = runcap ? runcap * 2 : 4; runs = realloc(runs, (size_t)runcap * sizeof *runs); }
            runs[nruns++] = r;
        }
        cg_release(font);
    }
    if (!nruns && deflt) {                          /* empty line: metrics of the default font */
        line->ascent = ct_ascent(deflt);
        line->descent = ct_descent(deflt);
        line->leading = ct_leading(deflt);
    }
    line->width = x;
    line->runs = CALL(Ref, CFArrayCreate, (Ref, const void **, CFIndex, const void *))(
        NULL, runs, nruns, CT_LOOKUP("_kCFTypeArrayCallBacks"));
    for (CFIndex k = 0; k < nruns; k++) cg_release(runs[k]);
    free(runs);
    free(chars);
    return line;
}

static struct ct_line *layout(Ref attributed) { return layout_range(attributed, (CFRange){0, INT64_MAX}); }

static struct ct_line *d_CTLineCreateWithAttributedString(Ref attributed) { return layout(attributed); }
DX_FN(CTLineCreateWithAttributedString);
CF_TYPE_ID(CTLine, CF_CT_LINE);
CF_TYPE_ID(CTRun, CF_CT_RUN);

static CFIndex run_count(const struct ct_line *l) { return CALL(CFIndex, CFArrayGetCount, (Ref))(l->runs); }
static struct ct_run *run_at(const struct ct_line *l, CFIndex i) {
    return (struct ct_run *)CALL(Ref, CFArrayGetValueAtIndex, (Ref, CFIndex))(l->runs, i);
}

static Ref d_CTLineGetGlyphRuns(const struct ct_line *l) { return l ? l->runs : NULL; }
DX_FN(CTLineGetGlyphRuns);
static CFRange d_CTLineGetStringRange(const struct ct_line *l) { return l ? l->range : (CFRange){0, 0}; }
DX_FN(CTLineGetStringRange);
static CFIndex d_CTLineGetGlyphCount(const struct ct_line *l) {
    CFIndex n = 0;
    for (CFIndex i = 0; l && i < run_count(l); i++) n += run_at(l, i)->count;
    return n;
}
DX_FN(CTLineGetGlyphCount);

static double d_CTLineGetTypographicBounds(const struct ct_line *l, CGFloat *ascent, CGFloat *descent, CGFloat *leading) {
    if (ascent) *ascent = l ? l->ascent : 0;
    if (descent) *descent = l ? l->descent : 0;
    if (leading) *leading = l ? l->leading : 0;
    return l ? l->width : 0;
}
DX_FN(CTLineGetTypographicBounds);

static double d_CTLineGetTrailingWhitespaceWidth(const struct ct_line *l) { return 0; }
DX_FN(CTLineGetTrailingWhitespaceWidth);

/* A box growing over the glyphs of runs: x0, y0, x1, y1. */
#define EMPTY_BOX {INFINITY, INFINITY, -INFINITY, -INFINITY}
static void add_glyphs(const struct ct_run *r, CFIndex from, CFIndex count, CGFloat box[4]) {
    CGFloat s = ct_scale(r->font);
    for (CFIndex k = from; k < from + count; k++) {
        int b[4];
        if (!ttf_glyph_box(r->font->face, r->glyphs[k], b)) continue;
        box[0] = fmin(box[0], r->positions[k].x + b[0] * s);
        box[1] = fmin(box[1], b[1] * s);
        box[2] = fmax(box[2], r->positions[k].x + b[2] * s);
        box[3] = fmax(box[3], b[3] * s);
    }
}
static CGRect box_rect(const CGFloat box[4]) {
    if (box[0] > box[2]) return (CGRect){{0, 0}, {0, 0}};
    return (CGRect){{box[0], box[1]}, {box[2] - box[0], box[3] - box[1]}};
}
/* The union of the glyph boxes, relative to the line origin. */
static CGRect glyph_bounds(const struct ct_line *l) {
    CGFloat box[4] = EMPTY_BOX;
    for (CFIndex i = 0; i < run_count(l); i++) add_glyphs(run_at(l, i), 0, run_at(l, i)->count, box);
    return box_rect(box);
}

enum { BOUNDS_EXCLUDE_LEADING = 1, BOUNDS_EXCLUDE_SHIFTS = 2, BOUNDS_HANGING = 4, BOUNDS_GLYPH_PATH = 8,
       BOUNDS_OPTICAL = 16, BOUNDS_LANGUAGE_EXTENTS = 32 };

static CGRect d_CTLineGetBoundsWithOptions(const struct ct_line *l, unsigned long options) {
    if (!l) return (CGRect){{0, 0}, {0, 0}};
    if (options & (BOUNDS_GLYPH_PATH | BOUNDS_OPTICAL)) return glyph_bounds(l);
    CGFloat leading = (options & BOUNDS_EXCLUDE_LEADING) ? 0 : l->leading;
    return (CGRect){{0, -l->descent}, {l->width, l->ascent + l->descent + leading}};
}
DX_FN(CTLineGetBoundsWithOptions);

static CGRect d_CTLineGetImageBounds(const struct ct_line *l, void *ctx) {
    CGRect r = l ? glyph_bounds(l) : (CGRect){{0, 0}, {0, 0}};
    if (ctx) {
        CGPoint p = CALL(CGPoint, CGContextGetTextPosition, (void *))(ctx);
        r.origin.x += p.x;
        r.origin.y += p.y;
    }
    return r;
}
DX_FN(CTLineGetImageBounds);

static CGFloat d_CTLineGetOffsetForStringIndex(const struct ct_line *l, CFIndex index, CGFloat *secondary) {
    CGFloat x = l ? l->width : 0;
    for (CFIndex i = 0; l && i < run_count(l); i++) {
        struct ct_run *r = run_at(l, i);
        for (CFIndex k = 0; k < r->count; k++)
            if (r->indices[k] >= index) { x = r->positions[k].x; goto done; }
    }
done:
    if (secondary) *secondary = x;
    return x;
}
DX_FN(CTLineGetOffsetForStringIndex);

/* The string index nearest a point: the glyph whose middle is past it. */
static CFIndex d_CTLineGetStringIndexForPosition(const struct ct_line *l, CGPoint p) {
    if (!l) return -1;
    for (CFIndex i = 0; i < run_count(l); i++) {
        struct ct_run *r = run_at(l, i);
        for (CFIndex k = 0; k < r->count; k++)
            if (p.x < r->positions[k].x + r->advances[k].width / 2) return r->indices[k];
    }
    return l->range.location + l->range.length;
}
DX_FN(CTLineGetStringIndexForPosition);

/* ---- runs ---------------------------------------------------------------------------- */

static CFIndex d_CTRunGetGlyphCount(const struct ct_run *r) { return r ? r->count : 0; }
DX_FN(CTRunGetGlyphCount);
static Ref d_CTRunGetAttributes(const struct ct_run *r) { return r ? r->attributes : NULL; }
DX_FN(CTRunGetAttributes);
static CFRange d_CTRunGetStringRange(const struct ct_run *r) { return r ? r->range : (CFRange){0, 0}; }
DX_FN(CTRunGetStringRange);
static uint32_t d_CTRunGetStatus(const struct ct_run *r) { return 0; }
DX_FN(CTRunGetStatus);
static const uint16_t *d_CTRunGetGlyphsPtr(const struct ct_run *r) { return r ? r->glyphs : NULL; }
DX_FN(CTRunGetGlyphsPtr);
static const CGPoint *d_CTRunGetPositionsPtr(const struct ct_run *r) { return r ? r->positions : NULL; }
DX_FN(CTRunGetPositionsPtr);
static const CGSize *d_CTRunGetAdvancesPtr(const struct ct_run *r) { return r ? r->advances : NULL; }
DX_FN(CTRunGetAdvancesPtr);
static const CFIndex *d_CTRunGetStringIndicesPtr(const struct ct_run *r) { return r ? r->indices : NULL; }
DX_FN(CTRunGetStringIndicesPtr);

/* CFRange {0, 0} means "to the end", as in CoreText. */
static CFRange span(const struct ct_run *r, CFRange range) {
    if (range.length == 0) range.length = r->count - range.location;
    if (range.location < 0) range.location = 0;
    if (range.location + range.length > r->count) range.length = r->count - range.location;
    if (range.length < 0) range.length = 0;
    return range;
}

static void d_CTRunGetGlyphs(const struct ct_run *r, CFRange range, uint16_t *out) {
    if (!r || !out) return;
    range = span(r, range);
    memcpy(out, r->glyphs + range.location, (size_t)range.length * sizeof *out);
}
DX_FN(CTRunGetGlyphs);
static void d_CTRunGetPositions(const struct ct_run *r, CFRange range, CGPoint *out) {
    if (!r || !out) return;
    range = span(r, range);
    memcpy(out, r->positions + range.location, (size_t)range.length * sizeof *out);
}
DX_FN(CTRunGetPositions);
static void d_CTRunGetAdvances(const struct ct_run *r, CFRange range, CGSize *out) {
    if (!r || !out) return;
    range = span(r, range);
    memcpy(out, r->advances + range.location, (size_t)range.length * sizeof *out);
}
DX_FN(CTRunGetAdvances);
static void d_CTRunGetStringIndices(const struct ct_run *r, CFRange range, CFIndex *out) {
    if (!r || !out) return;
    range = span(r, range);
    memcpy(out, r->indices + range.location, (size_t)range.length * sizeof *out);
}
DX_FN(CTRunGetStringIndices);

static double d_CTRunGetTypographicBounds(const struct ct_run *r, CFRange range, CGFloat *ascent, CGFloat *descent,
                                          CGFloat *leading) {
    if (!r) return 0;
    if (ascent) *ascent = ct_ascent(r->font);
    if (descent) *descent = ct_descent(r->font);
    if (leading) *leading = ct_leading(r->font);
    range = span(r, range);
    double w = 0;
    for (CFIndex k = range.location; k < range.location + range.length; k++) w += r->advances[k].width;
    return w;
}
DX_FN(CTRunGetTypographicBounds);

static CGRect d_CTRunGetImageBounds(const struct ct_run *r, void *ctx, CFRange range) {
    CGFloat box[4] = EMPTY_BOX;
    if (r) {
        range = span(r, range);
        add_glyphs(r, range.location, range.length, box);
    }
    CGRect bounds = box_rect(box);
    if (ctx) {
        CGPoint p = CALL(CGPoint, CGContextGetTextPosition, (void *))(ctx);
        bounds.origin.x += p.x;
        bounds.origin.y += p.y;
    }
    return bounds;
}
DX_FN(CTRunGetImageBounds);

/* ---- drawing ------------------------------------------------------------------------- */

/* ---- glyph coverage cache ------------------------------------------------------------ */

#define GLYPH_CACHE_SIZE 2048

struct glyph_entry {
    const struct ttf *face;
    uint16_t glyph;
    int32_t qsx, qsy;          /* font scale * 64 in device pixels per em */
    uint8_t subx, suby;        /* 0..3 subpixel offset */
    int16_t ox, oy;            /* device-space origin offset (y up) relative to floor(pos) */
    uint16_t w, h;             /* mask dimensions */
    uint8_t *cov;              /* w * h 8-bit coverage (rows top-down), or NULL for empty glyph */
    bool valid;
};

static struct glyph_entry glyph_cache[GLYPH_CACHE_SIZE];
static pthread_mutex_t glyph_cache_lock = PTHREAD_MUTEX_INITIALIZER;

static size_t glyph_hash(const struct ttf *face, uint16_t glyph, int32_t qsx, int32_t qsy, uint8_t subx, uint8_t suby) {
    uint64_t h = (uintptr_t)face;
    h ^= (uint64_t)glyph * 0x9e3779b97f4a7c15ULL;
    h ^= ((uint64_t)(uint32_t)qsx << 32) | (uint32_t)qsy;
    h ^= ((uint64_t)subx << 2) | suby;
    h ^= h >> 33;
    h *= 0xff51afd7ed558ccdULL;
    h ^= h >> 33;
    return (size_t)(h & (GLYPH_CACHE_SIZE - 1));
}

bool ct_draw_glyphs_cached(const struct ct_font *f, const uint16_t *glyphs, const CGPoint *positions, size_t n,
                           void *ctx, CGAffineTransform tm, const CGFloat *override_rgba) {
    struct cg_target tgt;
    CGAffineTransform ctm;
    CGFloat fill_rgba[4];
    if (!cg_context_text_target(ctx, &tgt, &ctm, fill_rgba)) return false;
    if (!tgt.antialias) return false;
    CGAffineTransform total = cg_concat(tm, ctm);
    CGAffineTransform fm = cg_concat(f->matrix, total);
    if (fabs(fm.b) > 1e-6 || fabs(fm.c) > 1e-6 || fabs(f->matrix.tx) > 1e-6 || fabs(f->matrix.ty) > 1e-6) return false;
    CGFloat sx = f->size * fm.a, sy = f->size * fm.d;
    if (fabs(sx) < 1 || fabs(sy) < 1 || fabs(sx) > 128 || fabs(sy) > 128) return false;

    const CGFloat *rgba = override_rgba ? override_rgba : fill_rgba;
    int32_t qsx = (int32_t)llround(sx * 16.0);
    int32_t qsy = (int32_t)llround(sy * 16.0);
    CGFloat u_sx = (qsx / 16.0) / f->face->units_per_em;
    CGFloat u_sy = (qsy / 16.0) / f->face->units_per_em;
    int surf_h = (int)tgt.surface->height;

    for (size_t i = 0; i < n; i++) {
        CGPoint pos = positions ? positions[i] : (CGPoint){0, 0};
        CGPoint dp = cg_apply(total, pos);
        int ix = (int)floor(dp.x), iy = (int)floor(dp.y);
        int subx = (int)((dp.x - ix) * 4.0);
        int suby = (int)((dp.y - iy) * 4.0);
        if (subx < 0) subx = 0;
        if (subx > 3) subx = 3;
        if (suby < 0) suby = 0;
        if (suby > 3) suby = 3;

        size_t slot = glyph_hash(f->face, glyphs[i], qsx, qsy, (uint8_t)subx, (uint8_t)suby);
        uint8_t local_cov[64 * 64];
        uint8_t *cov_copy = NULL;
        int ox = 0, oy = 0, gw = 0, gh = 0;
        bool hit = false;

        pthread_mutex_lock(&glyph_cache_lock);
        struct glyph_entry *e = &glyph_cache[slot];
        if (e->valid && e->face == f->face && e->glyph == glyphs[i] && e->qsx == qsx && e->qsy == qsy &&
            e->subx == (uint8_t)subx && e->suby == (uint8_t)suby) {
            hit = true;
            ox = e->ox; oy = e->oy; gw = e->w; gh = e->h;
            if (e->cov && gw > 0 && gh > 0) {
                size_t sz = (size_t)gw * (size_t)gh;
                cov_copy = sz <= sizeof local_cov ? local_cov : malloc(sz);
                if (cov_copy) memcpy(cov_copy, e->cov, sz);
            }
        }
        pthread_mutex_unlock(&glyph_cache_lock);

        if (!hit) {
            struct cg_path *p = cg_path_new();
            if (!p) return false;
            CGAffineTransform g = {u_sx, 0, 0, u_sy, subx * 0.25, suby * 0.25};
            ttf_outline(f->face, glyphs[i], &g, p);
            if (p->count > 0) {
                CGRect b = cg_path_bounds(p, true);
                int bx0 = (int)floor(b.origin.x) - 1;
                int by0 = (int)floor(b.origin.y) - 1;
                int bx1 = (int)ceil(b.origin.x + b.size.width) + 1;
                int by1 = (int)ceil(b.origin.y + b.size.height) + 1;
                gw = bx1 - bx0;
                gh = by1 - by0;
                ox = bx0;
                oy = by0;
                if (gw > 0 && gh > 0 && gw <= 256 && gh <= 256) {
                    struct cg_polys polys = {0};
                    cg_flatten(p, 0.2, &polys);
                    CGAffineTransform shift = {1, 0, 0, 1, -bx0, -by0};
                    cg_polys_transform(&polys, shift);
                    struct cg_mask *m = cg_mask_new((size_t)gw, (size_t)gh, 0);
                    if (m) {
                        cg_mask_polys_region(m, &polys, false, true, 0, 0, (size_t)gw, (size_t)gh);
                        size_t sz = (size_t)gw * (size_t)gh;
                        uint8_t *stored = malloc(sz);
                        if (stored) {
                            memcpy(stored, m->data, sz);
                            cov_copy = sz <= sizeof local_cov ? local_cov : malloc(sz);
                            if (cov_copy) memcpy(cov_copy, stored, sz);
                            pthread_mutex_lock(&glyph_cache_lock);
                            free(e->cov);
                            e->face = f->face; e->glyph = glyphs[i];
                            e->qsx = qsx; e->qsy = qsy;
                            e->subx = (uint8_t)subx; e->suby = (uint8_t)suby;
                            e->ox = (int16_t)ox; e->oy = (int16_t)oy;
                            e->w = (uint16_t)gw; e->h = (uint16_t)gh;
                            e->cov = stored;
                            e->valid = true;
                            pthread_mutex_unlock(&glyph_cache_lock);
                        }
                        cg_mask_release(m);
                    }
                    cg_polys_free(&polys);
                } else if (gw > 0 && gh > 0) {
                    struct cg_polys polys = {0};
                    cg_flatten(p, 0.2, &polys);
                    CGAffineTransform shift = {1, 0, 0, 1, ix, iy};
                    cg_polys_transform(&polys, shift);
                    struct cg_paint paint = {{rgba[0], rgba[1], rgba[2], rgba[3]}, NULL, NULL, false};
                    cg_fill_polys(&tgt, &polys, false, &paint);
                    cg_polys_free(&polys);
                }
            } else {
                pthread_mutex_lock(&glyph_cache_lock);
                free(e->cov);
                e->face = f->face; e->glyph = glyphs[i];
                e->qsx = qsx; e->qsy = qsy;
                e->subx = (uint8_t)subx; e->suby = (uint8_t)suby;
                e->ox = e->oy = 0; e->w = e->h = 0;
                e->cov = NULL;
                e->valid = true;
                pthread_mutex_unlock(&glyph_cache_lock);
            }
            cg_release(p);
        }

        if (cov_copy && gw > 0 && gh > 0) {
            int dst_x = ix + ox;
            int dst_row = surf_h - (iy + oy + gh);
            cg_blit_coverage8(&tgt, cov_copy, (size_t)gw, (size_t)gh, dst_x, dst_row, rgba);
            if (cov_copy != local_cov) free(cov_copy);
        }
    }
    return true;
}

static void draw_run(const struct ct_run *r, CFRange range, void *ctx, CGAffineTransform tm) {
    if (!r->count) return;
    range = span(r, range);
    if (!range.length) return;
    CGFloat override_rgba[4];
    const CGFloat *override_ptr = NULL;
    if (!r->context_color) {
        if (r->color) cg_color_rgba(r->color, override_rgba);
        else { override_rgba[0] = 0; override_rgba[1] = 0; override_rgba[2] = 0; override_rgba[3] = 1; }
        override_ptr = override_rgba;
    }
    if (ct_draw_glyphs_cached(r->font, r->glyphs + range.location, r->positions + range.location,
                              (size_t)range.length, ctx, tm, override_ptr))
        return;

    struct cg_path *p = NULL;
    struct ct_run *rw = (struct ct_run *)r;
    pthread_mutex_lock(&drawn_lock);
    if (rw->drawn && rw->drawn_range.location == range.location && rw->drawn_range.length == range.length &&
        !memcmp(&rw->drawn_tm, &tm, sizeof tm))
        p = cg_retain(rw->drawn);
    pthread_mutex_unlock(&drawn_lock);
    if (!p) {
        p = cg_path_new();
        if (!p) return;
        CGFloat s = ct_scale(r->font);
        for (CFIndex k = range.location; k < range.location + range.length; k++) {
            CGAffineTransform g = cg_concat((CGAffineTransform){s, 0, 0, s, 0, 0}, r->font->matrix);
            g = cg_concat(g, (CGAffineTransform){1, 0, 0, 1, r->positions[k].x, r->positions[k].y});
            g = cg_concat(g, tm);
            ttf_outline(r->font->face, r->glyphs[k], &g, p);
        }
        pthread_mutex_lock(&drawn_lock);
        struct cg_path *old = rw->drawn;
        rw->drawn = cg_retain(p);
        rw->drawn_range = range;
        rw->drawn_tm = tm;
        pthread_mutex_unlock(&drawn_lock);
        if (old) cg_release(old);
    }
    CALL(void, CGContextSaveGState, (void *))(ctx);
    if (!r->context_color) {
        if (r->color) CALL(void, CGContextSetFillColorWithColor, (void *, Ref))(ctx, r->color);
        else CALL(void, CGContextSetRGBFillColor, (void *, CGFloat, CGFloat, CGFloat, CGFloat))(ctx, 0, 0, 0, 1);
    }
    CGAffineTransform em = cg_concat((CGAffineTransform){r->font->size, 0, 0, r->font->size, 0, 0}, r->font->matrix);
    if (!cg_pdf_glyphs(ctx, r->font->face, em, r->glyphs + range.location, r->positions + range.location, (size_t)range.length, tm))
        cg_context_fill_path(ctx, p);
    CALL(void, CGContextRestoreGState, (void *))(ctx);
    cg_release(p);
}

static void d_CTRunDraw(const struct ct_run *r, void *ctx, CFRange range) {
    if (!r || !ctx) return;
    CGAffineTransform tm = CALL(CGAffineTransform, CGContextGetTextMatrix, (void *))(ctx);
    draw_run(r, range, ctx, tm);
}
DX_FN(CTRunDraw);

/* Draw at the text position (the text matrix's translation). */
static void d_CTLineDraw(const struct ct_line *l, void *ctx) {
    if (!l || !ctx) return;
    CGAffineTransform tm = CALL(CGAffineTransform, CGContextGetTextMatrix, (void *))(ctx);
    for (CFIndex i = 0; i < run_count(l); i++) draw_run(run_at(l, i), (CFRange){0, 0}, ctx, tm);
}
DX_FN(CTLineDraw);

/* ---- typesetters: lines made from parts of a string ---- */

struct ct_typesetter {
    struct cf_object base;
    Ref string;
};
static void typesetter_destroy(void *o) { cg_release(((struct ct_typesetter *)o)->string); }
static const struct cf_ops typesetter_ops = {typesetter_destroy, NULL, NULL, NULL};
static struct ct_typesetter *d_CTTypesetterCreateWithAttributedStringAndOptions(Ref string, Ref options) {
    struct ct_typesetter *t = string ? cf_alloc(NULL, sizeof *t, CF_CT_TYPESETTER, &typesetter_ops) : NULL;
    if (t) t->string = CALL(Ref, CFRetain, (Ref))(string);
    return t;
}
DX_FN(CTTypesetterCreateWithAttributedStringAndOptions);
static struct ct_typesetter *d_CTTypesetterCreateWithAttributedString(Ref string) {
    return d_CTTypesetterCreateWithAttributedStringAndOptions(string, NULL);
}
DX_FN(CTTypesetterCreateWithAttributedString);
/* An empty range is the rest of the string. */
static struct ct_line *d_CTTypesetterCreateLine(const struct ct_typesetter *t, CFRange range) {
    return t ? layout_range(t->string, (CFRange){range.location, range.length ? range.length : INT64_MAX}) : NULL;
}
DX_FN(CTTypesetterCreateLine);
static struct ct_line *d_CTTypesetterCreateLineWithOffset(const struct ct_typesetter *t, CFRange range, double offset) {
    return d_CTTypesetterCreateLine(t, range);
}
DX_FN(CTTypesetterCreateLineWithOffset);
/* How many characters from start on fit in the width: up to a line end, or,
 * by words, the last space that fits. */
static CFIndex suggest_break(const struct ct_typesetter *t, CFIndex start, double width, bool words) {
    struct ct_line *line = t ? d_CTTypesetterCreateLine(t, (CFRange){start, 0}) : NULL;
    if (!line) return 0;
    struct source src;
    open_source(t->string, &src);
    CFIndex end = line->range.length, space = 0;
    bool done = false;
    for (CFIndex i = 0; i < run_count(line) && !done; i++) {
        const struct ct_run *r = run_at(line, i);
        for (CFIndex k = 0; k < r->count && !done; k++) {
            CFIndex at = r->indices[k] - line->range.location;
            uint16_t c = 0;
            CALL(void, CFStringGetCharacters, (Ref, CFRange, uint16_t *))(src.string, (CFRange){r->indices[k], 1}, &c);
            bool blank = c == ' ' || c == '\t';
            if (c == '\n' || c == '\r') {
                end = at + 1;
                done = true;
            } else if (!blank && r->positions[k].x + r->advances[k].width > width) {
                end = words && space ? space : at ? at : 1;
                done = true;
            }
            if (blank) space = at + 1;
        }
    }
    cg_release(line);
    return end;
}
static CFIndex d_CTTypesetterSuggestLineBreak(const struct ct_typesetter *t, CFIndex start, double width) {
    return suggest_break(t, start, width, true);
}
DX_FN(CTTypesetterSuggestLineBreak);
static CFIndex d_CTTypesetterSuggestClusterBreak(const struct ct_typesetter *t, CFIndex start, double width) {
    return suggest_break(t, start, width, false);
}
DX_FN(CTTypesetterSuggestClusterBreak);
CF_TYPE_ID(CTTypesetter, CF_CT_TYPESETTER);

/* ---- paragraph styles: settings kept for whoever asks ---- */

struct ct_setting { uint32_t specifier; size_t size; const void *value; };
enum { STYLE_SPECIFIERS = 19, SETTING_BYTES = 16 };
struct ct_paragraph_style {
    struct cf_object base;
    uint8_t sizes[STYLE_SPECIFIERS], values[STYLE_SPECIFIERS][SETTING_BYTES];
};
static const struct cf_ops style_ops = {NULL, NULL, NULL, NULL};
static struct ct_paragraph_style *d_CTParagraphStyleCreate(const struct ct_setting *settings, size_t count) {
    struct ct_paragraph_style *s = cf_alloc(NULL, sizeof *s, CF_CT_PARAGRAPH_STYLE, &style_ops);
    for (size_t i = 0; s && settings && i < count; i++) {
        if (settings[i].specifier >= STYLE_SPECIFIERS || settings[i].size > SETTING_BYTES || !settings[i].value) continue;
        s->sizes[settings[i].specifier] = (uint8_t)settings[i].size;
        memcpy(s->values[settings[i].specifier], settings[i].value, settings[i].size);
    }
    return s;
}
DX_FN(CTParagraphStyleCreate);
static const struct ct_paragraph_style *d_CTParagraphStyleCreateCopy(const struct ct_paragraph_style *s) { return s ? cg_retain(s) : NULL; }
DX_FN(CTParagraphStyleCreateCopy);
static bool d_CTParagraphStyleGetValueForSpecifier(const struct ct_paragraph_style *s, uint32_t specifier, size_t size, void *out) {
    if (!s || !out || specifier >= STYLE_SPECIFIERS) return false;
    memset(out, 0, size);
    if (s->sizes[specifier] != size) return false;
    memcpy(out, s->values[specifier], size);
    return true;
}
DX_FN(CTParagraphStyleGetValueForSpecifier);
CF_TYPE_ID(CTParagraphStyle, CF_CT_PARAGRAPH_STYLE);
