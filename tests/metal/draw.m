// Drawing with shaders compiled from Metal source: vertex layouts, instances
// and indices, interpolation, depth, stencil, culling, blending, several
// targets, points and lines, scissors, counting samples, mipmaps and blits.
#import <Metal/Metal.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)
#define SOURCE(...) @"#include <metal_stdlib>\nusing namespace metal;\n" #__VA_ARGS__
enum { SIZE = 64 };

static id<MTLDevice> dev;
static id<MTLCommandQueue> queue;
static id<MTLLibrary> lib;

static NSString *const source = SOURCE(
    struct In { float2 at [[attribute(0)]]; float4 color [[attribute(1)]]; float2 move [[attribute(2)]]; };
    struct Out { float4 at [[position]]; float4 color; uint which [[flat]]; };
    vertex Out laid_out(In in [[stage_in]], uint instance [[instance_id]]) {
        return {float4(in.at + in.move, 0, 1), in.color, instance};
    }
    fragment float4 plain(Out in [[stage_in]]) { return in.color; }

    struct Quad { float4 at [[position]]; float2 uv; float4 color [[flat]]; float size [[point_size]]; };
    struct Box { float4 rect; float4 color; float z; };
    vertex Quad box(uint i [[vertex_id]], constant Box &b [[buffer(0)]]) {
        float2 c = float2(i & 1, i >> 1);
        return {float4(mix(b.rect.xy, b.rect.zw, c), b.z, 1), c, b.color, 9};
    }
    fragment float4 flat_color(Quad in [[stage_in]]) { return in.color; }
    fragment float4 holes(Quad in [[stage_in]]) {
        if (uint(in.at.x) % 2) discard_fragment();
        return in.color;
    }
    fragment float4 facing(Quad in [[stage_in]], bool front [[front_facing]]) { return front ? float4(0, 1, 0, 1) : float4(1, 0, 0, 1); }
    struct Many { float4 color [[color(0)]]; uint2 at [[color(1)]]; float depth [[depth(any)]]; };
    fragment Many many(Quad in [[stage_in]]) { return {in.color, uint2(in.at.xy), 0.25}; }
    struct Held { float4 color [[color(0), raster_order_group(0)]]; uint2 at [[color(1)]]; };
    fragment float4 onto(Quad in [[stage_in]], Held held) { return held.color + float4(0, 0, float(held.at.x) / 255, 0); }
    fragment float4 halved(Quad in [[stage_in]], float4 held [[color(0)]]) { return held / 2; }
    fragment float4 round_point(Quad in [[stage_in]], float2 at [[point_coord]]) { return float4(at, 0, 1); }
    fragment float4 textured(Quad in [[stage_in]], texture2d<float> t [[texture(0)]], sampler s [[sampler(0)]],
                             constant float &lod [[buffer(0)]]) {
        return lod < 0 ? t.sample(s, in.uv * 4) : t.sample(s, in.uv, level(lod));
    }
    fragment float4 slopes(Quad in [[stage_in]]) { return float4(dfdx(in.uv.x) * 64, dfdy(in.uv.y) * -64, fwidth(in.uv.x) * 32, 1); });

typedef struct { float rect[4], color[4], z, pad[3]; } Box;

static id<MTLTexture> texture(MTLPixelFormat f, NSUInteger n, BOOL mips) {
    MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:f width:n height:n mipmapped:mips];
    d.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
    id<MTLTexture> t = [dev newTextureWithDescriptor:d];
    CHECK(t && t.width == n);
    return t;
}
static MTLRenderPipelineDescriptor *describe(NSString *v, NSString *f) {
    MTLRenderPipelineDescriptor *d = [MTLRenderPipelineDescriptor new];
    d.vertexFunction = [lib newFunctionWithName:v];
    if (f) d.fragmentFunction = [lib newFunctionWithName:f];
    d.colorAttachments[0].pixelFormat = MTLPixelFormatRGBA8Unorm;
    return d;
}
static id<MTLRenderPipelineState> pipeline(MTLRenderPipelineDescriptor *d) {
    NSError *e = nil;
    id<MTLRenderPipelineState> p = [dev newRenderPipelineStateWithDescriptor:d error:&e];
    if (!p) printf("%s\n", e.localizedDescription.UTF8String);
    CHECK(p && !e);
    return p;
}
static MTLRenderPassDescriptor *pass(id<MTLTexture> color, id<MTLTexture> depth) {
    MTLRenderPassDescriptor *d = [MTLRenderPassDescriptor renderPassDescriptor];
    d.colorAttachments[0].texture = color;
    d.colorAttachments[0].loadAction = MTLLoadActionClear;
    d.colorAttachments[0].storeAction = MTLStoreActionStore;
    CHECK(d.colorAttachments[0].clearColor.alpha == 1);       /* black, unless asked */
    d.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0);
    if (depth) {
        d.depthAttachment.texture = d.stencilAttachment.texture = depth;
        d.depthAttachment.loadAction = d.stencilAttachment.loadAction = MTLLoadActionClear;
        d.depthAttachment.clearDepth = 1;
    }
    return d;
}
static void draw(MTLRenderPassDescriptor *d, void (^body)(id<MTLRenderCommandEncoder>)) {
    id<MTLCommandBuffer> cb = [queue commandBuffer];
    id<MTLRenderCommandEncoder> e = [cb renderCommandEncoderWithDescriptor:d];
    CHECK(e);
    body(e);
    [e endEncoding];
    [cb commit];
    [cb waitUntilCompleted];
}
static void blit(void (^body)(id<MTLBlitCommandEncoder>)) {
    id<MTLCommandBuffer> cb = [queue commandBuffer];
    id<MTLBlitCommandEncoder> e = [cb blitCommandEncoder];
    body(e);
    [e endEncoding];
    [cb commit];
    [cb waitUntilCompleted];
}
/* A box in clip coordinates, drawn as a strip: clockwise on screen when just one of y1 < y0 and x1 < x0 holds. */
static void box(id<MTLRenderCommandEncoder> e, float x0, float y0, float x1, float y1, float z, uint32_t rgba) {
    Box b = {{x0, y0, x1, y1}, {(rgba >> 24) / 255.f, (rgba >> 16 & 255) / 255.f, (rgba >> 8 & 255) / 255.f, (rgba & 255) / 255.f}, z, {0}};
    [e setVertexBytes:&b length:sizeof b atIndex:0];
    [e drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4];
}
static uint32_t texel(id<MTLTexture> t, NSUInteger x, NSUInteger y, NSUInteger level) {
    uint8_t p[4];
    [t getBytes:p bytesPerRow:4 fromRegion:MTLRegionMake2D(x, y, 1, 1) mipmapLevel:level];
    return (uint32_t)p[0] << 24 | (uint32_t)p[1] << 16 | (uint32_t)p[2] << 8 | p[3];
}
static uint32_t pixel(id<MTLTexture> t, NSUInteger x, NSUInteger y) { return texel(t, x, y, 0); }
static int count(id<MTLTexture> t, uint32_t rgba) {
    int n = 0;
    for (NSUInteger y = 0; y < SIZE; y++) for (NSUInteger x = 0; x < SIZE; x++) n += pixel(t, x, y) == rgba;
    return n;
}
static BOOL close_to(uint32_t a, uint32_t b) {
    for (int i = 0; i < 32; i += 8) if (abs((int)(a >> i & 255) - (int)(b >> i & 255)) > 2) return NO;
    return YES;
}

static void layouts(id<MTLTexture> to) {
    struct { float at[2]; uint8_t color[4]; } v[] = {
        {{9, 9}, {0}}, {{-1, -1}, {255, 0, 0, 255}}, {{0, -1}, {0, 255, 0, 255}}, {{-1, 0}, {0, 0, 255, 255}}, {{0, 0}, {255, 255, 255, 255}}};
    const struct { float at[6]; } moves = {{9, 9, 0, 0, 1, 1}};
    const uint16_t indices[] = {7, 0, 1, 2, 2, 1, 3};
    MTLVertexDescriptor *vd = [MTLVertexDescriptor vertexDescriptor];
    vd.attributes[0].format = MTLVertexFormatFloat2;
    vd.attributes[1].format = MTLVertexFormatUChar4Normalized;
    vd.attributes[1].offset = 8;
    vd.attributes[2].format = MTLVertexFormatFloat2;
    vd.attributes[2].bufferIndex = 1;
    vd.layouts[0].stride = 12;
    vd.layouts[1].stride = 8;
    vd.layouts[1].stepFunction = MTLVertexStepFunctionPerInstance;
    MTLRenderPipelineDescriptor *d = describe(@"laid_out", @"plain");
    d.vertexDescriptor = vd;
    id<MTLRenderPipelineState> p = pipeline(d);
    id<MTLBuffer> vb = [dev newBufferWithBytes:v length:sizeof v options:0], ib = [dev newBufferWithBytes:indices length:sizeof indices options:0];
    draw(pass(to, nil), ^(id<MTLRenderCommandEncoder> e) {
        [e setRenderPipelineState:p];
        [e setVertexBuffer:vb offset:0 atIndex:0];
        [e setVertexBytes:&moves length:sizeof moves atIndex:1];
        [e drawIndexedPrimitives:MTLPrimitiveTypeTriangle indexCount:6 indexType:MTLIndexTypeUInt16 indexBuffer:ib indexBufferOffset:2
                   instanceCount:2 baseVertex:1 baseInstance:1];
    });
    /* the lower left quarter, and the same moved to the upper right */
    CHECK(count(to, 0) == SIZE * SIZE / 2);
    CHECK(pixel(to, 40, 40) == 0 && pixel(to, 4, 4) == 0);
    CHECK(close_to(pixel(to, 0, 63), 0xf70404ff) && close_to(pixel(to, 31, 32), 0xf7fbfbff));
    CHECK(close_to(pixel(to, 16, 47), 0x088383ff));     /* on the diagonal: green and blue, with a little white */
    CHECK(pixel(to, 32, 31) == pixel(to, 0, 63) && pixel(to, 63, 0) == pixel(to, 31, 32));
}

static void depth_and_stencil(id<MTLTexture> to) {
    MTLRenderPipelineDescriptor *d = describe(@"box", @"flat_color");
    d.depthAttachmentPixelFormat = d.stencilAttachmentPixelFormat = MTLPixelFormatDepth32Float_Stencil8;
    id<MTLRenderPipelineState> p = pipeline(d);
    id<MTLTexture> depth = texture(MTLPixelFormatDepth32Float_Stencil8, SIZE, NO);
    MTLDepthStencilDescriptor *s = [MTLDepthStencilDescriptor new];
    s.depthCompareFunction = MTLCompareFunctionLess;
    s.depthWriteEnabled = YES;
    s.frontFaceStencil.depthStencilPassOperation = MTLStencilOperationReplace;
    s.backFaceStencil = s.frontFaceStencil;
    id<MTLDepthStencilState> nearer = [dev newDepthStencilStateWithDescriptor:s];
    s = [MTLDepthStencilDescriptor new];
    s.frontFaceStencil.stencilCompareFunction = MTLCompareFunctionEqual;
    s.backFaceStencil = s.frontFaceStencil;
    id<MTLDepthStencilState> marked = [dev newDepthStencilStateWithDescriptor:s];
    id<MTLBuffer> seen = [dev newBufferWithLength:24 options:0];
    memset(seen.contents, 255, 24);
    MTLRenderPassDescriptor *rp = pass(to, depth);
    rp.visibilityResultBuffer = seen;
    draw(rp, ^(id<MTLRenderCommandEncoder> e) {
        [e setRenderPipelineState:p];
        [e setDepthStencilState:nearer];
        [e setStencilReferenceValue:1];
        [e setVisibilityResultMode:MTLVisibilityResultModeCounting offset:0];
        box(e, -1, -1, 0, 1, 0.5f, 0xff0000ff);
        [e setStencilReferenceValue:2];
        [e setVisibilityResultMode:MTLVisibilityResultModeCounting offset:8];
        box(e, -1, -1, 1, 1, 0.75f, 0x00ff00ff);      /* behind the first */
        [e setVisibilityResultMode:MTLVisibilityResultModeBoolean offset:16];
        box(e, -1, -1, 1, 1, 0.9f, 0xffffffff);       /* behind both */
        [e setVisibilityResultMode:MTLVisibilityResultModeDisabled offset:0];
        [e setDepthStencilState:marked];
        [e setStencilReferenceValue:1];
        box(e, -1, 0, 1, 1, 0.95f, 0x0000ffff);       /* only where the first is */
    });
    const uint64_t *n = seen.contents;
    CHECK(n[0] == SIZE * SIZE / 2 && n[1] == SIZE * SIZE / 2 && n[2] == 0);
    CHECK(pixel(to, 3, 3) == 0x0000ffff && pixel(to, 3, 60) == 0xff0000ff && pixel(to, 60, 3) == 0x00ff00ff && pixel(to, 60, 60) == 0x00ff00ff);
    id<MTLBuffer> depths = [dev newBufferWithLength:SIZE * SIZE * 4 options:0], marks = [dev newBufferWithLength:SIZE * SIZE options:0];
    blit(^(id<MTLBlitCommandEncoder> e) {
        [e copyFromTexture:depth sourceSlice:0 sourceLevel:0 sourceOrigin:MTLOriginMake(0, 0, 0) sourceSize:MTLSizeMake(SIZE, SIZE, 1)
                  toBuffer:depths destinationOffset:0 destinationBytesPerRow:SIZE * 4 destinationBytesPerImage:SIZE * SIZE * 4
                   options:MTLBlitOptionDepthFromDepthStencil];
        [e copyFromTexture:depth sourceSlice:0 sourceLevel:0 sourceOrigin:MTLOriginMake(0, 0, 0) sourceSize:MTLSizeMake(SIZE, SIZE, 1)
                  toBuffer:marks destinationOffset:0 destinationBytesPerRow:SIZE destinationBytesPerImage:SIZE * SIZE
                   options:MTLBlitOptionStencilFromDepthStencil];
    });
    CHECK(((float *)depths.contents)[0] == 0.5f && ((float *)depths.contents)[SIZE - 1] == 0.75f);
    CHECK(((uint8_t *)marks.contents)[0] == 1 && ((uint8_t *)marks.contents)[SIZE - 1] == 2);
}

static void faces_and_edges(id<MTLTexture> to) {
    id<MTLRenderPipelineState> facing = pipeline(describe(@"box", @"facing")), flat = pipeline(describe(@"box", @"flat_color")),
                               holes = pipeline(describe(@"box", @"holes")), slopes = pipeline(describe(@"box", @"slopes"));
    draw(pass(to, nil), ^(id<MTLRenderCommandEncoder> e) {
        [e setRenderPipelineState:facing];
        box(e, -1, 1, 0, 0, 0, 0);                    /* clockwise: the front */
        box(e, 0, 0, 1, 1, 0, 0);
        [e setCullMode:MTLCullModeBack];
        box(e, -1, -1, 0, 0, 0, 0);
        [e setFrontFacingWinding:MTLWindingCounterClockwise];
        box(e, 0, -1, 1, 0, 0, 0);
    });
    CHECK(pixel(to, 5, 5) == 0x00ff00ff && pixel(to, 60, 5) == 0xff0000ff && pixel(to, 5, 60) == 0 && pixel(to, 60, 60) == 0x00ff00ff);

    draw(pass(to, nil), ^(id<MTLRenderCommandEncoder> e) {
        [e setRenderPipelineState:flat];
        [e setScissorRect:(MTLScissorRect){10, 20, 5, 6}];
        box(e, -1, -1, 1, 1, 0, 0xff0000ff);
        [e setScissorRect:(MTLScissorRect){0, 0, SIZE, SIZE}];
        [e setViewport:(MTLViewport){40, 8, 16, 8, 0, 1}];
        box(e, -1, -1, 1, 1, 0, 0x00ff00ff);
        [e setViewport:(MTLViewport){0, 0, SIZE, SIZE, 0, 1}];
        [e setRenderPipelineState:holes];
        box(e, -1, -1, 1, -0.5f, 0, 0x0000ffff);
        [e setRenderPipelineState:flat];
        box(e, -1, -1, 1, 1, 1.5f, 0xffffffff);       /* past the far plane */
    });
    CHECK(count(to, 0xff0000ff) == 30 && pixel(to, 10, 20) == 0xff0000ff && pixel(to, 14, 25) == 0xff0000ff);
    CHECK(count(to, 0x00ff00ff) == 128 && pixel(to, 40, 8) == 0x00ff00ff);
    CHECK(count(to, 0x0000ffff) == SIZE * 16 / 2 && pixel(to, 2, 63) == 0x0000ffff && pixel(to, 3, 63) == 0);

    draw(pass(to, nil), ^(id<MTLRenderCommandEncoder> e) {
        [e setRenderPipelineState:slopes];
        box(e, -1, -1, 1, 1, 0, 0);
    });
    CHECK(close_to(pixel(to, 30, 30), 0xffff80ff));

    MTLRenderPipelineDescriptor *d = describe(@"box", @"round_point");
    d.inputPrimitiveTopology = MTLPrimitiveTopologyClassPoint;
    id<MTLRenderPipelineState> point = pipeline(d);
    draw(pass(to, nil), ^(id<MTLRenderCommandEncoder> e) {
        Box b = {{1 / 64.f, -1 / 64.f, 1, 1}, {1, 1, 1, 1}, 0, {0}};
        [e setRenderPipelineState:point];
        [e setVertexBytes:&b length:sizeof b atIndex:0];
        [e drawPrimitives:MTLPrimitiveTypePoint vertexStart:0 vertexCount:1];
        b.rect[0] = -1, b.rect[1] = b.rect[3] = 1 - 21 / 64.f, b.rect[2] = 1;
        [e setRenderPipelineState:flat];
        [e setVertexBytes:&b length:sizeof b atIndex:0];
        [e drawPrimitives:MTLPrimitiveTypeLine vertexStart:0 vertexCount:2];
    });
    CHECK(count(to, 0xffffffff) >= SIZE - 1 && count(to, 0xffffffff) <= SIZE && pixel(to, 30, 10) == 0xffffffff);
    CHECK(count(to, 0) == SIZE * SIZE - 81 - count(to, 0xffffffff));       /* a point nine pixels wide */
    CHECK(close_to(pixel(to, 32, 32), 0x808000ff) && close_to(pixel(to, 28, 36), 0x0ef100ff));
}

static void blending_and_targets(id<MTLTexture> to) {
    MTLRenderPipelineDescriptor *d = describe(@"box", @"flat_color");
    MTLRenderPipelineColorAttachmentDescriptor *c = d.colorAttachments[0];
    c.blendingEnabled = YES;
    c.sourceRGBBlendFactor = MTLBlendFactorSourceAlpha;
    c.destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
    c.sourceAlphaBlendFactor = MTLBlendFactorOne;
    c.destinationAlphaBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
    id<MTLRenderPipelineState> over = pipeline(d);
    c.sourceRGBBlendFactor = c.destinationRGBBlendFactor = MTLBlendFactorOne;
    c.rgbBlendOperation = MTLBlendOperationReverseSubtract;
    c.writeMask = MTLColorWriteMaskRed | MTLColorWriteMaskBlue;
    id<MTLRenderPipelineState> less = pipeline(d);
    MTLRenderPassDescriptor *rp = pass(to, nil);
    rp.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 1, 1);
    draw(rp, ^(id<MTLRenderCommandEncoder> e) {
        [e setRenderPipelineState:over];
        box(e, -1, -1, 0, 1, 0, 0xff000080);
        [e setRenderPipelineState:less];
        box(e, 0, -1, 1, 1, 0, 0xffff40ff);
    });
    CHECK(close_to(pixel(to, 5, 5), 0x80007fff) && close_to(pixel(to, 60, 5), 0x0000bfff));

    d = describe(@"box", @"many");
    d.colorAttachments[1].pixelFormat = MTLPixelFormatRG16Uint;
    d.depthAttachmentPixelFormat = MTLPixelFormatDepth32Float;
    id<MTLRenderPipelineState> many = pipeline(d);
    id<MTLTexture> where = texture(MTLPixelFormatRG16Uint, SIZE, NO), depth = texture(MTLPixelFormatDepth32Float, SIZE, NO);
    rp = pass(to, nil);
    rp.colorAttachments[1].texture = where;
    rp.colorAttachments[1].loadAction = MTLLoadActionClear;
    rp.colorAttachments[1].clearColor = MTLClearColorMake(7, 65535, 0, 0);
    rp.depthAttachment.texture = depth;
    rp.depthAttachment.loadAction = MTLLoadActionClear;
    rp.depthAttachment.clearDepth = 1;
    MTLDepthStencilDescriptor *s = [MTLDepthStencilDescriptor new];
    s.depthWriteEnabled = YES;
    id<MTLDepthStencilState> write = [dev newDepthStencilStateWithDescriptor:s];
    draw(rp, ^(id<MTLRenderCommandEncoder> e) {
        [e setRenderPipelineState:many];
        [e setDepthStencilState:write];
        box(e, 0, -1, 1, 1, 0.5f, 0x10203040);
    });
    /* shaders that read what the targets hold: each triangle of the strips sees the one before */
    d = describe(@"box", @"onto");
    d.colorAttachments[1].pixelFormat = MTLPixelFormatRG16Uint;
    id<MTLRenderPipelineState> onto = pipeline(d);
    d.fragmentFunction = [lib newFunctionWithName:@"halved"];
    id<MTLRenderPipelineState> halved = pipeline(d);
    id<MTLTexture> sum = texture(MTLPixelFormatRGBA8Unorm, SIZE, NO);
    MTLRenderPassDescriptor *again = pass(sum, nil);
    again.colorAttachments[0].clearColor = MTLClearColorMake(1, 0.5, 0, 1);
    again.colorAttachments[1].texture = where;
    again.colorAttachments[1].loadAction = MTLLoadActionLoad;
    draw(again, ^(id<MTLRenderCommandEncoder> e) {
        [e setRenderPipelineState:onto];
        box(e, -1, -1, 1, 1, 0, 0);
        box(e, -1, -1, 1, 1, 0, 0);
        [e setRenderPipelineState:halved];
        box(e, -1, -1, 1, 0, 0, 0);
    });
    CHECK(close_to(pixel(sum, 50, 5), 0xff8064ff) && close_to(pixel(sum, 50, 60), 0x80403280) && close_to(pixel(sum, 5, 5), 0xff800eff));
    uint16_t at[2];
    [where getBytes:at bytesPerRow:4 fromRegion:MTLRegionMake2D(50, 33, 1, 1) mipmapLevel:0];
    CHECK(at[0] == 50 && at[1] == 33);
    [where getBytes:at bytesPerRow:4 fromRegion:MTLRegionMake2D(5, 33, 1, 1) mipmapLevel:0];
    CHECK(at[0] == 7 && at[1] == 65535);
    float z[2];
    [depth getBytes:&z[0] bytesPerRow:4 fromRegion:MTLRegionMake2D(50, 33, 1, 1) mipmapLevel:0];
    [depth getBytes:&z[1] bytesPerRow:4 fromRegion:MTLRegionMake2D(5, 33, 1, 1) mipmapLevel:0];
    CHECK(z[0] == 0.25f && z[1] == 1 && pixel(to, 50, 33) == 0x10203040);
}

static void mipmaps_and_blits(id<MTLTexture> to) {
    id<MTLTexture> t = texture(MTLPixelFormatRGBA8Unorm, 4, YES);
    CHECK(t.mipmapLevelCount == 3);
    uint8_t texels[64];
    for (int i = 0; i < 16; i++) memcpy(texels + i * 4, i % 4 < 2 ? (uint8_t[]){255, 0, 0, 255} : (uint8_t[]){0, 0, 255, 255}, 4);
    [t replaceRegion:MTLRegionMake2D(0, 0, 4, 4) mipmapLevel:0 withBytes:texels bytesPerRow:16];
    blit(^(id<MTLBlitCommandEncoder> e) { [e generateMipmapsForTexture:t]; });
    CHECK(texel(t, 0, 0, 1) == 0xff0000ff && texel(t, 1, 1, 1) == 0x0000ffff && close_to(texel(t, 0, 0, 2), 0x800080ff));

    MTLSamplerDescriptor *sd = [MTLSamplerDescriptor new];
    sd.mipFilter = MTLSamplerMipFilterNearest;
    sd.sAddressMode = sd.tAddressMode = MTLSamplerAddressModeRepeat;
    id<MTLSamplerState> s = [dev newSamplerStateWithDescriptor:sd];
    id<MTLRenderPipelineState> p = pipeline(describe(@"box", @"textured"));
    for (int i = 0; i < 3; i++) {
        float lod = i == 2 ? -1 : i * 2;
        /* the last: 4 repeats over 4 pixels, so derivatives must choose the smallest level */
        draw(pass(to, nil), ^(id<MTLRenderCommandEncoder> e) {
            [e setRenderPipelineState:p];
            [e setFragmentTexture:t atIndex:0];
            [e setFragmentSamplerState:s atIndex:0];
            [e setFragmentBytes:&lod length:4 atIndex:0];
            if (i == 2) [e setViewport:(MTLViewport){0, 0, 4, 4, 0, 1}];
            box(e, -1, -1, 1, 1, 0, 0);
        });
        if (i) CHECK(close_to(pixel(to, 1, 1), 0x800080ff));
        else CHECK(pixel(to, 31, 9) == 0xff0000ff && pixel(to, 32, 9) == 0x0000ffff);
    }

    id<MTLBuffer> b = [dev newBufferWithLength:256 options:0];
    id<MTLTexture> copy = texture(MTLPixelFormatRGBA8Unorm, 4, NO);
    blit(^(id<MTLBlitCommandEncoder> e) {
        [e fillBuffer:b range:NSMakeRange(0, 256) value:0x11];
        [e copyFromTexture:t sourceSlice:0 sourceLevel:0 sourceOrigin:MTLOriginMake(1, 0, 0) sourceSize:MTLSizeMake(2, 2, 1)
                  toBuffer:b destinationOffset:16 destinationBytesPerRow:32 destinationBytesPerImage:64];
        [e copyFromBuffer:b sourceOffset:16 sourceBytesPerRow:32 sourceBytesPerImage:64 sourceSize:MTLSizeMake(2, 2, 1)
                toTexture:copy destinationSlice:0 destinationLevel:0 destinationOrigin:MTLOriginMake(2, 2, 0)];
        [e copyFromTexture:t sourceSlice:0 sourceLevel:1 sourceOrigin:MTLOriginMake(1, 0, 0) sourceSize:MTLSizeMake(1, 1, 1)
                 toTexture:copy destinationSlice:0 destinationLevel:0 destinationOrigin:MTLOriginMake(0, 3, 0)];
    });
    const uint8_t *w = b.contents;
    CHECK(w[15] == 0x11 && !memcmp(w + 16, texels + 4, 8) && w[24] == 0x11 && !memcmp(w + 48, texels + 20, 8));
    CHECK(pixel(copy, 2, 2) == 0xff0000ff && pixel(copy, 3, 3) == 0x0000ffff && pixel(copy, 0, 3) == 0x0000ffff && pixel(copy, 0, 0) == 0);
}

int main(void) {
    dev = MTLCreateSystemDefaultDevice();
    queue = [dev newCommandQueue];
    NSError *err = nil;
    lib = [dev newLibraryWithSource:source options:nil error:&err];
    if (!lib) printf("%s\n", err.localizedDescription.UTF8String);
    CHECK(lib);
    id<MTLTexture> to = texture(MTLPixelFormatRGBA8Unorm, SIZE, NO);
    layouts(to);
    depth_and_stencil(to);
    faces_and_edges(to);
    blending_and_targets(to);
    mipmaps_and_blits(to);
    /* threads that draw and end leave nothing behind */
    __block BOOL drew = YES;
    for (int i = 0; i < 8; i++) {
        NSThread *t = [[NSThread alloc] initWithBlock:^{
            id<MTLRenderPipelineState> p = pipeline(describe(@"box", @"slopes"));
            draw(pass(to, nil), ^(id<MTLRenderCommandEncoder> e) {
                [e setRenderPipelineState:p];
                box(e, -1, -1, 1, 1, 0, 0);
            });
            drew = drew && close_to(pixel(to, 30, 30), 0xffff80ff);
        }];
        [t start];
        while (!t.finished) usleep(1000);
    }
    CHECK(drew);
    printf("draw ok\n");
    return 0;
}
