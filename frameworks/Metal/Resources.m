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
- (id)heap { return nil; }
- (NSUInteger)heapOffset { return 0; }
- (BOOL)isAliasable { return NO; }
- (void)makeAliasable {}
@end

@implementation BNMTLBuffer
- (void)dealloc {
    if (_deallocator) _deallocator(_bytes, _length);
    else free(_bytes);
}
- (NSUInteger)length { return _length; }
- (void *)contents { return _bytes; }
- (void)didModifyRange:(NSRange)r {}
- (void)addDebugMarker:(NSString *)marker range:(NSRange)range {}
- (void)removeAllDebugMarkers {}
- (uint64_t)gpuAddress { return (uint64_t)(uintptr_t)_bytes; }
- (NSUInteger)allocatedSize { return _length; }
- (id<MTLTexture>)newTextureWithDescriptor:(MTLTextureDescriptor *)d offset:(NSUInteger)offset bytesPerRow:(NSUInteger)row {
    if (offset >= _length || row * d.height > _length - offset) return nil;
    BNMTLTexture *t = [[BNMTLTexture alloc] initWithBNDescriptor:d device:_device bytes:(uint8_t *)_bytes + offset row:row];
    if (t) t->_buffer = self;
    return t;
}
@end

@implementation BNMTLTexture
- (instancetype)initWithBNDescriptor:(MTLTextureDescriptor *)d device:(id<MTLDevice>)dev bytes:(void *)bytes row:(NSUInteger)row {
    if (!(self = [super init])) return nil;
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
- (void)dealloc { free(_owned); }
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
- (id)iosurface { return nil; }
- (NSUInteger)iosurfacePlane { return 0; }
- (id)parentTexture { return _parent; }
- (NSUInteger)parentRelativeLevel { return _parentLevel; }
- (NSUInteger)parentRelativeSlice { return _parentSlice; }
- (id)buffer { return _buffer; }
- (NSUInteger)bufferBytesPerRow { return _buffer ? _tex.row_bytes[0] : 0; }
- (NSUInteger)allocatedSize { return _allocated; }

- (void)_bn_copy:(MTLRegion)r level:(NSUInteger)level slice:(NSUInteger)slice bytes:(void *)bytes row:(NSUInteger)row image:(NSUInteger)image out:(int)out {
    const uint32_t at[3] = {(uint32_t)r.origin.x, (uint32_t)r.origin.y, (uint32_t)r.origin.z};
    const uint32_t size[3] = {(uint32_t)r.size.width, (uint32_t)r.size.height, (uint32_t)r.size.depth};
    bitten_metal_tex_bytes(&_tex, (uint32_t)level, (uint32_t)slice, at, size, bytes, row, image, 0, out);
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
    if (!bitten_metal_tex_view(&v->_tex, (uint32_t)format, (uint32_t)type, (uint32_t)levels.location, (uint32_t)levels.length,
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
    [v _bn_describe];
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
- (uint64_t)gpuResourceID { return _word; }
@end
