/* The renderer behind frameworks/Metal: textures, draws and dispatches on
 * the processor. The Objective-C side fills these structures in and calls
 * the functions; both sides are x86-64 System V, so they share them as is.
 * tools/metal/shader_abi.h has what the shaders themselves see. */
#ifndef BITTEN_METAL_RENDER_H
#define BITTEN_METAL_RENDER_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#include "../../../tools/metal/shader_abi.h"

/* ---- formats ---- */

enum { BN_DEPTH = 1, BN_STENCIL = 2, BN_INTEGER = 4, BN_SRGB = 8, BN_NORMALIZED = 16 };
struct bn_format {
    uint32_t bytes;           /* of a texel */
    uint32_t flags;
    bn_texel_load load;
    bn_texel_store store;
};
const struct bn_format *bitten_metal_format(uint32_t pixel_format); /* null: not one this device has */

/* ---- textures' memory (images.c) ---- */

struct bn_target {            /* one level and first slice of a texture */
    uint8_t *data;
    const struct bn_format *format;
    uint32_t row_bytes;
    uint64_t layer_bytes;
    uint32_t stencil_offset;  /* within a texel */
};
uint64_t bitten_metal_tex_layout(struct bn_tex *t, uint32_t format, uint32_t row);
bool bitten_metal_tex_view(struct bn_tex *t, uint32_t format, uint32_t type, uint32_t level, uint32_t levels, uint32_t slice, uint32_t slices,
                           const uint8_t swizzle[4]);
struct bn_target bitten_metal_tex_target(const struct bn_tex *t, uint32_t format, uint32_t level, uint32_t slice, uint32_t plane);
void bitten_metal_tex_bytes(const struct bn_tex *t, uint32_t level, uint32_t slice, const uint32_t at[3], const uint32_t size[3], void *bytes,
                            uint64_t row, uint64_t image, uint32_t options, int out);
void bitten_metal_tex_copy(const struct bn_tex *from, uint32_t from_level, uint32_t from_slice, const uint32_t from_at[3], const uint32_t size[3],
                           const struct bn_tex *to, uint32_t level, uint32_t slice, const uint32_t at[3]);
void bitten_metal_tex_mipmaps(const struct bn_tex *t);

/* ---- libraries ---- */

enum { BN_USES_DERIVATIVES = 1, BN_USES_SAMPLES = 2, BN_USES_DISCARD = 4, BN_USES_BARRIER = 8 };
struct bn_metal_lib;
/* `gpu`: for Vulkan. */
struct bn_metal_lib *bitten_metal_compile(const char *source, size_t len, const char *const *defines, bool gpu, char *why, size_t whylen);
/* The library again with constants of its own, to be set before use. */
struct bn_metal_lib *bitten_metal_specialize(struct bn_metal_lib *l, char *why, size_t whylen);
void bitten_metal_constants_ready(struct bn_metal_lib *l);
const struct bn_shader_entry *bitten_metal_shaders(struct bn_metal_lib *l);
const struct bn_constant *bitten_metal_constants(struct bn_metal_lib *l);

/* ---- pipelines ---- */

struct bn_shader {
    bn_shader_call call;
    uint32_t uses;
    struct bn_shader_desc desc;
    /* for a GPU: SPIR-V, what translate.py says of it, and the values of the library's constants */
    uint32_t *words, word_count;
    char *notes;
    const struct bn_global *globals;
};
/* What the shader at `entry` of a library is, once its constants are set. Null when its code is not there. */
struct bn_shader *bitten_metal_shader(struct bn_metal_lib *l, const struct bn_shader_entry *entry);
void bitten_metal_shader_free(struct bn_shader *s);
struct bn_blend {             /* MTLBlendFactor, MTLBlendOperation, MTLColorWriteMask */
    uint8_t enabled, source_rgb, dest_rgb, source_alpha, dest_alpha, op_rgb, op_alpha, mask;
};
struct bn_pipeline {
    const struct bn_shader *vertex, *fragment;
    struct { uint8_t used, format, buffer; uint32_t offset; } attributes[BN_ATTRIBUTES];
    struct { uint8_t step; uint32_t stride, rate; } layouts[BN_BUFFERS];
    struct bn_blend blend[BN_COLORS];
    uint8_t rasterizes, alpha_to_coverage, alpha_to_one;
    /* Each word of the fragment's varyings: the vertex's word, or -1. */
    int16_t from[BN_VARYING_WORDS];
    uint8_t how[BN_VARYING_WORDS];   /* bn_interpolation */
};
/* Match the fragment's inputs to the vertex's outputs. False, with the name, when one is missing. */
bool bitten_metal_link(struct bn_pipeline *p, const char **missing);
bool bitten_metal_attribute(const struct bn_pipeline *p, int i, const void *const *buffers, uint32_t vertex, uint32_t instance, uint32_t base_instance,
                            uint32_t out[4]);

/* ---- draws ---- */

struct bn_stencil {           /* MTLCompareFunction, MTLStencilOperation */
    uint8_t compare, fail, depth_fail, pass;
    uint32_t read_mask, write_mask, reference;
};
struct bn_viewport { double x, y, width, height, near, far; };
struct bn_scissor { uint64_t x, y, width, height; };
struct bn_draw {
    const struct bn_pipeline *pipeline;
    const struct bn_args *vertex, *fragment;
    /* what to draw */
    uint32_t primitive;       /* MTLPrimitiveType */
    uint32_t start, count, instances, base_instance;
    int32_t base_vertex;
    const void *indices;      /* null: vertices in order */
    uint32_t index_bytes;
    /* where */
    struct bn_target color[BN_COLORS], depth, stencil;
    uint32_t width, height, layers;
    struct bn_viewport viewports[16];
    struct bn_scissor scissors[16];
    uint32_t viewport_count, scissor_count;
    /* how */
    uint8_t cull, winding, lines, depth_clamp;  /* MTLCullMode, MTLWinding, MTLTriangleFillMode, MTLDepthClipMode */
    uint8_t depth_compare, depth_write, stencil_test;
    float depth_bias, slope_bias, bias_clamp, blend_color[4];
    struct bn_stencil front, back;
    uint64_t *visible;        /* counts the samples that pass, or null */
};
void bitten_metal_draw(const struct bn_draw *d);
void bitten_metal_fill(const struct bn_target *t, uint32_t width, uint32_t height, uint32_t layers, const uint32_t value[4], int stencil);

/* ---- dispatches ---- */

struct bn_dispatch {
    const struct bn_shader *shader;
    const struct bn_args *args;
    uint32_t grid[3], group[3];             /* in threads */
    uint32_t threadgroup_bytes[BN_BUFFERS];
};
void bitten_metal_dispatch(const struct bn_dispatch *d);

/* ---- inside the renderer ---- */

/* fn(context, i) for each i below n, on every processor. */
void bn_parallel(uint32_t n, void (*fn)(void *context, uint32_t i), void *context);

/* fn(context, lane) for each lane, as coroutines of the calling thread that
 * take turns at bn_lanes_wait: all lanes reach a wait before any passes it. */
void bn_lanes_run(uint32_t lanes, void (*fn)(void *context, uint32_t lane), void *context);

/* The fragment being shaded, for what shaders ask of it. */
struct bn_fragment_state { uint32_t discarded, helper; };
extern __thread struct bn_fragment_state *bn_fragment;

/* A place to read from, and to write to, where nothing is bound. */
extern uint8_t bn_nowhere[1 << 16];
#endif
