/* What a CGContext holds, shared by context.c and the context_*.c files. */
#ifndef BITTEN_CONTEXT_H
#define BITTEN_CONTEXT_H
#include "cg.h"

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

/* context.c */
CGContextRef cg_bitmap_context(void *data, size_t w, size_t h, size_t bpc, size_t bpr, struct cg_colorspace *space, uint32_t info, void (*release)(void *, void *), void *release_info);
void d_CGContextSaveGState(CGContextRef c);
void d_CGContextRestoreGState(CGContextRef c);
void cg_context_set_rgba(CGFloat *dst, CGFloat r, CGFloat g, CGFloat b, CGFloat a);
void d_CGContextSetTextPosition(CGContextRef c, CGFloat x, CGFloat y);
CGRect cg_rect_apply(CGRect r, CGAffineTransform t);

/* context_draw.c */
struct cg_target cg_context_target(CGContextRef c);
void cg_context_fill(CGContextRef c, const struct cg_path *p, bool eo, const struct cg_paint *paint);

#endif
