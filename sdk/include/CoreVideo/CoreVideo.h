/* CoreVideo's pixel buffers (src/frameworks/corevideo). */
#ifndef BITTEN_COREVIDEO_H
#define BITTEN_COREVIDEO_H
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>

typedef uint32_t OSType;
typedef int32_t CVReturn;
typedef uint32_t CVAttachmentMode;
typedef struct CF_BRIDGED(id) __CVBuffer *CVBufferRef;
typedef CVBufferRef CVImageBufferRef;
typedef CVBufferRef CVPixelBufferRef;
enum { kCVReturnSuccess = 0, kCVAttachmentMode_ShouldNotPropagate = 0, kCVAttachmentMode_ShouldPropagate = 1 };
enum { kCVPixelFormatType_32BGRA = 0x42475241, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange = 0x34323076 };

CVReturn CVPixelBufferCreate(CFAllocatorRef allocator, size_t width, size_t height, OSType format,
                             CFDictionaryRef attributes, CVPixelBufferRef *out);
CVReturn CVPixelBufferLockBaseAddress(CVPixelBufferRef buffer, uint64_t flags);
CVReturn CVPixelBufferUnlockBaseAddress(CVPixelBufferRef buffer, uint64_t flags);
void *CVPixelBufferGetBaseAddress(CVPixelBufferRef buffer);
size_t CVPixelBufferGetBytesPerRow(CVPixelBufferRef buffer);
size_t CVPixelBufferGetWidth(CVPixelBufferRef buffer);
size_t CVPixelBufferGetHeight(CVPixelBufferRef buffer);
CGSize CVImageBufferGetDisplaySize(CVImageBufferRef buffer);
#endif
