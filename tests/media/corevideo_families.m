/* CoreVideo: display links that call a block, the host's clock, attribute
 * sets put together, and a buffer's colour space. */
#import <Foundation/Foundation.h>
#import <CoreVideo/CoreVideo.h>
#include <mach/mach_time.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

typedef struct __CVDisplayLink *Link;
typedef struct { uint32_t version; int32_t scale; int64_t video; uint64_t host; double rate; int64_t period; char smpte[24]; uint64_t flags, reserved; } Stamp;
typedef int32_t (^Handler)(Link, const Stamp *, const Stamp *, uint64_t, uint64_t *);
typedef int32_t Callback(Link, const Stamp *, const Stamp *, uint64_t, uint64_t *, void *);
extern int32_t CVDisplayLinkCreateWithActiveCGDisplays(Link *), CVDisplayLinkSetOutputHandler(Link, Handler),
    CVDisplayLinkSetOutputCallback(Link, Callback *, void *), CVDisplayLinkStart(Link), CVDisplayLinkStop(Link);
extern void CVDisplayLinkRelease(Link);
extern CFTypeID CVDisplayLinkGetTypeID(void), CGEventGetTypeID(void);
extern uint64_t CVGetCurrentHostTime(void);
extern double CVGetHostClockFrequency(void);
extern uint32_t CVGetHostClockMinimumTimeDelta(void);
typedef struct { int64_t value; int32_t scale, flags; } Time;
extern const Time kCVZeroTime, kCVIndefiniteTime;
extern CVReturn CVPixelBufferCreateResolvedAttributesDictionary(CFAllocatorRef, CFArrayRef, CFDictionaryRef *);
extern Boolean CVPixelBufferIsCompatibleWithAttributes(CVPixelBufferRef, CFDictionaryRef);
extern CGColorSpaceRef CVImageBufferGetColorSpace(CVImageBufferRef);
extern void CVBufferSetAttachment(CVBufferRef, CFStringRef, CFTypeRef, CVAttachmentMode);
extern const CFStringRef kCVPixelBufferPixelFormatTypeKey, kCVPixelBufferWidthKey, kCVPixelBufferBytesPerRowAlignmentKey,
    kCVPixelBufferExtendedPixelsRightKey, kCVPixelBufferMetalCompatibilityKey, kCVPixelBufferIOSurfacePropertiesKey, kCVImageBufferCGColorSpaceKey;

@interface Watcher : NSObject
@end
static atomic_int freed;
@implementation Watcher
- (void)dealloc { atomic_fetch_add(&freed, 1); }
@end

static int32_t count(Link link, const Stamp *now, const Stamp *shown, uint64_t flags, uint64_t *out, void *context) {
    atomic_fetch_add((atomic_int *)context, 1);
    return 0;
}
static void until(atomic_int *value, int least) {
    for (int i = 0; i < 500 && atomic_load(value) < least; i++) usleep(10000);
    CHECK(atomic_load(value) >= least);
}

static void links(void) {
    static atomic_int calls, others;
    Link link = NULL;
    CHECK(CVDisplayLinkCreateWithActiveCGDisplays(&link) == 0);
    CHECK(CFGetTypeID(link) == CVDisplayLinkGetTypeID() && CVDisplayLinkGetTypeID() != CGEventGetTypeID());
    CHECK(CVDisplayLinkSetOutputHandler(NULL, ^(Link l, const Stamp *a, const Stamp *b, uint64_t f, uint64_t *o) { return 0; }) == -6661);
    CHECK(CVDisplayLinkStart(link) == -6673);
    __block Link given = NULL;
    __block BOOL later = YES;
    @autoreleasepool {
        Watcher *watcher = [Watcher new];
        CHECK(CVDisplayLinkSetOutputHandler(link, ^(Link l, const Stamp *now, const Stamp *shown, uint64_t f, uint64_t *o) {
            (void)watcher;
            given = l;
            if (shown->host <= now->host) later = NO;
            atomic_fetch_add(&calls, 1);
            return 0;
        }) == 0);
    }
    CHECK(CVDisplayLinkStart(link) == 0);
    until(&calls, 4);
    CHECK(given == link && later && !freed);

    /* a callback takes the block's place, and a block a callback's */
    CHECK(CVDisplayLinkSetOutputCallback(link, count, &others) == 0);
    until(&others, 3);
    until(&freed, 1);
    int before = calls;
    CHECK(CVDisplayLinkSetOutputHandler(link, ^(Link l, const Stamp *now, const Stamp *shown, uint64_t f, uint64_t *o) {
        atomic_fetch_add(&calls, 1);
        return 0;
    }) == 0);
    until(&calls, before + 2);
    CHECK(CVDisplayLinkStop(link) == 0);
    CVDisplayLinkRelease(link);

    /* a block that gives itself up while it runs */
    static atomic_int once;
    CHECK(CVDisplayLinkCreateWithActiveCGDisplays(&link) == 0);
    CHECK(CVDisplayLinkSetOutputHandler(link, ^(Link l, const Stamp *now, const Stamp *shown, uint64_t f, uint64_t *o) {
        CVDisplayLinkRelease(l);
        atomic_fetch_add(&once, 1);
        return 0;
    }) == 0);
    CHECK(CVDisplayLinkStart(link) == 0);
    until(&once, 1);
}

static NSDictionary *resolved(NSArray *sets, CVReturn expected) {
    CFDictionaryRef out = NULL;
    CHECK(CVPixelBufferCreateResolvedAttributesDictionary(NULL, (__bridge CFArrayRef)sets, &out) == expected);
    CHECK((out != NULL) == !expected);
    return (__bridge_transfer NSDictionary *)out;
}

int main(void) {
    @autoreleasepool {
        links();

        uint64_t a = mach_absolute_time(), b = CVGetCurrentHostTime(), c = mach_absolute_time();
        mach_timebase_info_data_t base;
        mach_timebase_info(&base);
        CHECK(a <= b && b <= c && CVGetHostClockMinimumTimeDelta() >= 1);
        CHECK(CVGetHostClockFrequency() == 1e9 * base.denom / base.numer);
        CHECK(kCVZeroTime.value == 0 && !(kCVZeroTime.flags & 1) && kCVIndefiniteTime.flags & 1);

        NSString *format = (__bridge NSString *)kCVPixelBufferPixelFormatTypeKey, *width = (__bridge NSString *)kCVPixelBufferWidthKey,
                 *row = (__bridge NSString *)kCVPixelBufferBytesPerRowAlignmentKey, *right = (__bridge NSString *)kCVPixelBufferExtendedPixelsRightKey,
                 *metal = (__bridge NSString *)kCVPixelBufferMetalCompatibilityKey, *surface = (__bridge NSString *)kCVPixelBufferIOSurfacePropertiesKey;
        NSNumber *bgra = @(kCVPixelFormatType_32BGRA), *nv12 = @(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange);
        NSDictionary *both = resolved(@[@{format: @[bgra, nv12], row: @64, right: @2, metal: @NO},
                                        @{format: nv12, row: @48, right: @6, metal: @YES, width: @640}], 0);
        CHECK([both isEqual:@{format: nv12, row: @192, right: @6, metal: @YES, width: @640}]);
        CHECK(resolved(@[], 0).count == 0);
        resolved(@[@{width: @640}, @{width: @320}], -6682);
        resolved(@[@{format: bgra}, @{format: nv12}], -6682);

        CVPixelBufferRef buffer = NULL;
        CHECK(CVPixelBufferCreate(NULL, 64, 32, kCVPixelFormatType_32BGRA, NULL, &buffer) == 0);
#define FITS(...) CVPixelBufferIsCompatibleWithAttributes(buffer, (__bridge CFDictionaryRef)(__VA_ARGS__))
        CHECK(FITS(@{format: @[nv12, bgra], width: @64}) && FITS(@{}) && CVPixelBufferIsCompatibleWithAttributes(buffer, NULL));
        CHECK(!FITS(@{format: nv12}) && !FITS(@{width: @65}) && !FITS(@{right: @1}) && !FITS(@{surface: @{}}));

        CHECK(!CVImageBufferGetColorSpace(buffer));
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CVBufferSetAttachment(buffer, kCVImageBufferCGColorSpaceKey, space, kCVAttachmentMode_ShouldPropagate);
        CHECK(CVImageBufferGetColorSpace(buffer) == space);
        CGColorSpaceRelease(space);
        CFRelease(buffer);
    }
    puts("corevideo_families ok");
    return 0;
}
