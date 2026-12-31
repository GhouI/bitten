/* Metal: a software device (frameworks/Metal). Buffers and textures live in
 * memory; shaders are the program's own, compiled to x86-64 from its Metal
 * source (tools/metal/source.py) or its metallib (tools/metal-compile.py)
 * and run on the processor. */
#ifndef BITTEN_METAL_H
#define BITTEN_METAL_H
#import <Foundation/Foundation.h>

#pragma clang assume_nonnull begin

typedef NS_ENUM(NSUInteger, MTLPixelFormat) {
    MTLPixelFormatInvalid = 0, MTLPixelFormatA8Unorm = 1, MTLPixelFormatR8Unorm = 10, MTLPixelFormatR8Unorm_sRGB = 11,
    MTLPixelFormatR8Snorm = 12, MTLPixelFormatR8Uint = 13, MTLPixelFormatR8Sint = 14, MTLPixelFormatR16Unorm = 20,
    MTLPixelFormatR16Snorm = 22, MTLPixelFormatR16Uint = 23, MTLPixelFormatR16Sint = 24, MTLPixelFormatR16Float = 25,
    MTLPixelFormatRG8Unorm = 30, MTLPixelFormatRG8Unorm_sRGB = 31, MTLPixelFormatRG8Snorm = 32, MTLPixelFormatRG8Uint = 33,
    MTLPixelFormatRG8Sint = 34, MTLPixelFormatR32Uint = 53, MTLPixelFormatR32Sint = 54, MTLPixelFormatR32Float = 55,
    MTLPixelFormatRG16Unorm = 60, MTLPixelFormatRG16Snorm = 62, MTLPixelFormatRG16Uint = 63, MTLPixelFormatRG16Sint = 64,
    MTLPixelFormatRG16Float = 65, MTLPixelFormatRGBA8Unorm = 70, MTLPixelFormatRGBA8Unorm_sRGB = 71,
    MTLPixelFormatRGBA8Snorm = 72, MTLPixelFormatRGBA8Uint = 73, MTLPixelFormatRGBA8Sint = 74, MTLPixelFormatBGRA8Unorm = 80,
    MTLPixelFormatBGRA8Unorm_sRGB = 81, MTLPixelFormatRGB10A2Unorm = 90, MTLPixelFormatRGB10A2Uint = 91,
    MTLPixelFormatRG11B10Float = 92, MTLPixelFormatRGB9E5Float = 93, MTLPixelFormatBGR10A2Unorm = 94,
    MTLPixelFormatRG32Uint = 103, MTLPixelFormatRG32Sint = 104, MTLPixelFormatRG32Float = 105, MTLPixelFormatRGBA16Unorm = 110,
    MTLPixelFormatRGBA16Snorm = 112, MTLPixelFormatRGBA16Uint = 113, MTLPixelFormatRGBA16Sint = 114,
    MTLPixelFormatRGBA16Float = 115, MTLPixelFormatRGBA32Uint = 123, MTLPixelFormatRGBA32Sint = 124,
    MTLPixelFormatRGBA32Float = 125, MTLPixelFormatDepth16Unorm = 250, MTLPixelFormatDepth32Float = 252,
    MTLPixelFormatStencil8 = 253, MTLPixelFormatDepth24Unorm_Stencil8 = 255, MTLPixelFormatDepth32Float_Stencil8 = 260,
    MTLPixelFormatX32_Stencil8 = 261,
};
typedef NS_ENUM(NSUInteger, MTLTextureType) {
    MTLTextureType1D = 0, MTLTextureType1DArray = 1, MTLTextureType2D = 2, MTLTextureType2DArray = 3,
    MTLTextureType2DMultisample = 4, MTLTextureTypeCube = 5, MTLTextureTypeCubeArray = 6, MTLTextureType3D = 7,
    MTLTextureType2DMultisampleArray = 8, MTLTextureTypeTextureBuffer = 9,
};
typedef NS_OPTIONS(NSUInteger, MTLTextureUsage) {
    MTLTextureUsageUnknown = 0, MTLTextureUsageShaderRead = 1, MTLTextureUsageShaderWrite = 2,
    MTLTextureUsageRenderTarget = 4, MTLTextureUsagePixelFormatView = 0x10,
};
typedef NS_ENUM(NSUInteger, MTLStorageMode) {
    MTLStorageModeShared = 0, MTLStorageModeManaged = 1, MTLStorageModePrivate = 2, MTLStorageModeMemoryless = 3,
};
typedef NS_ENUM(NSUInteger, MTLCPUCacheMode) { MTLCPUCacheModeDefaultCache = 0, MTLCPUCacheModeWriteCombined = 1 };
typedef NS_OPTIONS(NSUInteger, MTLResourceOptions) { MTLResourceStorageModeShared = 0, MTLResourceStorageModePrivate = 2 << 4 };
typedef NS_ENUM(NSUInteger, MTLLoadAction) { MTLLoadActionDontCare = 0, MTLLoadActionLoad = 1, MTLLoadActionClear = 2 };
typedef NS_ENUM(NSUInteger, MTLStoreAction) { MTLStoreActionDontCare = 0, MTLStoreActionStore = 1, MTLStoreActionMultisampleResolve = 2,
    MTLStoreActionStoreAndMultisampleResolve = 3 };
typedef NS_ENUM(NSUInteger, MTLBlendFactor) {
    MTLBlendFactorZero = 0, MTLBlendFactorOne = 1, MTLBlendFactorSourceColor = 2, MTLBlendFactorOneMinusSourceColor = 3,
    MTLBlendFactorSourceAlpha = 4, MTLBlendFactorOneMinusSourceAlpha = 5,
    MTLBlendFactorDestinationColor = 6, MTLBlendFactorOneMinusDestinationColor = 7, MTLBlendFactorDestinationAlpha = 8,
    MTLBlendFactorOneMinusDestinationAlpha = 9, MTLBlendFactorSourceAlphaSaturated = 10, MTLBlendFactorBlendColor = 11,
    MTLBlendFactorOneMinusBlendColor = 12, MTLBlendFactorBlendAlpha = 13, MTLBlendFactorOneMinusBlendAlpha = 14,
    MTLBlendFactorSource1Color = 15, MTLBlendFactorOneMinusSource1Color = 16, MTLBlendFactorSource1Alpha = 17,
    MTLBlendFactorOneMinusSource1Alpha = 18,
};
typedef NS_ENUM(NSUInteger, MTLBlendOperation) { MTLBlendOperationAdd = 0, MTLBlendOperationSubtract = 1,
    MTLBlendOperationReverseSubtract = 2, MTLBlendOperationMin = 3, MTLBlendOperationMax = 4 };
typedef NS_OPTIONS(NSUInteger, MTLColorWriteMask) {
    MTLColorWriteMaskNone = 0, MTLColorWriteMaskAlpha = 1, MTLColorWriteMaskBlue = 2, MTLColorWriteMaskGreen = 4,
    MTLColorWriteMaskRed = 8, MTLColorWriteMaskAll = 0xf,
};
typedef NS_ENUM(NSUInteger, MTLCompareFunction) {
    MTLCompareFunctionNever = 0, MTLCompareFunctionLess = 1, MTLCompareFunctionEqual = 2, MTLCompareFunctionLessEqual = 3,
    MTLCompareFunctionGreater = 4, MTLCompareFunctionNotEqual = 5, MTLCompareFunctionGreaterEqual = 6, MTLCompareFunctionAlways = 7,
};
typedef NS_ENUM(NSUInteger, MTLStencilOperation) {
    MTLStencilOperationKeep = 0, MTLStencilOperationZero = 1, MTLStencilOperationReplace = 2, MTLStencilOperationIncrementClamp = 3,
    MTLStencilOperationDecrementClamp = 4, MTLStencilOperationInvert = 5, MTLStencilOperationIncrementWrap = 6,
    MTLStencilOperationDecrementWrap = 7,
};
typedef NS_ENUM(NSUInteger, MTLVertexFormat) {
    MTLVertexFormatInvalid = 0, MTLVertexFormatUChar2 = 1, MTLVertexFormatUChar3 = 2, MTLVertexFormatUChar4 = 3, MTLVertexFormatChar2 = 4,
    MTLVertexFormatChar3 = 5, MTLVertexFormatChar4 = 6, MTLVertexFormatUChar2Normalized = 7, MTLVertexFormatUChar3Normalized = 8,
    MTLVertexFormatUChar4Normalized = 9, MTLVertexFormatChar2Normalized = 10, MTLVertexFormatChar3Normalized = 11,
    MTLVertexFormatChar4Normalized = 12, MTLVertexFormatUShort2 = 13, MTLVertexFormatUShort3 = 14, MTLVertexFormatUShort4 = 15,
    MTLVertexFormatShort2 = 16, MTLVertexFormatShort3 = 17, MTLVertexFormatShort4 = 18, MTLVertexFormatUShort2Normalized = 19,
    MTLVertexFormatUShort3Normalized = 20, MTLVertexFormatUShort4Normalized = 21, MTLVertexFormatShort2Normalized = 22,
    MTLVertexFormatShort3Normalized = 23, MTLVertexFormatShort4Normalized = 24, MTLVertexFormatHalf2 = 25, MTLVertexFormatHalf3 = 26,
    MTLVertexFormatHalf4 = 27, MTLVertexFormatFloat = 28, MTLVertexFormatFloat2 = 29, MTLVertexFormatFloat3 = 30, MTLVertexFormatFloat4 = 31,
    MTLVertexFormatInt = 32, MTLVertexFormatInt2 = 33, MTLVertexFormatInt3 = 34, MTLVertexFormatInt4 = 35, MTLVertexFormatUInt = 36,
    MTLVertexFormatUInt2 = 37, MTLVertexFormatUInt3 = 38, MTLVertexFormatUInt4 = 39, MTLVertexFormatInt1010102Normalized = 40,
    MTLVertexFormatUInt1010102Normalized = 41, MTLVertexFormatUChar4Normalized_BGRA = 42, MTLVertexFormatUChar = 45, MTLVertexFormatChar = 46,
    MTLVertexFormatUCharNormalized = 47, MTLVertexFormatCharNormalized = 48, MTLVertexFormatUShort = 49, MTLVertexFormatShort = 50,
    MTLVertexFormatUShortNormalized = 51, MTLVertexFormatShortNormalized = 52, MTLVertexFormatHalf = 53,
};
typedef NS_ENUM(NSUInteger, MTLVertexStepFunction) {
    MTLVertexStepFunctionConstant = 0, MTLVertexStepFunctionPerVertex = 1, MTLVertexStepFunctionPerInstance = 2,
};
typedef NS_ENUM(NSUInteger, MTLDepthClipMode) { MTLDepthClipModeClip = 0, MTLDepthClipModeClamp = 1 };
typedef NS_ENUM(NSUInteger, MTLVisibilityResultMode) {
    MTLVisibilityResultModeDisabled = 0, MTLVisibilityResultModeBoolean = 1, MTLVisibilityResultModeCounting = 2,
};
typedef NS_ENUM(NSUInteger, MTLSamplerBorderColor) {
    MTLSamplerBorderColorTransparentBlack = 0, MTLSamplerBorderColorOpaqueBlack = 1, MTLSamplerBorderColorOpaqueWhite = 2,
};
typedef NS_ENUM(uint8_t, MTLTextureSwizzle) {
    MTLTextureSwizzleZero = 0, MTLTextureSwizzleOne = 1, MTLTextureSwizzleRed = 2, MTLTextureSwizzleGreen = 3,
    MTLTextureSwizzleBlue = 4, MTLTextureSwizzleAlpha = 5,
};
typedef struct { MTLTextureSwizzle red, green, blue, alpha; } MTLTextureSwizzleChannels;
static inline MTLTextureSwizzleChannels MTLTextureSwizzleChannelsMake(MTLTextureSwizzle r, MTLTextureSwizzle g, MTLTextureSwizzle b,
                                                                      MTLTextureSwizzle a) {
    MTLTextureSwizzleChannels c = {r, g, b, a};
    return c;
}
typedef NS_ENUM(NSUInteger, MTLPrimitiveTopologyClass) {
    MTLPrimitiveTopologyClassUnspecified = 0, MTLPrimitiveTopologyClassPoint = 1, MTLPrimitiveTopologyClassLine = 2,
    MTLPrimitiveTopologyClassTriangle = 3,
};
typedef NS_OPTIONS(NSUInteger, MTLBlitOption) {
    MTLBlitOptionNone = 0, MTLBlitOptionDepthFromDepthStencil = 1, MTLBlitOptionStencilFromDepthStencil = 2,
};
typedef NS_OPTIONS(NSUInteger, MTLPipelineOption) {
    MTLPipelineOptionNone = 0, MTLPipelineOptionArgumentInfo = 1, MTLPipelineOptionBufferTypeInfo = 2,
};
typedef NS_ENUM(NSUInteger, MTLArgumentType) {
    MTLArgumentTypeBuffer = 0, MTLArgumentTypeThreadgroupMemory = 1, MTLArgumentTypeTexture = 2, MTLArgumentTypeSampler = 3,
};
typedef NS_ENUM(NSUInteger, MTLArgumentAccess) {
    MTLArgumentAccessReadOnly = 0, MTLArgumentAccessReadWrite = 1, MTLArgumentAccessWriteOnly = 2,
};
typedef NS_ENUM(NSUInteger, MTLArgumentBuffersTier) { MTLArgumentBuffersTier1 = 0, MTLArgumentBuffersTier2 = 1 };
typedef NS_ENUM(NSUInteger, MTLReadWriteTextureTier) {
    MTLReadWriteTextureTierNone = 0, MTLReadWriteTextureTier1 = 1, MTLReadWriteTextureTier2 = 2,
};
typedef NS_ENUM(NSUInteger, MTLDispatchType) { MTLDispatchTypeSerial = 0, MTLDispatchTypeConcurrent = 1 };
typedef NS_ENUM(NSUInteger, MTLLanguageVersion) {
    MTLLanguageVersion1_1 = (1 << 16) + 1, MTLLanguageVersion1_2 = (1 << 16) + 2, MTLLanguageVersion2_0 = 2 << 16,
    MTLLanguageVersion2_1 = (2 << 16) + 1, MTLLanguageVersion2_2 = (2 << 16) + 2, MTLLanguageVersion2_3 = (2 << 16) + 3,
    MTLLanguageVersion2_4 = (2 << 16) + 4, MTLLanguageVersion3_0 = 3 << 16, MTLLanguageVersion3_1 = (3 << 16) + 1,
};
typedef NS_ENUM(NSUInteger, MTLLibraryError) {
    MTLLibraryErrorUnsupported = 1, MTLLibraryErrorInternal = 2, MTLLibraryErrorCompileFailure = 3, MTLLibraryErrorCompileWarning = 4,
    MTLLibraryErrorFunctionNotFound = 5, MTLLibraryErrorFileNotFound = 6,
};
typedef NS_ENUM(NSUInteger, MTLDataType) {
    MTLDataTypeNone = 0, MTLDataTypeStruct = 1, MTLDataTypeArray = 2, MTLDataTypeFloat = 3, MTLDataTypeFloat2 = 4, MTLDataTypeFloat3 = 5,
    MTLDataTypeFloat4 = 6, MTLDataTypeFloat4x4 = 15, MTLDataTypeInt = 29, MTLDataTypeUInt = 33, MTLDataTypeUShort = 41,
    MTLDataTypeBool = 53, MTLDataTypeTexture = 58, MTLDataTypeSampler = 59, MTLDataTypePointer = 60,
};

typedef struct { double red, green, blue, alpha; } MTLClearColor;
static inline MTLClearColor MTLClearColorMake(double r, double g, double b, double a) {
    MTLClearColor c = {r, g, b, a};
    return c;
}

typedef NS_ENUM(NSUInteger, MTLPrimitiveType) {
    MTLPrimitiveTypePoint = 0, MTLPrimitiveTypeLine = 1, MTLPrimitiveTypeLineStrip = 2, MTLPrimitiveTypeTriangle = 3,
    MTLPrimitiveTypeTriangleStrip = 4,
};
typedef NS_ENUM(NSUInteger, MTLIndexType) { MTLIndexTypeUInt16 = 0, MTLIndexTypeUInt32 = 1 };
typedef NS_ENUM(NSUInteger, MTLCullMode) { MTLCullModeNone = 0, MTLCullModeFront = 1, MTLCullModeBack = 2 };
typedef NS_ENUM(NSUInteger, MTLWinding) { MTLWindingClockwise = 0, MTLWindingCounterClockwise = 1 };
typedef NS_ENUM(NSUInteger, MTLTriangleFillMode) { MTLTriangleFillModeFill = 0, MTLTriangleFillModeLines = 1 };
typedef NS_ENUM(NSUInteger, MTLSamplerMinMagFilter) { MTLSamplerMinMagFilterNearest = 0, MTLSamplerMinMagFilterLinear = 1 };
typedef NS_ENUM(NSUInteger, MTLSamplerMipFilter) {
    MTLSamplerMipFilterNotMipmapped = 0, MTLSamplerMipFilterNearest = 1, MTLSamplerMipFilterLinear = 2,
};
typedef NS_ENUM(NSUInteger, MTLSamplerAddressMode) {
    MTLSamplerAddressModeClampToEdge = 0, MTLSamplerAddressModeMirrorClampToEdge = 1, MTLSamplerAddressModeRepeat = 2,
    MTLSamplerAddressModeMirrorRepeat = 3, MTLSamplerAddressModeClampToZero = 4, MTLSamplerAddressModeClampToBorderColor = 5,
};
typedef NS_ENUM(NSUInteger, MTLCommandBufferStatus) {
    MTLCommandBufferStatusNotEnqueued = 0, MTLCommandBufferStatusEnqueued = 1, MTLCommandBufferStatusCommitted = 2,
    MTLCommandBufferStatusScheduled = 3, MTLCommandBufferStatusCompleted = 4, MTLCommandBufferStatusError = 5,
};
typedef NS_ENUM(NSUInteger, MTLFunctionType) { MTLFunctionTypeVertex = 1, MTLFunctionTypeFragment = 2, MTLFunctionTypeKernel = 3 };
typedef NS_ENUM(NSUInteger, MTLPurgeableState) {
    MTLPurgeableStateKeepCurrent = 1, MTLPurgeableStateNonVolatile = 2, MTLPurgeableStateVolatile = 3, MTLPurgeableStateEmpty = 4,
};
typedef NS_ENUM(NSInteger, MTLGPUFamily) {
    MTLGPUFamilyApple1 = 1001, MTLGPUFamilyApple7 = 1007, MTLGPUFamilyMac1 = 2001, MTLGPUFamilyMac2 = 2002,
    MTLGPUFamilyCommon1 = 3001, MTLGPUFamilyCommon2 = 3002, MTLGPUFamilyCommon3 = 3003, MTLGPUFamilyMetal3 = 5001,
};

typedef struct { NSUInteger x, y, z; } MTLOrigin;
typedef struct { NSUInteger width, height, depth; } MTLSize;
typedef struct { MTLOrigin origin; MTLSize size; } MTLRegion;
typedef struct { double originX, originY, width, height, znear, zfar; } MTLViewport;
typedef struct { NSUInteger x, y, width, height; } MTLScissorRect;
static inline MTLOrigin MTLOriginMake(NSUInteger x, NSUInteger y, NSUInteger z) { MTLOrigin o = {x, y, z}; return o; }
static inline MTLSize MTLSizeMake(NSUInteger w, NSUInteger h, NSUInteger d) { MTLSize s = {w, h, d}; return s; }
typedef struct { uint32_t vertexCount, instanceCount, vertexStart, baseInstance; } MTLDrawPrimitivesIndirectArguments;
typedef struct {
    uint32_t indexCount, instanceCount, indexStart;
    int32_t baseVertex;
    uint32_t baseInstance;
} MTLDrawIndexedPrimitivesIndirectArguments;
typedef struct { uint32_t threadgroupsPerGrid[3]; } MTLDispatchThreadgroupsIndirectArguments;
static inline MTLRegion MTLRegionMake3D(NSUInteger x, NSUInteger y, NSUInteger z, NSUInteger w, NSUInteger h, NSUInteger d) {
    MTLRegion r = {{x, y, z}, {w, h, d}};
    return r;
}
static inline MTLRegion MTLRegionMake2D(NSUInteger x, NSUInteger y, NSUInteger w, NSUInteger h) {
    MTLRegion r = {{x, y, 0}, {w, h, 1}};
    return r;
}

@protocol MTLDevice, MTLCommandQueue, MTLCommandBuffer, MTLTexture, MTLBuffer, MTLFunction, MTLLibrary,
    MTLRenderPipelineState, MTLSamplerState, MTLRenderCommandEncoder, MTLBlitCommandEncoder, MTLDrawable, MTLComputePipelineState,
    MTLComputeCommandEncoder, MTLDepthStencilState, MTLFence, MTLEvent, MTLSharedEvent, MTLArgumentEncoder;
@class MTLTextureDescriptor, MTLRenderPassDescriptor, MTLRenderPipelineDescriptor, MTLSamplerDescriptor,
    MTLFunctionConstantValues, MTLCompileOptions, MTLComputePipelineDescriptor, MTLDepthStencilDescriptor, MTLVertexDescriptor,
    MTLRenderPipelineReflection, MTLComputePipelineReflection, MTLArgumentDescriptor, MTLSharedEventListener;

@protocol MTLResource <NSObject>
@property (nullable, copy) NSString *label;
@property (readonly) id<MTLDevice> device;
@property (readonly) MTLStorageMode storageMode;
- (MTLPurgeableState)setPurgeableState:(MTLPurgeableState)state;
@end

@protocol MTLBuffer <MTLResource>
@property (readonly) NSUInteger length;
- (void *)contents __attribute__((objc_returns_inner_pointer));
- (void)didModifyRange:(NSRange)range;
- (nullable id<MTLTexture>)newTextureWithDescriptor:(MTLTextureDescriptor *)descriptor offset:(NSUInteger)offset bytesPerRow:(NSUInteger)bpr;
@property (readonly) uint64_t gpuAddress;
@end

@protocol MTLTexture <MTLResource>
@property (readonly) MTLTextureType textureType;
@property (readonly) MTLPixelFormat pixelFormat;
@property (readonly) NSUInteger width, height, depth, mipmapLevelCount, sampleCount, arrayLength;
@property (readonly) MTLTextureUsage usage;
@property (readonly, getter=isFramebufferOnly) BOOL framebufferOnly;
- (void)replaceRegion:(MTLRegion)region mipmapLevel:(NSUInteger)level withBytes:(const void *)bytes bytesPerRow:(NSUInteger)bpr;
- (void)replaceRegion:(MTLRegion)region mipmapLevel:(NSUInteger)level slice:(NSUInteger)slice withBytes:(const void *)bytes
          bytesPerRow:(NSUInteger)bpr bytesPerImage:(NSUInteger)bpi;
- (void)getBytes:(void *)bytes bytesPerRow:(NSUInteger)bpr fromRegion:(MTLRegion)region mipmapLevel:(NSUInteger)level;
- (void)getBytes:(void *)bytes bytesPerRow:(NSUInteger)bpr bytesPerImage:(NSUInteger)bpi fromRegion:(MTLRegion)region
     mipmapLevel:(NSUInteger)level slice:(NSUInteger)slice;
- (nullable id<MTLTexture>)newTextureViewWithPixelFormat:(MTLPixelFormat)pixelFormat;
- (nullable id<MTLTexture>)newTextureViewWithPixelFormat:(MTLPixelFormat)pixelFormat textureType:(MTLTextureType)type
                                                  levels:(NSRange)levels slices:(NSRange)slices;
- (nullable id<MTLTexture>)newTextureViewWithPixelFormat:(MTLPixelFormat)pixelFormat textureType:(MTLTextureType)type
                                                  levels:(NSRange)levels slices:(NSRange)slices swizzle:(MTLTextureSwizzleChannels)swizzle;
@end

@protocol MTLDepthStencilState <NSObject>
@property (nullable, readonly) NSString *label;
@property (readonly) id<MTLDevice> device;
@end
@protocol MTLFence <NSObject>
@property (nullable, copy) NSString *label;
@property (readonly) id<MTLDevice> device;
@end
@protocol MTLEvent <NSObject>
@property (nullable, copy) NSString *label;
@property (nullable, readonly) id<MTLDevice> device;
@end
typedef void (^MTLSharedEventNotificationBlock)(id<MTLSharedEvent> event, uint64_t value);
@protocol MTLSharedEvent <MTLEvent>
@property uint64_t signaledValue;
- (void)notifyListener:(MTLSharedEventListener *)listener atValue:(uint64_t)value block:(MTLSharedEventNotificationBlock)block;
@end

@protocol MTLSamplerState <NSObject>
@property (nullable, readonly) NSString *label;
@property (readonly) id<MTLDevice> device;
@end

@protocol MTLFunction <NSObject>
@property (nullable, copy) NSString *label;
@property (readonly) id<MTLDevice> device;
@property (readonly) MTLFunctionType functionType;
@property (readonly) NSString *name;
- (nullable id<MTLArgumentEncoder>)newArgumentEncoderWithBufferIndex:(NSUInteger)index;
@end

@protocol MTLLibrary <NSObject>
@property (nullable, copy) NSString *label;
@property (readonly) id<MTLDevice> device;
@property (readonly) NSArray<NSString *> *functionNames;
- (nullable id<MTLFunction>)newFunctionWithName:(NSString *)functionName;
- (nullable id<MTLFunction>)newFunctionWithName:(NSString *)name constantValues:(MTLFunctionConstantValues *)values
                                          error:(NSError **)error;
@end

@protocol MTLRenderPipelineState <NSObject>
@property (nullable, readonly) NSString *label;
@property (readonly) id<MTLDevice> device;
@end
@protocol MTLComputePipelineState <NSObject>
@property (nullable, readonly) NSString *label;
@property (readonly) id<MTLDevice> device;
@property (readonly) NSUInteger maxTotalThreadsPerThreadgroup, threadExecutionWidth, staticThreadgroupMemoryLength;
@end

/* Fills a buffer that a shader sees as a structure of resources. */
@protocol MTLArgumentEncoder <NSObject>
@property (nullable, copy) NSString *label;
@property (readonly) id<MTLDevice> device;
@property (readonly) NSUInteger encodedLength, alignment;
- (void)setArgumentBuffer:(nullable id<MTLBuffer>)buffer offset:(NSUInteger)offset;
- (void)setArgumentBuffer:(nullable id<MTLBuffer>)buffer startOffset:(NSUInteger)offset arrayElement:(NSUInteger)element;
- (void)setBuffer:(nullable id<MTLBuffer>)buffer offset:(NSUInteger)offset atIndex:(NSUInteger)index;
- (void)setTexture:(nullable id<MTLTexture>)texture atIndex:(NSUInteger)index;
- (void)setTextures:(const id<MTLTexture> _Nullable *_Nonnull)textures withRange:(NSRange)range;
- (void)setSamplerState:(nullable id<MTLSamplerState>)sampler atIndex:(NSUInteger)index;
- (void)setSamplerStates:(const id<MTLSamplerState> _Nullable *_Nonnull)samplers withRange:(NSRange)range;
- (void *)constantDataAtIndex:(NSUInteger)index;
@end

@protocol MTLCommandEncoder <NSObject>
@property (nullable, copy) NSString *label;
@property (readonly) id<MTLDevice> device;
- (void)endEncoding;
- (void)pushDebugGroup:(NSString *)string;
- (void)popDebugGroup;
- (void)insertDebugSignpost:(NSString *)string;
@end

@protocol MTLRenderCommandEncoder <MTLCommandEncoder>
- (void)setRenderPipelineState:(id<MTLRenderPipelineState>)state;
- (void)setVertexBuffer:(nullable id<MTLBuffer>)buffer offset:(NSUInteger)offset atIndex:(NSUInteger)index;
- (void)setVertexBufferOffset:(NSUInteger)offset atIndex:(NSUInteger)index;
- (void)setVertexBytes:(const void *)bytes length:(NSUInteger)length atIndex:(NSUInteger)index;
- (void)setVertexTexture:(nullable id<MTLTexture>)texture atIndex:(NSUInteger)index;
- (void)setVertexSamplerState:(nullable id<MTLSamplerState>)sampler atIndex:(NSUInteger)index;
- (void)setFragmentBuffer:(nullable id<MTLBuffer>)buffer offset:(NSUInteger)offset atIndex:(NSUInteger)index;
- (void)setFragmentBufferOffset:(NSUInteger)offset atIndex:(NSUInteger)index;
- (void)setFragmentBytes:(const void *)bytes length:(NSUInteger)length atIndex:(NSUInteger)index;
- (void)setFragmentTexture:(nullable id<MTLTexture>)texture atIndex:(NSUInteger)index;
- (void)setFragmentSamplerState:(nullable id<MTLSamplerState>)sampler atIndex:(NSUInteger)index;
- (void)setViewport:(MTLViewport)viewport;
- (void)setViewports:(const MTLViewport *)viewports count:(NSUInteger)count;
- (void)setScissorRect:(MTLScissorRect)rect;
- (void)setCullMode:(MTLCullMode)cullMode;
- (void)setFrontFacingWinding:(MTLWinding)winding;
- (void)setTriangleFillMode:(MTLTriangleFillMode)mode;
- (void)setBlendColorRed:(float)red green:(float)green blue:(float)blue alpha:(float)alpha;
- (void)setDepthStencilState:(nullable id<MTLDepthStencilState>)state;
- (void)setStencilReferenceValue:(uint32_t)value;
- (void)setDepthBias:(float)bias slopeScale:(float)scale clamp:(float)clamp;
- (void)setDepthClipMode:(MTLDepthClipMode)mode;
- (void)setVisibilityResultMode:(MTLVisibilityResultMode)mode offset:(NSUInteger)offset;
- (void)drawPrimitives:(MTLPrimitiveType)type vertexStart:(NSUInteger)start vertexCount:(NSUInteger)count;
- (void)drawPrimitives:(MTLPrimitiveType)type vertexStart:(NSUInteger)start vertexCount:(NSUInteger)count
         instanceCount:(NSUInteger)instances;
- (void)drawPrimitives:(MTLPrimitiveType)type vertexStart:(NSUInteger)start vertexCount:(NSUInteger)count
         instanceCount:(NSUInteger)instances baseInstance:(NSUInteger)base;
- (void)drawIndexedPrimitives:(MTLPrimitiveType)type indexCount:(NSUInteger)count indexType:(MTLIndexType)indexType
                  indexBuffer:(id<MTLBuffer>)indexBuffer indexBufferOffset:(NSUInteger)offset;
- (void)drawIndexedPrimitives:(MTLPrimitiveType)type indexCount:(NSUInteger)count indexType:(MTLIndexType)indexType
                  indexBuffer:(id<MTLBuffer>)indexBuffer indexBufferOffset:(NSUInteger)offset
                instanceCount:(NSUInteger)instances;
- (void)drawIndexedPrimitives:(MTLPrimitiveType)type indexCount:(NSUInteger)count indexType:(MTLIndexType)indexType
                  indexBuffer:(id<MTLBuffer>)indexBuffer indexBufferOffset:(NSUInteger)offset
                instanceCount:(NSUInteger)instances baseVertex:(NSInteger)baseVertex baseInstance:(NSUInteger)baseInstance;
- (void)drawPrimitives:(MTLPrimitiveType)type indirectBuffer:(id<MTLBuffer>)buffer indirectBufferOffset:(NSUInteger)offset;
- (void)drawIndexedPrimitives:(MTLPrimitiveType)type indexType:(MTLIndexType)indexType indexBuffer:(id<MTLBuffer>)indexBuffer
            indexBufferOffset:(NSUInteger)indexOffset indirectBuffer:(id<MTLBuffer>)buffer indirectBufferOffset:(NSUInteger)offset;
@end

@protocol MTLComputeCommandEncoder <MTLCommandEncoder>
- (void)setComputePipelineState:(id<MTLComputePipelineState>)state;
- (void)setBuffer:(nullable id<MTLBuffer>)buffer offset:(NSUInteger)offset atIndex:(NSUInteger)index;
- (void)setBufferOffset:(NSUInteger)offset atIndex:(NSUInteger)index;
- (void)setBytes:(const void *)bytes length:(NSUInteger)length atIndex:(NSUInteger)index;
- (void)setTexture:(nullable id<MTLTexture>)texture atIndex:(NSUInteger)index;
- (void)setSamplerState:(nullable id<MTLSamplerState>)sampler atIndex:(NSUInteger)index;
- (void)setThreadgroupMemoryLength:(NSUInteger)length atIndex:(NSUInteger)index;
- (void)dispatchThreadgroups:(MTLSize)groups threadsPerThreadgroup:(MTLSize)size;
- (void)dispatchThreads:(MTLSize)threads threadsPerThreadgroup:(MTLSize)size;
- (void)dispatchThreadgroupsWithIndirectBuffer:(id<MTLBuffer>)buffer indirectBufferOffset:(NSUInteger)offset
                         threadsPerThreadgroup:(MTLSize)size;
- (void)memoryBarrierWithScope:(NSUInteger)scope;
@end

@protocol MTLBlitCommandEncoder <MTLCommandEncoder>
- (void)copyFromBuffer:(id<MTLBuffer>)src sourceOffset:(NSUInteger)so toBuffer:(id<MTLBuffer>)dst
     destinationOffset:(NSUInteger)dof size:(NSUInteger)size;
- (void)copyFromTexture:(id<MTLTexture>)src toTexture:(id<MTLTexture>)dst;
- (void)copyFromTexture:(id<MTLTexture>)src sourceSlice:(NSUInteger)ss sourceLevel:(NSUInteger)sl
           sourceOrigin:(MTLOrigin)so sourceSize:(MTLSize)size toTexture:(id<MTLTexture>)dst
       destinationSlice:(NSUInteger)ds destinationLevel:(NSUInteger)dl destinationOrigin:(MTLOrigin)origin;
- (void)copyFromTexture:(id<MTLTexture>)src sourceSlice:(NSUInteger)ss sourceLevel:(NSUInteger)sl
           sourceOrigin:(MTLOrigin)so sourceSize:(MTLSize)size toBuffer:(id<MTLBuffer>)dst destinationOffset:(NSUInteger)offset
    destinationBytesPerRow:(NSUInteger)bpr destinationBytesPerImage:(NSUInteger)bpi;
- (void)copyFromBuffer:(id<MTLBuffer>)src sourceOffset:(NSUInteger)so sourceBytesPerRow:(NSUInteger)bpr
    sourceBytesPerImage:(NSUInteger)bpi sourceSize:(MTLSize)size toTexture:(id<MTLTexture>)dst
       destinationSlice:(NSUInteger)ds destinationLevel:(NSUInteger)dl destinationOrigin:(MTLOrigin)origin;
- (void)copyFromTexture:(id<MTLTexture>)src sourceSlice:(NSUInteger)ss sourceLevel:(NSUInteger)sl
           sourceOrigin:(MTLOrigin)so sourceSize:(MTLSize)n toBuffer:(id<MTLBuffer>)dst destinationOffset:(NSUInteger)offset
    destinationBytesPerRow:(NSUInteger)bpr destinationBytesPerImage:(NSUInteger)bpi options:(MTLBlitOption)options;
- (void)copyFromBuffer:(id<MTLBuffer>)src sourceOffset:(NSUInteger)so sourceBytesPerRow:(NSUInteger)bpr
    sourceBytesPerImage:(NSUInteger)bpi sourceSize:(MTLSize)n toTexture:(id<MTLTexture>)dst destinationSlice:(NSUInteger)ds
       destinationLevel:(NSUInteger)dl destinationOrigin:(MTLOrigin)o options:(MTLBlitOption)options;
- (void)copyFromTexture:(id<MTLTexture>)src sourceSlice:(NSUInteger)ss sourceLevel:(NSUInteger)sl toTexture:(id<MTLTexture>)dst
       destinationSlice:(NSUInteger)ds destinationLevel:(NSUInteger)dl sliceCount:(NSUInteger)slices levelCount:(NSUInteger)levels;
- (void)fillBuffer:(id<MTLBuffer>)buffer range:(NSRange)range value:(uint8_t)value;
- (void)synchronizeResource:(id<MTLResource>)resource;
- (void)generateMipmapsForTexture:(id<MTLTexture>)texture;
@end

@protocol MTLDrawable <NSObject>
- (void)present;
- (void)presentAtTime:(CFTimeInterval)time;
@property (readonly) NSUInteger drawableID;
@property (readonly) CFTimeInterval presentedTime;
- (void)addPresentedHandler:(void (^)(id<MTLDrawable> drawable))block;
@end

typedef void (^MTLCommandBufferHandler)(id<MTLCommandBuffer> buffer);

@protocol MTLCommandBuffer <NSObject>
@property (nullable, copy) NSString *label;
@property (readonly) id<MTLDevice> device;
@property (readonly) id<MTLCommandQueue> commandQueue;
@property (readonly) MTLCommandBufferStatus status;
@property (nullable, readonly) NSError *error;
- (nullable id<MTLRenderCommandEncoder>)renderCommandEncoderWithDescriptor:(MTLRenderPassDescriptor *)descriptor;
- (nullable id<MTLBlitCommandEncoder>)blitCommandEncoder;
- (nullable id<MTLComputeCommandEncoder>)computeCommandEncoder;
- (void)encodeSignalEvent:(id<MTLEvent>)event value:(uint64_t)value;
- (void)encodeWaitForEvent:(id<MTLEvent>)event value:(uint64_t)value;
- (void)presentDrawable:(id<MTLDrawable>)drawable;
- (void)presentDrawable:(id<MTLDrawable>)drawable atTime:(CFTimeInterval)time;
- (void)addScheduledHandler:(MTLCommandBufferHandler)block;
- (void)addCompletedHandler:(MTLCommandBufferHandler)block;
- (void)enqueue;
- (void)commit;
- (void)waitUntilScheduled;
- (void)waitUntilCompleted;
- (void)pushDebugGroup:(NSString *)string;
- (void)popDebugGroup;
@end

@protocol MTLCommandQueue <NSObject>
@property (nullable, copy) NSString *label;
@property (readonly) id<MTLDevice> device;
- (nullable id<MTLCommandBuffer>)commandBuffer;
- (nullable id<MTLCommandBuffer>)commandBufferWithUnretainedReferences;
@end

@protocol MTLDevice <NSObject>
@property (readonly) NSString *name;
@property (readonly) uint64_t registryID;
@property (readonly) BOOL hasUnifiedMemory, lowPower, headless, removable;
@property (readonly) uint64_t recommendedMaxWorkingSetSize;
@property (readonly) NSUInteger maxBufferLength;
- (nullable id<MTLCommandQueue>)newCommandQueue;
- (nullable id<MTLCommandQueue>)newCommandQueueWithMaxCommandBufferCount:(NSUInteger)count;
- (nullable id<MTLBuffer>)newBufferWithLength:(NSUInteger)length options:(MTLResourceOptions)options;
- (nullable id<MTLBuffer>)newBufferWithBytes:(const void *)pointer length:(NSUInteger)length options:(MTLResourceOptions)options;
- (nullable id<MTLTexture>)newTextureWithDescriptor:(MTLTextureDescriptor *)descriptor;
- (nullable id<MTLSamplerState>)newSamplerStateWithDescriptor:(MTLSamplerDescriptor *)descriptor;
- (nullable id<MTLLibrary>)newDefaultLibrary;
- (nullable id<MTLLibrary>)newDefaultLibraryWithBundle:(NSBundle *)bundle error:(NSError **)error;
- (nullable id<MTLLibrary>)newLibraryWithURL:(NSURL *)url error:(NSError **)error;
- (nullable id<MTLLibrary>)newLibraryWithFile:(NSString *)path error:(NSError **)error;
- (nullable id<MTLLibrary>)newLibraryWithData:(id)data error:(NSError **)error;
- (nullable id<MTLRenderPipelineState>)newRenderPipelineStateWithDescriptor:(MTLRenderPipelineDescriptor *)descriptor
                                                                     error:(NSError **)error;
- (nullable id<MTLLibrary>)newLibraryWithSource:(NSString *)source options:(nullable MTLCompileOptions *)options error:(NSError **)error;
- (nullable id<MTLRenderPipelineState>)newRenderPipelineStateWithDescriptor:(MTLRenderPipelineDescriptor *)descriptor
                                                                   options:(MTLPipelineOption)options
                                                                reflection:(MTLRenderPipelineReflection *_Nullable *_Nullable)reflection
                                                                     error:(NSError **)error;
- (nullable id<MTLComputePipelineState>)newComputePipelineStateWithFunction:(id<MTLFunction>)function error:(NSError **)error;
- (nullable id<MTLComputePipelineState>)newComputePipelineStateWithDescriptor:(MTLComputePipelineDescriptor *)descriptor
                                                                     options:(MTLPipelineOption)options
                                                                  reflection:(MTLComputePipelineReflection *_Nullable *_Nullable)reflection
                                                                       error:(NSError **)error;
- (nullable id<MTLDepthStencilState>)newDepthStencilStateWithDescriptor:(MTLDepthStencilDescriptor *)descriptor;
- (nullable id<MTLArgumentEncoder>)newArgumentEncoderWithArguments:(NSArray<MTLArgumentDescriptor *> *)arguments;
- (nullable id<MTLFence>)newFence;
- (nullable id<MTLEvent>)newEvent;
- (nullable id<MTLSharedEvent>)newSharedEvent;
@property (readonly) MTLArgumentBuffersTier argumentBuffersSupport;
@property (readonly) MTLReadWriteTextureTier readWriteTextureSupport;
- (BOOL)supportsFamily:(MTLGPUFamily)family;
- (BOOL)supportsTextureSampleCount:(NSUInteger)count;
@end

/* The software device. */
/* As in Metal: the caller owns the device it gets (+1). */
id<MTLDevice> _Nullable MTLCreateSystemDefaultDevice(void) __attribute__((ns_returns_retained));
NSArray<id<MTLDevice>> *MTLCopyAllDevices(void) __attribute__((ns_returns_retained));

@interface MTLSamplerDescriptor : NSObject <NSCopying>
@property MTLSamplerMinMagFilter minFilter, magFilter;
@property MTLSamplerMipFilter mipFilter;
@property MTLSamplerAddressMode sAddressMode, tAddressMode, rAddressMode;
@property BOOL normalizedCoordinates, lodAverage, supportArgumentBuffers;
@property NSUInteger maxAnisotropy;
@property float lodMinClamp, lodMaxClamp;
@property MTLCompareFunction compareFunction;
@property MTLSamplerBorderColor borderColor;
@property (nullable, copy) NSString *label;
@end

@interface MTLTextureDescriptor : NSObject <NSCopying>
+ (MTLTextureDescriptor *)texture2DDescriptorWithPixelFormat:(MTLPixelFormat)pixelFormat width:(NSUInteger)width
                                                      height:(NSUInteger)height mipmapped:(BOOL)mipmapped;
@property MTLTextureType textureType;
@property MTLPixelFormat pixelFormat;
@property NSUInteger width, height, depth, mipmapLevelCount, sampleCount, arrayLength;
@property MTLResourceOptions resourceOptions;
@property MTLCPUCacheMode cpuCacheMode;
@property MTLStorageMode storageMode;
@property MTLTextureUsage usage;
@property BOOL allowGPUOptimizedContents;
@property MTLTextureSwizzleChannels swizzle;
@property NSUInteger hazardTrackingMode;
+ (MTLTextureDescriptor *)textureCubeDescriptorWithPixelFormat:(MTLPixelFormat)pixelFormat size:(NSUInteger)size mipmapped:(BOOL)mipmapped;
+ (MTLTextureDescriptor *)textureBufferDescriptorWithPixelFormat:(MTLPixelFormat)pixelFormat width:(NSUInteger)width
                                                 resourceOptions:(MTLResourceOptions)options usage:(MTLTextureUsage)usage;
@end

@interface MTLRenderPassAttachmentDescriptor : NSObject <NSCopying>
@property (nullable, strong) id<MTLTexture> texture, resolveTexture;
@property NSUInteger level, slice, depthPlane, resolveLevel, resolveSlice, resolveDepthPlane;
@property MTLLoadAction loadAction;
@property MTLStoreAction storeAction;
@end
@interface MTLRenderPassColorAttachmentDescriptor : MTLRenderPassAttachmentDescriptor
@property MTLClearColor clearColor;
@end
@interface MTLRenderPassDepthAttachmentDescriptor : MTLRenderPassAttachmentDescriptor
@property double clearDepth;
@end
@interface MTLRenderPassStencilAttachmentDescriptor : MTLRenderPassAttachmentDescriptor
@property uint32_t clearStencil;
@end
@interface MTLRenderPassColorAttachmentDescriptorArray : NSObject
- (MTLRenderPassColorAttachmentDescriptor *)objectAtIndexedSubscript:(NSUInteger)idx;
- (void)setObject:(nullable MTLRenderPassColorAttachmentDescriptor *)a atIndexedSubscript:(NSUInteger)idx;
@end
@interface MTLRenderPassDescriptor : NSObject <NSCopying>
+ (MTLRenderPassDescriptor *)renderPassDescriptor;
@property (readonly) MTLRenderPassColorAttachmentDescriptorArray *colorAttachments;
@property (copy, null_resettable) MTLRenderPassDepthAttachmentDescriptor *depthAttachment;
@property (copy, null_resettable) MTLRenderPassStencilAttachmentDescriptor *stencilAttachment;
@property NSUInteger renderTargetWidth, renderTargetHeight, renderTargetArrayLength, defaultRasterSampleCount;
@property (nullable, strong) id<MTLBuffer> visibilityResultBuffer;
@end

@interface MTLRenderPipelineColorAttachmentDescriptor : NSObject <NSCopying>
@property MTLPixelFormat pixelFormat;
@property (getter=isBlendingEnabled) BOOL blendingEnabled;
@property MTLBlendFactor sourceRGBBlendFactor, destinationRGBBlendFactor, sourceAlphaBlendFactor, destinationAlphaBlendFactor;
@property MTLBlendOperation rgbBlendOperation, alphaBlendOperation;
@property MTLColorWriteMask writeMask;
@end
@interface MTLRenderPipelineColorAttachmentDescriptorArray : NSObject
- (MTLRenderPipelineColorAttachmentDescriptor *)objectAtIndexedSubscript:(NSUInteger)idx;
- (void)setObject:(nullable MTLRenderPipelineColorAttachmentDescriptor *)a atIndexedSubscript:(NSUInteger)idx;
@end
@interface MTLRenderPipelineDescriptor : NSObject <NSCopying>
@property (nullable, copy) NSString *label;
@property (nullable, strong) id<MTLFunction> vertexFunction, fragmentFunction;
@property (nullable, copy) MTLVertexDescriptor *vertexDescriptor;
@property NSUInteger rasterSampleCount, sampleCount, inputPrimitiveTopology, maxVertexAmplificationCount;
@property (getter=isAlphaToOneEnabled) BOOL alphaToOneEnabled;
@property BOOL supportIndirectCommandBuffers;
@property (readonly) id vertexBuffers, fragmentBuffers;
@property (nullable, copy) NSArray *binaryArchives;
@property (getter=isAlphaToCoverageEnabled) BOOL alphaToCoverageEnabled;
@property (getter=isRasterizationEnabled) BOOL rasterizationEnabled;
@property (readonly) MTLRenderPipelineColorAttachmentDescriptorArray *colorAttachments;
@property MTLPixelFormat depthAttachmentPixelFormat, stencilAttachmentPixelFormat;
- (void)reset;
@end

@interface MTLFunctionConstantValues : NSObject <NSCopying>
- (void)setConstantValue:(const void *)value type:(MTLDataType)type atIndex:(NSUInteger)index;
- (void)setConstantValues:(const void *)values type:(MTLDataType)type withRange:(NSRange)range;
- (void)setConstantValue:(const void *)value type:(MTLDataType)type withName:(NSString *)name;
- (void)reset;
@end

/* ---- vertices ---- */

@interface MTLVertexAttributeDescriptor : NSObject <NSCopying>
@property MTLVertexFormat format;
@property NSUInteger offset, bufferIndex;
@end
@interface MTLVertexBufferLayoutDescriptor : NSObject <NSCopying>
@property NSUInteger stride, stepRate;
@property MTLVertexStepFunction stepFunction;
@end
@interface MTLVertexAttributeDescriptorArray : NSObject
- (MTLVertexAttributeDescriptor *)objectAtIndexedSubscript:(NSUInteger)idx;
- (void)setObject:(nullable MTLVertexAttributeDescriptor *)a atIndexedSubscript:(NSUInteger)idx;
@end
@interface MTLVertexBufferLayoutDescriptorArray : NSObject
- (MTLVertexBufferLayoutDescriptor *)objectAtIndexedSubscript:(NSUInteger)idx;
- (void)setObject:(nullable MTLVertexBufferLayoutDescriptor *)a atIndexedSubscript:(NSUInteger)idx;
@end
@interface MTLVertexDescriptor : NSObject <NSCopying>
+ (MTLVertexDescriptor *)vertexDescriptor;
@property (readonly) MTLVertexBufferLayoutDescriptorArray *layouts;
@property (readonly) MTLVertexAttributeDescriptorArray *attributes;
- (void)reset;
@end

/* ---- depth and stencil ---- */

@interface MTLStencilDescriptor : NSObject <NSCopying>
@property MTLCompareFunction stencilCompareFunction;
@property MTLStencilOperation stencilFailureOperation, depthFailureOperation, depthStencilPassOperation;
@property uint32_t readMask, writeMask;
@end
@interface MTLDepthStencilDescriptor : NSObject <NSCopying>
@property MTLCompareFunction depthCompareFunction;
@property (getter=isDepthWriteEnabled) BOOL depthWriteEnabled;
@property (copy, null_resettable) MTLStencilDescriptor *frontFaceStencil, *backFaceStencil;
@property (nullable, copy) NSString *label;
@end

/* ---- compiling ---- */

@interface MTLCompileOptions : NSObject <NSCopying>
@property (nullable, copy) NSDictionary<NSString *, NSObject *> *preprocessorMacros;
@property BOOL fastMathEnabled, preserveInvariance, allowReferencingUndefinedSymbols;
@property MTLLanguageVersion languageVersion;
@property NSInteger libraryType, optimizationLevel, mathMode, mathFloatingPointFunctions, compileSymbolVisibility;
@property (nullable, copy) NSString *installName;
@property (nullable, copy) NSArray *libraries;
@property NSUInteger maxTotalThreadsPerThreadgroup;
@end
@interface MTLComputePipelineDescriptor : NSObject <NSCopying>
@property (nullable, copy) NSString *label;
@property (nullable, strong) id<MTLFunction> computeFunction;
@property BOOL threadGroupSizeIsMultipleOfThreadExecutionWidth, supportIndirectCommandBuffers, supportAddingBinaryFunctions;
@property NSUInteger maxTotalThreadsPerThreadgroup, maxCallStackDepth;
@property (nullable, copy) id stageInputDescriptor, linkedFunctions;
@property (readonly) id buffers;
@property (nullable, copy) NSArray *binaryArchives, *preloadedLibraries, *insertLibraries;
- (void)reset;
@end

/* ---- what a function takes ---- */

@interface MTLArgument : NSObject
@property (readonly) NSString *name;
@property (readonly) MTLArgumentType type;
@property (readonly) MTLArgumentAccess access;
@property (readonly) NSUInteger index, arrayLength;
@property (readonly, getter=isActive) BOOL active;
@property (readonly) NSUInteger bufferAlignment, bufferDataSize, threadgroupMemoryAlignment, threadgroupMemoryDataSize;
@property (readonly) MTLDataType bufferDataType, textureDataType;
@property (readonly) MTLTextureType textureType;
@property (readonly) BOOL isDepthTexture;
@end
@interface MTLRenderPipelineReflection : NSObject
@property (nullable, readonly) NSArray<MTLArgument *> *vertexArguments, *fragmentArguments;
@end
@interface MTLComputePipelineReflection : NSObject
@property (readonly) NSArray<MTLArgument *> *arguments;
@end
@interface MTLArgumentDescriptor : NSObject <NSCopying>
+ (MTLArgumentDescriptor *)argumentDescriptor;
@property MTLDataType dataType;
@property NSUInteger index, arrayLength, constantBlockAlignment;
@property MTLArgumentAccess access;
@property MTLTextureType textureType;
@end

@interface MTLSharedEventListener : NSObject
- (instancetype)initWithDispatchQueue:(dispatch_queue_t)queue;
@property (readonly) dispatch_queue_t dispatchQueue;
@end

/* ---- passes and queues ---- */

typedef NSString *MTLCommonCounterSet NS_TYPED_ENUM;
typedef NSString *MTLCommonCounter NS_TYPED_ENUM;
typedef NSString *MTLDeviceNotificationName NS_TYPED_ENUM;
extern MTLCommonCounterSet const MTLCommonCounterSetTimestamp;
extern MTLCommonCounter const MTLCommonCounterTimestamp;
extern MTLDeviceNotificationName const MTLDeviceWasAddedNotification, MTLDeviceRemovalRequestedNotification, MTLDeviceWasRemovedNotification;
#define MTLCounterDontSample ((NSUInteger) - 1)

@interface MTLComputePassSampleBufferAttachmentDescriptor : NSObject <NSCopying>
@property (nullable, strong) id sampleBuffer;
@property NSUInteger startOfEncoderSampleIndex, endOfEncoderSampleIndex;
@end
@interface MTLComputePassSampleBufferAttachmentDescriptorArray : NSObject
- (MTLComputePassSampleBufferAttachmentDescriptor *)objectAtIndexedSubscript:(NSUInteger)index;
- (void)setObject:(nullable MTLComputePassSampleBufferAttachmentDescriptor *)attachment atIndexedSubscript:(NSUInteger)index;
@end
@interface MTLComputePassDescriptor : NSObject <NSCopying>
+ (MTLComputePassDescriptor *)computePassDescriptor;
@property MTLDispatchType dispatchType;
@property (readonly) MTLComputePassSampleBufferAttachmentDescriptorArray *sampleBufferAttachments;
@end
@interface MTLBlitPassSampleBufferAttachmentDescriptor : NSObject <NSCopying>
@property (nullable, strong) id sampleBuffer;
@property NSUInteger startOfEncoderSampleIndex, endOfEncoderSampleIndex;
@end
@interface MTLBlitPassSampleBufferAttachmentDescriptorArray : NSObject
- (MTLBlitPassSampleBufferAttachmentDescriptor *)objectAtIndexedSubscript:(NSUInteger)index;
- (void)setObject:(nullable MTLBlitPassSampleBufferAttachmentDescriptor *)attachment atIndexedSubscript:(NSUInteger)index;
@end
@interface MTLBlitPassDescriptor : NSObject <NSCopying>
+ (MTLBlitPassDescriptor *)blitPassDescriptor;
@property (readonly) MTLBlitPassSampleBufferAttachmentDescriptorArray *sampleBufferAttachments;
@end
@interface MTLCounterSampleBufferDescriptor : NSObject <NSCopying>
@property (nullable, strong) id counterSet;
@property (copy) NSString *label;
@property MTLStorageMode storageMode;
@property NSUInteger sampleCount;
@end

@interface MTLLogStateDescriptor : NSObject <NSCopying>
@property NSInteger level, bufferSize;
@end
@interface MTLCommandQueueDescriptor : NSObject <NSCopying>
@property NSUInteger maxCommandBufferCount;
@property (nullable, strong) id logState;
@end

/* ---- what a kernel's stage_in reads ---- */

@interface MTLBufferLayoutDescriptor : NSObject <NSCopying>
@property NSUInteger stride, stepFunction, stepRate;
@end
@interface MTLBufferLayoutDescriptorArray : NSObject
- (MTLBufferLayoutDescriptor *)objectAtIndexedSubscript:(NSUInteger)index;
- (void)setObject:(nullable MTLBufferLayoutDescriptor *)layout atIndexedSubscript:(NSUInteger)index;
@end
@interface MTLAttributeDescriptor : NSObject <NSCopying>
@property NSUInteger format, offset, bufferIndex;
@end
@interface MTLAttributeDescriptorArray : NSObject
- (MTLAttributeDescriptor *)objectAtIndexedSubscript:(NSUInteger)index;
- (void)setObject:(nullable MTLAttributeDescriptor *)attribute atIndexedSubscript:(NSUInteger)index;
@end
@interface MTLStageInputOutputDescriptor : NSObject <NSCopying>
+ (MTLStageInputOutputDescriptor *)stageInputOutputDescriptor;
@property (readonly) MTLBufferLayoutDescriptorArray *layouts;
@property (readonly) MTLAttributeDescriptorArray *attributes;
@property NSUInteger indexType, indexBufferIndex;
- (void)reset;
@end

/* ---- heaps ---- */

typedef NS_ENUM(NSInteger, MTLHeapType) { MTLHeapTypeAutomatic = 0, MTLHeapTypePlacement = 1, MTLHeapTypeSparse = 2 };
typedef struct { NSUInteger size, align; } MTLSizeAndAlign;
@interface MTLHeapDescriptor : NSObject <NSCopying>
@property NSUInteger size;
@property MTLStorageMode storageMode;
@property MTLCPUCacheMode cpuCacheMode;
@property NSUInteger hazardTrackingMode;
@property MTLResourceOptions resourceOptions;
@property MTLHeapType type;
@end
/* A budget its buffers and textures are made from. Each has memory of its own
 * here: resources that alias do not see one another's bytes, so the device
 * makes no placement heaps. */
@protocol MTLHeap <NSObject>
@property (nullable, copy) NSString *label;
@property (readonly) id<MTLDevice> device;
@property (readonly) MTLStorageMode storageMode;
@property (readonly) MTLHeapType type;
@property (readonly) NSUInteger size, usedSize, currentAllocatedSize;
- (NSUInteger)maxAvailableSizeWithAlignment:(NSUInteger)alignment;
- (nullable id<MTLBuffer>)newBufferWithLength:(NSUInteger)length options:(MTLResourceOptions)options;
- (nullable id<MTLTexture>)newTextureWithDescriptor:(MTLTextureDescriptor *)descriptor;
@end
@interface NSObject (MTLHeaps)
- (nullable id<MTLHeap>)newHeapWithDescriptor:(MTLHeapDescriptor *)descriptor;
- (MTLSizeAndAlign)heapBufferSizeAndAlignWithLength:(NSUInteger)length options:(MTLResourceOptions)options;
- (MTLSizeAndAlign)heapTextureSizeAndAlignWithDescriptor:(MTLTextureDescriptor *)descriptor;
@end

/* ---- functions a pipeline links, archives ---- */

@interface MTLFunctionDescriptor : NSObject <NSCopying>
+ (MTLFunctionDescriptor *)functionDescriptor;
@property (nullable, copy) NSString *name, *specializedName;
@property (nullable, copy) MTLFunctionConstantValues *constantValues;
@property NSUInteger options;
@property (nullable, copy) NSArray *binaryArchives;
@end
@interface MTLIntersectionFunctionDescriptor : MTLFunctionDescriptor
@end
@interface MTLLinkedFunctions : NSObject <NSCopying>
+ (MTLLinkedFunctions *)linkedFunctions;
@property (nullable, copy) NSArray<id<MTLFunction>> *functions, *binaryFunctions, *privateFunctions;
@property (nullable, copy) NSDictionary<NSString *, NSArray<id<MTLFunction>> *> *groups;
@end
@interface MTLBinaryArchiveDescriptor : NSObject <NSCopying>
@property (nullable, copy) NSURL *url;
@end

/* ---- what this device makes nothing of: commands encoded by the card, tile
 * shaders, ray tracing. A program describes them, and is told no. ---- */

@interface MTLIndirectCommandBufferDescriptor : NSObject <NSCopying>
@property NSUInteger commandTypes;
@property BOOL inheritPipelineState, inheritBuffers, supportRayTracing, supportDynamicAttributeStride;
@property NSUInteger maxVertexBufferBindCount, maxFragmentBufferBindCount, maxKernelBufferBindCount, maxKernelThreadgroupMemoryBindCount;
@end
@interface MTLTileRenderPipelineColorAttachmentDescriptor : NSObject <NSCopying>
@property MTLPixelFormat pixelFormat;
@end
@interface MTLTileRenderPipelineColorAttachmentDescriptorArray : NSObject
- (MTLTileRenderPipelineColorAttachmentDescriptor *)objectAtIndexedSubscript:(NSUInteger)index;
- (void)setObject:(nullable MTLTileRenderPipelineColorAttachmentDescriptor *)attachment atIndexedSubscript:(NSUInteger)index;
@end
@interface MTLTileRenderPipelineDescriptor : NSObject <NSCopying>
@property (copy, nullable) NSString *label;
@property (nullable, strong) id<MTLFunction> tileFunction;
@property NSUInteger rasterSampleCount, maxTotalThreadsPerThreadgroup, maxCallStackDepth;
@property (readonly) MTLTileRenderPipelineColorAttachmentDescriptorArray *colorAttachments;
@property BOOL threadgroupSizeMatchesTileSize, supportAddingBinaryFunctions;
@property (nullable, copy) NSArray *binaryArchives, *preloadedLibraries;
@property (nullable, copy) MTLLinkedFunctions *linkedFunctions;
- (void)reset;
@end

@interface MTLAccelerationStructureDescriptor : NSObject <NSCopying>
@property NSUInteger usage;
@end
@interface MTLAccelerationStructureGeometryDescriptor : NSObject <NSCopying>
@property NSUInteger intersectionFunctionTableOffset;
@property BOOL opaque, allowDuplicateIntersectionFunctionInvocation;
@property (nullable, copy) NSString *label;
@property (nullable, strong) id<MTLBuffer> primitiveDataBuffer;
@property NSUInteger primitiveDataBufferOffset, primitiveDataStride, primitiveDataElementSize;
@end
@interface MTLPrimitiveAccelerationStructureDescriptor : MTLAccelerationStructureDescriptor
+ (instancetype)descriptor;
@property (nullable, strong) NSArray<MTLAccelerationStructureGeometryDescriptor *> *geometryDescriptors;
@property uint32_t motionStartBorderMode, motionEndBorderMode;
@property float motionStartTime, motionEndTime;
@property NSUInteger motionKeyframeCount;
@end
@interface MTLInstanceAccelerationStructureDescriptor : MTLAccelerationStructureDescriptor
+ (instancetype)descriptor;
@property (nullable, strong) id<MTLBuffer> instanceDescriptorBuffer, motionTransformBuffer;
@property NSUInteger instanceDescriptorBufferOffset, instanceDescriptorStride, instanceCount, instanceDescriptorType;
@property NSUInteger motionTransformBufferOffset, motionTransformCount;
@property (nullable, strong) NSArray *instancedAccelerationStructures;
@end
@interface MTLMotionKeyframeData : NSObject
+ (instancetype)data;
@property (nullable, strong) id<MTLBuffer> buffer;
@property NSUInteger offset;
@end
@interface MTLAccelerationStructureTriangleGeometryDescriptor : MTLAccelerationStructureGeometryDescriptor
+ (instancetype)descriptor;
@property (nullable, strong) id<MTLBuffer> vertexBuffer, indexBuffer, transformationMatrixBuffer;
@property NSUInteger vertexBufferOffset, vertexStride, vertexFormat, indexBufferOffset, indexType, triangleCount, transformationMatrixBufferOffset;
@end
@interface MTLAccelerationStructureBoundingBoxGeometryDescriptor : MTLAccelerationStructureGeometryDescriptor
+ (instancetype)descriptor;
@property (nullable, strong) id<MTLBuffer> boundingBoxBuffer;
@property NSUInteger boundingBoxBufferOffset, boundingBoxStride, boundingBoxCount;
@end
@interface MTLAccelerationStructureMotionTriangleGeometryDescriptor : MTLAccelerationStructureGeometryDescriptor
+ (instancetype)descriptor;
@property (copy) NSArray<MTLMotionKeyframeData *> *vertexBuffers;
@property (nullable, strong) id<MTLBuffer> indexBuffer, transformationMatrixBuffer;
@property NSUInteger vertexStride, vertexFormat, indexBufferOffset, indexType, triangleCount, transformationMatrixBufferOffset;
@end
@interface MTLAccelerationStructureMotionBoundingBoxGeometryDescriptor : MTLAccelerationStructureGeometryDescriptor
+ (instancetype)descriptor;
@property (copy) NSArray<MTLMotionKeyframeData *> *boundingBoxBuffers;
@property NSUInteger boundingBoxStride, boundingBoxCount;
@end
@interface MTLAccelerationStructureCurveGeometryDescriptor : MTLAccelerationStructureGeometryDescriptor
+ (instancetype)descriptor;
@property (nullable, strong) id<MTLBuffer> controlPointBuffer, radiusBuffer, indexBuffer;
@property NSUInteger controlPointBufferOffset, controlPointCount, controlPointStride, controlPointFormat;
@property NSUInteger radiusBufferOffset, radiusFormat, radiusStride, indexBufferOffset, indexType, segmentCount, segmentControlPointCount;
@property NSInteger curveType, curveBasis, curveEndCaps;
@end
@interface MTLAccelerationStructureMotionCurveGeometryDescriptor : MTLAccelerationStructureGeometryDescriptor
+ (instancetype)descriptor;
@property (copy) NSArray<MTLMotionKeyframeData *> *controlPointBuffers, *radiusBuffers;
@property (nullable, strong) id<MTLBuffer> indexBuffer;
@property NSUInteger controlPointCount, controlPointStride, controlPointFormat;
@property NSUInteger radiusFormat, radiusStride, indexBufferOffset, indexType, segmentCount, segmentControlPointCount;
@property NSInteger curveType, curveBasis, curveEndCaps;
@end
@interface MTLIntersectionFunctionTableDescriptor : NSObject <NSCopying>
+ (MTLIntersectionFunctionTableDescriptor *)intersectionFunctionTableDescriptor;
@property NSUInteger functionCount;
@end

/* ---- captures, which this device does not make ---- */

@interface MTLCaptureDescriptor : NSObject <NSCopying>
@property (nullable, strong) id captureObject;
@property NSInteger destination;
@property (nullable, copy) NSURL *outputURL;
@end
@interface MTLCaptureManager : NSObject
+ (MTLCaptureManager *)sharedCaptureManager;
- (id)newCaptureScopeWithDevice:(id<MTLDevice>)device;
- (id)newCaptureScopeWithCommandQueue:(id<MTLCommandQueue>)queue;
- (BOOL)supportsDestination:(NSInteger)destination;
- (BOOL)startCaptureWithDescriptor:(MTLCaptureDescriptor *)descriptor error:(NSError **)error;
- (void)stopCapture;
@property (nullable, strong) id defaultCaptureScope;
@property (readonly) BOOL isCapturing;
@end

#pragma clang assume_nonnull end
#endif
