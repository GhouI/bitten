/* What a shader compiled from Metal source and the renderer that runs it
 * (src/frameworks/metal) agree on. Included by both, so C and C++. */
#ifndef BITTEN_SHADER_ABI_H
#define BITTEN_SHADER_ABI_H
#include <stdint.h>

/* Part of the shader cache's key: raise it when anything here changes. */
#define BN_SHADER_ABI 2

#define BN_BUFFERS 31
#define BN_TEXTURES 128
#define BN_SAMPLERS 16
#define BN_ATTRIBUTES 31
#define BN_COLORS 8
#define BN_CLIPS 8
#define BN_VARYING_WORDS 128

typedef float bn_f4 __attribute__((vector_size(16)));
typedef int32_t bn_i4 __attribute__((vector_size(16)));

/* ---- textures ---- */

enum { BN_LEVELS = 16 };
enum bn_texture_type { /* MTLTextureType */
    BN_TEX_1D, BN_TEX_1D_ARRAY, BN_TEX_2D, BN_TEX_2D_ARRAY, BN_TEX_2D_MS, BN_TEX_CUBE, BN_TEX_CUBE_ARRAY,
    BN_TEX_3D, BN_TEX_2D_MS_ARRAY, BN_TEX_BUFFER,
};
struct bn_tex;
/* A texel to four floats, or to four integers for an integer format, and
 * back. Channels the format lacks read as 0, 0, 0, 1. */
typedef bn_f4 (*bn_texel_load)(const uint8_t *texel);
typedef void (*bn_texel_store)(uint8_t *texel, bn_f4 value);
struct bn_tex {
    uint8_t *data;                    /* the view's first slice */
    bn_texel_load load;
    bn_texel_store store;
    uint32_t width, height, depth;    /* of the view's level 0 */
    uint32_t layers, levels, samples; /* a cube has six layers */
    uint32_t type, texel_bytes;
    uint64_t layer_bytes;             /* between slices */
    uint64_t level_offset[BN_LEVELS];
    uint32_t row_bytes[BN_LEVELS];
    uint64_t image_bytes[BN_LEVELS];  /* between the planes of a 3D level */
    uint8_t swizzle[4];               /* MTLTextureSwizzle */
    uint8_t swizzled, integer;
};

/* ---- samplers: one word, so that a constexpr sampler is a constant ---- */

#define BN_SAMP_MAG_LINEAR (1ull << 0)
#define BN_SAMP_MIN_LINEAR (1ull << 1)
#define BN_SAMP_MIP_SHIFT 2           /* 0 none, 1 nearest, 2 linear */
#define BN_SAMP_S_SHIFT 4             /* MTLSamplerAddressMode, three bits each */
#define BN_SAMP_T_SHIFT 7
#define BN_SAMP_R_SHIFT 10
#define BN_SAMP_PIXEL (1ull << 13)    /* coordinates are texels */
#define BN_SAMP_COMPARE_SHIFT 14      /* MTLCompareFunction, three bits */
#define BN_SAMP_BORDER_SHIFT 17       /* MTLSamplerBorderColor, two bits */
#define BN_SAMP_ANISO_SHIFT 19        /* maximum less one, four bits */
#define BN_SAMP_LOD_MIN_SHIFT 23      /* sixteenths, eight bits */
#define BN_SAMP_LOD_MAX_SHIFT 31
#define BN_SAMP_DEFAULT (255ull << BN_SAMP_LOD_MAX_SHIFT)

/* ---- calling a shader ---- */

struct bn_args {
    const void *buffers[BN_BUFFERS];
    const struct bn_tex *textures[BN_TEXTURES];
    uint64_t samplers[BN_SAMPLERS];
    void *threadgroup[BN_BUFFERS];
    const void *shader;               /* the renderer's own record of the shader */
};
struct bn_vertex_in {
    uint32_t vertex_id, instance_id, base_vertex, base_instance;
    const uint32_t (*attributes)[4];  /* floats, or integers for integer formats */
};
struct bn_vertex_out {
    float position[4], point_size, clip[BN_CLIPS];
    uint32_t layer, viewport;
    uint32_t *varyings;               /* the words the description lays out */
};
struct bn_fragment_in {
    float position[4], point_coord[2], barycentric[3];
    uint32_t front_facing, primitive_id, sample_id, sample_mask, layer, viewport;
    const uint32_t *varyings;
    uint32_t color[BN_COLORS][4];     /* what the targets hold, for the ones in reads_color */
};
struct bn_fragment_out {
    uint32_t color[BN_COLORS][4];     /* floats or integers, as the target is */
    uint32_t second[4];               /* index(1), for dual-source blending */
    float depth;
    uint32_t stencil, sample_mask;
};
struct bn_kernel_in {
    uint32_t in_grid[3], in_group[3], group[3], groups[3], group_size[3], grid_size[3], index_in_group;
};
typedef void (*bn_shader_call)(const struct bn_args *args, const void *in, void *out);

/* ---- describing a shader ---- */

enum bn_stage { BN_VERTEX = 1, BN_FRAGMENT = 2, BN_KERNEL = 3 }; /* MTLFunctionType */
enum bn_arg_kind { BN_ARG_BUFFER = 0, BN_ARG_THREADGROUP = 1, BN_ARG_TEXTURE = 2, BN_ARG_SAMPLER = 3 }; /* MTLArgumentType */
enum bn_interpolation { BN_FLAT, BN_PERSPECTIVE, BN_LINEAR };

struct bn_member {                    /* of an argument buffer's struct */
    uint32_t id, offset, count;
    int32_t kind;                     /* bn_arg_kind, or -1 for plain data */
    uint32_t size;
};
struct bn_arg {
    const char *name;
    int32_t kind, index, count, active, access; /* access: 0 read, 1 read_write, 2 write */
    uint32_t size, align;
    int32_t texture_type, data_type;  /* MTLDataType */
    const struct bn_member *members;
    int32_t member_count;
};
struct bn_varying {
    const char *name;
    uint32_t word, components;
    int32_t interpolation, integer;
};
struct bn_attribute {
    const char *name;
    int32_t index, active, data_type;
};
struct bn_shader_desc {
    int32_t stage;
    struct bn_arg args[192];
    int32_t arg_count;
    struct bn_varying varyings[64];
    int32_t varying_count, varying_words;
    struct bn_attribute attributes[BN_ATTRIBUTES];
    int32_t attribute_count;
    uint32_t color_mask;              /* the colour outputs written */
    uint32_t reads_color;             /* and those the shader reads as [[color(n)]] inputs */
    uint8_t writes_depth, writes_stencil, writes_sample_mask, writes_layer, writes_viewport, writes_point_size;
    uint8_t clip_count, early_tests, returns_position;
    uint32_t group_size[3], max_group_threads;
};

struct bn_shader_entry {              /* bn_shaders[], ends with a null name */
    const char *name;
    int32_t stage;
    void (*describe)(struct bn_shader_desc *d);
    bn_shader_call call;
};
struct bn_constant {                  /* bn_constants[], ends with a null name */
    const char *name;
    int32_t index, data_type;
    uint32_t size;
    void *value;
    uint8_t *defined;
};
/* The library also exports void bn_constants_set(void), called once the
 * function constants have their values. */

/* ---- what the renderer provides to shaders ---- */

#ifdef __cplusplus
extern "C" {
#endif
bn_f4 bn_ddx(bn_f4 v);
bn_f4 bn_ddy(bn_f4 v);
void bn_discard(void);
uint32_t bn_helper(void);
void bn_group_barrier(void);

/* Coordinates are x, y, z and the array layer (after the unused axes). An
 * offset is in texels. */
bn_f4 bn_image_sample(const struct bn_tex *t, uint64_t sampler, bn_f4 at, bn_i4 offset, float bias, float min_lod);
bn_f4 bn_image_sample_level(const struct bn_tex *t, uint64_t sampler, bn_f4 at, bn_i4 offset, float level);
bn_f4 bn_image_sample_grad(const struct bn_tex *t, uint64_t sampler, bn_f4 at, bn_i4 offset, bn_f4 dx, bn_f4 dy, float min_lod);
float bn_image_compare(const struct bn_tex *t, uint64_t sampler, bn_f4 at, bn_i4 offset, float reference, float bias, float min_lod);
float bn_image_compare_level(const struct bn_tex *t, uint64_t sampler, bn_f4 at, bn_i4 offset, float reference, float level);
bn_f4 bn_image_gather(const struct bn_tex *t, uint64_t sampler, bn_f4 at, bn_i4 offset, uint32_t component);
bn_f4 bn_image_gather_compare(const struct bn_tex *t, uint64_t sampler, bn_f4 at, bn_i4 offset, float reference);
float bn_image_lod(const struct bn_tex *t, uint64_t sampler, bn_f4 at, uint32_t clamped);
/* `at` is x, y, z and the layer; a multisampled texture has its sample in place of the level. */
bn_f4 bn_image_read(const struct bn_tex *t, bn_i4 at, uint32_t level);
void bn_image_write(const struct bn_tex *t, bn_i4 at, uint32_t level, bn_f4 value);
void *bn_image_address(const struct bn_tex *t, bn_i4 at, uint32_t level); /* null when outside */
uint32_t bn_image_size(const struct bn_tex *t, uint32_t what, uint32_t level); /* 0 width, 1 height, 2 depth, 3 layers, 4 levels, 5 samples */
#ifdef __cplusplus
}
#endif
#endif
