/* VTPixelRotationSession, and what CoreVideo says of pixel formats. */
#include "darwin.h"

typedef const void *Ref;
int32_t VTPixelRotationSessionCreate(Ref, void **), VTPixelRotationSessionRotateImage(void *, void *, void *);
int32_t VTPixelTransferSessionTransferImage(void *, void *, void *);
void VTPixelRotationSessionInvalidate(void *);
int32_t VTSessionSetProperty(void *, Ref, Ref);
extern Ref const kVTPixelRotationPropertyKey_Rotation, kVTPixelRotationPropertyKey_FlipHorizontalOrientation, kVTPixelRotationPropertyKey_FlipVerticalOrientation;
extern Ref const kVTRotation_0, kVTRotation_CW90, kVTRotation_180, kVTRotation_CCW90, kVTPixelTransferPropertyKey_ScalingMode;
extern Ref const kCFBooleanTrue, kCFBooleanFalse;
int32_t CVPixelBufferCreate(Ref, size_t, size_t, uint32_t, Ref, void **);
void *CVPixelBufferGetBaseAddress(void *), *CVPixelBufferGetBaseAddressOfPlane(void *, size_t);
size_t CVPixelBufferGetBytesPerRow(void *), CVPixelBufferGetBytesPerRowOfPlane(void *, size_t);
void CFRelease(Ref);
Ref CVPixelFormatDescriptionCreateWithPixelFormatType(Ref, uint32_t), CVPixelFormatDescriptionArrayCreateWithAllPixelFormatTypes(Ref);
Ref CFDictionaryGetValue(Ref, Ref), CFArrayGetValueAtIndex(Ref, long);
long CFArrayGetCount(Ref);
unsigned char CFEqual(Ref, Ref), CFNumberGetValue(Ref, long, void *), CVIsCompressedPixelFormatAvailable(uint32_t);
extern Ref const kCVPixelFormatComponentRange, kCVPixelFormatComponentRange_FullRange, kCVPixelFormatComponentRange_VideoRange,
    kCVPixelFormatPlanes, kCVPixelFormatContainsYCbCr, kCVPixelFormatContainsAlpha, kCVPixelFormatBitsPerBlock, kCVPixelFormatHorizontalSubsampling;

/* The 3 by 2 picture "abc" over "def" turned, as rows of letters. */
static void turned(Ref angle, int flip_x, int flip_y, size_t w, size_t h, const char *want) {
    void *s, *from, *to;
    CHECK(VTPixelRotationSessionCreate(NULL, &s) == 0 && VTSessionSetProperty(s, kVTPixelRotationPropertyKey_Rotation, angle) == 0);
    CHECK(VTSessionSetProperty(s, kVTPixelRotationPropertyKey_FlipHorizontalOrientation, flip_x ? kCFBooleanTrue : kCFBooleanFalse) == 0);
    CHECK(VTSessionSetProperty(s, kVTPixelRotationPropertyKey_FlipVerticalOrientation, flip_y ? kCFBooleanTrue : kCFBooleanFalse) == 0);
    CHECK(CVPixelBufferCreate(NULL, 3, 2, 'BGRA', NULL, &from) == 0 && CVPixelBufferCreate(NULL, w, h, 'BGRA', NULL, &to) == 0);
    uint8_t *p = CVPixelBufferGetBaseAddress(from), *q = CVPixelBufferGetBaseAddress(to);
    for (size_t y = 0; y < 2; y++) for (size_t x = 0; x < 3; x++) for (int c = 0; c < 4; c++)
        p[y * CVPixelBufferGetBytesPerRow(from) + x * 4 + c] = "abcdef"[y * 3 + x] + 40 * (c == 1);
    CHECK(VTPixelRotationSessionRotateImage(s, from, to) == 0);
    for (size_t y = 0; y < h; y++) for (size_t x = 0; x < w; x++) {
        uint8_t *at = q + y * CVPixelBufferGetBytesPerRow(to) + x * 4;
        CHECK(at[0] == want[y * w + x] && at[1] == at[0] + 40 && at[2] == at[0] && at[3] == at[0]);
    }
    CFRelease(from); CFRelease(to); CFRelease(s);
}
static int number(Ref dict, Ref key) {
    int n = -1;
    if (CFDictionaryGetValue(dict, key)) CFNumberGetValue(CFDictionaryGetValue(dict, key), 9, &n);
    return n;
}

int main(void) {
    turned(kVTRotation_0, 0, 0, 3, 2, "abcdef");
    turned(kVTRotation_CW90, 0, 0, 2, 3, "daebfc");
    turned(kVTRotation_CCW90, 0, 0, 2, 3, "cfbead");
    turned(kVTRotation_180, 0, 0, 3, 2, "fedcba");
    turned(kVTRotation_0, 1, 0, 3, 2, "cbafed");
    turned(kVTRotation_0, 0, 1, 3, 2, "defabc");
    turned(kVTRotation_CW90, 1, 0, 2, 3, "adbecf"); /* mirrored after the turn */

    void *s, *from, *to, *wrong;
    CHECK(VTPixelRotationSessionCreate(NULL, &s) == 0 && VTPixelRotationSessionCreate(NULL, NULL) == -12902);
    CHECK(VTSessionSetProperty(s, kVTPixelTransferPropertyKey_ScalingMode, kCFBooleanTrue) == -12900);
    CHECK(VTSessionSetProperty(s, kVTPixelRotationPropertyKey_Rotation, kVTRotation_CW90) == 0);
    CHECK(CVPixelBufferCreate(NULL, 4, 2, '420v', NULL, &from) == 0 && CVPixelBufferCreate(NULL, 2, 4, '420v', NULL, &to) == 0);
    CHECK(CVPixelBufferCreate(NULL, 4, 2, '420v', NULL, &wrong) == 0);
    uint8_t *luma = CVPixelBufferGetBaseAddressOfPlane(from, 0), *chroma = CVPixelBufferGetBaseAddressOfPlane(from, 1);
    for (int y = 0; y < 2; y++) for (int x = 0; x < 4; x++) luma[y * CVPixelBufferGetBytesPerRowOfPlane(from, 0) + x] = 20 + y * 4 + x;
    memcpy(chroma, (uint8_t[]){50, 60, 70, 80}, 4);
    CHECK(VTPixelRotationSessionRotateImage(s, from, wrong) == -12914 && VTPixelTransferSessionTransferImage(s, from, to) == -12903);
    CHECK(VTPixelRotationSessionRotateImage(s, from, to) == 0);
    uint8_t *y = CVPixelBufferGetBaseAddressOfPlane(to, 0), *c = CVPixelBufferGetBaseAddressOfPlane(to, 1);
    size_t yr = CVPixelBufferGetBytesPerRowOfPlane(to, 0), cr = CVPixelBufferGetBytesPerRowOfPlane(to, 1);
    CHECK(y[0] == 24 && y[1] == 20 && y[3 * yr] == 27 && y[3 * yr + 1] == 23);
    CHECK(c[0] == 50 && c[1] == 60 && c[cr] == 70 && c[cr + 1] == 80);
    VTPixelRotationSessionInvalidate(s);
    CHECK(VTPixelRotationSessionRotateImage(s, from, to) == -12903);
    CFRelease(from); CFRelease(to); CFRelease(wrong); CFRelease(s);

    Ref d = CVPixelFormatDescriptionCreateWithPixelFormatType(NULL, '420f'), planes = CFDictionaryGetValue(d, kCVPixelFormatPlanes);
    CHECK(CFEqual(CFDictionaryGetValue(d, kCVPixelFormatComponentRange), kCVPixelFormatComponentRange_FullRange));
    CHECK(CFDictionaryGetValue(d, kCVPixelFormatContainsYCbCr) == kCFBooleanTrue && CFArrayGetCount(planes) == 2);
    CHECK(number(CFArrayGetValueAtIndex(planes, 1), kCVPixelFormatBitsPerBlock) == 16 && number(CFArrayGetValueAtIndex(planes, 1), kCVPixelFormatHorizontalSubsampling) == 2);
    CFRelease(d);
    d = CVPixelFormatDescriptionCreateWithPixelFormatType(NULL, '420v');
    CHECK(CFEqual(CFDictionaryGetValue(d, kCVPixelFormatComponentRange), kCVPixelFormatComponentRange_VideoRange));
    CFRelease(d);
    d = CVPixelFormatDescriptionCreateWithPixelFormatType(NULL, 'BGRA');
    CHECK(CFDictionaryGetValue(d, kCVPixelFormatContainsAlpha) == kCFBooleanTrue && number(d, kCVPixelFormatBitsPerBlock) == 32);
    CFRelease(d);
    CHECK(!CVPixelFormatDescriptionCreateWithPixelFormatType(NULL, 'none') && !CVIsCompressedPixelFormatAvailable('&BGA'));
    d = CVPixelFormatDescriptionArrayCreateWithAllPixelFormatTypes(NULL);
    CHECK(CFArrayGetCount(d) > 40);
    CFRelease(d);
    puts("pixel rotation ok");
    return 0;
}
