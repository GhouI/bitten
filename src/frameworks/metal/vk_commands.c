/* Command buffers: what encoders record, and sending it.
 *
 * A Metal command buffer is a row of recorders, one for every encoder that
 * is open while others are. Where it signals or waits for an event a new
 * batch begins, and a batch is what the driver's queue is given at once.
 * All batches go to that one queue, which starts them in order: so an
 * event is waited for by not sending the batch before one that signals it
 * has been sent. */
#include "vk.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "dx.h"

enum { SCRATCH = 1 << 20, QUERIES = 256, SETUP_MOST = 64 << 20 };

struct bn_vk_event {
    uint64_t value, coming;       /* now, and once everything sent is done */
    struct vk_signal { uint64_t at, value; struct vk_signal *next; } *signals;   /* the timeline's value, and the event's then */
};

/* ---- recorders ---- */

void bn_vk_everything(VkCommandBuffer b) {
    VkMemoryBarrier2 m = {
        .sType = VK_STRUCTURE_TYPE_MEMORY_BARRIER_2, .srcStageMask = VK_PIPELINE_STAGE_2_ALL_COMMANDS_BIT, .srcAccessMask = VK_ACCESS_2_MEMORY_WRITE_BIT,
        .dstStageMask = VK_PIPELINE_STAGE_2_ALL_COMMANDS_BIT, .dstAccessMask = VK_ACCESS_2_MEMORY_READ_BIT | VK_ACCESS_2_MEMORY_WRITE_BIT,
    };
    VkDependencyInfo d = {.sType = VK_STRUCTURE_TYPE_DEPENDENCY_INFO, .memoryBarrierCount = 1, .pMemoryBarriers = &m};
    vk.CmdPipelineBarrier2(b, &d);
}
/* The processor sees what was written once this is done. */
static void for_the_processor(VkCommandBuffer b) {
    VkMemoryBarrier2 m = {
        .sType = VK_STRUCTURE_TYPE_MEMORY_BARRIER_2, .srcStageMask = VK_PIPELINE_STAGE_2_ALL_COMMANDS_BIT, .srcAccessMask = VK_ACCESS_2_MEMORY_WRITE_BIT,
        .dstStageMask = VK_PIPELINE_STAGE_2_ALL_COMMANDS_BIT | VK_PIPELINE_STAGE_2_HOST_BIT,
        .dstAccessMask = VK_ACCESS_2_MEMORY_READ_BIT | VK_ACCESS_2_MEMORY_WRITE_BIT | VK_ACCESS_2_HOST_READ_BIT | VK_ACCESS_2_HOST_WRITE_BIT,
    };
    VkDependencyInfo d = {.sType = VK_STRUCTURE_TYPE_DEPENDENCY_INFO, .memoryBarrierCount = 1, .pMemoryBarriers = &m};
    vk.CmdPipelineBarrier2(b, &d);
}
static struct vk_recorder *recorder(void) {
    pthread_mutex_lock(&vk.lock);
    struct vk_recorder *r = vk.spare;
    if (r) {
        vk.spare = r->next;
        r->next = NULL;
    } else if ((r = calloc(1, sizeof *r))) {
        VkCommandPoolCreateInfo p = {.sType = VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO, .queueFamilyIndex = vk.family};
        VkCommandBufferAllocateInfo a = {.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO, .commandBufferCount = 1};
        if (VK_CHECK(vk.CreateCommandPool(vk.device, &p, NULL, &r->pool))) a.commandPool = r->pool;
        if (!r->pool || !VK_CHECK(vk.AllocateCommandBuffers(vk.device, &a, &r->buffer))) free(r), r = NULL;
    }
    pthread_mutex_unlock(&vk.lock);
    if (!r) return NULL;
    VkCommandBufferBeginInfo b = {.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO, .flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT};
    VK_CHECK(vk.BeginCommandBuffer(r->buffer, &b));
    vk.CmdBindDescriptorSets(r->buffer, VK_PIPELINE_BIND_POINT_GRAPHICS, vk.layout, 0, 1, &vk.set, 0, NULL);
    vk.CmdBindDescriptorSets(r->buffer, VK_PIPELINE_BIND_POINT_COMPUTE, vk.layout, 0, 1, &vk.set, 0, NULL);
    return r;
}
/* Its work is over, or never begins. With the lock held. */
static void recorder_done(struct vk_recorder *r) {
    VK_CHECK(vk.ResetCommandPool(vk.device, r->pool, 0));
    struct vk_scratch **s = &r->scratch;
    while (*s) (*s)->used = 0, s = &(*s)->next;
    *s = r->full;
    r->full = NULL;
    for (s = &r->scratch; *s;) {                 /* it keeps what is of the usual size */
        struct vk_scratch *x = *s;
        x->used = 0;
        if (x->b->size <= SCRATCH) {
            s = &x->next;
            continue;
        }
        *s = x->next;
        bitten_vulkan_buffer_free(x->b, NULL, NULL);
        free(x);
    }
    struct vk_queries **q = &r->queries;
    while (*q) q = &(*q)->next;
    *q = r->old_queries;
    r->old_queries = NULL;
    for (struct vk_queries *x = r->queries; x; x = x->next) vk.ResetQueryPool(vk.device, x->pool, 0, x->used), x->used = 0;
    r->busy = false;
    r->next = vk.spare;
    vk.spare = r;
}
void *bn_vk_scratch(struct vk_recorder *r, size_t size, uint64_t *address) {
    struct vk_scratch *s = r->scratch;
    if (!s || s->used + size > s->b->size) {
        if (s && s->used) r->scratch = s->next, s->next = r->full, r->full = s;
        if (!(s = r->scratch) || size > s->b->size) {
            if (!(s = malloc(sizeof *s))) return NULL;
            *s = (struct vk_scratch){bitten_vulkan_buffer(size > SCRATCH ? size : SCRATCH, true, NULL), 0, r->scratch};
            if (!s->b) return free(s), NULL;
            r->scratch = s;
        }
    }
    uint64_t at = s->used;
    s->used = (at + size + 63) & ~(uint64_t)63;
    *address = s->b->address + at;
    return (uint8_t *)s->b->bytes + at;
}

struct vk_recorder *bn_vk_setup(void) {
    if (!vk.setup && (vk.setup = recorder())) vk.setup_serial = ++vk.serial, vk.setup_bytes = 0;
    return vk.setup;
}
/* Much is waiting to be copied: begin. */
void bn_vk_setup_grew(uint64_t bytes) {
    if ((vk.setup_bytes += bytes) < SETUP_MOST) return;
    struct bn_vk_commands *c = bitten_vulkan_commands();
    if (!c) return;
    bitten_vulkan_commit(c, NULL);
    bitten_vulkan_commands_free(c);
}

/* ---- command buffers ---- */

struct bn_vk_commands *bitten_vulkan_commands(void) {
    struct bn_vk_commands *c = calloc(1, sizeof *c);
    if (!c) return NULL;
    c->batches = c->batch = calloc(1, sizeof *c->batch);
    if (!c->batch) return free(c), NULL;
    pthread_mutex_lock(&vk.lock);
    c->serial = ++vk.serial;
    c->before = vk.last;
    if (vk.last) vk.last->after = c;
    else vk.first = c;
    vk.last = c;
    pthread_mutex_unlock(&vk.lock);
    return c;
}
DX_EXPORT("_bitten_vulkan_commands", bitten_vulkan_commands);

static struct vk_batch *next_batch(struct bn_vk_commands *c) {
    struct vk_batch *b = calloc(1, sizeof *b);
    if (b) c->batch = c->batch->next = b;
    return b;
}
static struct vk_recorder *append(struct bn_vk_commands *c) {
    struct vk_recorder *r = recorder();
    if (!r) return NULL;
    if (c->batch->signals) next_batch(c);
    struct vk_batch *b = c->batch;
    if (b->last) b->last->next = r;
    else b->first = r;
    return b->last = r;
}

static void commands_delete(struct bn_vk_commands *c) {
    for (struct vk_batch *b = c->batches, *next; b; b = next) {
        next = b->next;
        for (int k = 0; k < 2; k++)
            for (struct vk_wait *w = k ? b->waits : b->signals, *after; w; w = after) after = w->next, free(w);
        free(b);
    }
    free(c);
}
/* It ran, or never will. With the lock held. */
void bn_vk_commands_done(struct bn_vk_commands *c) {
    for (struct vk_batch *b = c->batches; b; b = b->next) {
        for (struct vk_recorder *r = b->first, *next; r; r = next) next = r->next, recorder_done(r);
        b->first = b->last = NULL;
    }
    if (c->before) c->before->after = c->after;
    else vk.first = c->after;
    if (c->after) c->after->before = c->before;
    else vk.last = c->before;
    c->before = c->after = NULL;
    c->done = true;
    c->failed = vk.lost;
    if (c->orphan) commands_delete(c);
}
void bitten_vulkan_commands_free(struct bn_vk_commands *c) {
    if (!c) return;
    pthread_mutex_lock(&vk.lock);
    if (c->done) commands_delete(c);
    else if (c->orphan = true, !c->committed) bn_vk_commands_done(c);
    bn_vk_collect();
    pthread_mutex_unlock(&vk.lock);
}
DX_EXPORT("_bitten_vulkan_commands_free", bitten_vulkan_commands_free);

static void send(struct bn_vk_commands *c, struct vk_batch *b) {
    uint32_t n = 0;
    if (vk.setup) {                              /* it goes with these, and lives as long */
        vk.setup->next = b->first;
        b->first = vk.setup;
        if (!b->last) b->last = vk.setup;
        vk.setup = NULL;
        if (vk.setup_serial < c->serial) c->serial = vk.setup_serial;
    }
    for (struct vk_recorder *r = b->first; r; r = r->next) n++;
    VkCommandBufferSubmitInfo *s = calloc(n ? n : 1, sizeof *s);
    if (!s) n = 0;
    uint32_t i = 0;
    for (struct vk_recorder *r = b->first; r && i < n; r = r->next, i++) {
        if (!r->next) for_the_processor(r->buffer);
        VK_CHECK(vk.EndCommandBuffer(r->buffer));
        s[i] = (VkCommandBufferSubmitInfo){.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_SUBMIT_INFO, .commandBuffer = r->buffer};
    }
    VkSemaphoreSubmitInfo up = {.sType = VK_STRUCTURE_TYPE_SEMAPHORE_SUBMIT_INFO, .semaphore = vk.timeline, .value = ++vk.submitted, .stageMask = VK_PIPELINE_STAGE_2_ALL_COMMANDS_BIT};
    VkSubmitInfo2 submit = {
        .sType = VK_STRUCTURE_TYPE_SUBMIT_INFO_2, .commandBufferInfoCount = n, .pCommandBufferInfos = s, .signalSemaphoreInfoCount = 1, .pSignalSemaphoreInfos = &up,
    };
    if (!VK_CHECK(vk.QueueSubmit2(vk.queue, 1, &submit, VK_NULL_HANDLE))) vk.lost = true;
    free(s);
    c->value = vk.submitted;
    for (struct vk_wait *w = b->signals; w; w = w->next) {
        struct vk_signal *g = malloc(sizeof *g), **end = &w->event->signals;
        w->event->coming = w->value;
        while (*end) end = &(*end)->next;
        if (g) *g = (struct vk_signal){vk.submitted, w->value, NULL}, *end = g;
    }
    pthread_cond_broadcast(&vk.submitted_one);
}
/* Send what waits for nothing. With the lock held. */
static void pump(void) {
    for (bool again = true; again;) {
        again = false;
        for (struct bn_vk_commands **p = &vk.held, *c; (c = *p);) {
            bool first = true;
            for (struct bn_vk_commands *o = vk.held; o != c; o = o->next_held) first &= !c->queue || o->queue != c->queue;
            while (first && c->unsent) {
                bool ready = true;
                for (struct vk_wait *w = c->unsent->waits; w; w = w->next) ready &= w->event->coming >= w->value;
                if (!ready) break;
                again |= c->unsent->signals != NULL;
                send(c, c->unsent);
                c->unsent = c->unsent->next;
            }
            if (c->unsent) {
                p = &c->next_held;
                continue;
            }
            *p = c->next_held;
            c->sent = true;
            pthread_cond_broadcast(&vk.submitted_one);
        }
    }
}
void bitten_vulkan_commit(struct bn_vk_commands *c, const void *queue) {
    pthread_mutex_lock(&vk.lock);
    if (!c->committed) {
        c->committed = true;
        c->queue = queue;
        c->unsent = c->batches;
        struct bn_vk_commands **end = &vk.held;
        while (*end) end = &(*end)->next_held;
        *end = c;
        pump();
        bn_vk_collect();
    }
    pthread_mutex_unlock(&vk.lock);
}
DX_EXPORT("_bitten_vulkan_commit", bitten_vulkan_commit);
bool bitten_vulkan_wait(struct bn_vk_commands *c) {
    pthread_mutex_lock(&vk.lock);
    while (!c->sent && !vk.lost) pthread_cond_wait(&vk.submitted_one, &vk.lock);
    uint64_t value = c->value;
    pthread_mutex_unlock(&vk.lock);
    bool ok = bn_vk_reached(value);
    pthread_mutex_lock(&vk.lock);
    bn_vk_collect();
    pthread_mutex_unlock(&vk.lock);
    return ok;
}
DX_EXPORT("_bitten_vulkan_wait", bitten_vulkan_wait);

/* ---- events ---- */

struct bn_vk_event *bitten_vulkan_event(void) { return calloc(1, sizeof(struct bn_vk_event)); }
DX_EXPORT("_bitten_vulkan_event", bitten_vulkan_event);
static uint64_t event_now(struct bn_vk_event *e) {
    uint64_t now = bn_vk_now();
    for (struct vk_signal *s; (s = e->signals) && s->at <= now;) {
        e->value = s->value;
        e->signals = s->next;
        free(s);
    }
    return e->value;
}
void bitten_vulkan_event_free(struct bn_vk_event *e) {
    if (!e) return;
    for (struct vk_signal *s = e->signals, *next; s; s = next) next = s->next, free(s);
    free(e);
}
DX_EXPORT("_bitten_vulkan_event_free", bitten_vulkan_event_free);
uint64_t bitten_vulkan_event_value(struct bn_vk_event *e) {
    pthread_mutex_lock(&vk.lock);
    uint64_t v = event_now(e);
    pthread_mutex_unlock(&vk.lock);
    return v;
}
DX_EXPORT("_bitten_vulkan_event_value", bitten_vulkan_event_value);
void bitten_vulkan_event_set(struct bn_vk_event *e, uint64_t value) {
    pthread_mutex_lock(&vk.lock);
    event_now(e);
    e->value = value;
    if (!e->signals || e->coming < value) e->coming = value;
    pump();
    pthread_mutex_unlock(&vk.lock);
}
DX_EXPORT("_bitten_vulkan_event_set", bitten_vulkan_event_set);
void bitten_vulkan_encode_event(struct bn_vk_commands *c, struct bn_vk_event *e, uint64_t value, bool signals) {
    struct vk_wait *w = malloc(sizeof *w);
    if (!w) return;
    if (!signals && (c->batch->first || c->batch->signals)) next_batch(c);
    struct vk_wait **list = signals ? &c->batch->signals : &c->batch->waits;
    while (*list) list = &(*list)->next;
    *w = (struct vk_wait){e, value, NULL};
    *list = w;
}
DX_EXPORT("_bitten_vulkan_encode_event", bitten_vulkan_encode_event);

/* ---- encoders ---- */

struct bn_vk_encoder {
    struct vk_recorder *r, *early;        /* `early` runs before `r` */
    bool apart, draws, dirty;             /* `dirty`: what comes has to wait for what is recorded */
    struct bn_vk_pass pass;
    struct vk_key key;
    VkRenderingAttachmentInfo color[BN_COLORS], depth, stencil;
    VkRenderingInfo rendering;
    /* the state the command buffer has */
    VkPipeline pipeline;
    bool set;
    struct bn_draw last;
    struct { struct bn_args args; uint64_t address; bool set; } stages[2];
    uint32_t push[BN_PUSH_WORDS];
    struct vk_chunk *chunks[4];
    struct { VkBuffer buffer; uint64_t offset; } bound[BN_BUFFERS + 1], index;
    uint32_t index_bytes;
    /* counts of samples */
    struct vk_count { VkQueryPool pool; uint32_t query; uint64_t offset; struct vk_count *next; } *counts;
    bool counting;
    struct bn_vk_texture *copies[BN_COLORS];      /* of targets that shaders read */
    struct vk_used { struct vk_image *image; bool writes; struct vk_used *next; } *used;
};

static uint32_t mip(uint32_t n, uint32_t level) { return n >> level ? n >> level : 1; }

static void attach(struct bn_vk_encoder *e, VkRenderingAttachmentInfo *i, const struct bn_vk_attachment *a, VkFormat *format, int kind) {
    *i = (VkRenderingAttachmentInfo){.sType = VK_STRUCTURE_TYPE_RENDERING_ATTACHMENT_INFO, .imageLayout = VK_IMAGE_LAYOUT_GENERAL,
                                     .resolveImageLayout = VK_IMAGE_LAYOUT_GENERAL};
    struct bn_vk_texture *t = a->texture;
    if (!t || !t->image) return;
    bool solid = t->type == BN_TEX_3D;
    uint32_t layers = e->rendering.layerCount;
    i->imageView = bn_vk_target(t, a->level, solid ? a->plane : a->slice, layers);
    if (!i->imageView) return;
    *format = t->format->format;
    e->key.samples = (uint8_t)t->image->samples;
    i->loadOp = a->load == 2 ? VK_ATTACHMENT_LOAD_OP_CLEAR : a->load == 1 ? VK_ATTACHMENT_LOAD_OP_LOAD : VK_ATTACHMENT_LOAD_OP_DONT_CARE;
    i->storeOp = a->store == 0 || a->store == 2 ? VK_ATTACHMENT_STORE_OP_DONT_CARE : VK_ATTACHMENT_STORE_OP_STORE;
    if (kind == 0) memcpy(&i->clearValue.color, a->clear, sizeof a->clear);
    else if (kind == 1) memcpy(&i->clearValue.depthStencil.depth, a->clear, 4);
    else i->clearValue.depthStencil.stencil = a->clear[0];
    struct bn_vk_texture *to = a->resolve;
    if (to && to->image && a->store >= 2 && t->image->samples > 1) {
        i->resolveImageView = bn_vk_target(to, a->resolve_level, to->type == BN_TEX_3D ? a->resolve_plane : a->resolve_slice, layers);
        const struct bn_format *f = bitten_metal_format(t->pixel_format);
        if (i->resolveImageView) i->resolveMode = kind || (f && (f->flags & BN_INTEGER)) ? VK_RESOLVE_MODE_SAMPLE_ZERO_BIT : VK_RESOLVE_MODE_AVERAGE_BIT;
        bitten_vulkan_use(e, to, true);
    }
    bitten_vulkan_use(e, t, true);
}
static void rendering_begin(struct bn_vk_encoder *e) {
    bn_vk_everything(e->r->buffer);
    vk.CmdBeginRendering(e->r->buffer, &e->rendering);
}
static void pass_begin(struct bn_vk_encoder *e, const struct bn_vk_pass *p) {
    e->draws = true;
    e->pass = *p;
    e->key.samples = 1;
    e->rendering = (VkRenderingInfo){
        .sType = VK_STRUCTURE_TYPE_RENDERING_INFO, .renderArea = {{0, 0}, {p->width, p->height}}, .layerCount = p->layers ? p->layers : 1,
        .colorAttachmentCount = BN_COLORS, .pColorAttachments = e->color, .pDepthAttachment = &e->depth, .pStencilAttachment = &e->stencil,
    };
    for (int i = 0; i < BN_COLORS; i++) attach(e, &e->color[i], &p->color[i], &e->key.color[i], 0);
    attach(e, &e->depth, &p->depth, &e->key.depth, 1);
    attach(e, &e->stencil, &p->stencil, &e->key.stencil, 2);
    if (e->depth.imageView && e->stencil.imageView && e->depth.imageView != e->stencil.imageView) {
        /* Vulkan has them in one image. A stencil of its own is dropped, as no format of Metal's keeps it apart. */
        if (p->depth.texture->image == p->stencil.texture->image) e->stencil.imageView = e->depth.imageView;
        else e->stencil.imageView = VK_NULL_HANDLE, e->key.stencil = VK_FORMAT_UNDEFINED;
    }
    rendering_begin(e);
}
struct bn_vk_encoder *bitten_vulkan_encoder(struct bn_vk_commands *c, const struct bn_vk_pass *pass, bool apart) {
    struct bn_vk_encoder *e = calloc(1, sizeof *e);
    if (!e) return NULL;
    pthread_mutex_lock(&vk.lock);
    if (vk.shared) e->early = append(c);
    struct vk_recorder *last = c->batch->signals || e->early ? NULL : c->batch->last;
    e->r = last && !last->busy ? last : append(c);
    if (e->r) e->r->busy = true;
    pthread_mutex_unlock(&vk.lock);
    if (!e->r) return free(e), NULL;
    e->apart = apart;
    if (pass) pass_begin(e, pass);
    else bn_vk_everything(e->r->buffer);
    return e;
}
DX_EXPORT("_bitten_vulkan_encoder", bitten_vulkan_encoder);

static void count_end(struct bn_vk_encoder *e) {
    if (e->counting) vk.CmdEndQuery(e->r->buffer, e->counts->pool, e->counts->query);
    e->counting = false;
}
void bitten_vulkan_encoder_end(struct bn_vk_encoder *e) {
    if (!e) return;
    VkCommandBuffer b = e->r->buffer;
    if (e->draws) {
        count_end(e);
        vk.CmdEndRendering(b);
        if (e->counts) bn_vk_everything(b);
        for (struct vk_count *c = e->counts, *next; c; c = next) {
            next = c->next;
            struct vk_chunk *k = bn_vk_find(e->pass.visible);
            if (k && c->offset + 8 <= e->pass.visible_size)
                vk.CmdCopyQueryPoolResults(b, c->pool, c->query, 1, k->buffer, e->pass.visible - k->address + c->offset, 8, VK_QUERY_RESULT_64_BIT | VK_QUERY_RESULT_WAIT_BIT);
            free(c);
        }
    }
    for (struct vk_used *u = e->used, *next; u; u = next) {
        next = u->next;
        if (u->writes) bn_vk_to_memory(b, u->image);
        free(u);
    }
    for (int i = 0; i < BN_COLORS; i++) bitten_vulkan_texture_free(e->copies[i]);
    e->r->busy = false;
    free(e);
}
DX_EXPORT("_bitten_vulkan_encoder_end", bitten_vulkan_encoder_end);
void bitten_vulkan_use(struct bn_vk_encoder *e, struct bn_vk_texture *t, bool writes) {
    if (!e || !t || !t->image || !t->image->buffer || !e->early) return;
    struct vk_used *u = e->used;
    while (u && u->image != t->image) u = u->next;
    if (!u) {
        if (!(u = malloc(sizeof *u))) return;
        *u = (struct vk_used){t->image, false, e->used};
        e->used = u;
        bn_vk_from_memory(e->early->buffer, t->image);
    }
    u->writes |= writes;
}
DX_EXPORT("_bitten_vulkan_use", bitten_vulkan_use);

/* Copies of the targets that a fragment function reads. */
static void copy_targets(struct bn_vk_encoder *e, uint32_t which) {
    for (int i = 0; i < BN_COLORS; i++) {
        const struct bn_vk_attachment *a = &e->pass.color[i];
        if (!(which >> i & 1) || !e->color[i].imageView || a->texture->image->samples > 1) continue;
        struct bn_vk_texture *t = a->texture;
        struct bn_vk_texture_desc d = {.type = BN_TEX_2D, .format = t->pixel_format, .width = e->pass.width, .height = e->pass.height, .depth = 1, .layers = 1,
                                       .levels = 1, .samples = 1, .usage = 1, .swizzle = {2, 3, 4, 5}};
        if (!e->copies[i]) e->copies[i] = bitten_vulkan_texture(&d);
        if (!e->copies[i]) continue;
        const bool solid = t->type == BN_TEX_3D;
        VkImageCopy c = {
            .srcSubresource = {VK_IMAGE_ASPECT_COLOR_BIT, t->level + a->level, solid ? 0 : t->slice + a->slice, 1}, .srcOffset = {0, 0, solid ? (int32_t)a->plane : 0},
            .dstSubresource = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1}, .extent = {d.width, d.height, 1},
        };
        vk.CmdCopyImage(e->r->buffer, t->image->image, VK_IMAGE_LAYOUT_GENERAL, e->copies[i]->image->image, VK_IMAGE_LAYOUT_GENERAL, 1, &c);
        const uint32_t place = e->copies[i]->place;
        vk.CmdPushConstants(e->r->buffer, vk.layout, VK_SHADER_STAGE_ALL, 4 * (BN_PUSH_TARGETS + (uint32_t)i), 4, &place);
    }
}
/* What was recorded is seen by what follows. A pass is left, and taken up again. */
static void pause_pass(struct bn_vk_encoder *e, uint32_t targets);
void bitten_vulkan_barrier(struct bn_vk_encoder *e) {
    if (!e) return;
    if (!e->draws) {
        bn_vk_everything(e->r->buffer);
        e->dirty = false;
        return;
    }
    pause_pass(e, 0);
}
DX_EXPORT("_bitten_vulkan_barrier", bitten_vulkan_barrier);
static void pause_pass(struct bn_vk_encoder *e, uint32_t targets) {
    bool counted = e->counting;
    uint64_t offset = counted ? e->counts->offset : 0;
    count_end(e);
    vk.CmdEndRendering(e->r->buffer);
    for (int i = 0; i < BN_COLORS + 2; i++) {
        VkRenderingAttachmentInfo *a = i < BN_COLORS ? &e->color[i] : i == BN_COLORS ? &e->depth : &e->stencil;
        a->loadOp = VK_ATTACHMENT_LOAD_OP_LOAD;
    }
    if (targets) {
        bn_vk_everything(e->r->buffer);
        copy_targets(e, targets);
    }
    rendering_begin(e);
    if (counted) bitten_vulkan_visibility(e, 2, offset);
}

void *bitten_vulkan_scratch(struct bn_vk_encoder *e, size_t size, uint64_t *address) { return e ? bn_vk_scratch(e->r, size, address) : NULL; }
DX_EXPORT("_bitten_vulkan_scratch", bitten_vulkan_scratch);

/* The chunk an address is in. A buffer lives until this encoder's work is done, so those found stay. */
static struct vk_chunk *chunk_at(struct bn_vk_encoder *e, uint64_t address) {
    for (int i = 0; i < 4; i++) {
        struct vk_chunk *c = e->chunks[i];
        if (c && address >= c->address && address - c->address < c->size) return c;
    }
    struct vk_chunk *c = address ? bn_vk_find(address) : NULL;
    if (c) {
        memmove(e->chunks + 1, e->chunks, 3 * sizeof *e->chunks);
        e->chunks[0] = c;
    }
    return c;
}

/* Where the shader finds its arguments: a copy, made again when they have changed. */
static uint64_t arguments(struct bn_vk_encoder *e, int stage, const struct bn_args *a) {
    if (!e->stages[stage].set || memcmp(&e->stages[stage].args, a, sizeof *a)) {
        uint64_t address = 0;
        void *copy = bn_vk_scratch(e->r, sizeof *a, &address);
        if (copy) memcpy(copy, a, sizeof *a);
        e->stages[stage].args = *a;
        e->stages[stage].address = address;
        e->stages[stage].set = true;
    }
    return e->stages[stage].address;
}
static void push(struct bn_vk_encoder *e, uint32_t from, uint32_t n, const uint32_t *words) {
    memcpy(e->push + from, words, 4 * n);
    vk.CmdPushConstants(e->r->buffer, vk.layout, VK_SHADER_STAGE_ALL, 4 * from, 4 * n, words);
}

/* ---- drawing ---- */

void bitten_vulkan_visibility(struct bn_vk_encoder *e, uint32_t mode, uint64_t offset) {
    if (!e || !e->draws) return;
    count_end(e);
    if (!mode || !e->pass.visible) return;
    struct vk_queries *q = e->r->queries;
    if (!q || q->used == QUERIES) {
        if (q) e->r->queries = q->next, q->next = e->r->old_queries, e->r->old_queries = q;
        if (!(q = e->r->queries)) {
            VkQueryPoolCreateInfo i = {.sType = VK_STRUCTURE_TYPE_QUERY_POOL_CREATE_INFO, .queryType = VK_QUERY_TYPE_OCCLUSION, .queryCount = QUERIES};
            if (!(q = calloc(1, sizeof *q))) return;
            if (!VK_CHECK(vk.CreateQueryPool(vk.device, &i, NULL, &q->pool))) {
                free(q);
                return;
            }
            vk.ResetQueryPool(vk.device, q->pool, 0, QUERIES);
            e->r->queries = q;
        }
    }
    struct vk_count *c = malloc(sizeof *c);
    if (!c) return;
    *c = (struct vk_count){q->pool, q->used++, offset, e->counts};
    e->counts = c;
    e->counting = true;
    vk.CmdBeginQuery(e->r->buffer, c->pool, c->query, mode == 2 && vk.precise ? VK_QUERY_CONTROL_PRECISE_BIT : 0);
}
DX_EXPORT("_bitten_vulkan_visibility", bitten_vulkan_visibility);

static void stencil(VkCommandBuffer b, VkStencilFaceFlags face, const struct bn_stencil *s) {
    /* MTLStencilOperation: keep, zero, replace, increment and decrement clamped, invert, increment and decrement wrapped */
    vk.CmdSetStencilOp(b, face, (VkStencilOp)s->fail, (VkStencilOp)s->pass, (VkStencilOp)s->depth_fail, (VkCompareOp)s->compare);
    vk.CmdSetStencilCompareMask(b, face, s->read_mask);
    vk.CmdSetStencilWriteMask(b, face, s->write_mask);
    vk.CmdSetStencilReference(b, face, s->reference);
}
static void state(struct bn_vk_encoder *e, const struct bn_draw *d) {
    VkCommandBuffer b = e->r->buffer;
    const struct bn_draw *o = &e->last;
    bool all = !e->set;
#define CHANGED(field) (all || memcmp(&d->field, &o->field, sizeof d->field))
    if (CHANGED(viewport_count) || CHANGED(viewports) || CHANGED(scissor_count) || CHANGED(scissors)) {
        /* Metal's y goes up in clip space and its rows go down: the viewport is upside down */
        uint32_t n = vk.multi_viewport ? d->viewport_count > d->scissor_count ? d->viewport_count : d->scissor_count : 1;
        if (!n) n = 1;
        VkViewport v[16];
        VkRect2D s[16];
        for (uint32_t i = 0; i < n; i++) {
            const struct bn_viewport *p = &d->viewports[i < d->viewport_count ? i : 0];
            v[i] = (VkViewport){(float)p->x, (float)(p->y + p->height), (float)p->width, (float)-p->height, (float)p->near, (float)p->far};
            if (v[i].width <= 0) v[i].width = 1;
            s[i] = (VkRect2D){{0, 0}, {d->width, d->height}};
            if (i >= d->scissor_count) continue;
            const struct bn_scissor *q = &d->scissors[i];
            uint64_t x = q->x < d->width ? q->x : d->width, y = q->y < d->height ? q->y : d->height;
            s[i].offset = (VkOffset2D){(int32_t)x, (int32_t)y};
            s[i].extent.width = (uint32_t)(q->width < d->width - x ? q->width : d->width - x);
            s[i].extent.height = (uint32_t)(q->height < d->height - y ? q->height : d->height - y);
        }
        vk.CmdSetViewportWithCount(b, n, v);
        vk.CmdSetScissorWithCount(b, n, s);
    }
    if (CHANGED(cull)) vk.CmdSetCullMode(b, d->cull);
    if (CHANGED(winding)) vk.CmdSetFrontFace(b, d->winding ? VK_FRONT_FACE_COUNTER_CLOCKWISE : VK_FRONT_FACE_CLOCKWISE);
    if (CHANGED(depth_compare) || CHANGED(depth_write)) {
        vk.CmdSetDepthTestEnable(b, d->depth_compare != 7 || d->depth_write);
        vk.CmdSetDepthWriteEnable(b, d->depth_write);
        vk.CmdSetDepthCompareOp(b, (VkCompareOp)d->depth_compare);
    }
    if (CHANGED(stencil_test)) vk.CmdSetStencilTestEnable(b, d->stencil_test);
    if (CHANGED(front)) stencil(b, VK_STENCIL_FACE_FRONT_BIT, &d->front);
    if (CHANGED(back)) stencil(b, VK_STENCIL_FACE_BACK_BIT, &d->back);
    if (CHANGED(depth_bias) || CHANGED(slope_bias) || CHANGED(bias_clamp)) {
        vk.CmdSetDepthBiasEnable(b, d->depth_bias != 0 || d->slope_bias != 0);
        vk.CmdSetDepthBias(b, d->depth_bias, d->bias_clamp, d->slope_bias);
    }
    if (CHANGED(blend_color)) vk.CmdSetBlendConstants(b, d->blend_color);
    if (CHANGED(primitive)) {
        static const VkPrimitiveTopology t[5] = {
            VK_PRIMITIVE_TOPOLOGY_POINT_LIST, VK_PRIMITIVE_TOPOLOGY_LINE_LIST, VK_PRIMITIVE_TOPOLOGY_LINE_STRIP, VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST,
            VK_PRIMITIVE_TOPOLOGY_TRIANGLE_STRIP,
        };
        vk.CmdSetPrimitiveTopology(b, t[d->primitive]);
        vk.CmdSetPrimitiveRestartEnable(b, d->primitive == 2 || d->primitive == 4);
    }
#undef CHANGED
    e->last = *d;
    e->set = true;
}
static bool vertices(struct bn_vk_encoder *e, const struct bn_vk_pipeline *p, const struct bn_args *a) {
    for (uint32_t i = 0; i < p->buffer_count; i++) {
        uint32_t from = p->buffers[i];
        uint64_t at = from < BN_BUFFERS ? (uint64_t)(uintptr_t)a->buffers[from] : 0;
        struct vk_chunk *c = chunk_at(e, at);
        if (!c) c = chunk_at(e, at = vk.nowhere->address);
        if (!c) return false;
        uint64_t offset = at - c->address;
        if (e->bound[i].buffer == c->buffer && e->bound[i].offset == offset) continue;
        e->bound[i].buffer = c->buffer;
        e->bound[i].offset = offset;
        vk.CmdBindVertexBuffers(e->r->buffer, i, 1, &c->buffer, &offset);
    }
    return true;
}
void bitten_vulkan_draw(struct bn_vk_encoder *e, const struct bn_draw *d, const struct bn_vk_draw *v) {
    if (!e || !e->draws || !v->pipeline || d->primitive > 4) return;
    VkCommandBuffer b = e->r->buffer;
    struct vk_key key = e->key;
    key.topology = d->primitive == 0 ? 0 : d->primitive < 3 ? 1 : 2;
    key.lines = d->lines && vk.lines;
    key.clamp = d->depth_clamp && vk.clamp;
    VkPipeline p = bn_vk_render_variant(v->pipeline, &key);
    if (!p || !vertices(e, v->pipeline, d->vertex)) return;
    const struct bn_shader *f = v->pipeline->pipe.fragment;
    if (f && f->desc.reads_color) pause_pass(e, f->desc.reads_color);
    if (p != e->pipeline) vk.CmdBindPipeline(b, VK_PIPELINE_BIND_POINT_GRAPHICS, e->pipeline = p);
    state(e, d);
    uint64_t at[2] = {arguments(e, 0, d->vertex), arguments(e, 1, d->fragment)};
    if (memcmp(e->push, at, sizeof at)) push(e, BN_PUSH_ARGS, 4, (const uint32_t *)at);
    struct vk_chunk *from = v->indirect ? chunk_at(e, v->indirect) : NULL;
    if (!v->indices) {
        if (from) vk.CmdDrawIndirect(b, from->buffer, v->indirect - from->address, 1, 0);
        else if (!v->indirect) vk.CmdDraw(b, d->count, d->instances, d->start, d->base_instance);
        return;
    }
    struct vk_chunk *c = chunk_at(e, v->indices);
    if (!c) return;
    uint64_t offset = v->indices - c->address;
    if (e->index.buffer != c->buffer || e->index.offset != offset || e->index_bytes != d->index_bytes) {
        vk.CmdBindIndexBuffer(b, c->buffer, offset, d->index_bytes == 2 ? VK_INDEX_TYPE_UINT16 : VK_INDEX_TYPE_UINT32);
        e->index.buffer = c->buffer;
        e->index.offset = offset;
        e->index_bytes = d->index_bytes;
    }
    if (from) vk.CmdDrawIndexedIndirect(b, from->buffer, v->indirect - from->address, 1, 0);
    else if (!v->indirect) vk.CmdDrawIndexed(b, d->count, d->instances, 0, d->base_vertex, d->base_instance);
}
DX_EXPORT("_bitten_vulkan_draw", bitten_vulkan_draw);

/* ---- computing ---- */

/* What is to be recorded has to wait for what was. */
static void after(struct bn_vk_encoder *e) {
    if (e->dirty && !e->apart) bn_vk_everything(e->r->buffer);
    e->dirty = true;
}
void bitten_vulkan_dispatch(struct bn_vk_encoder *e, struct bn_vk_pipeline *p, const struct bn_dispatch *d, uint64_t indirect) {
    if (!e || e->draws || !p || !d->group[0] || !d->group[1] || !d->group[2]) return;
    VkCommandBuffer b = e->r->buffer;
    uint32_t words[BN_PUSH_WORDS] = {0}, whole[3];
    uint64_t at = arguments(e, 0, d->args);
    memcpy(words, &at, 8);
    for (int i = 0; i < 3; i++) {
        whole[i] = d->grid[i] / d->group[i];
        words[BN_PUSH_GROUP_SIZE + i] = d->group[i];
        words[BN_PUSH_GROUPS + i] = whole[i] + (d->grid[i] % d->group[i] != 0);
        words[BN_PUSH_GRID_SIZE + i] = d->grid[i];
    }
    after(e);
    if (indirect) {
        struct vk_chunk *c = chunk_at(e, indirect);
        VkPipeline q = c ? bn_vk_compute_variant(p, d->group, d->threadgroup_bytes) : VK_NULL_HANDLE;
        if (!q) return;
        push(e, 0, BN_PUSH_WORDS, words);
        vk.CmdBindPipeline(b, VK_PIPELINE_BIND_POINT_COMPUTE, q);
        vk.CmdDispatchIndirect(b, c->buffer, indirect - c->address);
        return;
    }
    /* The groups at the far edges are smaller: each axis has its whole groups, then a part of one. */
    for (int part = 0; part < 8; part++) {
        uint32_t size[3], n[3], first[3];
        bool any = true;
        for (int i = 0; i < 3; i++) {
            bool edge = part >> i & 1;
            size[i] = edge ? d->grid[i] % d->group[i] : d->group[i];
            n[i] = edge ? size[i] != 0 : whole[i];
            first[i] = edge ? whole[i] : 0;
            any &= n[i] != 0;
        }
        VkPipeline q = any ? bn_vk_compute_variant(p, size, d->threadgroup_bytes) : VK_NULL_HANDLE;
        if (!q) continue;
        vk.CmdBindPipeline(b, VK_PIPELINE_BIND_POINT_COMPUTE, q);
        const uint32_t *most = vk.limits.maxComputeWorkGroupCount;
        for (uint32_t z = 0; z < n[2]; z += most[2] < n[2] - z ? most[2] : n[2] - z)
            for (uint32_t y = 0; y < n[1]; y += most[1] < n[1] - y ? most[1] : n[1] - y)
                for (uint32_t x = 0; x < n[0]; x += most[0] < n[0] - x ? most[0] : n[0] - x) {
                    words[BN_PUSH_BASE] = first[0] + x, words[BN_PUSH_BASE_Y] = first[1] + y, words[BN_PUSH_BASE_Z] = first[2] + z;
                    push(e, 0, BN_PUSH_WORDS, words);
                    vk.CmdDispatch(b, most[0] < n[0] - x ? most[0] : n[0] - x, most[1] < n[1] - y ? most[1] : n[1] - y, most[2] < n[2] - z ? most[2] : n[2] - z);
                }
    }
}
DX_EXPORT("_bitten_vulkan_dispatch", bitten_vulkan_dispatch);

/* ---- copies ---- */

void bitten_vulkan_copy(struct bn_vk_encoder *e, uint64_t from, uint64_t to, uint64_t size) {
    struct vk_chunk *a = e && size ? chunk_at(e, from) : NULL, *b = a ? chunk_at(e, to) : NULL;
    if (!b) return;
    after(e);
    VkBufferCopy c = {from - a->address, to - b->address, size};
    vk.CmdCopyBuffer(e->r->buffer, a->buffer, b->buffer, 1, &c);
}
DX_EXPORT("_bitten_vulkan_copy", bitten_vulkan_copy);
void bitten_vulkan_fill(struct bn_vk_encoder *e, uint64_t to, uint64_t size, uint8_t value) {
    struct vk_chunk *b = e && size ? chunk_at(e, to) : NULL;
    if (!b) return;
    after(e);
    /* Vulkan fills whole words: what is not is copied */
    uint64_t start = (to + 3) & ~3ull, end = (to + size) & ~3ull;
    if (end > start) vk.CmdFillBuffer(e->r->buffer, b->buffer, start - b->address, end - start, value * 0x01010101u);
    else start = end = to + size;
    for (int k = 0; k < 2; k++) {
        uint64_t at = k ? end : to, n = k ? to + size - end : start - to, address;
        void *bytes = n ? bn_vk_scratch(e->r, n, &address) : NULL;
        struct vk_chunk *a = bytes ? chunk_at(e, address) : NULL;
        if (!a) continue;
        memset(bytes, value, n);
        VkBufferCopy c = {address - a->address, at - b->address, n};
        vk.CmdCopyBuffer(e->r->buffer, a->buffer, b->buffer, 1, &c);
    }
}
DX_EXPORT("_bitten_vulkan_fill", bitten_vulkan_fill);

void bitten_vulkan_copy_texture(struct bn_vk_encoder *e, struct bn_vk_texture *from, uint32_t from_level, uint32_t from_slice, const uint32_t from_at[3],
                                const uint32_t size[3], struct bn_vk_texture *to, uint32_t level, uint32_t slice, const uint32_t at[3]) {
    if (!e || !from->image || !to->image || from_level >= from->levels || level >= to->levels || from_slice >= from->slices || slice >= to->slices) return;
    bitten_vulkan_use(e, from, false);
    bitten_vulkan_use(e, to, true);
    after(e);
    /* held to what both have */
    uint32_t n[3];
    const uint32_t a[3] = {mip(from->width, from_level), mip(from->height, from_level), mip(from->depth, from_level)};
    const uint32_t b[3] = {mip(to->width, level), mip(to->height, level), mip(to->depth, level)};
    for (int i = 0; i < 3; i++) {
        if (from_at[i] >= a[i] || at[i] >= b[i] || !size[i]) return;
        n[i] = size[i];
        if (n[i] > a[i] - from_at[i]) n[i] = a[i] - from_at[i];
        if (n[i] > b[i] - at[i]) n[i] = b[i] - at[i];
    }
    VkImageCopy c = {
        .srcSubresource = {from->format->aspects, from->level + from_level, from->slice + from_slice, 1}, .srcOffset = {(int32_t)from_at[0], (int32_t)from_at[1], (int32_t)from_at[2]},
        .dstSubresource = {to->format->aspects, to->level + level, to->slice + slice, 1}, .dstOffset = {(int32_t)at[0], (int32_t)at[1], (int32_t)at[2]},
        .extent = {n[0], n[1], n[2]},
    };
    if (from->format->aspects != to->format->aspects || from->image->samples != to->image->samples) return;
    vk.CmdCopyImage(e->r->buffer, from->image->image, VK_IMAGE_LAYOUT_GENERAL, to->image->image, VK_IMAGE_LAYOUT_GENERAL, 1, &c);
}
DX_EXPORT("_bitten_vulkan_copy_texture", bitten_vulkan_copy_texture);

void bitten_vulkan_copy_bytes(struct bn_vk_encoder *e, struct bn_vk_texture *t, uint32_t level, uint32_t slice, const uint32_t at[3], const uint32_t size[3],
                              uint64_t address, uint64_t row, uint64_t image, uint32_t options, bool out) {
    struct vk_chunk *c = e && t->image && level < t->levels && slice < t->slices ? chunk_at(e, address) : NULL;
    if (!c) return;
    uint32_t n[3];
    const uint32_t a[3] = {mip(t->width, level), mip(t->height, level), mip(t->depth, level)};
    for (int i = 0; i < 3; i++) {
        if (at[i] >= a[i] || !size[i]) return;
        n[i] = size[i] < a[i] - at[i] ? size[i] : a[i] - at[i];
    }
    bitten_vulkan_use(e, t, !out);
    after(e);
    VkImageAspectFlags aspect = bn_vk_copied_aspect(t, options);
    uint32_t bytes = aspect == VK_IMAGE_ASPECT_STENCIL_BIT ? 1 : t->format->bytes, block = t->format->block;
    VkBufferImageCopy k = {
        .bufferOffset = address - c->address, .bufferRowLength = (uint32_t)(row / bytes * block),
        .bufferImageHeight = row && n[2] > 1 ? (uint32_t)(image / row * block) : 0,
        .imageSubresource = {aspect, t->level + level, t->slice + slice, 1}, .imageOffset = {(int32_t)at[0], (int32_t)at[1], (int32_t)at[2]},
        .imageExtent = {n[0], n[1], n[2]},
    };
    if (k.bufferRowLength && k.bufferRowLength < n[0]) k.bufferRowLength = 0;
    if (out) vk.CmdCopyImageToBuffer(e->r->buffer, t->image->image, VK_IMAGE_LAYOUT_GENERAL, c->buffer, 1, &k);
    else vk.CmdCopyBufferToImage(e->r->buffer, c->buffer, t->image->image, VK_IMAGE_LAYOUT_GENERAL, 1, &k);
}
DX_EXPORT("_bitten_vulkan_copy_bytes", bitten_vulkan_copy_bytes);

void bitten_vulkan_mipmaps(struct bn_vk_encoder *e, struct bn_vk_texture *t) {
    if (!e || !t->image) return;
    bitten_vulkan_use(e, t, true);
    after(e);
    VkFormatProperties p;
    vk.GetPhysicalDeviceFormatProperties(vk.physical, t->image->made, &p);
    VkFilter how = p.optimalTilingFeatures & VK_FORMAT_FEATURE_SAMPLED_IMAGE_FILTER_LINEAR_BIT ? VK_FILTER_LINEAR : VK_FILTER_NEAREST;
    if (!(p.optimalTilingFeatures & VK_FORMAT_FEATURE_BLIT_DST_BIT)) return;
    for (uint32_t i = 1; i < t->levels; i++) {
        VkImageBlit b = {
            .srcSubresource = {t->format->aspects, t->level + i - 1, t->slice, t->slices},
            .srcOffsets[1] = {(int32_t)mip(t->width, i - 1), (int32_t)mip(t->height, i - 1), (int32_t)mip(t->depth, i - 1)},
            .dstSubresource = {t->format->aspects, t->level + i, t->slice, t->slices},
            .dstOffsets[1] = {(int32_t)mip(t->width, i), (int32_t)mip(t->height, i), (int32_t)mip(t->depth, i)},
        };
        vk.CmdBlitImage(e->r->buffer, t->image->image, VK_IMAGE_LAYOUT_GENERAL, t->image->image, VK_IMAGE_LAYOUT_GENERAL, 1, &b, how);
        bn_vk_everything(e->r->buffer);
    }
}
DX_EXPORT("_bitten_vulkan_mipmaps", bitten_vulkan_mipmaps);
