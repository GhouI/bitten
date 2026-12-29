// A texture shows an IOSurface: its rows, one of its planes, and what is
// written to it later, until the texture gets other contents.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

typedef void *Surface;
Surface IOSurfaceCreate(CFDictionaryRef);
int IOSurfaceLock(Surface, uint32_t, uint32_t *), IOSurfaceUnlock(Surface, uint32_t, uint32_t *);
void *IOSurfaceGetBaseAddress(Surface), *IOSurfaceGetBaseAddressOfPlane(Surface, size_t);
size_t IOSurfaceGetBytesPerRow(Surface), IOSurfaceGetBytesPerRowOfPlane(Surface, size_t);
int CGLTexImageIOSurface2D(CGLContextObj, unsigned, unsigned, int, int, unsigned, unsigned, Surface, unsigned);
CGLContextObj CGLGetCurrentContext(void);
void glGenTextures(int, unsigned *), glBindTexture(unsigned, unsigned), glDeleteTextures(int, const unsigned *);
void glGetTexImage(unsigned, int, unsigned, unsigned, void *), glPixelStorei(unsigned, int), glGetIntegerv(unsigned, int *);
void glTexImage2D(unsigned, int, int, int, int, int, unsigned, unsigned, const void *);
unsigned glGetError(void);
enum { RECTANGLE = 0x84F5, RGBA8 = 0x8058, BGRA = 0x80E1, BYTES_REVERSED = 0x8367, LUMINANCE = 0x1909, LUMINANCE8 = 0x8040, UNSIGNED_BYTE = 0x1401,
       UNPACK_ROW_LENGTH = 0x0CF2, PACK_ALIGNMENT = 0x0D05, WIDTH = 5, HEIGHT = 3 };

static void fill(Surface s, uint32_t from) {
    CHECK(!IOSurfaceLock(s, 0, NULL));
    for (int y = 0; y < HEIGHT; y++)
        for (int x = 0; x < WIDTH; x++) ((uint32_t *)((char *)IOSurfaceGetBaseAddress(s) + (size_t)y * IOSurfaceGetBytesPerRow(s)))[x] = from + (uint32_t)(y * WIDTH + x);
    CHECK(!IOSurfaceUnlock(s, 0, NULL));
}
static BOOL shows(uint32_t from) {
    uint32_t got[WIDTH * HEIGHT];
    glGetTexImage(RECTANGLE, 0, BGRA, BYTES_REVERSED, got);
    for (uint32_t i = 0; i < WIDTH * HEIGHT; i++) if (got[i] != from + i) return NO;
    return YES;
}

int main(void) {
    @autoreleasepool {
        NSOpenGLPixelFormatAttribute any[] = {NSOpenGLPFADoubleBuffer, 0};
        NSOpenGLPixelFormat *format = [[NSOpenGLPixelFormat alloc] initWithAttributes:any];
        if (!format) {
            puts("surface textures skipped: the host has no OpenGL");
            return 0;
        }
        NSOpenGLContext *context = [[NSOpenGLContext alloc] initWithFormat:format shareContext:nil];
        [context makeCurrentContext];
        CGLContextObj c = CGLGetCurrentContext();
        Surface s = IOSurfaceCreate((__bridge CFDictionaryRef) @{@"IOSurfaceWidth" : @(WIDTH), @"IOSurfaceHeight" : @(HEIGHT), @"IOSurfaceBytesPerElement" : @4,
                                                                 @"IOSurfacePixelFormat" : @('BGRA')});
        fill(s, 0xff102030);
        unsigned textures[2];
        glGenTextures(2, textures);
        glBindTexture(RECTANGLE, textures[0]);
        glPixelStorei(UNPACK_ROW_LENGTH, 77);
        CHECK(!CGLTexImageIOSurface2D(c, RECTANGLE, RGBA8, WIDTH, HEIGHT, BGRA, BYTES_REVERSED, s, 0) && !glGetError() && shows(0xff102030));
        int row = 0;
        glGetIntegerv(UNPACK_ROW_LENGTH, &row);
        CHECK(row == 77);
        glPixelStorei(UNPACK_ROW_LENGTH, 0);

        fill(s, 0xff405060);
        glBindTexture(RECTANGLE, textures[0]);
        CHECK(shows(0xff405060));
        uint32_t own[WIDTH * HEIGHT];
        for (uint32_t i = 0; i < WIDTH * HEIGHT; i++) own[i] = 0xff000000 + i;
        glTexImage2D(RECTANGLE, 0, RGBA8, WIDTH, HEIGHT, 0, BGRA, BYTES_REVERSED, own);
        fill(s, 0xff708090);
        glBindTexture(RECTANGLE, textures[0]);
        CHECK(shows(0xff000000));

        Surface planes = IOSurfaceCreate((__bridge CFDictionaryRef) @{
            @"IOSurfaceWidth" : @8, @"IOSurfaceHeight" : @4, @"IOSurfacePixelFormat" : @('420v'), @"IOSurfacePlaneInfo" : @[
                @{@"IOSurfacePlaneWidth" : @8, @"IOSurfacePlaneHeight" : @4, @"IOSurfacePlaneBytesPerElement" : @1},
                @{@"IOSurfacePlaneWidth" : @4, @"IOSurfacePlaneHeight" : @2, @"IOSurfacePlaneBytesPerElement" : @2} ]});
        IOSurfaceLock(planes, 0, NULL);
        for (int y = 0; y < 4; y++) memset((char *)IOSurfaceGetBaseAddressOfPlane(planes, 0) + (size_t)y * IOSurfaceGetBytesPerRowOfPlane(planes, 0), 50 + y, 8);
        IOSurfaceUnlock(planes, 0, NULL);
        glBindTexture(RECTANGLE, textures[1]);
        CHECK(!CGLTexImageIOSurface2D(c, RECTANGLE, LUMINANCE8, 8, 4, LUMINANCE, UNSIGNED_BYTE, planes, 0) && !glGetError());
        unsigned char bright[32];
        glPixelStorei(PACK_ALIGNMENT, 1);
        glGetTexImage(RECTANGLE, 0, LUMINANCE, UNSIGNED_BYTE, bright);
        CHECK(bright[0] == 50 && bright[31] == 53);

        CHECK(CGLTexImageIOSurface2D(c, RECTANGLE, RGBA8, WIDTH + 1, HEIGHT, BGRA, BYTES_REVERSED, s, 0) == 10008);
        CHECK(CGLTexImageIOSurface2D(c, RECTANGLE, RGBA8, 4, 2, BGRA, BYTES_REVERSED, planes, 2) == 10008);
        CHECK(CGLTexImageIOSurface2D(NULL, RECTANGLE, RGBA8, WIDTH, HEIGHT, BGRA, BYTES_REVERSED, s, 0) == 10004);
        glDeleteTextures(2, textures);
        CFRelease(planes);
        CFRelease(s);
        puts("surface textures ok");
    }
    return 0;
}
