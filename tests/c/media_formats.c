/* Format descriptions from parameter sets, audio in sample buffers, and times
 * when output. The sets and the records they should give are from streams that
 * x264 and x265 made. */
#include "darwin.h"

typedef const void *Ref;
#pragma pack(push, 4)
typedef struct { int64_t value; int32_t timescale; uint32_t flags; int64_t epoch; } Time;
typedef struct { Time duration, presentation, decode; } Timing;
#pragma pack(pop)
struct dimensions { int32_t width, height; };
struct asbd { double rate; uint32_t format, flags, packet_bytes, packet_frames, frame_bytes, channels, bits, reserved; };
struct buffer { uint32_t channels, size; void *data; };
struct list { uint32_t count; struct buffer buffers[2]; };
struct packet { int64_t start; uint32_t frames, size; };

int32_t CMVideoFormatDescriptionCreateFromH264ParameterSets(Ref, size_t, const uint8_t *const *, const size_t *, int, void **);
int32_t CMVideoFormatDescriptionCreateFromHEVCParameterSets(Ref, size_t, const uint8_t *const *, const size_t *, int, Ref, void **);
int32_t CMVideoFormatDescriptionGetHEVCParameterSetAtIndex(void *, size_t, const uint8_t **, size_t *, size_t *, int32_t *);
struct dimensions CMVideoFormatDescriptionGetDimensions(void *);
uint32_t CMFormatDescriptionGetMediaSubType(void *);
Ref CMFormatDescriptionGetExtension(void *, Ref), CFDictionaryGetValue(Ref, Ref), __CFStringMakeConstantString(const char *);
const uint8_t *CFDataGetBytePtr(Ref);
long CFDataGetLength(Ref), CFGetRetainCount(Ref);
unsigned char CFEqual(Ref, Ref), CFNumberGetValue(Ref, long, void *);
void CFRelease(Ref);
extern Ref const kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms, kCMFormatDescriptionExtension_FullRangeVideo,
    kCMFormatDescriptionExtension_ColorPrimaries, kCMFormatDescriptionExtension_TransferFunction, kCMFormatDescriptionExtension_PixelAspectRatio,
    kCMFormatDescriptionExtension_FieldCount, kCVImageBufferColorPrimaries_ITU_R_709_2, kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ,
    kCMFormatDescriptionKey_PixelAspectRatioHorizontalSpacing, kCFBooleanFalse, kCFBooleanTrue, kCFAllocatorNull;
extern Ref const kCMSampleBufferAttachmentKey_TrimDurationAtStart, kCMSampleBufferAttachmentKey_Reverse;

static const uint8_t *record(void *f, const char *atom, long *size) {
    Ref data = CFDictionaryGetValue(CMFormatDescriptionGetExtension(f, kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms), __CFStringMakeConstantString(atom));
    *size = CFDataGetLength(data);
    return CFDataGetBytePtr(data);
}
static int across(void *f) {
    Ref shape = CMFormatDescriptionGetExtension(f, kCMFormatDescriptionExtension_PixelAspectRatio);
    int n = 0;
    if (shape) CFNumberGetValue(CFDictionaryGetValue(shape, kCMFormatDescriptionKey_PixelAspectRatioHorizontalSpacing), 9, &n);
    return n;
}
static void test_sets(void) {
        static const uint8_t avcc_hd[] = {0x01, 0x64, 0x00, 0x28, 0xff, 0xe1, 0x00, 0x1e, 0x67, 0x64, 0x00, 0x28,
        0xac, 0xd9, 0x40, 0x78, 0x02, 0x27, 0xe5, 0xc0, 0x5a, 0x80, 0x80, 0x80, 0xa0, 0x00, 0x00, 0x03, 0x00, 0x20,
        0x00, 0x00, 0x06, 0x41, 0xe3, 0x06, 0x32, 0xc0, 0x01, 0x00, 0x06, 0x68, 0xeb, 0xe3, 0xcb, 0x22, 0xc0, 0xfd,
        0xf8, 0xf8, 0x00};
        enum { hd_sps = 30, hd_pps = 6 };
        static const uint8_t avcc_sd[] = {0x01, 0x7a, 0x00, 0x1e, 0xff, 0xe1, 0x00, 0x1c, 0x67, 0x7a, 0x00, 0x1e,
        0xbc, 0xd9, 0x40, 0xb4, 0x24, 0xdf, 0xf8, 0x00, 0x80, 0x00, 0x78, 0x80, 0x00, 0x00, 0x03, 0x00, 0x80, 0x00,
        0x00, 0x19, 0x0f, 0x8a, 0x14, 0xcb, 0x01, 0x00, 0x07, 0x68, 0xfb, 0xa3, 0xcb, 0x30, 0x02, 0xc0, 0xfe, 0xf8,
        0xf8, 0x00};
        enum { sd_sps = 28, sd_pps = 7 };
        static const uint8_t vps[] = {0x40, 0x01, 0x0c, 0x01, 0xff, 0xff, 0x02, 0x20, 0x00, 0x00, 0x03, 0x00, 0x90,
        0x00, 0x00, 0x03, 0x00, 0x00, 0x03, 0x00, 0x5d, 0x95, 0x98, 0x09};
        static const uint8_t sps[] = {0x42, 0x01, 0x01, 0x02, 0x20, 0x00, 0x00, 0x03, 0x00, 0x90, 0x00, 0x00, 0x03,
        0x00, 0x00, 0x03, 0x00, 0x5d, 0xa0, 0x02, 0x80, 0x80, 0x2d, 0x1d, 0x53, 0x65, 0x95, 0x9a, 0x49, 0x32, 0xbc,
        0x39, 0xa8, 0x48, 0x80, 0x48, 0x20, 0x00, 0x00, 0x03, 0x00, 0x20, 0x00, 0x00, 0x03, 0x03, 0x21};
        static const uint8_t pps[] = {0x44, 0x01, 0xc1, 0x72, 0xb4, 0x62, 0x40};
        static const uint8_t hvcc_start[] = {0x01, 0x02, 0x20, 0x00, 0x00, 0x00, 0x90, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x5d, 0xf0, 0x00, 0xfc, 0xfd, 0xfa, 0xfa, 0x00, 0x00, 0x0f};
    void *f;
    long size;
    const uint8_t *hd[] = {avcc_hd + 8, avcc_hd + 8 + hd_sps + 3}, *sd[] = {avcc_sd + 8, avcc_sd + 8 + sd_sps + 3};
    size_t hd_sizes[] = {hd_sps, hd_pps}, sd_sizes[] = {sd_sps, sd_pps};
    CHECK(CMVideoFormatDescriptionCreateFromH264ParameterSets(NULL, 2, hd, hd_sizes, 4, &f) == 0);
    CHECK(CMVideoFormatDescriptionGetDimensions(f).width == 1920 && CMVideoFormatDescriptionGetDimensions(f).height == 1080);
    CHECK(CMFormatDescriptionGetMediaSubType(f) == 'avc1' && !memcmp(record(f, "avcC", &size), avcc_hd, sizeof avcc_hd) && size == sizeof avcc_hd);
    CHECK(CFEqual(CMFormatDescriptionGetExtension(f, kCMFormatDescriptionExtension_ColorPrimaries), kCVImageBufferColorPrimaries_ITU_R_709_2));
    CHECK(CMFormatDescriptionGetExtension(f, kCMFormatDescriptionExtension_FullRangeVideo) == kCFBooleanFalse && across(f) == 1);
    CHECK(CMFormatDescriptionGetExtension(f, kCMFormatDescriptionExtension_FieldCount));
    CFRelease(f);
    /* interlaced, 4:2:2, with scaling lists */
    CHECK(CMVideoFormatDescriptionCreateFromH264ParameterSets(NULL, 2, sd, sd_sizes, 4, &f) == 0);
    CHECK(CMVideoFormatDescriptionGetDimensions(f).width == 720 && CMVideoFormatDescriptionGetDimensions(f).height == 576 && across(f) == 16);
    CHECK(!memcmp(record(f, "avcC", &size), avcc_sd, sizeof avcc_sd) && size == sizeof avcc_sd);
    CHECK(!CMFormatDescriptionGetExtension(f, kCMFormatDescriptionExtension_FieldCount));
    CFRelease(f);
    f = (void *)1;
    CHECK(CMVideoFormatDescriptionCreateFromH264ParameterSets(NULL, 1, hd, hd_sizes, 4, &f) == -12710 && !f);
    CHECK(CMVideoFormatDescriptionCreateFromH264ParameterSets(NULL, 2, hd, hd_sizes, 3, &f) == -12710);
    size_t cut[] = {6, hd_pps};
    CHECK(CMVideoFormatDescriptionCreateFromH264ParameterSets(NULL, 2, hd, cut, 4, &f) == -12710 && !f);

    const uint8_t *hevc[] = {vps, sps, pps};
    size_t sizes[] = {sizeof vps, sizeof sps, sizeof pps}, length, count;
    CHECK(CMVideoFormatDescriptionCreateFromHEVCParameterSets(NULL, 3, hevc, sizes, 4, NULL, &f) == 0);
    CHECK(CMFormatDescriptionGetMediaSubType(f) == 'hvc1' && CMVideoFormatDescriptionGetDimensions(f).width == 1278);
    CHECK(CMVideoFormatDescriptionGetDimensions(f).height == 718 && across(f) == 4);
    CHECK(!memcmp(record(f, "hvcC", &size), hvcc_start, sizeof hvcc_start));
    CHECK(CFEqual(CMFormatDescriptionGetExtension(f, kCMFormatDescriptionExtension_TransferFunction), kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ));
    for (size_t i = 0; i < 3; i++) {
        const uint8_t *set;
        int32_t header;
        CHECK(CMVideoFormatDescriptionGetHEVCParameterSetAtIndex(f, i, &set, &length, &count, &header) == 0);
        CHECK(length == sizes[i] && !memcmp(set, hevc[i], length) && count == 3 && header == 4);
    }
    CFRelease(f);
    CHECK(CMVideoFormatDescriptionCreateFromHEVCParameterSets(NULL, 2, hevc, sizes, 4, NULL, &f) == -12710);
}

int32_t CMAudioFormatDescriptionCreate(Ref, const struct asbd *, size_t, Ref, size_t, Ref, Ref, void **);
int32_t CMAudioSampleBufferCreateWithPacketDescriptions(Ref, void *, unsigned char, void *, void *, void *, long, Time, const struct packet *, void **);
int32_t CMAudioSampleBufferCreateReadyWithPacketDescriptions(Ref, void *, void *, long, Time, const struct packet *, void **);
int32_t CMSampleBufferSetDataBufferFromAudioBufferList(void *, Ref, Ref, uint32_t, const struct list *);
int32_t CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(void *, size_t *, struct list *, size_t, Ref, Ref, uint32_t, void **);
int32_t CMSampleBufferCopyPCMDataIntoAudioBufferList(void *, int32_t, int32_t, struct list *);
int32_t CMSampleBufferGetAudioStreamPacketDescriptions(void *, size_t, struct packet *, size_t *);
int32_t CMBlockBufferCreateWithMemoryBlock(Ref, void *, size_t, Ref, Ref, size_t, size_t, uint32_t, void **);
int32_t CMSampleBufferGetOutputSampleTimingInfoArray(void *, long, Timing *, long *);
Time CMTimeMake(int64_t, int32_t), CMSampleBufferGetDuration(void *), CMSampleBufferGetOutputDuration(void *), CMSampleBufferGetOutputPresentationTimeStamp(void *);
double CMTimeGetSeconds(Time);
Ref CMTimeCopyAsDictionary(Time, Ref);
void CMSetAttachment(Ref, Ref, Ref, uint32_t);

static void test_audio(void) {
    /* two channels apart, 3 frames of 16 bits: neither channel's 6 bytes end where the next may start aligned */
    struct asbd planar = {48000, 'lpcm', 4 | 8 | 32, 2, 1, 2, 2, 16, 0};
    void *f, *s, *block;
    CHECK(CMAudioFormatDescriptionCreate(NULL, &planar, 0, NULL, 0, NULL, NULL, &f) == 0);
    CHECK(CMAudioSampleBufferCreateWithPacketDescriptions(NULL, NULL, 0, NULL, NULL, f, 3, CMTimeMake(48000, 48000), NULL, &s) == 0);
    short left[] = {1, 2, 3}, right[] = {-1, -2, -3}, l[2], r[2];
    struct list given = {2, {{1, 6, left}, {1, 6, right}}}, got, one = {1, {{2, 12, left}}};
    CHECK(CMSampleBufferSetDataBufferFromAudioBufferList(s, NULL, NULL, 0, &one) == -12743);
    CHECK(CMSampleBufferSetDataBufferFromAudioBufferList(s, NULL, NULL, 0, &given) == 0);
    CHECK(CMSampleBufferSetDataBufferFromAudioBufferList(s, NULL, NULL, 0, &given) == -12732);
    size_t needed = 0;
    CHECK(CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(s, &needed, NULL, 0, NULL, NULL, 0, NULL) == 0 && needed == 40);
    CHECK(CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(s, NULL, &got, 24, NULL, NULL, 0, &block) == -12737 && !block);
    CHECK(CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(s, NULL, &got, sizeof got, NULL, NULL, 0, &block) == 0);
    CHECK(got.count == 2 && got.buffers[1].channels == 1 && got.buffers[1].size == 6 && !memcmp(got.buffers[1].data, right, 6));
    CHECK(CFGetRetainCount(block) == 2);
    CFRelease(block);
    CHECK(CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(s, NULL, &got, sizeof got, NULL, NULL, 1, &block) == 0);
    CHECK((size_t)got.buffers[1].data % 16 == 0 && !memcmp(got.buffers[0].data, left, 6) && !memcmp(got.buffers[1].data, right, 6));
    CFRelease(block);
    struct list part = {2, {{1, 4, l}, {1, 4, r}}};
    CHECK(CMSampleBufferCopyPCMDataIntoAudioBufferList(s, 1, 2, &part) == 0 && l[0] == 2 && r[1] == -3);
    CHECK(CMSampleBufferCopyPCMDataIntoAudioBufferList(s, 2, 2, &part) == -12734);
    CHECK(CMTimeGetSeconds(CMSampleBufferGetDuration(s)) == 3.0 / 48000);

    /* the first frame is dropped, and then the rest backwards */
    Ref trim = CMTimeCopyAsDictionary(CMTimeMake(1, 48000), NULL);
    CMSetAttachment(s, kCMSampleBufferAttachmentKey_TrimDurationAtStart, trim, 1);
    CHECK(CMTimeGetSeconds(CMSampleBufferGetOutputPresentationTimeStamp(s)) == 48001.0 / 48000 && CMTimeGetSeconds(CMSampleBufferGetOutputDuration(s)) == 2.0 / 48000);
    Timing t[3];
    long n = 0;
    CHECK(CMSampleBufferGetOutputSampleTimingInfoArray(s, 3, t, &n) == 0 && n == 1 && t[0].presentation.value == 48000);
    CMSetAttachment(s, kCMSampleBufferAttachmentKey_Reverse, kCFBooleanTrue, 1);
    CHECK(CMSampleBufferGetOutputSampleTimingInfoArray(s, 1, t, &n) == -12737 && n == 3);
    CHECK(CMSampleBufferGetOutputSampleTimingInfoArray(s, 3, t, &n) == 0 && t[2].presentation.value == 48001 && t[1].presentation.value == 48002);
    CFRelease(trim); CFRelease(s); CFRelease(f);

    static uint8_t bytes[30];
    struct asbd aac = {44100, 'aac ', 0, 0, 1024, 0, 2, 0, 0};
    struct packet packets[] = {{0, 0, 10}, {10, 0, 20}}, back[2];
    CHECK(CMAudioFormatDescriptionCreate(NULL, &aac, 0, NULL, 0, NULL, NULL, &f) == 0);
    CHECK(CMBlockBufferCreateWithMemoryBlock(NULL, bytes, 30, kCFAllocatorNull, NULL, 0, 30, 0, &block) == 0);
    CHECK(CMAudioSampleBufferCreateReadyWithPacketDescriptions(NULL, block, f, 2, CMTimeMake(0, 44100), packets, &s) == 0);
    CHECK(CMTimeGetSeconds(CMSampleBufferGetDuration(s)) == 2048.0 / 44100);
    CHECK(CMSampleBufferGetAudioStreamPacketDescriptions(s, sizeof back, back, &needed) == 0 && needed == 32 && !memcmp(back, packets, 32));
    CFRelease(s); CFRelease(block); CFRelease(f);
}

int main(void) {
    test_sets();
    test_audio();
    puts("media formats ok");
    return 0;
}
