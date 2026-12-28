// A program that shares OpenGL's frames with Metal (it imports the texture
// cache for that) finds no Metal device, so it shows them through OpenGL.
#import <Metal/Metal.h>
#include <stdio.h>

extern int CVOpenGLTextureCacheCreate(const void *, const void *, void *, void *, const void *, void **);

int main(void) {
    @autoreleasepool {
        void *cache = NULL;
        if (MTLCreateSystemDefaultDevice() || MTLCopyAllDevices().count) return puts("FAIL: a Metal device"), 1;
        if (!CVOpenGLTextureCacheCreate(NULL, NULL, NULL, NULL, NULL, &cache)) return puts("FAIL: a texture cache"), 1;
        puts("metal opengl present ok");
    }
    return 0;
}
