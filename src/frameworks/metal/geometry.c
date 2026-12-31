/* Draws: vertices are fetched and shaded, made into triangles, lines and
 * points, clipped, and handed to raster.c in bands of rows.
 *
 * Work goes in rounds of at most ROUND primitives so that memory stays
 * bounded; within a round, chunks of vertices, chunks of primitives and
 * then bands of rows are each spread over the processors. A pixel belongs
 * to one band, and a band takes its primitives in order, so the result does
 * not depend on how many processors there are. */
#include <math.h>
#include <stdlib.h>
#include <string.h>

#include "dx.h"
#include "raster.h"

#define ROUND 32768u
#define CHUNK 512u
#define RESTART UINT32_MAX

/* ---- pipelines ---- */

bool bitten_metal_link(struct bn_pipeline *p, const char **missing) {
    memset(p->from, 0xff, sizeof p->from);
    if (!p->fragment) return true;
    const struct bn_shader_desc *v = &p->vertex->desc, *f = &p->fragment->desc;
    for (int i = 0; i < f->varying_count; i++) {
        const struct bn_varying *in = &f->varyings[i], *out = NULL;
        for (int k = 0; k < v->varying_count && !out; k++)
            if (!strcmp(v->varyings[k].name, in->name)) out = &v->varyings[k];
        if (!out) {
            *missing = in->name;
            return false;
        }
        for (uint32_t k = 0; k < in->components; k++) {
            p->from[in->word + k] = k < out->components ? (int16_t)(out->word + k) : -1;
            p->how[in->word + k] = (uint8_t)(out->integer ? BN_FLAT : in->interpolation);
        }
    }
    return true;
}
DX_EXPORT("_bitten_metal_link", bitten_metal_link);

/* ---- vertex attributes ---- */

/* MTLVertexFormat: the channel's type, how many, and whether they are fractions. */
enum channel { U8, S8, U16, S16, F16, F32, S32, U32, PACKED };
static const struct { uint8_t type, count, normalized; } vertex_formats[] = {
    [1] = {U8, 2, 0}, {U8, 3, 0}, {U8, 4, 0}, {S8, 2, 0}, {S8, 3, 0}, {S8, 4, 0}, {U8, 2, 1}, {U8, 3, 1}, {U8, 4, 1}, {S8, 2, 1}, {S8, 3, 1}, {S8, 4, 1},
    {U16, 2, 0}, {U16, 3, 0}, {U16, 4, 0}, {S16, 2, 0}, {S16, 3, 0}, {S16, 4, 0}, {U16, 2, 1}, {U16, 3, 1}, {U16, 4, 1}, {S16, 2, 1}, {S16, 3, 1}, {S16, 4, 1},
    {F16, 2, 0}, {F16, 3, 0}, {F16, 4, 0}, {F32, 1, 0}, {F32, 2, 0}, {F32, 3, 0}, {F32, 4, 0}, {S32, 1, 0}, {S32, 2, 0}, {S32, 3, 0}, {S32, 4, 0},
    {U32, 1, 0}, {U32, 2, 0}, {U32, 3, 0}, {U32, 4, 0}, {PACKED, 4, 1}, {PACKED, 4, 0}, {U8, 4, 2},
    [45] = {U8, 1, 0}, {S8, 1, 0}, {U8, 1, 1}, {S8, 1, 1}, {U16, 1, 0}, {S16, 1, 0}, {U16, 1, 1}, {S16, 1, 1}, {F16, 1, 0}, {PACKED, 3, 2}, {PACKED, 3, 3},
};

/* Four lanes: whole numbers, or floats. */
static void fetch_attribute(uint8_t format, const uint8_t *p, uint32_t out[4]) {
    static const uint8_t sizes[] = {1, 1, 2, 2, 2, 4, 4, 4};
    if (format >= sizeof vertex_formats / sizeof vertex_formats[0] || !vertex_formats[format].count) format = 31;
    uint8_t type = vertex_formats[format].type, count = vertex_formats[format].count, normalized = vertex_formats[format].normalized;
    bool integer = !normalized && type != F16 && type != F32 && type != PACKED;
    float f[4] = {0, 0, 0, 1};
    if (type == PACKED) {
        uint32_t w;
        memcpy(&w, p, 4);
        bn_f4 v;
        if (format == 40) {      /* signed, ten bits each */
            for (int i = 0; i < 3; i++) f[i] = fmaxf((float)((int32_t)(w << (22 - 10 * i)) >> 22) / 511.0f, -1);
            f[3] = fmaxf((float)((int32_t)w >> 30), -1);
        } else {
            v = bitten_metal_format(format == 41 ? 90 : format == 54 ? 92 : 93)->load(p);
            memcpy(f, &v, 16);
        }
        memcpy(out, f, 16);
        return;
    }
    if (integer) out[0] = out[1] = out[2] = 0, out[3] = 1;
    for (int i = 0; i < count; i++) {
        const uint8_t *q = p + i * sizes[type];
        int32_t n = 0;
        float x = 0;
        switch (type) {
        case U8: n = *q; x = (float)n / 255.0f; break;
        case S8: n = *(const int8_t *)q; x = fmaxf((float)n / 127.0f, -1); break;
        case U16: { uint16_t v; memcpy(&v, q, 2); n = v; x = (float)n / 65535.0f; break; }
        case S16: { int16_t v; memcpy(&v, q, 2); n = v; x = fmaxf((float)n / 32767.0f, -1); break; }
        case F16: x = bitten_metal_format(25)->load(q)[0]; break;
        default: memcpy(&n, q, 4); memcpy(&x, q, 4); break;
        }
        if (integer) out[i] = (uint32_t)n;
        else f[normalized == 2 && i < 3 ? 2 - i : i] = x;
    }
    if (!integer) memcpy(out, f, 16);
}

/* The attribute `i` of a vertex, or false where the pipeline or the buffers have none. */
bool bitten_metal_attribute(const struct bn_pipeline *p, int i, const void *const *buffers, uint32_t vertex, uint32_t instance,
                            uint32_t base_instance, uint32_t out[4]) {
    if (i < 0 || i >= BN_ATTRIBUTES || !p->attributes[i].used) return false;
    uint32_t b = p->attributes[i].buffer, rate = p->layouts[b].rate;
    if (!buffers[b]) return false;
    /* MTLVertexStepFunction: 0 constant, 1 per vertex, 2 per instance */
    uint64_t n = p->layouts[b].step == 0 ? 0 : p->layouts[b].step == 1 ? vertex : base_instance + (rate ? instance / rate : 0);
    fetch_attribute(p->attributes[i].format, (const uint8_t *)buffers[b] + n * p->layouts[b].stride + p->attributes[i].offset, out);
    return true;
}
DX_EXPORT("_bitten_metal_attribute", bitten_metal_attribute);

/* ---- a draw under way ---- */

struct clipped { struct clipped *next; uint32_t used, room; uint8_t bytes[] __attribute__((aligned(16))); };
struct chunk {              /* the primitives made from CHUNK of the draw's */
    struct bn_primitive *list;
    uint32_t count, room;
    struct clipped *extra;  /* vertices that clipping made */
};
struct geometry {
    const struct bn_draw *d;
    const struct bn_args *args;
    struct bn_raster raster;
    const uint32_t *ids, *slots;   /* the vertices to shade, and where each index finds its own */
    const uint32_t (*primitives)[3];
    uint32_t unique, per_instance, corners;
    uint32_t first_instance, instances;  /* of this round */
    uint8_t *vertices;
    size_t stride;
    uint32_t first_primitive, end_primitive;
    struct chunk *chunks;
    int32_t band;
};

static void shade_vertices(void *context, uint32_t part) {
    struct geometry *g = context;
    const struct bn_draw *d = g->d;
    const struct bn_pipeline *p = d->pipeline;
    uint32_t at = part * CHUNK, end = at + CHUNK, all = g->unique * g->instances;
    if (end > all) end = all;
    uint32_t attributes[BN_ATTRIBUTES][4];
    memset(attributes, 0, sizeof attributes);
    for (; at < end; at++) {
        uint32_t instance = g->first_instance + at / g->unique, id = g->ids[at % g->unique];
        struct bn_vertex *v = (struct bn_vertex *)(g->vertices + at * g->stride);
        struct bn_vertex_in in = {id, d->base_instance + instance, (uint32_t)(d->indices ? d->base_vertex : (int32_t)d->start), d->base_instance,
                                  (const uint32_t(*)[4])attributes};
        for (int i = 0; i < BN_ATTRIBUTES; i++)
            bitten_metal_attribute(p, i, (const void *const *)g->args->buffers, id, instance, d->base_instance, attributes[i]);
        struct bn_vertex_out out;
        memset(&out, 0, sizeof out);
        out.point_size = 1;
        out.varyings = v->words;
        p->vertex->call(g->args, &in, &out);
        memcpy(v->position, out.position, 16);
        v->size = out.point_size;
        memcpy(v->clip, out.clip, sizeof v->clip);
        v->layer = out.layer;
        v->viewport = out.viewport;
    }
}

/* ---- clipping ---- */

/* The planes, each a distance that is negative outside: near, far, and far
 * enough to the sides that a pixel's place still fits its integers; then the
 * shader's own. */
#define PLANES (6 + BN_CLIPS)
#define GUARD 64.0f
static inline float distance(const struct bn_vertex *v, int plane) {
    const float *p = v->position;
    switch (plane) {
    case 0: return p[2];
    case 1: return p[3] - p[2];
    case 2: return p[0] + GUARD * p[3];
    case 3: return GUARD * p[3] - p[0];
    case 4: return p[1] + GUARD * p[3];
    case 5: return GUARD * p[3] - p[1];
    default: return v->clip[plane - 6];
    }
}
static struct bn_vertex *new_vertex(struct chunk *c, size_t stride) {
    if (!c->extra || c->extra->used + stride > c->extra->room) {
        size_t room = stride * 64;
        struct clipped *b = malloc(sizeof *b + room);
        if (!b) abort();
        b->next = c->extra, b->used = 0, b->room = (uint32_t)room;
        c->extra = b;
    }
    struct bn_vertex *v = (struct bn_vertex *)(c->extra->bytes + c->extra->used);
    c->extra->used += (uint32_t)stride;
    return v;
}
static struct bn_vertex *between(const struct geometry *g, struct chunk *c, const struct bn_vertex *a, const struct bn_vertex *b, float t) {
    struct bn_vertex *v = new_vertex(c, g->stride);
    *v = *a;
    for (int i = 0; i < 4; i++) v->position[i] = a->position[i] + (b->position[i] - a->position[i]) * t;
    for (int i = 0; i < BN_CLIPS; i++) v->clip[i] = a->clip[i] + (b->clip[i] - a->clip[i]) * t;
    v->size = a->size + (b->size - a->size) * t;
    for (uint32_t i = 0; i < g->raster.words; i++) {   /* integers are flat: nothing reads these for them */
        float x, y;
        memcpy(&x, &a->words[i], 4);
        memcpy(&y, &b->words[i], 4);
        x += (y - x) * t;
        memcpy(&v->words[i], &x, 4);
    }
    return v;
}

/* ---- to the target ---- */

static bool place(const struct bn_draw *d, struct bn_primitive *p) {
    uint32_t at = p->flat->viewport < d->viewport_count ? p->flat->viewport : 0;
    const struct bn_viewport *view = &d->viewports[at];
    float x0 = INFINITY, y0 = INFINITY, x1 = -INFINITY, y1 = -INFINITY;
    for (int i = 0; i < p->corners; i++) {
        const float *c = p->v[i]->position;
        float iw = 1.0f / c[3];
        double x = view->x + (c[0] * iw + 1.0) * 0.5 * view->width, y = view->y + (1.0 - c[1] * iw) * 0.5 * view->height;
        if (!(fabs(x) < 4e6) || !(fabs(y) < 4e6)) return false;
        p->x[i] = (int32_t)lrint(x * 256.0);
        p->y[i] = (int32_t)lrint(y * 256.0);
        p->z[i] = (float)(view->near + c[2] * iw * (view->far - view->near));
        p->iw[i] = iw;
        x0 = fminf(x0, (float)x), y0 = fminf(y0, (float)y), x1 = fmaxf(x1, (float)x), y1 = fmaxf(y1, (float)y);
    }
    if (p->corners == 1) {
        p->size = p->v[0]->size > 1 ? fminf(p->v[0]->size, 511) : 1;
        float half = p->size * 0.5f;
        /* the pixels whose centres are inside */
        p->x0 = (int32_t)ceilf(x0 - half - 0.5f), p->x1 = (int32_t)ceilf(x0 + half - 0.5f);
        p->y0 = (int32_t)ceilf(y0 - half - 0.5f), p->y1 = (int32_t)ceilf(y0 + half - 0.5f);
    } else {
        p->x0 = (int32_t)floorf(x0) - 1, p->y0 = (int32_t)floorf(y0) - 1;
        p->x1 = (int32_t)ceilf(x1) + 1, p->y1 = (int32_t)ceilf(y1) + 1;
    }
    p->front = 1;
    if (p->corners == 3) {
        int64_t area = (int64_t)(p->x[1] - p->x[0]) * (p->y[2] - p->y[0]) - (int64_t)(p->x[2] - p->x[0]) * (p->y[1] - p->y[0]);
        if (area == 0) return false;
        p->front = (area > 0) == (d->winding == 0);    /* clockwise as seen, with y down */
        if (d->cull && d->cull == (p->front ? 1 : 2)) return false;
    }
    int64_t left = 0, top = 0, right = d->width, bottom = d->height;
    int64_t vx0 = (int64_t)floor(fmin(view->x, view->x + view->width)), vx1 = (int64_t)ceil(fmax(view->x, view->x + view->width));
    int64_t vy0 = (int64_t)floor(fmin(view->y, view->y + view->height)), vy1 = (int64_t)ceil(fmax(view->y, view->y + view->height));
    if (vx0 > left) left = vx0;
    if (vy0 > top) top = vy0;
    if (vx1 < right) right = vx1;
    if (vy1 < bottom) bottom = vy1;
    if (d->scissor_count) {
        const struct bn_scissor *s = &d->scissors[at < d->scissor_count ? at : 0];
        if ((int64_t)s->x > left) left = (int64_t)s->x;
        if ((int64_t)s->y > top) top = (int64_t)s->y;
        if ((int64_t)(s->x + s->width) < right) right = (int64_t)(s->x + s->width);
        if ((int64_t)(s->y + s->height) < bottom) bottom = (int64_t)(s->y + s->height);
    }
    if (p->x0 < left) p->x0 = (int32_t)left;
    if (p->y0 < top) p->y0 = (int32_t)top;
    if (p->x1 > right) p->x1 = (int32_t)right;
    if (p->y1 > bottom) p->y1 = (int32_t)bottom;
    return p->x0 < p->x1 && p->y0 < p->y1;
}

static void add(const struct geometry *g, struct chunk *c, struct bn_primitive *p) {
    if (!place(g->d, p)) return;
    if (c->count == c->room) {
        c->room = c->room ? c->room * 2 : CHUNK;
        c->list = realloc(c->list, c->room * sizeof *c->list);
        if (!c->list) abort();
    }
    c->list[c->count++] = *p;
}
static void add_triangle(const struct geometry *g, struct chunk *c, struct bn_primitive *p) {
    if (!g->d->lines) {
        add(g, c, p);
        return;
    }
    const struct bn_vertex *v[3] = {p->v[0], p->v[1], p->v[2]};
    p->corners = 2;
    for (int i = 0; i < 3; i++) {
        p->v[0] = v[i], p->v[1] = v[(i + 1) % 3];
        add(g, c, p);
    }
}

static void clip(const struct geometry *g, struct chunk *c, struct bn_primitive *p) {
    uint32_t outside = 0, everywhere = ~0u, planes = 6 + (uint32_t)g->d->pipeline->vertex->desc.clip_count;
    if (planes > PLANES) planes = PLANES;
    for (int i = 0; i < p->corners; i++) {
        uint32_t out = 0;
        for (uint32_t k = g->d->depth_clamp ? 2 : 0; k < planes; k++) out |= (uint32_t)!(distance(p->v[i], (int)k) >= 0) << k;
        if (!(p->v[i]->position[3] > 0)) out |= 1u << 31;
        outside |= out;
        everywhere &= out;
    }
    if (everywhere) return;
    if (!outside) {
        if (p->corners == 3) add_triangle(g, c, p);
        else add(g, c, p);
        return;
    }
    if (p->corners == 1) {
        if (!(outside & ~0x3cu)) add(g, c, p);   /* a point over the edge still shows its size */
        return;
    }
    const struct bn_vertex *in[2][3 + PLANES + 1];
    int n = p->corners, from = 0;
    for (int i = 0; i < n; i++) in[0][i] = p->v[i];
    for (uint32_t k = g->d->depth_clamp ? 2 : 0; k < planes; k++) {
        if (!(outside >> k & 1)) continue;
        const struct bn_vertex **src = in[from], **dst = in[!from];
        int m = 0;
        for (int i = 0; i < n; i++) {
            const struct bn_vertex *a = src[i], *b = src[(i + 1) % n];
            float da = distance(a, (int)k), db = distance(b, (int)k);
            bool ia = da >= 0, ib = db >= 0;
            if (ia) dst[m++] = a;
            if (ia != ib && (p->corners == 3 || i == 0))
                /* from the inside out, so that two triangles sharing the edge cut it at the same place */
                dst[m++] = ia ? between(g, c, a, b, da / (da - db)) : between(g, c, b, a, db / (db - da));
        }
        from = !from;
        n = m;
        if (n < 2) return;
    }
    const struct bn_vertex **v = in[from];
    for (int i = 0; i < n; i++)
        if (!(v[i]->position[3] > 0)) return;
    if (p->corners == 2) {
        p->v[0] = v[0], p->v[1] = v[1];
        add(g, c, p);
        return;
    }
    for (int i = 1; i + 1 < n; i++) {
        struct bn_primitive q = *p;
        q.v[0] = v[0], q.v[1] = v[i], q.v[2] = v[i + 1];
        add_triangle(g, c, &q);
    }
}

static void make_primitives(void *context, uint32_t part) {
    struct geometry *g = context;
    struct chunk *c = &g->chunks[part];
    uint32_t at = g->first_primitive + part * CHUNK, end = at + CHUNK;
    if (end > g->end_primitive) end = g->end_primitive;
    c->count = 0;
    for (; at < end; at++) {
        uint32_t instance = at / g->per_instance, k = at % g->per_instance;
        const uint8_t *vertices = g->vertices + (size_t)instance * g->unique * g->stride;
        struct bn_primitive p = {.corners = (uint8_t)g->corners, .id = k, .size = 1};
        for (uint32_t i = 0; i < g->corners; i++) p.v[i] = (const struct bn_vertex *)(vertices + g->primitives[k][i] * g->stride);
        for (uint32_t i = g->corners; i < 3; i++) p.v[i] = p.v[0];
        p.flat = p.v[0];
        p.layer = (uint16_t)(p.flat->layer < g->d->layers ? p.flat->layer : g->d->layers - 1);
        clip(g, c, &p);
    }
}

static uint32_t chunks_of(uint32_t n) { return (n + CHUNK - 1) / CHUNK; }
static void draw_band(void *context, uint32_t band) {
    struct geometry *g = context;
    int32_t y = (int32_t)band * g->band;
    for (uint32_t i = 0; i < chunks_of(g->end_primitive - g->first_primitive); i++)
        if (g->chunks[i].count) bn_raster_rows(&g->raster, g->chunks[i].list, g->chunks[i].count, y, y + g->band);
}

/* ---- the primitives of one instance, as places among its indices ---- */

static uint32_t assemble(uint32_t type, const uint32_t *slots, uint32_t n, uint32_t (*out)[3]) {
    uint32_t count = 0;
    if (type == 0 || type == 1 || type == 3) {
        uint32_t corners = type == 0 ? 1 : type == 1 ? 2 : 3;
        for (uint32_t i = 0; i + corners <= n; i += corners) {
            bool whole = true;
            for (uint32_t k = 0; k < corners; k++) whole &= (out[count][k] = slots[i + k]) != RESTART;
            count += whole;
        }
        return count;
    }
    uint32_t corners = type == 2 ? 2 : 3, run = 0;
    for (uint32_t i = 0; i < n; i++) {
        if (slots[i] == RESTART) {
            run = 0;
            continue;
        }
        if (++run < corners) continue;
        uint32_t first = i + 1 - corners;
        out[count][0] = slots[first];
        /* every other triangle of a strip is wound the other way */
        bool odd = corners == 3 && (run & 1) == 0;
        out[count][1] = slots[first + (odd ? 2 : 1)];
        if (corners == 3) out[count][2] = slots[first + (odd ? 1 : 2)];
        count++;
    }
    return count;
}

/* The vertices to shade, each once, and where each index's is. */
static uint32_t number(const struct bn_draw *d, uint32_t *ids, uint32_t *slots) {
    if (!d->indices) {
        for (uint32_t i = 0; i < d->count; i++) ids[i] = d->start + i, slots[i] = i;
        return d->count;
    }
    uint32_t least = UINT32_MAX, most = 0, n = 0, restart = d->index_bytes == 2 ? 0xffff : UINT32_MAX;
    for (uint32_t i = 0; i < d->count; i++) {
        uint32_t v = d->index_bytes == 2 ? ((const uint16_t *)d->indices)[i] : ((const uint32_t *)d->indices)[i];
        slots[i] = v == restart ? RESTART : v;
        if (v == restart) continue;
        if (v < least) least = v;
        if (v > most) most = v;
    }
    if (least > most) return 0;
    uint32_t range = most - least;
    uint32_t *seen = range / 4 <= d->count ? malloc(((size_t)range + 1) * 4) : NULL;
    if (seen) memset(seen, 0xff, ((size_t)range + 1) * 4);
    for (uint32_t i = 0; i < d->count; i++) {
        if (slots[i] == RESTART) continue;
        uint32_t v = slots[i], *known = seen ? &seen[v - least] : NULL;
        if (known && *known != RESTART) {
            slots[i] = *known;
            continue;
        }
        if (known) *known = n;
        ids[n] = v + (uint32_t)d->base_vertex;
        slots[i] = n++;
    }
    free(seen);
    return n;
}

/* The bindings with somewhere to read for each buffer that is not there. */
static struct bn_args complete(const struct bn_args *a, const struct bn_shader *shader) {
    struct bn_args r = *a;
    for (int i = 0; i < BN_BUFFERS; i++)
        if (!r.buffers[i]) r.buffers[i] = bn_nowhere;
    r.shader = shader;
    return r;
}

void bitten_metal_draw(const struct bn_draw *d) {
    const struct bn_pipeline *p = d->pipeline;
    if (!p || !p->vertex || !d->count || !d->instances) return;
    struct bn_args vertex = complete(d->vertex, p->vertex), fragment = complete(d->fragment, p->fragment);
    struct geometry g = {.d = d, .args = &vertex, .corners = d->primitive == 0 ? 1 : d->primitive <= 2 ? 2 : 3};
    bn_raster_prepare(&g.raster, d, &fragment);
    g.stride = (sizeof(struct bn_vertex) + g.raster.words * 4 + 15) & ~(size_t)15;
    uint32_t *ids = malloc((size_t)d->count * 4), *slots = malloc((size_t)d->count * 4);
    uint32_t(*primitives)[3] = malloc(((size_t)d->count + 1) * sizeof *primitives);
    if (!ids || !slots || !primitives) goto done;
    g.unique = number(d, ids, slots);
    g.per_instance = assemble(d->primitive, slots, d->count, primitives);
    if (!g.unique) goto done;
    g.ids = ids, g.slots = slots, g.primitives = (const uint32_t(*)[3])primitives;

    uint32_t batch = ROUND / (g.unique > g.per_instance ? g.unique : g.per_instance ? g.per_instance : 1);
    if (!batch) batch = 1;
    if (batch > d->instances) batch = d->instances;
    g.vertices = aligned_alloc(16, (size_t)batch * g.unique * g.stride);
    g.chunks = calloc(chunks_of(ROUND), sizeof *g.chunks);
    if (!g.vertices || !g.chunks) goto done;
    bool draws = p->rasterizes && g.per_instance && d->width && d->height && d->layers;
    for (g.first_instance = 0; g.first_instance < d->instances; g.first_instance += batch) {
        g.instances = d->instances - g.first_instance < batch ? d->instances - g.first_instance : batch;
        bn_parallel(chunks_of(g.unique * g.instances), shade_vertices, &g);
        uint32_t all = draws ? g.per_instance * g.instances : 0;
        for (g.first_primitive = 0; g.first_primitive < all; g.first_primitive += ROUND) {
            g.end_primitive = all - g.first_primitive < ROUND ? all : g.first_primitive + ROUND;
            uint32_t parts = chunks_of(g.end_primitive - g.first_primitive);
            bn_parallel(parts, make_primitives, &g);
            /* few pixels are not worth waking the other processors for */
            uint64_t pixels = 0;
            int32_t bottom = 0;
            for (uint32_t i = 0; i < parts; i++)
                for (uint32_t k = 0; k < g.chunks[i].count; k++) {
                    const struct bn_primitive *q = &g.chunks[i].list[k];
                    pixels += (uint64_t)(q->x1 - q->x0) * (uint64_t)(q->y1 - q->y0);
                    if (q->y1 > bottom) bottom = q->y1;
                }
            g.band = pixels < 2048 ? (int32_t)((d->height + 1) & ~1u) : 16;
            bn_parallel((uint32_t)((bottom + g.band - 1) / g.band), draw_band, &g);
        }
    }
done:
    for (uint32_t i = 0; g.chunks && i < chunks_of(ROUND); i++) {
        free(g.chunks[i].list);
        for (struct clipped *c = g.chunks[i].extra, *n; c; c = n) n = c->next, free(c);
    }
    free(g.chunks);
    free(g.vertices);
    free(ids);
    free(slots);
    free(primitives);
}

DX_EXPORT("_bitten_metal_draw", bitten_metal_draw);

/* ---- clears ---- */

struct fill { const struct bn_target *t; uint32_t width, height; uint8_t texel[16]; uint32_t at, bytes; };
static void fill_rows(void *context, uint32_t part) {
    const struct fill *f = context;
    const struct bn_target *t = f->t;
    uint32_t size = t->format->bytes;
    for (uint32_t i = part * 64; i < part * 64 + 64 && i < f->height; i++) {
        uint8_t *row = t->data + (size_t)i * t->row_bytes;
        if (f->bytes == size) {
            size_t n = (size_t)f->width * size, done = size;
            memcpy(row, f->texel, size);
            for (; done * 2 <= n; done *= 2) memcpy(row + done, row, done);
            memcpy(row + done, row, n - done);
        } else {
            for (uint32_t x = 0; x < f->width; x++) memcpy(row + (size_t)x * size + f->at, f->texel, f->bytes);
        }
    }
}
/* `stencil`: whether the value is the stencil of a texture that also holds depth, or the other way about. */
void bitten_metal_fill(const struct bn_target *t, uint32_t width, uint32_t height, uint32_t layers, const uint32_t value[4], int stencil) {
    if (!t->data || !width || !height) return;
    struct bn_target layer = *t;
    struct fill f = {&layer, width, height, {0}, 0, t->format->bytes};
    if (stencil) {
        f.texel[0] = (uint8_t)value[0];
        f.at = t->stencil_offset, f.bytes = 1;
    } else {
        bn_f4 v;
        memcpy(&v, value, 16);
        t->format->store(f.texel, v);
        if ((t->format->flags & BN_DEPTH) && (t->format->flags & BN_STENCIL)) f.bytes = 4;
    }
    for (uint32_t i = 0; i < layers; i++, layer.data += t->layer_bytes) bn_parallel((height + 63) / 64, fill_rows, &f);
}
DX_EXPORT("_bitten_metal_fill", bitten_metal_fill);
