/* VideoToolbox encoder/decoder capability queries and CFString constants. */
#include "darwin.h"

typedef const void *Ref;

extern Ref const kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder;
extern Ref const kVTVideoEncoderSpecification_EnableHardwareAcceleratedVideoEncoder;
extern Ref const kVTProfileLevel_HEVC_Main10_AutoLevel;
extern Ref const kVTProfileLevel_H264_High_AutoLevel;
extern const char kCFTypeDictionaryKeyCallBacks[], kCFTypeDictionaryValueCallBacks[];
extern Ref const kCFBooleanTrue;

extern Ref CFDictionaryCreate(Ref, const void **, const void **, long, const void *, const void *);
extern const void *CFDictionaryGetValue(Ref, const void *);
extern long CFArrayGetCount(Ref);
extern void CFRelease(Ref);
extern unsigned long CFStringGetTypeID(void), CFGetTypeID(Ref);
extern unsigned char CFStringGetCString(Ref, char *, long, uint32_t);
extern int32_t VTCopySupportedPropertyDictionaryForEncoder(int32_t, int32_t, uint32_t, Ref, Ref *, Ref *);
extern int32_t VTCopyVideoEncoderList(Ref, Ref *);
extern unsigned char VTIsHardwareDecodeSupported(uint32_t);
extern int32_t VTCompressionSessionCreate(Ref, int32_t, int32_t, uint32_t, Ref, Ref, Ref, void *, void *, void **);
extern int32_t VTDecompressionSessionCreate(Ref, Ref, Ref, Ref, Ref, void **);
extern void VTCompressionSessionInvalidate(void *);
extern void VTDecompressionSessionInvalidate(void *);
extern int32_t VTSessionSetProperty(void *, Ref, Ref);
extern int32_t VTSessionCopyProperty(void *, Ref, Ref, void *);

int main(void) {
    enum { UTF8 = 0x08000100 };
    char buf[64];

    Ref key = kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder;
    CHECK(key && CFGetTypeID(key) == CFStringGetTypeID());
    CHECK(CFStringGetCString(key, buf, sizeof buf, UTF8) &&
          !strcmp(buf, "RequireHardwareAcceleratedVideoEncoder"));

    CHECK(kVTProfileLevel_HEVC_Main10_AutoLevel &&
          CFGetTypeID(kVTProfileLevel_HEVC_Main10_AutoLevel) == CFStringGetTypeID());
    CHECK(CFStringGetCString(kVTProfileLevel_HEVC_Main10_AutoLevel, buf, sizeof buf, UTF8) &&
          !strcmp(buf, "HEVC_Main10_AutoLevel"));

    CHECK(kVTVideoEncoderSpecification_EnableHardwareAcceleratedVideoEncoder != 0);
    CHECK(kVTProfileLevel_H264_High_AutoLevel != 0);

    Ref val = kCFBooleanTrue;
    Ref spec = CFDictionaryCreate(0, &key, &val, 1, kCFTypeDictionaryKeyCallBacks,
                                  kCFTypeDictionaryValueCallBacks);
    CHECK(spec && CFDictionaryGetValue(spec, key) == kCFBooleanTrue);

    Ref id = key, props = spec;
    CHECK(VTCopySupportedPropertyDictionaryForEncoder(1920, 1080, 0x61766331, spec, &id, &props) == -12908);
    CHECK(!id && !props);
    CHECK(VTCopySupportedPropertyDictionaryForEncoder(1920, 1080, 0x68766331, spec, 0, 0) == -12908);

    Ref list = 0;
    CHECK(VTCopyVideoEncoderList(0, &list) == 0 && list && CFArrayGetCount(list) == 0);
    CHECK(VTCopyVideoEncoderList(0, 0) == -12902);
    CFRelease(list);

    CHECK(VTIsHardwareDecodeSupported(0x61766331) == 0);
    CHECK(VTIsHardwareDecodeSupported(0x68766331) == 0);

    void *sess = (void *)1;
    CHECK(VTCompressionSessionCreate(0, 1920, 1080, 0x61766331, spec, 0, 0, 0, 0, &sess) == -12908);
    CHECK(sess == 0);
    sess = (void *)1;
    CHECK(VTDecompressionSessionCreate(0, 0, 0, 0, 0, &sess) == -12906);
    CHECK(sess == 0);

    VTCompressionSessionInvalidate(0);
    VTDecompressionSessionInvalidate(0);
    CHECK(VTSessionSetProperty(0, key, val) == -12903);
    void *prop_out = (void *)1;
    CHECK(VTSessionCopyProperty(0, key, 0, &prop_out) == -12903 && prop_out == 0);

    CFRelease(spec);
    puts("videotoolbox ok");
    return 0;
}
