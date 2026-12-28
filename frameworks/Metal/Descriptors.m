/* Descriptors for vertices, depth, samplers, compiling, compute and captures. */
#include <float.h>

#import "BNMetal.h"

/* A slot is made when it is first asked for, as Apple's arrays do. */
#define DESCRIPTOR_ARRAY(Array, Item, N) \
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
@end

/* ---- vertices ---- */

@implementation MTLVertexAttributeDescriptor
@synthesize format = _format, offset = _offset, bufferIndex = _bufferIndex;
- (id)copyWithZone:(NSZone *)z {
    MTLVertexAttributeDescriptor *d = [MTLVertexAttributeDescriptor new];
    d->_format = _format, d->_offset = _offset, d->_bufferIndex = _bufferIndex;
    return d;
}
@end
@implementation MTLVertexBufferLayoutDescriptor
@synthesize stride = _stride, stepRate = _stepRate, stepFunction = _stepFunction;
- (instancetype)init {
    if ((self = [super init])) _stepRate = 1, _stepFunction = MTLVertexStepFunctionPerVertex;
    return self;
}
- (id)copyWithZone:(NSZone *)z {
    MTLVertexBufferLayoutDescriptor *d = [MTLVertexBufferLayoutDescriptor new];
    d->_stride = _stride, d->_stepRate = _stepRate, d->_stepFunction = _stepFunction;
    return d;
}
@end
DESCRIPTOR_ARRAY(MTLVertexAttributeDescriptorArray, MTLVertexAttributeDescriptor, 31)
DESCRIPTOR_ARRAY(MTLVertexBufferLayoutDescriptorArray, MTLVertexBufferLayoutDescriptor, 31)
@implementation MTLVertexDescriptor {
    MTLVertexAttributeDescriptorArray *_attributes;
    MTLVertexBufferLayoutDescriptorArray *_layouts;
}
+ (MTLVertexDescriptor *)vertexDescriptor { return [self new]; }
- (instancetype)init {
    if ((self = [super init])) [self reset];
    return self;
}
- (void)reset {
    _attributes = [MTLVertexAttributeDescriptorArray new];
    _layouts = [MTLVertexBufferLayoutDescriptorArray new];
}
- (MTLVertexAttributeDescriptorArray *)attributes { return _attributes; }
- (MTLVertexBufferLayoutDescriptorArray *)layouts { return _layouts; }
- (id)copyWithZone:(NSZone *)z {
    MTLVertexDescriptor *d = [MTLVertexDescriptor new];
    for (int i = 0; i < 31; i++) d->_attributes->_a[i] = [_attributes->_a[i] copy], d->_layouts->_a[i] = [_layouts->_a[i] copy];
    return d;
}
@end

/* ---- depth and stencil ---- */

@implementation MTLStencilDescriptor
@synthesize stencilCompareFunction = _stencilCompareFunction, stencilFailureOperation = _stencilFailureOperation,
            depthFailureOperation = _depthFailureOperation, depthStencilPassOperation = _depthStencilPassOperation, readMask = _readMask,
            writeMask = _writeMask;
- (instancetype)init {
    if ((self = [super init])) _stencilCompareFunction = MTLCompareFunctionAlways, _readMask = _writeMask = UINT32_MAX;
    return self;
}
- (id)copyWithZone:(NSZone *)z {
    MTLStencilDescriptor *d = [MTLStencilDescriptor new];
    d->_stencilCompareFunction = _stencilCompareFunction, d->_stencilFailureOperation = _stencilFailureOperation;
    d->_depthFailureOperation = _depthFailureOperation, d->_depthStencilPassOperation = _depthStencilPassOperation;
    d->_readMask = _readMask, d->_writeMask = _writeMask;
    return d;
}
@end
@implementation MTLDepthStencilDescriptor {
    MTLStencilDescriptor *_front, *_back;
}
@synthesize depthCompareFunction = _depthCompareFunction, depthWriteEnabled = _depthWriteEnabled, label = _label;
- (instancetype)init {
    if ((self = [super init])) {
        _depthCompareFunction = MTLCompareFunctionAlways;
        _front = [MTLStencilDescriptor new];
        _back = [MTLStencilDescriptor new];
    }
    return self;
}
- (MTLStencilDescriptor *)frontFaceStencil { return _front; }
- (void)setFrontFaceStencil:(MTLStencilDescriptor *)s { _front = s ? [s copy] : [MTLStencilDescriptor new]; }
- (MTLStencilDescriptor *)backFaceStencil { return _back; }
- (void)setBackFaceStencil:(MTLStencilDescriptor *)s { _back = s ? [s copy] : [MTLStencilDescriptor new]; }
- (id)copyWithZone:(NSZone *)z {
    MTLDepthStencilDescriptor *d = [MTLDepthStencilDescriptor new];
    d->_depthCompareFunction = _depthCompareFunction, d->_depthWriteEnabled = _depthWriteEnabled, d->_label = _label;
    d->_front = [_front copy], d->_back = [_back copy];
    return d;
}
@end

@implementation BNMTLDepthStencil
static struct bn_stencil face(MTLStencilDescriptor *s) {
    return (struct bn_stencil){(uint8_t)s.stencilCompareFunction, (uint8_t)s.stencilFailureOperation, (uint8_t)s.depthFailureOperation,
                               (uint8_t)s.depthStencilPassOperation, s.readMask, s.writeMask, 0};
}
static BOOL does_something(struct bn_stencil s) { return s.compare != 7 || s.fail || s.depth_fail || s.pass; }
- (instancetype)initWithBNDescriptor:(MTLDepthStencilDescriptor *)d device:(id<MTLDevice>)device {
    if ((self = [super init])) {
        _device = device;
        _label = d.label;
        _compare = (uint8_t)d.depthCompareFunction;
        _write = d.depthWriteEnabled;
        _front = face(d.frontFaceStencil);
        _back = face(d.backFaceStencil);
        _stencil = does_something(_front) || does_something(_back);
    }
    return self;
}
@end

/* ---- samplers ---- */

@implementation MTLSamplerDescriptor
@synthesize minFilter = _minFilter, magFilter = _magFilter, mipFilter = _mipFilter, sAddressMode = _sAddressMode,
            tAddressMode = _tAddressMode, rAddressMode = _rAddressMode, normalizedCoordinates = _normalizedCoordinates,
            label = _label, lodAverage = _lodAverage, supportArgumentBuffers = _supportArgumentBuffers, maxAnisotropy = _maxAnisotropy,
            lodMinClamp = _lodMinClamp, lodMaxClamp = _lodMaxClamp, compareFunction = _compareFunction, borderColor = _borderColor;
- (instancetype)init {
    if ((self = [super init])) _normalizedCoordinates = YES, _maxAnisotropy = 1, _lodMaxClamp = FLT_MAX;
    return self;
}
- (id)copyWithZone:(NSZone *)zone {
    MTLSamplerDescriptor *d = [MTLSamplerDescriptor new];
    d->_minFilter = _minFilter; d->_magFilter = _magFilter; d->_mipFilter = _mipFilter;
    d->_sAddressMode = _sAddressMode; d->_tAddressMode = _tAddressMode; d->_rAddressMode = _rAddressMode;
    d->_normalizedCoordinates = _normalizedCoordinates; d->_label = _label;
    d->_lodAverage = _lodAverage; d->_supportArgumentBuffers = _supportArgumentBuffers; d->_maxAnisotropy = _maxAnisotropy;
    d->_lodMinClamp = _lodMinClamp; d->_lodMaxClamp = _lodMaxClamp;
    d->_compareFunction = _compareFunction; d->_borderColor = _borderColor;
    return d;
}
@end

/* ---- compiling and compute ---- */

@implementation MTLCompileOptions
@synthesize preprocessorMacros = _preprocessorMacros, fastMathEnabled = _fastMathEnabled, preserveInvariance = _preserveInvariance,
            allowReferencingUndefinedSymbols = _allowReferencingUndefinedSymbols, languageVersion = _languageVersion,
            libraryType = _libraryType, optimizationLevel = _optimizationLevel, mathMode = _mathMode,
            mathFloatingPointFunctions = _mathFloatingPointFunctions, compileSymbolVisibility = _compileSymbolVisibility,
            installName = _installName, libraries = _libraries, maxTotalThreadsPerThreadgroup = _maxTotalThreadsPerThreadgroup;
- (instancetype)init {
    if ((self = [super init])) _fastMathEnabled = YES, _languageVersion = MTLLanguageVersion3_1;
    return self;
}
- (id)copyWithZone:(NSZone *)z {
    MTLCompileOptions *d = [MTLCompileOptions new];
    d->_preprocessorMacros = _preprocessorMacros, d->_fastMathEnabled = _fastMathEnabled, d->_preserveInvariance = _preserveInvariance;
    d->_allowReferencingUndefinedSymbols = _allowReferencingUndefinedSymbols, d->_languageVersion = _languageVersion;
    d->_libraryType = _libraryType, d->_optimizationLevel = _optimizationLevel, d->_mathMode = _mathMode;
    d->_mathFloatingPointFunctions = _mathFloatingPointFunctions, d->_compileSymbolVisibility = _compileSymbolVisibility;
    d->_installName = _installName, d->_libraries = _libraries, d->_maxTotalThreadsPerThreadgroup = _maxTotalThreadsPerThreadgroup;
    return d;
}
@end

/* Whether a buffer changes while a pipeline uses it: nothing here depends on it. */
@interface MTLPipelineBufferDescriptor : NSObject <NSCopying>
@property NSUInteger mutability;
@end
@implementation MTLPipelineBufferDescriptor
@synthesize mutability = _mutability;
- (id)copyWithZone:(NSZone *)z {
    MTLPipelineBufferDescriptor *d = [MTLPipelineBufferDescriptor new];
    d->_mutability = _mutability;
    return d;
}
@end
@interface MTLPipelineBufferDescriptorArray : NSObject
@end
DESCRIPTOR_ARRAY(MTLPipelineBufferDescriptorArray, MTLPipelineBufferDescriptor, 31)

@implementation MTLComputePipelineDescriptor {
    MTLPipelineBufferDescriptorArray *_buffers;
}
@synthesize label = _label, computeFunction = _computeFunction, maxTotalThreadsPerThreadgroup = _maxTotalThreadsPerThreadgroup,
            threadGroupSizeIsMultipleOfThreadExecutionWidth = _threadGroupSizeIsMultipleOfThreadExecutionWidth,
            supportIndirectCommandBuffers = _supportIndirectCommandBuffers, supportAddingBinaryFunctions = _supportAddingBinaryFunctions,
            maxCallStackDepth = _maxCallStackDepth, stageInputDescriptor = _stageInputDescriptor, linkedFunctions = _linkedFunctions,
            binaryArchives = _binaryArchives, preloadedLibraries = _preloadedLibraries, insertLibraries = _insertLibraries;
- (instancetype)init {
    if ((self = [super init])) [self reset];
    return self;
}
- (void)reset {
    _buffers = [MTLPipelineBufferDescriptorArray new];
    _label = nil;
    _computeFunction = nil;
    _maxTotalThreadsPerThreadgroup = 0;
    _maxCallStackDepth = 1;
    _threadGroupSizeIsMultipleOfThreadExecutionWidth = _supportIndirectCommandBuffers = _supportAddingBinaryFunctions = NO;
    _stageInputDescriptor = _linkedFunctions = nil;
    _binaryArchives = _preloadedLibraries = _insertLibraries = nil;
}
- (id)buffers { return _buffers; }
- (id)copyWithZone:(NSZone *)z {
    MTLComputePipelineDescriptor *d = [MTLComputePipelineDescriptor new];
    d->_label = _label, d->_computeFunction = _computeFunction, d->_maxTotalThreadsPerThreadgroup = _maxTotalThreadsPerThreadgroup;
    d->_threadGroupSizeIsMultipleOfThreadExecutionWidth = _threadGroupSizeIsMultipleOfThreadExecutionWidth;
    d->_supportIndirectCommandBuffers = _supportIndirectCommandBuffers, d->_supportAddingBinaryFunctions = _supportAddingBinaryFunctions;
    d->_maxCallStackDepth = _maxCallStackDepth, d->_stageInputDescriptor = _stageInputDescriptor, d->_linkedFunctions = _linkedFunctions;
    d->_binaryArchives = _binaryArchives, d->_preloadedLibraries = _preloadedLibraries, d->_insertLibraries = _insertLibraries;
    for (int i = 0; i < 31; i++) d->_buffers->_a[i] = [_buffers->_a[i] copy];
    return d;
}
@end

@implementation MTLArgumentDescriptor
@synthesize dataType = _dataType, index = _index, arrayLength = _arrayLength, constantBlockAlignment = _constantBlockAlignment,
            access = _access, textureType = _textureType;
+ (MTLArgumentDescriptor *)argumentDescriptor { return [self new]; }
- (id)copyWithZone:(NSZone *)z {
    MTLArgumentDescriptor *d = [MTLArgumentDescriptor new];
    d->_dataType = _dataType, d->_index = _index, d->_arrayLength = _arrayLength;
    d->_constantBlockAlignment = _constantBlockAlignment, d->_access = _access, d->_textureType = _textureType;
    return d;
}
@end

/* ---- command buffers and captures ---- */

@interface MTLCommandBufferDescriptor : NSObject <NSCopying>
@property BOOL retainedReferences;
@property NSUInteger errorOptions;
@end
@implementation MTLCommandBufferDescriptor
@synthesize retainedReferences = _retainedReferences, errorOptions = _errorOptions;
- (instancetype)init {
    if ((self = [super init])) _retainedReferences = YES;
    return self;
}
- (id)copyWithZone:(NSZone *)z {
    MTLCommandBufferDescriptor *d = [MTLCommandBufferDescriptor new];
    d->_retainedReferences = _retainedReferences, d->_errorOptions = _errorOptions;
    return d;
}
@end

@implementation MTLCaptureDescriptor
@synthesize captureObject = _captureObject, destination = _destination, outputURL = _outputURL;
- (instancetype)init {
    if ((self = [super init])) _destination = 1;
    return self;
}
- (id)copyWithZone:(NSZone *)z {
    MTLCaptureDescriptor *d = [MTLCaptureDescriptor new];
    d->_captureObject = _captureObject, d->_destination = _destination, d->_outputURL = _outputURL;
    return d;
}
@end

@interface BNMTLCaptureScope : BNMTLObject
@end
@implementation BNMTLCaptureScope
- (id)commandQueue { return nil; }
- (void)beginScope {}
- (void)endScope {}
@end
@implementation MTLCaptureManager
@synthesize defaultCaptureScope = _defaultCaptureScope;
+ (MTLCaptureManager *)sharedCaptureManager {
    static MTLCaptureManager *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [MTLCaptureManager new]; });
    return shared;
}
- (id)newCaptureScopeWithDevice:(id<MTLDevice>)device {
    BNMTLCaptureScope *s = [BNMTLCaptureScope new];
    s->_device = device;
    return s;
}
- (id)newCaptureScopeWithCommandQueue:(id<MTLCommandQueue>)q { return [self newCaptureScopeWithDevice:q.device]; }
- (BOOL)supportsDestination:(NSInteger)destination { return NO; }
- (BOOL)startCaptureWithDescriptor:(MTLCaptureDescriptor *)d error:(NSError **)error {
    if (error) *error = [NSError errorWithDomain:@"MTLCaptureError" code:1 userInfo:@{NSLocalizedDescriptionKey : @"Capturing is not supported."}];
    return NO;
}
- (void)startCaptureWithDevice:(id<MTLDevice>)d {}
- (void)startCaptureWithCommandQueue:(id<MTLCommandQueue>)q {}
- (void)startCaptureWithScope:(id)s {}
- (void)stopCapture {}
- (BOOL)isCapturing { return NO; }
@end
