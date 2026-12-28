/* CoreMedia times, block buffers, sample buffers, format descriptions and queues. */
#include "darwin.h"

typedef const void *Ref;
#pragma pack(push, 4)
typedef struct { int64_t value; int32_t timescale; uint32_t flags; int64_t epoch; } Time;
typedef struct { Time start, duration; } Range;
typedef struct { Time duration, presentation, decode; } Timing;
struct source { uint32_t version; void *(*allocate)(void *, size_t); void (*release)(void *, void *, size_t); void *context; };
#pragma pack(pop)

Time CMTimeMake(int64_t, int32_t), CMTimeMakeWithSeconds(double, int32_t), CMTimeAdd(Time, Time), CMTimeSubtract(Time, Time);
Time CMTimeMultiply(Time, int32_t), CMTimeMultiplyByRatio(Time, int32_t, int32_t), CMTimeConvertScale(Time, int32_t, uint32_t), CMTimeMakeWithEpoch(int64_t, int32_t, int64_t);
Time CMTimeRangeGetEnd(Range), CMTimeMakeFromDictionary(Ref), CMTimeMultiplyByFloat64(Time, double);
double CMTimeGetSeconds(Time);
int32_t CMTimeCompare(Time, Time);
Range CMTimeRangeMake(Time, Time), CMTimeRangeGetIntersection(Range, Range);
unsigned char CMTimeRangeContainsTime(Range, Time);
Ref CMTimeCopyAsDictionary(Time, Ref), CMTimeCopyDescription(Ref, Time);
extern const Time kCMTimeZero, kCMTimeInvalid, kCMTimeIndefinite, kCMTimePositiveInfinity, kCMTimeNegativeInfinity;

int32_t CMBlockBufferCreateWithMemoryBlock(Ref, void *, size_t, Ref, const struct source *, size_t, size_t, uint32_t, void **);
int32_t CMBlockBufferCreateEmpty(Ref, uint32_t, uint32_t, void **), CMBlockBufferAppendBufferReference(void *, void *, size_t, size_t, uint32_t);
int32_t CMBlockBufferAppendMemoryBlock(void *, void *, size_t, Ref, const struct source *, size_t, size_t, uint32_t);
int32_t CMBlockBufferCopyDataBytes(void *, size_t, size_t, void *), CMBlockBufferReplaceDataBytes(const void *, void *, size_t, size_t);
int32_t CMBlockBufferGetDataPointer(void *, size_t, size_t *, size_t *, char **), CMBlockBufferCreateContiguous(Ref, void *, Ref, Ref, size_t, size_t, uint32_t, void **);
size_t CMBlockBufferGetDataLength(void *);
unsigned char CMBlockBufferIsRangeContiguous(void *, size_t, size_t);

int32_t CMVideoFormatDescriptionCreate(Ref, uint32_t, int32_t, int32_t, Ref, void **), CMVideoFormatDescriptionCreateForImageBuffer(Ref, void *, void **);
struct dimensions { int32_t width, height; };
struct dimensions CMVideoFormatDescriptionGetDimensions(void *);
uint32_t CMFormatDescriptionGetMediaType(void *), CMFormatDescriptionGetMediaSubType(void *);
Ref CMFormatDescriptionGetExtensions(void *);
int32_t CMVideoFormatDescriptionGetH264ParameterSetAtIndex(void *, size_t, const uint8_t **, size_t *, size_t *, int32_t *);
int32_t CMVideoFormatDescriptionGetHEVCParameterSetAtIndex(void *, size_t, const uint8_t **, size_t *, size_t *, int32_t *);
extern Ref const kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms, kCMFormatDescriptionColorPrimaries_P3_D65, kCVImageBufferColorPrimaries_P3_D65;

int32_t CMSampleBufferCreate(Ref, void *, unsigned char, void *, void *, void *, long, long, const Timing *, long, const size_t *, void **);
int32_t CMSampleBufferCreateForImageBuffer(Ref, void *, unsigned char, void *, void *, void *, const Timing *, void **);
int32_t CMSampleBufferGetSampleTimingInfo(void *, long, Timing *), CMSampleBufferCopySampleBufferForRange(Ref, void *, long, long, void **);
Time CMSampleBufferGetPresentationTimeStamp(void *), CMSampleBufferGetDuration(void *);
long CMSampleBufferGetNumSamples(void *);
void *CMSampleBufferGetDataBuffer(void *), *CMSampleBufferGetImageBuffer(void *), *CMSampleBufferGetFormatDescription(void *);
size_t CMSampleBufferGetTotalSampleSize(void *);
Ref CMSampleBufferGetSampleAttachmentsArray(void *, unsigned char);
int32_t CMSampleBufferMakeDataReady(void *);
void CMSetAttachment(Ref, Ref, Ref, uint32_t);
Ref CMGetAttachment(Ref, Ref, uint32_t *);
extern Ref const kCMSampleAttachmentKey_NotSync, kCMSampleAttachmentKey_DisplayImmediately;

int32_t CMSimpleQueueCreate(Ref, int32_t, void **), CMSimpleQueueEnqueue(void *, const void *), CMSimpleQueueGetCount(void *);
const void *CMSimpleQueueDequeue(void *), *CMSimpleQueueGetHead(void *);
void *CMClockGetHostTimeClock(void);
Time CMClockGetTime(void *);
int32_t CVPixelBufferCreate(Ref, size_t, size_t, uint32_t, Ref, void **);

extern const char kCFTypeDictionaryKeyCallBacks[], kCFTypeDictionaryValueCallBacks[];
extern Ref const kCFBooleanTrue, kCFAllocatorNull;
Ref CFDictionaryCreate(Ref, const void **, const void **, long, const void *, const void *), CFDictionaryGetValue(Ref, Ref);
Ref CFDataCreate(Ref, const void *, long), CFArrayGetValueAtIndex(Ref, long), __CFStringMakeConstantString(const char *);
void CFDictionarySetValue(Ref, Ref, Ref), CFRelease(Ref);
long CFArrayGetCount(Ref), CFGetRetainCount(Ref);
unsigned char CFStringGetCString(Ref, char *, long, uint32_t), CFEqual(Ref, Ref);

static int is(Time t, int64_t value, int32_t scale) { return (t.flags & ~2u) == 1 && t.value == value && t.timescale == scale; }

static void test_times(void) {
    CHECK(is(CMTimeAdd(CMTimeMake(1, 24), CMTimeMake(1, 30)), 9, 120) && is(CMTimeAdd(CMTimeMake(1, 25), CMTimeMake(2, 25)), 3, 25));
    CHECK(is(CMTimeSubtract(CMTimeMake(1, 2), CMTimeMake(3, 4)), -1, 4) && CMTimeGetSeconds(CMTimeMake(1001, 30000)) == 1001.0 / 30000);
    Time t = CMTimeMakeWithSeconds(1.0 / 3, 600);
    CHECK(is(t, 200, 600) && !(CMTimeMakeWithSeconds(0.5, 600).flags & 2) && (CMTimeMakeWithSeconds(0.3333, 600).flags & 2));
    CHECK(CMTimeMakeWithSeconds(1e12, 1000000000).timescale < 1000000000); /* the scale gives way */
    CHECK(is(CMTimeConvertScale(CMTimeMake(1, 3), 10, 1), 3, 10) && is(CMTimeConvertScale(CMTimeMake(1, 3), 10, 3), 4, 10));
    CHECK(is(CMTimeConvertScale(CMTimeMake(-1, 3), 10, 6), -4, 10) && is(CMTimeConvertScale(CMTimeMake(1, 1000), 10, 4), 1, 10));
    CHECK(is(CMTimeMultiply(CMTimeMake(1001, 30000), 3), 3003, 30000) && is(CMTimeMultiplyByRatio(CMTimeMake(10, 1), 1, 2), 5, 1));
    CHECK(CMTimeGetSeconds(CMTimeMultiplyByRatio(CMTimeMake(1, 1), 1, 3)) == 1.0 / 3 && CMTimeGetSeconds(CMTimeMultiplyByFloat64(CMTimeMake(3, 1), 0.5)) == 1.5);
    CHECK(!(CMTimeAdd(kCMTimePositiveInfinity, kCMTimeNegativeInfinity).flags & 1) && CMTimeAdd(kCMTimePositiveInfinity, kCMTimeIndefinite).flags == 5);
    CHECK(!(CMTimeAdd(kCMTimeInvalid, kCMTimeZero).flags & 1) && !(CMTimeMake(1, 0).flags & 1));
    CHECK(CMTimeSubtract(kCMTimeZero, kCMTimePositiveInfinity).flags == 9);
    Time order[] = {kCMTimeNegativeInfinity, CMTimeMake(-1, 5), kCMTimeZero, CMTimeMake(1, 5), CMTimeMakeWithEpoch(0, 1, 1), kCMTimeIndefinite, kCMTimePositiveInfinity, kCMTimeInvalid};
    for (int i = 0; i < 8; i++) for (int j = 0; j < 8; j++) CHECK(CMTimeCompare(order[i], order[j]) == (i > j) - (i < j));
    CHECK(CMTimeCompare(CMTimeMake(1, 2), CMTimeMake(2, 4)) == 0 && CMTimeGetSeconds(kCMTimeInvalid) != CMTimeGetSeconds(kCMTimeInvalid));
    Range r = CMTimeRangeGetIntersection(CMTimeRangeMake(CMTimeMake(0, 1), CMTimeMake(10, 1)), CMTimeRangeMake(CMTimeMake(4, 1), CMTimeMake(10, 1)));
    CHECK(is(r.start, 4, 1) && is(r.duration, 6, 1) && is(CMTimeRangeGetEnd(r), 10, 1));
    CHECK(CMTimeRangeContainsTime(r, CMTimeMake(4, 1)) && !CMTimeRangeContainsTime(r, CMTimeMake(10, 1)));
    Ref dict = CMTimeCopyAsDictionary(CMTimeMake(7, 8), NULL), text = CMTimeCopyDescription(NULL, CMTimeMake(7, 8));
    char buffer[64];
    CHECK(is(CMTimeMakeFromDictionary(dict), 7, 8) && CFStringGetCString(text, buffer, 64, 0x08000100) && !strcmp(buffer, "{7/8 = 0.875}"));
    CFRelease(dict); CFRelease(text);
    Time now = CMClockGetTime(CMClockGetHostTimeClock());
    CHECK(now.timescale == 1000000000 && CMTimeCompare(CMClockGetTime(CMClockGetHostTimeClock()), now) >= 0);
}

static int allocated, freed;
static void *take(void *context, size_t size) { CHECK(context == &allocated); allocated++; return malloc(size); }
static void give(void *context, void *memory, size_t size) { CHECK(size == 6); freed++; free(memory); }

static void test_blocks(void) {
    static char hello[] = "hello ";
    void *a, *b, *whole, *flat;
    CHECK(CMBlockBufferCreateWithMemoryBlock(NULL, hello, 6, kCFAllocatorNull, NULL, 0, 6, 0, &a) == 0);
    struct source source = {0, take, give, &allocated};
    CHECK(CMBlockBufferCreateWithMemoryBlock(NULL, NULL, 6, NULL, &source, 1, 5, 0, &b) == 0 && !allocated);
    char *p, bytes[16] = {0};
    size_t run, total;
    CHECK(CMBlockBufferGetDataPointer(b, 0, NULL, NULL, &p) == -12707); /* no memory yet */
    CHECK(CMBlockBufferReplaceDataBytes("world", b, 0, 5) == 0 && allocated == 1);
    CHECK(CMBlockBufferCreateEmpty(NULL, 2, 0, &whole) == 0 && CMBlockBufferAppendBufferReference(whole, a, 0, 0, 0) == 0);
    CHECK(CMBlockBufferAppendBufferReference(whole, b, 0, 5, 0) == 0 && CMBlockBufferAppendBufferReference(whole, b, 3, 5, 0) == -12704);
    CFRelease(a); CFRelease(b);
    CHECK(CMBlockBufferGetDataLength(whole) == 11 && CMBlockBufferCopyDataBytes(whole, 0, 11, bytes) == 0 && !strcmp(bytes, "hello world"));
    CHECK(CMBlockBufferGetDataPointer(whole, 8, &run, &total, &p) == 0 && run == 3 && total == 11 && *p == 'r');
    CHECK(CMBlockBufferIsRangeContiguous(whole, 0, 6) && !CMBlockBufferIsRangeContiguous(whole, 0, 7) && !CMBlockBufferIsRangeContiguous(whole, 0, 0));
    CHECK(CMBlockBufferCopyDataBytes(whole, 8, 9, bytes) == -12704 && CMBlockBufferCopyDataBytes(whole, 12, 0, bytes) == -12703);
    CHECK(CMBlockBufferCreateContiguous(NULL, whole, NULL, NULL, 4, 4, 0, &flat) == 0 && CMBlockBufferIsRangeContiguous(flat, 0, 0));
    CFRelease(whole);
    CHECK(freed == 1 && CMBlockBufferGetDataPointer(flat, 0, NULL, NULL, &p) == 0 && !memcmp(p, "o wo", 4));
    CFRelease(flat);
}

static void test_formats(void) {
    static const uint8_t avcc[] = {1, 100, 0, 31, 0xff, 0xe1, 0, 3, 0x67, 1, 2, 1, 0, 2, 0x68, 9};
    static const uint8_t hvcc[] = {1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 3, 2, 0x20, 0, 1, 0, 2, 0x40, 1, 0x21, 0, 1, 0, 1, 0x42};
    Ref keys[] = {__CFStringMakeConstantString("avcC"), __CFStringMakeConstantString("hvcC")};
    Ref records[] = {CFDataCreate(NULL, avcc, sizeof avcc), CFDataCreate(NULL, hvcc, sizeof hvcc)};
    Ref atoms = CFDictionaryCreate(NULL, keys, records, 2, kCFTypeDictionaryKeyCallBacks, kCFTypeDictionaryValueCallBacks);
    Ref extensions = CFDictionaryCreate(NULL, (const void **)&kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms, &atoms, 1, kCFTypeDictionaryKeyCallBacks, kCFTypeDictionaryValueCallBacks);
    void *f, *same;
    CHECK(CMVideoFormatDescriptionCreate(NULL, 'avc1', 1920, 1080, extensions, &f) == 0);
    CHECK(CMVideoFormatDescriptionCreate(NULL, 'avc1', 1920, 1080, extensions, &same) == 0 && CFEqual(f, same));
    CHECK(CMFormatDescriptionGetMediaType(f) == 'vide' && CMFormatDescriptionGetMediaSubType(f) == 'avc1');
    CHECK(CMVideoFormatDescriptionGetDimensions(f).width == 1920 && CMVideoFormatDescriptionGetDimensions(f).height == 1080);
    const uint8_t *set;
    size_t size, count;
    int32_t header;
    CHECK(CMVideoFormatDescriptionGetH264ParameterSetAtIndex(f, 0, &set, &size, &count, &header) == 0);
    CHECK(set[0] == 0x67 && size == 3 && count == 2 && header == 4);
    CHECK(CMVideoFormatDescriptionGetH264ParameterSetAtIndex(f, 1, &set, &size, NULL, NULL) == 0 && set[0] == 0x68 && size == 2);
    CHECK(CMVideoFormatDescriptionGetH264ParameterSetAtIndex(f, 2, &set, &size, NULL, NULL) == -12710);
    CHECK(CMVideoFormatDescriptionGetHEVCParameterSetAtIndex(f, 1, &set, &size, &count, &header) == 0 && set[0] == 0x42 && size == 1 && count == 2);
    CFRelease(f); CFRelease(same);
    CHECK(CMVideoFormatDescriptionCreate(NULL, 'avc1', 2, 2, NULL, &f) == 0 && !CMFormatDescriptionGetExtensions(f));
    CHECK(CMVideoFormatDescriptionGetH264ParameterSetAtIndex(f, 0, &set, &size, NULL, NULL) == -12718);
    CFRelease(f); CFRelease(extensions); CFRelease(atoms); CFRelease(records[0]); CFRelease(records[1]);
    CHECK(CFEqual(kCMFormatDescriptionColorPrimaries_P3_D65, kCVImageBufferColorPrimaries_P3_D65));
}

static int32_t make_ready(void *sample, void *context) { ++*(int *)context; return 0; }

static void test_samples(void) {
    static char data[] = "aabbbcccc";
    void *block, *s, *part, *f, *image;
    CHECK(CMBlockBufferCreateWithMemoryBlock(NULL, data, 9, kCFAllocatorNull, NULL, 0, 9, 0, &block) == 0);
    Timing timing = {CMTimeMake(1, 25), CMTimeMake(10, 25), kCMTimeInvalid}, got;
    size_t sizes[] = {2, 3, 4};
    int calls = 0;
    CHECK(CMSampleBufferCreate(NULL, block, 0, make_ready, &calls, NULL, 3, 2, &timing, 3, sizes, &s) == -12738);
    CHECK(CMSampleBufferCreate(NULL, block, 0, make_ready, &calls, NULL, 3, 1, &timing, 3, sizes, &s) == 0);
    CHECK(CMSampleBufferMakeDataReady(s) == 0 && CMSampleBufferMakeDataReady(s) == 0 && calls == 1);
    CHECK(CMSampleBufferGetNumSamples(s) == 3 && CMSampleBufferGetTotalSampleSize(s) == 9 && CMSampleBufferGetDataBuffer(s) == block);
    CHECK(is(CMSampleBufferGetDuration(s), 3, 25) && is(CMSampleBufferGetPresentationTimeStamp(s), 10, 25));
    CHECK(CMSampleBufferGetSampleTimingInfo(s, 2, &got) == 0 && is(got.presentation, 12, 25) && !(got.decode.flags & 1));
    CHECK(CMSampleBufferGetSampleTimingInfo(s, 3, &got) == -12734 && !CMSampleBufferGetSampleAttachmentsArray(s, 0));
    Ref list = CMSampleBufferGetSampleAttachmentsArray(s, 1);
    CHECK(CFArrayGetCount(list) == 3);
    CFDictionarySetValue(CFArrayGetValueAtIndex(list, 1), kCMSampleAttachmentKey_NotSync, kCFBooleanTrue);
    CHECK(CMSampleBufferCopySampleBufferForRange(NULL, s, 1, 1, &part) == 0 && CMSampleBufferGetTotalSampleSize(part) == 3);
    char *p;
    CHECK(CMBlockBufferGetDataPointer(CMSampleBufferGetDataBuffer(part), 0, NULL, NULL, &p) == 0 && p == data + 2);
    CHECK(CFDictionaryGetValue(CFArrayGetValueAtIndex(CMSampleBufferGetSampleAttachmentsArray(part, 0), 0), kCMSampleAttachmentKey_NotSync) == kCFBooleanTrue);
    CMSetAttachment(s, kCMSampleAttachmentKey_DisplayImmediately, kCFBooleanTrue, 1);
    uint32_t mode = 0;
    CHECK(CMGetAttachment(s, kCMSampleAttachmentKey_DisplayImmediately, &mode) == kCFBooleanTrue && mode == 1);
    CHECK(!CMGetAttachment(block, kCMSampleAttachmentKey_DisplayImmediately, NULL) && !CMGetAttachment(kCFBooleanTrue, kCMSampleAttachmentKey_NotSync, NULL));
    CFRelease(part); CFRelease(s);
    CHECK(CFGetRetainCount(block) == 1);
    CFRelease(block);

    CHECK(CVPixelBufferCreate(NULL, 16, 8, 'BGRA', NULL, &image) == 0 && CMVideoFormatDescriptionCreateForImageBuffer(NULL, image, &f) == 0);
    CHECK(CMFormatDescriptionGetMediaSubType(f) == 'BGRA' && CMSampleBufferCreateForImageBuffer(NULL, image, 1, NULL, NULL, f, &timing, &s) == 0);
    CHECK(CMSampleBufferGetImageBuffer(s) == image && !CMSampleBufferGetDataBuffer(s) && CMSampleBufferGetFormatDescription(s) == f);
    CFRelease(s); CFRelease(f);
    CHECK(CMVideoFormatDescriptionCreate(NULL, 'BGRA', 16, 9, NULL, &f) == 0 && CMSampleBufferCreateForImageBuffer(NULL, image, 1, NULL, NULL, f, &timing, &s) == -12743);
    CFRelease(f); CFRelease(image);
}

int main(void) {
    test_times();
    test_blocks();
    test_formats();
    test_samples();
    void *q;
    int items[3];
    CHECK(CMSimpleQueueCreate(NULL, 0, &q) == -12772 && CMSimpleQueueCreate(NULL, 3, &q) == 0 && !CMSimpleQueueDequeue(q));
    for (int round = 0; round < 5; round++) {
        for (int i = 0; i < 3; i++) CHECK(CMSimpleQueueEnqueue(q, &items[i]) == 0);
        CHECK(CMSimpleQueueEnqueue(q, items) == -12773 && CMSimpleQueueGetCount(q) == 3 && CMSimpleQueueGetHead(q) == &items[0]);
        for (int i = 0; i < 3; i++) CHECK(CMSimpleQueueDequeue(q) == &items[i]);
    }
    CFRelease(q);
    puts("coremedia ok");
    return 0;
}
