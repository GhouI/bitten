/* What an image destination writes, an image source reads back. And what a
 * machine without a smart card reader says about them. */
#include "darwin.h"

typedef const void *ref;
extern ref kCFTypeDictionaryKeyCallBacks;
ref CFDataCreateMutable(ref, long);
long CFDataGetLength(ref);
ref CFStringCreateWithCString(ref, const char *, unsigned);
unsigned char CFArrayContainsValue(ref, struct { long at, count; }, ref);
long CFArrayGetCount(ref);
void CFRelease(ref);
ref CGColorSpaceCreateDeviceRGB(void);
ref CGBitmapContextCreate(void *, unsigned long, unsigned long, unsigned long, unsigned long, ref, unsigned);
ref CGBitmapContextCreateImage(ref);
void CGContextDrawImage(ref, struct { double x, y, w, h; }, ref);
unsigned long CGImageGetWidth(ref), CGImageGetHeight(ref);
ref CGImageDestinationCreateWithData(ref, ref, unsigned long, ref);
void CGImageDestinationAddImage(ref, ref, ref);
_Bool CGImageDestinationFinalize(ref);
ref CGImageDestinationCopyTypeIdentifiers(void), CGImageSourceCopyTypeIdentifiers(void);
ref CGImageSourceCreateWithData(ref, ref), CGImageSourceCreateImageAtIndex(ref, unsigned long, ref);

int SCardEstablishContext(unsigned, ref, ref, int *), SCardIsValidContext(int), SCardReleaseContext(int);
int SCardListReaders(int, const char *, char *, unsigned *);

int main(void) {
    enum { W = 37, H = 21 };
    static unsigned from[W * H], to[W * H];
    for (int i = 0; i < W * H; i++) from[i] = 0xff000000u | (unsigned)(i * 40503) >> 3;
    from[5] = 0;
    ref rgb = CGColorSpaceCreateDeviceRGB();
    ref image = CGBitmapContextCreateImage(CGBitmapContextCreate(from, W, H, 8, W * 4, rgb, 1));
    ref png = CFStringCreateWithCString(0, "public.png", 0x08000100), gif = CFStringCreateWithCString(0, "com.compuserve.gif", 0x08000100);
    ref data = CFDataCreateMutable(0, 0);
    CHECK(!CGImageDestinationCreateWithData(data, gif, 1, 0));
    ref destination = CGImageDestinationCreateWithData(data, png, 1, 0);
    CHECK(destination && !CGImageDestinationFinalize(destination)); /* nothing in it */
    CGImageDestinationAddImage(destination, image, 0);
    CHECK(CGImageDestinationFinalize(destination) && CFDataGetLength(data) > 100);
    CFRelease(destination);
    ref back = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithData(data, 0), 0, 0);
    CHECK(back && CGImageGetWidth(back) == W && CGImageGetHeight(back) == H);
    struct { double x, y, w, h; } all = {0, 0, W, H};
    ref canvas = CGBitmapContextCreate(to, W, H, 8, W * 4, rgb, 1);
    ((void (*)(ref, __typeof__(all), ref))(void *)CGContextDrawImage)(canvas, all, back);
    for (int i = 0; i < W * H; i++) CHECK(to[i] == from[i]);
    CHECK(CFArrayGetCount(CGImageDestinationCopyTypeIdentifiers()) == 1 && CFArrayGetCount(CGImageSourceCopyTypeIdentifiers()) >= 2);

    int context = 0;
    unsigned length = 9;
    CHECK(SCardIsValidContext(context) != 0);
    CHECK(SCardEstablishContext(2, 0, 0, &context) == 0 && SCardIsValidContext(context) == 0);
    CHECK((unsigned)SCardListReaders(context, 0, 0, &length) == 0x8010002eu && length == 0);
    CHECK(SCardReleaseContext(context) == 0);
    puts("imageio_write ok");
    return 0;
}
