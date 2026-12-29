/* AIFF, AIFF-C and CAF files of noise, in every form of linear PCM they are
 * read in: the samples are the ones that were written, from any place in the
 * file; chunks come in any order; what cannot be read is refused. */
#import <AVFoundation/AVFoundation.h>
#include <AudioToolbox/AudioToolbox.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); exit(1); } } while (0)
enum { COUNT = 3000, FLOAT = kAudioFormatFlagIsFloat, SIGNED = kAudioFormatFlagIsSignedInteger, BIG = kAudioFormatFlagIsBigEndian,
       PACKED = kAudioFormatFlagIsPacked, HIGH = kAudioFormatFlagIsAlignedHigh };

static uint32_t noise(void) {
    static uint32_t at = 0x2545f491;
    at ^= at << 13;
    at ^= at >> 17;
    return at ^= at << 5;
}

/* ---- files ---- */

/* What a file holds: 'AIFF', 'AIFC' with a kind of compression, or 'caff'. */
struct shape { UInt32 type, kind; double rate; UInt32 channels, bits, sample, flags; };
static void big(NSMutableData *to, uint64_t value, int bytes) {
    while (bytes--) [to appendBytes:&(uint8_t){(uint8_t)(value >> 8 * bytes)} length:1];
}
static NSData *samples_of(struct shape is, float *heard) {
    NSMutableData *all = [NSMutableData dataWithLength:COUNT * is.channels * is.sample];
    uint8_t *to = all.mutableBytes;
    for (UInt32 i = 0; i < COUNT * is.channels; i++, to += is.sample) {
        uint32_t word = noise() & ~0u << (is.bits < 32 ? 32 - is.bits : 0);
        const double value = (int32_t)word / 2147483648.0;
        heard[i] = (float)value;
        uint64_t stored;
        if (is.flags & FLOAT && is.bits == 64) memcpy(&stored, &value, 8);
        else {
            if (is.flags & FLOAT) memcpy(&word, &heard[i], 4);
            else if (!(is.flags & SIGNED)) word ^= 0x80000000;
            stored = (uint64_t)word << 32;
        }
        for (UInt32 b = 0; b < is.sample; b++) to[is.flags & BIG ? b : is.sample - 1 - b] = (uint8_t)(stored >> (56 - 8 * b));
    }
    return all;
}
static NSData *chunk(struct shape is, const char *name, NSData *data) {
    NSMutableData *made = [NSMutableData dataWithBytes:name length:4];
    big(made, data.length, is.type == 'caff' ? 8 : 4);
    [made appendData:data];
    if (is.type != 'caff' && data.length & 1) big(made, 0, 1);
    return made;
}
static NSData *description(struct shape is, UInt32 frames) {
    NSMutableData *made = [NSMutableData data];
    if (is.type == 'caff') {
        uint64_t rate;
        memcpy(&rate, &is.rate, 8);
        big(made, rate, 8);
        const UInt32 rest[] = {is.kind ?: 'lpcm', (is.flags & FLOAT ? 1 : 0) | (is.flags & BIG ? 0 : 2), is.sample * is.channels, 1, is.channels, is.bits};
        for (int i = 0; i < 6; i++) big(made, rest[i], 4);
        return chunk(is, "desc", made);
    }
    int power;
    const double part = frexp(fabs(is.rate), &power);
    big(made, is.channels, 2);
    big(made, frames, 4);
    big(made, is.bits, 2);
    big(made, (uint64_t)(power - 1 + 16383) | (is.rate < 0 ? 0x8000 : 0), 2);
    big(made, (uint64_t)ldexp(part, 64), 8);
    if (is.type == 'AIFC') {
        big(made, is.kind, 4);
        [made appendBytes:"\4name\0" length:6];
    }
    return chunk(is, "COMM", made);
}
/* The chunk of the samples, `gap` bytes after its own fields: only AIFF can say so. */
static NSData *sound(struct shape is, NSData *samples, UInt32 gap) {
    NSMutableData *made = [NSMutableData data];
    big(made, is.type == 'caff' ? 7 /* edits */ : gap, 4);
    if (is.type != 'caff') big(made, 0, 4);
    [made increaseLengthBy:gap];
    [made appendData:samples];
    return chunk(is, is.type == 'caff' ? "data" : "SSND", made);
}
static NSMutableData *file_of(struct shape is, NSArray<NSData *> *chunks) {
    NSMutableData *all = [NSMutableData data];
    for (NSData *each in chunks) [all appendData:each];
    NSMutableData *file = [NSMutableData data];
    if (is.type == 'caff') [file appendBytes:"caff\0\1\0" length:8];
    else {
        big(file, 'FORM', 4);
        big(file, all.length + 4, 4);
        big(file, is.type, 4);
    }
    [file appendData:all];
    return file;
}
static NSData *layout(struct shape is, const UInt32 *words, int count) {
    NSMutableData *made = [NSMutableData data];
    for (int i = 0; i < count; i++) big(made, words[i], 4);
    return chunk(is, is.type == 'caff' ? "chan" : "CHAN", made);
}

static NSString *folder;
static NSURL *saved(NSData *file) {
    static int count;
    NSString *path = [folder stringByAppendingPathComponent:[NSString stringWithFormat:@"%d", count++]];
    CHECK([file writeToFile:path atomically:NO]);
    return [NSURL fileURLWithPath:path];
}
static OSStatus lend(void *context, int64_t at, UInt32 asked, void *to, UInt32 *got) {
    NSData *file = (__bridge NSData *)context;
    *got = at < (int64_t)file.length ? (UInt32)MIN(MIN(asked, 100), (int64_t)file.length - at) : 0; /* in dribs */
    memcpy(to, (const uint8_t *)file.bytes + at, *got);
    return 0;
}
static int64_t size_of(void *context) { return (int64_t)((__bridge NSData *)context).length; }
static OSStatus opened(NSData *file, AudioFileID *to) {
    const OSStatus status = AudioFileOpenWithCallbacks((__bridge void *)file, lend, NULL, size_of, NULL, 0, to);
    CHECK(!*to == !!status);
    return status;
}
static OSStatus opens(NSData *file) {
    AudioFileID made;
    const OSStatus status = opened(file, &made);
    if (made) AudioFileClose(made);
    return status;
}
#define GET(file, name, to) ({ UInt32 size_ = sizeof(to); OSStatus status_ = AudioFileGetProperty(file, name, &size_, &(to)); CHECK(status_ || size_ == sizeof(to)); status_; })
static OSStatus client(ExtAudioFileRef file, AudioStreamBasicDescription f) { return ExtAudioFileSetProperty(file, kExtAudioFileProperty_ClientDataFormat, sizeof f, &f); }

/* ---- what is read is what was written ---- */

static void reads(struct shape is) {
    float *heard = malloc(COUNT * is.channels * 4), *floats = malloc(COUNT * is.channels * 4);
    NSData *samples = samples_of(is, heard);
    const uint8_t *want = samples.bytes;
    const UInt32 frame = is.channels * is.sample;
    NSURL *url = saved(file_of(is, @[ description(is, COUNT), sound(is, samples, 0) ]));
    AudioFileID file;
    AudioStreamBasicDescription format;
    int64_t bytes = 0, packets = 0, at;
    UInt32 type = 0, largest = 0, depth = 0, none[8];
    double lasts = 0;
    CHECK(!AudioFileOpenURL((__bridge CFURLRef)url, kAudioFileReadPermission, 0, &file));
    CHECK(!GET(file, kAudioFilePropertyFileFormat, type) && type == is.type && !GET(file, kAudioFilePropertyDataFormat, format));
    CHECK(format.mFormatID == kAudioFormatLinearPCM && format.mFormatFlags == is.flags && fabs(format.mSampleRate - is.rate) < 1e-9 && format.mChannelsPerFrame == is.channels);
    CHECK(format.mBitsPerChannel == is.bits && format.mBytesPerFrame == frame && format.mBytesPerPacket == frame && format.mFramesPerPacket == 1);
    CHECK(!GET(file, kAudioFilePropertyAudioDataByteCount, bytes) && bytes == COUNT * frame && !GET(file, kAudioFilePropertyAudioDataPacketCount, packets) && packets == COUNT);
    CHECK(!GET(file, kAudioFilePropertyMaximumPacketSize, largest) && largest == frame && !GET(file, kAudioFilePropertySourceBitDepth, depth) && depth == is.bits);
    CHECK(!GET(file, kAudioFilePropertyEstimatedDuration, lasts) && fabs(lasts - COUNT / is.rate) < 1e-9);
    CHECK(GET(file, kAudioFilePropertyChannelLayout, none) == kAudioFileUnsupportedPropertyError);

    uint8_t *data = malloc(samples.length);
    ExtAudioFileRef reader;
    CHECK(!ExtAudioFileWrapAudioFileID(file, false, &reader));
    for (int i = 0; i < 40; i++) { /* from anywhere, and over the end; as they are in the file */
        const int64_t first = i ? noise() % COUNT : 0;
        const UInt32 asked = i ? 1 + noise() % 700 : COUNT, there = (UInt32)MIN(asked, COUNT - first);
        UInt32 n = asked, size = MIN(asked * frame, (UInt32)samples.length);
        CHECK(!AudioFileReadPacketData(file, false, &size, NULL, first, &n, data) && n == there && size == n * frame && !memcmp(data, want + first * frame, size));
        AudioBufferList list = {1, {{is.channels, asked * frame, data}}};
        n = asked;
        CHECK(!ExtAudioFileSeek(reader, first) && !ExtAudioFileRead(reader, &n, &list) && n == there && !memcmp(data, want + first * frame, n * frame));
        CHECK(!ExtAudioFileTell(reader, &at) && at == first + n);
    }
    const AudioStreamBasicDescription plain = {format.mSampleRate, kAudioFormatLinearPCM, FLOAT | PACKED, is.channels * 4, 1, is.channels * 4, is.channels, 32, 0};
    CHECK(!client(reader, plain));
    for (int i = 0; i < 40; i++) {
        const int64_t first = i ? noise() % COUNT : 0;
        const UInt32 asked = i ? 1 + noise() % 700 : COUNT;
        CHECK(!ExtAudioFileSeek(reader, first));
        for (int64_t from = first, turn = 0; turn < 2; turn++) { /* two that follow each other */
            AudioBufferList list = {1, {{is.channels, asked * is.channels * 4, floats}}};
            UInt32 n = asked;
            CHECK(!ExtAudioFileRead(reader, &n, &list) && n == (UInt32)MIN(asked, COUNT - from));
            CHECK(!memcmp(floats, heard + from * is.channels, n * is.channels * 4));
            from += n;
            CHECK(!ExtAudioFileTell(reader, &at) && at == from);
        }
    }
    ExtAudioFileDispose(reader);
    AudioFileClose(file);

    /* The same through AVFAudio and through a reader of assets. */
    AVAudioFile *whole = [[AVAudioFile alloc] initForReading:url error:NULL];
    AVAudioPCMBuffer *buffer = [[AVAudioPCMBuffer alloc] initWithPCMFormat:whole.processingFormat frameCapacity:COUNT];
    CHECK(whole.length == COUNT && [whole readIntoBuffer:buffer error:NULL] && buffer.frameLength == COUNT);
    for (UInt32 i = 0; i < COUNT * is.channels; i++) CHECK(buffer.floatChannelData[i % is.channels][i / is.channels] == heard[i]);
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:nil];
    AVAssetReader *assets = [AVAssetReader assetReaderWithAsset:asset error:NULL];
    AVAssetReaderTrackOutput *output = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:[asset tracksWithMediaType:AVMediaTypeAudio].firstObject outputSettings:@{AVFormatIDKey : @(kAudioFormatLinearPCM), AVLinearPCMIsFloatKey : @YES, AVLinearPCMBitDepthKey : @32}];
    [assets addOutput:output];
    CHECK([assets startReading]);
    size_t used = 0;
    for (CMSampleBufferRef some; (some = [output copyNextSampleBuffer]); CFRelease(some)) {
        CMBlockBufferRef block = CMSampleBufferGetDataBuffer(some);
        const size_t length = CMBlockBufferGetDataLength(block);
        CHECK(used + length <= COUNT * is.channels * 4 && !CMBlockBufferCopyDataBytes(block, 0, length, (uint8_t *)floats + used));
        used += length;
    }
    CHECK(used == COUNT * is.channels * 4 && !memcmp(floats, heard, used));
    free(data);
    free(floats);
    free(heard);
}

/* The samples of a file that a program reads itself. */
static BOOL holds(NSData *file, NSData *samples, struct shape is) {
    AudioFileID made;
    int64_t bytes = 0, offset = 0;
    CHECK(!opened(file, &made) && !GET(made, kAudioFilePropertyAudioDataByteCount, bytes) && !GET(made, kAudioFilePropertyDataOffset, offset));
    NSMutableData *got = [NSMutableData dataWithLength:(NSUInteger)bytes + 1];
    UInt32 n = (UInt32)bytes;
    const BOOL same = !bytes || (!AudioFileReadBytes(made, false, 0, &n, got.mutableBytes) && n == bytes && bytes == (int64_t)samples.length &&
                                 !memcmp(got.bytes, samples.bytes, n) && !memcmp((const uint8_t *)file.bytes + offset, samples.bytes, n));
    AudioFileClose(made);
    return same && bytes == (int64_t)samples.length;
}
static void chunks(struct shape is) {
    float heard[COUNT * 2];
    NSData *samples = samples_of(is, heard), *half = [samples subdataWithRange:NSMakeRange(0, COUNT / 2 * 4)];
    NSData *said = description(is, COUNT), *notes = chunk(is, "ANNO", [NSData dataWithBytes:"odd" length:3]), *data = sound(is, samples, 0);
    CHECK(holds(file_of(is, @[ said, notes, data, notes ]), samples, is) && holds(file_of(is, @[ said, sound(is, [NSData data], 0) ]), [NSData data], is));
    NSMutableData *cut = file_of(is, @[ said, data ]); /* in the middle of a frame */
    cut.length -= COUNT / 2 * 4 - 3;
    CHECK(holds(cut, [samples subdataWithRange:NSMakeRange(0, COUNT / 2 * 4)], is));
    if (is.type == 'caff') {
        NSMutableData *open = [data mutableCopy];
        memset((uint8_t *)open.mutableBytes + 4, 0xff, 8); /* of a size that was never known */
        CHECK(holds(file_of(is, @[ said, open ]), samples, is));
        return;
    }
    CHECK(holds(file_of(is, @[ notes, data, notes, said ]), samples, is) && holds(file_of(is, @[ said, sound(is, samples, 5), notes ]), samples, is));
    CHECK(holds(file_of(is, @[ description(is, COUNT / 2), data ]), half, is) && holds(file_of(is, @[ description(is, COUNT), sound(is, half, 0) ]), half, is));
    CHECK(holds(file_of(is, @[ description(is, 0) ]), [NSData data], is));
}
static void layouts(struct shape is) {
    enum { L = 1, R, C, LFE, Ls, Rs };
    static const struct { UInt32 channels; int words; UInt32 said[33], tag, bitmap; } known[] = {
        {2, 3, {101 << 16 | 2}, 101 << 16 | 2, 0}, {6, 3, {124 << 16 | 6}, 124 << 16 | 6, 0}, {4, 3, {1 << 16, 0x33}, 1 << 16, 0x33},
        {2, 13, {0, 0, 2, L, 0, 0, 0, 0, R}, 101 << 16 | 2, 0}, {1, 8, {0, 0, 1, 42}, 100 << 16 | 1, 0},
        {6, 33, {0, 0, 6, C, 0, 0, 0, 0, L, 0, 0, 0, 0, R, 0, 0, 0, 0, Ls, 0, 0, 0, 0, Rs, 0, 0, 0, 0, LFE}, 124 << 16 | 6, 0},
        {3, 18, {0, 0, 3, L, 0, 0, 0, 0, R, 0, 0, 0, 0, LFE}, 1 << 16, 0xb},
        /* those that say nothing, or something of other sound */
        {3, 18, {0, 0, 3, L, 0, 0, 0, 0, L, 0, 0, 0, 0, R}, 0, 0}, {6, 3, {101 << 16 | 2}, 0, 0}, {6, 3, {1 << 16, 0x33}, 0, 0}, {2, 12, {0, 0, 2, L, 0, 0, 0, 0, R}, 0, 0},
        {2, 3, {0, 0, 0xffffffff}, 0, 0}, {2, 2, {101 << 16 | 2}, 0, 0},
    };
    for (size_t i = 0; i < sizeof known / sizeof *known; i++) {
        is.channels = known[i].channels;
        float *heard = malloc(COUNT * is.channels * 4);
        NSData *samples = samples_of(is, heard);
        free(heard);
        AudioFileID file;
        UInt32 got[8] = {0};
        CHECK(!opened(file_of(is, @[ description(is, COUNT), sound(is, samples, 0), layout(is, known[i].said, known[i].words) ]), &file));
        const OSStatus status = GET(file, kAudioFilePropertyChannelLayout, got);
        CHECK(status == (known[i].tag ? 0 : kAudioFileUnsupportedPropertyError) && got[0] == known[i].tag && got[1] == known[i].bitmap);
        AudioFileClose(file);
    }
}

/* ---- what is not ---- */

static void refused(void) {
    const struct shape aiff = {'AIFF', 0, 44100, 2, 16, 2, SIGNED | BIG | PACKED}, aifc = {'AIFC', 'sowt', 44100, 2, 16, 2, SIGNED | PACKED},
                       caf = {'caff', 0, 44100, 2, 16, 2, SIGNED | PACKED};
    NSData *some = [NSMutableData dataWithLength:400];
    NSData * (^whole)(struct shape) = ^NSData *(struct shape is) { return file_of(is, @[ description(is, 100), sound(is, some, 0) ]); };
    struct shape is = aifc;
    CHECK(!opens(whole(aiff)) && !opens(whole(aifc)) && !opens(whole(caf)));
    static const UInt32 others[] = {'ulaw', 'alaw', 'ima4', 'MAC3', 'QDM2', 'none'};
    for (int i = 0; i < 6; i++) {
        is.kind = others[i];
        CHECK(opens(whole(is)) == kAudioFileUnsupportedDataFormatError);
    }
    is = aifc;
    is.kind = 'raw ';
    CHECK(opens(whole(is)) == kAudioFileUnsupportedDataFormatError); /* of 16 bits */
    is = caf;
    static const UInt32 coded[] = {'aac ', 'alac', 'ima4', 'ulaw', '.mp3', 'opus'};
    for (int i = 0; i < 6; i++) {
        is.kind = coded[i];
        CHECK(opens(whole(is)) == kAudioFileUnsupportedDataFormatError);
    }
    static const struct { UInt32 bits, sample, flags; } sizes[] = {{4, 1, SIGNED}, {0, 1, SIGNED}, {17, 2, SIGNED}, {24, 5, SIGNED}, {64, 8, SIGNED}, {16, 2, FLOAT}, {32, 8, FLOAT}};
    for (int i = 0; i < 7; i++) {
        is = caf;
        is.bits = sizes[i].bits;
        is.sample = sizes[i].sample;
        is.flags = sizes[i].flags;
        CHECK(opens(whole(is)) == kAudioFileUnsupportedDataFormatError);
    }
    is = aiff;
    for (is.bits = 0; is.bits < 80; is.bits++) CHECK(opens(whole(is)) == (is.bits < 8 || is.bits > 32 ? kAudioFileUnsupportedDataFormatError : 0));
    static const double rates[] = {0, -44100, 0.5, 1e12, INFINITY, NAN};
    for (int i = 0; i < 6; i++)
        for (int k = 0; k < 2; k++) {
            is = k ? caf : aiff;
            is.rate = rates[i];
            if (k || isfinite(is.rate)) CHECK(opens(whole(is)) == kAudioFileInvalidFileError);
        }
    is = aiff;
    is.channels = 0;
    CHECK(opens(whole(is)) == kAudioFileInvalidFileError);
    is = caf;
    is.channels = 0;
    CHECK(opens(whole(is)) == kAudioFileInvalidFileError);

    for (int k = 0; k < 3; k++) { /* chunks that are missing or too short */
        is = k ? k > 1 ? caf : aifc : aiff;
        NSData *said = description(is, 100), *data = sound(is, some, 0);
        const char *names[2] = {k > 1 ? "desc" : "COMM", k > 1 ? "data" : "SSND"};
        const NSUInteger head = k > 1 ? 12 : 8;
        CHECK(opens(file_of(is, @[])) == kAudioFileInvalidFileError && opens(file_of(is, @[ said ])) == kAudioFileInvalidFileError && opens(file_of(is, @[ data ])) == kAudioFileInvalidFileError);
        NSData *less = [said subdataWithRange:NSMakeRange(head, said.length - head - 8)];
        CHECK(opens(file_of(is, @[ chunk(is, names[0], less), data ])) == kAudioFileInvalidFileError);
        CHECK(opens(file_of(is, @[ said, chunk(is, names[1], [NSData dataWithBytes:"\0\0" length:3]) ])) == kAudioFileInvalidFileError);
        CHECK(opens(file_of(is, @[ said, chunk(is, "abcd", some), [data subdataWithRange:NSMakeRange(0, head)] ])) == kAudioFileInvalidFileError);
    }
    NSMutableData *bad = [whole(caf) mutableCopy];
    ((uint8_t *)bad.mutableBytes)[8 + 4] = 0x80; /* a size below nothing */
    CHECK(opens(bad) == kAudioFileInvalidFileError);
    bad = [whole(caf) mutableCopy];
    ((uint8_t *)bad.mutableBytes)[5] = 2; /* of a version to come */
    CHECK(opens(bad) == kAudioFileUnsupportedFileTypeError);
    bad = [whole(caf) mutableCopy];
    ((uint8_t *)bad.mutableBytes)[8 + 12 + 23] = 2; /* frames in a packet */
    CHECK(opens(bad) == kAudioFileInvalidFileError);
    bad = [whole(caf) mutableCopy];
    ((uint8_t *)bad.mutableBytes)[8 + 12 + 19] = 5; /* bytes in it, of two channels */
    CHECK(opens(bad) == kAudioFileInvalidFileError);
    bad = [whole(aiff) mutableCopy];
    ((uint8_t *)bad.mutableBytes)[12 + 26 + 8 + 2] = 7; /* samples that begin after the end */
    CHECK(opens(bad) == kAudioFileInvalidFileError);
    bad = [whole(aiff) mutableCopy];
    memcpy((char *)bad.mutableBytes + 8, "8SVX", 4);
    CHECK(opens(bad) == kAudioFileUnsupportedFileTypeError);

    /* Whatever a byte is changed to, and wherever a file ends, it is read or it is not. */
    for (int k = 0; k < 3; k++) {
        NSData *good = whole(k ? k > 1 ? caf : aifc : aiff);
        const NSUInteger head = good.length - 400;
        for (NSUInteger i = 0; i < 6000; i++) {
            NSMutableData *file = [good mutableCopy];
            for (int n = 0; n < 3; n++) ((uint8_t *)file.mutableBytes)[i < head * 256 ? i / 256 : noise() % head] = n ? (uint8_t)noise() : (uint8_t)i;
            if (i % 5 == 0) file.length = noise() % file.length;
            AudioFileID made;
            ExtAudioFileRef reader;
            if (opened(file, &made)) continue;
            int64_t bytes = 0;
            uint8_t to[512];
            UInt32 n = sizeof to;
            CHECK(!GET(made, kAudioFilePropertyAudioDataByteCount, bytes) && bytes >= 0 && bytes <= (int64_t)file.length);
            AudioFileReadBytes(made, false, bytes / 2, &n, to);
            CHECK((int64_t)n <= bytes);
            const AudioStreamBasicDescription stereo = {44100, kAudioFormatLinearPCM, FLOAT | PACKED, 8, 1, 8, 2, 32, 0};
            CHECK(!ExtAudioFileWrapAudioFileID(made, false, &reader));
            AudioBufferList list = {1, {{2, 64 * 8, to}}};
            n = 64;
            if (!client(reader, stereo)) CHECK(!ExtAudioFileRead(reader, &n, &list) && n <= 64);
            ExtAudioFileDispose(reader);
            AudioFileClose(made);
        }
    }
}
static void kinds(void) {
    static const struct { UInt32 type; const char *extension, *identifier; } known[] = {
        {kAudioFileAIFFType, "aiff", "public.aiff-audio"}, {kAudioFileAIFCType, "aifc", "public.aifc-audio"}, {kAudioFileCAFType, "caf", "com.apple.coreaudio-format"}};
    for (int i = 0; i < 3; i++) {
        CFStringRef name = (__bridge CFStringRef)@(known[i].identifier);
        CFArrayRef list;
        UInt32 types[16], size = sizeof types;
        CHECK(!AudioFileGetGlobalInfo(kAudioFileGlobalInfo_TypesForUTI, sizeof name, &name, &size, types) && size == 4 && types[0] == known[i].type);
        size = sizeof list;
        CHECK(!AudioFileGetGlobalInfo(kAudioFileGlobalInfo_ExtensionsForType, 4, &known[i].type, &size, &list) && [(__bridge_transfer NSArray *)list containsObject:@(known[i].extension)]);
    }
}

int main(void) {
    @autoreleasepool {
        folder = [NSTemporaryDirectory() stringByAppendingPathComponent:[@"bitten-pcm-" stringByAppendingString:NSUUID.UUID.UUIDString]];
        CHECK([NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL]);
        static const struct shape shapes[] = {
            {'AIFF', 0, 8000, 1, 8, 1, SIGNED | BIG | PACKED}, {'AIFF', 0, 44100, 2, 16, 2, SIGNED | BIG | PACKED}, {'AIFF', 0, 48000, 2, 24, 3, SIGNED | BIG | PACKED},
            {'AIFF', 0, 96000, 6, 32, 4, SIGNED | BIG | PACKED}, {'AIFF', 0, 22254 + 6 / 11.0, 1, 12, 2, SIGNED | BIG | HIGH}, {'AIFF', 0, 48000, 2, 20, 3, SIGNED | BIG | HIGH},
            {'AIFC', 'NONE', 22050, 2, 16, 2, SIGNED | BIG | PACKED}, {'AIFC', 'twos', 44100, 2, 16, 2, SIGNED | BIG | PACKED}, {'AIFC', 'sowt', 44100, 2, 16, 2, SIGNED | PACKED},
            {'AIFC', 'sowt', 44100, 2, 24, 3, SIGNED | PACKED}, {'AIFC', 'raw ', 11025, 1, 8, 1, PACKED}, {'AIFC', 'in24', 48000, 2, 24, 3, SIGNED | BIG | PACKED},
            {'AIFC', 'in32', 48000, 2, 32, 4, SIGNED | BIG | PACKED}, {'AIFC', '42ni', 48000, 2, 24, 3, SIGNED | PACKED}, {'AIFC', '23ni', 48000, 2, 32, 4, SIGNED | PACKED},
            {'AIFC', 'fl32', 48000, 2, 32, 4, FLOAT | BIG | PACKED}, {'AIFC', 'FL32', 48000, 1, 32, 4, FLOAT | BIG | PACKED}, {'AIFC', 'fl64', 48000, 2, 64, 8, FLOAT | BIG | PACKED},
            {'AIFC', 'FL64', 48000, 1, 64, 8, FLOAT | BIG | PACKED},
            {'caff', 0, 8000, 1, 8, 1, SIGNED | PACKED}, {'caff', 0, 8000, 1, 8, 1, SIGNED | BIG | PACKED}, {'caff', 0, 44100, 2, 16, 2, SIGNED | PACKED}, {'caff', 0, 44100, 2, 16, 2, SIGNED | BIG | PACKED},
            {'caff', 0, 48000, 2, 24, 3, SIGNED | PACKED}, {'caff', 0, 48000, 2, 24, 3, SIGNED | BIG | PACKED}, {'caff', 0, 48000, 2, 24, 4, SIGNED | HIGH}, {'caff', 0, 48000, 2, 24, 4, SIGNED | BIG | HIGH},
            {'caff', 0, 96000, 6, 32, 4, SIGNED | PACKED}, {'caff', 0, 96000, 2, 32, 4, SIGNED | BIG | PACKED}, {'caff', 0, 48000, 2, 12, 2, SIGNED | HIGH}, {'caff', 0, 48000, 2, 18, 3, SIGNED | BIG | HIGH},
            {'caff', 0, 22050.5, 2, 32, 4, FLOAT | PACKED}, {'caff', 0, 44100, 2, 32, 4, FLOAT | BIG | PACKED}, {'caff', 0, 44100, 1, 64, 8, FLOAT | PACKED}, {'caff', 0, 96000, 4, 64, 8, FLOAT | BIG | PACKED},
        };
        for (size_t i = 0; i < sizeof shapes / sizeof *shapes; i++) @autoreleasepool { reads(shapes[i]); }
        for (int i = 0; i < 3; i++) {
            const struct shape is = {i ? i > 1 ? 'caff' : 'AIFC' : 'AIFF', i == 1 ? 'twos' : 0, 44100, 2, 16, 2, SIGNED | BIG | PACKED};
            chunks(is);
            layouts(is);
        }
        refused();
        kinds();
        [NSFileManager.defaultManager removeItemAtPath:folder error:NULL];
    }
    puts("pcm files ok");
    return 0;
}
