/* CoreGraphics: functions, the shadings that take their colours from one,
 * and images cut out by a mask. */
#include <stdlib.h>
#include <string.h>

#include "cg.h"

/* ---- functions ---------------------------------------------------------------- */

struct callbacks {
    unsigned version;
    void (*evaluate)(void *info, const CGFloat *in, CGFloat *out);
    void (*release)(void *info);
};
struct function {
    struct cf_object base;
    void *info;
    size_t inputs, outputs;
    CGFloat *domain, *range; /* pairs of limits, or NULL */
    struct callbacks calls;
};
static void function_destroy(void *o) {
    struct function *f = o;
    if (f->calls.release) f->calls.release(f->info);
    free(f->domain);
    free(f->range);
}
static const struct cf_ops function_ops = {function_destroy, NULL, NULL, NULL};

static CGFloat *limits(const CGFloat *from, size_t pairs) {
    CGFloat *copy = from ? malloc(pairs * 2 * sizeof *copy) : NULL;
    return copy ? memcpy(copy, from, pairs * 2 * sizeof *copy) : NULL;
}
static struct function *d_CGFunctionCreate(void *info, size_t inputs, const CGFloat *domain, size_t outputs, const CGFloat *range,
                                           const struct callbacks *calls) {
    struct function *f = calls && calls->evaluate && inputs && outputs ? cf_alloc(NULL, sizeof *f, CF_CG_FUNCTION, &function_ops) : NULL;
    if (!f) return NULL;
    f->info = info;
    f->inputs = inputs;
    f->outputs = outputs;
    f->domain = limits(domain, inputs);
    f->range = limits(range, outputs);
    f->calls = *calls;
    return f;
}
DX_FN(CGFunctionCreate);
static struct function *d_CGFunctionRetain(struct function *f) { return cg_retain(f); }
DX_FN(CGFunctionRetain);
static void d_CGFunctionRelease(struct function *f) { cg_release(f); }
DX_FN(CGFunctionRelease);
CF_TYPE_ID(CGFunction, CF_CG_FUNCTION);

/* ---- shadings ----------------------------------------------------------------- */

struct shading {
    struct cf_object base;
    struct cg_colorspace *space;
    struct function *function;
    CGPoint p0, p1;
    CGFloat r0, r1;
    uint32_t options; /* 1 extends the start, 2 the end, as for gradients */
    bool radial;
};
static void shading_destroy(void *o) {
    struct shading *s = o;
    cg_release(s->space);
    cg_release(s->function);
}
static const struct cf_ops shading_ops = {shading_destroy, NULL, NULL, NULL};

static struct shading *shading_new(struct cg_colorspace *space, struct function *f, bool start, bool end) {
    if (!space || !f || f->inputs != 1 || f->outputs != (size_t)space->components + 1) return NULL;
    struct shading *s = cf_alloc(NULL, sizeof *s, CF_CG_SHADING, &shading_ops);
    if (!s) return NULL;
    s->space = cg_retain(space);
    s->function = cg_retain(f);
    s->options = (uint32_t)start | (uint32_t)end << 1;
    return s;
}
static struct shading *d_CGShadingCreateAxial(struct cg_colorspace *space, CGPoint p0, CGPoint p1, struct function *f, bool start, bool end) {
    struct shading *s = shading_new(space, f, start, end);
    if (s) { s->p0 = p0; s->p1 = p1; }
    return s;
}
DX_FN(CGShadingCreateAxial);
static struct shading *d_CGShadingCreateRadial(struct cg_colorspace *space, CGPoint p0, CGFloat r0, CGPoint p1, CGFloat r1,
                                               struct function *f, bool start, bool end) {
    struct shading *s = shading_new(space, f, start, end);
    if (s) { s->p0 = p0; s->r0 = r0; s->p1 = p1; s->r1 = r1; s->radial = true; }
    return s;
}
DX_FN(CGShadingCreateRadial);
static struct shading *d_CGShadingRetain(struct shading *s) { return cg_retain(s); }
DX_FN(CGShadingRetain);
static void d_CGShadingRelease(struct shading *s) { cg_release(s); }
DX_FN(CGShadingRelease);
CF_TYPE_ID(CGShading, CF_CG_SHADING);

/* Drawn as a gradient through the function's colours at even steps. */
enum { STEPS = 256 };
static void d_CGContextDrawShading(struct cg_context *c, const struct shading *s) {
    if (!c || !s) return;
    const struct function *f = s->function;
    CGFloat (*rgba)[4] = calloc(STEPS, sizeof *rgba), *out = calloc(f->outputs, sizeof *out);
    for (int i = 0; rgba && out && i < STEPS; i++) {
        CGFloat t = (CGFloat)i / (STEPS - 1);
        if (f->domain) t = f->domain[0] + t * (f->domain[1] - f->domain[0]);
        f->calls.evaluate(f->info, &t, out);
        for (size_t k = 0; f->range && k < f->outputs; k++)
            out[k] = out[k] < f->range[2 * k] ? f->range[2 * k] : out[k] > f->range[2 * k + 1] ? f->range[2 * k + 1] : out[k];
        for (int k = 0; k < 3; k++)
            rgba[i][k] = f->outputs == 2 ? out[0] : f->outputs == 5 ? (1 - out[k]) * (1 - out[3]) /* CMYK */ : out[k];
        rgba[i][3] = out[f->outputs - 1];
    }
    struct cg_gradient *g = rgba && out ? d_CGGradientCreateWithColorComponents(cg_space_rgb(), rgba[0], NULL, STEPS) : NULL;
    if (s->radial) d_CGContextDrawRadialGradient(c, g, s->p0, s->r0, s->p1, s->r1, s->options);
    else d_CGContextDrawLinearGradient(c, g, s->p0, s->p1, s->options);
    if (g) cg_release(g);
    free(rgba);
    free(out);
}
DX_FN(CGContextDrawShading);

/* ---- masked images ------------------------------------------------------------- */

/* The image seen through the mask, stretched over it: an image mask's
 * painted parts show, or a grey image's light ones. */
static struct cg_image *d_CGImageCreateWithMask(const struct cg_image *image, const struct cg_image *mask) {
    if (!image || !mask) return NULL;
    size_t w = image->width, h = image->height;
    uint8_t *rgba = malloc(w * h * 4);
    if (!rgba) return NULL;
    bool same = mask->width == w && mask->height == h;
    for (size_t y = 0; y < h; y++) {
        for (size_t x = 0; x < w; x++) {
            CGFloat m[4];
            const uint8_t *from = image->rgba + (y * w + x) * 4, *at = mask->rgba + (y * mask->width + x) * 4;
            if (same) m[0] = at[0] / 255.0, m[3] = at[3] / 255.0;
            else cg_image_sample(mask, (x + 0.5) * mask->width / w, (y + 0.5) * mask->height / h, true, false, m);
            for (int k = 0; k < 4; k++) rgba[(y * w + x) * 4 + (size_t)k] = (uint8_t)(from[k] * (mask->is_mask ? m[3] : m[0]) + 0.5);
        }
    }
    struct cg_image *made = cg_image_from_rgba(rgba, w, h);
    free(rgba);
    return made;
}
DX_FN(CGImageCreateWithMask);
