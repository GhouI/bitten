/* An animated GIF: its frames and delays from ImageIO, one picture with
 * frames in AppKit, and an image view that plays it. */
#import <AppKit/AppKit.h>
#import <ImageIO/ImageIO.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

static NSMutableData *file;
static void put(const void *bytes, size_t n) { [file appendBytes:bytes length:n]; }
/* A frame of the palette's entries, each its own 3-bit code: cleared after
 * every two, so that codes stay that long. */
static void frame(int left, int top, int w, int h, const char *entries, int delay, int disposal, int transparent) {
    const unsigned char control[] = {0x21, 0xf9, 4, disposal << 2 | (transparent >= 0), delay, 0, transparent < 0 ? 0 : transparent, 0};
    const unsigned char place[] = {0x2c, left, 0, top, 0, w, 0, h, 0, 0, 2};
    put(control, sizeof control);
    put(place, sizeof place);
    unsigned char packed[64] = {0};
    int bits = 0;
#define CODE(v) do { for (int b = 0; b < 3; b++, bits++) packed[bits / 8] |= ((v) >> b & 1) << bits % 8; } while (0)
    for (int i = 0; i < w * h; i++) {
        if (i % 2 == 0) CODE(4);
        CODE(entries[i] - '0');
    }
    CODE(5);
    const unsigned char length = (bits + 7) / 8;
    put(&length, 1);
    put(packed, length);
    put("", 1);
}
/* 4 by 4, played three times. Red all over; green in the middle with a hole,
 * then cleared; blue in a corner, then taken back; white in the other. */
static NSData *animation(void) {
    file = [NSMutableData data];
    put("GIF89a\4\0\4\0\x81\0\0", 13);
    put("\xff\0\0\0\xff\0\0\0\xff\xff\xff\xff", 12);
    put("\x21\xff\x0bNETSCAPE2.0\3\1\3\0\0", 19);
    frame(0, 0, 4, 4, "0000000000000000", 5, 1, -1);
    frame(1, 1, 2, 2, "1311", 20, 2, 3);
    frame(0, 0, 1, 1, "2", 0, 3, -1);
    frame(3, 3, 1, 1, "3", 30, 1, -1);
    put(";", 1);
    return file;
}
static unsigned pixel(CGImageRef image, int x, int y) {
    CFDataRef data = CGDataProviderCopyData(CGImageGetDataProvider(image));
    const unsigned char *p = CFDataGetBytePtr(data) + y * CGImageGetBytesPerRow(image) + 4 * x;
    const unsigned v = (unsigned)p[0] << 24 | (unsigned)p[1] << 16 | (unsigned)p[2] << 8 | p[3];
    CFRelease(data);
    return v;
}
enum { RED = 0xff0000ff, GREEN = 0x00ff00ff, BLUE = 0x0000ffff, WHITE = 0xffffffff, NOTHING = 0 };
static unsigned at(CGImageSourceRef source, size_t i, int x, int y) {
    CGImageRef image = CGImageSourceCreateImageAtIndex(source, i, NULL);
    CHECK(image && CGImageGetWidth(image) == 4 && CGImageGetHeight(image) == 4);
    const unsigned v = pixel(image, x, y);
    CGImageRelease(image);
    return v;
}
static double delay(CGImageSourceRef source, size_t i, CFStringRef key) {
    NSDictionary *all = (__bridge_transfer NSDictionary *)CGImageSourceCopyPropertiesAtIndex(source, i, NULL);
    CHECK([all[(__bridge id)kCGImagePropertyPixelWidth] intValue] == 4);
    return [all[(__bridge id)kCGImagePropertyGIFDictionary][(__bridge id)key] doubleValue];
}
static void check_source(NSData *data) {
    CGImageSourceRef s = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    CHECK(CFEqual(CGImageSourceGetType(s), CFSTR("com.compuserve.gif")) && CGImageSourceGetCount(s) == 4);
    for (int round = 0; round < 2; round++) { /* forwards, and from the start again */
        CHECK(at(s, 0, 0, 0) == RED && at(s, 0, 3, 3) == RED);
        CHECK(at(s, 1, 1, 1) == GREEN && at(s, 1, 2, 1) == RED && at(s, 1, 1, 2) == GREEN && at(s, 1, 0, 0) == RED);
        CHECK(at(s, 2, 0, 0) == BLUE && at(s, 2, 1, 1) == NOTHING && at(s, 2, 3, 0) == RED);
        CHECK(at(s, 3, 0, 0) == RED && at(s, 3, 3, 3) == WHITE && at(s, 3, 2, 2) == NOTHING);
    }
    CHECK(at(s, 2, 0, 0) == BLUE && at(s, 1, 0, 0) == RED); /* and backwards */
    CHECK(!CGImageSourceCreateImageAtIndex(s, 4, NULL) && !CGImageSourceCopyPropertiesAtIndex(s, 4, NULL));
    CHECK(fabs(delay(s, 1, kCGImagePropertyGIFDelayTime) - 0.2) < 1e-6 && fabs(delay(s, 0, kCGImagePropertyGIFDelayTime) - 0.1) < 1e-6);
    CHECK(fabs(delay(s, 0, kCGImagePropertyGIFUnclampedDelayTime) - 0.05) < 1e-6 && delay(s, 2, kCGImagePropertyGIFUnclampedDelayTime) == 0);
    NSDictionary *all = (__bridge_transfer NSDictionary *)CGImageSourceCopyProperties(s, NULL);
    CHECK([all[(__bridge id)kCGImagePropertyGIFDictionary][(__bridge id)kCGImagePropertyGIFLoopCount] intValue] == 3);
    CFRelease(s);
    for (NSUInteger n = 0; n < data.length; n++) { /* cut short, it has the frames that are there */
        s = CGImageSourceCreateWithData((__bridge CFDataRef)[data subdataWithRange:NSMakeRange(0, n)], NULL);
        for (size_t i = 0, count = CGImageSourceGetCount(s); i < count; i++) CGImageRelease(CGImageSourceCreateImageAtIndex(s, i, NULL));
        CFRelease(s);
    }
}
static void check_rep(NSData *data) {
    NSArray *reps = [NSBitmapImageRep imageRepsWithData:data];
    CHECK(reps.count == 1);
    NSBitmapImageRep *rep = reps[0];
    CHECK([[rep valueForProperty:NSImageFrameCount] isEqual:@4] && [[rep valueForProperty:NSImageCurrentFrame] isEqual:@0]);
    CHECK([[rep valueForProperty:NSImageLoopCount] isEqual:@3]);
    unsigned char *seen = rep.bitmapData;
    CHECK(seen[20] == 255 && seen[21] == 0);
    [rep setProperty:NSImageCurrentFrame withValue:@1];
    CHECK(rep.bitmapData == seen && seen[20] == 0 && seen[21] == 255 && pixel(rep.CGImage, 1, 1) == GREEN);
    CHECK(fabs([[rep valueForProperty:NSImageCurrentFrameDuration] doubleValue] - 0.2) < 1e-6);
    NSBitmapImageRep *copy = [rep copy];
    CHECK([[copy valueForProperty:NSImageCurrentFrame] isEqual:@1]);
    [copy setProperty:NSImageCurrentFrame withValue:@3];
    CHECK([[rep valueForProperty:NSImageCurrentFrame] isEqual:@1] && seen[21] == 255);
    [rep setProperty:NSImageCurrentFrame withValue:@9]; /* there is none */
    [rep setProperty:NSImageCurrentFrame withValue:@-1];
    CHECK([[rep valueForProperty:NSImageCurrentFrame] isEqual:@1]);
}
static NSInteger shown(NSImage *image) { return [[(NSBitmapImageRep *)image.representations[0] valueForProperty:NSImageCurrentFrame] integerValue]; }
static void run(double seconds) { [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]]; }
static void check_view(NSData *data) {
    [NSApplication sharedApplication];
    NSImage *image = [[NSImage alloc] initWithData:data];
    CHECK(image.representations.count == 1 && NSEqualSizes(image.size, NSMakeSize(4, 4)));
    NSImageView *view = [NSImageView imageViewWithImage:image];
    CHECK(view.animates);
    run(0.15);
    CHECK(shown(image) == 0); /* on no window */
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 40, 40) styleMask:NSWindowStyleMaskTitled
                                                     backing:NSBackingStoreBuffered defer:YES];
    [window.contentView addSubview:view];
    for (int i = 0; i < 100 && shown(image) == 0; i++) run(0.02);
    CHECK(shown(image) != 0);
    view.animates = NO;
    const NSInteger stopped = shown(image);
    run(0.4);
    CHECK(shown(image) == stopped);
    view.animates = YES; /* three rounds of 0.7 s, and it ends on the last frame */
    run(2.6);
    CHECK(shown(image) == 3);
}
int main(void) {
    @autoreleasepool {
        NSData *data = animation();
        check_source(data);
        check_rep(data);
        check_view(data);
        printf("gif frames ok\n");
    }
    return 0;
}
