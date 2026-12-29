/* Copying what is on the screen. The screen belongs to the host, which does
 * not show it to programs, so permission is refused and no stream starts. */
#include <stdbool.h>

#include "../corefoundation/cf.h"

#define NAMES(X)                                                                                         \
    X(kCGDisplayStreamSourceRect) X(kCGDisplayStreamDestinationRect) X(kCGDisplayStreamPreserveAspectRatio) \
    X(kCGDisplayStreamColorSpace) X(kCGDisplayStreamMinimumFrameTime) X(kCGDisplayStreamShowCursor)      \
    X(kCGDisplayStreamQueueDepth) X(kCGDisplayStreamYCbCrMatrix)                                         \
    X(kCGDisplayStreamYCbCrMatrix_ITU_R_709_2) X(kCGDisplayStreamYCbCrMatrix_ITU_R_601_4)                \
    X(kCGDisplayStreamYCbCrMatrix_SMPTE_240M_1995)
#define DECLARE(name) static const struct cf_string *d_##name; DX_EXPORT("_" #name, &d_##name);
NAMES(DECLARE)
__attribute__((constructor)) static void names_init(void) {
#define MAKE(name) d_##name = d___CFStringMakeConstantString(#name);
    NAMES(MAKE)
}

static bool d_CGPreflightScreenCaptureAccess(void) { return false; }
DX_FN(CGPreflightScreenCaptureAccess);
static bool d_CGRequestScreenCaptureAccess(void) { return false; }
DX_FN(CGRequestScreenCaptureAccess);
static void *d_CGDisplayStreamCreateWithDispatchQueue(uint32_t display, size_t width, size_t height, int32_t format,
                                                      const void *properties, void *queue, const void *handler) {
    return NULL;
}
DX_FN(CGDisplayStreamCreateWithDispatchQueue);
static void *d_CGDisplayStreamCreate(uint32_t display, size_t width, size_t height, int32_t format, const void *properties,
                                     const void *handler) {
    return NULL;
}
DX_FN(CGDisplayStreamCreate);
static void *d_CGDisplayStreamGetRunLoopSource(void *stream) { return NULL; }
DX_FN(CGDisplayStreamGetRunLoopSource);
/* What changed in a frame; without a stream there is no frame to ask about. */
static const void *d_CGDisplayStreamUpdateGetRects(const void *update, int32_t which, size_t *count) {
    if (count) *count = 0;
    return NULL;
}
DX_FN(CGDisplayStreamUpdateGetRects);
static int32_t d_CGDisplayStreamStart(void *stream) { return 1001; /* kCGErrorIllegalArgument */ }
DX_FN(CGDisplayStreamStart);
static int32_t d_CGDisplayStreamStop(void *stream) { return 1001; }
DX_FN(CGDisplayStreamStop);
