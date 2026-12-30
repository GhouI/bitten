/* CoreGraphics: CGContext. Bitmap contexts over 8-bit RGB, gray and
 * alpha-only buffers; the graphics state stack; path construction (points
 * go through the CTM as they are added, as in Apple's implementation);
 * filling, stroking, clipping, images, gradients and transparency layers,
 * drawn by the rasterizer in raster.c.
 *
 * Text state is kept here for CoreText to use. */
#include <string.h>

#include "context.h"

/* ---- the object ------------------------------------------------------------------ */

void cg_gstate_free(struct gstate *g) {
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
    if (c->pdf) pdf_out_close(c), pdf_out_free(c->pdf);
    while (c->layers) {
        struct layer *l = c->layers;
        c->layers = l->next;
        free(l->alloc);
        free(l);
    }
    while (c->gs) {
        struct gstate *g = c->gs;
        c->gs = g->next;
        cg_gstate_free(g);
    }
    cg_release(c->path);
    cg_release(c->space);
    if (c->release_data) c->release_data(c->release_info, c->bitmap.data);
    if (c->owns_data) free(c->bitmap.data);
}
static const struct cf_ops context_ops = {context_destroy, NULL, NULL, NULL};

struct gstate *cg_gstate_new(void) {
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

struct cg_context *cg_context_new(void) {
    struct cg_context *c = cf_alloc(NULL, sizeof *c, CF_CG_CONTEXT, &context_ops);
    if (!c) return NULL;
    c->gs = cg_gstate_new();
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

CGContextRef cg_bitmap_context(void *data, size_t w, size_t h, size_t bpc, size_t bpr, struct cg_colorspace *space,
                               uint32_t info, void (*release)(void *, void *), void *release_info) {
    int alpha = info & 0x1f;
    size_t bpp = alpha == 7 ? 8 : (space && space->model == CG_GRAY) ? (alpha == 0 ? 8 : 16) : 32;
    struct cg_format f;
    if (!cg_format_for(space, bpc, bpp, info, &f) || f.straight || (alpha == 0 && space && space->model == CG_RGB))
        return NULL;                           /* as Apple: no straight alpha, no 24-bit RGB */
    size_t min_row = w * (size_t)f.bytes;
    if (bpr == 0) bpr = (min_row + 15) & ~(size_t)15;
    if (bpr < min_row) return NULL;
    struct cg_context *c = cg_context_new();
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
    return cg_bitmap_context(data, w, h, bpc, bpr, space, info, NULL, NULL);
}
DX_FN(CGBitmapContextCreate);

static CGContextRef d_CGBitmapContextCreateWithData(void *data, size_t w, size_t h, size_t bpc, size_t bpr,
                                                    struct cg_colorspace *space, uint32_t info,
                                                    void (*release)(void *, void *), void *release_info) {
    return cg_bitmap_context(data, w, h, bpc, bpr, space, info, release, release_info);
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

void d_CGContextSaveGState(CGContextRef c) {
    if (!c) return;
    struct gstate *g = gstate_copy(c->gs);
    if (!g) return;
    g->next = c->gs;
    c->gs = g;
    if (c->pdf) pdf_out_saved(c);
}
DX_FN(CGContextSaveGState);

void d_CGContextRestoreGState(CGContextRef c) {
    if (!c || !c->gs->next) return;
    if (c->pdf) pdf_out_restoring(c);
    struct gstate *g = c->gs;
    c->gs = g->next;
    cg_gstate_free(g);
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
/* Not in Apple's headers; WebKit and Gecko declare them. The base space is
 * where shadows and focus rings are measured, whatever the transformation. */
static void d_CGContextSetCTM(CGContextRef c, CGAffineTransform t) { if (c) c->gs->ctm = t; }
DX_FN(CGContextSetCTM);
static void d_CGContextSetBaseCTM(CGContextRef c, CGAffineTransform t) { if (c) c->gs->base_scale = sqrt(fabs(t.a * t.d - t.b * t.c)); }
DX_FN(CGContextSetBaseCTM);
static CGFloat base_scale(CGContextRef c) { return c->gs->base_scale > 0 ? c->gs->base_scale : 1; }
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

void cg_context_set_rgba(CGFloat *dst, CGFloat r, CGFloat g, CGFloat b, CGFloat a) { dst[0] = r; dst[1] = g; dst[2] = b; dst[3] = a; }

static void d_CGContextSetRGBFillColor(CGContextRef c, CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    if (c) cg_context_set_rgba(FILL(c), r, g, b, a);
}
DX_FN(CGContextSetRGBFillColor);
static void d_CGContextSetRGBStrokeColor(CGContextRef c, CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    if (c) cg_context_set_rgba(STROKE(c), r, g, b, a);
}
DX_FN(CGContextSetRGBStrokeColor);
static void d_CGContextSetGrayFillColor(CGContextRef c, CGFloat g, CGFloat a) { if (c) cg_context_set_rgba(FILL(c), g, g, g, a); }
DX_FN(CGContextSetGrayFillColor);
static void d_CGContextSetGrayStrokeColor(CGContextRef c, CGFloat g, CGFloat a) { if (c) cg_context_set_rgba(STROKE(c), g, g, g, a); }
DX_FN(CGContextSetGrayStrokeColor);
static void cmyk(CGFloat *dst, CGFloat cy, CGFloat m, CGFloat y, CGFloat k, CGFloat a) {
    cg_context_set_rgba(dst, (1 - cy) * (1 - k), (1 - m) * (1 - k), (1 - y) * (1 - k), a);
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
    cg_context_set_rgba(dst, c[0], c[1], c[2], c[3]);
}
static void d_CGContextSetFillColorSpace(CGContextRef c, struct cg_colorspace *s) {
    if (!c || !s) return;
    cg_retain(s);
    cg_release(c->gs->fill_space);
    c->gs->fill_space = s;
    cg_context_set_rgba(FILL(c), 0, 0, 0, 1);
}
DX_FN(CGContextSetFillColorSpace);
static void d_CGContextSetStrokeColorSpace(CGContextRef c, struct cg_colorspace *s) {
    if (!c || !s) return;
    cg_retain(s);
    cg_release(c->gs->stroke_space);
    c->gs->stroke_space = s;
    cg_context_set_rgba(STROKE(c), 0, 0, 0, 1);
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

void d_CGContextSetLineDash(CGContextRef c, CGFloat phase, const CGFloat *lengths, size_t count) {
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

/* For AppKit's NSSetFocusRingStyle: a ring of the colour around what is
 * drawn, which takes the shadow's place, as the shadow takes its. */
void bitten_cg_set_focus_ring(CGContextRef c, int where, CGFloat width, const struct cg_color *color) {
    if (!c) return;
    c->gs->focus_ring = where;
    c->gs->focus_width = width * base_scale(c);
    cg_color_rgba(color, c->gs->shadow_color);
}
DX_EXPORT("_bitten_cg_set_focus_ring", bitten_cg_set_focus_ring);
/* Whether what is drawn casts a shadow or gets a ring. */
bool bitten_cg_has_style(CGContextRef c) { return c && !c->pdf && cg_style_reach(c->gs) > 0; }
DX_EXPORT("_bitten_cg_has_style", bitten_cg_has_style);
/* For a layer with a shadowPath: the path's shadow, without the path. */
void bitten_cg_fill_shadow(CGContextRef c, const struct cg_path *path) {
    if (!c || !path) return;
    d_CGContextSaveGState(c);
    c->gs->shadow_only = true;
    if (c->pdf || cg_style_reach(c->gs) > 0) cg_context_fill_path(c, path);
    d_CGContextRestoreGState(c);
}
DX_EXPORT("_bitten_cg_fill_shadow", bitten_cg_fill_shadow);
static void set_shadow(CGContextRef c, CGSize offset, CGFloat blur) {
    CGFloat scale = base_scale(c);
    c->gs->focus_ring = FOCUS_RING_NONE;
    c->gs->shadow_offset = (CGSize){offset.width * scale, offset.height * scale};
    c->gs->shadow_blur = blur * scale;
}
static void d_CGContextSetShadowWithColor(CGContextRef c, CGSize offset, CGFloat blur, const struct cg_color *color) {
    if (!c) return;
    set_shadow(c, offset, blur);
    if (color) cg_color_rgba(color, c->gs->shadow_color);
    else memset(c->gs->shadow_color, 0, sizeof c->gs->shadow_color);
}
DX_FN(CGContextSetShadowWithColor);
static void d_CGContextSetShadow(CGContextRef c, CGSize offset, CGFloat blur) {
    if (!c) return;
    set_shadow(c, offset, blur);
    cg_context_set_rgba(c->gs->shadow_color, 0, 0, 0, 1.0 / 3);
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
void d_CGContextSetTextPosition(CGContextRef c, CGFloat x, CGFloat y) {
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

CGRect cg_rect_apply(CGRect r, CGAffineTransform t) {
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
static CGRect d_CGContextConvertRectToDeviceSpace(CGContextRef c, CGRect r) { return c ? cg_rect_apply(r, c->gs->ctm) : r; }
DX_FN(CGContextConvertRectToDeviceSpace);
static CGRect d_CGContextConvertRectToUserSpace(CGContextRef c, CGRect r) { return c ? cg_rect_apply(r, cg_invert(c->gs->ctm)) : r; }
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
    return cg_rect_apply(cg_path_bounds(c->path, true), cg_invert(c->gs->ctm));
}
DX_FN(CGContextGetPathBoundingBox);
