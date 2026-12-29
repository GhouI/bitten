/* Heaps: a size, and what of it is taken. The buffers and textures made from
 * one are the device's own; the heap counts them until they are gone or are
 * said to be aliasable. */
#import "BNMetal.h"

enum { ALIGNMENT = 256 };
static NSUInteger rounded(NSUInteger n) { return (n + ALIGNMENT - 1) & ~(NSUInteger)(ALIGNMENT - 1); }

@implementation MTLHeapDescriptor
- (instancetype)init {
    if ((self = [super init])) _storageMode = MTLStorageModePrivate;
    return self;
}
- (MTLResourceOptions)resourceOptions { return _cpuCacheMode | _storageMode << 4 | _hazardTrackingMode << 8; }
- (void)setResourceOptions:(MTLResourceOptions)o {
    _cpuCacheMode = (MTLCPUCacheMode)(o & 15);
    _storageMode = (MTLStorageMode)(o >> 4 & 15);
    _hazardTrackingMode = o >> 8 & 3;
}
- (id)copyWithZone:(NSZone *)zone {
    MTLHeapDescriptor *d = [[self class] new];
    d->_size = _size, d->_type = _type;
    d.resourceOptions = self.resourceOptions;
    return d;
}
@end

@interface BNMTLHeap : BNMTLObject <MTLHeap> {
@public
    MTLHeapDescriptor *_d;
    NSUInteger _used;
}
@end

/* What one resource has of a heap. */
@interface BNMTLHeapShare : NSObject {
@public
    BNMTLHeap *_heap;
    NSUInteger _size;
}
@end
@implementation BNMTLHeapShare
- (void)giveBack {
    @synchronized(_heap) {
        _heap->_used -= _size;
        _size = 0;
    }
}
- (void)dealloc { [self giveBack]; }
- (id<MTLHeap>)heap { return _heap; }
@end

@implementation BNMTLHeap
- (MTLStorageMode)storageMode { return _d.storageMode; }
- (MTLCPUCacheMode)cpuCacheMode { return _d.cpuCacheMode; }
- (NSUInteger)hazardTrackingMode { return _d.hazardTrackingMode ?: 1; } /* a heap's resources are untracked unless it says otherwise */
- (MTLResourceOptions)resourceOptions { return _d.resourceOptions; }
- (MTLHeapType)type { return _d.type; }
- (NSUInteger)size { return _d.size; }
- (NSUInteger)currentAllocatedSize { return _d.size; }
- (NSUInteger)usedSize {
    @synchronized(self) { return _used; }
}
- (MTLPurgeableState)setPurgeableState:(MTLPurgeableState)s { return MTLPurgeableStateNonVolatile; }
- (NSUInteger)maxAvailableSizeWithAlignment:(NSUInteger)alignment {
    NSUInteger left = _d.size - self.usedSize;
    return alignment ? left / alignment * alignment : left;
}
- (BNMTLHeapShare *)take:(NSUInteger)size {
    BNMTLHeapShare *share = nil;
    @synchronized(self) {
        if (size <= _d.size - _used) {
            share = [BNMTLHeapShare new];
            share->_heap = self;
            share->_size = size;
            _used += size;
        }
    }
    return share;
}
- (id<MTLBuffer>)newBufferWithLength:(NSUInteger)n options:(MTLResourceOptions)o {
    if (!n || (MTLStorageMode)(o >> 4 & 15) != _d.storageMode) return nil;
    BNMTLHeapShare *share = [self take:rounded(n)];
    BNMTLBuffer *b = share ? (BNMTLBuffer *)[_device newBufferWithLength:n options:o] : nil;
    if (b) b->_share = share;
    return b;
}
- (id<MTLTexture>)newTextureWithDescriptor:(MTLTextureDescriptor *)d {
    if (d.storageMode != _d.storageMode) return nil;
    BNMTLTexture *t = (BNMTLTexture *)[_device newTextureWithDescriptor:d];
    if (t) t->_share = [self take:rounded(t.allocatedSize)];
    return t && t->_share ? t : nil;
}
@end

id<MTLHeap> mtl_heap(MTLHeapDescriptor *d, id<MTLDevice> device) {
    if (!d.size || d.type != MTLHeapTypeAutomatic || d.storageMode == MTLStorageModeMemoryless) return nil;
    BNMTLHeap *h = [BNMTLHeap new];
    h->_device = device;
    h->_d = [d copy];
    return h;
}
MTLSizeAndAlign mtl_heap_buffer(NSUInteger length) { return (MTLSizeAndAlign){rounded(length), ALIGNMENT}; }
/* Only a texture knows its size. */
MTLSizeAndAlign mtl_heap_texture(MTLTextureDescriptor *d, id<MTLDevice> device) {
    @autoreleasepool {
        BNMTLTexture *t = (BNMTLTexture *)[device newTextureWithDescriptor:d];
        return (MTLSizeAndAlign){rounded(t.allocatedSize), t ? ALIGNMENT : 0};
    }
}
