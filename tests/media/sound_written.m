/* Files of noise that AudioFile, ExtAudioFile and AVAudioFile make: the samples are the ones that were
 * written, the file is whole after every write, and what cannot be written
 * leaves alone what was there. With `write FOLDER` it only makes files, each
 * beside its samples, for tests/loader/sound_files.py to decode. */
#import <AVFAudio/AVFAudio.h>
#include <AudioToolbox/AudioToolbox.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); exit(1); } } while (0)
#define GET(file, name, to) ({ UInt32 size_ = sizeof(to); OSStatus status_ = AudioFileGetProperty(file, name, &size_, &(to)); CHECK(status_ || size_ == sizeof(to)); status_; })
enum { FLOAT = kAudioFormatFlagIsFloat, SIGNED = kAudioFormatFlagIsSignedInteger, BIG = kAudioFormatFlagIsBigEndian, PACKED = kAudioFormatFlagIsPacked, PAGE = 4096 };

static uint32_t noise(void) {
    static uint32_t at = 0x2545f491;
    at ^= at << 13;
    at ^= at >> 17;
    return at ^= at << 5;
}
struct shape { UInt32 type; double rate; UInt32 channels, bits, flags; };
static AudioStreamBasicDescription format_of(struct shape is) {
    const UInt32 frame = is.channels * is.bits / 8;
    return (AudioStreamBasicDescription){is.rate, kAudioFormatLinearPCM, is.flags | PACKED, frame, 1, frame, is.channels, is.bits, 0};
}
/* Samples between -1 and 1 as they are in a file. */
static NSData *samples_of(struct shape is, UInt32 frames) {
    NSMutableData *all = [NSMutableData dataWithLength:frames * is.channels * is.bits / 8];
    const UInt32 size = is.bits / 8;
    uint8_t *to = all.mutableBytes;
    for (UInt32 i = 0; i < frames * is.channels; i++, to += size) {
        uint64_t v = noise() >> (is.bits < 32 ? 32 - is.bits : 0);
        const double real = (int32_t)noise() / 2147483648.0;
        const float small = (float)real;
        if (is.flags & FLOAT) memcpy(&v, is.bits == 64 ? (const void *)&real : &small, size);
        for (UInt32 b = 0; b < size; b++) to[is.flags & BIG ? size - 1 - b : b] = (uint8_t)(v >> 8 * b);
    }
    return all;
}
static const struct shape shapes[] = {
    {'WAVE', 44100, 1, 8, 0}, {'WAVE', 44100, 2, 16, SIGNED}, {'WAVE', 48000, 1, 24, SIGNED}, {'WAVE', 96000, 2, 24, SIGNED}, {'WAVE', 192000, 2, 32, SIGNED},
    {'WAVE', 48000, 2, 32, FLOAT}, {'WAVE', 22050, 1, 64, FLOAT}, {'WAVE', 48000, 6, 16, SIGNED}, {'WAVE', 48000, 8, 32, FLOAT}, {'WAVE', 8000, 3, 8, 0},
    {'AIFF', 11025, 1, 8, SIGNED | BIG}, {'AIFF', 44100, 2, 16, SIGNED | BIG}, {'AIFF', 22254.5454, 1, 24, SIGNED | BIG}, {'AIFF', 192000, 6, 32, SIGNED | BIG},
    {'AIFC', 8000, 3, 8, SIGNED | BIG}, {'AIFC', 44100, 2, 16, SIGNED}, {'AIFC', 48000, 1, 24, SIGNED | BIG}, {'AIFC', 48000, 2, 32, FLOAT | BIG}, {'AIFC', 96000, 1, 64, FLOAT | BIG},
    {'caff', 22050, 1, 8, SIGNED}, {'caff', 44100, 2, 16, SIGNED}, {'caff', 44100, 1, 16, SIGNED | BIG}, {'caff', 48000, 1, 24, SIGNED}, {'caff', 48000, 2, 24, SIGNED | BIG},
    {'caff', 11025.25, 6, 32, SIGNED}, {'caff', 48000, 2, 32, FLOAT}, {'caff', 48000, 8, 32, FLOAT | BIG}, {'caff', 96000, 3, 64, FLOAT},
};
enum { SHAPES = sizeof shapes / sizeof *shapes };

static NSString *folder;
static NSURL *place(void) {
    static int count;
    return [NSURL fileURLWithPath:[folder stringByAppendingPathComponent:[NSString stringWithFormat:@"%d", count++]]];
}
static AudioFileID made(NSURL *url, struct shape is, AudioFileFlags flags) {
    const AudioStreamBasicDescription f = format_of(is);
    AudioFileID file;
    CHECK(!AudioFileCreateWithURL((__bridge CFURLRef)url, is.type, &f, flags, &file) && file);
    return file;
}

/* ---- the file itself, byte by byte ---- */

static uint32_t little(const uint8_t *p, int bytes) {
    uint32_t n = 0;
    while (bytes--) n = n << 8 | p[bytes];
    return n;
}
/* Every chunk, one after another to the last byte, and what it says. */
static void wave_is(NSData *file, struct shape is, NSData *samples, UInt32 start, UInt32 mask) {
    const uint8_t *p = file.bytes;
    const UInt32 length = (UInt32)file.length, frame = is.channels * is.bits / 8, kind = is.flags & FLOAT ? 3 : 1;
    BOOL described = NO, counted = NO, heard = NO;
    CHECK(length >= 12 && !memcmp(p, "RIFF", 4) && little(p + 4, 4) == length - 8 && !memcmp(p + 8, "WAVE", 4));
    for (UInt32 at = 12; at < length;) {
        CHECK(!heard && length - at >= 8); /* the samples are last */
        const UInt32 n = little(p + at + 4, 4);
        const uint8_t *in = p + at + 8;
        CHECK(n <= length - at - 8);
        if (!memcmp(p + at, "fmt ", 4)) {
            const BOOL more = is.channels > 2 || mask;
            described = YES;
            CHECK(n == (more ? 40 : kind == 3 ? 18 : 16) && little(in, 2) == (more ? 0xfffe : kind) && little(in + 2, 2) == is.channels && little(in + 4, 4) == is.rate);
            CHECK(little(in + 8, 4) == is.rate * frame && little(in + 12, 2) == frame && little(in + 14, 2) == is.bits);
            if (more) CHECK(little(in + 16, 2) == 22 && little(in + 18, 2) == is.bits && little(in + 20, 4) == mask && little(in + 24, 2) == kind && !memcmp(in + 26, "\0\0\0\0\x10\0\x80\0\0\xaa\0\x38\x9b\x71", 14));
        } else if (!memcmp(p + at, "fact", 4)) {
            counted = YES;
            CHECK(n == 4 && little(in, 4) == samples.length / frame);
        } else if (!memcmp(p + at, "data", 4)) {
            heard = YES;
            CHECK(described && counted == (kind == 3) && n == samples.length && (!start || at + 8 == start) && !memcmp(in, samples.bytes, n) && (!(n & 1) || !in[n]));
        } else CHECK(!memcmp(p + at, "FLLR", 4));
        at += 8 + n + (n & 1);
        CHECK(at <= length);
    }
    CHECK(heard);
}
static uint64_t big(const uint8_t *p, int bytes) {
    uint64_t n = 0;
    while (bytes--) n = n << 8 | *p++;
    return n;
}
/* AIFF and CAF files, whose layout is `tag` and `bitmap`. */
static void other_is(NSData *file, struct shape is, NSData *samples, UInt32 start, UInt32 tag, UInt32 bitmap) {
    const uint8_t *p = file.bytes;
    const BOOL caf = is.type == 'caff', named = is.type == 'AIFC';
    const UInt32 length = (UInt32)file.length, frame = is.channels * is.bits / 8, head = caf ? 12 : 8;
    BOOL described = NO, heard = NO, said = NO, version = NO;
    if (caf) CHECK(length > 8 && !memcmp(p, "caff\0\1\0\0", 8));
    else CHECK(length > 12 && !memcmp(p, "FORM", 4) && big(p + 4, 4) == length - 8 && big(p + 8, 4) == is.type);
    for (UInt32 at = caf ? 8 : 12; at < length;) {
        CHECK(!heard && length - at >= head);
        const uint64_t n = big(p + at + 4, (int)head - 4);
        const uint8_t *in = p + at + head;
        CHECK(n <= length - at - head);
        if (!memcmp(p + at, "desc", 4)) {
            double rate;
            const uint64_t bits = big(in, 8);
            memcpy(&rate, &bits, 8);
            CHECK(caf && at == 8 && n == 32 && rate == is.rate && big(in + 8, 4) == 'lpcm' && big(in + 12, 4) == ((is.flags & FLOAT ? 1 : 0) | (is.flags & BIG ? 0 : 2)));
            CHECK(big(in + 16, 4) == frame && big(in + 20, 4) == 1 && big(in + 24, 4) == is.channels && big(in + 28, 4) == is.bits);
            described = YES;
        } else if (!memcmp(p + at, "COMM", 4)) {
            CHECK(!caf && n == (named ? 24 : 18) && big(in, 2) == is.channels && big(in + 2, 4) == samples.length / frame && big(in + 6, 2) == is.bits);
            CHECK(ldexp((double)big(in + 10, 8), (int)big(in + 8, 2) - 16383 - 63) == is.rate);
            if (named) CHECK(big(in + 18, 4) == (is.flags & FLOAT ? is.bits == 32 ? 'fl32' : 'fl64' : is.flags & BIG ? 'NONE' : 'sowt') && !in[22]);
            described = YES;
        } else if (!memcmp(p + at, "FVER", 4)) {
            CHECK(named && n == 4 && big(in, 4) == 0xa2805140);
            version = YES;
        } else if (!memcmp(p + at, caf ? "chan" : "CHAN", 4)) {
            CHECK(n == 12 && big(in, 4) == tag && big(in + 4, 4) == bitmap && !big(in + 8, 4));
            said = YES;
        } else if (!memcmp(p + at, caf ? "data" : "SSND", 4)) {
            const UInt32 own = caf ? 4 : 8;
            CHECK(described && !big(in, (int)own) && n == samples.length + own && (!start || at + head + own == start) && !memcmp(in + own, samples.bytes, samples.length));
            heard = YES;
        } else CHECK(!memcmp(p + at, caf ? "free" : "FLLR", 4));
        at += head + n + (caf ? 0 : n & 1);
        CHECK(at <= length);
    }
    CHECK(heard && version == named && said == (tag != 0));
}
static void file_is(NSURL *url, struct shape is, NSData *samples, UInt32 start) {
    NSData *file = [NSData dataWithContentsOfURL:url];
    if (is.type == 'WAVE') wave_is(file, is, samples, start, 0);
    else other_is(file, is, samples, start, is.type == 'caff' && is.channels > 2 ? 0xffff0000 | is.channels : 0, 0);
    AudioFileID reader; /* and as it is read here */
    AudioStreamBasicDescription f = format_of(is), said;
    int64_t bytes;
    CHECK(!AudioFileOpenURL((__bridge CFURLRef)url, kAudioFileReadPermission, 0, &reader));
    CHECK(!GET(reader, kAudioFilePropertyDataFormat, said) && !memcmp(&said, &f, sizeof f) && !GET(reader, kAudioFilePropertyAudioDataByteCount, bytes) && bytes == (int64_t)samples.length);
    AudioFileClose(reader);
}

/* ---- writing ---- */

/* In pieces of all sizes, some of them over what is there, by the packet and by the byte. */
static void writes(struct shape is, AudioFileFlags flags) {
    enum { COUNT = 5001 };
    NSURL *url = place();
    NSData *samples = samples_of(is, COUNT);
    const uint8_t *from = samples.bytes;
    const UInt32 frame = is.channels * is.bits / 8, start = flags & kAudioFileFlags_DontPageAlignAudioData ? 0 : PAGE;
    AudioFileID file = made(url, is, flags);
    int64_t packets = -1, offset = 0;
    UInt32 number = 9, size;
    AudioStreamBasicDescription f = format_of(is), said;
    CHECK(!GET(file, kAudioFilePropertyAudioDataPacketCount, packets) && !packets && !GET(file, kAudioFilePropertyDataFormat, said) && !memcmp(&f, &said, sizeof f));
    CHECK(!GET(file, kAudioFilePropertyFileFormat, number) && number == is.type && !GET(file, kAudioFilePropertyMaximumPacketSize, number) && number == frame);
    CHECK(!GET(file, kAudioFilePropertyDataOffset, offset) && (!start || offset == start));
    file_is(url, is, [NSData data], start);
    for (UInt32 at = 0; at < COUNT;) {
        const UInt32 back = noise() % 3 ? 0 : MIN(at, noise() % 50), first = at - back;
        UInt32 n = MIN(COUNT - first, back + noise() % 600);
        const UInt32 asked = n;
        if (noise() & 1) CHECK(!AudioFileWritePackets(file, false, n * frame, NULL, first, &n, from + first * frame) && n == asked);
        else {
            size = n * frame;
            CHECK(!AudioFileWriteBytes(file, false, first * frame, &size, from + first * frame) && size == asked * frame);
        }
        at = first + n;
        CHECK(!GET(file, kAudioFilePropertyAudioDataPacketCount, packets) && packets == at);
        if (!(noise() % 4)) file_is(url, is, [samples subdataWithRange:NSMakeRange(0, at * frame)], start); /* others can read it already */
    }
    uint8_t some[64 * 100];
    number = 100; /* and so can its writer */
    size = sizeof some;
    CHECK(!AudioFileReadPacketData(file, false, &size, NULL, 77, &number, some) && number == 100 && size == 100 * frame && !memcmp(some, from + 77 * frame, size));
    CHECK(!AudioFileOptimize(file) && !AudioFileClose(file));
    file_is(url, is, samples, start);

    AVAudioFile *whole = [[AVAudioFile alloc] initForReading:url error:NULL];
    CHECK(whole.length == COUNT && whole.fileFormat.channelCount == is.channels);
}
/* More of a file that was there. */
static void continues(struct shape is) {
    NSURL *url = place();
    NSData *samples = samples_of(is, 900);
    const uint8_t *from = samples.bytes;
    const UInt32 frame = is.channels * is.bits / 8;
    UInt32 n = 301;
    AudioFileID file = made(url, is, 0);
    CHECK(!AudioFileWritePackets(file, false, n * frame, NULL, 0, &n, from) && !AudioFileClose(file));
    CHECK(!AudioFileOpenURL((__bridge CFURLRef)url, kAudioFileReadWritePermission, 0, &file));
    n = 602;
    CHECK(!AudioFileWritePackets(file, false, n * frame, NULL, 298, &n, from + 298 * frame) && n == 602 && !AudioFileClose(file));
    file_is(url, is, samples, PAGE);

    /* What comes after the samples stays there. */
    NSMutableData *longer = [NSMutableData dataWithContentsOfURL:url];
    if (is.type == 'WAVE') [longer appendBytes:"note\2\0\0\0hi" length:10];
    else if (is.type == 'caff') [longer appendBytes:"note\0\0\0\0\0\0\0\2hi" length:14];
    else [longer appendBytes:"NOTE\0\0\0\2hi" length:10];
    const uint32_t size = is.type == 'WAVE' ? (uint32_t)longer.length - 8 : __builtin_bswap32((uint32_t)longer.length - 8);
    if (is.type != 'caff') memcpy((uint8_t *)longer.mutableBytes + 4, &size, 4);
    CHECK([longer writeToURL:url atomically:NO] && !AudioFileOpenURL((__bridge CFURLRef)url, kAudioFileReadWritePermission, 0, &file));
    n = 10;
    CHECK(AudioFileWritePackets(file, false, n * frame, NULL, 895, &n, from) == kAudioFileOperationNotSupportedError && !n);
    n = 10;
    CHECK(!AudioFileWritePackets(file, false, n * frame, NULL, 890, &n, from) && n == 10 && !AudioFileClose(file));
    memcpy((uint8_t *)longer.mutableBytes + PAGE + 890 * frame, from, 10 * frame);
    CHECK([[NSData dataWithContentsOfURL:url] isEqual:longer]);
}
static void layouts(void) {
    enum { L = 1, R, C, LFE, Ls, Rs };
    static const struct { UInt32 channels; UInt32 said[18]; int words; UInt32 mask; OSStatus status; } known[] = {
        {2, {101 << 16 | 2}, 3, 0, 0}, {1, {100 << 16 | 1}, 3, 0, 0}, {6, {121 << 16 | 6}, 3, 0x3f, 0}, {4, {1 << 16, 0x33}, 3, 0x33, 0}, {2, {1 << 16, 0x30}, 3, 0x30, 0},
        {3, {0, 0, 3, L, 0, 0, 0, 0, R, 0, 0, 0, 0, LFE}, 18, 0xb, 0}, {5, {147 << 16 | 5} /* in no place */, 3, 0, 0},
        /* an order that WAVE does not have, other sound, and too little */
        {6, {124 << 16 | 6}, 3, 0, kAudioFileUnsupportedDataFormatError}, {2, {121 << 16 | 6}, 3, 0, kAudioFileUnsupportedDataFormatError}, {2, {101 << 16 | 2}, 2, 0, -50},
    };
    for (size_t i = 0; i < 3 * sizeof known / sizeof *known; i++) {
        const int j = (int)(i / 3), when = i % 3; /* before the samples, after them, and where there is no room */
        const struct shape is = {'WAVE', 48000, known[j].channels, 16, SIGNED};
        NSData *samples = samples_of(is, 100);
        NSURL *url = place();
        AudioFileID file = made(url, is, when == 2 ? kAudioFileFlags_DontPageAlignAudioData : 0);
        UInt32 n = 100, got[8] = {0};
        if (when) CHECK(!AudioFileWritePackets(file, false, (UInt32)samples.length, NULL, 0, &n, samples.bytes));
        const OSStatus status = AudioFileSetProperty(file, kAudioFilePropertyChannelLayout, (UInt32)known[j].words * 4, known[j].said);
        if (when == 2 && known[j].mask && is.channels <= 2) CHECK(status == kAudioFileOperationNotSupportedError);
        else CHECK(status == known[j].status);
        if (!when) CHECK(!AudioFileWritePackets(file, false, (UInt32)samples.length, NULL, 0, &n, samples.bytes));
        const UInt32 mask = status ? 0 : known[j].mask;
        CHECK((mask ? !GET(file, kAudioFilePropertyChannelLayout, got) : GET(file, kAudioFilePropertyChannelLayout, got)) && got[1] == mask && !AudioFileClose(file));
        wave_is([NSData dataWithContentsOfURL:url], is, samples, when == 2 ? 0 : PAGE, mask);
    }
}

/* AIFF and CAF files have an order for every one that has a name. */
static void named_layouts(void) {
    enum { L = 1, R, C, LFE };
    static const struct { UInt32 channels, said[18]; int words; UInt32 tag, bitmap; OSStatus status; } known[] = {
        {2, {101 << 16 | 2}, 3, 101 << 16 | 2, 0, 0}, {6, {124 << 16 | 6}, 3, 124 << 16 | 6, 0, 0}, {4, {1 << 16, 0x33}, 3, 108 << 16 | 4, 0, 0}, {5, {147 << 16 | 5}, 3, 147 << 16 | 5, 0, 0},
        {3, {0, 0, 3, L, 0, 0, 0, 0, R, 0, 0, 0, 0, LFE}, 18, 1 << 16, 0xb, 0}, {3, {0, 0, 3, L, 0, 0, 0, 0, L, 0, 0, 0, 0, R}, 18, 0, 0, kAudioFileUnsupportedDataFormatError},
        {2, {121 << 16 | 6}, 3, 0, 0, kAudioFileUnsupportedDataFormatError},
    };
    static const UInt32 types[] = {'AIFF', 'AIFC', 'caff'};
    for (size_t i = 0; i < 3 * sizeof known / sizeof *known; i++) {
        const size_t j = i / 3;
        const struct shape is = {types[i % 3], 48000, known[j].channels, 16, SIGNED | BIG};
        NSData *samples = samples_of(is, 100);
        NSURL *url = place();
        AudioFileID file = made(url, is, 0);
        UInt32 n = 100, got[8] = {0};
        CHECK(!AudioFileWritePackets(file, false, (UInt32)samples.length, NULL, 0, &n, samples.bytes));
        CHECK(AudioFileSetProperty(file, kAudioFilePropertyChannelLayout, (UInt32)known[j].words * 4, known[j].said) == known[j].status);
        const UInt32 tag = known[j].status && is.type == 'caff' && is.channels > 2 ? 0xffff0000 | is.channels : known[j].tag;
        CHECK((tag ? !GET(file, kAudioFilePropertyChannelLayout, got) : GET(file, kAudioFilePropertyChannelLayout, got)) && got[0] == tag && got[1] == known[j].bitmap && !AudioFileClose(file));
        other_is([NSData dataWithContentsOfURL:url], is, samples, PAGE, tag, known[j].bitmap);
    }
}

/* ---- from other samples, through ExtAudioFile and AVAudioFile ---- */

/* The samples of a file as numbers that hold each of them exactly. */
static NSData *numbers(struct shape is, NSData *samples) {
    const UInt32 size = is.bits / 8, count = (UInt32)samples.length / size;
    NSMutableData *all = [NSMutableData dataWithLength:count * 8];
    const uint8_t *p = samples.bytes;
    double *to = all.mutableBytes;
    for (UInt32 i = 0; i < count; i++, p += size) {
        uint64_t v = 0;
        for (UInt32 b = 0; b < size; b++) v |= (uint64_t)p[is.flags & BIG ? size - 1 - b : b] << 8 * b;
        if (is.flags & FLOAT && is.bits == 64) memcpy(&to[i], &v, 8);
        else if (is.flags & FLOAT) {
            float f;
            memcpy(&f, &v, 4);
            to[i] = f;
        } else to[i] = (int32_t)(((uint32_t)v << (32 - is.bits)) ^ (is.flags & SIGNED ? 0 : 0x80000000)) / 2147483648.0;
    }
    return all;
}
/* Buffers for frames of a format, filled from numbers; to be freed. */
static AudioBufferList *buffers(AudioStreamBasicDescription f, const double *from, UInt32 frames) {
    const BOOL apart = f.mFormatFlags & kAudioFormatFlagIsNonInterleaved;
    const UInt32 count = apart ? f.mChannelsPerFrame : 1, wide = apart ? 1 : f.mChannelsPerFrame;
    AudioBufferList *list = calloc(1, sizeof *list + count * sizeof(AudioBuffer) + (size_t)frames * f.mChannelsPerFrame * 8);
    uint8_t *at = (uint8_t *)&list->mBuffers[count];
    list->mNumberBuffers = count;
    for (UInt32 b = 0; b < count; b++) {
        list->mBuffers[b] = (AudioBuffer){wide, frames * f.mBytesPerFrame, at};
        for (UInt32 i = 0; i < frames * wide; i++, at += f.mBitsPerChannel / 8) {
            const double v = apart ? from[i * f.mChannelsPerFrame + b] : from[i];
            const float small = (float)v;
            const int32_t whole = (int32_t)(v * 2147483648.0);
            memcpy(at, f.mFormatFlags & FLOAT ? f.mBitsPerChannel == 64 ? (const void *)&v : &small : &whole, f.mBitsPerChannel / 8);
        }
    }
    return list;
}
static AudioStreamBasicDescription plain(double rate, UInt32 channels, UInt32 bits, BOOL real, BOOL apart) {
    const UInt32 frame = bits / 8 * (apart ? 1 : channels);
    return (AudioStreamBasicDescription){rate, kAudioFormatLinearPCM, (real ? FLOAT : SIGNED) | PACKED | (apart ? kAudioFormatFlagIsNonInterleaved : 0), frame, 1, frame, channels, bits, 0};
}
static OSStatus client(ExtAudioFileRef file, AudioStreamBasicDescription f) { return ExtAudioFileSetProperty(file, kExtAudioFileProperty_ClientDataFormat, sizeof f, &f); }
static int64_t told(ExtAudioFileRef file) {
    int64_t at = -1, length = -2;
    UInt32 size = sizeof length;
    CHECK(!ExtAudioFileTell(file, &at) && !ExtAudioFileGetProperty(file, kExtAudioFileProperty_FileLengthFrames, &size, &length) && at == length);
    return at;
}
static void in_pieces(ExtAudioFileRef file, AudioStreamBasicDescription f, const double *from, UInt32 frames, UInt32 most) {
    for (UInt32 at = 0, n; at < frames; at += n) {
        n = MIN(frames - at, 1 + noise() % most);
        AudioBufferList *list = buffers(f, from + at * f.mChannelsPerFrame, n);
        CHECK(!(noise() & 1 ? ExtAudioFileWrite : ExtAudioFileWriteAsync)(file, n, list));
        free(list);
    }
}
static void converted(struct shape is) {
    enum { COUNT = 20011 };
    const AudioStreamBasicDescription f = format_of(is);
    NSData *samples = samples_of(is, COUNT), *values = numbers(is, samples);
    const BOOL real = is.flags & FLOAT;
    for (int i = 0; i < 6; i++) {
        AudioStreamBasicDescription from = plain(is.rate, is.channels, i < 2 ? 64 : 32, i < 4, i & 1);
        if ((i >= 2 && is.bits == 64) || (i / 2 == 1 && !real && is.bits == 32) || (i / 2 == 2 && real)) continue; /* which cannot hold them */
        NSURL *url = place();
        ExtAudioFileRef file;
        CHECK(!ExtAudioFileCreateWithURL((__bridge CFURLRef)url, is.type, &f, NULL, 0, &file) && !client(file, from) && !told(file) && !ExtAudioFileWriteAsync(file, 0, NULL));
        in_pieces(file, from, values.bytes, COUNT / 2, i ? 3000 : 20000);
        CHECK(told(file) == COUNT / 2);
        file_is(url, is, [samples subdataWithRange:NSMakeRange(0, COUNT / 2 * f.mBytesPerFrame)], PAGE);
        from = plain(is.rate, is.channels, 64, YES, !(i & 1)); /* another in the middle */
        CHECK(!client(file, from));
        in_pieces(file, from, (const double *)values.bytes + COUNT / 2 * is.channels, COUNT - COUNT / 2, 3000);
        CHECK(told(file) == COUNT && !ExtAudioFileDispose(file));
        file_is(url, is, samples, PAGE);
    }
    NSURL *url = place(); /* as it is */
    ExtAudioFileRef file;
    AudioBufferList list = {1, {{is.channels, (UInt32)samples.length, (void *)samples.bytes}}};
    CHECK(!ExtAudioFileCreateWithURL((__bridge CFURLRef)url, is.type, &f, NULL, 0, &file) && !ExtAudioFileWrite(file, COUNT, &list) && told(file) == COUNT && !ExtAudioFileDispose(file));
    file_is(url, is, samples, PAGE);
}
/* Another rate: a line stays one across the pieces, to its end. */
static void rates(void) {
    enum { COUNT = 9001 };
    static const double to[] = {16000, 48000, 11025, 44100, 4000};
    double *line = malloc(COUNT * 8);
    for (int i = 0; i < COUNT; i++) line[i] = i / 16384.0;
    for (int i = 0; i < 5; i++) {
        const AudioStreamBasicDescription from = plain(8000, 1, 64, YES, NO), f = plain(to[i], 1, 64, YES, NO);
        NSURL *url = place();
        ExtAudioFileRef file;
        CHECK(!ExtAudioFileCreateWithURL((__bridge CFURLRef)url, 'WAVE', &f, NULL, 0, &file) && !client(file, from));
        in_pieces(file, from, line, COUNT, i & 1 ? 700 : 9);
        CHECK(!ExtAudioFileDispose(file));
        NSData *made = [NSData dataWithContentsOfURL:url];
        const UInt32 frames = (UInt32)ceil(COUNT * to[i] / 8000 - 1e-6);
        CHECK(made.length == PAGE + frames * 8);
        for (UInt32 k = 0; k < frames; k++) CHECK(fabs(((const double *)((const uint8_t *)made.bytes + PAGE))[k] - MIN(k * 8000 / to[i], COUNT - 1) / 16384) < 1e-9);
    }
    free(line);
}
static void ordered(void) { /* the program's channels, found by name in the file's */
    enum { L = 1, R, C, LFE, Ls, Rs };
    static const UInt32 theirs[3] = {124 << 16 | 6} /* C L R Ls Rs LFE */, files[3] = {121 << 16 | 6, 0, 0xffffffff /* which means nothing beside a tag */}, wrong[3] = {101 << 16 | 2};
    static const int from[6] = {1, 2, 0, 5, 3, 4};
    const struct shape is = {'WAVE', 48000, 6, 32, FLOAT};
    const AudioStreamBasicDescription f = format_of(is), floats = plain(48000, 6, 32, YES, YES);
    NSData *samples = samples_of(is, 500), *values = numbers(is, samples);
    NSMutableData *moved = [samples mutableCopy];
    for (int i = 0; i < 500 * 6; i++) ((uint32_t *)moved.mutableBytes)[i] = ((const uint32_t *)samples.bytes)[i / 6 * 6 + from[i % 6]];
    NSURL *url = place();
    ExtAudioFileRef file;
    CHECK(!ExtAudioFileCreateWithURL((__bridge CFURLRef)url, 'WAVE', &f, (const AudioChannelLayout *)files, 0, &file) && !client(file, floats));
    CHECK(ExtAudioFileSetProperty(file, kExtAudioFileProperty_ClientChannelLayout, 12, wrong) == kExtAudioFileError_InvalidChannelMap);
    CHECK(!ExtAudioFileSetProperty(file, kExtAudioFileProperty_ClientChannelLayout, 12, theirs));
    in_pieces(file, floats, values.bytes, 500, 100);
    CHECK(!ExtAudioFileDispose(file));
    wave_is([NSData dataWithContentsOfURL:url], is, moved, PAGE, 0x3f);
    NSData *before = [NSData dataWithContentsOfURL:url]; /* an order that the file cannot say does not cost what is there */
    CHECK(ExtAudioFileCreateWithURL((__bridge CFURLRef)url, 'WAVE', &f, (const AudioChannelLayout *)theirs, kAudioFileFlags_EraseFile, &file) == kAudioFileUnsupportedDataFormatError && !file);
    CHECK([[NSData dataWithContentsOfURL:url] isEqual:before]);
}
static void out_of_order(void) {
    const struct shape is = {'WAVE', 44100, 2, 16, SIGNED};
    const AudioStreamBasicDescription coded = {.mSampleRate = 44100, .mFormatID = kAudioFormatMPEG4AAC, .mFramesPerPacket = 1024, .mChannelsPerFrame = 2};
    NSData *samples = samples_of(is, 200);
    NSURL *url = place();
    ExtAudioFileRef writer;
    AudioFileID file = made(url, is, 0);
    const AudioBufferList *none = NULL;
    UInt32 n = 100;
    CHECK(!AudioFileWritePackets(file, false, 400, NULL, 0, &n, samples.bytes) && !ExtAudioFileWrapAudioFileID(file, true, &writer) && told(writer) == 100);
    AudioBufferList list = {1, {{2, 400, (uint8_t *)samples.bytes + 400}}};
    CHECK(ExtAudioFileRead(writer, &n, &list) == kExtAudioFileError_InvalidOperationOrder && !n && ExtAudioFileSeek(writer, 0) == kExtAudioFileError_InvalidOperationOrder);
    CHECK(client(writer, coded) == kExtAudioFileError_NonPCMClientFormat && ExtAudioFileWrite(writer, 101, &list) == -50 && ExtAudioFileWrite(writer, 1, none) == -50);
    list.mNumberBuffers = 2;
    CHECK(ExtAudioFileWrite(writer, 100, &list) == -50 && told(writer) == 100);
    list.mNumberBuffers = 1;
    CHECK(!ExtAudioFileWrite(writer, 100, &list) && !ExtAudioFileDispose(writer) && !AudioFileClose(file)); /* it was still ours */
    file_is(url, is, samples, PAGE);
    CHECK(!ExtAudioFileOpenURL((__bridge CFURLRef)url, &writer) && ExtAudioFileWrite(writer, 100, &list) == kExtAudioFileError_InvalidOperationOrder && !ExtAudioFileDispose(writer));
}
static AVAudioPCMBuffer *buffer_of(AVAudioFormat *format, const double *from, UInt32 frames) {
    AVAudioPCMBuffer *made = [[AVAudioPCMBuffer alloc] initWithPCMFormat:format frameCapacity:frames + 7];
    AudioBufferList *list = buffers(*format.streamDescription, from, frames);
    made.frameLength = frames;
    for (UInt32 b = 0; b < list->mNumberBuffers; b++) memcpy(made.mutableAudioBufferList->mBuffers[b].mData, list->mBuffers[b].mData, list->mBuffers[b].mDataByteSize);
    free(list);
    return made;
}
static NSString *extension_of(UInt32 type) { return type == 'WAVE' ? @"wav" : type == 'caff' ? @"caf" : type == 'AIFF' ? @"aiff" : @"aifc"; }
static NSDictionary *settings_of(struct shape is) {
    return @{AVFormatIDKey : @(kAudioFormatLinearPCM), AVSampleRateKey : @(is.rate), AVNumberOfChannelsKey : @(is.channels), AVLinearPCMBitDepthKey : @(is.bits),
             AVLinearPCMIsFloatKey : @((is.flags & FLOAT) != 0), AVLinearPCMIsBigEndianKey : @((is.flags & BIG) != 0), AVLinearPCMIsNonInterleaved : @NO};
}
static void av(struct shape is) {
    enum { COUNT = 4000 };
    __attribute__((objc_precise_lifetime)) NSData *samples = samples_of(is, COUNT), *held = numbers(is, samples);
    const double *values = held.bytes;
    for (int i = 0; i < 4; i++) {
        const AVAudioCommonFormat common = i & 1 ? AVAudioPCMFormatFloat64 : is.flags & FLOAT || is.bits < 32 ? AVAudioPCMFormatFloat32 : AVAudioPCMFormatInt32;
        if (common == AVAudioPCMFormatFloat32 && is.bits == 64) continue;
        NSURL *url = [place() URLByAppendingPathExtension:extension_of(is.type)];
        CHECK([[NSMutableData dataWithLength:100000] writeToURL:url atomically:NO]); /* which it writes over */
        NSError *error = nil;
        AVAudioFile *file = [[AVAudioFile alloc] initForWriting:url settings:settings_of(is) commonFormat:common interleaved:i / 2 error:&error];
        const AudioStreamBasicDescription f = format_of(is);
        if (!file) printf("%s\n", error.description.UTF8String);
        CHECK(file && !error && file.isOpen && !file.length && !memcmp(file.fileFormat.streamDescription, &f, sizeof f) && file.processingFormat.commonFormat == common && file.processingFormat.interleaved == i / 2);
        CHECK([file writeFromBuffer:buffer_of(file.processingFormat, values, 1500) error:&error] && file.length == 1500 && file.framePosition == 1500);
        CHECK([file writeFromBuffer:buffer_of(file.processingFormat, values, 0) error:&error] && file.length == 1500);
        file_is(url, is, [samples subdataWithRange:NSMakeRange(0, 1500 * f.mBytesPerFrame)], PAGE);
        AVAudioFormat *other = [[AVAudioFormat alloc] initWithCommonFormat:AVAudioPCMFormatInt16 sampleRate:is.rate channels:is.channels interleaved:NO];
        CHECK(![file writeFromBuffer:buffer_of(other, values, 10) error:&error] && error.code == -50 && file.length == 1500);
        CHECK([file writeFromBuffer:buffer_of(file.processingFormat, values + 1500 * is.channels, COUNT - 1500) error:NULL] && file.length == COUNT);
        if (i & 1) [file close];
        CHECK(file.isOpen == !(i & 1));
        file = nil;
        file_is(url, is, samples, PAGE);
        AVAudioFile *reader = [[AVAudioFile alloc] initForReading:url commonFormat:common interleaved:i / 2 error:NULL];
        AVAudioPCMBuffer *back = [[AVAudioPCMBuffer alloc] initWithPCMFormat:reader.processingFormat frameCapacity:COUNT], *want = buffer_of(reader.processingFormat, values, COUNT);
        CHECK([reader readIntoBuffer:back error:NULL] && back.frameLength == COUNT && ![reader writeFromBuffer:back error:&error] && error.code == kExtAudioFileError_InvalidOperationOrder);
        for (UInt32 b = 0; b < back.audioBufferList->mNumberBuffers; b++)
            CHECK(!memcmp(back.audioBufferList->mBuffers[b].mData, want.audioBufferList->mBuffers[b].mData, back.audioBufferList->mBuffers[b].mDataByteSize));
    }
}
static void av_settings(void) {
    AVAudioFormat *tap = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:48000 channels:2]; /* its channels are apart, as in no file */
    NSURL *url = [place() URLByAppendingPathExtension:@"WAV"], *none = [place() URLByAppendingPathExtension:@"sound"];
    AVAudioFile *file = [[AVAudioFile alloc] initForWriting:url settings:tap.settings error:NULL];
    CHECK(file.fileFormat.commonFormat == AVAudioPCMFormatFloat32 && file.fileFormat.interleaved && [file.processingFormat isEqual:tap]);
    NSMutableDictionary *said = [settings_of((struct shape){'WAVE', 44100, 2, 24, SIGNED | BIG}) mutableCopy];
    file = [[AVAudioFile alloc] initForWriting:url settings:said error:NULL]; /* WAVE has them in its own order */
    CHECK(file.fileFormat.streamDescription->mBitsPerChannel == 24 && file.fileFormat.streamDescription->mFormatFlags == (SIGNED | PACKED));
    NSError *error = nil;
    CHECK(![[AVAudioFile alloc] initForWriting:none settings:said error:&error] && error.code == kAudioFileUnsupportedFileTypeError && ![none checkResourceIsReachableAndReturnError:NULL]);
    NSURL *aif = [place() URLByAppendingPathExtension:@"aif"]; /* two types have it, and one of them holds floats */
    file = [[AVAudioFile alloc] initForWriting:aif settings:said error:NULL];
    CHECK(file.fileFormat.streamDescription->mFormatFlags == (SIGNED | BIG | PACKED) && little((const uint8_t *)[NSData dataWithContentsOfURL:aif].bytes + 8, 4) == __builtin_bswap32('AIFF'));
    file = [[AVAudioFile alloc] initForWriting:aif settings:tap.settings error:NULL];
    CHECK(file.fileFormat.streamDescription->mFormatFlags == (FLOAT | BIG | PACKED) && little((const uint8_t *)[NSData dataWithContentsOfURL:aif].bytes + 8, 4) == __builtin_bswap32('AIFC'));
    said[AVAudioFileTypeKey] = @(kAudioFileWAVEType);
    CHECK([[AVAudioFile alloc] initForWriting:none settings:said error:NULL] && [none checkResourceIsReachableAndReturnError:NULL]);
    NSData *before = [NSData dataWithContentsOfURL:url];
    [said removeObjectForKey:AVAudioFileTypeKey];
    for (int i = 0; i < 4; i++) {
        NSMutableDictionary *bad = [said mutableCopy];
        if (i == 0) bad[AVFormatIDKey] = @(kAudioFormatMPEG4AAC);
        if (i == 1) bad[AVLinearPCMBitDepthKey] = @12;
        if (i == 2) [bad removeObjectForKey:AVSampleRateKey];
        CHECK(![[AVAudioFile alloc] initForWriting:url settings:bad commonFormat:i == 3 ? AVAudioOtherFormat : AVAudioPCMFormatFloat32 interleaved:NO error:&error] && error.code == kAudioFileUnsupportedDataFormatError);
        CHECK([[NSData dataWithContentsOfURL:url] isEqual:before]);
    }
}

/* ---- files that are the program's own ---- */

struct held { uint8_t *bytes; int64_t size, room; BOOL forgets; };
static OSStatus lend(void *context, int64_t at, UInt32 asked, void *to, UInt32 *got) {
    struct held *h = context;
    *got = at < h->size ? (UInt32)MIN(MIN(asked, 100), h->size - at) : 0; /* in dribs */
    memcpy(to, h->bytes + at, *got);
    return 0;
}
static OSStatus take(void *context, int64_t at, UInt32 asked, const void *from, UInt32 *done) {
    struct held *h = context;
    CHECK(at <= h->size); /* no holes */
    *done = h->forgets ? asked : MIN(asked, 100);
    if (at + *done > h->room) *done = at < h->room ? (UInt32)(h->room - at) : 0;
    if (!h->forgets) memcpy(h->bytes + at, from, *done);
    h->size = MAX(h->size, at + *done);
    return *done ? 0 : -1234;
}
static int64_t size_of(void *context) { return ((struct held *)context)->size; }
static OSStatus set_size(void *context, int64_t size) {
    ((struct held *)context)->size = size;
    return 0;
}
static void kept(void) {
    const struct shape is = {'WAVE', 44100, 2, 16, SIGNED};
    const AudioStreamBasicDescription f = format_of(is);
    NSData *samples = samples_of(is, 1000);
    NSMutableData *memory = [NSMutableData dataWithLength:10000];
    struct held h = {memory.mutableBytes, 5, 10000, NO};
    AudioFileID file;
    UInt32 n = 1000;
    CHECK(!AudioFileInitializeWithCallbacks(&h, lend, take, size_of, set_size, 'WAVE', &f, 0, &file) && h.size == PAGE);
    CHECK(!AudioFileWritePackets(file, false, 4000, NULL, 0, &n, samples.bytes) && n == 1000 && !AudioFileClose(file) && h.size == PAGE + 4000);
    wave_is([NSData dataWithBytes:h.bytes length:(NSUInteger)h.size], is, samples, PAGE, 0);

    CHECK(!AudioFileOpenWithCallbacks(&h, lend, take, size_of, set_size, 0, &file)); /* more, until there is no room */
    n = 1000;
    h.room = PAGE + 5002;
    CHECK(AudioFileWritePackets(file, false, 4000, NULL, 1000, &n, samples.bytes) == -1234 && n == 250 && AudioFileClose(file) == 0);
    int64_t packets;
    CHECK(!AudioFileOpenWithCallbacks(&h, lend, NULL, size_of, NULL, 0, &file) && !GET(file, kAudioFilePropertyAudioDataPacketCount, packets) && packets == 1250);
    n = 1;
    CHECK(AudioFileWritePackets(file, false, 4, NULL, 0, &n, samples.bytes) == kAudioFilePermissionsError && !n && !AudioFileClose(file));

    /* The sizes in a WAVE file end at 4 GB, and so does the file. */
    h = (struct held){memory.mutableBytes, 0, INT64_MAX, NO};
    CHECK(!AudioFileInitializeWithCallbacks(&h, lend, take, size_of, set_size, 'WAVE', &f, 0, &file));
    h.forgets = YES;
    n = 1u << 29;
    CHECK(!AudioFileWritePackets(file, false, 1u << 31, NULL, 0, &n, samples.bytes) && n == 1u << 29);
    CHECK(AudioFileWritePackets(file, false, 1u << 31, NULL, 1u << 29, &n, samples.bytes) == kAudioFilePositionError && !n);
    n = (1u << 29) - PAGE / 4;
    CHECK(!AudioFileWritePackets(file, false, n * 4, NULL, 1u << 29, &n, samples.bytes) && h.size == 1ll << 32);
    n = 2;
    CHECK(AudioFileWritePackets(file, false, 8, NULL, (1u << 30) - PAGE / 4, &n, samples.bytes) == kAudioFilePositionError && !AudioFileClose(file));
}

/* A CAF file goes on past 4 GB, and one that is not finished has all that is there. */
static void long_ones(void) {
    const struct shape is = {'caff', 44100, 2, 16, SIGNED};
    const AudioStreamBasicDescription f = format_of(is);
    NSData *samples = samples_of(is, 100);
    NSMutableData *memory = [NSMutableData dataWithLength:10000];
    struct held h = {memory.mutableBytes, 0, INT64_MAX, NO};
    AudioFileID file, reader;
    UInt32 n = 100, number = 1;
    int64_t packets;
    CHECK(!AudioFileInitializeWithCallbacks(&h, lend, take, size_of, set_size, 'caff', &f, 0, &file) && !AudioFileSetProperty(file, kAudioFilePropertyDeferSizeUpdates, 4, &number));
    memset(h.bytes + PAGE - 12, 0xff, 8);
    CHECK(!AudioFileWritePackets(file, false, 400, NULL, 0, &n, samples.bytes) && big(h.bytes + PAGE - 12, 8) == UINT64_MAX);
    CHECK(!AudioFileOpenWithCallbacks(&h, lend, NULL, size_of, NULL, 0, &reader) && !GET(reader, kAudioFilePropertyAudioDataPacketCount, packets) && packets == 100 && !AudioFileClose(reader));
    h.forgets = YES;
    for (int i = 0; i < 3; i++) {
        n = 1u << 29;
        CHECK(!AudioFileWritePackets(file, false, 1u << 31, NULL, 100 + (int64_t)i * n, &n, samples.bytes) && n == 1u << 29);
    }
    h.forgets = NO;
    CHECK(!AudioFileClose(file) && h.size == PAGE + 400 + (3ll << 31) && big(h.bytes + PAGE - 12, 8) == 404 + (3ull << 31));
}

/* ---- what is not written ---- */

static OSStatus creates(NSURL *url, UInt32 type, AudioStreamBasicDescription f, AudioFileFlags flags) {
    AudioFileID file = (AudioFileID)1;
    const OSStatus status = AudioFileCreateWithURL((__bridge CFURLRef)url, type, &f, flags, &file);
    CHECK(!file == !!status);
    if (file) AudioFileClose(file);
    return status;
}
static void refused(void) {
    const struct shape is = {'WAVE', 44100, 2, 16, SIGNED};
    const AudioStreamBasicDescription good = format_of(is);
    NSData *text = [@"Something else that is dear to someone." dataUsingEncoding:NSUTF8StringEncoding];
    NSURL *url = place(), *link = place();
    CHECK([text writeToURL:url atomically:NO]);
#define KEPT() CHECK([[NSData dataWithContentsOfURL:url] isEqual:text])
    CHECK(creates(url, 'WAVE', good, 0) == kAudioFilePermissionsError);
    KEPT();
    for (int i = 0; i < 12; i++) { /* even when it may be erased */
        AudioStreamBasicDescription f = good;
        if (i == 0) f.mFormatID = 'aac ';
        if (i == 1) f.mFormatFlags |= BIG;
        if (i == 2) f.mFormatFlags |= kAudioFormatFlagIsNonInterleaved;
        if (i == 3) f.mFormatFlags &= ~(UInt32)SIGNED;
        if (i == 4) f.mSampleRate = 0;
        if (i == 5) f.mSampleRate = NAN;
        if (i == 6) f.mChannelsPerFrame = 0;
        if (i == 7) f.mBitsPerChannel = 12;
        if (i == 8) f.mBytesPerFrame = f.mBytesPerPacket = 8;
        if (i == 9) f.mFramesPerPacket = 2;
        if (i == 10) f.mFormatFlags |= FLOAT;
        if (i == 11) f.mSampleRate = 2e9;
        CHECK(creates(url, 'WAVE', f, kAudioFileFlags_EraseFile) == kAudioFileUnsupportedDataFormatError);
        KEPT();
    }
    for (int i = 0; i < 4; i++) { /* a float in AIFF, low bytes first in it and in AIFF-C, samples without a sign in CAF */
        static const struct shape others[] = {{'AIFF', 44100, 1, 32, FLOAT | BIG}, {'AIFF', 44100, 1, 16, SIGNED}, {'AIFC', 44100, 1, 24, SIGNED}, {'caff', 44100, 1, 8, 0}};
        CHECK(creates(url, others[i].type, format_of(others[i]), kAudioFileFlags_EraseFile) == kAudioFileUnsupportedDataFormatError);
        KEPT();
    }
    CHECK(creates(url, 'm4af', good, kAudioFileFlags_EraseFile) == kAudioFileUnsupportedDataFormatError && creates(url, 'none', good, kAudioFileFlags_EraseFile) == kAudioFileUnsupportedFileTypeError);
    KEPT();
    CHECK(creates([NSURL fileURLWithPath:folder], 'WAVE', good, kAudioFileFlags_EraseFile) && creates([NSURL fileURLWithPath:@"/dev/null"], 'WAVE', good, kAudioFileFlags_EraseFile));
    CHECK(creates([url URLByAppendingPathComponent:@"in"], 'WAVE', good, 0) == kAudioFileFileNotFoundError && creates([place() URLByAppendingPathComponent:@"in"], 'WAVE', good, 0) == kAudioFileFileNotFoundError);
    CHECK([NSFileManager.defaultManager createSymbolicLinkAtURL:link withDestinationURL:url error:NULL] && creates(link, 'WAVE', good, 0) == kAudioFilePermissionsError);
    KEPT();
    CHECK(!creates(url, 'WAVE', good, kAudioFileFlags_EraseFile)); /* nothing is left of it */
    wave_is([NSData dataWithContentsOfURL:url], is, [NSData data], PAGE, 0);

    AudioFileID file;
    uint8_t some[400] = {0};
    UInt32 n = 10, number = 0;
    CHECK(!AudioFileOpenURL((__bridge CFURLRef)url, kAudioFileReadPermission, 0, &file));
    CHECK(AudioFileWritePackets(file, false, 40, NULL, 0, &n, some) == kAudioFilePermissionsError && !n);
    n = 40;
    CHECK(AudioFileWriteBytes(file, false, 0, &n, some) == kAudioFilePermissionsError && !n && AudioFileOptimize(file) == kAudioFilePermissionsError);
    CHECK(AudioFileSetProperty(file, kAudioFilePropertyDeferSizeUpdates, 4, &number) == kAudioFilePermissionsError && !AudioFileClose(file));
    file = made(url, is, kAudioFileFlags_EraseFile);
    n = 10;
    CHECK(AudioFileWritePackets(file, false, 40, NULL, 1, &n, some) == kAudioFileInvalidPacketOffsetError && !n);
    n = 10;
    CHECK(AudioFileWritePackets(file, false, 39, NULL, 0, &n, some) == -50 && !n);
    n = 40;
    CHECK(AudioFileWriteBytes(file, false, 4, &n, some) == kAudioFilePositionError && !n);
    n = 40;
    CHECK(AudioFileWriteBytes(file, false, -1, &n, some) == kAudioFilePositionError && AudioFileSetProperty(file, 'none', 4, &number) == kAudioFileUnsupportedPropertyError);

    /* Sizes that are only said in the end. */
    number = 1;
    CHECK(!AudioFileSetProperty(file, kAudioFilePropertyDeferSizeUpdates, 4, &number) && !GET(file, kAudioFilePropertyDeferSizeUpdates, n) && n == 1);
    n = 10;
    CHECK(!AudioFileWritePackets(file, false, 40, NULL, 0, &n, some) && n == 10 && !little((const uint8_t *)[NSData dataWithContentsOfURL:url].bytes + PAGE - 4, 4));
    CHECK(!AudioFileOptimize(file));
    file_is(url, is, [NSData dataWithBytes:some length:40], PAGE);
    n = 10;
    CHECK(!AudioFileWritePackets(file, false, 40, NULL, 10, &n, some) && !AudioFileClose(file));
    file_is(url, is, [NSData dataWithBytes:some length:80], PAGE);
}
static void kinds(void) {
    UInt32 types[16], size = sizeof types;
    CHECK(!AudioFileGetGlobalInfo(kAudioFileGlobalInfo_WritableTypes, 0, NULL, &size, types));
    for (int i = 0; i < SHAPES; i++) { /* each is of a type that can be written, in a format that is listed */
        const AudioFileTypeAndFormatID both = {shapes[i].type, kAudioFormatLinearPCM};
        BOOL found = NO;
        for (UInt32 t = 0; t < size / 4; t++) found |= types[t] == shapes[i].type;
        CHECK(found);
        UInt32 bytes = 0, id = 0, four = 4;
        CHECK(!AudioFileGetGlobalInfo(kAudioFileGlobalInfo_AvailableFormatIDs, 4, &both.mFileType, &four, &id) && four == 4 && id == kAudioFormatLinearPCM);
        CHECK(!AudioFileGetGlobalInfoSize(kAudioFileGlobalInfo_AvailableStreamDescriptionsForFormat, sizeof both, &both, &bytes) && bytes && !(bytes % sizeof(AudioStreamBasicDescription)));
        AudioStreamBasicDescription *all = malloc(bytes);
        CHECK(!AudioFileGetGlobalInfo(kAudioFileGlobalInfo_AvailableStreamDescriptionsForFormat, sizeof both, &both, &bytes, all));
        found = NO;
        for (UInt32 k = 0; k < bytes / sizeof *all; k++) found |= all[k].mBitsPerChannel == shapes[i].bits && all[k].mFormatFlags == (shapes[i].flags | PACKED) && all[k].mFormatID == kAudioFormatLinearPCM;
        CHECK(found);
        free(all);
    }
    const AudioFileTypeAndFormatID coded = {'WAVE', 'aac '};
    CHECK(AudioFileGetGlobalInfoSize(kAudioFileGlobalInfo_AvailableStreamDescriptionsForFormat, sizeof coded, &coded, &size) == kAudioFileUnsupportedDataFormatError);
}

/* Files for another decoder: NAME, and NAME.raw with the samples alone. */
static void leave(void) {
    for (int i = 0; i < SHAPES; i++) {
        const struct shape is = shapes[i];
        NSString *name = [NSString stringWithFormat:@"%d-%u-%u%s%s.%@", i, (unsigned)is.channels, (unsigned)is.bits, is.flags & FLOAT ? "f" : "", is.bits == 8 ? "" : is.flags & BIG ? "be" : "le", extension_of(is.type)];
        NSURL *url = [NSURL fileURLWithPath:[folder stringByAppendingPathComponent:name]];
        __attribute__((objc_precise_lifetime)) NSData *samples = samples_of(is, 4801), *values = numbers(is, samples);
        if (i % 3 == 0) {
            AudioFileID file = made(url, is, i & 1 ? kAudioFileFlags_DontPageAlignAudioData : 0);
            UInt32 n = 4801;
            CHECK(!AudioFileWritePackets(file, false, (UInt32)samples.length, NULL, 0, &n, samples.bytes) && !AudioFileClose(file));
        } else if (i % 3 == 1) {
            const AudioStreamBasicDescription f = format_of(is), doubles = plain(is.rate, is.channels, 64, YES, YES);
            ExtAudioFileRef file;
            CHECK(!ExtAudioFileCreateWithURL((__bridge CFURLRef)url, is.type, &f, NULL, 0, &file) && !client(file, doubles));
            in_pieces(file, doubles, values.bytes, 4801, 1000);
            CHECK(!ExtAudioFileDispose(file));
        } else {
            AVAudioFile *file = [[AVAudioFile alloc] initForWriting:url settings:settings_of(is) commonFormat:AVAudioPCMFormatFloat64 interleaved:NO error:NULL];
            CHECK([file writeFromBuffer:buffer_of(file.processingFormat, values.bytes, 4801) error:NULL]);
        }
        CHECK([samples writeToURL:[url URLByAppendingPathExtension:@"raw"] atomically:NO]);
    }
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc == 3 && !strcmp(argv[1], "write")) {
            folder = @(argv[2]);
            leave();
            return 0;
        }
        folder = [NSTemporaryDirectory() stringByAppendingPathComponent:[@"bitten-written-" stringByAppendingString:NSUUID.UUID.UUIDString]];
        CHECK([NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL]);
        for (int i = 0; i < SHAPES; i++) {
            writes(shapes[i], 0);
            writes(shapes[i], kAudioFileFlags_DontPageAlignAudioData);
            continues(shapes[i]);
            converted(shapes[i]);
            av(shapes[i]);
        }
        rates();
        ordered();
        out_of_order();
        av_settings();
        layouts();
        named_layouts();
        kept();
        long_ones();
        refused();
        kinds();
        [NSFileManager.defaultManager removeItemAtPath:folder error:NULL];
    }
    puts("sound written ok");
    return 0;
}
