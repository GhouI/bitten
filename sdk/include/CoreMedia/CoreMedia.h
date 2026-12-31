/* The parts of CoreMedia (src/frameworks/coremedia) that AVFoundation uses. */
#ifndef BITTEN_COREMEDIA_H
#define BITTEN_COREMEDIA_H
#include <CoreAudio/CoreAudioTypes.h>
#include <CoreVideo/CoreVideo.h>

typedef uint32_t FourCharCode;
typedef int64_t CMTimeValue;
typedef int32_t CMTimeScale;
typedef int64_t CMTimeEpoch;
typedef CF_OPTIONS(uint32_t, CMTimeFlags) {
    kCMTimeFlags_Valid = 1, kCMTimeFlags_HasBeenRounded = 2, kCMTimeFlags_PositiveInfinity = 4, kCMTimeFlags_NegativeInfinity = 8,
    kCMTimeFlags_Indefinite = 16, kCMTimeFlags_ImpliedValueFlagsMask = 28,
};
typedef enum CMTimeRoundingMethod
#if __has_feature(objc_fixed_enum) || defined(__cplusplus)
    : uint32_t
#endif
{
    kCMTimeRoundingMethod_RoundHalfAwayFromZero = 1, kCMTimeRoundingMethod_RoundTowardZero, kCMTimeRoundingMethod_RoundAwayFromZero,
    kCMTimeRoundingMethod_QuickTime, kCMTimeRoundingMethod_RoundTowardPositiveInfinity, kCMTimeRoundingMethod_RoundTowardNegativeInfinity,
    kCMTimeRoundingMethod_Default = 1,
} CMTimeRoundingMethod;
#pragma pack(push, 4)
typedef struct {
    int64_t value;
    int32_t timescale;
    CMTimeFlags flags;
    int64_t epoch;
} CMTime;
typedef struct { CMTime start, duration; } CMTimeRange;
typedef struct { CMTime duration, presentationTimeStamp, decodeTimeStamp; } CMSampleTimingInfo;
#pragma pack(pop)
#define CMTIME_IS_VALID(t) ((t).flags & 1)
#define CMTIME_IS_NUMERIC(t) (((t).flags & 0x1d) == 1)
extern const CMTime kCMTimeZero, kCMTimeInvalid, kCMTimeIndefinite, kCMTimePositiveInfinity;
extern const CMTimeRange kCMTimeRangeZero, kCMTimeRangeInvalid;
CMTime CMTimeMake(int64_t value, int32_t timescale);
CMTime CMTimeMakeWithSeconds(double seconds, int32_t timescale);
double CMTimeGetSeconds(CMTime time);
int32_t CMTimeCompare(CMTime a, CMTime b);
CMTime CMTimeConvertScale(CMTime time, int32_t timescale, CMTimeRoundingMethod method);
CMTimeRange CMTimeRangeMake(CMTime start, CMTime duration);
CMTimeRange CMTimeRangeFromTimeToTime(CMTime start, CMTime end);
CMTime CMTimeRangeGetEnd(CMTimeRange range);
CMTimeRange CMTimeRangeGetUnion(CMTimeRange a, CMTimeRange b);
CMTimeRange CMTimeRangeGetIntersection(CMTimeRange a, CMTimeRange b);
Boolean CMTimeRangeEqual(CMTimeRange a, CMTimeRange b);
Boolean CMTimeRangeContainsTime(CMTimeRange range, CMTime time);
Boolean CMTimeRangeContainsTimeRange(CMTimeRange range, CMTimeRange other);
CMTime CMTimeAdd(CMTime a, CMTime b);
CMTime CMTimeSubtract(CMTime a, CMTime b);
CFDictionaryRef CMTimeCopyAsDictionary(CMTime time, CFAllocatorRef allocator);
CMTime CMTimeMakeFromDictionary(CFDictionaryRef time);

typedef const void *CMClockRef;
CMClockRef CMClockGetHostTimeClock(void);
CMTime CMClockGetTime(CMClockRef clock);

typedef struct CF_BRIDGED(id) OpaqueCMTimebase *CMTimebaseRef;
OSStatus CMTimebaseCreateWithSourceClock(CFAllocatorRef allocator, CMClockRef source, CMTimebaseRef *out);
OSStatus CMTimebaseCreateWithSourceTimebase(CFAllocatorRef allocator, CMTimebaseRef source, CMTimebaseRef *out);
CMTime CMTimebaseGetTime(CMTimebaseRef timebase);
double CMTimebaseGetRate(CMTimebaseRef timebase);
double CMTimebaseGetEffectiveRate(CMTimebaseRef timebase);
OSStatus CMTimebaseSetTime(CMTimebaseRef timebase, CMTime time);
OSStatus CMTimebaseSetRate(CMTimebaseRef timebase, double rate);
OSStatus CMTimebaseSetRateAndAnchorTime(CMTimebaseRef timebase, double rate, CMTime time, CMTime source);
CMClockRef CMTimebaseCopySourceClock(CMTimebaseRef timebase);

typedef const struct CF_BRIDGED(id) opaqueCMFormatDescription *CMFormatDescriptionRef;
typedef struct CF_BRIDGED(id) opaqueCMSampleBuffer *CMSampleBufferRef;
FourCharCode CMFormatDescriptionGetMediaType(CMFormatDescriptionRef format);
FourCharCode CMFormatDescriptionGetMediaSubType(CMFormatDescriptionRef format);
OSStatus CMVideoFormatDescriptionCreateForImageBuffer(CFAllocatorRef allocator, CVImageBufferRef image,
                                                      CMFormatDescriptionRef *out);
OSStatus CMSampleBufferCreateReadyWithImageBuffer(CFAllocatorRef allocator, CVImageBufferRef image,
                                                  CMFormatDescriptionRef format, const CMSampleTimingInfo *timing,
                                                  CMSampleBufferRef *out);
OSStatus CMSampleBufferCreateReady(CFAllocatorRef allocator, const void *data, CMFormatDescriptionRef format,
                                   CFIndex samples, CFIndex timings, const CMSampleTimingInfo *timing, CFIndex sizes,
                                   const size_t *size, CMSampleBufferRef *out);
Boolean CMSampleBufferIsValid(CMSampleBufferRef buffer);
CVImageBufferRef CMSampleBufferGetImageBuffer(CMSampleBufferRef buffer) CF_RETURNS_NOT_RETAINED;
CMTime CMSampleBufferGetOutputPresentationTimeStamp(CMSampleBufferRef buffer);
CFArrayRef CMSampleBufferGetSampleAttachmentsArray(CMSampleBufferRef buffer, Boolean create);
extern const CFStringRef kCMSampleAttachmentKey_DisplayImmediately, kCMSampleAttachmentKey_DoNotDisplay;
void CMSetAttachment(CFTypeRef target, CFStringRef key, CFTypeRef value, uint32_t mode);
CFTypeRef CMGetAttachment(CFTypeRef target, CFStringRef key, uint32_t *mode);
extern const CFStringRef kCMSampleBufferAttachmentKey_TrimDurationAtStart, kCMSampleBufferAttachmentKey_TrimDurationAtEnd;

/* the bytes of a sample buffer */
typedef struct CF_BRIDGED(id) OpaqueCMBlockBuffer *CMBlockBufferRef;
enum { kCMBlockBufferAssureMemoryNowFlag = 1 };
OSStatus CMBlockBufferCreateWithMemoryBlock(CFAllocatorRef structure, void *memory, size_t length, CFAllocatorRef allocator,
                                            const void *source, size_t offset, size_t size, uint32_t flags, CMBlockBufferRef *out);
size_t CMBlockBufferGetDataLength(CMBlockBufferRef block);
OSStatus CMBlockBufferGetDataPointer(CMBlockBufferRef block, size_t offset, size_t *run, size_t *total, char **out);
OSStatus CMBlockBufferCopyDataBytes(CMBlockBufferRef block, size_t offset, size_t length, void *out);
OSStatus CMBlockBufferReplaceDataBytes(const void *bytes, CMBlockBufferRef block, size_t offset, size_t length);
CMBlockBufferRef CMSampleBufferGetDataBuffer(CMSampleBufferRef buffer) CF_RETURNS_NOT_RETAINED;
CMFormatDescriptionRef CMSampleBufferGetFormatDescription(CMSampleBufferRef buffer) CF_RETURNS_NOT_RETAINED;
CFIndex CMSampleBufferGetNumSamples(CMSampleBufferRef buffer);
CMTime CMSampleBufferGetPresentationTimeStamp(CMSampleBufferRef buffer);
CMTime CMSampleBufferGetDecodeTimeStamp(CMSampleBufferRef buffer);
CMTime CMSampleBufferGetDuration(CMSampleBufferRef buffer);
size_t CMSampleBufferGetTotalSampleSize(CMSampleBufferRef buffer);
OSStatus CMSampleBufferGetSampleTimingInfo(CMSampleBufferRef buffer, CFIndex sample, CMSampleTimingInfo *out);
OSStatus CMSampleBufferGetSampleTimingInfoArray(CMSampleBufferRef buffer, CFIndex capacity, CMSampleTimingInfo *out, CFIndex *needed);
Boolean CMSampleBufferDataIsReady(CMSampleBufferRef buffer);
OSStatus CMSampleBufferSetDataReady(CMSampleBufferRef buffer);

/* sound */
OSStatus CMAudioFormatDescriptionCreate(CFAllocatorRef allocator, const AudioStreamBasicDescription *sound, size_t layoutSize,
                                        const void *layout, size_t cookieSize, const void *cookie, CFDictionaryRef extensions,
                                        CMFormatDescriptionRef *out);
const AudioStreamBasicDescription *CMAudioFormatDescriptionGetStreamBasicDescription(CMFormatDescriptionRef format);
const void *CMAudioFormatDescriptionGetMagicCookie(CMFormatDescriptionRef format, size_t *size);
OSStatus CMSampleBufferGetAudioStreamPacketDescriptions(CMSampleBufferRef buffer, size_t size, AudioStreamPacketDescription *out, size_t *needed);
OSStatus CMAudioSampleBufferCreateWithPacketDescriptions(CFAllocatorRef allocator, CMBlockBufferRef data, Boolean ready,
                                                         OSStatus (*makeReady)(CMSampleBufferRef, void *), void *context,
                                                         CMFormatDescriptionRef format, CFIndex samples, CMTime start,
                                                         const void *packets, CMSampleBufferRef *out);
OSStatus CMAudioSampleBufferCreateReadyWithPacketDescriptions(CFAllocatorRef allocator, CMBlockBufferRef data,
                                                              CMFormatDescriptionRef format, CFIndex samples, CMTime start,
                                                              const void *packets, CMSampleBufferRef *out);
OSStatus CMSampleBufferSetDataBufferFromAudioBufferList(CMSampleBufferRef buffer, CFAllocatorRef structure, CFAllocatorRef memory,
                                                        uint32_t flags, const AudioBufferList *list);
OSStatus CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(CMSampleBufferRef buffer, size_t *needed, AudioBufferList *list,
                                                                 size_t size, CFAllocatorRef structure, CFAllocatorRef memory,
                                                                 uint32_t flags, CMBlockBufferRef *out);

/* VideoToolbox */
OSStatus VTCreateCGImageFromCVPixelBuffer(CVPixelBufferRef buffer, CFDictionaryRef options, CGImageRef *out);
#endif
