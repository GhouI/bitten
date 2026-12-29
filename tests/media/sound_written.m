/* Files of noise that AudioFile makes: the samples are the ones that were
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
static void file_is(NSURL *url, struct shape is, NSData *samples, UInt32 start) {
    NSData *file = [NSData dataWithContentsOfURL:url];
    wave_is(file, is, samples, start, 0);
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
    [longer appendBytes:"note\2\0\0\0hi" length:10];
    const uint32_t size = (uint32_t)longer.length - 8;
    memcpy((uint8_t *)longer.mutableBytes + 4, &size, 4);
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
    CHECK(creates(url, 'm4af', good, kAudioFileFlags_EraseFile) == kAudioFileUnsupportedFileTypeError && creates(url, 'none', good, kAudioFileFlags_EraseFile) == kAudioFileUnsupportedFileTypeError);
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
    const AudioFileTypeAndFormatID coded = {'m4af', 'aac '};
    CHECK(AudioFileGetGlobalInfoSize(kAudioFileGlobalInfo_AvailableStreamDescriptionsForFormat, sizeof coded, &coded, &size) == kAudioFileUnsupportedDataFormatError);
}

/* Files for another decoder: NAME, and NAME.raw with the samples alone. */
static void leave(void) {
    for (int i = 0; i < SHAPES; i++) {
        const struct shape is = shapes[i];
        NSString *name = [NSString stringWithFormat:@"%d-%u-%u%s.wav", i, (unsigned)is.channels, (unsigned)is.bits, is.flags & FLOAT ? "f" : ""];
        NSURL *url = [NSURL fileURLWithPath:[folder stringByAppendingPathComponent:name]];
        NSData *samples = samples_of(is, 4801);
        AudioFileID file = made(url, is, i & 1 ? kAudioFileFlags_DontPageAlignAudioData : 0);
        UInt32 n = 4801;
        CHECK(!AudioFileWritePackets(file, false, (UInt32)samples.length, NULL, 0, &n, samples.bytes) && !AudioFileClose(file));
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
        }
        layouts();
        kept();
        refused();
        kinds();
        [NSFileManager.defaultManager removeItemAtPath:folder error:NULL];
    }
    puts("sound written ok");
    return 0;
}
