// Heaps and what they count; descriptors of passes and of what the device turns
// down, which say so instead of making something that does not work.
#import <Metal/Metal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

@interface NSObject (Device)
- (id)newLogStateWithDescriptor:(MTLLogStateDescriptor *)d error:(NSError **)error;
- (id)newCounterSampleBufferWithDescriptor:(MTLCounterSampleBufferDescriptor *)d error:(NSError **)error;
- (id)newIndirectCommandBufferWithDescriptor:(MTLIndirectCommandBufferDescriptor *)d maxCommandCount:(NSUInteger)n options:(MTLResourceOptions)o;
- (id)newCommandQueueWithDescriptor:(MTLCommandQueueDescriptor *)d;
- (id)computeCommandEncoderWithDescriptor:(MTLComputePassDescriptor *)d;
- (MTLDispatchType)dispatchType;
- (id)newFunctionWithDescriptor:(MTLFunctionDescriptor *)d error:(NSError **)error;
- (id)heap;
- (void)makeAliasable;
- (BOOL)isAliasable;
@end

static void heaps(id<MTLDevice> dev) {
    MTLHeapDescriptor *d = [MTLHeapDescriptor new];
    CHECK(d.storageMode == MTLStorageModePrivate && d.type == MTLHeapTypeAutomatic);
    CHECK(![(id)dev newHeapWithDescriptor:d]); /* no size */
    d.resourceOptions = MTLResourceStorageModeShared;
    d.size = 1 << 20;
    CHECK(d.storageMode == MTLStorageModeShared && [d copy] != d && [[d copy] size] == 1 << 20);
    id<MTLHeap> heap = [(id)dev newHeapWithDescriptor:d];
    CHECK(heap.size == 1 << 20 && heap.usedSize == 0 && heap.device == dev && [heap maxAvailableSizeWithAlignment:4096] == 1 << 20);

    MTLSizeAndAlign one = [(id)dev heapBufferSizeAndAlignWithLength:1000 options:0];
    CHECK(one.size >= 1000 && one.align && one.size % one.align == 0);
    @autoreleasepool {
        id<MTLBuffer> b = [heap newBufferWithLength:1000 options:MTLResourceStorageModeShared];
        CHECK(b.length == 1000 && heap.usedSize == one.size && [(id)b heap] == heap);
        memset(b.contents, 7, 1000);
        id<MTLBuffer> other = [heap newBufferWithLength:1000 options:MTLResourceStorageModeShared];
        CHECK(heap.usedSize == 2 * one.size && ((uint8_t *)other.contents)[0] != 7 && ((uint8_t *)b.contents)[999] == 7);
        CHECK(![(id)other isAliasable]);
        [(id)other makeAliasable]; /* its place may be given to another */
        CHECK([(id)other isAliasable] && heap.usedSize == one.size);
        CHECK(![heap newBufferWithLength:1 << 20 options:0]);                           /* no room */
        CHECK(![heap newBufferWithLength:16 options:MTLResourceStorageModePrivate]);    /* another kind of memory */
        b = other = nil;
    }
    CHECK(heap.usedSize == 0);

    MTLTextureDescriptor *t = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:64 height:64 mipmapped:NO];
    t.storageMode = MTLStorageModeShared;
    MTLSizeAndAlign size = [(id)dev heapTextureSizeAndAlignWithDescriptor:t];
    CHECK(size.size >= 64 * 64 * 4 && size.align);
    d.size = size.size;
    heap = [(id)dev newHeapWithDescriptor:d];
    @autoreleasepool {
        id<MTLTexture> texture = [heap newTextureWithDescriptor:t]; /* the size it said is enough, for one */
        CHECK(texture.width == 64 && ![heap newTextureWithDescriptor:t]);
        texture = nil;
    }
    CHECK(heap.usedSize == 0);
    d.type = MTLHeapTypePlacement;
    CHECK(![(id)dev newHeapWithDescriptor:d]);
}

static void passes(id<MTLDevice> dev) {
    MTLCommandQueueDescriptor *q = [MTLCommandQueueDescriptor new];
    CHECK(q.maxCommandBufferCount == 64);
    id<MTLCommandQueue> queue = [(id)dev newCommandQueueWithDescriptor:q];
    MTLComputePassDescriptor *pass = [MTLComputePassDescriptor computePassDescriptor];
    CHECK(pass.dispatchType == MTLDispatchTypeSerial && pass.sampleBufferAttachments[0].endOfEncoderSampleIndex == MTLCounterDontSample);
    pass.dispatchType = MTLDispatchTypeConcurrent;
    pass.sampleBufferAttachments[1].startOfEncoderSampleIndex = 3;
    pass = [pass copy];
    CHECK(pass.dispatchType == MTLDispatchTypeConcurrent && pass.sampleBufferAttachments[1].startOfEncoderSampleIndex == 3);
    id encoder = [(id)[queue commandBuffer] computeCommandEncoderWithDescriptor:pass];
    CHECK([encoder dispatchType] == MTLDispatchTypeConcurrent);
    [encoder endEncoding];
    CHECK([MTLBlitPassDescriptor blitPassDescriptor].sampleBufferAttachments[0].sampleBuffer == nil);

    MTLStageInputOutputDescriptor *in = [MTLStageInputOutputDescriptor stageInputOutputDescriptor];
    in.layouts[2].stride = 24;
    in.attributes[5].bufferIndex = 2;
    MTLStageInputOutputDescriptor *same = [in copy];
    [in reset];
    CHECK(same.layouts[2].stride == 24 && same.layouts[2].stepRate == 1 && same.attributes[5].bufferIndex == 2 && in.layouts[2].stride == 0);
}

static void refused(id<MTLDevice> dev) {
    NSError *error = nil;
    CHECK(![(id)dev newCounterSampleBufferWithDescriptor:[MTLCounterSampleBufferDescriptor new] error:&error] && error);
    error = nil;
    CHECK(![(id)dev newLogStateWithDescriptor:[MTLLogStateDescriptor new] error:&error] && error);
    CHECK(![(id)dev newIndirectCommandBufferWithDescriptor:[MTLIndirectCommandBufferDescriptor new] maxCommandCount:4 options:0]);

    MTLAccelerationStructureTriangleGeometryDescriptor *g = [MTLAccelerationStructureTriangleGeometryDescriptor descriptor];
    CHECK(g.opaque && g.vertexStride == 12);
    g.triangleCount = 12;
    g.label = @"box";
    g = [g copy];
    CHECK(g.triangleCount == 12 && [g.label isEqualToString:@"box"]);
    MTLPrimitiveAccelerationStructureDescriptor *p = [MTLPrimitiveAccelerationStructureDescriptor descriptor];
    p.geometryDescriptors = @[ g ];
    p.usage = 2;
    p = [p copy];
    CHECK(p.usage == 2 && p.geometryDescriptors[0] == g && p.motionKeyframeCount == 1);

    NSString *source = @"#include <metal_stdlib>\nusing namespace metal;\nkernel void k(device int *a [[buffer(0)]], uint i [[thread_position_in_grid]]) { a[i] = 1; }";
    id<MTLLibrary> library = [dev newLibraryWithSource:source options:nil error:&error];
    if (!library) return; /* nothing here compiles shaders */
    MTLFunctionDescriptor *f = [MTLFunctionDescriptor functionDescriptor];
    f.name = @"k";
    id<MTLFunction> k = [(id)library newFunctionWithDescriptor:f error:&error];
    CHECK([k.name isEqualToString:@"k"]);
    MTLComputePipelineDescriptor *c = [MTLComputePipelineDescriptor new];
    c.computeFunction = k;
    c.linkedFunctions = [MTLLinkedFunctions linkedFunctions];
    CHECK([dev newComputePipelineStateWithDescriptor:c options:0 reflection:NULL error:&error]);
    ((MTLLinkedFunctions *)c.linkedFunctions).functions = @[ k ];
    MTLLinkedFunctions *linked = [MTLLinkedFunctions linkedFunctions];
    linked.functions = @[ k ];
    c.linkedFunctions = linked;
    error = nil;
    CHECK(![dev newComputePipelineStateWithDescriptor:c options:0 reflection:NULL error:&error] && error);
}

int main(void) {
    @autoreleasepool {
        id<MTLDevice> dev = MTLCreateSystemDefaultDevice();
        heaps(dev);
        passes(dev);
        refused(dev);
        CHECK(MTLCommonCounterSetTimestamp && MTLCommonCounterTimestamp && MTLDeviceWasRemovedNotification);
    }
    puts("heaps ok");
    return 0;
}
