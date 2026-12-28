/* CoreVideo pixel buffers, pools and attachments, and VideoToolbox's pixel transfer. */
#include "darwin.h"

typedef const void *Ref;
typedef void *Buffer;
typedef struct { double x, y, width, height; } Rect;
typedef struct { double width, height; } Size;
#define FOUR(a, b, c, d) ((uint32_t)(a) << 24 | (b) << 16 | (c) << 8 | (d))
#define BGRA FOUR('B', 'G', 'R', 'A')
#define NV12 FOUR('4', '2', '0', 'v')
#define NV12_FULL FOUR('4', '2', '0', 'f')
#define P010 FOUR('x', '4', '2', '0')
#define I420 FOUR('y', '4', '2', '0')

int32_t CVPixelBufferCreate(Ref, size_t, size_t, uint32_t, Ref, Buffer *);
int32_t CVPixelBufferCreateWithBytes(Ref, size_t, size_t, uint32_t, void *, size_t, void (*)(void *, const void *), void *, Ref, Buffer *);
int32_t CVPixelBufferCreateWithPlanarBytes(Ref, size_t, size_t, uint32_t, void *, size_t, size_t, void **, size_t *, size_t *, size_t *,
    void (*)(void *, const void *, size_t, size_t, const void **), void *, Ref, Buffer *);
int32_t CVPixelBufferLockBaseAddress(Buffer, uint64_t), CVPixelBufferUnlockBaseAddress(Buffer, uint64_t);
size_t CVPixelBufferGetWidth(Buffer), CVPixelBufferGetHeight(Buffer), CVPixelBufferGetBytesPerRow(Buffer), CVPixelBufferGetPlaneCount(Buffer);
size_t CVPixelBufferGetWidthOfPlane(Buffer, size_t), CVPixelBufferGetHeightOfPlane(Buffer, size_t), CVPixelBufferGetBytesPerRowOfPlane(Buffer, size_t);
uint8_t *CVPixelBufferGetBaseAddress(Buffer), *CVPixelBufferGetBaseAddressOfPlane(Buffer, size_t);
uint32_t CVPixelBufferGetPixelFormatType(Buffer);
unsigned char CVPixelBufferIsPlanar(Buffer);
void *CVPixelBufferGetIOSurface(Buffer);
int32_t CVPixelBufferFillExtendedPixels(Buffer);
Ref CVPixelBufferRetain(Buffer);
void CVPixelBufferRelease(Buffer);
unsigned long CVPixelBufferGetTypeID(void), CFGetTypeID(Ref);
int32_t CVPixelBufferPoolCreate(Ref, Ref, Ref, void **), CVPixelBufferPoolCreatePixelBuffer(Ref, void *, Buffer *);
int32_t CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(Ref, void *, Ref, Buffer *);
void CVPixelBufferPoolRelease(void *);
void CVBufferSetAttachment(Buffer, Ref, Ref, uint32_t), CVBufferRemoveAttachment(Buffer, Ref), CVBufferRemoveAllAttachments(Buffer);
Ref CVBufferGetAttachment(Buffer, Ref, uint32_t *), CVBufferGetAttachments(Buffer, uint32_t), CVBufferCopyAttachment(Buffer, Ref, uint32_t *);
void CVBufferPropagateAttachments(Buffer, Buffer);
Rect CVImageBufferGetCleanRect(Buffer);
Size CVImageBufferGetDisplaySize(Buffer);
Ref CVYCbCrMatrixGetStringForIntegerCodePoint(int), CVColorPrimariesGetStringForIntegerCodePoint(int), CVTransferFunctionGetStringForIntegerCodePoint(int);
int CVYCbCrMatrixGetIntegerCodePointForString(Ref), CVTransferFunctionGetIntegerCodePointForString(Ref);
extern Ref const kCVPixelBufferPixelFormatTypeKey, kCVPixelBufferWidthKey, kCVPixelBufferHeightKey, kCVPixelBufferPoolAllocationThresholdKey;
extern Ref const kCVPixelBufferExtendedPixelsRightKey, kCVPixelBufferExtendedPixelsBottomKey;
extern Ref const kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_601_4, kCVImageBufferYCbCrMatrix_ITU_R_709_2;
extern Ref const kCVImageBufferColorPrimaries_P3_D65, kCVImageBufferTransferFunction_ITU_R_709_2;
extern Ref const kCVImageBufferPixelAspectRatioKey, kCVImageBufferPixelAspectRatioHorizontalSpacingKey, kCVImageBufferPixelAspectRatioVerticalSpacingKey;
extern Ref const kCVImageBufferCleanApertureKey, kCVImageBufferCleanApertureWidthKey, kCVImageBufferCleanApertureHeightKey, kCVImageBufferCleanApertureHorizontalOffsetKey;
int32_t VTPixelTransferSessionCreate(Ref, void **), VTPixelTransferSessionTransferImage(void *, Buffer, Buffer), VTSessionSetProperty(void *, Ref, Ref);
int32_t VTSessionCopyProperty(void *, Ref, Ref, void *), VTCreateCGImageFromCVPixelBuffer(Buffer, Ref, void **);
void VTPixelTransferSessionInvalidate(void *);
int32_t VTMultiPassStorageClose(void *), VTCompressionSessionCompleteFrames(void *, ...);
extern Ref const kVTPixelTransferPropertyKey_ScalingMode, kVTScalingMode_Letterbox, kVTPixelTransferPropertyKey_DownsamplingMode, kVTDownsamplingMode_Average;
extern Ref const kVTCompressionPropertyKey_AverageBitRate;
size_t CGImageGetWidth(void *);

extern const char kCFTypeDictionaryKeyCallBacks[], kCFTypeDictionaryValueCallBacks[];
Ref CFDictionaryCreate(Ref, const void **, const void **, long, const void *, const void *), CFDictionaryGetValue(Ref, Ref);
Ref CFNumberCreate(Ref, long, const void *);
void CFRelease(Ref);
long CFGetRetainCount(Ref);
unsigned char CFEqual(Ref, Ref);

static Ref numbers(int count, const Ref *keys, const double *values) {
    Ref boxes[4];
    for (int i = 0; i < count; i++) boxes[i] = CFNumberCreate(NULL, 13, &values[i]);
    Ref dict = CFDictionaryCreate(NULL, (const void **)keys, boxes, count, kCFTypeDictionaryKeyCallBacks, kCFTypeDictionaryValueCallBacks);
    for (int i = 0; i < count; i++) CFRelease(boxes[i]);
    return dict;
}

static int released;
static void on_release(void *context, const void *base) { CHECK(context == &released && base); released++; }
static void on_planar_release(void *context, const void *data, size_t size, size_t planes, const void **bases) {
    CHECK(context == &released && planes == 3 && bases[0] && bases[2]);
    released++;
}

static void test_buffers(void) {
    Buffer b = (Buffer)1;
    CHECK(CVPixelBufferCreate(NULL, 100, 50, FOUR('n', 'o', 'n', 'e'), NULL, &b) == -6680 && !b);
    CHECK(CVPixelBufferCreate(NULL, 0, 50, BGRA, NULL, &b) == -6681);
    CHECK(CVPixelBufferCreate(NULL, 100, 50, BGRA, NULL, NULL) == -6661);
    CHECK(CVPixelBufferCreate(NULL, 101, 51, BGRA, NULL, &b) == 0 && CFGetTypeID(b) == CVPixelBufferGetTypeID());
    CHECK(CVPixelBufferGetWidth(b) == 101 && CVPixelBufferGetHeight(b) == 51 && !CVPixelBufferIsPlanar(b));
    CHECK(CVPixelBufferGetBytesPerRow(b) >= 404 && CVPixelBufferGetBytesPerRow(b) % 64 == 0);
    CHECK(CVPixelBufferGetPlaneCount(b) == 0 && !CVPixelBufferGetBaseAddressOfPlane(b, 0) && !CVPixelBufferGetIOSurface(b));
    CHECK(CVPixelBufferUnlockBaseAddress(b, 0) == -6660 && CVPixelBufferLockBaseAddress(b, 0) == 0);
    CHECK(CVPixelBufferGetBaseAddress(b) && CVPixelBufferUnlockBaseAddress(b, 0) == 0);
    CHECK(CVPixelBufferRetain(b) == b && CFGetRetainCount(b) == 2);
    CVPixelBufferRelease(b);
    CVPixelBufferRelease(b);
    CHECK(!CVPixelBufferRetain(NULL));
    CVPixelBufferRelease(NULL);

    CHECK(CVPixelBufferCreate(NULL, 101, 51, P010, NULL, &b) == 0 && CVPixelBufferGetPlaneCount(b) == 2);
    CHECK(CVPixelBufferGetWidthOfPlane(b, 0) == 101 && CVPixelBufferGetWidthOfPlane(b, 1) == 51);
    CHECK(CVPixelBufferGetHeightOfPlane(b, 1) == 26 && CVPixelBufferGetBytesPerRowOfPlane(b, 1) >= 204);
    CHECK(CVPixelBufferGetWidthOfPlane(b, 2) == 0 && CVPixelBufferGetPixelFormatType(b) == P010);
    uint8_t *info = CVPixelBufferGetBaseAddress(b); /* where each plane is, big-endian */
    CHECK(CVPixelBufferGetBaseAddressOfPlane(b, 1) == info + (info[8] << 24 | info[9] << 16 | info[10] << 8 | info[11]));
    CVPixelBufferRelease(b);

    Ref keys[] = {kCVPixelBufferExtendedPixelsRightKey, kCVPixelBufferExtendedPixelsBottomKey};
    Ref attributes = numbers(2, keys, (double[]){4, 2});
    CHECK(CVPixelBufferCreate(NULL, 6, 4, NV12, attributes, &b) == 0);
    uint8_t *luma = CVPixelBufferGetBaseAddressOfPlane(b, 0);
    size_t row = CVPixelBufferGetBytesPerRowOfPlane(b, 0);
    for (int y = 0; y < 4; y++) for (int x = 0; x < 6; x++) luma[y * row + x] = (uint8_t)(10 * y + x);
    CHECK(CVPixelBufferFillExtendedPixels(b) == 0 && luma[2 * row + 9] == 25 && luma[5 * row + 9] == 35);
    CVPixelBufferRelease(b);
    CFRelease(attributes);

    static uint8_t bytes[64];
    CHECK(CVPixelBufferCreateWithBytes(NULL, 4, 4, BGRA, bytes, 16, on_release, &released, NULL, &b) == 0);
    CHECK(CVPixelBufferGetBaseAddress(b) == bytes && CVPixelBufferGetBytesPerRow(b) == 16);
    CVPixelBufferRelease(b);
    CHECK(released == 1);
    void *bases[] = {bytes, bytes + 16, bytes + 20};
    size_t widths[] = {4, 2, 2}, heights[] = {4, 2, 2}, rows[] = {4, 2, 2};
    CHECK(CVPixelBufferCreateWithPlanarBytes(NULL, 4, 4, I420, NULL, 0, 3, bases, widths, heights, rows,
                                             on_planar_release, &released, NULL, &b) == 0);
    CHECK(CVPixelBufferGetBaseAddressOfPlane(b, 2) == bytes + 20 && CVPixelBufferGetHeightOfPlane(b, 1) == 2);
    CVPixelBufferRelease(b);
    CHECK(released == 2);
}

static void test_attachments(void) {
    Buffer a, b;
    uint32_t mode = 9;
    CHECK(CVPixelBufferCreate(NULL, 720, 576, NV12, NULL, &a) == 0 && CVPixelBufferCreate(NULL, 720, 576, NV12, NULL, &b) == 0);
    CVBufferSetAttachment(a, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_601_4, 1);
    CHECK(CVBufferGetAttachment(a, kCVImageBufferYCbCrMatrixKey, &mode) == kCVImageBufferYCbCrMatrix_ITU_R_601_4 && mode == 1);
    Ref aspect_keys[] = {kCVImageBufferPixelAspectRatioHorizontalSpacingKey, kCVImageBufferPixelAspectRatioVerticalSpacingKey};
    Ref aspect = numbers(2, aspect_keys, (double[]){16, 15});
    CVBufferSetAttachment(a, kCVImageBufferPixelAspectRatioKey, aspect, 0);
    CFRelease(aspect);
    CHECK(CVImageBufferGetDisplaySize(a).width == 768 && CVImageBufferGetDisplaySize(a).height == 576);
    CVBufferPropagateAttachments(a, b);
    CHECK(CVBufferGetAttachment(b, kCVImageBufferYCbCrMatrixKey, NULL) && !CVBufferGetAttachment(b, kCVImageBufferPixelAspectRatioKey, NULL));
    CHECK(CFDictionaryGetValue(CVBufferGetAttachments(b, 1), kCVImageBufferYCbCrMatrixKey) && !CVBufferGetAttachments(b, 0));
    Ref clean_keys[] = {kCVImageBufferCleanApertureWidthKey, kCVImageBufferCleanApertureHeightKey, kCVImageBufferCleanApertureHorizontalOffsetKey};
    Ref clean = numbers(3, clean_keys, (double[]){700, 576, 2});
    CVBufferSetAttachment(b, kCVImageBufferCleanApertureKey, clean, 1);
    CFRelease(clean);
    Rect r = CVImageBufferGetCleanRect(b);
    CHECK(r.x == 12 && r.y == 0 && r.width == 700 && r.height == 576);
    CVBufferRemoveAttachment(b, kCVImageBufferCleanApertureKey);
    CHECK(!CVBufferCopyAttachment(b, kCVImageBufferCleanApertureKey, NULL));
    CVBufferRemoveAllAttachments(a);
    CHECK(!CVBufferGetAttachment(a, kCVImageBufferYCbCrMatrixKey, NULL));
    CVPixelBufferRelease(a);
    CVPixelBufferRelease(b);

    CHECK(CVYCbCrMatrixGetStringForIntegerCodePoint(6) == kCVImageBufferYCbCrMatrix_ITU_R_601_4);
    CHECK(CVColorPrimariesGetStringForIntegerCodePoint(12) == kCVImageBufferColorPrimaries_P3_D65);
    CHECK(CVTransferFunctionGetStringForIntegerCodePoint(6) == kCVImageBufferTransferFunction_ITU_R_709_2);
    CHECK(!CVYCbCrMatrixGetStringForIntegerCodePoint(2) && CVYCbCrMatrixGetIntegerCodePointForString(NULL) == 2);
    CHECK(CVYCbCrMatrixGetIntegerCodePointForString(kCVImageBufferYCbCrMatrix_ITU_R_601_4) == 6);
    CHECK(CVTransferFunctionGetIntegerCodePointForString(kCVImageBufferTransferFunction_ITU_R_709_2) == 1);
}

static void test_pool(void) {
    Ref keys[] = {kCVPixelBufferPixelFormatTypeKey, kCVPixelBufferWidthKey, kCVPixelBufferHeightKey};
    Ref attributes = numbers(3, keys, (double[]){NV12, 64, 48}), partial = numbers(2, keys, (double[]){NV12, 64});
    void *pool;
    Buffer a, b;
    CHECK(CVPixelBufferPoolCreate(NULL, NULL, partial, &pool) == -6682);
    CHECK(CVPixelBufferPoolCreate(NULL, NULL, attributes, &pool) == 0);
    CHECK(CVPixelBufferPoolCreatePixelBuffer(NULL, pool, &a) == 0 && CVPixelBufferGetHeight(a) == 48);
    void *first = CVPixelBufferGetBaseAddressOfPlane(a, 0);
    Ref limit = numbers(1, &kCVPixelBufferPoolAllocationThresholdKey, (double[]){1});
    CHECK(CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(NULL, pool, limit, &b) == -6689 && !b);
    CVPixelBufferRelease(a);
    CHECK(CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(NULL, pool, limit, &b) == 0);
    CHECK(CVPixelBufferGetBaseAddressOfPlane(b, 0) == first); /* the memory came back */
    CVPixelBufferPoolRelease(pool);
    CHECK(CVPixelBufferGetWidth(b) == 64);
    CVPixelBufferRelease(b);
    CFRelease(attributes); CFRelease(partial); CFRelease(limit);
}

static int near(int a, int b) { return a - b <= 2 && b - a <= 2; }
static void fill(Buffer b, uint8_t blue, uint8_t green, uint8_t red) {
    uint8_t *base = CVPixelBufferGetBaseAddress(b);
    for (size_t y = 0; y < CVPixelBufferGetHeight(b); y++)
        for (size_t x = 0; x < CVPixelBufferGetWidth(b); x++)
            memcpy(base + y * CVPixelBufferGetBytesPerRow(b) + 4 * x, (uint8_t[]){blue, green, red, 255}, 4);
}
static uint8_t *at(Buffer b, size_t x, size_t y) {
    return CVPixelBufferGetBaseAddress(b) + y * CVPixelBufferGetBytesPerRow(b) + 4 * x;
}

static void test_transfer(void) {
    Buffer rgb, yuv, deep, back, wide;
    void *s, *value;
    CHECK(VTPixelTransferSessionCreate(NULL, &s) == 0);
    CHECK(CVPixelBufferCreate(NULL, 34, 18, BGRA, NULL, &rgb) == 0 && CVPixelBufferCreate(NULL, 34, 18, NV12, NULL, &yuv) == 0);
    CHECK(CVPixelBufferCreate(NULL, 34, 18, P010, NULL, &deep) == 0 && CVPixelBufferCreate(NULL, 34, 18, BGRA, NULL, &back) == 0);
    CHECK(CVPixelBufferCreate(NULL, 100, 18, BGRA, NULL, &wide) == 0);
    CVBufferSetAttachment(rgb, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2, 1);
    fill(rgb, 0, 0, 255);
    CHECK(VTPixelTransferSessionTransferImage(s, rgb, yuv) == 0);
    /* Red in BT.709, video range: Y' 63, Cb 102, Cr 240. */
    uint8_t *luma = CVPixelBufferGetBaseAddressOfPlane(yuv, 0), *chroma = CVPixelBufferGetBaseAddressOfPlane(yuv, 1);
    CHECK(near(luma[20], 63) && near(chroma[4], 102) && near(chroma[5], 240));
    CHECK(CVBufferGetAttachment(yuv, kCVImageBufferYCbCrMatrixKey, NULL) == kCVImageBufferYCbCrMatrix_ITU_R_709_2);
    CHECK(VTPixelTransferSessionTransferImage(s, yuv, deep) == 0);
    luma = CVPixelBufferGetBaseAddressOfPlane(deep, 0);
    CHECK(near((luma[2] | luma[3] << 8) >> 6, 63 * 4) && !(luma[2] & 0x3f));
    CHECK(VTPixelTransferSessionTransferImage(s, deep, back) == 0);
    for (size_t y = 0; y < 18; y++) for (size_t x = 0; x < 34; x++) CHECK(near(at(back, x, y)[2], 255) && near(at(back, x, y)[0], 0));

    CHECK(VTSessionSetProperty(s, kVTPixelTransferPropertyKey_ScalingMode, kVTScalingMode_Letterbox) == 0);
    CHECK(VTSessionCopyProperty(s, kVTPixelTransferPropertyKey_ScalingMode, NULL, &value) == 0 && CFEqual(value, kVTScalingMode_Letterbox));
    CFRelease(value);
    CHECK(VTSessionSetProperty(s, kVTCompressionPropertyKey_AverageBitRate, kVTScalingMode_Letterbox) == -12900);
    CHECK(VTPixelTransferSessionTransferImage(s, rgb, wide) == 0); /* 34 across, in the middle of 100 */
    CHECK(at(wide, 32, 9)[2] == 0 && at(wide, 32, 9)[3] == 255 && at(wide, 33, 9)[2] == 255 && at(wide, 66, 9)[2] == 255 && at(wide, 67, 9)[2] == 0);

    /* Averaging down keeps the mean of fine stripes. */
    for (size_t y = 0; y < 18; y++) for (size_t x = 0; x < 100; x++) at(wide, x, y)[2] = x & 1 ? 200 : 0;
    Buffer small;
    CHECK(CVPixelBufferCreate(NULL, 25, 6, BGRA, NULL, &small) == 0);
    VTSessionSetProperty(s, kVTPixelTransferPropertyKey_ScalingMode, NULL);
    CHECK(VTSessionSetProperty(s, kVTPixelTransferPropertyKey_DownsamplingMode, kVTDownsamplingMode_Average) == 0);
    CHECK(VTPixelTransferSessionTransferImage(s, wide, small) == 0 && near(at(small, 12, 3)[2], 100));

    void *image = NULL;
    CHECK(VTCreateCGImageFromCVPixelBuffer(yuv, NULL, &image) == 0 && CGImageGetWidth(image) == 34);
    CFRelease(image);
    Buffer odd;
    CHECK(CVPixelBufferCreate(NULL, 48, 2, FOUR('v', '2', '1', '0'), NULL, &odd) == 0);
    CHECK(VTPixelTransferSessionTransferImage(s, rgb, odd) == -12905 && VTPixelTransferSessionTransferImage(s, rgb, NULL) == -12902);
    VTPixelTransferSessionInvalidate(s);
    CHECK(VTPixelTransferSessionTransferImage(s, rgb, yuv) == -12903);
    CHECK(VTCompressionSessionCompleteFrames(NULL) == -12903);
    CFRelease(s);
    Buffer all[] = {rgb, yuv, deep, back, wide, small, odd};
    for (int i = 0; i < 7; i++) CVPixelBufferRelease(all[i]);
}

int main(void) {
    test_buffers();
    test_attachments();
    test_pool();
    test_transfer();
    puts("pixelbuffer ok");
    return 0;
}
