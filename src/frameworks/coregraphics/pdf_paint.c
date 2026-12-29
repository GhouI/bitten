/* CGPDFContext: what drawing writes on a page. */
#include <stdlib.h>
#include <string.h>

#include "pdf_write.h"

/* An object made once and used again: an image, a pattern in one colour and
 * phase, or a state of opacity and blending. */
struct pdf_made {
    struct pdf_made *next;
    const void *of;                       /* retained, or NULL for a state */
    CGFloat with[6];
    int object;
};
static int made_before(const struct pdf_output *o, const void *of, const CGFloat with[6]) {
    for (const struct pdf_made *m = o->made; m; m = m->next) if (m->of == of && !memcmp(m->with, with, sizeof m->with)) return m->object;
    return 0;
}
static int remember(struct pdf_output *o, const void *of, const CGFloat with[6], int object) {
    struct pdf_made *m = calloc(1, sizeof *m);
    if (!m) return object;
    m->next = o->made, m->of = cg_retain(of), m->object = object;
    memcpy(m->with, with, sizeof m->with);
    o->made = m;
    return object;
}
void pdf_out_free_made(struct pdf_output *o) {
    while (o->made) {
        struct pdf_made *m = o->made;
        o->made = m->next;
        cg_release(m->of);
        free(m);
    }
}

/* ---- the graphics state ---- */

/* Nothing is drawn between pages. */
static struct pdf_text *operators(CGContextRef c) { return c->pdf->sink && !c->pdf->closed ? &c->pdf->sink->text : NULL; }

void pdf_out_saved(CGContextRef c) {
    struct pdf_text *t = operators(c);
    c->gs->pdf.saved_in = t ? c->pdf->sink->id : 0;
    if (t) pdf_print(t, "q\n");
}
/* What was saved outside a form cannot be restored from in it. */
void pdf_out_restoring(CGContextRef c) {
    struct pdf_text *t = operators(c);
    if (t && c->gs->pdf.saved_in == c->pdf->sink->id) pdf_print(t, "Q\n");
}
static CGFloat unit(CGFloat v) { return v > 0 ? fmin(v, 1) : 0; }

/* What the operators so far have set is not known in another stream. */
static void arrive(CGContextRef c) {
    if (c->gs->pdf.shown_in == c->pdf->sink->id) return;
    c->gs->pdf.shown_in = c->pdf->sink->id;
    c->gs->pdf.state = 0;
    c->gs->pdf.fill_shown = c->gs->pdf.stroke_shown = false;
}
void pdf_out_state(CGContextRef c, CGFloat fill_alpha, CGFloat stroke_alpha) {
    static const char *const modes[] = {"Normal", "Multiply", "Screen", "Overlay", "Darken", "Lighten", "ColorDodge", "ColorBurn", "SoftLight",
                                        "HardLight", "Difference", "Exclusion", "Hue", "Saturation", "Color", "Luminosity"};
    struct pdf_output *o = c->pdf;
    int blend = c->gs->blend >= 0 && c->gs->blend < 16 ? c->gs->blend : 0;       /* the format has no others */
    CGFloat with[6] = {unit(fill_alpha), unit(stroke_alpha), blend};
    arrive(c);
    int object = made_before(o, NULL, with);
    if (!object) {
        struct pdf_text t = {0};
        object = remember(o, NULL, with, pdf_out_object(o));
        pdf_print(&t, "<</Type /ExtGState /ca "), pdf_reals(&t, 1, with);
        pdf_print(&t, "/CA "), pdf_reals(&t, 1, with + 1);
        pdf_print(&t, "/BM /%s>>", modes[blend]);
        pdf_out_write(o, object, &t);
        pdf_out_resource(o, PDF_STATE, object);
        free(t.bytes);
    }
    if (c->gs->pdf.state == object) return;
    c->gs->pdf.state = object;
    pdf_print(&o->sink->text, "/O%d gs\n", object);
}

/* A form with a group of its own, from the operators in t, which it frees. */
static int group_form(struct pdf_output *o, struct pdf_text *t, CGRect box, const char *space) {
    struct pdf_text d = {0};
    int object = pdf_out_object(o);
    pdf_print(&d, "/Type /XObject /Subtype /Form /Resources 3 0 R /Group <</S /Transparency /I true /CS /%s>> /BBox ", space);
    pdf_box(&d, box);
    pdf_out_stream(o, object, d.bytes, t->bytes, t->n);
    pdf_out_resource(o, PDF_XOBJECT, object);
    free(d.bytes), free(t->bytes);
    return object;
}
/* A soft mask as light as what t paints, within the one there is. */
static void mask_by(CGContextRef c, struct pdf_text *t) {
    struct pdf_output *o = c->pdf;
    struct pdf_text all = {0}, d = {0};
    if (c->gs->pdf.soft_mask) pdf_print(&all, "/O%d gs\n", c->gs->pdf.soft_mask);
    pdf_put(&all, t->bytes, t->n);
    free(t->bytes);
    int form = group_form(o, &all, o->sink->box, "DeviceGray"), object = pdf_out_object(o);
    pdf_print(&d, "<</Type /ExtGState /SMask <</Type /Mask /S /Luminosity /G %d 0 R>>>>", form);
    pdf_out_write(o, object, &d);
    pdf_out_resource(o, PDF_STATE, object);
    free(d.bytes);
    c->gs->pdf.soft_mask = object;
    pdf_print(&o->sink->text, "/O%d gs\n", object);
}

/* ---- paths ---- */

static void put_path(struct pdf_text *t, const struct cg_path *p, const CGAffineTransform *m) {
    CGPoint at = {0, 0}, start = {0, 0};
    for (int i = 0; i < p->count; i++) {
        const struct cg_el *e = &p->el[i];
        CGPoint q[3];
        int n = e->type == CG_CLOSE ? 0 : e->type == CG_CURVE ? 3 : e->type == CG_QUAD ? 2 : 1;
        for (int k = 0; k < n; k++) q[k] = m ? cg_apply(*m, e->p[k]) : e->p[k];
        if (e->type == CG_QUAD) {
            CGPoint k = q[0], end = q[1];
            q[0] = (CGPoint){at.x + (k.x - at.x) * 2 / 3, at.y + (k.y - at.y) * 2 / 3};
            q[1] = (CGPoint){end.x + (k.x - end.x) * 2 / 3, end.y + (k.y - end.y) * 2 / 3};
            q[2] = end;
            n = 3;
        }
        if (n) at = q[n - 1], pdf_reals(t, 2 * n, &q[0].x);
        else at = start;
        if (e->type == CG_MOVE) start = at;
        pdf_print(t, "%s\n", e->type == CG_MOVE ? "m" : e->type == CG_LINE ? "l" : n ? "c" : "h");
    }
}

static int pattern_object(CGContextRef c, struct cg_pattern *p, const CGFloat rgba[4]);
static void show_colour(CGContextRef c, bool stroke) {
    struct gstate *g = c->gs;
    struct pdf_text *t = &c->pdf->sink->text;
    struct cg_pattern *p = stroke ? g->stroke_pattern : g->fill_pattern;
    const CGFloat *rgba = stroke ? g->stroke : g->fill;
    CGFloat *shown = stroke ? g->pdf.stroke : g->pdf.fill;
    bool *is = stroke ? &g->pdf.stroke_shown : &g->pdf.fill_shown;
    arrive(c);
    if (p) {
        int object = pattern_object(c, p, rgba);
        *is = false;
        pdf_print(t, stroke ? "/Pattern CS /O%d SCN\n" : "/Pattern cs /O%d scn\n", object);
        return;
    }
    if (*is && !memcmp(shown, rgba, 3 * sizeof *shown)) return;
    *is = true;
    memcpy(shown, rgba, 3 * sizeof *shown);
    CGFloat v[3] = {unit(rgba[0]), unit(rgba[1]), unit(rgba[2])};
    pdf_reals(t, 3, v);
    pdf_print(t, stroke ? "RG\n" : "rg\n");
}

void pdf_out_path(CGContextRef c, const struct cg_path *p, int how) {
    struct pdf_text *t = operators(c);
    struct gstate *g = c->gs;
    if (!t || !p->count || g->blend == CG_BLEND_CLEAR) return;                 /* a page has nothing to clear to */
    pdf_out_state(c, g->fill[3] * g->alpha, g->stroke[3] * g->alpha);
    if (how & PDF_FILL) {
        show_colour(c, false);
        put_path(t, p, NULL);
        pdf_print(t, how & PDF_EVEN_ODD ? "f*\n" : "f\n");
    }
    if (how & PDF_STROKE && g->ctm.a * g->ctm.d - g->ctm.b * g->ctm.c != 0) {
        CGAffineTransform back = cg_invert(g->ctm);
        show_colour(c, true);
        pdf_print(t, "q ");
        pdf_matrix(t, g->ctm);
        pdf_print(t, "cm ");
        pdf_reals(t, 1, &g->line_width);
        pdf_print(t, "w %d J %d j ", g->cap, g->join);
        CGFloat miter = fmax(g->miter_limit, 1);
        pdf_reals(t, 1, &miter);
        pdf_print(t, "M ");
        if (g->dash_count) {
            pdf_print(t, "[");
            pdf_reals(t, g->dash_count, g->dashes);
            pdf_print(t, "] ");
            pdf_reals(t, 1, &g->dash_phase);
            pdf_print(t, "d");
        }
        pdf_print(t, "\n");
        put_path(t, p, &back);
        pdf_print(t, "S Q\n");
    }
}

static CGRect common(CGRect a, CGRect b) {
    CGFloat x0 = fmax(a.origin.x, b.origin.x), x1 = fmin(a.origin.x + a.size.width, b.origin.x + b.size.width);
    CGFloat y0 = fmax(a.origin.y, b.origin.y), y1 = fmin(a.origin.y + a.size.height, b.origin.y + b.size.height);
    return x1 > x0 && y1 > y0 ? (CGRect){{x0, y0}, {x1 - x0, y1 - y0}} : (CGRect){{x0, y0}, {0, 0}};
}
void pdf_out_clip(CGContextRef c, const struct cg_path *p, bool even_odd) {
    struct pdf_text *t = operators(c);
    if (!t) return;
    c->gs->pdf.clip = common(c->gs->pdf.clip, p->count ? cg_path_bounds(p, false) : (CGRect){{0, 0}, {0, 0}});
    if (p->count) put_path(t, p, NULL);
    else pdf_print(t, "0 0 0 0 re\n");
    pdf_print(t, even_odd ? "W* n\n" : "W n\n");
}

/* ---- images ---- */

enum plane { COLOURS, ALPHA, LIGHT };
static int plane_object(struct pdf_output *o, const struct cg_image *image, enum plane which, int soft) {
    size_t n = image->width * image->height, parts = which == COLOURS ? 3 : 1;
    uint8_t *out = malloc(n * parts + 1);
    if (!out) return 0;
    for (size_t i = 0; i < n; i++) {
        const uint8_t *p = image->rgba + 4 * i;
        if (which == ALPHA) out[i] = p[3];
        else if (which == LIGHT) out[i] = (uint8_t)(0.2126 * p[0] + 0.7152 * p[1] + 0.0722 * p[2] + 0.5);
        else for (int k = 0; k < 3; k++) out[3 * i + (size_t)k] = p[3] && p[3] < 255 ? (uint8_t)fmin((p[k] * 255 + p[3] / 2) / p[3], 255) : p[k];
    }
    struct pdf_text d = {0};
    pdf_print(&d, "/Type /XObject /Subtype /Image /Width %zu /Height %zu /BitsPerComponent 8 /ColorSpace /%s%s", image->width, image->height,
              which == COLOURS ? "DeviceRGB" : "DeviceGray", image->interpolate ? " /Interpolate true" : "");
    if (soft) pdf_print(&d, " /SMask %d 0 R", soft);
    int object = pdf_out_object(o);
    pdf_out_stream(o, object, d.bytes, out, n * parts);
    pdf_out_resource(o, PDF_XOBJECT, object);
    free(d.bytes), free(out);
    return object;
}
static int image_object(CGContextRef c, const struct cg_image *image) {
    struct pdf_output *o = c->pdf;
    CGFloat with[6] = {0};
    if (image->is_mask) for (int i = 0; i < 3; i++) with[i] = c->gs->fill[i];
    int object = made_before(o, image, with);
    if (object || !image->rgba || !image->width || !image->height) return object;
    bool clear = image->is_mask;
    for (size_t i = 0; i < image->width * image->height && !clear; i++) clear = image->rgba[4 * i + 3] < 255;
    int soft = clear ? plane_object(o, image, ALPHA, 0) : 0;
    if (image->is_mask) {                                       /* one pixel of the colour, under the mask */
        uint8_t pixel[4] = {0, 0, 0, 255};
        for (int i = 0; i < 3; i++) pixel[i] = (uint8_t)(unit(c->gs->fill[i]) * 255 + 0.5);
        struct cg_image one = {.width = 1, .height = 1, .rgba = pixel};
        object = plane_object(o, &one, COLOURS, soft);
    } else object = plane_object(o, image, COLOURS, soft);
    return remember(o, image, with, object);
}
static CGAffineTransform placed(CGRect r, CGAffineTransform ctm) {
    return cg_concat((CGAffineTransform){r.size.width, 0, 0, r.size.height, r.origin.x, r.origin.y}, ctm);
}
static void put_image(struct pdf_text *t, int object, CGAffineTransform where) {
    pdf_print(t, "q ");
    pdf_matrix(t, where);
    pdf_print(t, "cm /O%d Do Q\n", object);
}

void pdf_out_clip_mask(CGContextRef c, CGRect r, const struct cg_image *mask) {
    if (!operators(c)) return;
    uint32_t alpha = mask->bitmap_info & 0x1f;
    int object = mask->rgba && mask->width && mask->height
                     ? plane_object(c->pdf, mask, mask->is_mask || (alpha >= 1 && alpha <= 4) || alpha == 7 ? ALPHA : LIGHT, 0) : 0;
    struct pdf_text t = {0};
    if (object) put_image(&t, object, placed(r, c->gs->ctm));
    mask_by(c, &t);
    c->gs->pdf.clip = common(c->gs->pdf.clip, cg_rect_apply(r, c->gs->ctm));
}

static int pattern_of(struct pdf_output *o, struct pdf_text *t, CGRect box, CGFloat xstep, CGFloat ystep, CGAffineTransform m) {
    struct pdf_text d = {0};
    int object = pdf_out_object(o);
    pdf_print(&d, "/Type /Pattern /PatternType 1 /PaintType 1 /TilingType 1 /Resources 3 0 R /BBox ");
    pdf_box(&d, box);
    pdf_print(&d, " /XStep "), pdf_reals(&d, 1, &xstep);
    pdf_print(&d, "/YStep "), pdf_reals(&d, 1, &ystep);
    pdf_print(&d, "/Matrix ["), pdf_matrix(&d, m), pdf_print(&d, "]");
    pdf_out_stream(o, object, d.bytes, t->bytes, t->n);
    pdf_out_resource(o, PDF_PATTERN, object);
    free(d.bytes), free(t->bytes);
    return object;
}
static int pattern_object(CGContextRef c, struct cg_pattern *p, const CGFloat rgba[4]) {
    struct pdf_output *o = c->pdf;
    CGFloat with[6] = {c->gs->pattern_phase.width, c->gs->pattern_phase.height, -1};
    if (!p->coloured) with[2] = rgba[0], with[3] = rgba[1], with[4] = rgba[2];
    int object = made_before(o, p, with);
    if (object) return object;
    struct gstate *outer = c->gs, *own = cg_gstate_new();
    struct cg_path *path = c->path, *none = cg_path_new();
    struct layer *layers = c->layers;
    if (!own || !none || !pdf_out_push(o, p->bounds)) { if (own) cg_gstate_free(own); cg_release(none); return 0; }
    if (!p->coloured) memcpy(own->fill, rgba, 3 * sizeof *rgba), memcpy(own->stroke, rgba, 3 * sizeof *rgba);
    own->pdf.clip = p->bounds;
    c->gs = own, c->path = none, c->layers = NULL;
    p->draw(p->info, c);
    while (c->layers) pdf_out_end_layer(c);
    while (c->gs->next) d_CGContextRestoreGState(c);
    cg_gstate_free(c->gs);
    cg_release(none);
    c->gs = outer, c->path = path, c->layers = layers;
    struct pdf_text t = pdf_out_pop(o);
    CGAffineTransform m = cg_concat(p->matrix, (CGAffineTransform){1, 0, 0, 1, with[0], with[1]});
    return remember(o, p, with, pattern_of(o, &t, p->bounds, p->xstep, p->ystep, m));
}

void pdf_out_image(CGContextRef c, CGRect r, const struct cg_image *image, bool tile) {
    struct pdf_text *t = operators(c);
    struct gstate *g = c->gs;
    if (!t) return;
    if (image->is_mask && g->fill_pattern) {
        struct cg_path *all = cg_path_new();
        cg_path_rect(all, g->pdf.clip, NULL);
        d_CGContextSaveGState(c);
        pdf_out_clip_mask(c, r, image);
        pdf_out_path(c, all, PDF_FILL);
        d_CGContextRestoreGState(c);
        cg_release(all);
        return;
    }
    int object = image_object(c, image);
    if (!object) return;
    CGFloat alpha = g->alpha * (image->is_mask ? g->fill[3] : 1);
    pdf_out_state(c, alpha, alpha);
    if (!tile) { put_image(t, object, placed(r, g->ctm)); return; }
    struct pdf_text cell = {0};
    put_image(&cell, object, placed(r, CG_IDENTITY));
    int pattern = pattern_of(c->pdf, &cell, r, r.size.width, r.size.height, g->ctm);
    CGFloat v[4] = {g->pdf.clip.origin.x, g->pdf.clip.origin.y, g->pdf.clip.size.width, g->pdf.clip.size.height};
    pdf_print(t, "q /Pattern cs /O%d scn ", pattern);
    pdf_reals(t, 4, v);
    pdf_print(t, "re f Q\n");
}

/* A paint known only point by point, as an image at two pixels a point. */
void pdf_out_shade(CGContextRef c, const struct cg_path *p, bool even_odd, const struct cg_paint *paint) {
    struct pdf_text *t = operators(c);
    if (!t || !p->count || !paint->shade) return;
    CGRect box = common(c->gs->pdf.clip, cg_path_bounds(p, false));
    if (box.size.width <= 0 || box.size.height <= 0) return;
    size_t w = (size_t)fmin(ceil(box.size.width * 2), 2048), h = (size_t)fmin(ceil(box.size.height * 2), 2048);
    uint8_t *rgba = malloc(w * h * 4);
    for (size_t y = 0; rgba && y < h; y++)
        for (size_t x = 0; x < w; x++) {
            CGFloat out[4];
            paint->shade(paint, box.origin.x + ((CGFloat)x + 0.5) / (CGFloat)w * box.size.width,
                         box.origin.y + (1 - ((CGFloat)y + 0.5) / (CGFloat)h) * box.size.height, out);
            for (int k = 0; k < 4; k++) rgba[(y * w + x) * 4 + (size_t)k] = (uint8_t)(unit(out[k] * (k < 3 && !paint->premultiplied ? out[3] : 1)) * 255 + 0.5);
        }
    struct cg_image image = {.width = w, .height = h, .rgba = rgba, .interpolate = true};
    int soft = rgba ? plane_object(c->pdf, &image, ALPHA, 0) : 0, object = soft ? plane_object(c->pdf, &image, COLOURS, soft) : 0;
    free(rgba);
    if (!object) return;
    pdf_out_state(c, c->gs->alpha, c->gs->alpha);
    pdf_print(t, "q\n");
    put_path(t, p, NULL);
    pdf_print(t, even_odd ? "W* n\n" : "W n\n");
    put_image(t, object, placed(box, CG_IDENTITY));
    pdf_print(t, "Q\n");
}

/* ---- gradients ---- */

static int shading_object(struct pdf_output *o, const struct cg_gradient *g, bool radial, const CGFloat *places, int options, bool alpha) {
    enum { STEPS = 1024 };
    uint8_t samples[STEPS * 3];
    size_t parts = alpha ? 1 : 3;
    for (size_t i = 0; i < STEPS; i++) {
        CGFloat out[4];
        cg_gradient_at(g, (CGFloat)i / (STEPS - 1), out);
        for (size_t k = 0; k < parts; k++) samples[i * parts + k] = (uint8_t)(unit(out[alpha ? 3 : k]) * 255 + 0.5);
    }
    struct pdf_text d = {0};
    int function = pdf_out_object(o), object = pdf_out_object(o);
    pdf_print(&d, "/FunctionType 0 /Domain [0 1] /Range [%s] /Size [%d] /BitsPerSample 8", alpha ? "0 1" : "0 1 0 1 0 1", STEPS);
    pdf_out_stream(o, function, d.bytes, samples, STEPS * parts);
    d.n = 0;
    pdf_print(&d, "<</ShadingType %d /ColorSpace /%s /Function %d 0 R /Extend [%s %s] /Coords [", radial ? 3 : 2, alpha ? "DeviceGray" : "DeviceRGB",
              function, options & 1 ? "true" : "false", options & 2 ? "true" : "false");
    pdf_reals(&d, radial ? 6 : 4, places);
    pdf_print(&d, "]>>");
    pdf_out_write(o, object, &d);
    pdf_out_resource(o, PDF_SHADING, object);
    free(d.bytes);
    return object;
}
void pdf_out_gradient(CGContextRef c, const struct cg_gradient *g, bool radial, CGPoint p0, CGFloat r0, CGPoint p1, CGFloat r1, int options) {
    struct pdf_text *t = operators(c);
    if (!t) return;
    CGFloat line[4] = {p0.x, p0.y, p1.x, p1.y}, circles[6] = {p0.x, p0.y, r0, p1.x, p1.y, r1};
    const CGFloat *places = radial ? circles : line;
    bool clear = false;
    for (int i = 0; i < g->count; i++) clear |= g->rgba[i][3] < 1;
    pdf_out_state(c, c->gs->alpha, c->gs->alpha);
    d_CGContextSaveGState(c);
    if (clear) {
        struct pdf_text mask = {0};
        int object = shading_object(c->pdf, g, radial, places, options, true);
        pdf_matrix(&mask, c->gs->ctm);
        pdf_print(&mask, "cm /O%d sh\n", object);
        mask_by(c, &mask);
    }
    int object = shading_object(c->pdf, g, radial, places, options, false);
    pdf_matrix(t, c->gs->ctm);
    pdf_print(t, "cm /O%d sh\n", object);
    d_CGContextRestoreGState(c);
}

/* ---- layers, and pages of other files ---- */

void pdf_out_begin_layer(CGContextRef c) {
    struct layer *l = calloc(1, sizeof *l);
    if (!l) return;
    l->alpha = c->gs->alpha, l->blend = c->gs->blend;
    l->next = c->layers;
    c->layers = l;
    if (operators(c)) pdf_out_push(c->pdf, c->pdf->sink->box);
    d_CGContextSaveGState(c);
    c->gs->alpha = 1;
    c->gs->blend = CG_BLEND_NORMAL;
    c->gs->pdf.soft_mask = 0;
}
void pdf_out_end_layer(CGContextRef c) {
    struct layer *l = c->layers;
    struct pdf_output *o = c->pdf;
    d_CGContextRestoreGState(c);
    c->layers = l->next;
    if (operators(c) && o->sink->outer) {
        CGRect box = o->sink->box;
        struct pdf_text t = pdf_out_pop(o);
        int object = group_form(o, &t, box, "DeviceRGB"), blend = c->gs->blend;
        c->gs->blend = l->blend;
        pdf_out_state(c, l->alpha, l->alpha);
        c->gs->blend = blend;
        pdf_print(&o->sink->text, "/O%d Do\n", object);
    }
    free(l);
}

void pdf_out_page(CGContextRef c, const struct pdf_page *page) {
    struct pdf_text *t = operators(c);
    int object = t ? pdf_out_page_form(c->pdf, page) : 0;
    if (!object) return;
    pdf_out_state(c, c->gs->alpha, c->gs->alpha);
    /* A page starts from the format's own state. */
    pdf_print(t, "q 0 g 0 G 1 w 0 J 0 j 10 M [] 0 d ");
    pdf_matrix(t, c->gs->ctm);
    pdf_print(t, "cm /O%d Do Q\n", object);
}

/* ---- glyphs: the font's part is in pdf_embed.c ---- */

int pdf_out_use_glyphs(struct pdf_output *o, const struct ttf *face, const uint16_t *glyphs, size_t n);
int pdf_out_glyph_code(const struct ttf *face, uint16_t glyph);
bool cg_pdf_glyphs(void *ctx, const struct ttf *face, CGAffineTransform em, const uint16_t *glyphs, const CGPoint *at, size_t n, CGAffineTransform tm) {
    CGContextRef c = ctx;
    if (!c->pdf) return false;
    struct pdf_text *t = operators(c);
    if (!t) return true;
    int font = pdf_out_use_glyphs(c->pdf, face, glyphs, n);
    if (!font) return false;
    pdf_out_state(c, c->gs->fill[3] * c->gs->alpha, c->gs->stroke[3] * c->gs->alpha);
    show_colour(c, false);
    pdf_print(t, "BT /O%d 1 Tf\n", font);
    for (size_t i = 0; i < n; i++) {
        CGPoint p = at ? at[i] : (CGPoint){0, 0};
        pdf_matrix(t, cg_concat(cg_concat(cg_concat(em, (CGAffineTransform){1, 0, 0, 1, p.x, p.y}), tm), c->gs->ctm));
        pdf_print(t, "Tm <%04X> Tj\n", pdf_out_glyph_code(face, glyphs[i]));
    }
    pdf_print(t, "ET\n");
    return true;
}
