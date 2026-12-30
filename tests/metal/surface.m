// A texture over an IOSurface: what is drawn into the one is in the other,
// within the surface's own rows, and it keeps the surface.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

extern void *IOSurfaceCreate(CFDictionaryRef), *IOSurfaceGetBaseAddress(void *);
extern size_t IOSurfaceGetBytesPerRow(void *);

@interface NSObject (Surfaces)
- (id<MTLTexture>)newTextureWithDescriptor:(MTLTextureDescriptor *)d iosurface:(void *)s plane:(NSUInteger)p;
- (id)iosurface;
- (NSUInteger)iosurfacePlane;
@end

int main(void) {
    id<MTLDevice> dev = MTLCreateSystemDefaultDevice();
    void *s = IOSurfaceCreate((__bridge CFDictionaryRef)@{@"IOSurfaceWidth" : @50, @"IOSurfaceHeight" : @20, @"IOSurfaceBytesPerElement" : @4,
                                                          @"IOSurfaceBytesPerRow" : @256, @"IOSurfacePixelFormat" : @((unsigned)'BGRA')});
    CHECK(s && IOSurfaceGetBytesPerRow(s) == 256);
    uint8_t *bytes = IOSurfaceGetBaseAddress(s);
    MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:50 height:20 mipmapped:NO];
    d.usage = MTLTextureUsageShaderRead | MTLTextureUsageRenderTarget;
    NSObject *device = (NSObject *)dev;
    id<MTLTexture> t = [device newTextureWithDescriptor:d iosurface:s plane:0];
    CHECK(t.width == 50 && [(NSObject *)t iosurface] == (__bridge id)s && [(NSObject *)t iosurfacePlane] == 0);

    MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
    pass.colorAttachments[0].texture = t;
    pass.colorAttachments[0].loadAction = MTLLoadActionClear;
    pass.colorAttachments[0].clearColor = MTLClearColorMake(1, 0.2, 0, 1);
    id<MTLCommandBuffer> cb = [[dev newCommandQueue] commandBuffer];
    [[cb renderCommandEncoderWithDescriptor:pass] endEncoding];
    [cb commit];
    [cb waitUntilCompleted];
    const uint8_t orange[4] = {0, 51, 255, 255}, blue[4] = {255, 0, 0, 255};
    CHECK(!memcmp(bytes, orange, 4) && !memcmp(bytes + 19 * 256 + 49 * 4, orange, 4) && !bytes[50 * 4 + 3]);

    /* and the other way */
    uint8_t read[4];
    memcpy(bytes + 256 + 8, blue, 4);
    [t getBytes:read bytesPerRow:4 fromRegion:MTLRegionMake2D(2, 1, 1, 1) mipmapLevel:0];
    CHECK(!memcmp(read, blue, 4));

    d.width = 51;
    CHECK(![device newTextureWithDescriptor:d iosurface:s plane:0]);
    d.width = 10;
    CHECK(![device newTextureWithDescriptor:d iosurface:s plane:1] && [device newTextureWithDescriptor:d iosurface:s plane:0]);
    CFRelease(s);
    CHECK([(NSObject *)t iosurface] && bytes[0] == 0 && bytes[2] == 255);
    printf("surface ok\n");
    return 0;
}
