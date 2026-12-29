/* Pixel buffers on IOSurfaces, and CATapDescription. */
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <string.h>

typedef struct __CVBuffer *Buffer;
typedef struct __IOSurface *Surface;
extern int CVPixelBufferCreate(CFTypeRef, size_t, size_t, uint32_t, CFTypeRef, Buffer *), CVPixelBufferCreateWithIOSurface(CFTypeRef, Surface, CFTypeRef, Buffer *);
extern Surface CVPixelBufferGetIOSurface(Buffer), IOSurfaceCreate(CFTypeRef);
extern int CVPixelBufferLockBaseAddress(Buffer, uint64_t), CVPixelBufferUnlockBaseAddress(Buffer, uint64_t);
extern void *CVPixelBufferGetBaseAddress(Buffer), *CVPixelBufferGetBaseAddressOfPlane(Buffer, size_t), *IOSurfaceGetBaseAddress(Surface), *IOSurfaceGetBaseAddressOfPlane(Surface, size_t);
extern size_t CVPixelBufferGetWidth(Buffer), CVPixelBufferGetBytesPerRowOfPlane(Buffer, size_t), IOSurfaceGetPlaneCount(Surface), IOSurfaceGetBytesPerRowOfPlane(Surface, size_t);
extern uint32_t CVPixelBufferGetPixelFormatType(Buffer), IOSurfaceGetSeed(Surface), IOSurfaceGetPixelFormat(Surface);
extern const CFStringRef kCVPixelBufferIOSurfacePropertiesKey;

@interface CATapDescription : NSObject
- (instancetype)initStereoGlobalTapButExcludeProcesses:(NSArray<NSNumber *> *)processes;
@property (getter=isMono) BOOL mono;
@property (getter=isExclusive) BOOL exclusive;
@property (getter=isPrivate, setter=setPrivate:) BOOL privateTap;
@property (copy) NSArray<NSNumber *> *processes;
@property (copy) NSUUID *UUID;
@end

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); return 1; } } while (0)

int main(void) {
    @autoreleasepool {
        Buffer plain, own, around;
        CHECK(!CVPixelBufferCreate(NULL, 64, 32, 'BGRA', NULL, &plain) && !CVPixelBufferGetIOSurface(plain));
        NSDictionary *wanted = @{(__bridge id)kCVPixelBufferIOSurfacePropertiesKey : @{}};
        CHECK(!CVPixelBufferCreate(NULL, 64, 32, '420v', (__bridge CFTypeRef)wanted, &own));
        Surface s = CVPixelBufferGetIOSurface(own);
        CHECK(s && IOSurfaceGetPlaneCount(s) == 2 && IOSurfaceGetPixelFormat(s) == '420v');
        for (size_t i = 0; i < 2; i++)
            CHECK(IOSurfaceGetBaseAddressOfPlane(s, i) == CVPixelBufferGetBaseAddressOfPlane(own, i) &&
                  IOSurfaceGetBytesPerRowOfPlane(s, i) == CVPixelBufferGetBytesPerRowOfPlane(own, i));
        uint32_t seed = IOSurfaceGetSeed(s);
        CVPixelBufferLockBaseAddress(own, 1);
        CVPixelBufferUnlockBaseAddress(own, 1);
        CHECK(IOSurfaceGetSeed(s) == seed); /* only read */
        CVPixelBufferLockBaseAddress(own, 0);
        memset(CVPixelBufferGetBaseAddressOfPlane(own, 1), 77, 8);
        CVPixelBufferUnlockBaseAddress(own, 0);
        CHECK(IOSurfaceGetSeed(s) != seed);

        CHECK(!CVPixelBufferCreateWithIOSurface(NULL, s, NULL, &around) && CVPixelBufferGetIOSurface(around) == s);
        CFRelease(own); /* the surface lives on */
        CHECK(((uint8_t *)CVPixelBufferGetBaseAddressOfPlane(around, 1))[7] == 77 && CVPixelBufferGetWidth(around) == 64);
        CFRelease(around);
        Surface odd = IOSurfaceCreate((__bridge CFTypeRef)@{@"IOSurfaceWidth" : @4, @"IOSurfaceHeight" : @4, @"IOSurfaceBytesPerElement" : @4, @"IOSurfacePixelFormat" : @1});
        CHECK(CVPixelBufferCreateWithIOSurface(NULL, odd, NULL, &around) == -6680 && !around);
        CHECK(CVPixelBufferCreateWithIOSurface(NULL, NULL, NULL, &around) == -6661);
        CFRelease(odd);
        CFRelease(plain);

        CATapDescription *tap = [[CATapDescription alloc] initStereoGlobalTapButExcludeProcesses:@[ @7 ]];
        tap.privateTap = YES;
        CHECK(tap.exclusive && !tap.mono && tap.isPrivate && [tap.processes isEqual:@[ @7 ]] && tap.UUID);
        puts("surface buffers ok");
    }
    return 0;
}
