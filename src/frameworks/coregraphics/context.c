/* CoreGraphics: CGContext. Bitmap contexts over 8-bit RGB, gray and
 * alpha-only buffers; the graphics state stack; path construction (points
 * go through the CTM as they are added, as in Apple's implementation);
 * filling, stroking, clipping, images, gradients and transparency layers,
 * drawn by the rasterizer in raster.c.
 *
 * Not drawn: shadows (the state is kept, the shadow is not painted) and
 * blend modes other than normal, copy and clear (drawn as normal). Text
 * state is kept here for CoreText to use. */
#include <pthread.h>
#include <string.h>

#include "cg.h"

enum { MODE_FILL = 0, MODE_EOFILL = 1, MODE_STROKE = 2, MODE_FILL_STROKE = 3, MODE_EOFILL_STROKE = 4 };

struct gstate {
    CGAffineTransform ctm;
    CGFloat fill[4], stroke[4];                /* straight RGBA */
    struct cg_pattern *fill_pattern, *stroke_pattern;   /* instead of the colours, if set */
    CGSize pattern_phase;
    struct cg_colorspace *fill_space, *stroke_space;
    CGFloat alpha, line_width, miter_limit, flatness;
    int cap, join, blend, interpolation, text_mode;
    bool antialias, allows_antialias;
    CGFloat *dashes;
    int dash_count;
    CGFloat dash_phase;
    struct cg_mask *clip;
    CGAffineTransform text_matrix;
    CGFloat character_spacing, font_size;
    const void *font;
    CGSize shadow_offset;
    CGFloat shadow_blur, shadow_color[4];
    bool smooth_fonts, subpixel_position, subpixel_quantize;
    int smoothing_style;
    struct gstate *next;
};

struct layer {
    struct cg_surface surface;
    uint8_t *alloc;                            /* the layer's pixels (surface.data is offset into them) */
    struct cg_surface *under;
    CGFloat alpha;
    int blend;
    struct layer *next;
};

struct cg_context {
    struct cf_object base;
    struct cg_surface bitmap;
    struct cg_surface *target;                 /* the bitmap or the top layer */
    struct cg_colorspace *space;
    uint32_t bitmap_info;
    size_t bits_per_component, bits_per_pixel;
    bool owns_data;
    void (*release_data)(void *info, void *data);
    void *release_info;
    struct gstate *gs;
    struct cg_path *path;                      /* in device space */
    struct layer *layers;
};

typedef struct cg_context *CGContextRef;

/* ---- the object ------------------------------------------------------------------ */

static void gstate_free(struct gstate *g) {
    free(g->dashes);
    cg_mask_release(g->clip);
    cg_release(g->fill_space);
    cg_release(g->stroke_space);
    cg_release(g->fill_pattern);
    cg_release(g->stroke_pattern);
    cg_release(g->font);
    free(g);
}

static void context_destroy(void *o) {
    struct cg_context *c = o;
    while (c->layers) {
        struct layer *l = c->layers;
        c->layers = l->next;
        free(l->alloc);
        free(l);
    }
    while (c->gs) {
        struct gstate *g = c->gs;
        c->gs = g->next;
        gstate_free(g);
    }
    cg_release(c->path);
    cg_release(c->space);
    if (c->release_data) c->release_data(c->release_info, c->bitmap.data);
    if (c->owns_data) free(c->bitmap.data);
}
static const struct cf_ops context_ops = {context_destroy, NULL, NULL, NULL};

static struct gstate *gstate_new(void) {
    struct gstate *g = calloc(1, sizeof *g);
    if (!g) return NULL;
    g->ctm = CG_IDENTITY;
    g->fill[3] = g->stroke[3] = 1;             /* opaque black */
    g->fill_space = cg_retain(cg_space_gray());
    g->stroke_space = cg_retain(cg_space_gray());
    g->alpha = 1;
    g->line_width = 1;
    g->miter_limit = 10;
    g->flatness = 0.5;
    g->antialias = g->allows_antialias = true;
    g->text_matrix = CG_IDENTITY;
    g->font_size = 12;
    g->smooth_fonts = true;
    return g;
}

static struct gstate *gstate_copy(const struct gstate *s) {
    struct gstate *g = malloc(sizeof *g);
    if (!g) return NULL;
    *g = *s;
    g->next = NULL;
    if (s->dash_count) {
        g->dashes = malloc((size_t)s->dash_count * sizeof *g->dashes);
        if (g->dashes) memcpy(g->dashes, s->dashes, (size_t)s->dash_count * sizeof *g->dashes);
        else g->dash_count = 0;
    } else {
        g->dashes = NULL;
    }
    g->clip = cg_mask_retain(s->clip);
    cg_retain(g->fill_space);
    cg_retain(g->stroke_space);
    cg_retain(g->fill_pattern);
    cg_retain(g->stroke_pattern);
    cg_retain(g->font);
    return g;
}

static struct cg_context *context_new(void) {
    struct cg_context *c = cf_alloc(NULL, sizeof *c, CF_CG_CONTEXT, &context_ops);
    if (!c) return NULL;
    c->gs = gstate_new();
    c->path = cg_path_new();
    c->target = &c->bitmap;
    if (!c->gs || !c->path) { cg_release(c); return NULL; }
    return c;
}

static CGContextRef d_CGContextRetain(CGContextRef c) { return cg_retain(c); }
DX_FN(CGContextRetain);
static void d_CGContextRelease(CGContextRef c) { cg_release(c); }
DX_FN(CGContextRelease);
static void d_CGContextFlush(CGContextRef c) {}
DX_FN(CGContextFlush);
static void d_CGContextSynchronize(CGContextRef c) {}
DX_FN(CGContextSynchronize);
CF_TYPE_ID(CGContext, CF_CG_CONTEXT);

/* ---- bitmap contexts -------------------------------------------------------------- */

static CGContextRef bitmap_context(void *data, size_t w, size_t h, size_t bpc, size_t bpr, struct cg_colorspace *space,
                                   uint32_t info, void (*release)(void *, void *), void *release_info) {
    int alpha = info & 0x1f;
    size_t bpp = alpha == 7 ? 8 : (space && space->model == CG_GRAY) ? (alpha == 0 ? 8 : 16) : 32;
    struct cg_format f;
    if (!cg_format_for(space, bpc, bpp, info, &f) || f.straight || (alpha == 0 && space && space->model == CG_RGB))
        return NULL;                           /* as Apple: no straight alpha, no 24-bit RGB */
    size_t min_row = w * (size_t)f.bytes;
    if (bpr == 0) bpr = (min_row + 15) & ~(size_t)15;
    if (bpr < min_row) return NULL;
    struct cg_context *c = context_new();
    if (!c) return NULL;
    if (!data) {
        data = calloc(h ? h : 1, bpr);
        if (!data) { cg_release(c); return NULL; }
        c->owns_data = true;
    }
    c->bitmap = (struct cg_surface){.data = data, .width = w, .height = h, .row_bytes = bpr, .format = f};
    c->space = cg_retain(space);
    c->bitmap_info = info;
    c->bits_per_component = bpc;
    c->bits_per_pixel = bpp;
    c->release_data = release;
    c->release_info = release_info;
    if (space && space->model == CG_RGB) {
        cg_release(c->gs->fill_space);
        cg_release(c->gs->stroke_space);
        c->gs->fill_space = cg_retain(space);
        c->gs->stroke_space = cg_retain(space);
    }
    return c;
}

static CGContextRef d_CGBitmapContextCreate(void *data, size_t w, size_t h, size_t bpc, size_t bpr,
                                            struct cg_colorspace *space, uint32_t info) {
    return bitmap_context(data, w, h, bpc, bpr, space, info, NULL, NULL);
}
DX_FN(CGBitmapContextCreate);

static CGContextRef d_CGBitmapContextCreateWithData(void *data, size_t w, size_t h, size_t bpc, size_t bpr,
                                                    struct cg_colorspace *space, uint32_t info,
                                                    void (*release)(void *, void *), void *release_info) {
    return bitmap_context(data, w, h, bpc, bpr, space, info, release, release_info);
}
DX_FN(CGBitmapContextCreateWithData);

static void *d_CGBitmapContextGetData(CGContextRef c) { return c ? c->bitmap.data : NULL; }
DX_FN(CGBitmapContextGetData);
static size_t d_CGBitmapContextGetWidth(CGContextRef c) { return c ? c->bitmap.width : 0; }
DX_FN(CGBitmapContextGetWidth);
static size_t d_CGBitmapContextGetHeight(CGContextRef c) { return c ? c->bitmap.height : 0; }
DX_FN(CGBitmapContextGetHeight);
static size_t d_CGBitmapContextGetBytesPerRow(CGContextRef c) { return c ? c->bitmap.row_bytes : 0; }
DX_FN(CGBitmapContextGetBytesPerRow);
static size_t d_CGBitmapContextGetBitsPerComponent(CGContextRef c) { return c ? c->bits_per_component : 0; }
DX_FN(CGBitmapContextGetBitsPerComponent);
static size_t d_CGBitmapContextGetBitsPerPixel(CGContextRef c) { return c ? c->bits_per_pixel : 0; }
DX_FN(CGBitmapContextGetBitsPerPixel);
static struct cg_colorspace *d_CGBitmapContextGetColorSpace(CGContextRef c) { return c ? c->space : NULL; }
DX_FN(CGBitmapContextGetColorSpace);
static uint32_t d_CGBitmapContextGetBitmapInfo(CGContextRef c) { return c ? c->bitmap_info : 0; }
DX_FN(CGBitmapContextGetBitmapInfo);
static uint32_t d_CGBitmapContextGetAlphaInfo(CGContextRef c) { return c ? c->bitmap_info & 0x1f : 0; }
DX_FN(CGBitmapContextGetAlphaInfo);

static struct cg_image *d_CGBitmapContextCreateImage(CGContextRef c) {
    if (!c || !c->bitmap.data) return NULL;
    return cg_image_from_surface(&c->bitmap, c->space, c->bitmap_info);
}
DX_FN(CGBitmapContextCreateImage);

/* ---- graphics state ---------------------------------------------------------------- */

static void d_CGContextSaveGState(CGContextRef c) {
    if (!c) return;
    struct gstate *g = gstate_copy(c->gs);
    if (!g) return;
    g->next = c->gs;
    c->gs = g;
}
DX_FN(CGContextSaveGState);

static void d_CGContextRestoreGState(CGContextRef c) {
    if (!c || !c->gs->next) return;
    struct gstate *g = c->gs;
    c->gs = g->next;
    gstate_free(g);
}
DX_FN(CGContextRestoreGState);

/* For AppKit: how many states are saved, and dropping back to that many,
 * so a view whose drawing saves more than it restores cannot leave its
 * transform and clip behind for the views drawn after it. */
size_t bitten_cg_gstate_depth(CGContextRef c) {
    size_t n = 0;
    if (c)
        for (struct gstate *g = c->gs; g->next; g = g->next) n++;
    return n;
}
DX_EXPORT("_bitten_cg_gstate_depth", bitten_cg_gstate_depth);
void bitten_cg_restore_to_depth(CGContextRef c, size_t depth) {
    while (c && bitten_cg_gstate_depth(c) > depth) d_CGContextRestoreGState(c);
}
DX_EXPORT("_bitten_cg_restore_to_depth", bitten_cg_restore_to_depth);

static void d_CGContextTranslateCTM(CGContextRef c, CGFloat tx, CGFloat ty) {
    if (c) c->gs->ctm = cg_concat((CGAffineTransform){1, 0, 0, 1, tx, ty}, c->gs->ctm);
}
DX_FN(CGContextTranslateCTM);
static void d_CGContextScaleCTM(CGContextRef c, CGFloat sx, CGFloat sy) {
    if (c) c->gs->ctm = cg_concat((CGAffineTransform){sx, 0, 0, sy, 0, 0}, c->gs->ctm);
}
DX_FN(CGContextScaleCTM);
static void d_CGContextRotateCTM(CGContextRef c, CGFloat a) {
    if (c) c->gs->ctm = cg_concat((CGAffineTransform){cos(a), sin(a), -sin(a), cos(a), 0, 0}, c->gs->ctm);
}
DX_FN(CGContextRotateCTM);
static void d_CGContextConcatCTM(CGContextRef c, CGAffineTransform t) {
    if (c) c->gs->ctm = cg_concat(t, c->gs->ctm);
}
DX_FN(CGContextConcatCTM);
static CGAffineTransform d_CGContextGetCTM(CGContextRef c) { return c ? c->gs->ctm : CG_IDENTITY; }
DX_FN(CGContextGetCTM);
static CGAffineTransform d_CGContextGetUserSpaceToDeviceSpaceTransform(CGContextRef c) { return d_CGContextGetCTM(c); }
DX_FN(CGContextGetUserSpaceToDeviceSpaceTransform);

/* The colour to set, in place of any pattern. */
static CGFloat *solid(struct cg_pattern **pattern, CGFloat *rgba) {
    cg_release(*pattern);
    *pattern = NULL;
    return rgba;
}
#define FILL(c) solid(&(c)->gs->fill_pattern, (c)->gs->fill)
#define STROKE(c) solid(&(c)->gs->stroke_pattern, (c)->gs->stroke)

static void set_rgba(CGFloat *dst, CGFloat r, CGFloat g, CGFloat b, CGFloat a) { dst[0] = r; dst[1] = g; dst[2] = b; dst[3] = a; }

static void d_CGContextSetRGBFillColor(CGContextRef c, CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    if (c) set_rgba(FILL(c), r, g, b, a);
}
DX_FN(CGContextSetRGBFillColor);
static void d_CGContextSetRGBStrokeColor(CGContextRef c, CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    if (c) set_rgba(STROKE(c), r, g, b, a);
}
DX_FN(CGContextSetRGBStrokeColor);
static void d_CGContextSetGrayFillColor(CGContextRef c, CGFloat g, CGFloat a) { if (c) set_rgba(FILL(c), g, g, g, a); }
DX_FN(CGContextSetGrayFillColor);
static void d_CGContextSetGrayStrokeColor(CGContextRef c, CGFloat g, CGFloat a) { if (c) set_rgba(STROKE(c), g, g, g, a); }
DX_FN(CGContextSetGrayStrokeColor);
static void cmyk(CGFloat *dst, CGFloat cy, CGFloat m, CGFloat y, CGFloat k, CGFloat a) {
    set_rgba(dst, (1 - cy) * (1 - k), (1 - m) * (1 - k), (1 - y) * (1 - k), a);
}
static void d_CGContextSetCMYKFillColor(CGContextRef c, CGFloat cy, CGFloat m, CGFloat y, CGFloat k, CGFloat a) {
    if (c) cmyk(FILL(c), cy, m, y, k, a);
}
DX_FN(CGContextSetCMYKFillColor);
static void d_CGContextSetCMYKStrokeColor(CGContextRef c, CGFloat cy, CGFloat m, CGFloat y, CGFloat k, CGFloat a) {
    if (c) cmyk(STROKE(c), cy, m, y, k, a);
}
DX_FN(CGContextSetCMYKStrokeColor);
static void set_color(const struct cg_color *k, struct cg_pattern **pattern, CGFloat *rgba) {
    cg_color_rgba(k, solid(pattern, rgba));
    if (k) *pattern = cg_retain(k->pattern);
}
static void d_CGContextSetFillColorWithColor(CGContextRef c, const struct cg_color *k) { if (c) set_color(k, &c->gs->fill_pattern, c->gs->fill); }
DX_FN(CGContextSetFillColorWithColor);
static void d_CGContextSetStrokeColorWithColor(CGContextRef c, const struct cg_color *k) { if (c) set_color(k, &c->gs->stroke_pattern, c->gs->stroke); }
DX_FN(CGContextSetStrokeColorWithColor);

static void space_color(const struct cg_colorspace *s, const CGFloat *comps, CGFloat *dst) {
    if (!comps) return;
    CGFloat c[4];
    cg_space_to_rgba(s ? s : cg_space_gray(), comps, c);
    set_rgba(dst, c[0], c[1], c[2], c[3]);
}
static void d_CGContextSetFillColorSpace(CGContextRef c, struct cg_colorspace *s) {
    if (!c || !s) return;
    cg_retain(s);
    cg_release(c->gs->fill_space);
    c->gs->fill_space = s;
    set_rgba(FILL(c), 0, 0, 0, 1);
}
DX_FN(CGContextSetFillColorSpace);
static void d_CGContextSetStrokeColorSpace(CGContextRef c, struct cg_colorspace *s) {
    if (!c || !s) return;
    cg_retain(s);
    cg_release(c->gs->stroke_space);
    c->gs->stroke_space = s;
    set_rgba(STROKE(c), 0, 0, 0, 1);
}
DX_FN(CGContextSetStrokeColorSpace);
static void d_CGContextSetFillColor(CGContextRef c, const CGFloat *comps) { if (c) space_color(c->gs->fill_space, comps, FILL(c)); }
DX_FN(CGContextSetFillColor);
static void d_CGContextSetStrokeColor(CGContextRef c, const CGFloat *comps) { if (c) space_color(c->gs->stroke_space, comps, STROKE(c)); }
DX_FN(CGContextSetStrokeColor);

/* The components: a colour for a pattern without colours, then the alpha. */
static void set_pattern(struct cg_colorspace *space, struct cg_pattern *p, const CGFloat *comps, struct cg_pattern **pattern,
                        CGFloat *rgba) {
    if (!p || !comps) return;
    struct cg_color k = {.space = space, .count = 1, .pattern = p};
    if (!p->coloured && space && space->model == CG_PATTERN && space->under) k.count = space->under->components + 1;
    for (int i = 0; i < k.count; i++) k.c[i] = comps[i];
    struct cg_colorspace plain = {.model = k.count == 4 ? CG_RGB : CG_PATTERN};
    k.space = &plain;
    set_color(&k, pattern, rgba);
}
static void d_CGContextSetFillPattern(CGContextRef c, struct cg_pattern *p, const CGFloat *comps) {
    if (c) set_pattern(c->gs->fill_space, p, comps, &c->gs->fill_pattern, c->gs->fill);
}
DX_FN(CGContextSetFillPattern);
static void d_CGContextSetStrokePattern(CGContextRef c, struct cg_pattern *p, const CGFloat *comps) {
    if (c) set_pattern(c->gs->stroke_space, p, comps, &c->gs->stroke_pattern, c->gs->stroke);
}
DX_FN(CGContextSetStrokePattern);
static void d_CGContextSetPatternPhase(CGContextRef c, CGSize phase) { if (c) c->gs->pattern_phase = phase; }
DX_FN(CGContextSetPatternPhase);

static void d_CGContextSetAlpha(CGContextRef c, CGFloat a) { if (c) c->gs->alpha = a < 0 ? 0 : a > 1 ? 1 : a; }
DX_FN(CGContextSetAlpha);
/* Apple's private getter (CoreGraphics SPI); SwiftUI's opacity multiplies
 * into the alpha already set by enclosing views. */
static CGFloat d_CGContextGetAlpha(CGContextRef c) { return c ? c->gs->alpha : 1; }
DX_FN(CGContextGetAlpha);
static void d_CGContextSetBlendMode(CGContextRef c, int mode) { if (c) c->gs->blend = mode; }
DX_FN(CGContextSetBlendMode);
static void d_CGContextSetLineWidth(CGContextRef c, CGFloat w) { if (c && w >= 0) c->gs->line_width = w; }
DX_FN(CGContextSetLineWidth);
static void d_CGContextSetLineCap(CGContextRef c, int cap) { if (c) c->gs->cap = cap; }
DX_FN(CGContextSetLineCap);
static void d_CGContextSetLineJoin(CGContextRef c, int join) { if (c) c->gs->join = join; }
DX_FN(CGContextSetLineJoin);
static void d_CGContextSetMiterLimit(CGContextRef c, CGFloat m) { if (c) c->gs->miter_limit = m; }
DX_FN(CGContextSetMiterLimit);
static void d_CGContextSetFlatness(CGContextRef c, CGFloat f) { if (c && f > 0) c->gs->flatness = f; }
DX_FN(CGContextSetFlatness);
static void d_CGContextSetShouldAntialias(CGContextRef c, bool on) { if (c) c->gs->antialias = on; }
DX_FN(CGContextSetShouldAntialias);
static void d_CGContextSetAllowsAntialiasing(CGContextRef c, bool on) { if (c) c->gs->allows_antialias = on; }
DX_FN(CGContextSetAllowsAntialiasing);
static void d_CGContextSetInterpolationQuality(CGContextRef c, int q) { if (c) c->gs->interpolation = q; }
DX_FN(CGContextSetInterpolationQuality);
static int d_CGContextGetInterpolationQuality(CGContextRef c) { return c ? c->gs->interpolation : 0; }
DX_FN(CGContextGetInterpolationQuality);
static void d_CGContextSetRenderingIntent(CGContextRef c, int intent) {}
DX_FN(CGContextSetRenderingIntent);

static void d_CGContextSetLineDash(CGContextRef c, CGFloat phase, const CGFloat *lengths, size_t count) {
    if (!c) return;
    free(c->gs->dashes);
    c->gs->dashes = NULL;
    c->gs->dash_count = 0;
    c->gs->dash_phase = phase;
    if (!lengths || !count) return;
    c->gs->dashes = malloc(count * sizeof *lengths);
    if (!c->gs->dashes) return;
    memcpy(c->gs->dashes, lengths, count * sizeof *lengths);
    c->gs->dash_count = (int)count;
}
DX_FN(CGContextSetLineDash);

static void d_CGContextSetShadowWithColor(CGContextRef c, CGSize offset, CGFloat blur, const struct cg_color *color) {
    if (!c) return;
    c->gs->shadow_offset = offset;
    c->gs->shadow_blur = blur;
    if (color) cg_color_rgba(color, c->gs->shadow_color);
    else memset(c->gs->shadow_color, 0, sizeof c->gs->shadow_color);
}
DX_FN(CGContextSetShadowWithColor);
static void d_CGContextSetShadow(CGContextRef c, CGSize offset, CGFloat blur) {
    if (!c) return;
    c->gs->shadow_offset = offset;
    c->gs->shadow_blur = blur;
    set_rgba(c->gs->shadow_color, 0, 0, 0, 1.0 / 3);
}
DX_FN(CGContextSetShadow);

/* Font rendering switches: kept for CoreText. */
static void d_CGContextSetShouldSmoothFonts(CGContextRef c, bool on) { if (c) c->gs->smooth_fonts = on; }
DX_FN(CGContextSetShouldSmoothFonts);
/* How heavily smoothed text is drawn on an LCD. Text is drawn in shades of
 * gray here, so the style is only kept, with the rest of the state. */
static void d_CGContextSetFontSmoothingStyle(CGContextRef c, int style) { if (c) c->gs->smoothing_style = style; }
DX_FN(CGContextSetFontSmoothingStyle);
static int d_CGContextGetFontSmoothingStyle(CGContextRef c) { return c ? c->gs->smoothing_style : 0; }
DX_FN(CGContextGetFontSmoothingStyle);
static void d_CGContextSetAllowsFontSmoothing(CGContextRef c, bool on) {}
DX_FN(CGContextSetAllowsFontSmoothing);
static void d_CGContextSetShouldSubpixelPositionFonts(CGContextRef c, bool on) { if (c) c->gs->subpixel_position = on; }
DX_FN(CGContextSetShouldSubpixelPositionFonts);
static void d_CGContextSetAllowsFontSubpixelPositioning(CGContextRef c, bool on) {}
DX_FN(CGContextSetAllowsFontSubpixelPositioning);
static void d_CGContextSetShouldSubpixelQuantizeFonts(CGContextRef c, bool on) { if (c) c->gs->subpixel_quantize = on; }
DX_FN(CGContextSetShouldSubpixelQuantizeFonts);
static void d_CGContextSetAllowsFontSubpixelQuantization(CGContextRef c, bool on) {}
DX_FN(CGContextSetAllowsFontSubpixelQuantization);

/* Text state (drawn by CoreText). */
static void d_CGContextSetTextMatrix(CGContextRef c, CGAffineTransform t) { if (c) c->gs->text_matrix = t; }
DX_FN(CGContextSetTextMatrix);
static CGAffineTransform d_CGContextGetTextMatrix(CGContextRef c) { return c ? c->gs->text_matrix : CG_IDENTITY; }
DX_FN(CGContextGetTextMatrix);
static void d_CGContextSetTextPosition(CGContextRef c, CGFloat x, CGFloat y) {
    if (c) { c->gs->text_matrix.tx = x; c->gs->text_matrix.ty = y; }
}
DX_FN(CGContextSetTextPosition);
static CGPoint d_CGContextGetTextPosition(CGContextRef c) {
    return c ? (CGPoint){c->gs->text_matrix.tx, c->gs->text_matrix.ty} : (CGPoint){0, 0};
}
DX_FN(CGContextGetTextPosition);
static void d_CGContextSetTextDrawingMode(CGContextRef c, int mode) { if (c) c->gs->text_mode = mode; }
DX_FN(CGContextSetTextDrawingMode);
static void d_CGContextSetCharacterSpacing(CGContextRef c, CGFloat s) { if (c) c->gs->character_spacing = s; }
DX_FN(CGContextSetCharacterSpacing);
static void d_CGContextSetFont(CGContextRef c, const void *font) {
    if (!c) return;
    cg_retain(font);
    cg_release(c->gs->font);
    c->gs->font = font;
}
DX_FN(CGContextSetFont);
static void d_CGContextSetFontSize(CGContextRef c, CGFloat size) { if (c) c->gs->font_size = size; }
DX_FN(CGContextSetFontSize);

/* ---- coordinates --------------------------------------------------------------------- */

static CGRect rect_apply(CGRect r, CGAffineTransform t) {
    CGPoint p[4] = {cg_apply(t, r.origin), cg_apply(t, (CGPoint){r.origin.x + r.size.width, r.origin.y}),
                    cg_apply(t, (CGPoint){r.origin.x, r.origin.y + r.size.height}),
                    cg_apply(t, (CGPoint){r.origin.x + r.size.width, r.origin.y + r.size.height})};
    CGFloat x0 = p[0].x, x1 = p[0].x, y0 = p[0].y, y1 = p[0].y;
    for (int i = 1; i < 4; i++) {
        x0 = fmin(x0, p[i].x); x1 = fmax(x1, p[i].x);
        y0 = fmin(y0, p[i].y); y1 = fmax(y1, p[i].y);
    }
    return (CGRect){{x0, y0}, {x1 - x0, y1 - y0}};
}

static CGPoint d_CGContextConvertPointToDeviceSpace(CGContextRef c, CGPoint p) { return c ? cg_apply(c->gs->ctm, p) : p; }
DX_FN(CGContextConvertPointToDeviceSpace);
static CGPoint d_CGContextConvertPointToUserSpace(CGContextRef c, CGPoint p) { return c ? cg_apply(cg_invert(c->gs->ctm), p) : p; }
DX_FN(CGContextConvertPointToUserSpace);
static CGSize d_CGContextConvertSizeToDeviceSpace(CGContextRef c, CGSize s) {
    if (!c) return s;
    CGAffineTransform t = c->gs->ctm;
    return (CGSize){t.a * s.width + t.c * s.height, t.b * s.width + t.d * s.height};
}
DX_FN(CGContextConvertSizeToDeviceSpace);
static CGSize d_CGContextConvertSizeToUserSpace(CGContextRef c, CGSize s) {
    if (!c) return s;
    CGAffineTransform t = cg_invert(c->gs->ctm);
    return (CGSize){t.a * s.width + t.c * s.height, t.b * s.width + t.d * s.height};
}
DX_FN(CGContextConvertSizeToUserSpace);
static CGRect d_CGContextConvertRectToDeviceSpace(CGContextRef c, CGRect r) { return c ? rect_apply(r, c->gs->ctm) : r; }
DX_FN(CGContextConvertRectToDeviceSpace);
static CGRect d_CGContextConvertRectToUserSpace(CGContextRef c, CGRect r) { return c ? rect_apply(r, cg_invert(c->gs->ctm)) : r; }
DX_FN(CGContextConvertRectToUserSpace);

/* ---- the current path -------------------------------------------------------------------- */

static CGPoint dev(CGContextRef c, CGFloat x, CGFloat y) { return cg_apply(c->gs->ctm, (CGPoint){x, y}); }

static void d_CGContextBeginPath(CGContextRef c) { if (c) cg_path_clear(c->path); }
DX_FN(CGContextBeginPath);
static void d_CGContextMoveToPoint(CGContextRef c, CGFloat x, CGFloat y) { if (c) cg_path_move(c->path, dev(c, x, y)); }
DX_FN(CGContextMoveToPoint);
static void d_CGContextAddLineToPoint(CGContextRef c, CGFloat x, CGFloat y) { if (c) cg_path_line(c->path, dev(c, x, y)); }
DX_FN(CGContextAddLineToPoint);
static void d_CGContextAddCurveToPoint(CGContextRef c, CGFloat c1x, CGFloat c1y, CGFloat c2x, CGFloat c2y, CGFloat x, CGFloat y) {
    if (c) cg_path_curve(c->path, dev(c, c1x, c1y), dev(c, c2x, c2y), dev(c, x, y));
}
DX_FN(CGContextAddCurveToPoint);
static void d_CGContextAddQuadCurveToPoint(CGContextRef c, CGFloat cx, CGFloat cy, CGFloat x, CGFloat y) {
    if (c) cg_path_quad(c->path, dev(c, cx, cy), dev(c, x, y));
}
DX_FN(CGContextAddQuadCurveToPoint);
static void d_CGContextClosePath(CGContextRef c) { if (c) cg_path_close(c->path); }
DX_FN(CGContextClosePath);
static void d_CGContextAddRect(CGContextRef c, CGRect r) { if (c) cg_path_rect(c->path, r, &c->gs->ctm); }
DX_FN(CGContextAddRect);
static void d_CGContextAddRects(CGContextRef c, const CGRect *r, size_t n) {
    for (size_t i = 0; c && r && i < n; i++) cg_path_rect(c->path, r[i], &c->gs->ctm);
}
DX_FN(CGContextAddRects);
static void d_CGContextAddLines(CGContextRef c, const CGPoint *p, size_t n) {
    for (size_t i = 0; c && p && i < n; i++) {
        if (i == 0) cg_path_move(c->path, cg_apply(c->gs->ctm, p[0]));
        else cg_path_line(c->path, cg_apply(c->gs->ctm, p[i]));
    }
}
DX_FN(CGContextAddLines);
static void d_CGContextAddEllipseInRect(CGContextRef c, CGRect r) { if (c) cg_path_ellipse(c->path, r, &c->gs->ctm); }
DX_FN(CGContextAddEllipseInRect);
static void d_CGContextAddArc(CGContextRef c, CGFloat x, CGFloat y, CGFloat r, CGFloat a0, CGFloat a1, int clockwise) {
    if (c) cg_path_arc(c->path, x, y, r, a0, a1, clockwise != 0, &c->gs->ctm);
}
DX_FN(CGContextAddArc);
static void d_CGContextAddArcToPoint(CGContextRef c, CGFloat x1, CGFloat y1, CGFloat x2, CGFloat y2, CGFloat r) {
    if (c) cg_path_arc_to(c->path, (CGPoint){x1, y1}, (CGPoint){x2, y2}, r, &c->gs->ctm);
}
DX_FN(CGContextAddArcToPoint);
static void d_CGContextAddPath(CGContextRef c, const struct cg_path *p) { if (c) cg_path_append(c->path, p, &c->gs->ctm); }
DX_FN(CGContextAddPath);
static bool d_CGContextIsPathEmpty(CGContextRef c) { return !c || c->path->count == 0; }
DX_FN(CGContextIsPathEmpty);
static CGPoint d_CGContextGetPathCurrentPoint(CGContextRef c) {
    if (!c || !c->path->has_current) return (CGPoint){0, 0};
    return cg_apply(cg_invert(c->gs->ctm), c->path->current);
}
DX_FN(CGContextGetPathCurrentPoint);
static struct cg_path *d_CGContextCopyPath(CGContextRef c) {
    if (!c) return NULL;
    struct cg_path *p = cg_path_new();
    CGAffineTransform inv = cg_invert(c->gs->ctm);
    if (p) cg_path_append(p, c->path, &inv);
    return p;
}
DX_FN(CGContextCopyPath);
static CGRect d_CGContextGetPathBoundingBox(CGContextRef c) {
    if (!c || !c->path->count) return (CGRect){{INFINITY, INFINITY}, {0, 0}};
    return rect_apply(cg_path_bounds(c->path, true), cg_invert(c->gs->ctm));
}
DX_FN(CGContextGetPathBoundingBox);

/* ---- drawing ---------------------------------------------------------------------------------- */

static struct cg_target target(CGContextRef c) {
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
    CGContextRef c = bitmap_context(NULL, (size_t)w, (size_t)h, 8, 0, cg_space_rgb(), 1 /* premultiplied last */, NULL, NULL);
    if (!c) return NULL;
    CGFloat sx = w / p->bounds.size.width, sy = h / p->bounds.size.height;
    c->gs->ctm = (CGAffineTransform){sx, 0, 0, sy, -p->bounds.origin.x * sx, -p->bounds.origin.y * sy};
    if (!p->coloured) {
        set_rgba(c->gs->fill, rgba[0], rgba[1], rgba[2], 1);
        set_rgba(c->gs->stroke, rgba[0], rgba[1], rgba[2], 1);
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
static void fill_path(CGContextRef c, const struct cg_path *p, bool eo, const struct cg_paint *paint) {
    struct cg_target t = target(c);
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
    struct cg_target t = target(c);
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
    struct pattern_paint pp;
    struct cg_paint paint = fill_paint(c, &pp);
    fill_path(c, dev, false, &paint);
    pattern_done(&pp);
    cg_release(dev);
}

bool cg_context_text_target(void *ctx, struct cg_target *out_t, CGAffineTransform *out_ctm, CGFloat out_fill[4]) {
    CGContextRef c = ctx;
    if (!c || !c->target || !c->target->data) return false;
    *out_t = target(c);
    *out_ctm = c->gs->ctm;
    for (int i = 0; i < 4; i++) out_fill[i] = c->gs->fill[i];
    return true;
}

static void d_CGContextDrawPath(CGContextRef c, int mode) {
    if (!c) return;
    if (mode != MODE_STROKE) {
        struct pattern_paint pp;
        struct cg_paint paint = fill_paint(c, &pp);
        fill_path(c, c->path, mode == MODE_EOFILL || mode == MODE_EOFILL_STROKE, &paint);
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

/* ---- clipping ------------------------------------------------------------------------------- */

/* The new clip is m times the current one; both are zero outside their
 * boxes, so only m's box is visited and the result's box is the overlap. */
static void intersect_clip(CGContextRef c, struct cg_mask *m) {
    struct gstate *g = c->gs;
    if (g->clip) {
        const struct cg_mask *o = g->clip;
        size_t x0 = m->x0 > o->x0 ? m->x0 : o->x0, x1 = m->x1 < o->x1 ? m->x1 : o->x1;
        size_t y0 = m->y0 > o->y0 ? m->y0 : o->y0, y1 = m->y1 < o->y1 ? m->y1 : o->y1;
        for (size_t row = m->y0; row < m->y1; row++) {
            uint8_t *d = m->data + row * m->width;
            const uint8_t *e = o->data + row * o->width;
            for (size_t x = m->x0; x < m->x1; x++)
                d[x] = (row >= y0 && row < y1 && x >= x0 && x < x1) ? (uint8_t)((d[x] * e[x] + 127) / 255) : 0;
        }
        if (x0 >= x1 || y0 >= y1) x0 = x1 = y0 = y1 = 0;
        m->x0 = x0, m->x1 = x1, m->y0 = y0, m->y1 = y1;
        cg_mask_release(g->clip);
    }
    g->clip = m;
}

/* The new clip's mask is cleared only where the path can cover inside the
 * current clip: clearing the whole canvas for each clip (views clip to
 * their bounds as they draw) was a large share of drawing. */
static void clip_to_path(CGContextRef c, const struct cg_path *p, bool eo) {
    struct cg_mask *m = cg_mask_new_unset(c->target->width, c->target->height);
    if (!m) return;
    struct cg_polys polys = {0};
    cg_flatten(p, 0.2, &polys);
    const struct cg_mask *o = c->gs->clip;
    if (o) {
        if (o->x0 < o->x1 && o->y0 < o->y1)
            cg_mask_polys_region(m, &polys, eo, c->gs->antialias && c->gs->allows_antialias, o->x0, o->y0, o->x1, o->y1);
    } else {
        cg_mask_polys_region(m, &polys, eo, c->gs->antialias && c->gs->allows_antialias, 0, 0, m->width, m->height);
    }
    cg_polys_free(&polys);
    intersect_clip(c, m);
}

static void d_CGContextClip(CGContextRef c) {
    if (!c) return;
    clip_to_path(c, c->path, false);
    cg_path_clear(c->path);
}
DX_FN(CGContextClip);
static void d_CGContextEOClip(CGContextRef c) {
    if (!c) return;
    clip_to_path(c, c->path, true);
    cg_path_clear(c->path);
}
DX_FN(CGContextEOClip);
static void d_CGContextClipToRect(CGContextRef c, CGRect r) {
    if (!c) return;
    struct cg_path *p = cg_path_new();
    if (!p) return;
    cg_path_rect(p, r, &c->gs->ctm);
    clip_to_path(c, p, false);
    cg_release(p);
}
DX_FN(CGContextClipToRect);
static void d_CGContextClipToRects(CGContextRef c, const CGRect *r, size_t n) {
    if (!c || !r) return;
    struct cg_path *p = cg_path_new();
    if (!p) return;
    for (size_t i = 0; i < n; i++) cg_path_rect(p, r[i], &c->gs->ctm);
    clip_to_path(c, p, false);
    cg_release(p);
}
DX_FN(CGContextClipToRects);

/* The image's alpha (or luminance when opaque / mask coverage) over rect becomes the clip. */
static void d_CGContextClipToMask(CGContextRef c, CGRect r, const struct cg_image *img) {
    if (!c || !img) return;
    size_t w = c->target->width, h = c->target->height;
    struct cg_mask *m = cg_mask_new(w, h, 0);
    if (!m) return;
    if (r.size.width == 0 || r.size.height == 0 || !isfinite(r.size.width) || !isfinite(r.size.height)) {
        intersect_clip(c, m);
        return;
    }
    CGRect dev = rect_apply(r, c->gs->ctm);
    size_t rx0 = 0, rx1 = w, ry0 = 0, ry1 = h;
    if (isfinite(dev.origin.x) && isfinite(dev.size.width)) {
        long lx0 = (long)floor(dev.origin.x), lx1 = (long)ceil(dev.origin.x + dev.size.width);
        if (lx0 > (long)rx0) rx0 = lx0 > (long)w ? w : (size_t)lx0;
        if (lx1 < (long)rx1) rx1 = lx1 < 0 ? 0 : (size_t)lx1;
    }
    if (isfinite(dev.origin.y) && isfinite(dev.size.height)) {
        long ly0 = (long)h - (long)ceil(dev.origin.y + dev.size.height);
        long ly1 = (long)h - (long)floor(dev.origin.y);
        if (ly0 > (long)ry0) ry0 = ly0 > (long)h ? h : (size_t)ly0;
        if (ly1 < (long)ry1) ry1 = ly1 < 0 ? 0 : (size_t)ly1;
    }
    if (c->gs->clip) {
        if (c->gs->clip->x0 > rx0) rx0 = c->gs->clip->x0;
        if (c->gs->clip->x1 < rx1) rx1 = c->gs->clip->x1;
        if (c->gs->clip->y0 > ry0) ry0 = c->gs->clip->y0;
        if (c->gs->clip->y1 < ry1) ry1 = c->gs->clip->y1;
    }
    uint32_t ai = img->bitmap_info & 0x1fu;
    bool use_alpha = img->is_mask || ai == 1 || ai == 2 || ai == 3 || ai == 4 || ai == 7;
    CGAffineTransform inv = cg_invert(c->gs->ctm);
    for (size_t row = ry0; row < ry1; row++)
        for (size_t x = rx0; x < rx1; x++) {
            CGPoint u = cg_apply(inv, (CGPoint){x + 0.5, h - (row + 0.5)});
            CGFloat fx = (u.x - r.origin.x) / r.size.width, fy = (u.y - r.origin.y) / r.size.height;
            if (fx < 0 || fx >= 1 || fy < 0 || fy >= 1) continue;
            CGFloat s[4];
            cg_image_sample(img, fx * img->width, (1 - fy) * img->height, true, false, s);
            CGFloat v = use_alpha ? s[3] : 0.2126 * s[0] + 0.7152 * s[1] + 0.0722 * s[2];
            uint8_t b = (uint8_t)(fmin(fmax(v, 0), 1) * 255 + 0.5);
            m->data[row * w + x] = b;
            if (!b) continue;
            if (m->x0 >= m->x1) m->x0 = x, m->x1 = x + 1, m->y0 = row, m->y1 = row + 1;
            if (x < m->x0) m->x0 = x;
            if (x + 1 > m->x1) m->x1 = x + 1;
            if (row < m->y0) m->y0 = row;
            if (row + 1 > m->y1) m->y1 = row + 1;
        }
    intersect_clip(c, m);
}
DX_FN(CGContextClipToMask);

static CGRect d_CGContextGetClipBoundingBox(CGContextRef c) {
    if (!c) return (CGRect){{INFINITY, INFINITY}, {0, 0}};
    size_t w = c->target->width, h = c->target->height;
    CGRect dev = {{0, 0}, {(CGFloat)w, (CGFloat)h}};
    if (c->gs->clip) {
        long x0 = (long)w, x1 = -1, r0 = (long)h, r1 = -1;
        for (size_t row = c->gs->clip->y0; row < c->gs->clip->y1; row++)
            for (size_t x = c->gs->clip->x0; x < c->gs->clip->x1; x++)
                if (c->gs->clip->data[row * w + x]) {
                    if ((long)x < x0) x0 = (long)x;
                    if ((long)x > x1) x1 = (long)x;
                    if ((long)row < r0) r0 = (long)row;
                    if ((long)row > r1) r1 = (long)row;
                }
        if (x1 < 0) return (CGRect){{INFINITY, INFINITY}, {0, 0}};
        dev = (CGRect){{(CGFloat)x0, (CGFloat)h - (r1 + 1)}, {(CGFloat)(x1 - x0 + 1), (CGFloat)(r1 - r0 + 1)}};
    }
    return rect_apply(dev, cg_invert(c->gs->ctm));
}
DX_FN(CGContextGetClipBoundingBox);

/* ---- images ------------------------------------------------------------------------------------- */

struct image_paint {
    const struct cg_image *img;
    CGAffineTransform inv;          /* device -> user */
    CGRect rect;
    bool smooth, tile;
    CGFloat fill[4];                /* for masks */
};

static void shade_image(const struct cg_paint *paint, CGFloat x, CGFloat y, CGFloat out[4]) {
    const struct image_paint *ip = paint->info;
    CGPoint u = cg_apply(ip->inv, (CGPoint){x, y});
    CGFloat fx = (u.x - ip->rect.origin.x) / ip->rect.size.width;
    CGFloat fy = (u.y - ip->rect.origin.y) / ip->rect.size.height;
    if (!ip->tile && (fx < 0 || fx > 1 || fy < 0 || fy > 1)) { out[0] = out[1] = out[2] = out[3] = 0; return; }
    cg_image_sample(ip->img, fx * ip->img->width, (1 - fy) * ip->img->height, ip->smooth, ip->tile, out);
    if (ip->img->is_mask) {
        CGFloat a = out[3] * ip->fill[3];
        for (int k = 0; k < 3; k++) out[k] = ip->fill[k] * a;
        out[3] = a;
    }
}

/* An image drawn axis-aligned onto whole device pixels (1:1 or scaled, e.g.
 * 2x Retina): composite directly without building a path, 4x supersampling,
 * or taking the global fill cache lock. */
static bool draw_image_aligned(CGContextRef c, CGRect r, const struct cg_image *img) {
    CGAffineTransform m = c->gs->ctm;
    if (img->is_mask || !img->rgba || m.b != 0 || m.c != 0 || m.a == 0 || m.d == 0) return false;
    CGFloat dx0 = r.origin.x * m.a + m.tx, dx1 = (r.origin.x + r.size.width) * m.a + m.tx;
    CGFloat dy0 = r.origin.y * m.d + m.ty, dy1 = (r.origin.y + r.size.height) * m.d + m.ty;
    if (dx0 > dx1) { CGFloat t = dx0; dx0 = dx1; dx1 = t; }
    if (dy0 > dy1) { CGFloat t = dy0; dy0 = dy1; dy1 = t; }
    if (fabs(dx0 - round(dx0)) > 1e-6 || fabs(dx1 - round(dx1)) > 1e-6 ||
        fabs(dy0 - round(dy0)) > 1e-6 || fabs(dy1 - round(dy1)) > 1e-6)
        return false;
    struct cg_target t = target(c);
    struct cg_surface probe = {0};
    if (!cg_composite_row8(&t, &probe, 0, 0, 0)) return false;
    long W = (long)t.surface->width, H = (long)t.surface->height;
    long left = (long)llround(dx0), right = (long)llround(dx1);
    long bottom = (long)llround(dy0), top_y = (long)llround(dy1);
    long dst_w = right - left, dst_h = top_y - bottom;
    if (dst_w <= 0 || dst_h <= 0) return true;
    long top = H - top_y;
    long x0 = left < 0 ? 0 : left, x1 = right > W ? W : right;
    long r0 = top < 0 ? 0 : top, r1 = top + dst_h > H ? H : top + dst_h;
    if (t.surface->bounded) {
        if ((long)t.surface->bx0 > x0) x0 = (long)t.surface->bx0;
        if ((long)t.surface->bx1 < x1) x1 = (long)t.surface->bx1;
        if ((long)t.surface->by0 > r0) r0 = (long)t.surface->by0;
        if ((long)t.surface->by1 < r1) r1 = (long)t.surface->by1;
    }
    if (t.clip) {
        if ((long)t.clip->x0 > x0) x0 = (long)t.clip->x0;
        if ((long)t.clip->x1 < x1) x1 = (long)t.clip->x1;
        if ((long)t.clip->y0 > r0) r0 = (long)t.clip->y0;
        if ((long)t.clip->y1 < r1) r1 = (long)t.clip->y1;
    }
    if (x0 >= x1 || r0 >= r1) return true;
    long iw = (long)img->width, ih = (long)img->height;
    if (iw <= 0 || ih <= 0) return true;
    bool flip_x = (m.a < 0) ^ (r.size.width < 0);
    bool flip_y = (m.d < 0) ^ (r.size.height < 0);
    /* Exact 1:1 unflipped-X fast path: zero-copy row composite. */
    if (!flip_x && dst_w == iw && dst_h == ih) {
        for (long row = r0; row < r1; row++) {
            long i = row - top;
            long ir = flip_y ? ih - 1 - i : i;
            struct cg_surface view = {0};
            view.data = img->rgba + (size_t)ir * (size_t)iw * 4 - left * 4;
            cg_composite_row8(&t, &view, (size_t)row, (size_t)x0, (size_t)x1);
        }
        return true;
    }
    /* Scaled axis-aligned fast path (nearest or integer bilinear). */
    bool smooth = c->gs->interpolation != 1 && img->interpolate;
    size_t span = (size_t)(x1 - x0);
    uint8_t row_stack[4096 * 4];
    uint8_t *row_buf = span <= 4096 ? row_stack : malloc(span * 4);
    if (!row_buf) return false;
    double sx_step = (double)iw / (double)dst_w;
    double sy_step = (double)ih / (double)dst_h;
    for (long row = r0; row < r1; row++) {
        double fy = ((double)(row - top) + 0.5) * sy_step;
        if (flip_y) fy = (double)ih - fy;
        if (!smooth) {
            long iy = (long)floor(fy);
            if (iy < 0) iy = 0; else if (iy >= ih) iy = ih - 1;
            const uint8_t *srow = img->rgba + (size_t)iy * (size_t)iw * 4;
            for (long x = x0; x < x1; x++) {
                double fx = ((double)(x - left) + 0.5) * sx_step;
                if (flip_x) fx = (double)iw - fx;
                long ix = (long)floor(fx);
                if (ix < 0) ix = 0; else if (ix >= iw) ix = iw - 1;
                memcpy(row_buf + (size_t)(x - x0) * 4, srow + (size_t)ix * 4, 4);
            }
        } else {
            double uy = fy - 0.5;
            long y0i = (long)floor(uy), y1i = y0i + 1;
            unsigned wy = (unsigned)((uy - (double)y0i) * 256.0 + 0.5);
            if (wy > 256) wy = 256;
            unsigned wy0 = 256 - wy;
            if (y0i < 0) y0i = 0; else if (y0i >= ih) y0i = ih - 1;
            if (y1i < 0) y1i = 0; else if (y1i >= ih) y1i = ih - 1;
            const uint8_t *sr0 = img->rgba + (size_t)y0i * (size_t)iw * 4;
            const uint8_t *sr1 = img->rgba + (size_t)y1i * (size_t)iw * 4;
            for (long x = x0; x < x1; x++) {
                double fx = ((double)(x - left) + 0.5) * sx_step;
                if (flip_x) fx = (double)iw - fx;
                double ux = fx - 0.5;
                long x0i = (long)floor(ux), x1i = x0i + 1;
                unsigned wx = (unsigned)((ux - (double)x0i) * 256.0 + 0.5);
                if (wx > 256) wx = 256;
                unsigned wx0 = 256 - wx;
                if (x0i < 0) x0i = 0; else if (x0i >= iw) x0i = iw - 1;
                if (x1i < 0) x1i = 0; else if (x1i >= iw) x1i = iw - 1;
                const uint8_t *p00 = sr0 + (size_t)x0i * 4, *p10 = sr0 + (size_t)x1i * 4;
                const uint8_t *p01 = sr1 + (size_t)x0i * 4, *p11 = sr1 + (size_t)x1i * 4;
                uint8_t *d = row_buf + (size_t)(x - x0) * 4;
                unsigned w00 = wx0 * wy0, w10 = wx * wy0, w01 = wx0 * wy, w11 = wx * wy;
                for (int k = 0; k < 4; k++)
                    d[k] = (uint8_t)((p00[k] * w00 + p10[k] * w10 + p01[k] * w01 + p11[k] * w11 + 32768u) >> 16);
            }
        }
        struct cg_surface view = {0};
        view.data = row_buf - x0 * 4;
        cg_composite_row8(&t, &view, (size_t)row, (size_t)x0, (size_t)x1);
    }
    if (row_buf != row_stack) free(row_buf);
    return true;
}

static void draw_image(CGContextRef c, CGRect r, const struct cg_image *img, bool tile) {
    if (!c || !img || r.size.width == 0 || r.size.height == 0) return;
    if (!tile && draw_image_aligned(c, r, img)) return;
    struct image_paint ip = {img, cg_invert(c->gs->ctm), r, c->gs->interpolation != 1 && img->interpolate, tile, {0}};
    memcpy(ip.fill, c->gs->fill, sizeof ip.fill);
    struct cg_paint paint = {{0, 0, 0, 0}, shade_image, &ip, true};
    struct cg_path *p = cg_path_new();
    if (!p) return;
    if (tile) cg_path_rect(p, (CGRect){{0, 0}, {(CGFloat)c->target->width, (CGFloat)c->target->height}}, NULL);
    else cg_path_rect(p, r, &c->gs->ctm);
    fill_path(c, p, false, &paint);
    cg_release(p);
}

static void d_CGContextDrawImage(CGContextRef c, CGRect r, const struct cg_image *img) { draw_image(c, r, img, false); }
DX_FN(CGContextDrawImage);
static void d_CGContextDrawTiledImage(CGContextRef c, CGRect r, const struct cg_image *img) { draw_image(c, r, img, true); }
DX_FN(CGContextDrawTiledImage);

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
    struct cg_target t = target(c);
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
    struct gradient_paint gp = {g, cg_invert(c->gs->ctm), p0, p1, 0, 0, (int)options, false};
    draw_gradient(c, &gp);
}
DX_FN(CGContextDrawLinearGradient);

void d_CGContextDrawRadialGradient(CGContextRef c, const struct cg_gradient *g, CGPoint p0, CGFloat r0,
                                   CGPoint p1, CGFloat r1, uint32_t options) {
    if (!c || !g) return;
    struct gradient_paint gp = {g, cg_invert(c->gs->ctm), p0, p1, r0, r1, (int)options, true};
    draw_gradient(c, &gp);
}
DX_FN(CGContextDrawRadialGradient);

/* ---- transparency layers ------------------------------------------------------------------------- */

/* A layer holds only what can be painted: the target, within the clip's
 * box and (WithRect) the rectangle's device bounds; drawing outside the
 * rectangle is discarded, as the documentation allows. */
static void begin_layer(CGContextRef c, const CGRect *rect) {
    if (!c) return;
    struct layer *l = calloc(1, sizeof *l);
    if (!l) return;
    size_t w = c->target->width, h = c->target->height;
    size_t x0 = 0, y0 = 0, x1 = w, y1 = h;
    if (c->gs->clip) {
        x0 = c->gs->clip->x0, y0 = c->gs->clip->y0, x1 = c->gs->clip->x1, y1 = c->gs->clip->y1;
    }
    if (rect && isfinite(rect->origin.x) && isfinite(rect->origin.y) && isfinite(rect->size.width) &&
        isfinite(rect->size.height) && rect->size.width < 1e15 && rect->size.height < 1e15) {
        /* the rectangle's corners in device space (y up; rows run down) */
        CGAffineTransform m = c->gs->ctm;
        CGFloat ax = rect->origin.x, ay = rect->origin.y, bx = ax + rect->size.width, by = ay + rect->size.height;
        CGPoint p[4] = {{ax, ay}, {bx, ay}, {ax, by}, {bx, by}};
        CGFloat minx = INFINITY, maxx = -INFINITY, miny = INFINITY, maxy = -INFINITY;
        for (int i = 0; i < 4; i++) {
            CGFloat dx = m.a * p[i].x + m.c * p[i].y + m.tx, dy = m.b * p[i].x + m.d * p[i].y + m.ty;
            minx = fmin(minx, dx); maxx = fmax(maxx, dx); miny = fmin(miny, dy); maxy = fmax(maxy, dy);
        }
        CGFloat r0 = (CGFloat)h - maxy, r1 = (CGFloat)h - miny;
        size_t rx0 = minx <= 0 ? 0 : (size_t)floor(minx), rx1 = maxx <= 0 ? 0 : (size_t)ceil(maxx);
        size_t ry0 = r0 <= 0 ? 0 : (size_t)floor(r0), ry1 = r1 <= 0 ? 0 : (size_t)ceil(r1);
        if (rx0 > x0) x0 = rx0;
        if (ry0 > y0) y0 = ry0;
        if (rx1 < x1) x1 = rx1;
        if (ry1 < y1) y1 = ry1;
    }
    if (x1 > w) x1 = w;
    if (y1 > h) y1 = h;
    if (x0 > x1) x0 = x1;
    if (y0 > y1) y0 = y1;
    size_t bw = x1 - x0, bh = y1 - y0;
    struct cg_format f = {4, 0, 1, 2, 3, false, false, false};
    uint8_t *buf = calloc(bh ? bh : 1, bw ? bw * 4 : 4);
    if (!buf) { free(l); return; }
    /* offset so pixel (x, row) of the full surface is in buf when it is in the box */
    l->surface = (struct cg_surface){buf - (y0 * bw + x0) * 4, w, h, bw * 4, f, true, x0, y0, x1, y1};
    l->alloc = buf;
    l->under = c->target;
    l->alpha = c->gs->alpha;
    l->blend = c->gs->blend;
    l->next = c->layers;
    c->layers = l;
    c->target = &l->surface;
    d_CGContextSaveGState(c);
    c->gs->alpha = 1;
    c->gs->blend = CG_BLEND_NORMAL;
}
static void d_CGContextBeginTransparencyLayer(CGContextRef c, const void *aux) { begin_layer(c, NULL); }
DX_FN(CGContextBeginTransparencyLayer);

static void d_CGContextBeginTransparencyLayerWithRect(CGContextRef c, CGRect r, const void *aux) { begin_layer(c, &r); }
DX_FN(CGContextBeginTransparencyLayerWithRect);

static void d_CGContextEndTransparencyLayer(CGContextRef c) {
    if (!c || !c->layers) return;
    struct layer *l = c->layers;
    d_CGContextRestoreGState(c);
    c->layers = l->next;
    c->target = l->under;
    struct cg_target t = {c->target, c->gs->clip, l->alpha, l->blend, true};
    /* Only the layer's box can have been painted, and only the clip's box shows it. */
    size_t x0 = l->surface.bx0, x1 = l->surface.bx1, y0 = l->surface.by0, y1 = l->surface.by1;
    if (t.clip) {
        if (t.clip->x0 > x0) x0 = t.clip->x0;
        if (t.clip->y0 > y0) y0 = t.clip->y0;
        if (t.clip->x1 < x1) x1 = t.clip->x1;
        if (t.clip->y1 < y1) y1 = t.clip->y1;
    }
    /* modes that change the destination where the layer is clear (copy,
     * source in/out, destination in/atop) composite every pixel */
    bool clears = l->blend == CG_BLEND_COPY || l->blend == CG_BLEND_CLEAR || l->blend == 18 || l->blend == 19 ||
                  l->blend == 22 || l->blend == 24;
    for (size_t row = y0; row < y1; row++) {
        if (!clears && cg_composite_row8(&t, &l->surface, row, x0, x1)) continue;
        for (size_t x = x0; x < x1; x++) {
            CGFloat px[4];
            cg_read_pixel(&l->surface, x, row, px);
            if (px[3] > 0 || clears) cg_blend_pixel(&t, x, row, px, 1);
        }
    }
    free(l->alloc);
    free(l);
}
DX_FN(CGContextEndTransparencyLayer);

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
