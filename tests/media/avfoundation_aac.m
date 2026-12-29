/* AAC-LC in MPEG-4 files and ADTS streams: read, trimmed, sought and played
 * as sound in WAVE files is, and what cannot be decoded refused. */
#import <AVFoundation/AVFoundation.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

typedef struct OpaqueAudioConverter *AudioConverterRef;
typedef OSStatus (*Input)(AudioConverterRef, UInt32 *, AudioBufferList *, AudioStreamPacketDescription **, void *);
extern OSStatus AudioConverterNew(const AudioStreamBasicDescription *, const AudioStreamBasicDescription *, AudioConverterRef *), AudioConverterDispose(AudioConverterRef);
extern OSStatus AudioConverterFillComplexBuffer(AudioConverterRef, Input, void *, UInt32 *, AudioBufferList *, AudioStreamPacketDescription *);
extern OSStatus AudioConverterGetProperty(AudioConverterRef, UInt32, UInt32 *, void *), AudioConverterSetProperty(AudioConverterRef, UInt32, UInt32, const void *);

static BOOL until(BOOL (^done)(void)) {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:20];
    while (!done() && limit.timeIntervalSinceNow > 0)
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.005]];
    return done();
}

/* Half a second of a tone on each side, whose pitch and loudness say when it is. */
enum { RATE = 48000, FRAMES = 24000, PRIMING = 1024 };
static float wave(int64_t frame, int side) {
    double t = (double)frame / RATE;
    return (float)((0.1 + 0.4 * t) * sin(2 * M_PI * (side ? 500 + 400 * t : 300 + 900 * t) * t));
}
static OSStatus supply(AudioConverterRef converter, UInt32 *packets, AudioBufferList *list, AudioStreamPacketDescription **descriptions, void *context) {
    static float some[2048];
    int64_t *at = context;
    UInt32 n = 0;
    for (; n < *packets && n < 1024 && *at < FRAMES; n++, ++*at) for (int side = 0; side < 2; side++) some[2 * n + (UInt32)side] = wave(*at, side);
    list->mBuffers[0] = (AudioBuffer){2, n * 8, some};
    *packets = n;
    return 0;
}
static NSArray<NSData *> *encoded(NSData **cookie) {
    const AudioStreamBasicDescription from = {RATE, kAudioFormatLinearPCM, kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, 8, 1, 8, 2, 32, 0};
    const AudioStreamBasicDescription to = {.mFormatID = kAudioFormatMPEG4AAC, .mChannelsPerFrame = 2};
    AudioConverterRef converter;
    UInt32 rate = 192000, size = 64;
    uint8_t bytes[1536];
    CHECK(!AudioConverterNew(&from, &to, &converter) && !AudioConverterSetProperty(converter, 'brat', 4, &rate));
    CHECK(!AudioConverterGetProperty(converter, 'cmgc', &size, bytes));
    *cookie = [NSData dataWithBytes:bytes length:size];
    NSMutableArray *packets = [NSMutableArray array];
    for (int64_t at = 0;;) {
        AudioBufferList list = {1, {{2, sizeof bytes, bytes}}};
        AudioStreamPacketDescription described;
        UInt32 one = 1;
        CHECK(!AudioConverterFillComplexBuffer(converter, supply, &at, &one, &list, &described));
        if (!one) break;
        [packets addObject:[NSData dataWithBytes:bytes length:described.mDataByteSize]];
    }
    AudioConverterDispose(converter);
    return packets;
}

/* ---- files ---- */

static NSData *number(uint32_t v) {
    v = __builtin_bswap32(v);
    return [NSData dataWithBytes:&v length:4];
}
static NSData *box(const char *type, NSArray<NSData *> *parts) {
    NSMutableData *all = [NSMutableData data];
    for (NSData *part in parts) [all appendData:part];
    NSMutableData *made = [number((uint32_t)all.length + 8) mutableCopy];
    [made appendBytes:type length:4];
    [made appendData:all];
    return made;
}
static NSData *numbers(int count, ...) {
    NSMutableData *all = [NSMutableData data];
    va_list list;
    va_start(list, count);
    while (count--) [all appendData:number(va_arg(list, uint32_t))];
    va_end(list);
    return all;
}
struct kind { const char *handler, *entry; uint32_t edits, start; const char *note; };
static NSData *movie(NSArray<NSData *> *packets, NSData *cookie, struct kind kind) {
    NSMutableData *sound = [NSMutableData data], *sizes = [numbers(3, 0, 0, (uint32_t)packets.count) mutableCopy];
    for (NSData *packet in packets) {
        [sound appendData:packet];
        [sizes appendData:number((uint32_t)packet.length)];
    }
    NSData *head = box("ftyp", @[ [@"M4A " dataUsingEncoding:NSASCIIStringEncoding], numbers(1, 0) ]);
    /* seven packets in a chunk, but for the last */
    uint32_t full = (uint32_t)packets.count / 7, left = (uint32_t)packets.count % 7, offset = (uint32_t)head.length + 8;
    NSMutableData *chunks = [numbers(2, 0, full + (left > 0)) mutableCopy];
    for (uint32_t i = 0; i < packets.count; offset += (uint32_t)packets[i++].length) if (i % 7 == 0) [chunks appendData:number(offset)];
    NSMutableData *entry = [NSMutableData dataWithLength:28];
    ((uint8_t *)entry.mutableBytes)[7] = 1;
    ((uint8_t *)entry.mutableBytes)[17] = 2;
    ((uint8_t *)entry.mutableBytes)[19] = 16;
    NSData *table = box("stbl", @[
        box("stsd", @[ numbers(2, 0, 1), box(kind.entry, @[ entry, box("esds", @[ number(0), cookie ]) ]) ]),
        box("stts", @[ numbers(4, 0, 1, (uint32_t)packets.count, 1024) ]),
        left ? box("stsc", @[ numbers(8, 0, 2, 1, 7, 1, full + 1, left, 1) ]) : box("stsc", @[ numbers(5, 0, 1, 1, 7, 1) ]),
        box("stsz", @[ sizes ]), box("stco", @[ chunks ]),
    ]);
    NSMutableData *handler = [numbers(2, 0, 0) mutableCopy];
    [handler appendBytes:kind.handler length:4];
    [handler appendData:numbers(3, 0, 0, 0)];
    /* the movie's clock ticks in milliseconds */
    NSMutableData *edits = [numbers(2, 0, kind.edits) mutableCopy];
    for (uint32_t i = 0; i < kind.edits; i++) [edits appendData:numbers(3, FRAMES * 1000 / RATE, kind.start, 0x10000)];
    NSData *track = box("trak", @[ box("edts", @[ box("elst", @[ edits ]) ]),
                                   box("mdia", @[ box("mdhd", @[ numbers(6, 0, 0, 0, RATE, (uint32_t)packets.count * 1024, 0) ]), box("hdlr", @[ handler ]), box("minf", @[ table ]) ]) ]);
    NSMutableData *file = [head mutableCopy];
    [file appendData:box("mdat", @[ sound ])];
    NSMutableData *name = [number(0) mutableCopy], *note = [numbers(2, 1, 0) mutableCopy];
    [name appendBytes:"iTunSMPB" length:8];
    if (kind.note) [note appendBytes:kind.note length:strlen(kind.note)];
    NSData *tags = box("udta", @[ box("meta", @[ number(0), box("ilst", @[ box("----", @[ box("mean", @[ number(0) ]), box("name", @[ name ]), box("data", @[ note ]) ]) ]) ]) ]);
    [file appendData:box("moov", @[ box("mvhd", @[ numbers(5, 0, 0, 0, 1000, FRAMES * 1000 / RATE) ]), track, tags ])];
    return file;
}
static NSData *stream(NSArray<NSData *> *packets) {
    NSMutableData *file = [NSMutableData dataWithBytes:"ID3\4\0\0\0\0\0\5tags." length:15];
    for (NSData *packet in packets) {
        size_t n = packet.length + 7;
        const uint8_t head[7] = {0xff, 0xf1, 1 << 6 | 3 << 2, (uint8_t)(2 << 6 | n >> 11), (uint8_t)(n >> 3), (uint8_t)(n << 5 | 0x1f), 0xfc};
        [file appendBytes:head length:7];
        [file appendData:packet];
    }
    return file;
}
static NSString *folder;
static AVURLAsset *asset(NSData *file, NSString *extension) {
    static int count;
    NSString *path = [folder stringByAppendingPathComponent:[NSString stringWithFormat:@"%d.%@", count++, extension]];
    CHECK([file writeToFile:path atomically:NO]);
    return [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:path] options:nil];
}

/* ---- */

static AVAssetReader *reader(AVAsset *asset, NSDictionary *settings, CMTimeRange range, AVAssetReaderTrackOutput **output) {
    AVAssetReader *reader = [AVAssetReader assetReaderWithAsset:asset error:NULL];
    *output = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:asset.tracks.firstObject outputSettings:settings];
    reader.timeRange = range;
    [reader addOutput:*output];
    CHECK([reader startReading]);
    return reader;
}
/* How well samples match the wave from a frame on, in decibels. */
static double match(const float *samples, int64_t frames, int64_t first) {
    double signal = 0, noise = 0;
    for (int64_t i = 0; i < 2 * frames; i++) {
        double s = wave(first + i / 2, i & 1), e = samples[i] - s;
        signal += s * s;
        noise += e * e;
    }
    return 10 * log10(signal / noise);
}
static const CMTimeRange whole = {{0, 1, 1, 0}, {0, 0, 5, 0}}; /* to positive infinity */
static NSDictionary *floats(void) { return @{AVFormatIDKey : @(kAudioFormatLinearPCM), AVLinearPCMIsFloatKey : @YES, AVLinearPCMBitDepthKey : @32}; }

static void decoded(AVAsset *asset, CMTimeRange range, int64_t first, int64_t frames, int64_t shift) {
    AVAssetReaderTrackOutput *output;
    AVAssetReader *from = reader(asset, floats(), range, &output);
    NSMutableData *all = [NSMutableData data];
    CMSampleBufferRef samples;
    while ((samples = [output copyNextSampleBuffer])) {
        CMBlockBufferRef data = CMSampleBufferGetDataBuffer(samples);
        size_t bytes = CMBlockBufferGetDataLength(data), had = all.length;
        CHECK(CMTimeCompare(CMSampleBufferGetPresentationTimeStamp(samples), CMTimeMake(first + (int64_t)had / 8, RATE)) == 0);
        [all increaseLengthBy:bytes];
        CHECK(!CMBlockBufferCopyDataBytes(data, 0, bytes, (uint8_t *)all.mutableBytes + had));
        CFRelease(samples);
    }
    CHECK(from.status == AVAssetReaderStatusCompleted && (int64_t)all.length == frames * 8);
    int64_t early = first < shift ? shift - first : 0; /* before the sound */
    double quality = match((const float *)all.bytes + 2 * early, MIN(frames - early, FRAMES), first + early - shift);
    if (quality < 30) printf("%g dB from %lld\n", quality, first);
    CHECK(quality > 30);
}
/* The packets themselves, and what is said to be left out of them. */
static void stored(AVAsset *asset, NSArray<NSData *> *packets, NSData *cookie) {
    AVAssetReaderTrackOutput *output;
    AVAssetReader *from = reader(asset, nil, whole, &output);
    CMSampleBufferRef samples;
    NSUInteger count = 0;
    CMTime heard = kCMTimeZero;
    extern CMTime CMSampleBufferGetOutputDuration(CMSampleBufferRef);
    while ((samples = [output copyNextSampleBuffer])) {
        CMFormatDescriptionRef format = CMSampleBufferGetFormatDescription(samples);
        const AudioStreamBasicDescription *is = CMAudioFormatDescriptionGetStreamBasicDescription(format);
        size_t size = 0, at = 0;
        CHECK(is->mFormatID == kAudioFormatMPEG4AAC && is->mSampleRate == RATE && is->mFramesPerPacket == 1024 && is->mChannelsPerFrame == 2);
        const void *said = CMAudioFormatDescriptionGetMagicCookie(format, &size);
        CHECK(size == cookie.length && !memcmp(said, cookie.bytes, size));
        CHECK(CMTimeCompare(CMSampleBufferGetOutputPresentationTimeStamp(samples), heard) == 0);
        heard = CMTimeAdd(heard, CMSampleBufferGetOutputDuration(samples));
        AudioStreamPacketDescription each[64];
        CFIndex n = CMSampleBufferGetNumSamples(samples);
        CHECK(n <= 64 && !CMSampleBufferGetAudioStreamPacketDescriptions(samples, sizeof each, each, &size) && size == (size_t)n * sizeof *each);
        for (CFIndex i = 0; i < n; at += each[i++].mDataByteSize, count++) {
            uint8_t bytes[1536];
            CHECK(each[i].mDataByteSize == packets[count].length && each[i].mStartOffset == (int64_t)at);
            CHECK(!CMBlockBufferCopyDataBytes(CMSampleBufferGetDataBuffer(samples), at, each[i].mDataByteSize, bytes));
            CHECK(!memcmp(bytes, packets[count].bytes, each[i].mDataByteSize));
        }
        CFRelease(samples);
    }
    CHECK(from.status == AVAssetReaderStatusCompleted && count == packets.count && CMTimeCompare(heard, CMTimeMake(1, 2)) == 0);
}
static void refused(NSData *file, NSString *extension) {
    AVURLAsset *made = asset(file, extension);
    NSError *error = nil;
    CHECK(!made.playable && !made.readable && !made.tracks.count);
    CHECK(![AVAssetReader assetReaderWithAsset:made error:&error] && error.code == AVErrorDecoderNotFound);
}
static void damaged(NSArray<NSData *> *packets, NSData *cookie) {
    NSMutableArray *bad = [packets mutableCopy];
    NSMutableData *one = [packets[12] mutableCopy];
    memset(one.mutableBytes, 0xff, one.length);
    bad[12] = one;
    AVURLAsset *file = asset(movie(bad, cookie, (struct kind){"soun", "mp4a", 1, PRIMING}), @"m4a");
    AVAssetReaderTrackOutput *output;
    AVAssetReader *from = reader(file, floats(), whole, &output);
    CMSampleBufferRef samples;
    int64_t frames = 0;
    while ((samples = [output copyNextSampleBuffer])) {
        frames += CMSampleBufferGetNumSamples(samples);
        CFRelease(samples);
    }
    CHECK(frames == 11 * 1024 && from.status == AVAssetReaderStatusFailed && from.error.code == AVErrorDecodeFailed);
    AVPlayer *player = [AVPlayer playerWithPlayerItem:[AVPlayerItem playerItemWithAsset:file]];
    __block NSError *why = nil;
    id token = [NSNotificationCenter.defaultCenter addObserverForName:AVPlayerItemFailedToPlayToEndTimeNotification object:player.currentItem queue:nil
        usingBlock:^(NSNotification *n) { why = n.userInfo[AVPlayerItemFailedToPlayToEndTimeErrorKey]; }];
    [player play];
    CHECK(until(^{ return (BOOL)(why != nil); }) && why.code == AVErrorDecodeFailed && player.rate == 0);
    [NSNotificationCenter.defaultCenter removeObserver:token];
}
static void playing(AVAsset *sound) {
    AVPlayer *player = [AVPlayer playerWithPlayerItem:[AVPlayerItem playerItemWithAsset:sound]];
    __block int ends = 0;
    id token = [NSNotificationCenter.defaultCenter addObserverForName:AVPlayerItemDidPlayToEndTimeNotification object:player.currentItem queue:nil
                                                           usingBlock:^(NSNotification *n) { ends++; }];
    NSDate *start = [NSDate date];
    [player play];
    CHECK(until(^{ return (BOOL)(ends == 1); }) && -start.timeIntervalSinceNow > 0.45);
    CHECK(CMTimeCompare(player.currentTime, CMTimeMake(1, 2)) == 0);
    [NSNotificationCenter.defaultCenter removeObserver:token];

    /* A renderer decodes what it is given too. */
    AVSampleBufferRenderSynchronizer *synchronizer = [AVSampleBufferRenderSynchronizer new];
    AVSampleBufferAudioRenderer *renderer = [AVSampleBufferAudioRenderer new];
    [synchronizer addRenderer:renderer];
    AVAssetReaderTrackOutput *output;
    AVAssetReader *from = reader(sound, nil, whole, &output);
    CMSampleBufferRef samples;
    while ((samples = [output copyNextSampleBuffer])) {
        [renderer enqueueSampleBuffer:samples];
        CFRelease(samples);
    }
    CHECK(from.status == AVAssetReaderStatusCompleted);
    CHECK(renderer.status == AVQueuedSampleBufferRenderingStatusRendering && renderer.hasSufficientMediaDataForReliablePlaybackStart);
    [synchronizer setRate:1 time:kCMTimeZero];
    CHECK(until(^{ return (BOOL)(CMTimeGetSeconds(synchronizer.currentTime) > 0.1); }));
    [synchronizer setRate:0];
}

/* For tests/loader/heard.py, which listens: the file, and what it should sound like. */
static int heard(NSData *file) {
    NSString *path = [folder stringByAppendingPathComponent:@"wave.m4a"];
    [file writeToFile:path atomically:NO];
    NSMutableData *all = [NSMutableData dataWithLength:FRAMES * 8];
    for (int i = 0; i < 2 * FRAMES; i++) ((float *)all.mutableBytes)[i] = wave(i / 2, i & 1);
    [all writeToFile:[folder stringByAppendingPathComponent:@"wave.floats"] atomically:NO];
    AVPlayer *player = [AVPlayer playerWithURL:[NSURL fileURLWithPath:path]];
    __block BOOL ended = NO;
    [NSNotificationCenter.defaultCenter addObserverForName:AVPlayerItemDidPlayToEndTimeNotification object:player.currentItem queue:nil
                                                usingBlock:^(NSNotification *n) { ended = YES; }];
    [player play];
    BOOL good = until(^{ return ended; });
    [player replaceCurrentItemWithPlayerItem:nil];
    return !good;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        NSData *cookie;
        NSArray<NSData *> *packets = encoded(&cookie);
        const struct kind plain = {"soun", "mp4a", 1, PRIMING};
        NSData *file = movie(packets, cookie, plain);
        if (argc == 3 && !strcmp(argv[1], "heard")) {
            folder = @(argv[2]);
            return heard(file);
        }
        setenv("BITTEN_AUDIO_NULL", "1", 1);
        folder = [NSTemporaryDirectory() stringByAppendingPathComponent:[@"bitten-aac-" stringByAppendingString:NSUUID.UUID.UUIDString]];
        CHECK([NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL]);

        AVURLAsset *sound = asset(file, @"m4a");
        AVAssetTrack *track = sound.tracks.firstObject;
        long long bytes = 0;
        for (NSData *packet in packets) bytes += (long long)packet.length;
        CHECK(sound.playable && sound.readable && sound.tracks.count == 1 && CMTimeCompare(sound.duration, CMTimeMake(1, 2)) == 0);
        CHECK(track.decodable && track.totalSampleDataLength == bytes && track.naturalTimeScale == RATE);
        CHECK(fabs(track.estimatedDataRate - (double)bytes * 16) < 1);
        decoded(sound, whole, 0, FRAMES, 0);
        for (int64_t first = 1; first < FRAMES; first += 5003) decoded(sound, (CMTimeRange){CMTimeMake(first, RATE), CMTimeMake(4000, RATE)}, first, MIN(4000, FRAMES - first), 0);
        stored(sound, packets, cookie);
        playing(sound);

        /* Without an edit the priming is part of the sound, as in a stream. */
        int64_t all = (int64_t)packets.count * 1024;
        AVURLAsset *unedited = asset(movie(packets, cookie, (struct kind){"soun", "mp4a", 0, 0}), @"m4a"), *adts = asset(stream(packets), @"aac");
        CHECK(CMTimeCompare(unedited.duration, CMTimeMake(all, RATE)) == 0 && CMTimeCompare(adts.duration, CMTimeMake(all, RATE)) == 0);
        decoded(unedited, whole, 0, all, PRIMING);
        decoded(adts, whole, 0, all, PRIMING);

        /* iTunes says it in a tag: 1024 frames before, 576 after, 24000 of sound. */
        AVURLAsset *noted = asset(movie(packets, cookie, (struct kind){"soun", "mp4a", 0, 0, " 00000000 00000400 00000240 0000000000005DC0 00000000 00000000"}), @"m4a");
        CHECK(CMTimeCompare(noted.duration, CMTimeMake(1, 2)) == 0);
        decoded(noted, whole, 0, FRAMES, 0);

        /* 16-bit integers unless told otherwise */
        AVAssetReaderTrackOutput *output;
        AVAssetReader *integers = reader(sound, @{AVFormatIDKey : @(kAudioFormatLinearPCM)}, whole, &output);
        CMSampleBufferRef samples = [output copyNextSampleBuffer];
        CHECK(samples && integers.status == AVAssetReaderStatusReading);
        const AudioStreamBasicDescription *is = CMAudioFormatDescriptionGetStreamBasicDescription(CMSampleBufferGetFormatDescription(samples));
        CHECK(is->mBitsPerChannel == 16 && is->mFormatFlags & kAudioFormatFlagIsSignedInteger && is->mBytesPerFrame == 4);
        CFRelease(samples);

        /* What would not come out right is not opened. */
        refused(movie(packets, cookie, (struct kind){"vide", "mp4a", 1, PRIMING}), @"mp4");
        refused(movie(packets, cookie, (struct kind){"soun", "enca", 1, PRIMING}), @"m4a");
        refused(movie(packets, cookie, (struct kind){"soun", "alac", 1, PRIMING}), @"m4a");
        refused(movie(packets, cookie, (struct kind){"soun", "mp4a", 2, PRIMING}), @"m4a");
        refused(movie(packets, cookie, (struct kind){"soun", "mp4a", 1, 0xffffffff}), @"m4a");
        const uint8_t efficient[] = {3, 27, 0, 0, 0, 4, 19, 0x40, 0x15, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 5, 4, 0x2b, 0x11, 0x88, 0, 6, 1, 2};
        refused(movie(packets, [NSData dataWithBytes:efficient length:sizeof efficient], plain), @"m4a");
        for (NSUInteger cut = file.length - 1; cut > 8; cut -= MIN(cut, 97)) refused([file subdataWithRange:NSMakeRange(0, cut)], @"m4a");
        damaged(packets, cookie);

        CHECK([AVURLAsset isPlayableExtendedMIMEType:@"audio/mp4"] && [AVURLAsset isPlayableExtendedMIMEType:@"audio/mp4; codecs=\"mp4a.40.2\""]);
        CHECK(![AVURLAsset isPlayableExtendedMIMEType:@"audio/mp4; codecs=\"mp4a.40.5\""] && ![AVURLAsset isPlayableExtendedMIMEType:@"video/mp4"]);
        [NSFileManager.defaultManager removeItemAtPath:folder error:NULL];
    }
    puts("avfoundation aac ok");
    return 0;
}
