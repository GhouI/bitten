// The software Metal device: a library compiled from AIR (the test's own
// tests/metal/shaders, packed into a metallib next to this program), a
// pipeline, buffers, textures, a render pass that clears, instanced
// triangles with interpolated vertex outputs, a texture read in the
// fragment shader, alpha blending, and command buffer completion.
#import <Metal/Metal.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

typedef struct {
    float x, y, pad0, pad1;
    float r, g, b, a;
} Vertex;

static void pixel(id<MTLTexture> t, int x, int y, uint8_t out[4]) {
    [t getBytes:out bytesPerRow:4 * t.width fromRegion:MTLRegionMake2D(x, y, 1, 1) mipmapLevel:0];
}
static BOOL near(uint8_t a, int b) { return abs((int)a - b) <= 2; }

int main(int argc, char **argv) {
    id<MTLDevice> dev = MTLCreateSystemDefaultDevice();
    CHECK(dev && dev.name.length && dev.hasUnifiedMemory);
    NSString *dir = [[NSString stringWithUTF8String:argv[0]] stringByDeletingLastPathComponent];
    NSError *err = nil;
    id<MTLLibrary> lib = [dev newLibraryWithFile:[dir stringByAppendingPathComponent:@"render.metallib"] error:&err];
    if (!lib && [err.localizedDescription containsString:@"compiling the Metal library failed"]) {
        printf("render skipped (no clang for AIR): %s\n", err.localizedDescription.UTF8String);
        return 0;
    }
    CHECK(lib && !err);
    CHECK([lib.functionNames containsObject:@"tri_vertex"] && [lib.functionNames containsObject:@"tri_fragment"]);
    id<MTLFunction> vf = [lib newFunctionWithName:@"tri_vertex"], ff = [lib newFunctionWithName:@"tri_fragment"];
    CHECK(vf.functionType == MTLFunctionTypeVertex && ff.functionType == MTLFunctionTypeFragment);
    CHECK([lib newFunctionWithName:@"missing"] == nil);

    MTLRenderPipelineDescriptor *pd = [MTLRenderPipelineDescriptor new];
    pd.vertexFunction = vf;
    pd.fragmentFunction = ff;
    pd.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    id<MTLRenderPipelineState> opaque = [dev newRenderPipelineStateWithDescriptor:pd error:&err];
    CHECK(opaque && !err);
    pd.colorAttachments[0].blendingEnabled = YES;
    pd.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorSourceAlpha;
    pd.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
    pd.colorAttachments[0].sourceAlphaBlendFactor = MTLBlendFactorOne;
    pd.colorAttachments[0].destinationAlphaBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
    id<MTLRenderPipelineState> blended = [dev newRenderPipelineStateWithDescriptor:pd error:&err];

    /* the target: 16x16, cleared to blue */
    MTLTextureDescriptor *td = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                                 width:16 height:16 mipmapped:NO];
    td.usage = MTLTextureUsageRenderTarget;
    id<MTLTexture> target = [dev newTextureWithDescriptor:td];
    CHECK(target.width == 16 && target.pixelFormat == MTLPixelFormatBGRA8Unorm);

    /* the fragment shader multiplies by a texture: white, except the
     * texel at (15, 10), which is black */
    MTLTextureDescriptor *wd = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm
                                                                                 width:16 height:16 mipmapped:NO];
    id<MTLTexture> mask = [dev newTextureWithDescriptor:wd];
    uint8_t white[16 * 16 * 4];
    memset(white, 255, sizeof white);
    memset(white + (10 * 16 + 15) * 4, 0, 3);
    [mask replaceRegion:MTLRegionMake2D(0, 0, 16, 16) mipmapLevel:0 withBytes:white bytesPerRow:16 * 4];

    /* a triangle covering the left half: red at the top left, green at the
     * bottom left, red at the top middle */
    Vertex tri[3] = {{-1, 1, 0, 0, 1, 0, 0, 1}, {-1, -1, 0, 0, 0, 1, 0, 1}, {0, 1, 0, 0, 1, 0, 0, 1}};
    id<MTLBuffer> vb = [dev newBufferWithBytes:tri length:sizeof tri options:MTLResourceStorageModeShared];
    CHECK(vb.length == sizeof tri && memcmp(vb.contents, tri, sizeof tri) == 0);

    id<MTLCommandQueue> q = [dev newCommandQueue];
    id<MTLCommandBuffer> cb = [q commandBuffer];
    MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
    rp.colorAttachments[0].texture = target;
    rp.colorAttachments[0].loadAction = MTLLoadActionClear;
    rp.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 1, 1);
    id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rp];
    [enc setRenderPipelineState:opaque];
    [enc setVertexBuffer:vb offset:0 atIndex:0];
    [enc setFragmentTexture:mask atIndex:0];
    /* two instances: the second moved right by half the target */
    [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3 instanceCount:2];
    [enc endEncoding];
    __block int completed = 0;
    [cb addCompletedHandler:^(id<MTLCommandBuffer> b) { completed++; }];
    [cb commit];
    [cb waitUntilCompleted];
    CHECK(completed == 1 && cb.status == MTLCommandBufferStatusCompleted);

    uint8_t p[4];
    pixel(target, 0, 0, p);                       /* top left: red (BGRA) */
    CHECK(p[2] > 230 && p[1] < 30 && near(p[0], 0) && near(p[3], 255));   /* a little green at the pixel centre */
    pixel(target, 0, 14, p);                      /* bottom left: mostly green */
    CHECK(p[1] > 180 && p[2] < 80);
    pixel(target, 1, 7, p);                       /* half way down: a mix */
    CHECK(p[1] > 80 && p[2] > 80 && p[0] < 10);
    pixel(target, 7, 12, p);                      /* below the diagonal: the clear colour */
    CHECK(near(p[0], 255) && near(p[1], 0) && near(p[2], 0));
    pixel(target, 4, 0, p);                       /* the second instance starts at x = 4 */
    CHECK(p[2] > 230 && near(p[0], 0));
    pixel(target, 15, 15, p);                     /* untouched: blue */
    CHECK(near(p[0], 255));

    /* blending: a half-transparent white triangle over the right half */
    Vertex over[3] = {{0, 1, 0, 0, 1, 1, 1, 0.5f}, {1, 1, 0, 0, 1, 1, 1, 0.5f}, {1, -1, 0, 0, 1, 1, 1, 0.5f}};
    id<MTLCommandBuffer> cb2 = [q commandBuffer];
    rp.colorAttachments[0].loadAction = MTLLoadActionLoad;
    enc = [cb2 renderCommandEncoderWithDescriptor:rp];
    [enc setRenderPipelineState:blended];
    [enc setVertexBytes:over length:sizeof over atIndex:0];
    [enc setFragmentTexture:mask atIndex:0];
    [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    [enc endEncoding];
    [cb2 commit];
    [cb2 waitUntilCompleted];
    pixel(target, 14, 1, p);                      /* blue blended with white: (127, 127, 255) */
    CHECK(near(p[0], 255) && near(p[1], 128) && near(p[2], 128));
    pixel(target, 15, 10, p);                     /* the black texel: black at half alpha over blue */
    CHECK(near(p[0], 128) && near(p[1], 0));

    /* samplers and blits */
    MTLSamplerDescriptor *sd = [MTLSamplerDescriptor new];
    sd.minFilter = sd.magFilter = MTLSamplerMinMagFilterLinear;
    CHECK([dev newSamplerStateWithDescriptor:sd] != nil);
    id<MTLTexture> copy = [dev newTextureWithDescriptor:td];
    id<MTLCommandBuffer> cb3 = [q commandBuffer];
    id<MTLBlitCommandEncoder> blit = [cb3 blitCommandEncoder];
    [blit copyFromTexture:target toTexture:copy];
    [blit endEncoding];
    [cb3 commit];
    [cb3 waitUntilCompleted];
    pixel(copy, 0, 0, p);
    CHECK(p[2] > 230);

    /* functions of numbers that only Metal's library has */
    pd.fragmentFunction = [lib newFunctionWithName:@"math_fragment"];
    pd.colorAttachments[0].blendingEnabled = NO;
    id<MTLRenderPipelineState> math = [dev newRenderPipelineStateWithDescriptor:pd error:&err];
    CHECK(math);
    id<MTLCommandBuffer> cb4 = [q commandBuffer];
    enc = [cb4 renderCommandEncoderWithDescriptor:rp];
    [enc setRenderPipelineState:math];
    [enc setVertexBytes:over length:sizeof over atIndex:0];
    [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    [enc endEncoding];
    [cb4 commit];
    [cb4 waitUntilCompleted];
    pixel(target, 14, 1, p);
    CHECK(near(p[2], 200) && near(p[1], 128) && near(p[0], 223) && p[3] == 255);

    /* how long a window-sized pass takes: a clear and two blended
     * triangles over every pixel (reported, not checked) */
    MTLTextureDescriptor *bd = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                                 width:1024 height:640 mipmapped:NO];
    bd.usage = MTLTextureUsageRenderTarget;
    id<MTLTexture> big = [dev newTextureWithDescriptor:bd];
    id<MTLTexture> wide = [dev newTextureWithDescriptor:bd];     /* white, and as large: a read outside a texture has no certain value */
    void *ones = malloc(1024 * 640 * 4);
    memset(ones, 255, 1024 * 640 * 4);
    [wide replaceRegion:MTLRegionMake2D(0, 0, 1024, 640) mipmapLevel:0 withBytes:ones bytesPerRow:1024 * 4];
    free(ones);
    Vertex full[6] = {{-1, 1, 0, 0, 1, 1, 1, 0.5f}, {1, 1, 0, 0, 1, 1, 1, 0.5f}, {1, -1, 0, 0, 1, 1, 1, 0.5f},
                      {-1, 1, 0, 0, 1, 1, 1, 0.5f}, {1, -1, 0, 0, 1, 1, 1, 0.5f}, {-1, -1, 0, 0, 1, 1, 1, 0.5f}};
    rp.colorAttachments[0].texture = big;
    rp.colorAttachments[0].loadAction = MTLLoadActionClear;
    NSTimeInterval t0 = [NSDate timeIntervalSinceReferenceDate];
    for (int i = 0; i < 5; i++) {
        id<MTLCommandBuffer> b = [q commandBuffer];
        enc = [b renderCommandEncoderWithDescriptor:rp];
        [enc setRenderPipelineState:blended];
        [enc setVertexBytes:full length:sizeof full atIndex:0];
        [enc setFragmentTexture:wide atIndex:0];
        [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:6];
        [enc endEncoding];
        [b commit];
        [b waitUntilCompleted];
    }
    printf("render: a 1024x640 pass takes %.1f ms\n", ([NSDate timeIntervalSinceReferenceDate] - t0) * 1000 / 5);
    pixel(big, 512, 320, p);                      /* white at half alpha over blue */
    CHECK(near(p[0], 255) && near(p[1], 128) && near(p[2], 128));

    /* vertex attributes: a square's corners by vertex, and whole numbers of
     * every size by instance, starting at the second */
    {
        MTLRenderPipelineDescriptor *ap = [MTLRenderPipelineDescriptor new];
        ap.vertexFunction = [lib newFunctionWithName:@"attribute_vertex"];
        ap.fragmentFunction = [lib newFunctionWithName:@"tint_fragment"];
        ap.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
        CHECK(ap.vertexFunction && ![dev newRenderPipelineStateWithDescriptor:ap error:&err] && [err.localizedDescription containsString:@"missing"]);
        err = nil;
        typedef struct { uint32_t at[2]; int16_t shift[2]; uint16_t size[2]; uint8_t color[4], last, pad[3]; } Square;
        MTLVertexDescriptor *v = [MTLVertexDescriptor vertexDescriptor];
        const struct { MTLVertexFormat format; NSUInteger offset, buffer; } from[] = {
            {MTLVertexFormatFloat2, 8, 3}, {MTLVertexFormatUInt2, offsetof(Square, at), 0}, {MTLVertexFormatShort2, offsetof(Square, shift), 0},
            {MTLVertexFormatUShort2, offsetof(Square, size), 0}, {MTLVertexFormatUChar4, offsetof(Square, color), 0}, {MTLVertexFormatUChar, offsetof(Square, last), 0}};
        for (int i = 0; i < 6; i++) v.attributes[i].format = from[i].format, v.attributes[i].offset = from[i].offset, v.attributes[i].bufferIndex = from[i].buffer;
        v.layouts[0].stride = sizeof(Square);
        v.layouts[0].stepFunction = MTLVertexStepFunctionPerInstance;
        v.layouts[3].stride = 16;
        ap.vertexDescriptor = v;
        id<MTLRenderPipelineState> squares = [dev newRenderPipelineStateWithDescriptor:ap error:&err];
        CHECK(squares && !err);
        const float corners[4][4] = {{9, 9, 0, 0}, {9, 9, 1, 0}, {9, 9, 0, 1}, {9, 9, 1, 1}};
        const Square list[3] = {{{0, 0}, {0, 0}, {16, 16}, {255, 255, 255, 255}, 7}, {{4, 3}, {-3, -2}, {3, 5}, {255, 0, 0, 255}, 7}, {{8, 8}, {2, 0}, {4, 4}, {0, 255, 0, 255}, 7}};
        const float white4[8] = {0, 0, 0, 0, 1, 1, 1, 1};
        MTLRenderPassDescriptor *p2 = [MTLRenderPassDescriptor renderPassDescriptor];
        p2.colorAttachments[0].texture = target;
        p2.colorAttachments[0].loadAction = MTLLoadActionClear;
        id<MTLCommandBuffer> b = [q commandBuffer];
        enc = [b renderCommandEncoderWithDescriptor:p2];
        [enc setRenderPipelineState:squares];
        [enc setVertexBytes:list length:sizeof list atIndex:0];
        [enc setVertexBytes:corners length:sizeof corners atIndex:3];
        [enc setFragmentBytes:white4 length:sizeof white4 atIndex:0];
        [enc drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4 instanceCount:2 baseInstance:1];
        [enc endEncoding];
        [b commit];
        [b waitUntilCompleted];
        for (int y = 0; y < 16; y++) for (int x = 0; x < 16; x++) {
            pixel(target, x, y, p);
            BOOL red = x >= 1 && x < 4 && y >= 1 && y < 6, green = x >= 10 && x < 14 && y >= 8 && y < 12;
            CHECK(p[2] == (red ? 255 : 0) && p[1] == (green ? 255 : 0) && p[0] == 0);
        }
    }

    /* A pass's first draw after a clear, with no textures, is kept and
     * copied when the same draw comes again; what it reads still counts:
     * a tint changed in place, another clear colour, another target. */
    {
        id<MTLFunction> tf = [lib newFunctionWithName:@"tint_fragment"];
        CHECK(tf);
        MTLRenderPipelineDescriptor *tp = [MTLRenderPipelineDescriptor new];
        tp.vertexFunction = vf;
        tp.fragmentFunction = tf;
        tp.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
        tp.colorAttachments[0].blendingEnabled = YES;
        tp.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorSourceAlpha;
        tp.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
        id<MTLRenderPipelineState> tinted = [dev newRenderPipelineStateWithDescriptor:tp error:&err];
        CHECK(tinted && !err);
        tp.vertexFunction = [lib newFunctionWithName:@"fixed_vertex"];
        id<MTLRenderPipelineState> fixed = [dev newRenderPipelineStateWithDescriptor:tp error:&err];
        CHECK(fixed && !err);
        id<MTLBuffer> tint = [dev newBufferWithLength:32 options:MTLResourceStorageModeShared];
        Vertex half[3] = {{-1, 1, 0, 0, 1, 1, 1, 1}, {1, 1, 0, 0, 1, 1, 1, 1}, {-1, -1, 0, 0, 1, 1, 1, 1}};
        id<MTLTexture> other = [dev newTextureWithDescriptor:td];
        struct { float tint[4]; double clear; id<MTLTexture> t; int want[4]; } steps[] = {
            {{1, 0, 0, 1}, 0, target, {0, 0, 255, 255}},     /* BGRA: red */
            {{1, 0, 0, 1}, 0, target, {0, 0, 255, 255}},     /* the same: copied */
            {{0, 1, 0, 1}, 0, target, {0, 255, 0, 255}},     /* the tint changed in place */
            {{0, 1, 0, 0.5f}, 0, target, {0, 128, 0, 128}},  /* half over black (alpha: one, zero) */
            {{0, 1, 0, 0.5f}, 1, target, {128, 255, 128, 128}}, /* half over white */
            {{0, 1, 0, 0.5f}, 1, other, {128, 255, 128, 128}},
        };
        for (id<MTLRenderPipelineState> pipeline in @[tinted, fixed]) for (int i = 0; i < 6; i++) {
            if (pipeline == fixed) memset(tint.contents, i, 16);
            memcpy((uint8_t *)tint.contents + 16, steps[i].tint, 16);
            MTLRenderPassDescriptor *p2 = [MTLRenderPassDescriptor renderPassDescriptor];
            p2.colorAttachments[0].texture = steps[i].t;
            p2.colorAttachments[0].loadAction = MTLLoadActionClear;
            p2.colorAttachments[0].clearColor = MTLClearColorMake(steps[i].clear, steps[i].clear, steps[i].clear, 1);
            id<MTLCommandBuffer> b = [q commandBuffer];
            enc = [b renderCommandEncoderWithDescriptor:p2];
            [enc setRenderPipelineState:pipeline];
            [enc setVertexBytes:half length:sizeof half atIndex:0];
            [enc setFragmentBuffer:tint offset:0 atIndex:0];
            [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
            [enc endEncoding];
            [b commit];
            [b waitUntilCompleted];
            pixel(steps[i].t, 1, 1, p);            /* inside the triangle (top left) */
            if (!(near(p[0], steps[i].want[0]) && near(p[1], steps[i].want[1]) && near(p[2], steps[i].want[2]) &&
                  near(p[3], steps[i].want[3])))
                printf("tint step %d: %d %d %d %d\n", i, p[0], p[1], p[2], p[3]);
            CHECK(near(p[0], steps[i].want[0]) && near(p[1], steps[i].want[1]) && near(p[2], steps[i].want[2]) &&
                  near(p[3], steps[i].want[3]));
            pixel(steps[i].t, 14, 14, p);          /* outside it: the clear colour */
            CHECK(near(p[0], (int)(steps[i].clear * 255)) && near(p[3], 255));
        }
        tp.fragmentFunction = [lib newFunctionWithName:@"alias_fragment"];
        id<MTLRenderPipelineState> alias = [dev newRenderPipelineStateWithDescriptor:tp error:&err];
        CHECK(alias && !err);
        rp.colorAttachments[0].texture = target;
        memset(tint.contents, 0, 32);
        for (int i = 0; i < 2; i++) {
            ((float *)tint.contents)[3] = i;
            id<MTLCommandBuffer> b = [q commandBuffer];
            enc = [b renderCommandEncoderWithDescriptor:rp];
            [enc setRenderPipelineState:alias];
            [enc setFragmentBuffer:tint offset:0 atIndex:0];
            [enc setFragmentBuffer:tint offset:16 atIndex:1];
            [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
            [enc endEncoding];
            [b commit];
            [b waitUntilCompleted];
            pixel(target, 1, 1, p);
            CHECK(p[1] == i * 255);
        }
    }

    printf("render ok\n");
    return 0;
}
