/* Memory of the graphics card. It comes in chunks, each with one buffer
 * over all of it (but for images), and things get parts of them; what is
 * large gets a chunk of its own. */
#include "vk.h"
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "dx.h"

enum { CHUNK = 64 << 20, SMALL_CHUNK = 8 << 20 };
static struct vk_chunk *chunks[VK_KINDS];

static uint64_t up(uint64_t n, uint64_t to) { return (n + to - 1) / to * to; }

/* The memory type for a kind of thing: the processor's own view of it cached, when it has one. */
static int memory_type(enum vk_kind kind, uint32_t types) {
    static const VkMemoryPropertyFlags want[VK_KINDS][3] = {
        [VK_VISIBLE] = {VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT | VK_MEMORY_PROPERTY_HOST_CACHED_BIT,
                        VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT, VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT},
        [VK_PRIVATE] = {VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT, 0, 0},
        [VK_IMAGES] = {VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT, 0, 0},
    };
    for (int k = 0; k < 3; k++)
        for (uint32_t i = 0; i < vk.memory.memoryTypeCount; i++)
            if ((types >> i & 1) && (vk.memory.memoryTypes[i].propertyFlags & want[kind][k]) == want[kind][k]) return (int)i;
    return -1;
}

static void chunk_free(struct vk_chunk *c) {
    if (c->buffer) vk.DestroyBuffer(vk.device, c->buffer, NULL);
    if (c->memory) vk.FreeMemory(vk.device, c->memory, NULL);
    for (struct vk_hole *h = c->holes, *next; h; h = next) next = h->next, free(h);
    free(c);
}
static VkBuffer buffer_over(uint64_t size, const void *next) {
    VkBufferCreateInfo b = {
        .sType = VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO, .pNext = next, .size = size,
        .usage = VK_BUFFER_USAGE_TRANSFER_SRC_BIT | VK_BUFFER_USAGE_TRANSFER_DST_BIT | VK_BUFFER_USAGE_STORAGE_BUFFER_BIT | VK_BUFFER_USAGE_VERTEX_BUFFER_BIT |
                 VK_BUFFER_USAGE_INDEX_BUFFER_BIT | VK_BUFFER_USAGE_INDIRECT_BUFFER_BIT | VK_BUFFER_USAGE_UNIFORM_TEXEL_BUFFER_BIT |
                 VK_BUFFER_USAGE_STORAGE_TEXEL_BUFFER_BIT | VK_BUFFER_USAGE_SHADER_DEVICE_ADDRESS_BIT,
    };
    VkBuffer r = VK_NULL_HANDLE;
    return VK_CHECK(vk.CreateBuffer(vk.device, &b, NULL, &r)) ? r : VK_NULL_HANDLE;
}
static uint64_t address_of(VkBuffer b) {
    VkBufferDeviceAddressInfo a = {.sType = VK_STRUCTURE_TYPE_BUFFER_DEVICE_ADDRESS_INFO, .buffer = b};
    return vk.GetBufferDeviceAddress(vk.device, &a);
}
static struct vk_chunk *chunk_new(enum vk_kind kind, uint32_t types, uint64_t size, bool alone) {
    struct vk_chunk *c = calloc(1, sizeof *c);
    if (!c) return NULL;
    if (kind != VK_IMAGES) {
        if (!(c->buffer = buffer_over(size, NULL))) return chunk_free(c), NULL;
        VkMemoryRequirements r;
        vk.GetBufferMemoryRequirements(vk.device, c->buffer, &r);
        types &= r.memoryTypeBits;
        size = r.size > size ? r.size : size;
    }
    int type = memory_type(kind, types);
    VkMemoryAllocateFlagsInfo f = {.sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_FLAGS_INFO, .flags = VK_MEMORY_ALLOCATE_DEVICE_ADDRESS_BIT};
    VkMemoryAllocateInfo a = {.sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO, .pNext = c->buffer ? &f : NULL, .allocationSize = size, .memoryTypeIndex = (uint32_t)type};
    if (type < 0 || vk.AllocateMemory(vk.device, &a, NULL, &c->memory) != VK_SUCCESS) return chunk_free(c), NULL;
    if (kind == VK_VISIBLE && !VK_CHECK(vk.MapMemory(vk.device, c->memory, 0, VK_WHOLE_SIZE, 0, (void **)&c->bytes))) return chunk_free(c), NULL;
    if (c->buffer) {
        if (!VK_CHECK(vk.BindBufferMemory(vk.device, c->buffer, c->memory, 0))) return chunk_free(c), NULL;
        c->address = address_of(c->buffer);
    }
    c->size = size;
    c->type = (uint32_t)type;
    c->kind = kind;
    c->alone = alone;
    c->holes = malloc(sizeof *c->holes);
    if (!c->holes) return chunk_free(c), NULL;
    *c->holes = (struct vk_hole){0, size, NULL};
    c->next = chunks[kind];
    chunks[kind] = c;
    return c;
}
static bool take(struct vk_chunk *c, uint64_t size, uint64_t align, struct vk_range *r) {
    for (struct vk_hole **p = &c->holes, *h; (h = *p); p = &h->next) {
        uint64_t at = up(h->at, align), end = h->at + h->size;
        if (at + size > end) continue;
        if (at > h->at) {                 /* what is before it stays a hole; what is after becomes one */
            if (at + size < end) {
                struct vk_hole *rest = malloc(sizeof *rest);
                if (!rest) return false;
                *rest = (struct vk_hole){at + size, end - at - size, h->next};
                h->next = rest;
            }
            h->size = at - h->at;
        } else if (at + size < end) {
            h->at = at + size;
            h->size = end - h->at;
        } else {
            *p = h->next;
            free(h);
        }
        *r = (struct vk_range){c, at, size};
        return true;
    }
    return false;
}
bool bn_vk_allocate(enum vk_kind kind, uint32_t types, uint64_t size, uint64_t align, struct vk_range *r) {
    size = up(size ? size : 1, 256);
    if (align < 256) align = 256;
    bool alone = size > CHUNK / 4;
    for (struct vk_chunk *c = alone ? NULL : chunks[kind]; c; c = c->next)
        if (!c->alone && (types >> c->type & 1) && take(c, size, align, r)) return true;
    struct vk_chunk *c = chunk_new(kind, types, alone ? size : chunks[kind] ? CHUNK : SMALL_CHUNK > size ? SMALL_CHUNK : CHUNK, alone);
    if (!c && !alone) c = chunk_new(kind, types, size, true);
    return c && take(c, size, align, r);
}
void bn_vk_release(const struct vk_range *r) {
    struct vk_chunk *c = r->chunk;
    if (!c) return;
    struct vk_hole **p = &c->holes, *before = NULL;
    while (*p && (*p)->at < r->offset) before = *p, p = &(*p)->next;
    struct vk_hole *after = *p;
    if (before && before->at + before->size == r->offset) {
        before->size += r->size;
        if (after && before->at + before->size == after->at) {
            before->size += after->size;
            before->next = after->next;
            free(after);
        }
    } else if (after && r->offset + r->size == after->at) {
        after->at = r->offset;
        after->size += r->size;
    } else {
        struct vk_hole *h = malloc(sizeof *h);
        if (!h) return;
        *h = (struct vk_hole){r->offset, r->size, after};
        *p = h;
    }
    if (c->holes && c->holes->size == c->size && (c->alone || c->next || chunks[c->kind] != c)) {
        for (struct vk_chunk **q = &chunks[c->kind]; *q; q = &(*q)->next)
            if (*q == c) {
                *q = c->next;
                break;
            }
        chunk_free(c);
    }
}
struct vk_chunk *bn_vk_find(uint64_t address) {
    pthread_mutex_lock(&vk.lock);
    struct vk_chunk *found = NULL;
    for (int k = 0; k < VK_IMAGES && !found; k++)
        for (struct vk_chunk *c = chunks[k]; c && !found; c = c->next)
            if (address >= c->address && address - c->address < c->size) found = c;
    pthread_mutex_unlock(&vk.lock);
    return found;
}

/* ---- buffers ---- */

struct buffer { struct bn_vk_buffer b; struct vk_range range; struct vk_chunk *imported; void (*then)(void *); void *context; };

/* The program's own pages as memory of the card. */
static struct vk_chunk *import(void *bytes, uint64_t size) {
    if (!vk.host_alignment || !vk.GetMemoryHostPointerPropertiesEXT) return NULL;
    uint64_t whole = up(size, vk.host_alignment);
    if ((uintptr_t)bytes % vk.host_alignment || (whole != size && whole != up(size, (uint64_t)sysconf(_SC_PAGESIZE)))) return NULL;
    const VkExternalMemoryHandleTypeFlagBits how = VK_EXTERNAL_MEMORY_HANDLE_TYPE_HOST_ALLOCATION_BIT_EXT;
    VkMemoryHostPointerPropertiesEXT p = {.sType = VK_STRUCTURE_TYPE_MEMORY_HOST_POINTER_PROPERTIES_EXT};
    if (vk.GetMemoryHostPointerPropertiesEXT(vk.device, how, bytes, &p) != VK_SUCCESS) return NULL;
    struct vk_chunk *c = calloc(1, sizeof *c);
    VkExternalMemoryBufferCreateInfo e = {.sType = VK_STRUCTURE_TYPE_EXTERNAL_MEMORY_BUFFER_CREATE_INFO, .handleTypes = how};
    if (!c || !(c->buffer = buffer_over(whole, &e))) return free(c), NULL;
    VkMemoryRequirements r;
    vk.GetBufferMemoryRequirements(vk.device, c->buffer, &r);
    int type = memory_type(VK_VISIBLE, r.memoryTypeBits & p.memoryTypeBits);
    VkImportMemoryHostPointerInfoEXT i = {.sType = VK_STRUCTURE_TYPE_IMPORT_MEMORY_HOST_POINTER_INFO_EXT, .handleType = how, .pHostPointer = bytes};
    VkMemoryAllocateFlagsInfo f = {.sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_FLAGS_INFO, .pNext = &i, .flags = VK_MEMORY_ALLOCATE_DEVICE_ADDRESS_BIT};
    VkMemoryAllocateInfo a = {.sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO, .pNext = &f, .allocationSize = whole, .memoryTypeIndex = (uint32_t)type};
    if (type < 0 || vk.AllocateMemory(vk.device, &a, NULL, &c->memory) != VK_SUCCESS || vk.BindBufferMemory(vk.device, c->buffer, c->memory, 0) != VK_SUCCESS)
        return chunk_free(c), NULL;
    c->address = address_of(c->buffer);
    c->size = whole;
    c->bytes = bytes;
    c->kind = VK_VISIBLE;
    c->alone = true;
    c->next = chunks[VK_VISIBLE];
    chunks[VK_VISIBLE] = c;
    return c;
}
struct bn_vk_buffer *bitten_vulkan_buffer(uint64_t size, bool visible, void *bytes) {
    struct buffer *b = calloc(1, sizeof *b);
    if (!b) return NULL;
    pthread_mutex_lock(&vk.lock);
    bn_vk_collect();
    bool ok;
    if (bytes) {
        b->imported = import(bytes, size);
        ok = b->imported != NULL;
        if (ok) b->b = (struct bn_vk_buffer){b->imported->address, size, bytes};
    } else {
        ok = bn_vk_allocate(visible ? VK_VISIBLE : VK_PRIVATE, UINT32_MAX, size + 64, 256, &b->range);   /* a shader may read a whole vector at the last element */
        if (ok) b->b = (struct bn_vk_buffer){b->range.chunk->address + b->range.offset, size, visible ? b->range.chunk->bytes + b->range.offset : NULL};
    }
    pthread_mutex_unlock(&vk.lock);
    if (!ok) return free(b), NULL;
    if (visible && !bytes) memset(b->b.bytes, 0, size);
    if (!visible) {                             /* nothing of what was there before is seen */
        pthread_mutex_lock(&vk.lock);
        struct vk_recorder *r = bn_vk_setup();
        if (r) {
            vk.CmdFillBuffer(r->buffer, b->range.chunk->buffer, b->range.offset, b->range.size, 0);
            bn_vk_everything(r->buffer);
        }
        pthread_mutex_unlock(&vk.lock);
    }
    return &b->b;
}
DX_EXPORT("_bitten_vulkan_buffer", bitten_vulkan_buffer);

static void buffer_destroy(void *what) {
    struct buffer *b = what;
    if (b->imported) b->imported->holes = NULL, b->range = (struct vk_range){b->imported, 0, b->imported->size};
    bn_vk_release(&b->range);
    if (b->then) b->then(b->context);
    free(b);
}
/* With the lock held, and without looking at what else has finished. */
void bn_vk_buffer_retire(struct bn_vk_buffer *b) { bn_vk_retire(buffer_destroy, b); }
void bitten_vulkan_buffer_free(struct bn_vk_buffer *b, void (*then)(void *), void *context) {
    if (!b) return;
    ((struct buffer *)b)->then = then;
    ((struct buffer *)b)->context = context;
    pthread_mutex_lock(&vk.lock);
    bn_vk_buffer_retire(b);
    bn_vk_collect();
    pthread_mutex_unlock(&vk.lock);
}
DX_EXPORT("_bitten_vulkan_buffer_free", bitten_vulkan_buffer_free);
