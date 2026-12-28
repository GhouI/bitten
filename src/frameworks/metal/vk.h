/* What the parts of the Vulkan renderer share. vulkan.h is its outside. */
#ifndef BITTEN_METAL_VK_H
#define BITTEN_METAL_VK_H
#include <pthread.h>
#define VK_NO_PROTOTYPES
#include <vulkan/vulkan_core.h>

#include "vulkan.h"

/* The driver's functions: vk.Name for vkName. */
#define VK_GLOBAL(X) X(CreateInstance) X(EnumerateInstanceLayerProperties) X(EnumerateInstanceVersion)
#define VK_INSTANCE(X) \
    X(EnumeratePhysicalDevices) X(GetPhysicalDeviceProperties2) X(GetPhysicalDeviceFeatures2) X(GetPhysicalDeviceMemoryProperties) \
    X(GetPhysicalDeviceQueueFamilyProperties) X(GetPhysicalDeviceFormatProperties) X(EnumerateDeviceExtensionProperties) X(CreateDevice) \
    X(GetDeviceProcAddr) X(GetPhysicalDeviceImageFormatProperties)
#define VK_DEVICE(X) \
    X(GetDeviceQueue) X(DeviceWaitIdle) X(AllocateMemory) X(FreeMemory) X(MapMemory) X(CreateBuffer) X(DestroyBuffer) X(BindBufferMemory) \
    X(GetBufferMemoryRequirements) X(GetBufferDeviceAddress) X(CreateImage) X(DestroyImage) X(GetImageMemoryRequirements) X(BindImageMemory) \
    X(CreateImageView) X(DestroyImageView) X(CreateBufferView) X(DestroyBufferView) X(CreateSampler) X(CreateDescriptorSetLayout) \
    X(CreateDescriptorPool) X(AllocateDescriptorSets) X(UpdateDescriptorSets) X(CreatePipelineLayout) X(CreatePipelineCache) \
    X(CreateShaderModule) X(DestroyShaderModule) X(CreateGraphicsPipelines) X(CreateComputePipelines) \
    X(DestroyPipeline) X(CreateCommandPool) X(ResetCommandPool) X(AllocateCommandBuffers) X(BeginCommandBuffer) X(EndCommandBuffer) \
    X(CreateSemaphore) X(DestroySemaphore) X(GetSemaphoreCounterValue) X(SignalSemaphore) X(WaitSemaphores) X(QueueSubmit2) \
    X(CreateQueryPool) X(ResetQueryPool) X(CmdPipelineBarrier2) X(CmdBeginRendering) X(CmdEndRendering) X(CmdBindPipeline) \
    X(CmdBindDescriptorSets) X(CmdPushConstants) X(CmdBindVertexBuffers) X(CmdBindIndexBuffer) X(CmdDraw) X(CmdDrawIndexed) \
    X(CmdDrawIndirect) X(CmdDrawIndexedIndirect) X(CmdDispatch) X(CmdDispatchIndirect) X(CmdCopyBuffer) X(CmdFillBuffer) X(CmdCopyImage) \
    X(CmdCopyBufferToImage) X(CmdCopyImageToBuffer) X(CmdBlitImage) X(CmdClearColorImage) X(CmdClearDepthStencilImage) \
    X(CmdSetViewportWithCount) X(CmdSetScissorWithCount) X(CmdSetDepthBias) X(CmdSetDepthBiasEnable) X(CmdSetBlendConstants) \
    X(CmdSetStencilCompareMask) X(CmdSetStencilWriteMask) X(CmdSetStencilReference) X(CmdSetCullMode) X(CmdSetFrontFace) \
    X(CmdSetPrimitiveTopology) X(CmdSetDepthTestEnable) X(CmdSetDepthWriteEnable) X(CmdSetDepthCompareOp) X(CmdSetStencilTestEnable) \
    X(CmdSetStencilOp) X(CmdSetPrimitiveRestartEnable) X(CmdBeginQuery) X(CmdEndQuery) X(CmdCopyQueryPoolResults)

enum { VK_TEXTURES = 1 << 16, VK_SAMPLERS = 2048 };

struct vk_chunk;
struct vk_range { struct vk_chunk *chunk; uint64_t offset, size; };
struct vk_retired { uint64_t serial; void (*free)(void *); void *what; struct vk_retired *next; };

struct vk {
    struct bn_vk_info info;
#define X(name) PFN_vk##name name;
    VK_GLOBAL(X) VK_INSTANCE(X) VK_DEVICE(X)
#undef X
    PFN_vkGetMemoryHostPointerPropertiesEXT GetMemoryHostPointerPropertiesEXT;   /* or null */
    VkInstance instance;
    VkPhysicalDevice physical;
    VkDevice device;
    VkQueue queue;
    uint32_t family;
    VkPhysicalDeviceLimits limits;
    VkPhysicalDeviceMemoryProperties memory;
    bool divisor, zero_divisor, null_descriptor, clamp, lines, wide_points, a8, min_lod, multi_viewport, dual_source, alpha_to_one, anisotropy, precise, mirror_clamp, barycentric;
    uint32_t host_alignment;

    pthread_mutex_t lock;         /* for all below; one thread may take it again */
    pthread_cond_t submitted_one;
    /* what is under way */
    VkSemaphore timeline;         /* reaches a command buffer's value when it is done */
    uint64_t submitted, serial;
    bool lost;
    struct bn_vk_commands *first, *last;     /* those not done, oldest first */
    struct bn_vk_commands *held;             /* committed, in order, and not all sent: they wait for events */
    struct vk_retired *retired, **retired_end;
    struct vk_recorder *spare, *setup;       /* `setup` runs before the next command buffer that is sent */
    uint64_t setup_serial, setup_bytes;
    uint32_t shared;                         /* images that stand for memory of the program */
    /* tables */
    VkDescriptorSet set;
    VkDescriptorSetLayout set_layout;
    VkPipelineLayout layout;
    VkPipelineCache cache;
    uint32_t textures, next_texture;
    uint8_t *used;                /* the places taken */
    uint64_t samplers[VK_SAMPLERS / 2];
    uint32_t sampler_count;
    struct bn_vk_buffer *nowhere; /* what an empty binding reads */
};
extern struct vk vk;
#define VK_CHECK(call) bn_vk_check(call, #call)
bool bn_vk_check(VkResult r, const char *what);
bool bn_vk_extension(const char *name);

/* Free something once everything recorded or submitted so far is done. With the lock held. */
void bn_vk_retire(void (*free)(void *), void *what);
void bn_vk_buffer_retire(struct bn_vk_buffer *b);
void bn_vk_collect(void);                                /* take in what has finished; with the lock held */
bool bn_vk_reached(uint64_t value);                      /* waits until the timeline has */
uint64_t bn_vk_now(void);

/* ---- memory (vk_memory.c), with the lock held ---- */

enum vk_kind { VK_VISIBLE, VK_PRIVATE, VK_IMAGES, VK_KINDS };
struct vk_chunk {
    VkDeviceMemory memory;
    VkBuffer buffer;              /* over all of it, but for images */
    uint8_t *bytes;
    uint64_t address, size;
    uint32_t type;
    enum vk_kind kind;
    bool alone;                   /* it holds one thing */
    struct vk_hole { uint64_t at, size; struct vk_hole *next; } *holes;
    struct vk_chunk *next;
};
bool bn_vk_allocate(enum vk_kind kind, uint32_t types, uint64_t size, uint64_t align, struct vk_range *r);
void bn_vk_release(const struct vk_range *r);
/* The buffer an address is in, and where. Takes the lock. */
struct vk_chunk *bn_vk_find(uint64_t address);

/* ---- recording (vk_commands.c) ---- */

struct vk_recorder {              /* a command buffer with memory of its own, used again when it is done */
    VkCommandPool pool;
    VkCommandBuffer buffer;
    bool busy;                    /* an encoder is writing to it */
    struct vk_scratch { struct bn_vk_buffer *b; uint64_t used; struct vk_scratch *next; } *scratch, *full;
    struct vk_queries { VkQueryPool pool; uint32_t used; struct vk_queries *next; } *queries, *old_queries;
    struct vk_recorder *next;
};
void *bn_vk_scratch(struct vk_recorder *r, size_t size, uint64_t *address);
void bn_vk_everything(VkCommandBuffer b);                /* a barrier between all before and all after */

struct vk_batch {                 /* recorders between events */
    struct vk_recorder *first, *last;
    struct vk_wait { struct bn_vk_event *event; uint64_t value; struct vk_wait *next; } *waits, *signals;
    struct vk_batch *next;
};
struct bn_vk_commands {
    uint64_t serial, value;       /* when it was made; what the timeline reaches when it is done */
    const void *queue;
    struct vk_batch *batches, *batch, *unsent;           /* all, the last, and the first not sent */
    struct bn_vk_commands *before, *after, *next_held;
    bool committed, sent, done, failed, orphan;
};
void bn_vk_commands_done(struct bn_vk_commands *c);
struct vk_recorder *bn_vk_setup(void);                   /* with the lock held, like the next */
void bn_vk_setup_grew(uint64_t bytes);

/* ---- textures (vk_textures.c) ---- */

struct vk_format { VkFormat format; uint8_t bytes, block, swizzle; VkImageAspectFlags aspects; };
const struct vk_format *bn_vk_format(uint32_t pixel_format);
struct vk_image {
    VkImage image;
    struct vk_range memory;
    uint32_t users;
    const struct vk_format *format;
    VkFormat made;                /* the format it has */
    VkImageAspectFlags aspects;
    uint32_t width, height, depth, levels, layers, samples, type;
    VkImageUsageFlags usage;
    /* the program's memory that it stands for, or none */
    const struct bn_vk_buffer *buffer;
    uint64_t offset;
    uint32_t row;
};
struct bn_vk_texture {
    struct vk_image *image;       /* null for a texture of a buffer */
    const struct vk_format *format;
    uint32_t pixel_format, type, level, levels, slice, slices;
    uint32_t width, height, depth;
    uint8_t swizzle[4];
    VkImageView sampled, faces, stored[BN_LEVELS];
    VkBufferView texels;
    struct vk_target { VkImageView view; uint32_t level, slice, layers; struct vk_target *next; } *targets;
    uint32_t place, places;       /* in the tables */
};
/* A view to draw to, with the texture's own levels and slices. */
VkImageView bn_vk_target(struct bn_vk_texture *t, uint32_t level, uint32_t slice, uint32_t layers);
VkImageAspectFlags bn_vk_copied_aspect(const struct bn_vk_texture *t, uint32_t options);
/* Bring a texture over the program's memory up to date before work uses it, and the memory after. */
void bn_vk_from_memory(VkCommandBuffer b, const struct vk_image *i);
void bn_vk_to_memory(VkCommandBuffer b, const struct vk_image *i);

/* ---- pipelines (vk_pipelines.c) ---- */


struct vk_key {
    VkFormat color[BN_COLORS], depth, stencil;
    uint8_t samples, topology, lines, clamp;             /* topology: points, lines, triangles */
};
struct bn_vk_pipeline {
    struct vk_stage *stages[2];                          /* the vertex or compute function's, and the fragment's */
    VkShaderModule corners;                              /* what gives the fragment function its place in the triangle, or null */
    struct bn_pipeline pipe;
    uint32_t buffers[BN_BUFFERS + 1], buffer_count;      /* the argument index of each vertex buffer; BN_BUFFERS is one of zeros */
    VkVertexInputBindingDescription bindings[BN_BUFFERS + 1];
    VkVertexInputBindingDivisorDescriptionEXT divisors[BN_BUFFERS + 1];
    VkVertexInputAttributeDescription attributes[BN_ATTRIBUTES];
    uint32_t attribute_count, divisor_count;
    pthread_mutex_t lock;
    struct vk_variant { struct vk_key key; uint32_t size[3], threadgroup[BN_BUFFERS]; VkPipeline pipeline; struct vk_variant *next; } *variants;
};
uint32_t *bn_vk_corners(const struct bn_shader *vertex, bool primitive, uint32_t location, uint32_t *count);   /* vk_corners.c */
bool bn_vk_takes_corners(uint32_t *words, uint32_t *n, uint32_t location, bool *primitive);
VkPipeline bn_vk_render_variant(struct bn_vk_pipeline *p, const struct vk_key *key);
VkPipeline bn_vk_compute_variant(struct bn_vk_pipeline *p, const uint32_t size[3], const uint32_t threadgroup[BN_BUFFERS]);
#endif
