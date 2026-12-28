/* Pipelines: SPIR-V from translate.py with what is known by now.
 *
 * Vulkan wants to know more than Metal says when a pipeline is made, so
 * one has variants, made when first drawn or dispatched with. */
#include "vk.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "dx.h"

enum { CONSTANTS = 512 };
struct vk_stage {
    VkShaderModule module;
    uint32_t count, bytes;                               /* constants set; its own threadgroup memory */
    VkSpecializationMapEntry map[CONSTANTS];
    uint32_t values[CONSTANTS];
    uint32_t element, groups;                            /* of threadgroup memory: bytes; arguments that are such */
    struct { uint32_t constant, index; } group[BN_BUFFERS];
    uint32_t attributes;
    struct { uint32_t location; char kind; } attribute[BN_ATTRIBUTES];
};

/* ---- SPIR-V ---- */

enum { OP_TYPE_INT = 21, OP_TYPE_FLOAT = 22, OP_TYPE_VECTOR = 23, OP_TYPE_POINTER = 32, OP_VARIABLE = 59, OP_LOAD = 61, OP_ACCESS_CHAIN = 65,
       OP_DECORATE = 71, OP_BITCAST = 124, LOCATION = 30, INPUT = 1 };
#define EACH(w, words, n) for (uint32_t *w = (words) + 5; w < (words) + (n) && *w >> 16; w += *w >> 16)
#define OP(w) (*(w) & 0xffff)

/* The input at a location, and the word that says where it is. */
static uint32_t input_at(uint32_t *words, uint32_t n, uint32_t location, uint32_t **where) {
    EACH(d, words, n) {
        if (OP(d) != OP_DECORATE || d[2] != LOCATION || d[3] != location) continue;
        EACH(v, words, n)
            if (OP(v) == OP_VARIABLE && v[2] == d[1] && v[3] == INPUT) {
                *where = d + 3;
                return d[1];
            }
    }
    return 0;
}
static uint32_t type_of(uint32_t *words, uint32_t n, uint32_t op, uint32_t a, uint32_t b) {
    EACH(w, words, n)
        if (OP(w) == op && w[2] == a && (op == OP_TYPE_FLOAT || w[3] == b)) return w[1];
    return 0;
}
/* Give a vertex attribute another type: what a shader reads as a float may be a whole number in memory, whose bits it
 * gets. Room for more words is made here. */
static uint32_t *retyped(uint32_t *words, uint32_t *n, uint32_t location, char kind) {
    uint32_t *where, var = input_at(words, *n, location, &where), most = *n, old = 0, was = 0, parts = 1;
    if (!var) return words;
    uint32_t scalar = kind == 'f' ? type_of(words, *n, OP_TYPE_FLOAT, 32, 0) : type_of(words, *n, OP_TYPE_INT, 32, kind == 'i');
    EACH(w, words, *n) if (OP(w) == OP_VARIABLE && w[2] == var) old = w[1];
    EACH(w, words, *n) if (OP(w) == OP_TYPE_POINTER && w[1] == old) was = w[3];
    EACH(w, words, *n) if (OP(w) == OP_TYPE_VECTOR && w[1] == was) parts = w[3];
    uint32_t whole = parts > 1 ? type_of(words, *n, OP_TYPE_VECTOR, scalar, parts) : scalar;
    uint32_t one = type_of(words, *n, OP_TYPE_POINTER, INPUT, scalar), all = type_of(words, *n, OP_TYPE_POINTER, INPUT, whole);
    uint32_t *out = malloc((size_t)most * 2 * 4), at = 5, bound = words[3], *mine = calloc(bound, 4);
    if (!out || !mine || !scalar || !whole || !one || !all) return free(out), free(mine), words;
    memcpy(out, words, 20);
    if (parts == 1) mine[var] = 1;
    EACH(w, words, *n) {
        uint32_t size = *w >> 16, *o = out + at;
        memcpy(o, w, size * 4);
        at += size;
        if (OP(w) == OP_VARIABLE && w[2] == var) o[1] = all;
        else if (OP(w) == OP_ACCESS_CHAIN && w[3] == var) o[1] = one, mine[w[2]] = 1;
        else if (OP(w) == OP_LOAD && mine[w[3]]) {
            o[1] = scalar;
            o[2] = bound;
            const uint32_t back[4] = {4 << 16 | OP_BITCAST, w[1], w[2], bound++};
            memcpy(out + at, back, sizeof back);
            at += 4;
        }
    }
    out[3] = bound;
    *n = at;
    free(mine);
    free(words);
    return out;
}
static VkShaderModule module_of(const uint32_t *words, uint32_t n) {
    VkShaderModuleCreateInfo i = {.sType = VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO, .codeSize = (size_t)n * 4, .pCode = words};
    VkShaderModule m = VK_NULL_HANDLE;
    VK_CHECK(vk.CreateShaderModule(vk.device, &i, NULL, &m));
    return m;
}

/* ---- stages ---- */

static void constant(struct vk_stage *t, uint32_t id, uint32_t value) {
    if (t->count == CONSTANTS) return;
    t->map[t->count] = (VkSpecializationMapEntry){id, 4 * t->count, 4};
    t->values[t->count++] = value;
}
/* A stage from what translate.py wrote beside the shader. */
static struct vk_stage *stage_of(const struct bn_shader *s) {
    struct vk_stage *t = calloc(1, sizeof *t);
    if (!t) return NULL;
    for (const char *line = s->notes; line && *line; line = strchr(line, '\n'), line += line != NULL) {
        char name[128], kind;
        unsigned id, a, b;
        unsigned long long word;
        if (sscanf(line, "constant %u bn_c_%127s %u %u", &id, name, &a, &b) == 4) {
            const struct bn_global *g = s->globals;
            while (g->name && strcmp(g->name, name)) g++;
            uint32_t v = 0;
            if (g->name && a + b <= g->size && b <= 4) memcpy(&v, (const uint8_t *)g->value + a, b);
            constant(t, id, v);
        } else if (sscanf(line, "sampler %u %llx", &id, &word) == 2) {
            constant(t, id, (uint32_t)bitten_vulkan_sampler(word));
        } else if (sscanf(line, "threadgroup_at %u %u", &id, &a) == 2) {
            if (t->groups < BN_BUFFERS && a < BN_BUFFERS) t->group[t->groups].constant = id, t->group[t->groups++].index = a;
        } else if (sscanf(line, "threadgroup %u %u", &a, &b) == 2) {
            t->element = a;
            t->bytes = b;
        } else if (sscanf(line, "attribute %u %u %c", &id, &a, &kind) == 3 && t->attributes < BN_ATTRIBUTES) {
            t->attribute[t->attributes].location = id;
            t->attribute[t->attributes++].kind = kind;
        }
    }
    return t;
}
static void stage_free(struct vk_stage *t) {
    if (t && t->module) vk.DestroyShaderModule(vk.device, t->module, NULL);
    free(t);
}

/* ---- vertex attributes ---- */

struct vertex_format { VkFormat format, wider; char kind; };     /* `wider` for a device without the first */
static struct vertex_format vertex_format(uint32_t f) {
#define THREE(a, b, c, kind) {VK_FORMAT_##a, 0, kind}, {VK_FORMAT_##b, VK_FORMAT_##c, kind}, {VK_FORMAT_##c, 0, kind}
    static const struct vertex_format formats[] = {      /* MTLVertexFormat */
        [1] = THREE(R8G8_UINT, R8G8B8_UINT, R8G8B8A8_UINT, 'u'), THREE(R8G8_SINT, R8G8B8_SINT, R8G8B8A8_SINT, 'i'),
        THREE(R8G8_UNORM, R8G8B8_UNORM, R8G8B8A8_UNORM, 'f'), THREE(R8G8_SNORM, R8G8B8_SNORM, R8G8B8A8_SNORM, 'f'),
        THREE(R16G16_UINT, R16G16B16_UINT, R16G16B16A16_UINT, 'u'), THREE(R16G16_SINT, R16G16B16_SINT, R16G16B16A16_SINT, 'i'),
        THREE(R16G16_UNORM, R16G16B16_UNORM, R16G16B16A16_UNORM, 'f'), THREE(R16G16_SNORM, R16G16B16_SNORM, R16G16B16A16_SNORM, 'f'),
        THREE(R16G16_SFLOAT, R16G16B16_SFLOAT, R16G16B16A16_SFLOAT, 'f'),
        {VK_FORMAT_R32_SFLOAT, 0, 'f'}, THREE(R32G32_SFLOAT, R32G32B32_SFLOAT, R32G32B32A32_SFLOAT, 'f'),
        {VK_FORMAT_R32_SINT, 0, 'i'}, THREE(R32G32_SINT, R32G32B32_SINT, R32G32B32A32_SINT, 'i'),
        {VK_FORMAT_R32_UINT, 0, 'u'}, THREE(R32G32_UINT, R32G32B32_UINT, R32G32B32A32_UINT, 'u'),
        {VK_FORMAT_A2B10G10R10_SNORM_PACK32, 0, 'f'}, {VK_FORMAT_A2B10G10R10_UNORM_PACK32, 0, 'f'}, {VK_FORMAT_B8G8R8A8_UNORM, 0, 'f'},
        [45] = {VK_FORMAT_R8_UINT, 0, 'u'}, {VK_FORMAT_R8_SINT, 0, 'i'}, {VK_FORMAT_R8_UNORM, 0, 'f'}, {VK_FORMAT_R8_SNORM, 0, 'f'}, {VK_FORMAT_R16_UINT, 0, 'u'},
        {VK_FORMAT_R16_SINT, 0, 'i'}, {VK_FORMAT_R16_UNORM, 0, 'f'}, {VK_FORMAT_R16_SNORM, 0, 'f'}, {VK_FORMAT_R16_SFLOAT, 0, 'f'},
        {VK_FORMAT_B10G11R11_UFLOAT_PACK32, 0, 'f'}, {VK_FORMAT_E5B9G9R9_UFLOAT_PACK32, 0, 'f'},
    };
#undef THREE
    struct vertex_format r = f < sizeof formats / sizeof formats[0] && formats[f].format ? formats[f] : formats[31];
    if (r.wider) {
        VkFormatProperties p;
        vk.GetPhysicalDeviceFormatProperties(vk.physical, r.format, &p);
        if (!(p.bufferFeatures & VK_FORMAT_FEATURE_VERTEX_BUFFER_BIT)) r.format = r.wider;
    }
    return r;
}
/* Where the vertex function's attributes are, and the words of the shader with their types. */
static uint32_t *lay_out(struct bn_vk_pipeline *p, struct vk_stage *t, uint32_t *words, uint32_t *n) {
    int32_t binding[BN_BUFFERS + 1];
    memset(binding, 0xff, sizeof binding);
    for (uint32_t i = 0; i < t->attributes; i++) {
        uint32_t at = t->attribute[i].location, b = at < BN_ATTRIBUTES && p->pipe.attributes[at].used ? p->pipe.attributes[at].buffer : BN_BUFFERS, offset = 0;
        char kind = t->attribute[i].kind;
        VkFormat format = kind == 'f' ? VK_FORMAT_R32G32B32A32_SFLOAT : kind == 'i' ? VK_FORMAT_R32G32B32A32_SINT : VK_FORMAT_R32G32B32A32_UINT;
        if (b < BN_BUFFERS) {
            struct vertex_format f = vertex_format(p->pipe.attributes[at].format);
            format = f.format;
            offset = p->pipe.attributes[at].offset;
            if (f.kind != kind) words = retyped(words, n, at, f.kind);
        }
        if (binding[b] < 0) {
            uint32_t k = p->buffer_count++;
            binding[b] = (int32_t)k;
            p->buffers[k] = b;
            const uint32_t step = b < BN_BUFFERS ? p->pipe.layouts[b].step : 0, rate = b < BN_BUFFERS ? p->pipe.layouts[b].rate : 0;
            p->bindings[k] = (VkVertexInputBindingDescription){
                k, step == 0 || (step == 2 && !rate) ? 0 : p->pipe.layouts[b].stride, step == 2 && rate ? VK_VERTEX_INPUT_RATE_INSTANCE : VK_VERTEX_INPUT_RATE_VERTEX};
            if (step == 2 && rate > 1 && vk.divisor) p->divisors[p->divisor_count++] = (VkVertexInputBindingDivisorDescriptionEXT){k, rate};
        }
        p->attributes[p->attribute_count++] = (VkVertexInputAttributeDescription){at, (uint32_t)binding[b], format, offset};
    }
    return words;
}

/* ---- pipelines ---- */

static uint32_t *copied(const struct bn_shader *s, uint32_t *n) {
    uint32_t *w = malloc((size_t)s->word_count * 4);
    if (w) memcpy(w, s->words, (size_t)s->word_count * 4);
    *n = s->word_count;
    return w;
}
struct bn_vk_pipeline *bitten_vulkan_render_pipeline(const struct bn_pipeline *pipe, const struct bn_vk_formats *f, char *why, size_t whylen) {
    struct bn_vk_pipeline *p = calloc(1, sizeof *p);
    if (!p) return NULL;
    pthread_mutex_init(&p->lock, NULL);
    p->pipe = *pipe;
    const struct bn_shader *v = pipe->vertex, *g = pipe->fragment;
    if (g && g->desc.writes_stencil && !vk.info.stencil_export) return snprintf(why, whylen, "the device cannot write stencil values"), free(p), NULL;
    uint32_t n;
    uint32_t *words = copied(v, &n);
    p->stages[0] = words ? stage_of(v) : NULL;
    if (!p->stages[0]) return free(words), free(p), NULL;
    words = lay_out(p, p->stages[0], words, &n);
    p->stages[0]->module = module_of(words, n);
    free(words);
    if (g) {
        /* the fragment's inputs are where the vertex's outputs of their names are */
        words = copied(g, &n);
        p->stages[1] = words ? stage_of(g) : NULL;
        uint32_t *where[64];
        for (int i = 0; words && i < g->desc.varying_count; i++)
            if (!input_at(words, n, (uint32_t)i, &where[i])) where[i] = NULL;
        for (int i = 0; words && i < g->desc.varying_count; i++)
            for (int k = 0; k < v->desc.varying_count; k++)
                if (where[i] && !strcmp(v->desc.varyings[k].name, g->desc.varyings[i].name)) *where[i] = (uint32_t)k;
        bool primitive;
        if (words && !vk.barycentric && bn_vk_takes_corners(words, &n, (uint32_t)v->desc.varying_count, &primitive)) {
            uint32_t size, *corners = bn_vk_corners(v, primitive, (uint32_t)v->desc.varying_count, &size);
            if (corners) p->corners = module_of(corners, size);
            free(corners);
        }
        if (p->stages[1]) p->stages[1]->module = module_of(words, n);
        free(words);
    }
    bool ok = p->stages[0]->module && (!g || (p->stages[1] && p->stages[1]->module));
    /* the likely variant now, so that the first draw does not wait for it, and errors are known */
    struct vk_key key = {.topology = 2, .samples = (uint8_t)(f->samples ? f->samples : 1)};
    for (int i = 0; i < BN_COLORS; i++) key.color[i] = bn_vk_format(f->color[i]) ? bn_vk_format(f->color[i])->format : VK_FORMAT_UNDEFINED;
    if (bn_vk_format(f->depth)) key.depth = bn_vk_format(f->depth)->format;
    if (bn_vk_format(f->stencil)) key.stencil = bn_vk_format(f->stencil)->format;
    if (!ok || !bn_vk_render_variant(p, &key)) {
        snprintf(why, whylen, "the driver does not take the pipeline");
        bitten_vulkan_pipeline_free(p);
        return NULL;
    }
    return p;
}
DX_EXPORT("_bitten_vulkan_render_pipeline", bitten_vulkan_render_pipeline);
struct bn_vk_pipeline *bitten_vulkan_compute_pipeline(const struct bn_shader *s, char *why, size_t whylen) {
    struct bn_vk_pipeline *p = calloc(1, sizeof *p);
    if (!p) return NULL;
    pthread_mutex_init(&p->lock, NULL);
    p->stages[0] = stage_of(s);
    if (p->stages[0]) p->stages[0]->module = module_of(s->words, s->word_count);
    if (!p->stages[0] || !p->stages[0]->module) {
        snprintf(why, whylen, "the driver does not take the shader");
        bitten_vulkan_pipeline_free(p);
        return NULL;
    }
    return p;
}
DX_EXPORT("_bitten_vulkan_compute_pipeline", bitten_vulkan_compute_pipeline);

static void pipeline_destroy(void *what) {
    struct bn_vk_pipeline *p = what;
    for (struct vk_variant *v = p->variants, *next; v; v = next) {
        next = v->next;
        if (v->pipeline) vk.DestroyPipeline(vk.device, v->pipeline, NULL);
        free(v);
    }
    stage_free(p->stages[0]);
    stage_free(p->stages[1]);
    if (p->corners) vk.DestroyShaderModule(vk.device, p->corners, NULL);
    pthread_mutex_destroy(&p->lock);
    free(p);
}
void bitten_vulkan_pipeline_free(struct bn_vk_pipeline *p) {
    if (!p) return;
    pthread_mutex_lock(&vk.lock);
    bn_vk_retire(pipeline_destroy, p);
    bn_vk_collect();
    pthread_mutex_unlock(&vk.lock);
}
DX_EXPORT("_bitten_vulkan_pipeline_free", bitten_vulkan_pipeline_free);

/* ---- variants ---- */

static VkSpecializationInfo specialization(const struct vk_stage *t) {
    return (VkSpecializationInfo){t->count, t->map, 4 * (size_t)t->count, t->values};
}
static VkPipeline render_variant(const struct bn_vk_pipeline *p, const struct vk_key *k) {
    const struct bn_pipeline *pipe = &p->pipe;
    VkPipelineShaderStageCreateInfo stages[3] = {0};
    VkSpecializationInfo special[2];
    uint32_t count = 0;
    for (int i = 0; i < 2; i++) {
        if (!p->stages[i] || (i && !pipe->rasterizes)) continue;
        special[i] = specialization(p->stages[i]);
        stages[count++] = (VkPipelineShaderStageCreateInfo){
            .sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, .stage = i ? VK_SHADER_STAGE_FRAGMENT_BIT : VK_SHADER_STAGE_VERTEX_BIT,
            .module = p->stages[i]->module, .pName = "main", .pSpecializationInfo = &special[i],
        };
    }
    if (p->corners && pipe->rasterizes && k->topology == 2)
        stages[count++] = (VkPipelineShaderStageCreateInfo){
            .sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, .stage = VK_SHADER_STAGE_GEOMETRY_BIT, .module = p->corners, .pName = "main",
        };
    VkPipelineVertexInputDivisorStateCreateInfoEXT divisors = {
        .sType = VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_DIVISOR_STATE_CREATE_INFO_EXT, .vertexBindingDivisorCount = p->divisor_count, .pVertexBindingDivisors = p->divisors,
    };
    VkPipelineVertexInputStateCreateInfo input = {
        .sType = VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO, .pNext = p->divisor_count ? &divisors : NULL,
        .vertexBindingDescriptionCount = p->buffer_count, .pVertexBindingDescriptions = p->bindings,
        .vertexAttributeDescriptionCount = p->attribute_count, .pVertexAttributeDescriptions = p->attributes,
    };
    VkPipelineInputAssemblyStateCreateInfo assembly = {
        .sType = VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO,
        .topology = k->topology == 0 ? VK_PRIMITIVE_TOPOLOGY_POINT_LIST : k->topology == 1 ? VK_PRIMITIVE_TOPOLOGY_LINE_LIST : VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST,
    };
    VkPipelineViewportStateCreateInfo viewport = {.sType = VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO};
    VkPipelineRasterizationStateCreateInfo raster = {
        .sType = VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO, .depthClampEnable = k->clamp, .rasterizerDiscardEnable = !pipe->rasterizes,
        .polygonMode = k->lines ? VK_POLYGON_MODE_LINE : VK_POLYGON_MODE_FILL, .lineWidth = 1,
    };
    VkPipelineMultisampleStateCreateInfo samples = {
        .sType = VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO, .rasterizationSamples = (VkSampleCountFlagBits)k->samples,
        .alphaToCoverageEnable = pipe->alpha_to_coverage && pipe->fragment, .alphaToOneEnable = pipe->alpha_to_one && pipe->fragment && vk.alpha_to_one,
    };
    VkPipelineDepthStencilStateCreateInfo depth = {.sType = VK_STRUCTURE_TYPE_PIPELINE_DEPTH_STENCIL_STATE_CREATE_INFO};
    /* MTLBlendFactor to VkBlendFactor; MTLBlendOperation is VkBlendOp */
    static const uint8_t factors[19] = {0, 1, 2, 3, 6, 7, 4, 5, 8, 9, 14, 10, 11, 12, 13, 15, 16, 17, 18};
    VkPipelineColorBlendAttachmentState blend[BN_COLORS];
    for (int i = 0; i < BN_COLORS; i++) {
        const struct bn_blend *b = &pipe->blend[i];
        bool written = pipe->fragment && (pipe->fragment->desc.color_mask >> i & 1) && k->color[i] != VK_FORMAT_UNDEFINED;
#define FACTOR(x) (VkBlendFactor)factors[(x) < 19 ? (x) : 0]
        blend[i] = (VkPipelineColorBlendAttachmentState){
            .blendEnable = written && b->enabled, .srcColorBlendFactor = FACTOR(b->source_rgb), .dstColorBlendFactor = FACTOR(b->dest_rgb),
            .colorBlendOp = (VkBlendOp)b->op_rgb, .srcAlphaBlendFactor = FACTOR(b->source_alpha), .dstAlphaBlendFactor = FACTOR(b->dest_alpha),
            .alphaBlendOp = (VkBlendOp)b->op_alpha,
            /* MTLColorWriteMask has red highest */
            .colorWriteMask = written ? (b->mask >> 3 & 1) | (b->mask >> 1 & 2) | (b->mask << 1 & 4) | (b->mask << 3 & 8) : 0,
        };
#undef FACTOR
    }
    VkPipelineColorBlendStateCreateInfo blends = {.sType = VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO, .attachmentCount = BN_COLORS, .pAttachments = blend};
    static const VkDynamicState changing[] = {
        VK_DYNAMIC_STATE_VIEWPORT_WITH_COUNT, VK_DYNAMIC_STATE_SCISSOR_WITH_COUNT, VK_DYNAMIC_STATE_DEPTH_BIAS, VK_DYNAMIC_STATE_DEPTH_BIAS_ENABLE,
        VK_DYNAMIC_STATE_BLEND_CONSTANTS, VK_DYNAMIC_STATE_STENCIL_COMPARE_MASK, VK_DYNAMIC_STATE_STENCIL_WRITE_MASK, VK_DYNAMIC_STATE_STENCIL_REFERENCE,
        VK_DYNAMIC_STATE_CULL_MODE, VK_DYNAMIC_STATE_FRONT_FACE, VK_DYNAMIC_STATE_PRIMITIVE_TOPOLOGY, VK_DYNAMIC_STATE_DEPTH_TEST_ENABLE,
        VK_DYNAMIC_STATE_DEPTH_WRITE_ENABLE, VK_DYNAMIC_STATE_DEPTH_COMPARE_OP, VK_DYNAMIC_STATE_STENCIL_TEST_ENABLE, VK_DYNAMIC_STATE_STENCIL_OP,
        VK_DYNAMIC_STATE_PRIMITIVE_RESTART_ENABLE,
    };
    VkPipelineDynamicStateCreateInfo dynamic = {
        .sType = VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO, .dynamicStateCount = sizeof changing / sizeof changing[0], .pDynamicStates = changing,
    };
    VkPipelineRenderingCreateInfo targets = {
        .sType = VK_STRUCTURE_TYPE_PIPELINE_RENDERING_CREATE_INFO, .colorAttachmentCount = BN_COLORS, .pColorAttachmentFormats = k->color,
        .depthAttachmentFormat = k->depth, .stencilAttachmentFormat = k->stencil,
    };
    VkGraphicsPipelineCreateInfo i = {
        .sType = VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO, .pNext = &targets, .stageCount = count, .pStages = stages, .pVertexInputState = &input,
        .pInputAssemblyState = &assembly, .pViewportState = &viewport, .pRasterizationState = &raster, .pMultisampleState = &samples,
        .pDepthStencilState = &depth, .pColorBlendState = &blends, .pDynamicState = &dynamic, .layout = vk.layout,
    };
    VkPipeline r = VK_NULL_HANDLE;
    return VK_CHECK(vk.CreateGraphicsPipelines(vk.device, vk.cache, 1, &i, NULL, &r)) ? r : VK_NULL_HANDLE;
}
VkPipeline bn_vk_render_variant(struct bn_vk_pipeline *p, const struct vk_key *key) {
    pthread_mutex_lock(&p->lock);
    struct vk_variant *v = p->variants;
    while (v && memcmp(&v->key, key, sizeof *key)) v = v->next;
    if (!v && (v = calloc(1, sizeof *v))) {
        v->key = *key;
        v->pipeline = render_variant(p, key);
        v->next = p->variants;
        p->variants = v;
    }
    pthread_mutex_unlock(&p->lock);
    return v ? v->pipeline : VK_NULL_HANDLE;
}

static VkPipeline compute_variant(const struct vk_stage *made, const uint32_t size[3], const uint32_t threadgroup[BN_BUFFERS]) {
    struct vk_stage t = *made;
    for (uint32_t i = 0; i < 3; i++) constant(&t, BN_SPEC_SIZE_X + i, size[i]);
    uint32_t bytes = (t.bytes + 15) & ~15u;
    for (uint32_t i = 0; i < t.groups; i++) {
        constant(&t, t.group[i].constant, bytes);
        bytes += (threadgroup[t.group[i].index] + 15) & ~15u;
    }
    if (t.element) constant(&t, BN_SPEC_THREADGROUP, bytes > t.element ? bytes / t.element : 1);
    VkSpecializationInfo special = specialization(&t);
    VkComputePipelineCreateInfo i = {
        .sType = VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO,
        .stage = {.sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, .stage = VK_SHADER_STAGE_COMPUTE_BIT, .module = t.module, .pName = "main",
                  .pSpecializationInfo = &special},
        .layout = vk.layout,
    };
    VkPipeline r = VK_NULL_HANDLE;
    return VK_CHECK(vk.CreateComputePipelines(vk.device, vk.cache, 1, &i, NULL, &r)) ? r : VK_NULL_HANDLE;
}
VkPipeline bn_vk_compute_variant(struct bn_vk_pipeline *p, const uint32_t size[3], const uint32_t threadgroup[BN_BUFFERS]) {
    pthread_mutex_lock(&p->lock);
    struct vk_variant *v = p->variants;
    while (v && (memcmp(v->size, size, sizeof v->size) || memcmp(v->threadgroup, threadgroup, sizeof v->threadgroup))) v = v->next;
    if (!v && (v = calloc(1, sizeof *v))) {
        memcpy(v->size, size, sizeof v->size);
        memcpy(v->threadgroup, threadgroup, sizeof v->threadgroup);
        v->pipeline = compute_variant(p->stages[0], size, threadgroup);
        v->next = p->variants;
        p->variants = v;
    }
    pthread_mutex_unlock(&p->lock);
    return v ? v->pipeline : VK_NULL_HANDLE;
}
