/* What the parts of the software Metal device share (frameworks/Metal). The
 * renderer itself is C, in src/frameworks/metal. */
#ifndef BITTEN_BNMETAL_H
#define BITTEN_BNMETAL_H
#import <Metal/Metal.h>
#include <math.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "../../src/frameworks/metal/render.h"
#include "../../src/frameworks/metal/vulkan.h"

/* BITTEN_METAL_DEBUG=1 traces what programs ask the device for. */
extern int mtl_debug;
#define TRACE(...) do { if (mtl_debug < 0) mtl_debug = getenv("BITTEN_METAL_DEBUG") != NULL; \
                        if (mtl_debug) fprintf(stderr, "metal: " __VA_ARGS__); } while (0)

/* The graphics card that draws, or null when the processor does. */
extern const struct bn_vk_info *mtl_gpu;

NSError *mtl_error(NSUInteger code, NSString *message);

/* ---- libraries compiled from AIR ---- */

extern struct bn_metal_lib *bitten_metal_open(const void *data, size_t len, bool gpu, char *why, size_t whylen);
extern void bitten_metal_close(struct bn_metal_lib *l);
extern const char *bitten_metal_manifest(struct bn_metal_lib *l);
extern void *bitten_metal_entry(struct bn_metal_lib *l, const char *name);

typedef void (*bn_shader_fn)(const void *args, void *out);

/* Shared with tools/metal-runtime.c. */
struct bn_mtl_texture {
    uint8_t *data;
    int32_t width, height, bytes_per_row;
    int32_t format;
};

typedef enum { A_VERTEX_ID, A_INSTANCE_ID, A_BUFFER, A_TEXTURE, A_SAMPLER, A_POSITION, A_INPUT, A_ATTRIBUTE, A_OTHER } ArgKind;
typedef struct {
    int slot;          /* the argument's position */
    ArgKind kind;
    int index;         /* buffer/texture/sampler/attribute index */
    uint64_t readWords;
    char input[96];    /* fragment input name, or the attribute's type */
} Arg;
typedef struct {
    int position;      /* output slot of the position, or -1 */
    char name[96];     /* user output name */
    int flat;          /* integer outputs are not interpolated */
    int components;
} Out;

/* ---- resources ---- */

@interface BNMTLObject : NSObject {
@public
    NSString *_label;
    __weak id<MTLDevice> _device;
}
@property (nullable, copy) NSString *label;
@property (readonly) id<MTLDevice> device;
@end

/* What a resource has of a heap (Heaps.m). */
@class BNMTLHeapShare;
@interface NSObject (BNMTLHeapShare)
- (id<MTLHeap>)heap;
- (void)giveBack;
@end
id<MTLHeap> _Nullable mtl_heap(MTLHeapDescriptor *d, id<MTLDevice> device) __attribute__((ns_returns_retained));
MTLSizeAndAlign mtl_heap_buffer(NSUInteger length);
MTLSizeAndAlign mtl_heap_texture(MTLTextureDescriptor *d, id<MTLDevice> device);

@interface BNMTLResource : BNMTLObject <MTLResource> {
@public
    MTLStorageMode _storageMode;
    id _share;
    BOOL _aliasable;
}
- (NSUInteger)allocatedSize;
@end

@interface BNMTLBuffer : BNMTLResource <MTLBuffer> {
@public
    void *_bytes;
    NSUInteger _length;
    void (^_deallocator)(void *, NSUInteger);
    struct bn_vk_buffer *_vk;
}
- (instancetype)initWithBNLength:(NSUInteger)n mode:(MTLStorageMode)mode bytes:(void *)bytes device:(id<MTLDevice>)dev;   /* for the card */
@end

@interface BNMTLTexture : BNMTLResource <MTLTexture> {
@public
    struct bn_tex _tex;
    struct bn_mtl_texture _t;      /* its first level and slice, as AIR's shaders and layers take it */
    MTLPixelFormat _pixelFormat;
    MTLTextureUsage _usage;
    NSUInteger _parentLevel, _parentSlice, _allocated;
    BOOL _framebufferOnly;
    void *_owned;                  /* freed with the texture */
    struct bn_vk_texture *_vk;     /* on the card: `_tex` has only its sizes */
    id _parent, _buffer, _memoryOwner, _surface;
    NSUInteger _surfacePlane;
}
/* Nil when the device has no such texture. */
- (instancetype)initWithBNDescriptor:(MTLTextureDescriptor *)d device:(id<MTLDevice>)dev bytes:(void *)bytes row:(NSUInteger)row;
- (uint64_t)gpuResourceID;
/* On the card, over a buffer's memory when there is one. */
- (instancetype)initWithBNDescriptor:(MTLTextureDescriptor *)d device:(id<MTLDevice>)dev buffer:(BNMTLBuffer *)b offset:(NSUInteger)offset
                                 row:(NSUInteger)row;
@end

@interface BNMTLSampler : BNMTLObject <MTLSamplerState> {
@public
    uint64_t _state[2];   /* AIR's encoding, as constexpr samplers have it */
    uint64_t _word;       /* shader_abi.h's */
    uint64_t _handle;     /* what shaders are given: that, or its place on the card */
}
@end

/* ---- functions and pipelines ---- */

/* Loaded shaders, closed when nothing holds them. */
@interface BNMTLCode : NSObject {
@public
    struct bn_metal_lib *_lib;
}
@end

@interface BNMTLFunction : BNMTLObject <MTLFunction> {
@public
    BNMTLCode *_code;
    NSString *_name;
    MTLFunctionType _type;
    struct bn_shader *_shader;     /* from source; else the rest is from AIR */
    bn_shader_fn _entry;
    BOOL _memoryFree;
    Arg _args[24];
    int _nargs;
    Out _outs[16];
    int _nouts;
}
- (NSArray<MTLArgument *> *)_bn_arguments;
@end

@interface BNMTLLibrary : BNMTLObject <MTLLibrary> {
@public
    BNMTLCode *_code;
    NSMutableDictionary<NSString *, BNMTLFunction *> *_functions;
    NSMutableDictionary<NSData *, BNMTLCode *> *_specialized;
}
- (instancetype)initWithBNLibrary:(struct bn_metal_lib *)lib device:(id<MTLDevice>)device fromSource:(BOOL)source;
@end

@interface BNMTLPipeline : BNMTLObject <MTLRenderPipelineState> {
@public
    BNMTLFunction *_vertex, *_fragment;
    BOOL _fromSource;
    struct bn_pipeline _pipe;
    struct bn_vk_pipeline *_vk;
    /* AIR's (which has the attributes and layouts of _pipe): one colour, and the fragment argument -> vertex output slot */
    BOOL _blend;
    MTLBlendFactor _srcRGB, _dstRGB, _srcA, _dstA;
    MTLBlendOperation _opRGB, _opA;
    MTLColorWriteMask _mask;
    int _map[24];
}
- (instancetype)initWithBNDescriptor:(MTLRenderPipelineDescriptor *)d device:(id<MTLDevice>)device error:(NSError **)error;
@end

@interface BNMTLComputePipeline : BNMTLObject <MTLComputePipelineState> {
@public
    BNMTLFunction *_function;
    NSUInteger _most;
    struct bn_vk_pipeline *_vk;
}
@end

@interface BNMTLDepthStencil : BNMTLObject <MTLDepthStencilState> {
@public
    uint8_t _compare, _write, _stencil;
    struct bn_stencil _front, _back;
}
- (instancetype)initWithBNDescriptor:(MTLDepthStencilDescriptor *)d device:(id<MTLDevice>)device;
@end

@interface BNMTLArgumentEncoder : BNMTLObject <MTLArgumentEncoder> {
@public
    struct bn_member *_members;
    NSUInteger _count, _size, _align;
    BNMTLFunction *_function;
    uint8_t *_at;
}
- (instancetype)initWithBNMembers:(const struct bn_member *)m count:(NSUInteger)n size:(NSUInteger)size align:(NSUInteger)align
                           device:(id<MTLDevice>)device;
- (instancetype)initWithBNArguments:(NSArray<MTLArgumentDescriptor *> *)arguments device:(id<MTLDevice>)device;
@end

@interface MTLArgument () {
@public
    NSString *_name;
    struct bn_arg _arg;
}
@end
@interface MTLRenderPipelineReflection () {
@public
    NSArray *_vertexArguments, *_fragmentArguments;
}
@end
@interface MTLComputePipelineReflection () {
@public
    NSArray *_arguments;
}
@end
@interface MTLFunctionConstantValues ()
- (NSData *)_bn_valueForKey:(id)indexOrName;
@end

/* ---- encoders ---- */

/* What is bound for one stage: the objects, and what they come to. */
typedef struct {
    id buffers[BN_BUFFERS], textures[BN_TEXTURES], samplers[BN_SAMPLERS];
    uint8_t *bytes[BN_BUFFERS];       /* setBytes' copies, kept for the next */
    size_t lengths[BN_BUFFERS], rooms[BN_BUFFERS];
    struct bn_args args;
    struct bn_vk_encoder *gpu;        /* or null */
    BOOL computes;
} Bindings;
void bind_buffer(Bindings *b, id<MTLBuffer> buffer, NSUInteger offset, NSUInteger i);
void bind_offset(Bindings *b, NSUInteger offset, NSUInteger i);
void bind_bytes(Bindings *b, const void *p, NSUInteger n, NSUInteger i);
void bind_texture(Bindings *b, id<MTLTexture> t, NSUInteger i);
void bind_sampler(Bindings *b, id<MTLSamplerState> s, NSUInteger i);
void bindings_free(Bindings *b);

/* On the card each records with an encoder of the renderer's; without, work is done as it is encoded. */
@interface BNMTLEncoder : BNMTLObject <MTLCommandEncoder> {
@public
    struct bn_vk_encoder *_gpu;
}
- (void)memoryBarrierWithScope:(NSUInteger)scope;
@end
@interface BNMTLRenderEncoder : BNMTLEncoder <MTLRenderCommandEncoder>
- (instancetype)initWithBNPass:(MTLRenderPassDescriptor *)d device:(id<MTLDevice>)dev commands:(struct bn_vk_commands *)c;
@end
@interface BNMTLComputeEncoder : BNMTLEncoder <MTLComputeCommandEncoder>
- (instancetype)initWithBNType:(MTLDispatchType)type commands:(struct bn_vk_commands *)c;
@end
@interface BNMTLBlitEncoder : BNMTLEncoder <MTLBlitCommandEncoder>
@end

/* ---- drawing with AIR's shaders (AirDraw.m) ---- */

typedef struct {
    BNMTLPipeline *p;
    Bindings *vb, *fb;
    struct bn_mtl_texture *target;
    MTLViewport vp;
    MTLScissorRect scissor;
    BOOL scissorSet;
    float blend[4];
    BOOL cleared;      /* the pass cleared its target (to clear) */
    float clear[4];
    int draws;         /* made so far in the pass */
} DrawState;
int air_format(MTLPixelFormat f);     /* its code, or -1 */
void air_draw(DrawState *s, MTLPrimitiveType type, NSUInteger start, NSUInteger count, NSUInteger instances, NSUInteger base,
              const uint32_t *indices);
#endif
