#include <dlfcn.h>
// Metal without a GPU: no device; descriptors keep their values and copy.
#import <Metal/Metal.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

/* CoreVideo's textures use a pixel buffer's own memory. */
int32_t CVPixelBufferCreate(const void *, size_t, size_t, uint32_t, const void *, void **);
void *CVPixelBufferGetBaseAddressOfPlane(void *, size_t);
int32_t CVMetalTextureCacheCreate(const void *, const void *, id, const void *, void **);
int32_t CVMetalTextureCacheCreateTextureFromImage(const void *, void *, void *, const void *, NSUInteger, size_t, size_t,
                                                  size_t, void **);
id<MTLTexture> CVMetalTextureGetTexture(void *);
void CFRelease(const void *);

static void video_textures(void) {
    void *image, *cache, *wrapped;
    CHECK(CVPixelBufferCreate(NULL, 32, 16, 0x34323076 /* 420v */, NULL, &image) == 0);
    uint8_t *chroma = CVPixelBufferGetBaseAddressOfPlane(image, 1), pixel[2] = {0};
    CHECK(CVMetalTextureCacheCreate(NULL, NULL, MTLCreateSystemDefaultDevice(), NULL, &cache) == 0);
    CHECK(CVMetalTextureCacheCreateTextureFromImage(NULL, cache, image, NULL, 30 /* RG8 */, 16, 8, 2, &wrapped) == -6661);
    CHECK(CVMetalTextureCacheCreateTextureFromImage(NULL, cache, image, NULL, 9999, 16, 8, 1, &wrapped) == -6684);
    CHECK(CVMetalTextureCacheCreateTextureFromImage(NULL, cache, image, NULL, 30, 16, 8, 1, &wrapped) == 0);
    id<MTLTexture> texture = CVMetalTextureGetTexture(wrapped);
    CHECK(texture.width == 16 && texture.height == 8 && texture.pixelFormat == 30);
    CFRelease(wrapped);
    CFRelease(cache);
    CFRelease(image); /* the texture still holds the memory */
    chroma[2] = 77;
    [texture getBytes:pixel bytesPerRow:2 fromRegion:MTLRegionMake2D(1, 0, 1, 1) mipmapLevel:0];
    CHECK(pixel[0] == 77);
    [texture replaceRegion:MTLRegionMake2D(2, 0, 1, 1) mipmapLevel:0 withBytes:(uint8_t[]){5, 6} bytesPerRow:2];
    CHECK(chroma[4] == 5 && chroma[5] == 6);
}

int main(void) {
    @autoreleasepool {
        video_textures();
        CHECK(MTLCreateSystemDefaultDevice() != nil && MTLCreateSystemDefaultDevice() == MTLCreateSystemDefaultDevice());
        CHECK(MTLCopyAllDevices().count == 1);
        /* The device comes back owned (+1), as programs built against
         * Metal's header release it: taken and let go many times, it lives. */
        typedef id (*create_fn)(void) __attribute__((ns_returns_retained));
        create_fn create = (create_fn)dlsym(RTLD_DEFAULT, "MTLCreateSystemDefaultDevice");
        CHECK(create != NULL);
        for (int i = 0; i < 50; i++) {
            id d = create();
            CHECK(d != nil);
        }
        CHECK(MTLCreateSystemDefaultDevice().name.length > 0);

        MTLTextureDescriptor *t = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                                     width:256 height:64 mipmapped:YES];
        CHECK(t.width == 256 && t.height == 64 && t.depth == 1 && t.mipmapLevelCount == 9);
        CHECK(t.textureType == MTLTextureType2D && t.pixelFormat == MTLPixelFormatBGRA8Unorm);
        t.usage = MTLTextureUsageRenderTarget;
        MTLTextureDescriptor *tc = [t copy];
        CHECK(tc != t && tc.usage == MTLTextureUsageRenderTarget && tc.width == 256);

        MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
        CHECK(pass.colorAttachments[0] == pass.colorAttachments[0]);
        pass.colorAttachments[0].loadAction = MTLLoadActionClear;
        pass.colorAttachments[0].clearColor = MTLClearColorMake(1, 0.5, 0, 1);
        CHECK(pass.colorAttachments[0].storeAction == MTLStoreActionStore);
        CHECK(pass.depthAttachment.clearDepth == 1);
        MTLRenderPassDescriptor *pc = [pass copy];
        CHECK(pc.colorAttachments[0] != pass.colorAttachments[0]);
        CHECK(pc.colorAttachments[0].loadAction == MTLLoadActionClear && pc.colorAttachments[0].clearColor.green == 0.5);
        pass.depthAttachment = nil;
        CHECK(pass.depthAttachment != nil);

        MTLRenderPipelineDescriptor *pipe = [MTLRenderPipelineDescriptor new];
        pipe.label = @"quad";
        pipe.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
        pipe.colorAttachments[0].blendingEnabled = YES;
        CHECK(pipe.colorAttachments[0].writeMask == MTLColorWriteMaskAll);
        CHECK(pipe.rasterSampleCount == 1 && pipe.isRasterizationEnabled);
        MTLRenderPipelineDescriptor *pp = [pipe copy];
        CHECK([pp.label isEqualToString:@"quad"] && pp.colorAttachments[0].isBlendingEnabled);
        [pipe reset];
        CHECK(pipe.label == nil && pipe.colorAttachments[0].pixelFormat == MTLPixelFormatInvalid);

        MTLFunctionConstantValues *k = [MTLFunctionConstantValues new];
        BOOL yes = YES;
        float f[3] = {1, 2, 3};
        [k setConstantValue:&yes type:MTLDataTypeBool atIndex:0];
        [k setConstantValues:f type:MTLDataTypeFloat withRange:NSMakeRange(1, 3)];
        [k setConstantValue:&yes type:MTLDataTypeBool withName:@"useAlpha"];
        CHECK([k copy] != nil);
        [k reset];
    }
    printf("metal ok\n");
    return 0;
}
