/* Shader libraries, their functions, and what is made of them: pipelines,
 * and encoders for the structures of resources they take. */
#import "BNMetal.h"

NSError *mtl_error(NSUInteger code, NSString *message) {
    return [NSError errorWithDomain:@"MTLLibraryErrorDomain" code:(NSInteger)code
                           userInfo:@{NSLocalizedDescriptionKey : message ?: @"error"}];
}

@implementation BNMTLCode
- (void)dealloc {
    if (_lib) bitten_metal_close(_lib);
}
@end

/* ---- arguments ---- */

@implementation MTLArgument
- (NSString *)name { return _name; }
- (MTLArgumentType)type { return (MTLArgumentType)_arg.kind; }
- (MTLArgumentAccess)access { return (MTLArgumentAccess)_arg.access; }
- (NSUInteger)index { return (NSUInteger)_arg.index; }
- (BOOL)isActive { return _arg.active != 0; }
- (NSUInteger)arrayLength { return (NSUInteger)_arg.count; }
- (NSUInteger)bufferAlignment { return _arg.kind == BN_ARG_BUFFER ? _arg.align : 0; }
- (NSUInteger)bufferDataSize { return _arg.kind == BN_ARG_BUFFER ? _arg.size : 0; }
- (MTLDataType)bufferDataType { return _arg.data_type ? (MTLDataType)_arg.data_type : MTLDataTypeStruct; }
- (id)bufferStructType { return nil; }
- (id)bufferPointerType { return nil; }
- (NSUInteger)threadgroupMemoryAlignment { return _arg.kind == BN_ARG_THREADGROUP ? _arg.align : 0; }
- (NSUInteger)threadgroupMemoryDataSize { return _arg.kind == BN_ARG_THREADGROUP ? _arg.size : 0; }
- (MTLTextureType)textureType { return (MTLTextureType)_arg.texture_type; }
- (MTLDataType)textureDataType { return (MTLDataType)_arg.data_type; }
- (BOOL)isDepthTexture { return NO; }
- (NSString *)description { return [NSString stringWithFormat:@"<MTLArgument %@, %ld at %ld>", _name, (long)_arg.kind, (long)_arg.index]; }
@end
@implementation MTLRenderPipelineReflection
- (NSArray<MTLArgument *> *)vertexArguments { return _vertexArguments; }
- (NSArray<MTLArgument *> *)fragmentArguments { return _fragmentArguments; }
- (NSArray *)vertexBindings { return _vertexArguments; }
- (NSArray *)fragmentBindings { return _fragmentArguments; }
@end
@implementation MTLComputePipelineReflection
- (NSArray<MTLArgument *> *)arguments { return _arguments; }
- (NSArray *)bindings { return _arguments; }
@end

/* A [[stage_in]] or [[attribute]] argument of a vertex function. */
@interface MTLVertexAttribute : NSObject {
@public
    NSString *_name;
    struct bn_attribute _a;
}
@end
@implementation MTLVertexAttribute
- (NSString *)name { return _name; }
- (NSUInteger)attributeIndex { return (NSUInteger)_a.index; }
- (MTLDataType)attributeType { return (MTLDataType)_a.data_type; }
- (BOOL)isActive { return _a.active != 0; }
- (BOOL)isPatchData { return NO; }
- (BOOL)isPatchControlPointData { return NO; }
@end

@interface MTLFunctionConstant : NSObject {
@public
    NSString *_name;
    NSUInteger _index;
    MTLDataType _type;
}
@end
@implementation MTLFunctionConstant
- (NSString *)name { return _name; }
- (MTLDataType)type { return _type; }
- (NSUInteger)index { return _index; }
- (BOOL)required { return NO; }
@end

/* ---- functions ---- */

@implementation BNMTLFunction
- (void)dealloc { bitten_metal_shader_free(_shader); }
- (NSString *)name { return _name; }
- (MTLFunctionType)functionType { return _type; }
- (NSUInteger)options { return 0; }
- (NSInteger)patchControlPointCount { return 0; }
- (NSUInteger)patchType { return 0; }
- (NSDictionary *)functionConstantsDictionary {
    NSMutableDictionary *all = [NSMutableDictionary dictionary];
    for (const struct bn_constant *c = _shader ? bitten_metal_constants(_code->_lib) : NULL; c && c->name; c++) {
        MTLFunctionConstant *k = [MTLFunctionConstant new];
        k->_name = @(c->name);
        k->_index = (NSUInteger)c->index;
        k->_type = (MTLDataType)c->data_type;
        all[k->_name] = k;
    }
    return all;
}
- (NSArray *)vertexAttributes {
    NSMutableArray *all = [NSMutableArray array];
    for (int i = 0; _shader && i < _shader->desc.attribute_count; i++) {
        MTLVertexAttribute *a = [MTLVertexAttribute new];
        a->_a = _shader->desc.attributes[i];
        a->_name = @(a->_a.name);
        [all addObject:a];
    }
    return all;
}
- (NSArray *)stageInputAttributes { return @[]; }
- (NSArray<MTLArgument *> *)_bn_arguments {
    NSMutableArray *all = [NSMutableArray array];
    for (int i = 0; _shader && i < _shader->desc.arg_count; i++) {
        MTLArgument *a = [MTLArgument new];
        a->_arg = _shader->desc.args[i];
        a->_name = @(a->_arg.name);
        [all addObject:a];
    }
    return all;
}
- (id<MTLArgumentEncoder>)newArgumentEncoderWithBufferIndex:(NSUInteger)index {
    for (int i = 0; _shader && i < _shader->desc.arg_count; i++) {
        const struct bn_arg *a = &_shader->desc.args[i];
        if (a->kind != BN_ARG_BUFFER || (NSUInteger)a->index != index || !a->member_count) continue;
        BNMTLArgumentEncoder *e = [[BNMTLArgumentEncoder alloc] initWithBNMembers:a->members count:(NSUInteger)a->member_count size:a->size
                                                                             align:a->align device:_device];
        e->_function = self;
        return e;
    }
    return nil;
}
- (id<MTLArgumentEncoder>)newArgumentEncoderWithBufferIndex:(NSUInteger)index reflection:(id *)r { return [self newArgumentEncoderWithBufferIndex:index]; }
@end

/* ---- libraries ---- */

@implementation BNMTLLibrary
- (instancetype)initWithBNLibrary:(struct bn_metal_lib *)lib device:(id<MTLDevice>)device fromSource:(BOOL)source {
    if (!(self = [super init])) return nil;
    _device = device;
    _code = [BNMTLCode new];
    _code->_lib = lib;
    _functions = [NSMutableDictionary dictionary];
    _specialized = [NSMutableDictionary dictionary];
    if (source) {
        bitten_metal_constants_ready(lib);
        [self _bn_functionsOf:_code into:_functions];
    } else {
        [self _bn_readManifest:bitten_metal_manifest(lib)];
    }
    return self;
}
- (void)_bn_functionsOf:(BNMTLCode *)code into:(NSMutableDictionary<NSString *, BNMTLFunction *> *)into {
    for (const struct bn_shader_entry *e = bitten_metal_shaders(code->_lib); e && e->name; e++) {
        BNMTLFunction *f = [self _bn_function:e of:code];
        if (f) into[f->_name] = f;
    }
}
- (BNMTLFunction *)_bn_function:(const struct bn_shader_entry *)e of:(BNMTLCode *)code {
    BNMTLFunction *f = [BNMTLFunction new];
    f->_device = _device;
    f->_code = code;
    f->_name = @(e->name);
    f->_type = (MTLFunctionType)e->stage;
    f->_shader = bitten_metal_shader(code->_lib, e);
    return f->_shader ? f : nil;
}
- (NSArray<NSString *> *)functionNames { return _functions.allKeys; }
- (NSString *)installName { return nil; }
- (NSInteger)type { return 0; }
- (id<MTLFunction>)newFunctionWithName:(NSString *)name {
    TRACE("function %s -> %p\n", name.UTF8String, (__bridge void *)_functions[name]);
    return name ? _functions[name] : nil;
}

/* The library with these values for its function constants. */
- (BNMTLCode *)_bn_codeWith:(MTLFunctionConstantValues *)values error:(NSError **)error {
    const struct bn_constant *constants = bitten_metal_constants(_code->_lib);
    NSMutableData *key = [NSMutableData data];
    BOOL any = NO;
    for (const struct bn_constant *c = constants; c && c->name; c++) {
        NSData *v = [values _bn_valueForKey:@(c->index)] ?: [values _bn_valueForKey:@(c->name)];
        uint8_t row[72] = {v != nil};
        any |= v != nil;
        if (v) memcpy(row + 1, v.bytes, MIN(v.length, sizeof row - 1));
        [key appendBytes:row length:sizeof row];
    }
    if (!any) return _code;
    @synchronized(self) {
        BNMTLCode *code = _specialized[key];
        if (code) return code;
        char why[512] = "";
        struct bn_metal_lib *lib = bitten_metal_specialize(_code->_lib, why, sizeof why);
        if (!lib) {
            TRACE("no copy for the constants: %s\n", why);
            if (error) *error = mtl_error(MTLLibraryErrorInternal, @(why));
            return nil;
        }
        code = [BNMTLCode new];
        code->_lib = lib;
        const uint8_t *row = key.bytes;
        for (const struct bn_constant *c = bitten_metal_constants(lib); c->name; c++, row += 72) {
            if (!row[0]) continue;
            memcpy(c->value, row + 1, MIN(c->size, 71u));
            *c->defined = 1;
        }
        bitten_metal_constants_ready(lib);
        _specialized[key] = code;
        return code;
    }
}
- (id<MTLFunction>)newFunctionWithName:(NSString *)name constantValues:(MTLFunctionConstantValues *)values error:(NSError **)error {
    BNMTLFunction *f = name ? _functions[name] : nil;
    TRACE("function %s (constants) -> %p\n", name.UTF8String, (__bridge void *)f);
    if (!f) {
        if (error) *error = mtl_error(MTLLibraryErrorFunctionNotFound, [@"Function not found: " stringByAppendingString:name ?: @""]);
        return nil;
    }
    if (!f->_shader || !values) return f;
    BNMTLCode *code = [self _bn_codeWith:values error:error];
    if (!code || code == _code) return code ? f : nil;
    for (const struct bn_shader_entry *e = bitten_metal_shaders(code->_lib); e->name; e++)
        if (!strcmp(e->name, name.UTF8String)) return [self _bn_function:e of:code];
    return nil;
}
- (id<MTLFunction>)newFunctionWithDescriptor:(MTLFunctionDescriptor *)d error:(NSError **)error {
    return [self newFunctionWithName:d.name constantValues:d.constantValues error:error];
}
- (id<MTLFunction>)newIntersectionFunctionWithDescriptor:(MTLIntersectionFunctionDescriptor *)d error:(NSError **)error {
    if (error) *error = mtl_error(MTLLibraryErrorUnsupported, @"ray tracing is not supported by this device");
    return nil;
}
- (void)newFunctionWithName:(NSString *)name constantValues:(MTLFunctionConstantValues *)values
          completionHandler:(void (^)(id<MTLFunction>, NSError *))handler {
    NSError *e = nil;
    id f = [self newFunctionWithName:name constantValues:values error:&e];
    handler(f, e);
}

/* The manifest: "function NAME KIND", then "arg I KIND ...", "out J ...". */
- (void)_bn_readManifest:(const char *)text {
    BNMTLFunction *cur = nil;
    for (NSString *line in [@(text) componentsSeparatedByString:@"\n"]) {
        NSArray<NSString *> *w = [line componentsSeparatedByString:@" "];
        if (w.count < 2) continue;
        if ([w[0] isEqual:@"function"] && w.count >= 3) {
            cur = [BNMTLFunction new];
            cur->_name = w[1];
            cur->_device = _device;
            cur->_code = _code;
            cur->_memoryFree = w.count >= 4 && [w[3] isEqual:@"memory-free"];
            cur->_type = [w[2] isEqual:@"vertex"] ? MTLFunctionTypeVertex : [w[2] isEqual:@"fragment"] ? MTLFunctionTypeFragment
                                                                                                        : MTLFunctionTypeKernel;
            cur->_entry = (bn_shader_fn)bitten_metal_entry(_code->_lib, w[1].UTF8String);
            if (cur->_entry) _functions[w[1]] = cur;
        } else if ([w[0] isEqual:@"arg"] && cur && w.count >= 3 && cur->_nargs < 24) {
            int slot = w[1].intValue;
            if (slot < 0 || slot >= 24) continue;
            Arg *a = &cur->_args[cur->_nargs++];
            memset(a, 0, sizeof *a);
            a->slot = slot;
            NSString *k = w[2];
            if ([k isEqual:@"vertex_id"]) a->kind = A_VERTEX_ID;
            else if ([k isEqual:@"instance_id"]) a->kind = A_INSTANCE_ID;
            else if ([k isEqual:@"position"]) a->kind = A_POSITION;
            else if ([k isEqual:@"buffer"]) a->kind = A_BUFFER;
            else if ([k isEqual:@"texture"]) a->kind = A_TEXTURE;
            else if ([k isEqual:@"sampler"]) a->kind = A_SAMPLER;
            else if ([k isEqual:@"input"]) a->kind = A_INPUT;
            else if ([k isEqual:@"attribute"]) a->kind = A_ATTRIBUTE;
            else a->kind = A_OTHER;
            if ((a->kind == A_BUFFER || a->kind == A_TEXTURE || a->kind == A_SAMPLER || a->kind == A_ATTRIBUTE) && w.count > 3)
                a->index = w[3].intValue;
            if (a->kind == A_BUFFER && [w.lastObject hasPrefix:@"words:"])
                a->readWords = strtoull([w.lastObject UTF8String] + 6, NULL, 16);
            if (a->kind == A_INPUT && w.count > 3) snprintf(a->input, sizeof a->input, "%s", w[3].UTF8String);
            if (a->kind == A_ATTRIBUTE && w.count > 4) snprintf(a->input, sizeof a->input, "%s", w[4].UTF8String);
        } else if ([w[0] isEqual:@"out"] && cur && w.count >= 3 && cur->_nouts < 16) {
            Out *o = &cur->_outs[cur->_nouts++];
            memset(o, 0, sizeof *o);
            o->position = [w[2] isEqual:@"position"];
            if ([w[2] isEqual:@"user"] && w.count >= 5) {
                snprintf(o->name, sizeof o->name, "%s", w[3].UTF8String);
                NSString *t = w[4];
                o->flat = [t hasPrefix:@"uint"] || [t hasPrefix:@"int"] || [t hasPrefix:@"ushort"] || [t hasPrefix:@"short"] ||
                          [t hasPrefix:@"uchar"] || [t hasPrefix:@"char"] || [t hasPrefix:@"bool"];
                unichar last = t.length ? [t characterAtIndex:t.length - 1] : '1';
                o->components = (last >= '2' && last <= '4') ? last - '0' : 1;
            }
        }
    }
}
@end

/* ---- pipelines ---- */

@implementation BNMTLPipeline
- (instancetype)initWithBNDescriptor:(MTLRenderPipelineDescriptor *)d device:(id<MTLDevice>)device error:(NSError **)error {
    if (!(self = [super init])) return nil;
    BNMTLFunction *vf = (BNMTLFunction *)d.vertexFunction, *ff = (BNMTLFunction *)d.fragmentFunction;
    if (![vf isKindOfClass:[BNMTLFunction class]]) {
        if (error) *error = mtl_error(MTLLibraryErrorUnsupported, @"no vertex function");
        return nil;
    }
    _device = device;
    _label = d.label;
    _vertex = vf;
    _fragment = [ff isKindOfClass:[BNMTLFunction class]] ? ff : nil;
    _fromSource = vf->_shader != NULL;
    if (_fragment && (_fragment->_shader != NULL) != _fromSource) {
        if (error) *error = mtl_error(MTLLibraryErrorUnsupported, @"one function is from source and one from a compiled library");
        return nil;
    }
    if (_fromSource) return [self _bn_link:d error:error] ? self : nil;
    MTLRenderPipelineColorAttachmentDescriptor *c = d.colorAttachments[0];
    _blend = c.blendingEnabled;
    _srcRGB = c.sourceRGBBlendFactor;
    _dstRGB = c.destinationRGBBlendFactor;
    _srcA = c.sourceAlphaBlendFactor;
    _dstA = c.destinationAlphaBlendFactor;
    _opRGB = c.rgbBlendOperation;
    _opA = c.alphaBlendOperation;
    _mask = c.writeMask;
    for (int i = 0; i < vf->_nargs; i++)
        if (vf->_args[i].kind == A_ATTRIBUTE &&
            ![self _bn_attribute:(NSUInteger)vf->_args[i].index named:vf->_args[i].input from:d.vertexDescriptor error:error]) return nil;
    /* fragment inputs to vertex outputs, by name */
    for (int i = 0; i < 24; i++) _map[i] = -1;
    for (int i = 0; _fragment && i < _fragment->_nargs && i < 24; i++) {
        Arg *a = &_fragment->_args[i];
        if (a->kind != A_INPUT) continue;
        for (int o = 0; o < vf->_nouts; o++)
            if (!strcmp(vf->_outs[o].name, a->input)) _map[i] = o;
    }
    return self;
}
/* Where the vertex function's attribute comes from. */
- (BOOL)_bn_attribute:(NSUInteger)at named:(const char *)name from:(MTLVertexDescriptor *)v error:(NSError **)error {
    MTLVertexAttributeDescriptor *a = at < BN_ATTRIBUTES ? v.attributes[at] : nil;
    if (!a || a.format == MTLVertexFormatInvalid || a.bufferIndex >= BN_BUFFERS) {
        if (error)
            *error = mtl_error(MTLLibraryErrorUnsupported, [NSString stringWithFormat:@"Vertex attribute %s(%lu) is missing from the vertex descriptor", name, (unsigned long)at]);
        return NO;
    }
    MTLVertexBufferLayoutDescriptor *l = v.layouts[a.bufferIndex];
    _pipe.attributes[at].used = 1;
    _pipe.attributes[at].format = (uint8_t)a.format;
    _pipe.attributes[at].buffer = (uint8_t)a.bufferIndex;
    _pipe.attributes[at].offset = (uint32_t)a.offset;
    _pipe.layouts[a.bufferIndex].step = (uint8_t)l.stepFunction;
    _pipe.layouts[a.bufferIndex].stride = (uint32_t)l.stride;
    _pipe.layouts[a.bufferIndex].rate = (uint32_t)l.stepRate;
    return YES;
}
- (BOOL)_bn_link:(MTLRenderPipelineDescriptor *)d error:(NSError **)error {
    _pipe.vertex = _vertex->_shader;
    _pipe.fragment = _fragment ? _fragment->_shader : NULL;
    _pipe.rasterizes = d.rasterizationEnabled;
    _pipe.alpha_to_coverage = d.alphaToCoverageEnabled;
    _pipe.alpha_to_one = d.alphaToOneEnabled;
    const char *missing = NULL;
    if (!bitten_metal_link(&_pipe, &missing)) {
        if (error)
            *error = mtl_error(MTLLibraryErrorCompileFailure, [NSString stringWithFormat:@"Fragment input(s) `user(%s)` mismatching vertex shader output type(s) or not written by vertex shader", missing]);
        return NO;
    }
    for (NSUInteger i = 0; i < BN_COLORS; i++) {
        MTLRenderPipelineColorAttachmentDescriptor *c = d.colorAttachments[i];
        _pipe.blend[i] = (struct bn_blend){
            .enabled = c.blendingEnabled, .mask = (uint8_t)c.writeMask,
            .source_rgb = (uint8_t)c.sourceRGBBlendFactor, .dest_rgb = (uint8_t)c.destinationRGBBlendFactor,
            .source_alpha = (uint8_t)c.sourceAlphaBlendFactor, .dest_alpha = (uint8_t)c.destinationAlphaBlendFactor,
            .op_rgb = (uint8_t)c.rgbBlendOperation, .op_alpha = (uint8_t)c.alphaBlendOperation,
        };
    }
    MTLVertexDescriptor *v = d.vertexDescriptor;
    const struct bn_shader_desc *desc = &_vertex->_shader->desc;
    for (int i = 0; i < desc->attribute_count; i++) {
        NSUInteger at = (NSUInteger)desc->attributes[i].index;
        if (!desc->attributes[i].active || at >= BN_ATTRIBUTES) continue;
        if (![self _bn_attribute:at named:desc->attributes[i].name from:v error:error]) return NO;
    }
    if (!mtl_gpu) return YES;
    struct bn_vk_formats f = {.depth = (uint32_t)d.depthAttachmentPixelFormat, .stencil = (uint32_t)d.stencilAttachmentPixelFormat, .samples = (uint32_t)d.rasterSampleCount};
    for (NSUInteger i = 0; i < BN_COLORS; i++) f.color[i] = (uint32_t)d.colorAttachments[i].pixelFormat;
    char why[256] = "";
    _vk = bitten_vulkan_render_pipeline(&_pipe, &f, why, sizeof why);
    if (!_vk && error) *error = mtl_error(MTLLibraryErrorInternal, @(why));
    return _vk != NULL;
}
- (void)dealloc { bitten_vulkan_pipeline_free(_vk); }
- (NSUInteger)maxTotalThreadsPerThreadgroup { return 1; }
- (BOOL)threadgroupSizeMatchesTileSize { return NO; }
- (BOOL)supportIndirectCommandBuffers { return NO; }
@end

@implementation BNMTLComputePipeline
- (void)dealloc { bitten_vulkan_pipeline_free(_vk); }
- (NSUInteger)maxTotalThreadsPerThreadgroup { return _most; }
- (NSUInteger)threadExecutionWidth { return 1; }
- (NSUInteger)staticThreadgroupMemoryLength { return 0; }
- (NSUInteger)imageblockMemoryLengthForDimensions:(MTLSize)d { return 0; }
- (BOOL)supportIndirectCommandBuffers { return NO; }
@end

/* ---- argument encoders ---- */

@implementation BNMTLArgumentEncoder
- (instancetype)initWithBNMembers:(const struct bn_member *)m count:(NSUInteger)n size:(NSUInteger)size align:(NSUInteger)align
                           device:(id<MTLDevice>)device {
    if ((self = [super init])) {
        _device = device;
        _members = malloc(n * sizeof *m + 1);
        memcpy(_members, m, n * sizeof *m);
        _count = n;
        _align = align;
        _size = (size + align - 1) / align * align;
    }
    return self;
}
/* A structure of these arguments, in the order of their indices. */
- (instancetype)initWithBNArguments:(NSArray<MTLArgumentDescriptor *> *)arguments device:(id<MTLDevice>)device {
    NSArray<MTLArgumentDescriptor *> *sorted = [arguments sortedArrayUsingComparator:^NSComparisonResult(MTLArgumentDescriptor *a, MTLArgumentDescriptor *b) {
        return a.index < b.index ? NSOrderedAscending : a.index > b.index ? NSOrderedDescending : NSOrderedSame;
    }];
    struct bn_member m[256];
    NSUInteger n = 0, at = 0;
    for (MTLArgumentDescriptor *a in sorted) {
        if (n == 256) break;
        uint32_t count = a.arrayLength ? (uint32_t)a.arrayLength : 1, size = 8;
        int32_t kind = a.dataType == MTLDataTypeTexture ? BN_ARG_TEXTURE : a.dataType == MTLDataTypeSampler ? BN_ARG_SAMPLER
                     : a.dataType == MTLDataTypePointer ? BN_ARG_BUFFER : -1;
        if (kind < 0) size = 16;
        at = (at + size - 1) / size * size;
        m[n++] = (struct bn_member){(uint32_t)a.index, (uint32_t)at, count, kind, size * count};
        at += size * count;
    }
    return [self initWithBNMembers:m count:n size:at ?: 8 align:16 device:device];
}
- (void)dealloc { free(_members); }
- (NSUInteger)encodedLength { return _size; }
- (NSUInteger)alignment { return _align; }
- (void)setArgumentBuffer:(id<MTLBuffer>)buffer offset:(NSUInteger)offset { _at = buffer ? (uint8_t *)buffer.contents + offset : NULL; }
- (void)setArgumentBuffer:(id<MTLBuffer>)buffer startOffset:(NSUInteger)offset arrayElement:(NSUInteger)i {
    [self setArgumentBuffer:buffer offset:offset + i * _size];
}
- (void *)_bn_at:(NSUInteger)index {
    for (NSUInteger i = 0; _at && i < _count; i++) {
        const struct bn_member *m = &_members[i];
        if (index >= m->id && index - m->id < m->count) return _at + m->offset + (index - m->id) * (m->kind < 0 ? m->size / m->count : 8);
    }
    return NULL;
}
- (void)_bn_set:(uint64_t)v at:(NSUInteger)index {
    void *p = [self _bn_at:index];
    if (p) memcpy(p, &v, 8);
}
- (void)setBuffer:(id<MTLBuffer>)b offset:(NSUInteger)o atIndex:(NSUInteger)i {
    [self _bn_set:b ? b.gpuAddress + o : 0 at:i];
}
- (void)setBuffers:(const id<MTLBuffer> *)b offsets:(const NSUInteger *)o withRange:(NSRange)r {
    for (NSUInteger i = 0; i < r.length; i++) [self setBuffer:b[i] offset:o[i] atIndex:r.location + i];
}
- (void)setTexture:(id<MTLTexture>)t atIndex:(NSUInteger)i {
    [self _bn_set:t ? [(BNMTLTexture *)t gpuResourceID] : 0 at:i];
}
- (void)setTextures:(const id<MTLTexture> *)t withRange:(NSRange)r {
    for (NSUInteger i = 0; i < r.length; i++) [self setTexture:t[i] atIndex:r.location + i];
}
- (void)setSamplerState:(id<MTLSamplerState>)s atIndex:(NSUInteger)i { [self _bn_set:s ? ((BNMTLSampler *)s)->_handle : 0 at:i]; }
- (void)setSamplerStates:(const id<MTLSamplerState> *)s withRange:(NSRange)r {
    for (NSUInteger i = 0; i < r.length; i++) [self setSamplerState:s[i] atIndex:r.location + i];
}
- (void *)constantDataAtIndex:(NSUInteger)i { return [self _bn_at:i]; }
@end
