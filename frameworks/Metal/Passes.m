/* Descriptors of passes, queues, stage inputs, linked functions, and of what
 * the device turns down: counters, indirect commands, tile shaders and ray
 * tracing. They keep what they are given; their copies are of their own. */
#include <objc/runtime.h>

#import "BNMetal.h"

MTLCommonCounterSet const MTLCommonCounterSetTimestamp = @"timestamp";
MTLCommonCounter const MTLCommonCounterTimestamp = @"GPUTimestamp";
/* Sent to an observer of the devices; here they neither come nor go. */
MTLDeviceNotificationName const MTLDeviceWasAddedNotification = @"MTLDeviceWasAddedNotification";
MTLDeviceNotificationName const MTLDeviceRemovalRequestedNotification = @"MTLDeviceRemovalRequestedNotification";
MTLDeviceNotificationName const MTLDeviceWasRemovedNotification = @"MTLDeviceWasRemovedNotification";

/* Another with the same values for every property that can be set. */
static id copy_of(id original) {
    id copy = [[original class] new];
    for (Class c = [original class]; c && c != [NSObject class]; c = class_getSuperclass(c)) {
        unsigned n = 0;
        objc_property_t *all = class_copyPropertyList(c, &n);
        for (unsigned i = 0; i < n; i++) {
            if (strstr(property_getAttributes(all[i]), ",R")) continue; /* only read */
            NSString *name = @(property_getName(all[i]));
            [copy setValue:[original valueForKey:name] forKey:name];
        }
        free(all);
    }
    return copy;
}
#define COPIES - (id)copyWithZone:(NSZone *)zone { return copy_of(self); }
#define PLAIN(Class) @implementation Class COPIES @end
#define MADE_BY(Class, maker) @implementation Class + (instancetype)maker { return [self new]; } @end

/* A slot is made when it is first asked for, as Apple's arrays do. */
#define ARRAY(Array, Item, N) \
@implementation Array { \
@public \
    Item *_a[N]; \
} \
- (Item *)objectAtIndexedSubscript:(NSUInteger)i { \
    if (i >= N) [NSException raise:NSRangeException format:@"index %lu out of range", (unsigned long)i]; \
    if (!_a[i]) _a[i] = [Item new]; \
    return _a[i]; \
} \
- (void)setObject:(Item *)a atIndexedSubscript:(NSUInteger)i { if (i < N) _a[i] = [a copy]; } \
- (void)_bn_takeFrom:(Array *)other { for (int i = 0; i < N; i++) _a[i] = [other->_a[i] copy]; } \
@end

/* ---- passes ---- */

#define SAMPLES(Class) \
@implementation Class \
- (instancetype)init { \
    if ((self = [super init])) _startOfEncoderSampleIndex = _endOfEncoderSampleIndex = MTLCounterDontSample; \
    return self; \
} \
COPIES \
@end
SAMPLES(MTLComputePassSampleBufferAttachmentDescriptor)
SAMPLES(MTLBlitPassSampleBufferAttachmentDescriptor)
ARRAY(MTLComputePassSampleBufferAttachmentDescriptorArray, MTLComputePassSampleBufferAttachmentDescriptor, 4)
ARRAY(MTLBlitPassSampleBufferAttachmentDescriptorArray, MTLBlitPassSampleBufferAttachmentDescriptor, 4)

@implementation MTLComputePassDescriptor
+ (MTLComputePassDescriptor *)computePassDescriptor { return [self new]; }
- (instancetype)init {
    if ((self = [super init])) _sampleBufferAttachments = [MTLComputePassSampleBufferAttachmentDescriptorArray new];
    return self;
}
- (id)copyWithZone:(NSZone *)zone {
    MTLComputePassDescriptor *d = copy_of(self);
    [d->_sampleBufferAttachments _bn_takeFrom:_sampleBufferAttachments];
    return d;
}
@end
@implementation MTLBlitPassDescriptor
+ (MTLBlitPassDescriptor *)blitPassDescriptor { return [self new]; }
- (instancetype)init {
    if ((self = [super init])) _sampleBufferAttachments = [MTLBlitPassSampleBufferAttachmentDescriptorArray new];
    return self;
}
- (id)copyWithZone:(NSZone *)zone {
    MTLBlitPassDescriptor *d = copy_of(self);
    [d->_sampleBufferAttachments _bn_takeFrom:_sampleBufferAttachments];
    return d;
}
@end
@implementation MTLCounterSampleBufferDescriptor
- (instancetype)init {
    if ((self = [super init])) _label = @"";
    return self;
}
COPIES
@end

PLAIN(MTLLogStateDescriptor)
@implementation MTLCommandQueueDescriptor
- (instancetype)init {
    if ((self = [super init])) _maxCommandBufferCount = 64;
    return self;
}
COPIES
@end

/* ---- stage inputs ---- */

@implementation MTLBufferLayoutDescriptor
- (instancetype)init {
    if ((self = [super init])) _stepFunction = MTLVertexStepFunctionPerVertex, _stepRate = 1;
    return self;
}
COPIES
@end
PLAIN(MTLAttributeDescriptor)
ARRAY(MTLBufferLayoutDescriptorArray, MTLBufferLayoutDescriptor, 31)
ARRAY(MTLAttributeDescriptorArray, MTLAttributeDescriptor, 31)
@implementation MTLStageInputOutputDescriptor
+ (MTLStageInputOutputDescriptor *)stageInputOutputDescriptor { return [self new]; }
- (instancetype)init {
    if ((self = [super init])) [self reset];
    return self;
}
- (void)reset {
    _layouts = [MTLBufferLayoutDescriptorArray new];
    _attributes = [MTLAttributeDescriptorArray new];
    _indexType = _indexBufferIndex = 0;
}
- (id)copyWithZone:(NSZone *)zone {
    MTLStageInputOutputDescriptor *d = copy_of(self);
    [d->_layouts _bn_takeFrom:_layouts];
    [d->_attributes _bn_takeFrom:_attributes];
    return d;
}
@end

/* ---- functions, archives, indirect commands, tiles ---- */

@implementation MTLFunctionDescriptor
+ (MTLFunctionDescriptor *)functionDescriptor { return [self new]; }
COPIES
@end
@implementation MTLIntersectionFunctionDescriptor
@end
@implementation MTLLinkedFunctions
+ (MTLLinkedFunctions *)linkedFunctions { return [self new]; }
COPIES
@end
PLAIN(MTLBinaryArchiveDescriptor)
PLAIN(MTLIndirectCommandBufferDescriptor)
PLAIN(MTLTileRenderPipelineColorAttachmentDescriptor)
ARRAY(MTLTileRenderPipelineColorAttachmentDescriptorArray, MTLTileRenderPipelineColorAttachmentDescriptor, 8)
@implementation MTLTileRenderPipelineDescriptor
- (instancetype)init {
    if ((self = [super init])) [self reset];
    return self;
}
- (void)reset {
    _label = nil;
    _tileFunction = nil;
    _rasterSampleCount = _maxCallStackDepth = 1;
    _maxTotalThreadsPerThreadgroup = 0;
    _colorAttachments = [MTLTileRenderPipelineColorAttachmentDescriptorArray new];
    _threadgroupSizeMatchesTileSize = _supportAddingBinaryFunctions = NO;
    _binaryArchives = _preloadedLibraries = nil;
    _linkedFunctions = nil;
}
- (id)copyWithZone:(NSZone *)zone {
    MTLTileRenderPipelineDescriptor *d = copy_of(self);
    [d->_colorAttachments _bn_takeFrom:_colorAttachments];
    return d;
}
@end

/* ---- ray tracing ---- */

PLAIN(MTLAccelerationStructureDescriptor)
@implementation MTLAccelerationStructureGeometryDescriptor
- (instancetype)init {
    if ((self = [super init])) _opaque = _allowDuplicateIntersectionFunctionInvocation = YES;
    return self;
}
COPIES
@end
@implementation MTLPrimitiveAccelerationStructureDescriptor
+ (instancetype)descriptor { return [self new]; }
- (instancetype)init {
    if ((self = [super init])) _motionEndTime = 1, _motionKeyframeCount = 1;
    return self;
}
@end
@implementation MTLInstanceAccelerationStructureDescriptor
+ (instancetype)descriptor { return [self new]; }
- (instancetype)init {
    if ((self = [super init])) _instanceDescriptorStride = 64;
    return self;
}
@end
MADE_BY(MTLMotionKeyframeData, data)
/* Points are three floats, one after the other, unless it says otherwise. */
enum { FLOAT3 = 30, FLOAT = 28 };
@implementation MTLAccelerationStructureTriangleGeometryDescriptor
+ (instancetype)descriptor { return [self new]; }
- (instancetype)init {
    if ((self = [super init])) _vertexFormat = FLOAT3, _vertexStride = 12;
    return self;
}
@end
@implementation MTLAccelerationStructureBoundingBoxGeometryDescriptor
+ (instancetype)descriptor { return [self new]; }
- (instancetype)init {
    if ((self = [super init])) _boundingBoxStride = 24;
    return self;
}
@end
@implementation MTLAccelerationStructureMotionTriangleGeometryDescriptor
+ (instancetype)descriptor { return [self new]; }
- (instancetype)init {
    if ((self = [super init])) _vertexFormat = FLOAT3, _vertexStride = 12, _vertexBuffers = @[];
    return self;
}
@end
@implementation MTLAccelerationStructureMotionBoundingBoxGeometryDescriptor
+ (instancetype)descriptor { return [self new]; }
- (instancetype)init {
    if ((self = [super init])) _boundingBoxStride = 24, _boundingBoxBuffers = @[];
    return self;
}
@end
@implementation MTLAccelerationStructureCurveGeometryDescriptor
+ (instancetype)descriptor { return [self new]; }
- (instancetype)init {
    if ((self = [super init])) _controlPointFormat = FLOAT3, _radiusFormat = FLOAT;
    return self;
}
@end
@implementation MTLAccelerationStructureMotionCurveGeometryDescriptor
+ (instancetype)descriptor { return [self new]; }
- (instancetype)init {
    if ((self = [super init])) _controlPointFormat = FLOAT3, _radiusFormat = FLOAT, _controlPointBuffers = _radiusBuffers = @[];
    return self;
}
@end
@implementation MTLIntersectionFunctionTableDescriptor
+ (MTLIntersectionFunctionTableDescriptor *)intersectionFunctionTableDescriptor { return [self new]; }
COPIES
@end
