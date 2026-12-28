/* CoreGraphics: color spaces, colors and gradients.
 *
 * Three color models: gray, RGB and CIE L*a*b*. Named spaces (sRGB, Display P3, the
 * linear and extended ones) are RGB or gray spaces that keep their name;
 * colors are not converted between them, which is right for sRGB and close
 * for the rest. */
#include <math.h>
#include <pthread.h>
#include <stdio.h>
#include <string.h>

#include "cg.h"

const void *d_CFRetain(const void *object);
void d_CFRelease(const void *object);
struct cf_string *d___CFStringMakeConstantString(const char *bytes);

void *cg_retain(const void *o) { return o ? (void *)d_CFRetain(o) : NULL; }
void cg_release(const void *o) { if (o) d_CFRelease(o); }

/* ---- color spaces ------------------------------------------------------ */

static void space_destroy(void *o) {
    struct cg_colorspace *s = o;
    cg_release(s->name);
    cg_release(s->under);
}
static const struct cf_ops space_ops = {space_destroy, NULL, NULL, NULL};

static struct cg_colorspace *space_new(enum cg_model model, const void *name) {
    struct cg_colorspace *s = cf_alloc(NULL, sizeof *s, CF_CG_COLORSPACE, &space_ops);
    if (!s) return NULL;
    s->model = model;
    s->components = model == CG_GRAY ? 1 : 3;
    s->name = cg_retain(name);
    return s;
}

static struct cg_colorspace *shared_rgb, *shared_gray;
static pthread_once_t shared_spaces_once = PTHREAD_ONCE_INIT;

static void init_shared_spaces(void) {
    shared_rgb = space_new(CG_RGB, NULL);
    atomic_store(&shared_rgb->base.refs, LONG_MAX);
    shared_gray = space_new(CG_GRAY, NULL);
    atomic_store(&shared_gray->base.refs, LONG_MAX);
}

struct cg_colorspace *cg_space_rgb(void) {
    pthread_once(&shared_spaces_once, init_shared_spaces);
    return shared_rgb;
}

struct cg_colorspace *cg_space_gray(void) {
    pthread_once(&shared_spaces_once, init_shared_spaces);
    return shared_gray;
}

#define SPACE_NAME(name)                                                         \
    static const void *d_##name;                                                 \
    DX_EXPORT("_" #name, &d_##name)
#define PUBLIC_SPACE_NAME(name)                                                  \
    const void *d_##name;                                                        \
    DX_EXPORT("_" #name, &d_##name)
SPACE_NAME(kCGColorSpaceGenericGray);
SPACE_NAME(kCGColorSpaceGenericRGB);
SPACE_NAME(kCGColorSpaceGenericCMYK);
PUBLIC_SPACE_NAME(kCGColorSpaceSRGB);
SPACE_NAME(kCGColorSpaceExtendedSRGB);
PUBLIC_SPACE_NAME(kCGColorSpaceLinearSRGB);
SPACE_NAME(kCGColorSpaceExtendedLinearSRGB);
PUBLIC_SPACE_NAME(kCGColorSpaceDisplayP3);
SPACE_NAME(kCGColorSpaceExtendedDisplayP3);
PUBLIC_SPACE_NAME(kCGColorSpaceLinearDisplayP3);
SPACE_NAME(kCGColorSpaceExtendedLinearDisplayP3);
PUBLIC_SPACE_NAME(kCGColorSpaceDCIP3);
PUBLIC_SPACE_NAME(kCGColorSpaceITUR_709);
PUBLIC_SPACE_NAME(kCGColorSpaceITUR_2020);
PUBLIC_SPACE_NAME(kCGColorSpaceLinearITUR_2020);
SPACE_NAME(kCGColorSpaceExtendedITUR_2020);
SPACE_NAME(kCGColorSpaceExtendedLinearITUR_2020);
SPACE_NAME(kCGColorSpaceITUR_2100_PQ);
SPACE_NAME(kCGColorSpaceITUR_2100_HLG);
SPACE_NAME(kCGColorSpaceDisplayP3_PQ);
SPACE_NAME(kCGColorSpaceDisplayP3_HLG);
SPACE_NAME(kCGColorSpaceAdobeRGB1998);
SPACE_NAME(kCGColorSpaceROMMRGB);
SPACE_NAME(kCGColorSpaceACESCGLinear);
SPACE_NAME(kCGColorSpaceGenericGrayGamma2_2);
SPACE_NAME(kCGColorSpaceLinearGray);
SPACE_NAME(kCGColorSpaceExtendedGray);
SPACE_NAME(kCGColorSpaceExtendedLinearGray);
SPACE_NAME(kCGColorSpaceGenericRGBLinear);
SPACE_NAME(kCGColorWhite);
SPACE_NAME(kCGColorBlack);
SPACE_NAME(kCGColorClear);

__attribute__((constructor)) static void color_names(void) {
#define NAME(n) d_##n = d___CFStringMakeConstantString(#n)
    NAME(kCGColorSpaceGenericGray);
    NAME(kCGColorSpaceGenericRGB);
    NAME(kCGColorSpaceGenericCMYK);
    NAME(kCGColorSpaceSRGB);
    NAME(kCGColorSpaceExtendedSRGB);
    NAME(kCGColorSpaceLinearSRGB);
    NAME(kCGColorSpaceExtendedLinearSRGB);
    NAME(kCGColorSpaceDisplayP3);
    NAME(kCGColorSpaceExtendedDisplayP3);
    NAME(kCGColorSpaceLinearDisplayP3);
    NAME(kCGColorSpaceExtendedLinearDisplayP3);
    NAME(kCGColorSpaceDCIP3);
    NAME(kCGColorSpaceITUR_709);
    NAME(kCGColorSpaceITUR_2020);
    NAME(kCGColorSpaceLinearITUR_2020);
    NAME(kCGColorSpaceExtendedITUR_2020);
    NAME(kCGColorSpaceExtendedLinearITUR_2020);
    NAME(kCGColorSpaceITUR_2100_PQ);
    NAME(kCGColorSpaceITUR_2100_HLG);
    NAME(kCGColorSpaceDisplayP3_PQ);
    NAME(kCGColorSpaceDisplayP3_HLG);
    NAME(kCGColorSpaceAdobeRGB1998);
    NAME(kCGColorSpaceROMMRGB);
    NAME(kCGColorSpaceACESCGLinear);
    NAME(kCGColorSpaceGenericGrayGamma2_2);
    NAME(kCGColorSpaceLinearGray);
    NAME(kCGColorSpaceExtendedGray);
    NAME(kCGColorSpaceExtendedLinearGray);
    NAME(kCGColorSpaceGenericRGBLinear);
    NAME(kCGColorWhite);
    NAME(kCGColorBlack);
    NAME(kCGColorClear);
#undef NAME
}

static struct cg_colorspace *d_CGColorSpaceCreateDeviceRGB(void) { return cg_retain(cg_space_rgb()); }
DX_FN(CGColorSpaceCreateDeviceRGB);
static struct cg_colorspace *d_CGColorSpaceCreateDeviceGray(void) { return cg_retain(cg_space_gray()); }
DX_FN(CGColorSpaceCreateDeviceGray);

struct cg_colorspace *d_CGColorSpaceCreateWithName(const void *name) {
    if (!name || d_CFGetTypeID(name) != CF_STRING) return NULL;
    const void *gray[] = {d_kCGColorSpaceGenericGray, d_kCGColorSpaceGenericGrayGamma2_2,
                          d_kCGColorSpaceLinearGray, d_kCGColorSpaceExtendedGray,
                          d_kCGColorSpaceExtendedLinearGray};
    for (size_t i = 0; i < sizeof gray / sizeof *gray; i++)
        if (d_CFEqual(name, gray[i])) return space_new(CG_GRAY, name);
    if (d_CFEqual(name, d_kCGColorSpaceGenericCMYK)) return NULL;     /* no CMYK here */
    return space_new(CG_RGB, name);
}
DX_FN(CGColorSpaceCreateWithName);

static struct cg_colorspace *d_CGColorSpaceCreatePattern(struct cg_colorspace *under) {
    struct cg_colorspace *s = space_new(CG_PATTERN, NULL);
    if (!s) return NULL;
    s->under = cg_retain(under);
    s->components = under ? under->components : 0;
    return s;
}
DX_FN(CGColorSpaceCreatePattern);

/* NULL for a white point that is not one (Y is 1, X and Z are positive).
 * Everything is shown in sRGB, whose black is zero, so a black point other
 * than that has no effect. */
static struct cg_colorspace *d_CGColorSpaceCreateLab(const CGFloat white[3], const CGFloat black[3], const CGFloat range[4]) {
    (void)black;
    if (!white || !(white[0] > 0) || white[1] != 1 || !(white[2] > 0)) return NULL;
    struct cg_colorspace *s = space_new(CG_LAB, NULL);
    if (!s) return NULL;
    static const CGFloat usual[4] = {-100, 100, -100, 100};
    memcpy(s->white, white, sizeof s->white);
    memcpy(s->range, range ? range : usual, sizeof s->range);
    return s;
}
DX_FN(CGColorSpaceCreateLab);

static CGFloat clamp(CGFloat v, CGFloat lo, CGFloat hi) { return v < lo ? lo : v > hi ? hi : v; }
static CGFloat lab_curve(CGFloat t) { return t > 216.0 / 24389 ? cbrt(t) : (24389.0 / 27 * t + 16) / 116; }
static CGFloat lab_uncurve(CGFloat f) { return f * f * f > 216.0 / 24389 ? f * f * f : (116 * f - 16) * 27 / 24389; }

/* XYZ is scaled from the space's white to sRGB's (D65). */
static const CGFloat d65[3] = {0.95047, 1, 1.08883};
static void lab_to_rgb(const struct cg_colorspace *s, const CGFloat *c, CGFloat out[3]) {
    CGFloat fy = (clamp(c[0], 0, 100) + 16) / 116;
    CGFloat x = d65[0] * lab_uncurve(fy + clamp(c[1], s->range[0], s->range[1]) / 500), y = lab_uncurve(fy),
            z = d65[2] * lab_uncurve(fy - clamp(c[2], s->range[2], s->range[3]) / 200);
    CGFloat l[3] = {3.2404542 * x - 1.5371385 * y - 0.4985314 * z, -0.9692660 * x + 1.8760108 * y + 0.0415560 * z,
                    0.0556434 * x - 0.2040259 * y + 1.0572252 * z};
    for (int i = 0; i < 3; i++) {
        CGFloat v = clamp(l[i], 0, 1);
        out[i] = v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055;
    }
}
static void rgb_to_lab(const struct cg_colorspace *s, const CGFloat *rgb, CGFloat out[3]) {
    CGFloat l[3];
    for (int i = 0; i < 3; i++) {
        CGFloat v = clamp(rgb[i], 0, 1);
        l[i] = v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4);
    }
    CGFloat fx = lab_curve((0.4124564 * l[0] + 0.3575761 * l[1] + 0.1804375 * l[2]) / d65[0]),
            fy = lab_curve(0.2126729 * l[0] + 0.7151522 * l[1] + 0.0721750 * l[2]),
            fz = lab_curve((0.0193339 * l[0] + 0.1191920 * l[1] + 0.9503041 * l[2]) / d65[2]);
    out[0] = 116 * fy - 16;
    out[1] = clamp(500 * (fx - fy), s->range[0], s->range[1]);
    out[2] = clamp(200 * (fy - fz), s->range[2], s->range[3]);
}

void cg_space_to_rgba(const struct cg_colorspace *space, const CGFloat *c, CGFloat out[4]) {
    switch (space->model) {
    case CG_GRAY: out[0] = out[1] = out[2] = c[0]; break;
    case CG_RGB: memmove(out, c, 3 * sizeof *out); break;
    case CG_PATTERN:
        if (space->components >= 3) memmove(out, c, 3 * sizeof *out);
        else out[0] = out[1] = out[2] = space->components ? c[0] : 0;
        break;
    case CG_LAB: {
        CGFloat alpha = c[3];
        lab_to_rgb(space, c, out);
        out[3] = alpha;
        return;
    }
    }
    out[3] = c[space->components];
}
void cg_space_from_rgba(const struct cg_colorspace *space, const CGFloat rgba[4], CGFloat *out) {
    CGFloat alpha = rgba[3];
    switch (space->model) {
    case CG_GRAY: out[0] = 0.2126 * rgba[0] + 0.7152 * rgba[1] + 0.0722 * rgba[2]; break;
    case CG_RGB: memmove(out, rgba, 3 * sizeof *out); break;
    case CG_LAB: rgb_to_lab(space, rgba, out); break;
    case CG_PATTERN: break;
    }
    out[space->components] = alpha;
}

static struct cg_colorspace *d_CGColorSpaceRetain(struct cg_colorspace *s) { return cg_retain(s); }
DX_FN(CGColorSpaceRetain);
static void d_CGColorSpaceRelease(struct cg_colorspace *s) { cg_release(s); }
DX_FN(CGColorSpaceRelease);
static size_t d_CGColorSpaceGetNumberOfComponents(const struct cg_colorspace *s) { return s ? (size_t)s->components : 0; }
DX_FN(CGColorSpaceGetNumberOfComponents);
/* CGColorSpaceModel: monochrome 0, RGB 1, Lab 3, pattern 6. */
static int d_CGColorSpaceGetModel(const struct cg_colorspace *s) { return s ? (int)s->model : -1; }
DX_FN(CGColorSpaceGetModel);
static const void *d_CGColorSpaceGetName(const struct cg_colorspace *s) { return s ? s->name : NULL; }
DX_FN(CGColorSpaceGetName);
static const void *d_CGColorSpaceCopyName(const struct cg_colorspace *s) { return s ? cg_retain(s->name) : NULL; }
DX_FN(CGColorSpaceCopyName);
static bool d_CGColorSpaceSupportsOutput(const struct cg_colorspace *s) { return s != NULL; }
DX_FN(CGColorSpaceSupportsOutput);
static bool d_CGColorSpaceIsWideGamutRGB(const struct cg_colorspace *s) {
    if (!s || !s->name) return false;
    const void *wide[] = {
        d_kCGColorSpaceDisplayP3, d_kCGColorSpaceExtendedDisplayP3,
        d_kCGColorSpaceLinearDisplayP3, d_kCGColorSpaceExtendedLinearDisplayP3,
        d_kCGColorSpaceDCIP3, d_kCGColorSpaceITUR_2020,
        d_kCGColorSpaceLinearITUR_2020, d_kCGColorSpaceExtendedITUR_2020,
        d_kCGColorSpaceExtendedLinearITUR_2020, d_kCGColorSpaceITUR_2100_PQ,
        d_kCGColorSpaceITUR_2100_HLG, d_kCGColorSpaceDisplayP3_PQ,
        d_kCGColorSpaceDisplayP3_HLG, d_kCGColorSpaceExtendedSRGB,
        d_kCGColorSpaceExtendedLinearSRGB, d_kCGColorSpaceAdobeRGB1998,
        d_kCGColorSpaceROMMRGB, d_kCGColorSpaceACESCGLinear,
    };
    for (size_t i = 0; i < sizeof wide / sizeof *wide; i++)
        if (d_CFEqual(s->name, wide[i])) return true;
    return false;
}
DX_FN(CGColorSpaceIsWideGamutRGB);
CF_TYPE_ID(CGColorSpace, CF_CG_COLORSPACE);

/* ---- colors -------------------------------------------------------------- */

static void color_destroy(void *o) {
    struct cg_color *k = o;
    cg_release(k->space);
    cg_release(k->pattern);
}

static Boolean color_equal(const void *a, const void *b) {
    const struct cg_color *x = a, *y = b;
    if (x->count != y->count || x->space->model != y->space->model || x->pattern != y->pattern) return 0;
    for (int i = 0; i < x->count; i++)
        if (x->c[i] != y->c[i]) return 0;
    return 1;
}
static const struct cf_ops color_ops = {color_destroy, color_equal, NULL, NULL};

static struct cg_color *color_new(struct cg_colorspace *space, const CGFloat *c) {
    if (!space || !c) return NULL;
    struct cg_color *k = cf_alloc(NULL, sizeof *k, CF_CG_COLOR, &color_ops);
    if (!k) return NULL;
    k->space = cg_retain(space);
    k->count = space->components + 1;
    for (int i = 0; i < k->count; i++) k->c[i] = c[i];
    return k;
}

void cg_color_rgba(const struct cg_color *color, CGFloat out[4]) {
    if (!color) { out[0] = out[1] = out[2] = 0; out[3] = 1; return; }
    cg_space_to_rgba(color->space, color->c, out);
    out[3] = out[3] < 0 ? 0 : out[3] > 1 ? 1 : out[3];
}

static struct cg_color *d_CGColorCreate(struct cg_colorspace *space, const CGFloat *components) {
    return color_new(space, components);
}
DX_FN(CGColorCreate);
static struct cg_color *d_CGColorCreateWithPattern(struct cg_colorspace *space, struct cg_pattern *pattern, const CGFloat *c) {
    if (!space || space->model != CG_PATTERN || !pattern) return NULL;
    struct cg_color *k = color_new(space, c);
    if (k) k->pattern = cg_retain(pattern);
    return k;
}
DX_FN(CGColorCreateWithPattern);

static struct cg_color *d_CGColorCreateGenericRGB(CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    CGFloat c[] = {r, g, b, a};
    return color_new(cg_space_rgb(), c);
}
DX_FN(CGColorCreateGenericRGB);

static struct cg_color *d_CGColorCreateSRGB(CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    CGFloat c[] = {r, g, b, a};
    struct cg_colorspace *s = d_CGColorSpaceCreateWithName(d_kCGColorSpaceSRGB);
    struct cg_color *k = color_new(s, c);
    cg_release(s);
    return k;
}
DX_FN(CGColorCreateSRGB);

static struct cg_color *d_CGColorCreateGenericGray(CGFloat g, CGFloat a) {
    CGFloat c[] = {g, a};
    return color_new(cg_space_gray(), c);
}
DX_FN(CGColorCreateGenericGray);

static struct cg_color *d_CGColorCreateGenericGrayGamma2_2(CGFloat g, CGFloat a) {
    return d_CGColorCreateGenericGray(g, a);
}
DX_FN(CGColorCreateGenericGrayGamma2_2);

static struct cg_color *d_CGColorCreateCopy(const struct cg_color *k) { return k ? color_new(k->space, k->c) : NULL; }
DX_FN(CGColorCreateCopy);

static struct cg_color *d_CGColorCreateCopyWithAlpha(const struct cg_color *k, CGFloat alpha) {
    if (!k) return NULL;
    CGFloat c[5];
    memcpy(c, k->c, sizeof c);
    c[k->count - 1] = alpha;
    return color_new(k->space, c);
}
DX_FN(CGColorCreateCopyWithAlpha);

static struct cg_color *d_CGColorCreateCopyByMatchingToColorSpace(struct cg_colorspace *space, int intent,
                                                                   const struct cg_color *k, const void *options) {
    if (!space || !k) return NULL;
    CGFloat rgba[4], c[4];
    cg_color_rgba(k, rgba);
    cg_space_from_rgba(space, rgba, c);
    return color_new(space, c);
}
DX_FN(CGColorCreateCopyByMatchingToColorSpace);

static struct cg_color *const_white, *const_black, *const_clear;
static pthread_once_t const_colors_once = PTHREAD_ONCE_INIT;

static void init_const_colors(void) {
    const_white = d_CGColorCreateGenericGray(1, 1);
    atomic_store(&const_white->base.refs, LONG_MAX);
    const_black = d_CGColorCreateGenericGray(0, 1);
    atomic_store(&const_black->base.refs, LONG_MAX);
    const_clear = d_CGColorCreateGenericGray(0, 0);
    atomic_store(&const_clear->base.refs, LONG_MAX);
}

static const struct cg_color *d_CGColorGetConstantColor(const void *name) {
    if (!name) return NULL;
    pthread_once(&const_colors_once, init_const_colors);
    if (d_CFEqual(name, d_kCGColorWhite)) return const_white;
    if (d_CFEqual(name, d_kCGColorBlack)) return const_black;
    if (d_CFEqual(name, d_kCGColorClear)) return const_clear;
    return NULL;
}
DX_FN(CGColorGetConstantColor);

static struct cg_color *d_CGColorRetain(struct cg_color *k) { return cg_retain(k); }
DX_FN(CGColorRetain);
static void d_CGColorRelease(struct cg_color *k) { cg_release(k); }
DX_FN(CGColorRelease);
static bool d_CGColorEqualToColor(const struct cg_color *a, const struct cg_color *b) {
    return a == b || (a && b && color_equal(a, b));
}
DX_FN(CGColorEqualToColor);
static size_t d_CGColorGetNumberOfComponents(const struct cg_color *k) { return k ? (size_t)k->count : 0; }
DX_FN(CGColorGetNumberOfComponents);
static const CGFloat *d_CGColorGetComponents(const struct cg_color *k) { return k ? k->c : NULL; }
DX_FN(CGColorGetComponents);
static CGFloat d_CGColorGetAlpha(const struct cg_color *k) { return k ? k->c[k->count - 1] : 0; }
DX_FN(CGColorGetAlpha);
static struct cg_colorspace *d_CGColorGetColorSpace(const struct cg_color *k) { return k ? k->space : NULL; }
DX_FN(CGColorGetColorSpace);
static const void *d_CGColorGetPattern(const struct cg_color *k) { return k ? k->pattern : NULL; }
DX_FN(CGColorGetPattern);
CF_TYPE_ID(CGColor, CF_CG_COLOR);

/* ---- gradients ------------------------------------------------------------ */

static void gradient_destroy(void *o) {
    struct cg_gradient *g = o;
    free(g->rgba);
    free(g->locations);
}
static const struct cf_ops gradient_ops = {gradient_destroy, NULL, NULL, NULL};

static struct cg_gradient *cg_gradient_new(int count) {
    if (count < 1) return NULL;
    struct cg_gradient *g = cf_alloc(NULL, sizeof *g, CF_CG_GRADIENT, &gradient_ops);
    if (!g) return NULL;
    g->count = count;
    g->rgba = calloc((size_t)count, sizeof *g->rgba);
    g->locations = calloc((size_t)count, sizeof *g->locations);
    if (!g->rgba || !g->locations) { cg_release(g); return NULL; }
    return g;
}

static void gradient_default_locations(struct cg_gradient *g, const CGFloat *locations) {
    for (int i = 0; i < g->count; i++)
        g->locations[i] = locations ? locations[i] : (g->count == 1 ? 0 : (CGFloat)i / (g->count - 1));
}

typedef const void *CFArrayRef;

static struct cg_gradient *d_CGGradientCreateWithColors(struct cg_colorspace *space, CFArrayRef colors,
                                                        const CGFloat *locations) {
    if (!colors) return NULL;
    struct cg_gradient *g = cg_gradient_new((int)d_CFArrayGetCount((const struct cf_array *)colors));
    if (!g) return NULL;
    for (int i = 0; i < g->count; i++) cg_color_rgba(d_CFArrayGetValueAtIndex((const struct cf_array *)colors, i), g->rgba[i]);
    gradient_default_locations(g, locations);
    return g;
}
DX_FN(CGGradientCreateWithColors);

struct cg_gradient *d_CGGradientCreateWithColorComponents(struct cg_colorspace *space,
                                                          const CGFloat *components,
                                                          const CGFloat *locations, size_t count) {
    if (!space || !components) return NULL;
    struct cg_gradient *g = cg_gradient_new((int)count);
    if (!g) return NULL;
    int n = space->components + 1;
    for (int i = 0; i < g->count; i++) {
        cg_space_to_rgba(space, components + i * n, g->rgba[i]);
    }
    gradient_default_locations(g, locations);
    return g;
}
DX_FN(CGGradientCreateWithColorComponents);

static struct cg_gradient *d_CGGradientRetain(struct cg_gradient *g) { return cg_retain(g); }
DX_FN(CGGradientRetain);
static void d_CGGradientRelease(struct cg_gradient *g) { cg_release(g); }
DX_FN(CGGradientRelease);
CF_TYPE_ID(CGGradient, CF_CG_GRADIENT);

/* The color at t, interpolated between stops (straight alpha in, out). */
void cg_gradient_at(const struct cg_gradient *g, CGFloat t, CGFloat out[4]) {
    if (t <= g->locations[0] || g->count == 1) { memcpy(out, g->rgba[0], 4 * sizeof *out); return; }
    if (t >= g->locations[g->count - 1]) { memcpy(out, g->rgba[g->count - 1], 4 * sizeof *out); return; }
    int i = 1;
    while (i < g->count - 1 && g->locations[i] < t) i++;
    CGFloat span = g->locations[i] - g->locations[i - 1];
    CGFloat f = span > 0 ? (t - g->locations[i - 1]) / span : 1;
    /* Interpolate premultiplied, as Apple does, then give back straight. */
    CGFloat a0 = g->rgba[i - 1][3], a1 = g->rgba[i][3];
    CGFloat a = a0 + (a1 - a0) * f;
    for (int k = 0; k < 3; k++) {
        CGFloat p = g->rgba[i - 1][k] * a0 + (g->rgba[i][k] * a1 - g->rgba[i - 1][k] * a0) * f;
        out[k] = a > 0 ? p / a : g->rgba[i - 1][k] + (g->rgba[i][k] - g->rgba[i - 1][k]) * f;
    }
    out[3] = a;
}
