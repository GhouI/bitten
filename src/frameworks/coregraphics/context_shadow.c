/* CGContext: the shadow and the focus ring of what was drawn into a layer,
 * both made of the layer's coverage. */
#include "context.h"

static bool has_shadow(const struct gstate *g) {
    return g->shadow_color[3] > 0 && (g->shadow_blur > 0 || g->shadow_offset.width != 0 || g->shadow_offset.height != 0);
}
/* The blur is twice the deviation of the Gaussian, for which three means over
 * this many pixels to each side stand. */
static int mean_radius(CGFloat blur) { return blur > 0 ? (int)fmax(1, floor(fmin(blur, 500) / 2 * 0.94 + 0.5)) : 0; }

CGFloat cg_style_reach(const struct gstate *g) {
    if (g->focus_ring) return ceil(g->focus_width) + 1;
    return has_shadow(g) ? 3 * mean_radius(g->shadow_blur) + 1 + fmax(fabs(g->shadow_offset.width), fabs(g->shadow_offset.height)) : 0;
}

static void mean(const float *in, float *out, size_t n, size_t stride, int radius) {
    double sum = 0;
    for (size_t i = 0; i < n && i <= (size_t)radius; i++) sum += in[i * stride];
    for (size_t i = 0; i < n; i++) {
        out[i * stride] = (float)(sum / (2 * radius + 1));
        if (i + radius + 1 < n) sum += in[(i + radius + 1) * stride];
        if (i >= (size_t)radius) sum -= in[(i - radius) * stride];
    }
}

/* The layer's coverage within the box where there is any, with a margin. */
struct coverage { float *of; size_t w, h; long x, row; };
static struct coverage coverage_of(const struct layer *l, long margin) {
    const struct cg_surface *s = &l->surface;
    size_t x0 = s->bx1, x1 = s->bx0, y0 = s->by1, y1 = s->by0;
    for (size_t row = s->by0; row < s->by1; row++) {
        const uint8_t *p = s->data + row * s->row_bytes;
        for (size_t x = s->bx0; x < s->bx1; x++) {
            if (!p[x * 4 + 3]) continue;
            if (x < x0) x0 = x;
            if (x >= x1) x1 = x + 1;
            if (row < y0) y0 = row;
            y1 = row + 1;
        }
    }
    struct coverage c = {NULL, 0, 0, 0, 0};
    if (x0 >= x1) return c;
    c.w = x1 - x0 + 2 * (size_t)margin;
    c.h = y1 - y0 + 2 * (size_t)margin;
    c.x = (long)x0 - margin;
    c.row = (long)y0 - margin;
    c.of = calloc(c.w * c.h, sizeof *c.of);
    for (size_t row = y0; c.of && row < y1; row++)
        for (size_t x = x0; x < x1; x++)
            c.of[(size_t)((long)row - c.row) * c.w + (size_t)((long)x - c.x)] = s->data[row * s->row_bytes + x * 4 + 3] / 255.0f;
    return c;
}
static void put(const struct cg_target *t, const CGFloat color[4], long x, long row, CGFloat coverage) {
    if (coverage <= 0 || x < 0 || row < 0 || x >= (long)t->surface->width || row >= (long)t->surface->height) return;
    CGFloat px[4] = {color[0] * color[3], color[1] * color[3], color[2] * color[3], color[3]};
    cg_blend_pixel(t, (size_t)x, (size_t)row, px, fmin(coverage, 1));
}

static void paint_shadow(const struct gstate *g, const struct layer *l, const struct cg_target *t) {
    int radius = mean_radius(g->shadow_blur);
    struct coverage c = coverage_of(l, 3 * radius);
    float *other = c.of && radius ? malloc(c.w * c.h * sizeof *other) : NULL;
    if (!c.of || (radius && !other)) { free(c.of); return; }
    float *from = c.of, *to = other;
    for (int pass = 0; radius && pass < 6; pass++) {
        if (pass < 3) for (size_t row = 0; row < c.h; row++) mean(from + row * c.w, to + row * c.w, c.w, 1, radius);
        else for (size_t x = 0; x < c.w; x++) mean(from + x, to + x, c.h, c.w, radius);
        float *swap = from;
        from = to;
        to = swap;
    }
    /* the offset is the device's, whatever the transformation */
    long dx = lround(g->shadow_offset.width), dy = lround(g->shadow_offset.height);
    for (size_t row = 0; row < c.h; row++)
        for (size_t x = 0; x < c.w; x++) put(t, g->shadow_color, c.x + (long)x + dx, c.row + (long)row - dy, from[row * c.w + x]);
    free(c.of);
    free(other);
}

/* Every pixel within the ring's width of the shape, but for the shape. */
static void paint_ring(const struct gstate *g, const struct layer *l, const struct cg_target *t) {
    int reach = (int)ceil(g->focus_width) + 1;
    struct coverage c = coverage_of(l, reach);
    for (size_t row = 0; c.of && row < c.h; row++)
        for (size_t x = 0; x < c.w; x++) {
            float own = c.of[row * c.w + x], most = 0;
            if (own >= 1) continue;
            for (int j = -reach; j <= reach; j++)
                for (int i = -reach; i <= reach; i++) {
                    long nx = (long)x + i, ny = (long)row + j;
                    if (nx < 0 || ny < 0 || nx >= (long)c.w || ny >= (long)c.h) continue;
                    float near = c.of[(size_t)ny * c.w + (size_t)nx];
                    if (near <= most) continue;
                    near *= (float)fmax(0, fmin(1, g->focus_width + 0.5 - sqrt((double)(i * i + j * j))));
                    if (near > most) most = near;
                }
            put(t, g->shadow_color, c.x + (long)x, c.row + (long)row, most * (1 - own));
        }
    free(c.of);
}

void cg_style_paint(CGContextRef c, const struct layer *l, const struct cg_target *t, bool over) {
    const struct gstate *g = c->gs;
    if (g->focus_ring ? over != (g->focus_ring == FOCUS_RING_ABOVE) : over || !has_shadow(g)) return;
    if (g->focus_ring) paint_ring(g, l, t);
    else paint_shadow(g, l, t);
}
