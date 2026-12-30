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
    CGFloat base_scale;                        /* of the base space shadows and rings are measured in; 0 for 1 */
    int focus_ring;                            /* instead of a shadow: FOCUS_RING_... */
    CGFloat focus_width;
    bool shadow_only;                          /* the shape itself is not drawn */
    bool smooth_fonts, subpixel_position, subpixel_quantize;
    int smoothing_style;
    /* A PDF file's: where q was written, and what the operators there have set. */
    struct {
        int saved_in, shown_in, state, soft_mask;
        CGFloat fill[3], stroke[3];
        bool fill_shown, stroke_shown;
        CGRect clip;
    } pdf;
    struct gstate *next;
};

/* Where a focus ring goes: alone, under what is drawn, over it. */
enum { FOCUS_RING_NONE, FOCUS_RING_ONLY, FOCUS_RING_BELOW, FOCUS_RING_ABOVE };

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
    struct pdf_output *pdf;                    /* drawing goes to a file, and there are no pixels */
};

typedef struct cg_context *CGContextRef;

/* context.c */
CGContextRef cg_bitmap_context(void *data, size_t w, size_t h, size_t bpc, size_t bpr, struct cg_colorspace *space, uint32_t info, void (*release)(void *, void *), void *release_info);
void d_CGContextSaveGState(CGContextRef c);
void d_CGContextRestoreGState(CGContextRef c);
void cg_context_set_rgba(CGFloat *dst, CGFloat r, CGFloat g, CGFloat b, CGFloat a);
void d_CGContextSetTextPosition(CGContextRef c, CGFloat x, CGFloat y);
void d_CGContextSetLineDash(CGContextRef c, CGFloat phase, const CGFloat *lengths, size_t count);
CGRect cg_rect_apply(CGRect r, CGAffineTransform t);

CGContextRef cg_context_new(void);
struct gstate *cg_gstate_new(void);
void cg_gstate_free(struct gstate *g);

/* What drawing does when it goes to a PDF file (pdf_paint.c). Paths are the
 * device's. */
enum { PDF_FILL = 1, PDF_STROKE = 2, PDF_EVEN_ODD = 4 };
struct pdf_page;
void pdf_out_free(struct pdf_output *o);
void pdf_out_close(CGContextRef c);
void pdf_out_saved(CGContextRef c);
void pdf_out_restoring(CGContextRef c);
void pdf_out_path(CGContextRef c, const struct cg_path *p, int how);
void pdf_out_shade(CGContextRef c, const struct cg_path *p, bool even_odd, const struct cg_paint *paint);
void pdf_out_clip(CGContextRef c, const struct cg_path *p, bool even_odd);
void pdf_out_clip_mask(CGContextRef c, CGRect r, const struct cg_image *mask);
void pdf_out_image(CGContextRef c, CGRect r, const struct cg_image *image, bool tile);
void pdf_out_gradient(CGContextRef c, const struct cg_gradient *g, bool radial, CGPoint p0, CGFloat r0, CGPoint p1, CGFloat r1, int options);
void pdf_out_begin_layer(CGContextRef c);
void pdf_out_end_layer(CGContextRef c);
void pdf_out_page(CGContextRef c, const struct pdf_page *page);

/* context_draw.c */
struct cg_target cg_context_target(CGContextRef c);
void cg_context_fill(CGContextRef c, const struct cg_path *p, bool eo, const struct cg_paint *paint);
void d_CGContextDrawPath(CGContextRef c, int mode);

/* context_clip.c, context_image.c, context_layer.c */
void d_CGContextClip(CGContextRef c);
void d_CGContextEOClip(CGContextRef c);
void d_CGContextClipToMask(CGContextRef c, CGRect r, const struct cg_image *img);
void d_CGContextDrawImage(CGContextRef c, CGRect r, const struct cg_image *img);
void d_CGContextBeginTransparencyLayer(CGContextRef c, const void *aux);
void d_CGContextEndTransparencyLayer(CGContextRef c);
/* A shape that casts a shadow or has a focus ring is drawn in a layer of its
 * own: begin says that it began one, for which the caller then draws the
 * shape as usual and ends it. device: what it covers, or NULL. */
bool cg_style_begin(CGContextRef c, const CGRect *device);

/* context_shadow.c */
CGFloat cg_style_reach(const struct gstate *g); /* pixels around a shape, 0 with neither */
void cg_style_paint(CGContextRef c, const struct layer *l, const struct cg_target *t, bool over);

#endif
