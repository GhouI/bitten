/* CoreGraphics inside mrun: shared types for the CG objects (all of them
 * CF objects, see corefoundation/cf.h) and the software rasterizer.
 *
 * Coordinates: user space is mapped to device space by the CTM; device
 * space has its origin at the bottom left with y up, as Apple's bitmap
 * contexts do. Rows of a surface run top to bottom, so the rasterizer flips
 * y when it turns device coordinates into pixels. Pixels are 8-bit and
 * premultiplied, in the byte order the bitmap context was created with. */
#ifndef DX_CG_H
#define DX_CG_H

#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <string.h>

#include "../corefoundation/cf.h"

typedef double CGFloat;
typedef struct { CGFloat x, y; } CGPoint;
typedef struct { CGFloat width, height; } CGSize;
typedef struct { CGPoint origin; CGSize size; } CGRect;
typedef struct { CGFloat a, b, c, d, tx, ty; } CGAffineTransform;

static inline CGPoint cg_apply(CGAffineTransform t, CGPoint p) {
    CGPoint r = {t.a * p.x + t.c * p.y + t.tx, t.b * p.x + t.d * p.y + t.ty};
    return r;
}

/* t1 then t2 (CGAffineTransformConcat's order). */
static inline CGAffineTransform cg_concat(CGAffineTransform t1, CGAffineTransform t2) {
    CGAffineTransform r = {
        t1.a * t2.a + t1.b * t2.c, t1.a * t2.b + t1.b * t2.d,
        t1.c * t2.a + t1.d * t2.c, t1.c * t2.b + t1.d * t2.d,
        t1.tx * t2.a + t1.ty * t2.c + t2.tx, t1.tx * t2.b + t1.ty * t2.d + t2.ty,
    };
    return r;
}

static inline CGAffineTransform cg_invert(CGAffineTransform t) {
    CGFloat det = t.a * t.d - t.b * t.c;
    if (det == 0) return t;
    CGAffineTransform r = {t.d / det, -t.b / det, -t.c / det, t.a / det, 0, 0};
    r.tx = -(r.a * t.tx + r.c * t.ty);
    r.ty = -(r.b * t.tx + r.d * t.ty);
    return r;
}

static const CGAffineTransform CG_IDENTITY = {1, 0, 0, 1, 0, 0};

/* ---- color spaces, colors, gradients (color.c) ------------------------- */

enum cg_model { CG_GRAY = 0, CG_RGB = 1, CG_LAB = 3, CG_PATTERN = 6 }; /* CGColorSpaceModel */

struct cg_colorspace {
    struct cf_object base;
    enum cg_model model;
    int components;                   /* without alpha */
    const void *name;                 /* CFString, or NULL for device spaces */
    CGFloat white[3], range[4];       /* CG_LAB: white point; a and b limits */
    struct cg_colorspace *under;      /* a pattern space's, for patterns without colours */
};
/* Straight sRGB from a space's components and alpha, and back. */
void cg_space_to_rgba(const struct cg_colorspace *space, const CGFloat *c, CGFloat out[4]);
void cg_space_from_rgba(const struct cg_colorspace *space, const CGFloat rgba[4], CGFloat *out);

struct cg_color {
    struct cf_object base;
    struct cg_colorspace *space;
    CGFloat c[5];                     /* components then alpha */
    int count;                        /* components + 1 */
    struct cg_pattern *pattern;
};

/* A cell a callback draws, repeated (pattern.c). */
struct cg_pattern {
    struct cf_object base;
    void *info;
    CGRect bounds;
    CGAffineTransform matrix;         /* pattern space to the context's own space */
    CGFloat xstep, ystep;
    bool coloured;
    void (*draw)(void *info, void *context);
    void (*release)(void *info);
    struct cg_image *cell;            /* as drawn once, for coloured patterns */
};

struct cg_gradient {
    struct cf_object base;
    int count;
    CGFloat (*rgba)[4];               /* straight (not premultiplied) */
    CGFloat *locations;
};

struct cg_colorspace *cg_space_rgb(void);
struct cg_colorspace *cg_space_gray(void);
struct cg_colorspace *d_CGColorSpaceCreateWithName(const void *name);
extern const void *d_kCGColorSpaceSRGB;
extern const void *d_kCGColorSpaceLinearSRGB;
extern const void *d_kCGColorSpaceDisplayP3;
extern const void *d_kCGColorSpaceLinearDisplayP3;
extern const void *d_kCGColorSpaceDCIP3;
extern const void *d_kCGColorSpaceITUR_709;
extern const void *d_kCGColorSpaceITUR_2020;
extern const void *d_kCGColorSpaceLinearITUR_2020;
/* RGBA of a color, straight alpha. */
void cg_color_rgba(const struct cg_color *color, CGFloat out[4]);
void cg_gradient_at(const struct cg_gradient *g, CGFloat t, CGFloat out[4]);

/* ---- paths (path.c) ---------------------------------------------------- */

enum cg_el_type { CG_MOVE = 0, CG_LINE = 1, CG_QUAD = 2, CG_CURVE = 3, CG_CLOSE = 4 };

struct cg_el {
    int type;
    CGPoint p[3];
};

struct cg_path {
    struct cf_object base;
    struct cg_el *el;
    int count, capacity;
    CGPoint current, start;           /* current point, start of subpath */
    bool has_current;
};

struct cg_path *cg_path_new(void);
void cg_path_clear(struct cg_path *p);
void cg_path_move(struct cg_path *p, CGPoint a);
void cg_path_line(struct cg_path *p, CGPoint a);
void cg_path_quad(struct cg_path *p, CGPoint c, CGPoint a);
void cg_path_curve(struct cg_path *p, CGPoint c1, CGPoint c2, CGPoint a);
void cg_path_close(struct cg_path *p);
void cg_path_rect(struct cg_path *p, CGRect r, const CGAffineTransform *t);
void cg_path_ellipse(struct cg_path *p, CGRect r, const CGAffineTransform *t);
void cg_path_rounded_rect(struct cg_path *p, CGRect r, CGFloat rw, CGFloat rh, const CGAffineTransform *t);
void cg_path_arc(struct cg_path *p, CGFloat x, CGFloat y, CGFloat r, CGFloat a0, CGFloat a1, bool clockwise,
                 const CGAffineTransform *t);
void cg_path_arc_to(struct cg_path *p, CGPoint p1, CGPoint p2, CGFloat r, const CGAffineTransform *t);
void cg_path_append(struct cg_path *p, const struct cg_path *src, const CGAffineTransform *t);
CGRect cg_path_bounds(const struct cg_path *p, bool control_points);

/* Polylines: a path flattened into straight segments. */
struct cg_poly {
    CGPoint *pt;
    int count, capacity;
    bool closed;
};

struct cg_polys {
    struct cg_poly *poly;
    int count, capacity;
};

void cg_polys_free(struct cg_polys *s);
void cg_poly_add(struct cg_poly *p, CGPoint a);
struct cg_poly *cg_polys_new_poly(struct cg_polys *s);
/* Flatten with the given tolerance, in the path's own coordinates. */
void cg_flatten(const struct cg_path *p, CGFloat tolerance, struct cg_polys *out);
void cg_polys_transform(struct cg_polys *s, CGAffineTransform t);

struct cg_stroke_style {
    CGFloat width, miter_limit;
    int cap, join;                    /* CGLineCap, CGLineJoin */
    const CGFloat *dashes;
    int dash_count;
    CGFloat dash_phase;
};

/* The outline of a stroke as closed polygons, all counter-clockwise, to be
 * filled with the nonzero rule. */
void cg_stroke(const struct cg_polys *in, const struct cg_stroke_style *style, CGFloat tolerance,
               struct cg_polys *out);

/* ---- surfaces and rasterizing (raster.c) ------------------------------ */

struct cg_format {
    int bytes;                        /* per pixel: 1 to 4 */
    int r, g, b, a;                   /* byte offsets; a = -1 without alpha */
    bool gray;                        /* one gray byte (+ alpha when a >= 0) */
    bool alpha_only;
    bool straight;                    /* alpha not premultiplied (images only) */
};

/* The pixel layout for a color space, depth and CGBitmapInfo; false when
 * bitten cannot handle it (16- and 32-bit components, CMYK, floats). */
bool cg_format_for(const struct cg_colorspace *space, size_t bpc, size_t bpp, uint32_t info,
                   struct cg_format *out);

struct cg_surface {
    uint8_t *data;
    size_t width, height, row_bytes;
    struct cg_format format;
    /* A bounded surface (a transparency layer) holds only columns
     * [bx0, bx1) and rows [by0, by1) (rows top down): data is offset so
     * those pixels are where a full surface would have them, and nothing
     * outside is read or written. */
    bool bounded;
    size_t bx0, by0, bx1, by1;
};
static inline bool cg_surface_holds(const struct cg_surface *s, size_t x, size_t row) {
    return !s->bounded || (x >= s->bx0 && x < s->bx1 && row >= s->by0 && row < s->by1);
}

/* A coverage mask over a surface, shared by saved graphics states. */
struct cg_mask {
    int refs;
    size_t width, height;
    uint8_t *data;
    /* Where the mask can be non-zero: columns [x0, x1), rows [y0, y1) of
     * data (rows top down). Drawing outside it is clipped away. */
    size_t x0, y0, x1, y1;
};

/* How many of n coverages, from the first on, are 255. */
static inline size_t cg_full_run8(const uint8_t *cov, size_t n) {
    size_t i = 0;
    uint64_t w;
    for (; i + 8 <= n; i += 8) {
        memcpy(&w, cov + i, 8);
        if (w != ~0ull) break;
    }
    while (i < n && cov[i] == 255) i++;
    return i;
}

struct cg_mask *cg_mask_new(size_t w, size_t h, uint8_t fill);
struct cg_mask *cg_mask_new_unset(size_t w, size_t h);
void cg_mask_polys_region(struct cg_mask *m, const struct cg_polys *polys, bool even_odd, bool antialias,
                          size_t x0, size_t y0, size_t x1, size_t y1);
struct cg_mask *cg_mask_retain(struct cg_mask *m);
void cg_mask_release(struct cg_mask *m);

/* What to paint: a solid color, or a function of the device point. */
struct cg_paint {
    CGFloat rgba[4];                  /* straight; used when shade is NULL */
    void (*shade)(const struct cg_paint *, CGFloat x, CGFloat y, CGFloat out[4]);
    const void *info;
    bool premultiplied;               /* shade gives premultiplied colors */
};

enum cg_blend { CG_BLEND_NORMAL = 0, CG_BLEND_CLEAR = 16, CG_BLEND_COPY = 17 };

struct cg_target {
    struct cg_surface *surface;
    const struct cg_mask *clip;       /* NULL: no clip */
    CGFloat alpha;
    int blend;
    bool antialias;
};

/* Fill device-space polygons (y up) with a paint. even_odd picks the rule. */
void cg_fill_polys(const struct cg_target *t, const struct cg_polys *polys, bool even_odd,
                   const struct cg_paint *paint);
/* Rasterize polygons into a coverage mask (for clipping). */
void cg_mask_polys(struct cg_mask *m, const struct cg_polys *polys, bool even_odd, bool antialias);
/* The same within another mask's box (what lies outside it is cut by that mask). */
void cg_mask_polys_within(struct cg_mask *m, const struct cg_polys *polys, bool even_odd, bool antialias,
                          const struct cg_mask *within);
void cg_read_pixel(const struct cg_surface *s, size_t x, size_t row, CGFloat out[4]);   /* premultiplied */
void cg_write_pixel(struct cg_surface *s, size_t x, size_t row, const CGFloat in[4]);   /* premultiplied */
/* Fills a device-space path, reusing the coverage of an identical fill. */
void cg_fill_path(const struct cg_target *t, const struct cg_path *p, bool even_odd, const struct cg_paint *paint);
void cg_blend_pixel(const struct cg_target *t, size_t x, size_t row, const CGFloat premul[4], CGFloat coverage);
bool cg_composite_row8(const struct cg_target *t, const struct cg_surface *layer, size_t row, size_t x0, size_t x1);
/* n pixels of 4 bytes, the first and third of each swapped: RGBA to BGRA
 * and back. In eights, which the compiler turns into vectors. */
static inline void cg_swap_rb8(uint8_t *d, const uint8_t *p, size_t n) {
    uint32_t w[8];
    for (; n >= 8; n -= 8, d += 32, p += 32) {
        __builtin_memcpy(w, p, 32);
        for (int i = 0; i < 8; i++) w[i] = (w[i] & 0xFF00FF00u) | (w[i] >> 16 & 0xFFu) | (w[i] & 0xFFu) << 16;
        __builtin_memcpy(d, w, 32);
    }
    for (; n; n--, d += 4, p += 4) {
        const uint8_t r = p[0], g = p[1], b = p[2], a = p[3];
        d[0] = b, d[1] = g, d[2] = r, d[3] = a;
    }
}
/* How many of the n RGBA pixels at p, from the first on, are opaque. */
static inline size_t cg_opaque_run8(const uint8_t *p, size_t n) {
    size_t i = 0;
    uint32_t w[8];
    for (; i + 8 <= n; i += 8) {
        uint32_t all = 0xFFFFFFFFu;
        __builtin_memcpy(w, p + i * 4, 32);
        for (int k = 0; k < 8; k++) all &= w[k];
        if (all >> 24 != 255) break;
    }
    while (i < n && p[i * 4 + 3] == 255) i++;
    return i;
}
void cg_blit_coverage8(const struct cg_target *t, const uint8_t *cov, size_t cw, size_t ch, int dst_x, int dst_row,
                       const CGFloat rgba[4]);
struct ttf;
/* Glyphs as text, if the context writes a PDF file and can hold the face;
 * em takes an em of 1 to text space. */
bool cg_pdf_glyphs(void *ctx, const struct ttf *face, CGAffineTransform em, const uint16_t *glyphs, const CGPoint *at, size_t n, CGAffineTransform tm);
void cg_context_fill_path(void *ctx, const struct cg_path *user_path);
bool cg_context_text_target(void *ctx, struct cg_target *out_t, CGAffineTransform *out_ctm, CGFloat out_fill[4]);

/* ---- images and data providers (image.c) ------------------------------ */

struct cg_provider {
    struct cf_object base;
    uint8_t *bytes;
    size_t length;
    const void *data;                 /* a retained CFData, or NULL */
    void *info;
    void (*release)(void *info, const void *data, size_t size);
    bool owns;
};

struct cg_image {
    struct cf_object base;
    struct cg_provider *provider;     /* the pixels as the image describes them */
    size_t width, height, bits_per_component, bits_per_pixel, bytes_per_row;
    uint32_t bitmap_info;
    struct cg_colorspace *space;
    uint8_t *rgba;                    /* premultiplied RGBA, rows top to bottom */
    bool is_mask;
    bool interpolate;
};

struct cg_image *cg_image_from_surface(const struct cg_surface *s, struct cg_colorspace *space, uint32_t info);
struct cg_image *cg_image_from_rgba(const uint8_t *rgba, size_t w, size_t h);
/* PNG files to premultiplied RGBA, rows top to bottom (png.c); malloc'd. */
uint8_t *cg_png_decode(const uint8_t *data, size_t n, size_t *w, size_t *h);
/* JPEG files to opaque RGBA (jpeg.c), or to their own 1, 3 or 4 samples a
 * pixel (grey, RGB, CMYK as stored); malloc'd. */
uint8_t *cg_jpeg_decode(const uint8_t *data, size_t n, size_t *w, size_t *h);
uint8_t *cg_jpeg_samples(const uint8_t *data, size_t n, size_t *w, size_t *h, int *parts);
/* A JPEG file of premultiplied RGBA (jpegwrite.c), or NULL; malloc'd. */
uint8_t *cg_jpeg_encode(const uint8_t *rgba, size_t w, size_t h, double quality, const double background[3], const double dpi[2],
                        size_t *length);
/* JPEG 2000 files (jpeg2000.c); as for PNG. */
bool cg_is_jpeg2000(const uint8_t *data, size_t n);
uint8_t *cg_jpeg2000_decode(const uint8_t *data, size_t n, size_t *w, size_t *h);
/* TIFF files, of several images (tiff.c); as for PNG, and pixels an inch or 0. */
size_t cg_tiff_count(const uint8_t *data, size_t n);
uint8_t *cg_tiff_decode(const uint8_t *data, size_t n, size_t i, size_t *w, size_t *h);
double cg_tiff_dpi(const uint8_t *data, size_t n, size_t i, bool vertical);
int cg_tiff_compression(const uint8_t *data, size_t n, size_t i);
uint8_t *cg_tiff_encode(struct cg_image *const *images, const double (*dpi)[2], const int *compression, size_t count, size_t *length);
/* GIF files (gif.c). Frames come in order, each the whole canvas once it is
 * drawn, in pixels the reader keeps until the next. */
struct cg_gif_frame {
    size_t left, top, width, height, data, map; /* where the packed entries and the palette are */
    unsigned map_size, delay;                   /* a hundredth of a second each */
    int disposal, transparent;
    bool interlaced;
};
struct cg_gif {
    size_t width, height, count, next;
    struct cg_gif_frame *frames;
    int loops; /* 0 for ever */
    bool global_map;
    uint8_t *canvas, *before;
};
struct cg_gif *cg_gif_open(const uint8_t *data, size_t n);
const uint8_t *cg_gif_next(struct cg_gif *g, const uint8_t *data, size_t n);
void cg_gif_rewind(struct cg_gif *g);
void cg_gif_close(struct cg_gif *g);
/* A premultiplied RGBA sample at image coordinates (u, v), v down. */
void cg_image_sample(const struct cg_image *img, CGFloat u, CGFloat v, bool smooth, bool tile, CGFloat out[4]);

/* ---- gradients ----------------------------------------------------------- */

struct cg_context;
struct cg_gradient *d_CGGradientCreateWithColorComponents(struct cg_colorspace *space, const CGFloat *components,
                                                          const CGFloat *locations, size_t count);
void d_CGContextDrawLinearGradient(struct cg_context *c, const struct cg_gradient *g, CGPoint p0, CGPoint p1, uint32_t options);
void d_CGContextDrawRadialGradient(struct cg_context *c, const struct cg_gradient *g, CGPoint p0, CGFloat r0, CGPoint p1, CGFloat r1,
                                   uint32_t options);

/* ---- CF type ids --------------------------------------------------------- */

void *cg_retain(const void *o);
void cg_release(const void *o);

#endif
