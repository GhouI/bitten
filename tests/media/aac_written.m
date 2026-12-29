/* MPEG-4 files of AAC that AudioFile, ExtAudioFile and AVAudioFile make, of
 * tones that say which channel and which frame they are: as long as what was
 * written, to the frame, and the same sound at the same time. What cannot be
 * written leaves alone what was there. With `write FOLDER` it only makes files,
 * each beside its samples, for tests/loader/sound_files.py to decode. */
#import <AVFAudio/AVFAudio.h>
#include <AudioToolbox/AudioToolbox.h>
#include "aac_files.h"

#define GET(file, name, to) ({ UInt32 size_ = sizeof(to); OSStatus status_ = AudioFileGetProperty(file, name, &size_, &(to)); CHECK(status_ || size_ == sizeof(to)); status_; })
#define EXT(file, name, to) ({ UInt32 size_ = sizeof(to); OSStatus status_ = ExtAudioFileGetProperty(file, name, &size_, &(to)); CHECK(status_ || size_ == sizeof(to)); status_; })
enum { PAGE = 4096, AAC = kAudioFormatMPEG4AAC };

static uint32_t noise(void) {
    static uint32_t at = 0x2545f491;
    at ^= at << 13;
    at ^= at >> 17;
    return at ^= at << 5;
}
static NSString *folder;
static NSURL *place(NSString *extension) {
    static int count;
    return [NSURL fileURLWithPath:[folder stringByAppendingPathComponent:[NSString stringWithFormat:@"%d.%@", count++, extension]]];
}
/* A rising tone for each channel, which grows louder. */
static float *tones(double rate, UInt32 channels, UInt32 frames) {
    float *all = malloc((size_t)frames * channels * sizeof *all);
    for (UInt32 i = 0; i < frames; i++)
        for (UInt32 c = 0; c < channels; c++) {
            const double t = i / rate, from = rate * (0.02 + 0.012 * c);
            all[i * channels + c] = (float)((0.1 + 0.5 * i / frames) * sin(2 * M_PI * (from + 0.01 * rate * t) * t));
        }
    return all;
}
/* How far what is different is below what was wanted, in decibels. */
static double below(const float *want, const float *got, UInt32 frames, UInt32 channels, UInt32 channel) {
    double all = 0, other = 1e-12;
    for (UInt32 i = 0; i < frames; i++) {
        const double w = want[i * channels + channel], d = got[i * channels + channel] - w;
        all += w * w;
        other += d * d;
    }
    return 10 * log10(all / other);
}
static AudioStreamBasicDescription floats(double rate, UInt32 channels) {
    return (AudioStreamBasicDescription){rate, kAudioFormatLinearPCM, kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, 4 * channels, 1, 4 * channels, channels, 32, 0};
}
static AudioStreamBasicDescription coded(double rate, UInt32 channels) { return (AudioStreamBasicDescription){.mSampleRate = rate, .mFormatID = AAC, .mChannelsPerFrame = channels}; }
static OSStatus client(ExtAudioFileRef file, AudioStreamBasicDescription f) { return ExtAudioFileSetProperty(file, kExtAudioFileProperty_ClientDataFormat, sizeof f, &f); }
static int64_t told(ExtAudioFileRef file) {
    int64_t at = -1, length = -2;
    CHECK(!ExtAudioFileTell(file, &at) && !EXT(file, kExtAudioFileProperty_FileLengthFrames, length) && at == length);
    return at;
}
static OSStatus gives(ExtAudioFileRef file, const float *from, UInt32 channels, UInt32 frames) {
    const AudioBufferList list = {1, {{channels, frames * channels * 4, (void *)from}}};
    return ExtAudioFileWrite(file, frames, &list);
}
static ExtAudioFileRef creates(NSURL *url, UInt32 type, AudioStreamBasicDescription f, const void *layout) {
    ExtAudioFileRef file;
    CHECK(!ExtAudioFileCreateWithURL((__bridge CFURLRef)url, type, &f, layout, kAudioFileFlags_EraseFile, &file) && file);
    return file;
}
/* The file's frames, all of which are read, as floats. */
static float *heard(NSURL *url, double rate, UInt32 channels, UInt32 frames) {
    ExtAudioFileRef file;
    AudioStreamBasicDescription f;
    int64_t length = -1;
    CHECK(!ExtAudioFileOpenURL((__bridge CFURLRef)url, &file) && !EXT(file, kExtAudioFileProperty_FileDataFormat, f));
    CHECK(f.mFormatID == AAC && f.mSampleRate == rate && f.mChannelsPerFrame == channels && f.mFramesPerPacket == 1024);
    CHECK(!EXT(file, kExtAudioFileProperty_FileLengthFrames, length) && length == frames && !client(file, floats(rate, channels)));
    float *all = calloc((size_t)(frames + 5000) * channels, 4);
    UInt32 at = 0;
    for (UInt32 n = 1; n; at += n) {
        AudioBufferList list = {1, {{channels, (n = 5000) * channels * 4, all + at * channels}}};
        CHECK(at <= frames && !ExtAudioFileRead(file, &n, &list));
    }
    CHECK(at == frames && !ExtAudioFileDispose(file));
    return all;
}
static void sounds_like(NSURL *url, double rate, UInt32 channels, const float *want, UInt32 frames, double least) {
    float *got = heard(url, rate, channels, frames);
    for (UInt32 c = 0; c < channels; c++) {
        const double db = below(want, got, frames, channels, c);
        if (db < least) printf("%g Hz, channel %u of %u: %.1f dB\n", rate, (unsigned)c, (unsigned)channels, db);
        CHECK(db >= least);
    }
    free(got);
}

/* ---- ExtAudioFile ---- */

struct shape { UInt32 type; double rate; UInt32 channels, frames; };
static const struct shape shapes[] = {
    {'m4af', 44100, 2, 44100}, {'m4af', 48000, 1, 30000}, {'mp4f', 32000, 2, 1024}, {'m4bf', 22050, 1, 20481}, {'m4af', 8000, 1, 8001}, {'m4af', 96000, 2, 50000}, {'m4af', 88200, 1, 33333},
    {'m4af', 16000, 2, 1}, {'m4af', 48000, 3, 20000}, {'m4af', 48000, 4, 20000}, {'m4af', 48000, 5, 20000}, {'m4af', 48000, 6, 48000}, {'mp4f', 44100, 8, 20000}, {'m4af', 44100, 2, 1023}, {'m4af', 11025, 2, 2048},
};
enum { SHAPES = sizeof shapes / sizeof *shapes };
static NSString *extension_of(UInt32 type) { return type == 'm4af' ? @"m4a" : type == 'm4bf' ? @"m4b" : @"mp4"; }
/* In pieces of all sizes. */
static void leave_file(NSURL *url, struct shape is, const float *all) {
    ExtAudioFileRef file = creates(url, is.type, coded(is.rate, is.channels), NULL);
    CHECK(!client(file, floats(is.rate, is.channels)) && !ExtAudioFileWriteAsync(file, 0, NULL) && !told(file));
    for (UInt32 at = 0; at < is.frames;) {
        const UInt32 n = MIN(is.frames - at, 1 + noise() % 3000);
        CHECK(!gives(file, all + at * is.channels, is.channels, n));
        at += n;
        CHECK(told(file) == at);
    }
    CHECK(!ExtAudioFileDispose(file));
}
static void encodes(struct shape is) {
    NSURL *url = place(extension_of(is.type));
    float *all = tones(is.rate, is.channels, is.frames);
    leave_file(url, is, all);
    if (is.frames > 1) sounds_like(url, is.rate, is.channels, all, is.frames, 15);
    else free(heard(url, is.rate, is.channels, is.frames)); /* which is no sound */
    AudioFileID file;
    UInt32 type = 0;
    int64_t offset = 0;
    AudioFilePacketTableInfo table;
    CHECK(!AudioFileOpenURL((__bridge CFURLRef)url, kAudioFileReadPermission, 0, &file) && !GET(file, kAudioFilePropertyFileFormat, type) && type == is.type);
    CHECK(!GET(file, kAudioFilePropertyDataOffset, offset) && offset == PAGE && !GET(file, kAudioFilePropertyPacketTableInfo, table));
    CHECK(table.mNumberValidFrames == is.frames && table.mPrimingFrames == 1024 && table.mRemainderFrames >= 0 && table.mRemainderFrames < 1024 && !AudioFileClose(file));
    free(all);
}
/* What the program has in other forms: apart, as integers, at another rate, and in one channel. */
static void converts(void) {
    enum { COUNT = 30000 };
    float *all = tones(48000, 2, COUNT);
    int16_t *whole = malloc(COUNT * 2 * 2);
    float *apart = malloc(COUNT * 2 * 4);
    for (int i = 0; i < COUNT; i++) for (int c = 0; c < 2; c++) {
        apart[c * COUNT + i] = all[2 * i + c];
        whole[2 * i + c] = (int16_t)lrintf(all[2 * i + c] * 32767);
    }
    AudioStreamBasicDescription f = {48000, kAudioFormatLinearPCM, kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked, 4, 1, 4, 2, 16, 0};
    NSURL *url = place(@"m4a");
    ExtAudioFileRef file = creates(url, 'm4af', coded(48000, 2), NULL);
    AudioBufferList one = {1, {{2, COUNT * 4, whole}}};
    CHECK(!client(file, f) && !ExtAudioFileWrite(file, COUNT, &one) && !ExtAudioFileDispose(file));
    sounds_like(url, 48000, 2, all, COUNT, 20);

    f = (AudioStreamBasicDescription){48000, kAudioFormatLinearPCM, kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked | kAudioFormatFlagIsNonInterleaved, 4, 1, 4, 2, 32, 0};
    file = creates(url, 'm4af', coded(48000, 2), NULL);
    struct { AudioBufferList list; AudioBuffer second; } both = {{2, {{1, COUNT * 4, apart}}}, {1, COUNT * 4, apart + COUNT}};
    CHECK(!client(file, f) && !ExtAudioFileWrite(file, COUNT, &both.list) && !ExtAudioFileDispose(file));
    sounds_like(url, 48000, 2, all, COUNT, 20);

    static const double rates[] = {44100, 24000, 96000, 11025};
    for (int i = 0; i < 4; i++) {
        float *slow = malloc(COUNT * 4), *want;
        const UInt32 frames = (UInt32)ceil(COUNT * rates[i] / 48000 - 1e-6);
        want = malloc(frames * 4);
        for (int k = 0; k < COUNT; k++) slow[k] = (float)(0.5 * sin(2 * M_PI * (300 + k * 0.01) * k / 48000));
        for (UInt32 k = 0; k < frames; k++) {
            const double at = k * 48000 / rates[i];
            want[k] = (float)(0.5 * sin(2 * M_PI * (300 + at * 0.01) * at / 48000));
        }
        file = creates(url, 'm4af', coded(rates[i], 1), NULL);
        CHECK(!client(file, floats(48000, 1)));
        for (UInt32 at = 0; at < COUNT; at += 700) CHECK(!gives(file, slow + at, 1, MIN(700, COUNT - at)));
        CHECK(!ExtAudioFileDispose(file));
        sounds_like(url, rates[i], 1, want, frames, 12);
        free(slow);
        free(want);
    }
    free(all);
    free(apart);
    free(whole);
}
/* Channels in an order that AAC does not have find their way: asked for when the file is made, or said after. */
static void orders(void) {
    enum { COUNT = 20000 };
    static const UInt32 theirs[3] = {121 << 16 | 6} /* L R C LFE Ls Rs */, other[3] = {125 << 16 | 7}, less[3] = {101 << 16 | 2}, apart[3] = {122 << 16 | 6} /* L R Ls Rs C LFE */;
    static const int from[6] = {2, 0, 1, 4, 5, 3}, second[6] = {4, 0, 1, 2, 3, 5}; /* AAC's: C L R Ls Rs LFE */
    float *all = tones(48000, 6, COUNT), *moved = malloc(COUNT * 6 * 4);
    for (int i = 0; i < 3; i++) {
        NSURL *url = place(@"m4a");
        UInt32 layout[8] = {0};
        ExtAudioFileRef file = creates(url, 'm4af', coded(48000, 6), i != 1 ? theirs : NULL);
        CHECK(!client(file, floats(48000, 6)) && !EXT(file, kExtAudioFileProperty_FileChannelLayout, layout) && layout[0] == (124 << 16 | 6));
        if (i) CHECK(!ExtAudioFileSetProperty(file, kExtAudioFileProperty_ClientChannelLayout, 12, i == 1 ? theirs : apart));
        CHECK(ExtAudioFileSetProperty(file, kExtAudioFileProperty_ClientChannelLayout, 12, less) == kExtAudioFileError_InvalidChannelMap);
        CHECK(!gives(file, all, 6, COUNT) && !ExtAudioFileDispose(file));
        for (int k = 0; k < COUNT * 6; k++) moved[k] = all[k / 6 * 6 + (i == 2 ? second : from)[k % 6]];
        sounds_like(url, 48000, 6, moved, COUNT, 20);
    }
    NSURL *url = place(@"m4a");
    ExtAudioFileRef file;
    AudioStreamBasicDescription f = coded(48000, 6);
    CHECK(ExtAudioFileCreateWithURL((__bridge CFURLRef)url, 'm4af', &f, (const AudioChannelLayout *)other, 0, &file) == kAudioFileUnsupportedDataFormatError && ![url checkResourceIsReachableAndReturnError:NULL]);
    free(all);
    free(moved);
}

/* ---- AVAudioFile ---- */

static AVAudioPCMBuffer *buffer_of(AVAudioFormat *format, const float *from, UInt32 frames) {
    AVAudioPCMBuffer *made = [[AVAudioPCMBuffer alloc] initWithPCMFormat:format frameCapacity:frames];
    made.frameLength = frames;
    for (UInt32 i = 0; i < frames; i++) for (UInt32 c = 0; c < format.channelCount; c++) made.floatChannelData[c][i] = from[i * format.channelCount + c];
    return made;
}
static void av(void) {
    enum { COUNT = 44100 };
    float *all = tones(44100, 2, COUNT);
    NSUInteger sizes[5];
    NSError *error = nil;
    for (int i = 0; i < 5; i++) {
        NSMutableDictionary *settings = [@{AVFormatIDKey : @(AAC), AVSampleRateKey : @44100.0, AVNumberOfChannelsKey : @2, AVEncoderAudioQualityKey : @0x60} mutableCopy];
        if (i == 1) settings[AVEncoderBitRateKey] = @64000;
        if (i == 2) settings[AVEncoderBitRatePerChannelKey] = @128000;
        if (i == 3 || i == 4) {
            settings[AVEncoderBitRateStrategyKey] = AVAudioBitRateStrategy_Variable;
            settings[AVEncoderAudioQualityForVBRKey] = i == 3 ? @0 : @0x7f;
        }
        NSURL *url = place(@"M4A");
        CHECK([[NSMutableData dataWithLength:300000] writeToURL:url atomically:NO]); /* which it writes over */
        AVAudioFile *file = [[AVAudioFile alloc] initForWriting:url settings:settings error:&error];
        CHECK(file && !error && file.isOpen && !file.length && file.processingFormat.isStandard && file.fileFormat.streamDescription->mFormatID == AAC && file.fileFormat.sampleRate == 44100);
        CHECK([file writeFromBuffer:buffer_of(file.processingFormat, all, 30000) error:&error] && file.length == 30000 && file.framePosition == 30000);
        CHECK([file writeFromBuffer:buffer_of(file.processingFormat, all + 60000, COUNT - 30000) error:&error] && file.length == COUNT);
        if (i & 1) [file close];
        file = nil;
        sounds_like(url, 44100, 2, all, COUNT, i == 3 ? 5 : i == 1 ? 12 : 20);
        sizes[i] = [NSData dataWithContentsOfURL:url].length;
        AVAudioFile *reader = [[AVAudioFile alloc] initForReading:url error:NULL];
        CHECK(reader.length == COUNT && [[AVAudioFile alloc] initForWriting:place(@"m4a") settings:reader.fileFormat.settings error:NULL]); /* another like it */
    }
    CHECK(sizes[3] < sizes[1] && sizes[1] < sizes[0] && sizes[0] < sizes[2] && sizes[0] < sizes[4]);
    free(all);

    /* its buffers have the order that was asked for */
    const AudioChannelLayout theirs = {.mChannelLayoutTag = 121 << 16 | 6};
    all = tones(48000, 6, 20000);
    NSURL *url = place(@"mp4");
    AVAudioFile *file = [[AVAudioFile alloc] initForWriting:url settings:@{AVFormatIDKey : @(AAC), AVSampleRateKey : @48000, AVNumberOfChannelsKey : @6, AVChannelLayoutKey : [NSData dataWithBytes:&theirs length:sizeof theirs]} error:NULL];
    CHECK(file.processingFormat.channelLayout.layoutTag == theirs.mChannelLayoutTag && file.fileFormat.channelLayout.layoutTag == (124 << 16 | 6));
    CHECK([file writeFromBuffer:buffer_of(file.processingFormat, all, 20000) error:NULL]);
    [file close];
    static const int from[6] = {2, 0, 1, 4, 5, 3};
    float *moved = malloc(20000 * 6 * 4);
    for (int k = 0; k < 20000 * 6; k++) moved[k] = all[k / 6 * 6 + from[k % 6]];
    sounds_like(url, 48000, 6, moved, 20000, 20);
    free(all);
    free(moved);

    NSData *text = [@"Something else that is dear to someone." dataUsingEncoding:NSUTF8StringEncoding];
    url = place(@"m4a");
    CHECK([text writeToURL:url atomically:NO]);
    for (int i = 0; i < 5; i++) { /* a rate and channels that AAC does not have, other speakers, PCM, and another codec */
        const AudioChannelLayout quad = {.mChannelLayoutTag = 108 << 16 | 4};
        NSMutableDictionary *bad = [@{AVFormatIDKey : @(AAC), AVSampleRateKey : @44100, AVNumberOfChannelsKey : @2} mutableCopy];
        if (i == 0) bad[AVSampleRateKey] = @44000;
        if (i == 1) bad[AVNumberOfChannelsKey] = @7;
        if (i == 2) {
            bad[AVNumberOfChannelsKey] = @4;
            bad[AVChannelLayoutKey] = [NSData dataWithBytes:&quad length:sizeof quad];
        }
        if (i == 3) bad[AVFormatIDKey] = @(kAudioFormatLinearPCM);
        if (i == 4) bad[AVFormatIDKey] = @('alac');
        CHECK(![[AVAudioFile alloc] initForWriting:url settings:bad error:&error] && error.code == kAudioFileUnsupportedDataFormatError && [[NSData dataWithContentsOfURL:url] isEqual:text]);
    }
}

/* ---- AudioFile, with packets of the program's ---- */

struct held { uint8_t *bytes; int64_t size, room; BOOL forgets; };
static OSStatus lend(void *context, int64_t at, UInt32 asked, void *to, UInt32 *got) {
    struct held *h = context;
    *got = at < h->size ? (UInt32)MIN(asked, h->size - at) : 0;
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
/* The first `count` packets, wherever the file says they are, and the frames of them. */
static void packets_are(struct held *h, NSArray<NSData *> *packets, int64_t count, int64_t lead, int64_t frames) {
    AudioFileID file;
    AudioFilePacketTableInfo table;
    int64_t there = -1;
    CHECK(!AudioFileOpenWithCallbacks(h, lend, NULL, size_of, NULL, 0, &file) && !GET(file, kAudioFilePropertyAudioDataPacketCount, there) && there == count);
    CHECK(!GET(file, kAudioFilePropertyPacketTableInfo, table) && table.mPrimingFrames == lead && table.mNumberValidFrames == frames);
    for (int64_t i = 0; i < count; i++) {
        uint8_t one[1536];
        UInt32 n = 1, size = sizeof one;
        AudioStreamPacketDescription is;
        CHECK(!AudioFileReadPacketData(file, false, &size, &is, i, &n, one) && n == 1 && [[NSData dataWithBytes:one length:size] isEqual:packets[(NSUInteger)i]]);
    }
    CHECK(!AudioFileClose(file));
}
static void raw(void) {
    NSData *cookie;
    NSArray<NSData *> *packets = encoded(&cookie);
    const int64_t count = (int64_t)packets.count, all = count * 1024;
    const AudioFilePacketTableInfo table = {FRAMES, PRIMING, (int32_t)(all - FRAMES - PRIMING)};
    const AudioStreamBasicDescription f = {RATE, AAC, 2 /* Low Complexity */, 0, 1024, 0, 2, 0, 0};
    NSMutableData *memory = [NSMutableData dataWithLength:1 << 20];
    for (int turn = 0; turn < 24; turn++) {
        /* the last turns have ever less room */
        struct held h = {memory.mutableBytes, 7, turn < 8 ? 1 << 20 : PAGE + 200 + (turn - 8) * 650, NO};
        AudioFileID file;
        UInt32 number = 9, writable = 0, size;
        int64_t at = 0, there = -1;
        const BOOL at_once = turn & 1, early = turn & 2;
        CHECK(!AudioFileInitializeWithCallbacks(&h, lend, take, size_of, set_size, 'm4af', &f, 0, &file) && h.size == PAGE);
        CHECK(!GET(file, kAudioFilePropertyDeferSizeUpdates, number) && number == 1 && !GET(file, kAudioFilePropertyPacketSizeUpperBound, number) && number == 1536);
        CHECK(!AudioFileGetPropertyInfo(file, kAudioFilePropertyPacketTableInfo, NULL, &writable) && writable && !AudioFileGetPropertyInfo(file, kAudioFilePropertyMagicCookieData, NULL, &writable) && writable);
        if (turn & 4) CHECK(!AudioFileSetProperty(file, kAudioFilePropertyMagicCookieData, (UInt32)cookie.length, cookie.bytes));
        if (early) CHECK(!AudioFileSetProperty(file, kAudioFilePropertyPacketTableInfo, sizeof table, &table));
        number = 0;
        if (at_once && turn < 8) { /* whole after each write */
            CHECK(!AudioFileSetProperty(file, kAudioFilePropertyDeferSizeUpdates, 4, &number));
            packets_are(&h, packets, 0, 0, 0);
        }
        OSStatus status = 0;
        while (at < count && !status) {
            uint8_t some[20000]; /* with holes between them, now and then */
            AudioStreamPacketDescription are[8];
            const UInt32 want = (UInt32)MIN(count - at, 1 + noise() % 8);
            for (UInt32 i = size = 0; i < want; i++) {
                NSData *one = packets[(NSUInteger)at + i];
                if (!(noise() % 4)) size += noise() % 50;
                are[i] = (AudioStreamPacketDescription){size, 0, (UInt32)one.length};
                memcpy(some + size, one.bytes, one.length);
                size += one.length;
            }
            UInt32 n = want;
            status = AudioFileWritePackets(file, false, size, are, at, &n, some);
            CHECK(status ? turn >= 8 && status == -1234 && n < want : n == want);
            at += n;
            CHECK(!GET(file, kAudioFilePropertyAudioDataPacketCount, there) && there == at);
            if (at_once && turn < 8) packets_are(&h, packets, at, early ? PRIMING : 0, early ? MAX(0, at * 1024 - PRIMING - table.mRemainderFrames) : at * 1024);
        }
        if (turn >= 8) { /* the last ones make room for the tables, and it is said that they are gone */
            const OSStatus closed = AudioFileClose(file);
            AudioFileID reader;
            CHECK((!closed || closed == -1234) && h.size <= h.room);
            if (turn == 8) continue; /* there is no room for the tables alone */
            CHECK(!AudioFileOpenWithCallbacks(&h, lend, NULL, size_of, NULL, 0, &reader) && !GET(reader, kAudioFilePropertyAudioDataPacketCount, there) && !AudioFileClose(reader));
            CHECK(closed ? there < at && at - there < 6 : there == at);
            const int64_t left = early ? there * 1024 - PRIMING - (closed ? 0 : table.mRemainderFrames) : 0;
            packets_are(&h, packets, there, left > 0 ? PRIMING : 0, left > 0 ? left : there * 1024);
            continue;
        }
        if (!early) CHECK(!AudioFileSetProperty(file, kAudioFilePropertyPacketTableInfo, sizeof table, &table));
        if (turn & 4) CHECK(!AudioFileOptimize(file));
        size = 64;
        uint8_t got[64];
        CHECK(!AudioFileGetProperty(file, kAudioFilePropertyMagicCookieData, &size, got) && (!(turn & 4) || [[NSData dataWithBytes:got length:size] isEqual:cookie]));
        CHECK(!AudioFileClose(file));
        packets_are(&h, packets, count, PRIMING, FRAMES);
    }

    /* What is not to be heard at the end stays so when the last packets have made room. */
    const AudioFilePacketTableInfo most = {5000, PRIMING, (int32_t)(all - 5000 - PRIMING)};
    AudioStreamPacketDescription each[64];
    NSMutableData *together = [NSMutableData data];
    for (NSUInteger i = 0; i < packets.count; i++) {
        each[i] = (AudioStreamPacketDescription){(int64_t)together.length, 0, (UInt32)packets[i].length};
        [together appendData:packets[i]];
    }
    struct held full = {memory.mutableBytes, 0, PAGE + (int64_t)together.length + 100, NO};
    AudioFileID cut;
    UInt32 those = (UInt32)count;
    int64_t left = 0;
    CHECK(!AudioFileInitializeWithCallbacks(&full, lend, take, size_of, set_size, 'm4af', &f, 0, &cut));
    CHECK(!AudioFileWritePackets(cut, false, (UInt32)together.length, each, 0, &those, together.bytes) && those == count);
    CHECK(!AudioFileSetProperty(cut, kAudioFilePropertyPacketTableInfo, sizeof most, &most) && AudioFileClose(cut) == -1234);
    CHECK(!AudioFileOpenWithCallbacks(&full, lend, NULL, size_of, NULL, 0, &cut) && !GET(cut, kAudioFilePropertyAudioDataPacketCount, left) && !AudioFileClose(cut) && left < count);
    packets_are(&full, packets, left, PRIMING, 5000);

    /* Refused, and the file goes on. */
    struct held h = {memory.mutableBytes, 0, 1 << 20, NO};
    AudioFileID file;
    ExtAudioFileRef writer;
    NSData *one = packets[5];
    AudioStreamPacketDescription is = {0, 0, (UInt32)one.length};
    UInt32 n = 1, size = (UInt32)one.length;
    CHECK(!AudioFileInitializeWithCallbacks(&h, lend, take, size_of, set_size, 'm4af', &f, kAudioFileFlags_DontPageAlignAudioData, &file) && h.size < 100);
    CHECK(AudioFileWritePackets(file, false, size, NULL, 0, &n, one.bytes) == -50 && !n);
    n = 1;
    CHECK(AudioFileWritePackets(file, false, size - 1, &is, 0, &n, one.bytes) == -50 && !n);
    for (int i = 0; i < 4; i++) {
        AudioStreamPacketDescription bad = is;
        if (i == 0) bad.mStartOffset = -1;
        if (i == 1) bad.mStartOffset = 1;
        if (i == 2) bad.mDataByteSize = 0;
        if (i == 3) bad.mVariableFramesInPacket = 960;
        n = 1;
        CHECK(AudioFileWritePackets(file, false, size, &bad, 0, &n, one.bytes) == -50 && !n);
    }
    n = 1;
    CHECK(AudioFileWritePackets(file, false, size, &is, 1, &n, one.bytes) == kAudioFileInvalidPacketOffsetError && !n);
    n = 1;
    CHECK(!AudioFileWritePackets(file, false, size, &is, 0, &n, one.bytes) && n == 1);
    CHECK(AudioFileWritePackets(file, false, size, &is, 0, &n, one.bytes) == kAudioFileOperationNotSupportedError && !n);
    CHECK(AudioFileWriteBytes(file, false, size, &size, one.bytes) == kAudioFileOperationNotSupportedError && !size);
    CHECK(ExtAudioFileWrapAudioFileID(file, true, &writer) == kAudioFileOperationNotSupportedError && !writer);
    AudioFilePacketTableInfo wrong = {1000, 100, 100};
    CHECK(AudioFileSetProperty(file, kAudioFilePropertyPacketTableInfo, sizeof wrong, &wrong) == -50 && AudioFileSetProperty(file, kAudioFilePropertyPacketTableInfo, 4, &wrong) == kAudioFileBadPropertySizeError);
    static const uint8_t others[][5] = {{0x12, 0x08}, {0x11, 0x88}, {0x13, 0x10, 0x56, 0xe5, 0xa0}, {1}}; /* one channel, another rate, HE-AAC, nothing */
    for (int i = 0; i < 4; i++) CHECK(AudioFileSetProperty(file, kAudioFilePropertyMagicCookieData, i == 2 ? 5 : 2, others[i]) == kAudioFileUnsupportedDataFormatError);
    static const uint8_t bare[2] = {0x11, 0x90}; /* the configuration alone */
    CHECK(!AudioFileSetProperty(file, kAudioFilePropertyMagicCookieData, 2, bare) && !AudioFileClose(file));
    packets_are(&h, @[ one ], 1, 0, 1024);

    /* A file that nothing was written to is one of no length. */
    h = (struct held){memory.mutableBytes, 0, 1 << 20, NO};
    CHECK(!AudioFileInitializeWithCallbacks(&h, lend, take, size_of, set_size, 'mp4f', &f, 0, &file) && !AudioFileClose(file));
    packets_are(&h, @[], 0, 0, 0);
}
/* Past 4 GB, and past the frames that 32 bits can count: what is between the
 * start and the tables is not kept. */
enum { EACH = 4096, HEAD = 1 << 16, TAIL = 20 << 20, AT_ONCE = 6000 };
struct long_file { uint8_t head[HEAD], *tail; int64_t tail_at, size; };
static uint8_t *kept(struct long_file *l, int64_t at) { return at < HEAD ? l->head + at : at >= l->tail_at ? l->tail + (at - l->tail_at) : NULL; }
static OSStatus lend_long(void *context, int64_t at, UInt32 asked, void *to, UInt32 *got) {
    struct long_file *l = context;
    *got = at < l->size ? (UInt32)MIN(at < HEAD ? MIN(asked, HEAD - at) : asked, l->size - at) : 0;
    if (kept(l, at)) memcpy(to, kept(l, at), *got);
    return 0;
}
static OSStatus take_long(void *context, int64_t at, UInt32 asked, const void *from, UInt32 *done) {
    struct long_file *l = context;
    *done = at < HEAD ? (UInt32)MIN(asked, HEAD - at) : asked;
    CHECK(at <= l->size && (at < l->tail_at || at + asked <= l->tail_at + TAIL));
    if (kept(l, at)) memcpy(kept(l, at), from, *done);
    l->size = MAX(l->size, at + *done);
    return 0;
}
static int64_t size_of_long(void *context) { return ((struct long_file *)context)->size; }
static OSStatus set_size_long(void *context, int64_t size) {
    ((struct long_file *)context)->size = size;
    return 0;
}
static void long_one(void) {
    enum { COUNT = 700 * AT_ONCE };
    const AudioStreamBasicDescription f = coded(48000, 8);
    struct long_file *l = calloc(1, sizeof *l);
    l->tail = calloc(1, TAIL);
    l->tail_at = PAGE + (int64_t)COUNT * EACH;
    AudioStreamPacketDescription *are = malloc(AT_ONCE * sizeof *are), is;
    uint8_t *some = calloc(AT_ONCE, EACH);
    AudioFileID file;
    for (UInt32 i = 0; i < AT_ONCE; i++) are[i] = (AudioStreamPacketDescription){i * EACH, 0, EACH};
    CHECK(!AudioFileInitializeWithCallbacks(l, lend_long, take_long, size_of_long, set_size_long, 'm4af', &f, 0, &file));
    for (int64_t at = 0; at < COUNT; at += AT_ONCE) {
        UInt32 n = AT_ONCE;
        CHECK(!AudioFileWritePackets(file, false, AT_ONCE * EACH, are, at, &n, some) && n == AT_ONCE);
    }
    AudioFilePacketTableInfo table = {COUNT * 1024ll - 1500, 1024, 476}, said;
    CHECK(!AudioFileSetProperty(file, kAudioFilePropertyPacketTableInfo, sizeof table, &table) && !AudioFileClose(file));
    int64_t bytes, there;
    UInt32 n = 1, size = EACH;
    CHECK(!AudioFileOpenWithCallbacks(l, lend_long, NULL, size_of_long, NULL, 0, &file) && !GET(file, kAudioFilePropertyPacketTableInfo, said) && !memcmp(&said, &table, sizeof said));
    CHECK(!GET(file, kAudioFilePropertyAudioDataByteCount, bytes) && bytes == (int64_t)COUNT * EACH && !GET(file, kAudioFilePropertyAudioDataPacketCount, there) && there == COUNT);
    CHECK(!AudioFileReadPacketData(file, false, &size, &is, COUNT - 1, &n, some) && n == 1 && size == EACH && !AudioFileClose(file));
    free(are);
    free(some);
    free(l->tail);
    free(l);
}

/* ---- what is not written ---- */

static void refused(void) {
    NSData *text = [@"Something else that is dear to someone." dataUsingEncoding:NSUTF8StringEncoding];
    NSURL *url = place(@"m4a");
    CHECK([text writeToURL:url atomically:NO]);
    for (int i = 0; i < 12; i++) {
        AudioStreamBasicDescription f = coded(44100, 2);
        UInt32 type = 'm4af';
        AudioFileID file = (AudioFileID)1;
        if (i == 0) f.mSampleRate = 44000;
        if (i == 1) f.mSampleRate = 0;
        if (i == 2) f.mSampleRate = NAN;
        if (i == 3) f.mChannelsPerFrame = 0;
        if (i == 4) f.mChannelsPerFrame = 7;
        if (i == 5) f.mFormatFlags = 5; /* HE-AAC */
        if (i == 6) f.mFramesPerPacket = 960;
        if (i == 7) f.mFormatID = 'aach';
        if (i == 8) f = floats(44100, 2);
        if (i == 9) type = 'caff';
        if (i == 10) type = 'WAVE';
        if (i == 11) type = 'adts';
        CHECK(AudioFileCreateWithURL((__bridge CFURLRef)url, type, &f, kAudioFileFlags_EraseFile, &file) == (i == 11 ? kAudioFileUnsupportedFileTypeError : kAudioFileUnsupportedDataFormatError) && !file);
        CHECK([[NSData dataWithContentsOfURL:url] isEqual:text]);
    }
    const AudioStreamBasicDescription f = coded(44100, 2);
    ExtAudioFileRef file;
    CHECK(ExtAudioFileCreateWithURL((__bridge CFURLRef)url, 'm4af', &f, NULL, 0, &file) == kAudioFilePermissionsError && !file && [[NSData dataWithContentsOfURL:url] isEqual:text]);
    float some[400] = {0};
    file = creates(url, 'm4af', f, NULL);
    CHECK(gives(file, some, 2, 200) == kExtAudioFileError_InvalidOperationOrder && client(file, f) == kExtAudioFileError_NonPCMClientFormat && !client(file, floats(44100, 2)));
    CHECK(!gives(file, some, 2, 200) && client(file, floats(48000, 2)) == kExtAudioFileError_InvalidOperationOrder && !gives(file, some, 2, 200) && told(file) == 400 && !ExtAudioFileDispose(file));
    free(heard(url, 44100, 2, 400));
    file = creates(url, 'm4af', f, NULL);
    CHECK(!client(file, floats(44100, 2)) && !ExtAudioFileDispose(file)); /* nothing in it */
    free(heard(url, 44100, 2, 0));
}
static void kinds(void) {
    UInt32 types[16], size = sizeof types, bytes = sizeof(AudioStreamBasicDescription);
    CHECK(!AudioFileGetGlobalInfo(kAudioFileGlobalInfo_WritableTypes, 0, NULL, &size, types));
    for (int i = 0; i < 3; i++) {
        const AudioFileTypeAndFormatID both = {i == 0 ? 'm4af' : i == 1 ? 'm4bf' : 'mp4f', AAC}, plain = {both.mFileType, kAudioFormatLinearPCM};
        AudioStreamBasicDescription f;
        BOOL found = NO;
        for (UInt32 t = 0; t < size / 4; t++) found |= types[t] == both.mFileType;
        CHECK(found && !AudioFileGetGlobalInfo(kAudioFileGlobalInfo_AvailableStreamDescriptionsForFormat, sizeof both, &both, &bytes, &f) && bytes == sizeof f && f.mFormatID == AAC && f.mFramesPerPacket == 1024);
        CHECK(AudioFileGetGlobalInfoSize(kAudioFileGlobalInfo_AvailableStreamDescriptionsForFormat, sizeof plain, &plain, &bytes) == kAudioFileUnsupportedDataFormatError);
    }
}

/* Files for another decoder: NAME, and NAME.raw with the frames as floats. */
static void leave(void) {
    for (int i = 0; i < SHAPES; i++) {
        const struct shape is = shapes[i];
        NSURL *url = [NSURL fileURLWithPath:[folder stringByAppendingPathComponent:[NSString stringWithFormat:@"aac%d-%u-%u.%@", i, (unsigned)is.channels, (unsigned)is.rate, extension_of(is.type)]]];
        float *all = tones(is.rate, is.channels, is.frames);
        leave_file(url, is, all);
        CHECK([[NSData dataWithBytesNoCopy:all length:is.frames * is.channels * 4] writeToURL:[url URLByAppendingPathExtension:@"raw"] atomically:NO]);
    }
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc == 3 && !strcmp(argv[1], "write")) {
            folder = @(argv[2]);
            leave();
            return 0;
        }
        folder = [NSTemporaryDirectory() stringByAppendingPathComponent:[@"bitten-aac-" stringByAppendingString:NSUUID.UUID.UUIDString]];
        CHECK([NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL]);
        for (int i = 0; i < SHAPES; i++) encodes(shapes[i]);
        converts();
        orders();
        av();
        raw();
        long_one();
        refused();
        kinds();
        [NSFileManager.defaultManager removeItemAtPath:folder error:NULL];
    }
    puts("aac written ok");
    return 0;
}
