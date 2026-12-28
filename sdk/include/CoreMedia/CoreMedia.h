/* The parts of CoreMedia (src/frameworks/coremedia) that AVFoundation uses. */
#ifndef BITTEN_COREMEDIA_H
#define BITTEN_COREMEDIA_H
#include <CoreVideo/CoreVideo.h>

#pragma pack(push, 4)
typedef struct {
    int64_t value;
    int32_t timescale;
    uint32_t flags;
    int64_t epoch;
} CMTime;
typedef struct { CMTime start, duration; } CMTimeRange;
typedef struct { CMTime duration, presentationTimeStamp, decodeTimeStamp; } CMSampleTimingInfo;
#pragma pack(pop)
#define CMTIME_IS_NUMERIC(t) (((t).flags & 0x1d) == 1)
extern const CMTime kCMTimeZero, kCMTimeInvalid, kCMTimeIndefinite, kCMTimePositiveInfinity;
extern const CMTimeRange kCMTimeRangeZero, kCMTimeRangeInvalid;
CMTime CMTimeMake(int64_t value, int32_t timescale);
CMTime CMTimeMakeWithSeconds(double seconds, int32_t timescale);
double CMTimeGetSeconds(CMTime time);
int32_t CMTimeCompare(CMTime a, CMTime b);

typedef const void *CMClockRef;
CMClockRef CMClockGetHostTimeClock(void);
CMTime CMClockGetTime(CMClockRef clock);

typedef const struct opaqueCMFormatDescription *CMFormatDescriptionRef;
typedef struct opaqueCMSampleBuffer *CMSampleBufferRef;
OSStatus CMVideoFormatDescriptionCreateForImageBuffer(CFAllocatorRef allocator, CVImageBufferRef image,
                                                      CMFormatDescriptionRef *out);
OSStatus CMSampleBufferCreateReadyWithImageBuffer(CFAllocatorRef allocator, CVImageBufferRef image,
                                                  CMFormatDescriptionRef format, const CMSampleTimingInfo *timing,
                                                  CMSampleBufferRef *out);
OSStatus CMSampleBufferCreateReady(CFAllocatorRef allocator, const void *data, CMFormatDescriptionRef format,
                                   CFIndex samples, CFIndex timings, const CMSampleTimingInfo *timing, CFIndex sizes,
                                   const size_t *size, CMSampleBufferRef *out);
Boolean CMSampleBufferIsValid(CMSampleBufferRef buffer);
CVImageBufferRef CMSampleBufferGetImageBuffer(CMSampleBufferRef buffer);
CMTime CMSampleBufferGetOutputPresentationTimeStamp(CMSampleBufferRef buffer);
CFArrayRef CMSampleBufferGetSampleAttachmentsArray(CMSampleBufferRef buffer, Boolean create);
extern const CFStringRef kCMSampleAttachmentKey_DisplayImmediately, kCMSampleAttachmentKey_DoNotDisplay;

/* VideoToolbox */
OSStatus VTCreateCGImageFromCVPixelBuffer(CVPixelBufferRef buffer, CFDictionaryRef options, CGImageRef *out);
#endif
