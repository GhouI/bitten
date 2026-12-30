// CGLTexImageIOSurface2D: a texture on an IOSurface's memory shows what is
// written there, and drawing into the texture reaches the surface on a flush.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

typedef unsigned GLenum;
void glClearColor(float, float, float, float);
void glClear(GLenum);
void glFlush(void);
GLenum glGetError(void);
void glGenTextures(int, unsigned *);
void glDeleteTextures(int, const unsigned *);
void glBindTexture(GLenum, unsigned);
void glPixelStorei(GLenum, int);
void glGetIntegerv(GLenum, int *);
void glReadPixels(int, int, int, int, GLenum, GLenum, void *);
void glTexImage2D(GLenum, int, int, int, int, int, GLenum, GLenum, const void *);
void glTexStorage1D(GLenum, int, GLenum, int);
void glTexStorage2D(GLenum, int, GLenum, int, int);
void glTexStorage3D(GLenum, int, GLenum, int, int, int);
void glGetTexParameteriv(GLenum, GLenum, int *);
void glGetTexLevelParameteriv(GLenum, int, GLenum, int *);
void glGenFramebuffers(int, unsigned *);
void glBindFramebuffer(GLenum, unsigned);
void glFramebufferTexture2D(GLenum, GLenum, GLenum, unsigned, int);
GLenum glCheckFramebufferStatus(GLenum);
CGLContextObj CGLGetCurrentContext(void);
int CGLTexImageIOSurface2D(CGLContextObj, GLenum, GLenum, int, int, GLenum, GLenum, void *, unsigned);
void *IOSurfaceCreate(CFDictionaryRef);
uint32_t *IOSurfaceGetBaseAddress(void *);
size_t IOSurfaceGetBytesPerRow(void *);
int IOSurfaceLock(void *, unsigned, unsigned *), IOSurfaceUnlock(void *, unsigned, unsigned *);
unsigned IOSurfaceGetSeed(void *);

enum {
    WIDTH = 33, HEIGHT = 7, RECTANGLE = 0x84F5, FRAMEBUFFER = 0x8D40, COLOR0 = 0x8CE0, RGBA = 0x1908, BGRA = 0x80E1,
    REVERSED = 0x8367, COLOR_BIT = 0x4000, COMPLETE = 0x8CD5, BAD_CONTEXT = 10004, BAD_VALUE = 10008,
};
static void *surface(void) {
    return IOSurfaceCreate((__bridge CFDictionaryRef)@{
        @"IOSurfaceWidth" : @(WIDTH), @"IOSurfaceHeight" : @(HEIGHT), @"IOSurfaceBytesPerElement" : @4, @"IOSurfacePixelFormat" : @((unsigned)'BGRA')});
}
static void fill(void *s, uint32_t first) {
    IOSurfaceLock(s, 0, NULL);
    for (int y = 0; y < HEIGHT; y++)
        for (int x = 0; x < WIDTH; x++) IOSurfaceGetBaseAddress(s)[y * IOSurfaceGetBytesPerRow(s) / 4 + x] = first + y * 256 + x;
    IOSurfaceUnlock(s, 0, NULL);
}
static uint32_t in_surface(void *s, int x, int y) { return IOSurfaceGetBaseAddress(s)[y * IOSurfaceGetBytesPerRow(s) / 4 + x]; }
static uint32_t in_texture(int x, int y) {
    uint32_t p = 0;
    glReadPixels(x, y, 1, 1, BGRA, REVERSED, &p);
    return p;
}

int main(void) {
    @autoreleasepool {
        NSOpenGLPixelFormatAttribute core[] = {NSOpenGLPFAOpenGLProfile, NSOpenGLProfileVersion3_2Core, 0};
        NSOpenGLPixelFormat *format = [[NSOpenGLPixelFormat alloc] initWithAttributes:core];
        if (!format) {
            puts("appkit gl_surfaces skipped: the host has no OpenGL");
            return 0;
        }
        NSOpenGLContext *context = [[NSOpenGLContext alloc] initWithFormat:format shareContext:nil];
        void *s = surface();
        fill(s, 0xff100000);
        CHECK(CGLTexImageIOSurface2D(NULL, RECTANGLE, RGBA, WIDTH, HEIGHT, BGRA, REVERSED, s, 0) == BAD_CONTEXT);
        [context makeCurrentContext];
        CGLContextObj c = CGLGetCurrentContext();

        unsigned texture, framebuffer;
        glGenTextures(1, &texture);
        glBindTexture(RECTANGLE, texture);
        glPixelStorei(0x0CF5, 8); // the program's own unpacking, which must not matter or change
        glPixelStorei(0x0CF2, 5);
        CHECK(CGLTexImageIOSurface2D(c, RECTANGLE, RGBA, WIDTH + 1, HEIGHT, BGRA, REVERSED, s, 0) == BAD_VALUE);
        CHECK(CGLTexImageIOSurface2D(c, RECTANGLE, RGBA, WIDTH, HEIGHT, BGRA, REVERSED, s, 1) == BAD_VALUE);
        CHECK(CGLTexImageIOSurface2D(c, RECTANGLE, RGBA, WIDTH, HEIGHT, BGRA, REVERSED, s, 0) == 0);
        int length = 0;
        glGetIntegerv(0x0CF2, &length);
        CHECK(length == 5);

        // what the surface held, first row first
        glGenFramebuffers(1, &framebuffer);
        glBindFramebuffer(FRAMEBUFFER, framebuffer);
        glFramebufferTexture2D(FRAMEBUFFER, COLOR0, RECTANGLE, texture, 0);
        CHECK(glCheckFramebufferStatus(FRAMEBUFFER) == COMPLETE);
        CHECK(in_texture(0, 0) == 0xff100000 && in_texture(32, 6) == 0xff100620);

        // drawing arrives with the flush, and changes the surface's seed
        unsigned seed = IOSurfaceGetSeed(s);
        glClearColor(1, 0, 0, 1);
        glClear(COLOR_BIT);
        glFlush();
        CHECK(in_surface(s, 0, 0) == 0xffff0000 && in_surface(s, 32, 6) == 0xffff0000 && IOSurfaceGetSeed(s) != seed);
        glClearColor(0, 0, 1, 1); // again, without binding anything
        glClear(COLOR_BIT);
        glFlush();
        CHECK(in_surface(s, 32, 6) == 0xff0000ff);

        // a surface that was drawn into by hand shows when next bound
        glBindFramebuffer(FRAMEBUFFER, 0);
        glFlush();
        fill(s, 0xff200000);
        glFlush();
        CHECK(in_surface(s, 3, 2) == 0xff200203);
        glBindTexture(RECTANGLE, texture);
        glBindFramebuffer(FRAMEBUFFER, framebuffer);
        CHECK(in_texture(3, 2) == 0xff200203);

        // another surface in the same texture leaves the first alone
        void *other = surface();
        fill(other, 0xff300000);
        CHECK(CGLTexImageIOSurface2D(c, RECTANGLE, RGBA, WIDTH, HEIGHT, BGRA, REVERSED, other, 0) == 0);
        glFramebufferTexture2D(FRAMEBUFFER, COLOR0, RECTANGLE, texture, 0);
        CHECK(in_texture(1, 1) == 0xff300101);
        glClear(COLOR_BIT);
        glFlush();
        CHECK(in_surface(other, 1, 1) == 0xff0000ff && in_surface(s, 1, 1) == 0xff200101);

        // and so does an ordinary image
        glBindFramebuffer(FRAMEBUFFER, 0);
        glTexImage2D(RECTANGLE, 0, RGBA, WIDTH, HEIGHT, 0, BGRA, REVERSED, NULL);
        fill(other, 0xff400000);
        glBindFramebuffer(FRAMEBUFFER, framebuffer);
        glClear(COLOR_BIT);
        glFlush();
        CHECK(in_surface(other, 1, 1) == 0xff400101);

        // and storage for every level at once, whose size is then settled
        glBindFramebuffer(FRAMEBUFFER, 0);
        CHECK(CGLTexImageIOSurface2D(c, RECTANGLE, RGBA, WIDTH, HEIGHT, BGRA, REVERSED, other, 0) == 0 && glGetError() == 0);
        glTexStorage2D(RECTANGLE, 1, 0x8058 /* RGBA8 */, WIDTH, HEIGHT);
        glBindFramebuffer(FRAMEBUFFER, framebuffer);
        glFramebufferTexture2D(FRAMEBUFFER, COLOR0, RECTANGLE, texture, 0);
        glClear(COLOR_BIT);
        glFlush();
        CHECK(in_texture(1, 1) == 0xff0000ff && in_surface(other, 1, 1) == 0xff400101);
        int settled = 0, size = 0;
        glGetTexParameteriv(RECTANGLE, 0x912F /* IMMUTABLE_FORMAT */, &settled);
        CHECK(settled == 1 && glGetError() == 0);
        glTexImage2D(RECTANGLE, 0, RGBA, 4, 4, 0, BGRA, REVERSED, NULL);
        CHECK(glGetError() == 0x502);
        unsigned flat, line, deep;
        glGenTextures(1, &flat), glGenTextures(1, &line), glGenTextures(1, &deep);
        glBindTexture(0x0DE1, flat);
        glTexStorage2D(0x0DE1, 5, 0x8058, 64, 32);
        glGetTexLevelParameteriv(0x0DE1, 4, 0x1000 /* WIDTH */, &size);
        CHECK(size == 4 && glGetError() == 0);
        glTexStorage2D(0x0DE1, 1, 0x8058, 64, 32);
        CHECK(glGetError() == 0x502);
        glBindTexture(0x0DE0, line);
        glTexStorage1D(0x0DE0, 3, 0x8058, 16);
        glGetTexLevelParameteriv(0x0DE0, 2, 0x1000 /* WIDTH */, &size);
        CHECK(size == 4);
        glBindTexture(0x806F, deep);
        glTexStorage3D(0x806F, 2, 0x8058, 8, 8, 6);
        glGetTexLevelParameteriv(0x806F, 1, 0x8071 /* DEPTH */, &size);
        CHECK(size == 3 && glGetError() == 0);
        glDeleteTextures(1, &flat), glDeleteTextures(1, &line), glDeleteTextures(1, &deep);
        glDeleteTextures(1, &texture);
        CHECK(glGetError() == 0);
        CFRelease(other);
        CFRelease(s);
        [NSOpenGLContext clearCurrentContext];
    }
    puts("appkit gl_surfaces ok");
    return 0;
}
