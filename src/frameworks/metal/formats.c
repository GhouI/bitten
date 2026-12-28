/* Pixel formats: a texel to four floats (or four integers) and back. */
#include <math.h>
#include <pthread.h>
#include <string.h>

#include "dx.h"
#include "render.h"

typedef uint8_t u8;
typedef uint16_t u16;
typedef uint32_t u32;
typedef int8_t s8;
typedef int16_t s16;
typedef int32_t s32;

static inline bn_f4 bits(s32 a, s32 b, s32 c, s32 d) { return (bn_f4)(bn_i4){a, b, c, d}; }

/* A NaN becomes 0, as it does on a GPU. */
static inline float unit(float v) { return v > 0 ? v < 1 ? v : 1 : 0; }
static inline float signed_unit(float v) { return v > -1 ? v < 1 ? v : 1 : v <= -1 ? -1 : 0; }

static inline float unorm(u32 v, u32 max) { return (float)v / (float)max; }
static inline u32 to_unorm(float v, u32 max) { return (u32)(unit(v) * (float)max + 0.5f); }
static inline float snorm(s32 v, s32 max) { float f = (float)v / (float)max; return f < -1 ? -1 : f; }
static inline s32 to_snorm(float v, s32 max) { return (s32)lrintf(signed_unit(v) * (float)max); }

/* Half floats, by way of a float's own arithmetic. */
static inline float from_half(u16 h) {
    union { u32 u; float f; } v = {(u32)(h & 0x7fff) << 13}, magic = {.u = 239u << 23};
    v.f *= magic.f;
    if ((h & 0x7c00) == 0x7c00) v.u |= 255u << 23;
    v.u |= (u32)(h & 0x8000) << 16;
    return v.f;
}
static inline u16 to_half(float f) {
    union { float f; u32 u; } v = {f}, r;
    u32 sign = v.u & 0x80000000u;
    v.u ^= sign;
    u16 h;
    if (v.u >= 0x47800000u) {
        h = v.u > 0x7f800000u ? 0x7e00 : v.u == 0x7f800000u ? 0x7c00 : 0x7c00;
    } else if (v.u < 0x38800000u) {
        r.f = v.f + 0.5f;
        h = (u16)(r.u - 0x3f000000u);
    } else {
        u32 e = v.u - 0x38000000u;
        h = (u16)((e + 0xfff + ((e >> 13) & 1)) >> 13);
    }
    return (u16)(h | sign >> 16);
}

/* sRGB: exact to the byte, by the values that round to each. */
static float from_srgb[256], srgb_above[257];
static u8 srgb_guess[4097];
static pthread_once_t srgb_once = PTHREAD_ONCE_INIT;
static float srgb_to_linear(float c) { return c <= 0.04045f ? c / 12.92f : powf((c + 0.055f) / 1.055f, 2.4f); }
static void init_srgb(void) {
    for (int i = 0; i < 256; i++) from_srgb[i] = srgb_to_linear((float)i / 255.0f);
    srgb_above[0] = 0;
    for (int i = 1; i < 256; i++) srgb_above[i] = srgb_to_linear(((float)i - 0.5f) / 255.0f);
    srgb_above[256] = INFINITY;
    for (int i = 0, k = 0; i <= 4096; i++) {
        while (k < 255 && srgb_above[k + 1] <= (float)i / 4096.0f) k++;
        srgb_guess[i] = (u8)k;
    }
}
static inline u8 to_srgb(float v) {
    v = unit(v);
    u32 k = srgb_guess[(u32)(v * 4096.0f)];
    while (v >= srgb_above[k + 1]) k++;
    return (u8)k;
}

/* Formats whose channels are each one number, in order. */
#define GET(T, i) ({ T t_; memcpy(&t_, p + sizeof(T) * (i), sizeof t_); t_; })
#define PUT(T, i, x) ({ T t_ = (T)(x); memcpy(p + sizeof(T) * (i), &t_, sizeof t_); })
#define CHANNELS(name, T, from, to) \
    static bn_f4 load_##name##1(const u8 *p) { return (bn_f4){from(GET(T, 0)), 0, 0, 1}; } \
    static bn_f4 load_##name##2(const u8 *p) { return (bn_f4){from(GET(T, 0)), from(GET(T, 1)), 0, 1}; } \
    static bn_f4 load_##name##4(const u8 *p) { return (bn_f4){from(GET(T, 0)), from(GET(T, 1)), from(GET(T, 2)), from(GET(T, 3))}; } \
    static void store_##name##1(u8 *p, bn_f4 v) { PUT(T, 0, to(v[0])); } \
    static void store_##name##2(u8 *p, bn_f4 v) { PUT(T, 0, to(v[0])); PUT(T, 1, to(v[1])); } \
    static void store_##name##4(u8 *p, bn_f4 v) { for (int i = 0; i < 4; i++) PUT(T, i, to(v[i])); }
#define F_U8(x) unorm(x, 255)
#define T_U8(x) to_unorm(x, 255)
#define F_S8(x) snorm(x, 127)
#define T_S8(x) to_snorm(x, 127)
#define F_U16(x) unorm(x, 65535)
#define T_U16(x) to_unorm(x, 65535)
#define F_S16(x) snorm(x, 32767)
#define T_S16(x) to_snorm(x, 32767)
#define SAME(x) (x)
CHANNELS(u8n, u8, F_U8, T_U8) CHANNELS(s8n, s8, F_S8, T_S8) CHANNELS(u16n, u16, F_U16, T_U16) CHANNELS(s16n, s16, F_S16, T_S16)
CHANNELS(f16, u16, from_half, to_half) CHANNELS(f32, float, SAME, SAME)

/* An integer too large for its channel is held to the channel's range. */
#define INTEGERS(name, T, low, high) \
    static inline T clip_##name(s32 v) { return (T)((low) < 0 ? v < (s32)(low) ? (s32)(low) : v > (s32)(high) ? (s32)(high) : v \
                                                              : (u32)v > (u32)(high) ? (s32)(high) : v); } \
    static bn_f4 load_##name##1(const u8 *p) { return bits((s32)GET(T, 0), 0, 0, 1); } \
    static bn_f4 load_##name##2(const u8 *p) { return bits((s32)GET(T, 0), (s32)GET(T, 1), 0, 1); } \
    static bn_f4 load_##name##4(const u8 *p) { return bits((s32)GET(T, 0), (s32)GET(T, 1), (s32)GET(T, 2), (s32)GET(T, 3)); } \
    static void store_##name##1(u8 *p, bn_f4 v) { PUT(T, 0, clip_##name(((bn_i4)v)[0])); } \
    static void store_##name##2(u8 *p, bn_f4 v) { for (int i = 0; i < 2; i++) PUT(T, i, clip_##name(((bn_i4)v)[i])); } \
    static void store_##name##4(u8 *p, bn_f4 v) { for (int i = 0; i < 4; i++) PUT(T, i, clip_##name(((bn_i4)v)[i])); }
INTEGERS(u8, u8, 0, 255) INTEGERS(s8, s8, -128, 127) INTEGERS(u16, u16, 0, 65535) INTEGERS(s16, s16, -32768, 32767)
INTEGERS(u32, u32, 0, 0xffffffffu) INTEGERS(s32, s32, INT32_MIN, INT32_MAX)

/* sRGB, and channels in another order. */
static bn_f4 load_srgb1(const u8 *p) { return (bn_f4){from_srgb[p[0]], 0, 0, 1}; }
static bn_f4 load_srgb2(const u8 *p) { return (bn_f4){from_srgb[p[0]], from_srgb[p[1]], 0, 1}; }
static bn_f4 load_srgb4(const u8 *p) { return (bn_f4){from_srgb[p[0]], from_srgb[p[1]], from_srgb[p[2]], F_U8(p[3])}; }
static void store_srgb1(u8 *p, bn_f4 v) { p[0] = to_srgb(v[0]); }
static void store_srgb2(u8 *p, bn_f4 v) { p[0] = to_srgb(v[0]); p[1] = to_srgb(v[1]); }
static void store_srgb4(u8 *p, bn_f4 v) { for (int i = 0; i < 3; i++) p[i] = to_srgb(v[i]); p[3] = (u8)T_U8(v[3]); }
static bn_f4 load_bgra(const u8 *p) { return (bn_f4){F_U8(p[2]), F_U8(p[1]), F_U8(p[0]), F_U8(p[3])}; }
static void store_bgra(u8 *p, bn_f4 v) { p[0] = (u8)T_U8(v[2]); p[1] = (u8)T_U8(v[1]); p[2] = (u8)T_U8(v[0]); p[3] = (u8)T_U8(v[3]); }
static bn_f4 load_bgra_srgb(const u8 *p) { return (bn_f4){from_srgb[p[2]], from_srgb[p[1]], from_srgb[p[0]], F_U8(p[3])}; }
static void store_bgra_srgb(u8 *p, bn_f4 v) { p[0] = to_srgb(v[2]); p[1] = to_srgb(v[1]); p[2] = to_srgb(v[0]); p[3] = (u8)T_U8(v[3]); }
static bn_f4 load_a8(const u8 *p) { return (bn_f4){0, 0, 0, F_U8(p[0])}; }
static void store_a8(u8 *p, bn_f4 v) { p[0] = (u8)T_U8(v[3]); }

/* Channels packed into one word. */
#define FIELD(w, at, n) (((w) >> (at)) & ((1u << (n)) - 1))
static bn_f4 load_rgb10a2(const u8 *p) { u32 w = GET(u32, 0); return (bn_f4){unorm(FIELD(w, 0, 10), 1023), unorm(FIELD(w, 10, 10), 1023), unorm(FIELD(w, 20, 10), 1023), unorm(w >> 30, 3)}; }
static void store_rgb10a2(u8 *p, bn_f4 v) { PUT(u32, 0, to_unorm(v[0], 1023) | to_unorm(v[1], 1023) << 10 | to_unorm(v[2], 1023) << 20 | to_unorm(v[3], 3) << 30); }
static bn_f4 load_bgr10a2(const u8 *p) { bn_f4 v = load_rgb10a2(p); return (bn_f4){v[2], v[1], v[0], v[3]}; }
static void store_bgr10a2(u8 *p, bn_f4 v) { store_rgb10a2(p, (bn_f4){v[2], v[1], v[0], v[3]}); }
static bn_f4 load_rgb10a2ui(const u8 *p) { u32 w = GET(u32, 0); return bits((s32)FIELD(w, 0, 10), (s32)FIELD(w, 10, 10), (s32)FIELD(w, 20, 10), (s32)(w >> 30)); }
static void store_rgb10a2ui(u8 *p, bn_f4 v) {
    bn_i4 i = (bn_i4)v;
    u32 c[4];
    for (int k = 0; k < 4; k++) c[k] = (u32)i[k] > (k < 3 ? 1023u : 3u) ? (k < 3 ? 1023u : 3u) : (u32)i[k];
    PUT(u32, 0, c[0] | c[1] << 10 | c[2] << 20 | c[3] << 30);
}
/* Unsigned small floats: a half's exponent, with fewer mantissa bits and no sign. */
static inline float from_small(u32 v, int mantissa) { return from_half((u16)(v << (10 - mantissa))); }
static inline u32 to_small(float f, int mantissa) { return f > 0 ? (u32)to_half(f) >> (10 - mantissa) : f == f ? 0 : 31u << mantissa | 1; }
static bn_f4 load_rg11b10(const u8 *p) { u32 w = GET(u32, 0); return (bn_f4){from_small(FIELD(w, 0, 11), 6), from_small(FIELD(w, 11, 11), 6), from_small(w >> 22, 5), 1}; }
static void store_rg11b10(u8 *p, bn_f4 v) { PUT(u32, 0, to_small(v[0], 6) | to_small(v[1], 6) << 11 | to_small(v[2], 5) << 22); }
static bn_f4 load_rgb9e5(const u8 *p) {
    u32 w = GET(u32, 0);
    float s = ldexpf(1.0f, (int)(w >> 27) - 24);
    return (bn_f4){(float)FIELD(w, 0, 9) * s, (float)FIELD(w, 9, 9) * s, (float)FIELD(w, 18, 9) * s, 1};
}
static void store_rgb9e5(u8 *p, bn_f4 v) {
    float c[3], most = 0;
    for (int i = 0; i < 3; i++) {
        c[i] = v[i] > 0 ? v[i] < 65408.0f ? v[i] : 65408.0f : 0;
        if (c[i] > most) most = c[i];
    }
    int e;
    frexpf(most, &e);
    if (e < -15) e = -15;
    if (lrintf(ldexpf(most, 9 - e)) > 511) e++;
    u32 w = (u32)(e + 15) << 27;
    for (int i = 0; i < 3; i++) w |= (u32)lrintf(ldexpf(c[i], 9 - e)) << (9 * i);
    PUT(u32, 0, w);
}
#define SIXTEEN(name, ra, rn, ga, gn, ba, bn_, aa, an) \
    static bn_f4 load_##name(const u8 *p) { \
        u32 w = GET(u16, 0); \
        return (bn_f4){unorm(FIELD(w, ra, rn), (1u << rn) - 1), unorm(FIELD(w, ga, gn), (1u << gn) - 1), unorm(FIELD(w, ba, bn_), (1u << bn_) - 1), \
                       an ? unorm(FIELD(w, aa, an), (1u << (an ? an : 1)) - 1) : 1}; \
    } \
    static void store_##name(u8 *p, bn_f4 v) { \
        PUT(u16, 0, to_unorm(v[0], (1u << rn) - 1) << ra | to_unorm(v[1], (1u << gn) - 1) << ga | to_unorm(v[2], (1u << bn_) - 1) << ba | \
                        (an ? to_unorm(v[3], (1u << (an ? an : 1)) - 1) << aa : 0)); \
    }
SIXTEEN(b5g6r5, 11, 5, 5, 6, 0, 5, 0, 0) SIXTEEN(a1bgr5, 11, 5, 6, 5, 1, 5, 0, 1) SIXTEEN(abgr4, 12, 4, 8, 4, 4, 4, 0, 4) SIXTEEN(bgr5a1, 10, 5, 5, 5, 0, 5, 15, 1)

/* The stencil of Depth32Float_Stencil8 is the byte after the depth. */
static bn_f4 load_x32s8(const u8 *p) { return bits(p[4], 0, 0, 1); }
static void store_x32s8(u8 *p, bn_f4 v) { p[4] = clip_u8(((bn_i4)v)[0]); }

/* The processor's own conversion of four halves, where it has one. */
__attribute__((target("f16c"))) static bn_f4 load_f16x4(const u8 *p) {
    typedef short v8hi __attribute__((vector_size(16)));
    long long w;
    memcpy(&w, p, 8);
    return (bn_f4)__builtin_ia32_vcvtph2ps((v8hi)(__extension__(long long __attribute__((vector_size(16)))){w, 0}));
}
__attribute__((target("f16c"))) static void store_f16x4(u8 *p, bn_f4 v) {
    typedef long long v2di __attribute__((vector_size(16)));
    long long w = ((v2di)__builtin_ia32_vcvtps2ph(v, 0))[0];
    memcpy(p, &w, 8);
}

#define N BN_NORMALIZED
#define I BN_INTEGER
#define F(code, size, flag, name) [code] = {size, flag, load_##name, store_##name}
static struct bn_format formats[263] = {
    F(1, 1, N, a8), F(10, 1, N, u8n1), F(11, 1, N | BN_SRGB, srgb1), F(12, 1, N, s8n1), F(13, 1, I, u81), F(14, 1, I, s81),
    F(20, 2, N, u16n1), F(22, 2, N, s16n1), F(23, 2, I, u161), F(24, 2, I, s161), F(25, 2, 0, f161),
    F(30, 2, N, u8n2), F(31, 2, N | BN_SRGB, srgb2), F(32, 2, N, s8n2), F(33, 2, I, u82), F(34, 2, I, s82),
    F(40, 2, N, b5g6r5), F(41, 2, N, a1bgr5), F(42, 2, N, abgr4), F(43, 2, N, bgr5a1),
    F(53, 4, I, u321), F(54, 4, I, s321), F(55, 4, 0, f321),
    F(60, 4, N, u16n2), F(62, 4, N, s16n2), F(63, 4, I, u162), F(64, 4, I, s162), F(65, 4, 0, f162),
    F(70, 4, N, u8n4), F(71, 4, N | BN_SRGB, srgb4), F(72, 4, N, s8n4), F(73, 4, I, u84), F(74, 4, I, s84),
    F(80, 4, N, bgra), F(81, 4, N | BN_SRGB, bgra_srgb),
    F(90, 4, N, rgb10a2), F(91, 4, I, rgb10a2ui), F(92, 4, 0, rg11b10), F(93, 4, 0, rgb9e5), F(94, 4, N, bgr10a2),
    F(103, 8, I, u322), F(104, 8, I, s322), F(105, 8, 0, f322),
    F(110, 8, N, u16n4), F(112, 8, N, s16n4), F(113, 8, I, u164), F(114, 8, I, s164), F(115, 8, 0, f164),
    F(123, 16, I, u324), F(124, 16, I, s324), F(125, 16, 0, f324),
    F(250, 2, N | BN_DEPTH, u16n1), F(252, 4, BN_DEPTH, f321), F(253, 1, I | BN_STENCIL, u81),
    F(260, 8, BN_DEPTH | BN_STENCIL, f321), F(261, 8, I | BN_STENCIL, x32s8),
};

static void init_formats(void) {
    init_srgb();
    __builtin_cpu_init();
    if (__builtin_cpu_supports("f16c")) {
        formats[115].load = load_f16x4;
        formats[115].store = store_f16x4;
    }
}
const struct bn_format *bitten_metal_format(uint32_t f) {
    pthread_once(&srgb_once, init_formats);
    return f < sizeof formats / sizeof formats[0] && formats[f].bytes ? &formats[f] : NULL;
}
DX_EXPORT("_bitten_metal_format", bitten_metal_format);
