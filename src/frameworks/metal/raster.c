/* Primitives to pixels: coverage, interpolation, the fragment shader, the
 * depth and stencil tests, and blending. */
#include <math.h>
#include <string.h>

#include "raster.h"

static inline bn_f4 all(float v) { return (bn_f4){v, v, v, v}; }
static inline bn_f4 choose(bn_i4 mask, bn_f4 a, bn_f4 b) { return (bn_f4)((mask & (bn_i4)a) | (~mask & (bn_i4)b)); }

/* A value that changes linearly over the target. */
struct plane { float at, dx, dy; };

#define GROUPS (BN_VARYING_WORDS / 4)
struct shading {
    const struct bn_raster *r;
    const struct bn_primitive *p;
    float x0, y0;                                  /* where the planes start */
    struct plane z, iw;
    uint32_t groups;                               /* the fragment's varyings, in fours */
    bn_f4 at[GROUPS], dx[GROUPS], dy[GROUPS], flat[GROUPS];
    bn_i4 is_flat[GROUPS], is_linear[GROUPS];
    uint64_t passed;
};

/* ---- setting up ---- */

/* The slopes of a corner's differences from the first corner. */
struct slopes { float x1, y1, x2, y2, scale; int corners; };

static struct plane plane(const struct slopes *s, float a, float b, float c) {
    if (s->corners == 1) return (struct plane){a, 0, 0};
    float ab = b - a, ac = c - a;
    if (s->corners == 2) return (struct plane){a, ab * s->x1 * s->scale, ab * s->y1 * s->scale};
    return (struct plane){a, (ab * s->y2 - ac * s->y1) * s->scale, (ac * s->x1 - ab * s->x2) * s->scale};
}

static void set_up(struct shading *s, const struct bn_raster *r, const struct bn_primitive *p) {
    const struct bn_pipeline *pipe = r->draw->pipeline;
    struct slopes k = {.corners = p->corners};
    s->r = r;
    s->p = p;
    s->x0 = (float)p->x[0] / 256.0f;
    s->y0 = (float)p->y[0] / 256.0f;
    if (p->corners > 1) k.x1 = (float)(p->x[1] - p->x[0]) / 256.0f, k.y1 = (float)(p->y[1] - p->y[0]) / 256.0f;
    if (p->corners == 2) {
        float length = k.x1 * k.x1 + k.y1 * k.y1;
        k.scale = length > 0 ? 1.0f / length : 0;
    } else if (p->corners == 3) {
        k.x2 = (float)(p->x[2] - p->x[0]) / 256.0f, k.y2 = (float)(p->y[2] - p->y[0]) / 256.0f;
        k.scale = 1.0f / (k.x1 * k.y2 - k.x2 * k.y1);
    }
    s->z = plane(&k, p->z[0], p->z[1], p->z[2]);
    s->iw = plane(&k, p->iw[0], p->iw[1], p->iw[2]);
    if (p->corners == 3 && (r->draw->depth_bias != 0 || r->draw->slope_bias != 0)) {
        const struct bn_draw *d = r->draw;
        float slope = fmaxf(fabsf(s->z.dx), fabsf(s->z.dy)), most = fmaxf(fabsf(p->z[0]), fmaxf(fabsf(p->z[1]), fabsf(p->z[2]))), unit;
        if (d->depth.format && d->depth.format->bytes == 2) unit = 1.0f / 65535.0f;
        else unit = most > 0 ? ldexpf(1.0f, ilogbf(most) - 23) : 0;
        float bias = d->depth_bias * unit + d->slope_bias * slope;
        if (d->bias_clamp > 0) bias = fminf(bias, d->bias_clamp);
        else if (d->bias_clamp < 0) bias = fmaxf(bias, d->bias_clamp);
        s->z.at += bias;
    }
    if (!pipe->fragment) return;
    uint32_t words = (uint32_t)pipe->fragment->desc.varying_words;
    s->groups = (words + 3) / 4;
    for (uint32_t g = 0; g < s->groups; g++) {
        for (uint32_t i = 0; i < 4; i++) {
            uint32_t w = g * 4 + i;
            int from = w < words ? pipe->from[w] : -1;
            struct plane v = {0, 0, 0};
            bool flat = from < 0 || pipe->how[w] == BN_FLAT, linear = !flat && pipe->how[w] == BN_LINEAR;
            uint32_t bits = from < 0 ? 0 : p->flat->words[from];
            ((uint32_t *)&s->flat[g])[i] = bits;
            if (!flat) {
                float c[3] = {0, 0, 0};
                for (int k_ = 0; k_ < p->corners; k_++) {
                    memcpy(&c[k_], &p->v[k_]->words[from], 4);
                    if (!linear) c[k_] *= p->iw[k_];
                }
                v = plane(&k, c[0], c[1], c[2]);
            }
            s->is_flat[g][i] = -(int)flat;
            s->is_linear[g][i] = -(int)linear;
            s->at[g][i] = v.at, s->dx[g][i] = v.dx, s->dy[g][i] = v.dy;
        }
    }
}

static inline float value(const struct plane *p, float dx, float dy) { return p->at + p->dx * dx + p->dy * dy; }

/* ---- depth and stencil ---- */

static inline uint8_t *pixel(const struct bn_target *t, int x, int y, uint32_t layer) {
    return t->data + layer * t->layer_bytes + (size_t)y * t->row_bytes + (size_t)x * t->format->bytes;
}
static inline bool compares(uint8_t how, float v, float old) {
    switch (how) { /* MTLCompareFunction */
    case 0: return false;
    case 1: return v < old;
    case 2: return v == old;
    case 3: return v <= old;
    case 4: return v > old;
    case 5: return v != old;
    case 6: return v >= old;
    default: return true;
    }
}
static inline uint8_t stencil_value(uint8_t op, uint8_t old, uint8_t ref) {
    switch (op) { /* MTLStencilOperation */
    case 1: return 0;
    case 2: return ref;
    case 3: return old == 255 ? 255 : (uint8_t)(old + 1);
    case 4: return old == 0 ? 0 : (uint8_t)(old - 1);
    case 5: return (uint8_t)~old;
    case 6: return (uint8_t)(old + 1);
    case 7: return (uint8_t)(old - 1);
    default: return old;
    }
}

/* The tests, and their writes. */
static bool test(const struct shading *s, int x, int y, float z, uint32_t reference) {
    const struct bn_draw *d = s->r->draw;
    const struct bn_stencil *st = NULL;
    uint8_t *stencil = NULL, old = 0;
    if (d->stencil_test && d->stencil.data) {
        st = s->p->front ? &d->front : &d->back;
        if (reference == UINT32_MAX) reference = st->reference;
        stencil = pixel(&d->stencil, x, y, s->p->layer) + d->stencil.stencil_offset;
        old = *stencil;
        if (!compares(st->compare, (float)(reference & st->read_mask & 255), (float)(old & st->read_mask))) {
            *stencil = (uint8_t)((old & ~st->write_mask) | (stencil_value(st->fail, old, (uint8_t)reference) & st->write_mask));
            return false;
        }
    }
    bool passes = true;
    if (d->depth.data && (d->depth_compare != 7 || d->depth_write)) {
        uint8_t *p = pixel(&d->depth, x, y, s->p->layer);
        if (d->depth.format->bytes == 2) {
            uint16_t have, v = (uint16_t)((z > 0 ? z < 1 ? z : 1 : 0) * 65535.0f + 0.5f);
            memcpy(&have, p, 2);
            passes = compares(d->depth_compare, v, have);
            if (passes && d->depth_write) memcpy(p, &v, 2);
        } else {
            float have;
            memcpy(&have, p, 4);
            passes = compares(d->depth_compare, z, have);
            if (passes && d->depth_write) memcpy(p, &z, 4);
        }
    }
    if (stencil) {
        uint8_t op = passes ? st->pass : st->depth_fail;
        if (op) *stencil = (uint8_t)((old & ~st->write_mask) | (stencil_value(op, old, (uint8_t)reference) & st->write_mask));
    }
    return passes;
}

/* ---- blending ---- */

static inline bn_f4 factor(uint8_t f, bn_f4 src, bn_f4 dst, bn_f4 constant, bn_f4 second) {
    switch (f) { /* MTLBlendFactor */
    case 0: return all(0);
    case 1: return all(1);
    case 2: return src;
    case 3: return all(1) - src;
    case 4: return all(src[3]);
    case 5: return all(1 - src[3]);
    case 6: return dst;
    case 7: return all(1) - dst;
    case 8: return all(dst[3]);
    case 9: return all(1 - dst[3]);
    case 10: { bn_f4 v = all(fminf(src[3], 1 - dst[3])); v[3] = 1; return v; }
    case 11: return constant;
    case 12: return all(1) - constant;
    case 13: return all(constant[3]);
    case 14: return all(1 - constant[3]);
    case 15: return second;
    case 16: return all(1) - second;
    case 17: return all(second[3]);
    case 18: return all(1 - second[3]);
    default: return all(1);
    }
}
static inline bn_f4 combine(uint8_t op, bn_f4 src, bn_f4 dst, bn_f4 sf, bn_f4 df) {
    switch (op) { /* MTLBlendOperation */
    case 1: return src * sf - dst * df;
    case 2: return dst * df - src * sf;
    case 3: return choose(src < dst, src, dst);
    case 4: return choose(src > dst, src, dst);
    default: return src * sf + dst * df;
    }
}
static const bn_i4 alpha_only = {0, 0, 0, -1};

static void write_color(const struct bn_draw *d, int i, int x, int y, uint32_t layer, bn_f4 src, bn_f4 second) {
    const struct bn_target *t = &d->color[i];
    const struct bn_blend *b = &d->pipeline->blend[i];
    uint8_t *p = pixel(t, x, y, layer);
    if (b->enabled && !(t->format->flags & BN_INTEGER)) {
        bn_f4 dst = t->format->load(p), constant = {d->blend_color[0], d->blend_color[1], d->blend_color[2], d->blend_color[3]};
        if (t->format->flags & BN_NORMALIZED) {
            src = choose(src > all(0), src, all(0));
            src = choose(src < all(1), src, all(1));
        }
        bn_f4 rgb = combine(b->op_rgb, src, dst, factor(b->source_rgb, src, dst, constant, second), factor(b->dest_rgb, src, dst, constant, second));
        bn_f4 alpha = b->op_alpha == b->op_rgb && b->source_alpha == b->source_rgb && b->dest_alpha == b->dest_rgb ? rgb
                    : combine(b->op_alpha, src, dst, factor(b->source_alpha, src, dst, constant, second), factor(b->dest_alpha, src, dst, constant, second));
        src = choose(alpha_only, alpha, rgb);
    }
    if (b->mask != 15) {
        bn_i4 keep = {-(b->mask >> 3 & 1), -(b->mask >> 2 & 1), -(b->mask >> 1 & 1), -(b->mask & 1)};
        src = choose(keep, src, t->format->load(p));
    }
    t->format->store(p, src);
}

/* ---- shading ---- */

struct fragment {
    struct bn_fragment_in in;
    struct bn_fragment_out out;
    struct bn_fragment_state state;
    bn_f4 varyings[GROUPS];
};
struct quad { const struct shading *s; struct fragment f[4]; };

static void fill_in(const struct shading *s, struct fragment *f, int x, int y, float z) {
    const struct bn_primitive *p = s->p;
    float px = (float)x + 0.5f, py = (float)y + 0.5f, dx = px - s->x0, dy = py - s->y0, iw = value(&s->iw, dx, dy), w = 1.0f / iw;
    f->in.position[0] = px, f->in.position[1] = py, f->in.position[2] = z, f->in.position[3] = iw;
    f->in.front_facing = p->front;
    f->in.primitive_id = p->id;
    f->in.sample_id = 0;
    f->in.sample_mask = 1;
    f->in.layer = p->layer;
    f->in.viewport = p->flat->viewport;
    f->in.varyings = (const uint32_t *)f->varyings;
    const struct bn_draw *d = s->r->draw;
    for (uint32_t m = d->pipeline->fragment->desc.reads_color; m; m &= m - 1) {
        int i = __builtin_ctz(m);
        bn_f4 c = {0, 0, 0, 0};
        if (i < BN_COLORS && d->color[i].data && (uint32_t)x < d->width && (uint32_t)y < d->height) c = d->color[i].format->load(pixel(&d->color[i], x, y, p->layer));
        memcpy(f->in.color[i & (BN_COLORS - 1)], &c, 16);
    }
    if (p->corners == 1) f->in.point_coord[0] = dx / p->size + 0.5f, f->in.point_coord[1] = dy / p->size + 0.5f;
    if (p->corners == 3) {
        float x1 = (float)(p->x[1] - p->x[0]) / 256.0f, y1 = (float)(p->y[1] - p->y[0]) / 256.0f, x2 = (float)(p->x[2] - p->x[0]) / 256.0f,
              y2 = (float)(p->y[2] - p->y[0]) / 256.0f, k = 1.0f / (x1 * y2 - x2 * y1);
        float b = (dx * y2 - dy * x2) * k * p->iw[1] * w, c = (dy * x1 - dx * y1) * k * p->iw[2] * w;
        f->in.barycentric[0] = 1 - b - c, f->in.barycentric[1] = b, f->in.barycentric[2] = c;
    }
    bn_f4 X = all(dx), Y = all(dy), W = all(w), one = all(1);
    for (uint32_t g = 0; g < s->groups; g++) {
        bn_f4 v = (s->at[g] + s->dx[g] * X + s->dy[g] * Y) * choose(s->is_linear[g], one, W);
        f->varyings[g] = choose(s->is_flat[g], s->flat[g], v);
    }
}
static void shade_lane(void *context, uint32_t lane) {
    struct quad *q = context;
    struct fragment *f = &q->f[lane];
    bn_fragment = &f->state;
    q->s->r->draw->pipeline->fragment->call(q->s->r->args, &f->in, &f->out);
    bn_fragment = NULL;
}

/* After the shader: the tests that had to wait for it, and the colours. */
static void finish(struct shading *s, struct fragment *f, int x, int y, float z) {
    const struct bn_draw *d = s->r->draw;
    const struct bn_shader_desc *desc = &d->pipeline->fragment->desc;
    if (f->state.discarded || (desc->writes_sample_mask && !(f->out.sample_mask & 1))) return;
    if (!s->r->early) {
        if (desc->writes_depth) z = f->out.depth;
        if (!test(s, x, y, z, desc->writes_stencil ? f->out.stencil : UINT32_MAX)) return;
        s->passed++;
    }
    bn_f4 second;
    memcpy(&second, f->out.second, 16);
    for (uint32_t m = desc->color_mask; m; m &= m - 1) {
        int i = __builtin_ctz(m);
        if (i >= BN_COLORS || !d->color[i].data || !d->pipeline->blend[i].mask) continue;
        bn_f4 c;
        memcpy(&c, f->out.color[i], 16);
        write_color(d, i, x, y, s->p->layer, c, second);
    }
}

static inline float depth_at(const struct shading *s, int x, int y) {
    float z = value(&s->z, (float)x + 0.5f - s->x0, (float)y + 0.5f - s->y0);
    if (s->r->draw->depth_clamp) {
        const struct bn_viewport *v = &s->r->draw->viewports[s->p->flat->viewport < s->r->draw->viewport_count ? s->p->flat->viewport : 0];
        float lo = (float)fmin(v->near, v->far), hi = (float)fmax(v->near, v->far);
        z = z < lo ? lo : z > hi ? hi : z;
    }
    return z;
}

/* Pixels x0 up to x1 of a row, each on its own. */
static void span(struct shading *s, struct quad *q, int y, int x0, int x1) {
    const struct bn_raster *r = s->r;
    struct fragment *f = &q->f[0];
    for (int x = x0; x < x1; x++) {
        float z = depth_at(s, x, y);
        if (r->early) {
            if (!test(s, x, y, z, UINT32_MAX)) continue;
            s->passed++;
            if (!r->draw->pipeline->fragment) continue;
        }
        fill_in(s, f, x, y, z);
        f->state.discarded = f->state.helper = 0;
        shade_lane(q, 0);
        finish(s, f, x, y, z);
    }
}
/* A 2x2 block whose shader compares neighbours: all four run, those in `mask` are kept. */
static void block(struct shading *s, struct quad *q, int x, int y, uint32_t mask) {
    float z[4];
    for (int i = 0; i < 4; i++) {
        z[i] = depth_at(s, x + (i & 1), y + (i >> 1));
        if (s->r->early && (mask >> i & 1)) {
            if (test(s, x + (i & 1), y + (i >> 1), z[i], UINT32_MAX)) s->passed++;
            else mask &= ~(1u << i);
        }
    }
    if (!mask) return;
    for (int i = 0; i < 4; i++) {
        fill_in(s, &q->f[i], x + (i & 1), y + (i >> 1), z[i]);
        q->f[i].state = (struct bn_fragment_state){0, !(mask >> i & 1)};
    }
    bn_lanes_run(4, shade_lane, q);
    for (int i = 0; i < 4; i++)
        if (mask >> i & 1) finish(s, &q->f[i], x + (i & 1), y + (i >> 1), z[i]);
}

/* ---- coverage ---- */

struct edges { int64_t at[3], dx[3], dy[3]; };   /* inside is where all three are 0 or more */

static void edges_of(struct edges *e, const struct bn_primitive *p) {
    int64_t area = (int64_t)(p->x[1] - p->x[0]) * (p->y[2] - p->y[0]) - (int64_t)(p->x[2] - p->x[0]) * (p->y[1] - p->y[0]);
    for (int i = 0; i < 3; i++) {
        int a = i, b = (i + 1) % 3;
        if (area < 0) a = (i + 1) % 3, b = i;
        int64_t dx = p->x[b] - p->x[a], dy = p->y[b] - p->y[a];
        /* at the centre of pixel 0, 0; a pixel exactly on an edge belongs to the top or left one */
        e->at[i] = dx * (128 - p->y[a]) - dy * (128 - p->x[a]) - (dy < 0 || (dy == 0 && dx > 0) ? 0 : 1);
        e->dx[i] = -dy * 256;
        e->dy[i] = dx * 256;
    }
}
static inline int64_t floor_divide(int64_t a, int64_t b) { /* b > 0 */
    int64_t q = a / b;
    return q * b > a ? q - 1 : q;
}
static void row(const struct edges *e, const struct bn_primitive *p, int y, int *from, int *to) {
    int64_t x0 = p->x0, x1 = p->x1;
    for (int i = 0; i < 3; i++) {
        int64_t at = e->at[i] + y * e->dy[i];
        if (e->dx[i] == 0) {
            if (at < 0) x1 = x0;
        } else if (e->dx[i] > 0) {
            int64_t x = -floor_divide(at, e->dx[i]);
            if (x > x0) x0 = x;
        } else {
            int64_t x = floor_divide(at, -e->dx[i]) + 1;
            if (x < x1) x1 = x;
        }
    }
    *from = (int)x0;
    *to = (int)(x1 > x0 ? x1 : x0);
}

static void draw_triangle(struct shading *s, struct quad *q, int y0, int y1) {
    const struct bn_primitive *p = s->p;
    struct edges e;
    edges_of(&e, p);
    if (!s->r->quads) {
        for (int y = y0; y < y1; y++) {
            int a, b;
            row(&e, p, y, &a, &b);
            if (a < b) span(s, q, y, a, b);
        }
        return;
    }
    for (int y = y0 & ~1; y < y1; y += 2) {
        int a[2] = {0, 0}, b[2] = {0, 0};
        for (int i = 0; i < 2; i++)
            if (y + i >= y0 && y + i < y1) row(&e, p, y + i, &a[i], &b[i]);
        bool top = a[0] < b[0], bottom = a[1] < b[1];
        if (!top && !bottom) continue;
        int from = !bottom || (top && a[0] < a[1]) ? a[0] : a[1], to = !bottom || (top && b[0] > b[1]) ? b[0] : b[1];
        for (int x = from & ~1; x < to; x += 2) {
            uint32_t mask = 0;
            for (int i = 0; i < 4; i++) {
                int px = x + (i & 1), r = i >> 1;
                if (px >= a[r] && px < b[r]) mask |= 1u << i;
            }
            if (mask) block(s, q, x, y, mask);
        }
    }
}

static inline void dot(struct shading *s, struct quad *q, int x, int y, int y0, int y1) {
    if (y < y0 || y >= y1 || x < s->p->x0 || x >= s->p->x1) return;
    if (s->r->quads) block(s, q, x & ~1, y & ~1, 1u << ((x & 1) | (y & 1) << 1));
    else span(s, q, y, x, x + 1);
}
/* A line one pixel wide: the nearest pixel in each column, or row, it crosses. */
static void draw_line(struct shading *s, struct quad *q, int y0, int y1) {
    const struct bn_primitive *p = s->p;
    float ax = s->x0, ay = s->y0, dx = (float)(p->x[1] - p->x[0]) / 256.0f, dy = (float)(p->y[1] - p->y[0]) / 256.0f;
    bool steep = fabsf(dy) > fabsf(dx);
    float a = steep ? ay : ax, d = steep ? dy : dx, c = steep ? ax : ay, slope = d != 0 ? (steep ? dx : dy) / d : 0;
    float lo = d < 0 ? a + d : a, hi = d < 0 ? a : a + d;
    int first = (int)ceilf(lo - 0.5f), last = (int)ceilf(hi - 0.5f);
    int least = steep ? y0 : p->x0, most = steep ? y1 : p->x1;
    if (first < least) first = least;
    if (last > most) last = most;
    for (int i = first; i < last; i++) {
        int other = (int)floorf(c + ((float)i + 0.5f - a) * slope);
        if (steep) dot(s, q, other, i, y0, y1);
        else dot(s, q, i, other, y0, y1);
    }
}

void bn_raster_rows(const struct bn_raster *r, const struct bn_primitive *p, uint32_t n, int32_t top, int32_t bottom) {
    struct shading s;
    struct quad q;
    memset(&q, 0, sizeof q);
    q.s = &s;
    s.passed = 0;
    s.groups = 0;
    for (uint32_t i = 0; i < n; i++, p++) {
        int y0 = p->y0 > top ? p->y0 : top, y1 = p->y1 < bottom ? p->y1 : bottom;
        if (y0 >= y1) continue;
        set_up(&s, r, p);
        if (p->corners == 3) {
            draw_triangle(&s, &q, y0, y1);
        } else if (p->corners == 2) {
            draw_line(&s, &q, y0, y1);
        } else {
            for (int y = y0; y < y1; y++) {
                if (r->quads) for (int x = p->x0; x < p->x1; x++) dot(&s, &q, x, y, y0, y1);
                else span(&s, &q, y, p->x0, p->x1);
            }
        }
    }
    if (r->draw->visible && s.passed) __atomic_fetch_add(r->draw->visible, s.passed, __ATOMIC_RELAXED);
}

void bn_raster_prepare(struct bn_raster *r, const struct bn_draw *d, const struct bn_args *args) {
    const struct bn_shader *f = d->pipeline->fragment;
    r->draw = d;
    r->args = args;
    r->words = (uint32_t)d->pipeline->vertex->desc.varying_words;
    r->quads = false;
    r->early = true;
    if (!f) return;
    const struct bn_shader_desc *desc = &f->desc;
    r->early = desc->early_tests || !((f->uses & BN_USES_DISCARD) || desc->writes_depth || desc->writes_stencil || desc->writes_sample_mask);
    r->quads = f->uses & BN_USES_DERIVATIVES;
    /* a sample needs its neighbours only to choose between levels */
    if (f->uses & BN_USES_SAMPLES)
        for (int i = 0; i < desc->arg_count && !r->quads; i++)
            for (int k = 0; desc->args[i].kind == BN_ARG_TEXTURE && k < desc->args[i].count; k++) {
                int at = desc->args[i].index + k;
                if (at >= 0 && at < BN_TEXTURES && args->textures[at] && args->textures[at]->levels > 1) r->quads = true;
            }
}
