/* Command encoders. On a graphics card they record what is done when the
 * command buffer is committed; without one, a draw or a dispatch has
 * finished when the method returns. */
#import "BNMetal.h"

/* ---- bindings ---- */

void bind_buffer(Bindings *b, id<MTLBuffer> buffer, NSUInteger offset, NSUInteger i) {
    if (i >= BN_BUFFERS) return;
    b->buffers[i] = buffer;
    b->args.buffers[i] = buffer ? (const uint8_t *)(uintptr_t)((BNMTLBuffer *)buffer).gpuAddress + offset : NULL;
}
void bind_offset(Bindings *b, NSUInteger offset, NSUInteger i) {
    if (i < BN_BUFFERS && b->buffers[i]) bind_buffer(b, b->buffers[i], offset, i);
}
void bind_bytes(Bindings *b, const void *p, NSUInteger n, NSUInteger i) {
    if (i >= BN_BUFFERS) return;
    if (b->gpu) {
        uint64_t address = 0;
        void *copy = bitten_vulkan_scratch(b->gpu, n + 16, &address);     /* a shader may read a whole vector at the last element */
        if (copy) memcpy(copy, p, n);
        b->buffers[i] = nil;
        b->args.buffers[i] = (const void *)(uintptr_t)address;
        return;
    }
    if (n > b->rooms[i]) {
        free(b->bytes[i]);
        b->rooms[i] = (n + 255) & ~(NSUInteger)255;
        b->bytes[i] = malloc(b->rooms[i]);
    }
    if (n) memcpy(b->bytes[i], p, n);
    b->lengths[i] = n;
    b->buffers[i] = nil;
    b->args.buffers[i] = b->bytes[i];
}
void bind_texture(Bindings *b, id<MTLTexture> t, NSUInteger i) {
    if (i >= BN_TEXTURES) return;
    b->textures[i] = t;
    BNMTLTexture *x = (BNMTLTexture *)t;
    b->args.textures[i] = t ? (const struct bn_tex *)(uintptr_t)[x gpuResourceID] : NULL;
    if (b->gpu && t) bitten_vulkan_use(b->gpu, x->_vk, b->computes && (x->_usage & MTLTextureUsageShaderWrite));
}
void bind_sampler(Bindings *b, id<MTLSamplerState> s, NSUInteger i) {
    if (i >= BN_SAMPLERS) return;
    b->samplers[i] = s;
    b->args.samplers[i] = s ? ((BNMTLSampler *)s)->_handle : mtl_gpu ? 0 : BN_SAMP_DEFAULT;
}
static void bind_sampler_lod(Bindings *b, id<MTLSamplerState> s, float least, float most, NSUInteger i) {
    bind_sampler(b, s, i);
    if (i >= BN_SAMPLERS || !s) return;
    uint64_t lo = (uint64_t)(fminf(fmaxf(least, 0), 15.9f) * 16), hi = (uint64_t)(fminf(fmaxf(most, 0), 15.9f) * 16);
    uint64_t w = ((BNMTLSampler *)s)->_word;
    w = (w & ~(255ull << BN_SAMP_LOD_MIN_SHIFT) & ~(255ull << BN_SAMP_LOD_MAX_SHIFT)) | lo << BN_SAMP_LOD_MIN_SHIFT | hi << BN_SAMP_LOD_MAX_SHIFT;
    b->args.samplers[i] = mtl_gpu ? bitten_vulkan_sampler(w) : w;
}
void bindings_free(Bindings *b) {
    for (int i = 0; i < BN_BUFFERS; i++) free(b->bytes[i]);
}

@implementation BNMTLEncoder
- (void)endEncoding {
    bitten_vulkan_encoder_end(_gpu);
    _gpu = NULL;
}
- (void)dealloc { bitten_vulkan_encoder_end(_gpu); }
- (void)pushDebugGroup:(NSString *)s {}
- (void)popDebugGroup {}
- (void)insertDebugSignpost:(NSString *)s {}
- (void)useResource:(id)r usage:(NSUInteger)u {}
- (void)useResources:(const id *)r count:(NSUInteger)n usage:(NSUInteger)u {}
- (void)useHeap:(id)h {}
- (void)useHeaps:(const id *)h count:(NSUInteger)n {}
- (void)updateFence:(id)f {}
- (void)waitForFence:(id)f {}
- (void)memoryBarrierWithScope:(NSUInteger)scope { bitten_vulkan_barrier(_gpu); }
- (void)memoryBarrierWithResources:(const id *)r count:(NSUInteger)n { bitten_vulkan_barrier(_gpu); }
- (void)sampleCountersInBuffer:(id)b atSampleIndex:(NSUInteger)i withBarrier:(BOOL)barrier {}
@end

/* ---- drawing ---- */

@implementation BNMTLRenderEncoder {
    Bindings _vb, _fb;
    DrawState _air;
    struct bn_draw _d;
    BNMTLPipeline *_pipeline;
    BNMTLDepthStencil *_depth;
    MTLRenderPassDescriptor *_pass;     /* keeps the targets */
    BNMTLBuffer *_visible;
    uint64_t _seen;                     /* samples passed, for a boolean result */
    uint64_t *_seenAt;
    uint32_t _references[2];
}

static uint32_t mip(NSUInteger size, NSUInteger level) { return (uint32_t)(size >> level ? size >> level : 1); }

/* One attachment: where it is drawn to, cleared if the pass says so. */
- (struct bn_target)_bn_target:(MTLRenderPassAttachmentDescriptor *)a clear:(const uint32_t *)value stencil:(int)stencil {
    BNMTLTexture *t = (BNMTLTexture *)a.texture;
    if (![t isKindOfClass:[BNMTLTexture class]]) return (struct bn_target){0};
    struct bn_target r = bitten_metal_tex_target(&t->_tex, (uint32_t)t->_pixelFormat, (uint32_t)a.level, (uint32_t)a.slice, (uint32_t)a.depthPlane);
    uint32_t w = mip(t->_tex.width, a.level), h = mip(t->_tex.height, a.level);
    if (!r.data) return r;
    if (!_d.width || w < _d.width) _d.width = w;
    if (!_d.height || h < _d.height) _d.height = h;
    if (a.loadAction == MTLLoadActionClear) bitten_metal_fill(&r, w, h, _d.layers, value, stencil);
    return r;
}
/* The same on the card. */
- (struct bn_vk_attachment)_bn_attachment:(MTLRenderPassAttachmentDescriptor *)a clear:(const uint32_t *)value {
    BNMTLTexture *t = (BNMTLTexture *)a.texture, *to = (BNMTLTexture *)a.resolveTexture;
    if (![t isKindOfClass:[BNMTLTexture class]] || a.level >= t->_tex.levels) return (struct bn_vk_attachment){0};
    uint32_t w = mip(t->_tex.width, a.level), h = mip(t->_tex.height, a.level);
    if (!_d.width || w < _d.width) _d.width = w;
    if (!_d.height || h < _d.height) _d.height = h;
    struct bn_vk_attachment r = {
        .texture = t->_vk, .resolve = to ? to->_vk : NULL, .level = (uint32_t)a.level, .slice = (uint32_t)a.slice, .plane = (uint32_t)a.depthPlane,
        .resolve_level = (uint32_t)a.resolveLevel, .resolve_slice = (uint32_t)a.resolveSlice, .resolve_plane = (uint32_t)a.resolveDepthPlane,
        .load = (uint32_t)a.loadAction, .store = (uint32_t)a.storeAction,
    };
    memcpy(r.clear, value, sizeof r.clear);
    return r;
}
static void colour_words(const struct bn_format *f, MTLClearColor c, uint32_t out[4]) {
    double v[4] = {c.red, c.green, c.blue, c.alpha};
    for (int i = 0; i < 4; i++) {
        float x = (float)v[i];
        if (f && (f->flags & BN_INTEGER)) out[i] = v[i] < 0 ? (uint32_t)(int32_t)v[i] : (uint32_t)v[i];
        else memcpy(&out[i], &x, 4);
    }
}
- (instancetype)initWithBNPass:(MTLRenderPassDescriptor *)d device:(id<MTLDevice>)dev commands:(struct bn_vk_commands *)commands {
    if (!(self = [super init])) return nil;
    _device = dev;
    _pass = [d copy];
    _d.layers = d.renderTargetArrayLength ? (uint32_t)d.renderTargetArrayLength : 1;
    struct bn_vk_pass pass = {.layers = _d.layers};
    uint32_t value[4] = {0};
    for (NSUInteger i = 0; i < BN_COLORS; i++) {
        MTLRenderPassColorAttachmentDescriptor *c = _pass.colorAttachments[i];
        if (!c.texture) continue;
        colour_words(bitten_metal_format((uint32_t)c.texture.pixelFormat), c.clearColor, value);
        if (commands) pass.color[i] = [self _bn_attachment:c clear:value];
        else _d.color[i] = [self _bn_target:c clear:value stencil:0];
        TRACE("render pass colour %lu: %lux%lu format %lu, load %lu, clear %.3f %.3f %.3f %.3f\n", (unsigned long)i,
              (unsigned long)c.texture.width, (unsigned long)c.texture.height, (unsigned long)c.texture.pixelFormat,
              (unsigned long)c.loadAction, c.clearColor.red, c.clearColor.green, c.clearColor.blue, c.clearColor.alpha);
    }
    float depth = (float)_pass.depthAttachment.clearDepth;
    memcpy(value, &depth, 4);
    if (commands) pass.depth = [self _bn_attachment:_pass.depthAttachment clear:value];
    else _d.depth = [self _bn_target:_pass.depthAttachment clear:value stencil:0];
    value[0] = _pass.stencilAttachment.clearStencil;
    if (commands) pass.stencil = [self _bn_attachment:_pass.stencilAttachment clear:value];
    else _d.stencil = [self _bn_target:_pass.stencilAttachment clear:value stencil:1];
    if (d.renderTargetWidth && (!_d.width || d.renderTargetWidth < _d.width)) _d.width = (uint32_t)d.renderTargetWidth;
    if (d.renderTargetHeight && (!_d.height || d.renderTargetHeight < _d.height)) _d.height = (uint32_t)d.renderTargetHeight;
    _d.viewports[0] = (struct bn_viewport){0, 0, _d.width, _d.height, 0, 1};
    _d.viewport_count = 1;
    _d.depth_compare = 7;
    _d.vertex = &_vb.args;
    _d.fragment = &_fb.args;
    _visible = (BNMTLBuffer *)d.visibilityResultBuffer;
    if (commands) {
        pass.width = _d.width, pass.height = _d.height;
        if (_visible) pass.visible = _visible.gpuAddress, pass.visible_size = _visible->_length;
        _gpu = _vb.gpu = _fb.gpu = bitten_vulkan_encoder(commands, &pass, false);
        return _gpu ? self : nil;
    }

    MTLRenderPassColorAttachmentDescriptor *c = _pass.colorAttachments[0];
    BNMTLTexture *t = (BNMTLTexture *)c.texture;
    if (t && !c.level && !c.slice) {
        _air.target = &t->_t;
        _air.cleared = c.loadAction == MTLLoadActionClear;
        _air.clear[0] = (float)c.clearColor.red, _air.clear[1] = (float)c.clearColor.green;
        _air.clear[2] = (float)c.clearColor.blue, _air.clear[3] = (float)c.clearColor.alpha;
        _air.vp = (MTLViewport){0, 0, t->_t.width, t->_t.height, 0, 1};
    }
    _air.vb = &_vb;
    _air.fb = &_fb;
    return self;
}
- (void)dealloc {
    _vb.gpu = _fb.gpu = NULL;
    bindings_free(&_vb);
    bindings_free(&_fb);
}
- (void)_bn_visible {
    if (_seenAt) *_seenAt = _seen != 0;
    _seenAt = NULL;
}
- (void)endEncoding {
    [super endEncoding];
    if (_vb.gpu) {
        _vb.gpu = _fb.gpu = NULL;
        _pass = nil;
        return;
    }
    [self _bn_visible];
    for (NSUInteger i = 0; _pass && i < BN_COLORS + 1; i++) {
        MTLRenderPassAttachmentDescriptor *c = i < BN_COLORS ? (MTLRenderPassAttachmentDescriptor *)_pass.colorAttachments[i] : _pass.depthAttachment;
        BNMTLTexture *from = (BNMTLTexture *)c.texture, *to = (BNMTLTexture *)c.resolveTexture;
        if (!from || !to || c.storeAction < MTLStoreActionMultisampleResolve) continue;
        const uint32_t none[3] = {0, 0, 0}, size[3] = {mip(from->_tex.width, c.level), mip(from->_tex.height, c.level), 1};
        bitten_metal_tex_copy(&from->_tex, (uint32_t)c.level, (uint32_t)c.slice, none, size, &to->_tex, (uint32_t)c.resolveLevel, (uint32_t)c.resolveSlice, none);
    }
    _pass = nil;
}

- (void)setRenderPipelineState:(id<MTLRenderPipelineState>)st {
    _pipeline = (BNMTLPipeline *)st;
    _air.p = _pipeline;
    _d.pipeline = _pipeline ? &_pipeline->_pipe : NULL;
}

#define STAGE(Name, b) \
- (void)set##Name##Buffer:(id<MTLBuffer>)v offset:(NSUInteger)o atIndex:(NSUInteger)i { bind_buffer(&b, v, o, i); } \
- (void)set##Name##Buffers:(const id<MTLBuffer> *)v offsets:(const NSUInteger *)o withRange:(NSRange)r { \
    for (NSUInteger i = 0; i < r.length; i++) bind_buffer(&b, v[i], o[i], r.location + i); \
} \
- (void)set##Name##BufferOffset:(NSUInteger)o atIndex:(NSUInteger)i { bind_offset(&b, o, i); } \
- (void)set##Name##Bytes:(const void *)p length:(NSUInteger)n atIndex:(NSUInteger)i { bind_bytes(&b, p, n, i); } \
- (void)set##Name##Texture:(id<MTLTexture>)t atIndex:(NSUInteger)i { bind_texture(&b, t, i); } \
- (void)set##Name##Textures:(const id<MTLTexture> *)t withRange:(NSRange)r { \
    for (NSUInteger i = 0; i < r.length; i++) bind_texture(&b, t[i], r.location + i); \
} \
- (void)set##Name##SamplerState:(id<MTLSamplerState>)s atIndex:(NSUInteger)i { bind_sampler(&b, s, i); } \
- (void)set##Name##SamplerState:(id<MTLSamplerState>)s lodMinClamp:(float)least lodMaxClamp:(float)most atIndex:(NSUInteger)i { \
    bind_sampler_lod(&b, s, least, most, i); \
} \
- (void)set##Name##SamplerStates:(const id<MTLSamplerState> *)s withRange:(NSRange)r { \
    for (NSUInteger i = 0; i < r.length; i++) bind_sampler(&b, s[i], r.location + i); \
}
STAGE(Vertex, _vb)
STAGE(Fragment, _fb)

- (void)setViewports:(const MTLViewport *)v count:(NSUInteger)n {
    if (!n) return;
    TRACE("viewport %.1f %.1f %.1f x %.1f\n", v[0].originX, v[0].originY, v[0].width, v[0].height);
    _air.vp = v[0];
    _d.viewport_count = (uint32_t)MIN(n, 16u);
    for (uint32_t i = 0; i < _d.viewport_count; i++)
        _d.viewports[i] = (struct bn_viewport){v[i].originX, v[i].originY, v[i].width, v[i].height, v[i].znear, v[i].zfar};
}
- (void)setViewport:(MTLViewport)v { [self setViewports:&v count:1]; }
- (void)setScissorRects:(const MTLScissorRect *)r count:(NSUInteger)n {
    if (!n) return;
    TRACE("scissor %lu %lu %lu x %lu\n", (unsigned long)r->x, (unsigned long)r->y, (unsigned long)r->width, (unsigned long)r->height);
    _air.scissor = r[0];
    _air.scissorSet = YES;
    _d.scissor_count = (uint32_t)MIN(n, 16u);
    for (uint32_t i = 0; i < _d.scissor_count; i++) _d.scissors[i] = (struct bn_scissor){r[i].x, r[i].y, r[i].width, r[i].height};
}
- (void)setScissorRect:(MTLScissorRect)r { [self setScissorRects:&r count:1]; }
- (void)setCullMode:(MTLCullMode)m { _d.cull = (uint8_t)m; }
- (void)setFrontFacingWinding:(MTLWinding)w { _d.winding = (uint8_t)w; }
- (void)setTriangleFillMode:(MTLTriangleFillMode)m { _d.lines = (uint8_t)m; }
- (void)setDepthClipMode:(MTLDepthClipMode)m { _d.depth_clamp = (uint8_t)m; }
- (void)_bn_stencil {
    if (_depth) _d.front = _depth->_front, _d.back = _depth->_back;
    _d.front.reference = _references[0];
    _d.back.reference = _references[1];
}
- (void)setDepthStencilState:(id<MTLDepthStencilState>)s {
    _depth = (BNMTLDepthStencil *)s;
    _d.depth_compare = _depth ? _depth->_compare : 7;
    _d.depth_write = _depth ? _depth->_write : 0;
    _d.stencil_test = _depth ? _depth->_stencil : 0;
    [self _bn_stencil];
}
- (void)setStencilFrontReferenceValue:(uint32_t)f backReferenceValue:(uint32_t)b {
    _references[0] = f, _references[1] = b;
    [self _bn_stencil];
}
- (void)setStencilReferenceValue:(uint32_t)v { [self setStencilFrontReferenceValue:v backReferenceValue:v]; }
- (void)setDepthBias:(float)b slopeScale:(float)s clamp:(float)c { _d.depth_bias = b, _d.slope_bias = s, _d.bias_clamp = c; }
- (void)setBlendColorRed:(float)r green:(float)g blue:(float)b alpha:(float)a {
    const float v[4] = {r, g, b, a};
    memcpy(_air.blend, v, sizeof v);
    memcpy(_d.blend_color, v, sizeof v);
}
- (void)setVisibilityResultMode:(MTLVisibilityResultMode)mode offset:(NSUInteger)offset {
    if (_gpu) {
        bitten_vulkan_visibility(_gpu, (uint32_t)mode, offset);
        return;
    }
    [self _bn_visible];
    _d.visible = NULL;
    if (!mode || !_visible || offset + 8 > _visible->_length) return;
    uint64_t *at = (uint64_t *)((uint8_t *)_visible->_bytes + offset);
    if (mode == MTLVisibilityResultModeCounting) {
        *at = 0;
        _d.visible = at;
    } else {
        _seen = 0;
        _seenAt = at;
        _d.visible = &_seen;
    }
}
- (void)setColorStoreAction:(MTLStoreAction)a atIndex:(NSUInteger)i { if (_pass && i < BN_COLORS) _pass.colorAttachments[i].storeAction = a; }
- (void)setDepthStoreAction:(MTLStoreAction)a { _pass.depthAttachment.storeAction = a; }
- (void)setStencilStoreAction:(MTLStoreAction)a {}
- (void)useResource:(id)r usage:(NSUInteger)u stages:(NSUInteger)s {}
- (void)useResources:(const id *)r count:(NSUInteger)n usage:(NSUInteger)u stages:(NSUInteger)s {}
- (void)useHeap:(id)h stages:(NSUInteger)s {}
- (void)updateFence:(id)f afterStages:(NSUInteger)s {}
- (void)waitForFence:(id)f beforeStages:(NSUInteger)s {}
- (void)textureBarrier { bitten_vulkan_barrier(_gpu); }
- (void)memoryBarrierWithScope:(NSUInteger)scope afterStages:(NSUInteger)a beforeStages:(NSUInteger)b { bitten_vulkan_barrier(_gpu); }
- (void)memoryBarrierWithResources:(const id *)r count:(NSUInteger)n afterStages:(NSUInteger)a beforeStages:(NSUInteger)b { bitten_vulkan_barrier(_gpu); }

- (void)_bn_draw:(MTLPrimitiveType)type start:(NSUInteger)start count:(NSUInteger)count instances:(NSUInteger)instances
        instance:(NSUInteger)base indices:(const void *)indices type:(MTLIndexType)it vertex:(NSInteger)baseVertex {
    [self _bn_draw:type start:start count:count instances:instances instance:base indices:indices type:it vertex:baseVertex indirect:0];
}
/* On the card `indices` is an address, and so is `indirect`, of the counts. */
- (void)_bn_draw:(MTLPrimitiveType)type start:(NSUInteger)start count:(NSUInteger)count instances:(NSUInteger)instances
        instance:(NSUInteger)base indices:(const void *)indices type:(MTLIndexType)it vertex:(NSInteger)baseVertex indirect:(uint64_t)indirect {
    if (!_pipeline || !count || !instances) return;
    if (_pipeline->_fromSource) {
        TRACE("draw %s: %s/%s type %lu, %lu vertices x %lu instances\n", _pipeline->_label.UTF8String ?: "", _pipeline->_vertex->_name.UTF8String,
              _pipeline->_fragment ? _pipeline->_fragment->_name.UTF8String : "-", (unsigned long)type, (unsigned long)count,
              (unsigned long)instances);
        _d.primitive = (uint32_t)type;
        _d.start = (uint32_t)start, _d.count = (uint32_t)count;
        _d.instances = (uint32_t)instances, _d.base_instance = (uint32_t)base;
        _d.base_vertex = (int32_t)baseVertex;
        _d.indices = indices;
        _d.index_bytes = it == MTLIndexTypeUInt16 ? 2 : 4;
        if (_gpu) {
            const struct bn_vk_draw v = {_pipeline->_vk, (uint64_t)(uintptr_t)indices, indirect};
            bitten_vulkan_draw(_gpu, &_d, &v);
        } else {
            bitten_metal_draw(&_d);
        }
        return;
    }
    uint32_t *wide = NULL;
    if (indices) {
        wide = malloc(count * sizeof *wide);
        for (NSUInteger i = 0; wide && i < count; i++)
            wide[i] = (uint32_t)((it == MTLIndexTypeUInt16 ? ((const uint16_t *)indices)[i] : ((const uint32_t *)indices)[i]) + baseVertex);
    }
    if (wide || !indices) air_draw(&_air, type, start, count, instances, base, wide);
    free(wide);
}
- (void)drawPrimitives:(MTLPrimitiveType)t vertexStart:(NSUInteger)s vertexCount:(NSUInteger)c instanceCount:(NSUInteger)n
          baseInstance:(NSUInteger)b {
    [self _bn_draw:t start:s count:c instances:n instance:b indices:NULL type:MTLIndexTypeUInt32 vertex:0];
}
- (void)drawPrimitives:(MTLPrimitiveType)t vertexStart:(NSUInteger)s vertexCount:(NSUInteger)c instanceCount:(NSUInteger)n {
    [self drawPrimitives:t vertexStart:s vertexCount:c instanceCount:n baseInstance:0];
}
- (void)drawPrimitives:(MTLPrimitiveType)t vertexStart:(NSUInteger)s vertexCount:(NSUInteger)c {
    [self drawPrimitives:t vertexStart:s vertexCount:c instanceCount:1 baseInstance:0];
}
- (void)drawIndexedPrimitives:(MTLPrimitiveType)t indexCount:(NSUInteger)c indexType:(MTLIndexType)it indexBuffer:(id<MTLBuffer>)ib
            indexBufferOffset:(NSUInteger)o instanceCount:(NSUInteger)n baseVertex:(NSInteger)v baseInstance:(NSUInteger)b {
    if (!ib) return;
    [self _bn_draw:t start:0 count:c instances:n instance:b indices:(const uint8_t *)(uintptr_t)ib.gpuAddress + o type:it vertex:v];
}
- (void)drawIndexedPrimitives:(MTLPrimitiveType)t indexCount:(NSUInteger)c indexType:(MTLIndexType)it indexBuffer:(id<MTLBuffer>)ib
            indexBufferOffset:(NSUInteger)o instanceCount:(NSUInteger)n {
    [self drawIndexedPrimitives:t indexCount:c indexType:it indexBuffer:ib indexBufferOffset:o instanceCount:n baseVertex:0 baseInstance:0];
}
- (void)drawIndexedPrimitives:(MTLPrimitiveType)t indexCount:(NSUInteger)c indexType:(MTLIndexType)it indexBuffer:(id<MTLBuffer>)ib
            indexBufferOffset:(NSUInteger)o {
    [self drawIndexedPrimitives:t indexCount:c indexType:it indexBuffer:ib indexBufferOffset:o instanceCount:1 baseVertex:0 baseInstance:0];
}
- (void)drawPrimitives:(MTLPrimitiveType)t indirectBuffer:(id<MTLBuffer>)b indirectBufferOffset:(NSUInteger)o {
    if (_gpu) {
        [self _bn_draw:t start:0 count:1 instances:1 instance:0 indices:NULL type:MTLIndexTypeUInt32 vertex:0 indirect:b.gpuAddress + o];
        return;
    }
    const MTLDrawPrimitivesIndirectArguments *a = (const void *)((const uint8_t *)b.contents + o);
    [self drawPrimitives:t vertexStart:a->vertexStart vertexCount:a->vertexCount instanceCount:a->instanceCount baseInstance:a->baseInstance];
}
- (void)drawIndexedPrimitives:(MTLPrimitiveType)t indexType:(MTLIndexType)it indexBuffer:(id<MTLBuffer>)ib indexBufferOffset:(NSUInteger)io
               indirectBuffer:(id<MTLBuffer>)b indirectBufferOffset:(NSUInteger)o {
    if (_gpu) {
        [self _bn_draw:t start:0 count:1 instances:1 instance:0 indices:(const void *)(uintptr_t)(ib.gpuAddress + io) type:it vertex:0
              indirect:b.gpuAddress + o];
        return;
    }
    const MTLDrawIndexedPrimitivesIndirectArguments *a = (const void *)((const uint8_t *)b.contents + o);
    [self drawIndexedPrimitives:t indexCount:a->indexCount indexType:it indexBuffer:ib
              indexBufferOffset:io + a->indexStart * (it == MTLIndexTypeUInt16 ? 2u : 4u) instanceCount:a->instanceCount
                     baseVertex:a->baseVertex baseInstance:a->baseInstance];
}
@end

/* ---- compute ---- */

@implementation BNMTLComputeEncoder {
    Bindings _b;
    BNMTLComputePipeline *_pipeline;
    uint32_t _threadgroup[BN_BUFFERS];
    MTLDispatchType _type;
}
- (instancetype)initWithBNType:(MTLDispatchType)type commands:(struct bn_vk_commands *)c {
    if (!(self = [super init])) return nil;
    _type = type;
    _b.computes = YES;
    if (c) _gpu = _b.gpu = bitten_vulkan_encoder(c, NULL, type == MTLDispatchTypeConcurrent);
    return self;
}
- (void)dealloc { bindings_free(&_b); }
- (void)endEncoding {
    [super endEncoding];
    _b.gpu = NULL;
}
- (NSUInteger)dispatchType { return _type; }
- (void)setComputePipelineState:(id<MTLComputePipelineState>)p { _pipeline = (BNMTLComputePipeline *)p; }
STAGE(, _b)
- (void)setThreadgroupMemoryLength:(NSUInteger)n atIndex:(NSUInteger)i { if (i < BN_BUFFERS) _threadgroup[i] = (uint32_t)n; }
- (void)setStageInRegion:(MTLRegion)r {}
- (void)setImageblockWidth:(NSUInteger)w height:(NSUInteger)h {}
- (void)dispatchThreads:(MTLSize)n threadsPerThreadgroup:(MTLSize)g { [self _bn_dispatch:n group:g indirect:0]; }
- (void)_bn_dispatch:(MTLSize)n group:(MTLSize)g indirect:(uint64_t)indirect {
    if (!_pipeline) return;
    TRACE("dispatch %s: %s, %lux%lux%lu threads by %lux%lux%lu\n", _pipeline->_label.UTF8String ?: "", _pipeline->_function->_name.UTF8String, (unsigned long)n.width,
          (unsigned long)n.height, (unsigned long)n.depth, (unsigned long)g.width, (unsigned long)g.height, (unsigned long)g.depth);
    struct bn_dispatch d = {
        .shader = _pipeline->_function->_shader, .args = &_b.args,
        .grid = {(uint32_t)n.width, (uint32_t)n.height, (uint32_t)n.depth},
        .group = {(uint32_t)g.width, (uint32_t)g.height, (uint32_t)g.depth},
    };
    memcpy(d.threadgroup_bytes, _threadgroup, sizeof _threadgroup);
    if (_gpu) bitten_vulkan_dispatch(_gpu, _pipeline->_vk, &d, indirect);
    else bitten_metal_dispatch(&d);
}
- (void)dispatchThreadgroups:(MTLSize)n threadsPerThreadgroup:(MTLSize)g {
    [self dispatchThreads:MTLSizeMake(n.width * g.width, n.height * g.height, n.depth * g.depth) threadsPerThreadgroup:g];
}
- (void)dispatchThreadgroupsWithIndirectBuffer:(id<MTLBuffer>)b indirectBufferOffset:(NSUInteger)o threadsPerThreadgroup:(MTLSize)g {
    if (_gpu) {
        [self _bn_dispatch:MTLSizeMake(0, 0, 0) group:g indirect:b.gpuAddress + o];
        return;
    }
    const uint32_t *n = (const uint32_t *)((const uint8_t *)b.contents + o);
    [self dispatchThreadgroups:MTLSizeMake(n[0], n[1], n[2]) threadsPerThreadgroup:g];
}
@end

/* ---- copies ---- */

@implementation BNMTLBlitEncoder
- (void)copyFromBuffer:(id<MTLBuffer>)src sourceOffset:(NSUInteger)so toBuffer:(id<MTLBuffer>)dst
     destinationOffset:(NSUInteger)to size:(NSUInteger)size {
    if (_gpu && src && dst) bitten_vulkan_copy(_gpu, src.gpuAddress + so, dst.gpuAddress + to, size);
    else if (src && dst) memmove((uint8_t *)dst.contents + to, (const uint8_t *)src.contents + so, size);
}
- (void)fillBuffer:(id<MTLBuffer>)b range:(NSRange)r value:(uint8_t)v {
    if (_gpu && b) bitten_vulkan_fill(_gpu, b.gpuAddress + r.location, r.length, v);
    else if (b) memset((uint8_t *)b.contents + r.location, v, r.length);
}

- (void)copyFromTexture:(id<MTLTexture>)src sourceSlice:(NSUInteger)ss sourceLevel:(NSUInteger)sl
           sourceOrigin:(MTLOrigin)so sourceSize:(MTLSize)n toTexture:(id<MTLTexture>)dst
       destinationSlice:(NSUInteger)ds destinationLevel:(NSUInteger)dl destinationOrigin:(MTLOrigin)to {
    if (!src || !dst) return;
    const uint32_t from[3] = {(uint32_t)so.x, (uint32_t)so.y, (uint32_t)so.z}, at[3] = {(uint32_t)to.x, (uint32_t)to.y, (uint32_t)to.z};
    const uint32_t size[3] = {(uint32_t)n.width, (uint32_t)n.height, (uint32_t)n.depth};
    BNMTLTexture *s = (BNMTLTexture *)src, *d = (BNMTLTexture *)dst;
    if (_gpu) bitten_vulkan_copy_texture(_gpu, s->_vk, (uint32_t)sl, (uint32_t)ss, from, size, d->_vk, (uint32_t)dl, (uint32_t)ds, at);
    else bitten_metal_tex_copy(&s->_tex, (uint32_t)sl, (uint32_t)ss, from, size, &d->_tex, (uint32_t)dl, (uint32_t)ds, at);
}
- (void)copyFromTexture:(id<MTLTexture>)src sourceSlice:(NSUInteger)ss sourceLevel:(NSUInteger)sl toTexture:(id<MTLTexture>)dst
       destinationSlice:(NSUInteger)ds destinationLevel:(NSUInteger)dl sliceCount:(NSUInteger)slices levelCount:(NSUInteger)levels {
    MTLOrigin none = MTLOriginMake(0, 0, 0);
    for (NSUInteger s = 0; s < slices; s++)
        for (NSUInteger l = 0; l < levels; l++)
            [self copyFromTexture:src sourceSlice:ss + s sourceLevel:sl + l sourceOrigin:none
                       sourceSize:MTLSizeMake(mip(src.width, sl + l), mip(src.height, sl + l), mip(src.depth, sl + l))
                        toTexture:dst destinationSlice:ds + s destinationLevel:dl + l destinationOrigin:none];
}
- (void)copyFromTexture:(id<MTLTexture>)src toTexture:(id<MTLTexture>)dst {
    if (!src || !dst) return;
    [self copyFromTexture:src sourceSlice:0 sourceLevel:0 toTexture:dst destinationSlice:0 destinationLevel:0
               sliceCount:MIN(((BNMTLTexture *)src)->_tex.layers, ((BNMTLTexture *)dst)->_tex.layers)
               levelCount:MIN(src.mipmapLevelCount, dst.mipmapLevelCount)];
}
static void between(struct bn_vk_encoder *gpu, id<MTLTexture> t, NSUInteger slice, NSUInteger level, MTLOrigin o, MTLSize n, id<MTLBuffer> b, NSUInteger offset, NSUInteger row,
                    NSUInteger image, NSUInteger options, bool out) {
    if (!t || !b) return;
    const uint32_t at[3] = {(uint32_t)o.x, (uint32_t)o.y, (uint32_t)o.z}, size[3] = {(uint32_t)n.width, (uint32_t)n.height, (uint32_t)n.depth};
    BNMTLTexture *x = (BNMTLTexture *)t;
    if (gpu) bitten_vulkan_copy_bytes(gpu, x->_vk, (uint32_t)level, (uint32_t)slice, at, size, b.gpuAddress + offset, row, image, (uint32_t)options, out);
    else bitten_metal_tex_bytes(&x->_tex, (uint32_t)level, (uint32_t)slice, at, size, (uint8_t *)b.contents + offset, row, image, (uint32_t)options, out);
}
- (void)copyFromTexture:(id<MTLTexture>)src sourceSlice:(NSUInteger)ss sourceLevel:(NSUInteger)sl sourceOrigin:(MTLOrigin)so
             sourceSize:(MTLSize)n toBuffer:(id<MTLBuffer>)b destinationOffset:(NSUInteger)offset destinationBytesPerRow:(NSUInteger)row
    destinationBytesPerImage:(NSUInteger)image options:(MTLBlitOption)options {
    between(_gpu, src, ss, sl, so, n, b, offset, row, image, options, 1);
}
- (void)copyFromTexture:(id<MTLTexture>)src sourceSlice:(NSUInteger)ss sourceLevel:(NSUInteger)sl sourceOrigin:(MTLOrigin)so
             sourceSize:(MTLSize)n toBuffer:(id<MTLBuffer>)b destinationOffset:(NSUInteger)offset destinationBytesPerRow:(NSUInteger)row
    destinationBytesPerImage:(NSUInteger)image {
    between(_gpu, src, ss, sl, so, n, b, offset, row, image, 0, 1);
}
- (void)copyFromBuffer:(id<MTLBuffer>)b sourceOffset:(NSUInteger)offset sourceBytesPerRow:(NSUInteger)row sourceBytesPerImage:(NSUInteger)image
            sourceSize:(MTLSize)n toTexture:(id<MTLTexture>)dst destinationSlice:(NSUInteger)ds destinationLevel:(NSUInteger)dl
     destinationOrigin:(MTLOrigin)o options:(MTLBlitOption)options {
    between(_gpu, dst, ds, dl, o, n, b, offset, row, image, options, 0);
}
- (void)copyFromBuffer:(id<MTLBuffer>)b sourceOffset:(NSUInteger)offset sourceBytesPerRow:(NSUInteger)row sourceBytesPerImage:(NSUInteger)image
            sourceSize:(MTLSize)n toTexture:(id<MTLTexture>)dst destinationSlice:(NSUInteger)ds destinationLevel:(NSUInteger)dl
     destinationOrigin:(MTLOrigin)o {
    between(_gpu, dst, ds, dl, o, n, b, offset, row, image, 0, 0);
}
- (void)generateMipmapsForTexture:(id<MTLTexture>)t {
    if (_gpu && t) bitten_vulkan_mipmaps(_gpu, ((BNMTLTexture *)t)->_vk);
    else if (t) bitten_metal_tex_mipmaps(&((BNMTLTexture *)t)->_tex);
}
- (void)synchronizeResource:(id<MTLResource>)r {}
- (void)synchronizeTexture:(id<MTLTexture>)t slice:(NSUInteger)s level:(NSUInteger)l {}
- (void)optimizeContentsForGPUAccess:(id<MTLTexture>)t {}
- (void)optimizeContentsForGPUAccess:(id<MTLTexture>)t slice:(NSUInteger)s level:(NSUInteger)l {}
- (void)optimizeContentsForCPUAccess:(id<MTLTexture>)t {}
- (void)optimizeContentsForCPUAccess:(id<MTLTexture>)t slice:(NSUInteger)s level:(NSUInteger)l {}
@end
