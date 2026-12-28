/* What a shader compiled from Metal source and the renderer that runs it
 * (src/frameworks/metal) agree on. Included by both, so C and C++. */
#ifndef BITTEN_SHADER_ABI_H
#define BITTEN_SHADER_ABI_H
#include <stdint.h>

/* Part of the shader cache's key: raise it when anything here changes. */
#define BN_SHADER_ABI 3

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
struct bn_global {                    /* bn_globals[], ends with a null name: what the constants set */
    const char *name;
    const void *value;
    uint32_t size;
};
/* The library also exports void bn_constants_set(void), called once the
 * function constants have their values. */

/* ---- shaders for a GPU: what translate.py and vulkan.c agree on ---- */

/* The stage inputs and outputs of a shader (bn_in_f and the others below). */
enum bn_io {
    BN_IO_ATTRIBUTE, BN_IO_VARYING, BN_IO_FLAT, BN_IO_LINEAR, BN_IO_CENTROID, BN_IO_SAMPLE, BN_IO_CENTROID_LINEAR, BN_IO_SAMPLE_LINEAR,
    BN_IO_POSITION, BN_IO_POINT_SIZE, BN_IO_CLIP, BN_IO_LAYER, BN_IO_VIEWPORT,
    BN_IO_VERTEX_ID, BN_IO_INSTANCE_ID, BN_IO_BASE_VERTEX, BN_IO_BASE_INSTANCE,
    BN_IO_FRONT_FACING, BN_IO_PRIMITIVE_ID, BN_IO_SAMPLE_ID, BN_IO_SAMPLE_MASK, BN_IO_POINT_COORD, BN_IO_BARYCENTRIC, BN_IO_TARGET,
    BN_IO_COLOR, BN_IO_SECOND, BN_IO_DEPTH, BN_IO_STENCIL,
    BN_IO_IN_GRID, BN_IO_IN_GROUP, BN_IO_GROUP, BN_IO_GROUPS, BN_IO_GROUP_SIZE, BN_IO_GRID_SIZE, BN_IO_INDEX_IN_GROUP,
};
/* The push constants, in words: the addresses of the vertex or compute
 * function's struct bn_args and of the fragment function's, and what a
 * dispatch is, in threads but for BASE and GROUPS. GROUPS and GRID_SIZE
 * are 0 when the size is in a buffer. A draw whose fragment
 * function reads its colour targets gives copies of them, as textures. */
enum bn_push {
    BN_PUSH_ARGS, BN_PUSH_ARGS_HIGH, BN_PUSH_FRAGMENT, BN_PUSH_FRAGMENT_HIGH, BN_PUSH_BASE, BN_PUSH_BASE_Y, BN_PUSH_BASE_Z,
    BN_PUSH_GROUP_SIZE, BN_PUSH_GROUP_SIZE_Y, BN_PUSH_GROUP_SIZE_Z, BN_PUSH_GROUPS, BN_PUSH_GROUPS_Y, BN_PUSH_GROUPS_Z,
    BN_PUSH_GRID_SIZE, BN_PUSH_GRID_SIZE_Y, BN_PUSH_GRID_SIZE_Z,
    BN_PUSH_TARGETS, BN_PUSH_TARGETS_LAST = BN_PUSH_TARGETS + 7, BN_PUSH_WORDS,
};
/* The specialization constants with fixed numbers. */
enum bn_spec { BN_SPEC_SIZE_X, BN_SPEC_SIZE_Y, BN_SPEC_SIZE_Z, BN_SPEC_THREADGROUP };
/* The tables of set 0. A texture is its place in the tables of images. The
 * places after a cube's are its faces as an array, among the sampled, and a
 * texture's further levels, among the stored. A sampler's place is followed
 * by the same sampler for comparing. */
enum bn_table { BN_TABLE_SAMPLED, BN_TABLE_STORED, BN_TABLE_SAMPLERS, BN_TABLE_TEXELS, BN_TABLE_STORED_TEXELS, BN_TABLES };

/* ---- what the renderer provides to shaders ---- */

#ifdef BN_GPU
/* translate.py makes instructions of these. What depends on where a call is
 * among the threads is convergent. A texture's shape is BN_SHAPE. */
#define BN_VALUE __attribute__((const, nothrow))
#define BN_HERE __attribute__((convergent, const, nothrow))
#define BN_EFFECT __attribute__((convergent, nothrow))
#define BN_IMAGE uint32_t shape, const struct bn_tex *t
#define BN_READS __attribute__((pure, nothrow))
extern "C" {
BN_VALUE const bn_args *bn_args_here(void) __asm__("bn_args");
BN_VALUE void *bn_threadgroup(uint32_t index);
BN_VALUE float bn_in_f(uint32_t what, uint32_t index, uint32_t part);
BN_VALUE uint32_t bn_in_u(uint32_t what, uint32_t index, uint32_t part);
BN_EFFECT void bn_out_f(uint32_t what, uint32_t index, uint32_t part, float value);
BN_EFFECT void bn_out_u(uint32_t what, uint32_t index, uint32_t part, uint32_t value);
BN_EFFECT void bn_out_i(uint32_t what, uint32_t index, uint32_t part, uint32_t value);
BN_EFFECT void bn_early_tests(void);
BN_HERE bn_f4 bn_ddx(bn_f4 v);
BN_HERE bn_f4 bn_ddy(bn_f4 v);
BN_EFFECT void bn_discard(void);
BN_EFFECT uint32_t bn_helper(void);
BN_EFFECT void bn_group_barrier(void);
BN_HERE bn_f4 bn_image_sample(BN_IMAGE, uint64_t sampler, bn_f4 at, bn_i4 offset, float bias, float min_lod);
BN_VALUE bn_f4 bn_image_sample_level(BN_IMAGE, uint64_t sampler, bn_f4 at, bn_i4 offset, float level);
BN_VALUE bn_f4 bn_image_sample_grad(BN_IMAGE, uint64_t sampler, bn_f4 at, bn_i4 offset, bn_f4 dx, bn_f4 dy, float min_lod);
BN_HERE float bn_image_compare(BN_IMAGE, uint64_t sampler, bn_f4 at, bn_i4 offset, float reference, float bias, float min_lod);
BN_VALUE float bn_image_compare_level(BN_IMAGE, uint64_t sampler, bn_f4 at, bn_i4 offset, float reference, float level);
BN_VALUE bn_f4 bn_image_gather(BN_IMAGE, uint64_t sampler, bn_f4 at, bn_i4 offset, uint32_t component);
BN_VALUE bn_f4 bn_image_gather_compare(BN_IMAGE, uint64_t sampler, bn_f4 at, bn_i4 offset, float reference);
BN_HERE float bn_image_lod(BN_IMAGE, uint64_t sampler, bn_f4 at, uint32_t clamped);
BN_READS bn_f4 bn_image_read(BN_IMAGE, bn_i4 at, uint32_t level);
BN_EFFECT void bn_image_write(BN_IMAGE, bn_i4 at, uint32_t level, bn_f4 value);
/* 0 exchange, 1 add, 2 sub, 3 and, 4 or, 5 xor, 6 min, 7 max */
BN_EFFECT uint32_t bn_image_atomic(BN_IMAGE, bn_i4 at, uint32_t operation, uint32_t value);
BN_VALUE uint32_t bn_image_size(BN_IMAGE, uint32_t what, uint32_t level);
}
#else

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
#endif
