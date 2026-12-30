/* Buffers, textures and samplers. */
#import "BNMetal.h"

@implementation BNMTLObject
- (NSString *)label { return _label; }
- (void)setLabel:(NSString *)l { _label = [l copy]; }
- (id<MTLDevice>)device { return _device; }
@end

@implementation BNMTLResource
- (MTLStorageMode)storageMode { return _storageMode; }
- (MTLPurgeableState)setPurgeableState:(MTLPurgeableState)s { return MTLPurgeableStateNonVolatile; }
- (MTLCPUCacheMode)cpuCacheMode { return MTLCPUCacheModeDefaultCache; }
- (NSUInteger)hazardTrackingMode { return 2; } /* tracked: work is done in order */
- (MTLResourceOptions)resourceOptions { return _storageMode << 4; }
- (NSUInteger)allocatedSize { return 0; }
- (id)heap { return [_share heap]; }
- (NSUInteger)heapOffset { return 0; }
- (BOOL)isAliasable { return _aliasable; }
- (void)makeAliasable {
    _aliasable = _share != nil;
    [_share giveBack];
}
@end

@implementation BNMTLBuffer
- (instancetype)initWithBNLength:(NSUInteger)n mode:(MTLStorageMode)mode bytes:(void *)bytes device:(id<MTLDevice>)dev {
    if (!(self = [super init])) return nil;
    _device = dev;
    _length = n;
    _storageMode = mode;
    _vk = bitten_vulkan_buffer(n, mode != MTLStorageModePrivate, bytes);
    if (_vk) _bytes = _vk->bytes;
    return _vk ? self : nil;
}
static void release_block(void *context) {
    void (^b)(void) = (__bridge_transfer void (^)(void))context;
    b();
}
- (void)dealloc {
    if (_vk) {
        void (^d)(void *, NSUInteger) = _deallocator;
        void *bytes = _bytes;
        NSUInteger n = _length;
        void (^then)(void) = d ? [^{ d(bytes, n); } copy] : nil;
        bitten_vulkan_buffer_free(_vk, then ? release_block : NULL, (__bridge_retained void *)then);
    } else if (_deallocator) _deallocator(_bytes, _length);
    else free(_bytes);
}
- (NSUInteger)length { return _length; }
- (void *)contents { return _bytes; }
- (void)didModifyRange:(NSRange)r {}
- (void)addDebugMarker:(NSString *)marker range:(NSRange)range {}
- (void)removeAllDebugMarkers {}
- (uint64_t)gpuAddress { return _vk ? _vk->address : (uint64_t)(uintptr_t)_bytes; }
- (NSUInteger)allocatedSize { return _length; }
- (id<MTLTexture>)newTextureWithDescriptor:(MTLTextureDescriptor *)d offset:(NSUInteger)offset bytesPerRow:(NSUInteger)row {
    if (offset >= _length || row * d.height > _length - offset) return nil;
    BNMTLTexture *t = _vk ? [[BNMTLTexture alloc] initWithBNDescriptor:d device:_device buffer:self offset:offset row:row]
                          : [[BNMTLTexture alloc] initWithBNDescriptor:d device:_device bytes:(uint8_t *)_bytes + offset row:row];
    if (t) t->_buffer = self;
    return t;
}
@end

@implementation BNMTLTexture
- (void)_bn_take:(MTLTextureDescriptor *)d device:(id<MTLDevice>)dev {
    _device = dev;
    _storageMode = d.storageMode;
    _pixelFormat = d.pixelFormat;
    _usage = d.usage;
    _tex.type = (uint32_t)d.textureType;
    _tex.width = (uint32_t)d.width;
    _tex.height = (uint32_t)d.height;
    _tex.depth = (uint32_t)d.depth;
    _tex.layers = (uint32_t)d.arrayLength;
    _tex.levels = (uint32_t)d.mipmapLevelCount;
    _tex.samples = (uint32_t)d.sampleCount;
}
- (instancetype)initWithBNDescriptor:(MTLTextureDescriptor *)d device:(id<MTLDevice>)dev buffer:(BNMTLBuffer *)b offset:(NSUInteger)offset
                                 row:(NSUInteger)row {
    if (!(self = [super init])) return nil;
    [self _bn_take:d device:dev];
    if (d.textureType == MTLTextureTypeCube || d.textureType == MTLTextureTypeCubeArray) _tex.layers *= 6;
    if (d.textureType == MTLTextureTypeTextureBuffer && !b) {
        const struct bn_format *f = bitten_metal_format((uint32_t)d.pixelFormat);
        b = f ? [[BNMTLBuffer alloc] initWithBNLength:d.width * f->bytes mode:_storageMode bytes:NULL device:dev] : nil;
    }
    _buffer = b;
    _tex.row_bytes[0] = (uint32_t)row;
    MTLTextureSwizzleChannels w = d.swizzle;
    struct bn_vk_texture_desc v = {
        .type = _tex.type, .format = (uint32_t)_pixelFormat, .width = _tex.width, .height = _tex.height, .depth = _tex.depth, .layers = _tex.layers,
        .levels = _tex.levels, .samples = _tex.samples, .usage = (uint32_t)_usage, .swizzle = {w.red, w.green, w.blue, w.alpha},
        .buffer = b ? b->_vk : NULL, .offset = offset, .row = (uint32_t)row,
    };
    memcpy(_tex.swizzle, v.swizzle, 4);
    _vk = bitten_vulkan_texture(&v);
    if (!_vk) {
        TRACE("no texture of format %lu, type %lu, %lux%lu, usage %lu\n", (unsigned long)_pixelFormat, (unsigned long)d.textureType,
              (unsigned long)d.width, (unsigned long)d.height, (unsigned long)_usage);
        return nil;
    }
    _allocated = bitten_vulkan_texture_size(_vk);
    return self;
}
- (instancetype)initWithBNDescriptor:(MTLTextureDescriptor *)d device:(id<MTLDevice>)dev bytes:(void *)bytes row:(NSUInteger)row {
    if (mtl_gpu) return [self initWithBNDescriptor:d device:dev buffer:nil offset:0 row:0];
    if (!(self = [super init])) return nil;
    [self _bn_take:d device:dev];
    uint64_t size = bitten_metal_tex_layout(&_tex, (uint32_t)_pixelFormat, (uint32_t)row);
    if (!size) {
        TRACE("no texture of format %lu, type %lu, %lux%lu\n", (unsigned long)_pixelFormat, (unsigned long)d.textureType,
              (unsigned long)d.width, (unsigned long)d.height);
        return nil;
    }
    _allocated = size;
    _tex.data = bytes ?: (_owned = calloc(size, 1));
    if (!_tex.data) return nil;
    MTLTextureSwizzleChannels w = d.swizzle;
    const uint8_t swizzle[4] = {w.red, w.green, w.blue, w.alpha};
    bitten_metal_tex_view(&_tex, (uint32_t)_pixelFormat, _tex.type, 0, _tex.levels, 0, _tex.layers, swizzle);
    [self _bn_describe];
    return self;
}
- (void)_bn_describe {
    int code = air_format(_pixelFormat);
    if (code < 0 && _tex.texel_bytes == 4) code = 2;      /* a format they lack: as BGRA8 */
    _t = (struct bn_mtl_texture){code < 0 ? NULL : _tex.data + _tex.level_offset[0], (int32_t)_tex.width, (int32_t)_tex.height,
                                 (int32_t)_tex.row_bytes[0], code};
}
- (void)dealloc {
    free(_owned);
    bitten_vulkan_texture_free(_vk);
}
- (uint64_t)gpuResourceID { return _vk ? bitten_vulkan_texture_handle(_vk) : (uint64_t)(uintptr_t)&_tex; }
- (MTLTextureType)textureType { return (MTLTextureType)_tex.type; }
- (MTLPixelFormat)pixelFormat { return _pixelFormat; }
- (NSUInteger)width { return _tex.width; }
- (NSUInteger)height { return _tex.height; }
- (NSUInteger)depth { return _tex.depth; }
- (NSUInteger)mipmapLevelCount { return _tex.levels; }
- (NSUInteger)sampleCount { return _tex.samples; }
- (NSUInteger)arrayLength { return _tex.type == BN_TEX_CUBE || _tex.type == BN_TEX_CUBE_ARRAY ? _tex.layers / 6 : _tex.layers; }
- (MTLTextureUsage)usage { return _usage; }
- (BOOL)isFramebufferOnly { return _framebufferOnly; }
- (BOOL)allowGPUOptimizedContents { return NO; }
- (BOOL)isShareable { return NO; }
- (MTLTextureSwizzleChannels)swizzle {
    const uint8_t *s = _tex.swizzle;
    return MTLTextureSwizzleChannelsMake(s[0], s[1], s[2], s[3]);
}
- (id)iosurface { return _surface ?: [_parent iosurface]; }
- (NSUInteger)iosurfacePlane { return _surface ? _surfacePlane : [_parent iosurfacePlane]; }
- (id)parentTexture { return _parent; }
- (NSUInteger)parentRelativeLevel { return _parentLevel; }
- (NSUInteger)parentRelativeSlice { return _parentSlice; }
- (id)buffer { return _buffer; }
- (NSUInteger)bufferBytesPerRow { return _buffer ? _tex.row_bytes[0] : 0; }
- (NSUInteger)allocatedSize { return _allocated; }

- (void)_bn_copy:(MTLRegion)r level:(NSUInteger)level slice:(NSUInteger)slice bytes:(void *)bytes row:(NSUInteger)row image:(NSUInteger)image out:(int)out {
    const uint32_t at[3] = {(uint32_t)r.origin.x, (uint32_t)r.origin.y, (uint32_t)r.origin.z};
    const uint32_t size[3] = {(uint32_t)r.size.width, (uint32_t)r.size.height, (uint32_t)r.size.depth};
    if (_vk) bitten_vulkan_texture_bytes(_vk, (uint32_t)level, (uint32_t)slice, at, size, bytes, row, image, out);
    else bitten_metal_tex_bytes(&_tex, (uint32_t)level, (uint32_t)slice, at, size, bytes, row, image, 0, out);
}
- (void)replaceRegion:(MTLRegion)r mipmapLevel:(NSUInteger)level withBytes:(const void *)bytes bytesPerRow:(NSUInteger)row {
    [self _bn_copy:r level:level slice:0 bytes:(void *)bytes row:row image:0 out:0];
}
- (void)replaceRegion:(MTLRegion)r mipmapLevel:(NSUInteger)level slice:(NSUInteger)slice withBytes:(const void *)bytes
          bytesPerRow:(NSUInteger)row bytesPerImage:(NSUInteger)image {
    [self _bn_copy:r level:level slice:slice bytes:(void *)bytes row:row image:image out:0];
}
- (void)getBytes:(void *)bytes bytesPerRow:(NSUInteger)row fromRegion:(MTLRegion)r mipmapLevel:(NSUInteger)level {
    [self _bn_copy:r level:level slice:0 bytes:bytes row:row image:0 out:1];
}
- (void)getBytes:(void *)bytes bytesPerRow:(NSUInteger)row bytesPerImage:(NSUInteger)image fromRegion:(MTLRegion)r
     mipmapLevel:(NSUInteger)level slice:(NSUInteger)slice {
    [self _bn_copy:r level:level slice:slice bytes:bytes row:row image:image out:1];
}

- (id<MTLTexture>)newTextureViewWithPixelFormat:(MTLPixelFormat)format textureType:(MTLTextureType)type
                                         levels:(NSRange)levels slices:(NSRange)slices swizzle:(MTLTextureSwizzleChannels)w {
    BNMTLTexture *v = [BNMTLTexture new];
    const uint8_t swizzle[4] = {w.red, w.green, w.blue, w.alpha};
    v->_tex = _tex;
    if (_vk) {
        v->_vk = bitten_vulkan_texture_view(_vk, (uint32_t)format, (uint32_t)type, (uint32_t)levels.location, (uint32_t)levels.length, (uint32_t)slices.location,
                                            (uint32_t)slices.length, swizzle);
        v->_tex.type = (uint32_t)type;
        v->_tex.width = MAX(_tex.width >> levels.location, 1u), v->_tex.height = MAX(_tex.height >> levels.location, 1u);
        v->_tex.depth = MAX(_tex.depth >> levels.location, 1u);
        v->_tex.levels = (uint32_t)levels.length, v->_tex.layers = (uint32_t)slices.length;
        for (int i = 0; i < 4; i++) v->_tex.swizzle[i] = swizzle[i] < 2 ? swizzle[i] : _tex.swizzle[swizzle[i] - 2];
    }
    if (_vk ? !v->_vk : !bitten_metal_tex_view(&v->_tex, (uint32_t)format, (uint32_t)type, (uint32_t)levels.location, (uint32_t)levels.length,
                               (uint32_t)slices.location, (uint32_t)slices.length, swizzle)) {
        TRACE("no view of format %lu as %lu\n", (unsigned long)_pixelFormat, (unsigned long)format);
        return nil;
    }
    v->_device = _device;
    v->_storageMode = _storageMode;
    v->_pixelFormat = format;
    v->_usage = _usage;
    v->_parent = self;
    v->_parentLevel = levels.location;
    v->_parentSlice = slices.location;
    if (!_vk) [v _bn_describe];
    return v;
}
- (id<MTLTexture>)newTextureViewWithPixelFormat:(MTLPixelFormat)format textureType:(MTLTextureType)type
                                         levels:(NSRange)levels slices:(NSRange)slices {
    return [self newTextureViewWithPixelFormat:format textureType:type levels:levels slices:slices
                                       swizzle:MTLTextureSwizzleChannelsMake(MTLTextureSwizzleRed, MTLTextureSwizzleGreen,
                                                                             MTLTextureSwizzleBlue, MTLTextureSwizzleAlpha)];
}
- (id<MTLTexture>)newTextureViewWithPixelFormat:(MTLPixelFormat)format {
    return [self newTextureViewWithPixelFormat:format textureType:self.textureType levels:NSMakeRange(0, _tex.levels)
                                        slices:NSMakeRange(0, _tex.layers)];
}
@end

@implementation BNMTLSampler
- (uint64_t)gpuResourceID { return _handle; }
@end
