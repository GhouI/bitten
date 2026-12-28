/* Reading, filtering and writing textures, for shaders (shader_abi.h). */
#include <math.h>
#include <string.h>

#include "render.h"

typedef struct bn_tex Tex;
uint8_t bn_nowhere[1 << 16] __attribute__((aligned(4096)));

static inline uint32_t mip(uint32_t size, uint32_t level) { return size >> level ? size >> level : 1; }
static inline bn_f4 all(float v) { return (bn_f4){v, v, v, v}; }
static const bn_f4 nothing = {0, 0, 0, 0};

static bn_f4 swizzle(const Tex *t, bn_f4 v) {
    bn_i4 in = (bn_i4)v, out;
    for (int i = 0; i < 4; i++) {
        uint8_t s = t->swizzle[i];
        out[i] = s >= 2 ? in[s - 2] : s == 0 ? 0 : t->integer ? 1 : 0x3f800000;
    }
    return (bn_f4)out;
}
static inline uint8_t *texel_at(const Tex *t, uint32_t level, uint32_t layer, uint32_t x, uint32_t y, uint32_t z) {
    return t->data + layer * t->layer_bytes + t->level_offset[level] + z * t->image_bytes[level] + (size_t)y * t->row_bytes[level] +
           (size_t)x * t->texel_bytes;
}
static inline bn_f4 fetch(const Tex *t, uint32_t level, uint32_t layer, uint32_t x, uint32_t y, uint32_t z) {
    bn_f4 v = t->load(texel_at(t, level, layer, x, y, z));
    return __builtin_expect(t->swizzled, 0) ? swizzle(t, v) : v;
}

/* ---- by number ---- */

uint32_t bn_image_size(const Tex *t, uint32_t what, uint32_t level) {
    if (!t) return 0;
    switch (what) {
    case 0: return mip(t->width, level);
    case 1: return mip(t->height, level);
    case 2: return mip(t->depth, level);
    case 3: return t->layers;
    case 4: return t->levels;
    default: return t->samples;
    }
}
static bool inside(const Tex *t, bn_i4 at, uint32_t level) {
    return t && t->data && level < t->levels && (uint32_t)at[0] < mip(t->width, level) && (uint32_t)at[1] < mip(t->height, level) &&
           (uint32_t)at[2] < mip(t->depth, level) && (uint32_t)at[3] < t->layers;
}
bn_f4 bn_image_read(const Tex *t, bn_i4 at, uint32_t level) {
    if (t && t->samples > 1) level = 0;
    if (!inside(t, at, level)) return nothing;
    return fetch(t, level, (uint32_t)at[3], (uint32_t)at[0], (uint32_t)at[1], (uint32_t)at[2]);
}
void bn_image_write(const Tex *t, bn_i4 at, uint32_t level, bn_f4 value) {
    if (inside(t, at, level) && !bn_helper())
        t->store(texel_at(t, level, (uint32_t)at[3], (uint32_t)at[0], (uint32_t)at[1], (uint32_t)at[2]), value);
}
void *bn_image_address(const Tex *t, bn_i4 at, uint32_t level) {
    return inside(t, at, level) ? texel_at(t, level, (uint32_t)at[3], (uint32_t)at[0], (uint32_t)at[1], (uint32_t)at[2]) : NULL;
}

/* ---- by coordinate ---- */

#define MODE(s, axis) (((s) >> (BN_SAMP_S_SHIFT + 3 * (axis))) & 7)
#define OUTSIDE UINT32_MAX

/* Texel i of n under an address mode, or OUTSIDE for the border. */
static inline uint32_t wrap(int32_t i, int32_t n, uint32_t mode) {
    if (__builtin_expect((uint32_t)i < (uint32_t)n, 1)) return (uint32_t)i;
    switch (mode) {
    case 1: i = i < 0 ? -i - 1 : i; return (uint32_t)(i < n ? i : n - 1);          /* mirror, then clamp */
    case 2: i %= n; return (uint32_t)(i < 0 ? i + n : i);                          /* repeat */
    case 3: i %= 2 * n; if (i < 0) i += 2 * n; return (uint32_t)(i < n ? i : 2 * n - 1 - i); /* mirrored repeat */
    case 4: case 5: return OUTSIDE;                                                /* zero, border colour */
    default: return i < 0 ? 0 : (uint32_t)(n - 1);
    }
}
/* A coordinate as a number that fits an int, whatever it was. */
static inline float bounded(float v) { return v > -1e9f ? v < 1e9f ? v : 1e9f : -1e9f; }
static bn_f4 border(uint64_t s) {
    if (MODE(s, 0) != 5 && MODE(s, 1) != 5 && MODE(s, 2) != 5) return nothing;
    switch ((s >> BN_SAMP_BORDER_SHIFT) & 3) {
    case 1: return (bn_f4){0, 0, 0, 1};
    case 2: return all(1);
    default: return nothing;
    }
}

/* Where a sample falls: a level's texels, the layer and the coordinates in texels. */
struct place { uint32_t level, layer; int32_t size[3]; float at[3]; int axes; };

static void place(struct place *p, const Tex *t, uint64_t s, bn_f4 at, bn_i4 offset, uint32_t level) {
    p->level = level;
    p->size[0] = (int32_t)mip(t->width, level);
    p->size[1] = (int32_t)mip(t->height, level);
    p->size[2] = (int32_t)mip(t->depth, level);
    p->axes = t->type == BN_TEX_3D ? 3 : t->type == BN_TEX_1D || t->type == BN_TEX_1D_ARRAY || t->type == BN_TEX_BUFFER ? 1 : 2;
    for (int i = 0; i < p->axes; i++) p->at[i] = bounded(s & BN_SAMP_PIXEL ? at[i] : at[i] * (float)p->size[i]) + (float)offset[i];
    float layer = t->layers > 1 ? at[3] + 0.5f : 0;
    p->layer = layer > 0 ? layer < (float)t->layers ? (uint32_t)layer : t->layers - 1 : 0;
}
static inline bn_f4 one(const Tex *t, uint64_t s, const struct place *p, int32_t x, int32_t y, int32_t z) {
    uint32_t i = wrap(x, p->size[0], MODE(s, 0)), j = 0, k = 0;
    if (p->axes > 1) j = wrap(y, p->size[1], MODE(s, 1));
    if (p->axes > 2) k = wrap(z, p->size[2], MODE(s, 2));
    if (__builtin_expect(i == OUTSIDE || j == OUTSIDE || k == OUTSIDE, 0)) return border(s);
    return fetch(t, p->level, p->layer, i, j, k);
}
static bn_f4 filter(const Tex *t, uint64_t s, const struct place *p, bool linear) {
    if (!linear || t->integer)
        return one(t, s, p, (int32_t)floorf(p->at[0]), p->axes > 1 ? (int32_t)floorf(p->at[1]) : 0, p->axes > 2 ? (int32_t)floorf(p->at[2]) : 0);
    int32_t i[3] = {0, 0, 0};
    float f[3] = {0, 0, 0};
    for (int a = 0; a < p->axes; a++) {
        float v = p->at[a] - 0.5f, whole = floorf(v);
        i[a] = (int32_t)whole;
        f[a] = v - whole;
    }
    bn_f4 plane[2] = {nothing, nothing};
    for (int k = 0; k < (p->axes > 2 ? 2 : 1); k++) {
        bn_f4 a = one(t, s, p, i[0], i[1], i[2] + k), b = one(t, s, p, i[0] + 1, i[1], i[2] + k);
        plane[k] = a + (b - a) * all(f[0]);
        if (p->axes > 1) {
            a = one(t, s, p, i[0], i[1] + 1, i[2] + k), b = one(t, s, p, i[0] + 1, i[1] + 1, i[2] + k);
            bn_f4 below = a + (b - a) * all(f[0]);
            plane[k] += (below - plane[k]) * all(f[1]);
        }
    }
    return p->axes > 2 ? plane[0] + (plane[1] - plane[0]) * all(f[2]) : plane[0];
}

/* The face a direction meets, as its layer, and the place on it. */
static bn_f4 on_cube(bn_f4 d) {
    float ax = fabsf(d[0]), ay = fabsf(d[1]), az = fabsf(d[2]), u, v, m;
    int face;
    if (ax >= ay && ax >= az) m = ax, face = d[0] < 0, u = face ? d[2] : -d[2], v = -d[1];
    else if (ay >= az) m = ay, face = 2 + (d[1] < 0), u = d[0], v = face == 3 ? -d[2] : d[2];
    else m = az, face = 4 + (d[2] < 0), u = face == 5 ? -d[0] : d[0], v = -d[1];
    if (!(m > 0)) m = 1;
    return (bn_f4){(u / m + 1) * 0.5f, (v / m + 1) * 0.5f, 0, d[3] * 6 + (float)face};
}
static inline bool is_cube(const Tex *t) { return t->type == BN_TEX_CUBE || t->type == BN_TEX_CUBE_ARRAY; }

static inline float clamp_lod(uint64_t s, float lod, float least) {
    float lo = (float)((s >> BN_SAMP_LOD_MIN_SHIFT) & 255) / 16.0f, hi = (float)((s >> BN_SAMP_LOD_MAX_SHIFT) & 255) / 16.0f;
    if (lo < least) lo = least;
    return lod > lo ? lod < hi ? lod : hi : lo;
}

/* A sample at a level of detail. */
static bn_f4 sample_lod(const Tex *t, uint64_t s, bn_f4 at, bn_i4 offset, float lod) {
    uint32_t how = (s >> BN_SAMP_MIP_SHIFT) & 3, last = t->levels - 1;
    bool linear = s & (lod > 0 ? BN_SAMP_MIN_LINEAR : BN_SAMP_MAG_LINEAR);
    struct place p;
    if (!how || !(lod > 0) || !last) {
        /* a level asked for with pixel coordinates is that level, mipmapped or not */
        uint32_t level = !(lod > 0) ? 0 : (s & BN_SAMP_PIXEL) ? (uint32_t)(lod + 0.5f) : 0;
        place(&p, t, s, at, offset, level < last ? level : last);
        return filter(t, s, &p, linear);
    }
    if (how == 1) {
        uint32_t level = lod + 0.5f < (float)last ? (uint32_t)(lod + 0.5f) : last;
        place(&p, t, s, at, offset, level);
        return filter(t, s, &p, linear);
    }
    uint32_t level = lod < (float)last ? (uint32_t)lod : last;
    float f = lod < (float)last ? lod - (float)level : 0;
    place(&p, t, s, at, offset, level);
    bn_f4 a = filter(t, s, &p, linear);
    if (!(f > 0)) return a;
    place(&p, t, s, at, offset, level + 1);
    return a + (filter(t, s, &p, linear) - a) * all(f);
}

/* log2 of the texels a pixel covers, and, for an anisotropic sampler, the longer way across it. */
static float footprint(const Tex *t, uint64_t s, bn_f4 dx, bn_f4 dy, bn_f4 *along, int *taps) {
    bn_f4 size = s & BN_SAMP_PIXEL ? all(1) : (bn_f4){(float)t->width, (float)t->height, (float)t->depth, 0};
    bn_f4 x = dx * size, y = dy * size;
    float lx = x[0] * x[0] + x[1] * x[1] + x[2] * x[2], ly = y[0] * y[0] + y[1] * y[1] + y[2] * y[2];
    float major = sqrtf(lx > ly ? lx : ly);
    *taps = 1;
    int most = (int)((s >> BN_SAMP_ANISO_SHIFT) & 15) + 1;
    if (most > 1) {
        float minor = sqrtf(lx > ly ? ly : lx);
        if (major > minor * 1.01f && major > 1) {
            float ratio = minor > 0 ? major / minor : (float)most;
            *taps = ratio >= (float)most ? most : (int)ceilf(ratio);
            *along = lx > ly ? dx : dy;
            major /= (float)*taps;
        }
    }
    return major > 0 ? log2f(major) : -INFINITY;
}
static bn_f4 sample_grad(const Tex *t, uint64_t s, bn_f4 at, bn_i4 offset, bn_f4 dx, bn_f4 dy, float bias, float least) {
    bn_f4 along = nothing, sum = nothing;
    int taps;
    float lod = clamp_lod(s, footprint(t, s, dx, dy, &along, &taps) + bias, least);
    if (taps == 1 || t->integer) return sample_lod(t, s, at, offset, lod);
    for (int i = 0; i < taps; i++)
        sum += sample_lod(t, s, at + along * all(((float)i + 0.5f) / (float)taps - 0.5f), offset, lod);
    return sum * all(1.0f / (float)taps);
}

/* Whether the level depends on how fast the coordinates change. */
static inline bool needs_level(const Tex *t, uint64_t s) { return t->levels > 1 && ((s >> BN_SAMP_MIP_SHIFT) & 3); }

/* The change of a direction's place on its cube face, from the direction's own. */
static void cube_gradient(bn_f4 d, bn_f4 *dx, bn_f4 *dy) {
    float m = fmaxf(fabsf(d[0]), fmaxf(fabsf(d[1]), fabsf(d[2])));
    bn_f4 scale = all(m > 0 ? 0.5f / m : 0);
    *dx *= scale;
    *dy *= scale;
}

bn_f4 bn_image_sample(const Tex *t, uint64_t s, bn_f4 at, bn_i4 offset, float bias, float least) {
    if (!t || !t->data) return nothing;
    if (needs_level(t, s)) {
        bn_f4 dx = bn_ddx(at), dy = bn_ddy(at);
        if (is_cube(t)) cube_gradient(at, &dx, &dy), at = on_cube(at);
        return sample_grad(t, s, at, offset, dx, dy, bias, least);
    }
    return sample_lod(t, s, is_cube(t) ? on_cube(at) : at, offset, 0);
}
bn_f4 bn_image_sample_level(const Tex *t, uint64_t s, bn_f4 at, bn_i4 offset, float level) {
    if (!t || !t->data) return nothing;
    return sample_lod(t, s, is_cube(t) ? on_cube(at) : at, offset, clamp_lod(s, level, 0));
}
bn_f4 bn_image_sample_grad(const Tex *t, uint64_t s, bn_f4 at, bn_i4 offset, bn_f4 dx, bn_f4 dy, float least) {
    if (!t || !t->data) return nothing;
    if (is_cube(t)) cube_gradient(at, &dx, &dy), at = on_cube(at);
    return sample_grad(t, s, at, offset, dx, dy, 0, least);
}
float bn_image_lod(const Tex *t, uint64_t s, bn_f4 at, uint32_t clamped) {
    if (!t) return 0;
    bn_f4 dx = bn_ddx(at), dy = bn_ddy(at), along;
    int taps;
    float lod = footprint(t, s, dx, dy, &along, &taps);
    if (!clamped) return lod;
    lod = clamp_lod(s, lod, 0);
    return lod < (float)(t->levels - 1) ? lod : (float)(t->levels - 1);
}

/* ---- comparisons and gathers ---- */

static inline float passes(uint32_t compare, float ref, float v) {
    switch (compare) {
    case 1: return ref < v;
    case 2: return ref == v;
    case 3: return ref <= v;
    case 4: return ref > v;
    case 5: return ref != v;
    case 6: return ref >= v;
    case 7: return 1;
    default: return 0;
    }
}
/* The four texels a linear filter would blend, from the top left, and how far between them. */
static void corners(const Tex *t, uint64_t s, bn_f4 at, bn_i4 offset, uint32_t level, bn_f4 out[4], float *fx, float *fy) {
    struct place p;
    place(&p, t, s, is_cube(t) ? on_cube(at) : at, offset, level);
    if (p.axes < 2) p.at[1] = 0.5f;
    float x = p.at[0] - 0.5f, y = p.at[1] - 0.5f, wx = floorf(x), wy = floorf(y);
    *fx = x - wx;
    *fy = y - wy;
    for (int i = 0; i < 4; i++) out[i] = one(t, s, &p, (int32_t)wx + (i & 1), (int32_t)wy + (i >> 1), 0);
}
float bn_image_compare_level(const Tex *t, uint64_t s, bn_f4 at, bn_i4 offset, float ref, float level) {
    if (!t || !t->data) return 0;
    uint32_t compare = (s >> BN_SAMP_COMPARE_SHIFT) & 7, l = level > 0 ? (uint32_t)(level + 0.5f) : 0;
    if (l >= t->levels) l = t->levels - 1;
    if (!(s & BN_SAMP_MAG_LINEAR)) {
        struct place p;
        place(&p, t, s, is_cube(t) ? on_cube(at) : at, offset, l);
        return passes(compare, ref, filter(t, s, &p, false)[0]);
    }
    bn_f4 c[4];
    float fx, fy, v[4];
    corners(t, s, at, offset, l, c, &fx, &fy);
    for (int i = 0; i < 4; i++) v[i] = passes(compare, ref, c[i][0]);
    float top = v[0] + (v[1] - v[0]) * fx, bottom = v[2] + (v[3] - v[2]) * fx;
    return top + (bottom - top) * fy;
}
float bn_image_compare(const Tex *t, uint64_t s, bn_f4 at, bn_i4 offset, float ref, float bias, float least) {
    float lod = 0;
    if (t && needs_level(t, s)) {
        bn_f4 dx = bn_ddx(at), dy = bn_ddy(at), along;
        int taps;
        if (is_cube(t)) cube_gradient(at, &dx, &dy);
        lod = clamp_lod(s, footprint(t, s, dx, dy, &along, &taps) + bias, least);
    }
    return bn_image_compare_level(t, s, at, offset, ref, lod);
}
/* Counter-clockwise from the lower left, as Metal returns them. */
static bn_f4 gathered(const bn_f4 c[4], uint32_t k) { return (bn_f4){c[2][k], c[3][k], c[1][k], c[0][k]}; }
bn_f4 bn_image_gather(const Tex *t, uint64_t s, bn_f4 at, bn_i4 offset, uint32_t component) {
    if (!t || !t->data) return nothing;
    bn_f4 c[4];
    float fx, fy;
    corners(t, s, at, offset, 0, c, &fx, &fy);
    return gathered(c, component & 3);
}
bn_f4 bn_image_gather_compare(const Tex *t, uint64_t s, bn_f4 at, bn_i4 offset, float ref) {
    if (!t || !t->data) return nothing;
    bn_f4 c[4];
    float fx, fy;
    corners(t, s, at, offset, 0, c, &fx, &fy);
    for (int i = 0; i < 4; i++) c[i][0] = passes((s >> BN_SAMP_COMPARE_SHIFT) & 7, ref, c[i][0]);
    return gathered(c, 0);
}
