/* Drawing a PDF page: its content stream, operator by operator, on a
 * CGContext. The graphics state of the context is the page's; what the
 * context has no word for (colour spaces, fonts, soft masks) is kept beside
 * it. Overprint, halftones, transfer functions and knockout groups are not
 * told apart from ordinary painting. */
#include <string.h>

#include "pdf_draw.h"

struct paint_source {
    struct pdf_space *space;
    double c[PDF_COMPONENTS];
    struct pdf_object pattern;            /* or PDF_NULL */
};
struct state {
    struct paint_source fill, stroke;
    double fill_alpha, stroke_alpha;
    struct cg_mask *soft;                 /* a soft mask, over everything painted */
    const struct pdf_font *font;
    double size, character, word, scale, leading, rise;
    int mode;
    struct state *next;
};
struct interpreter {
    CGContextRef c;
    const struct pdf_dictionary *resources;
    struct state *s;
    CGAffineTransform base;               /* the space patterns are placed in */
    CGAffineTransform text, line;
    struct cg_path *text_clip;
    int clip_next;                        /* 1 W, 2 W*, at the next path's end */
    int depth, hidden, marks;             /* levels of streams; marked content not shown, and how deep it began */
    bool colourless;                      /* a stencil's glyph or tile: colours are not its own */
};
enum { DEEPEST = 24 };

static void run(struct interpreter *in, const uint8_t *text, size_t n, const struct pdf_dictionary *resources, struct pdf_document *doc);

/* ---- state ---- */

static struct pdf_space *copy_space(const struct interpreter *in, struct pdf_object o) {
    struct pdf_space *s = pdf_space_open(o, in->resources);
    return s ? s : pdf_space_device(1);
}
static void drop_state(struct state *s) {
    cg_mask_release(s->soft);
    free(s);
}
/* Spaces are kept until the drawing ends: states share them. */
struct kept { struct kept *next; struct pdf_space *space; };
static _Thread_local struct kept *kept_spaces;
static struct pdf_space *keep(struct pdf_space *s) {
    struct kept *k = s ? malloc(sizeof *k) : NULL;
    if (k) *k = (struct kept){kept_spaces, s}, kept_spaces = k;
    return s;
}

static void save(struct interpreter *in) {
    struct state *s = malloc(sizeof *s);
    if (!s) return;
    *s = *in->s;
    s->next = in->s;
    cg_mask_retain(s->soft);
    in->s = s;
    d_CGContextSaveGState(in->c);
}
static void restore(struct interpreter *in, const struct state *floor) {
    if (in->s == floor || !in->s->next) return;
    struct state *s = in->s;
    in->s = s->next;
    drop_state(s);
    d_CGContextRestoreGState(in->c);
}

static void show_colour(struct interpreter *in, bool stroke) {
    struct paint_source *p = stroke ? &in->s->stroke : &in->s->fill;
    CGFloat *to = stroke ? in->c->gs->stroke : in->c->gs->fill;
    struct cg_pattern **pattern = stroke ? &in->c->gs->stroke_pattern : &in->c->gs->fill_pattern;
    double rgb[3] = {0};
    const struct pdf_space *space = pdf_space_is_pattern(p->space) ? pdf_space_under(p->space) : p->space;
    if (in->colourless) memcpy(rgb, to, sizeof rgb);
    else if (space) pdf_space_rgb(space, p->c, rgb);
    if (!in->colourless) cg_release(*pattern), *pattern = NULL;
    cg_context_set_rgba(to, rgb[0], rgb[1], rgb[2], stroke ? in->s->stroke_alpha : in->s->fill_alpha);
}
static void set_space(struct interpreter *in, bool stroke, struct pdf_space *space) {
    struct paint_source *p = stroke ? &in->s->stroke : &in->s->fill;
    p->space = keep(space);
    p->pattern.type = PDF_NULL;
    pdf_space_initial(space, p->c);
    show_colour(in, stroke);
}
static void set_device(struct interpreter *in, bool stroke, int components, const double *v, int n) {
    struct paint_source *p = stroke ? &in->s->stroke : &in->s->fill;
    if (n < components) return;
    set_space(in, stroke, pdf_space_device(components));
    memcpy(p->c, v + n - components, (size_t)components * sizeof *v);
    show_colour(in, stroke);
}

/* The clip with the soft mask in it, while something is painted. */
static struct cg_mask *under_mask(struct interpreter *in) {
    struct cg_mask *clip = in->c->gs->clip, *soft = in->s->soft;
    if (!soft || soft->width != in->c->target->width || soft->height != in->c->target->height) return NULL;
    struct cg_mask *m = cg_mask_new(soft->width, soft->height, 0);
    if (!m) return NULL;
    m->x0 = clip ? clip->x0 : 0, m->x1 = clip ? clip->x1 : m->width, m->y0 = clip ? clip->y0 : 0, m->y1 = clip ? clip->y1 : m->height;
    for (size_t y = m->y0; y < m->y1; y++)
        for (size_t x = m->x0; x < m->x1; x++) {
            size_t i = y * m->width + x;
            m->data[i] = clip ? (uint8_t)((clip->data[i] * soft->data[i] + 127) / 255) : soft->data[i];
        }
    in->c->gs->clip = m;
    return clip ? clip : (struct cg_mask *)-1;
}
static void after_mask(struct interpreter *in, struct cg_mask *was) {
    if (!was) return;
    cg_mask_release(in->c->gs->clip);
    in->c->gs->clip = was == (struct cg_mask *)-1 ? NULL : was;
}

/* ---- patterns ---- */

struct tile {
    const struct pdf_stream *stream;
    struct pdf_document *doc;
    CGAffineTransform base;
    int depth;
    bool colourless;
};
static void draw_tile(void *info, void *context) {
    struct tile *t = info;
    CGContextRef c = context;
    struct state s = {.fill_alpha = 1, .stroke_alpha = 1, .scale = 1};
    struct interpreter in = {.text = CG_IDENTITY, .line = CG_IDENTITY, .c = c, .s = &s, .base = c->gs->ctm, .depth = t->depth + 1, .colourless = t->colourless};
    size_t n;
    enum pdf_format format;
    s.fill.space = keep(pdf_space_device(1)), s.stroke.space = keep(pdf_space_device(1));
    s.fill.pattern.type = s.stroke.pattern.type = PDF_NULL;
    uint8_t *text = pdf_stream_bytes(t->stream, &n, &format);
    if (text) run(&in, text, n, pdf_get_dictionary(t->stream->dictionary, "Resources"), t->doc);
    free(text);
}
static void free_tile(void *info) { free(info); }

static struct cg_pattern *tiling(struct interpreter *in, const struct pdf_stream *stream) {
    const struct pdf_dictionary *d = stream->dictionary;
    CGRect box;
    if (!pdf_get_rect(d, "BBox", &box) || in->depth > DEEPEST) return NULL;
    struct tile *t = malloc(sizeof *t);
    if (!t) return NULL;
    bool colourless = pdf_get_number(d, "PaintType", 1) == 2;
    *t = (struct tile){stream, stream->doc, in->base, in->depth, colourless};
    struct { unsigned version; void (*draw)(void *, void *); void (*release)(void *); } calls = {0, draw_tile, free_tile};
    struct cg_pattern *(*create)(void *, CGRect, CGAffineTransform, CGFloat, CGFloat, int, bool, const void *) = dx_registry_lookup("_CGPatternCreate");
    struct cg_pattern *p = create(t, box, cg_concat(pdf_get_matrix(d, "Matrix"), in->base), pdf_get_number(d, "XStep", 0),
                                  pdf_get_number(d, "YStep", 0), 0, !colourless, &calls);
    if (!p) free(t);
    return p;
}

static CGRect visible(const struct interpreter *in) {
    const struct cg_mask *k = in->c->gs->clip;
    double h = (double)in->c->target->height;
    if (!in->c->target->data) return (CGRect){{-1000, -1000}, {3000, 3000}};
    if (!k) return (CGRect){{0, 0}, {(double)in->c->target->width, h}};
    return (CGRect){{(double)k->x0, h - (double)k->y1}, {(double)(k->x1 - k->x0), (double)(k->y1 - k->y0)}};
}

/* Paints a device path with a shading pattern. */
static bool with_shading(struct interpreter *in, const struct cg_path *path, struct pdf_object pattern, bool even_odd, double alpha) {
    const struct pdf_dictionary *d = pattern.type == PDF_DICTIONARY ? pattern.dictionary : NULL;
    if (!d || pdf_get_number(d, "PatternType", 0) != 2) return false;
    struct pdf_shade *s = pdf_shade_open(pdf_get(d, "Shading"), in->resources, cg_concat(pdf_get_matrix(d, "Matrix"), in->base), visible(in), true);
    if (!s) return true;
    struct cg_paint paint = pdf_shade_paint(s, alpha);
    cg_context_fill(in->c, path, even_odd, &paint);
    pdf_shade_free(s);
    return true;
}

/* ---- painting ---- */

/* Fills and strokes a path of the device's space. */
static void paint_path(struct interpreter *in, const struct cg_path *path, bool fill, bool even_odd, bool stroke) {
    if (in->hidden || !path->count) return;
    struct cg_mask *was = under_mask(in);
    struct cg_path *current = in->c->path;
    for (int part = 0; part < 2; part++) {
        if (part ? !stroke : !fill) continue;
        struct paint_source *p = part ? &in->s->stroke : &in->s->fill;
        struct cg_pattern **slot = part ? &in->c->gs->stroke_pattern : &in->c->gs->fill_pattern;
        struct cg_path *shape = cg_path_new();
        cg_path_append(shape, path, NULL);
        bool special = p->pattern.type != PDF_NULL && !in->colourless;
        in->c->path = shape;
        if (special && p->pattern.type == PDF_DICTIONARY) {
            void (*outline)(CGContextRef) = part ? dx_registry_lookup("_CGContextReplacePathWithStrokedPath") : NULL;
            if (outline) outline(in->c);
            with_shading(in, shape, p->pattern, !part && even_odd, part ? in->s->stroke_alpha : in->s->fill_alpha);
        } else {
            if (special) cg_release(*slot), *slot = tiling(in, p->pattern.stream);
            if (!special || *slot) d_CGContextDrawPath(in->c, part ? 2 : even_odd ? 1 : 0);
        }
        in->c->path = current;
        cg_release(shape);
    }
    after_mask(in, was);
}
static void end_path(struct interpreter *in, bool fill, bool even_odd, bool stroke) {
    if (fill || stroke) paint_path(in, in->c->path, fill, even_odd, stroke);
    if (in->clip_next == 1) d_CGContextClip(in->c);
    else if (in->clip_next == 2) d_CGContextEOClip(in->c);
    in->clip_next = 0;
    cg_path_clear(in->c->path);
}

static void draw_image(struct interpreter *in, const struct pdf_stream *stream) {
    if (in->hidden) return;
    struct cg_image *image = pdf_image_open(stream, in->resources);
    if (!image) return;
    struct cg_mask *own = in->s->soft;
    if (pdf_get(stream->dictionary, "SMask").type == PDF_STREAM) in->s->soft = NULL;       /* it goes in the other's place */
    struct cg_mask *was = under_mask(in);
    in->s->soft = own;
    CGFloat alpha = in->c->gs->alpha;
    if (image->is_mask && in->s->fill.pattern.type != PDF_NULL && !in->colourless) {
        /* a pattern seen through a stencil */
        CGRect unit = {{0, 0}, {1, 1}};
        d_CGContextSaveGState(in->c);
        d_CGContextClipToMask(in->c, unit, image);
        struct cg_path *square = cg_path_new();
        cg_path_rect(square, unit, &in->c->gs->ctm);
        struct cg_mask *soft = in->s->soft;
        in->s->soft = NULL;                                     /* already in the clip */
        paint_path(in, square, true, false, false);
        in->s->soft = soft;
        cg_release(square);
        d_CGContextRestoreGState(in->c);
    } else {
        if (!image->is_mask) in->c->gs->alpha *= in->s->fill_alpha;
        d_CGContextDrawImage(in->c, (CGRect){{0, 0}, {1, 1}}, image);
    }
    in->c->gs->alpha = alpha;
    after_mask(in, was);
    cg_release(image);
}

/* ---- forms and groups ---- */

static int blend_mode(struct pdf_object o);

/* The stream in its own space, clipped to its box. */
static void run_form(struct interpreter *in, const struct pdf_stream *form) {
    size_t n;
    enum pdf_format format;
    CGRect box;
    uint8_t *text = in->depth < DEEPEST ? pdf_stream_bytes(form, &n, &format) : NULL;
    if (!text) return;
    const struct pdf_dictionary *outer = in->resources, *own = pdf_get_dictionary(form->dictionary, "Resources");
    CGAffineTransform t = in->text, line = in->line, base = in->base;
    struct cg_path *path = in->c->path;
    save(in);
    in->c->path = cg_path_new();
    in->c->gs->ctm = cg_concat(pdf_get_matrix(form->dictionary, "Matrix"), in->c->gs->ctm);
    in->base = in->c->gs->ctm;                                  /* a pattern's matrix is to the form's space */
    if (pdf_get_rect(form->dictionary, "BBox", &box)) {
        cg_path_rect(in->c->path, box, &in->c->gs->ctm);
        d_CGContextClip(in->c);
    }
    in->depth++;
    run(in, text, n, own ? own : outer, form->doc);
    in->depth--;
    cg_release(in->c->path);
    in->c->path = path;
    restore(in, NULL);
    in->resources = outer, in->text = t, in->line = line, in->base = base;
    free(text);
}
static void plain_state(struct interpreter *in) {
    in->s->fill_alpha = in->s->stroke_alpha = 1;
    cg_mask_release(in->s->soft);
    in->s->soft = NULL;
    in->c->gs->blend = CG_BLEND_NORMAL;
    show_colour(in, false), show_colour(in, true);
}
/* Whether a group has to be painted by itself first: when it is isolated,
 * and something in it blends with what is under it. */
static bool blends_inside(const struct pdf_dictionary *group, const struct pdf_dictionary *resources, int depth) {
    struct pdf_object alone = pdf_get(group, "I");
    if (depth == 0 && !(alone.type == PDF_BOOLEAN && alone.boolean)) return false;
    const struct pdf_dictionary *states = pdf_get_dictionary(resources, "ExtGState"), *forms = pdf_get_dictionary(resources, "XObject");
    for (size_t i = 0; states && i < states->count; i++) {
        struct pdf_object s = pdf_resolve(states->doc, states->entries[i].value);
        if (s.type == PDF_DICTIONARY && blend_mode(pdf_get(s.dictionary, "BM")) != CG_BLEND_NORMAL) return true;
    }
    for (size_t i = 0; forms && depth < 4 && i < forms->count; i++) {
        struct pdf_object f = pdf_resolve(forms->doc, forms->entries[i].value);
        if (f.type == PDF_STREAM && blends_inside(NULL, pdf_get_dictionary(f.stream->dictionary, "Resources"), depth + 1)) return true;
    }
    return false;
}
static void draw_form(struct interpreter *in, const struct pdf_stream *form) {
    if (in->hidden) return;
    const struct pdf_dictionary *group_entry = pdf_get_dictionary(form->dictionary, "Group");
    const char *group = pdf_get_name(group_entry, "S");
    bool apart = group && !strcmp(group, "Transparency") &&
                 (in->s->fill_alpha < 1 || in->s->soft || in->c->gs->blend != CG_BLEND_NORMAL ||
                  blends_inside(group_entry, pdf_get_dictionary(form->dictionary, "Resources"), 0));
    if (!apart) { run_form(in, form); return; }
    struct cg_mask *was = under_mask(in);
    CGFloat alpha = in->c->gs->alpha;
    in->c->gs->alpha *= in->s->fill_alpha;
    d_CGContextBeginTransparencyLayer(in->c, NULL);
    save(in);
    plain_state(in);
    run_form(in, form);
    restore(in, NULL);
    d_CGContextEndTransparencyLayer(in->c);
    in->c->gs->alpha = alpha;
    after_mask(in, was);
}

/* The mask a group makes for the whole of the target, by how light or how
 * opaque it is there. */
static void set_soft_mask(struct interpreter *in, const struct pdf_dictionary *d) {
    cg_mask_release(in->s->soft);
    in->s->soft = NULL;
    struct pdf_object group = pdf_get(d, "G");
    if (!d || group.type != PDF_STREAM || !in->c->target->data || in->depth > DEEPEST) return;
    const char *kind = pdf_get_name(d, "S");
    bool light = kind && !strcmp(kind, "Luminosity");
    size_t w = in->c->target->width, h = in->c->target->height;
    CGContextRef c = cg_bitmap_context(NULL, w, h, 8, 0, cg_space_rgb(), 1, NULL, NULL);
    if (!c) return;
    double back[3] = {0}, v[PDF_COMPONENTS];
    if (light) {
        struct pdf_space *space = pdf_space_open(pdf_get(pdf_get_dictionary(group.stream->dictionary, "Group"), "CS"), in->resources);
        if (space && pdf_numbers(pdf_get_array(d, "BC"), v, PDF_COMPONENTS) >= (size_t)pdf_space_components(space)) pdf_space_rgb(space, v, back);
        pdf_space_free(space);
    }
    struct state s = {.fill_alpha = 1, .stroke_alpha = 1, .scale = 1};
    struct interpreter other = {.text = CG_IDENTITY, .line = CG_IDENTITY, .c = c, .resources = in->resources, .s = &s, .base = in->base, .depth = in->depth + 1};
    c->gs->ctm = in->c->gs->ctm;
    s.fill.space = keep(pdf_space_device(1)), s.stroke.space = keep(pdf_space_device(1));
    s.fill.pattern.type = s.stroke.pattern.type = PDF_NULL;
    run_form(&other, group.stream);
    struct pdf_object transfer = pdf_get(d, "TR");
    struct pdf_function *f = transfer.type == PDF_DICTIONARY || transfer.type == PDF_STREAM ? pdf_function_open(transfer) : NULL;
    uint8_t table[256];
    for (int i = 0; i < 256; i++) {
        double x = i / 255.0, y[PDF_COMPONENTS] = {x};
        if (f) pdf_function_eval(f, &x, y);
        table[i] = (uint8_t)(fmin(fmax(y[0], 0), 1) * 255 + 0.5);
    }
    pdf_function_free(f);
    struct cg_mask *m = cg_mask_new(w, h, 255);
    for (size_t y = 0; m && y < h; y++)
        for (size_t x = 0; x < w; x++) {
            const uint8_t *p = c->bitmap.data + y * c->bitmap.row_bytes + x * 4;
            double a = p[3] / 255.0, l = 0;
            static const double weight[3] = {0.3, 0.59, 0.11};
            for (int k = 0; k < 3; k++) l += weight[k] * (p[k] / 255.0 + back[k] * (1 - a));
            m->data[y * w + x] = table[light ? (int)(fmin(l, 1) * 255 + 0.5) : p[3]];
        }
    cg_release(c);
    in->s->soft = m;
}

static int blend_mode(struct pdf_object o) {
    static const char *const names[] = {"Normal", "Multiply", "Screen", "Overlay", "Darken", "Lighten", "ColorDodge", "ColorBurn", "SoftLight",
                                        "HardLight", "Difference", "Exclusion", "Hue", "Saturation", "Color", "Luminosity"};
    if (o.type == PDF_ARRAY) o = pdf_at(o.array, 0);
    for (int i = 0; o.type == PDF_NAME && i < 16; i++) if (!strcmp(o.name, names[i])) return i;
    return CG_BLEND_NORMAL;
}
static void set_dash(struct interpreter *in, const struct pdf_array *a, double phase) {
    double v[64], sum = 0;
    size_t n = pdf_numbers(a, v, 64);
    for (size_t i = 0; i < n; i++) sum += v[i];
    d_CGContextSetLineDash(in->c, phase, v, sum > 0 ? n : 0);
}
static void set_ext_state(struct interpreter *in, const struct pdf_dictionary *d) {
    struct gstate *g = in->c->gs;
    for (size_t i = 0; d && i < d->count; i++) {
        const char *key = d->entries[i].key;
        struct pdf_object o = pdf_resolve(d->doc, d->entries[i].value);
        double v = 0;
        bool number = pdf_number(o, &v);
        if (!strcmp(key, "LW") && number) g->line_width = v;
        else if (!strcmp(key, "LC") && number) g->cap = (int)v;
        else if (!strcmp(key, "LJ") && number) g->join = (int)v;
        else if (!strcmp(key, "ML") && number) g->miter_limit = v;
        else if (!strcmp(key, "D") && o.type == PDF_ARRAY) {
            struct pdf_object dash = pdf_at(o.array, 0);
            pdf_number(pdf_at(o.array, 1), &v);
            if (dash.type == PDF_ARRAY) set_dash(in, dash.array, v);
        } else if (!strcmp(key, "ca") && number) in->s->fill_alpha = fmin(fmax(v, 0), 1), g->fill[3] = in->s->fill_alpha;
        else if (!strcmp(key, "CA") && number) in->s->stroke_alpha = fmin(fmax(v, 0), 1), g->stroke[3] = in->s->stroke_alpha;
        else if (!strcmp(key, "BM")) g->blend = blend_mode(o);
        else if (!strcmp(key, "SMask")) set_soft_mask(in, o.type == PDF_DICTIONARY ? o.dictionary : NULL);
        else if (!strcmp(key, "Font") && o.type == PDF_ARRAY) {
            struct pdf_object font = pdf_at(o.array, 0);
            if (font.type == PDF_DICTIONARY) in->s->font = pdf_font_open(font.dictionary);
            pdf_number(pdf_at(o.array, 1), &in->s->size);
        }
    }
}

/* ---- text ---- */

static void show(struct interpreter *in, const struct pdf_string *text) {
    const struct state *s = in->s;
    if (!s->font) return;
    struct cg_path *path = cg_path_new();
    bool vertical = pdf_font_vertical(s->font);
    for (size_t i = 0; path && i < text->length;) {
        struct pdf_glyph g = pdf_font_next(s->font, text->bytes + i, text->length - i);
        CGAffineTransform place = {s->size * s->scale, 0, 0, s->size, 0, s->rise};
        if (vertical) place = cg_concat((CGAffineTransform){1, 0, 0, 1, -g.width / 2000, -0.88}, place);
        place = cg_concat(cg_concat(place, in->text), in->c->gs->ctm);
        CGAffineTransform own;
        struct pdf_dictionary *resources;
        const struct pdf_stream *procedure = pdf_font_procedure(s->font, g.code, &own, &resources);
        if (procedure && s->mode != 3 && in->depth < DEEPEST) {
            size_t n;
            enum pdf_format format;
            uint8_t *body = pdf_stream_bytes(procedure, &n, &format);
            const struct pdf_dictionary *outer = in->resources;
            CGAffineTransform t = in->text, line = in->line;
            bool colourless = in->colourless;
            struct cg_path *current = in->c->path;
            save(in);
            in->c->path = cg_path_new();
            in->c->gs->ctm = cg_concat(own, place);
            in->depth++;
            if (body) run(in, body, n, resources ? resources : outer, procedure->doc);
            in->depth--;
            cg_release(in->c->path);
            in->c->path = current;
            restore(in, NULL);
            in->resources = outer, in->text = t, in->line = line, in->colourless = colourless;
            s = in->s;
            free(body);
        } else if (!procedure) pdf_font_outline(s->font, g.code, &place, path);
        double by = (vertical ? -1000 : g.width) / 1000 * s->size + s->character + (g.bytes == 1 && g.code == ' ' ? s->word : 0);
        in->text = cg_concat((CGAffineTransform){1, 0, 0, 1, vertical ? 0 : by * s->scale, vertical ? by : 0}, in->text);
        i += (size_t)g.bytes;
    }
    int mode = s->mode & 3;
    if (path && s->mode != 7) paint_path(in, path, mode == 0 || mode == 2, false, mode == 1 || mode == 2);
    if (path && s->mode >= 4) {
        if (!in->text_clip) in->text_clip = cg_path_new();
        cg_path_append(in->text_clip, path, NULL);
    }
    cg_release(path);
}
static void show_all(struct interpreter *in, const struct pdf_array *a) {
    for (size_t i = 0; i < a->count; i++) {
        struct pdf_object o = pdf_at(a, i);
        double v;
        if (o.type == PDF_STRING) show(in, o.string);
        else if (pdf_number(o, &v)) {
            double by = -v / 1000 * in->s->size;
            bool vertical = in->s->font && pdf_font_vertical(in->s->font);
            in->text = cg_concat((CGAffineTransform){1, 0, 0, 1, vertical ? 0 : by * in->s->scale, vertical ? by : 0}, in->text);
        }
    }
}
static void next_line(struct interpreter *in, double x, double y) {
    in->text = in->line = cg_concat((CGAffineTransform){1, 0, 0, 1, x, y}, in->line);
}

/* ---- inline images, and content that may be off ---- */

/* From after BI to after EI. */
static void inline_image(struct interpreter *in, struct pdf_lexer *l) {
    struct pdf_dictionary *d = pdf_alloc(l->arena, sizeof *d);
    d->doc = l->doc;
    for (;;) {
        struct pdf_object key = pdf_next(l);
        if (key.type == PDF_END) return;
        if (key.type == PDF_OPERATOR && !strcmp(key.name, "ID")) break;
        if (key.type != PDF_NAME) continue;
        pdf_set(l->arena, d, key.name, pdf_next(l));
    }
    if (l->end - l->at > 1 && l->at[0] == '\r' && l->at[1] == '\n') l->at++;
    if (l->at < l->end) l->at++;                                 /* one space */
    /* EI alone, with what follows still looking like content. */
    const uint8_t *p = l->at;
    for (; p + 2 < l->end; p++) {
        if (p[0] != 'E' || p[1] != 'I' || !(p == l->at || pdf_is_space(p[-1])) || !pdf_is_space(p[2])) continue;
        bool text = true;
        for (const uint8_t *q = p + 2; q < l->end && q < p + 12; q++) if (*q > 126 || (*q < 32 && !pdf_is_space(*q))) text = false;
        if (text) break;
    }
    if (p + 2 >= l->end) p = l->end - l->at >= 2 && !memcmp(l->end - 2, "EI", 2) ? l->end - 2 : l->end;
    struct pdf_stream s = {l->doc, d, l->at, (size_t)(p - l->at), 0, 0};
    l->at = p < l->end ? p + 2 : p;
    draw_image(in, &s);
}

static bool listed(const struct pdf_array *a, const struct pdf_dictionary *d) {
    for (size_t i = 0; a && i < a->count; i++) {
        struct pdf_object o = pdf_at(a, i);
        if (o.type == PDF_DICTIONARY && o.dictionary == d) return true;
    }
    return false;
}
/* Whether optional content is off, as the file opens. */
bool pdf_is_off(const struct pdf_dictionary *d) {
    if (!d || !d->doc) return false;
    const struct pdf_dictionary *usual = pdf_get_dictionary(pdf_get_dictionary(d->doc->catalog, "OCProperties"), "D");
    if (!usual) return false;
    const char *type = pdf_get_name(d, "Type"), *base = pdf_get_name(usual, "BaseState");
    bool off = base && !strcmp(base, "OFF");
    if (type && !strcmp(type, "OCMD")) {
        struct pdf_object groups = pdf_get(d, "OCGs");
        const char *policy = pdf_get_name(d, "P");
        if (groups.type == PDF_DICTIONARY) return pdf_is_off(groups.dictionary);
        if (groups.type != PDF_ARRAY || !groups.array->count) return false;
        size_t dark = 0;
        for (size_t i = 0; i < groups.array->count; i++) {
            struct pdf_object o = pdf_at(groups.array, i);
            dark += o.type == PDF_DICTIONARY && pdf_is_off(o.dictionary);
        }
        if (policy && !strcmp(policy, "AllOn")) return dark > 0;
        if (policy && !strcmp(policy, "AnyOff")) return dark == 0;
        if (policy && !strcmp(policy, "AllOff")) return dark < groups.array->count;
        return dark == groups.array->count;
    }
    if (off) return !listed(pdf_get_array(usual, "ON"), d);
    return listed(pdf_get_array(usual, "OFF"), d);
}

/* ---- operators ---- */

static struct pdf_object resource(const struct interpreter *in, const char *kind, struct pdf_object name) {
    if (name.type != PDF_NAME) return (struct pdf_object){PDF_NULL, {0}};
    return pdf_get(pdf_get_dictionary(in->resources, kind), name.name);
}
static void set_pattern_or_colour(struct interpreter *in, bool stroke, const struct pdf_object *o, int count, const double *v, int n) {
    struct paint_source *p = stroke ? &in->s->stroke : &in->s->fill;
    if (count && o[count - 1].type == PDF_NAME) {
        struct pdf_object pattern = resource(in, "Pattern", o[count - 1]);
        p->pattern = pattern.type == PDF_STREAM || pattern.type == PDF_DICTIONARY ? pattern : (struct pdf_object){PDF_NULL, {0}};
    } else p->pattern.type = PDF_NULL;
    for (int i = 0; i < n && i < PDF_COMPONENTS; i++) p->c[i] = v[i];
    show_colour(in, stroke);
}
static void draw_shading(struct interpreter *in, struct pdf_object o) {
    if (in->hidden) return;
    struct cg_mask *was = under_mask(in);
    CGRect all = visible(in);
    struct pdf_shade *s = pdf_shade_open(o, in->resources, in->c->gs->ctm, all, false);
    struct cg_path *p = cg_path_new();
    if (s && p) {
        struct cg_paint paint = pdf_shade_paint(s, in->s->fill_alpha);
        cg_path_rect(p, all, NULL);
        cg_context_fill(in->c, p, false, &paint);
    }
    cg_release(p);
    pdf_shade_free(s);
    after_mask(in, was);
}

static bool path_operator(struct interpreter *in, const char *op, const double *v, int n) {
    struct cg_path *path = in->c->path;
#define AT(i) cg_apply(in->c->gs->ctm, (CGPoint){v[i], v[(i) + 1]})
#define NEED(k) if (n < (k)) return true
    if (op[1] && strcmp(op, "re")) {
        if (!strcmp(op, "f*")) end_path(in, true, true, false);
        else if (!strcmp(op, "B*")) end_path(in, true, true, true);
        else if (!strcmp(op, "b*")) cg_path_close(path), end_path(in, true, true, true);
        else if (!strcmp(op, "W*")) in->clip_next = 2;
        else return false;
        return true;
    }
    switch (op[0]) {
    case 'm': NEED(2); cg_path_move(path, AT(0)); break;
    case 'l': NEED(2); if (path->has_current) cg_path_line(path, AT(0)); else cg_path_move(path, AT(0)); break;
    case 'c': NEED(6); if (!path->has_current) cg_path_move(path, AT(0)); cg_path_curve(path, AT(0), AT(2), AT(4)); break;
    case 'v': NEED(4); if (!path->has_current) cg_path_move(path, AT(0)); cg_path_curve(path, path->current, AT(0), AT(2)); break;
    case 'y': NEED(4); if (!path->has_current) cg_path_move(path, AT(0)); cg_path_curve(path, AT(0), AT(2), AT(2)); break;
    case 'h': cg_path_close(path); break;
    case 'r': NEED(4); cg_path_rect(path, (CGRect){{v[0], v[1]}, {v[2], v[3]}}, &in->c->gs->ctm); break;
    case 'S': end_path(in, false, false, true); break;
    case 's': cg_path_close(path), end_path(in, false, false, true); break;
    case 'f': case 'F': end_path(in, true, false, false); break;
    case 'B': end_path(in, true, false, true); break;
    case 'b': cg_path_close(path), end_path(in, true, false, true); break;
    case 'n': end_path(in, false, false, false); break;
    case 'W': in->clip_next = 1; break;
    default: return false;
    }
    return true;
}
#define NEED_NUMBERS(k) if (n < (k)) return
static void text_operator(struct interpreter *in, const char *op, const struct pdf_object *o, int count, const double *v, int n) {
    struct state *s = in->s;
    struct pdf_object last = count ? o[count - 1] : (struct pdf_object){PDF_NULL, {0}};
    switch (op[0] == 'T' ? op[1] : op[0]) {
    case 'c': NEED_NUMBERS(1); s->character = v[0]; break;
    case 'w': NEED_NUMBERS(1); s->word = v[0]; break;
    case 'z': NEED_NUMBERS(1); s->scale = v[0] / 100; break;
    case 'L': NEED_NUMBERS(1); s->leading = v[0]; break;
    case 's': NEED_NUMBERS(1); s->rise = v[0]; break;
    case 'r': NEED_NUMBERS(1); s->mode = v[0] >= 0 && v[0] <= 7 ? (int)v[0] : 0; break;
    case 'f': {
        NEED_NUMBERS(1);
        struct pdf_object font = resource(in, "Font", o[0]);
        s->font = font.type == PDF_DICTIONARY ? pdf_font_open(font.dictionary) : NULL;
        s->size = v[n - 1];
        break;
    }
    case 'd': NEED_NUMBERS(2); next_line(in, v[0], v[1]); break;
    case 'D': NEED_NUMBERS(2); s->leading = -v[1]; next_line(in, v[0], v[1]); break;
    case 'm': NEED_NUMBERS(6); in->text = in->line = (CGAffineTransform){v[0], v[1], v[2], v[3], v[4], v[5]}; break;
    case '*': next_line(in, 0, -s->leading); break;
    case 'j': if (last.type == PDF_STRING) show(in, last.string); break;
    case 'J': if (last.type == PDF_ARRAY) show_all(in, last.array); break;
    case '\'': case '"':
        if (op[0] == '"' && n >= 2) s->word = v[0], s->character = v[1];
        next_line(in, 0, -s->leading);
        if (last.type == PDF_STRING) show(in, last.string);
        break;
    default: break;
    }
}

static void operate(struct interpreter *in, const char *op, const struct pdf_object *o, int count, const struct state *floor) {
    struct gstate *g = in->c->gs;
    double v[PDF_COMPONENTS];
    int n = 0;
    for (int i = 0; i < count && n < PDF_COMPONENTS; i++) n += pdf_number(o[i], &v[n]);
    size_t length = strlen(op);
#define IS(word) (!strcmp(op, word))
    if ((op[0] == 'T' && length == 2) || IS("'") || IS("\"")) text_operator(in, op, o, count, v, n);
    else if (length <= 2 && path_operator(in, op, v, n)) return;
    else if (IS("q")) save(in);
    else if (IS("Q")) restore(in, floor);
    else if (IS("cm") && n >= 6) g->ctm = cg_concat((CGAffineTransform){v[0], v[1], v[2], v[3], v[4], v[5]}, g->ctm);
    else if (IS("w") && n) g->line_width = fabs(v[0]);
    else if (IS("J") && n) g->cap = (int)v[0];
    else if (IS("j") && n) g->join = (int)v[0];
    else if (IS("M") && n) g->miter_limit = v[0];
    else if (IS("d") && count >= 1 && o[0].type == PDF_ARRAY) set_dash(in, o[0].array, n ? v[n - 1] : 0);
    else if (IS("gs")) {
        struct pdf_object d = count ? resource(in, "ExtGState", o[0]) : (struct pdf_object){PDF_NULL, {0}};
        if (d.type == PDF_DICTIONARY) set_ext_state(in, d.dictionary);
    } else if (IS("BT")) in->text = in->line = CG_IDENTITY;
    else if (IS("ET")) {
        if (!in->text_clip) return;
        struct cg_path *path = in->c->path;
        in->c->path = in->text_clip;
        d_CGContextClip(in->c);
        in->c->path = path;
        cg_release(in->text_clip);
        in->text_clip = NULL;
    } else if (IS("Do") && count) {
        struct pdf_object x = resource(in, "XObject", o[0]);
        const char *kind = x.type == PDF_STREAM ? pdf_get_name(x.stream->dictionary, "Subtype") : NULL;
        if (!kind || pdf_is_off(pdf_get_dictionary(x.stream->dictionary, "OC"))) return;
        if (!strcmp(kind, "Image")) draw_image(in, x.stream);
        else if (!strcmp(kind, "Form")) draw_form(in, x.stream);
    } else if (IS("sh") && count) draw_shading(in, resource(in, "Shading", o[0]));
    else if (IS("BMC") || IS("BDC")) {
        struct pdf_object tag = count ? o[0] : (struct pdf_object){PDF_NULL, {0}}, what = count > 1 ? resource(in, "Properties", o[1]) : tag;
        if (!in->hidden && IS("BDC") && tag.type == PDF_NAME && !strcmp(tag.name, "OC") && what.type == PDF_DICTIONARY && pdf_is_off(what.dictionary))
            in->hidden = in->marks + 1;
        in->marks++;
    } else if (IS("EMC")) {
        if (in->marks) in->marks--;
        if (in->hidden > in->marks) in->hidden = 0;
    } else if (IS("d1")) in->colourless = true;
    else if (in->colourless) return;                             /* what is left sets colours */
    else if (IS("g")) set_device(in, false, 1, v, n);
    else if (IS("G")) set_device(in, true, 1, v, n);
    else if (IS("rg")) set_device(in, false, 3, v, n);
    else if (IS("RG")) set_device(in, true, 3, v, n);
    else if (IS("k")) set_device(in, false, 4, v, n);
    else if (IS("K")) set_device(in, true, 4, v, n);
    else if (IS("cs") && count) set_space(in, false, copy_space(in, o[0]));
    else if (IS("CS") && count) set_space(in, true, copy_space(in, o[0]));
    else if (IS("sc") || IS("scn")) set_pattern_or_colour(in, false, o, count, v, n);
    else if (IS("SC") || IS("SCN")) set_pattern_or_colour(in, true, o, count, v, n);
#undef IS
}

static void run(struct interpreter *in, const uint8_t *text, size_t n, const struct pdf_dictionary *resources, struct pdf_document *doc) {
    struct pdf_arena arena = {0};
    struct pdf_lexer l = {text, text + n, &arena, doc, false, 0};
    struct pdf_object operands[40], o;
    int count = 0, marks = in->marks;
    const struct state *floor = in->s;                           /* a stream cannot restore what it did not save */
    in->resources = resources;
    while (o = pdf_next(&l), o.type != PDF_END) {
        if (o.type != PDF_OPERATOR) {
            if (count == 40) memmove(operands, operands + 1, 39 * sizeof *operands), count--;
            operands[count++] = o;
            continue;
        }
        if (!strcmp(o.name, "BI")) inline_image(in, &l);
        else operate(in, o.name, operands, count, floor);
        count = 0;
    }
    while (in->s != floor) restore(in, floor);
    in->marks = marks;
    if (in->hidden > marks) in->hidden = 0;
    pdf_arena_free(&arena);
}

/* ---- pages ---- */

uint8_t *pdf_page_content(const struct pdf_dictionary *page, size_t *length) {
    struct pdf_object contents = pdf_get(page, "Contents");
    size_t parts = contents.type == PDF_ARRAY ? contents.array->count : 1;
    uint8_t *all = malloc(1);
    *length = 0;
    for (size_t i = 0; all && i < parts; i++) {
        struct pdf_object o = contents.type == PDF_ARRAY ? pdf_at(contents.array, i) : contents;
        size_t n;
        enum pdf_format format;
        uint8_t *text = o.type == PDF_STREAM ? pdf_stream_bytes(o.stream, &n, &format) : NULL;
        if (!text) continue;
        uint8_t *more = realloc(all, *length + n + 1);
        if (more) {
            all = more;
            memcpy(all + *length, text, n);
            *length += n;
            all[(*length)++] = '\n';
        }
        free(text);
    }
    return all;
}

/* Without its annotations, which are not part of its content. */
void pdf_draw_page(CGContextRef c, const struct pdf_page *page) {
    size_t n;
    uint8_t *text = pdf_page_content(page->dictionary, &n);
    struct pdf_object resources = pdf_inherited(page->dictionary, "Resources");
    struct kept *outer = kept_spaces;
    kept_spaces = NULL;
    d_CGContextSaveGState(c);
    struct gstate *g = c->gs;
    struct cg_path *path = c->path;
    c->path = cg_path_new();
    /* A page starts from the format's own state, on the context's alpha. */
    g->line_width = 1, g->miter_limit = 10, g->cap = g->join = 0;
    d_CGContextSetLineDash(c, 0, NULL, 0);
    struct state s = {.fill_alpha = 1, .stroke_alpha = 1, .scale = 1};
    s.fill.space = keep(pdf_space_device(1)), s.stroke.space = keep(pdf_space_device(1));
    s.fill.pattern.type = s.stroke.pattern.type = PDF_NULL;
    struct interpreter in = {.c = c, .s = &s, .base = g->ctm, .text = CG_IDENTITY, .line = CG_IDENTITY};
    show_colour(&in, false), show_colour(&in, true);
    const struct pdf_dictionary *own = resources.type == PDF_DICTIONARY ? resources.dictionary : NULL;
    /* A page is a group of its own, isolated whatever it says: it blends with
     * nothing before it is whole. */
    bool apart = blends_inside(NULL, own, 1);
    if (apart) d_CGContextBeginTransparencyLayer(c, NULL);
    if (text) run(&in, text, n, own, page->doc);
    if (apart) d_CGContextEndTransparencyLayer(c);
    cg_mask_release(s.soft);
    cg_release(in.text_clip);
    cg_release(c->path);
    c->path = path;
    d_CGContextRestoreGState(c);
    while (kept_spaces) {
        struct kept *k = kept_spaces;
        kept_spaces = k->next;
        pdf_space_free(k->space);
        free(k);
    }
    kept_spaces = outer;
    free(text);
}
