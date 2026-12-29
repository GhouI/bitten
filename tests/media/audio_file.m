/* AudioFile and ExtAudioFile: WAVE, MPEG-4 and ADTS files of signals of our
 * own, read by the packet, by the byte and by the frame, from anywhere, in
 * other formats; and what cannot be read refused. */
#include <AudioToolbox/AudioToolbox.h>
#include "aac_files.h"

static NSString *folder;
static CFURLRef saved(NSData *file) {
    static int count;
    NSString *path = [folder stringByAppendingPathComponent:[NSString stringWithFormat:@"%d", count++]];
    CHECK([file writeToFile:path atomically:NO]);
    return (__bridge_retained CFURLRef)([NSURL fileURLWithPath:path]);
}
static OSStatus opens(NSData *file) {
    AudioFileID made = (AudioFileID)1;
    OSStatus status = AudioFileOpenURL(saved(file), kAudioFileReadPermission, 0, &made);
    CHECK(!made == !!status);
    if (made) AudioFileClose(made);
    return status;
}
#define GET(file, name, to) ({ UInt32 size_ = sizeof(to); OSStatus status_ = AudioFileGetProperty(file, name, &size_, &(to)); CHECK(status_ || size_ == sizeof(to)); status_; })
#define EXT(file, name, to) ({ UInt32 size_ = sizeof(to); OSStatus status_ = ExtAudioFileGetProperty(file, name, &size_, &(to)); CHECK(status_ || size_ == sizeof(to)); status_; })
static OSStatus client(ExtAudioFileRef file, AudioStreamBasicDescription f) { return ExtAudioFileSetProperty(file, kExtAudioFileProperty_ClientDataFormat, sizeof f, &f); }

/* ---- WAVE files of noise ---- */

static uint32_t noise(void) {
    static uint32_t at = 0x2545f491;
    at ^= at << 13;
    at ^= at >> 17;
    return at ^= at << 5;
}
static void little(NSMutableData *to, uint32_t value, int bytes) { [to appendBytes:&value length:(NSUInteger)bytes]; }
struct shape { UInt32 rate, channels, bits; BOOL real; UInt32 mask; };
static NSData *wave_file(struct shape is, NSData *samples, uint32_t said) {
    NSMutableData *file = [NSMutableData dataWithBytes:"RIFF\0\0\0\0WAVEJUNK\3\0\0\0abc\0fmt " length:28];
    const UInt32 frame = is.channels * is.bits / 8;
    little(file, is.mask ? 40 : 16, 4);
    little(file, is.mask ? 0xfffe : is.real ? 3 : 1, 2);
    little(file, is.channels, 2);
    little(file, is.rate, 4);
    little(file, is.rate * frame, 4);
    little(file, frame, 2);
    little(file, is.bits, 2);
    if (is.mask) {
        little(file, 22, 2);
        little(file, is.bits, 2);
        little(file, is.mask, 4);
        little(file, is.real ? 3 : 1, 2);
        [file appendBytes:"\0\0\0\0\x10\0\x80\0\0\xaa\0\x38\x9b\x71" length:14];
    }
    [file appendBytes:"data" length:4];
    little(file, said, 4);
    [file appendData:samples];
    return file;
}
static NSData *samples_of(struct shape is, UInt32 frames) {
    NSMutableData *all = [NSMutableData data];
    for (UInt32 i = 0; i < frames * is.channels; i++) {
        double d = (double)(int32_t)noise() / 2147483648.0;
        float f = (float)d;
        uint32_t whole = noise();
        if (!is.real) [all appendBytes:&whole length:is.bits / 8];
        else if (is.bits == 32) [all appendBytes:&f length:4];
        else [all appendBytes:&d length:8];
    }
    return all;
}
/* A sample as it should come out as a float. */
static float expected(struct shape is, const uint8_t *p) {
    if (is.real && is.bits == 64) { double d; memcpy(&d, p, 8); return (float)d; }
    if (is.real) { float f; memcpy(&f, p, 4); return f; }
    if (is.bits == 8) return (float)(*p - 128) / 128;
    int32_t v = 0;
    memcpy((uint8_t *)&v + 4 - is.bits / 8, p, is.bits / 8);
    return (float)((double)v / 2147483648.0);
}
/* Frames of planar floats from wherever the file is. */
static UInt32 planar(ExtAudioFileRef file, UInt32 frames, UInt32 channels, float *to) {
    AudioBufferList *list = calloc(1, sizeof *list + channels * sizeof(AudioBuffer));
    list->mNumberBuffers = channels;
    for (UInt32 c = 0; c < channels; c++) list->mBuffers[c] = (AudioBuffer){1, frames * 4, to + c * frames};
    UInt32 got = frames;
    CHECK(!ExtAudioFileRead(file, &got, list) && got <= frames);
    for (UInt32 c = 0; c < channels; c++) CHECK(list->mBuffers[c].mDataByteSize == got * 4);
    free(list);
    return got;
}
static void waves(struct shape is) {
    enum { COUNT = 5000 };
    NSData *samples = samples_of(is, COUNT);
    CFURLRef url = saved(wave_file(is, samples, (uint32_t)samples.length));
    const uint8_t *want = samples.bytes;
    const UInt32 frame = is.channels * is.bits / 8;
    AudioFileID file;
    AudioStreamBasicDescription format;
    int64_t bytes = 0, packets = 0, offset = 0;
    UInt32 type = 0, largest = 0, depth = 0, layout[8] = {0};
    double lasts = 0;
    CHECK(!AudioFileOpenURL(url, kAudioFileReadPermission, 0, &file));
    CHECK(!GET(file, kAudioFilePropertyDataFormat, format) && !GET(file, kAudioFilePropertyFileFormat, type) && type == kAudioFileWAVEType);
    CHECK(format.mFormatID == kAudioFormatLinearPCM && format.mSampleRate == is.rate && format.mChannelsPerFrame == is.channels && format.mBitsPerChannel == is.bits);
    CHECK(format.mBytesPerFrame == frame && format.mBytesPerPacket == frame && format.mFramesPerPacket == 1);
    CHECK(format.mFormatFlags == (kAudioFormatFlagIsPacked | (is.real ? kAudioFormatFlagIsFloat : is.bits > 8 ? kAudioFormatFlagIsSignedInteger : 0)));
    CHECK(!GET(file, kAudioFilePropertyAudioDataByteCount, bytes) && bytes == COUNT * frame && !GET(file, kAudioFilePropertyAudioDataPacketCount, packets) && packets == COUNT);
    CHECK(!GET(file, kAudioFilePropertyMaximumPacketSize, largest) && largest == frame && !GET(file, kAudioFilePropertyEstimatedDuration, lasts) && lasts == (double)COUNT / is.rate);
    CHECK(!GET(file, kAudioFilePropertyDataOffset, offset) && offset == (is.mask ? 80 : 56) && !GET(file, kAudioFilePropertySourceBitDepth, depth) && depth == is.bits);
    CHECK(is.mask ? !GET(file, kAudioFilePropertyChannelLayout, layout) && layout[0] == 1 << 16 && layout[1] == is.mask
                  : GET(file, kAudioFilePropertyChannelLayout, layout) == kAudioFileUnsupportedPropertyError);

    uint8_t *data = malloc(samples.length + 64);
    for (int i = 0; i < 40; i++) { /* from anywhere, and over the end */
        const int64_t first = noise() % COUNT;
        const UInt32 asked = 1 + noise() % 700, there = (UInt32)MIN(asked, COUNT - first);
        UInt32 n = asked, size = asked * frame;
        CHECK(!AudioFileReadPacketData(file, false, &size, NULL, first, &n, data) && n == there && size == n * frame && !memcmp(data, want + first * frame, size));
        n = asked;
        CHECK(!AudioFileReadPackets(file, false, &size, NULL, first, &n, data) && n == there && size == n * frame && !memcmp(data, want + first * frame, size));
        const int64_t byte = noise() % bytes;
        size = asked;
        OSStatus status = AudioFileReadBytes(file, false, byte, &size, data);
        CHECK(size == (UInt32)MIN(asked, bytes - byte) && status == (size < asked ? kAudioFileEndOfFileError : 0) && !memcmp(data, want + byte, size));
    }
    UInt32 n = 9, size = 4 * frame + frame - 1; /* room for four */
    CHECK(!AudioFileReadPacketData(file, false, &size, NULL, 100, &n, data) && n == 4 && size == 4 * frame);
    n = 9;
    size = 9 * frame;
    CHECK(AudioFileReadPacketData(file, false, &size, NULL, COUNT, &n, data) == kAudioFileEndOfFileError && !n && !size);
    n = 1;
    CHECK(AudioFileReadPackets(file, false, &size, NULL, -1, &n, data) == kAudioFilePositionError && !n);

    /* As it is, and as floats in buffers of their own. */
    ExtAudioFileRef reader;
    int64_t at = -1, length = 0;
    CHECK(!ExtAudioFileWrapAudioFileID(file, false, &reader) && !EXT(reader, kExtAudioFileProperty_FileLengthFrames, length) && length == COUNT);
    AudioBufferList list = {1, {{is.channels, (COUNT + 9) * frame, data}}};
    n = COUNT + 9;
    CHECK(!ExtAudioFileRead(reader, &n, &list) && n == COUNT && list.mBuffers[0].mDataByteSize == COUNT * frame && !memcmp(data, want, samples.length));
    n = 9;
    list.mBuffers[0].mDataByteSize = 9 * frame;
    CHECK(!ExtAudioFileRead(reader, &n, &list) && !n && !list.mBuffers[0].mDataByteSize);
    CHECK(!ExtAudioFileTell(reader, &at) && at == COUNT && !ExtAudioFileSeek(reader, 17));
    const AudioStreamBasicDescription floats = {is.rate, kAudioFormatLinearPCM, kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked | kAudioFormatFlagIsNonInterleaved, 4, 1, 4, is.channels, 32, 0};
    CHECK(!client(reader, floats) && !ExtAudioFileTell(reader, &at) && at == 17); /* which stays where it was */
    float *apart = malloc(COUNT * is.channels * 4);
    for (int i = 0; i < 30; i++) {
        const int64_t first = i ? noise() % COUNT : 17;
        const UInt32 asked = 1 + noise() % 900;
        if (i) CHECK(!ExtAudioFileSeek(reader, first));
        for (int64_t from = first, turn = 0; turn < 2; turn++) {
            UInt32 got = planar(reader, asked, is.channels, apart);
            CHECK(got == (UInt32)MIN(asked, COUNT - from));
            for (UInt32 f = 0; f < got; f++)
                for (UInt32 c = 0; c < is.channels; c++) CHECK(apart[c * asked + f] == expected(is, want + (from + f) * frame + c * is.bits / 8));
            from += got;
            CHECK(!ExtAudioFileTell(reader, &at) && at == from);
        }
    }
    CHECK(ExtAudioFileSeek(reader, COUNT + 1) == kExtAudioFileError_InvalidSeek && ExtAudioFileSeek(reader, -1) == kExtAudioFileError_InvalidSeek);
    CHECK(!ExtAudioFileSeek(reader, COUNT) && !planar(reader, 5, is.channels, apart));
    if (is.mask) { /* the program's channels by name: right, then left, then one that is not there */
        AudioStreamBasicDescription three = floats;
        three.mChannelsPerFrame = 3;
        const UInt32 named[18] = {0, 0, 3, 2, 0, 0, 0, 0, 1, 0, 0, 0, 0, 45 /* a click track */};
        CHECK(!client(reader, three) && !ExtAudioFileSetProperty(reader, kExtAudioFileProperty_ClientChannelLayout, sizeof named, named) && !ExtAudioFileSeek(reader, 50));
        CHECK(planar(reader, 100, 3, apart) == 100);
        for (UInt32 f = 0; f < 100; f++) {
            const uint8_t *p = want + (50 + f) * frame;
            CHECK(apart[f] == expected(is, p + is.bits / 8) && apart[100 + f] == expected(is, p) && apart[200 + f] == 0);
        }
        CHECK(ExtAudioFileSetProperty(reader, kExtAudioFileProperty_ClientChannelLayout, 12, (const UInt32[3]){101u << 16 | 2}) == kExtAudioFileError_InvalidChannelMap);
    }
    CHECK(!ExtAudioFileDispose(reader) && !GET(file, kAudioFilePropertyFileFormat, type)); /* it is still ours */
    free(apart);
    free(data);
    AudioFileClose(file);
}
/* Another rate: a line stays one, from wherever it is taken up. */
static void rates(void) {
    enum { COUNT = 3000 };
    NSMutableData *line = [NSMutableData data];
    for (int i = 0; i < COUNT; i++) little(line, (uint32_t)(i * 8), 2);
    ExtAudioFileRef reader;
    CHECK(!ExtAudioFileOpenURL(saved(wave_file((struct shape){8000, 1, 16}, line, (uint32_t)line.length)), &reader));
    static const double to[] = {16000, 48000, 11025, 4000};
    float *samples = malloc(7 * COUNT * 8);
    for (int i = 0; i < 4; i++) {
        const AudioStreamBasicDescription stereo = {to[i], kAudioFormatLinearPCM, kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, 8, 1, 8, 2, 32, 0};
        CHECK(!client(reader, stereo));
        for (int64_t first = 0; first < COUNT; first += 1499) {
            CHECK(!ExtAudioFileSeek(reader, first));
            UInt32 all = 0, n;
            do {
                AudioBufferList list = {1, {{2, 333 * 8, samples + 2 * all}}};
                n = 333;
                CHECK(!ExtAudioFileRead(reader, &n, &list));
                all += n;
            } while (n);
            CHECK(all == (UInt32)ceil((COUNT - first) * to[i] / 8000));
            for (UInt32 f = 0; f < all; f++) {
                double at = MIN((double)first + f * 8000 / to[i], COUNT - 1);
                CHECK(fabs(samples[2 * f] - at * 8 / 32768) < 1e-6 && samples[2 * f] == samples[2 * f + 1]);
            }
            int64_t at;
            CHECK(!ExtAudioFileTell(reader, &at) && at == COUNT);
        }
    }
    free(samples);
    ExtAudioFileDispose(reader);
}

/* ---- AAC ---- */

/* The packets, and what is said of them. */
static void packets_of(NSData *made, NSArray<NSData *> *packets, NSData *cookie, UInt32 type, AudioFilePacketTableInfo table) {
    AudioFileID file;
    CHECK(!AudioFileOpenURL(saved(made), kAudioFileReadPermission, 0, &file));
    AudioStreamBasicDescription format;
    AudioFormatListItem formats[1];
    AudioFilePacketTableInfo says;
    UInt32 is, largest, tracks, rate, layout[8], size = 0, can = 9;
    int64_t count, bytes, all = 0;
    double lasts;
    for (NSData *packet in packets) all += (int64_t)packet.length;
    CHECK(!GET(file, kAudioFilePropertyDataFormat, format) && format.mFormatID == kAudioFormatMPEG4AAC && format.mSampleRate == RATE && format.mFramesPerPacket == 1024 &&
          format.mChannelsPerFrame == 2 && !format.mBytesPerPacket && !format.mBitsPerChannel);
    CHECK(!GET(file, kAudioFilePropertyFormatList, formats) && !memcmp(&formats[0].mASBD, &format, sizeof format) && formats[0].mChannelLayoutTag == (101 << 16 | 2));
    CHECK(!GET(file, kAudioFilePropertyFileFormat, is) && is == type && !GET(file, kAudioFilePropertyAudioTrackCount, tracks) && tracks == 1);
    CHECK(!GET(file, kAudioFilePropertyAudioDataPacketCount, count) && count == (int64_t)packets.count && !GET(file, kAudioFilePropertyAudioDataByteCount, bytes) && bytes == all);
    CHECK(!GET(file, kAudioFilePropertyChannelLayout, layout) && layout[0] == (101 << 16 | 2));
    if (type == kAudioFileAAC_ADTSType) CHECK(GET(file, kAudioFilePropertyPacketTableInfo, says) == kAudioFileUnsupportedPropertyError);
    else CHECK(!GET(file, kAudioFilePropertyPacketTableInfo, says) && !memcmp(&says, &table, sizeof table));
    CHECK(!GET(file, kAudioFilePropertyEstimatedDuration, lasts) && lasts == (double)table.mNumberValidFrames / RATE);
    CHECK(!GET(file, kAudioFilePropertyBitRate, rate) && fabs(rate - (double)all * 8 / lasts) < 1);
    CHECK(!AudioFileGetPropertyInfo(file, kAudioFilePropertyMagicCookieData, &size, &can) && !can && size > 0);
    uint8_t said[size];
    CHECK(!AudioFileGetProperty(file, kAudioFilePropertyMagicCookieData, &size, said));
    if (cookie) CHECK(size == cookie.length && !memcmp(said, cookie.bytes, size));
    size--;
    CHECK(AudioFileGetProperty(file, kAudioFilePropertyMagicCookieData, &size, said) == kAudioFileBadPropertySizeError);
    CFDictionaryRef info;
    CHECK(!GET(file, kAudioFilePropertyInfoDictionary, info));
    NSDictionary *known = (__bridge_transfer NSDictionary *)info;
    NSString *seconds = [NSString stringWithFormat:@"%.3f", lasts];
    CHECK([known[@kAFInfoDictionary_ApproximateDurationInSeconds] isEqual:seconds]);

    CHECK(!GET(file, kAudioFilePropertyMaximumPacketSize, largest));
    uint8_t *data = malloc((size_t)all);
    AudioStreamPacketDescription each[100];
    UInt32 most = 0;
    int64_t before = 0;
    for (UInt32 first = 0; first < packets.count; most = MAX(most, (UInt32)packets[first].length), before += (int64_t)packets[first++].length) {
        UInt32 n = 5, room = 3 * largest, used = 0;
        CHECK(!AudioFileReadPacketData(file, false, &room, each, first, &n, data) && n && n <= 5);
        for (UInt32 i = 0; i < n; used += each[i++].mDataByteSize) {
            NSData *packet = packets[first + i];
            CHECK(each[i].mStartOffset == used && each[i].mDataByteSize == packet.length && !each[i].mVariableFramesInPacket && !memcmp(data + used, packet.bytes, packet.length));
        }
        CHECK(room == used && (n == 5 || first + n == packets.count || used + packets[first + n].length > 3 * largest));
        AudioBytePacketTranslation place = {.mPacket = first};
        CHECK(!GET(file, kAudioFilePropertyPacketToByte, place) && place.mByte == before);
        place = (AudioBytePacketTranslation){.mByte = before + 3};
        CHECK(!GET(file, kAudioFilePropertyByteToPacket, place) && place.mPacket == first && place.mByteOffsetInPacket == 3);
        UInt32 some = 40; /* bytes, across packets */
        OSStatus status = AudioFileReadBytes(file, false, before + 1, &some, data);
        CHECK(some == MIN(40, all - before - 1) && status == (some < 40 ? kAudioFileEndOfFileError : 0) && !memcmp(data, (const uint8_t *)packets[first].bytes + 1, MIN(some, packets[first].length - 1)));
    }
    CHECK(most == largest);
    AudioFramePacketTranslation place = {.mFrame = 5000};
    CHECK(!GET(file, kAudioFilePropertyFrameToPacket, place) && place.mPacket == 4 && place.mFrameOffsetInPacket == 904);
    place = (AudioFramePacketTranslation){.mPacket = 7};
    CHECK(!GET(file, kAudioFilePropertyPacketToFrame, place) && place.mFrame == 7168);
    free(data);
    AudioFileClose(file);
}
static const AudioStreamBasicDescription stereo = {RATE, kAudioFormatLinearPCM, kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, 8, 1, 8, 2, 32, 0};
static UInt32 together(ExtAudioFileRef file, UInt32 frames, float *to, OSStatus *status) {
    AudioBufferList list = {1, {{2, frames * 8, to}}};
    *status = ExtAudioFileRead(file, &frames, &list);
    CHECK(*status || list.mBuffers[0].mDataByteSize == frames * 8);
    return frames;
}
/* Every frame that is heard, and the same ones from any place in a packet. */
static void decoded(NSData *made, int64_t frames, int64_t shift) {
    ExtAudioFileRef reader;
    int64_t length = 0, at;
    OSStatus status;
    CHECK(!ExtAudioFileOpenURL(saved(made), &reader) && !EXT(reader, kExtAudioFileProperty_FileLengthFrames, length) && length == frames);
    float *all = malloc((size_t)(frames + 100) * 8), *some = malloc(5000 * 8);
    CHECK(!together(reader, 100, all, &status) && status == kExtAudioFileError_InvalidOperationOrder);
    AudioStreamBasicDescription wrong = stereo;
    wrong.mFormatID = kAudioFormatMPEG4AAC;
    CHECK(client(reader, wrong) == kExtAudioFileError_NonPCMClientFormat && !client(reader, stereo));
    int64_t have = 0;
    for (UInt32 n; (n = together(reader, (UInt32)MIN(1 + noise() % 3000, (uint32_t)(frames + 100 - have)), all + 2 * have, &status)); have += n) CHECK(!status);
    CHECK(!status && have == frames && !ExtAudioFileTell(reader, &at) && at == frames);
    CHECK(match(all + 2 * shift, MIN(frames - shift, FRAMES), 0) > 30);
    for (int i = 0; i < 60; i++) {
        int64_t first = i ? noise() % frames : 0;
        UInt32 asked = 1 + noise() % 5000;
        CHECK(!ExtAudioFileSeek(reader, first));
        UInt32 got = together(reader, asked, some, &status);
        CHECK(!status && got == (UInt32)MIN(asked, frames - first) && !memcmp(some, all + 2 * first, got * 8));
    }
    /* at half the rate, which takes every other frame */
    AudioStreamBasicDescription slow = stereo;
    slow.mSampleRate = RATE / 2;
    CHECK(!client(reader, slow) && !ExtAudioFileSeek(reader, 1501));
    UInt32 got = together(reader, 5000, some, &status);
    CHECK(!status && got == 5000);
    for (UInt32 i = 0; i < got; i++) CHECK(some[2 * i] == all[2 * (1501 + 2 * i)] && some[2 * i + 1] == all[2 * (1501 + 2 * i) + 1]);
    free(some);
    free(all);
    ExtAudioFileDispose(reader);
}
/* The sound up to the damage, an error there, and what is after it. */
static void damaged(NSArray<NSData *> *packets, NSData *cookie) {
    NSMutableArray *bad = [packets mutableCopy];
    NSMutableData *one = [packets[12] mutableCopy];
    memset(one.mutableBytes, 0xff, one.length);
    bad[12] = one;
    ExtAudioFileRef reader;
    OSStatus status;
    float *samples = malloc(FRAMES * 8);
    CHECK(!ExtAudioFileOpenURL(saved(movie(bad, cookie, (struct kind){"soun", "mp4a", 1, PRIMING})), &reader) && !client(reader, stereo));
    CHECK(together(reader, FRAMES, samples, &status) == 11 * 1024 && !status && match(samples, 10 * 1024, 0) > 30);
    CHECK(!together(reader, 100, samples, &status) && status == 'bada' && !together(reader, 100, samples, &status) && status == 'bada');
    CHECK(!ExtAudioFileSeek(reader, 14 * 1024) && together(reader, 2000, samples, &status) == 2000 && !status && match(samples, 2000, 14 * 1024) > 30);
    free(samples);
    ExtAudioFileDispose(reader);
}

/* ---- files that are the program's own ---- */

struct held { const uint8_t *bytes; int64_t size; OSStatus fails; };
static OSStatus lend(void *context, int64_t at, UInt32 asked, void *to, UInt32 *got) {
    struct held *h = context;
    *got = 0;
    if (h->fails) return h->fails;
    if (at < h->size) *got = (UInt32)MIN(MIN(asked, 100), h->size - at); /* in dribs */
    memcpy(to, h->bytes + at, *got);
    return 0;
}
static int64_t size_of(void *context) { return ((struct held *)context)->size; }
static void lent(NSData *made) {
    struct held h = {made.bytes, (int64_t)made.length, 0};
    AudioFileID file;
    ExtAudioFileRef reader;
    OSStatus status;
    float *samples = malloc(FRAMES * 8);
    CHECK(!AudioFileOpenWithCallbacks(&h, lend, NULL, size_of, NULL, 0, &file) && !ExtAudioFileWrapAudioFileID(file, false, &reader) && !client(reader, stereo));
    CHECK(together(reader, FRAMES, samples, &status) == FRAMES && !status && match(samples, FRAMES, 0) > 30);
    h.fails = -1234;
    CHECK(!ExtAudioFileSeek(reader, 0) && !together(reader, 10, samples, &status) && status == -1234);
    ExtAudioFileDispose(reader);
    AudioFileClose(file);
    CHECK(AudioFileOpenWithCallbacks(&h, lend, NULL, size_of, NULL, 0, &file) && !file);
    free(samples);
}

static void refused(NSArray<NSData *> *packets, NSData *cookie, NSData *good) {
    AudioFileID file;
    ExtAudioFileRef reader;
    UInt32 number;
    CFURLRef url = saved(good), none = (__bridge_retained CFURLRef)([NSURL fileURLWithPath:[folder stringByAppendingPathComponent:@"none"]]);
    CHECK(AudioFileOpenURL(none, kAudioFileReadPermission, 0, &file) == kAudioFileFileNotFoundError && !file && ExtAudioFileOpenURL(none, &reader) == kAudioFileFileNotFoundError && !reader);
    CHECK(AudioFileOpenURL((__bridge CFURLRef)[NSURL fileURLWithPath:folder], kAudioFileReadPermission, 0, &file) && !file);
    CHECK(AudioFileOpenURL(url, kAudioFileReadWritePermission, 0, &file) == kAudioFileOperationNotSupportedError && !file);
    CHECK(opens([NSData data]) == kAudioFileUnsupportedFileTypeError);
    CHECK(opens([@"This is no sound, though it is long enough to be one." dataUsingEncoding:NSUTF8StringEncoding]) == kAudioFileUnsupportedFileTypeError);
    const uint8_t layer3[600] = {0xff, 0xfb, 0x90, 0x64};
    CHECK(opens([NSData dataWithBytes:layer3 length:sizeof layer3]) == kAudioFileUnsupportedFileTypeError);
    CHECK(opens(movie(packets, cookie, (struct kind){"soun", "alac", 1, PRIMING})) == kAudioFileUnsupportedDataFormatError);
    CHECK(opens(movie(packets, cookie, (struct kind){"soun", "enca", 1, PRIMING})) == kAudioFileUnsupportedDataFormatError);
    CHECK(opens(movie(packets, cookie, (struct kind){"soun", "mp4a", 2, PRIMING})) == kAudioFileUnsupportedDataFormatError);
    CHECK(opens(movie(packets, cookie, (struct kind){"vide", "mp4a", 1, PRIMING})) == kAudioFileInvalidFileError);
    const uint8_t efficient[] = {3, 27, 0, 0, 0, 4, 19, 0x40, 0x15, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 5, 4, 0x2b, 0x11, 0x88, 0, 6, 1, 2};
    CHECK(opens(movie(packets, [NSData dataWithBytes:efficient length:sizeof efficient], (struct kind){"soun", "mp4a", 1, PRIMING})) == kAudioFileUnsupportedDataFormatError);
    for (NSUInteger cut = good.length - 1; cut > 8; cut -= MIN(cut, 97)) CHECK(opens([good subdataWithRange:NSMakeRange(0, cut)]));
    NSData *some = [NSMutableData dataWithLength:400];
    CHECK(opens(wave_file((struct shape){8000, 2, 12}, some, 400)) == kAudioFileUnsupportedDataFormatError);
    CHECK(opens([wave_file((struct shape){8000, 2, 16}, some, 400) subdataWithRange:NSMakeRange(0, 40)]) == kAudioFileInvalidFileError);
    CHECK(!opens(wave_file((struct shape){8000, 2, 16}, some, 0xffffffff))); /* never finished: it is as long as it is */

    CHECK(!AudioFileOpenURL(url, kAudioFileReadPermission, kAudioFileWAVEType /* which is wrong, and no matter */, &file));
    CHECK(GET(file, 'none', number) == kAudioFileUnsupportedPropertyError && AudioFileGetPropertyInfo(file, 'none', NULL, NULL) == kAudioFileUnsupportedPropertyError);
    number = 0;
    CHECK(!AudioFileSetProperty(file, kAudioFilePropertyUseAudioTrack, 4, &number) && AudioFileSetProperty(file, kAudioFilePropertyMagicCookieData, 4, &number));
    CHECK(ExtAudioFileWrapAudioFileID(file, true, &reader) && !reader && !ExtAudioFileWrapAudioFileID(file, false, &reader));
    CHECK(EXT(reader, 'none', number) == kExtAudioFileError_InvalidProperty && ExtAudioFileSetProperty(reader, 'none', 4, &number) == kExtAudioFileError_InvalidProperty);
    CHECK(EXT(reader, kExtAudioFileProperty_ClientDataFormat, number) == kExtAudioFileError_InvalidPropertySize);
    ExtAudioFileDispose(reader);
    AudioFileClose(file);
}
static void kinds(void) {
    UInt32 types[16], size = 0, writable = 0, type = kAudioFileM4AType;
    CFTypeRef found = NULL;
    CHECK(!AudioFileGetGlobalInfoSize(kAudioFileGlobalInfo_ReadableTypes, 0, NULL, &size) && size == 36 && !AudioFileGetGlobalInfo(kAudioFileGlobalInfo_ReadableTypes, 0, NULL, &size, types));
    CHECK(types[0] == kAudioFileWAVEType && !AudioFileGetGlobalInfoSize(kAudioFileGlobalInfo_WritableTypes, 0, NULL, &writable) && writable);
    size = sizeof found;
    CHECK(!AudioFileGetGlobalInfo(kAudioFileGlobalInfo_AllExtensions, 0, NULL, &size, &found));
    NSArray *all = (__bridge_transfer id)found;
    CHECK([all containsObject:@"wav"] && [all containsObject:@"m4a"] && [all containsObject:@"aac"] && [all containsObject:@"mp3"] && ![all containsObject:@"ogg"]);
    CHECK(!AudioFileGetGlobalInfo(kAudioFileGlobalInfo_ExtensionsForType, 4, &type, &size, &found) && [(__bridge_transfer NSArray *)found isEqual:@[ @"m4a" ]]);
    CHECK(!AudioFileGetGlobalInfo(kAudioFileGlobalInfo_FileTypeName, 4, &type, &size, &found) && [(__bridge_transfer NSString *)found length]);
    CFStringRef name = (__bridge CFStringRef)@"M4A";
    size = sizeof types;
    CHECK(!AudioFileGetGlobalInfo(kAudioFileGlobalInfo_TypesForExtension, sizeof name, &name, &size, types) && size == 4 && types[0] == kAudioFileM4AType);
    name = (__bridge CFStringRef)@"mp3";
    size = sizeof types;
    CHECK(!AudioFileGetGlobalInfo(kAudioFileGlobalInfo_TypesForExtension, sizeof name, &name, &size, types) && size == 4 && types[0] == kAudioFileMP3Type);
    name = (__bridge CFStringRef)@"ogg";
    size = sizeof types;
    CHECK(!AudioFileGetGlobalInfo(kAudioFileGlobalInfo_TypesForExtension, sizeof name, &name, &size, types) && !size);
}

int main(void) {
    @autoreleasepool {
        folder = [NSTemporaryDirectory() stringByAppendingPathComponent:[@"bitten-files-" stringByAppendingString:NSUUID.UUID.UUIDString]];
        CHECK([NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL]);
        static const struct shape shapes[] = {{8000, 1, 8}, {44100, 2, 16}, {48000, 2, 24}, {96000, 2, 32}, {22050, 1, 32, YES}, {48000, 2, 64, YES}, {48000, 6, 16, NO, 0x3f}, {44100, 2, 24, NO, 3}};
        for (size_t i = 0; i < sizeof shapes / sizeof *shapes; i++) waves(shapes[i]);
        rates();

        NSData *cookie;
        NSArray<NSData *> *packets = encoded(&cookie);
        const int64_t all = (int64_t)packets.count * 1024;
        NSData *edited = movie(packets, cookie, (struct kind){"soun", "mp4a", 1, PRIMING}), *whole = movie(packets, cookie, (struct kind){"soun", "mp4a", 0, 0}), *adts = stream(packets);
        packets_of(edited, packets, cookie, kAudioFileM4AType, (AudioFilePacketTableInfo){FRAMES, PRIMING, (int32_t)(all - FRAMES - PRIMING)});
        packets_of(whole, packets, cookie, kAudioFileM4AType, (AudioFilePacketTableInfo){all, 0, 0});
        packets_of(adts, packets, nil, kAudioFileAAC_ADTSType, (AudioFilePacketTableInfo){all, 0, 0});
        decoded(edited, FRAMES, 0);
        decoded(whole, all, PRIMING);
        decoded(adts, all, PRIMING);
        decoded(movie(packets, cookie, (struct kind){"soun", "mp4a", 0, 0, " 00000000 00000400 00000240 0000000000005DC0 00000000 00000000"}), FRAMES, 0);
        damaged(packets, cookie);
        lent(edited);
        refused(packets, cookie, edited);
        kinds();
        [NSFileManager.defaultManager removeItemAtPath:folder error:NULL];
    }
    puts("audio file ok");
    return 0;
}
