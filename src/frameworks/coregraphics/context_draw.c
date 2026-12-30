/* CGContext: filling and stroking paths, patterns, gradients, and glyphs in
 * the context's font. */
#include <pthread.h>

#include "context.h"

enum { MODE_FILL = 0, MODE_EOFILL = 1, MODE_STROKE = 2, MODE_FILL_STROKE = 3, MODE_EOFILL_STROKE = 4 };

/* ---- drawing ---------------------------------------------------------------------------------- */

struct cg_target cg_context_target(CGContextRef c) {
    return (struct cg_target){c->target, c->gs->clip, c->gs->alpha, c->gs->blend,
                              c->gs->antialias && c->gs->allows_antialias};
}

static CGFloat ctm_scale(CGContextRef c) {
    CGFloat det = fabs(c->gs->ctm.a * c->gs->ctm.d - c->gs->ctm.b * c->gs->ctm.c);
    return det > 0 ? sqrt(det) : 1;
}

/* ---- patterns: the cell as an image, looked up for each device point ---- */

struct pattern_paint {
    const struct cg_pattern *pattern;
    struct cg_image *cell;
    CGAffineTransform inv;                     /* device -> pattern */
    CGSize phase;
    CGFloat alpha;
};

static void shade_pattern(const struct cg_paint *paint, CGFloat x, CGFloat y, CGFloat out[4]) {
    const struct pattern_paint *pp = paint->info;
    const struct cg_pattern *p = pp->pattern;
    CGPoint u = cg_apply(pp->inv, (CGPoint){x - pp->phase.width, y - pp->phase.height});
    CGFloat px = u.x - p->bounds.origin.x, py = u.y - p->bounds.origin.y;
    px -= floor(px / p->xstep) * p->xstep;
    py -= floor(py / p->ystep) * p->ystep;
    out[0] = out[1] = out[2] = out[3] = 0;
    if (px >= p->bounds.size.width || py >= p->bounds.size.height) return;
    cg_image_sample(pp->cell, px / p->bounds.size.width * pp->cell->width,
                    (1 - py / p->bounds.size.height) * pp->cell->height, false, false, out);
    for (int i = 0; i < 4; i++) out[i] *= pp->alpha;
}

static struct cg_image *pattern_cell(struct cg_pattern *p, const CGFloat rgba[4]) {
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    pthread_mutex_lock(&lock);
    struct cg_image *cell = p->coloured ? cg_retain(p->cell) : NULL;
    pthread_mutex_unlock(&lock);
    if (cell) return cell;
    CGFloat w = ceil(p->bounds.size.width * hypot(p->matrix.a, p->matrix.b));
    CGFloat h = ceil(p->bounds.size.height * hypot(p->matrix.c, p->matrix.d));
    w = w < 1 ? 1 : w > 4096 ? 4096 : w;
    h = h < 1 ? 1 : h > 4096 ? 4096 : h;
    CGContextRef c = cg_bitmap_context(NULL, (size_t)w, (size_t)h, 8, 0, cg_space_rgb(), 1 /* premultiplied last */, NULL, NULL);
    if (!c) return NULL;
    CGFloat sx = w / p->bounds.size.width, sy = h / p->bounds.size.height;
    c->gs->ctm = (CGAffineTransform){sx, 0, 0, sy, -p->bounds.origin.x * sx, -p->bounds.origin.y * sy};
    if (!p->coloured) {
        cg_context_set_rgba(c->gs->fill, rgba[0], rgba[1], rgba[2], 1);
        cg_context_set_rgba(c->gs->stroke, rgba[0], rgba[1], rgba[2], 1);
    }
    p->draw(p->info, c);
    cell = cg_image_from_surface(&c->bitmap, c->space, c->bitmap_info);
    cg_release(c);
    pthread_mutex_lock(&lock);
    if (p->coloured && !p->cell) p->cell = cg_retain(cell);
    pthread_mutex_unlock(&lock);
    return cell;
}

/* What fills or strokes: the pattern if there is one (pp keeps its cell,
 * for pattern_done), else the colour. */
static struct cg_paint paint_for(CGContextRef c, struct cg_pattern *p, const CGFloat rgba[4], struct pattern_paint *pp) {
    *pp = (struct pattern_paint){0};
    if (p && (pp->cell = pattern_cell(p, rgba))) {
        pp->pattern = p;
        pp->inv = cg_invert(p->matrix);
        pp->phase = c->gs->pattern_phase;
        pp->alpha = rgba[3];
        return (struct cg_paint){{0}, shade_pattern, pp, true};
    }
    return (struct cg_paint){{rgba[0], rgba[1], rgba[2], rgba[3]}, NULL, NULL, false};
}
static void pattern_done(struct pattern_paint *pp) { cg_release(pp->cell); }

/* Fill a device-space path. */
void cg_context_fill(CGContextRef c, const struct cg_path *p, bool eo, const struct cg_paint *paint) {
    if (c->pdf) { pdf_out_shade(c, p, eo, paint); return; }
    struct cg_target t = cg_context_target(c);
    cg_fill_path(&t, p, eo, paint);
}

/* The stroke of a device-space path, computed in user space. */
static void stroke_outline(CGContextRef c, const struct cg_path *p, struct cg_polys *out) {
    CGAffineTransform inv = cg_invert(c->gs->ctm);
    struct cg_path *user = cg_path_new();
    if (!user) return;
    cg_path_append(user, p, &inv);
    CGFloat tol = 0.2 / ctm_scale(c);
    struct cg_polys flat = {0};
    cg_flatten(user, tol, &flat);
    struct cg_stroke_style st = {c->gs->line_width, c->gs->miter_limit, c->gs->cap, c->gs->join,
                                 c->gs->dashes, c->gs->dash_count, c->gs->dash_phase};
    /* A zero width draws a hairline: one device pixel. */
    if (st.width == 0) st.width = 1 / ctm_scale(c);
    cg_stroke(&flat, &st, tol, out);
    cg_polys_transform(out, c->gs->ctm);
    cg_polys_free(&flat);
    cg_release(user);
}

static void stroke_path(CGContextRef c, const struct cg_path *p) {
    struct cg_polys outline = {0};
    stroke_outline(c, p, &outline);
    struct pattern_paint pp;
    struct cg_paint paint = paint_for(c, c->gs->stroke_pattern, c->gs->stroke, &pp);
    struct cg_target t = cg_context_target(c);
    cg_fill_polys(&t, &outline, false, &paint);
    pattern_done(&pp);
    cg_polys_free(&outline);
}

static struct cg_paint fill_paint(CGContextRef c, struct pattern_paint *pp) {
    return paint_for(c, c->gs->fill_pattern, c->gs->fill, pp);
}

void cg_context_fill_path(void *ctx, const struct cg_path *user_path) {
    CGContextRef c = ctx;
    if (!c || !user_path) return;
    struct cg_path *dev = cg_path_new();
    if (!dev) return;
    cg_path_append(dev, user_path, &c->gs->ctm);
    if (c->pdf) { pdf_out_path(c, dev, PDF_FILL); cg_release(dev); return; }
    CGRect box = cg_path_bounds(dev, true);
    if (cg_style_begin(c, &box)) {
        cg_context_fill_path(c, user_path);
        d_CGContextEndTransparencyLayer(c);
        cg_release(dev);
        return;
    }
    struct pattern_paint pp;
    struct cg_paint paint = fill_paint(c, &pp);
    cg_context_fill(c, dev, false, &paint);
    pattern_done(&pp);
    cg_release(dev);
}

bool cg_context_text_target(void *ctx, struct cg_target *out_t, CGAffineTransform *out_ctm, CGFloat out_fill[4]) {
    CGContextRef c = ctx;
    if (!c || !c->target || !c->target->data) return false;
    if (!c->pdf && cg_style_reach(c->gs)) return false; /* the outlines are filled, together */
    *out_t = cg_context_target(c);
    *out_ctm = c->gs->ctm;
    for (int i = 0; i < 4; i++) out_fill[i] = c->gs->fill[i];
    return true;
}

void d_CGContextDrawPath(CGContextRef c, int mode) {
    if (!c) return;
    if (c->pdf) {
        pdf_out_path(c, c->path, (mode != MODE_STROKE ? PDF_FILL : 0) | (mode >= MODE_STROKE ? PDF_STROKE : 0) |
                                     (mode == MODE_EOFILL || mode == MODE_EOFILL_STROKE ? PDF_EVEN_ODD : 0));
        cg_path_clear(c->path);
        return;
    }
    CGRect box = cg_path_bounds(c->path, true);
    if (cg_style_begin(c, mode == MODE_FILL || mode == MODE_EOFILL ? &box : NULL)) {
        d_CGContextDrawPath(c, mode);
        d_CGContextEndTransparencyLayer(c);
        return;
    }
    if (mode != MODE_STROKE) {
        struct pattern_paint pp;
        struct cg_paint paint = fill_paint(c, &pp);
        cg_context_fill(c, c->path, mode == MODE_EOFILL || mode == MODE_EOFILL_STROKE, &paint);
        pattern_done(&pp);
    }
    if (mode == MODE_STROKE || mode == MODE_FILL_STROKE || mode == MODE_EOFILL_STROKE) stroke_path(c, c->path);
    cg_path_clear(c->path);
}
DX_FN(CGContextDrawPath);
static void d_CGContextFillPath(CGContextRef c) { d_CGContextDrawPath(c, MODE_FILL); }
DX_FN(CGContextFillPath);
static void d_CGContextEOFillPath(CGContextRef c) { d_CGContextDrawPath(c, MODE_EOFILL); }
DX_FN(CGContextEOFillPath);
static void d_CGContextStrokePath(CGContextRef c) { d_CGContextDrawPath(c, MODE_STROKE); }
DX_FN(CGContextStrokePath);

static void with_temp_path(CGContextRef c, void (*build)(struct cg_path *, const void *, const CGAffineTransform *),
                           const void *arg, int mode) {
    struct cg_path *saved = c->path, *tmp = cg_path_new();
    if (!tmp) return;
    build(tmp, arg, &c->gs->ctm);
    c->path = tmp;
    d_CGContextDrawPath(c, mode);
    c->path = saved;
    cg_release(tmp);
}

static void build_rect(struct cg_path *p, const void *r, const CGAffineTransform *t) { cg_path_rect(p, *(const CGRect *)r, t); }
static void build_ellipse(struct cg_path *p, const void *r, const CGAffineTransform *t) { cg_path_ellipse(p, *(const CGRect *)r, t); }

static void d_CGContextFillRect(CGContextRef c, CGRect r) { if (c) with_temp_path(c, build_rect, &r, MODE_FILL); }
DX_FN(CGContextFillRect);
static void d_CGContextFillRects(CGContextRef c, const CGRect *r, size_t n) {
    for (size_t i = 0; c && r && i < n; i++) with_temp_path(c, build_rect, &r[i], MODE_FILL);
}
DX_FN(CGContextFillRects);
static void d_CGContextStrokeRect(CGContextRef c, CGRect r) { if (c) with_temp_path(c, build_rect, &r, MODE_STROKE); }
DX_FN(CGContextStrokeRect);
static void d_CGContextStrokeRectWithWidth(CGContextRef c, CGRect r, CGFloat w) {
    if (!c) return;
    CGFloat old = c->gs->line_width;
    c->gs->line_width = w;
    with_temp_path(c, build_rect, &r, MODE_STROKE);
    c->gs->line_width = old;
}
DX_FN(CGContextStrokeRectWithWidth);
static void d_CGContextFillEllipseInRect(CGContextRef c, CGRect r) { if (c) with_temp_path(c, build_ellipse, &r, MODE_FILL); }
DX_FN(CGContextFillEllipseInRect);
static void d_CGContextStrokeEllipseInRect(CGContextRef c, CGRect r) { if (c) with_temp_path(c, build_ellipse, &r, MODE_STROKE); }
DX_FN(CGContextStrokeEllipseInRect);

static void d_CGContextStrokeLineSegments(CGContextRef c, const CGPoint *p, size_t n) {
    if (!c || !p) return;
    struct cg_path *saved = c->path, *tmp = cg_path_new();
    if (!tmp) return;
    for (size_t i = 0; i + 1 < n; i += 2) {
        cg_path_move(tmp, cg_apply(c->gs->ctm, p[i]));
        cg_path_line(tmp, cg_apply(c->gs->ctm, p[i + 1]));
    }
    c->path = tmp;
    d_CGContextDrawPath(c, MODE_STROKE);
    c->path = saved;
    cg_release(tmp);
}
DX_FN(CGContextStrokeLineSegments);

/* Clear: paint transparent with the copy rule (clip still applies). */
static void d_CGContextClearRect(CGContextRef c, CGRect r) {
    if (!c) return;
    int blend = c->gs->blend;
    CGFloat alpha = c->gs->alpha;
    c->gs->blend = CG_BLEND_CLEAR;
    c->gs->alpha = 1;
    with_temp_path(c, build_rect, &r, MODE_FILL);
    c->gs->blend = blend;
    c->gs->alpha = alpha;
}
DX_FN(CGContextClearRect);

static void d_CGContextReplacePathWithStrokedPath(CGContextRef c) {
    if (!c) return;
    struct cg_polys outline = {0};
    stroke_outline(c, c->path, &outline);
    cg_path_clear(c->path);
    for (int i = 0; i < outline.count; i++) {
        for (int k = 0; k < outline.poly[i].count; k++) {
            if (k == 0) cg_path_move(c->path, outline.poly[i].pt[0]);
            else cg_path_line(c->path, outline.poly[i].pt[k]);
        }
        cg_path_close(c->path);
    }
    cg_polys_free(&outline);
}
DX_FN(CGContextReplacePathWithStrokedPath);

static bool d_CGContextPathContainsPoint(CGContextRef c, CGPoint p, int mode) {
    if (!c) return false;
    CGPoint d = cg_apply(c->gs->ctm, p);
    if (mode == MODE_STROKE) {
        struct cg_polys outline = {0};
        stroke_outline(c, c->path, &outline);
        int wind = 0;
        for (int i = 0; i < outline.count; i++)
            for (int k = 0; k < outline.poly[i].count; k++) {
                CGPoint a = outline.poly[i].pt[k], b = outline.poly[i].pt[(k + 1) % outline.poly[i].count];
                if ((a.y <= d.y) != (b.y <= d.y) && a.x + (d.y - a.y) * (b.x - a.x) / (b.y - a.y) > d.x)
                    wind += b.y > a.y ? 1 : -1;
            }
        cg_polys_free(&outline);
        return wind != 0;
    }
    struct cg_polys polys = {0};
    cg_flatten(c->path, 0.2, &polys);
    int wind = 0;
    for (int i = 0; i < polys.count; i++)
        for (int k = 0; k < polys.poly[i].count; k++) {
            CGPoint a = polys.poly[i].pt[k], b = polys.poly[i].pt[(k + 1) % polys.poly[i].count];
            if ((a.y <= d.y) != (b.y <= d.y) && a.x + (d.y - a.y) * (b.x - a.x) / (b.y - a.y) > d.x)
                wind += b.y > a.y ? 1 : -1;
        }
    cg_polys_free(&polys);
    bool eo = mode == MODE_EOFILL || mode == MODE_EOFILL_STROKE;
    return eo ? (wind & 1) : wind != 0;
}
DX_FN(CGContextPathContainsPoint);

/* ---- gradients ---------------------------------------------------------------------------------- */

enum { EXTEND_BEFORE = 1, EXTEND_AFTER = 2 };

struct gradient_paint {
    const struct cg_gradient *g;
    CGAffineTransform inv;
    CGPoint p0, p1;
    CGFloat r0, r1;
    int options;
    bool radial;
};

static void shade_gradient(const struct cg_paint *paint, CGFloat x, CGFloat y, CGFloat out[4]) {
    const struct gradient_paint *gp = paint->info;
    CGPoint u = cg_apply(gp->inv, (CGPoint){x, y});
    CGFloat t;
    if (!gp->radial) {
        CGFloat dx = gp->p1.x - gp->p0.x, dy = gp->p1.y - gp->p0.y, len2 = dx * dx + dy * dy;
        t = len2 > 0 ? ((u.x - gp->p0.x) * dx + (u.y - gp->p0.y) * dy) / len2 : 0;
    } else {
        /* The largest t with |u - c(t)| = r(t) and r(t) >= 0, where
         * c(t) = p0 + t (p1 - p0) and r(t) = r0 + t (r1 - r0). */
        CGFloat cdx = gp->p1.x - gp->p0.x, cdy = gp->p1.y - gp->p0.y, dr = gp->r1 - gp->r0;
        CGFloat pdx = u.x - gp->p0.x, pdy = u.y - gp->p0.y;
        CGFloat a = cdx * cdx + cdy * cdy - dr * dr;
        CGFloat b = pdx * cdx + pdy * cdy + gp->r0 * dr;
        CGFloat cc = pdx * pdx + pdy * pdy - gp->r0 * gp->r0;
        if (fabs(a) < 1e-12) {
            if (fabs(b) < 1e-12) { out[3] = 0; out[0] = out[1] = out[2] = 0; return; }
            t = cc / (2 * b);
            if (gp->r0 + t * dr < 0) { out[0] = out[1] = out[2] = out[3] = 0; return; }
        } else {
            CGFloat disc = b * b - a * cc;
            if (disc < 0) { out[0] = out[1] = out[2] = out[3] = 0; return; }
            CGFloat s = sqrt(disc), t1 = (b + s) / a, t2 = (b - s) / a;
            t = fmax(t1, t2);
            if (gp->r0 + t * dr < 0) t = fmin(t1, t2);
            if (gp->r0 + t * dr < 0) { out[0] = out[1] = out[2] = out[3] = 0; return; }
        }
    }
    if ((t < 0 && !(gp->options & EXTEND_BEFORE)) || (t > 1 && !(gp->options & EXTEND_AFTER))) {
        out[0] = out[1] = out[2] = out[3] = 0;
        return;
    }
    cg_gradient_at(gp->g, t < 0 ? 0 : t > 1 ? 1 : t, out);
}

static void draw_gradient(CGContextRef c, struct gradient_paint *gp) {
    if (cg_style_begin(c, NULL)) {
        draw_gradient(c, gp);
        d_CGContextEndTransparencyLayer(c);
        return;
    }
    struct cg_target t = cg_context_target(c);
    if (!t.surface || !t.surface->data) return;
    size_t w = t.surface->width, h = t.surface->height;
    size_t lr0 = 0, lr1 = h, lc0 = 0, lc1 = w;
    if (t.surface->bounded) {
        if (t.surface->by0 > lr0) lr0 = t.surface->by0;
        if (t.surface->by1 < lr1) lr1 = t.surface->by1;
        if (t.surface->bx0 > lc0) lc0 = t.surface->bx0;
        if (t.surface->bx1 < lc1) lc1 = t.surface->bx1;
    }
    if (t.clip) {
        if (t.clip->y0 > lr0) lr0 = t.clip->y0;
        if (t.clip->y1 < lr1) lr1 = t.clip->y1;
        if (t.clip->x0 > lc0) lc0 = t.clip->x0;
        if (t.clip->x1 < lc1) lc1 = t.clip->x1;
    }
    if (lc0 >= lc1 || lr0 >= lr1) return;
    struct cg_paint paint = {{0, 0, 0, 0}, shade_gradient, gp, false};
    /* Shade directly over the active clip/bounds without allocating a full-surface
     * polygon or polluting the global fill cache under fill_lock. */
    for (size_t row = lr0; row < lr1; row++) {
        CGFloat y = (CGFloat)h - ((CGFloat)row + 0.5);
        for (size_t x = lc0; x < lc1; x++) {
            if (t.clip && t.clip->data[row * w + x] == 0) continue;
            CGFloat col[4], premul[4];
            shade_gradient(&paint, (CGFloat)x + 0.5, y, col);
            for (int k = 0; k < 3; k++) premul[k] = col[k] * col[3];
            premul[3] = col[3];
            cg_blend_pixel(&t, x, row, premul, 1.0);
        }
    }
}

void d_CGContextDrawLinearGradient(CGContextRef c, const struct cg_gradient *g, CGPoint p0, CGPoint p1, uint32_t options) {
    if (!c || !g) return;
    if (c->pdf) { pdf_out_gradient(c, g, false, p0, 0, p1, 0, (int)options); return; }
    struct gradient_paint gp = {g, cg_invert(c->gs->ctm), p0, p1, 0, 0, (int)options, false};
    draw_gradient(c, &gp);
}
DX_FN(CGContextDrawLinearGradient);

void d_CGContextDrawRadialGradient(CGContextRef c, const struct cg_gradient *g, CGPoint p0, CGFloat r0,
                                   CGPoint p1, CGFloat r1, uint32_t options) {
    if (!c || !g) return;
    if (c->pdf) { pdf_out_gradient(c, g, true, p0, r0, p1, r1, (int)options); return; }
    struct gradient_paint gp = {g, cg_invert(c->gs->ctm), p0, p1, r0, r1, (int)options, true};
    draw_gradient(c, &gp);
}
DX_FN(CGContextDrawRadialGradient);

/* ---- glyphs in the context's font ---- */

/* Drawn from the text position on, which moves past them. Positions and
 * advances are in text space. */
static void show_glyphs(CGContextRef c, const uint16_t *glyphs, const CGSize *advances, size_t n) {
    if (!c || !c->gs->font || !glyphs || !n) return;
    void *(*sized)(const void *, CGFloat, const CGAffineTransform *, const void *) = dx_registry_lookup("_CTFontCreateWithGraphicsFont");
    double (*measure)(const void *, int, const uint16_t *, CGSize *, long) = dx_registry_lookup("_CTFontGetAdvancesForGlyphs");
    void (*draw)(const void *, const uint16_t *, const CGPoint *, size_t, CGContextRef) = dx_registry_lookup("_CTFontDrawGlyphs");
    CGPoint *at = malloc(n * sizeof *at);
    CGSize *own = malloc(n * sizeof *own);
    void *font = sized(c->gs->font, c->gs->font_size, NULL, NULL);
    if (at && own && font) {
        if (!advances) measure(font, 0, glyphs, own, (long)n);
        CGPoint pen = {0, 0};
        for (size_t i = 0; i < n; i++) {
            at[i] = pen;
            pen.x += advances ? advances[i].width : own[i].width + c->gs->character_spacing;
            pen.y += advances ? advances[i].height : 0;
        }
        draw(font, glyphs, at, n, c);
        pen = cg_apply(c->gs->text_matrix, pen);
        c->gs->text_matrix.tx = pen.x;
        c->gs->text_matrix.ty = pen.y;
    }
    cg_release(font);
    free(own);
    free(at);
}
static void d_CGContextShowGlyphs(CGContextRef c, const uint16_t *glyphs, size_t n) { show_glyphs(c, glyphs, NULL, n); }
DX_FN(CGContextShowGlyphs);
static void d_CGContextShowGlyphsWithAdvances(CGContextRef c, const uint16_t *glyphs, const CGSize *advances, size_t n) {
    show_glyphs(c, glyphs, advances, n);
}
DX_FN(CGContextShowGlyphsWithAdvances);
static void d_CGContextShowGlyphsAtPoint(CGContextRef c, CGFloat x, CGFloat y, const uint16_t *glyphs, size_t n) {
    d_CGContextSetTextPosition(c, x, y);
    show_glyphs(c, glyphs, NULL, n);
}
DX_FN(CGContextShowGlyphsAtPoint);
/* Each where it is told to be, in text space; the text position stays. */
static void d_CGContextShowGlyphsAtPositions(CGContextRef c, const uint16_t *glyphs, const CGPoint *at, size_t n) {
    if (!c || !c->gs->font || !glyphs || !at || !n) return;
    void *(*sized)(const void *, CGFloat, const CGAffineTransform *, const void *) = dx_registry_lookup("_CTFontCreateWithGraphicsFont");
    void (*draw)(const void *, const uint16_t *, const CGPoint *, size_t, CGContextRef) = dx_registry_lookup("_CTFontDrawGlyphs");
    void *font = sized(c->gs->font, c->gs->font_size, NULL, NULL);
    if (font) draw(font, glyphs, at, n, c);
    cg_release(font);
}
DX_FN(CGContextShowGlyphsAtPositions);
