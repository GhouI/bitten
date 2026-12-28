/* The renderer on the host's Vulkan driver: what frameworks/Metal calls.
 *
 * vk_device.c finds the driver, hands work to its queue and frees things
 * when the work that may use them is done; vk_memory.c has buffers,
 * vk_textures.c textures and samplers, vk_pipelines.c shaders, and
 * vk_commands.c what goes into a command buffer.
 *
 * A shader finds its resources by number: a buffer is its address, and a
 * texture or sampler its place in one table that every shader has. So
 * binding is writing numbers into a struct bn_args (tools/metal/shader_abi.h). */
#ifndef BITTEN_METAL_VULKAN_H
#define BITTEN_METAL_VULKAN_H
#include "render.h"

/* ---- the device ---- */

struct bn_vk_info {
    char name[256];
    uint64_t id, working_set, max_buffer;
    uint32_t max_group[3], max_group_threads, max_threadgroup_bytes;
    uint32_t samples;             /* the sample counts it has, one bit each */
    bool unified, low_power;      /* it shares the processor's memory; it is part of the processor */
    bool bc, depth24, barycentric, float_filter, float_samples, stencil_export;
};
/* Null when there is no driver that can run Metal's shaders, or BITTEN_METAL says not to use it. */
const struct bn_vk_info *bitten_vulkan(void);

/* ---- resources ---- */

struct bn_vk_buffer {
    uint64_t address, size;
    void *bytes;                  /* null for memory the processor does not see */
};
/* `bytes` is null, or whole pages of the program's that become the buffer. */
struct bn_vk_buffer *bitten_vulkan_buffer(uint64_t size, bool visible, void *bytes);
/* `then` is called once the memory is not used, when there is one. */
void bitten_vulkan_buffer_free(struct bn_vk_buffer *b, void (*then)(void *), void *context);

struct bn_vk_texture_desc {
    uint32_t type, format;        /* MTLTextureType, MTLPixelFormat */
    uint32_t width, height, depth, layers, levels, samples;   /* layers: of a cube, its faces */
    uint32_t usage;               /* MTLTextureUsage */
    uint8_t swizzle[4];
    const struct bn_vk_buffer *buffer;   /* memory it shares, or null */
    uint64_t offset;
    uint32_t row;
};
struct bn_vk_texture;
struct bn_vk_texture *bitten_vulkan_texture(const struct bn_vk_texture_desc *d);
struct bn_vk_texture *bitten_vulkan_texture_view(struct bn_vk_texture *t, uint32_t format, uint32_t type, uint32_t level, uint32_t levels,
                                                 uint32_t slice, uint32_t slices, const uint8_t swizzle[4]);
void bitten_vulkan_texture_free(struct bn_vk_texture *t);
uint64_t bitten_vulkan_texture_handle(const struct bn_vk_texture *t);
uint64_t bitten_vulkan_texture_size(const struct bn_vk_texture *t);
/* Between a texture and the program's memory, now: after the work committed so far. */
void bitten_vulkan_texture_bytes(struct bn_vk_texture *t, uint32_t level, uint32_t slice, const uint32_t at[3], const uint32_t size[3],
                                 void *bytes, uint64_t row, uint64_t image, bool out);
/* A sampler's number from its word in shader_abi.h. */
uint64_t bitten_vulkan_sampler(uint64_t word);

/* ---- pipelines ---- */

struct bn_vk_pipeline;
struct bn_vk_formats { uint32_t color[BN_COLORS], depth, stencil, samples; };   /* MTLPixelFormat */
struct bn_vk_pipeline *bitten_vulkan_render_pipeline(const struct bn_pipeline *p, const struct bn_vk_formats *f, char *why, size_t whylen);
struct bn_vk_pipeline *bitten_vulkan_compute_pipeline(const struct bn_shader *s, char *why, size_t whylen);
void bitten_vulkan_pipeline_free(struct bn_vk_pipeline *p);

/* ---- command buffers ---- */

struct bn_vk_commands;
struct bn_vk_event;
struct bn_vk_commands *bitten_vulkan_commands(void);
/* `queue` tells queues apart: a command buffer waits for those committed to its own before it. */
void bitten_vulkan_commit(struct bn_vk_commands *c, const void *queue);
bool bitten_vulkan_wait(struct bn_vk_commands *c);    /* until it is done; false when it failed */
void bitten_vulkan_commands_free(struct bn_vk_commands *c);
struct bn_vk_event *bitten_vulkan_event(void);
void bitten_vulkan_event_free(struct bn_vk_event *e);
uint64_t bitten_vulkan_event_value(struct bn_vk_event *e);
void bitten_vulkan_event_set(struct bn_vk_event *e, uint64_t value);
/* Waits until more work is done than when it returned `seen`, 0 at first. */
uint64_t bitten_vulkan_progress(uint64_t seen);
void bitten_vulkan_encode_event(struct bn_vk_commands *c, struct bn_vk_event *e, uint64_t value, bool signals);

/* Work is recorded by an encoder; those of one command buffer may be used
 * at once, each from its own thread, and run in the order they were made. */
struct bn_vk_encoder;
struct bn_vk_attachment {
    struct bn_vk_texture *texture, *resolve;
    uint32_t level, slice, plane, resolve_level, resolve_slice, resolve_plane;
    uint32_t load, store;         /* MTLLoadAction, MTLStoreAction */
    uint32_t clear[4];            /* floats or integers, as the format is */
};
struct bn_vk_pass {
    struct bn_vk_attachment color[BN_COLORS], depth, stencil;
    uint32_t width, height, layers;
    uint64_t visible, visible_size;  /* the address of the buffer for counts of samples, or 0 */
};
/* `pass` is null for work that is not drawing. Of an encoder that is `apart` the dispatches may overlap but for barriers. */
struct bn_vk_encoder *bitten_vulkan_encoder(struct bn_vk_commands *c, const struct bn_vk_pass *pass, bool apart);
void bitten_vulkan_encoder_end(struct bn_vk_encoder *e);
void bitten_vulkan_barrier(struct bn_vk_encoder *e);
/* A texture shaders are given: one over the program's memory is brought up to date, and what is written goes back there. */
void bitten_vulkan_use(struct bn_vk_encoder *e, struct bn_vk_texture *t, bool writes);

/* Memory for a draw's own data until the command buffer is done. */
void *bitten_vulkan_scratch(struct bn_vk_encoder *e, size_t size, uint64_t *address);

struct bn_vk_draw {               /* beside struct bn_draw, whose pointers to memory are not used */
    struct bn_vk_pipeline *pipeline;
    uint64_t indices;             /* the address of the first, or 0 */
    uint64_t indirect;            /* the address of the counts, or 0 */
};
void bitten_vulkan_draw(struct bn_vk_encoder *e, const struct bn_draw *d, const struct bn_vk_draw *v);
/* Count the samples that pass from here on into the pass's buffer. `mode` is MTLVisibilityResultMode. */
void bitten_vulkan_visibility(struct bn_vk_encoder *e, uint32_t mode, uint64_t offset);
/* `indirect` is the address of a count of groups, or 0. */
void bitten_vulkan_dispatch(struct bn_vk_encoder *e, struct bn_vk_pipeline *p, const struct bn_dispatch *d, uint64_t indirect);

void bitten_vulkan_copy(struct bn_vk_encoder *e, uint64_t from, uint64_t to, uint64_t size);
void bitten_vulkan_fill(struct bn_vk_encoder *e, uint64_t to, uint64_t size, uint8_t value);
void bitten_vulkan_copy_texture(struct bn_vk_encoder *e, struct bn_vk_texture *from, uint32_t from_level, uint32_t from_slice, const uint32_t from_at[3],
                                const uint32_t size[3], struct bn_vk_texture *to, uint32_t level, uint32_t slice, const uint32_t at[3]);
void bitten_vulkan_copy_bytes(struct bn_vk_encoder *e, struct bn_vk_texture *t, uint32_t level, uint32_t slice, const uint32_t at[3],
                              const uint32_t size[3], uint64_t address, uint64_t row, uint64_t image, uint32_t options, bool out);
void bitten_vulkan_mipmaps(struct bn_vk_encoder *e, struct bn_vk_texture *t);
#endif
