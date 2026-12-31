/* Drawing with shaders compiled from AIR (tools/metal-compile.py): one
 * colour target of the few formats those shaders read, and triangles. A
 * function is bn_call_<name>(args, out), and a manifest names what each
 * argument and output is. Each vertex is shaded, triangles are rasterised
 * with perspective-correct interpolation of the vertex outputs into the
 * fragment inputs of the same name, each covered pixel is shaded, and the
 * colour is blended into the target. */
#include <math.h>
#include <pthread.h>

#import "BNMetal.h"

enum { F_R8 = 0, F_RGBA8 = 1, F_BGRA8 = 2, F_RGBA32F = 3, F_RG8 = 4, F_RGBA16F = 5, F_RGBA8_SRGB = 6, F_BGRA8_SRGB = 7 };

int air_format(MTLPixelFormat f) {
    switch ((NSUInteger)f) {
    case 1: case 10: return F_R8;      /* A8, R8 */
    case 30: return F_RG8;
    case 70: return F_RGBA8;
    case 71: return F_RGBA8_SRGB;
    case 80: return F_BGRA8;
    case 81: return F_BGRA8_SRGB;
    case 115: return F_RGBA16F;
    case 125: return F_RGBA32F;
    default: return -1;
    }
}
static float srgb_to_linear_lut[256];
static uint8_t linear_to_srgb_lut[4096];
static pthread_once_t srgb_lut_once = PTHREAD_ONCE_INIT;

static void init_srgb_luts(void) {
    for (int i = 0; i < 256; i++) {
        float c = i / 255.0f;
        srgb_to_linear_lut[i] = c <= 0.04045f ? c / 12.92f : powf((c + 0.055f) / 1.055f, 2.4f);
    }
    for (int i = 0; i < 4096; i++) {
        float c = i / 4095.0f;
        float s = c <= 0.0031308f ? c * 12.92f : 1.055f * powf(c, 1.0f / 2.4f) - 0.055f;
        int v = (int)(s * 255.0f + 0.5f);
        linear_to_srgb_lut[i] = (uint8_t)(v < 0 ? 0 : v > 255 ? 255 : v);
    }
}
static inline uint8_t linear_to_srgb8(float c) {
    if (!(c > 0.0f)) return 0;
    if (c >= 1.0f) return 255;
    return linear_to_srgb_lut[(int)(c * 4095.0f + 0.5f)];
}
static uint16_t float_to_half(float f) {
    uint32_t x;
    memcpy(&x, &f, 4);
    uint32_t s = (x >> 16) & 0x8000, e = (x >> 23) & 0xff, m = x & 0x7fffff;
    if (e == 0xff) return (uint16_t)(s | 0x7c00 | (m ? 0x200 : 0));
    int ne = (int)e - 127 + 15;
    if (ne >= 31) return (uint16_t)(s | 0x7c00);
    if (ne <= 0) {
        if (ne < -10) return (uint16_t)s;
        m |= 0x800000;
        int shift = 14 - ne;
        return (uint16_t)(s | (m >> shift));
    }
    return (uint16_t)(s | (uint32_t)ne << 10 | m >> 13);
}
static float half_to_float(uint16_t h) {
    uint32_t s = (uint32_t)(h & 0x8000) << 16, e = (h >> 10) & 0x1f, m = h & 0x3ff, f;
    if (e == 0) {
        if (m == 0) {
            f = s;
        } else {
            uint32_t exp = 127 - 14;
            while (!(m & 0x400)) { m <<= 1; exp--; }
            m &= 0x3ff;
            f = s | (exp << 23) | (m << 13);
        }
    } else if (e == 31) {
        f = s | 0x7f800000 | (m << 13);
    } else {
        f = s | ((e + 127 - 15) << 23) | (m << 13);
    }
    float r;
    memcpy(&r, &f, 4);
    return r;
}
static uint8_t unorm8(float v) {
    if (!(v > 0)) return 0;
    if (v >= 1) return 255;
    return (uint8_t)(v * 255.0f + 0.5f);
}

static void load_pixel(const struct bn_mtl_texture *t, int x, int y, float *o) {
    const uint8_t *p = t->data + (size_t)y * (size_t)t->bytes_per_row;
    switch (t->format) {
    case F_R8: o[0] = p[x] / 255.0f; o[1] = o[2] = 0; o[3] = 1; break;
    case F_RG8: o[0] = p[2 * x] / 255.0f; o[1] = p[2 * x + 1] / 255.0f; o[2] = 0; o[3] = 1; break;
    case F_RGBA8:
        for (int i = 0; i < 4; i++) o[i] = p[4 * x + i] / 255.0f;
        break;
    case F_RGBA8_SRGB:
        pthread_once(&srgb_lut_once, init_srgb_luts);
        for (int i = 0; i < 3; i++) o[i] = srgb_to_linear_lut[p[4 * x + i]];
        o[3] = p[4 * x + 3] / 255.0f;
        break;
    case F_BGRA8:
        o[2] = p[4 * x] / 255.0f; o[1] = p[4 * x + 1] / 255.0f; o[0] = p[4 * x + 2] / 255.0f; o[3] = p[4 * x + 3] / 255.0f;
        break;
    case F_BGRA8_SRGB:
        pthread_once(&srgb_lut_once, init_srgb_luts);
        o[2] = srgb_to_linear_lut[p[4 * x]]; o[1] = srgb_to_linear_lut[p[4 * x + 1]];
        o[0] = srgb_to_linear_lut[p[4 * x + 2]]; o[3] = p[4 * x + 3] / 255.0f;
        break;
    case F_RGBA16F: {
        uint16_t h[4];
        memcpy(h, p + (size_t)x * 8, 8);
        for (int i = 0; i < 4; i++) o[i] = half_to_float(h[i]);
        break;
    }
    case F_RGBA32F: memcpy(o, p + (size_t)x * 16, 16); break;
    }
}
static void store_pixel(struct bn_mtl_texture *t, int x, int y, const float *in) {
    uint8_t *p = t->data + (size_t)y * (size_t)t->bytes_per_row;
    switch (t->format) {
    case F_R8: p[x] = unorm8(in[0]); break;
    case F_RG8: p[2 * x] = unorm8(in[0]); p[2 * x + 1] = unorm8(in[1]); break;
    case F_RGBA8: for (int i = 0; i < 4; i++) p[4 * x + i] = unorm8(in[i]); break;
    case F_RGBA8_SRGB:
        pthread_once(&srgb_lut_once, init_srgb_luts);
        for (int i = 0; i < 3; i++) p[4 * x + i] = linear_to_srgb8(in[i]);
        p[4 * x + 3] = unorm8(in[3]);
        break;
    case F_BGRA8:
        p[4 * x] = unorm8(in[2]); p[4 * x + 1] = unorm8(in[1]); p[4 * x + 2] = unorm8(in[0]); p[4 * x + 3] = unorm8(in[3]);
        break;
    case F_BGRA8_SRGB:
        pthread_once(&srgb_lut_once, init_srgb_luts);
        p[4 * x] = linear_to_srgb8(in[2]); p[4 * x + 1] = linear_to_srgb8(in[1]);
        p[4 * x + 2] = linear_to_srgb8(in[0]); p[4 * x + 3] = unorm8(in[3]);
        break;
    case F_RGBA16F: {
        uint16_t h[4];
        for (int i = 0; i < 4; i++) h[i] = float_to_half(in[i]);
        memcpy(p + (size_t)x * 8, h, 8);
        break;
    }
    case F_RGBA32F: memcpy(p + (size_t)x * 16, in, 16); break;
    }
}

static const void *binding_buffer(Bindings *b, int i) { return i < 0 || i >= BN_BUFFERS ? NULL : b->args.buffers[i]; }

/* A vertex: its clip position and outputs, 16 bytes each. */
typedef struct { float v[16][4]; } VOut;


/* An attribute in the type its argument has. */
static void put_attribute(const char *type, const uint32_t lanes[4], uint8_t *slot) {
    if (!strncmp(type, "half", 4)) {
        for (int i = 0; i < 4; i++) {
            float f;
            memcpy(&f, &lanes[i], 4);
            uint16_t h = float_to_half(f);
            memcpy(slot + i * 2, &h, 2);
        }
        return;
    }
    if (*type == 'u') type++;
    int size = !strncmp(type, "short", 5) ? 2 : !strncmp(type, "char", 4) || !strncmp(type, "bool", 4) ? 1 : 4;
    for (int i = 0; i < 4; i++) memcpy(slot + i * size, &lanes[i], size);
}

static void shade_vertex(DrawState *s, uint32_t vid, uint32_t instance, uint32_t base, VOut *out) {
    uint32_t iid = base + instance;
    BNMTLFunction *f = s->p->_vertex;
    uint8_t args[24 * 16] __attribute__((aligned(16)));
    memset(args, 0, sizeof args);
    for (int i = 0; i < f->_nargs; i++) {
        Arg *a = &f->_args[i];
        if (a->slot < 0 || a->slot >= 24) continue;
        uint8_t *slot = args + 16 * a->slot;
        switch (a->kind) {
        case A_VERTEX_ID: memcpy(slot, &vid, 4); break;
        case A_INSTANCE_ID: memcpy(slot, &iid, 4); break;
        case A_ATTRIBUTE: {
            uint32_t lanes[4];
            if (bitten_metal_attribute(&s->p->_pipe, a->index, (const void *const *)s->vb->args.buffers, vid, instance, base, lanes))
                put_attribute(a->input, lanes, slot);
            break;
        }
        case A_BUFFER: {
            const void *p = binding_buffer(s->vb, a->index);
            memcpy(slot, &p, sizeof p);
            break;
        }
        case A_TEXTURE: {
            BNMTLTexture *t = a->index < BN_TEXTURES ? s->vb->textures[a->index] : nil;
            const void *p = t ? &t->_t : NULL;
            memcpy(slot, &p, sizeof p);
            break;
        }
        case A_SAMPLER: {
            BNMTLSampler *sm = a->index < 16 ? s->vb->samplers[a->index] : nil;
            const void *p = sm ? sm->_state : NULL;
            memcpy(slot, &p, sizeof p);
            break;
        }
        default: break;
        }
    }
    memset(out, 0, sizeof *out);
    f->_entry(args, out);
}

static float blend_factor(MTLBlendFactor f, const float *src, const float *dst, int c, const float *k) {
    switch ((NSUInteger)f) {
    case 0: return 0;
    case 1: return 1;
    case 2: return src[c];
    case 3: return 1 - src[c];
    case 4: return src[3];
    case 5: return 1 - src[3];
    case 6: return dst[c];             /* destination colour */
    case 7: return 1 - dst[c];
    case 8: return dst[3];             /* destination alpha */
    case 9: return 1 - dst[3];
    case 10: { float m = 1 - dst[3]; return c == 3 ? 1 : (src[3] < m ? src[3] : m); } /* saturate */
    case 11: return k[c];              /* blend colour */
    case 12: return 1 - k[c];
    case 13: return k[3];
    case 14: return 1 - k[3];
    default: return 1;
    }
}

static void write_fragment(DrawState *s, int x, int y, const float *src) {
    __unsafe_unretained BNMTLPipeline *p = s->p; /* per pixel: no retain and release */
    if (!p->_blend && p->_mask == MTLColorWriteMaskAll) {
        store_pixel(s->target, x, y, src);
        return;
    }
    float out[4] = {src[0], src[1], src[2], src[3]};
    if (p->_blend) {
        float dst[4];
        load_pixel(s->target, x, y, dst);
        if (p->_opRGB == MTLBlendOperationAdd && p->_opA == MTLBlendOperationAdd &&
            p->_dstRGB == MTLBlendFactorOneMinusSourceAlpha && p->_dstA == MTLBlendFactorOneMinusSourceAlpha) {
            float inv = 1.0f - src[3];
            if (p->_srcRGB == MTLBlendFactorSourceAlpha && p->_srcA == MTLBlendFactorOne) {
                for (int c = 0; c < 3; c++) out[c] = src[c] * src[3] + dst[c] * inv;
                out[3] = src[3] + dst[3] * inv;
                goto mask;
            } else if (p->_srcRGB == MTLBlendFactorOne && p->_srcA == MTLBlendFactorOne) {
                for (int c = 0; c < 4; c++) out[c] = src[c] + dst[c] * inv;
                goto mask;
            }
        }
        for (int c = 0; c < 4; c++) {
            MTLBlendFactor sf = c < 3 ? p->_srcRGB : p->_srcA, df = c < 3 ? p->_dstRGB : p->_dstA;
            MTLBlendOperation op = c < 3 ? p->_opRGB : p->_opA;
            float a = src[c] * blend_factor(sf, src, dst, c, s->blend), b = dst[c] * blend_factor(df, src, dst, c, s->blend);
            switch ((NSUInteger)op) {
            case 1: out[c] = a - b; break;           /* subtract */
            case 2: out[c] = b - a; break;           /* reverse subtract */
            case 3: out[c] = src[c] < dst[c] ? src[c] : dst[c]; break;
            case 4: out[c] = src[c] > dst[c] ? src[c] : dst[c]; break;
            default: out[c] = a + b;
            }
        }
    }
mask:
    if (p->_mask != MTLColorWriteMaskAll) {
        float dst[4];
        load_pixel(s->target, x, y, dst);
        /* red 8, green 4, blue 2, alpha 1 */
        if (!(p->_mask & 8)) out[0] = dst[0];
        if (!(p->_mask & 4)) out[1] = dst[1];
        if (!(p->_mask & 2)) out[2] = dst[2];
        if (!(p->_mask & 1)) out[3] = dst[3];
    }
    store_pixel(s->target, x, y, out);
}

static float edge(float ax, float ay, float bx, float by, float px, float py) {
    return (bx - ax) * (py - ay) - (by - ay) * (px - ax);
}

static inline bool is_top_left(float ax, float ay, float bx, float by, float sign) {
    float dy = (by - ay) * sign;
    float dx = (bx - ax) * sign;
    return dy < 0.0f || (dy == 0.0f && dx > 0.0f);
}

static void raster_triangle(DrawState *s, const VOut *v0, const VOut *v1, const VOut *v2, const VOut *prov) {
    BNMTLPipeline *p = s->p;
    BNMTLFunction *vf = p->_vertex, *ff = p->_fragment;
    if (!ff) return;
    int pos = 0;
    for (int i = 0; i < vf->_nouts; i++)
        if (vf->_outs[i].position) pos = i;
    const VOut *v[3] = {v0, v1, v2};
    float sx[3], sy[3], sz[3], iw[3];
    for (int i = 0; i < 3; i++) {
        const float *c = v[i]->v[pos];
        float w = c[3];
        if (!(w > 1e-6f)) return; /* behind or on eye plane */
        float invw = 1.0f / w;
        float nx = c[0] * invw, ny = c[1] * invw;
        sx[i] = (float)(s->vp.originX + (nx + 1.0f) * 0.5 * s->vp.width);
        sy[i] = (float)(s->vp.originY + (1.0f - ny) * 0.5 * s->vp.height);
        sz[i] = c[2] * invw;
        iw[i] = invw;
    }
    float area = edge(sx[0], sy[0], sx[1], sy[1], sx[2], sy[2]);
    if (fabsf(area) < 1e-12f) return;
    int minx = (int)floorf(fminf(sx[0], fminf(sx[1], sx[2]))), maxx = (int)ceilf(fmaxf(sx[0], fmaxf(sx[1], sx[2])));
    int miny = (int)floorf(fminf(sy[0], fminf(sy[1], sy[2]))), maxy = (int)ceilf(fmaxf(sy[0], fmaxf(sy[1], sy[2])));
    int cx0 = 0, cy0 = 0, cx1 = s->target->width, cy1 = s->target->height;
    if (s->scissorSet) {
        cx0 = (int)s->scissor.x;
        cy0 = (int)s->scissor.y;
        cx1 = (int)MIN((NSUInteger)cx1, s->scissor.x + s->scissor.width);
        cy1 = (int)MIN((NSUInteger)cy1, s->scissor.y + s->scissor.height);
    }
    if (minx < cx0) minx = cx0;
    if (miny < cy0) miny = cy0;
    if (maxx > cx1) maxx = cx1;
    if (maxy > cy1) maxy = cy1;
    if (minx >= maxx || miny >= maxy) return;

    uint8_t args[24 * 16] __attribute__((aligned(16)));
    memset(args, 0, sizeof args);
    /* the bindings and constants once */
    for (int i = 0; i < ff->_nargs; i++) {
        Arg *a = &ff->_args[i];
        if (a->slot < 0 || a->slot >= 24) continue;
        uint8_t *slot = args + 16 * a->slot;
        const void *ptr = NULL;
        if (a->kind == A_BUFFER) ptr = binding_buffer(s->fb, a->index);
        else if (a->kind == A_TEXTURE) {
            BNMTLTexture *t = a->index < BN_TEXTURES ? s->fb->textures[a->index] : nil;
            ptr = t ? &t->_t : NULL;
        } else if (a->kind == A_SAMPLER) {
            BNMTLSampler *sm = a->index < 16 ? s->fb->samplers[a->index] : nil;
            ptr = sm ? sm->_state : NULL;
        } else {
            continue;
        }
        memcpy(slot, &ptr, sizeof ptr);
    }
    /* Set flat inputs once per triangle using the provoking vertex. */
    for (int i = 0; i < ff->_nargs; i++) {
        Arg *a = &ff->_args[i];
        if (a->slot < 0 || a->slot >= 24 || a->kind != A_INPUT) continue;
        int o = p->_map[i];
        if (o < 0 || o >= vf->_nouts) memset(args + 16 * a->slot, 0, 16);
        else if (vf->_outs[o].flat) memcpy(args + 16 * a->slot, prov->v[o], 16);
    }

    float inv = 1.0f / area;
    float sign = area > 0.0f ? 1.0f : -1.0f;
    bool tl0 = is_top_left(sx[1], sy[1], sx[2], sy[2], sign);
    bool tl1 = is_top_left(sx[2], sy[2], sx[0], sy[0], sign);
    bool tl2 = is_top_left(sx[0], sy[0], sx[1], sy[1], sign);
    float dw0_dx = -(sy[2] - sy[1]) * inv, dw0_dy = (sx[2] - sx[1]) * inv;
    float dw1_dx = -(sy[0] - sy[2]) * inv, dw1_dy = (sx[0] - sx[2]) * inv;
    float dw2_dx = -(sy[1] - sy[0]) * inv, dw2_dy = (sx[1] - sx[0]) * inv;
    float px0 = (float)minx + 0.5f, py0 = (float)miny + 0.5f;
    float row_w0 = edge(sx[1], sy[1], sx[2], sy[2], px0, py0) * inv;
    float row_w1 = edge(sx[2], sy[2], sx[0], sy[0], px0, py0) * inv;
    float row_w2 = edge(sx[0], sy[0], sx[1], sy[1], px0, py0) * inv;

    for (int y = miny; y < maxy; y++, row_w0 += dw0_dy, row_w1 += dw1_dy, row_w2 += dw2_dy) {
        float py = (float)y + 0.5f;
        float w0 = row_w0, w1 = row_w1, w2 = row_w2;
        for (int x = minx; x < maxx; x++, w0 += dw0_dx, w1 += dw1_dx, w2 += dw2_dx) {
            if ((tl0 ? w0 < 0.0f : w0 <= 0.0f) || (tl1 ? w1 < 0.0f : w1 <= 0.0f) || (tl2 ? w2 < 0.0f : w2 <= 0.0f))
                continue;
            float px = (float)x + 0.5f;
            /* perspective-correct weights */
            float q0 = w0 * iw[0], q1 = w1 * iw[1], q2 = w2 * iw[2], qs = q0 + q1 + q2;
            if (qs == 0) continue;
            float inv_qs = 1.0f / qs;
            q0 *= inv_qs; q1 *= inv_qs; q2 *= inv_qs;
            for (int i = 0; i < ff->_nargs; i++) {
                Arg *a = &ff->_args[i];
                if (a->slot < 0 || a->slot >= 24) continue;
                float *slot = (float *)(args + 16 * a->slot);
                if (a->kind == A_POSITION) {
                    slot[0] = px;
                    slot[1] = py;
                    slot[2] = w0 * sz[0] + w1 * sz[1] + w2 * sz[2];
                    slot[3] = qs;
                } else if (a->kind == A_INPUT) {
                    int o = p->_map[i];
                    if (o >= 0 && o < vf->_nouts && !vf->_outs[o].flat) {
                        for (int c = 0; c < 4; c++) slot[c] = q0 * v0->v[o][c] + q1 * v1->v[o][c] + q2 * v2->v[o][c];
                    }
                }
            }
            float outbuf[16 * 4] __attribute__((aligned(16)));
            ff->_entry(args, outbuf);
            write_fragment(s, x, y, outbuf);
        }
    }
}

/* ---- repeated first draws ----
 * A pass's first draw after a clear writes a pure function of what it is
 * given (when no textures are read); hash those inputs incrementally with a
 * 128-bit digest to avoid copying large vertex/uniform buffers per draw. */
typedef struct {
    uint64_t h1, h2;
    size_t key_bytes;
} MemoDigest;

typedef struct {
    MemoDigest digest;
    uint8_t *pixels;
    size_t pixels_len;
    unsigned long used;
    bool valid;
} Memo;
#define MEMOS 6
#define MEMO_MAX_KEY_BYTES (16u << 20)
static Memo memos[MEMOS];
static unsigned long memo_clock;
static pthread_mutex_t memo_lock = PTHREAD_MUTEX_INITIALIZER;

typedef struct { uint64_t h1, h2; size_t n; bool ok; } KeyHash;
static inline void key_add(KeyHash *k, const void *p, size_t n) {
    if (!k->ok) return;
    if (n > MEMO_MAX_KEY_BYTES - k->n) { k->ok = false; return; }
    const uint8_t *b = (const uint8_t *)p;
    uint64_t h1 = k->h1, h2 = k->h2;
    size_t i = 0;
    for (; i + 8 <= n; i += 8) {
        uint64_t w;
        memcpy(&w, b + i, 8);
        h1 ^= w;
        h1 *= 1099511628211ULL;
        h2 ^= w * 0x9e3779b97f4a7c15ULL;
        h2 = (h2 << 27) | (h2 >> 37);
        h2 *= 0xbf58476d1ce4e5b9ULL;
    }
    for (; i < n; i++) {
        h1 ^= b[i];
        h1 *= 1099511628211ULL;
        h2 ^= (uint64_t)b[i] * 0x94d049bb133111ebULL;
        h2 = (h2 << 13) | (h2 >> 51);
    }
    k->h1 = h1;
    k->h2 = h2;
    k->n += n;
}
static bool key_function(KeyHash *k, BNMTLFunction *f, Bindings *b, bool narrow) {
    if (!f) return true;
    if (narrow) {
        for (int i = 0; i < 31; i++)
            if (b->buffers[i] && b->args.buffers[i] != ((BNMTLBuffer *)b->buffers[i])->_bytes) { narrow = false; break; }
    }
    key_add(k, &narrow, sizeof narrow);
    key_add(k, &f->_entry, sizeof f->_entry);
    for (int i = 0; i < f->_nargs; i++) {
        Arg *a = &f->_args[i];
        if (a->kind == A_TEXTURE || a->kind == A_SAMPLER || a->kind == A_ATTRIBUTE || a->kind == A_OTHER) return false;
        key_add(k, &a->kind, sizeof a->kind);
        key_add(k, &a->slot, sizeof a->slot);
        if (a->kind != A_BUFFER) continue;
        const void *p = NULL;
        size_t n = 0;
        if (a->index >= 0 && a->index < 31) {
            p = binding_buffer(b, a->index);
            BNMTLBuffer *buf = b->buffers[a->index];
            size_t before = buf ? (size_t)((const uint8_t *)p - (const uint8_t *)buf->_bytes) : 0;
            if (buf && before > buf->_length) return false;
            n = buf ? buf->_length - before : b->lengths[a->index];
        }
        uint64_t len = p ? n : UINT64_MAX;
        key_add(k, &len, sizeof len);
        uint64_t words = narrow ? a->readWords : 0;
        if (p && words && (size_t)(64 - __builtin_clzll(words)) <= n / 4) {
            while (words) {
                unsigned bit = __builtin_ctzll(words);
                key_add(k, (const uint8_t *)p + bit * 4, 4);
                words &= words - 1;
            }
        } else if (p) key_add(k, p, n);
    }
    return k->ok;
}
static bool memo_digest(DrawState *s, MTLPrimitiveType type, NSUInteger start, NSUInteger count, NSUInteger instances,
                        NSUInteger base, const uint32_t *indices, MemoDigest *out) {
    if (!s->cleared || s->draws != 0) return false;
    BNMTLPipeline *p = s->p;
    KeyHash k = {1469598103934665603ULL, 0x243f6a8885a308d3ULL, 0, true};
    key_add(&k, &p->_blend, sizeof p->_blend);
    MTLBlendFactor bf[4] = {p->_srcRGB, p->_dstRGB, p->_srcA, p->_dstA};
    MTLBlendOperation bo[2] = {p->_opRGB, p->_opA};
    key_add(&k, bf, sizeof bf);
    key_add(&k, bo, sizeof bo);
    key_add(&k, &p->_mask, sizeof p->_mask);
    key_add(&k, p->_map, sizeof p->_map);
    NSUInteger draw[5] = {type, start, count, instances, base};
    key_add(&k, draw, sizeof draw);
    if (indices) key_add(&k, indices, count * sizeof *indices);
    key_add(&k, &s->vp, sizeof s->vp);
    key_add(&k, &s->scissorSet, sizeof s->scissorSet);
    if (s->scissorSet) key_add(&k, &s->scissor, sizeof s->scissor);
    key_add(&k, s->blend, sizeof s->blend);
    key_add(&k, s->clear, sizeof s->clear);
    int32_t t[4] = {s->target->width, s->target->height, s->target->bytes_per_row, s->target->format};
    key_add(&k, t, sizeof t);
    if (!key_function(&k, p->_vertex, s->vb, false) ||
        !key_function(&k, p->_fragment, s->fb, p->_vertex->_memoryFree) || !k.ok) return false;
    *out = (MemoDigest){k.h1, k.h2, k.n};
    return true;
}
static size_t target_bytes(const struct bn_mtl_texture *t) { return (size_t)t->height * (size_t)t->bytes_per_row; }
static bool memo_replay(DrawState *s, const MemoDigest *d) {
    bool hit = false;
    pthread_mutex_lock(&memo_lock);
    for (int i = 0; i < MEMOS; i++) {
        Memo *m = &memos[i];
        if (m->valid && m->digest.h1 == d->h1 && m->digest.h2 == d->h2 && m->digest.key_bytes == d->key_bytes &&
            m->pixels_len == target_bytes(s->target)) {
            memcpy(s->target->data, m->pixels, m->pixels_len);
            m->used = ++memo_clock;
            hit = true;
            break;
        }
    }
    pthread_mutex_unlock(&memo_lock);
    return hit;
}
static void memo_keep(DrawState *s, const MemoDigest *d) {
    size_t n = target_bytes(s->target);
    uint8_t *pixels = n <= (16u << 20) ? malloc(n) : NULL;
    if (!pixels) return;
    memcpy(pixels, s->target->data, n);
    pthread_mutex_lock(&memo_lock);
    Memo *m = &memos[0];
    for (int i = 1; i < MEMOS; i++)
        if (!memos[i].valid || (m->valid && memos[i].used < m->used)) m = &memos[i];
    free(m->pixels);
    *m = (Memo){*d, pixels, n, ++memo_clock, true};
    pthread_mutex_unlock(&memo_lock);
}

static void draw_shaded(DrawState *s, MTLPrimitiveType type, NSUInteger start, NSUInteger count, NSUInteger instances,
                        NSUInteger base, const uint32_t *indices);
void air_draw(DrawState *s, MTLPrimitiveType type, NSUInteger start, NSUInteger count, NSUInteger instances,
                 NSUInteger base, const uint32_t *indices) {
    if (!s->p || !s->p->_vertex || !s->target || s->target->format < 0 || !s->target->data || !count) return;
    MemoDigest d;
    bool memoable = memo_digest(s, type, start, count, instances, base, indices, &d);
    s->draws++;
    if (memoable && memo_replay(s, &d)) {
        TRACE("draw %s/%s: the same as before, copied\n", s->p->_vertex->_name.UTF8String ?: "?",
              s->p->_fragment ? s->p->_fragment->_name.UTF8String ?: "?" : "-");
        return;
    }
    draw_shaded(s, type, start, count, instances, base, indices);
    if (memoable) memo_keep(s, &d);
}

static void draw_shaded(DrawState *s, MTLPrimitiveType type, NSUInteger start, NSUInteger count, NSUInteger instances,
                        NSUInteger base, const uint32_t *indices) {
    TRACE("draw %s/%s type %lu, %lu vertices x %lu instances\n", s->p->_vertex->_name.UTF8String ?: "?",
          s->p->_fragment ? s->p->_fragment->_name.UTF8String ?: "?" : "-", (unsigned long)type, (unsigned long)count,
          (unsigned long)instances);
    VOut *verts = malloc(sizeof(VOut) * count);
    if (!verts) return;
    for (NSUInteger inst = 0; inst < instances; inst++) {
        for (NSUInteger i = 0; i < count; i++)
            shade_vertex(s, indices ? indices[i] : (uint32_t)(start + i), (uint32_t)inst, (uint32_t)base, &verts[i]);
        if (type == MTLPrimitiveTypeTriangle) {
            for (NSUInteger i = 0; i + 2 < count; i += 3)
                raster_triangle(s, &verts[i], &verts[i + 1], &verts[i + 2], &verts[i]);
        } else if (type == MTLPrimitiveTypeTriangleStrip) {
            for (NSUInteger i = 0; i + 2 < count; i++) {
                if (i & 1) raster_triangle(s, &verts[i + 1], &verts[i], &verts[i + 2], &verts[i]);
                else raster_triangle(s, &verts[i], &verts[i + 1], &verts[i + 2], &verts[i]);
            }
        }
    }
    free(verts);
}
