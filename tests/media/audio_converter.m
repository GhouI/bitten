/* AVAudioConverter: PCM into PCM sample by sample, rates, channels, priming, what the input block
 * may say, and AAC both ways. */
#import <AVFAudio/AVFAudio.h>
#include "aac_files.h"
#include "../c/mp3_samples.h"
#define EACH(i, n) for (int i = 0; i < (int)(n); i++)

typedef AVAudioPCMBuffer Buffer;
typedef AVAudioCompressedBuffer Packets;
enum { Data = AVAudioConverterOutputStatus_HaveData, Dry = AVAudioConverterOutputStatus_InputRanDry, End = AVAudioConverterOutputStatus_EndOfStream, Failed = AVAudioConverterOutputStatus_Error };

static AVAudioFormat *kind(AVAudioCommonFormat common, double rate, UInt32 channels, BOOL interleaved) {
    return [[AVAudioFormat alloc] initWithCommonFormat:common sampleRate:rate channels:channels interleaved:interleaved];
}
static AVAudioFormat *floats(double rate, UInt32 channels) { return kind(AVAudioPCMFormatFloat32, rate, channels, NO); }
static AVAudioFormat *layout(double rate, UInt32 tag) { return [[AVAudioFormat alloc] initStandardFormatWithSampleRate:rate channelLayout:[AVAudioChannelLayout layoutWithLayoutTag:tag]]; }
static Buffer *room(AVAudioFormat *format, UInt32 frames) { return [[Buffer alloc] initWithPCMFormat:format frameCapacity:frames]; }
static uint8_t *place(Buffer *b, UInt32 frame, UInt32 channel) {
    const AudioStreamBasicDescription *f = b.format.streamDescription;
    const BOOL together = b.format.interleaved;
    return (uint8_t *)b.audioBufferList->mBuffers[together ? 0 : channel].mData + frame * f->mBytesPerFrame + (together ? channel * f->mBitsPerChannel / 8 : 0);
}
/* In steps of a sixteen-bit sample, which every kind has. */
static double get(Buffer *b, UInt32 frame, UInt32 channel) {
    const void *p = place(b, frame, channel);
    switch (b.format.commonFormat) {
    case AVAudioPCMFormatFloat32: return *(const float *)p * 32768.0;
    case AVAudioPCMFormatFloat64: return *(const double *)p * 32768;
    case AVAudioPCMFormatInt16: return *(const int16_t *)p;
    default: return *(const int32_t *)p / 65536.0;
    }
}
static void put(Buffer *b, UInt32 frame, UInt32 channel, double v) {
    void *p = place(b, frame, channel);
    switch (b.format.commonFormat) {
    case AVAudioPCMFormatFloat32: *(float *)p = (float)(v / 32768); break;
    case AVAudioPCMFormatFloat64: *(double *)p = v / 32768; break;
    case AVAudioPCMFormatInt16: *(int16_t *)p = (int16_t)v; break;
    default: *(int32_t *)p = (int32_t)(v * 65536);
    }
}
static Buffer *made(AVAudioFormat *format, UInt32 frames, double (^wave)(UInt32 frame, UInt32 channel)) {
    Buffer *b = room(format, frames);
    b.frameLength = frames;
    EACH(i, frames) EACH(c, format.channelCount) put(b, (UInt32)i, (UInt32)c, wave((UInt32)i, (UInt32)c));
    return b;
}
static Buffer *piece(Buffer *all, UInt32 at, UInt32 frames) { return made(all.format, frames, ^(UInt32 i, UInt32 c) { return get(all, at + i, c); }); }
static uint32_t dice(uint32_t *seed) { return *seed = *seed * 1103515245 + 12345, *seed >> 16; }
static AVAudioConverter *converter(AVAudioFormat *from, AVAudioFormat *to) {
    AVAudioConverter *c = [[AVAudioConverter alloc] initFromFormat:from toFormat:to];
    CHECK(c && c.inputFormat == from && c.outputFormat == to);
    return c;
}
/* All of a sound, in and out in pieces of any size, with a wait here and there. */
static Buffer *run(AVAudioConverter *c, Buffer *in, uint32_t seed) {
    __block uint32_t random = seed;
    __block UInt32 at = 0;
    Buffer *all = room(c.outputFormat, (UInt32)(in.frameLength * c.outputFormat.sampleRate / c.inputFormat.sampleRate) + 2000);
    UInt32 made = 0;
    AVAudioConverterInputBlock block = ^AVAudioBuffer *(AVAudioPacketCount asked, AVAudioConverterInputStatus *said) {
        CHECK(asked);
        if (at == in.frameLength) return *said = AVAudioConverterInputStatus_EndOfStream, nil;
        if (dice(&random) % 5 == 0) return *said = AVAudioConverterInputStatus_NoDataNow, nil;
        const UInt32 n = MIN(1 + dice(&random) % 1500, in.frameLength - at);
        *said = AVAudioConverterInputStatus_HaveData;
        at += n;
        return piece(in, at - n, n);
    };
    for (;;) @autoreleasepool {
        Buffer *out = room(c.outputFormat, 1 + dice(&random) % 900);
        NSError *error = nil;
        const AVAudioConverterOutputStatus status = [c convertToBuffer:out error:&error withInputFromBlock:block];
        CHECK(!error && status != Failed && (status != End || !out.frameLength) && (status != Data || out.frameLength == out.frameCapacity || at == in.frameLength));
        all.frameLength = made + out.frameLength;
        EACH(i, out.frameLength) EACH(ch, out.format.channelCount) put(all, made + (UInt32)i, (UInt32)ch, get(out, (UInt32)i, (UInt32)ch));
        made += out.frameLength;
        if (status == End) return all;
    }
}

static void samples(void) {
    /* every sixteen-bit value there is, and its complement, in each kind and out again */
    double (^ramp)(UInt32, UInt32) = ^(UInt32 i, UInt32 c) { return c ? -1.0 - ((double)i - 32768) : (double)i - 32768; };
    for (AVAudioCommonFormat a = AVAudioPCMFormatFloat32; a <= AVAudioPCMFormatInt32; a++)
        for (AVAudioCommonFormat b = AVAudioPCMFormatFloat32; b <= AVAudioPCMFormatInt32; b++)
            EACH(way, 4) @autoreleasepool {
                AVAudioConverter *c = converter(kind(a, 48000, 2, way & 1), kind(b, 48000, 2, way >> 1));
                Buffer *in = made(c.inputFormat, 65536, ramp), *out = room(c.outputFormat, 65536 + 5);
                NSError *error = nil;
                CHECK([c convertToBuffer:out fromBuffer:in error:&error] && !error && out.frameLength == 65536);
                EACH(i, 65536) CHECK(get(out, (UInt32)i, 0) == i - 32768 && get(out, (UInt32)i, 1) == 32767 - i);
                Buffer *again = run(c, piece(in, 20000, 9000), (uint32_t)(a * 16 + b * 4) + (uint32_t)way + 1);
                CHECK(again.frameLength == 9000);
                EACH(i, 9000) CHECK(get(again, (UInt32)i, 0) == i - 12768 && get(again, (UInt32)i, 1) == 12767 - i);
            }
    /* too loud, and between two steps */
    AVAudioConverter *c = converter(floats(48000, 1), kind(AVAudioPCMFormatInt16, 48000, 1, YES));
    const float loud[] = {2, -2, 1, -1, 0.5f, 100.4f / 32768, -100.6f / 32768, NAN};
    const int16_t is[] = {32767, -32768, 32767, -32768, 16384, 100, -101, 0};
    Buffer *in = room(c.inputFormat, 8), *out = room(c.outputFormat, 8);
    in.frameLength = 8;
    memcpy(in.floatChannelData[0], loud, sizeof loud);
    CHECK([c convertToBuffer:out fromBuffer:in error:NULL] && out.frameLength == 8 && !memcmp(out.int16ChannelData[0], is, sizeof is));
    /* what a program makes for itself: 24 bits, the high byte first */
    const AudioStreamBasicDescription deep = {48000, kAudioFormatLinearPCM, kAudioFormatFlagIsBigEndian | kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked, 3, 1, 3, 1, 24, 0};
    c = converter(kind(AVAudioPCMFormatInt32, 48000, 1, NO), [[AVAudioFormat alloc] initWithStreamDescription:&deep]);
    in = room(c.inputFormat, 2);
    in.frameLength = 2;
    in.int32ChannelData[0][0] = 0x12345600;
    in.int32ChannelData[0][1] = -0x100;
    out = room(c.outputFormat, 2);
    CHECK([c convertToBuffer:out fromBuffer:in error:NULL] && !memcmp(out.audioBufferList->mBuffers[0].mData, "\x12\x34\x56\xff\xff\xff", 6));
    /* noise, if it is wanted: a quiet tone is then not lost, but in the average */
    c = converter(floats(48000, 1), kind(AVAudioPCMFormatInt16, 48000, 1, YES));
    in = made(c.inputFormat, 48000, ^(UInt32 i, UInt32 ch) { return 0.3; });
    out = room(c.outputFormat, 48000);
    CHECK(!c.dither && [c convertToBuffer:out fromBuffer:in error:NULL]);
    EACH(i, 48000) CHECK(!out.int16ChannelData[0][i]);
    c.dither = YES;
    CHECK(c.dither && [c convertToBuffer:out fromBuffer:in error:NULL]);
    double sum = 0;
    EACH(i, 48000) {
        CHECK(abs(out.int16ChannelData[0][i]) <= 1);
        sum += out.int16ChannelData[0][i];
    }
    CHECK(fabs(sum / 48000 - 0.3) < 0.02);
}

static double tone(double t, UInt32 channel) { return 8000 * sin(2 * M_PI * (channel ? 997 : 1500) * t); }
static double decibels(Buffer *b, UInt32 from, UInt32 to, double rate, double late) {
    double most = 0;
    for (UInt32 i = from; i < to; i++) EACH(c, b.format.channelCount) most = fmax(most, fabs(get(b, i, (UInt32)c) - tone(i / rate - late, (UInt32)c)));
    return 20 * log10(most / 32768);
}
static void rates(void) {
    static const double pairs[][2] = {{44100, 48000}, {48000, 44100}, {48000, 16000}, {16000, 48000}, {8000, 44100}, {96000, 48000}, {44100, 22050}, {48000, 44099.5}};
    EACH(p, sizeof pairs / sizeof *pairs) @autoreleasepool {
        const double from = pairs[p][0], to = pairs[p][1];
        Buffer *in = made(floats(from, 2), (UInt32)from / 2, ^(UInt32 i, UInt32 c) { return tone(i / from, c); });
        AVAudioConverter *c = converter(in.format, floats(to, 2));
        Buffer *once = run(c, in, 1);
        const double frames = in.frameLength * to / from;
        CHECK(once.frameLength == (UInt32)ceil(frames - 1e-6));
        const double error = decibels(once, once.frameLength / 10, once.frameLength * 9 / 10, to, 0);
        if (error > -100) printf("%g to %g: %g dB\n", from, to, error);
        CHECK(error < -100);
        /* the same, however it comes, after a reset and in another converter */
        [c reset];
        Buffer *other = run(c, in, 77), *third = run(converter(in.format, floats(to, 2)), in, 12345);
        CHECK(other.frameLength == once.frameLength && third.frameLength == once.frameLength);
        const float most = to == 44099.5 ? 3e-8f : 0; /* where no two frames fall on the same place between two of the input */
        EACH(ch, 2) EACH(i, once.frameLength) CHECK(fabsf(other.floatChannelData[ch][i] - once.floatChannelData[ch][i]) <= most && fabsf(third.floatChannelData[ch][i] - once.floatChannelData[ch][i]) <= most);
    }
    /* a buffer to a buffer is for one rate */
    AVAudioConverter *c = converter(floats(44100, 1), floats(48000, 1));
    NSError *error = nil;
    CHECK(![c convertToBuffer:room(floats(48000, 1), 100) fromBuffer:room(floats(44100, 1), 10) error:&error] && error.code == -50);
    c = converter(floats(48000, 1), kind(AVAudioPCMFormatInt16, 48000, 1, NO));
    Buffer *in = made(floats(48000, 1), 10, ^(UInt32 i, UInt32 ch) { return 1.0 * i; });
    CHECK(![c convertToBuffer:room(c.outputFormat, 9) fromBuffer:in error:&error] && error.code == -50); /* no room */
    CHECK(![c convertToBuffer:room(floats(48000, 1), 10) fromBuffer:in error:&error] && error.code == -50); /* another format */
}

/* One buffer, and then what is said. */
static AVAudioConverterInputBlock once(AVAudioBuffer *buffer, AVAudioConverterInputStatus then) {
    __block AVAudioBuffer *left = buffer;
    return ^AVAudioBuffer *(AVAudioPacketCount asked, AVAudioConverterInputStatus *said) {
        AVAudioBuffer *given = left;
        left = nil;
        *said = given ? AVAudioConverterInputStatus_HaveData : then;
        return given;
    };
}
static void statuses(void) {
    id none = nil;
    AVAudioFormat *mono = floats(48000, 1);
    double (^ramp)(UInt32, UInt32) = ^(UInt32 i, UInt32 c) { return i + 1.0; };
    AVAudioConverter *c = converter(mono, kind(AVAudioPCMFormatInt16, 48000, 1, NO));
    Buffer *out = room(c.outputFormat, 100), *in = made(mono, 250, ramp);
    __block int calls = 0;
    NSError *error = nil;
    /* one large buffer for several small ones; the block is not asked before it is used up, and the program may use it again */
    AVAudioConverterInputBlock give = once(in, AVAudioConverterInputStatus_NoDataNow);
    AVAudioConverterInputBlock block = ^AVAudioBuffer *(AVAudioPacketCount asked, AVAudioConverterInputStatus *said) {
        calls++;
        CHECK(asked == (calls == 1 ? 100 : 50));
        return give(asked, said);
    };
    CHECK([c convertToBuffer:out error:&error withInputFromBlock:block] == Data && out.frameLength == 100 && out.int16ChannelData[0][99] == 100 && calls == 1);
    EACH(i, 250) in.floatChannelData[0][i] = 0;
    CHECK([c convertToBuffer:out error:&error withInputFromBlock:block] == Data && out.frameLength == 100 && out.int16ChannelData[0][99] == 200 && calls == 1);
    CHECK([c convertToBuffer:out error:&error withInputFromBlock:block] == Dry && out.frameLength == 50 && out.int16ChannelData[0][49] == 250 && calls == 2 && !error);
    /* dry is not the end */
    CHECK([c convertToBuffer:out error:&error withInputFromBlock:once(nil, AVAudioConverterInputStatus_NoDataNow)] == Dry && !out.frameLength);
    CHECK([c convertToBuffer:out error:&error withInputFromBlock:once(room(mono, 5), AVAudioConverterInputStatus_EndOfStream)] == Dry && !out.frameLength); /* nothing in it */
    CHECK([c convertToBuffer:out error:&error withInputFromBlock:once(made(mono, 100, ramp), AVAudioConverterInputStatus_NoDataNow)] == Data && out.frameLength == 100);
    CHECK([c convertToBuffer:out error:&error withInputFromBlock:once(made(mono, 30, ramp), AVAudioConverterInputStatus_EndOfStream)] == Data && out.frameLength == 30);
    /* the end is, until the converter is reset */
    CHECK([c convertToBuffer:out error:&error withInputFromBlock:once(in, AVAudioConverterInputStatus_EndOfStream)] == End && !out.frameLength && !error);
    [c reset];
    CHECK([c convertToBuffer:out error:&error withInputFromBlock:once(made(mono, 100, ramp), AVAudioConverterInputStatus_EndOfStream)] == Data && out.int16ChannelData[0][0] == 1);
    /* what a reset forgets */
    CHECK([c convertToBuffer:out error:&error withInputFromBlock:once(made(mono, 150, ramp), AVAudioConverterInputStatus_EndOfStream)] == Data);
    [c reset];
    CHECK([c convertToBuffer:out error:&error withInputFromBlock:once(made(mono, 10, ramp), AVAudioConverterInputStatus_NoDataNow)] == Dry && out.frameLength == 10 && out.int16ChannelData[0][0] == 1);
    /* mistakes: a buffer of another kind either way, and none; it goes on after them */
    CHECK([c convertToBuffer:out error:&error withInputFromBlock:once(room(floats(44100, 1), 0), AVAudioConverterInputStatus_NoDataNow)] == Failed && error.code == -50 && !out.frameLength);
    CHECK([c convertToBuffer:room(mono, 5) error:&error withInputFromBlock:once(in, AVAudioConverterInputStatus_NoDataNow)] == Failed && error.code == -50);
    CHECK([c convertToBuffer:(Buffer *)none error:NULL withInputFromBlock:once(in, AVAudioConverterInputStatus_NoDataNow)] == Failed);
    CHECK([c convertToBuffer:out error:&error withInputFromBlock:once(made(mono, 100, ramp), AVAudioConverterInputStatus_NoDataNow)] == Data && !error);
    /* a copy is another buffer */
    Buffer *copy = [out copy], *second = [out mutableCopy];
    out.int16ChannelData[0][5] = -9;
    CHECK(copy != out && copy.frameLength == 100 && copy.frameCapacity == 100 && copy.int16ChannelData[0][5] == 6 && second.int16ChannelData[0][5] == 6 && [copy.format isEqual:out.format]);
    /* what there is no converter for */
    CHECK(![[AVAudioConverter alloc] initFromFormat:mono toFormat:(AVAudioFormat *)none]);
    static const UInt32 unknown[] = {'aach', 'aacp', 'aace', 'alac', 'opus', 'flac', 'ac-3', 'ima4', 'ulaw', '.mp3'};
    EACH(i, sizeof unknown / sizeof *unknown) {
        AVAudioFormat *coded = [[AVAudioFormat alloc] initWithStreamDescription:&(AudioStreamBasicDescription){.mSampleRate = 48000, .mFormatID = unknown[i], .mFramesPerPacket = 1024, .mChannelsPerFrame = 1}];
        CHECK(coded && ![[AVAudioConverter alloc] initFromFormat:mono toFormat:coded] && (unknown[i] == '.mp3' || ![[AVAudioConverter alloc] initFromFormat:coded toFormat:mono]));
    }
}

/* Where the first frame comes from, and what the converter waits for. */
static void priming(void) {
    AVAudioFormat *from = floats(48000, 1), *to = floats(24000, 1);
    AVAudioConverter *c = converter(from, to);
    CHECK(c.primeMethod == AVAudioConverterPrimeMethod_Normal && c.sampleRateConverterQuality == AVAudioQualityMax && [c.sampleRateConverterAlgorithm isEqual:AVSampleRateConverterAlgorithm_Normal]);
    const AVAudioConverterPrimeInfo info = c.primeInfo;
    CHECK(info.leadingFrames > 60 && info.trailingFrames == info.leadingFrames + 1 && info.trailingFrames < 200);
    const UInt32 lead = info.leadingFrames, trail = info.trailingFrames;
    double (^wave)(UInt32, UInt32) = ^(UInt32 i, UInt32 ch) { return tone(i / 48000.0, ch); };
    Buffer *in = made(from, 4800, wave), *out = room(to, 4800);
    /* normal: the first frame is the input's first, and the last waits for what comes after it */
    CHECK([c convertToBuffer:out error:NULL withInputFromBlock:once(in, AVAudioConverterInputStatus_NoDataNow)] == Dry && out.frameLength == (4800 - trail + 1) / 2);
    CHECK(decibels(out, 200, out.frameLength, 24000, 0) < -100);
    /* with what comes before it, it is right from the first frame on */
    c.primeMethod = AVAudioConverterPrimeMethod_Pre;
    [c reset];
    CHECK([c convertToBuffer:out error:NULL withInputFromBlock:once(in, AVAudioConverterInputStatus_NoDataNow)] == Dry && out.frameLength == (4800 - trail - lead + 1) / 2);
    CHECK(decibels(out, 0, out.frameLength, 24000, -(double)lead / 48000) < -100);
    /* without waiting each frame comes at once, but late */
    c.primeMethod = AVAudioConverterPrimeMethod_None;
    CHECK(c.primeMethod == AVAudioConverterPrimeMethod_None);
    [c reset];
    CHECK([c convertToBuffer:out error:NULL withInputFromBlock:once(in, AVAudioConverterInputStatus_NoDataNow)] == Dry && out.frameLength == 2400);
    CHECK(decibels(out, 200, 2400, 24000, (double)trail / 48000) < -100);
    CHECK([c convertToBuffer:out error:NULL withInputFromBlock:once(nil, AVAudioConverterInputStatus_EndOfStream)] == Data && out.frameLength == (trail + 1) / 2);
    c.primeMethod = (AVAudioConverterPrimeMethod)3;
    CHECK(c.primeMethod == AVAudioConverterPrimeMethod_None);
    const AVAudioConverterPrimeInfo none = converter(from, kind(AVAudioPCMFormatInt16, 48000, 1, NO)).primeInfo;
    CHECK(!none.leadingFrames && !none.trailingFrames);
}

static void channels(void) {
    double (^ramp)(UInt32, UInt32) = ^(UInt32 i, UInt32 c) { return 100.0 * (c + 1) + i; };
    double (^at)(AVAudioConverter *, UInt32) = ^(AVAudioConverter *c, UInt32 ch) {
        Buffer *out = room(c.outputFormat, 10);
        CHECK([c convertToBuffer:out fromBuffer:made(c.inputFormat, 10, ramp) error:NULL] && out.frameLength == 10);
        return get(out, 4, ch) - 4;
    };
    /* one goes everywhere; of too many the first are taken */
    AVAudioConverter *c = converter(floats(48000, 1), floats(48000, 2));
    CHECK(at(c, 0) == 100 && at(c, 1) == 100 && [c.channelMap isEqual:(@[ @0, @0 ])]);
    c.channelMap = @[ @(-1), @0 ];
    CHECK(at(c, 0) == -4 && at(c, 1) == 100 && [c.channelMap isEqual:(@[ @(-1), @0 ])]);
    c = converter(floats(48000, 2), floats(48000, 1));
    CHECK(at(c, 0) == 100 && !c.downmix);
    c.downmix = YES;
    CHECK(c.downmix && fabs(at(c, 0) - 150) < 0.01);
    c.downmix = NO;
    c.channelMap = @[ @1 ];
    CHECK(at(c, 0) == 200);
    c.channelMap = @[ @0, @1 ]; /* one too many */
    CHECK([c.channelMap isEqual:@[ @1 ]]);
    c = converter(floats(48000, 2), floats(48000, 3));
    CHECK([c.channelMap isEqual:(@[ @0, @1, @(-1) ])] && at(c, 2) == -4);
    /* by their names: L R C LFE Ls Rs into C L R Ls Rs LFE */
    c = converter(layout(48000, 121u << 16 | 6), layout(48000, 124u << 16 | 6));
    CHECK([c.channelMap isEqual:(@[ @2, @0, @1, @4, @5, @3 ])] && at(c, 0) == 300 && at(c, 5) == 400);
    /* and into two: the middle and the sides at half their power */
    c = converter(layout(48000, 121u << 16 | 6), layout(48000, 101u << 16 | 2));
    CHECK(at(c, 1) == 200);
    c.downmix = YES;
    CHECK(fabs(at(c, 0) + 4 - (104 + (304 + 504) * M_SQRT1_2)) < 0.01 && fabs(at(c, 1) + 4 - (204 + (304 + 604) * M_SQRT1_2)) < 0.01);
}

/* ---- AAC ---- */

static AVAudioFormat *aac(double rate, UInt32 channels) {
    return [[AVAudioFormat alloc] initWithSettings:@{AVFormatIDKey : @(kAudioFormatMPEG4AAC), AVSampleRateKey : @(rate), AVNumberOfChannelsKey : @(channels)}];
}
/* All packets, in buffers of `each`. */
static NSArray<Packets *> *encode(AVAudioConverter *c, AVAudioConverterInputBlock block, UInt32 each) {
    NSMutableArray *all = [NSMutableArray array];
    for (;;) {
        Packets *p = [[Packets alloc] initWithFormat:c.outputFormat packetCapacity:each maximumPacketSize:c.maximumOutputPacketSize];
        NSError *error = nil;
        const AVAudioConverterOutputStatus status = [c convertToBuffer:p error:&error withInputFromBlock:block];
        CHECK(status != Failed && !error && (status != End || (!p.packetCount && !p.byteLength)));
        uint32_t bytes = 0;
        EACH(i, p.packetCount) {
            CHECK(p.packetDescriptions[i].mStartOffset == bytes && p.packetDescriptions[i].mDataByteSize);
            bytes += p.packetDescriptions[i].mDataByteSize;
        }
        CHECK(bytes == p.byteLength);
        if (p.packetCount) [all addObject:p];
        if (status == End) return all;
    }
}
static AVAudioConverterInputBlock packets_of(NSArray<Packets *> *all) {
    __block NSUInteger next = 0;
    return ^AVAudioBuffer *(AVAudioPacketCount asked, AVAudioConverterInputStatus *said) {
        *said = next < all.count ? AVAudioConverterInputStatus_HaveData : AVAudioConverterInputStatus_EndOfStream;
        return next < all.count ? all[next++] : nil;
    };
}
static Buffer *decode(AVAudioConverter *c, NSArray<Packets *> *all, UInt32 each) {
    Buffer *whole = room(c.outputFormat, 200000), *out = room(c.outputFormat, each);
    AVAudioConverterInputBlock block = packets_of(all);
    for (;;) {
        NSError *error = nil;
        const AVAudioConverterOutputStatus status = [c convertToBuffer:out error:&error withInputFromBlock:block];
        CHECK(status == Data || status == End);
        const UInt32 had = whole.frameLength;
        whole.frameLength = had + out.frameLength;
        EACH(i, out.frameLength) EACH(ch, out.format.channelCount) put(whole, had + (UInt32)i, (UInt32)ch, get(out, (UInt32)i, (UInt32)ch));
        if (status == End) return whole;
    }
}
static void coding(void) {
    AVAudioFormat *stereo = kind(AVAudioPCMFormatFloat32, RATE, 2, YES), *coded = aac(RATE, 2);
    Buffer *in = room(stereo, FRAMES);
    in.frameLength = FRAMES;
    EACH(i, 2 * FRAMES) in.floatChannelData[0][i] = wave(i / 2, i & 1);
    AVAudioConverter *c = converter(stereo, coded);
    CHECK(c.bitRate == 128000 && c.maximumOutputPacketSize == 1536 && [c.availableEncodeBitRates containsObject:@192000] && [c.applicableEncodeBitRates containsObject:@96000]);
    CHECK([c.availableEncodeSampleRates containsObject:@44100.0] && [c.applicableEncodeSampleRates containsObject:@48000.0] && [c.availableEncodeChannelLayoutTags isEqual:@[ @(101u << 16 | 2) ]]);
    c.bitRate = 1;
    CHECK(c.bitRate == 16000); /* the least there is */
    c.bitRate = 192000;
    c.bitRateStrategy = AVAudioBitRateStrategy_Constant;
    CHECK(c.bitRate == 192000 && [c.bitRateStrategy isEqual:AVAudioBitRateStrategy_Constant] && c.magicCookie.length > 30);
    NSArray<Packets *> *all = encode(c, once(in, AVAudioConverterInputStatus_EndOfStream), 7);
    UInt32 count = 0;
    for (Packets *p in all) count += p.packetCount;
    const AVAudioConverterPrimeInfo info = c.primeInfo;
    CHECK(info.leadingFrames == PRIMING && count * 1024 == info.leadingFrames + FRAMES + info.trailingFrames && all[0].packetCount == 7);
    /* the same packets as AudioConverter itself makes, also from other pieces and after a reset */
    NSData *cookie;
    NSArray<NSData *> *same = encoded(&cookie);
    CHECK(same.count == count && [cookie isEqual:c.magicCookie]);
    [c reset];
    __block UInt32 at = 0;
    NSArray<Packets *> *again = encode(c, ^AVAudioBuffer *(AVAudioPacketCount asked, AVAudioConverterInputStatus *said) {
        const UInt32 n = MIN(333, FRAMES - at);
        *said = n ? AVAudioConverterInputStatus_HaveData : AVAudioConverterInputStatus_EndOfStream;
        at += n;
        return n ? piece(in, at - n, n) : nil;
    }, 1);
    CHECK(again.count == count);
    EACH(i, count) {
        Packets *p = all[(NSUInteger)i / 7], *q = again[(NSUInteger)i];
        const AudioStreamPacketDescription d = p.packetDescriptions[i % 7];
        CHECK(same[(NSUInteger)i].length == d.mDataByteSize && !memcmp(same[(NSUInteger)i].bytes, (char *)p.data + d.mStartOffset, d.mDataByteSize));
        CHECK(q.byteLength == d.mDataByteSize && !memcmp(q.data, same[(NSUInteger)i].bytes, d.mDataByteSize));
    }
    /* and back, whose first frames are the encoder's own */
    AVAudioConverter *back = converter(coded, stereo);
    CHECK(!back.bitRate && !back.availableEncodeBitRates && !back.availableEncodeSampleRates && !back.magicCookie && !back.bitRateStrategy && !back.availableEncodeChannelLayoutTags);
    back.magicCookie = [NSData dataWithBytes:"no" length:2];
    CHECK(!back.magicCookie);
    back.magicCookie = cookie;
    CHECK([back.magicCookie isEqual:cookie]);
    Buffer *out = decode(back, all, 700);
    CHECK(out.frameLength == count * 1024);
    const double good = match(out.floatChannelData[0] + 2 * PRIMING, FRAMES, 0);
    printf("AAC: %.1f dB\n", good);
    CHECK(good > 30);
    [back reset];
    Buffer *twice = decode(back, again, 5000);
    CHECK(twice.frameLength == out.frameLength && !memcmp(twice.floatChannelData[0], out.floatChannelData[0], out.frameLength * 8));
    /* a damaged packet is an error, and the only one lost */
    [back reset];
    Packets *bad = [again[4] copy];
    CHECK(bad.packetCount == 1 && bad.byteLength == again[4].byteLength && bad.data != again[4].data && !memcmp(bad.data, again[4].data, bad.byteLength));
    memset(bad.data, 0xff, bad.byteLength);
    NSMutableArray *some = [[again subarrayWithRange:NSMakeRange(0, 8)] mutableCopy];
    some[4] = bad;
    AVAudioConverterInputBlock block = packets_of(some);
    NSError *error = nil;
    Buffer *part = room(stereo, 20000);
    CHECK([back convertToBuffer:part error:&error withInputFromBlock:block] == Failed && error.code == 'bada' && part.frameLength == 4096 && !memcmp(part.floatChannelData[0], out.floatChannelData[0], 4096 * 8));
    CHECK([back convertToBuffer:part error:&error withInputFromBlock:block] == Data && !error && part.frameLength == 3 * 1024);
    CHECK(match(part.floatChannelData[0] + 2 * 1024, 2 * 1024, 5 * 1024) > 30);
    /* one that says it is longer than there is */
    [back reset];
    bad = [again[0] copy];
    bad.packetDescriptions[0].mDataByteSize += 9;
    CHECK([back convertToBuffer:part error:&error withInputFromBlock:packets_of(@[ bad ])] == Failed && error.code == -50 && !part.frameLength);
    /* with the rate, kind and channels changed on the way: 44.1 kHz, sixteen bits, into 48 kHz, and back into one channel at 16 kHz */
    AVAudioFormat *plain = kind(AVAudioPCMFormatInt16, 44100, 1, NO);
    c = converter(plain, coded);
    c.bitRate = 192000;
    all = encode(c, once(made(plain, 44100, ^(UInt32 i, UInt32 ch) { return rint(tone(i / 44100.0, 0)); }), AVAudioConverterInputStatus_EndOfStream), 3);
    back = converter(coded, floats(16000, 1));
    out = decode(back, all, 1024);
    CHECK(out.frameLength >= (48000 + PRIMING) / 3 && decibels(out, 2000, 15000, 16000, (double)PRIMING / 48000) < -50);
    /* six channels, each where its name says */
    AVAudioFormat *six = layout(48000, 121u << 16 | 6);
    c = converter(six, aac(48000, 6));
    CHECK([c.channelMap isEqual:(@[ @2, @0, @1, @4, @5, @3 ])]);
    all = encode(c, once(made(six, 9600, ^(UInt32 i, UInt32 ch) { return ch == 3 ? 0 : 6000 * sin(2 * M_PI * 300 * (ch + 1) * i / 48000); }), AVAudioConverterInputStatus_EndOfStream), 5);
    out = decode(converter(aac(48000, 6), six), all, 999);
    EACH(ch, 6) {
        double noise = 0;
        EACH(i, 7000) noise = fmax(noise, fabs(get(out, (UInt32)i + PRIMING + 1000, (UInt32)ch) - (ch == 3 ? 0 : 6000 * sin(2 * M_PI * 300 * (ch + 1) * (i + 1000) / 48000))));
        CHECK(noise < 300);
    }
    /* no room for a packet, and no such buffer */
    Packets *tiny = [[Packets alloc] initWithFormat:c.outputFormat packetCapacity:1 maximumPacketSize:10];
    [c reset];
    CHECK([c convertToBuffer:tiny error:&error withInputFromBlock:once(room(six, 5), AVAudioConverterInputStatus_EndOfStream)] == Failed && error.code == 'otsz' && !tiny.packetCount && !tiny.byteLength);
    int raised = 0;
    @try { (void)[[Packets alloc] initWithFormat:six packetCapacity:1 maximumPacketSize:10]; } @catch (NSException *e) { raised++; }
    @try { (void)[[Packets alloc] initWithFormat:coded packetCapacity:1]; } @catch (NSException *e) { raised++; }
    CHECK(raised == 2);
}

/* Layer III, one packet of 78 or 79 bytes after another, against another decoder's samples. */
static void layer3(void) {
    AVAudioFormat *coded = [[AVAudioFormat alloc] initWithSettings:@{AVFormatIDKey : @(kAudioFormatMPEGLayer3), AVSampleRateKey : @22050, AVNumberOfChannelsKey : @1}];
    const UInt32 count = sizeof half_stream / 78;
    Packets *all = [[Packets alloc] initWithFormat:coded packetCapacity:count maximumPacketSize:79];
    uint32_t at = 0;
    for (UInt32 i = 0; at + 78 <= sizeof half_stream; i++) {
        const uint32_t size = 78 + (half_stream[at + 2] >> 1 & 1);
        all.packetDescriptions[i] = (AudioStreamPacketDescription){at, 0, size};
        all.packetCount = i + 1;
        at += size;
    }
    all.byteLength = sizeof half_stream;
    memcpy(all.data, half_stream, sizeof half_stream);
    CHECK(at == sizeof half_stream);
    Buffer *out = decode(converter(coded, floats(22050, 1)), @[ all ], 500);
    CHECK(out.frameLength == all.packetCount * 576);
    EACH(i, sizeof half_samples / sizeof *half_samples) CHECK(fabs(get(out, (UInt32)i * STEP, 0) - half_samples[i]) < 1.01);
}

int main(void) {
    @autoreleasepool {
        samples();
        rates();
        statuses();
        priming();
        channels();
        coding();
        layer3();
    }
    printf("audio converter ok\n");
    return 0;
}
