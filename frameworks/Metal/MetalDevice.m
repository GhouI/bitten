/* The Metal device: what it says it can do, what it makes, command queues
 * and buffers, events, and drawables, which come from CAMetalLayer and are
 * handed back to it when presented. It is the host's graphics card, or the
 * processor where there is none that serves (vulkan.h, render.h). */
#include <objc/message.h>
#include <objc/runtime.h>

#import "BNMetal.h"

int mtl_debug = -1;
const struct bn_vk_info *mtl_gpu;

@class BNMTLDevice;
static BNMTLDevice *shared_device;

/* ---- events and fences ---- */

/* On the processor work is finished once encoded, and on the card encoders run in order: there is nothing to wait for. */
@interface BNMTLFence : BNMTLObject <MTLFence>
@end
@implementation BNMTLFence
@end

@implementation MTLSharedEventListener {
    dispatch_queue_t _queue;
}
- (instancetype)init { return [self initWithDispatchQueue:dispatch_queue_create("bitten.metal.events", DISPATCH_QUEUE_SERIAL)]; }
- (instancetype)initWithDispatchQueue:(dispatch_queue_t)queue {
    if ((self = [super init])) _queue = queue;
    return self;
}
- (dispatch_queue_t)dispatchQueue { return _queue; }
@end

@interface BNMTLEvent : BNMTLObject <MTLSharedEvent> {
@public
    struct bn_vk_event *_vk;
}
@end
@implementation BNMTLEvent {
    uint64_t _value;
    NSMutableArray *_waiting;    /* blocks that say whether they are done with */
}
- (instancetype)init {
    if ((self = [super init]) && mtl_gpu) _vk = bitten_vulkan_event();
    return self;
}
- (void)dealloc { bitten_vulkan_event_free(_vk); }
- (uint64_t)signaledValue {
    if (_vk) return bitten_vulkan_event_value(_vk);
    @synchronized(self) { return _value; }
}
- (void)setSignaledValue:(uint64_t)v {
    if (_vk) bitten_vulkan_event_set(_vk, v);
    @synchronized(self) {
        _value = v;
        [self _bn_tell:v];
    }
}
- (BOOL)_bn_tell:(uint64_t)v {
    @synchronized(self) {
        for (BOOL (^try)(uint64_t) in [_waiting copy])
            if (try(v)) [_waiting removeObject:try];
        return _waiting.count == 0;
    }
}
/* The events with listeners are looked at whenever the card has finished something. */
static NSMutableSet *listened;
- (void)_bn_listen {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        listened = [NSMutableSet set];
        [NSThread detachNewThreadWithBlock:^{
            for (uint64_t seen = 0;; seen = bitten_vulkan_progress(seen)) {
                NSArray *all;
                @synchronized([BNMTLEvent class]) { all = listened.allObjects; }
                for (BNMTLEvent *e in all)
                    if ([e _bn_tell:e.signaledValue])
                        @synchronized([BNMTLEvent class]) { [listened removeObject:e]; }
            }
        }];
    });
    @synchronized([BNMTLEvent class]) { [listened addObject:self]; }
    [self _bn_tell:self.signaledValue];
}
- (void)notifyListener:(MTLSharedEventListener *)listener atValue:(uint64_t)value block:(MTLSharedEventNotificationBlock)block {
    BOOL (^try)(uint64_t) = ^BOOL(uint64_t now) {
        if (now < value) return NO;
        dispatch_async(listener.dispatchQueue, ^{ block(self, now); });
        return YES;
    };
    @synchronized(self) {
        if (try(self.signaledValue)) return;
        if (!_waiting) _waiting = [NSMutableArray array];
        [_waiting addObject:[try copy]];
    }
    if (_vk) [self _bn_listen];
}
- (BOOL)waitUntilSignaledValue:(uint64_t)value timeoutMS:(uint64_t)ms {
    for (uint64_t i = 0; self.signaledValue < value; i++) {
        if (i >= ms) return NO;
        [NSThread sleepForTimeInterval:0.001];
    }
    return YES;
}
@end

/* Encoders that share a pass: the first clears, the rest draw over it. */
@interface BNMTLParallelEncoder : BNMTLEncoder {
@public
    MTLRenderPassDescriptor *_pass;
    BOOL _begun;
    struct bn_vk_commands *_commands;
    id _owner;
}
@end
@implementation BNMTLParallelEncoder
- (id<MTLRenderCommandEncoder>)renderCommandEncoder {
    if (_begun) {
        for (NSUInteger i = 0; i < BN_COLORS; i++) _pass.colorAttachments[i].loadAction = MTLLoadActionLoad;
        _pass.depthAttachment.loadAction = _pass.stencilAttachment.loadAction = MTLLoadActionLoad;
    }
    _begun = YES;
    return [[BNMTLRenderEncoder alloc] initWithBNPass:_pass device:_device commands:_commands];
}
@end

/* ---- command buffers and queues ---- */

@interface NSObject (BNPresent)
- (void)_bn_presentAfter:(id)queue;
@end

@interface BNMTLCommandQueue : NSObject <MTLCommandQueue> {
@public
    NSString *_label;
    __weak id<MTLDevice> _device;
    dispatch_queue_t _completion;
}
@end

@interface BNMTLCommandBuffer : NSObject <MTLCommandBuffer> {
@public
    BNMTLCommandQueue *_queue;
    NSMutableArray *_scheduled, *_completed, *_drawables, *_signals;
    MTLCommandBufferStatus _status;
    NSString *_label;
    dispatch_semaphore_t _done;
    struct bn_vk_commands *_vk;
    NSMutableArray *_events;       /* kept for as long as it may use them */
    CFTimeInterval _start, _end;
}
@end
@implementation BNMTLCommandBuffer
- (void)dealloc { bitten_vulkan_commands_free(_vk); }
- (instancetype)initWithBNQueue:(BNMTLCommandQueue *)q {
    if ((self = [super init])) {
        _queue = q;
        _scheduled = [NSMutableArray array];
        _completed = [NSMutableArray array];
        _drawables = [NSMutableArray array];
        _done = dispatch_semaphore_create(0);
        if (mtl_gpu) _vk = bitten_vulkan_commands();
    }
    return self;
}
- (NSString *)label { return _label; }
- (void)setLabel:(NSString *)l { _label = [l copy]; }
- (id<MTLDevice>)device { return _queue->_device; }
- (id<MTLCommandQueue>)commandQueue { return _queue; }
- (MTLCommandBufferStatus)status {
    @synchronized(self) { return _status; }
}
- (NSError *)error {
    if (self.status != MTLCommandBufferStatusError) return nil;
    return [NSError errorWithDomain:@"MTLCommandBufferErrorDomain" code:1 userInfo:@{NSLocalizedDescriptionKey : @"the graphics card failed"}];
}
- (NSUInteger)errorOptions { return 0; }
- (id)logs { return @[]; }
- (BOOL)retainedReferences { return YES; }
- (CFTimeInterval)kernelStartTime { return 0; }
- (CFTimeInterval)kernelEndTime { return 0; }
- (CFTimeInterval)GPUStartTime { return _start; }
- (CFTimeInterval)GPUEndTime { return _end; }
- (id<MTLRenderCommandEncoder>)renderCommandEncoderWithDescriptor:(MTLRenderPassDescriptor *)d {
    return [[BNMTLRenderEncoder alloc] initWithBNPass:d device:_queue->_device commands:_vk];
}
- (id)parallelRenderCommandEncoderWithDescriptor:(MTLRenderPassDescriptor *)d {
    BNMTLParallelEncoder *e = [BNMTLParallelEncoder new];
    e->_device = _queue->_device;
    e->_pass = [d copy];
    e->_commands = _vk;
    e->_owner = self;
    for (NSUInteger i = 0; i < BN_COLORS + 2; i++) {        /* what one of them leaves the next goes on from */
        MTLRenderPassAttachmentDescriptor *a = i < BN_COLORS ? (MTLRenderPassAttachmentDescriptor *)e->_pass.colorAttachments[i]
                                             : i == BN_COLORS ? (MTLRenderPassAttachmentDescriptor *)e->_pass.depthAttachment : e->_pass.stencilAttachment;
        if (a.storeAction == MTLStoreActionDontCare) a.storeAction = MTLStoreActionStore;
        else if (a.storeAction == MTLStoreActionMultisampleResolve) a.storeAction = MTLStoreActionStoreAndMultisampleResolve;
    }
    return e;
}
- (id<MTLBlitCommandEncoder>)blitCommandEncoder {
    BNMTLBlitEncoder *e = [BNMTLBlitEncoder new];
    e->_device = _queue->_device;
    if (_vk) e->_gpu = bitten_vulkan_encoder(_vk, NULL, false);
    return e;
}
- (id<MTLBlitCommandEncoder>)blitCommandEncoderWithDescriptor:(id)d { return [self blitCommandEncoder]; }
- (id<MTLComputeCommandEncoder>)computeCommandEncoder { return [self computeCommandEncoderWithDispatchType:MTLDispatchTypeSerial]; }
- (id<MTLComputeCommandEncoder>)computeCommandEncoderWithDispatchType:(MTLDispatchType)t {
    BNMTLComputeEncoder *e = [[BNMTLComputeEncoder alloc] initWithBNType:t commands:_vk];
    e->_device = _queue->_device;
    return e;
}
- (id<MTLComputeCommandEncoder>)computeCommandEncoderWithDescriptor:(MTLComputePassDescriptor *)d {
    return [self computeCommandEncoderWithDispatchType:d.dispatchType];
}
- (void)presentDrawable:(id<MTLDrawable>)d {
    if (d) [_drawables addObject:d];
}
- (void)presentDrawable:(id<MTLDrawable>)d atTime:(CFTimeInterval)t { [self presentDrawable:d]; }
- (void)presentDrawable:(id<MTLDrawable>)d afterMinimumDuration:(CFTimeInterval)t { [self presentDrawable:d]; }
- (void)addScheduledHandler:(MTLCommandBufferHandler)b {
    if (b) [_scheduled addObject:[b copy]];
}
- (void)addCompletedHandler:(MTLCommandBufferHandler)b {
    if (b) [_completed addObject:[b copy]];
}
- (void)enqueue {
    @synchronized(self) {
        if (_status < MTLCommandBufferStatusEnqueued) _status = MTLCommandBufferStatusEnqueued;
    }
}
/* On the processor the work was done as it was encoded: present, then report. The card is given it now. */
- (void)commit {
    @synchronized(self) {
        if (_status >= MTLCommandBufferStatusCommitted) return;
        _status = MTLCommandBufferStatusCommitted;
    }
    if (_vk) bitten_vulkan_commit(_vk, (__bridge const void *)_queue);
    for (void (^signal)(void) in _signals) signal();
    for (id d in _drawables) {
        if (_vk && [d isKindOfClass:objc_getClass("BNMTLDrawable")]) [d _bn_presentAfter:_queue];
        else [d present];
    }
    NSArray *scheduled = [_scheduled copy], *completed = [_completed copy];
    dispatch_async(_queue->_completion, ^{
        @synchronized(self) { self->_status = MTLCommandBufferStatusScheduled; }
        for (MTLCommandBufferHandler h in scheduled) h(self);
        self->_start = NSProcessInfo.processInfo.systemUptime;
        BOOL ok = !self->_vk || bitten_vulkan_wait(self->_vk);
        self->_end = NSProcessInfo.processInfo.systemUptime;
        @synchronized(self) { self->_status = ok ? MTLCommandBufferStatusCompleted : MTLCommandBufferStatusError; }
        for (MTLCommandBufferHandler h in completed) h(self);
        /* what it kept until now is let go, however long the program keeps the buffer */
        @synchronized(self) { self->_scheduled = self->_completed = self->_drawables = self->_signals = nil; }
        dispatch_semaphore_signal(self->_done);
    });
}
- (void)waitUntilScheduled {
    if (!_vk) [self waitUntilCompleted];
}
- (void)waitUntilCompleted {
    if (self.status < MTLCommandBufferStatusCommitted) return;
    dispatch_semaphore_wait(_done, DISPATCH_TIME_FOREVER);
    dispatch_semaphore_signal(_done);
}
- (void)pushDebugGroup:(NSString *)s {}
- (void)popDebugGroup {}
- (void)encodeSignalEvent:(id<MTLEvent>)e value:(uint64_t)v {
    if (![e isKindOfClass:[BNMTLEvent class]]) return;
    if (_vk) {
        [self _bn_event:(BNMTLEvent *)e value:v signals:true];
        return;
    }
    if (!_signals) _signals = [NSMutableArray array];
    [_signals addObject:^{ ((BNMTLEvent *)e).signaledValue = v; }];
}
- (void)encodeWaitForEvent:(id)e value:(uint64_t)v {
    if (_vk && [e isKindOfClass:[BNMTLEvent class]]) [self _bn_event:e value:v signals:false];
}
- (void)_bn_event:(BNMTLEvent *)e value:(uint64_t)v signals:(bool)signals {
    if (!_events) _events = [NSMutableArray array];
    [_events addObject:e];
    bitten_vulkan_encode_event(_vk, e->_vk, v, signals);
}
@end

@implementation BNMTLCommandQueue
- (NSString *)label { return _label; }
- (void)setLabel:(NSString *)l { _label = [l copy]; }
- (id<MTLDevice>)device { return _device; }
- (id<MTLCommandBuffer>)commandBuffer { return [[BNMTLCommandBuffer alloc] initWithBNQueue:self]; }
- (id<MTLCommandBuffer>)commandBufferWithUnretainedReferences { return [self commandBuffer]; }
- (id<MTLCommandBuffer>)commandBufferWithDescriptor:(id)d { return [self commandBuffer]; }
- (void)insertDebugCaptureBoundary {}
@end

/* ---- drawables ---- */

/* The frames of one layer, on the card: so many at once, whose textures are used again. */
@interface BNMTLFrames : NSObject {
@public
    dispatch_semaphore_t _free;
    NSMutableArray<BNMTLTexture *> *_textures;
    CFTimeInterval _last;
}
@end
@implementation BNMTLFrames
- (instancetype)init {
    if ((self = [super init])) {
        _free = dispatch_semaphore_create(3);
        _textures = [NSMutableArray array];
    }
    return self;
}
- (BNMTLTexture *)_bn_texture:(MTLTextureDescriptor *)d device:(id<MTLDevice>)device {
    @synchronized(self) {
        BNMTLTexture *t = _textures.lastObject;
        if (t) [_textures removeLastObject];
        if (t && t.width == d.width && t.height == d.height && t.pixelFormat == d.pixelFormat) return t;
        [_textures removeAllObjects];
    }
    return [[BNMTLTexture alloc] initWithBNDescriptor:d device:device bytes:NULL row:0];
}
@end

@interface BNMTLDrawable : NSObject <MTLDrawable> {
@public
    BNMTLTexture *_texture;
    BNMTLFrames *_frames;
    __weak id _layer;
    NSUInteger _id;
    CFTimeInterval _presented;
    NSMutableArray *_handlers;
}
@end
@implementation BNMTLDrawable
- (void)dealloc {
    if (!_frames) return;
    @synchronized(_frames) { [_frames->_textures addObject:_texture]; }
    dispatch_semaphore_signal(_frames->_free);
}
- (id<MTLTexture>)texture { return _texture; }
- (id)layer { return _layer; }
- (NSUInteger)drawableID { return _id; }
- (CFTimeInterval)presentedTime { return _presented; }
- (void)addPresentedHandler:(void (^)(id<MTLDrawable>))b {
    if (!_handlers) _handlers = [NSMutableArray array];
    if (b) [_handlers addObject:[b copy]];
}
/* The layer shows the pixels (QuartzCore turns them into its contents). */
- (void)_bn_show:(const struct bn_mtl_texture *)t {
    id layer = _layer;
    if (layer && t->data && [layer respondsToSelector:@selector(_bn_presentPixels:width:height:bytesPerRow:format:)])
        ((void (*)(id, SEL, const void *, NSUInteger, NSUInteger, NSUInteger, int))objc_msgSend)(
            layer, @selector(_bn_presentPixels:width:height:bytesPerRow:format:), t->data, (NSUInteger)t->width,
            (NSUInteger)t->height, (NSUInteger)t->bytes_per_row, t->format);
    _presented = CFAbsoluteTimeGetCurrent();
    for (void (^h)(id) in _handlers) h(self);
    _handlers = nil;
}
- (void)present { [self _bn_presentAfter:nil]; }
/* From the card the pixels are copied to memory first, once what `queue` was given is done. */
- (void)_bn_presentAfter:(id)queue {
    if (!mtl_gpu) {
        [self _bn_show:&_texture->_t];
        return;
    }
    int code = air_format(_texture->_pixelFormat);
    const uint32_t width = _texture->_tex.width, height = _texture->_tex.height, none[3] = {0, 0, 0}, size[3] = {width, height, 1};
    uint32_t row = width * bitten_metal_format((uint32_t)_texture->_pixelFormat)->bytes;
    struct bn_vk_buffer *b = bitten_vulkan_buffer((uint64_t)row * height, true, NULL);
    struct bn_vk_commands *c = b ? bitten_vulkan_commands() : NULL;
    if (!c) return;
    struct bn_vk_encoder *e = bitten_vulkan_encoder(c, NULL, false);
    bitten_vulkan_copy_bytes(e, _texture->_vk, 0, 0, none, size, b->address, row, 0, 0, true);
    bitten_vulkan_encoder_end(e);
    bitten_vulkan_commit(c, (__bridge const void *)queue);
    static dispatch_once_t once;
    static dispatch_queue_t shows;
    dispatch_once(&once, ^{ shows = dispatch_queue_create("bitten.metal.present", DISPATCH_QUEUE_SERIAL); });
    dispatch_async(shows, ^{
        const struct bn_mtl_texture t = {b->bytes, (int32_t)width, (int32_t)height, (int32_t)row, code < 0 ? 2 : code};
        if (bitten_vulkan_wait(c)) [self _bn_show:&t];
        bitten_vulkan_commands_free(c);
        bitten_vulkan_buffer_free(b, NULL, NULL);
        /* no faster than a screen would */
        BNMTLFrames *f = self->_frames;
        CFTimeInterval now = NSProcessInfo.processInfo.systemUptime, next = f ? f->_last + 1.0 / 60 : 0;
        if (next > now) [NSThread sleepForTimeInterval:next - now];
        if (f) f->_last = MAX(now, next);
    });
}
- (void)presentAtTime:(CFTimeInterval)t { [self present]; }
- (void)presentAfterMinimumDuration:(CFTimeInterval)t { [self present]; }
@end

/* Called by CAMetalLayer -nextDrawable (QuartzCore does not link Metal;
 * it finds this through the runtime). */
@interface BNMTLDrawable (BNLayer)
+ (id)_bn_drawableForLayer:(id)layer device:(id)device format:(NSUInteger)format width:(NSUInteger)width
                    height:(NSUInteger)height;
@end
static id bn_metal_new_drawable(id layer, id device, NSUInteger format, NSUInteger width, NSUInteger height);
@implementation BNMTLDrawable (BNLayer)
+ (id)_bn_drawableForLayer:(id)layer device:(id)device format:(NSUInteger)format width:(NSUInteger)width
                    height:(NSUInteger)height {
    return bn_metal_new_drawable(layer, device ?: MTLCreateSystemDefaultDevice(), format, width, height);
}
@end
static id bn_metal_new_drawable(id layer, id device, NSUInteger format, NSUInteger width, NSUInteger height) {
    static NSUInteger next = 1;
    MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:(MTLPixelFormat)format
                                                                                 width:width ? width : 1
                                                                                height:height ? height : 1
                                                                             mipmapped:NO];
    d.usage = MTLTextureUsageRenderTarget;
    BNMTLDrawable *dr = [BNMTLDrawable new];
    if (mtl_gpu) {
        static const char key;
        BNMTLFrames *f;
        @synchronized(layer) {
            f = objc_getAssociatedObject(layer, &key);
            if (!f) objc_setAssociatedObject(layer, &key, f = [BNMTLFrames new], OBJC_ASSOCIATION_RETAIN);
        }
        d.usage |= MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
        if (dispatch_semaphore_wait(f->_free, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC))) return nil;
        dr->_texture = [f _bn_texture:d device:device];
        if (dr->_texture) dr->_frames = f;
        else dispatch_semaphore_signal(f->_free);
    } else {
        dr->_texture = [[BNMTLTexture alloc] initWithBNDescriptor:d device:device bytes:NULL row:0];
    }
    if (!dr->_texture) return nil;
    dr->_texture->_framebufferOnly = YES;
    dr->_layer = layer;
    dr->_id = next++;
    return dr;
}

/* ---- the device ---- */

@interface BNMTLDevice : NSObject <MTLDevice>
@end
@implementation BNMTLDevice {
    NSMutableDictionary<NSString *, BNMTLLibrary *> *_libraries;
}
- (instancetype)init {
    if ((self = [super init])) _libraries = [NSMutableDictionary dictionary];
    return self;
}
/* Programs look for a maker in the name: for one it does not know, Blender
 * clears what it has just drawn, and its renders are black. It warns of
 * Intel's. */
- (NSString *)name { return mtl_gpu ? @(mtl_gpu->name) : @"bitten Software Renderer (AMD)"; }
- (uint64_t)registryID { return mtl_gpu ? mtl_gpu->id : 1; }
- (BOOL)hasUnifiedMemory { return !mtl_gpu || mtl_gpu->unified; }
- (BOOL)isLowPower { return mtl_gpu && mtl_gpu->low_power; }
- (BOOL)isHeadless { return NO; }
- (BOOL)isRemovable { return NO; }
- (BOOL)lowPower { return [self isLowPower]; }
- (BOOL)headless { return NO; }
- (BOOL)removable { return NO; }
- (NSUInteger)location { return 0; }
- (NSUInteger)locationNumber { return 0; }
- (uint64_t)peerGroupID { return 0; }
- (uint64_t)recommendedMaxWorkingSetSize { return mtl_gpu ? mtl_gpu->working_set : 1ULL << 30; }
- (NSUInteger)maxBufferLength { return mtl_gpu ? mtl_gpu->max_buffer : 1UL << 30; }
- (NSUInteger)maxThreadgroupMemoryLength { return mtl_gpu ? mtl_gpu->max_threadgroup_bytes : 32768; }
- (MTLSize)maxThreadsPerThreadgroup {
    return mtl_gpu ? MTLSizeMake(mtl_gpu->max_group[0], mtl_gpu->max_group[1], mtl_gpu->max_group[2]) : MTLSizeMake(1024, 1024, 1024);
}
- (NSUInteger)currentAllocatedSize { return 0; }
- (BOOL)supportsFamily:(MTLGPUFamily)f { return f == MTLGPUFamilyMac1 || f == MTLGPUFamilyMac2 || f == MTLGPUFamilyCommon1 ||
                                                f == MTLGPUFamilyCommon2 || f == MTLGPUFamilyCommon3; }
- (BOOL)supportsFeatureSet:(NSUInteger)f { return YES; }
- (BOOL)supports32BitFloatFiltering { return !mtl_gpu || mtl_gpu->float_filter; }
- (BOOL)supports32BitMSAA { return mtl_gpu && mtl_gpu->float_samples; }
- (BOOL)supportsBCTextureCompression { return mtl_gpu && mtl_gpu->bc; }
- (BOOL)supportsQueryTextureLOD { return YES; }
- (BOOL)supportsPullModelInterpolation { return NO; }
- (BOOL)supportsTextureSampleCount:(NSUInteger)c { return mtl_gpu ? c && !(c & (c - 1)) && (c & mtl_gpu->samples) : c == 1 || c == 4; }
- (BOOL)areRasterOrderGroupsSupported { return NO; }
- (BOOL)isDepth24Stencil8PixelFormatSupported { return mtl_gpu && mtl_gpu->depth24; }
- (BOOL)supportsShaderBarycentricCoordinates { return YES; }
- (BOOL)areProgrammableSamplePositionsSupported { return NO; }
- (MTLArgumentBuffersTier)argumentBuffersSupport { return MTLArgumentBuffersTier2; }
- (NSUInteger)maxArgumentBufferSamplerCount { return 1024; }
- (MTLReadWriteTextureTier)readWriteTextureSupport { return MTLReadWriteTextureTier2; }
- (NSUInteger)sparseTileSizeInBytes { return 0; }
- (BOOL)supportsCounterSampling:(NSUInteger)point { return NO; }
- (NSArray *)counterSets { return @[]; }
- (BOOL)supportsRaytracing { return NO; }
- (BOOL)supportsFunctionPointers { return NO; }
- (BOOL)supportsDynamicLibraries { return NO; }
- (BOOL)supportsRenderDynamicLibraries { return NO; }
- (BOOL)supportsPrimitiveMotionBlur { return NO; }
- (BOOL)supportsVertexAmplificationCount:(NSUInteger)n { return n == 1; }
- (NSUInteger)maximumConcurrentCompilationTaskCount { return 2; }
- (BOOL)shouldMaximizeConcurrentCompilation { return NO; }
- (void)setShouldMaximizeConcurrentCompilation:(BOOL)b {}
- (NSUInteger)minimumLinearTextureAlignmentForPixelFormat:(MTLPixelFormat)f { return 16; }
- (NSUInteger)minimumTextureBufferAlignmentForPixelFormat:(MTLPixelFormat)f { return mtl_gpu ? 256 : 16; }

- (id<MTLCommandQueue>)newCommandQueue {
    BNMTLCommandQueue *q = [BNMTLCommandQueue new];
    q->_device = self;
    q->_completion = dispatch_queue_create("bitten.metal.completion", DISPATCH_QUEUE_SERIAL);
    return q;
}
- (id<MTLCommandQueue>)newCommandQueueWithMaxCommandBufferCount:(NSUInteger)n { return [self newCommandQueue]; }
- (id<MTLCommandQueue>)newCommandQueueWithDescriptor:(id)d { return [self newCommandQueue]; }
- (id<MTLBuffer>)newBufferWithLength:(NSUInteger)n options:(MTLResourceOptions)o {
    if (mtl_gpu) return n ? [[BNMTLBuffer alloc] initWithBNLength:n mode:(MTLStorageMode)(o >> 4 & 15) bytes:NULL device:self] : nil;
    BNMTLBuffer *b = [BNMTLBuffer new];
    b->_device = self;
    b->_length = n;
    b->_storageMode = (MTLStorageMode)(o >> 4 & 15);
    /* a shader may read a whole vector at the last element */
    b->_bytes = calloc(n + 64, 1);
    return b->_bytes ? b : nil;
}
- (id<MTLBuffer>)newBufferWithBytes:(const void *)p length:(NSUInteger)n options:(MTLResourceOptions)o {
    BNMTLBuffer *b = (BNMTLBuffer *)[self newBufferWithLength:n options:o];
    if (b && p && n && b->_bytes) memcpy(b->_bytes, p, n);
    return b;
}
- (id<MTLBuffer>)newBufferWithBytesNoCopy:(void *)p length:(NSUInteger)n options:(MTLResourceOptions)o
                              deallocator:(void (^)(void *, NSUInteger))d {
    if (mtl_gpu) {
        BNMTLBuffer *b = p ? [[BNMTLBuffer alloc] initWithBNLength:n mode:(MTLStorageMode)(o >> 4 & 15) bytes:p device:self] : nil;
        if (b) b->_deallocator = [d copy];
        return b;
    }
    BNMTLBuffer *b = [BNMTLBuffer new];
    b->_device = self;
    b->_length = n;
    b->_bytes = p;
    if (d) b->_deallocator = [d copy];
    else b->_deallocator = ^(void *x, NSUInteger y) {};
    return b;
}
- (id<MTLTexture>)newTextureWithDescriptor:(MTLTextureDescriptor *)d {
    return [[BNMTLTexture alloc] initWithBNDescriptor:d device:self bytes:NULL row:0];
}
/* The texture's texels are the surface's own memory. */
- (id<MTLTexture>)newTextureWithDescriptor:(MTLTextureDescriptor *)d iosurface:(id)s plane:(NSUInteger)p {
    extern size_t IOSurfaceGetPlaneCount(void *), IOSurfaceGetWidthOfPlane(void *, size_t), IOSurfaceGetHeightOfPlane(void *, size_t),
        IOSurfaceGetBytesPerRowOfPlane(void *, size_t);
    extern void *IOSurfaceGetBaseAddressOfPlane(void *, size_t);
    void *surface = (__bridge void *)s;
    if (!s || !d || d.textureType != MTLTextureType2D || d.mipmapLevelCount != 1 || p >= MAX(IOSurfaceGetPlaneCount(surface), 1)) return nil;
    if (d.width > IOSurfaceGetWidthOfPlane(surface, p) || d.height > IOSurfaceGetHeightOfPlane(surface, p)) return nil;
    BNMTLTexture *t = [self _bn_newTexture:d bytes:IOSurfaceGetBaseAddressOfPlane(surface, p) bytesPerRow:IOSurfaceGetBytesPerRowOfPlane(surface, p) owner:s];
    if (t) {
        t->_surface = s;
        t->_surfacePlane = p;
    }
    return t;
}
/* A texture over memory that `owner` keeps alive, for CoreVideo. The name makes the result owned (+1). */
- (id<MTLTexture>)_newTextureWithPixelFormat:(NSUInteger)format width:(NSUInteger)width height:(NSUInteger)height
                                          bytes:(void *)bytes bytesPerRow:(NSUInteger)row owner:(id)owner {
    MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:(MTLPixelFormat)format width:width height:height mipmapped:NO];
    d.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite | MTLTextureUsageRenderTarget;
    return [self _bn_newTexture:d bytes:bytes bytesPerRow:row owner:owner];
}
- (BNMTLTexture *)_bn_newTexture:(MTLTextureDescriptor *)d bytes:(void *)bytes bytesPerRow:(NSUInteger)row owner:(id)owner {
    const struct bn_format *f = bitten_metal_format((uint32_t)d.pixelFormat);
    if (!f || !bytes || row < d.width * f->bytes || row > INT32_MAX) return nil;
    NSUInteger height = d.height;
    BNMTLTexture *t;
    if (mtl_gpu) {                     /* over the whole pages the bytes are in */
        uintptr_t page = 4096, start = (uintptr_t)bytes & ~(page - 1), end = ((uintptr_t)bytes + row * height + page - 1) & ~(page - 1);
        BNMTLBuffer *b = [[BNMTLBuffer alloc] initWithBNLength:end - start mode:MTLStorageModeShared bytes:(void *)start device:self];
        t = b ? [[BNMTLTexture alloc] initWithBNDescriptor:d device:self buffer:b offset:(uintptr_t)bytes - start row:row] : nil;
    } else {
        t = [[BNMTLTexture alloc] initWithBNDescriptor:d device:self bytes:bytes row:row];
    }
    if (t) t->_memoryOwner = owner;
    return t;
}
- (id<MTLSamplerState>)newSamplerStateWithDescriptor:(MTLSamplerDescriptor *)d {
    BNMTLSampler *s = [BNMTLSampler new];
    s->_device = self;
    s->_label = d.label;
    uint64_t v = 0x49;                                         /* clamp to edge on s, t, r */
    if (d.magFilter == MTLSamplerMinMagFilterLinear) v |= 1 << 9;
    if (d.minFilter == MTLSamplerMinMagFilterLinear) v |= 1 << 11;
    if (!d.normalizedCoordinates) v |= 1 << 15;
    s->_state[0] = v;
    float least = fminf(fmaxf(d.lodMinClamp, 0), 15.9f), most = fminf(fmaxf(d.lodMaxClamp, 0), 15.9f);
    NSUInteger taps = MIN(MAX(d.maxAnisotropy, 1u), 16u);
    s->_word = (d.magFilter == MTLSamplerMinMagFilterLinear ? BN_SAMP_MAG_LINEAR : 0) | (d.minFilter == MTLSamplerMinMagFilterLinear ? BN_SAMP_MIN_LINEAR : 0)
             | (uint64_t)d.mipFilter << BN_SAMP_MIP_SHIFT | (uint64_t)d.sAddressMode << BN_SAMP_S_SHIFT | (uint64_t)d.tAddressMode << BN_SAMP_T_SHIFT
             | (uint64_t)d.rAddressMode << BN_SAMP_R_SHIFT | (d.normalizedCoordinates ? 0 : BN_SAMP_PIXEL)
             | (uint64_t)d.compareFunction << BN_SAMP_COMPARE_SHIFT | (uint64_t)d.borderColor << BN_SAMP_BORDER_SHIFT
             | (uint64_t)(taps - 1) << BN_SAMP_ANISO_SHIFT | (uint64_t)(least * 16) << BN_SAMP_LOD_MIN_SHIFT | (uint64_t)(most * 16) << BN_SAMP_LOD_MAX_SHIFT;
    s->_handle = mtl_gpu ? bitten_vulkan_sampler(s->_word) : s->_word;
    return s;
}
- (id<MTLDepthStencilState>)newDepthStencilStateWithDescriptor:(MTLDepthStencilDescriptor *)d {
    return [[BNMTLDepthStencil alloc] initWithBNDescriptor:d device:self];
}
- (id<MTLArgumentEncoder>)newArgumentEncoderWithArguments:(NSArray<MTLArgumentDescriptor *> *)arguments {
    return arguments.count ? [[BNMTLArgumentEncoder alloc] initWithBNArguments:arguments device:self] : nil;
}
- (id<MTLFence>)newFence {
    BNMTLFence *f = [BNMTLFence new];
    f->_device = self;
    return f;
}
- (id<MTLEvent>)newEvent { return [self newSharedEvent]; }
- (id<MTLSharedEvent>)newSharedEvent {
    BNMTLEvent *e = [BNMTLEvent new];
    e->_device = self;
    return e;
}

- (id<MTLLibrary>)_bn_libraryWithData:(NSData *)data error:(NSError **)error {
    TRACE("library from %lu bytes\n", (unsigned long)data.length);
    if (data.length < 4 || memcmp(data.bytes, "MTLB", 4)) {
        if (error) *error = mtl_error(MTLLibraryErrorUnsupported, @"not a Metal library");
        return nil;
    }
    char why[512] = "";
    struct bn_metal_lib *l = bitten_metal_open(data.bytes, data.length, mtl_gpu != NULL, why, sizeof why);
    if (!l) {
        TRACE("library failed: %s\n", why);
        if (error) *error = mtl_error(MTLLibraryErrorUnsupported, [NSString stringWithFormat:@"cannot compile the Metal library: %s", why]);
        return nil;
    }
    return [[BNMTLLibrary alloc] initWithBNLibrary:l device:self fromSource:mtl_gpu != NULL];
}
- (id<MTLLibrary>)newLibraryWithData:(id)data error:(NSError **)error {
    /* a dispatch_data_t, which is an NSData too */
    return [self _bn_libraryWithData:[data isKindOfClass:[NSData class]] ? data : nil error:error];
}
- (id<MTLLibrary>)newLibraryWithFile:(NSString *)path error:(NSError **)error {
    TRACE("newLibraryWithFile %s\n", path.UTF8String);
    NSData *d = [NSData dataWithContentsOfFile:path];
    if (!d) {
        if (error) *error = mtl_error(MTLLibraryErrorUnsupported, [@"cannot read " stringByAppendingString:path ?: @""]);
        return nil;
    }
    return [self _bn_libraryWithData:d error:error];
}
- (id<MTLLibrary>)newLibraryWithURL:(NSURL *)url error:(NSError **)error { return [self newLibraryWithFile:url.path error:error]; }
- (id<MTLLibrary>)newDefaultLibraryWithBundle:(NSBundle *)bundle error:(NSError **)error {
    TRACE("newDefaultLibraryWithBundle %s\n", bundle.bundlePath.UTF8String);
    NSString *p = [bundle pathForResource:@"default" ofType:@"metallib"];
    if (!p) {
        if (error) *error = mtl_error(MTLLibraryErrorUnsupported, @"no default.metallib in the bundle");
        return nil;
    }
    return [self newLibraryWithFile:p error:error];
}
- (id<MTLLibrary>)newDefaultLibrary { return [self newDefaultLibraryWithBundle:[NSBundle mainBundle] error:NULL]; }
- (id<MTLLibrary>)newLibraryWithSource:(NSString *)source options:(MTLCompileOptions *)options error:(NSError **)error {
    NSData *text = [source ?: @"" dataUsingEncoding:NSUTF8StringEncoding];
    NSMutableArray<NSString *> *macros = [NSMutableArray array];
    for (NSString *name in [options.preprocessorMacros.allKeys sortedArrayUsingSelector:@selector(compare:)])
        [macros addObject:[NSString stringWithFormat:@"-D%@=%@", name, options.preprocessorMacros[name]]];
    const char *defines[macros.count + 1];
    for (NSUInteger i = 0; i < macros.count; i++) defines[i] = macros[i].UTF8String;
    defines[macros.count] = NULL;
    enum { WHY = 16384 };
    char *why = calloc(WHY, 1);
    struct bn_metal_lib *l = bitten_metal_compile(text.bytes, text.length, defines, mtl_gpu != NULL, why, WHY);
    const char *dump = getenv("BITTEN_METAL_DUMP");   /* a directory for the sources */
    if (dump) {
        static int n;
        [text writeToFile:[NSString stringWithFormat:@"%s/%04d.metal", dump, __sync_fetch_and_add(&n, 1)] atomically:NO];
    }
    TRACE("library from %lu bytes of source: %s\n", (unsigned long)text.length, l ? "compiled" : why);
    if (!l && error) *error = mtl_error(MTLLibraryErrorCompileFailure, @(why));
    free(why);
    return l ? [[BNMTLLibrary alloc] initWithBNLibrary:l device:self fromSource:YES] : nil;
}
- (void)newLibraryWithSource:(NSString *)source options:(MTLCompileOptions *)options
           completionHandler:(void (^)(id<MTLLibrary>, NSError *))handler {
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        NSError *e = nil;
        id<MTLLibrary> l = [self newLibraryWithSource:source options:options error:&e];
        handler(l, e);
    });
}

- (id<MTLRenderPipelineState>)newRenderPipelineStateWithDescriptor:(MTLRenderPipelineDescriptor *)d options:(MTLPipelineOption)o
                                                        reflection:(MTLRenderPipelineReflection **)reflection error:(NSError **)error {
    TRACE("pipeline %s + %s\n", [(BNMTLFunction *)d.vertexFunction name].UTF8String, [(BNMTLFunction *)d.fragmentFunction name].UTF8String);
    BNMTLPipeline *p = [[BNMTLPipeline alloc] initWithBNDescriptor:d device:self error:error];
    if (reflection) {
        MTLRenderPipelineReflection *r = p && p->_fromSource ? [MTLRenderPipelineReflection new] : nil;
        if (r) r->_vertexArguments = [p->_vertex _bn_arguments], r->_fragmentArguments = [p->_fragment _bn_arguments];
        *reflection = r;
    }
    return p;
}
- (id<MTLRenderPipelineState>)newRenderPipelineStateWithDescriptor:(MTLRenderPipelineDescriptor *)d error:(NSError **)error {
    return [self newRenderPipelineStateWithDescriptor:d options:0 reflection:NULL error:error];
}
- (void)newRenderPipelineStateWithDescriptor:(MTLRenderPipelineDescriptor *)d
                           completionHandler:(void (^)(id<MTLRenderPipelineState>, NSError *))h {
    NSError *e = nil;
    id p = [self newRenderPipelineStateWithDescriptor:d error:&e];
    h(p, e);
}
- (void)newRenderPipelineStateWithDescriptor:(MTLRenderPipelineDescriptor *)d options:(MTLPipelineOption)o
                           completionHandler:(void (^)(id<MTLRenderPipelineState>, MTLRenderPipelineReflection *, NSError *))h {
    NSError *e = nil;
    MTLRenderPipelineReflection *r = nil;
    id p = [self newRenderPipelineStateWithDescriptor:d options:o reflection:&r error:&e];
    h(p, r, e);
}

- (id<MTLComputePipelineState>)newComputePipelineStateWithDescriptor:(MTLComputePipelineDescriptor *)d options:(MTLPipelineOption)o
                                                          reflection:(MTLComputePipelineReflection **)reflection error:(NSError **)error {
    BNMTLFunction *f = (BNMTLFunction *)d.computeFunction;
    TRACE("compute pipeline %s\n", f.name.UTF8String);
    if (reflection) *reflection = nil;
    if (![f isKindOfClass:[BNMTLFunction class]] || f->_type != MTLFunctionTypeKernel || !f->_shader) {
        if (error)
            *error = mtl_error(MTLLibraryErrorUnsupported, f ? @"compute functions of a compiled library are not supported" : @"no compute function");
        return nil;
    }
    MTLLinkedFunctions *linked = d.linkedFunctions;
    if (linked.functions.count || linked.binaryFunctions.count || linked.privateFunctions.count) {
        if (error) *error = mtl_error(MTLLibraryErrorUnsupported, @"function pointers are not supported by this device");
        return nil;
    }
    BNMTLComputePipeline *p = [BNMTLComputePipeline new];
    p->_device = self;
    p->_label = d.label;
    p->_function = f;
    if (mtl_gpu) {
        char why[256] = "";
        p->_vk = bitten_vulkan_compute_pipeline(f->_shader, why, sizeof why);
        if (!p->_vk) {
            if (error) *error = mtl_error(MTLLibraryErrorInternal, @(why));
            return nil;
        }
    }
    p->_most = d.maxTotalThreadsPerThreadgroup ?: f->_shader->desc.max_group_threads ?: mtl_gpu ? mtl_gpu->max_group_threads : 1024;
    if (reflection) {
        MTLComputePipelineReflection *r = [MTLComputePipelineReflection new];
        r->_arguments = [f _bn_arguments];
        *reflection = r;
    }
    return p;
}
- (id<MTLComputePipelineState>)newComputePipelineStateWithFunction:(id<MTLFunction>)f options:(MTLPipelineOption)o
                                                        reflection:(MTLComputePipelineReflection **)reflection error:(NSError **)error {
    MTLComputePipelineDescriptor *d = [MTLComputePipelineDescriptor new];
    d.computeFunction = f;
    return [self newComputePipelineStateWithDescriptor:d options:o reflection:reflection error:error];
}
- (id<MTLComputePipelineState>)newComputePipelineStateWithFunction:(id<MTLFunction>)f error:(NSError **)error {
    return [self newComputePipelineStateWithFunction:f options:0 reflection:NULL error:error];
}
- (void)newComputePipelineStateWithFunction:(id<MTLFunction>)f completionHandler:(void (^)(id<MTLComputePipelineState>, NSError *))h {
    NSError *e = nil;
    id p = [self newComputePipelineStateWithFunction:f error:&e];
    h(p, e);
}
- (void)newComputePipelineStateWithDescriptor:(MTLComputePipelineDescriptor *)d options:(MTLPipelineOption)o
                            completionHandler:(void (^)(id<MTLComputePipelineState>, MTLComputePipelineReflection *, NSError *))h {
    NSError *e = nil;
    MTLComputePipelineReflection *r = nil;
    id p = [self newComputePipelineStateWithDescriptor:d options:o reflection:&r error:&e];
    h(p, r, e);
}
- (id<MTLHeap>)newHeapWithDescriptor:(MTLHeapDescriptor *)d { return mtl_heap(d, self); }
- (MTLSizeAndAlign)heapBufferSizeAndAlignWithLength:(NSUInteger)n options:(MTLResourceOptions)o { return mtl_heap_buffer(n); }
- (MTLSizeAndAlign)heapTextureSizeAndAlignWithDescriptor:(MTLTextureDescriptor *)d { return mtl_heap_texture(d, self); }

/* ---- what it does not make ---- */

static id refuse(NSError **error, NSString *what) {
    if (error) *error = mtl_error(MTLLibraryErrorUnsupported, [what stringByAppendingString:@" not supported by this device"]);
    return nil;
}
- (id)newBinaryArchiveWithDescriptor:(MTLBinaryArchiveDescriptor *)d error:(NSError **)error { return refuse(error, @"binary archives are"); }
- (id)newCounterSampleBufferWithDescriptor:(MTLCounterSampleBufferDescriptor *)d error:(NSError **)error { return refuse(error, @"counters are"); }
- (id)newLogStateWithDescriptor:(MTLLogStateDescriptor *)d error:(NSError **)error { return refuse(error, @"logging from shaders is"); }
- (id)newRenderPipelineStateWithTileDescriptor:(MTLTileRenderPipelineDescriptor *)d options:(MTLPipelineOption)o reflection:(id *)reflection
                                         error:(NSError **)error {
    if (reflection) *reflection = nil;
    return refuse(error, @"tile shaders are");
}
- (id)newIndirectCommandBufferWithDescriptor:(MTLIndirectCommandBufferDescriptor *)d maxCommandCount:(NSUInteger)n options:(MTLResourceOptions)o {
    return nil;
}
- (id)newAccelerationStructureWithDescriptor:(MTLAccelerationStructureDescriptor *)d { return nil; }
- (id)newAccelerationStructureWithSize:(NSUInteger)n { return nil; }
@end

/* A program that shares frames between OpenGL and Metal (Blender) draws with
 * OpenGL and uses Metal only to put them on the screen. bitten cannot share
 * them; with no Metal device such a program shows its frames through OpenGL
 * alone, as on an older Mac. */
extern bool bitten_metal_shows_opengl(void);

id<MTLDevice> MTLCreateSystemDefaultDevice(void) {
    TRACE("MTLCreateSystemDefaultDevice\n");
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        mtl_gpu = bitten_vulkan();
        if (!bitten_metal_shows_opengl()) shared_device = [BNMTLDevice new];
    });
    return shared_device;
}
NSArray<id<MTLDevice>> *MTLCopyAllDevices(void) {
    id<MTLDevice> device = MTLCreateSystemDefaultDevice();
    return device ? @[ device ] : @[];
}
/* Devices neither come nor go: the handler is never called. */
NSArray<id<MTLDevice>> *MTLCopyAllDevicesWithObserver(id __strong *observer, void (^handler)(id<MTLDevice>, NSString *))
    __attribute__((ns_returns_retained)) {
    if (observer) *observer = [NSObject new];
    return MTLCopyAllDevices();
}
void MTLRemoveDeviceObserver(id observer) {}
