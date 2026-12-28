/* Textures and samplers, and their places in the tables shaders look in.
 * An image stays in one layout, GENERAL, from the first to the last. */
#include "vk.h"
#include <stdlib.h>
#include <string.h>

#include "dx.h"

enum { USE_UNKNOWN = 0, USE_READ = 1, USE_WRITE = 2, USE_TARGET = 4, USE_VIEWS = 16 };    /* MTLTextureUsage */
enum { AS_ALPHA = 1 };                                                                       /* red holds the alpha */
#define C VK_IMAGE_ASPECT_COLOR_BIT
#define D VK_IMAGE_ASPECT_DEPTH_BIT
#define S VK_IMAGE_ASPECT_STENCIL_BIT
#define F(code, name, bytes) [code] = {VK_FORMAT_##name, bytes, 1, 0, C}
#define B(code, name, bytes) [code] = {VK_FORMAT_##name, bytes, 4, 0, C}
static struct vk_format formats[263] = {
    [1] = {VK_FORMAT_R8_UNORM, 1, 1, AS_ALPHA, C},
    F(10, R8_UNORM, 1), F(11, R8_SRGB, 1), F(12, R8_SNORM, 1), F(13, R8_UINT, 1), F(14, R8_SINT, 1),
    F(20, R16_UNORM, 2), F(22, R16_SNORM, 2), F(23, R16_UINT, 2), F(24, R16_SINT, 2), F(25, R16_SFLOAT, 2),
    F(30, R8G8_UNORM, 2), F(31, R8G8_SRGB, 2), F(32, R8G8_SNORM, 2), F(33, R8G8_UINT, 2), F(34, R8G8_SINT, 2),
    F(40, R5G6B5_UNORM_PACK16, 2), F(41, R5G5B5A1_UNORM_PACK16, 2), F(42, R4G4B4A4_UNORM_PACK16, 2), F(43, A1R5G5B5_UNORM_PACK16, 2),
    F(53, R32_UINT, 4), F(54, R32_SINT, 4), F(55, R32_SFLOAT, 4),
    F(60, R16G16_UNORM, 4), F(62, R16G16_SNORM, 4), F(63, R16G16_UINT, 4), F(64, R16G16_SINT, 4), F(65, R16G16_SFLOAT, 4),
    F(70, R8G8B8A8_UNORM, 4), F(71, R8G8B8A8_SRGB, 4), F(72, R8G8B8A8_SNORM, 4), F(73, R8G8B8A8_UINT, 4), F(74, R8G8B8A8_SINT, 4),
    F(80, B8G8R8A8_UNORM, 4), F(81, B8G8R8A8_SRGB, 4),
    F(90, A2B10G10R10_UNORM_PACK32, 4), F(91, A2B10G10R10_UINT_PACK32, 4), F(92, B10G11R11_UFLOAT_PACK32, 4), F(93, E5B9G9R9_UFLOAT_PACK32, 4),
    F(94, A2R10G10B10_UNORM_PACK32, 4),
    F(103, R32G32_UINT, 8), F(104, R32G32_SINT, 8), F(105, R32G32_SFLOAT, 8),
    F(110, R16G16B16A16_UNORM, 8), F(112, R16G16B16A16_SNORM, 8), F(113, R16G16B16A16_UINT, 8), F(114, R16G16B16A16_SINT, 8), F(115, R16G16B16A16_SFLOAT, 8),
    F(123, R32G32B32A32_UINT, 16), F(124, R32G32B32A32_SINT, 16), F(125, R32G32B32A32_SFLOAT, 16),
    B(130, BC1_RGBA_UNORM_BLOCK, 8), B(131, BC1_RGBA_SRGB_BLOCK, 8), B(132, BC2_UNORM_BLOCK, 16), B(133, BC2_SRGB_BLOCK, 16), B(134, BC3_UNORM_BLOCK, 16),
    B(135, BC3_SRGB_BLOCK, 16), B(140, BC4_UNORM_BLOCK, 8), B(141, BC4_SNORM_BLOCK, 8), B(142, BC5_UNORM_BLOCK, 16), B(143, BC5_SNORM_BLOCK, 16),
    B(150, BC6H_SFLOAT_BLOCK, 16), B(151, BC6H_UFLOAT_BLOCK, 16), B(152, BC7_UNORM_BLOCK, 16), B(153, BC7_SRGB_BLOCK, 16),
    [250] = {VK_FORMAT_D16_UNORM, 2, 1, 0, D}, [252] = {VK_FORMAT_D32_SFLOAT, 4, 1, 0, D}, [253] = {VK_FORMAT_S8_UINT, 1, 1, 0, S},
    [255] = {VK_FORMAT_D24_UNORM_S8_UINT, 4, 1, 0, D | S}, [260] = {VK_FORMAT_D32_SFLOAT_S8_UINT, 4, 1, 0, D | S},
    [261] = {VK_FORMAT_D32_SFLOAT_S8_UINT, 1, 1, 0, S}, [262] = {VK_FORMAT_D24_UNORM_S8_UINT, 1, 1, 0, S},
};
#undef F
#undef B

static VkFormatFeatureFlags features(VkFormat f, bool buffer) {
    VkFormatProperties p;
    vk.GetPhysicalDeviceFormatProperties(vk.physical, f, &p);
    return buffer ? p.bufferFeatures : p.optimalTilingFeatures;
}
static void find_formats(void) {
    if (vk.a8) formats[1].format = VK_FORMAT_A8_UNORM_KHR, formats[1].swizzle = 0;
    if (!(features(VK_FORMAT_S8_UINT, false) & VK_FORMAT_FEATURE_DEPTH_STENCIL_ATTACHMENT_BIT)) formats[253].format = VK_FORMAT_D32_SFLOAT_S8_UINT;
}
const struct vk_format *bn_vk_format(uint32_t f) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, find_formats);
    return f < sizeof formats / sizeof formats[0] && formats[f].bytes ? &formats[f] : NULL;
}

static uint32_t mip(uint32_t n, uint32_t level) { return n >> level ? n >> level : 1; }
static bool is_cube(uint32_t type) { return type == BN_TEX_CUBE || type == BN_TEX_CUBE_ARRAY; }
static bool is_many(uint32_t type) { return type == BN_TEX_2D_MS || type == BN_TEX_2D_MS_ARRAY; }
static VkImageAspectFlags all_aspects(VkFormat f) {
    return f == VK_FORMAT_D16_UNORM || f == VK_FORMAT_D32_SFLOAT ? D : f == VK_FORMAT_S8_UINT ? S
         : f == VK_FORMAT_D24_UNORM_S8_UINT || f == VK_FORMAT_D32_SFLOAT_S8_UINT ? D | S : C;
}
/* The format that differs in whether it is sRGB, which views may have without being asked for. */
static VkFormat twin(VkFormat f) {
    static const VkFormat pairs[][2] = {
        {VK_FORMAT_R8_UNORM, VK_FORMAT_R8_SRGB}, {VK_FORMAT_R8G8_UNORM, VK_FORMAT_R8G8_SRGB}, {VK_FORMAT_R8G8B8A8_UNORM, VK_FORMAT_R8G8B8A8_SRGB},
        {VK_FORMAT_B8G8R8A8_UNORM, VK_FORMAT_B8G8R8A8_SRGB}, {VK_FORMAT_BC1_RGBA_UNORM_BLOCK, VK_FORMAT_BC1_RGBA_SRGB_BLOCK},
        {VK_FORMAT_BC2_UNORM_BLOCK, VK_FORMAT_BC2_SRGB_BLOCK}, {VK_FORMAT_BC3_UNORM_BLOCK, VK_FORMAT_BC3_SRGB_BLOCK},
        {VK_FORMAT_BC7_UNORM_BLOCK, VK_FORMAT_BC7_SRGB_BLOCK},
    };
    for (size_t i = 0; i < sizeof pairs / sizeof pairs[0]; i++)
        for (int k = 0; k < 2; k++)
            if (pairs[i][k] == f) return pairs[i][!k];
    return f;
}

/* ---- places in the tables ---- */

/* `n` places in a row, or 0. With the lock held. */
static uint32_t places(uint32_t n) {
    for (int turn = 0; turn < 2; turn++) {
        for (uint32_t i = vk.next_texture ? vk.next_texture : 1, free_ = 0; i < VK_TEXTURES; i++) {
            free_ = vk.used[i] ? 0 : free_ + 1;
            if (free_ < n) continue;
            memset(vk.used + i + 1 - n, 1, n);
            vk.next_texture = i + 1;
            return i + 1 - n;
        }
        vk.next_texture = 1;
    }
    return 0;
}
static void put(uint32_t table, uint32_t at, VkDescriptorType type, VkImageView view, VkBufferView texels, VkSampler sampler) {
    VkDescriptorImageInfo i = {sampler, view, VK_IMAGE_LAYOUT_GENERAL};
    VkWriteDescriptorSet w = {
        .sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET, .dstSet = vk.set, .dstBinding = table, .dstArrayElement = at, .descriptorCount = 1, .descriptorType = type,
        .pImageInfo = &i, .pTexelBufferView = &texels,
    };
    vk.UpdateDescriptorSets(vk.device, 1, &w, 0, NULL);
}

/* ---- images ---- */

static void image_destroy(void *what) {
    struct vk_image *i = what;
    if (i->image) vk.DestroyImage(vk.device, i->image, NULL);
    if (i->buffer) vk.shared--;
    bn_vk_release(&i->memory);
    free(i);
}
/* Its first layout, with nothing in it. With the lock held. */
static void image_begin(const struct vk_image *i) {
    struct vk_recorder *r = bn_vk_setup();
    if (!r) return;
    VkImageSubresourceRange all = {i->aspects, 0, i->levels, 0, i->type == BN_TEX_3D ? 1 : i->layers};
    VkImageMemoryBarrier2 b = {
        .sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER_2, .srcStageMask = VK_PIPELINE_STAGE_2_ALL_COMMANDS_BIT, .dstStageMask = VK_PIPELINE_STAGE_2_ALL_COMMANDS_BIT,
        .dstAccessMask = VK_ACCESS_2_MEMORY_READ_BIT | VK_ACCESS_2_MEMORY_WRITE_BIT, .oldLayout = VK_IMAGE_LAYOUT_UNDEFINED, .newLayout = VK_IMAGE_LAYOUT_GENERAL,
        .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED, .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED, .image = i->image, .subresourceRange = all,
    };
    VkDependencyInfo d = {.sType = VK_STRUCTURE_TYPE_DEPENDENCY_INFO, .imageMemoryBarrierCount = 1, .pImageMemoryBarriers = &b};
    vk.CmdPipelineBarrier2(r->buffer, &d);
    if (i->format->block > 1) return;
    VkClearColorValue zero = {0};
    VkClearDepthStencilValue none = {0, 0};
    if (i->aspects == C) vk.CmdClearColorImage(r->buffer, i->image, VK_IMAGE_LAYOUT_GENERAL, &zero, 1, &all);
    else vk.CmdClearDepthStencilImage(r->buffer, i->image, VK_IMAGE_LAYOUT_GENERAL, &none, 1, &all);
    bn_vk_everything(r->buffer);
}
static struct vk_image *image_new(const struct bn_vk_texture_desc *d, const struct vk_format *f) {
    struct vk_image *i = calloc(1, sizeof *i);
    if (!i) return NULL;
    *i = (struct vk_image){
        .users = 1, .format = f, .made = f->format, .aspects = all_aspects(f->format), .width = d->width, .height = d->height, .depth = d->depth,
        .levels = d->levels, .layers = d->layers, .samples = d->samples, .type = d->type, .buffer = d->buffer, .offset = d->offset, .row = d->row,
    };
    VkFormatFeatureFlags can = features(f->format, false);
    bool writes = d->usage == USE_UNKNOWN || (d->usage & USE_WRITE);
    VkFormat list[2] = {f->format, twin(f->format)};
    bool views = d->usage == USE_UNKNOWN || (d->usage & USE_VIEWS), mutable = i->aspects == C && (views || list[1] != list[0]);
    i->usage = VK_IMAGE_USAGE_TRANSFER_SRC_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT;
    if (can & VK_FORMAT_FEATURE_SAMPLED_IMAGE_BIT) i->usage |= VK_IMAGE_USAGE_SAMPLED_BIT;
    if (can & VK_FORMAT_FEATURE_COLOR_ATTACHMENT_BIT) i->usage |= VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT;
    if (can & VK_FORMAT_FEATURE_DEPTH_STENCIL_ATTACHMENT_BIT) i->usage |= VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT;
    if (writes && d->samples == 1 && i->aspects == C &&
        ((can & VK_FORMAT_FEATURE_STORAGE_IMAGE_BIT) || (mutable && (features(list[1], false) & VK_FORMAT_FEATURE_STORAGE_IMAGE_BIT))))
        i->usage |= VK_IMAGE_USAGE_STORAGE_BIT;
    VkImageFormatListCreateInfo l = {.sType = VK_STRUCTURE_TYPE_IMAGE_FORMAT_LIST_CREATE_INFO, .viewFormatCount = 2, .pViewFormats = list};
    bool flat = d->type == BN_TEX_1D || d->type == BN_TEX_1D_ARRAY;
    VkImageCreateInfo c = {
        .sType = VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO, .pNext = mutable && !views ? &l : NULL,
        .imageType = flat ? VK_IMAGE_TYPE_1D : d->type == BN_TEX_3D ? VK_IMAGE_TYPE_3D : VK_IMAGE_TYPE_2D, .format = f->format,
        .extent = {d->width, flat ? 1 : d->height, d->depth}, .mipLevels = d->levels, .arrayLayers = d->layers, .samples = (VkSampleCountFlagBits)d->samples,
        .tiling = VK_IMAGE_TILING_OPTIMAL, .usage = i->usage, .sharingMode = VK_SHARING_MODE_EXCLUSIVE, .initialLayout = VK_IMAGE_LAYOUT_UNDEFINED,
    };
    if (mutable) c.flags |= VK_IMAGE_CREATE_MUTABLE_FORMAT_BIT | VK_IMAGE_CREATE_EXTENDED_USAGE_BIT;
    if (c.imageType == VK_IMAGE_TYPE_2D && d->layers >= 6 && d->width == d->height && d->samples == 1) c.flags |= VK_IMAGE_CREATE_CUBE_COMPATIBLE_BIT;
    if (d->type == BN_TEX_3D && (i->usage & VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT)) c.flags |= VK_IMAGE_CREATE_2D_ARRAY_COMPATIBLE_BIT;
    VkImageFormatProperties p;
    if (vk.GetPhysicalDeviceImageFormatProperties(vk.physical, c.format, c.imageType, c.tiling, c.usage, c.flags, &p) != VK_SUCCESS ||
        !(p.sampleCounts & c.samples) || c.extent.width > p.maxExtent.width || c.extent.height > p.maxExtent.height || c.extent.depth > p.maxExtent.depth ||
        c.arrayLayers > p.maxArrayLayers || c.mipLevels > p.maxMipLevels || !VK_CHECK(vk.CreateImage(vk.device, &c, NULL, &i->image)))
        return free(i), NULL;
    if (i->buffer) vk.shared++;
    VkMemoryRequirements r;
    vk.GetImageMemoryRequirements(vk.device, i->image, &r);
    if (!bn_vk_allocate(VK_IMAGES, r.memoryTypeBits, r.size, r.alignment, &i->memory) ||
        !VK_CHECK(vk.BindImageMemory(vk.device, i->image, i->memory.chunk->memory, i->memory.offset)))
        return image_destroy(i), NULL;
    image_begin(i);
    return i;
}

/* ---- views ---- */

static VkComponentSwizzle component(const struct bn_vk_texture *t, int k) {
    uint8_t s = t->swizzle[k];
    if (t->format->swizzle == AS_ALPHA && s >= 2) return s == 5 ? VK_COMPONENT_SWIZZLE_R : VK_COMPONENT_SWIZZLE_ZERO;
    return (VkComponentSwizzle)(s + 1);
}
static VkImageView view(const struct bn_vk_texture *t, VkImageViewType type, VkImageAspectFlags aspects, VkImageUsageFlags usage, bool swizzled,
                        uint32_t level, uint32_t levels, uint32_t slice, uint32_t slices) {
    VkImageViewUsageCreateInfo u = {.sType = VK_STRUCTURE_TYPE_IMAGE_VIEW_USAGE_CREATE_INFO, .usage = usage};
    VkImageViewCreateInfo v = {
        .sType = VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO, .pNext = &u, .image = t->image->image, .viewType = type, .format = t->format->format,
        .subresourceRange = {aspects, level, levels, slice, slices},
    };
    if (swizzled) v.components = (VkComponentMapping){component(t, 0), component(t, 1), component(t, 2), component(t, 3)};
    VkImageView r = VK_NULL_HANDLE;
    VK_CHECK(vk.CreateImageView(vk.device, &v, NULL, &r));
    return r;
}
static VkImageViewType view_type(uint32_t type) {
    switch (type) {
    case BN_TEX_1D: return VK_IMAGE_VIEW_TYPE_1D;
    case BN_TEX_1D_ARRAY: return VK_IMAGE_VIEW_TYPE_1D_ARRAY;
    case BN_TEX_2D: case BN_TEX_2D_MS: return VK_IMAGE_VIEW_TYPE_2D;
    case BN_TEX_CUBE: return VK_IMAGE_VIEW_TYPE_CUBE;
    case BN_TEX_CUBE_ARRAY: return VK_IMAGE_VIEW_TYPE_CUBE_ARRAY;
    case BN_TEX_3D: return VK_IMAGE_VIEW_TYPE_3D;
    default: return VK_IMAGE_VIEW_TYPE_2D_ARRAY;
    }
}
static void texture_destroy(void *what) {
    struct bn_vk_texture *t = what;
    if (t->sampled) vk.DestroyImageView(vk.device, t->sampled, NULL);
    if (t->faces) vk.DestroyImageView(vk.device, t->faces, NULL);
    for (int i = 0; i < BN_LEVELS; i++)
        if (t->stored[i]) vk.DestroyImageView(vk.device, t->stored[i], NULL);
    for (struct vk_target *g = t->targets, *next; g; g = next) {
        next = g->next;
        vk.DestroyImageView(vk.device, g->view, NULL);
        free(g);
    }
    if (t->texels) vk.DestroyBufferView(vk.device, t->texels, NULL);
    if (t->place) memset(vk.used + t->place, 0, t->places);
    if (t->image && !--t->image->users) image_destroy(t->image);
    free(t);
}
/* Give the texture its views and its places. With the lock held. */
static bool show(struct bn_vk_texture *t) {
    const VkImageUsageFlags has = t->image->usage;
    VkFormatFeatureFlags can = features(t->format->format, false);
    bool stores = (has & VK_IMAGE_USAGE_STORAGE_BIT) && (can & VK_FORMAT_FEATURE_STORAGE_IMAGE_BIT) && t->type != BN_TEX_2D_MS && t->type != BN_TEX_2D_MS_ARRAY;
    t->places = is_cube(t->type) ? 2 : 1;
    if (stores && t->levels > t->places) t->places = t->levels;
    t->place = places(t->places);
    if (!t->place) return false;
    uint32_t slices = t->type == BN_TEX_3D ? 1 : t->slices;
    if ((has & VK_IMAGE_USAGE_SAMPLED_BIT) && (can & VK_FORMAT_FEATURE_SAMPLED_IMAGE_BIT)) {
        VkImageAspectFlags a = t->format->aspects & D ? D : t->format->aspects;
        t->sampled = view(t, view_type(t->type), a, VK_IMAGE_USAGE_SAMPLED_BIT, true, t->level, t->levels, t->slice, slices);
        if (!t->sampled) return false;
        put(BN_TABLE_SAMPLED, t->place, VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE, t->sampled, VK_NULL_HANDLE, VK_NULL_HANDLE);
        if (is_cube(t->type)) {
            t->faces = view(t, VK_IMAGE_VIEW_TYPE_2D_ARRAY, a, VK_IMAGE_USAGE_SAMPLED_BIT, true, t->level, t->levels, t->slice, slices);
            if (!t->faces) return false;
            put(BN_TABLE_SAMPLED, t->place + 1, VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE, t->faces, VK_NULL_HANDLE, VK_NULL_HANDLE);
        }
    }
    for (uint32_t i = 0; stores && i < t->levels; i++) {
        t->stored[i] = view(t, is_cube(t->type) ? VK_IMAGE_VIEW_TYPE_2D_ARRAY : view_type(t->type), C, VK_IMAGE_USAGE_STORAGE_BIT, false, t->level + i, 1, t->slice, slices);
        if (!t->stored[i]) return false;
        put(BN_TABLE_STORED, t->place + i, VK_DESCRIPTOR_TYPE_STORAGE_IMAGE, t->stored[i], VK_NULL_HANDLE, VK_NULL_HANDLE);
    }
    return true;
}

/* A texture of a buffer's texels. */
static bool show_texels(struct bn_vk_texture *t, const struct bn_vk_texture_desc *d) {
    VkFormatFeatureFlags can = features(t->format->format, true);
    if (!d->buffer || !(can & VK_FORMAT_FEATURE_UNIFORM_TEXEL_BUFFER_BIT)) return false;
    bool stores = (d->usage == USE_UNKNOWN || (d->usage & USE_WRITE)) && (can & VK_FORMAT_FEATURE_STORAGE_TEXEL_BUFFER_BIT);
    struct vk_chunk *c;
    uint64_t at = d->buffer->address + d->offset;
    if (!(c = bn_vk_find(at)) || d->width > vk.limits.maxTexelBufferElements) return false;
    VkBufferViewCreateInfo v = {.sType = VK_STRUCTURE_TYPE_BUFFER_VIEW_CREATE_INFO, .buffer = c->buffer, .format = t->format->format,
                                .offset = at - c->address, .range = (uint64_t)d->width * t->format->bytes};
    if (v.offset % vk.limits.minTexelBufferOffsetAlignment || !VK_CHECK(vk.CreateBufferView(vk.device, &v, NULL, &t->texels))) return false;
    t->places = 1;
    if (!(t->place = places(1))) return false;
    put(BN_TABLE_TEXELS, t->place, VK_DESCRIPTOR_TYPE_UNIFORM_TEXEL_BUFFER, VK_NULL_HANDLE, t->texels, VK_NULL_HANDLE);
    if (stores) put(BN_TABLE_STORED_TEXELS, t->place, VK_DESCRIPTOR_TYPE_STORAGE_TEXEL_BUFFER, VK_NULL_HANDLE, t->texels, VK_NULL_HANDLE);
    return true;
}

struct bn_vk_texture *bitten_vulkan_texture(const struct bn_vk_texture_desc *d) {
    const struct vk_format *f = bn_vk_format(d->format);
    if (!f || !d->width || !d->height || !d->depth || !d->layers || !d->levels || d->levels > BN_LEVELS) return NULL;
    if ((d->samples > 1) != is_many(d->type)) return NULL;
    struct bn_vk_texture *t = calloc(1, sizeof *t);
    if (!t) return NULL;
    *t = (struct bn_vk_texture){
        .format = f, .pixel_format = d->format, .type = d->type, .levels = d->levels, .slices = d->layers, .width = d->width, .height = d->height, .depth = d->depth,
    };
    memcpy(t->swizzle, d->swizzle, 4);
    pthread_mutex_lock(&vk.lock);
    bn_vk_collect();
    bool ok = d->type == BN_TEX_BUFFER ? show_texels(t, d) : (t->image = image_new(d, f)) && show(t);
    if (!ok) bn_vk_retire(texture_destroy, t), t = NULL;
    pthread_mutex_unlock(&vk.lock);
    return t;
}
DX_EXPORT("_bitten_vulkan_texture", bitten_vulkan_texture);

struct bn_vk_texture *bitten_vulkan_texture_view(struct bn_vk_texture *of, uint32_t format, uint32_t type, uint32_t level, uint32_t levels, uint32_t slice,
                                                 uint32_t slices, const uint8_t swizzle[4]) {
    const struct vk_format *f = bn_vk_format(format);
    if (!f || !of->image || !levels || !slices || level + levels > of->levels || slice + slices > of->slices || (is_cube(type) && slices % 6)) return NULL;
    /* of depth and stencil, only the image's own format or a part of it; of colours, one as large */
    if (f->aspects == C ? of->image->aspects != C || f->bytes != of->format->bytes || f->block != of->format->block : f->format != of->image->made) return NULL;
    struct bn_vk_texture *t = calloc(1, sizeof *t);
    if (!t) return NULL;
    *t = (struct bn_vk_texture){
        .image = of->image, .format = f, .pixel_format = format, .type = type, .level = of->level + level, .levels = levels, .slice = of->slice + slice, .slices = slices,
        .width = mip(of->width, level), .height = mip(of->height, level), .depth = mip(of->depth, level),
    };
    for (int i = 0; i < 4; i++) t->swizzle[i] = swizzle[i] < 2 ? swizzle[i] : of->swizzle[swizzle[i] - 2];
    pthread_mutex_lock(&vk.lock);
    bn_vk_collect();
    of->image->users++;
    if (!show(t)) bn_vk_retire(texture_destroy, t), t = NULL;
    pthread_mutex_unlock(&vk.lock);
    return t;
}
DX_EXPORT("_bitten_vulkan_texture_view", bitten_vulkan_texture_view);

void bitten_vulkan_texture_free(struct bn_vk_texture *t) {
    if (!t) return;
    pthread_mutex_lock(&vk.lock);
    bn_vk_retire(texture_destroy, t);
    bn_vk_collect();
    pthread_mutex_unlock(&vk.lock);
}
DX_EXPORT("_bitten_vulkan_texture_free", bitten_vulkan_texture_free);
uint64_t bitten_vulkan_texture_handle(const struct bn_vk_texture *t) { return t->place; }
DX_EXPORT("_bitten_vulkan_texture_handle", bitten_vulkan_texture_handle);
uint64_t bitten_vulkan_texture_size(const struct bn_vk_texture *t) { return t->image ? t->image->memory.size : (uint64_t)t->width * t->format->bytes; }
DX_EXPORT("_bitten_vulkan_texture_size", bitten_vulkan_texture_size);

VkImageView bn_vk_target(struct bn_vk_texture *t, uint32_t level, uint32_t slice, uint32_t layers) {
    if (!t->image || level >= t->levels || (t->type == BN_TEX_3D ? mip(t->depth, level) : t->slices) < slice + layers) return VK_NULL_HANDLE;
    pthread_mutex_lock(&vk.lock);
    struct vk_target *g = t->targets;
    while (g && (g->level != level || g->slice != slice || g->layers != layers)) g = g->next;
    if (!g && (g = calloc(1, sizeof *g))) {
        VkImageUsageFlags u = t->image->aspects == C ? VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT : VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT;
        VkImageView v = view(t, layers > 1 ? VK_IMAGE_VIEW_TYPE_2D_ARRAY : VK_IMAGE_VIEW_TYPE_2D, t->image->aspects, u, false, t->level + level, 1, t->slice + slice, layers);
        *g = (struct vk_target){v, level, slice, layers, t->targets};
        t->targets = g;
    }
    pthread_mutex_unlock(&vk.lock);
    return g ? g->view : VK_NULL_HANDLE;
}
VkImageAspectFlags bn_vk_copied_aspect(const struct bn_vk_texture *t, uint32_t options) {
    VkImageAspectFlags a = t->format->aspects;
    if (a != (D | S)) return a;
    return options & 2 ? S : D;               /* MTLBlitOptionStencilFromDepthStencil */
}

/* ---- the program's memory ---- */

static bool copy_whole(const struct vk_image *i, VkBufferImageCopy *c, VkBuffer *b) {
    struct vk_chunk *k = i->buffer ? bn_vk_find(i->buffer->address + i->offset) : NULL;
    if (!k) return false;
    *b = k->buffer;
    *c = (VkBufferImageCopy){
        .bufferOffset = i->buffer->address + i->offset - k->address, .bufferRowLength = i->row / i->format->bytes * i->format->block,
        .imageSubresource = {i->aspects, 0, 0, 1}, .imageExtent = {i->width, i->height, 1},
    };
    return true;
}
void bn_vk_from_memory(VkCommandBuffer b, const struct vk_image *i) {
    VkBufferImageCopy c;
    VkBuffer m;
    if (!copy_whole(i, &c, &m)) return;
    bn_vk_everything(b);
    vk.CmdCopyBufferToImage(b, m, i->image, VK_IMAGE_LAYOUT_GENERAL, 1, &c);
}
void bn_vk_to_memory(VkCommandBuffer b, const struct vk_image *i) {
    VkBufferImageCopy c;
    VkBuffer m;
    if (!copy_whole(i, &c, &m)) return;
    bn_vk_everything(b);
    vk.CmdCopyImageToBuffer(b, i->image, VK_IMAGE_LAYOUT_GENERAL, m, 1, &c);
}

/* Rows of `line` bytes between memory with these strides. */
static void rows(uint8_t *to, uint64_t to_row, uint64_t to_image, const uint8_t *from, uint64_t from_row, uint64_t from_image, uint64_t line, uint32_t n, uint32_t images) {
    for (uint32_t z = 0; z < images; z++)
        for (uint32_t y = 0; y < n; y++) memcpy(to + z * to_image + y * to_row, from + z * from_image + y * from_row, line);
}
void bitten_vulkan_texture_bytes(struct bn_vk_texture *t, uint32_t level, uint32_t slice, const uint32_t at[3], const uint32_t size[3], void *bytes,
                                 uint64_t row, uint64_t image, bool out) {
    if (!t->image || level >= t->levels || slice >= t->slices || !bytes) return;
    uint32_t w = mip(t->width, level), h = mip(t->height, level), d = mip(t->depth, level), block = t->format->block;
    if (at[0] >= w || at[1] >= h || at[2] >= d) return;
    uint32_t n[3] = {size[0] < w - at[0] ? size[0] : w - at[0], size[1] < h - at[1] ? size[1] : h - at[1], size[2] < d - at[2] ? size[2] : d - at[2]};
    if (!n[0] || !n[1] || !n[2]) return;
    uint64_t line = (uint64_t)((n[0] + block - 1) / block) * t->format->bytes;
    uint32_t lines = (n[1] + block - 1) / block;
    if (!row) row = line;
    if (!image) image = row * lines;
    const struct vk_image *im = t->image;
    if (im->buffer && im->buffer->bytes) {        /* it is memory the program has */
        uint8_t *m = (uint8_t *)im->buffer->bytes + im->offset + at[1] / block * (uint64_t)im->row + at[0] / block * (uint64_t)t->format->bytes;
        if (out) rows(bytes, row, image, m, im->row, 0, line, lines, 1);
        else rows(m, im->row, 0, bytes, row, image, line, lines, 1);
        return;
    }
    const uint32_t s = t->slice + slice, l = t->level + level;
    VkBufferImageCopy k = {
        .imageSubresource = {bn_vk_copied_aspect(t, 0), l, s, 1}, .imageOffset = {(int32_t)at[0], (int32_t)at[1], (int32_t)at[2]}, .imageExtent = {n[0], n[1], n[2]},
    };
    if (out) {
        struct bn_vk_buffer *b = bitten_vulkan_buffer(line * lines * n[2], true, NULL);
        struct bn_vk_commands *c = b ? bitten_vulkan_commands() : NULL;
        struct bn_vk_encoder *e = c ? bitten_vulkan_encoder(c, NULL, false) : NULL;
        if (e) {
            bitten_vulkan_copy_bytes(e, t, level, slice, at, n, b->address, line, line * lines, 0, true);
            bitten_vulkan_encoder_end(e);
            bitten_vulkan_commit(c, NULL);
            if (bitten_vulkan_wait(c)) rows(bytes, row, image, b->bytes, line, line * lines, line, lines, n[2]);
        }
        bitten_vulkan_commands_free(c);
        bitten_vulkan_buffer_free(b, NULL, NULL);
        return;
    }
    /* what goes in is copied before the next work that is committed */
    pthread_mutex_lock(&vk.lock);
    struct vk_recorder *r = bn_vk_setup();
    uint64_t address;
    uint8_t *staged = r ? bn_vk_scratch(r, line * lines * n[2], &address) : NULL;
    struct vk_chunk *c = staged ? bn_vk_find(address) : NULL;
    if (c) {
        rows(staged, line, line * lines, bytes, row, image, line, lines, n[2]);
        k.bufferOffset = address - c->address;
        vk.CmdCopyBufferToImage(r->buffer, c->buffer, im->image, VK_IMAGE_LAYOUT_GENERAL, 1, &k);
        bn_vk_everything(r->buffer);
        bn_vk_setup_grew(line * lines * n[2]);
    }
    pthread_mutex_unlock(&vk.lock);
}
DX_EXPORT("_bitten_vulkan_texture_bytes", bitten_vulkan_texture_bytes);

/* ---- samplers ---- */

static VkSampler sampler(uint64_t w, bool compares) {
    static const VkSamplerAddressMode modes[8] = {
        VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE, VK_SAMPLER_ADDRESS_MODE_MIRROR_CLAMP_TO_EDGE, VK_SAMPLER_ADDRESS_MODE_REPEAT, VK_SAMPLER_ADDRESS_MODE_MIRRORED_REPEAT,
        VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_BORDER, VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_BORDER,
    };
    static const VkBorderColor borders[4] = {VK_BORDER_COLOR_FLOAT_TRANSPARENT_BLACK, VK_BORDER_COLOR_FLOAT_OPAQUE_BLACK, VK_BORDER_COLOR_FLOAT_OPAQUE_WHITE};
    VkSamplerAddressMode m[3];
    bool border = false;
    for (int i = 0; i < 3; i++) {
        uint32_t k = w >> (BN_SAMP_S_SHIFT + 3 * i) & 7;
        border |= k == 5;
        m[i] = k == 1 && !vk.mirror_clamp ? VK_SAMPLER_ADDRESS_MODE_MIRRORED_REPEAT : modes[k];
    }
    uint32_t mips = w >> BN_SAMP_MIP_SHIFT & 3, taps = (w >> BN_SAMP_ANISO_SHIFT & 15) + 1, most = w >> BN_SAMP_LOD_MAX_SHIFT & 255;
    VkSamplerCreateInfo s = {
        .sType = VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO,
        .magFilter = w & BN_SAMP_MAG_LINEAR ? VK_FILTER_LINEAR : VK_FILTER_NEAREST, .minFilter = w & BN_SAMP_MIN_LINEAR ? VK_FILTER_LINEAR : VK_FILTER_NEAREST,
        .mipmapMode = mips == 2 ? VK_SAMPLER_MIPMAP_MODE_LINEAR : VK_SAMPLER_MIPMAP_MODE_NEAREST,
        .addressModeU = m[0], .addressModeV = m[1], .addressModeW = m[2],
        .anisotropyEnable = taps > 1 && vk.anisotropy, .maxAnisotropy = (float)taps < vk.limits.maxSamplerAnisotropy ? (float)taps : vk.limits.maxSamplerAnisotropy,
        .compareEnable = compares, .compareOp = (VkCompareOp)(w >> BN_SAMP_COMPARE_SHIFT & 7),
        .minLod = (float)(w >> BN_SAMP_LOD_MIN_SHIFT & 255) / 16, .maxLod = most == 255 ? VK_LOD_CLAMP_NONE : (float)most / 16,
        .borderColor = border ? borders[w >> BN_SAMP_BORDER_SHIFT & 3] : VK_BORDER_COLOR_FLOAT_TRANSPARENT_BLACK,
    };
    if (s.maxLod < s.minLod) s.maxLod = s.minLod;
    if (!mips) s.minLod = 0, s.maxLod = 0.25f;                 /* the first level, larger or smaller */
    if (w & BN_SAMP_PIXEL) {                                   /* what Vulkan allows of one that takes texels */
        s.unnormalizedCoordinates = VK_TRUE;
        s.minFilter = s.magFilter;
        s.mipmapMode = VK_SAMPLER_MIPMAP_MODE_NEAREST;
        s.minLod = s.maxLod = 0;
        s.anisotropyEnable = s.compareEnable = VK_FALSE;
        for (VkSamplerAddressMode *a = &s.addressModeU; a <= &s.addressModeV; a++)
            if (*a != VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_BORDER) *a = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE;
    }
    VkSampler r = VK_NULL_HANDLE;
    VK_CHECK(vk.CreateSampler(vk.device, &s, NULL, &r));
    return r;
}
/* They are never freed: there are few, and a program that makes one again gets the same. */
uint64_t bitten_vulkan_sampler(uint64_t word) {
    pthread_mutex_lock(&vk.lock);
    uint32_t i = 0;
    while (i < vk.sampler_count && vk.samplers[i] != word) i++;
    if (i == vk.sampler_count) {
        if (i == VK_SAMPLERS / 2) {
            i = 0;
        } else {
            vk.samplers[vk.sampler_count++] = word;
            for (uint32_t k = 0; k < 2; k++) put(BN_TABLE_SAMPLERS, 2 * i + k, VK_DESCRIPTOR_TYPE_SAMPLER, VK_NULL_HANDLE, VK_NULL_HANDLE, sampler(word, k));
        }
    }
    pthread_mutex_unlock(&vk.lock);
    return 2 * i;
}
DX_EXPORT("_bitten_vulkan_sampler", bitten_vulkan_sampler);
