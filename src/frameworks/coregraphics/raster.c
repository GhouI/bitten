/* CoreGraphics: the rasterizer. Polygons in device space are scanned row
 * by row; each pixel row is sampled at four heights, and along a sample
 * line the coverage of each pixel is exact (fractional span ends), so
 * edges are antialiased in both directions. The winding rule decides which
 * spans are inside. Coverage then goes through the clip mask and blends
 * the paint into the surface, premultiplied. */
#include <pthread.h>
#include <string.h>

#include "cg.h"

#define SUBSAMPLES 4

/* ---- pixels -------------------------------------------------------------------- */

static uint8_t to8(CGFloat v) {
    if (v <= 0) return 0;
    if (v >= 1) return 255;
    return (uint8_t)(v * 255 + 0.5);
}

void cg_read_pixel(const struct cg_surface *s, size_t x, size_t row, CGFloat out[4]) {
    const uint8_t *p = s->data + row * s->row_bytes + x * (size_t)s->format.bytes;
    const struct cg_format *f = &s->format;
    if (f->alpha_only) {
        out[0] = out[1] = out[2] = 0;
        out[3] = p[0] / 255.0;
    } else if (f->gray) {
        out[0] = out[1] = out[2] = p[f->r] / 255.0;
        out[3] = f->a >= 0 ? p[f->a] / 255.0 : 1;
    } else {
        out[0] = p[f->r] / 255.0;
        out[1] = p[f->g] / 255.0;
        out[2] = p[f->b] / 255.0;
        out[3] = f->a >= 0 ? p[f->a] / 255.0 : 1;
    }
}

void cg_write_pixel(struct cg_surface *s, size_t x, size_t row, const CGFloat in[4]) {
    uint8_t *p = s->data + row * s->row_bytes + x * (size_t)s->format.bytes;
    const struct cg_format *f = &s->format;
    if (f->alpha_only) {
        p[0] = to8(in[3]);
    } else if (f->gray) {
        p[f->r] = to8(0.2126 * in[0] + 0.7152 * in[1] + 0.0722 * in[2]);
        if (f->a >= 0) p[f->a] = to8(in[3]);
    } else {
        p[f->r] = to8(in[0]);
        p[f->g] = to8(in[1]);
        p[f->b] = to8(in[2]);
        if (f->a >= 0) p[f->a] = to8(in[3]);
    }
}

/* Source over an 8-bit colour pixel, the common case, without the round
 * trip through cg_read_pixel/cg_write_pixel: the same sums. k is the
 * coverage times the target's alpha. */
static inline void blend_normal8(const struct cg_format *f, uint8_t *p, const CGFloat src[4], CGFloat k) {
    CGFloat sa = src[3] * k;
    if (sa >= 1) {
        p[f->r] = to8(src[0] * k);
        p[f->g] = to8(src[1] * k);
        p[f->b] = to8(src[2] * k);
        if (f->a >= 0) p[f->a] = 255;
        return;
    }
    CGFloat inv = (1 - sa) * (1.0 / 255);
    p[f->r] = to8(src[0] * k + p[f->r] * inv);
    p[f->g] = to8(src[1] * k + p[f->g] * inv);
    p[f->b] = to8(src[2] * k + p[f->b] * inv);
    if (f->a >= 0) p[f->a] = to8(sa + p[f->a] * inv);
}

/* What blend_normal8 makes of a premultiplied 8-bit colour s over d where k
 * is 1, in whole numbers. The exact sum is never halfway between two values
 * (255 is odd), so both round alike; it passes 255 where s is more than its
 * alpha. */
static inline uint8_t over8(unsigned s, unsigned d, unsigned alpha) {
    unsigned v = s + (d * (255 - alpha) + 127) / 255;
    return v > 255 ? 255 : (uint8_t)v;
}

/* Copies n opaque RGBA pixels into a 4-byte colour format; the byte a
 * format without alpha does not use stays as it is. */
static void copy_opaque8(const struct cg_format *f, uint8_t *d, const uint8_t *p, size_t n) {
    if (f->a == 3 && f->r == 2 && f->b == 0) { cg_swap_rb8(d, p, n); return; }
    if (f->a == 3 && f->r == 0 && f->b == 2) { memcpy(d, p, n * 4); return; }
    for (; n; n--, d += 4, p += 4) {
        d[f->r] = p[0], d[f->g] = p[1], d[f->b] = p[2];
        if (f->a >= 0) d[f->a] = 255;
    }
}

/* Composites columns [x0, x1) of row `row` of a premultiplied RGBA8
 * layer surface onto the target, source over: the sums cg_blend_pixel
 * does, without its per-pixel reads and checks. False when the target is
 * not the 8-bit colour, normal-blend case (the caller blends per pixel). */
bool cg_composite_row8(const struct cg_target *t, const struct cg_surface *layer, size_t row, size_t x0, size_t x1) {
    const struct cg_format *f = &t->surface->format;
    if (t->blend != CG_BLEND_NORMAL || f->bytes != 4 || f->gray || f->alpha_only) return false;
    const struct cg_surface *d = t->surface;
    if (d->bounded) {
        if (row < d->by0 || row >= d->by1) return true;
        if (x0 < d->bx0) x0 = d->bx0;
        if (x1 > d->bx1) x1 = d->bx1;
    }
    const struct cg_mask *m = t->clip;
    if (m) {
        if (row < m->y0 || row >= m->y1) return true;
        if (x0 < m->x0) x0 = m->x0;
        if (x1 > m->x1) x1 = m->x1;
    }
    const uint8_t *src = layer->data + row * layer->row_bytes;
    uint8_t *dst = d->data + row * d->row_bytes;
    const uint8_t *cov = m ? m->data + row * m->width : NULL;
    const bool whole = t->alpha == 1;
    size_t full = whole && !cov ? x1 : x0;   /* columns [x, full) are wholly covered */
    for (size_t x = x0; x < x1; x++) {
        const uint8_t *p = src + x * 4;
        if (!p[3]) continue;
        if (whole && cov && x >= full) full = x + cg_full_run8(cov + x, x1 - x);
        if (x < full) {
            uint8_t *q = dst + x * 4;
            if (p[3] == 255) {
                size_t n = cg_opaque_run8(p, full - x);
                copy_opaque8(f, q, p, n);
                x += n - 1;
                continue;
            }
            q[f->r] = over8(p[0], q[f->r], p[3]);
            q[f->g] = over8(p[1], q[f->g], p[3]);
            q[f->b] = over8(p[2], q[f->b], p[3]);
            if (f->a >= 0) q[f->a] = over8(p[3], q[f->a], p[3]);
            continue;
        }
        CGFloat k = t->alpha;
        if (cov) {
            if (!cov[x]) continue;
            k *= cov[x] / 255.0;
        }
        const CGFloat px[4] = {p[0] / 255.0, p[1] / 255.0, p[2] / 255.0, p[3] / 255.0};
        blend_normal8(f, dst + x * 4, px, k);
    }
    return true;
}

void cg_blit_coverage8(const struct cg_target *t, const uint8_t *cov, size_t cw, size_t ch, int dst_x, int dst_row,
                       const CGFloat rgba[4]) {
    if (!t->surface || !t->surface->data || !cov || !cw || !ch) return;
    const struct cg_surface *sf = t->surface;
    int x0 = 0, y0 = 0, x1 = (int)sf->width, y1 = (int)sf->height;
    if (sf->bounded) {
        if ((int)sf->bx0 > x0) x0 = (int)sf->bx0;
        if ((int)sf->bx1 < x1) x1 = (int)sf->bx1;
        if ((int)sf->by0 > y0) y0 = (int)sf->by0;
        if ((int)sf->by1 < y1) y1 = (int)sf->by1;
    }
    if (t->clip) {
        if ((int)t->clip->x0 > x0) x0 = (int)t->clip->x0;
        if ((int)t->clip->x1 < x1) x1 = (int)t->clip->x1;
        if ((int)t->clip->y0 > y0) y0 = (int)t->clip->y0;
        if ((int)t->clip->y1 < y1) y1 = (int)t->clip->y1;
    }
    int rx0 = dst_x > x0 ? dst_x : x0;
    int ry0 = dst_row > y0 ? dst_row : y0;
    int rx1 = dst_x + (int)cw < x1 ? dst_x + (int)cw : x1;
    int ry1 = dst_row + (int)ch < y1 ? dst_row + (int)ch : y1;
    if (rx0 >= rx1 || ry0 >= ry1) return;

    CGFloat a = rgba[3];
    CGFloat premul[4] = {rgba[0] * a, rgba[1] * a, rgba[2] * a, a};
    const struct cg_format *f = &sf->format;
    bool direct = t->blend == CG_BLEND_NORMAL && f->bytes == 4 && !f->gray && !f->alpha_only;
    bool solid = direct && premul[3] >= 1 && t->alpha >= 1;
    uint8_t px[4] = {0};
    if (solid) {
        px[f->r] = to8(premul[0]);
        px[f->g] = to8(premul[1]);
        px[f->b] = to8(premul[2]);
        if (f->a >= 0) px[f->a] = 255;
    }
    for (int row = ry0; row < ry1; row++) {
        const uint8_t *crow = cov + (size_t)(row - dst_row) * cw + (size_t)(rx0 - dst_x);
        uint8_t *drow = sf->data + (size_t)row * sf->row_bytes;
        const uint8_t *clip = t->clip ? t->clip->data + (size_t)row * t->clip->width : NULL;
        for (int x = rx0; x < rx1; x++) {
            uint8_t cv = crow[x - rx0];
            if (!cv) continue;
            if (solid && cv == 255 && (!clip || clip[x] == 255)) {
                memcpy(drow + (size_t)x * 4, px, 4);
                continue;
            }
            if (direct) {
                CGFloat k = (cv / 255.0) * t->alpha;
                if (clip) {
                    if (!clip[x]) continue;
                    k *= clip[x] / 255.0;
                }
                blend_normal8(f, drow + (size_t)x * 4, premul, k);
                continue;
            }
            cg_blend_pixel(t, (size_t)x, (size_t)row, premul, cv / 255.0);
        }
    }
}

/* The blend modes that need plain colours (the PDF format's, 11.3.5): what
 * the source s makes of the backdrop b where both are opaque. */
static CGFloat luminosity(const CGFloat c[3]) { return 0.3 * c[0] + 0.59 * c[1] + 0.11 * c[2]; }
static CGFloat saturation(const CGFloat c[3]) { return fmax(c[0], fmax(c[1], c[2])) - fmin(c[0], fmin(c[1], c[2])); }
static void with_luminosity(const CGFloat c[3], CGFloat l, CGFloat out[3]) {
    CGFloat by = l - luminosity(c);
    for (int i = 0; i < 3; i++) out[i] = c[i] + by;
    CGFloat least = fmin(out[0], fmin(out[1], out[2])), most = fmax(out[0], fmax(out[1], out[2]));
    for (int i = 0; i < 3; i++) {
        if (least < 0) out[i] = l + (out[i] - l) * l / (l - least);
        if (most > 1) out[i] = l + (out[i] - l) * (1 - l) / (most - l);
    }
}
static void with_saturation(const CGFloat c[3], CGFloat s, CGFloat out[3]) {
    CGFloat least = fmin(c[0], fmin(c[1], c[2])), range = saturation(c);
    for (int i = 0; i < 3; i++) out[i] = range > 0 ? (c[i] - least) * s / range : 0;
}
static CGFloat hard_light(CGFloat b, CGFloat s) { return s <= 0.5 ? 2 * b * s : b + (2 * s - 1) - b * (2 * s - 1); }
static CGFloat blend_channel(int mode, CGFloat b, CGFloat s) {
    switch (mode) {
    case 3: return hard_light(s, b);                                     /* overlay */
    case 6: return b <= 0 ? 0 : b >= 1 - s ? 1 : b / (1 - s);            /* colour dodge */
    case 7: return b >= 1 ? 1 : 1 - b >= s ? 0 : 1 - (1 - b) / s;        /* colour burn */
    case 8: {                                                            /* soft light */
        if (s <= 0.5) return b - (1 - 2 * s) * b * (1 - b);
        CGFloat d = b <= 0.25 ? ((16 * b - 12) * b + 4) * b : sqrt(b);
        return b + (2 * s - 1) * (d - b);
    }
    case 9: return hard_light(b, s);
    case 10: return fabs(b - s);                                         /* difference */
    default: return b + s - 2 * b * s;                                   /* exclusion */
    }
}
static void blend_colour(int mode, const CGFloat b[3], const CGFloat s[3], CGFloat out[3]) {
    CGFloat part[3];
    switch (mode) {
    case 12: with_saturation(s, saturation(b), part), with_luminosity(part, luminosity(b), out); break;   /* hue */
    case 13: with_saturation(b, saturation(s), part), with_luminosity(part, luminosity(b), out); break;   /* saturation */
    case 14: with_luminosity(s, luminosity(b), out); break;                                               /* colour */
    case 15: with_luminosity(b, luminosity(s), out); break;                                               /* luminosity */
    default: for (int i = 0; i < 3; i++) out[i] = blend_channel(mode, b[i], s[i]);
    }
}

void cg_blend_pixel(const struct cg_target *t, size_t x, size_t row, const CGFloat src[4], CGFloat coverage) {
    if (t->surface->bounded && !cg_surface_holds(t->surface, x, row)) return;
    if (t->clip) {
        const struct cg_mask *k = t->clip;
        if (x < k->x0 || x >= k->x1 || row < k->y0 || row >= k->y1) return;   /* (outside: unset data) */
        coverage *= k->data[row * k->width + x] / 255.0;
    }
    if (coverage <= 0) return;
    CGFloat d[4], s[4], k = coverage * t->alpha;
    const struct cg_format *f = &t->surface->format;
    if (t->blend == CG_BLEND_NORMAL && f->bytes == 4 && !f->gray && !f->alpha_only) {
        blend_normal8(f, t->surface->data + row * t->surface->row_bytes + x * 4, src, k);
        return;
    }
    cg_read_pixel(t->surface, x, row, d);
    switch (t->blend) {
    case CG_BLEND_CLEAR:
        for (int i = 0; i < 4; i++) d[i] *= 1 - coverage;
        break;
    case CG_BLEND_COPY:
        for (int i = 0; i < 4; i++) d[i] = src[i] * t->alpha * coverage + d[i] * (1 - coverage);
        break;
    case CG_BLEND_NORMAL:
        for (int i = 0; i < 4; i++) s[i] = src[i] * k;
        for (int i = 0; i < 4; i++) d[i] = s[i] + d[i] * (1 - s[3]);
        break;
    default: {
        /* Porter-Duff and separable modes on premultiplied colour: the
         * result r replaces the destination where the shape covers it. */
        CGFloat r[4], sa, da = d[3];
        for (int i = 0; i < 4; i++) s[i] = src[i] * t->alpha;
        sa = s[3];
        if (t->blend == 3 || (t->blend >= 6 && t->blend <= 15)) {
            CGFloat plain_s[3], plain_d[3], mixed[3];
            for (int i = 0; i < 3; i++) plain_s[i] = sa > 0 ? s[i] / sa : 0, plain_d[i] = da > 0 ? fmin(d[i] / da, 1) : 0;
            blend_colour(t->blend, plain_d, plain_s, mixed);
            for (int i = 0; i < 3; i++) r[i] = s[i] * (1 - da) + d[i] * (1 - sa) + sa * da * mixed[i];
            r[3] = sa + da - sa * da;
        } else for (int i = 0; i < 4; i++) {
            CGFloat sc = s[i], dc = d[i];
            switch (t->blend) {
            case 18: r[i] = sc * da; break;                              /* source in */
            case 19: r[i] = sc * (1 - da); break;                        /* source out */
            case 20: r[i] = sc * da + dc * (1 - sa); break;              /* source atop */
            case 21: r[i] = sc * (1 - da) + dc; break;                   /* destination over */
            case 22: r[i] = dc * sa; break;                              /* destination in */
            case 23: r[i] = dc * (1 - sa); break;                        /* destination out */
            case 24: r[i] = sc * (1 - da) + dc * sa; break;              /* destination atop */
            case 25: r[i] = sc * (1 - da) + dc * (1 - sa); break;        /* xor */
            case 27: r[i] = sc + dc > 1 ? 1 : sc + dc; break;            /* plus lighter */
            case 1:                                                      /* multiply */
                r[i] = i == 3 ? sa + da - sa * da : sc * dc + sc * (1 - da) + dc * (1 - sa);
                break;
            case 2: r[i] = sc + dc - sc * dc; break;                     /* screen */
            case 4: case 5: {                                            /* darken, lighten */
                if (i == 3) { r[i] = sa + da - sa * da; break; }
                CGFloat a = sc * da, b = dc * sa;
                r[i] = (t->blend == 4 ? (a < b ? a : b) : (a > b ? a : b)) + sc * (1 - da) + dc * (1 - sa);
                break;
            }
            case 26:                                                     /* plus darker */
                r[i] = i == 3 ? fmin(sa + da, 1) : fmax(0, fmin(sa + da, 1) - (sa - sc) - (da - dc));
                break;
            default: r[i] = sc + dc * (1 - sa); break;                   /* others: normal */
            }
        }
        for (int i = 0; i < 4; i++) d[i] += (r[i] - d[i]) * coverage;
        break;
    }
    }
    cg_write_pixel(t->surface, x, row, d);
}

/* ---- masks -------------------------------------------------------------------- */

struct cg_mask *cg_mask_new(size_t w, size_t h, uint8_t fill) {
    struct cg_mask *m = cg_mask_new_unset(w, h);
    if (!m) return NULL;
    memset(m->data, fill, w * h);
    if (fill) m->x1 = w, m->y1 = h;
    return m;
}

/* Masks are the size of what is drawn into (a window), made and freed for
 * every clip: a few freed buffers are kept for the next ones, so each clip
 * does not map (and fault in) megabytes afresh. */
#define MASK_SPARES 4
static struct { size_t size; uint8_t *data; } mask_spares[MASK_SPARES];
static pthread_mutex_t mask_spares_lock = PTHREAD_MUTEX_INITIALIZER;

static uint8_t *mask_data(size_t size) {
    pthread_mutex_lock(&mask_spares_lock);
    for (int i = 0; i < MASK_SPARES; i++)
        if (mask_spares[i].data && mask_spares[i].size == size) {
            uint8_t *d = mask_spares[i].data;
            mask_spares[i].data = NULL;
            pthread_mutex_unlock(&mask_spares_lock);
            return d;
        }
    pthread_mutex_unlock(&mask_spares_lock);
    return malloc(size);
}
static void mask_data_free(uint8_t *d, size_t size) {
    pthread_mutex_lock(&mask_spares_lock);
    for (int i = 0; i < MASK_SPARES; i++)
        if (!mask_spares[i].data) {
            mask_spares[i].data = d, mask_spares[i].size = size;
            pthread_mutex_unlock(&mask_spares_lock);
            return;
        }
    /* full: the oldest-sized slot gives way */
    uint8_t *old = mask_spares[0].data;
    for (int i = 0; i + 1 < MASK_SPARES; i++) mask_spares[i] = mask_spares[i + 1];
    mask_spares[MASK_SPARES - 1].data = d, mask_spares[MASK_SPARES - 1].size = size;
    pthread_mutex_unlock(&mask_spares_lock);
    free(old);
}

/* A mask whose data is not cleared: what is outside its box is never read,
 * so its maker clears only where it may write. */
struct cg_mask *cg_mask_new_unset(size_t w, size_t h) {
    struct cg_mask *m = calloc(1, sizeof *m);
    if (!m) return NULL;
    m->refs = 1;
    m->width = w;
    m->height = h;
    m->data = mask_data((w && h) ? w * h : 1);
    if (!m->data) { free(m); return NULL; }
    return m;
}

struct cg_mask *cg_mask_retain(struct cg_mask *m) {
    if (m) m->refs++;
    return m;
}

void cg_mask_release(struct cg_mask *m) {
    if (m && --m->refs == 0) {
        mask_data_free(m->data, (m->width && m->height) ? m->width * m->height : 1);
        free(m);
    }
}

/* ---- scan conversion ------------------------------------------------------------- */

struct edge { CGFloat x0, y0, x1, y1; int dir; };
struct crossing { CGFloat x; int dir; size_t edge; };

static int by_y0(const void *a, const void *b) {
    CGFloat d = ((const struct edge *)a)->y0 - ((const struct edge *)b)->y0;
    return d < 0 ? -1 : d > 0;
}
/* Crossings in x order, by insertion: the active edges are kept in the
 * order of their last crossings, so a scanline's crossings come nearly
 * sorted (edges move little from one to the next) and this is about
 * linear. (Ties may come out in either order: crossings at the same x
 * bound an empty span, so coverage is the same.) */
static void sort_crossings(struct crossing *xs, size_t n) {
    for (size_t i = 1; i < n; i++) {
        struct crossing c = xs[i];
        size_t j = i;
        while (j > 0 && xs[j - 1].x > c.x) {
            xs[j] = xs[j - 1];
            j--;
        }
        xs[j] = c;
    }
}

typedef void (*row_fn)(void *ctx, size_t row, size_t x0, size_t x1, const float *coverage);

/* Polygons in device space (y up) over a width x height pixel grid. */
/* Only rows [lr0, lr1) and columns [lc0, lc1) are scanned (a clip's box). */
static void scan(const struct cg_polys *polys, size_t width, size_t height, bool even_odd, bool aa,
                 size_t lr0, size_t lr1, size_t lc0, size_t lc1, row_fn fn, void *ctx) {
    size_t ne = 0, cap = 64;
    struct edge *edges = malloc(cap * sizeof *edges);
    if (!edges) return;
    CGFloat miny = INFINITY, maxy = -INFINITY, minx = INFINITY, maxx = -INFINITY;
    for (int i = 0; i < polys->count; i++) {
        const struct cg_poly *p = &polys->poly[i];
        for (int k = 0; k < p->count; k++) {
            CGPoint a = p->pt[k], b = p->pt[(k + 1) % p->count];
            CGFloat ay = (CGFloat)height - a.y, by = (CGFloat)height - b.y;   /* to pixel rows */
            if (!isfinite(a.x) || !isfinite(ay) || !isfinite(b.x) || !isfinite(by)) continue;
            if (a.x < minx) minx = a.x;
            if (a.x > maxx) maxx = a.x;
            if (ay == by) continue;
            if (ne == cap) {
                cap *= 2;
                struct edge *e = realloc(edges, cap * sizeof *edges);
                if (!e) { free(edges); return; }
                edges = e;
            }
            struct edge *e = &edges[ne++];
            if (ay < by) { *e = (struct edge){a.x, ay, b.x, by, 1}; }
            else { *e = (struct edge){b.x, by, a.x, ay, -1}; }
            if (e->y0 < miny) miny = e->y0;
            if (e->y1 > maxy) maxy = e->y1;
        }
    }
    if (!ne) { free(edges); return; }
    long r0 = (long)floor(miny), r1 = (long)ceil(maxy);
    if (r0 < (long)lr0) r0 = (long)lr0;
    if (r1 > (long)lr1) r1 = (long)lr1;
    if (r1 > (long)height) r1 = (long)height;
    long c0 = (long)floor(minx) - 1, c1 = (long)ceil(maxx) + 1;
    if (c0 < (long)lc0) c0 = (long)lc0;
    if (c1 > (long)lc1) c1 = (long)lc1;
    if (c1 > (long)width) c1 = (long)width;
    if (r0 >= r1 || c0 >= c1) { free(edges); return; }
    size_t span = (size_t)(c1 - c0);
    float *cov = calloc(span + 1, sizeof *cov);
    struct crossing *xs = malloc(ne * sizeof *xs);
    /* Edges by their top, and the ones the scanline crosses (sample y only
     * grows): each sample visits the active edges, not all of them. */
    qsort(edges, ne, sizeof *edges, by_y0);
    size_t *active = malloc(ne * sizeof *active), na = 0, next = 0;
    int samples = aa ? SUBSAMPLES : 1;
    float weight = 1.0f / samples;
    for (long row = r0; cov && xs && active && row < r1; row++) {
        bool any = false;
        for (int s = 0; s < samples; s++) {
            CGFloat sy = row + (s + 0.5) / samples;
            while (next < ne && edges[next].y0 <= sy) active[na++] = next++;
            size_t n = 0, keep = 0;
            for (size_t k = 0; k < na; k++) {
                const struct edge *e = &edges[active[k]];
                if (sy >= e->y1) continue;            /* passed: dropped */
                active[keep++] = active[k];
                xs[n].x = e->x0 + (sy - e->y0) * (e->x1 - e->x0) / (e->y1 - e->y0);
                xs[n].dir = e->dir;
                xs[n].edge = active[k];
                n++;
            }
            na = keep;
            sort_crossings(xs, n);
            for (size_t k = 0; k < n; k++) active[k] = xs[k].edge;   /* next time, in x order */
            if (n < 2) continue;
            int wind = 0;
            for (size_t i = 0; i + 1 < n; i++) {
                wind += xs[i].dir;
                bool inside = even_odd ? (wind & 1) : wind != 0;
                if (!inside) continue;
                CGFloat xa = xs[i].x - c0, xb = xs[i + 1].x - c0;
                if (xa < 0) xa = 0;
                if (xb > (CGFloat)span) xb = (CGFloat)span;
                if (xb <= xa) continue;
                any = true;
                if (!aa) {
                    long ia = (long)ceil(xa - 0.5), ib = (long)ceil(xb - 0.5);
                    for (long k = ia; k < ib; k++) cov[k] += weight;
                    continue;
                }
                long ia = (long)floor(xa), ib = (long)floor(xb);
                if (ia == ib) { cov[ia] += (float)(xb - xa) * weight; continue; }
                cov[ia] += (float)(ia + 1 - xa) * weight;
                for (long k = ia + 1; k < ib; k++) cov[k] += weight;
                if (ib < (long)span) cov[ib] += (float)(xb - ib) * weight;
            }
        }
        if (any) fn(ctx, (size_t)row, (size_t)c0, (size_t)c1, cov);
        memset(cov, 0, (span + 1) * sizeof *cov);
    }
    free(active);
    free(xs);
    free(cov);
    free(edges);
}

/* ---- rectangles ------------------------------------------------------------------- */

/* A single axis-aligned rectangle: what most fills and the clips of views are. */
static bool rect_of(const struct cg_polys *polys, CGFloat *l, CGFloat *r, CGFloat *b, CGFloat *t) {
    if (polys->count != 1) return false;
    const struct cg_poly *p = &polys->poly[0];
    int n = p->count;
    if (n == 5 && p->pt[4].x == p->pt[0].x && p->pt[4].y == p->pt[0].y) n = 4;
    if (n != 4) return false;
    for (int k = 0; k < 4; k++) {
        CGPoint a = p->pt[k], c = p->pt[(k + 1) % 4];
        if (!isfinite(a.x) || !isfinite(a.y)) return false;
        if (a.x != c.x && a.y != c.y) return false;   /* not axis-aligned */
        if (a.x == c.x && a.y == c.y) return false;   /* a repeated point */
    }
    /* alternate horizontal and vertical sides */
    bool h0 = p->pt[0].y == p->pt[1].y;
    for (int k = 1; k < 4; k++) if ((p->pt[k].y == p->pt[(k + 1) % 4].y) == ((k & 1) ? h0 : !h0)) return false;
    *l = *r = p->pt[0].x, *b = *t = p->pt[0].y;
    for (int k = 1; k < 4; k++) {
        if (p->pt[k].x < *l) *l = p->pt[k].x;
        if (p->pt[k].x > *r) *r = p->pt[k].x;
        if (p->pt[k].y < *b) *b = p->pt[k].y;
        if (p->pt[k].y > *t) *t = p->pt[k].y;
    }
    return *l < *r && *b < *t;
}

/* Scanned as scan() would: every sample of a row crosses the same two
 * vertical edges, so a row's coverage depends only on how many of its
 * samples fall inside, and is summed in the same order scan() sums it. */
struct rect_scan {
    long r0, r1, c0, c1;          /* the rows and columns to visit; none: r0 == r1 */
    CGFloat ya, yb, xa, xb;       /* the edges, in rows from the top and columns from c0 */
    int samples;
    bool aa, made[SUBSAMPLES + 1];
    float *rows;                  /* coverage for n samples inside */
};
/* False when the polygons are not one rectangle; else the caller frees rows. */
static bool rect_scan_start(struct rect_scan *q, const struct cg_polys *polys, size_t width, size_t height, bool aa,
                            size_t lr0, size_t lr1, size_t lc0, size_t lc1) {
    CGFloat left, right, bottom, top;
    if (!rect_of(polys, &left, &right, &bottom, &top)) return false;
    *q = (struct rect_scan){.aa = aa, .samples = aa ? SUBSAMPLES : 1};
    q->ya = (CGFloat)height - top, q->yb = (CGFloat)height - bottom;
    long r0 = (long)floor(q->ya), r1 = (long)ceil(q->yb);
    if (r0 < (long)lr0) r0 = (long)lr0;
    if (r1 > (long)lr1) r1 = (long)lr1;
    if (r1 > (long)height) r1 = (long)height;
    long c0 = (long)floor(left) - 1, c1 = (long)ceil(right) + 1;
    if (c0 < (long)lc0) c0 = (long)lc0;
    if (c1 > (long)lc1) c1 = (long)lc1;
    if (c1 > (long)width) c1 = (long)width;
    if (r0 >= r1 || c0 >= c1) return true;
    CGFloat span = (CGFloat)(c1 - c0);
    q->xa = left - c0, q->xb = right - c0;
    if (q->xa < 0) q->xa = 0;
    if (q->xb > span) q->xb = span;
    if (q->xb <= q->xa) return true;
    q->rows = calloc((size_t)(q->samples + 1) * (size_t)(c1 - c0 + 1), sizeof *q->rows);
    if (!q->rows) return false;
    q->r0 = r0, q->r1 = r1, q->c0 = c0, q->c1 = c1;
    return true;
}
/* The coverage of a row, and how many of its samples are inside (0: NULL). */
static const float *rect_scan_row(struct rect_scan *q, long row, int *inside) {
    int n = 0;
    for (int s = 0; s < q->samples; s++) {
        CGFloat sy = row + (s + 0.5) / q->samples;
        if (sy >= q->ya && sy < q->yb) n++;
    }
    *inside = n;
    if (!n) return NULL;
    size_t span = (size_t)(q->c1 - q->c0);
    float *cov = q->rows + (size_t)n * (span + 1), weight = 1.0f / q->samples;
    if (q->made[n]) return cov;
    q->made[n] = true;
    for (int s = 0; s < n; s++) {
        if (!q->aa) {
            long ia = (long)ceil(q->xa - 0.5), ib = (long)ceil(q->xb - 0.5);
            for (long k = ia; k < ib; k++) cov[k] += weight;
            continue;
        }
        long ia = (long)floor(q->xa), ib = (long)floor(q->xb);
        if (ia == ib) { cov[ia] += (float)(q->xb - q->xa) * weight; continue; }
        cov[ia] += (float)(ia + 1 - q->xa) * weight;
        for (long k = ia + 1; k < ib; k++) cov[k] += weight;
        if (ib < (long)span) cov[ib] += (float)(q->xb - ib) * weight;
    }
    return cov;
}

/* ---- filling --------------------------------------------------------------------- */

/* How many of n pixels, from the first on, the shape and the clip (if any)
 * cover fully. */
static inline size_t solid_run(const float *cov, const uint8_t *clip, size_t n) {
    if (clip) n = cg_full_run8(clip, n);
    size_t i = 0;
    for (; i + 8 <= n; i += 8) {
        int part = 0;
        for (int k = 0; k < 8; k++) part |= !(cov[i + k] >= 1);
        if (part) break;
    }
    while (i < n && cov[i] >= 1) i++;
    return i;
}

/* n pixels of the same 4 bytes. */
static void fill_solid8(uint8_t *d, const uint8_t px[4], size_t n) {
    uint32_t w[8];
    for (int i = 0; i < 8; i++) memcpy(&w[i], px, 4);
    for (; n >= 8; n -= 8, d += 32) memcpy(d, w, 32);
    memcpy(d, w, n * 4);
}

struct fill_ctx {
    const struct cg_target *t;
    const struct cg_paint *paint;
    size_t full0, full1;          /* columns the caller knows the shape covers fully */
};

static void fill_row(void *arg, size_t row, size_t x0, size_t x1, const float *cov) {
    struct fill_ctx *c = arg;
    const struct cg_target *t = c->t;
    CGFloat color[4], premul[4];
    if (!c->paint->shade) {
        CGFloat a = c->paint->rgba[3];
        for (int i = 0; i < 3; i++) premul[i] = c->paint->rgba[i] * a;
        premul[3] = a;
    }
    /* An opaque colour over 8-bit colour pixels: where the shape and the
     * clip cover a pixel fully, the pixel is the colour. */
    const struct cg_format *f = &t->surface->format;
    bool solid = !c->paint->shade && premul[3] >= 1 && t->alpha >= 1 && t->blend == CG_BLEND_NORMAL &&
                 f->bytes == 4 && !f->gray && !f->alpha_only;
    uint8_t px[4] = {0};
    if (solid) {
        px[f->r] = to8(premul[0]);
        px[f->g] = to8(premul[1]);
        px[f->b] = to8(premul[2]);
        if (f->a >= 0) px[f->a] = 255;
    }
    const struct cg_surface *sf = t->surface;
    if (sf->bounded) { /* only the pixels a bounded layer holds */
        if (row < sf->by0 || row >= sf->by1) return;
        size_t lo = x0 > sf->bx0 ? x0 : sf->bx0, hi = x1 < sf->bx1 ? x1 : sf->bx1;
        if (lo >= hi) return;
        cov += lo - x0;
        x0 = lo;
        x1 = hi;
    }
    uint8_t *line = t->surface->data + row * t->surface->row_bytes;
    const uint8_t *clip = NULL;
    if (t->clip) {
        if (row < t->clip->y0 || row >= t->clip->y1) return;
        if (x0 < t->clip->x0) {
            if (x1 <= t->clip->x0) return;
            cov += t->clip->x0 - x0;
            x0 = t->clip->x0;
        }
        if (x1 > t->clip->x1) {
            if (x0 >= t->clip->x1) return;
            x1 = t->clip->x1;
        }
        clip = t->clip->data + row * t->clip->width;
    }
    /* A plain colour drawn source-over into 8-bit colour: blended here, as
     * cg_blend_pixel would (bounded layers and clip boxes were limited above). */
    bool direct = !c->paint->shade && t->blend == CG_BLEND_NORMAL && f->bytes == 4 && !f->gray && !f->alpha_only;
    uint32_t last_pixel = 0, last_result = 0;
    CGFloat last_coverage = -1;
    for (size_t x = x0; x < x1; x++) {
        float k = cov[x - x0];
        if (k <= 0) continue;
        if (k > 1) k = 1;
        if (solid && k >= 1 && (!clip || clip[x] == 255)) {
            size_t n;
            if (x >= c->full0 && x < c->full1) {
                n = (x1 < c->full1 ? x1 : c->full1) - x;
                if (clip) n = cg_full_run8(clip + x, n);
            } else {
                n = solid_run(cov + (x - x0), clip ? clip + x : NULL, x1 - x);
            }
            fill_solid8(line + x * 4, px, n);
            x += n - 1;
            continue;
        }
        if (direct) {
            CGFloat coverage = k;
            if (clip) coverage *= clip[x] / 255.0;
            if (coverage <= 0) continue;
            uint8_t *d = line + x * 4;
            uint32_t pixel;
            memcpy(&pixel, d, 4);
            if (pixel == last_pixel && coverage == last_coverage) {
                memcpy(d, &last_result, 4);
            } else {
                blend_normal8(f, d, premul, coverage * t->alpha);
                last_pixel = pixel;
                last_coverage = coverage;
                memcpy(&last_result, d, 4);
            }
            continue;
        }
        if (c->paint->shade) {
            c->paint->shade(c->paint, x + 0.5, (CGFloat)t->surface->height - (row + 0.5), color);
            if (c->paint->premultiplied) {
                for (int i = 0; i < 4; i++) premul[i] = color[i];
            } else {
                for (int i = 0; i < 3; i++) premul[i] = color[i] * color[3];
                premul[3] = color[3];
            }
        }
        cg_blend_pixel(t, x, row, premul, k);
    }
}

void cg_fill_polys(const struct cg_target *t, const struct cg_polys *polys, bool even_odd, const struct cg_paint *paint) {
    if (!t->surface || !t->surface->data) return;
    struct fill_ctx c = {.t = t, .paint = paint};
    size_t w = t->surface->width, h = t->surface->height;
    size_t lr0 = 0, lr1 = h, lc0 = 0, lc1 = w;
    if (t->surface->bounded) {
        if (t->surface->by0 > lr0) lr0 = t->surface->by0;
        if (t->surface->by1 < lr1) lr1 = t->surface->by1;
        if (t->surface->bx0 > lc0) lc0 = t->surface->bx0;
        if (t->surface->bx1 < lc1) lc1 = t->surface->bx1;
    }
    if (t->clip) {
        if (t->clip->y0 > lr0) lr0 = t->clip->y0;
        if (t->clip->y1 < lr1) lr1 = t->clip->y1;
        if (t->clip->x0 > lc0) lc0 = t->clip->x0;
        if (t->clip->x1 < lc1) lc1 = t->clip->x1;
    }
    if (lc0 >= lc1 || lr0 >= lr1) return;
    scan(polys, w, h, even_odd, t->antialias, lr0, lr1, lc0, lc1, fill_row, &c);
}

/* Fills a rectangle row by row, or says that it is none. */
static bool fill_rect(const struct cg_polys *polys, struct fill_ctx *c, size_t lr0, size_t lr1, size_t lc0, size_t lc1) {
    struct rect_scan q;
    if (!rect_scan_start(&q, polys, c->t->surface->width, c->t->surface->height, c->t->antialias, lr0, lr1, lc0, lc1)) return false;
    for (long row = q.r0; row < q.r1; row++) {
        int n;
        const float *cov = rect_scan_row(&q, row, &n);
        /* between the columns with its edges, every sample is inside */
        c->full0 = n == q.samples ? (size_t)q.c0 + (size_t)ceil(q.xa) : 0;
        c->full1 = n == q.samples ? (size_t)q.c0 + (size_t)floor(q.xb) : 0;
        if (cov) fill_row(c, (size_t)row, (size_t)q.c0, (size_t)q.c1, cov);
    }
    free(q.rows);
    return true;
}

/* ---- the fill cache --------------------------------------------------------------
 * Views draw the same shapes and text at the same places frame after frame.
 * The coverage scan() computes for a device-space path (its rows of
 * per-pixel coverage) is kept, keyed by the path itself, the fill rule,
 * antialiasing and the surface size; filling it again composites those
 * rows without flattening or scanning. A pixel's coverage does not depend
 * on the window scanned (integer offsets subtract exactly), so the rows
 * are only kept for a path that lies wholly inside the window it was
 * filled through, and are composited within the window of each later fill. */
struct fill_entry {
    struct fill_entry *next;          /* in its hash chain */
    int refs;
    uint64_t hash;
    int count;                        /* path elements */
    struct cg_el *el;
    bool eo, aa;
    size_t width, height;             /* of the surface */
    long r0, r1, c0, c1;              /* rows and columns covered */
    unsigned char *has;               /* per row: scan() produced it */
    float *cov;                       /* (r1 - r0) rows of (c1 - c0 + 1) */
    size_t bytes;
};
#define FILL_BUCKETS 4096
#define FILL_BYTES_MAX (24u << 20)
static struct fill_entry *fill_table[FILL_BUCKETS];
static struct fill_entry *fill_order[1 << 14];   /* insertion order, for eviction */
static size_t fill_head, fill_tail, fill_bytes;
static pthread_mutex_t fill_lock = PTHREAD_MUTEX_INITIALIZER;

static uint64_t mix(uint64_t h, uint64_t v) { h ^= v; h *= 0x100000001b3ULL; return h ^ (h >> 29); }
static uint64_t path_hash(const struct cg_path *p, bool eo, bool aa, size_t w, size_t h) {
    uint64_t x = 0xcbf29ce484222325ULL;
    x = mix(x, (uint64_t)p->count << 2 | (uint64_t)eo << 1 | aa);
    x = mix(x, (uint64_t)w << 32 | h);
    for (int i = 0; i < p->count; i++) {
        const struct cg_el *e = &p->el[i];
        x = mix(x, (uint64_t)e->type);
        for (int k = 0; k < 3; k++) {
            uint64_t a, b;
            memcpy(&a, &e->p[k].x, 8);
            memcpy(&b, &e->p[k].y, 8);
            x = mix(mix(x, a), b);
        }
    }
    return x;
}
static bool same_path(const struct fill_entry *f, const struct cg_path *p) {
    if (f->count != p->count) return false;
    for (int i = 0; i < p->count; i++) {
        const struct cg_el *a = &f->el[i], *b = &p->el[i];
        if (a->type != b->type) return false;
        for (int k = 0; k < 3; k++)
            if (memcmp(&a->p[k], &b->p[k], sizeof a->p[k])) return false;
    }
    return true;
}
static void fill_entry_release(struct fill_entry *f) {
    if (!f) return;
    if (__atomic_sub_fetch(&f->refs, 1, __ATOMIC_ACQ_REL) != 0) return;
    free(f->el);
    free(f->has);
    free(f->cov);
    free(f);
}
/* Drops the oldest entries until the new one fits (under fill_lock). */
static void fill_evict(size_t need) {
    size_t cap = sizeof fill_order / sizeof *fill_order;
    while ((fill_bytes + need > FILL_BYTES_MAX || fill_tail - fill_head >= cap) && fill_head < fill_tail) {
        struct fill_entry *f = fill_order[fill_head++ % cap];
        struct fill_entry **pp = &fill_table[f->hash % FILL_BUCKETS];
        while (*pp && *pp != f) pp = &(*pp)->next;
        if (*pp) *pp = f->next;
        fill_bytes -= f->bytes;
        fill_entry_release(f);
    }
}

struct record_ctx { struct fill_entry *f; };
static void record_row(void *arg, size_t row, size_t x0, size_t x1, const float *cov) {
    struct fill_entry *f = ((struct record_ctx *)arg)->f;
    (void)x1;
    size_t span = (size_t)(f->c1 - f->c0) + 1;
    /* scan() ran over the whole surface: its columns are the entry's */
    if ((long)x0 != f->c0) return;
    memcpy(f->cov + (size_t)((long)row - f->r0) * span, cov, span * sizeof *cov);
    f->has[(long)row - f->r0] = 1;
}

/* Composites an entry's rows within rows [lr0, lr1) and columns [lc0, lc1). */
static void fill_replay(const struct fill_entry *f, struct fill_ctx *c, size_t lr0, size_t lr1, size_t lc0, size_t lc1) {
    long r0 = f->r0 > (long)lr0 ? f->r0 : (long)lr0, r1 = f->r1 < (long)lr1 ? f->r1 : (long)lr1;
    long x0 = f->c0 > (long)lc0 ? f->c0 : (long)lc0, x1 = f->c1 < (long)lc1 ? f->c1 : (long)lc1;
    if (r0 >= r1 || x0 >= x1) return;
    size_t span = (size_t)(f->c1 - f->c0) + 1;
    size_t xoff = (size_t)(x0 - f->c0);
    for (long row = r0; row < r1; row++) {
        if (!f->has[row - f->r0]) continue;
        fill_row(c, (size_t)row, (size_t)x0, (size_t)x1, f->cov + (size_t)(row - f->r0) * span + xoff);
    }
}

void cg_fill_path(const struct cg_target *t, const struct cg_path *p, bool even_odd, const struct cg_paint *paint) {
    if (!t->surface || !t->surface->data || !p || !p->count) return;
    size_t w = t->surface->width, h = t->surface->height;
    size_t lr0 = 0, lr1 = h, lc0 = 0, lc1 = w;
    if (t->surface->bounded) {
        if (t->surface->by0 > lr0) lr0 = t->surface->by0;
        if (t->surface->by1 < lr1) lr1 = t->surface->by1;
        if (t->surface->bx0 > lc0) lc0 = t->surface->bx0;
        if (t->surface->bx1 < lc1) lc1 = t->surface->bx1;
    }
    if (t->clip) {
        if (t->clip->y0 > lr0) lr0 = t->clip->y0;
        if (t->clip->y1 < lr1) lr1 = t->clip->y1;
        if (t->clip->x0 > lc0) lc0 = t->clip->x0;
        if (t->clip->x1 < lc1) lc1 = t->clip->x1;
    }
    if (lc0 >= lc1 || lr0 >= lr1) return;
    struct fill_ctx c = {.t = t, .paint = paint};
    struct cg_polys polys = {0};
    if (p->count <= 6) {
        cg_flatten(p, 0.2, &polys);
        bool rect = fill_rect(&polys, &c, lr0, lr1, lc0, lc1);
        cg_polys_free(&polys);
        if (rect) return;
        polys = (struct cg_polys){0};
    }
    uint64_t hash = path_hash(p, even_odd, t->antialias, w, h);
    struct fill_entry *hit = NULL;
    pthread_mutex_lock(&fill_lock);
    for (struct fill_entry *f = fill_table[hash % FILL_BUCKETS]; f; f = f->next) {
        if (f->hash != hash || f->eo != even_odd || f->aa != t->antialias || f->width != w || f->height != h) continue;
        if (!same_path(f, p)) continue;
        __atomic_add_fetch(&f->refs, 1, __ATOMIC_RELAXED);
        hit = f;
        break;
    }
    pthread_mutex_unlock(&fill_lock);
    if (hit) {
        fill_replay(hit, &c, lr0, lr1, lc0, lc1);
        fill_entry_release(hit);
        return;
    }

    cg_flatten(p, 0.2, &polys);
    /* the rows and columns scan() would visit over the whole surface */
    CGFloat minx = INFINITY, maxx = -INFINITY, miny = INFINITY, maxy = -INFINITY;
    bool edges = false;
    for (int i = 0; i < polys.count; i++)
        for (int k = 0; k < polys.poly[i].count; k++) {
            CGPoint a = polys.poly[i].pt[k], b = polys.poly[i].pt[(k + 1) % polys.poly[i].count];
            CGFloat ay = (CGFloat)h - a.y, by = (CGFloat)h - b.y;
            if (!isfinite(a.x) || !isfinite(ay) || !isfinite(b.x) || !isfinite(by)) continue;
            if (a.x < minx) minx = a.x;
            if (a.x > maxx) maxx = a.x;
            if (ay == by) continue;
            edges = true;
            CGFloat lo = ay < by ? ay : by, hi = ay < by ? by : ay;
            if (lo < miny) miny = lo;
            if (hi > maxy) maxy = hi;
        }
    long r0 = edges ? (long)floor(miny) : 0, r1 = edges ? (long)ceil(maxy) : 0;
    if (r0 < 0) r0 = 0;
    if (r1 > (long)h) r1 = (long)h;
    long c0 = edges ? (long)floor(minx) - 1 : 0, c1 = edges ? (long)ceil(maxx) + 1 : 0;
    if (c0 < 0) c0 = 0;
    if (c1 > (long)w) c1 = (long)w;
    bool inside = edges && r0 < r1 && c0 < c1 && r0 >= (long)lr0 && r1 <= (long)lr1 && c0 >= (long)lc0 && c1 <= (long)lc1;
    size_t span = inside ? (size_t)(c1 - c0) + 1 : 0;
    size_t bytes = inside ? (size_t)(r1 - r0) * (span * sizeof(float) + 1) + (size_t)p->count * sizeof(struct cg_el) : 0;
    if (!inside || bytes > FILL_BYTES_MAX / 8) {
        /* not kept: filled as before, within the window */
        scan(&polys, w, h, even_odd, t->antialias, lr0, lr1, lc0, lc1, fill_row, &c);
        cg_polys_free(&polys);
        return;
    }
    struct fill_entry *f = calloc(1, sizeof *f);
    if (f) {
        f->refs = 1;
        f->hash = hash, f->count = p->count, f->eo = even_odd, f->aa = t->antialias, f->width = w, f->height = h;
        f->r0 = r0, f->r1 = r1, f->c0 = c0, f->c1 = c1, f->bytes = bytes;
        f->el = malloc((size_t)p->count * sizeof *f->el);
        f->has = calloc((size_t)(r1 - r0), 1);
        f->cov = malloc((size_t)(r1 - r0) * span * sizeof *f->cov);
    }
    if (!f || !f->el || !f->has || !f->cov) {
        if (f) fill_entry_release(f);
        scan(&polys, w, h, even_odd, t->antialias, lr0, lr1, lc0, lc1, fill_row, &c);
        cg_polys_free(&polys);
        return;
    }
    memcpy(f->el, p->el, (size_t)p->count * sizeof *f->el);
    struct record_ctx rc = {f};
    scan(&polys, w, h, even_odd, t->antialias, 0, h, 0, w, record_row, &rc);
    cg_polys_free(&polys);
    fill_replay(f, &c, lr0, lr1, lc0, lc1);
    pthread_mutex_lock(&fill_lock);
    fill_evict(bytes);
    size_t cap = sizeof fill_order / sizeof *fill_order;
    f->next = fill_table[hash % FILL_BUCKETS];
    fill_table[hash % FILL_BUCKETS] = f;
    fill_order[fill_tail++ % cap] = f;
    fill_bytes += bytes;
    pthread_mutex_unlock(&fill_lock);
}

struct mask_ctx { struct cg_mask *m; };

static void mask_row(void *arg, size_t row, size_t x0, size_t x1, const float *cov) {
    struct cg_mask *m = ((struct mask_ctx *)arg)->m;
    uint8_t *line = m->data + row * m->width;
    size_t first = x1, last = x0;   /* the columns written, for the box */
    for (size_t x = x0; x < x1; x++) {
        float k = cov[x - x0];
        if (k > 1) k = 1;
        uint8_t v = (uint8_t)(k * 255 + 0.5f);
        if (k <= 0 || !v) continue;
        line[x] = v;
        if (first == x1) first = x;
        last = x;
    }
    if (first == x1) return;
    if (m->x0 >= m->x1) m->x0 = first, m->x1 = last + 1, m->y0 = row, m->y1 = row + 1;
    if (first < m->x0) m->x0 = first;
    if (last + 1 > m->x1) m->x1 = last + 1;
    if (row < m->y0) m->y0 = row;
    if (row + 1 > m->y1) m->y1 = row + 1;
}

/* Views clip to rectangles: rows alike are copied. */
static bool mask_rect(struct cg_mask *m, const struct cg_polys *polys, bool aa, size_t lr0, size_t lr1, size_t lc0, size_t lc1) {
    struct rect_scan q;
    if (!rect_scan_start(&q, polys, m->width, m->height, aa, lr0, lr1, lc0, lc1)) return false;
    size_t c0 = (size_t)q.c0, c1 = (size_t)q.c1, span = c1 - c0;
    long done[SUBSAMPLES + 1];
    size_t first_x[SUBSAMPLES + 1], last_x[SUBSAMPLES + 1];
    for (int i = 0; i <= SUBSAMPLES; i++) done[i] = -1;
    struct mask_ctx c = {m};
    for (long row = q.r0; row < q.r1; row++) {
        int n;
        const float *cov = rect_scan_row(&q, row, &n);
        if (!cov) continue;
        if (done[n] >= 0) {
            /* the same row as one already written: copied */
            memcpy(m->data + (size_t)row * m->width + c0, m->data + (size_t)done[n] * m->width + c0, span);
            size_t first = first_x[n], last = last_x[n];
            if (first <= last) {
                if (m->x0 >= m->x1) m->x0 = first, m->x1 = last + 1, m->y0 = (size_t)row, m->y1 = (size_t)row + 1;
                if (first < m->x0) m->x0 = first;
                if (last + 1 > m->x1) m->x1 = last + 1;
                if ((size_t)row < m->y0) m->y0 = (size_t)row;
                if ((size_t)row + 1 > m->y1) m->y1 = (size_t)row + 1;
            }
            continue;
        }
        mask_row(&c, (size_t)row, c0, c1, cov);
        /* remember the row and the columns it wrote (they are the nonzero ones) */
        done[n] = row;
        const uint8_t *line = m->data + (size_t)row * m->width;
        size_t first = c1, last = c0;
        for (size_t x = c0; x < c1; x++)
            if (line[x]) { if (first == c1) first = x; last = x; }
        first_x[n] = first, last_x[n] = first == c1 ? 0 : last;
        if (first == c1) first_x[n] = 1, last_x[n] = 0;   /* (none: first > last) */
    }
    free(q.rows);
    return true;
}

void cg_mask_polys(struct cg_mask *m, const struct cg_polys *polys, bool even_odd, bool antialias) {
    cg_mask_polys_within(m, polys, even_odd, antialias, NULL);
}
/* Into a mask from cg_mask_new_unset: clears and scans only the polygons'
 * bounds within the given box (padded for antialiasing), the only place
 * coverage can land. */
void cg_mask_polys_region(struct cg_mask *m, const struct cg_polys *polys, bool even_odd, bool antialias,
                          size_t x0, size_t y0, size_t x1, size_t y1) {
    CGFloat minx = INFINITY, maxx = -INFINITY, miny = INFINITY, maxy = -INFINITY;
    for (int i = 0; i < polys->count; i++)
        for (int k = 0; k < polys->poly[i].count; k++) {
            CGPoint a = polys->poly[i].pt[k];
            if (!isfinite(a.x) || !isfinite(a.y)) continue;
            CGFloat ry = (CGFloat)m->height - a.y;
            if (a.x < minx) minx = a.x;
            if (a.x > maxx) maxx = a.x;
            if (ry < miny) miny = ry;
            if (ry > maxy) maxy = ry;
        }
    if (!(minx <= maxx && miny <= maxy)) return;
    CGFloat bx0 = floor(minx) - 2, bx1 = ceil(maxx) + 2, by0 = floor(miny) - 2, by1 = ceil(maxy) + 2;
    if (bx0 > (CGFloat)x0) x0 = bx0 >= (CGFloat)x1 ? x1 : (size_t)bx0;
    if (bx1 < (CGFloat)x1) x1 = bx1 <= (CGFloat)x0 ? x0 : (size_t)bx1;
    if (by0 > (CGFloat)y0) y0 = by0 >= (CGFloat)y1 ? y1 : (size_t)by0;
    if (by1 < (CGFloat)y1) y1 = by1 <= (CGFloat)y0 ? y0 : (size_t)by1;
    if (x0 >= x1 || y0 >= y1) return;
    for (size_t row = y0; row < y1; row++) memset(m->data + row * m->width + x0, 0, x1 - x0);
    if (mask_rect(m, polys, antialias, y0, y1, x0, x1)) return;
    struct mask_ctx c = {m};
    scan(polys, m->width, m->height, even_odd, antialias, y0, y1, x0, x1, mask_row, &c);
}

void cg_mask_polys_within(struct cg_mask *m, const struct cg_polys *polys, bool even_odd, bool antialias,
                          const struct cg_mask *within) {
    struct mask_ctx c = {m};
    if (within) scan(polys, m->width, m->height, even_odd, antialias, within->y0, within->y1, within->x0, within->x1, mask_row, &c);
    else scan(polys, m->width, m->height, even_odd, antialias, 0, m->height, 0, m->width, mask_row, &c);
}
